// tools/hydro/emit.asm — Tier-1 Readable Sapphire `.asm` Emitter (100% pure portable assembly)
// Emits struct + layout=c + asserts, contract blocks, and Tier-1 callee-saved register promotion (abi.s0..abi.s4).

// SlotInfo.reg encoding & register-selector sentinels
GP_CALLEE_CNT   = 5     // 0..4   -> r_s0..r_s4  (abi.s0..abi.s4, callee-saved)
GP_VOL_BASE     = 5     // 5..10  -> r_s5..r_s10 (abi.arg0..abi.arg5, volatile, leaf-only)
GP_SLOT_LIMIT   = 11    // 0..10  -> any promoted GP register (r_s0..r_s10)
FP_SLOT_BASE    = 11    // 11..14 -> promoted FP reg 2..5 (xmm2..5 / s2..5 / d2..5; hw_fp = reg - 9)
SLOT_STACK_LIM  = 15    // >= 15  -> stack-homed (0xffffffff) or temp sentinel
REG_SEL_T0      = 16    // sentinel for t0 in emit_reg_name / emit_load_base_off / emit_load_base_idx / emit_store_base_idx / get_ident_reg / get_ptr_reg / try_opt2_base_off
REG_SEL_T1      = 17    // sentinel for t1 in emit_reg_name / emit_load_base_idx / emit_store_base_idx

// Per-slot Tier-1 analysis record (32 bytes: slot << 5)
struct SlotInfo, layout=c
	size:      u32      // byte size of slot type
	flags:     u32      // bit 0 = non-scalar, bit 1 = addr-taken, bit 2 = float
	sym_id:    u32      // owning Sym ID (0 if unused)
	frame_off: u32      // stack byte offset from SP (when reg >= SLOT_STACK_LIM)
	score:     u32      // saturating u32 loop-weighted use count
	reg:       u32      // 0..4=abi.s0..s4, 5..10=r_s5..r_s10 (volatile GP), 11..14=fp2..5, 0xffffffff=stack-homed
	first_pos: u32      // first live tick; 0xffffffff = unset
	last_pos:  u32      // last live tick; 0xffffffff = live to function exit
end
assert SlotInfo.SIZE == 32

// Stack-allocated analysis context passed as arg4 to analyze_slots
struct SlotCtx, layout=c
	tick:     u64
	in_defer: u64
end
assert SlotCtx.SIZE == 16
SLOT_FLG_NONSCALAR = 1
SLOT_FLG_ADDR      = 2
SLOT_FLG_FLOAT     = 4

// Dense match jump table record (40 bytes)
struct JtDesc, layout=c
    next:      u64      // next JtDesc* or 0
    jt_id:     u64      // 1-based module-unique jump table ID
    fn_sym_id: u64      // owning function Sym ID (for `<fn>__jt_<id>`)
    span:      u64      // table length (1..513)
    entries:   u64      // pointer to u64[span] target label numbers
end
assert JtDesc.SIZE == 40

// ---- Leaf Table Lookup Helpers ----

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
        res = mem32[tbl + SlotInfo.reg]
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
        res = mem32[tbl + SlotInfo.flags]
        res &= SLOT_FLG_ADDR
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
                invoke expr_has_call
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
            t0 = mem32[a3 + SlotInfo.reg]
            if t0 == a0 then
                t0 = mem32[a3 + SlotInfo.last_pos]
                if t0 >=u a1 then
                    t0 = mem32[a3 + SlotInfo.first_pos]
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
        res = mem32[tbl + SlotInfo.reg]
        sz = mem32[tbl + SlotInfo.size]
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
            addr.near @a0, s_if_a64_fmov
            invoke sys.out_cstr
            if s_g2f ~= 0 then
                if s_f32 ~= 0 then
                    a0 = 's'
                else
                    a0 = 'd'
                end
                invoke sys.out_ch
                a0 := s_f
                invoke sys.out_u64
                addr.near @a0, s_comma_sp
                invoke sys.out_cstr
                a0 := s_gp
                invoke sys.out_cstr
                if s_f32 ~= 0 then
                    addr.near @a0, s_colon32
                    invoke sys.out_cstr
                end
            else
                a0 := s_gp
                invoke sys.out_cstr
                if s_f32 ~= 0 then
                    addr.near @a0, s_colon32
                    invoke sys.out_cstr
                end
                addr.near @a0, s_comma_sp
                invoke sys.out_cstr
                if s_f32 ~= 0 then
                    a0 = 's'
                else
                    a0 = 'd'
                end
                invoke sys.out_ch
                a0 := s_f
                invoke sys.out_u64
            end
            invoke sys.out_nl
            // x86-64: movd/movq xmm<f>, <gp>[:32]  OR  movd/movq <gp>[:32], xmm<f>
            if s_f32 ~= 0 then
                addr.near @a0, s_elif_x86_movd
            else
                addr.near @a0, s_elif_x86_movq
            end
            invoke sys.out_cstr
            if s_g2f ~= 0 then
                addr.near @a0, s_xmm_pfx
                invoke sys.out_cstr
                a0 := s_f
                invoke sys.out_u64
                addr.near @a0, s_comma_sp
                invoke sys.out_cstr
                a0 := s_gp
                invoke sys.out_cstr
                if s_f32 ~= 0 then
                    addr.near @a0, s_colon32
                    invoke sys.out_cstr
                end
            else
                a0 := s_gp
                invoke sys.out_cstr
                if s_f32 ~= 0 then
                    addr.near @a0, s_colon32
                    invoke sys.out_cstr
                end
                addr.near @a0, s_comma_sp
                invoke sys.out_cstr
                addr.near @a0, s_xmm_pfx
                invoke sys.out_cstr
                a0 := s_f
                invoke sys.out_u64
            end
            invoke sys.out_nl
            addr.near @a0, s_end_nl
            invoke sys.out_cstr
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
            addr.near @a0, s_if_a64_fmov
            invoke sys.out_cstr
            if s_f32 ~= 0 then
                a0 = 's'
            else
                a0 = 'd'
            end
            invoke sys.out_ch
            a0 := s_d
            invoke sys.out_u64
            addr.near @a0, s_comma_sp
            invoke sys.out_cstr
            if s_f32 ~= 0 then
                a0 = 's'
            else
                a0 = 'd'
            end
            invoke sys.out_ch
            a0 := s_s
            invoke sys.out_u64
            invoke sys.out_nl
            if s_f32 ~= 0 then
                addr.near @a0, s_elif_x86_movss
            else
                addr.near @a0, s_elif_x86_movsd
            end
            invoke sys.out_cstr
            addr.near @a0, s_xmm_pfx
            invoke sys.out_cstr
            a0 := s_d
            invoke sys.out_u64
            addr.near @a0, s_comma_sp
            invoke sys.out_cstr
            addr.near @a0, s_xmm_pfx
            invoke sys.out_cstr
            a0 := s_s
            invoke sys.out_u64
            invoke sys.out_nl
            addr.near @a0, s_end_nl
            invoke sys.out_cstr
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
                addr.near @a0, s_if_a64_fadd
            when defs.OP_SUB then
                addr.near @a0, s_if_a64_fsub
            when defs.OP_MUL then
                addr.near @a0, s_if_a64_fmul
            else
                addr.near @a0, s_if_a64_fdiv
            end
            invoke sys.out_cstr
            if s_f32 ~= 0 then
                a0 = 's'
            else
                a0 = 'd'
            end
            invoke sys.out_ch
            a0 := s_d
            invoke sys.out_u64
            addr.near @a0, s_comma_sp
            invoke sys.out_cstr
            if s_f32 ~= 0 then
                a0 = 's'
            else
                a0 = 'd'
            end
            invoke sys.out_ch
            a0 := s_d
            invoke sys.out_u64
            addr.near @a0, s_comma_sp
            invoke sys.out_cstr
            if s_f32 ~= 0 then
                a0 = 's'
            else
                a0 = 'd'
            end
            invoke sys.out_ch
            a0 := s_r
            invoke sys.out_u64
            invoke sys.out_nl

            if s_f32 ~= 0 then
                match s_op
                when defs.OP_ADD then
                    addr.near @a0, s_elif_x86_addss
                when defs.OP_SUB then
                    addr.near @a0, s_elif_x86_subss
                when defs.OP_MUL then
                    addr.near @a0, s_elif_x86_mulss
                else
                    addr.near @a0, s_elif_x86_divss
                end
            else
                match s_op
                when defs.OP_ADD then
                    addr.near @a0, s_elif_x86_addsd
                when defs.OP_SUB then
                    addr.near @a0, s_elif_x86_subsd
                when defs.OP_MUL then
                    addr.near @a0, s_elif_x86_mulsd
                else
                    addr.near @a0, s_elif_x86_divsd
                end
            end
            invoke sys.out_cstr
            addr.near @a0, s_xmm_pfx
            invoke sys.out_cstr
            a0 := s_d
            invoke sys.out_u64
            addr.near @a0, s_comma_sp
            invoke sys.out_cstr
            addr.near @a0, s_xmm_pfx
            invoke sys.out_cstr
            a0 := s_r
            invoke sys.out_u64
            invoke sys.out_nl
            addr.near @a0, s_end_nl
            invoke sys.out_cstr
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
                addr.near @a0, s_if_a64_str
            else
                addr.near @a0, s_if_a64_ldr
            end
            invoke sys.out_cstr
            if s_f32 ~= 0 then
                a0 = 's'
            else
                a0 = 'd'
            end
            invoke sys.out_ch
            a0 := s_f
            invoke sys.out_u64
            addr.near @a0, s_comma_lbr_at
            invoke sys.out_cstr
            a0 := s_base
            invoke emit_reg_name
            if s_idx >=s 0 then
                addr.near @a0, s_comma_at
                invoke sys.out_cstr
                a0 := s_idx
                invoke emit_reg_name
                if s_f32 ~= 0 then
                    addr.near @a0, s_lsl2_rbr
                else
                    addr.near @a0, s_lsl3_rbr
                end
                invoke sys.out_cstr
            else
                addr.near @a0, s_rbrack_nl
                invoke sys.out_cstr
            end

            // x86-64: movss/movsd xmm<f>, [@<base>[ + @<idx> * 4|8]] (or store)
            if s_f32 ~= 0 then
                addr.near @a0, s_elif_x86_movss
            else
                addr.near @a0, s_elif_x86_movsd
            end
            invoke sys.out_cstr
            if s_st == 0 then
                addr.near @a0, s_xmm_pfx
                invoke sys.out_cstr
                a0 := s_f
                invoke sys.out_u64
                addr.near @a0, s_comma_lbr_at
                invoke sys.out_cstr
            else
                addr.near @a0, s_lbr_at
                invoke sys.out_cstr
            end
            a0 := s_base
            invoke emit_reg_name
            if s_idx >=s 0 then
                addr.near @a0, s_plus_at
                invoke sys.out_cstr
                a0 := s_idx
                invoke emit_reg_name
                if s_f32 ~= 0 then
                    addr.near @a0, s_mul4_rbr
                else
                    addr.near @a0, s_mul8_rbr
                end
                invoke sys.out_cstr
            else
                a0 = ']'
                invoke sys.out_ch
            end
            if s_st ~= 0 then
                addr.near @a0, s_comma_sp
                invoke sys.out_cstr
                addr.near @a0, s_xmm_pfx
                invoke sys.out_cstr
                a0 := s_f
                invoke sys.out_u64
            end
            invoke sys.out_nl
            addr.near @a0, s_end_nl
            invoke sys.out_cstr
        end
        ret
    end

// ---- Issue #164: Fixed SIMD Vector Codegen Helpers (volatile xmm0..xmm3 / v0..v3 only) ----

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
            if s_n == 2 then
                addr.near @a0, s_vec_ld8_t0
                invoke sys.out_cstr
                a0 := s_v
                invoke sys.out_u64
                if s_t1 == 0 then
                    addr.near @a0, s_vec_ld8_a64_t0
                else
                    addr.near @a0, s_vec_ld8_a64_t1
                end
                invoke sys.out_cstr
                a0 := s_v
                invoke sys.out_u64
                if s_t1 == 0 then
                    addr.near @a0, s_vec_ld8_x86_t0
                else
                    addr.near @a0, s_vec_ld8_x86_t1
                end
                invoke sys.out_cstr
            elseif s_n == 3 then
                if s_t1 == 0 then
                    if s_v == 0 then
                        addr.near @a0, s_vec_ld12_t0_0
                    else
                        addr.near @a0, s_vec_ld12_t0_1
                    end
                else
                    if s_v == 0 then
                        addr.near @a0, s_vec_ld12_t1_0
                    else
                        addr.near @a0, s_vec_ld12_t1_1
                    end
                end
                invoke sys.out_cstr
            else
                addr.near @a0, s_vec_ld16_a64
                invoke sys.out_cstr
                a0 := s_v
                invoke sys.out_u64
                if s_t1 == 0 then
                    addr.near @a0, s_vec_ld16_x86_t0
                else
                    addr.near @a0, s_vec_ld16_x86_t1
                end
                invoke sys.out_cstr
                a0 := s_v
                invoke sys.out_u64
                if s_t1 == 0 then
                    addr.near @a0, s_vec_ld8_x86_t0
                else
                    addr.near @a0, s_vec_ld8_x86_t1
                end
                invoke sys.out_cstr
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
            if s_n == 2 then
                addr.near @a0, s_vec_st8_a64
                invoke sys.out_cstr
                a0 := s_v
                invoke sys.out_u64
                if s_t1 == 0 then
                    addr.near @a0, s_vec_st8_x86_t0
                else
                    addr.near @a0, s_vec_st8_x86_t1
                end
                invoke sys.out_cstr
                a0 := s_v
                invoke sys.out_u64
                invoke sys.out_nl
                addr.near @a0, s_end_nl
                invoke sys.out_cstr
            elseif s_n == 3 then
                if s_t1 == 0 then
                    if s_v == 0 then
                        addr.near @a0, s_vec_st12_t0_0
                    else
                        addr.near @a0, s_vec_st12_t0_1
                    end
                else
                    if s_v == 0 then
                        addr.near @a0, s_vec_st12_t1_0
                    else
                        addr.near @a0, s_vec_st12_t1_1
                    end
                end
                invoke sys.out_cstr
            else
                addr.near @a0, s_vec_st16_a64
                invoke sys.out_cstr
                a0 := s_v
                invoke sys.out_u64
                if s_t1 == 0 then
                    addr.near @a0, s_vec_st16_x86_t0
                else
                    addr.near @a0, s_vec_st16_x86_t1
                end
                invoke sys.out_cstr
                a0 := s_v
                invoke sys.out_u64
                invoke sys.out_nl
                addr.near @a0, s_end_nl
                invoke sys.out_cstr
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
                addr.near @a0, s_vec_splat_0
            else
                addr.near @a0, s_vec_splat_1
            end
            invoke sys.out_cstr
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
                addr.near @a0, s_vec_ext0_t0
                invoke sys.out_cstr
            else
                addr.near @a0, s_vec_extk_a64
                invoke sys.out_cstr
                a0 := s_ln
                invoke sys.out_u64
                addr.near @a0, s_vec_extk_x86
                invoke sys.out_cstr
                a0 := s_ln
                invoke sys.out_u64
                addr.near @a0, s_vec_extk_end
                invoke sys.out_cstr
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
            if s_el == defs.TY_ID_F32 then
                match s_op
                when defs.OP_ADD then
                    addr.near @a0, s_vec_fadd
                when defs.OP_SUB then
                    addr.near @a0, s_vec_fsub
                when defs.OP_MUL then
                    addr.near @a0, s_vec_fmul
                else
                    addr.near @a0, s_vec_fdiv
                end
                invoke sys.out_cstr
                goto .done
            end
            if s_op == defs.OP_ADD then
                addr.near @a0, s_vec_iadd
                invoke sys.out_cstr
                goto .done
            elseif s_op == defs.OP_SUB then
                addr.near @a0, s_vec_isub
                invoke sys.out_cstr
                goto .done
            elseif s_op == defs.OP_MUL then
                addr.near @a0, s_vec_imul
                invoke sys.out_cstr
                goto .done
            end
            // Integer OP_DIV: non-trapping lane-wise via int_divmod (frame.v<vd> = lhs/out, frame.v<vd+1> = rhs)
            addr.near @a0, s_addr_t1_v
            invoke sys.out_cstr
            a0 := s_vd
            invoke sys.out_u64
            invoke sys.out_nl
            a0 = 0
            a1 = 1
            a2 := s_n
            invoke emit_vec_store_ptr

            addr.near @a0, s_addr_t1_v
            invoke sys.out_cstr
            a0 := s_vd
            a0 += 1
            invoke sys.out_u64
            invoke sys.out_nl
            a0 = 1
            a1 = 1
            a2 := s_n
            invoke emit_vec_store_ptr

            s_i = 0
            while s_i <u s_n do
                // t0 = lhs[i]
                addr.near @a0, s_addr_t1_v
                invoke sys.out_cstr
                a0 := s_vd
                invoke sys.out_u64
                invoke sys.out_nl
                if s_i == 0 then
                    addr.near @a0, s_t0_ld32_t1
                    invoke sys.out_cstr
                else
                    addr.near @a0, s_t0_ld32_t1_p
                    invoke sys.out_cstr
                    a0 := s_i
                    a0 <<= 2
                    invoke sys.out_u64
                    addr.near @a0, s_rbrack_nl
                    invoke sys.out_cstr
                end
                if s_el == defs.TY_ID_I32 then
                    a0 = defs.TY_ID_I32
                    invoke normalize_t0
                end
                // t1 = rhs[i]
                addr.near @a0, s_addr_t1_v
                invoke sys.out_cstr
                a0 := s_vd
                a0 += 1
                invoke sys.out_u64
                invoke sys.out_nl
                if s_i == 0 then
                    addr.near @a0, s_t1_ld32_t1
                    invoke sys.out_cstr
                else
                    addr.near @a0, s_t1_ld32_t1_p
                    invoke sys.out_cstr
                    a0 := s_i
                    a0 <<= 2
                    invoke sys.out_u64
                    addr.near @a0, s_rbrack_nl
                    invoke sys.out_cstr
                end
                if s_el == defs.TY_ID_I32 then
                    addr.near @a0, s_t1_sext32
                    invoke sys.out_cstr
                end
                a0 = defs.OP_DIV
                a1 := s_el
                invoke int_divmod
                // Store lane result t0:32 into frame.v<vd>[i]
                addr.near @a0, s_addr_t1_v
                invoke sys.out_cstr
                a0 := s_vd
                invoke sys.out_u64
                invoke sys.out_nl
                if s_i == 0 then
                    addr.near @a0, s_st_32
                    invoke sys.out_cstr
                else
                    addr.near @a0, s_st32_off
                    invoke sys.out_cstr
                    a0 := s_i
                    a0 <<= 2
                    invoke sys.out_u64
                    addr.near @a0, s_spill_e_end
                    invoke sys.out_cstr
                end
                s_i += 1
            end
            addr.near @a0, s_addr_t0_v
            invoke sys.out_cstr
            a0 := s_vd
            invoke sys.out_u64
            invoke sys.out_nl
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
                    addr.near @a0, s_vec_fmin
                else
                    addr.near @a0, s_vec_fmax
                end
            elseif a1 == defs.TY_ID_I32 then
                if a0 == 0 then
                    addr.near @a0, s_vec_smin
                else
                    addr.near @a0, s_vec_smax
                end
            else
                if a0 == 0 then
                    addr.near @a0, s_vec_umin
                else
                    addr.near @a0, s_vec_umax
                end
            end
            invoke sys.out_cstr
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
                addr.near @a0, s_vec_swz_a64_p
                invoke sys.out_cstr
                tmp = 0
                mem64[stack + frame.imm] = tmp
                s_i = 0
                while s_i <u s_n do
                    addr.near @a0, s_vec_swz_ins1
                    invoke sys.out_cstr
                    a0 := s_i
                    invoke sys.out_u64
                    addr.near @a0, s_vec_swz_ins2
                    invoke sys.out_cstr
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
                    invoke sys.out_u64
                    addr.near @a0, s_vec_swz_ins3
                    invoke sys.out_cstr
                    s_i += 1
                end
                addr.near @a0, s_vec_swz_x86
                invoke sys.out_cstr
                a0 = mem64[stack + frame.imm]
                invoke sys.out_u64
                invoke sys.out_nl
                addr.near @a0, s_end_nl
                invoke sys.out_cstr
            else
                // Contains '0' or '1' constant lanes: portable staging via frame.v<vd> -> frame.v<vd+1>
                addr.near @a0, s_addr_t1_v
                invoke sys.out_cstr
                a0 := s_vd
                invoke sys.out_u64
                invoke sys.out_nl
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
                        addr.near @a0, s_t0_zero
                        invoke sys.out_cstr
                    elseif tmp == 5 then
                        if s_el == defs.TY_ID_F32 then
                            a0 = 16256
                            a0 <<= 16                       // 0x3f800000 = 1.0f
                            invoke load_imm_t0
                        else
                            a0 = 1
                            invoke load_imm_t0
                        end
                    else
                        addr.near @a0, s_addr_t1_v
                        invoke sys.out_cstr
                        a0 := s_vd
                        invoke sys.out_u64
                        invoke sys.out_nl
                        tmp = mem64[stack + frame.imm]
                        if tmp == 0 then
                            addr.near @a0, s_t0_ld32_t1
                            invoke sys.out_cstr
                        else
                            addr.near @a0, s_t0_ld32_t1_p
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.imm]
                            a0 <<= 2
                            invoke sys.out_u64
                            addr.near @a0, s_rbrack_nl
                            invoke sys.out_cstr
                        end
                    end
                    addr.near @a0, s_addr_t1_v
                    invoke sys.out_cstr
                    a0 := s_vd
                    a0 += 1
                    invoke sys.out_u64
                    invoke sys.out_nl
                    if s_i == 0 then
                        addr.near @a0, s_st_32
                        invoke sys.out_cstr
                    else
                        addr.near @a0, s_st32_off
                        invoke sys.out_cstr
                        a0 := s_i
                        a0 <<= 2
                        invoke sys.out_u64
                        addr.near @a0, s_spill_e_end
                        invoke sys.out_cstr
                    end
                    s_i += 1
                end
                addr.near @a0, s_addr_t0_v
                invoke sys.out_cstr
                a0 := s_vd
                a0 += 1
                invoke sys.out_u64
                invoke sys.out_nl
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
                addr.near @a0, s_vec_feq_a64
            else
                addr.near @a0, s_vec_ieq_a64
            end
            invoke sys.out_cstr
            if s_n == 2 then
                addr.near @a0, s_vec_eq_a64_2
            elseif s_n == 3 then
                addr.near @a0, s_vec_eq_a64_3
            else
                addr.near @a0, s_vec_eq_a64_4
            end
            invoke sys.out_cstr
            if s_el == defs.TY_ID_F32 then
                addr.near @a0, s_vec_feq_x86
            else
                addr.near @a0, s_vec_ieq_x86
            end
            invoke sys.out_cstr
            if s_n == 2 then
                addr.near @a0, s_vec_eq_fin_2
            elseif s_n == 3 then
                addr.near @a0, s_vec_eq_fin_3
            else
                addr.near @a0, s_vec_eq_fin_4
            end
            invoke sys.out_cstr
            if s_neq ~= 0 then
                addr.near @a0, s_bool_not
                invoke sys.out_cstr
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
                    addr.near @a0, s_vec_fdot_2
                elseif s_n == 3 then
                    addr.near @a0, s_vec_fdot_3
                else
                    addr.near @a0, s_vec_fdot_4
                end
                invoke sys.out_cstr
            else
                if s_n == 2 then
                    addr.near @a0, s_vec_idot_2
                elseif s_n == 3 then
                    addr.near @a0, s_vec_idot_3
                else
                    addr.near @a0, s_vec_idot_4
                end
                invoke sys.out_cstr
                if s_el == defs.TY_ID_I32 then
                    a0 = defs.TY_ID_I32
                    invoke normalize_t0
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
                                invoke classify_simple_rhs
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
            invoke classify_simple_rhs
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
                    addr.near @a0, s_addr_l
                    invoke sys.out_cstr
                    a0 := s_id
                    invoke sys.out_u64
                    invoke sys.out_nl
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
            invoke classify_simple_rhs
            a0 := r0
            a1 := r1
            invoke load_rhs_t0
            a0 = 1
            invoke emit_vec_splat_t0
        .done:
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
            kind = mem32[r0 + defs.TypeDesc.count]
            mem64[stack + frame.lanes] = kind

            kind = mem32[s_np + defs.AstNode.kind]

            // 1. Local/param variable (stack-homed frame.l<slot>)
            if kind == defs.NK_IDENT then
                a0 = mem32[s_np + defs.AstNode.d]
                invoke sema.sym_ptr
                s_aux = mem32[r0 + defs.Sym.slot]
                addr.near @a0, s_addr_l
                invoke sys.out_cstr
                a0 := s_aux
                invoke sys.out_u64
                invoke sys.out_nl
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
                    invoke expr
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
                        addr.near @a0, s_vec_fneg
                    else
                        addr.near @a0, s_vec_ineg
                    end
                    invoke sys.out_cstr
                else
                    addr.near @a0, s_vec_not
                    invoke sys.out_cstr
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
                        invoke expr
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
                invoke addr_expr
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
                invoke addr_expr
                a0 = 0
                a1 = 0
                a2 = mem64[stack + frame.lanes]
                invoke emit_vec_load_ptr
                goto .done
            end

            // 5. Elementwise binary ops: +, -, *, / on (V, V), (V, scalar), (scalar, V)
            if kind == defs.NK_BINARY then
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
                        invoke expr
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
                    invoke expr
                    a0 = 0
                    invoke emit_vec_splat_t0
                end
                addr.near @a0, s_addr_t1_v
                invoke sys.out_cstr
                a0 := s_vd
                invoke sys.out_u64
                invoke sys.out_nl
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
                    addr.near @a0, s_vec_mov_10
                    invoke sys.out_cstr
                else
                    kind := s_vd
                    kind += 1
                    mem64[state + defs.State.cur_vdepth] = kind
                    a0 := s_aux
                    a1 := s_depth
                    invoke expr
                    mem64[state + defs.State.cur_vdepth] = s_vd
                    a0 = 1
                    invoke emit_vec_splat_t0
                end

                // Reload LHS from frame.v<vd> into v0
                addr.near @a0, s_addr_t0_v
                invoke sys.out_cstr
                a0 := s_vd
                invoke sys.out_u64
                invoke sys.out_nl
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

            // 6. Call: constructor, min, max, clamp, or normal function returning TY_VEC
            if kind == defs.NK_CALL then
                op = mem32[s_np + defs.AstNode.op]
                if op == defs.INTR_VEC_CTOR then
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
                            invoke expr
                            a0 = 0
                            invoke emit_vec_splat_t0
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
                            addr.near @a0, s_addr_t1_v
                            invoke sys.out_cstr
                            a0 := s_vd
                            invoke sys.out_u64
                            invoke sys.out_nl
                            kind = mem64[stack + frame.off]
                            if kind ~= 0 then
                                addr.near @a0, s_t1_add_imm
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.off]
                                invoke sys.out_u64
                                invoke sys.out_nl
                            end
                            a0 = 0
                            a1 = 1
                            a2 = mem64[stack + frame.arg_n]
                            invoke emit_vec_store_ptr
                            kind = mem64[stack + frame.arg_n]
                            kind <<= 2
                            op = mem64[stack + frame.off]
                            op += kind
                            mem64[stack + frame.off] = op
                        else
                            kind := s_vd
                            kind += 1
                            mem64[state + defs.State.cur_vdepth] = kind
                            a0 := s_aux
                            a1 := s_depth
                            invoke expr
                            mem64[state + defs.State.cur_vdepth] = s_vd
                            addr.near @a0, s_addr_t1_v
                            invoke sys.out_cstr
                            a0 := s_vd
                            invoke sys.out_u64
                            invoke sys.out_nl
                            kind = mem64[stack + frame.off]
                            if kind == 0 then
                                addr.near @a0, s_st_32
                                invoke sys.out_cstr
                            else
                                addr.near @a0, s_st32_off
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.off]
                                invoke sys.out_u64
                                addr.near @a0, s_spill_e_end
                                invoke sys.out_cstr
                            end
                            kind = mem64[stack + frame.off]
                            kind += 4
                            mem64[stack + frame.off] = kind
                        end
                        a0 := s_aux
                        invoke parser.node_ptr
                        s_aux = mem32[r0 + defs.AstNode.next]
                    end
                    addr.near @a0, s_addr_t0_v
                    invoke sys.out_cstr
                    a0 := s_vd
                    invoke sys.out_u64
                    invoke sys.out_nl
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
                    addr.near @a0, s_addr_t1_v
                    invoke sys.out_cstr
                    a0 := s_vd
                    invoke sys.out_u64
                    invoke sys.out_nl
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
                    addr.near @a0, s_vec_mov_10
                    invoke sys.out_cstr

                    addr.near @a0, s_addr_t0_v
                    invoke sys.out_cstr
                    a0 := s_vd
                    invoke sys.out_u64
                    invoke sys.out_nl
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
                    addr.near @a0, s_addr_t1_v
                    invoke sys.out_cstr
                    a0 := s_vd
                    invoke sys.out_u64
                    invoke sys.out_nl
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
                        addr.near @a0, s_vec_mov_10
                        invoke sys.out_cstr
                    else
                        kind := s_vd
                        kind += 1
                        mem64[state + defs.State.cur_vdepth] = kind
                        a0 := s_aux
                        a1 := s_depth
                        invoke expr
                        mem64[state + defs.State.cur_vdepth] = s_vd
                        a0 = 1
                        invoke emit_vec_splat_t0
                    end
                    addr.near @a0, s_addr_t0_v
                    invoke sys.out_cstr
                    a0 := s_vd
                    invoke sys.out_u64
                    invoke sys.out_nl
                    a0 = 0
                    a1 = 0
                    a2 = mem64[stack + frame.lanes]
                    invoke emit_vec_load_ptr
                    a0 = 1
                    a1 = mem64[stack + frame.el]
                    invoke emit_vec_minmax
                    addr.near @a0, s_addr_t1_v
                    invoke sys.out_cstr
                    a0 := s_vd
                    invoke sys.out_u64
                    invoke sys.out_nl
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
                        addr.near @a0, s_vec_mov_10
                        invoke sys.out_cstr
                    else
                        kind := s_vd
                        kind += 1
                        mem64[state + defs.State.cur_vdepth] = kind
                        a0 := s_aux
                        a1 := s_depth
                        invoke expr
                        mem64[state + defs.State.cur_vdepth] = s_vd
                        a0 = 1
                        invoke emit_vec_splat_t0
                    end
                    addr.near @a0, s_addr_t0_v
                    invoke sys.out_cstr
                    a0 := s_vd
                    invoke sys.out_u64
                    invoke sys.out_nl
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
                    invoke call_raw
                    kind = mem64[stack + frame.lanes]
                    if kind == 2 then
                        addr.near @a0, s_vec_from_r0
                    else
                        addr.near @a0, s_vec_from_r01
                    end
                    invoke sys.out_cstr
                    goto .done
                end
            end
        .done:
            kind = mem64[stack + frame.old_vd]
            mem64[state + defs.State.cur_vdepth] = kind
        end
        ret
    end

// calc_vspill_expr(node_id: arg0, vdepth: arg1) -> (max_vs: ret0, has_vec: ret1)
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
                s_hv = 1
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
                    s_hv = 1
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
                    s_hv = 1
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke is_simple_vec_rhs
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
                if op == defs.INTR_VEC_CTOR then
                    s_hv = 1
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
                        s_hv = 1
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
                    end
                else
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
                            s_hv = 1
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

// calc_vspill_stmt(node_id: arg0, vdepth: arg1) -> (max_vs: ret0, has_vec: ret1)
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
                        s_hv = 1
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
            if s_reg <u GP_SLOT_LIMIT then
                addr.near @a0, s_t0_mov_rs
                invoke sys.out_cstr
                a0 := s_reg
                invoke sys.out_u64
                invoke sys.out_nl
            elseif s_reg <u SLOT_STACK_LIM then
                a0 := s_reg
                a0 -= 9
                addr.near @a1, s_at_t0
                if s_sz == 4 then
                    a2 = 1
                else
                    a2 = 0
                end
                a3 = 0
                invoke emit_fp_gp_xfer
            else
                addr.near @a0, s_ld_l
                invoke sys.out_cstr
                a0 := s_slot
                invoke sys.out_u64
                addr.near @a0, s_rbrack_nl
                invoke sys.out_cstr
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
            if s_reg <u GP_SLOT_LIMIT then
                addr.near @a0, s_t1_mov_rs
                invoke sys.out_cstr
                a0 := s_reg
                invoke sys.out_u64
                invoke sys.out_nl
            elseif s_reg <u SLOT_STACK_LIM then
                a0 := s_reg
                a0 -= 9
                addr.near @a1, s_at_t1
                if s_sz == 4 then
                    a2 = 1
                else
                    a2 = 0
                end
                a3 = 0
                invoke emit_fp_gp_xfer
            else
                addr.near @a0, s_ld_t1_l
                invoke sys.out_cstr
                a0 := s_slot
                invoke sys.out_u64
                addr.near @a0, s_rbrack_nl
                invoke sys.out_cstr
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
            if s_reg <u GP_SLOT_LIMIT then
                addr.near @a0, s_rs_ind
                invoke sys.out_cstr
                a0 := s_reg
                invoke sys.out_u64
                addr.near @a0, s_mov_t0_nl
                invoke sys.out_cstr
            elseif s_reg <u SLOT_STACK_LIM then
                a0 := s_reg
                a0 -= 9
                addr.near @a1, s_at_t0
                if s_sz == 4 then
                    a2 = 1
                else
                    a2 = 0
                end
                a3 = 1
                invoke emit_fp_gp_xfer
            else
                addr.near @a0, s_st_l
                invoke sys.out_cstr
                a0 := s_slot
                invoke sys.out_u64
                addr.near @a0, s_spill_e_end
                invoke sys.out_cstr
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
            if s_reg <u GP_SLOT_LIMIT then
                addr.near @a0, s_rs_ind
                invoke sys.out_cstr
                a0 := s_reg
                invoke sys.out_u64
                addr.near @a0, s_mov_r0_nl
                invoke sys.out_cstr
            elseif s_reg <u SLOT_STACK_LIM then
                a0 := s_reg
                a0 -= 9
                addr.near @a1, s_at_r0
                if s_sz == 4 then
                    a2 = 1
                else
                    a2 = 0
                end
                a3 = 1
                invoke emit_fp_gp_xfer
            else
                addr.near @a0, s_st_l
                invoke sys.out_cstr
                a0 := s_slot
                invoke sys.out_u64
                addr.near @a0, s_eq_r0_nl
                invoke sys.out_cstr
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
            if s_reg <u GP_SLOT_LIMIT then
                addr.near @a0, s_rs_ind
                invoke sys.out_cstr
                a0 := s_reg
                invoke sys.out_u64
                addr.near @a0, s_mov_r1_nl
                invoke sys.out_cstr
            elseif s_reg <u SLOT_STACK_LIM then
                a0 := s_reg
                a0 -= 9
                addr.near @a1, s_at_r1
                if s_sz == 4 then
                    a2 = 1
                else
                    a2 = 0
                end
                a3 = 1
                invoke emit_fp_gp_xfer
            else
                addr.near @a0, s_st_l
                invoke sys.out_cstr
                a0 := s_slot
                invoke sys.out_u64
                addr.near @a0, s_eq_r1_nl
                invoke sys.out_cstr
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
            if s_reg <u GP_SLOT_LIMIT then
                // Zero-copy parameter coalescing: skip `r_s(s_arg+GP_VOL_BASE) := a<s_arg>`
                a0 := s_arg
                a0 += GP_VOL_BASE
                if s_reg ~= a0 then
                    addr.near @a0, s_rs_ind
                    invoke sys.out_cstr
                    a0 := s_reg
                    invoke sys.out_u64
                    addr.near @a0, s_mov_a_pfx
                    invoke sys.out_cstr
                    a0 := s_arg
                    invoke sys.out_u64
                    invoke sys.out_nl
                end
            elseif s_reg <u SLOT_STACK_LIM then
                a0 := s_reg
                a0 -= 9
                match s_arg
                when 0 then
                    addr.near @a1, s_at_a0
                when 1 then
                    addr.near @a1, s_at_a1
                when 2 then
                    addr.near @a1, s_at_a2
                when 3 then
                    addr.near @a1, s_at_a3
                when 4 then
                    addr.near @a1, s_at_a4
                else
                    addr.near @a1, s_at_a5
                end
                if s_sz == 4 then
                    a2 = 1
                else
                    a2 = 0
                end
                a3 = 1
                invoke emit_fp_gp_xfer
            else
                addr.near @a0, s_st_l
                invoke sys.out_cstr
                a0 := s_slot
                invoke sys.out_u64
                addr.near @a0, s_eq_a
                invoke sys.out_cstr
                a0 := s_arg
                invoke sys.out_u64
                invoke sys.out_nl
            end
        end
        ret
    end

// ---- 2-Deep Multi-Statement, Void, Nested-Leaf & Cross-Module Inlining Helpers (Milestone 6B) ----

// cur_inl_frame(state) -> ret0 = ptr to top active InlFrame (0 if inl_depth == 0)
contract cur_inl_frame
	inputs    state
	outputs   abi.ret0
	clobbers  abi.ret0, abi.t0, flags
	stack_net 0
end
align 4
cur_inl_frame:
	do
		let r0 @ abi.ret0, t0 @ abi.t0
		t0 = mem64[state + defs.State.inl_depth]
		if t0 == 0 then
			r0 = 0
		else
			t0 -= 1
			t0 <<= 8
			r0 := state
			r0 += defs.State.inl_frames
			r0 += t0
		end
		ret
	end

// lookup_inline_param(sym_id: arg0, state) -> ret0 = kind (0=none, 1=imm, 2=r_sK, 3=e_slot, 4=l_slot), ret1 = val
contract lookup_inline_param
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
lookup_inline_param:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_id @ abi.s0, s_fr @ abi.s1
		frame save abi.s0, abi.s1, align 16
			t0 = mem64[state + defs.State.inl_depth]
			if t0 == 0 then
				r0 = 0
				r1 = 0
				goto .done
			end
			s_id := a0
			t0 -= 1
			t0 <<= 8
			s_fr := state
			s_fr += defs.State.inl_frames
			s_fr += t0
			r0 = 0
			r1 = mem64[s_fr + defs.InlFrame.var_cnt]
			while r0 <u r1 do
				t0 := s_fr
				t0 += defs.InlFrame.sym
				t1 = mem32[t0 + r0 * 4]
				if t1 == s_id then
					t0 := s_fr
					t0 += defs.InlFrame.val
					r1 = mem64[t0 + r0 * 8]
					t0 := s_fr
					t0 += defs.InlFrame.kind
					r0 = mem8[t0 + r0]
					goto .done
				end
				r0 += 1
			end
			r0 = 0
			r1 = 0
		.done:
		end
		ret
	end

// emit_inl_store_t0(sym_id: arg0, state) -> ret0 = 1 if stored to inline frame.e<val>, else 0
contract emit_inl_store_t0
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
emit_inl_store_t0:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1
		let s_val @ abi.s0
		frame save abi.lr, abi.s0, align 16
			invoke lookup_inline_param
			if r0 == 3 then
				s_val := r1
				addr.near @a0, s_spill_e
				invoke sys.out_cstr
				a0 := s_val
				invoke sys.out_u64
				addr.near @a0, s_spill_e_end
				invoke sys.out_cstr
				r0 = 1
			else
				r0 = 0
			end
		end
		ret
	end

// inl_single_ret_expr(fn_id: arg0, state) -> ret0 = return expr node ID for an INL_EXPR function
contract inl_single_ret_expr
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
inl_single_ret_expr:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke parser.node_ptr
			a0 = mem32[r0 + defs.AstNode.c]
			invoke parser.node_ptr
			a0 = mem32[r0 + defs.AstNode.a]
			invoke parser.node_ptr
			r0 = mem32[r0 + defs.AstNode.a]
		end
		ret
	end

// inline_expr_ok(expr_id: arg0, ctx_ptr: arg1, state) -> ret0 = 1 if safe & within budget else 0
// ctx layout (u64[7]): +0 budget, +8 cold_calls_rem, +16 vars_used, +24 is_xmod, +32 orig_mod, +40 cur_fn_id, +48 has_cold_call
contract inline_expr_ok
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
inline_expr_ok:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_np @ abi.s0, s_ctx @ abi.s1, s_kind @ abi.s2, s_arg @ abi.s3, s_id @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				r0 = 1
				goto .done
			end
			s_id := a0
			s_ctx := a1
			t0 = mem64[s_ctx]
			if t0 == 0 then
				r0 = 0
				goto .done
			end
			t0 -= 1
			mem64[s_ctx] = t0
			invoke parser.node_ptr
			s_np := r0
			a0 = mem32[s_np + defs.AstNode.type_id]
			invoke sema.is_vec_type
			if r0 ~= 0 then
				r0 = 0
				goto .done
			end
			s_kind = mem32[s_np + defs.AstNode.kind]
			match s_kind
			when defs.NK_METHOD_CALL, defs.NK_RAW_ASM, defs.NK_ASM_PORTABLE, defs.NK_RECORD_LIT, defs.NK_STR_LIT then
				r0 = 0
				goto .done
			when defs.NK_IDENT then
				a0 = mem32[s_np + defs.AstNode.d]
				if a0 == 0 then
					r0 = 0
					goto .done
				end
				invoke sema.sym_ptr
				t0 = mem32[r0 + defs.Sym.kind]
				if t0 == defs.SYMK_PARAM then
					r0 = 1
				elseif t0 == defs.SYMK_LOCAL then
					r0 = 1
				elseif t0 == defs.SYMK_CONST then
					r0 = 1
				elseif t0 == defs.SYMK_PIN then
					t1 = mem64[s_ctx + 24]
					if t1 == 0 then
						r0 = 1
					else
						r0 = 0
					end
				else
					r0 = 0
				end
				goto .done
			when defs.NK_UNARY then
				t0 = mem32[s_np + defs.AstNode.op]
				if t0 == defs.OP_ADDR then
					r0 = 0
					goto .done
				end
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_ctx
				invoke inline_expr_ok
				goto .done
			when defs.NK_CAST then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_ctx
				invoke inline_expr_ok
				goto .done
			when defs.NK_FIELD then
				t0 = mem32[s_np + defs.AstNode.op]
				if t0 == 1 then
					r0 = 0
					goto .done
				end
				a0 = mem32[s_np + defs.AstNode.d]
				if a0 ~= 0 then
					invoke sema.sym_ptr
					t0 = mem32[r0 + defs.Sym.kind]
					if t0 == defs.SYMK_CONST then
						r0 = 1
						goto .done
					elseif t0 == defs.SYMK_ENUM_VAR then
						r0 = 1
						goto .done
					elseif t0 ~= defs.SYMK_FIELD then
						r0 = 0
						goto .done
					end
				end
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_ctx
				invoke inline_expr_ok
				goto .done
			when defs.NK_INDEX then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_ctx
				invoke inline_expr_ok
				if r0 == 0 then
					goto .done
				end
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_ctx
				invoke inline_expr_ok
				goto .done
			when defs.NK_BINARY then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_ctx
				invoke inline_expr_ok
				if r0 == 0 then
					goto .done
				end
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_ctx
				invoke inline_expr_ok
				goto .done
			when defs.NK_CALL then
				t0 = mem32[s_np + defs.AstNode.flags]
				movi @t1, defs.NFLG_INDIRECT_CALL
				t0 &= t1
				if t0 ~= 0 then
					r0 = 0
					goto .done
				end
				t0 = mem32[s_np + defs.AstNode.op]
				if t0 ~= 0 then
					// Pure 1-return scalar intrinsics only (bswap/clz/ctz/popcnt/rol/ror)
					if t0 >=u defs.INTR_BSWAP16 then
						if t0 <=u defs.INTR_POPCNT64 then
							goto .intr_args
						end
					end
					if t0 >=u defs.INTR_ROL32 then
						if t0 <=u defs.INTR_ROR64 then
							goto .intr_args
						end
					end
					r0 = 0
					goto .done
				.intr_args:
					s_arg = mem32[s_np + defs.AstNode.b]
					while s_arg ~= 0 do
						a0 := s_arg
						a1 := s_ctx
						invoke inline_expr_ok
						if r0 == 0 then
							goto .done
						end
						a0 := s_arg
						invoke parser.node_ptr
						s_arg = mem32[r0 + defs.AstNode.next]
					end
					r0 = 1
					goto .done
				end
				// Direct call: validate all argument expressions first
				a0 = mem32[s_np + defs.AstNode.d]
				if a0 == 0 then
					r0 = 0
					goto .done
				end
				s_arg = mem32[s_np + defs.AstNode.b]
				while s_arg ~= 0 do
					a0 := s_arg
					a1 := s_ctx
					invoke inline_expr_ok
					if r0 == 0 then
						goto .done
					end
					a0 := s_arg
					invoke parser.node_ptr
					s_arg = mem32[r0 + defs.AstNode.next]
				end
				a0 = mem32[s_np + defs.AstNode.d]
				invoke sema.sym_ptr
				s_arg := r0 // callee_sym*
				t0 = mem32[s_arg + defs.Sym.node_id]
				if t0 ~= 0 then
					t1 = mem64[s_ctx + 40] // cur_fn_id
					if t0 ~= t1 then
						t1 = mem64[state + defs.State.inl_depth]
						if t1 == 0 then
							// Probe depth-2 inlining: temporarily push frame 0 metadata
							t0 := state
							t0 += defs.State.inl_frames
							t1 = mem64[s_ctx + 40]
							mem64[t0 + defs.InlFrame.fn_id] = t1
							t1 = mem64[s_ctx + 24]
							mem64[t0 + defs.InlFrame.mod_sym] = t1
							t1 = mem64[s_ctx + 32]
							mem64[t0 + defs.InlFrame.orig_mod] = t1
							t1 = 1
							mem64[state + defs.State.inl_depth] = t1
							a0 := s_id
							invoke can_inline_leaf
							t1 = 0
							mem64[state + defs.State.inl_depth] = t1
							if r0 ~= 0 then
								r0 = 1
								goto .done
							end
						end
					end
				end
				// Residual non-inlined cold invoke
				t0 = mem64[s_ctx + 8]
				if t0 == 0 then
					r0 = 0
					goto .done
				end
				t0 -= 1
				mem64[s_ctx + 8] = t0
				t1 = 1
				mem64[s_ctx + 48] = t1
				t0 = mem32[s_arg + defs.Sym.ret2_type_id]
				if t0 ~= 0 then
					r0 = 0
					goto .done
				end
				a0 = mem32[s_arg + defs.Sym.type_id]
				invoke sema.is_vec_type
				if r0 ~= 0 then
					r0 = 0
					goto .done
				end
				t0 = mem64[s_ctx + 24] // is_xmod
				if t0 ~= 0 then
					t1 = mem32[s_arg + defs.Sym.kind]
					if t1 ~= defs.SYMK_FUNC then
						if t1 ~= defs.SYMK_IMPORT_FUNC then
							r0 = 0
							goto .done
						end
					end
					t1 = mem32[s_arg + defs.Sym.flags]
					t1 &= defs.SFLG_EXTERN_C
					if t1 ~= 0 then
						r0 = 0
						goto .done
					end
					t0 = mem32[s_arg + defs.Sym.slot]
					t1 = mem64[s_ctx + 32] // orig_mod
					if t1 == 0 then
						r0 = 0
						goto .done
					end
					if t0 ~= t1 then
						r0 = 0
						goto .done
					end
				end
				r0 = 1
				goto .done
			else
				r0 = 1
			end
		.done:
		end
		ret
	end

// inline_stmt_ok(stmt_id: arg0, ctx_ptr: arg1, state) -> ret0 = 1 if safe & within budget else 0
contract inline_stmt_ok
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
inline_stmt_ok:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_np @ abi.s0, s_ctx @ abi.s1, s_kind @ abi.s2, s_cur @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			if a0 == 0 then
				r0 = 1
				goto .done
			end
			s_ctx := a1
			t0 = mem64[s_ctx]
			if t0 == 0 then
				r0 = 0
				goto .done
			end
			t0 -= 1
			mem64[s_ctx] = t0
			invoke parser.node_ptr
			s_np := r0
			s_kind = mem32[s_np + defs.AstNode.kind]
			match s_kind
			when defs.NK_BLOCK then
				s_cur = mem32[s_np + defs.AstNode.a]
				while s_cur ~= 0 do
					a0 := s_cur
					a1 := s_ctx
					invoke inline_stmt_ok
					if r0 == 0 then
						goto .done
					end
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
				r0 = 1
				goto .done
			when defs.NK_LOCAL then
				t0 = mem64[s_ctx + 16]
				t0 += 1
				if t0 >u defs.MAX_INL_VARS then
					r0 = 0
					goto .done
				end
				mem64[s_ctx + 16] = t0
				a0 = mem32[s_np + defs.AstNode.d]
				if a0 == 0 then
					r0 = 0
					goto .done
				end
				invoke sema.sym_ptr
				t0 = mem32[r0 + defs.Sym.flags]
				t0 &= defs.SFLG_ADDR_TAKEN
				if t0 ~= 0 then
					r0 = 0
					goto .done
				end
				a0 = mem32[r0 + defs.Sym.type_id]
				invoke sema.type_ptr
				t0 = mem32[r0 + defs.TypeDesc.kind]
				if t0 == defs.TY_STRUCT then
					r0 = 0
					goto .done
				elseif t0 == defs.TY_ARRAY then
					r0 = 0
					goto .done
				elseif t0 == defs.TY_VEC then
					r0 = 0
					goto .done
				end
				a0 = mem32[s_np + defs.AstNode.b]
				if a0 ~= 0 then
					a1 := s_ctx
					invoke inline_expr_ok
				else
					r0 = 1
				end
				goto .done
			when defs.NK_ASSIGN then
				s_cur = mem32[s_np + defs.AstNode.a] // lhs node id
				a0 := s_cur
				invoke parser.node_ptr
				s_kind := r0 // lhs node*
				a0 = mem32[s_kind + defs.AstNode.type_id]
				invoke sema.type_ptr
				t0 = mem32[r0 + defs.TypeDesc.kind]
				if t0 == defs.TY_STRUCT then
					r0 = 0
					goto .done
				elseif t0 == defs.TY_ARRAY then
					r0 = 0
					goto .done
				elseif t0 == defs.TY_VEC then
					r0 = 0
					goto .done
				end
				t0 = mem32[s_kind + defs.AstNode.kind]
				if t0 == defs.NK_IDENT then
					a0 = mem32[s_kind + defs.AstNode.d]
					if a0 == 0 then
						r0 = 0
						goto .done
					end
					invoke sema.sym_ptr
					t1 = mem32[r0 + defs.Sym.kind]
					if t1 == defs.SYMK_LOCAL then
						// ok
					elseif t1 == defs.SYMK_PARAM then
						// ok
					elseif t1 == defs.SYMK_PIN then
						t0 = mem64[s_ctx + 24]
						if t0 ~= 0 then
							r0 = 0
							goto .done
						end
					else
						r0 = 0
						goto .done
					end
				elseif t0 == defs.NK_FIELD then
					t1 = mem32[s_kind + defs.AstNode.op]
					if t1 == 1 then
						r0 = 0
						goto .done
					end
					a0 := s_cur
					a1 := s_ctx
					invoke inline_expr_ok
					if r0 == 0 then
						goto .done
					end
				elseif t0 == defs.NK_INDEX then
					a0 := s_cur
					a1 := s_ctx
					invoke inline_expr_ok
					if r0 == 0 then
						goto .done
					end
				elseif t0 == defs.NK_UNARY then
					t1 = mem32[s_kind + defs.AstNode.op]
					if t1 ~= defs.OP_DEREF then
						r0 = 0
						goto .done
					end
					a0 = mem32[s_kind + defs.AstNode.a]
					a1 := s_ctx
					invoke inline_expr_ok
					if r0 == 0 then
						goto .done
					end
				else
					r0 = 0
					goto .done
				end
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_ctx
				invoke inline_expr_ok
				goto .done
			when defs.NK_IF then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_ctx
				invoke inline_expr_ok
				if r0 == 0 then
					goto .done
				end
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_ctx
				invoke inline_stmt_ok
				if r0 == 0 then
					goto .done
				end
				a0 = mem32[s_np + defs.AstNode.c]
				if a0 ~= 0 then
					a1 := s_ctx
					invoke inline_stmt_ok
				else
					r0 = 1
				end
				goto .done
			when defs.NK_RETURN then
				t0 = mem32[s_np + defs.AstNode.b]
				if t0 ~= 0 then
					r0 = 0
					goto .done
				end
				a0 = mem32[s_np + defs.AstNode.a]
				if a0 ~= 0 then
					a1 := s_ctx
					invoke inline_expr_ok
				else
					r0 = 1
				end
				goto .done
			when defs.NK_EXPR_STMT then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_ctx
				invoke inline_expr_ok
				goto .done
			when defs.NK_CONST_IF then
				t0 = mem64[s_np + defs.AstNode.val]
				if t0 == 1 then
					a0 = mem32[s_np + defs.AstNode.b]
					a1 := s_ctx
					invoke inline_stmt_ok
				elseif t0 == 2 then
					a0 = mem32[s_np + defs.AstNode.c]
					a1 := s_ctx
					invoke inline_stmt_ok
				else
					r0 = 1
				end
				goto .done
			else
				r0 = 0
			end
		.done:
		end
		ret
	end

// can_inline_leaf(call_id: arg0, state) -> ret0 = mode (0=INL_NONE, 1=INL_EXPR, 2=INL_STMTS), ret1 = fn_node_id
contract can_inline_leaf
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
can_inline_leaf:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_call @ abi.s0, s_sym @ abi.s1, s_fn @ abi.s2, s_fn_id @ abi.s3, s_depth @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: u64[7], cur_p: u64), align 16
			s_depth = mem64[state + defs.State.inl_depth]
			if s_depth >=u defs.MAX_INL_DEPTH then
				goto .no
			end
			if a0 == 0 then
				goto .no
			end
			invoke parser.node_ptr
			s_call := r0
			if s_depth == 0 then
				t0 = mem32[s_call + defs.AstNode.flags]
				movi @t1, defs.NFLG_NO_INLINE
				t0 &= t1
				if t0 ~= 0 then
					goto .no
				end
			end
			t0 = mem32[s_call + defs.AstNode.kind]
			if t0 ~= defs.NK_CALL then
				goto .no
			end
			t0 = mem32[s_call + defs.AstNode.op]
			if t0 ~= 0 then
				goto .no
			end
			t0 = mem32[s_call + defs.AstNode.flags]
			movi @t1, defs.NFLG_INDIRECT_CALL
			t0 &= t1
			if t0 ~= 0 then
				goto .no
			end
			a0 = mem32[s_call + defs.AstNode.d]
			if a0 == 0 then
				goto .no
			end
			invoke sema.sym_ptr
			s_sym := r0
			t0 = mem32[s_sym + defs.Sym.kind]
			if t0 ~= defs.SYMK_FUNC then
				if t0 ~= defs.SYMK_METHOD then
					if t0 ~= defs.SYMK_IMPORT_FUNC then
						goto .no
					end
				end
			end
			t0 = mem32[s_sym + defs.Sym.flags]
			t1 = defs.SFLG_EXPORT_C | defs.SFLG_EXTERN_C
			t0 &= t1
			if t0 ~= 0 then
				goto .no
			end
			t0 = mem32[s_sym + defs.Sym.ret2_type_id]
			if t0 ~= 0 then
				goto .no
			end
			t0 = mem64[s_sym + defs.Sym.val]
			if t0 >u 6 then
				goto .no
			end
			a0 = mem32[s_sym + defs.Sym.type_id]
			if a0 ~= defs.TY_ID_VOID then
				invoke sema.type_ptr
				t0 = mem32[r0 + defs.TypeDesc.kind]
				if t0 == defs.TY_STRUCT then
					goto .no
				elseif t0 == defs.TY_ARRAY then
					goto .no
				elseif t0 == defs.TY_VEC then
					goto .no
				end
			end

			s_fn_id = mem32[s_sym + defs.Sym.node_id]
			if s_fn_id == 0 then
				goto .no
			end
			t0 = mem64[state + defs.State.cur_fn_node]
			if s_fn_id == t0 then
				goto .no
			end
			// Reject recursion against any active inline frame
			t0 = 0
			while t0 <u s_depth do
				t1 := t0
				t1 <<= 8
				a0 := state
				a0 += defs.State.inl_frames
				a0 += t1
				a1 = mem64[a0 + defs.InlFrame.fn_id]
				if a1 == s_fn_id then
					goto .no
				end
				t0 += 1
			end

			a0 := s_fn_id
			invoke parser.node_ptr
			s_fn := r0
			t0 = mem32[s_fn + defs.AstNode.kind]
			if t0 ~= defs.NK_FUNC_DECL then
				goto .no
			end
			t0 = mem32[s_fn + defs.AstNode.c]
			if t0 == 0 then
				goto .no
			end
			t0 = mem32[s_fn + defs.AstNode.flags]
			movi @t1, defs.NFLG_EXPORT_C | defs.NFLG_EXTERN_C | defs.NFLG_EXTERN_ASM | defs.NFLG_HAS_RET2 | defs.NFLG_HAS_DEFER | defs.NFLG_ASM_WIDE | defs.NFLG_ASM_FP
			t0 &= t1
			if t0 ~= 0 then
				goto .no
			end

			// Cross-module gates & orig_mod propagation
			addr_stack @a1, frame.ctx
			t0 = 0
			mem64[a1 + 24] = t0 // is_xmod = 0
			mem64[a1 + 32] = t0 // orig_mod = 0
			if s_depth ~= 0 then
				invoke cur_inl_frame
				t0 = mem64[r0 + defs.InlFrame.mod_sym]
				if t0 ~= 0 then
					// Depth-2 helper inside a cross-module frame: inherit if same orig_mod
					t0 = mem32[s_sym + defs.Sym.slot]
					t1 = mem64[r0 + defs.InlFrame.orig_mod]
					if t0 == t1 then
						t0 = mem32[s_sym + defs.Sym.flags]
						movi @a0, defs.SFLG_PIN_READ | defs.SFLG_PIN_WRITE
						t0 &= a0
						if t0 ~= 0 then
							goto .no
						end
						addr_stack @a1, frame.ctx
						t0 = 1
						mem64[a1 + 24] = t0
						mem64[a1 + 32] = t1
						goto .xmod_done
					end
					t0 = mem32[s_sym + defs.Sym.kind]
					if t0 ~= defs.SYMK_IMPORT_FUNC then
						goto .no
					end
				end
			end
			t0 = mem32[s_sym + defs.Sym.kind]
			if t0 == defs.SYMK_IMPORT_FUNC then
				t0 = mem32[s_sym + defs.Sym.flags]
				movi @t1, defs.SFLG_PIN_READ | defs.SFLG_PIN_WRITE
				t0 &= t1
				if t0 ~= 0 then
					goto .no
				end
				a0 = mem32[s_sym + defs.Sym.slot]
				if a0 == 0 then
					goto .no
				end
				invoke sema.sym_ptr
				t0 = mem32[r0 + defs.Sym.flags]
				movi @t1, defs.SFLG_ROOT_MOD
				t0 &= t1
				if t0 == 0 then
					goto .no
				end
				a0 = mem32[s_fn + defs.AstNode.d]
				if a0 == 0 then
					goto .no
				end
				invoke sema.sym_ptr
				t0 = mem32[r0 + defs.Sym.slot]
				addr_stack @a1, frame.ctx
				t1 = 1
				mem64[a1 + 24] = t1
				mem64[a1 + 32] = t0
			end
		.xmod_done:

			// All params must be scalar/ptr/enum/float & not address-taken
			t0 = mem32[s_fn + defs.AstNode.a]
			mem64[stack + frame.cur_p] = t0
			while t0 ~= 0 do
				a0 := t0
				invoke parser.node_ptr
				t1 = mem32[r0 + defs.AstNode.next]
				mem64[stack + frame.cur_p] = t1
				a0 = mem32[r0 + defs.AstNode.d]
				invoke sema.sym_ptr
				t1 = mem32[r0 + defs.Sym.flags]
				t1 &= defs.SFLG_ADDR_TAKEN
				if t1 ~= 0 then
					goto .no
				end
				a0 = mem32[r0 + defs.Sym.type_id]
				invoke sema.type_ptr
				t1 = mem32[r0 + defs.TypeDesc.kind]
				if t1 == defs.TY_STRUCT then
					goto .no
				elseif t1 == defs.TY_ARRAY then
					goto .no
				elseif t1 == defs.TY_VEC then
					goto .no
				end
				t0 = mem64[stack + frame.cur_p]
			end

			// Initialize validation context and validate body
			addr_stack @a1, frame.ctx
			if s_depth == 0 then
				t0 = 48
				t1 = 1
			else
				t0 = 16
				t1 = 0
			end
			mem64[a1] = t0            // budget
			mem64[a1 + 8] = t1        // cold_calls_rem
			t0 = mem64[s_sym + defs.Sym.val]
			mem64[a1 + 16] = t0       // vars_used = argc
			mem64[a1 + 40] = s_fn_id  // cur_fn_id
			t0 = 0
			mem64[a1 + 48] = t0       // has_cold_call = 0

			a0 = mem32[s_fn + defs.AstNode.c]
			invoke inline_stmt_ok
			if r0 == 0 then
				goto .no
			end

			// Classify INL_EXPR (single pure non-void `return <expr>`) vs INL_STMTS
			t0 = mem32[s_sym + defs.Sym.type_id]
			if t0 ~= defs.TY_ID_VOID then
				addr_stack @a1, frame.ctx
				t1 = mem64[a1 + 48] // has_cold_call
				if t1 == 0 then
					a0 = mem32[s_fn + defs.AstNode.c]
					invoke parser.node_ptr
					a0 = mem32[r0 + defs.AstNode.a]
					if a0 ~= 0 then
						invoke parser.node_ptr
						t0 = mem32[r0 + defs.AstNode.next]
						if t0 == 0 then
							t0 = mem32[r0 + defs.AstNode.kind]
							if t0 == defs.NK_RETURN then
								t0 = mem32[r0 + defs.AstNode.b]
								if t0 == 0 then
									t0 = mem32[r0 + defs.AstNode.a]
									if t0 ~= 0 then
										r0 = defs.INL_EXPR
										r1 := s_fn_id
										goto .done
									end
								end
							end
						end
					end
				end
			end
			r0 = defs.INL_STMTS
			r1 := s_fn_id
			goto .done
		.no:
			r0 = defs.INL_NONE
			r1 = 0
		.done:
		end
		ret
	end

// scan_inl_vars(stmt_id: arg0, scan_ctx: arg1, state)
// scan_ctx layout (u64[10]): +0 mut_mask, +8 n_locs, +16 loc_buf: u32[16]
contract scan_inl_vars
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
scan_inl_vars:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_np @ abi.s0, s_ctx @ abi.s1, s_cur @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			if a0 == 0 then
				goto .done
			end
			s_ctx := a1
			invoke parser.node_ptr
			s_np := r0
			t0 = mem32[s_np + defs.AstNode.kind]
			match t0
			when defs.NK_BLOCK then
				s_cur = mem32[s_np + defs.AstNode.a]
				while s_cur ~= 0 do
					a0 := s_cur
					a1 := s_ctx
					invoke scan_inl_vars
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
			when defs.NK_IF then
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_ctx
				invoke scan_inl_vars
				a0 = mem32[s_np + defs.AstNode.c]
				if a0 ~= 0 then
					a1 := s_ctx
					invoke scan_inl_vars
				end
			when defs.NK_CONST_IF then
				t1 = mem64[s_np + defs.AstNode.val]
				if t1 == 1 then
					a0 = mem32[s_np + defs.AstNode.b]
					a1 := s_ctx
					invoke scan_inl_vars
				elseif t1 == 2 then
					a0 = mem32[s_np + defs.AstNode.c]
					a1 := s_ctx
					invoke scan_inl_vars
				end
			when defs.NK_LOCAL then
				s_cur = mem32[s_np + defs.AstNode.d]
				if s_cur ~= 0 then
					t0 = mem64[s_ctx + 8] // n_locs
					t1 = 0
					a0 := s_ctx
					a0 += 16
					while t1 <u t0 do
						a1 = mem32[a0 + t1 * 4]
						if a1 == s_cur then
							goto .done
						end
						t1 += 1
					end
					if t0 <u defs.MAX_INL_VARS then
						mem32[a0 + t0 * 4] = s_cur:32
						t0 += 1
						mem64[s_ctx + 8] = t0
					end
				end
			when defs.NK_ASSIGN then
				a0 = mem32[s_np + defs.AstNode.a]
				invoke parser.node_ptr
				t1 = mem32[r0 + defs.AstNode.kind]
				if t1 == defs.NK_IDENT then
					a0 = mem32[r0 + defs.AstNode.d]
					if a0 ~= 0 then
						invoke sema.sym_ptr
						t1 = mem32[r0 + defs.Sym.kind]
						if t1 == defs.SYMK_PARAM then
							t0 = mem32[r0 + defs.Sym.slot]
							t1 = 1
							while t0 >u 0 do
								t1 <<= 1
								t0 -= 1
							end
							t0 = mem64[s_ctx]
							t0 |= t1
							mem64[s_ctx] = t0
						end
					end
				end
			end
		.done:
		end
		ret
	end

// gate_check_call(call_id: arg0, gctx: arg1, state)
// gctx layout (u64[2]): +0 caller_spilled_gp, +8 rem_budget
contract gate_check_call
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
gate_check_call:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_call_id @ abi.s0, s_gctx @ abi.s1, s_fn_id @ abi.s2, s_body @ abi.s3, s_extra @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(scan: u64[10], ictx: u64[7]), align 16
			s_call_id := a0
			s_gctx := a1
			invoke can_inline_leaf
			if r0 ~= defs.INL_STMTS then
				goto .done
			end
			s_fn_id := r1
			a0 := s_fn_id
			invoke parser.node_ptr
			s_body = mem32[r0 + defs.AstNode.c]

			// Count callee locals + mutated params
			addr_stack @a1, frame.scan
			t0 = 0
			mem64[a1] = t0
			mem64[a1 + 8] = t0
			a0 := s_body
			invoke scan_inl_vars
			addr_stack @a1, frame.scan
			t0 = mem64[a1]
			s_extra = mem64[a1 + 8]
			while t0 ~= 0 do
				t1 := t0
				t1 &= 1
				s_extra += t1
				t0 >>= 1
			end

			// Measure callee AST node cost (48 - remaining budget)
			addr_stack @a1, frame.ictx
			t0 = 48
			mem64[a1] = t0
			mem64[a1 + 8] = t0
			t0 = 0
			mem64[a1 + 16] = t0
			mem64[a1 + 24] = t0
			mem64[a1 + 32] = t0
			mem64[a1 + 40] = s_fn_id
			mem64[a1 + 48] = t0
			a0 := s_body
			invoke inline_stmt_ok
			addr_stack @a1, frame.ictx
			t1 = mem64[a1]
			t0 = 48
			t0 -= t1

			// Register-pressure gate: if caller is heavily GP-spilled (>= 4 spilled locals), gate heavy multi-local callees
			t1 = mem64[s_gctx]
			if t1 >=u 4 then
				if s_extra >=u 2 then
					goto .reject
				end
				if t0 >u 28 then
					goto .reject
				end
			end

			// Per-caller expansion budget gate
			t1 = mem64[s_gctx + 8]
			if t0 >u t1 then
				goto .reject
			end
			t1 -= t0
			mem64[s_gctx + 8] = t1
			goto .done
		.reject:
			a0 := s_call_id
			invoke parser.node_ptr
			t0 = mem32[r0 + defs.AstNode.flags]
			movi @t1, defs.NFLG_NO_INLINE
			t0 |= t1
			mem32[r0 + defs.AstNode.flags] = t0:32
		.done:
		end
		ret
	end

// gate_caller_inlines_walk(nid: arg0, gctx: arg1, state)
contract gate_caller_inlines_walk
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
gate_caller_inlines_walk:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_nid @ abi.s0, s_gctx @ abi.s1, s_np @ abi.s2, s_cur @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			if a0 == 0 then
				goto .done
			end
			s_nid := a0
			s_gctx := a1
			invoke parser.node_ptr
			s_np := r0
			t0 = mem32[s_np + defs.AstNode.kind]
			match t0
			when defs.NK_BLOCK then
				s_cur = mem32[s_np + defs.AstNode.a]
				while s_cur ~= 0 do
					a0 := s_cur
					a1 := s_gctx
					invoke gate_caller_inlines_walk
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
			when defs.NK_IF then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				a0 = mem32[s_np + defs.AstNode.c]
				if a0 ~= 0 then
					a1 := s_gctx
					invoke gate_caller_inlines_walk
				end
			when defs.NK_WHILE then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_FOR_RANGE then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				a0 = mem32[s_np + defs.AstNode.c]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_MATCH then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				s_cur = mem32[s_np + defs.AstNode.b]
				while s_cur ~= 0 do
					a0 := s_cur
					a1 := s_gctx
					invoke gate_caller_inlines_walk
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
				a0 = mem32[s_np + defs.AstNode.c]
				if a0 ~= 0 then
					a1 := s_gctx
					invoke gate_caller_inlines_walk
				end
			when defs.NK_WHEN_ARM then
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_LOCAL then
				a0 = mem32[s_np + defs.AstNode.b]
				if a0 ~= 0 then
					a1 := s_gctx
					invoke gate_caller_inlines_walk
				end
			when defs.NK_LOCAL2 then
				a0 = mem32[s_np + defs.AstNode.b]
				if a0 ~= 0 then
					a1 := s_gctx
					invoke gate_caller_inlines_walk
				end
			when defs.NK_ASSIGN then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_RETURN then
				a0 = mem32[s_np + defs.AstNode.a]
				if a0 ~= 0 then
					a1 := s_gctx
					invoke gate_caller_inlines_walk
				end
				a0 = mem32[s_np + defs.AstNode.b]
				if a0 ~= 0 then
					a1 := s_gctx
					invoke gate_caller_inlines_walk
				end
			when defs.NK_EXPR_STMT then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_DEFER then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_CONST_IF then
				t1 = mem64[s_np + defs.AstNode.val]
				if t1 == 1 then
					a0 = mem32[s_np + defs.AstNode.b]
					a1 := s_gctx
					invoke gate_caller_inlines_walk
				elseif t1 == 2 then
					a0 = mem32[s_np + defs.AstNode.c]
					a1 := s_gctx
					invoke gate_caller_inlines_walk
				end
			when defs.NK_CONST_FOR then
				s_cur = mem32[s_np + defs.AstNode.d]
				while s_cur ~= 0 do
					a0 := s_cur
					a1 := s_gctx
					invoke gate_caller_inlines_walk
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
			when defs.NK_BINARY then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_UNARY then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_CAST then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_FIELD then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_INDEX then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_CALL then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				s_cur = mem32[s_np + defs.AstNode.b]
				while s_cur ~= 0 do
					a0 := s_cur
					a1 := s_gctx
					invoke gate_caller_inlines_walk
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
				a0 := s_nid
				a1 := s_gctx
				invoke gate_check_call
			when defs.NK_METHOD_CALL then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				s_cur = mem32[s_np + defs.AstNode.b]
				while s_cur ~= 0 do
					a0 := s_cur
					a1 := s_gctx
					invoke gate_caller_inlines_walk
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
			when defs.NK_RECORD_LIT then
				s_cur = mem32[s_np + defs.AstNode.a]
				while s_cur ~= 0 do
					a0 := s_cur
					invoke parser.node_ptr
					a0 = mem32[r0 + defs.AstNode.a]
					a1 := s_gctx
					invoke gate_caller_inlines_walk
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
			when defs.NK_ASM_PORTABLE then
				s_cur = mem32[s_np + defs.AstNode.a]
				while s_cur ~= 0 do
					a0 := s_cur
					invoke parser.node_ptr
					a0 = mem32[r0 + defs.AstNode.a]
					a1 := s_gctx
					invoke gate_caller_inlines_walk
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
			end
		.done:
		end
		ret
	end

// gate_caller_inlines(body_nid: arg0, caller_spilled_gp: arg1, state)
contract gate_caller_inlines
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
gate_caller_inlines:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
		frame save abi.lr, locals(gctx: u64[2]), align 16
			mem64[stack + frame.gctx] = a1
			t0 = 160
			addr_stack @a1, frame.gctx
			mem64[a1 + 8] = t0
			invoke gate_caller_inlines_walk
		end
		ret
	end

// bind_inline_args(call_id: arg0, fn_id: arg1, depth: arg2, state) -> ret0 = next_depth (pushes InlFrame & increments inl_depth)
contract bind_inline_args
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
bind_inline_args:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_arg @ abi.s0, s_prm @ abi.s1, s_cur_d @ abi.s2, s_i @ abi.s3, s_psym @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_k: u64, tmp_v: u64, fn_id: u64, mod_sym: u64, orig_mod: u64, is_void: u64, mask: u64, scan: u64[10], l_sym: u32[16], l_kind: u8[16], l_val: u64[16]), align 16
			s_cur_d := a2
			mem64[stack + frame.fn_id] = a1
			invoke parser.node_ptr
			s_arg = mem32[r0 + defs.AstNode.b]
			a0 = mem32[r0 + defs.AstNode.d]
			invoke sema.sym_ptr
			t0 = mem32[r0 + defs.Sym.type_id]
			if t0 == defs.TY_ID_VOID then
				t1 = 1
			else
				t1 = 0
			end
			mem64[stack + frame.is_void] = t1
			s_prm := r0
			t0 = mem64[state + defs.State.inl_depth]
			if t0 ~= 0 then
				invoke cur_inl_frame
				t0 = mem64[r0 + defs.InlFrame.mod_sym]
				if t0 ~= 0 then
					t1 = mem32[s_prm + defs.Sym.slot]
					a1 = mem64[r0 + defs.InlFrame.orig_mod]
					if t1 == a1 then
						mem64[stack + frame.mod_sym] = t0
						mem64[stack + frame.orig_mod] = a1
						goto .mod_done
					end
				end
			end
			t0 = mem32[s_prm + defs.Sym.kind]
			if t0 == defs.SYMK_IMPORT_FUNC then
				t1 = mem32[s_prm + defs.Sym.slot]
				mem64[stack + frame.mod_sym] = t1
				a0 = mem64[stack + frame.fn_id]
				invoke parser.node_ptr
				a0 = mem32[r0 + defs.AstNode.d]
				invoke sema.sym_ptr
				t1 = mem32[r0 + defs.Sym.slot]
				mem64[stack + frame.orig_mod] = t1
			else
				t0 = mem64[state + defs.State.inl_depth]
				if t0 ~= 0 then
					invoke cur_inl_frame
					t1 = mem64[r0 + defs.InlFrame.mod_sym]
					mem64[stack + frame.mod_sym] = t1
					t1 = mem64[r0 + defs.InlFrame.orig_mod]
					mem64[stack + frame.orig_mod] = t1
				else
					t1 = 0
					mem64[stack + frame.mod_sym] = t1
					mem64[stack + frame.orig_mod] = t1
				end
			end
		.mod_done:

			// Pre-scan callee body for mutated params and local variables
			addr_stack @a1, frame.scan
			t0 = 0
			mem64[a1] = t0
			mem64[a1 + 8] = t0
			a0 = mem64[stack + frame.fn_id]
			invoke parser.node_ptr
			s_prm = mem32[r0 + defs.AstNode.a]
			a0 = mem32[r0 + defs.AstNode.c]
			addr_stack @a1, frame.scan
			invoke scan_inl_vars

			s_i = 0
			t0 = 1
			mem64[stack + frame.mask] = t0
			while s_arg ~= 0 do
				a0 := s_prm
				invoke parser.node_ptr
				s_psym = mem32[r0 + defs.AstNode.d]
				s_prm = mem32[r0 + defs.AstNode.next]

				addr_stack @t0, frame.l_sym
				mem32[t0 + s_i * 4] = s_psym:32

				// Mutated param MUST spill to frame.e<s_cur_d>
				addr_stack @t0, frame.scan
				t0 = mem64[t0] // mut_mask
				t1 = mem64[stack + frame.mask]
				t0 &= t1
				if t0 ~= 0 then
					goto .spill_arg
				end

				a0 := s_arg
				invoke classify_simple_rhs
				if r0 == 1 then
					t0 = 1
					mem64[stack + frame.tmp_k] = t0
					mem64[stack + frame.tmp_v] = r1
				elseif r0 == 2 then
					mem64[stack + frame.tmp_v] = r1
					a0 := r1
					invoke get_slot_reg
					if r0 <u GP_SLOT_LIMIT then
						t0 = 2
						mem64[stack + frame.tmp_k] = t0
						mem64[stack + frame.tmp_v] = r0
					else
						// Always spill addr-taken stack locals so callee writes/cold calls cannot alias caller
						a0 = mem64[stack + frame.tmp_v]
						invoke slot_is_addr_taken
						if r0 ~= 0 then
							goto .spill_arg
						end
						t0 = 4
						mem64[stack + frame.tmp_k] = t0
					end
				elseif r0 == 3 then
					t0 = 2
					mem64[stack + frame.tmp_k] = t0
					mem64[stack + frame.tmp_v] = r1
				elseif r0 == 4 then
					t0 = 3
					mem64[stack + frame.tmp_k] = t0
					mem64[stack + frame.tmp_v] = r1
				else
				.spill_arg:
					// Evaluate arg in outer inline frame and spill ONCE into frame.e<s_cur_d>
					a0 := s_arg
					a1 := s_cur_d
					invoke expr
					addr.near @a0, s_spill_e
					invoke sys.out_cstr
					a0 := s_cur_d
					invoke sys.out_u64
					addr.near @a0, s_spill_e_end
					invoke sys.out_cstr
					t0 = 3
					mem64[stack + frame.tmp_k] = t0
					mem64[stack + frame.tmp_v] = s_cur_d
					s_cur_d += 1
				end

				addr_stack @t0, frame.l_kind
				t1 = mem64[stack + frame.tmp_k]
				mem8[t0 + s_i] = t1
				addr_stack @t0, frame.l_val
				t1 = mem64[stack + frame.tmp_v]
				mem64[t0 + s_i * 8] = t1

				a0 := s_arg
				invoke parser.node_ptr
				s_arg = mem32[r0 + defs.AstNode.next]
				t0 = mem64[stack + frame.mask]
				t0 <<= 1
				mem64[stack + frame.mask] = t0
				s_i += 1
			end

			// Append callee local variables as kind=3 (frame.e<s_cur_d>)
			addr_stack @a0, frame.scan
			s_prm = mem64[a0 + 8] // n_locs
			s_arg = 0
			while s_arg <u s_prm do
				addr_stack @a0, frame.scan
				a0 += 16
				t1 = mem32[a0 + s_arg * 4]
				addr_stack @t0, frame.l_sym
				mem32[t0 + s_i * 4] = t1:32
				addr_stack @t0, frame.l_kind
				t1 = 3
				mem8[t0 + s_i] = t1
				addr_stack @t0, frame.l_val
				mem64[t0 + s_i * 8] = s_cur_d
				s_cur_d += 1
				s_i += 1
				s_arg += 1
			end

			// Publish new InlFrame at inl_frames[inl_depth] and increment inl_depth
			t0 = mem64[state + defs.State.inl_depth]
			t1 := t0
			t1 <<= 8
			s_arg := state
			s_arg += defs.State.inl_frames
			s_arg += t1
			t1 = mem64[stack + frame.fn_id]
			mem64[s_arg + defs.InlFrame.fn_id] = t1
			t1 = 0
			mem64[s_arg + defs.InlFrame.ret_lbl] = t1
			t1 = mem64[stack + frame.mod_sym]
			mem64[s_arg + defs.InlFrame.mod_sym] = t1
			t1 = mem64[stack + frame.orig_mod]
			mem64[s_arg + defs.InlFrame.orig_mod] = t1
			mem64[s_arg + defs.InlFrame.var_cnt] = s_i
			t1 = mem64[stack + frame.is_void]
			mem64[s_arg + defs.InlFrame.is_void] = t1

			a0 = 0
			while a0 <u s_i do
				addr_stack @t0, frame.l_sym
				t1 = mem32[t0 + a0 * 4]
				t0 := s_arg
				t0 += defs.InlFrame.sym
				mem32[t0 + a0 * 4] = t1:32
				addr_stack @t0, frame.l_kind
				t1 = mem8[t0 + a0]
				t0 := s_arg
				t0 += defs.InlFrame.kind
				mem8[t0 + a0] = t1
				addr_stack @t0, frame.l_val
				t1 = mem64[t0 + a0 * 8]
				t0 := s_arg
				t0 += defs.InlFrame.val
				mem64[t0 + a0 * 8] = t1
				a0 += 1
			end

			t0 = mem64[state + defs.State.inl_depth]
			t0 += 1
			mem64[state + defs.State.inl_depth] = t0
			r0 := s_cur_d
		end
		ret
	end

// try_calc_spill_inline(call_id: arg0, depth: arg1, state) -> ret0 = 1 if inlined (ret1 = max_depth), else ret0 = 0
// Mirrors bind_inline_args + expr/stmt spill depth exactly across 2-deep inlining.
contract try_calc_spill_inline
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
try_calc_spill_inline:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_arg @ abi.s0, s_prm @ abi.s1, s_cur_d @ abi.s2, s_i @ abi.s3, s_max @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(call_id: u64, mode: u64, fn_id: u64, mod_sym: u64, orig_mod: u64, is_void: u64, tmp_k: u64, tmp_v: u64, mask: u64, scan: u64[10], l_sym: u32[16], l_kind: u8[16], l_val: u64[16]), align 16
			mem64[stack + frame.call_id] = a0
			s_cur_d := a1
			invoke can_inline_leaf
			if r0 == 0 then
				r0 = 0
				r1 = 0
				goto .done
			end
			mem64[stack + frame.mode] = r0
			mem64[stack + frame.fn_id] = r1
			s_max = 0

			a0 = mem64[stack + frame.call_id]
			invoke parser.node_ptr
			s_arg = mem32[r0 + defs.AstNode.b]
			a0 = mem32[r0 + defs.AstNode.d]
			invoke sema.sym_ptr
			t0 = mem32[r0 + defs.Sym.type_id]
			if t0 == defs.TY_ID_VOID then
				t1 = 1
			else
				t1 = 0
			end
			mem64[stack + frame.is_void] = t1
			s_prm := r0
			t0 = mem64[state + defs.State.inl_depth]
			if t0 ~= 0 then
				invoke cur_inl_frame
				t0 = mem64[r0 + defs.InlFrame.mod_sym]
				if t0 ~= 0 then
					t1 = mem32[s_prm + defs.Sym.slot]
					a1 = mem64[r0 + defs.InlFrame.orig_mod]
					if t1 == a1 then
						mem64[stack + frame.mod_sym] = t0
						mem64[stack + frame.orig_mod] = a1
						goto .mod_done
					end
				end
			end
			t0 = mem32[s_prm + defs.Sym.kind]
			if t0 == defs.SYMK_IMPORT_FUNC then
				t1 = mem32[s_prm + defs.Sym.slot]
				mem64[stack + frame.mod_sym] = t1
				a0 = mem64[stack + frame.fn_id]
				invoke parser.node_ptr
				a0 = mem32[r0 + defs.AstNode.d]
				invoke sema.sym_ptr
				t1 = mem32[r0 + defs.Sym.slot]
				mem64[stack + frame.orig_mod] = t1
			else
				t0 = mem64[state + defs.State.inl_depth]
				if t0 ~= 0 then
					invoke cur_inl_frame
					t1 = mem64[r0 + defs.InlFrame.mod_sym]
					mem64[stack + frame.mod_sym] = t1
					t1 = mem64[r0 + defs.InlFrame.orig_mod]
					mem64[stack + frame.orig_mod] = t1
				else
					t1 = 0
					mem64[stack + frame.mod_sym] = t1
					mem64[stack + frame.orig_mod] = t1
				end
			end
		.mod_done:

			addr_stack @a1, frame.scan
			t0 = 0
			mem64[a1] = t0
			mem64[a1 + 8] = t0
			a0 = mem64[stack + frame.fn_id]
			invoke parser.node_ptr
			s_prm = mem32[r0 + defs.AstNode.a]
			a0 = mem32[r0 + defs.AstNode.c]
			addr_stack @a1, frame.scan
			invoke scan_inl_vars

			s_i = 0
			t0 = 1
			mem64[stack + frame.mask] = t0
			while s_arg ~= 0 do
				a0 := s_prm
				invoke parser.node_ptr
				t1 = mem32[r0 + defs.AstNode.d]
				s_prm = mem32[r0 + defs.AstNode.next]
				addr_stack @t0, frame.l_sym
				mem32[t0 + s_i * 4] = t1:32

				addr_stack @t0, frame.scan
				t0 = mem64[t0] // mut_mask
				t1 = mem64[stack + frame.mask]
				t0 &= t1
				if t0 ~= 0 then
					goto .spill_arg
				end

				a0 := s_arg
				invoke classify_simple_rhs
				if r0 == 1 then
					t0 = 1
					mem64[stack + frame.tmp_k] = t0
					mem64[stack + frame.tmp_v] = r1
				elseif r0 == 2 then
					mem64[stack + frame.tmp_v] = r1
					a0 := r1
					invoke get_slot_reg
					if r0 <u GP_SLOT_LIMIT then
						t0 = 2
						mem64[stack + frame.tmp_k] = t0
						mem64[stack + frame.tmp_v] = r0
					else
						a0 = mem64[stack + frame.tmp_v]
						invoke slot_is_addr_taken
						if r0 ~= 0 then
							goto .spill_arg
						end
						t0 = 4
						mem64[stack + frame.tmp_k] = t0
					end
				elseif r0 == 3 then
					t0 = 2
					mem64[stack + frame.tmp_k] = t0
					mem64[stack + frame.tmp_v] = r1
				elseif r0 == 4 then
					t0 = 3
					mem64[stack + frame.tmp_k] = t0
					mem64[stack + frame.tmp_v] = r1
				else
				.spill_arg:
					a0 := s_arg
					a1 := s_cur_d
					invoke calc_spill_expr
					if r0 >u s_max then
						s_max := r0
					end
					t0 = 3
					mem64[stack + frame.tmp_k] = t0
					mem64[stack + frame.tmp_v] = s_cur_d
					s_cur_d += 1
					if s_cur_d >u s_max then
						s_max := s_cur_d
					end
				end

				addr_stack @t0, frame.l_kind
				t1 = mem64[stack + frame.tmp_k]
				mem8[t0 + s_i] = t1
				addr_stack @t0, frame.l_val
				t1 = mem64[stack + frame.tmp_v]
				mem64[t0 + s_i * 8] = t1

				a0 := s_arg
				invoke parser.node_ptr
				s_arg = mem32[r0 + defs.AstNode.next]
				t0 = mem64[stack + frame.mask]
				t0 <<= 1
				mem64[stack + frame.mask] = t0
				s_i += 1
			end

			// Append callee local variables as kind=3 (frame.e<s_cur_d>)
			addr_stack @a0, frame.scan
			s_prm = mem64[a0 + 8] // n_locs
			s_arg = 0
			while s_arg <u s_prm do
				addr_stack @a0, frame.scan
				a0 += 16
				t1 = mem32[a0 + s_arg * 4]
				addr_stack @t0, frame.l_sym
				mem32[t0 + s_i * 4] = t1:32
				addr_stack @t0, frame.l_kind
				t1 = 3
				mem8[t0 + s_i] = t1
				addr_stack @t0, frame.l_val
				mem64[t0 + s_i * 8] = s_cur_d
				s_cur_d += 1
				if s_cur_d >u s_max then
					s_max := s_cur_d
				end
				s_i += 1
				s_arg += 1
			end

			// Push InlFrame onto stack
			t0 = mem64[state + defs.State.inl_depth]
			t1 := t0
			t1 <<= 8
			s_arg := state
			s_arg += defs.State.inl_frames
			s_arg += t1
			t1 = mem64[stack + frame.fn_id]
			mem64[s_arg + defs.InlFrame.fn_id] = t1
			t1 = 0
			mem64[s_arg + defs.InlFrame.ret_lbl] = t1
			t1 = mem64[stack + frame.mod_sym]
			mem64[s_arg + defs.InlFrame.mod_sym] = t1
			t1 = mem64[stack + frame.orig_mod]
			mem64[s_arg + defs.InlFrame.orig_mod] = t1
			mem64[s_arg + defs.InlFrame.var_cnt] = s_i
			t1 = mem64[stack + frame.is_void]
			mem64[s_arg + defs.InlFrame.is_void] = t1

			a0 = 0
			while a0 <u s_i do
				addr_stack @t0, frame.l_sym
				t1 = mem32[t0 + a0 * 4]
				t0 := s_arg
				t0 += defs.InlFrame.sym
				mem32[t0 + a0 * 4] = t1:32
				addr_stack @t0, frame.l_kind
				t1 = mem8[t0 + a0]
				t0 := s_arg
				t0 += defs.InlFrame.kind
				mem8[t0 + a0] = t1
				addr_stack @t0, frame.l_val
				t1 = mem64[t0 + a0 * 8]
				t0 := s_arg
				t0 += defs.InlFrame.val
				mem64[t0 + a0 * 8] = t1
				a0 += 1
			end

			t0 = mem64[state + defs.State.inl_depth]
			t0 += 1
			mem64[state + defs.State.inl_depth] = t0

			t0 = mem64[stack + frame.mode]
			if t0 == defs.INL_EXPR then
				a0 = mem64[stack + frame.fn_id]
				invoke inl_single_ret_expr
				a0 := r0
				a1 := s_cur_d
				invoke calc_spill_expr
			else
				a0 = mem64[stack + frame.fn_id]
				invoke parser.node_ptr
				a0 = mem32[r0 + defs.AstNode.c]
				a1 := s_cur_d
				invoke calc_spill_stmt
			end
			if r0 >u s_max then
				s_max := r0
			end

			t0 = mem64[state + defs.State.inl_depth]
			t0 -= 1
			mem64[state + defs.State.inl_depth] = t0

			r0 = 1
			r1 := s_max
		.done:
		end
		ret
	end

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
				r0 = REG_SEL_T0
				goto .done
			end
			invoke parser.node_ptr
			kind = mem32[r0 + defs.AstNode.kind]
			if kind ~= defs.NK_IDENT then
				r0 = REG_SEL_T0
				goto .done
			end
			a0 = mem32[r0 + defs.AstNode.d]
			if a0 == 0 then
				r0 = REG_SEL_T0
				goto .done
			end
			s_sym := a0
			invoke lookup_inline_param
			if r0 ~= 0 then
				if r0 == 2 then
					r0 := r1
				else
					r0 = REG_SEL_T0
				end
				goto .done
			end
			a0 := s_sym
			invoke sema.sym_ptr
			s_sym := r0
			kind = mem32[s_sym + defs.Sym.kind]
			if kind ~= defs.SYMK_LOCAL then
				if kind ~= defs.SYMK_PARAM then
					r0 = REG_SEL_T0
					goto .done
				end
			end
			a0 = mem32[s_sym + defs.Sym.slot]
			invoke get_slot_reg
			if r0 >=u GP_SLOT_LIMIT then
				r0 = REG_SEL_T0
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
				addr.near @a0, s_rs_ind
				invoke sys.out_cstr
				a0 := s_reg
				invoke sys.out_u64
				addr.near @a0, s_eq_sp
				invoke sys.out_cstr
			else
				addr.near @a0, s_movi_rs_pfx
				invoke sys.out_cstr
				a0 := s_reg
				invoke sys.out_u64
				addr.near @a0, s_comma_sp
				invoke sys.out_cstr
			end
			a0 := s_val
			invoke sys.out_u64
			invoke sys.out_nl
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
			invoke sema.type_ptr
			s_kind = mem32[r0 + defs.TypeDesc.kind]
			if s_kind == defs.TY_ENUM then
				a0 = mem32[r0 + defs.TypeDesc.count]
				invoke sema.type_ptr
				s_kind = mem32[r0 + defs.TypeDesc.kind]
			end
			s_sz = mem32[r0 + defs.TypeDesc.size]
			if s_kind == defs.TY_UINT then
				match s_sz
				when 1 then
					addr.near @a0, s_rs_ind
					invoke sys.out_cstr
					a0 := s_reg
					invoke sys.out_u64
					addr.near @a0, s_zext8_rs_1
					invoke sys.out_cstr
					a0 := s_reg
					invoke sys.out_u64
					addr.near @a0, s_rparen_nl
					invoke sys.out_cstr
				when 2 then
					addr.near @a0, s_rs_ind
					invoke sys.out_cstr
					a0 := s_reg
					invoke sys.out_u64
					addr.near @a0, s_zext16_rs_1
					invoke sys.out_cstr
					a0 := s_reg
					invoke sys.out_u64
					addr.near @a0, s_rparen_nl
					invoke sys.out_cstr
				when 4 then
					addr.near @a0, s_rs_ind
					invoke sys.out_cstr
					a0 := s_reg
					invoke sys.out_u64
					addr.near @a0, s_zext32_rs_1
					invoke sys.out_cstr
					a0 := s_reg
					invoke sys.out_u64
					addr.near @a0, s_zext32_rs_2
					invoke sys.out_cstr
				end
			elseif s_kind == defs.TY_INT then
				match s_sz
				when 1 then
					addr.near @a0, s_rs_ind
					invoke sys.out_cstr
					a0 := s_reg
					invoke sys.out_u64
					addr.near @a0, s_sext8_rs_1
					invoke sys.out_cstr
					a0 := s_reg
					invoke sys.out_u64
					addr.near @a0, s_rparen_nl
					invoke sys.out_cstr
				when 2 then
					addr.near @a0, s_rs_ind
					invoke sys.out_cstr
					a0 := s_reg
					invoke sys.out_u64
					addr.near @a0, s_sext16_rs_1
					invoke sys.out_cstr
					a0 := s_reg
					invoke sys.out_u64
					addr.near @a0, s_rparen_nl
					invoke sys.out_cstr
				when 4 then
					addr.near @a0, s_rs_ind
					invoke sys.out_cstr
					a0 := s_reg
					invoke sys.out_u64
					addr.near @a0, s_sext32_rs_1
					invoke sys.out_cstr
					a0 := s_reg
					invoke sys.out_u64
					addr.near @a0, s_rparen_nl
					invoke sys.out_cstr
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
			invoke sema.type_ptr
			kind = mem32[r0 + defs.TypeDesc.kind]
			if kind == defs.TY_FLOAT then
				r0 = 0
				goto .done
			end
			a0 := s_rhs
			invoke classify_simple_rhs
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
				if r0 <u GP_SLOT_LIMIT then
					s_src := r0
					if s_src ~= s_dst then
						addr.near @a0, s_rs_ind
						invoke sys.out_cstr
						a0 := s_dst
						invoke sys.out_u64
						addr.near @a0, s_mov_rs_pfx
						invoke sys.out_cstr
						a0 := s_src
						invoke sys.out_u64
						invoke sys.out_nl
					end
				else
					addr.near @a0, s_rs_ind
					invoke sys.out_cstr
					a0 := s_dst
					invoke sys.out_u64
					addr.near @a0, s_ld_arg_l
					invoke sys.out_cstr
					a0 := s_val
					invoke sys.out_u64
					addr.near @a0, s_rbrack_nl
					invoke sys.out_cstr
				end
				r0 = 1
				goto .done
			elseif r0 == 3 then
				s_src := r1
				if s_src ~= s_dst then
					addr.near @a0, s_rs_ind
					invoke sys.out_cstr
					a0 := s_dst
					invoke sys.out_u64
					addr.near @a0, s_mov_rs_pfx
					invoke sys.out_cstr
					a0 := s_src
					invoke sys.out_u64
					invoke sys.out_nl
				end
				r0 = 1
				goto .done
			elseif r0 == 4 then
				s_val := r1
				addr.near @a0, s_rs_ind
				invoke sys.out_cstr
				a0 := s_dst
				invoke sys.out_u64
				addr.near @a0, s_ld_arg_mid
				invoke sys.out_cstr
				a0 := s_val
				invoke sys.out_u64
				addr.near @a0, s_rbrack_nl
				invoke sys.out_cstr
				r0 = 1
				goto .done
			end
			r0 = 0
		.done:
		end
		ret
	end

// is_direct_rs_op(op: arg0) -> ret0 = 1 if compound op can operate directly on r_sD (non-float), else 0
contract is_direct_rs_op
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.ret0, flags
	stack_max 0
	stack_net 0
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
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let s_op @ abi.s0, s_dst @ abi.s1, s_rhs @ abi.s2, s_tid @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_op := a0
			s_dst := a1
			s_rhs := a2
			s_tid := a3

			addr.near @a0, s_rs_ind
			invoke sys.out_cstr
			a0 := s_dst
			invoke sys.out_u64

			match s_op
			when defs.TK_PLUS_EQ then
				addr.near @a0, s_add_eq_sp
			when defs.TK_MINUS_EQ then
				addr.near @a0, s_sub_eq_sp
			when defs.TK_STAR_EQ then
				addr.near @a0, s_mul_eq_sp
			when defs.TK_AMP_EQ then
				addr.near @a0, s_and_eq_sp
			when defs.TK_PIPE_EQ then
				addr.near @a0, s_or_eq_sp
			else
				addr.near @a0, s_xor_eq_sp
			end
			invoke sys.out_cstr

			if s_rhs <u GP_SLOT_LIMIT then
				addr.near @a0, s_rs_pfx
				invoke sys.out_cstr
				a0 := s_rhs
				invoke sys.out_u64
				invoke sys.out_nl
			else
				addr.near @a0, s_t0_nl
				invoke sys.out_cstr
			end

			match s_op
			when defs.TK_PLUS_EQ, defs.TK_MINUS_EQ, defs.TK_STAR_EQ then
				a0 := s_tid
				a1 := s_dst
				invoke normalize_rs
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
                addr.near @a0, s_t0_eq
                invoke sys.out_cstr
            else
                addr.near @a0, s_movi_t0
                invoke sys.out_cstr
            end
            a0 := s_val
            invoke sys.out_u64
            invoke sys.out_nl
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
                addr.near @a0, s_t1_eq
                invoke sys.out_cstr
            else
                addr.near @a0, s_movi_t1
                invoke sys.out_cstr
            end
            a0 := s_val
            invoke sys.out_u64
            invoke sys.out_nl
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
				addr.near @a0, s_t0_mov_rs
				invoke sys.out_cstr
				a0 := s_val
				invoke sys.out_u64
				invoke sys.out_nl
			elseif a0 == 4 then
				addr.near @a0, s_reload_t0_e
				invoke sys.out_cstr
				a0 := s_val
				invoke sys.out_u64
				addr.near @a0, s_rbrack_nl
				invoke sys.out_cstr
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
				addr.near @a0, s_t1_mov_rs
				invoke sys.out_cstr
				a0 := s_val
				invoke sys.out_u64
				invoke sys.out_nl
			elseif a0 == 4 then
				addr.near @a0, s_reload_t1_e
				invoke sys.out_cstr
				a0 := s_val
				invoke sys.out_u64
				addr.near @a0, s_rbrack_nl
				invoke sys.out_cstr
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
			invoke sema.type_ptr
			s_td := r0
			kind = mem32[s_td + defs.TypeDesc.kind]
			if kind == defs.TY_ENUM then
				a0 = mem32[s_td + defs.TypeDesc.count]
				invoke sema.type_ptr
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
            invoke sema.type_ptr
            s_kind = mem32[r0 + defs.TypeDesc.kind]
            if s_kind == defs.TY_ENUM then
                a0 = mem32[r0 + defs.TypeDesc.count]
                invoke sema.type_ptr
                s_kind = mem32[r0 + defs.TypeDesc.kind]
            end
            s_sz = mem32[r0 + defs.TypeDesc.size]
            if s_kind == defs.TY_UINT then
                match s_sz
                when 1 then
                    addr.near @a0, s_zext8_t0
                    invoke sys.out_cstr
                when 2 then
                    addr.near @a0, s_zext16_t0
                    invoke sys.out_cstr
                when 4 then
                    addr.near @a0, s_zext32_t0
                    invoke sys.out_cstr
                end
            elseif s_kind == defs.TY_INT then
                match s_sz
                when 1 then
                    addr.near @a0, s_sext8_t0
                    invoke sys.out_cstr
                when 2 then
                    addr.near @a0, s_sext16_t0
                    invoke sys.out_cstr
                when 4 then
                    addr.near @a0, s_sext32_t0
                    invoke sys.out_cstr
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
            invoke sema.type_ptr
            s_kind = mem32[r0 + defs.TypeDesc.kind]
            if s_kind == defs.TY_ENUM then
                a0 = mem32[r0 + defs.TypeDesc.count]
                invoke sema.type_ptr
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
                    addr.near @a0, s_ld_s8
                when 2 then
                    addr.near @a0, s_ld_s16
                when 4 then
                    addr.near @a0, s_ld_s32
                else
                    addr.near @a0, s_ld_64
                end
                invoke sys.out_cstr
            else
                match s_sz
                when 1 then
                    addr.near @a0, s_ld_u8
                when 2 then
                    addr.near @a0, s_ld_u16
                when 4 then
                    addr.near @a0, s_ld_u32
                else
                    addr.near @a0, s_ld_64
                end
                invoke sys.out_cstr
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
            invoke sema.type_ptr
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
                        addr.near @a0, s_cp_ld64
                        invoke sys.out_cstr
                        if s_off ~= 0 then
                            addr.near @a0, s_plus_sp
                            invoke sys.out_cstr
                            a0 := s_off
                            invoke sys.out_u64
                        end
                        addr.near @a0, s_rbrack_nl
                        invoke sys.out_cstr
                        addr.near @a0, s_cp_st64
                        invoke sys.out_cstr
                        if s_off ~= 0 then
                            addr.near @a0, s_plus_sp
                            invoke sys.out_cstr
                            a0 := s_off
                            invoke sys.out_u64
                        end
                        addr.near @a0, s_cp_eq_a0
                        invoke sys.out_cstr
                        s_off += 8
                    elseif tmp >=u 4 then
                        addr.near @a0, s_cp_ld32
                        invoke sys.out_cstr
                        if s_off ~= 0 then
                            addr.near @a0, s_plus_sp
                            invoke sys.out_cstr
                            a0 := s_off
                            invoke sys.out_u64
                        end
                        addr.near @a0, s_rbrack_nl
                        invoke sys.out_cstr
                        addr.near @a0, s_cp_st32
                        invoke sys.out_cstr
                        if s_off ~= 0 then
                            addr.near @a0, s_plus_sp
                            invoke sys.out_cstr
                            a0 := s_off
                            invoke sys.out_u64
                        end
                        addr.near @a0, s_cp_eq_a0
                        invoke sys.out_cstr
                        s_off += 4
                    elseif tmp >=u 2 then
                        addr.near @a0, s_cp_ld16
                        invoke sys.out_cstr
                        if s_off ~= 0 then
                            addr.near @a0, s_plus_sp
                            invoke sys.out_cstr
                            a0 := s_off
                            invoke sys.out_u64
                        end
                        addr.near @a0, s_rbrack_nl
                        invoke sys.out_cstr
                        addr.near @a0, s_cp_st16
                        invoke sys.out_cstr
                        if s_off ~= 0 then
                            addr.near @a0, s_plus_sp
                            invoke sys.out_cstr
                            a0 := s_off
                            invoke sys.out_u64
                        end
                        addr.near @a0, s_cp_eq_a0
                        invoke sys.out_cstr
                        s_off += 2
                    else
                        addr.near @a0, s_cp_ld8
                        invoke sys.out_cstr
                        if s_off ~= 0 then
                            addr.near @a0, s_plus_sp
                            invoke sys.out_cstr
                            a0 := s_off
                            invoke sys.out_u64
                        end
                        addr.near @a0, s_rbrack_nl
                        invoke sys.out_cstr
                        addr.near @a0, s_cp_st8
                        invoke sys.out_cstr
                        if s_off ~= 0 then
                            addr.near @a0, s_plus_sp
                            invoke sys.out_cstr
                            a0 := s_off
                            invoke sys.out_u64
                        end
                        addr.near @a0, s_cp_eq_a0
                        invoke sys.out_cstr
                        s_off += 1
                    end
                end
            else
                // Inline 8-byte copy loop for large aggregates (> 64 bytes)
                invoke alloc_lbl
                s_lbl := r0
                movi @tmp2, 65535
                if s_sz <=u tmp2 then
                    addr.near @a0, s_a1_eq
                else
                    addr.near @a0, s_movi_a1
                end
                invoke sys.out_cstr
                a0 := s_sz
                invoke sys.out_u64
                invoke sys.out_nl
                addr.near @a0, s_lbl_def
                invoke sys.out_cstr
                a0 := s_lbl
                invoke sys.out_u64
                addr.near @a0, s_colon_nl
                invoke sys.out_cstr
                addr.near @a0, s_cloop_body
                invoke sys.out_cstr
                a0 := s_lbl
                invoke sys.out_u64
                invoke sys.out_nl
                addr.near @a0, s_end_nl
                invoke sys.out_cstr
                // Constant-offset tail (0..6 bytes) if s_sz & 7 ~= 0
                s_off = 0
                tmp := s_sz
                tmp &= 4
                if tmp ~= 0 then
                    addr.near @a0, s_cp_ld32
                    invoke sys.out_cstr
                    addr.near @a0, s_rbrack_nl
                    invoke sys.out_cstr
                    addr.near @a0, s_cp_st32
                    invoke sys.out_cstr
                    addr.near @a0, s_cp_eq_a0
                    invoke sys.out_cstr
                    s_off += 4
                end
                tmp := s_sz
                tmp &= 2
                if tmp ~= 0 then
                    addr.near @a0, s_cp_ld16
                    invoke sys.out_cstr
                    if s_off ~= 0 then
                        addr.near @a0, s_plus_sp
                        invoke sys.out_cstr
                        a0 := s_off
                        invoke sys.out_u64
                    end
                    addr.near @a0, s_rbrack_nl
                    invoke sys.out_cstr
                    addr.near @a0, s_cp_st16
                    invoke sys.out_cstr
                    if s_off ~= 0 then
                        addr.near @a0, s_plus_sp
                        invoke sys.out_cstr
                        a0 := s_off
                        invoke sys.out_u64
                    end
                    addr.near @a0, s_cp_eq_a0
                    invoke sys.out_cstr
                    s_off += 2
                end
                tmp := s_sz
                tmp &= 1
                if tmp ~= 0 then
                    addr.near @a0, s_cp_ld8
                    invoke sys.out_cstr
                    if s_off ~= 0 then
                        addr.near @a0, s_plus_sp
                        invoke sys.out_cstr
                        a0 := s_off
                        invoke sys.out_u64
                    end
                    addr.near @a0, s_rbrack_nl
                    invoke sys.out_cstr
                    addr.near @a0, s_cp_st8
                    invoke sys.out_cstr
                    if s_off ~= 0 then
                        addr.near @a0, s_plus_sp
                        invoke sys.out_cstr
                        a0 := s_off
                        invoke sys.out_u64
                    end
                    addr.near @a0, s_cp_eq_a0
                    invoke sys.out_cstr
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
            invoke sema.type_ptr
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
                addr.near @a0, s_st_8
            when 2 then
                addr.near @a0, s_st_16
            when 4 then
                addr.near @a0, s_st_32
            else
                addr.near @a0, s_st_64
            end
            invoke sys.out_cstr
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
        t1 = 4095
        t1 *= ab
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
            invoke sema.type_ptr
            kind = mem32[r0 + defs.TypeDesc.kind]
            if kind == defs.TY_ENUM then
                a0 = mem32[r0 + defs.TypeDesc.count]
                invoke sema.type_ptr
                kind = mem32[r0 + defs.TypeDesc.kind]
            end
            if kind == defs.TY_STRUCT then
                r0 = 0
            elseif kind == defs.TY_ARRAY then
                r0 = 0
            elseif kind == defs.TY_VEC then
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
                r0 = REG_SEL_T0
                goto .done
            end
            s_tid = mem32[r0 + defs.AstNode.type_id]
            a0 = mem32[r0 + defs.AstNode.d]
            if a0 == 0 then
                r0 = REG_SEL_T0
                goto .done
            end
            s_sym := a0
            invoke lookup_inline_param
            if r0 ~= 0 then
                if r0 == 2 then
                    s_sym := r1
                    a0 := s_tid
                    invoke sema.type_ptr
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    if kind == defs.TY_PTR then
                        r0 := s_sym
                        goto .done
                    elseif kind == defs.TY_CONST_PTR then
                        r0 := s_sym
                        goto .done
                    end
                end
                r0 = REG_SEL_T0
                goto .done
            end
            a0 := s_sym
            invoke sema.sym_ptr
            s_sym := r0
            kind = mem32[s_sym + defs.Sym.kind]
            if kind ~= defs.SYMK_LOCAL then
                if kind ~= defs.SYMK_PARAM then
                    r0 = REG_SEL_T0
                    goto .done
                end
            end
            a0 = mem32[s_sym + defs.Sym.type_id]
            invoke sema.type_ptr
            kind = mem32[r0 + defs.TypeDesc.kind]
            if kind ~= defs.TY_PTR then
                if kind ~= defs.TY_CONST_PTR then
                    r0 = REG_SEL_T0
                    goto .done
                end
            end
            a0 = mem32[s_sym + defs.Sym.slot]
            invoke get_slot_reg
            if r0 >=u GP_SLOT_LIMIT then
                r0 = REG_SEL_T0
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
            invoke sema.type_ptr
            s_kind = mem32[r0 + defs.TypeDesc.kind]
            if s_kind == defs.TY_ENUM then
                a0 = mem32[r0 + defs.TypeDesc.count]
                invoke sema.type_ptr
                s_kind = mem32[r0 + defs.TypeDesc.kind]
            end
            s_sz = mem32[r0 + defs.TypeDesc.size]
            if s_kind == defs.TY_INT then
                match s_sz
                when 1 then
                    addr.near @a0, s_ld_pfx_s8
                when 2 then
                    addr.near @a0, s_ld_pfx_s16
                when 4 then
                    addr.near @a0, s_ld_pfx_s32
                else
                    addr.near @a0, s_ld_pfx_64
                end
            else
                match s_sz
                when 1 then
                    addr.near @a0, s_ld_pfx_u8
                when 2 then
                    addr.near @a0, s_ld_pfx_u16
                when 4 then
                    addr.near @a0, s_ld_pfx_u32
                else
                    addr.near @a0, s_ld_pfx_64
                end
            end
            invoke sys.out_cstr
            if s_reg <u GP_SLOT_LIMIT then
                addr.near @a0, s_rs_pfx
                invoke sys.out_cstr
                a0 := s_reg
                invoke sys.out_u64
            else
                addr.near @a0, s_t0_name
                invoke sys.out_cstr
            end
            if s_disp ~= 0 then
                addr.near @a0, s_plus_sp
                invoke sys.out_cstr
                a0 := s_disp
                invoke sys.out_u64
            end
            addr.near @a0, s_rbrack_nl
            invoke sys.out_cstr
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
			invoke sema.type_ptr
			s_kind = mem32[r0 + defs.TypeDesc.kind]
			if s_kind == defs.TY_ENUM then
				a0 = mem32[r0 + defs.TypeDesc.count]
				invoke sema.type_ptr
				s_kind = mem32[r0 + defs.TypeDesc.kind]
			end
			s_sz = mem32[r0 + defs.TypeDesc.size]
			if s_kind == defs.TY_INT then
				match s_sz
				when 1 then
					addr.near @a0, s_ld_t1_pfx_s8
				when 2 then
					addr.near @a0, s_ld_t1_pfx_s16
				when 4 then
					addr.near @a0, s_ld_t1_pfx_s32
				else
					addr.near @a0, s_ld_t1_pfx_64
				end
			else
				match s_sz
				when 1 then
					addr.near @a0, s_ld_t1_pfx_u8
				when 2 then
					addr.near @a0, s_ld_t1_pfx_u16
				when 4 then
					addr.near @a0, s_ld_t1_pfx_u32
				else
					addr.near @a0, s_ld_t1_pfx_64
				end
			end
			invoke sys.out_cstr
			if s_reg <u GP_SLOT_LIMIT then
				addr.near @a0, s_rs_pfx
				invoke sys.out_cstr
				a0 := s_reg
				invoke sys.out_u64
			else
				addr.near @a0, s_t0_name
				invoke sys.out_cstr
			end
			if s_disp ~= 0 then
				addr.near @a0, s_plus_sp
				invoke sys.out_cstr
				a0 := s_disp
				invoke sys.out_u64
			end
			addr.near @a0, s_rbrack_nl
			invoke sys.out_cstr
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
            invoke sema.type_ptr
            sz = mem32[r0 + defs.TypeDesc.size]
            match sz
            when 1 then
                addr.near @a0, s_st_pfx_8
            when 2 then
                addr.near @a0, s_st_pfx_16
            when 4 then
                addr.near @a0, s_st_pfx_32
            else
                addr.near @a0, s_st_pfx_64
            end
            invoke sys.out_cstr
            a0 := s_reg
            invoke sys.out_u64
            if s_disp ~= 0 then
                addr.near @a0, s_plus_sp
                invoke sys.out_cstr
                a0 := s_disp
                invoke sys.out_u64
            end
            addr.near @a0, s_spill_e_end
            invoke sys.out_cstr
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
                r0 = REG_SEL_T0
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
                    if r0 <u GP_SLOT_LIMIT then
                        r1 := s_disp
                        goto .done
                    end
                end
            elseif kind == defs.NK_INDEX then
                a0 = mem32[s_lhs + defs.AstNode.b]
                invoke classify_simple_rhs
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
                            if r0 <u GP_SLOT_LIMIT then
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
                    if r0 <u GP_SLOT_LIMIT then
                        r1 = 0
                        goto .done
                    end
                end
            end
        .fail:
            r0 = REG_SEL_T0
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
            if s_reg <u GP_SLOT_LIMIT then
                addr.near @a0, s_rs_pfx
                invoke sys.out_cstr
                a0 := s_reg
                invoke sys.out_u64
            elseif s_reg == REG_SEL_T0 then
                addr.near @a0, s_t0_name
                invoke sys.out_cstr
            else
                addr.near @a0, s_t1_name
                invoke sys.out_cstr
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
            invoke sema.type_ptr
            s_kind = mem32[r0 + defs.TypeDesc.kind]
            if s_kind == defs.TY_ENUM then
                a0 = mem32[r0 + defs.TypeDesc.count]
                invoke sema.type_ptr
                s_kind = mem32[r0 + defs.TypeDesc.kind]
            end
            s_sz = mem32[r0 + defs.TypeDesc.size]
            if s_kind == defs.TY_INT then
                match s_sz
                when 1 then
                    addr.near @a0, s_ld_pfx_s8
                when 2 then
                    addr.near @a0, s_ld_pfx_s16
                when 4 then
                    addr.near @a0, s_ld_pfx_s32
                else
                    addr.near @a0, s_ld_pfx_64
                end
            else
                match s_sz
                when 1 then
                    addr.near @a0, s_ld_pfx_u8
                when 2 then
                    addr.near @a0, s_ld_pfx_u16
                when 4 then
                    addr.near @a0, s_ld_pfx_u32
                else
                    addr.near @a0, s_ld_pfx_64
                end
            end
            invoke sys.out_cstr
            a0 := s_base
            invoke emit_reg_name
            addr.near @a0, s_plus_sp
            invoke sys.out_cstr
            a0 := s_idx
            invoke emit_reg_name
            if s_sz >u 1 then
                addr.near @a0, s_mul_sp
                invoke sys.out_cstr
                a0 := s_sz
                invoke sys.out_u64
            end
            addr.near @a0, s_rbrack_nl
            invoke sys.out_cstr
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
            invoke sema.type_ptr
            s_sz = mem32[r0 + defs.TypeDesc.size]
            match s_sz
            when 1 then
                addr.near @a0, s_st_mem_8
            when 2 then
                addr.near @a0, s_st_mem_16
            when 4 then
                addr.near @a0, s_st_mem_32
            else
                addr.near @a0, s_st_mem_64
            end
            invoke sys.out_cstr
            a0 := s_base
            invoke emit_reg_name
            addr.near @a0, s_plus_sp
            invoke sys.out_cstr
            a0 := s_idx
            invoke emit_reg_name
            if s_sz >u 1 then
                addr.near @a0, s_mul_sp
                invoke sys.out_cstr
                a0 := s_sz
                invoke sys.out_u64
            end
            addr.near @a0, s_spill_e_end
            invoke sys.out_cstr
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
            invoke lookup_inline_param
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
            invoke sema.type_ptr
            t0 = mem32[r0 + defs.TypeDesc.kind]
            if t0 == defs.TY_PTR then
                goto .chk_ptr
            elseif t0 == defs.TY_CONST_PTR then
            .chk_ptr:
                a0 := s_slot
                invoke get_slot_reg
                if r0 <u SLOT_STACK_LIM then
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
            invoke sema.type_ptr
            s_kind = mem32[r0 + defs.TypeDesc.kind]
            if s_kind ~= defs.TY_UINT then
                if s_kind ~= defs.TY_INT then
                    goto .no
                end
            end
            s_bits = mem32[r0 + defs.TypeDesc.size]
            s_bits <<= 3
            a0 := s_node
            invoke classify_simple_rhs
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
            invoke sema.type_ptr
            s_td := r0
            s_kind = mem32[s_td + defs.TypeDesc.kind]
            s_sz = mem32[s_td + defs.TypeDesc.size]
            match s_kind
            when defs.TY_ARRAY then
                a0 = mem32[s_td + defs.TypeDesc.elem]
                invoke sapphire_type
                a0 = 91 // '['
                invoke sys.out_ch
                a0 = mem32[s_td + defs.TypeDesc.count]
                invoke sys.out_u64
                a0 = 93 // ']'
                invoke sys.out_ch
            when defs.TY_STRUCT then
                a0 = mem32[s_td + defs.TypeDesc.sym_id]
                invoke sym_name
            when defs.TY_VEC then
                addr.near @a0, s_u32_lbrack
                invoke sys.out_cstr
                a0 = mem32[s_td + defs.TypeDesc.count]
                invoke sys.out_u64
                a0 = 93 // ']'
                invoke sys.out_ch
            when defs.TY_BOOL then
                addr.near @a0, s_ty_u8
                invoke sys.out_cstr
            when defs.TY_PTR, defs.TY_CONST_PTR, defs.TY_FN then
                addr.near @a0, s_ty_u64
                invoke sys.out_cstr
            else
                match s_sz
                when 1 then
                    addr.near @a0, s_ty_u8
                when 2 then
                    addr.near @a0, s_ty_u16
                when 4 then
                    addr.near @a0, s_ty_u32
                else
                    addr.near @a0, s_ty_u64
                end
                invoke sys.out_cstr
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
            if s_kind == defs.TY_BOOL then
                addr.near @a0, s_hty_bool
                invoke sys.out_cstr
            elseif s_kind == defs.TY_PTR then
                a0 = 42 // '*'
                invoke sys.out_ch
                a0 = mem32[s_td + defs.TypeDesc.elem]
                invoke hydro_type
            elseif s_kind == defs.TY_CONST_PTR then
                addr.near @a0, s_hty_cptr
                invoke sys.out_cstr
                a0 = mem32[s_td + defs.TypeDesc.elem]
                invoke hydro_type
            elseif s_kind == defs.TY_ARRAY then
                a0 = 91 // '['
                invoke sys.out_ch
                a0 = mem32[s_td + defs.TypeDesc.count]
                invoke sys.out_u64
                a0 = 93 // ']'
                invoke sys.out_ch
                a0 = mem32[s_td + defs.TypeDesc.elem]
                invoke hydro_type
            elseif s_kind == defs.TY_FN then
                addr.near @a0, s_hty_fn_pfx
                invoke sys.out_cstr
                s_sz = mem32[s_td + defs.TypeDesc.count]
                s_tid = 0
                while s_tid <u s_sz do
                    if s_tid ~= 0 then
                        addr.near @a0, s_comma_sp
                        invoke sys.out_cstr
                    end
                    a0 = mem64[s_td + defs.TypeDesc.name_ptr]
                    a0 = mem32[a0 + s_tid * 4]
                    invoke hydro_type
                    s_tid += 1
                end
                a0 = 41 // ')'
                invoke sys.out_ch
                a0 = mem32[s_td + defs.TypeDesc.elem]
                if a0 ~= defs.TY_ID_VOID then
                    addr.near @a0, s_colon_sp
                    invoke sys.out_cstr
                    a0 = mem32[s_td + defs.TypeDesc.elem]
                    invoke hydro_type
                end
            elseif s_kind == defs.TY_STRUCT then
                goto .named_ty
            elseif s_kind == defs.TY_ENUM then
            .named_ty:
                a0 = mem32[s_td + defs.TypeDesc.sym_id]
                invoke sym_name
            elseif s_kind == defs.TY_VEC then
                match s_tid
                when defs.TY_ID_F32X2 then
                    addr.near @a0, s_hty_f32x2
                when defs.TY_ID_F32X3 then
                    addr.near @a0, s_hty_f32x3
                when defs.TY_ID_F32X4 then
                    addr.near @a0, s_hty_f32x4
                when defs.TY_ID_I32X2 then
                    addr.near @a0, s_hty_i32x2
                when defs.TY_ID_I32X3 then
                    addr.near @a0, s_hty_i32x3
                when defs.TY_ID_I32X4 then
                    addr.near @a0, s_hty_i32x4
                when defs.TY_ID_U32X2 then
                    addr.near @a0, s_hty_u32x2
                when defs.TY_ID_U32X3 then
                    addr.near @a0, s_hty_u32x3
                else
                    addr.near @a0, s_hty_u32x4
                end
                invoke sys.out_cstr
            elseif s_kind == defs.TY_FLOAT then
                if s_sz == 4 then
                    addr.near @a0, s_hty_f32
                else
                    addr.near @a0, s_hty_f64
                end
                invoke sys.out_cstr
            elseif s_kind == defs.TY_INT then
                if s_tid == defs.TY_ID_ISIZE then
                    addr.near @a0, s_hty_isize
                elseif s_sz == 1 then
                    addr.near @a0, s_hty_i8
                elseif s_sz == 2 then
                    addr.near @a0, s_hty_i16
                elseif s_sz == 4 then
                    addr.near @a0, s_hty_i32
                else
                    addr.near @a0, s_hty_i64
                end
                invoke sys.out_cstr
            else
                if s_tid == defs.TY_ID_USIZE then
                    addr.near @a0, s_hty_usize
                elseif s_sz == 1 then
                    addr.near @a0, s_ty_u8
                elseif s_sz == 2 then
                    addr.near @a0, s_ty_u16
                elseif s_sz == 4 then
                    addr.near @a0, s_ty_u32
                else
                    addr.near @a0, s_ty_u64
                end
                invoke sys.out_cstr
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
            invoke sema.type_ptr
            s_td := r0
            s_kind = mem32[s_td + defs.TypeDesc.kind]
            if s_kind == defs.TY_PTR then
                a0 = 42 // '*'
                invoke sys.out_ch
                a0 = mem32[s_td + defs.TypeDesc.elem]
                invoke hydro_type_nospace
            elseif s_kind == defs.TY_CONST_PTR then
                addr.near @a0, s_hty_cptr_ns
                invoke sys.out_cstr
                a0 = mem32[s_td + defs.TypeDesc.elem]
                invoke hydro_type_nospace
            elseif s_kind == defs.TY_ARRAY then
                a0 = 91 // '['
                invoke sys.out_ch
                a0 = mem32[s_td + defs.TypeDesc.count]
                invoke sys.out_u64
                a0 = 93 // ']'
                invoke sys.out_ch
                a0 = mem32[s_td + defs.TypeDesc.elem]
                invoke hydro_type_nospace
            elseif s_kind == defs.TY_FN then
                addr.near @a0, s_hty_fn_pfx
                invoke sys.out_cstr
                s_kind = mem32[s_td + defs.TypeDesc.count]
                s_tid = 0
                while s_tid <u s_kind do
                    if s_tid ~= 0 then
                        a0 = 44 // ','
                        invoke sys.out_ch
                    end
                    a0 = mem64[s_td + defs.TypeDesc.name_ptr]
                    a0 = mem32[a0 + s_tid * 4]
                    invoke hydro_type_nospace
                    s_tid += 1
                end
                a0 = 41 // ')'
                invoke sys.out_ch
                a0 = mem32[s_td + defs.TypeDesc.elem]
                if a0 ~= defs.TY_ID_VOID then
                    a0 = 58 // ':'
                    invoke sys.out_ch
                    a0 = mem32[s_td + defs.TypeDesc.elem]
                    invoke hydro_type_nospace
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
                addr.near @a0, s_at_loc_ind
            else
                addr.near @a0, s_at_loc
            end
            invoke sys.out_cstr
            a0 = mem64[state + defs.State.src_base_ptr]
            if a0 == 0 then
                a0 = mem64[state + defs.State.src_path]
                invoke src_basename
                a0 := r0
            end
            invoke sys.out_cstr
            a0 = ':'
            invoke sys.out_ch
            a0 := s_line
            invoke sys.out_u64
            invoke sys.out_nl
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
                a0 = mem32[tmp + SlotInfo.sym_id]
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
                tmp = mem32[tmp2 + SlotInfo.size]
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
                a0 = mem32[tmp2 + SlotInfo.reg]
                if a0 <u GP_CALLEE_CNT then
                    // Promoted to abi.sK
                    tmp |= 4
                    mem64[stack + frame.flg] = tmp
                    tmp = 1
                    mem64[stack + frame.lkind] = tmp
                    mem64[stack + frame.rslot] = a0
                    tmp = 0
                    mem64[stack + frame.foff] = tmp
                elseif a0 <u GP_SLOT_LIMIT then
                    // Promoted to volatile GP arg reg (reg 5..10 -> arg index 0..5)
                    tmp |= 4
                    mem64[stack + frame.flg] = tmp
                    tmp = 2
                    mem64[stack + frame.lkind] = tmp
                    a0 -= GP_VOL_BASE
                    mem64[stack + frame.rslot] = a0
                    tmp = 0
                    mem64[stack + frame.foff] = tmp
                elseif a0 <u SLOT_STACK_LIM then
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
                    tmp = mem32[tmp2 + SlotInfo.frame_off]
                    mem64[stack + frame.foff] = tmp
                end

                // Emit `// @hydro-local <fn> <name> <type> <file> <line> <loc_kind> <reg_or_slot> <frame_off> <byte_size> <flags>\n`
                addr.near @a0, s_at_hlocal
                invoke sys.out_cstr
                a0 := s_fn
                invoke sym_name
                a0 = ' '
                invoke sys.out_ch
                a0 = mem64[s_sym + defs.Sym.name_ptr]
                a1 = mem64[s_sym + defs.Sym.name_len]
                invoke sys.out_bytes
                a0 = ' '
                invoke sys.out_ch
                a0 = mem32[s_sym + defs.Sym.type_id]
                invoke hydro_type_nospace
                a0 = ' '
                invoke sys.out_ch
                a0 = mem64[state + defs.State.src_base_ptr]
                if a0 == 0 then
                    a0 = mem64[state + defs.State.src_path]
                    invoke src_basename
                    a0 := r0
                end
                invoke sys.out_cstr
                a0 = ' '
                invoke sys.out_ch
                a0 = mem64[stack + frame.dline]
                invoke sys.out_u64
                a0 = ' '
                invoke sys.out_ch
                a0 = mem64[stack + frame.lkind]
                invoke sys.out_u64
                a0 = ' '
                invoke sys.out_ch
                a0 = mem64[stack + frame.rslot]
                invoke sys.out_u64
                a0 = ' '
                invoke sys.out_ch
                a0 = mem64[stack + frame.foff]
                invoke sys.out_u64
                a0 = ' '
                invoke sys.out_ch
                a0 = mem64[stack + frame.bsz]
                invoke sys.out_u64
                a0 = ' '
                invoke sys.out_ch
                a0 = mem64[stack + frame.flg]
                invoke sys.out_u64
                invoke sys.out_nl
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
            invoke sema.type_ptr
            kind = mem32[r0 + defs.TypeDesc.kind]
            if kind == defs.TY_ENUM then
                a0 = mem32[r0 + defs.TypeDesc.count]
                invoke sema.type_ptr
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
                addr.near @a0, s_t0_shl
                invoke sys.out_cstr
                a0 := s_amt
                invoke sys.out_u64
                invoke sys.out_nl
                a0 := s_tid
                invoke normalize_t0
            else
                if s_kind == defs.TY_INT then
                    addr.near @a0, s_t0_sar
                else
                    addr.near @a0, s_t0_shr
                end
                invoke sys.out_cstr
                a0 := s_amt
                invoke sys.out_u64
                invoke sys.out_nl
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
            if s_shr ~= 0 then
                a0 := s_tid
                invoke normalize_t0
            end

            a0 := s_tid
            invoke sema.type_ptr
            kind = mem32[r0 + defs.TypeDesc.kind]
            if kind == defs.TY_ENUM then
                a0 = mem32[r0 + defs.TypeDesc.count]
                invoke sema.type_ptr
                kind = mem32[r0 + defs.TypeDesc.kind]
            end
            sz = mem32[r0 + defs.TypeDesc.size]
            s_stage := sz
            s_opstr := kind

            if s_stage == 1 then
                addr.near @a0, s_t1_and_7
                invoke sys.out_cstr
            elseif s_stage == 2 then
                addr.near @a0, s_t1_and_15
                invoke sys.out_cstr
            end

            if s_stage == 8 then
                if s_shr == 0 then
                    addr.near @a0, s_vsh_shl64
                elseif s_opstr == defs.TY_INT then
                    addr.near @a0, s_vsh_sar64
                else
                    addr.near @a0, s_vsh_shr64
                end
                invoke sys.out_cstr
            else
                if s_shr == 0 then
                    addr.near @a0, s_vsh_shl32
                    invoke sys.out_cstr
                elseif s_opstr == defs.TY_INT then
                    if s_stage == 4 then
                        addr.near @a0, s_t1_and_31
                        invoke sys.out_cstr
                    end
                    addr.near @a0, s_vsh_sar64
                    invoke sys.out_cstr
                else
                    addr.near @a0, s_vsh_shr32
                    invoke sys.out_cstr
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
			mem32[s_ent + SlotInfo.sym_id] = tmp

			a0 = mem32[s_sym + defs.Sym.type_id]
			invoke sema.type_ptr
			tmp = mem32[r0 + defs.TypeDesc.size]
			mem32[s_ent + SlotInfo.size] = tmp

			tmp2 = mem32[r0 + defs.TypeDesc.kind]
			if tmp2 == defs.TY_STRUCT then
				tmp2 = mem32[s_ent + SlotInfo.flags]
				tmp2 |= SLOT_FLG_NONSCALAR
				mem32[s_ent + SlotInfo.flags] = tmp2
			elseif tmp2 == defs.TY_ARRAY then
				tmp2 = mem32[s_ent + SlotInfo.flags]
				tmp2 |= SLOT_FLG_NONSCALAR
				mem32[s_ent + SlotInfo.flags] = tmp2
			elseif tmp2 == defs.TY_VEC then
				tmp2 = mem32[s_ent + SlotInfo.flags]
				tmp2 |= SLOT_FLG_NONSCALAR
				mem32[s_ent + SlotInfo.flags] = tmp2
			elseif tmp >u 8 then
				tmp2 = mem32[s_ent + SlotInfo.flags]
				tmp2 |= SLOT_FLG_NONSCALAR
				mem32[s_ent + SlotInfo.flags] = tmp2
			elseif tmp == 0 then
				tmp2 = mem32[s_ent + SlotInfo.flags]
				tmp2 |= SLOT_FLG_NONSCALAR
				mem32[s_ent + SlotInfo.flags] = tmp2
			elseif tmp2 == defs.TY_FLOAT then
				tmp2 = mem32[s_ent + SlotInfo.flags]
				tmp2 |= SLOT_FLG_FLOAT
				mem32[s_ent + SlotInfo.flags] = tmp2
			end

			tmp = mem32[s_sym + defs.Sym.flags]
			tmp &= defs.SFLG_ADDR_TAKEN
			if tmp ~= 0 then
				tmp2 = mem32[s_ent + SlotInfo.flags]
				tmp2 |= SLOT_FLG_ADDR
				mem32[s_ent + SlotInfo.flags] = tmp2
			end

			tmp = mem32[s_ent + SlotInfo.score]
			tmp += s_w
			movi @tmp2, 0x7fffffff
			if tmp >u tmp2 then
				tmp := tmp2
			end
			mem32[s_ent + SlotInfo.score] = tmp
		.done:
			r0 := s_ent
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
                            tmp = mem32[tmp2 + SlotInfo.flags]
                            tmp |= SLOT_FLG_ADDR
                            mem32[tmp2 + SlotInfo.flags] = tmp
                        end
                    elseif tmp == defs.SYMK_PARAM then
                        tmp2 = mem32[r0 + defs.Sym.slot]
                        if tmp2 <u s_cap then
                            tmp2 <<= 5
                            tmp2 += s_tbl
                            tmp = mem32[tmp2 + SlotInfo.flags]
                            tmp |= SLOT_FLG_ADDR
                            mem32[tmp2 + SlotInfo.flags] = tmp
                        end
                    end
                end
            elseif tmp == defs.NK_FIELD then
                s_base = mem32[s_np + defs.AstNode.a]
                if s_base ~= 0 then
                    a0 := s_base
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    invoke sema.type_ptr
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
                    invoke sema.type_ptr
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
					tmp = mem64[a1 + SlotCtx.tick]
					tmp += 1
					mem64[a1 + SlotCtx.tick] = tmp
					mem32[r0 + SlotInfo.first_pos] = tmp
					mem32[r0 + SlotInfo.last_pos] = tmp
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
				s_cur = mem64[a1 + SlotCtx.tick]
				s_cur += 1
				mem64[a1 + SlotCtx.tick] = s_cur
				a0 = mem32[s_np + defs.AstNode.d]
				if a0 ~= 0 then
					a1 := s_tbl
					a2 := s_cap
					a3 := s_w
					invoke record_slot_decl
					if r0 ~= 0 then
						mem32[r0 + SlotInfo.first_pos] = s_cur
						mem32[r0 + SlotInfo.last_pos] = s_cur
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
							mem32[r0 + SlotInfo.first_pos] = s_cur
							mem32[r0 + SlotInfo.last_pos] = s_cur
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
				tmp = mem64[a1 + SlotCtx.tick]
				tmp += 1
				mem64[a1 + SlotCtx.tick] = tmp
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
				s_cur = mem64[a1 + SlotCtx.tick]
				s_cur += 1
				mem64[a1 + SlotCtx.tick] = s_cur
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
				tmp = mem64[a1 + SlotCtx.tick]
				tmp += 1
				mem64[a1 + SlotCtx.tick] = tmp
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
						tmp = mem64[a1 + SlotCtx.tick]
						tmp += 1
						mem64[a1 + SlotCtx.tick] = tmp
						mem32[r0 + SlotInfo.first_pos] = tmp
						mem32[r0 + SlotInfo.last_pos] = tmp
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
				s_cur = mem64[a1 + SlotCtx.tick]
				s_cur += 1
				mem64[a1 + SlotCtx.tick] = s_cur
				a0 = mem64[stack + frame.for_ent]
				if a0 ~= 0 then
					tmp = mem32[a0 + SlotInfo.last_pos]
					if tmp <u s_cur then
						mem32[a0 + SlotInfo.last_pos] = s_cur
					end
				end
			.loop_extend:
				a0 = 0
				a1 = mem64[stack + frame.enter_tick]
				while a0 <u s_cap do
					tmp := a0
					tmp <<= 5
					tmp += s_tbl
					kind = mem32[tmp + SlotInfo.first_pos]
					if kind <u a1 then
						kind = mem32[tmp + SlotInfo.last_pos]
						if kind >=u a1 then
							if kind <u s_cur then
								mem32[tmp + SlotInfo.last_pos] = s_cur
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
				tmp = mem64[a4 + SlotCtx.in_defer]
				tmp += 1
				mem64[a4 + SlotCtx.in_defer] = tmp
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				invoke analyze_slots
				a4 = mem64[stack + frame.ctx]
				tmp = mem64[a4 + SlotCtx.in_defer]
				tmp -= 1
				mem64[a4 + SlotCtx.in_defer] = tmp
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
								kind = mem32[tmp + SlotInfo.flags]
								kind |= SLOT_FLG_ADDR
								mem32[tmp + SlotInfo.flags] = kind
							end
							// Saturating u32 score update
							kind = mem32[tmp + SlotInfo.score]
							kind += s_w
							movi @a0, 0x7fffffff
							if kind >u a0 then
								kind := a0
							end
							mem32[tmp + SlotInfo.score] = kind
							// Advance tick and update [first_pos, last_pos]
							a1 = mem64[stack + frame.ctx]
							a0 = mem64[a1 + SlotCtx.tick]
							a0 += 1
							mem64[a1 + SlotCtx.tick] = a0
							movi @a2, 0xffffffff
							kind = mem32[tmp + SlotInfo.first_pos]
							if kind == a2 then
								mem32[tmp + SlotInfo.first_pos] = a0
							end
							a3 = mem64[a1 + SlotCtx.in_defer]
							if a3 ~= 0 then
								mem32[tmp + SlotInfo.last_pos] = a2
							else
								kind = mem32[tmp + SlotInfo.last_pos]
								if kind <u a0 then
									mem32[tmp + SlotInfo.last_pos] = a0
								end
							end
						end
					end
				end
				goto .done
			end

			if kind == defs.NK_ASM_PORTABLE then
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

			if kind == defs.NK_INDEX then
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
                    invoke sema.type_ptr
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
                invoke lookup_inline_param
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
                invoke sema.type_ptr
                s_kind = mem32[r0 + defs.TypeDesc.kind]
                if s_kind == defs.TY_ENUM then
                    a0 = mem32[r0 + defs.TypeDesc.count]
                    invoke sema.type_ptr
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
                invoke sema.type_ptr
                s_kind = mem32[r0 + defs.TypeDesc.kind]
                if s_kind == defs.TY_ENUM then
                    a0 = mem32[r0 + defs.TypeDesc.count]
                    invoke sema.type_ptr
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
                invoke sema.type_ptr
                kind = mem32[r0 + defs.TypeDesc.kind]
                if kind == defs.TY_ENUM then
                    a0 = mem32[r0 + defs.TypeDesc.count]
                    invoke sema.type_ptr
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
                invoke sema.type_ptr
                op = mem32[r0 + defs.TypeDesc.kind]
                if op == defs.TY_ENUM then
                    a0 = mem32[r0 + defs.TypeDesc.count]
                    invoke sema.type_ptr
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
                    invoke sema.type_ptr
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    if kind == defs.TY_ENUM then
                        a0 = mem32[r0 + defs.TypeDesc.count]
                        invoke sema.type_ptr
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
                invoke lookup_inline_param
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
                invoke sema.type_ptr
                kind = mem32[r0 + defs.TypeDesc.kind]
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
			invoke sema.type_ptr
			s_k = mem32[r0 + defs.TypeDesc.kind]
			s_z = mem32[r0 + defs.TypeDesc.size]
			if s_k == defs.TY_ENUM then
				a0 = mem32[r0 + defs.TypeDesc.count]
				invoke sema.type_ptr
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
				invoke sema.type_ptr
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
				invoke sema.type_ptr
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
				invoke slot_is_addr_taken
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
            if kind == defs.NK_INDEX then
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
                invoke sema.type_ptr
                kind = mem32[r0 + defs.TypeDesc.kind]
                a0 := s_aux
                a1 := s_depth
                if kind == defs.TY_PTR then
                    invoke calc_spill_expr
                elseif kind == defs.TY_CONST_PTR then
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
                invoke sema.type_ptr
                kind = mem32[r0 + defs.TypeDesc.kind]
                if kind == defs.TY_PTR then
                    goto .csa_chk_simple_ptr
                elseif kind == defs.TY_CONST_PTR then
                .csa_chk_simple_ptr:
                    a0 := s_aux
                    invoke classify_simple_rhs
                    if r0 ~= 0 then
                        s_max := r0
                        if s_max == 2 then
                            a0 := r1
                            invoke slot_is_addr_taken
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
                invoke is_scalar_mem_type
                if r0 ~= 0 then
                    s_aux = mem32[s_np + defs.AstNode.a]
                    a0 := s_aux
                    invoke get_ptr_reg
                    if r0 <u GP_SLOT_LIMIT then
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_depth
                        invoke calc_spill_expr
                        goto .done
                    end
                    a0 := s_aux
                    invoke get_local_base_slot
                    if r0 ~= 0 then
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_depth
                        invoke calc_spill_expr
                        goto .done
                    end
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke get_ident_reg
                    if r0 <u GP_SLOT_LIMIT then
                        a0 := s_aux
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke sema.type_ptr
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
                    invoke get_pow2_mul_shift
                    if r1 ~= 0 then
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        invoke calc_spill_expr
                        goto .done
                    end
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 = mem32[s_np + defs.AstNode.type_id]
                    invoke get_pow2_mul_shift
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
                    invoke get_const_shift
                    if r1 ~= 0 then
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        invoke calc_spill_expr
                        goto .done
                    end
                end
                if s_aux == defs.OP_SHR then
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke get_const_shift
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
                invoke try_opt2_base_off
                if r0 <u GP_SLOT_LIMIT then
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
                invoke try_calc_spill_inline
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
                while s_aux ~= 0 do
                    kind = mem64[stack + frame.argc]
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
                if kind >=u 5 then
                    // Propagate NFLG_HAS_WIDE_CALL to caller so Win64 reserves outargs 48 even for inlined cold calls
                    a0 = mem64[state + defs.State.cur_fn_node]
                    if a0 ~= 0 then
                        invoke parser.node_ptr
                        op = mem32[r0 + defs.AstNode.flags]
                        movi @a1, defs.NFLG_HAS_WIDE_CALL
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
                        invoke sema.type_ptr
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
                        invoke get_const_shift
                        if r1 ~= 0 then
                            r0 = 0
                            goto .done
                        end
                    elseif op == defs.TK_SHR_EQ then
                        a0 := s_aux2
                        invoke get_const_shift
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
                        invoke try_opt2_base_off
                        if r0 <u GP_SLOT_LIMIT then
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
                            invoke is_scalar_mem_type
                            if r0 ~= 0 then
                                a0 = mem32[s_max + defs.AstNode.a]
                                invoke get_ptr_reg
                                if r0 <u GP_SLOT_LIMIT then
                                    a0 = mem32[s_max + defs.AstNode.b]
                                    invoke get_ident_reg
                                    if r0 <u GP_SLOT_LIMIT then
                                        a0 := s_aux2
                                        a1 := s_depth
                                        invoke calc_spill_expr
                                        goto .done
                                    end
                                    a0 := s_aux2
                                    invoke classify_simple_rhs
                                    if r0 ~= 0 then
                                        a0 = mem32[s_max + defs.AstNode.b]
                                        a1 := s_depth
                                        invoke calc_spill_expr
                                        goto .done
                                    end
                                else
                                    a0 = mem32[s_max + defs.AstNode.a]
                                    invoke get_local_base_slot
                                    if r0 ~= 0 then
                                        if r0 == 1 then
                                            a0 := r1
                                            invoke slot_is_addr_taken
                                            if r0 ~= 0 then
                                                a0 := s_aux2
                                                invoke expr_has_call
                                                if r0 ~= 0 then
                                                    goto .cs_skip_idx_ptr_fast
                                                end
                                            end
                                        end
                                        a0 = mem32[s_max + defs.AstNode.b]
                                        invoke get_ident_reg
                                        if r0 <u GP_SLOT_LIMIT then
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
                        invoke sema.type_ptr
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        if kind ~= defs.TY_FLOAT then
                            a0 := s_aux
                            a1 := s_max
                            invoke try_opt2_base_off
                            if r0 <u GP_SLOT_LIMIT then
                                op = mem32[s_np + defs.AstNode.op]
                                if op == defs.TK_SHL_EQ then
                                    a0 := s_aux2
                                    invoke get_const_shift
                                    if r1 ~= 0 then
                                        r0 = 0
                                        goto .done
                                    end
                                elseif op == defs.TK_SHR_EQ then
                                    a0 := s_aux2
                                    invoke get_const_shift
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
                    invoke is_scalar_mem_type
                    if r0 ~= 0 then
                        a0 := s_aux2
                        invoke classify_simple_rhs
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
                        invoke try_opt2_base_off
                        if r0 <u GP_SLOT_LIMIT then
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
                        invoke get_const_shift
                        if r1 ~= 0 then
                            r0 := s_max
                            goto .done
                        end
                    elseif op == defs.TK_SHR_EQ then
                        a0 := s_aux2
                        invoke get_const_shift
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

            if kind == defs.NK_ASM_PORTABLE then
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
                invoke load_rhs_t1
            else
                // Opt 2: Simple base+off memory RHS (`r_sN.field`, `r_sN[k]`, `r_sN.*`) -> zero spill!
                a0 = mem32[s_np + defs.AstNode.b]
                invoke parser.node_ptr
                s_tid = mem32[r0 + defs.AstNode.type_id]
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_tid
                invoke try_opt2_base_off
                if r0 <u GP_SLOT_LIMIT then
                    s_rk := r0
                    s_rv := r1
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke expr
                    a0 := s_rk
                    a1 := s_rv
                    a2 := s_tid
                    invoke emit_load_base_off_t1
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
                            invoke load_imm_t1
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
                        addr.near @a0, s_t1_mov_t0
                        invoke sys.out_cstr
                        a0 := s_rk
                        a1 := s_rv
                        invoke load_rhs_t0
                        goto .bo_done
                    end
                end
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_depth
                invoke expr
                addr.near @a0, s_spill_e
                invoke sys.out_cstr
                a0 := s_depth
                invoke sys.out_u64
                addr.near @a0, s_spill_e_end
                invoke sys.out_cstr

                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_depth
                a1 += 1
                invoke expr
                addr.near @a0, s_t1_mov_t0
                invoke sys.out_cstr

                addr.near @a0, s_reload_t0_e
                invoke sys.out_cstr
                a0 := s_depth
                invoke sys.out_u64
                addr.near @a0, s_rbrack_nl
                invoke sys.out_cstr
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
                addr.near @a0, s_op_eq
            elseif s_op == defs.OP_NEQ then
                addr.near @a0, s_op_neq
            elseif s_sgn ~= 0 then
                if s_op == defs.OP_LT then
                    addr.near @a0, s_op_lts
                elseif s_op == defs.OP_LE then
                    addr.near @a0, s_op_les
                elseif s_op == defs.OP_GT then
                    addr.near @a0, s_op_gts
                else
                    addr.near @a0, s_op_ges
                end
            else
                if s_op == defs.OP_LT then
                    addr.near @a0, s_op_ltu
                elseif s_op == defs.OP_LE then
                    addr.near @a0, s_op_leu
                elseif s_op == defs.OP_GT then
                    addr.near @a0, s_op_gtu
                else
                    addr.near @a0, s_op_geu
                end
            end
            invoke sys.out_cstr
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
            invoke lookup_inline_param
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
            invoke get_slot_info
            if r0 >=u FP_SLOT_BASE then
                if r0 <u SLOT_STACK_LIM then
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
                invoke get_ptr_reg
                if r0 <u GP_SLOT_LIMIT then
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke get_ident_reg
                    if r0 <u GP_SLOT_LIMIT then
                        r0 = 1
                        goto .done
                    end
                end
            end
            a0 := s_id
            a1 = mem32[s_np + defs.AstNode.type_id]
            invoke try_opt2_base_off
            if r0 <u GP_SLOT_LIMIT then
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
                invoke lookup_inline_param
                if r0 ~= 0 then
                    if r0 == 4 then
                        a0 := r1
                        invoke slot_is_addr_taken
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
                    invoke slot_is_addr_taken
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

// ast_has_raw_asm(node_id: arg0, state) -> ret0 = 1 if subtree contains NK_RAW_ASM or NK_ASM_PORTABLE
contract ast_has_raw_asm
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
ast_has_raw_asm:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        let s_cur @ abi.s0, s_np @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_cur := a0
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_np := r0
                t0 = mem32[s_np + defs.AstNode.kind]
                if t0 == defs.NK_RAW_ASM then
                    r0 = 1
                    goto .done
                elseif t0 == defs.NK_ASM_PORTABLE then
                    r0 = 1
                    goto .done
                elseif t0 == defs.NK_DEFER then
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke ast_has_raw_asm
                    if r0 ~= 0 then
                        goto .done
                    end
                elseif t0 == defs.NK_BLOCK then
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke ast_has_raw_asm
                    if r0 ~= 0 then
                        goto .done
                    end
                elseif t0 == defs.NK_IF then
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke ast_has_raw_asm
                    if r0 ~= 0 then
                        goto .done
                    end
                    a0 = mem32[s_np + defs.AstNode.c]
                    invoke ast_has_raw_asm
                    if r0 ~= 0 then
                        goto .done
                    end
                elseif t0 == defs.NK_WHILE then
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke ast_has_raw_asm
                    if r0 ~= 0 then
                        goto .done
                    end
                elseif t0 == defs.NK_FOR_RANGE then
                    a0 = mem32[s_np + defs.AstNode.c]
                    invoke ast_has_raw_asm
                    if r0 ~= 0 then
                        goto .done
                    end
                elseif t0 == defs.NK_MATCH then
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke ast_has_raw_asm
                    if r0 ~= 0 then
                        goto .done
                    end
                    a0 = mem32[s_np + defs.AstNode.c]
                    invoke ast_has_raw_asm
                    if r0 ~= 0 then
                        goto .done
                    end
                elseif t0 == defs.NK_WHEN_ARM then
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke ast_has_raw_asm
                    if r0 ~= 0 then
                        goto .done
                    end
                elseif t0 == defs.NK_CONST_IF then
                    t0 = mem64[s_np + defs.AstNode.val]
                    if t0 == 1 then
                        a0 = mem32[s_np + defs.AstNode.b]
                        invoke ast_has_raw_asm
                        if r0 ~= 0 then
                            goto .done
                        end
                    elseif t0 == 2 then
                        a0 = mem32[s_np + defs.AstNode.c]
                        invoke ast_has_raw_asm
                        if r0 ~= 0 then
                            goto .done
                        end
                    end
                elseif t0 == defs.NK_CONST_FOR then
                    a0 = mem32[s_np + defs.AstNode.d]
                    invoke ast_has_raw_asm
                    if r0 ~= 0 then
                        goto .done
                    end
                end
                s_cur = mem32[s_np + defs.AstNode.next]
            end
            r0 = 0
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
            invoke sema.type_ptr
            kind = mem32[r0 + defs.TypeDesc.kind]
            if kind == defs.TY_FLOAT then
                r0 = 1
                goto .done
            end
            if kind == defs.TY_ENUM then
                a0 = mem32[r0 + defs.TypeDesc.count]
                invoke sema.type_ptr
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
                        invoke sema.type_ptr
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
                        invoke sema.type_ptr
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
                            invoke sema.type_ptr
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
                            invoke get_const_shift
                            if r1 == 0 then
                                s_mask |= 1
                                s_mask |= 8
                            end
                        end
                    elseif s_op == defs.TK_SHR_EQ then
                        a0 = mem32[s_np + defs.AstNode.b]
                        if a0 ~= 0 then
                            invoke get_const_shift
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
                            invoke get_const_shift
                            if r1 == 0 then
                                s_mask |= 1
                                s_mask |= 8
                            end
                        end
                    elseif s_op == defs.OP_SHR then
                        a0 = mem32[s_np + defs.AstNode.b]
                        if a0 ~= 0 then
                            invoke get_const_shift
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

                elseif s_kind == defs.NK_INDEX then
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
                    addr.near @a0, s_if_a64_fmov
                    invoke sys.out_cstr
                    if s_f32 ~= 0 then
                        a0 = 's'
                    else
                        a0 = 'd'
                    end
                    invoke sys.out_ch
                    a0 := s_dst
                    invoke sys.out_u64
                    if s_f32 ~= 0 then
                        addr.near @a0, s_comma_wzr_nl
                    else
                        addr.near @a0, s_comma_xzr_nl
                    end
                    invoke sys.out_cstr
                    if s_f32 ~= 0 then
                        addr.near @a0, s_elif_x86_xorps
                    else
                        addr.near @a0, s_elif_x86_xorpd
                    end
                    invoke sys.out_cstr
                    addr.near @a0, s_xmm_pfx
                    invoke sys.out_cstr
                    a0 := s_dst
                    invoke sys.out_u64
                    addr.near @a0, s_comma_sp
                    invoke sys.out_cstr
                    addr.near @a0, s_xmm_pfx
                    invoke sys.out_cstr
                    a0 := s_dst
                    invoke sys.out_u64
                    invoke sys.out_nl
                    addr.near @a0, s_end_nl
                    invoke sys.out_cstr
                    goto .done
                end
                a0 := op
                invoke load_imm_t0
                a0 := s_dst
                addr.near @a1, s_at_t0
                a2 := s_f32
                a3 = 1
                invoke emit_fp_gp_xfer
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
                        invoke load_imm_t0
                        a0 := s_dst
                        addr.near @a1, s_at_t0
                        a2 := s_f32
                        a3 = 1
                        invoke emit_fp_gp_xfer
                        goto .done
                    end
                end
                a0 := s_id
                invoke get_ident_fp_reg
                if r0 ~= 0 then
                    a1 := r0
                    a0 := s_dst
                    a2 := s_f32
                    invoke emit_fp_mov
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.d]
                invoke lookup_inline_param
                if r0 ~= 0 then
                    if r0 == 3 then
                        mem64[stack + frame.aux0] = r1
                        addr.near @a0, s_addr_t1_e
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.aux0]
                        invoke sys.out_u64
                        invoke sys.out_nl
                        a0 := s_dst
                        a1 = 0
                        a2 := s_f32
                        a3 = REG_SEL_T1
                        a4 = -1
                        invoke emit_fp_mem
                        goto .done
                    elseif r0 == 4 then
                        mem64[stack + frame.aux0] = r1
                        a0 := r1
                        invoke get_slot_reg
                        if r0 >=u SLOT_STACK_LIM then
                            addr.near @a0, s_addr_t1_l
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.aux0]
                            invoke sys.out_u64
                            invoke sys.out_nl
                            a0 := s_dst
                            a1 = 0
                            a2 := s_f32
                            a3 = REG_SEL_T1
                            a4 = -1
                            invoke emit_fp_mem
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
                    invoke get_slot_reg
                    if r0 >=u SLOT_STACK_LIM then
                        addr.near @a0, s_addr_t1_l
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.aux0]
                        invoke sys.out_u64
                        invoke sys.out_nl
                        a0 := s_dst
                        a1 = 0
                        a2 := s_f32
                        a3 = REG_SEL_T1
                        a4 = -1
                        invoke emit_fp_mem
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
                        invoke load_imm_t0
                        a0 := s_dst
                        addr.near @a1, s_at_t0
                        a2 := s_f32
                        a3 = 1
                        invoke emit_fp_gp_xfer
                        goto .done
                    end
                end
            end

            // 3. Direct indexed FP load: `depth[idx]` -> `ldr s0, [@base, @idx, lsl #2]` / `movss xmm0, [@base + @idx * 4]`
            if kind == defs.NK_INDEX then
                a0 = mem32[s_np + defs.AstNode.a]
                invoke get_ptr_reg
                if r0 <u GP_SLOT_LIMIT then
                    mem64[stack + frame.aux0] = r0
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke get_ident_reg
                    if r0 <u GP_SLOT_LIMIT then
                        a4 := r0
                        a0 := s_dst
                        a1 = 0
                        a2 := s_f32
                        a3 = mem64[stack + frame.aux0]
                        invoke emit_fp_mem
                        goto .done
                    end
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 := s_depth
                    invoke expr
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    invoke normalize_t0
                    a0 := s_dst
                    a1 = 0
                    a2 := s_f32
                    a3 = mem64[stack + frame.aux0]
                    a4 = REG_SEL_T0
                    invoke emit_fp_mem
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.a]
                invoke get_local_base_slot
                if r0 ~= 0 then
                    mem64[stack + frame.aux0] = r0 // b_kind (1=ptr, 2=arr)
                    mem64[stack + frame.aux1] = r1 // b_slot
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke get_ident_reg
                    if r0 <u GP_SLOT_LIMIT then
                        op := r0
                    else
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_depth
                        invoke expr
                        a0 = mem32[s_np + defs.AstNode.b]
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke normalize_t0
                        op = REG_SEL_T0
                    end
                    kind = mem64[stack + frame.aux0]
                    mem64[stack + frame.aux0] = op // idx_reg
                    a0 = mem64[stack + frame.aux1]
                    if kind == 1 then
                        invoke load_slot_t1
                    else
                        addr.near @a0, s_addr_t1_l
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.aux1]
                        invoke sys.out_u64
                        invoke sys.out_nl
                    end
                    a0 := s_dst
                    a1 = 0
                    a2 := s_f32
                    a3 = REG_SEL_T1
                    a4 = mem64[stack + frame.aux0]
                    invoke emit_fp_mem
                    goto .done
                end
                // Dynamic pointer expression + promoted register index (matches calc_spill_expr .cse_idx_p)
                a0 = mem32[s_np + defs.AstNode.b]
                invoke get_ident_reg
                if r0 <u GP_SLOT_LIMIT then
                    mem64[stack + frame.aux0] = r0
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    invoke sema.type_ptr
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
                        a3 = REG_SEL_T0
                        a4 = mem64[stack + frame.aux0]
                        invoke emit_fp_mem
                        goto .done
                    end
                end
                a0 := s_id
                a1 := s_depth
                invoke addr_expr
                addr.near @a0, s_t1_mov_t0
                invoke sys.out_cstr
                a0 := s_dst
                a1 = 0
                a2 := s_f32
                a3 = REG_SEL_T1
                a4 = -1
                invoke emit_fp_mem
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
                            addr.near @a0, s_fp_fneg_32
                        else
                            addr.near @a0, s_fp_fneg_64
                        end
                        invoke sys.out_cstr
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
                                addr.near @a0, s_fp_fcvt_d2s
                                invoke sys.out_cstr
                            end
                        else
                            if op == defs.TY_ID_F32 then
                                addr.near @a0, s_fp_fcvt_s2d
                                invoke sys.out_cstr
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
                                invoke emit_fp_alu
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
                                invoke emit_fp_alu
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
                                    invoke emit_fp_alu
                                elseif op == defs.OP_MUL then
                                    a0 := op
                                    a1 = 0
                                    a2 = 1
                                    a3 := s_f32
                                    invoke emit_fp_alu
                                elseif op == defs.OP_SUB then
                                    if s_f32 ~= 0 then
                                        addr.near @a0, s_fp_fsub_rev_32
                                    else
                                        addr.near @a0, s_fp_fsub_rev_64
                                    end
                                    invoke sys.out_cstr
                                else
                                    if s_f32 ~= 0 then
                                        addr.near @a0, s_fp_fdiv_rev_32
                                    else
                                        addr.near @a0, s_fp_fdiv_rev_64
                                    end
                                    invoke sys.out_cstr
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
                                    invoke emit_fp_mov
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
                                        invoke emit_fp_alu
                                    elseif op == defs.OP_MUL then
                                        a0 := op
                                        a1 = 0
                                        a2 = mem64[stack + frame.aux0]
                                        a3 := s_f32
                                        invoke emit_fp_alu
                                    else
                                        a0 = 1
                                        a1 = 0
                                        a2 := s_f32
                                        invoke emit_fp_mov
                                        a0 = 0
                                        a1 = mem64[stack + frame.aux0]
                                        a2 := s_f32
                                        invoke emit_fp_mov
                                        a0 = mem64[stack + frame.aux1]
                                        a1 = 0
                                        a2 = 1
                                        a3 := s_f32
                                        invoke emit_fp_alu
                                    end
                                    goto .done
                                end
                            end
                            // General path: spill xmm0/s0/d0 directly to frame.e<depth> via addr_stack @t1 (0 GP bounce!)
                            a0 = mem32[s_np + defs.AstNode.a]
                            a1 := s_depth
                            a2 = 0
                            invoke fp_expr
                            addr.near @a0, s_addr_t1_e
                            invoke sys.out_cstr
                            a0 := s_depth
                            invoke sys.out_u64
                            invoke sys.out_nl
                            a0 = 0
                            a1 = 1
                            a2 := s_f32
                            a3 = REG_SEL_T1
                            a4 = -1
                            invoke emit_fp_mem
                            a0 = mem32[s_np + defs.AstNode.b]
                            a1 := s_depth
                            a1 += 1
                            a2 = 0
                            invoke fp_expr
                            a0 = 1
                            a1 = 0
                            a2 := s_f32
                            invoke emit_fp_mov
                            addr.near @a0, s_addr_t1_e
                            invoke sys.out_cstr
                            a0 := s_depth
                            invoke sys.out_u64
                            invoke sys.out_nl
                            a0 = 0
                            a1 = 0
                            a2 := s_f32
                            a3 = REG_SEL_T1
                            a4 = -1
                            invoke emit_fp_mem
                            a0 = mem64[stack + frame.aux1]
                            a1 = 0
                            a2 = 1
                            a3 := s_f32
                            invoke emit_fp_alu
                            goto .done
                        end
                    end
                end
                goto .fallback
            end

            // 7. Inlined leaf call returning float (INL_EXPR only; INL_STMTS falls through to expr)
            if kind == defs.NK_CALL then
                a0 := s_id
                invoke can_inline_leaf
                if r0 == defs.INL_EXPR then
                    mem64[stack + frame.aux0] = r1
                    a0 := s_id
                    a1 := r1
                    a2 := s_depth
                    invoke bind_inline_args
                    s_depth := r0
                    a0 = mem64[stack + frame.aux0]
                    invoke inl_single_ret_expr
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
            addr.near @a1, s_at_t0
            a2 := s_f32
            a3 = 1
            invoke emit_fp_gp_xfer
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
                    addr.near @a0, s_addr_t1_e
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.depth]
                    invoke sys.out_u64
                    invoke sys.out_nl
                    a0 = 0
                    a1 = 1
                    a2 := s_f32
                    a3 = REG_SEL_T1
                    a4 = -1
                    invoke emit_fp_mem
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 = mem64[stack + frame.depth]
                    a1 += 1
                    a2 = 0
                    invoke fp_expr
                    a0 = 1
                    a1 = 0
                    a2 := s_f32
                    invoke emit_fp_mov
                    addr.near @a0, s_addr_t1_e
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.depth]
                    invoke sys.out_u64
                    invoke sys.out_nl
                    a0 = 0
                    a1 = 0
                    a2 := s_f32
                    a3 = REG_SEL_T1
                    a4 = -1
                    invoke emit_fp_mem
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
                invoke alloc_lbl
                mem64[stack + frame.skip_lbl] = r0
            else
                mem64[stack + frame.skip_lbl] = t0
            end

            // AArch64: fcmp s/d<lf>, s/d<rf> + single NaN-exact b.<cc>
            addr.near @a0, s_if_a64_fcmp
            invoke sys.out_cstr
            if s_f32 ~= 0 then
                a0 = 's'
            else
                a0 = 'd'
            end
            invoke sys.out_ch
            a0 = mem64[stack + frame.lf]
            invoke sys.out_u64
            addr.near @a0, s_comma_sp
            invoke sys.out_cstr
            if s_f32 ~= 0 then
                a0 = 's'
            else
                a0 = 'd'
            end
            invoke sys.out_ch
            a0 = mem64[stack + frame.rf]
            invoke sys.out_u64
            invoke sys.out_nl

            if s_jt ~= 0 then
                match s_op
                when defs.OP_EQ then
                    addr.near @a0, s_br_a64_eq
                when defs.OP_NEQ then
                    addr.near @a0, s_br_a64_ne
                when defs.OP_LT then
                    addr.near @a0, s_br_a64_mi
                when defs.OP_LE then
                    addr.near @a0, s_br_a64_ls
                when defs.OP_GT then
                    addr.near @a0, s_br_a64_gt
                else
                    addr.near @a0, s_br_a64_ge
                end
            else
                match s_op
                when defs.OP_EQ then
                    addr.near @a0, s_br_a64_ne
                when defs.OP_NEQ then
                    addr.near @a0, s_br_a64_eq
                when defs.OP_LT then
                    addr.near @a0, s_br_a64_pl
                when defs.OP_LE then
                    addr.near @a0, s_br_a64_hi
                when defs.OP_GT then
                    addr.near @a0, s_br_a64_le
                else
                    addr.near @a0, s_br_a64_lt
                end
            end
            invoke sys.out_cstr
            a0 := s_lbl
            invoke sys.out_u64
            invoke sys.out_nl

            // x86-64: ucomiss/ucomisd xmm<a_reg>, xmm<b_reg> (swapped for < and <=) + NaN-exact j<cc>
            if s_f32 ~= 0 then
                addr.near @a0, s_elif_x86_ucomiss
            else
                addr.near @a0, s_elif_x86_ucomisd
            end
            invoke sys.out_cstr
            addr.near @a0, s_xmm_pfx
            invoke sys.out_cstr
            if s_op == defs.OP_LT then
                a0 = mem64[stack + frame.rf]
            elseif s_op == defs.OP_LE then
                a0 = mem64[stack + frame.rf]
            else
                a0 = mem64[stack + frame.lf]
            end
            invoke sys.out_u64
            addr.near @a0, s_comma_sp
            invoke sys.out_cstr
            addr.near @a0, s_xmm_pfx
            invoke sys.out_cstr
            if s_op == defs.OP_LT then
                a0 = mem64[stack + frame.lf]
            elseif s_op == defs.OP_LE then
                a0 = mem64[stack + frame.lf]
            else
                a0 = mem64[stack + frame.rf]
            end
            invoke sys.out_u64
            invoke sys.out_nl

            if s_op == defs.OP_EQ then
                if s_jt == 0 then
                    addr.near @a0, s_br_x64_jp
                    invoke sys.out_cstr
                    a0 := s_lbl
                    invoke sys.out_u64
                    invoke sys.out_nl
                    addr.near @a0, s_br_x64_jne
                    invoke sys.out_cstr
                    a0 := s_lbl
                    invoke sys.out_u64
                    invoke sys.out_nl
                else
                    addr.near @a0, s_br_x64_jp
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.skip_lbl]
                    invoke sys.out_u64
                    invoke sys.out_nl
                    addr.near @a0, s_br_x64_je
                    invoke sys.out_cstr
                    a0 := s_lbl
                    invoke sys.out_u64
                    invoke sys.out_nl
                    addr.near @a0, s_lbl_in_arch
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.skip_lbl]
                    invoke sys.out_u64
                    addr.near @a0, s_colon_nl
                    invoke sys.out_cstr
                end
            elseif s_op == defs.OP_NEQ then
                if s_jt ~= 0 then
                    addr.near @a0, s_br_x64_jp
                    invoke sys.out_cstr
                    a0 := s_lbl
                    invoke sys.out_u64
                    invoke sys.out_nl
                    addr.near @a0, s_br_x64_jne
                    invoke sys.out_cstr
                    a0 := s_lbl
                    invoke sys.out_u64
                    invoke sys.out_nl
                else
                    addr.near @a0, s_br_x64_jp
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.skip_lbl]
                    invoke sys.out_u64
                    invoke sys.out_nl
                    addr.near @a0, s_br_x64_je
                    invoke sys.out_cstr
                    a0 := s_lbl
                    invoke sys.out_u64
                    invoke sys.out_nl
                    addr.near @a0, s_lbl_in_arch
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.skip_lbl]
                    invoke sys.out_u64
                    addr.near @a0, s_colon_nl
                    invoke sys.out_cstr
                end
            elseif s_op == defs.OP_GT then
                goto .x_strict
            elseif s_op == defs.OP_LT then
            .x_strict:
                if s_jt ~= 0 then
                    addr.near @a0, s_br_x64_ja
                else
                    addr.near @a0, s_br_x64_jbe
                end
                invoke sys.out_cstr
                a0 := s_lbl
                invoke sys.out_u64
                invoke sys.out_nl
            else
                // OP_GE or OP_LE (swapped)
                if s_jt ~= 0 then
                    addr.near @a0, s_br_x64_jae
                else
                    addr.near @a0, s_br_x64_jb
                end
                invoke sys.out_cstr
                a0 := s_lbl
                invoke sys.out_u64
                invoke sys.out_nl
            end

            addr.near @a0, s_end_nl
            invoke sys.out_cstr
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
			invoke sema.type_ptr
			kind = mem32[r0 + defs.TypeDesc.kind]
			if kind == defs.TY_ENUM then
				a0 = mem32[r0 + defs.TypeDesc.count]
				invoke sema.type_ptr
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
			invoke get_ident_reg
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
					if s_lreg >=u GP_SLOT_LIMIT then
						a0 = mem32[s_np + defs.AstNode.a]
						a1 := s_depth
						invoke expr
					end
					if s_lreg <u GP_SLOT_LIMIT then
						addr.near @a0, s_if_rs_pfx
						invoke sys.out_cstr
						a0 := s_lreg
						invoke sys.out_u64
					else
						addr.near @a0, s_if_t0_pfx
						invoke sys.out_cstr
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
					invoke sys.out_u64
					goto .emit_tail
				end
			end

			// Case 2: promoted register local RHS (r_sR) or inlined r_sK
			kind = mem64[stack + frame.rk]
			if kind == 2 then
				a0 = mem64[stack + frame.rv]
				invoke get_slot_reg
				if r0 <u GP_SLOT_LIMIT then
					mem64[stack + frame.rreg] = r0
					goto .cmp_rs_rhs
				end
			elseif kind == 3 then
				kind = mem64[stack + frame.rv]
				mem64[stack + frame.rreg] = kind
			.cmp_rs_rhs:
				if s_lreg >=u GP_SLOT_LIMIT then
					a0 = mem32[s_np + defs.AstNode.a]
					a1 := s_depth
					invoke expr
				end
				if s_lreg <u GP_SLOT_LIMIT then
					addr.near @a0, s_if_rs_pfx
					invoke sys.out_cstr
					a0 := s_lreg
					invoke sys.out_u64
				else
					addr.near @a0, s_if_t0_pfx
					invoke sys.out_cstr
				end
				a0 = mem32[s_np + defs.AstNode.op]
				a1 = mem64[stack + frame.is_s]
				if s_mode == 1 then
					a2 = 1
				else
					a2 = 0
				end
				invoke emit_cmp_op
				addr.near @a0, s_rs_pfx
				invoke sys.out_cstr
				a0 = mem64[stack + frame.rreg]
				invoke sys.out_u64
				goto .emit_tail
			end

			// Case 3: promoted LHS (r_sL) with general RHS evaluated directly into t0
			if s_lreg <u GP_SLOT_LIMIT then
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_depth
				invoke expr
				addr.near @a0, s_if_rs_pfx
				invoke sys.out_cstr
				a0 := s_lreg
				invoke sys.out_u64
				a0 = mem32[s_np + defs.AstNode.op]
				a1 = mem64[stack + frame.is_s]
				if s_mode == 1 then
					a2 = 1
				else
					a2 = 0
				end
				invoke emit_cmp_op
				addr.near @a0, s_t0_name
				invoke sys.out_cstr
				goto .emit_tail
			end

			// Case 4: general fallback (LHS -> t0, RHS -> t1)
			a0 := s_np
			a1 := s_depth
			invoke bin_operands
			addr.near @a0, s_if_t0_pfx
			invoke sys.out_cstr
			a0 = mem32[s_np + defs.AstNode.op]
			a1 = mem64[stack + frame.is_s]
			if s_mode == 1 then
				a2 = 1
			else
				a2 = 0
			end
			invoke emit_cmp_op
			if s_mode == 0 then
				addr.near @a0, s_t1_then_nl
				invoke sys.out_cstr
			else
				addr.near @a0, s_t1_then_goto_l
				invoke sys.out_cstr
				a0 := s_lbl
				invoke sys.out_u64
				invoke sys.out_nl
				addr.near @a0, s_end_nl
				invoke sys.out_cstr
			end
			r0 = 1
			goto .done

		.emit_tail:
			if s_mode == 0 then
				addr.near @a0, s_then_nl
				invoke sys.out_cstr
			else
				addr.near @a0, s_then_goto_l
				invoke sys.out_cstr
				a0 := s_lbl
				invoke sys.out_u64
				invoke sys.out_nl
				addr.near @a0, s_end_nl
				invoke sys.out_cstr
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
                        invoke alloc_lbl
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
                        addr.near @a0, s_lbl_def
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.fall]
                        invoke sys.out_u64
                        addr.near @a0, s_colon_nl
                        invoke sys.out_cstr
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
                        invoke alloc_lbl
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
                        addr.near @a0, s_lbl_def
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.fall]
                        invoke sys.out_u64
                        addr.near @a0, s_colon_nl
                        invoke sys.out_cstr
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
                invoke can_inline_leaf
                if r0 == defs.INL_EXPR then
                    s_np := r1 // fn_id
                    a0 := s_cid
                    a1 := r1   // fn_id
                    a2 := s_depth
                    invoke bind_inline_args
                    s_depth := r0
                    a0 := s_np
                    invoke inl_single_ret_expr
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
            invoke get_ident_reg
            if r0 <u GP_SLOT_LIMIT then
                s_np := r0
                addr.near @a0, s_if_rs_pfx
                invoke sys.out_cstr
                a0 := s_np
                invoke sys.out_u64
                if s_jtrue == 0 then
                    addr.near @a0, s_if_rs_z_goto
                else
                    addr.near @a0, s_if_rs_nz_goto
                end
                invoke sys.out_cstr
                a0 := s_lbl
                invoke sys.out_u64
                invoke sys.out_nl
                addr.near @a0, s_end_nl
                invoke sys.out_cstr
                goto .done
            end
            a0 := s_cid
            a1 := s_depth
            invoke expr
            if s_jtrue == 0 then
                addr.near @a0, s_if_t0_z_goto
            else
                addr.near @a0, s_if_t0_nz_goto
            end
            invoke sys.out_cstr
            a0 := s_lbl
            invoke sys.out_u64
            invoke sys.out_nl
            addr.near @a0, s_end_nl
            invoke sys.out_cstr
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
            invoke get_ident_reg
            if r0 <u GP_SLOT_LIMIT then
                s_np := r0
                addr.near @a0, s_if_rs_pfx
                invoke sys.out_cstr
                a0 := s_np
                invoke sys.out_u64
                addr.near @a0, s_if_rs_nz_then
                invoke sys.out_cstr
                goto .done
            end
            a0 := s_cid
            a1 := s_depth
            invoke expr
            addr.near @a0, s_if_t0_nz
            invoke sys.out_cstr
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
                invoke cur_inl_frame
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
                                    invoke sys.out_bytes
                                    a0 = 46 // '.'
                                    invoke sys.out_ch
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
                invoke sys.out_bytes
                a0 = 46 // '.'
                invoke sys.out_ch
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
                    invoke sys.out_bytes
                    a0 = mem32[s_own + defs.Sym.slot]
                    invoke sema.sym_ptr
                    kind = mem32[r0 + defs.Sym.kind]
                    if kind == defs.SYMK_MODULE then
                        a0 = 46 // '.'
                        invoke sys.out_ch
                    else
                        addr.near @a0, s_dunder
                        invoke sys.out_cstr
                    end
                end
                a1 = mem64[s_own + defs.Sym.name_len]
                a0 = mem64[s_own + defs.Sym.name_ptr]
                invoke sys.out_bytes
                addr.near @a0, s_dunder
                invoke sys.out_cstr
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
                        invoke sys.out_bytes
                        a0 = 46 // '.'
                        invoke sys.out_ch
                    elseif kind == defs.SYMK_NAMESPACE then
                        a1 = mem64[s_own + defs.Sym.name_len]
                        a0 = mem64[s_own + defs.Sym.name_ptr]
                        invoke sys.out_bytes
                        addr.near @a0, s_dunder
                        invoke sys.out_cstr
                    end
                end
            end
            .emit_sym_leaf:
            a1 = mem64[s_sym + defs.Sym.name_len]
            a0 = mem64[s_sym + defs.Sym.name_ptr]
            invoke sys.out_bytes
        end
        ret
    end

// emit_wide_arg_t0(idx: arg0, state) — move t0 into arg slot 4 or 5 across all 6 ABIs (Win64 stack / SysV r8-r9 / AArch64 x4-x5)
contract emit_wide_arg_t0
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_wide_arg_t0:
    do
        let a0 @ abi.arg0
        frame save abi.lr, align 16
            if a0 == 4 then
                addr.near @a0, s_put_arg4
            else
                addr.near @a0, s_put_arg5
            end
            invoke sys.out_cstr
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
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(has_c: u64, nxt: u64, rv: u64, vdepth: u64, old_vd: u64, ind_slot: u64), align 16
            s_depth := a1
            mem64[stack + frame.vdepth] = a2
            tmp = mem64[state + defs.State.cur_vdepth]
            mem64[stack + frame.old_vd] = tmp
            mem64[state + defs.State.cur_vdepth] = a2
            invoke parser.node_ptr
            s_np := r0

            // Indirect call: evaluate callee first and spill to frame.e<s_depth>, then advance s_depth
            tmp = mem32[s_np + defs.AstNode.flags]
            movi @a0, defs.NFLG_INDIRECT_CALL
            tmp &= a0
            if tmp ~= 0 then
                mem64[stack + frame.ind_slot] = s_depth
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_depth
                invoke expr
                addr.near @a0, s_spill_e
                invoke sys.out_cstr
                a0 := s_depth
                invoke sys.out_u64
                addr.near @a0, s_spill_e_end
                invoke sys.out_cstr
                s_depth += 1
            end

            // Count args and check for nested calls or TY_VEC args
            s_aux = mem32[s_np + defs.AstNode.b]
            s_argc = 0
            tmp = 0
            mem64[stack + frame.has_c] = tmp
            while s_aux ~= 0 do
                s_argc += 1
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
                tmp = mem64[stack + frame.has_c]
                if s_argc == 1 then
                    tmp = 0
                end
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
                            invoke vec_expr
                            a0 = mem64[stack + frame.rv]
                            invoke sema.type_ptr
                            tmp = mem32[r0 + defs.TypeDesc.count]
                            if tmp == 2 then
                                addr.near @a0, s_vec_to_t0_lo
                                invoke sys.out_cstr
                            else
                                mem64[stack + frame.rv] = tmp
                                addr.near @a0, s_addr_t1_v
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.vdepth]
                                invoke sys.out_u64
                                invoke sys.out_nl
                                a0 = 0
                                a1 = 1
                                a2 = mem64[stack + frame.rv]
                                invoke emit_vec_store_ptr
                                addr.near @a0, s_addr_t0_v
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.vdepth]
                                invoke sys.out_u64
                                invoke sys.out_nl
                            end
                            addr.near @a0, s_ld_arg_pfx
                            invoke sys.out_cstr
                            a0 := s_idx
                            invoke sys.out_u64
                            addr.near @a0, s_mov_arg_t0
                            invoke sys.out_cstr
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
                                addr.near @a0, s_ld_arg_pfx
                                invoke sys.out_cstr
                                a0 := s_idx
                                invoke sys.out_u64
                                addr.near @a0, s_eq_sp
                                invoke sys.out_cstr
                            else
                                addr.near @a0, s_movi_a_pfx
                                invoke sys.out_cstr
                                a0 := s_idx
                                invoke sys.out_u64
                                addr.near @a0, s_comma_sp
                                invoke sys.out_cstr
                            end
                            a0 = mem64[stack + frame.rv]
                            invoke sys.out_u64
                            invoke sys.out_nl
                        elseif r0 == 2 then
                            mem64[stack + frame.rv] = r1
                            a0 := r1
                            invoke get_slot_reg
                            if r0 <u GP_SLOT_LIMIT then
                                mem64[stack + frame.rv] = r0
                                addr.near @a0, s_ld_arg_pfx
                                invoke sys.out_cstr
                                a0 := s_idx
                                invoke sys.out_u64
                                addr.near @a0, s_mov_rs_pfx
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.rv]
                                invoke sys.out_u64
                                invoke sys.out_nl
                            else
                                addr.near @a0, s_ld_arg_pfx
                                invoke sys.out_cstr
                                a0 := s_idx
                                invoke sys.out_u64
                                addr.near @a0, s_ld_arg_l
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.rv]
                                invoke sys.out_u64
                                addr.near @a0, s_rbrack_nl
                                invoke sys.out_cstr
                            end
                        elseif r0 == 3 then
                            mem64[stack + frame.rv] = r1
                            addr.near @a0, s_ld_arg_pfx
                            invoke sys.out_cstr
                            a0 := s_idx
                            invoke sys.out_u64
                            addr.near @a0, s_mov_rs_pfx
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.rv]
                            invoke sys.out_u64
                            invoke sys.out_nl
                        elseif r0 == 4 then
                            mem64[stack + frame.rv] = r1
                            addr.near @a0, s_ld_arg_pfx
                            invoke sys.out_cstr
                            a0 := s_idx
                            invoke sys.out_u64
                            addr.near @a0, s_ld_arg_mid
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.rv]
                            invoke sys.out_u64
                            addr.near @a0, s_rbrack_nl
                            invoke sys.out_cstr
                        else
                            a0 := s_aux
                            a1 := s_depth
                            invoke expr
                            addr.near @a0, s_ld_arg_pfx
                            invoke sys.out_cstr
                            a0 := s_idx
                            invoke sys.out_u64
                            addr.near @a0, s_mov_arg_t0
                            invoke sys.out_cstr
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

                        if tmp == 0 then
                            if s_idx <u 4 then
                                a0 := s_aux
                                invoke classify_simple_rhs
                                if r0 == 1 then
                                    mem64[stack + frame.rv] = r1
                                    tmp = 65535
                                    if r1 <=u tmp then
                                        addr.near @a0, s_ld_arg_pfx
                                        invoke sys.out_cstr
                                        a0 := s_idx
                                        invoke sys.out_u64
                                        addr.near @a0, s_eq_sp
                                        invoke sys.out_cstr
                                    else
                                        addr.near @a0, s_movi_a_pfx
                                        invoke sys.out_cstr
                                        a0 := s_idx
                                        invoke sys.out_u64
                                        addr.near @a0, s_comma_sp
                                        invoke sys.out_cstr
                                    end
                                    a0 = mem64[stack + frame.rv]
                                    invoke sys.out_u64
                                    invoke sys.out_nl
                                    s_aux = mem64[stack + frame.nxt]
                                    s_idx += 1
                                    continue
                                elseif r0 == 3 then
                                    mem64[stack + frame.rv] = r1
                                    addr.near @a0, s_ld_arg_pfx
                                    invoke sys.out_cstr
                                    a0 := s_idx
                                    invoke sys.out_u64
                                    addr.near @a0, s_mov_rs_pfx
                                    invoke sys.out_cstr
                                    a0 = mem64[stack + frame.rv]
                                    invoke sys.out_u64
                                    invoke sys.out_nl
                                    s_aux = mem64[stack + frame.nxt]
                                    s_idx += 1
                                    continue
                                elseif r0 == 4 then
                                    mem64[stack + frame.rv] = r1
                                    addr.near @a0, s_ld_arg_pfx
                                    invoke sys.out_cstr
                                    a0 := s_idx
                                    invoke sys.out_u64
                                    addr.near @a0, s_ld_arg_mid
                                    invoke sys.out_cstr
                                    a0 = mem64[stack + frame.rv]
                                    invoke sys.out_u64
                                    addr.near @a0, s_rbrack_nl
                                    invoke sys.out_cstr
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
                            invoke vec_expr
                            a0 = mem64[stack + frame.rv]
                            invoke sema.type_ptr
                            tmp = mem32[r0 + defs.TypeDesc.count]
                            if tmp == 2 then
                                addr.near @a0, s_vec_to_t0_lo
                                invoke sys.out_cstr
                            else
                                mem64[stack + frame.rv] = tmp
                                addr.near @a0, s_addr_t1_v
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.vdepth]
                                a0 += s_idx
                                invoke sys.out_u64
                                invoke sys.out_nl
                                a0 = 0
                                a1 = 1
                                a2 = mem64[stack + frame.rv]
                                invoke emit_vec_store_ptr
                                addr.near @a0, s_addr_t0_v
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.vdepth]
                                a0 += s_idx
                                invoke sys.out_u64
                                invoke sys.out_nl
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

                        tmp = mem64[stack + frame.nxt]
                        if tmp ~= 0 then
                            addr.near @a0, s_spill_e
                            invoke sys.out_cstr
                            a0 := s_depth
                            a0 += s_idx
                            invoke sys.out_u64
                            addr.near @a0, s_spill_e_end
                            invoke sys.out_cstr
                        else
                            if s_idx <u 4 then
                                addr.near @a0, s_ld_arg_pfx
                                invoke sys.out_cstr
                                a0 := s_idx
                                invoke sys.out_u64
                                addr.near @a0, s_mov_arg_t0
                                invoke sys.out_cstr
                            else
                                a0 := s_idx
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
                            addr.near @a0, s_ld_arg_pfx
                            invoke sys.out_cstr
                            a0 := s_idx
                            invoke sys.out_u64
                            addr.near @a0, s_ld_arg_mid
                            invoke sys.out_cstr
                            a0 := s_depth
                            a0 += s_idx
                            invoke sys.out_u64
                            addr.near @a0, s_rbrack_nl
                            invoke sys.out_cstr
                        else
                            addr.near @a0, s_reload_t0_e
                            invoke sys.out_cstr
                            a0 := s_depth
                            a0 += s_idx
                            invoke sys.out_u64
                            addr.near @a0, s_rbrack_nl
                            invoke sys.out_cstr
                            a0 := s_idx
                            invoke emit_wide_arg_t0
                        end
                        s_idx += 1
                    end
                end
            end

            // Emit invoke_ind (for TY_FN) or direct invoke <callee>
            tmp = mem32[s_np + defs.AstNode.flags]
            movi @a0, defs.NFLG_INDIRECT_CALL
            tmp &= a0
            if tmp ~= 0 then
                addr.near @a0, s_reload_t0_e
                invoke sys.out_cstr
                a0 = mem64[stack + frame.ind_slot]
                invoke sys.out_u64
                addr.near @a0, s_rbrack_nl
                invoke sys.out_cstr
                addr.near @a0, s_invoke_ind_cb
                invoke sys.out_cstr
                a0 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.type_id]
                invoke sys.out_u64
                invoke sys.out_nl
            else
                addr.near @a0, s_invoke
                invoke sys.out_cstr
                a0 = mem32[s_np + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sym_name
                else
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke parser.node_ptr
                    a1 = mem64[r0 + defs.AstNode.len]
                    a0 = mem64[r0 + defs.AstNode.ptr]
                    invoke sys.out_bytes
                end
                invoke sys.out_nl
            end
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

            if kind == defs.NK_IDENT then
                op = mem64[state + defs.State.inl_depth]
                if op ~= 0 then
                    a0 = mem32[s_np + defs.AstNode.d]
                    invoke lookup_inline_param
                    if r0 == 3 then
                        s_aux := r1
                        addr.near @a0, s_addr_e
                        invoke sys.out_cstr
                        a0 := s_aux
                        invoke sys.out_u64
                        invoke sys.out_nl
                        goto .done
                    end
                end
                a0 = mem32[s_np + defs.AstNode.d]
                invoke sema.sym_ptr
                kind:32 = mem32[r0 + defs.Sym.kind]
                if kind == defs.SYMK_SH_EMIT then
                    s_aux := r0
                    addr.near @a0, s_addr_t0
                    invoke sys.out_cstr
                    a0 = mem64[s_aux + defs.Sym.name_ptr]
                    a1 = mem64[s_aux + defs.Sym.name_len]
                    invoke sys.out_bytes
                    invoke sys.out_nl
                    goto .done
                end
                s_aux = mem32[r0 + defs.Sym.slot]
                addr.near @a0, s_addr_l
                invoke sys.out_cstr
                a0 := s_aux
                invoke sys.out_u64
                invoke sys.out_nl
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
                invoke sema.type_ptr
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
                        addr.near @a0, s_t0_add_imm
                        invoke sys.out_cstr
                        a0 := s_aux2
                        invoke sys.out_u64
                        invoke sys.out_nl
                    else
                        a0 := s_aux2
                        invoke load_imm_t1
                        addr.near @a0, s_t0_add_t1
                        invoke sys.out_cstr
                    end
                end
                goto .done
            end

            if kind == defs.NK_INDEX then
                s_aux = mem32[s_np + defs.AstNode.a]
                a0 := s_aux
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.type_id]
                invoke sema.type_ptr
                s_aux2 := r0
                // Compute element size into s_aux2
                kind = mem32[s_aux2 + defs.TypeDesc.kind]
                a0 = mem32[s_aux2 + defs.TypeDesc.elem]
                invoke sema.type_ptr
                s_aux2 = mem32[r0 + defs.TypeDesc.size]

                // Fast path: pointer base in register/stack/inline slot (zero frame.e spill!)
                kind = 0
                mem64[stack + frame.bk] = kind
                a0 := s_aux
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.type_id]
                invoke sema.type_ptr
                kind = mem32[r0 + defs.TypeDesc.kind]
                if kind == defs.TY_PTR then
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
                            invoke slot_is_addr_taken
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
                addr.near @a0, s_spill_e
                invoke sys.out_cstr
                a0 := s_depth
                invoke sys.out_u64
                addr.near @a0, s_spill_e_end
                invoke sys.out_cstr

                // Evaluate index into t0 at depth + 1
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_depth
                a1 += 1
                invoke expr

            .ae_idx_scale:
                // Scale t0 by elem_size (s_aux2)
                if s_aux2 == 1 then
                    // no scaling
                elseif s_aux2 == 2 then
                    addr.near @a0, s_t0_shl1
                    invoke sys.out_cstr
                elseif s_aux2 == 4 then
                    addr.near @a0, s_t0_shl2
                    invoke sys.out_cstr
                elseif s_aux2 == 8 then
                    addr.near @a0, s_t0_shl3
                    invoke sys.out_cstr
                else
                    a0 := s_aux2
                    invoke load_imm_t1
                    addr.near @a0, s_t0_mul_t1
                    invoke sys.out_cstr
                end

                // Load base into t1 (direct on simple fast path, or reload from frame.e<depth>) and add
                a0 = mem64[stack + frame.bk]
                if a0 ~= 0 then
                    a1 = mem64[stack + frame.bv]
                    invoke load_rhs_t1
                else
                    addr.near @a0, s_reload_t1_e
                    invoke sys.out_cstr
                    a0 := s_depth
                    invoke sys.out_u64
                    addr.near @a0, s_rbrack_nl
                    invoke sys.out_cstr
                end
                addr.near @a0, s_t0_add_t1
                invoke sys.out_cstr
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
                    addr.near @a0, s_f32_add
                elseif s_op == defs.OP_SUB then
                    addr.near @a0, s_f32_sub
                elseif s_op == defs.OP_MUL then
                    addr.near @a0, s_f32_mul
                elseif s_op == defs.OP_DIV then
                    addr.near @a0, s_f32_div
                elseif s_op == defs.OP_EQ then
                    addr.near @a0, s_f32_eq
                elseif s_op == defs.OP_NEQ then
                    addr.near @a0, s_f32_neq
                elseif s_op == defs.OP_LT then
                    addr.near @a0, s_f32_lt
                elseif s_op == defs.OP_LE then
                    addr.near @a0, s_f32_le
                elseif s_op == defs.OP_GT then
                    addr.near @a0, s_f32_gt
                else
                    addr.near @a0, s_f32_ge
                end
            else
                if s_op == defs.OP_ADD then
                    addr.near @a0, s_f64_add
                elseif s_op == defs.OP_SUB then
                    addr.near @a0, s_f64_sub
                elseif s_op == defs.OP_MUL then
                    addr.near @a0, s_f64_mul
                elseif s_op == defs.OP_DIV then
                    addr.near @a0, s_f64_div
                elseif s_op == defs.OP_EQ then
                    addr.near @a0, s_f64_eq
                elseif s_op == defs.OP_NEQ then
                    addr.near @a0, s_f64_neq
                elseif s_op == defs.OP_LT then
                    addr.near @a0, s_f64_lt
                elseif s_op == defs.OP_LE then
                    addr.near @a0, s_f64_le
                elseif s_op == defs.OP_GT then
                    addr.near @a0, s_f64_gt
                else
                    addr.near @a0, s_f64_ge
                end
            end
            invoke sys.out_cstr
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
			invoke sema.type_ptr
			s_sk = mem32[r0 + defs.TypeDesc.kind]
			s_ssz = mem32[r0 + defs.TypeDesc.size]
			if s_sk == defs.TY_ENUM then
				a0 = mem32[r0 + defs.TypeDesc.count]
				invoke sema.type_ptr
				s_sk = mem32[r0 + defs.TypeDesc.kind]
				s_ssz = mem32[r0 + defs.TypeDesc.size]
			end
			a0 := s_dst
			invoke sema.type_ptr
			s_dk = mem32[r0 + defs.TypeDesc.kind]
			s_dsz = mem32[r0 + defs.TypeDesc.size]
			if s_dk == defs.TY_ENUM then
				a0 = mem32[r0 + defs.TypeDesc.count]
				invoke sema.type_ptr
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
            invoke sema.type_ptr
            s_sk = mem32[r0 + defs.TypeDesc.kind]
            s_ssz = mem32[r0 + defs.TypeDesc.size]
            a0 := s_dst
            invoke sema.type_ptr
            s_dk = mem32[r0 + defs.TypeDesc.kind]
            dsz = mem32[r0 + defs.TypeDesc.size]
            mem64[stack + frame.sp_dsz] = dsz

            if s_sk == defs.TY_FLOAT then
                if s_dk == defs.TY_FLOAT then
                    if s_ssz == 4 then
                        if dsz == 8 then
                            addr.near @a0, s_cast_f32_f64
                            invoke sys.out_cstr
                        end
                    else
                        if dsz == 4 then
                            addr.near @a0, s_cast_f64_f32
                            invoke sys.out_cstr
                        end
                    end
                    goto .done
                end
                // Float -> Int
                if s_dk == defs.TY_INT then
                    if s_ssz == 4 then
                        addr.near @a0, s_cast_f32_i64
                    else
                        addr.near @a0, s_cast_f64_i64
                    end
                    invoke sys.out_cstr
                    a0 := s_dst
                    invoke normalize_t0
                else
                    dsz = mem64[stack + frame.sp_dsz]
                    if dsz <u 8 then
                        if s_ssz == 4 then
                            addr.near @a0, s_cast_f32_i64
                        else
                            addr.near @a0, s_cast_f64_i64
                        end
                        invoke sys.out_cstr
                        a0 := s_dst
                        invoke normalize_t0
                    else
                        invoke alloc_lbl
                        mem64[stack + frame.lbl1] = r0
                        invoke alloc_lbl
                        mem64[stack + frame.lbl2] = r0
                        if s_ssz == 4 then
                            addr.near @a0, s_cf32_u64_1
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.lbl1]
                            invoke sys.out_u64
                            addr.near @a0, s_cf32_u64_2
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.lbl2]
                            invoke sys.out_u64
                            addr.near @a0, s_lbl_def_x86
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.lbl1]
                            invoke sys.out_u64
                            addr.near @a0, s_cf32_u64_3
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.lbl2]
                            invoke sys.out_u64
                            addr.near @a0, s_end_x86_lbl
                            invoke sys.out_cstr
                        else
                            addr.near @a0, s_cf64_u64_1
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.lbl1]
                            invoke sys.out_u64
                            addr.near @a0, s_cf64_u64_2
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.lbl2]
                            invoke sys.out_u64
                            addr.near @a0, s_lbl_def_x86
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.lbl1]
                            invoke sys.out_u64
                            addr.near @a0, s_cf64_u64_3
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.lbl2]
                            invoke sys.out_u64
                            addr.near @a0, s_end_x86_lbl
                            invoke sys.out_cstr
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
                        addr.near @a0, s_cast_i64_f32
                    else
                        addr.near @a0, s_cast_i64_f64
                    end
                    invoke sys.out_cstr
                else
                    if s_ssz <u 8 then
                        if dsz == 4 then
                            addr.near @a0, s_cast_i64_f32
                        else
                            addr.near @a0, s_cast_i64_f64
                        end
                        invoke sys.out_cstr
                    else
                        invoke alloc_lbl
                        mem64[stack + frame.lbl1] = r0
                        invoke alloc_lbl
                        mem64[stack + frame.lbl2] = r0
                        dsz = mem64[stack + frame.sp_dsz]
                        if dsz == 4 then
                            addr.near @a0, s_cu64_f32_1
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.lbl1]
                            invoke sys.out_u64
                            addr.near @a0, s_cu64_f32_2
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.lbl2]
                            invoke sys.out_u64
                            addr.near @a0, s_lbl_def_x86
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.lbl1]
                            invoke sys.out_u64
                            addr.near @a0, s_cu64_f32_3
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.lbl2]
                            invoke sys.out_u64
                            addr.near @a0, s_cu64_f32_4
                            invoke sys.out_cstr
                        else
                            addr.near @a0, s_cu64_f64_1
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.lbl1]
                            invoke sys.out_u64
                            addr.near @a0, s_cu64_f64_2
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.lbl2]
                            invoke sys.out_u64
                            addr.near @a0, s_lbl_def_x86
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.lbl1]
                            invoke sys.out_u64
                            addr.near @a0, s_cu64_f64_3
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.lbl2]
                            invoke sys.out_u64
                            addr.near @a0, s_cu64_f64_4
                            invoke sys.out_cstr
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
                invoke normalize_t0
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
				addr.near @a0, s_r1_eq
				invoke sys.out_cstr
			else
				addr.near @a0, s_movi_r1
				invoke sys.out_cstr
			end
			a0 := s_val
			invoke sys.out_u64
			invoke sys.out_nl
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
			invoke sema.type_ptr
			s_kind = mem32[r0 + defs.TypeDesc.kind]
			s_sz = mem32[r0 + defs.TypeDesc.size]
			if s_kind == defs.TY_ENUM then
				a0 = mem32[r0 + defs.TypeDesc.count]
				invoke sema.type_ptr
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
								addr.near @a0, s_t0_shr
								invoke sys.out_cstr
								a0 = mem64[stack + frame.lsh]
								invoke sys.out_u64
								invoke sys.out_nl
							end
						else
							op -= 1
							mem64[stack + frame.lsh] = op
							if op == 0 then
								addr.near @a0, s_t0_zero
								invoke sys.out_cstr
							else
								movi @kind, 2147483647
								if op <=u kind then
									addr.near @a0, s_t0_and_imm
									invoke sys.out_cstr
									a0 = mem64[stack + frame.lsh]
									invoke sys.out_u64
									invoke sys.out_nl
								else
									a0 = mem64[stack + frame.lsh]
									invoke load_imm_t1
									addr.near @a0, s_t0_and_t1
									invoke sys.out_cstr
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
					addr.near @a0, s_t0_zero
					invoke sys.out_cstr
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
				invoke load_imm_t1
				kind = mem64[stack + frame.bits]
				if kind == 64 then
					addr.near @a0, s_cd_mulhi64_t1
					invoke sys.out_cstr
				else
					addr.near @a0, s_t1_mul_t0
					invoke sys.out_cstr
					addr.near @a0, s_t1_shr
					invoke sys.out_cstr
					a0 = mem64[stack + frame.bits]
					invoke sys.out_u64
					invoke sys.out_nl
				end
				addr.near @a0, s_r0_mov_t0
				invoke sys.out_cstr
				addr.near @a0, s_r0_sub_t1
				invoke sys.out_cstr
				addr.near @a0, s_r0_shr1
				invoke sys.out_cstr
				addr.near @a0, s_r0_add_t1
				invoke sys.out_cstr
				kind = mem64[stack + frame.lsh]
				if kind >u 1 then
					kind -= 1
					mem64[stack + frame.lsh] = kind
					addr.near @a0, s_r0_shr
					invoke sys.out_cstr
					a0 = mem64[stack + frame.lsh]
					invoke sys.out_u64
					invoke sys.out_nl
				end
				if s_op == defs.OP_DIV then
					addr.near @a0, s_t0_mov_r0
					invoke sys.out_cstr
				else
					a0 = mem64[stack + frame.dval]
					invoke load_imm_t1
					addr.near @a0, s_r0_mul_t1
					invoke sys.out_cstr
					addr.near @a0, s_t0_sub_r0
					invoke sys.out_cstr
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
				addr.near @a0, s_t0_zero
				invoke sys.out_cstr
				r0 = 1
				goto .done
			end
			if op == 1 then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_depth
				invoke expr
				if s_op == defs.OP_MOD then
					addr.near @a0, s_t0_zero
					invoke sys.out_cstr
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
					addr.near @a0, s_t0_zero
					invoke sys.out_cstr
				else
					addr.near @a0, s_t0_neg
					invoke sys.out_cstr
					if s_sz <u 8 then
						a0 = mem64[stack + frame.tid]
						invoke normalize_t0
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
				invoke load_imm_t1
				if s_op == defs.OP_DIV then
					addr.near @a0, s_cd_intmin_div
					invoke sys.out_cstr
				else
					addr.near @a0, s_cd_intmin_mod
					invoke sys.out_cstr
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
			addr.near @a0, s_cd_abs
			invoke sys.out_cstr
			if s_op == defs.OP_DIV then
				kind = mem64[stack + frame.negd]
				if kind ~= 0 then
					addr.near @a0, s_cd_t1_xor1
					invoke sys.out_cstr
				end
			end
			a0 = mem64[stack + frame.magic]
			invoke load_imm_r1
			kind = mem64[stack + frame.bits]
			if kind == 64 then
				addr.near @a0, s_cd_mulhi64_r1
				invoke sys.out_cstr
			else
				addr.near @a0, s_r1_mul_t0
				invoke sys.out_cstr
				addr.near @a0, s_r1_shr
				invoke sys.out_cstr
				a0 = mem64[stack + frame.bits]
				invoke sys.out_u64
				invoke sys.out_nl
			end
			addr.near @a0, s_r0_mov_t0
			invoke sys.out_cstr
			addr.near @a0, s_r0_sub_r1
			invoke sys.out_cstr
			addr.near @a0, s_r0_shr1
			invoke sys.out_cstr
			addr.near @a0, s_r0_add_r1
			invoke sys.out_cstr
			kind = mem64[stack + frame.lsh]
			if kind >u 1 then
				kind -= 1
				mem64[stack + frame.lsh] = kind
				addr.near @a0, s_r0_shr
				invoke sys.out_cstr
				a0 = mem64[stack + frame.lsh]
				invoke sys.out_u64
				invoke sys.out_nl
			end
			if s_op == defs.OP_DIV then
				addr.near @a0, s_t0_mov_r0
				invoke sys.out_cstr
				addr.near @a0, s_cd_if_t1_nz_then
				invoke sys.out_cstr
				addr.near @a0, s_cd_neg_t0_i16
				invoke sys.out_cstr
				addr.near @a0, s_end_i12
				invoke sys.out_cstr
			else
				a0 = mem64[stack + frame.dabs]
				invoke load_imm_r1
				addr.near @a0, s_r0_mul_r1
				invoke sys.out_cstr
				addr.near @a0, s_t0_sub_r0
				invoke sys.out_cstr
				addr.near @a0, s_cd_if_t1_nz_then
				invoke sys.out_cstr
				addr.near @a0, s_cd_neg_t0_i16
				invoke sys.out_cstr
				addr.near @a0, s_end_i12
				invoke sys.out_cstr
			end
			if s_sz <u 8 then
				a0 = mem64[stack + frame.tid]
				invoke normalize_t0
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
            invoke sema.type_ptr
            kind = mem32[r0 + defs.TypeDesc.kind]
            if kind == defs.TY_INT then
                invoke alloc_lbl
                s_lbl1 := r0
                invoke alloc_lbl
                s_lbl2 := r0
                if s_op == defs.OP_DIV then
                    addr.near @a0, s_sdiv_1
                    invoke sys.out_cstr
                    a0 := s_lbl1
                    invoke sys.out_u64
                    addr.near @a0, s_sdiv_2
                    invoke sys.out_cstr
                    a0 := s_lbl2
                    invoke sys.out_u64
                    addr.near @a0, s_sdiv_3
                    invoke sys.out_cstr
                    a0 := s_lbl1
                    invoke sys.out_u64
                    addr.near @a0, s_sdiv_4
                    invoke sys.out_cstr
                    a0 := s_lbl2
                    invoke sys.out_u64
                    addr.near @a0, s_sdiv_5
                    invoke sys.out_cstr
                else
                    addr.near @a0, s_smod_1
                    invoke sys.out_cstr
                    a0 := s_lbl1
                    invoke sys.out_u64
                    addr.near @a0, s_smod_2
                    invoke sys.out_cstr
                    a0 := s_lbl2
                    invoke sys.out_u64
                    addr.near @a0, s_smod_3
                    invoke sys.out_cstr
                    a0 := s_lbl1
                    invoke sys.out_u64
                    addr.near @a0, s_smod_4
                    invoke sys.out_cstr
                    a0 := s_lbl2
                    invoke sys.out_u64
                    addr.near @a0, s_smod_5
                    invoke sys.out_cstr
                end
            else
                if s_op == defs.OP_DIV then
                    addr.near @a0, s_udiv_all
                else
                    addr.near @a0, s_umod_all
                end
                invoke sys.out_cstr
            end
            a0 := s_tid
            invoke normalize_t0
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

            if kind == defs.NK_INT_LIT then
                a0 = mem64[s_np + defs.AstNode.val]
                invoke load_imm_t0
                goto .done
            end

            if kind == defs.NK_FLOAT_LIT then
                kind = mem32[s_np + defs.AstNode.type_id]
                if kind == defs.TY_ID_F32 then
                    a0 = mem32[s_np + defs.AstNode.a]
                else
                    a0 = mem64[s_np + defs.AstNode.val]
                end
                invoke load_imm_t0
                goto .done
            end

            if kind == defs.NK_BOOL_LIT then
                a0 = mem64[s_np + defs.AstNode.val]
                invoke load_imm_t0
                goto .done
            end

            if kind == defs.NK_NIL_LIT then
                addr.near @a0, s_t0_zero
                invoke sys.out_cstr
                goto .done
            end

            if kind == defs.NK_STR_LIT then
                addr.near @a0, s_addr_str
                invoke sys.out_cstr
                a0 := s_id
                invoke sys.out_u64
                invoke sys.out_nl
                goto .done
            end

            if kind == defs.NK_SIZEOF then
                a0 = mem64[s_np + defs.AstNode.val]
                invoke load_imm_t0
                goto .done
            end

            if kind == defs.NK_ALIGNOF then
                a0 = mem64[s_np + defs.AstNode.val]
                invoke load_imm_t0
                goto .done
            end

            if kind == defs.NK_OFFSETOF then
                a0 = mem64[s_np + defs.AstNode.val]
                invoke load_imm_t0
                goto .done
            end

            if kind == defs.NK_ENUM_DOT then
                a0 = mem64[s_np + defs.AstNode.val]
                invoke load_imm_t0
                goto .done
            end

            if kind == defs.NK_IDENT then
                a0 = mem32[s_np + defs.AstNode.d]
                invoke lookup_inline_param
                if r0 ~= 0 then
                    s_aux := r0
                    s_aux2 := r1
                    if s_aux == 1 then
                        a0 := s_aux2
                        invoke load_imm_t0
                    elseif s_aux == 2 then
                        addr.near @a0, s_t0_mov_pfx
                        invoke sys.out_cstr
                        addr.near @a0, s_rs_pfx
                        invoke sys.out_cstr
                        a0 := s_aux2
                        invoke sys.out_u64
                        invoke sys.out_nl
                    elseif s_aux == 3 then
                        addr.near @a0, s_reload_t0_e
                        invoke sys.out_cstr
                        a0 := s_aux2
                        invoke sys.out_u64
                        addr.near @a0, s_rbrack_nl
                        invoke sys.out_cstr
                    else
                        a0 := s_aux2
                        invoke load_slot_t0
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
                    invoke load_imm_t0
                elseif kind == defs.SYMK_PIN then
                    addr.near @a0, s_t0_eq_sp
                    invoke sys.out_cstr
                    a0 = mem64[s_aux + defs.Sym.name_ptr]
                    a1 = mem64[s_aux + defs.Sym.name_len]
                    invoke sys.out_bytes
                    invoke sys.out_nl
                elseif kind == defs.SYMK_FUNC then
                    kind = mem32[s_aux + defs.Sym.flags]
                    movi @op, defs.SFLG_PIN_READ | defs.SFLG_PIN_WRITE
                    kind &= op
                    if kind ~= 0 then
                        a0 = mem32[s_np + defs.AstNode.line]
                        addr.near @a1, sema.m_fnptr_pin
                        invoke sys.diag_err
                    end
                    addr.near @a0, s_addr_t0
                    invoke sys.out_cstr
                    a0 = mem32[s_np + defs.AstNode.d]
                    invoke sym_name
                    invoke sys.out_nl
                else
                    s_aux2 = mem32[s_aux + defs.Sym.slot]
                    a0 = mem32[s_aux + defs.Sym.type_id]
                    invoke sema.type_ptr
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    if kind == defs.TY_STRUCT then
                        addr.near @a0, s_addr_l
                        invoke sys.out_cstr
                        a0 := s_aux2
                        invoke sys.out_u64
                        invoke sys.out_nl
                    elseif kind == defs.TY_ARRAY then
                        addr.near @a0, s_addr_l
                        invoke sys.out_cstr
                        a0 := s_aux2
                        invoke sys.out_u64
                        invoke sys.out_nl
                    else
                        a0 := s_aux2
                        invoke load_slot_t0
                    end
                end
                goto .done
            end

            if kind == defs.NK_UNARY then
                a0 := s_id
                invoke try_eval_int_const
                if r0 ~= 0 then
                    a0 := r1
                    invoke load_imm_t0
                    goto .done
                end
                op = mem32[s_np + defs.AstNode.op]
                if op == defs.OP_ADDR then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke addr_expr
                elseif op == defs.OP_DEREF then
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke is_scalar_mem_type
                    if r0 ~= 0 then
                        a0 = mem32[s_np + defs.AstNode.a]
                        invoke get_ptr_reg
                        if r0 <u GP_SLOT_LIMIT then
                            a1 := r0
                            a0 = mem32[s_np + defs.AstNode.type_id]
                            a2 = 0
                            invoke emit_load_base_off
                            goto .done
                        end
                    end
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke expr
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke load_typed_t0
                elseif op == defs.OP_NEG then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke expr
                    kind = mem32[s_np + defs.AstNode.type_id]
                    if kind == defs.TY_ID_F32 then
                        addr.near @a0, s_f32_neg
                        invoke sys.out_cstr
                    elseif kind == defs.TY_ID_F64 then
                        addr.near @a0, s_f64_neg
                        invoke sys.out_cstr
                    elseif kind == defs.TY_ID_UNTYPED_FLOAT then
                        addr.near @a0, s_f64_neg
                        invoke sys.out_cstr
                    else
                        addr.near @a0, s_t0_neg
                        invoke sys.out_cstr
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        invoke normalize_t0
                    end
                elseif op == defs.OP_BITNOT then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke expr
                    addr.near @a0, s_t0_not
                    invoke sys.out_cstr
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke normalize_t0
                elseif op == defs.OP_NOT then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke expr
                    addr.near @a0, s_bool_not
                    invoke sys.out_cstr
                end
                goto .done
            end

            if kind == defs.NK_CAST then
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
                // Single-lane vector swizzle producing scalar f32/i32/u32 in t0
                op = mem32[s_np + defs.AstNode.op]
                if op == 1 then
                    s_aux = mem64[s_np + defs.AstNode.val]
                    s_aux >>= 4
                    s_aux &= 15                             // lane 0..5
                    if s_aux == 4 then
                        addr.near @a0, s_t0_zero
                        invoke sys.out_cstr
                    elseif s_aux == 5 then
                        kind = mem32[s_np + defs.AstNode.type_id]
                        if kind == defs.TY_ID_F32 then
                            a0 = 16256
                            a0 <<= 16
                            invoke load_imm_t0
                        else
                            a0 = 1
                            invoke load_imm_t0
                        end
                    else
                        s_aux2 = mem32[s_np + defs.AstNode.a]
                        a0 := s_aux2
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke sema.type_ptr
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        if kind == defs.TY_PTR then
                            goto .efld_swz_ptr
                        elseif kind == defs.TY_CONST_PTR then
                        .efld_swz_ptr:
                            a0 = mem32[r0 + defs.TypeDesc.elem]
                            invoke sema.type_ptr
                            kind = mem32[r0 + defs.TypeDesc.count]
                            mem64[stack + frame.b_kind] = kind
                            a0 := s_aux2
                            a1 := s_depth
                            invoke expr
                            a0 = 0
                            a1 = 0
                            a2 = mem64[stack + frame.b_kind]
                            invoke emit_vec_load_ptr
                        else
                            a0 := s_aux2
                            a1 := s_depth
                            a2 = mem64[state + defs.State.cur_vdepth]
                            invoke vec_expr
                        end
                        a0 := s_aux
                        invoke emit_vec_extract_t0
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        invoke is_u32_type
                        if r0 == 0 then
                            a0 = mem32[s_np + defs.AstNode.type_id]
                            invoke normalize_t0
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
                        addr.near @a0, s_movi_t0
                        invoke sys.out_cstr
                        a0 = mem64[s_aux + defs.Sym.name_ptr]
                        a1 = mem64[s_aux + defs.Sym.name_len]
                        invoke sys.out_bytes
                        a0 = 46 // '.'
                        invoke sys.out_ch
                        a0 = mem64[s_np + defs.AstNode.ptr]
                        a1 = mem64[s_np + defs.AstNode.len]
                        invoke sys.out_bytes
                        invoke sys.out_nl
                        goto .done
                    end
                    if kind == defs.SYMK_ENUM_VAR then
                        a0 = mem64[s_np + defs.AstNode.val]
                        invoke load_imm_t0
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
                        invoke load_imm_t0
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
                            invoke sys.diag_err
                        end
                        addr.near @a0, s_addr_t0
                        invoke sys.out_cstr
                        a0 = mem32[s_np + defs.AstNode.d]
                        invoke sym_name
                        invoke sys.out_nl
                        goto .done
                    end
                end
                // Opt 2: Fused base+offset load for scalar fields within portable disp range
                a0 = mem32[s_np + defs.AstNode.type_id]
                invoke is_scalar_mem_type
                if r0 ~= 0 then
                    a1 := r0
                    a0 = mem64[s_np + defs.AstNode.val]
                    invoke disp_ok
                    if r0 ~= 0 then
                        s_aux = mem32[s_np + defs.AstNode.a]
                        a0 := s_aux
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke sema.type_ptr
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        if kind == defs.TY_PTR then
                            goto .fld_ptr
                        elseif kind == defs.TY_CONST_PTR then
                        .fld_ptr:
                            a0 := s_aux
                            invoke get_ptr_reg
                            if r0 <u GP_SLOT_LIMIT then
                                a1 := r0
                                a0 = mem32[s_np + defs.AstNode.type_id]
                                a2 = mem64[s_np + defs.AstNode.val]
                                invoke emit_load_base_off
                                goto .done
                            end
                            a0 := s_aux
                            a1 := s_depth
                            invoke expr
                            a0 = mem32[s_np + defs.AstNode.type_id]
                            a1 = REG_SEL_T0
                            a2 = mem64[s_np + defs.AstNode.val]
                            invoke emit_load_base_off
                            goto .done
                        else
                            a0 := s_aux
                            a1 := s_depth
                            invoke addr_expr
                            a0 = mem32[s_np + defs.AstNode.type_id]
                            a1 = REG_SEL_T0
                            a2 = mem64[s_np + defs.AstNode.val]
                            invoke emit_load_base_off
                            goto .done
                        end
                    end
                end
                a0 := s_id
                a1 := s_depth
                invoke addr_expr
                a0 = mem32[s_np + defs.AstNode.type_id]
                invoke load_typed_t0
                goto .done
            end

            if kind == defs.NK_INDEX then
                // Opt 2: Fused base+const_idx*elem_size load for scalar elements within portable disp range
                a0 = mem32[s_np + defs.AstNode.type_id]
                invoke is_scalar_mem_type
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
                            invoke disp_ok
                            if r0 ~= 0 then
                                s_aux = mem32[s_np + defs.AstNode.a]
                                a0 := s_aux
                                invoke parser.node_ptr
                                a0 = mem32[r0 + defs.AstNode.type_id]
                                invoke sema.type_ptr
                                kind = mem32[r0 + defs.TypeDesc.kind]
                                if kind == defs.TY_PTR then
                                    goto .idx_ptr
                                elseif kind == defs.TY_CONST_PTR then
                                .idx_ptr:
                                    a0 := s_aux
                                    invoke get_ptr_reg
                                    if r0 <u GP_SLOT_LIMIT then
                                        a1 := r0
                                        a0 = mem32[s_np + defs.AstNode.type_id]
                                        a2 := s_aux2
                                        invoke emit_load_base_off
                                        goto .done
                                    end
                                    a0 := s_aux
                                    a1 := s_depth
                                    invoke expr
                                    a0 = mem32[s_np + defs.AstNode.type_id]
                                    a1 = REG_SEL_T0
                                    a2 := s_aux2
                                    invoke emit_load_base_off
                                    goto .done
                                else
                                    a0 := s_aux
                                    a1 := s_depth
                                    invoke addr_expr
                                    a0 = mem32[s_np + defs.AstNode.type_id]
                                    a1 = REG_SEL_T0
                                    a2 := s_aux2
                                    invoke emit_load_base_off
                                    goto .done
                                end
                            end
                        end
                    end
                    // #156: Zero-spill runtime indexed load via portable `memW[base + idx * S]`
                    s_aux = mem32[s_np + defs.AstNode.a]
                    a0 := s_aux
                    invoke get_ptr_reg
                    if r0 <u GP_SLOT_LIMIT then
                        s_aux2 := r0
                        a0 = mem32[s_np + defs.AstNode.b]
                        invoke get_ident_reg
                        if r0 <u GP_SLOT_LIMIT then
                            a2 := r0
                            a0 = mem32[s_np + defs.AstNode.type_id]
                            a1 := s_aux2
                            invoke emit_load_base_idx
                            goto .done
                        end
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_depth
                        invoke expr
                        a0 = mem32[s_np + defs.AstNode.b]
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke normalize_t0
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        a1 := s_aux2
                        a2 = REG_SEL_T0
                        invoke emit_load_base_idx
                        goto .done
                    end
                    a0 := s_aux
                    invoke get_local_base_slot
                    if r0 ~= 0 then
                        mem64[stack + frame.b_kind] = r0
                        s_aux2 := r1
                        a0 = mem32[s_np + defs.AstNode.b]
                        invoke get_ident_reg
                        if r0 <u GP_SLOT_LIMIT then
                            mem64[stack + frame.idx_r] = r0
                        else
                            a0 = mem32[s_np + defs.AstNode.b]
                            a1 := s_depth
                            invoke expr
                            a0 = mem32[s_np + defs.AstNode.b]
                            invoke parser.node_ptr
                            a0 = mem32[r0 + defs.AstNode.type_id]
                            invoke normalize_t0
                            op = REG_SEL_T0
                            mem64[stack + frame.idx_r] = op
                        end
                        kind = mem64[stack + frame.b_kind]
                        if kind == 1 then
                            a0 := s_aux2
                            invoke load_slot_t1
                        else
                            addr.near @a0, s_addr_t1_l
                            invoke sys.out_cstr
                            a0 := s_aux2
                            invoke sys.out_u64
                            invoke sys.out_nl
                        end
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        a1 = REG_SEL_T1
                        a2 = mem64[stack + frame.idx_r]
                        invoke emit_load_base_idx
                        goto .done
                    end
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke get_ident_reg
                    if r0 <u GP_SLOT_LIMIT then
                        s_aux2 := r0
                        a0 := s_aux
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke sema.type_ptr
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        if kind == defs.TY_PTR then
                            goto .idx_dyn_p
                        elseif kind == defs.TY_CONST_PTR then
                        .idx_dyn_p:
                            a0 := s_aux
                            a1 := s_depth
                            invoke expr
                            a0 = mem32[s_np + defs.AstNode.type_id]
                            a1 = REG_SEL_T0
                            a2 := s_aux2
                            invoke emit_load_base_idx
                            goto .done
                        end
                    end
                end
                a0 := s_id
                a1 := s_depth
                invoke addr_expr
                a0 = mem32[s_np + defs.AstNode.type_id]
                invoke load_typed_t0
                goto .done
            end

            if kind == defs.NK_BINARY then
                a0 := s_id
                invoke try_eval_int_const
                if r0 ~= 0 then
                    a0 := r1
                    invoke load_imm_t0
                    goto .done
                end
                s_aux = mem32[s_np + defs.AstNode.op]

                // Short-circuit AND
                if s_aux == defs.OP_AND then
                    invoke alloc_lbl
                    s_aux2 := r0
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke expr
                    addr.near @a0, s_if_t0_z_goto
                    invoke sys.out_cstr
                    a0 := s_aux2
                    invoke sys.out_u64
                    invoke sys.out_nl
                    addr.near @a0, s_end_nl
                    invoke sys.out_cstr
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 := s_depth
                    invoke expr
                    addr.near @a0, s_lbl_def
                    invoke sys.out_cstr
                    a0 := s_aux2
                    invoke sys.out_u64
                    addr.near @a0, s_colon_nl
                    invoke sys.out_cstr
                    goto .done
                end

                // Short-circuit OR
                if s_aux == defs.OP_OR then
                    invoke alloc_lbl
                    s_aux2 := r0
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke expr
                    addr.near @a0, s_if_t0_nz_goto
                    invoke sys.out_cstr
                    a0 := s_aux2
                    invoke sys.out_u64
                    invoke sys.out_nl
                    addr.near @a0, s_end_nl
                    invoke sys.out_cstr
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 := s_depth
                    invoke expr
                    addr.near @a0, s_lbl_def
                    invoke sys.out_cstr
                    a0 := s_aux2
                    invoke sys.out_u64
                    addr.near @a0, s_colon_nl
                    invoke sys.out_cstr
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
                        invoke sema.type_ptr
                        kind = mem32[r0 + defs.TypeDesc.elem]
                        mem64[stack + frame.b_kind] = kind
                        kind = mem32[r0 + defs.TypeDesc.count]
                        mem64[stack + frame.idx_r] = kind

                        a0 = mem32[s_np + defs.AstNode.b]
                        invoke is_simple_vec_rhs
                        if r0 ~= 0 then
                            a0 = mem32[s_np + defs.AstNode.a]
                            a1 := s_depth
                            a2 = mem64[state + defs.State.cur_vdepth]
                            invoke vec_expr
                            a0 = mem32[s_np + defs.AstNode.b]
                            a1 = mem64[stack + frame.idx_r]
                            invoke emit_simple_vec_rhs_v1
                            if s_aux == defs.OP_NEQ then
                                a0 = 1
                            else
                                a0 = 0
                            end
                            a1 = mem64[stack + frame.b_kind]
                            a2 = mem64[stack + frame.idx_r]
                            invoke emit_vec_eq
                            goto .done
                        end

                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        a2 = mem64[state + defs.State.cur_vdepth]
                        invoke vec_expr
                        addr.near @a0, s_addr_t1_v
                        invoke sys.out_cstr
                        a0 = mem64[state + defs.State.cur_vdepth]
                        invoke sys.out_u64
                        invoke sys.out_nl
                        a0 = 0
                        a1 = 1
                        a2 = mem64[stack + frame.idx_r]
                        invoke emit_vec_store_ptr

                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_depth
                        a2 = mem64[state + defs.State.cur_vdepth]
                        a2 += 1
                        invoke vec_expr
                        addr.near @a0, s_vec_mov_10
                        invoke sys.out_cstr

                        addr.near @a0, s_addr_t0_v
                        invoke sys.out_cstr
                        a0 = mem64[state + defs.State.cur_vdepth]
                        invoke sys.out_u64
                        invoke sys.out_nl
                        a0 = 0
                        a1 = 0
                        a2 = mem64[stack + frame.idx_r]
                        invoke emit_vec_load_ptr

                        if s_aux == defs.OP_NEQ then
                            a0 = 1
                        else
                            a0 = 0
                        end
                        a1 = mem64[stack + frame.b_kind]
                        a2 = mem64[stack + frame.idx_r]
                        invoke emit_vec_eq
                        goto .done
                    end
                end

                // Constant or runtime shifts
                if s_aux == defs.OP_SHL then
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke get_const_shift
                    if r1 ~= 0 then
                        s_aux2 := r0
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        invoke expr
                        a0 = 0
                        a1 = mem32[s_np + defs.AstNode.type_id]
                        a2 := s_aux2
                        invoke shift_t0
                    else
                        a0 := s_np
                        a1 := s_depth
                        invoke bin_operands
                        a0 = 0
                        a1 = mem32[s_np + defs.AstNode.type_id]
                        invoke var_shift_t0_t1
                    end
                    goto .done
                end

                if s_aux == defs.OP_SHR then
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke get_const_shift
                    if r1 ~= 0 then
                        s_aux2 := r0
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        invoke expr
                        a0 = 1
                        a1 = mem32[s_np + defs.AstNode.type_id]
                        a2 := s_aux2
                        invoke shift_t0
                    else
                        a0 := s_np
                        a1 := s_depth
                        invoke bin_operands
                        a0 = 1
                        a1 = mem32[s_np + defs.AstNode.type_id]
                        invoke var_shift_t0_t1
                    end
                    goto .done
                end

                // Fast path for integer + / - with small immediate (0..4095), incl. commutative `imm + x`
                if s_aux == defs.OP_ADD then
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke sema.type_ptr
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
                                    addr.near @a0, s_t0_add_imm
                                    invoke sys.out_cstr
                                    a0 := s_aux2
                                    invoke sys.out_u64
                                    invoke sys.out_nl
                                    a0 = mem32[s_np + defs.AstNode.type_id]
                                    invoke normalize_t0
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
                                    addr.near @a0, s_t0_add_imm
                                    invoke sys.out_cstr
                                    a0 := s_aux2
                                    invoke sys.out_u64
                                    invoke sys.out_nl
                                    a0 = mem32[s_np + defs.AstNode.type_id]
                                    invoke normalize_t0
                                end
                                goto .done
                            end
                        end
                    end
                elseif s_aux == defs.OP_SUB then
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke sema.type_ptr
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
                                    addr.near @a0, s_t0_sub_imm
                                    invoke sys.out_cstr
                                    a0 := s_aux2
                                    invoke sys.out_u64
                                    invoke sys.out_nl
                                    a0 = mem32[s_np + defs.AstNode.type_id]
                                    invoke normalize_t0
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
                                    if s_aux == defs.OP_BITAND then
                                        addr.near @a0, s_t0_and_imm
                                    elseif s_aux == defs.OP_BITOR then
                                        addr.near @a0, s_t0_or_imm
                                    else
                                        addr.near @a0, s_t0_xor_imm
                                    end
                                    invoke sys.out_cstr
                                    a0 := s_aux2
                                    invoke sys.out_u64
                                    invoke sys.out_nl
                                    a0 = mem32[s_np + defs.AstNode.type_id]
                                    invoke normalize_t0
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
                    invoke get_pow2_mul_shift
                    if r1 ~= 0 then
                        s_aux2 := r0
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        invoke expr
                        if s_aux2 ~= 0 then
                            addr.near @a0, s_t0_shl
                            invoke sys.out_cstr
                            a0 := s_aux2
                            invoke sys.out_u64
                            invoke sys.out_nl
                        end
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        invoke normalize_t0
                        goto .done
                    end
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 = mem32[s_np + defs.AstNode.type_id]
                    invoke get_pow2_mul_shift
                    if r1 ~= 0 then
                        s_aux2 := r0
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_depth
                        invoke expr
                        if s_aux2 ~= 0 then
                            addr.near @a0, s_t0_shl
                            invoke sys.out_cstr
                            a0 := s_aux2
                            invoke sys.out_u64
                            invoke sys.out_nl
                        end
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        invoke normalize_t0
                        goto .done
                    end
                end

                // Direct-register RHS fast path for non-float binary ALU (`t0 <op>= r_sR`)
                if s_aux >=u defs.OP_ADD then
                    if s_aux <=u defs.OP_BITXOR then
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        invoke sema.type_ptr
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        if kind ~= defs.TY_FLOAT then
                            a0 = mem32[s_np + defs.AstNode.b]
                            invoke get_ident_reg
                            if r0 <u GP_SLOT_LIMIT then
                                s_aux2 := r0
                                a0 = mem32[s_np + defs.AstNode.a]
                                a1 := s_depth
                                invoke expr
                                match s_aux
                                when defs.OP_ADD then
                                    addr.near @a0, s_t0_add_rs
                                when defs.OP_SUB then
                                    addr.near @a0, s_t0_sub_rs
                                when defs.OP_MUL then
                                    addr.near @a0, s_t0_mul_rs
                                when defs.OP_BITAND then
                                    addr.near @a0, s_t0_and_rs
                                when defs.OP_BITOR then
                                    addr.near @a0, s_t0_or_rs
                                else
                                    addr.near @a0, s_t0_xor_rs
                                end
                                invoke sys.out_cstr
                                a0 := s_aux2
                                invoke sys.out_u64
                                invoke sys.out_nl
                                match s_aux
                                when defs.OP_ADD, defs.OP_SUB, defs.OP_MUL then
                                    a0 = mem32[s_np + defs.AstNode.type_id]
                                    invoke normalize_t0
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
                            addr.near @a1, s_at_t0
                            a2 = 1
                            a3 = 0
                            invoke emit_fp_gp_xfer
                            goto .done
                        elseif kind == defs.TY_ID_F64 then
                            a0 := s_id
                            a1 := s_depth
                            a2 = 0
                            invoke fp_expr
                            a0 = 0
                            addr.near @a1, s_at_t0
                            a2 = 0
                            a3 = 0
                            invoke emit_fp_gp_xfer
                            goto .done
                        end
                    end
                end

                a0 := s_np
                a1 := s_depth
                invoke bin_operands

                if s_aux == defs.OP_ADD then
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke sema.type_ptr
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
                        addr.near @a0, s_t0_add_t1
                        invoke sys.out_cstr
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        invoke normalize_t0
                    end
                elseif s_aux == defs.OP_SUB then
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke sema.type_ptr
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
                        addr.near @a0, s_t0_sub_t1
                        invoke sys.out_cstr
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        invoke normalize_t0
                    end
                elseif s_aux == defs.OP_MUL then
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke sema.type_ptr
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
                        addr.near @a0, s_t0_mul_t1
                        invoke sys.out_cstr
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        invoke normalize_t0
                    end
                elseif s_aux == defs.OP_DIV then
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke sema.type_ptr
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
                    addr.near @a0, s_t0_and_t1
                    invoke sys.out_cstr
                elseif s_aux == defs.OP_BITOR then
                    addr.near @a0, s_t0_or_t1
                    invoke sys.out_cstr
                elseif s_aux == defs.OP_BITXOR then
                    addr.near @a0, s_t0_xor_t1
                    invoke sys.out_cstr
                else
                    // Comparisons: check if LHS is float, signed int, or unsigned
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke parser.node_ptr
                    s_aux2 = mem32[r0 + defs.AstNode.type_id]
                    a0 := s_aux2
                    invoke sema.type_ptr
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
                        addr.near @a0, s_cmp_eq
                        invoke sys.out_cstr
                    elseif s_aux == defs.OP_NEQ then
                        addr.near @a0, s_cmp_neq
                        invoke sys.out_cstr
                    elseif kind == defs.TY_INT then
                        if s_aux == defs.OP_LT then
                            addr.near @a0, s_cmp_lts
                        elseif s_aux == defs.OP_LE then
                            addr.near @a0, s_cmp_les
                        elseif s_aux == defs.OP_GT then
                            addr.near @a0, s_cmp_gts
                        else
                            addr.near @a0, s_cmp_ges
                        end
                        invoke sys.out_cstr
                    else
                        if s_aux == defs.OP_LT then
                            addr.near @a0, s_cmp_ltu
                        elseif s_aux == defs.OP_LE then
                            addr.near @a0, s_cmp_leu
                        elseif s_aux == defs.OP_GT then
                            addr.near @a0, s_cmp_gtu
                        else
                            addr.near @a0, s_cmp_geu
                        end
                        invoke sys.out_cstr
                    end
                end
                goto .done
            end

            if kind == defs.NK_CALL then
                kind = mem32[s_np + defs.AstNode.op]
                if kind == defs.INTR_VEC_DOT then
                    s_aux = mem32[s_np + defs.AstNode.b]
                    a0 := s_aux
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    invoke sema.type_ptr
                    kind = mem32[r0 + defs.TypeDesc.elem]
                    mem64[stack + frame.b_kind] = kind
                    kind = mem32[r0 + defs.TypeDesc.count]
                    mem64[stack + frame.idx_r] = kind

                    a0 := s_aux
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.next]
                    invoke is_simple_vec_rhs
                    if r0 ~= 0 then
                        a0 := s_aux
                        a1 := s_depth
                        a2 = mem64[state + defs.State.cur_vdepth]
                        invoke vec_expr
                        a0 := s_aux
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.next]
                        a1 = mem64[stack + frame.idx_r]
                        invoke emit_simple_vec_rhs_v1
                        a0 = mem64[stack + frame.b_kind]
                        a1 = mem64[stack + frame.idx_r]
                        invoke emit_vec_dot
                        goto .done
                    end

                    a0 := s_aux
                    a1 := s_depth
                    a2 = mem64[state + defs.State.cur_vdepth]
                    invoke vec_expr
                    addr.near @a0, s_addr_t1_v
                    invoke sys.out_cstr
                    a0 = mem64[state + defs.State.cur_vdepth]
                    invoke sys.out_u64
                    invoke sys.out_nl
                    a0 = 0
                    a1 = 1
                    a2 = mem64[stack + frame.idx_r]
                    invoke emit_vec_store_ptr

                    a0 := s_aux
                    invoke parser.node_ptr
                    s_aux = mem32[r0 + defs.AstNode.next]
                    a0 := s_aux
                    a1 := s_depth
                    a2 = mem64[state + defs.State.cur_vdepth]
                    a2 += 1
                    invoke vec_expr
                    addr.near @a0, s_vec_mov_10
                    invoke sys.out_cstr

                    addr.near @a0, s_addr_t0_v
                    invoke sys.out_cstr
                    a0 = mem64[state + defs.State.cur_vdepth]
                    invoke sys.out_u64
                    invoke sys.out_nl
                    a0 = 0
                    a1 = 0
                    a2 = mem64[stack + frame.idx_r]
                    invoke emit_vec_load_ptr

                    a0 = mem64[stack + frame.b_kind]
                    a1 = mem64[stack + frame.idx_r]
                    invoke emit_vec_dot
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
                invoke can_inline_leaf
                if r0 ~= 0 then
                    mem64[stack + frame.b_kind] = r0 // mode (INL_EXPR or INL_STMTS)
                    mem64[stack + frame.idx_r] = r1  // fn_id
                    a0 := s_id
                    a1 := r1
                    a2 := s_depth
                    invoke bind_inline_args
                    s_aux := r0 // next_d
                    kind = mem64[stack + frame.b_kind]
                    if kind == defs.INL_EXPR then
                        a0 = mem64[stack + frame.idx_r]
                        invoke inl_single_ret_expr
                        a0 := r0
                        a1 := s_aux
                        invoke expr
                    else
                        invoke alloc_lbl
                        mem64[stack + frame.b_kind] = r0 // ret_lbl
                        invoke cur_inl_frame
                        op = mem64[stack + frame.b_kind]
                        mem64[r0 + defs.InlFrame.ret_lbl] = op
                        a0 = mem64[stack + frame.idx_r]
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.c]
                        a1 := s_aux
                        a2 = 1 // is_tail = 1
                        invoke stmt
                        addr.near @a0, s_lbl_def
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.b_kind]
                        invoke sys.out_u64
                        addr.near @a0, s_colon_nl
                        invoke sys.out_cstr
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
                    addr.near @a0, s_t0_mov_r0
                    invoke sys.out_cstr
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke normalize_t0
                end
            end
        .done:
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
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        let s_np @ abi.s0, s_depth @ abi.s1, s_intr @ abi.s2, s_lbl1 @ abi.s3, s_lbl2 @ abi.s4
        let tmp @ abi.t0
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(arg0: u64, arg1: u64, arg2: u64, lbl3: u64), align 16
            s_depth := a1
            invoke parser.node_ptr
            s_np := r0
            s_intr = mem32[s_np + defs.AstNode.op]

            // 0-arg barriers
            if s_intr == defs.INTR_FENCE_R then
                addr.near @a0, s_bar_r
                invoke sys.out_cstr
                goto .done
            elseif s_intr == defs.INTR_FENCE_W then
                addr.near @a0, s_bar_w
                invoke sys.out_cstr
                goto .done
            elseif s_intr == defs.INTR_FENCE_RW then
                addr.near @a0, s_bar_rw
                invoke sys.out_cstr
                goto .done
            elseif s_intr == defs.INTR_FENCE_IO then
                addr.near @a0, s_bar_io
                invoke sys.out_cstr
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
                addr.near @a0, s_spill_e
                invoke sys.out_cstr
                a0 := s_depth
                invoke sys.out_u64
                addr.near @a0, s_spill_e_end
                invoke sys.out_cstr
                // arg1 (expected) -> e<depth+1>
                a0 = mem64[stack + frame.arg1]
                a1 := s_depth
                a1 += 1
                invoke expr
                addr.near @a0, s_spill_e
                invoke sys.out_cstr
                a0 := s_depth
                a0 += 1
                invoke sys.out_u64
                addr.near @a0, s_spill_e_end
                invoke sys.out_cstr
                // arg2 (desired) -> t0
                a0 = mem64[stack + frame.arg2]
                a1 := s_depth
                a1 += 2
                invoke expr
                // Reload ptr -> a0, expected -> t1
                addr.near @a0, s_ld_arg_pfx
                invoke sys.out_cstr
                a0 = 0
                invoke sys.out_u64
                addr.near @a0, s_ld_arg_mid
                invoke sys.out_cstr
                a0 := s_depth
                invoke sys.out_u64
                addr.near @a0, s_rbrack_nl
                invoke sys.out_cstr
                addr.near @a0, s_reload_t1_e
                invoke sys.out_cstr
                a0 := s_depth
                a0 += 1
                invoke sys.out_u64
                addr.near @a0, s_rbrack_nl
                invoke sys.out_cstr

                invoke alloc_lbl
                s_lbl1 := r0
                invoke alloc_lbl
                s_lbl2 := r0
                invoke alloc_lbl
                mem64[stack + frame.lbl3] = r0
                if s_intr == defs.INTR_ATOMIC_CAS_U32 then
                    addr.near @a0, s_cas32_1
                    invoke sys.out_cstr
                    a0 := s_lbl1
                    invoke sys.out_u64
                    addr.near @a0, s_cas32_2
                    invoke sys.out_cstr
                    a0 := s_lbl2
                    invoke sys.out_u64
                    addr.near @a0, s_cas32_3
                    invoke sys.out_cstr
                    a0 := s_lbl1
                    invoke sys.out_u64
                    addr.near @a0, s_cas32_4
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.lbl3]
                    invoke sys.out_u64
                    addr.near @a0, s_cas32_5
                    invoke sys.out_cstr
                    a0 := s_lbl2
                    invoke sys.out_u64
                    addr.near @a0, s_cas32_6
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.lbl3]
                    invoke sys.out_u64
                    addr.near @a0, s_cas32_7
                    invoke sys.out_cstr
                else
                    addr.near @a0, s_cas64_1
                    invoke sys.out_cstr
                    a0 := s_lbl1
                    invoke sys.out_u64
                    addr.near @a0, s_cas64_2
                    invoke sys.out_cstr
                    a0 := s_lbl2
                    invoke sys.out_u64
                    addr.near @a0, s_cas64_3
                    invoke sys.out_cstr
                    a0 := s_lbl1
                    invoke sys.out_u64
                    addr.near @a0, s_cas64_4
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.lbl3]
                    invoke sys.out_u64
                    addr.near @a0, s_cas64_5
                    invoke sys.out_cstr
                    a0 := s_lbl2
                    invoke sys.out_u64
                    addr.near @a0, s_cas64_6
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.lbl3]
                    invoke sys.out_u64
                    addr.near @a0, s_cas64_7
                    invoke sys.out_cstr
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
                        addr.near @a0, s_rol32_pfx
                    when defs.INTR_ROL64 then
                        addr.near @a0, s_rol64_pfx
                    when defs.INTR_ROR32 then
                        addr.near @a0, s_ror32_pfx
                    else
                        addr.near @a0, s_ror64_pfx
                    end
                    invoke sys.out_cstr
                    a0 := s_lbl1
                    invoke sys.out_u64
                    addr.near @a0, s_rparen_nl
                    invoke sys.out_cstr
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
                    addr.near @a0, s_t1_mov_t0
                    invoke sys.out_cstr
                    a0 := s_lbl1
                    a1 := s_lbl2
                    invoke load_rhs_t0
                else
                    // arg0 -> e<depth>, arg1 -> t0, reload arg0 -> t1
                    a0 = mem64[stack + frame.arg0]
                    a1 := s_depth
                    invoke expr
                    addr.near @a0, s_spill_e
                    invoke sys.out_cstr
                    a0 := s_depth
                    invoke sys.out_u64
                    addr.near @a0, s_spill_e_end
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.arg1]
                    a1 := s_depth
                    a1 += 1
                    invoke expr
                    addr.near @a0, s_reload_t1_e
                    invoke sys.out_cstr
                    a0 := s_depth
                    invoke sys.out_u64
                    addr.near @a0, s_rbrack_nl
                    invoke sys.out_cstr
                end

                match s_intr
                when defs.INTR_MMIO_WRITE8 then
                    addr.near @a0, s_mmio_w8
                    invoke sys.out_cstr
                when defs.INTR_MMIO_WRITE16 then
                    addr.near @a0, s_mmio_w16
                    invoke sys.out_cstr
                when defs.INTR_MMIO_WRITE32 then
                    addr.near @a0, s_mmio_w32
                    invoke sys.out_cstr
                when defs.INTR_MMIO_WRITE64 then
                    addr.near @a0, s_mmio_w64
                    invoke sys.out_cstr
                when defs.INTR_ATOMIC_STORE_REL_U32 then
                    addr.near @a0, s_ast_u32
                    invoke sys.out_cstr
                when defs.INTR_ATOMIC_STORE_REL_U64 then
                    addr.near @a0, s_ast_u64
                    invoke sys.out_cstr
                when defs.INTR_ATOMIC_FETCH_ADD_U32 then
                    invoke alloc_lbl
                    s_lbl1 := r0
                    addr.near @a0, s_afa32_1
                    invoke sys.out_cstr
                    a0 := s_lbl1
                    invoke sys.out_u64
                    addr.near @a0, s_afa32_2
                    invoke sys.out_cstr
                    a0 := s_lbl1
                    invoke sys.out_u64
                    addr.near @a0, s_afa32_3
                    invoke sys.out_cstr
                when defs.INTR_ATOMIC_FETCH_ADD_U64 then
                    invoke alloc_lbl
                    s_lbl1 := r0
                    addr.near @a0, s_afa64_1
                    invoke sys.out_cstr
                    a0 := s_lbl1
                    invoke sys.out_u64
                    addr.near @a0, s_afa64_2
                    invoke sys.out_cstr
                    a0 := s_lbl1
                    invoke sys.out_u64
                    addr.near @a0, s_afa64_3
                    invoke sys.out_cstr
                when defs.INTR_MUL_WIDE_U64 then
                    addr.near @a0, s_mul_wu64
                    invoke sys.out_cstr
                when defs.INTR_MUL_WIDE_I64 then
                    addr.near @a0, s_mul_wi64
                    invoke sys.out_cstr
                when defs.INTR_DIVMOD_U64 then
                    addr.near @a0, s_dm_u64
                    invoke sys.out_cstr
                when defs.INTR_DIVMOD_I64 then
                    invoke alloc_lbl
                    s_lbl1 := r0
                    invoke alloc_lbl
                    s_lbl2 := r0
                    addr.near @a0, s_dm_i64_1
                    invoke sys.out_cstr
                    a0 := s_lbl1
                    invoke sys.out_u64
                    addr.near @a0, s_dm_i64_2
                    invoke sys.out_cstr
                    a0 := s_lbl2
                    invoke sys.out_u64
                    addr.near @a0, s_dm_i64_3
                    invoke sys.out_cstr
                    a0 := s_lbl1
                    invoke sys.out_u64
                    addr.near @a0, s_dm_i64_4
                    invoke sys.out_cstr
                    a0 := s_lbl2
                    invoke sys.out_u64
                    addr.near @a0, s_dm_i64_5
                    invoke sys.out_cstr
                end
                goto .done
            end

            // 1-arg: bswap*, clz*, ctz*, popcnt*, mmio_read*, atomic_load_acq_*
            a0 = mem64[stack + frame.arg0]
            a1 := s_depth
            invoke expr
            match s_intr
            when defs.INTR_BSWAP16 then
                addr.near @a0, s_bswap16
            when defs.INTR_BSWAP32 then
                addr.near @a0, s_bswap32
            when defs.INTR_BSWAP64 then
                addr.near @a0, s_bswap64
            when defs.INTR_CLZ32 then
                addr.near @a0, s_clz32
            when defs.INTR_CLZ64 then
                addr.near @a0, s_clz64
            when defs.INTR_CTZ32 then
                addr.near @a0, s_ctz32
            when defs.INTR_CTZ64 then
                addr.near @a0, s_ctz64
            when defs.INTR_POPCNT32 then
                addr.near @a0, s_popcnt32
            when defs.INTR_POPCNT64 then
                addr.near @a0, s_popcnt64
            when defs.INTR_MMIO_READ8 then
                addr.near @a0, s_mmio_r8
            when defs.INTR_MMIO_READ16 then
                addr.near @a0, s_mmio_r16
            when defs.INTR_MMIO_READ32 then
                addr.near @a0, s_mmio_r32
            when defs.INTR_MMIO_READ64 then
                addr.near @a0, s_mmio_r64
            when defs.INTR_ATOMIC_LOAD_ACQ_U32 then
                addr.near @a0, s_ald_u32
            when defs.INTR_ATOMIC_LOAD_ACQ_U64 then
                addr.near @a0, s_ald_u64
            else
                goto .done
            end
            invoke sys.out_cstr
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
                addr.near @a0, s_reg_a0
            when defs.ASM_ROLE_ARG1 then
                addr.near @a0, s_reg_a1
            when defs.ASM_ROLE_ARG2 then
                addr.near @a0, s_reg_a2
            when defs.ASM_ROLE_ARG3 then
                addr.near @a0, s_reg_a3
            when defs.ASM_ROLE_ARG4 then
                addr.near @a0, s_reg_a4
            when defs.ASM_ROLE_ARG5 then
                addr.near @a0, s_reg_a5
            when defs.ASM_ROLE_RET0 then
                addr.near @a0, s_reg_r0
            when defs.ASM_ROLE_RET1 then
                addr.near @a0, s_reg_r1
            when defs.ASM_ROLE_T0 then
                addr.near @a0, s_reg_t0
            else
                addr.near @a0, s_reg_t1
            end
            invoke sys.out_cstr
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
                addr.near @a0, s_role_a0
            when defs.ASM_ROLE_ARG1 then
                addr.near @a0, s_role_a1
            when defs.ASM_ROLE_ARG2 then
                addr.near @a0, s_role_a2
            when defs.ASM_ROLE_ARG3 then
                addr.near @a0, s_role_a3
            when defs.ASM_ROLE_ARG4 then
                addr.near @a0, s_role_a4
            when defs.ASM_ROLE_ARG5 then
                addr.near @a0, s_role_a5
            when defs.ASM_ROLE_RET0 then
                addr.near @a0, s_role_r0
            when defs.ASM_ROLE_RET1 then
                addr.near @a0, s_role_r1
            when defs.ASM_ROLE_T0 then
                addr.near @a0, s_role_t0
            else
                addr.near @a0, s_role_t1
            end
            invoke sys.out_cstr
        end
        ret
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
                addr.near @a0, s_ind12
                invoke sys.out_cstr
                tmp = mem64[stack + frame.bnp]
                a0 = mem64[tmp + defs.AstNode.val]
                invoke emit_asm_role_reg
                addr.near @a0, s_mov_t0_nl
                invoke sys.out_cstr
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
                    addr.near @a0, s_spill_e
                    invoke sys.out_cstr
                    a0 := s_depth
                    a0 += s_idx
                    invoke sys.out_u64
                    addr.near @a0, s_spill_e_end
                    invoke sys.out_cstr
                    s_idx += 1
                end
                s_idx = 0
                s_cur = mem32[s_np + defs.AstNode.a]
                while s_cur ~= 0 do
                    a0 := s_cur
                    invoke parser.node_ptr
                    mem64[stack + frame.bnp] = r0
                    s_cur = mem32[r0 + defs.AstNode.next]
                    addr.near @a0, s_ind12
                    invoke sys.out_cstr
                    tmp = mem64[stack + frame.bnp]
                    a0 = mem64[tmp + defs.AstNode.val]
                    invoke emit_asm_role_reg
                    addr.near @a0, s_ld_arg_mid
                    invoke sys.out_cstr
                    a0 := s_depth
                    a0 += s_idx
                    invoke sys.out_u64
                    addr.near @a0, s_rbrack_nl
                    invoke sys.out_cstr
                    s_idx += 1
                end
            end

            // Emit `let <alias> @ abi.<role>` for each in and out binding
            s_cur = mem32[s_np + defs.AstNode.a]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                mem64[stack + frame.bnp] = r0
                s_cur = mem32[r0 + defs.AstNode.next]
                addr.near @a0, s_let_ind12
                invoke sys.out_cstr
                tmp = mem64[stack + frame.bnp]
                a0 = mem64[tmp + defs.AstNode.ptr]
                a1 = mem64[tmp + defs.AstNode.len]
                invoke sys.out_bytes
                addr.near @a0, s_sp_at_sp
                invoke sys.out_cstr
                tmp = mem64[stack + frame.bnp]
                a0 = mem64[tmp + defs.AstNode.val]
                invoke emit_asm_role_abi
                invoke sys.out_nl
            end
            s_cur = mem32[s_np + defs.AstNode.b]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                mem64[stack + frame.bnp] = r0
                s_cur = mem32[r0 + defs.AstNode.next]
                addr.near @a0, s_let_ind12
                invoke sys.out_cstr
                tmp = mem64[stack + frame.bnp]
                a0 = mem64[tmp + defs.AstNode.ptr]
                a1 = mem64[tmp + defs.AstNode.len]
                invoke sys.out_bytes
                addr.near @a0, s_sp_at_sp
                invoke sys.out_cstr
                tmp = mem64[stack + frame.bnp]
                a0 = mem64[tmp + defs.AstNode.val]
                invoke emit_asm_role_abi
                invoke sys.out_nl
            end

            // Emit raw payload
            a0 = mem64[s_np + defs.AstNode.ptr]
            a1 = mem64[s_np + defs.AstNode.len]
            if a1 ~= 0 then
                invoke sys.out_bytes
                invoke sys.out_nl
            end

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
                    addr.near @a0, s_t0_mov_pfx
                    invoke sys.out_cstr
                    tmp = mem64[stack + frame.bnp]
                    a0 = mem64[tmp + defs.AstNode.val]
                    invoke emit_asm_role_reg
                    invoke sys.out_nl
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
                            invoke normalize_t0
                            a0 = mem64[stack + frame.slot]
                            invoke store_slot_t0
                        end
                    end
                end
                s_idx += 1
            end
        end
        ret
    end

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
                invoke sema.type_ptr
                s_sz = mem32[r0 + defs.TypeDesc.size]
                if s_sz ~= 0 then
                    if s_sz <=u 64 then
                        // Unrolled inline zero stores (zero branches, zero memset call)
                        addr.near @a0, s_t0_zero
                        invoke sys.out_cstr
                        addr.near @a0, s_reload_t1_e
                        invoke sys.out_cstr
                        a0 := s_depth
                        invoke sys.out_u64
                        addr.near @a0, s_rbrack_nl
                        invoke sys.out_cstr

                        tmp = 0
                        mem64[stack + frame.off] = tmp
                    .z_u64:
                        tmp = mem64[stack + frame.off]
                        tmp2 := tmp
                        tmp2 += 8
                        if tmp2 <=u s_sz then
                            if tmp == 0 then
                                addr.near @a0, s_st_64
                                invoke sys.out_cstr
                            else
                                addr.near @a0, s_st64_off
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.off]
                                invoke sys.out_u64
                                addr.near @a0, s_spill_e_end
                                invoke sys.out_cstr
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
                                addr.near @a0, s_st_32
                                invoke sys.out_cstr
                            else
                                addr.near @a0, s_st32_off
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.off]
                                invoke sys.out_u64
                                addr.near @a0, s_spill_e_end
                                invoke sys.out_cstr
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
                                addr.near @a0, s_st_16
                                invoke sys.out_cstr
                            else
                                addr.near @a0, s_st16_off
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.off]
                                invoke sys.out_u64
                                addr.near @a0, s_spill_e_end
                                invoke sys.out_cstr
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
                                addr.near @a0, s_st_8
                                invoke sys.out_cstr
                            else
                                addr.near @a0, s_st8_off
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.off]
                                invoke sys.out_u64
                                addr.near @a0, s_spill_e_end
                                invoke sys.out_cstr
                            end
                        end
                    else
                        // Inline zeroing loop for large structs (> 64 bytes)
                        invoke alloc_lbl
                        mem64[stack + frame.lbl] = r0
                        addr.near @a0, s_a0_zero
                        invoke sys.out_cstr
                        addr.near @a0, s_reload_t0_e
                        invoke sys.out_cstr
                        a0 := s_depth
                        invoke sys.out_u64
                        addr.near @a0, s_rbrack_nl
                        invoke sys.out_cstr
                        a0 := s_sz
                        invoke load_imm_t1
                        addr.near @a0, s_lbl_def
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.lbl]
                        invoke sys.out_u64
                        addr.near @a0, s_colon_nl
                        invoke sys.out_cstr
                        addr.near @a0, s_zloop_body
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.lbl]
                        invoke sys.out_u64
                        invoke sys.out_nl
                        addr.near @a0, s_end_nl
                        invoke sys.out_cstr
                        // Tail bytes if s_sz & 7 ~= 0
                        tmp := s_sz
                        tmp &= 4
                        if tmp ~= 0 then
                            addr.near @a0, s_zloop_tail4
                            invoke sys.out_cstr
                        end
                        tmp := s_sz
                        tmp &= 2
                        if tmp ~= 0 then
                            addr.near @a0, s_zloop_tail2
                            invoke sys.out_cstr
                        end
                        tmp := s_sz
                        tmp &= 1
                        if tmp ~= 0 then
                            addr.near @a0, s_zloop_tail1
                            invoke sys.out_cstr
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
                    addr.near @a0, s_reload_t0_e
                    invoke sys.out_cstr
                    a0 := s_depth
                    invoke sys.out_u64
                    addr.near @a0, s_rbrack_nl
                    invoke sys.out_cstr
                    s_sz = mem64[s_fp + defs.AstNode.val]
                    if s_sz ~= 0 then
                        tmp = 4095
                        if s_sz <=u tmp then
                            addr.near @a0, s_t0_add_imm
                            invoke sys.out_cstr
                            a0 := s_sz
                            invoke sys.out_u64
                            invoke sys.out_nl
                        else
                            a0 := s_sz
                            invoke load_imm_t1
                            addr.near @a0, s_t0_add_t1
                            invoke sys.out_cstr
                        end
                    end
                    addr.near @a0, s_spill_e
                    invoke sys.out_cstr
                    a0 := s_depth
                    a0 += 1
                    invoke sys.out_u64
                    addr.near @a0, s_spill_e_end
                    invoke sys.out_cstr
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
                        invoke vec_expr
                        addr.near @a0, s_reload_t1_e
                        invoke sys.out_cstr
                        a0 := s_depth
                        invoke sys.out_u64
                        addr.near @a0, s_rbrack_nl
                        invoke sys.out_cstr
                        s_sz = mem64[s_fp + defs.AstNode.val]
                        if s_sz ~= 0 then
                            tmp = 4095
                            if s_sz <=u tmp then
                                addr.near @a0, s_t1_add_imm
                                invoke sys.out_cstr
                                a0 := s_sz
                                invoke sys.out_u64
                                invoke sys.out_nl
                            else
                                addr.near @a0, s_movi_a0
                                invoke sys.out_cstr
                                a0 := s_sz
                                invoke sys.out_u64
                                invoke sys.out_nl
                                addr.near @a0, s_t1_add_a0
                                invoke sys.out_cstr
                            end
                        end
                        a0 = mem32[s_fp + defs.AstNode.type_id]
                        invoke sema.type_ptr
                        a2 = mem32[r0 + defs.TypeDesc.count]
                        a0 = 0
                        a1 = 1
                        invoke emit_vec_store_ptr
                    else
                    a0 = mem64[stack + frame.vnode]
                    a1 := s_depth
                    a1 += 1
                    invoke expr
                    addr.near @a0, s_reload_t1_e
                    invoke sys.out_cstr
                    a0 := s_depth
                    invoke sys.out_u64
                    addr.near @a0, s_rbrack_nl
                    invoke sys.out_cstr
                    s_sz = mem64[s_fp + defs.AstNode.val]
                    if s_sz ~= 0 then
                        tmp = 4095
                        if s_sz <=u tmp then
                            addr.near @a0, s_t1_add_imm
                            invoke sys.out_cstr
                            a0 := s_sz
                            invoke sys.out_u64
                            invoke sys.out_nl
                        else
                            addr.near @a0, s_movi_a0
                            invoke sys.out_cstr
                            a0 := s_sz
                            invoke sys.out_u64
                            invoke sys.out_nl
                            addr.near @a0, s_t1_add_a0
                            invoke sys.out_cstr
                        end
                    end
                    a0 = mem32[s_fp + defs.AstNode.type_id]
                    invoke store_typed_t1_t0
                    end
                end
                s_cur = mem32[s_fp + defs.AstNode.next]
            end
        end
        ret
    end

// ---- Statement Emitter: stmt(node_id, depth, is_tail) ----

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
                    invoke sys.alloc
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
                    invoke emit_loc
                    kind = mem32[s_np + defs.AstNode.kind]
                end
            end

            if kind == defs.NK_LOCAL then
                op = mem64[state + defs.State.inl_depth]
                if op ~= 0 then
                    s_aux = mem32[s_np + defs.AstNode.b]
                    if s_aux ~= 0 then
                        a0 := s_aux
                        a1 := s_depth
                        invoke expr
                    else
                        addr.near @a0, s_t0_zero
                        invoke sys.out_cstr
                    end
                    a0 = mem32[s_np + defs.AstNode.d]
                    invoke emit_inl_store_t0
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
                        addr.near @a0, s_addr_l
                        invoke sys.out_cstr
                        a0 := s_aux2
                        invoke sys.out_u64
                        invoke sys.out_nl
                        addr.near @a0, s_spill_e
                        invoke sys.out_cstr
                        a0 := s_depth
                        invoke sys.out_u64
                        addr.near @a0, s_spill_e_end
                        invoke sys.out_cstr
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
                        invoke vec_expr
                        addr.near @a0, s_addr_t1_l
                        invoke sys.out_cstr
                        op = mem64[stack + frame.lbl_h]
                        a0 = mem32[op + defs.Sym.slot]
                        invoke sys.out_u64
                        invoke sys.out_nl
                        op = mem64[stack + frame.lbl_h]
                        a0 = mem32[op + defs.Sym.type_id]
                        invoke sema.type_ptr
                        a2 = mem32[r0 + defs.TypeDesc.count]
                        a0 = 0
                        a1 = 1
                        invoke emit_vec_store_ptr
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
                        invoke get_slot_reg
                        if r0 >=u FP_SLOT_BASE then
                            if r0 <u SLOT_STACK_LIM then
                                mem64[stack + frame.rk] = r0
                                a0 := s_aux
                                a1 := s_depth
                                a2 = 0
                                invoke fp_expr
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
                                invoke emit_fp_mov
                                goto .done
                            else
                                a0 := s_aux
                                a1 := s_depth
                                a2 = 0
                                invoke fp_expr
                                addr.near @a0, s_addr_t1_l
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.rv]
                                invoke sys.out_u64
                                invoke sys.out_nl
                                a0 = 0
                                a1 = 1
                                op = mem64[stack + frame.lbl_h]
                                op = mem32[op + defs.Sym.type_id]
                                if op == defs.TY_ID_F32 then
                                    a2 = 1
                                else
                                    a2 = 0
                                end
                                a3 = REG_SEL_T1
                                a4 = -1
                                invoke emit_fp_mem
                                goto .done
                            end
                        end
                    end
                    op = mem64[stack + frame.lbl_h]
                    a0 = mem32[op + defs.Sym.slot]
                    invoke get_slot_reg
                    if r0 <u GP_SLOT_LIMIT then
                        a2 := r0
                        a0 := s_aux
                        op = mem64[stack + frame.lbl_h]
                        a1 = mem32[op + defs.Sym.type_id]
                        invoke store_simple_rs
                        if r0 ~= 0 then
                            goto .done
                        end
                    end
                    a0 := s_aux
                    a1 := s_depth
                    invoke expr
                    op = mem64[stack + frame.lbl_h]
                    a0 = mem32[op + defs.Sym.type_id]
                    invoke sema.type_ptr
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    if kind == defs.TY_STRUCT then
                        goto .loc_copy_agg
                    elseif kind == defs.TY_ARRAY then
                    .loc_copy_agg:
                        addr.near @a0, s_addr_t1_l
                        invoke sys.out_cstr
                        op = mem64[stack + frame.lbl_h]
                        a0 = mem32[op + defs.Sym.slot]
                        invoke sys.out_u64
                        invoke sys.out_nl
                        op = mem64[stack + frame.lbl_h]
                        a0 = mem32[op + defs.Sym.type_id]
                        invoke copy_agg_t1_t0
                    else
                        op = mem64[stack + frame.lbl_h]
                        a0 = mem32[op + defs.Sym.slot]
                        invoke store_slot_t0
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
                        invoke emit_intrinsic
                    else
                        a0 := s_aux
                        a1 := s_depth
                        a2 = 0
                        invoke call_raw
                    end
                end
                a0 = mem32[s_np + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sema.sym_ptr
                    mem64[stack + frame.lbl_h] = r0
                    a0 = mem32[r0 + defs.Sym.type_id]
                    invoke sema.type_ptr
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    op = mem32[r0 + defs.TypeDesc.size]
                    if kind == defs.TY_INT then
                        goto .loc2_norm0
                    elseif kind == defs.TY_UINT then
                        goto .loc2_norm0
                    elseif kind == defs.TY_ENUM then
                    .loc2_norm0:
                        if op <u 8 then
                            addr.near @a0, s_t0_mov_r0
                            invoke sys.out_cstr
                            op = mem64[stack + frame.lbl_h]
                            a0 = mem32[op + defs.Sym.type_id]
                            invoke normalize_t0
                            op = mem64[stack + frame.lbl_h]
                            a0 = mem32[op + defs.Sym.slot]
                            invoke store_slot_t0
                            goto .loc2_second
                        end
                    end
                    op = mem64[stack + frame.lbl_h]
                    a0 = mem32[op + defs.Sym.slot]
                    invoke store_slot_r0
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
                        invoke sema.type_ptr
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        op = mem32[r0 + defs.TypeDesc.size]
                        if kind == defs.TY_INT then
                            goto .loc2_norm1
                        elseif kind == defs.TY_UINT then
                            goto .loc2_norm1
                        elseif kind == defs.TY_ENUM then
                        .loc2_norm1:
                            if op <u 8 then
                                addr.near @a0, s_t0_mov_r1
                                invoke sys.out_cstr
                                op = mem64[stack + frame.lbl_h]
                                a0 = mem32[op + defs.Sym.type_id]
                                invoke normalize_t0
                                op = mem64[stack + frame.lbl_h]
                                a0 = mem32[op + defs.Sym.slot]
                                invoke store_slot_t0
                                goto .done
                            end
                        end
                        op = mem64[stack + frame.lbl_h]
                        a0 = mem32[op + defs.Sym.slot]
                        invoke store_slot_r1
                    end
                end
                goto .done
            end

            if kind == defs.NK_ASSIGN then
                s_aux = mem32[s_np + defs.AstNode.a]   // lhs node id
                s_aux2 = mem32[s_np + defs.AstNode.b]  // rhs node id
                s_aux3 = mem32[s_np + defs.AstNode.op] // TK_EQ or compound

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
                                invoke expr
                            else
                                a0 := s_aux2
                                a1 := s_depth
                                invoke expr
                                addr.near @a0, s_spill_e
                                invoke sys.out_cstr
                                a0 := s_depth
                                invoke sys.out_u64
                                addr.near @a0, s_spill_e_end
                                invoke sys.out_cstr
                                addr.near @a0, s_t0_eq_sp
                                invoke sys.out_cstr
                                op = mem64[stack + frame.lbl_h]
                                a0 = mem64[op + defs.Sym.name_ptr]
                                a1 = mem64[op + defs.Sym.name_len]
                                invoke sys.out_bytes
                                invoke sys.out_nl
                                addr.near @a0, s_reload_t1_e
                                invoke sys.out_cstr
                                a0 := s_depth
                                invoke sys.out_u64
                                addr.near @a0, s_rbrack_nl
                                invoke sys.out_cstr
                                a0 := s_aux3
                                op = mem64[stack + frame.lbl_h]
                                a1 = mem32[op + defs.Sym.type_id]
                                invoke compound_op
                                op = mem64[stack + frame.lbl_h]
                                a0 = mem32[op + defs.Sym.type_id]
                                invoke normalize_t0
                            end
                            addr.near @a0, s_c_ind4
                            invoke sys.out_cstr
                            addr.near @a0, s_c_ind4
                            invoke sys.out_cstr
                            addr.near @a0, s_c_ind4
                            invoke sys.out_cstr
                            op = mem64[stack + frame.lbl_h]
                            a0 = mem64[op + defs.Sym.name_ptr]
                            a1 = mem64[op + defs.Sym.name_len]
                            invoke sys.out_bytes
                            addr.near @a0, s_sp_eq_t0
                            invoke sys.out_cstr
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
                        invoke sema.type_ptr
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        if kind == defs.TY_PTR then
                            a0 = mem32[r0 + defs.TypeDesc.elem]
                            invoke sema.type_ptr
                            kind = mem32[r0 + defs.TypeDesc.elem]
                            mem64[stack + frame.rk] = kind  // elem_tid
                            kind = mem32[r0 + defs.TypeDesc.count]
                            mem64[stack + frame.rv] = kind  // base_lanes
                            a0 = mem64[stack + frame.lbl_c]
                            a1 := s_depth
                            invoke expr
                        else
                            kind = mem32[r0 + defs.TypeDesc.elem]
                            mem64[stack + frame.rk] = kind  // elem_tid
                            kind = mem32[r0 + defs.TypeDesc.count]
                            mem64[stack + frame.rv] = kind  // base_lanes
                            a0 = mem64[stack + frame.lbl_c]
                            a1 := s_depth
                            invoke addr_expr
                        end
                        // Spill base vector address to frame.e<s_depth>
                        addr.near @a0, s_spill_e
                        invoke sys.out_cstr
                        a0 := s_depth
                        invoke sys.out_u64
                        addr.near @a0, s_spill_e_end
                        invoke sys.out_cstr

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
                                invoke expr
                                addr.near @a0, s_reload_t1_e
                                invoke sys.out_cstr
                                a0 := s_depth
                                invoke sys.out_u64
                                addr.near @a0, s_rbrack_nl
                                invoke sys.out_cstr
                                op = mem64[stack + frame.lbl_h]
                                kind = mem64[op + defs.AstNode.val]
                                kind >>= 4
                                kind &= 3
                                if kind == 0 then
                                    addr.near @a0, s_st_32
                                    invoke sys.out_cstr
                                else
                                    mem64[stack + frame.rk] = kind
                                    addr.near @a0, s_st32_off
                                    invoke sys.out_cstr
                                    a0 = mem64[stack + frame.rk]
                                    a0 <<= 2
                                    invoke sys.out_u64
                                    addr.near @a0, s_spill_e_end
                                    invoke sys.out_cstr
                                end
                                goto .done
                            else
                                a0 := s_aux2
                                a1 := s_depth
                                a1 += 1
                                a2 = 0
                                invoke vec_expr
                            end
                        elseif kind == 1 then
                            // Single-lane compound swizzle assign: exact scalar RMW on base + lane0*4 (0 vector spills, all scalar ops!)
                            op = mem64[stack + frame.lbl_h]
                            kind = mem64[op + defs.AstNode.val]
                            kind >>= 4
                            kind &= 3
                            if kind ~= 0 then
                                mem64[stack + frame.rv] = kind
                                addr.near @a0, s_t0_add_imm
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.rv]
                                a0 <<= 2
                                invoke sys.out_u64
                                invoke sys.out_nl
                                addr.near @a0, s_spill_e
                                invoke sys.out_cstr
                                a0 := s_depth
                                invoke sys.out_u64
                                addr.near @a0, s_spill_e_end
                                invoke sys.out_cstr
                            end
                            a0 := s_aux2
                            a1 := s_depth
                            a1 += 1
                            invoke expr
                            addr.near @a0, s_spill_e
                            invoke sys.out_cstr
                            a0 := s_depth
                            a0 += 1
                            invoke sys.out_u64
                            addr.near @a0, s_spill_e_end
                            invoke sys.out_cstr
                            addr.near @a0, s_reload_t0_e
                            invoke sys.out_cstr
                            a0 := s_depth
                            invoke sys.out_u64
                            addr.near @a0, s_rbrack_nl
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.rk]
                            invoke load_typed_t0
                            addr.near @a0, s_reload_t1_e
                            invoke sys.out_cstr
                            a0 := s_depth
                            a0 += 1
                            invoke sys.out_u64
                            addr.near @a0, s_rbrack_nl
                            invoke sys.out_cstr
                            a0 := s_aux3
                            a1 = mem64[stack + frame.rk]
                            invoke compound_op
                            addr.near @a0, s_reload_t1_e
                            invoke sys.out_cstr
                            a0 := s_depth
                            invoke sys.out_u64
                            addr.near @a0, s_rbrack_nl
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.rk]
                            invoke store_typed_t1_t0
                            goto .done
                        else
                            // Multi-lane compound swizzle assign: load base -> swizzle -> spill v0 -> eval rhs -> alu
                            a0 = 0
                            a1 = 0
                            a2 = mem64[stack + frame.rv]
                            invoke emit_vec_load_ptr
                            op = mem64[stack + frame.lbl_h]
                            a0 = mem64[op + defs.AstNode.val]
                            a1 = mem64[stack + frame.rk]
                            a2 = 0
                            invoke emit_vec_swizzle
                            addr.near @a0, s_addr_t1_v
                            invoke sys.out_cstr
                            a0 = 0
                            invoke sys.out_u64
                            invoke sys.out_nl
                            a0 = 0
                            a1 = 1
                            a2 = mem64[stack + frame.lbl_e]
                            invoke emit_vec_store_ptr

                            a0 := s_aux2
                            invoke parser.node_ptr
                            a0 = mem32[r0 + defs.AstNode.type_id]
                            invoke sema.is_vec_type
                            if r0 ~= 0 then
                                a0 := s_aux2
                                a1 := s_depth
                                a1 += 1
                                a2 = 1
                                invoke vec_expr
                                addr.near @a0, s_vec_mov_10
                                invoke sys.out_cstr
                            else
                                kind = 1
                                mem64[state + defs.State.cur_vdepth] = kind
                                a0 := s_aux2
                                a1 := s_depth
                                a1 += 1
                                invoke expr
                                kind = 0
                                mem64[state + defs.State.cur_vdepth] = kind
                                a0 = 1
                                invoke emit_vec_splat_t0
                            end

                            addr.near @a0, s_addr_t0_v
                            invoke sys.out_cstr
                            a0 = 0
                            invoke sys.out_u64
                            invoke sys.out_nl
                            a0 = 0
                            a1 = 0
                            a2 = mem64[stack + frame.lbl_e]
                            invoke emit_vec_load_ptr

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
                            invoke emit_vec_alu
                        end

                        // Scatter out_lanes of v0 into base[lane_i * 4]
                        s_aux3 = 0
                    .swz_sc_lp:
                        kind = mem64[stack + frame.lbl_e]
                        if s_aux3 <u kind then
                            a0 := s_aux3
                            invoke emit_vec_extract_t0
                            addr.near @a0, s_reload_t1_e
                            invoke sys.out_cstr
                            a0 := s_depth
                            invoke sys.out_u64
                            addr.near @a0, s_rbrack_nl
                            invoke sys.out_cstr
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
                                addr.near @a0, s_st_32
                                invoke sys.out_cstr
                            else
                                mem64[stack + frame.rk] = kind
                                addr.near @a0, s_st32_off
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.rk]
                                a0 <<= 2
                                invoke sys.out_u64
                                addr.near @a0, s_spill_e_end
                                invoke sys.out_cstr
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
                    invoke sema.type_ptr
                    kind = mem32[r0 + defs.TypeDesc.elem]
                    mem64[stack + frame.rk] = kind          // elem_tid
                    kind = mem32[r0 + defs.TypeDesc.count]
                    mem64[stack + frame.rv] = kind          // lanes

                    a0 := s_aux
                    a1 := s_depth
                    invoke addr_expr
                    addr.near @a0, s_spill_e
                    invoke sys.out_cstr
                    a0 := s_depth
                    invoke sys.out_u64
                    addr.near @a0, s_spill_e_end
                    invoke sys.out_cstr

                    if s_aux3 == defs.TK_EQ then
                        a0 := s_aux2
                        a1 := s_depth
                        a1 += 1
                        a2 = 0
                        invoke vec_expr
                    else
                        a0 = 0
                        a1 = 0
                        a2 = mem64[stack + frame.rv]
                        invoke emit_vec_load_ptr
                        addr.near @a0, s_addr_t1_v
                        invoke sys.out_cstr
                        a0 = 0
                        invoke sys.out_u64
                        invoke sys.out_nl
                        a0 = 0
                        a1 = 1
                        a2 = mem64[stack + frame.rv]
                        invoke emit_vec_store_ptr

                        a0 := s_aux2
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke sema.is_vec_type
                        if r0 ~= 0 then
                            a0 := s_aux2
                            a1 := s_depth
                            a1 += 1
                            a2 = 1
                            invoke vec_expr
                            addr.near @a0, s_vec_mov_10
                            invoke sys.out_cstr
                        else
                            kind = 1
                            mem64[state + defs.State.cur_vdepth] = kind
                            a0 := s_aux2
                            a1 := s_depth
                            a1 += 1
                            invoke expr
                            kind = 0
                            mem64[state + defs.State.cur_vdepth] = kind
                            a0 = 1
                            invoke emit_vec_splat_t0
                        end

                        addr.near @a0, s_addr_t0_v
                        invoke sys.out_cstr
                        a0 = 0
                        invoke sys.out_u64
                        invoke sys.out_nl
                        a0 = 0
                        a1 = 0
                        a2 = mem64[stack + frame.rv]
                        invoke emit_vec_load_ptr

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
                        invoke emit_vec_alu
                    end

                    addr.near @a0, s_reload_t1_e
                    invoke sys.out_cstr
                    a0 := s_depth
                    invoke sys.out_u64
                    addr.near @a0, s_rbrack_nl
                    invoke sys.out_cstr
                    a0 = 0
                    a1 = 1
                    a2 = mem64[stack + frame.rv]
                    invoke emit_vec_store_ptr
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
                        invoke lookup_inline_param
                        if r0 == 3 then
                            mem64[stack + frame.rv] = r1
                            if s_aux3 == defs.TK_EQ then
                                a0 := s_aux2
                                a1 := s_depth
                                invoke expr
                            else
                                a0 := s_aux2
                                a1 := s_depth
                                invoke expr
                                addr.near @a0, s_t1_mov_t0
                                invoke sys.out_cstr
                                addr.near @a0, s_reload_t0_e
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.rv]
                                invoke sys.out_u64
                                addr.near @a0, s_rbrack_nl
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.rk]
                                invoke sema.sym_ptr
                                a1 = mem32[r0 + defs.Sym.type_id]
                                mem64[stack + frame.lbl_h] = a1
                                a0 := s_aux3
                                invoke compound_op
                                a0 = mem64[stack + frame.lbl_h]
                                invoke normalize_t0
                            end
                            addr.near @a0, s_spill_e
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.rv]
                            invoke sys.out_u64
                            addr.near @a0, s_spill_e_end
                            invoke sys.out_cstr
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
                    invoke get_slot_reg
                    mem64[stack + frame.lbl_c] = r0 // dst_reg (0..4 if promoted, else -1)
                    if s_aux3 == defs.TK_EQ then
                        a0 := s_aux2
                        invoke parser.node_ptr
                        kind = mem32[r0 + defs.AstNode.kind]
                        if kind == defs.NK_RECORD_LIT then
                            addr.near @a0, s_addr_l
                            invoke sys.out_cstr
                            op = mem64[stack + frame.lbl_h]
                            a0 = mem32[op + defs.Sym.slot]
                            invoke sys.out_u64
                            invoke sys.out_nl
                            addr.near @a0, s_spill_e
                            invoke sys.out_cstr
                            a0 := s_depth
                            invoke sys.out_u64
                            addr.near @a0, s_spill_e_end
                            invoke sys.out_cstr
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
                            if kind >=u FP_SLOT_BASE then
                                if kind <u SLOT_STACK_LIM then
                                    a0 := s_aux2
                                    a1 := s_depth
                                    a2 = 0
                                    invoke fp_expr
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
                                    invoke emit_fp_mov
                                    goto .done
                                else
                                    a0 := s_aux2
                                    a1 := s_depth
                                    a2 = 0
                                    invoke fp_expr
                                    addr.near @a0, s_addr_t1_l
                                    invoke sys.out_cstr
                                    op = mem64[stack + frame.lbl_h]
                                    a0 = mem32[op + defs.Sym.slot]
                                    invoke sys.out_u64
                                    invoke sys.out_nl
                                    a0 = 0
                                    a1 = 1
                                    op = mem64[stack + frame.lbl_h]
                                    op = mem32[op + defs.Sym.type_id]
                                    if op == defs.TY_ID_F32 then
                                        a2 = 1
                                    else
                                        a2 = 0
                                    end
                                    a3 = REG_SEL_T1
                                    a4 = -1
                                    invoke emit_fp_mem
                                    goto .done
                                end
                            end
                        end
                        op = mem64[stack + frame.lbl_h]
                        a0 = mem32[op + defs.Sym.type_id]
                        invoke sema.type_ptr
                        op = mem32[r0 + defs.TypeDesc.kind]
                        if op == defs.TY_STRUCT then
                            goto .ident_copy_agg
                        elseif op == defs.TY_ARRAY then
                        .ident_copy_agg:
                            a0 := s_aux2
                            a1 := s_depth
                            invoke expr
                            addr.near @a0, s_addr_t1_l
                            invoke sys.out_cstr
                            op = mem64[stack + frame.lbl_h]
                            a0 = mem32[op + defs.Sym.slot]
                            invoke sys.out_u64
                            invoke sys.out_nl
                            op = mem64[stack + frame.lbl_h]
                            a0 = mem32[op + defs.Sym.type_id]
                            invoke copy_agg_t1_t0
                            goto .done
                        end
                        kind = mem64[stack + frame.lbl_c]
                        if kind <u GP_SLOT_LIMIT then
                            a0 := s_aux2
                            op = mem64[stack + frame.lbl_h]
                            a1 = mem32[op + defs.Sym.type_id]
                            a2 := kind
                            invoke store_simple_rs
                            if r0 ~= 0 then
                                goto .done
                            end
                        end
                        a0 := s_aux2
                        a1 := s_depth
                        invoke expr
                    else
                        // #158: Direct-register compound assignment on FP-promoted local (`z += dz_dx` -> 1 insn!)
                        kind = mem64[stack + frame.lbl_c]
                        if kind >=u FP_SLOT_BASE then
                            if kind <u SLOT_STACK_LIM then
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
                                    invoke get_ident_fp_reg
                                    if r0 ~= 0 then
                                        a2 := r0
                                    else
                                        a0 := s_aux2
                                        a1 := s_depth
                                        a2 = 0
                                        invoke fp_expr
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
                                    invoke emit_fp_alu
                                    goto .done
                                end
                            end
                        end
                        // Direct-register compound assignment on promoted integer local (r_s0..r_s4)
                        kind = mem64[stack + frame.lbl_c]
                        if kind <u GP_SLOT_LIMIT then
                            op = mem64[stack + frame.lbl_h]
                            a0 = mem32[op + defs.Sym.type_id]
                            invoke sema.type_ptr
                            kind = mem32[r0 + defs.TypeDesc.kind]
                            if kind ~= defs.TY_FLOAT then
                                // Constant shifts: r_sD <<= k / >>= k / >>>= k directly (width-masked 0..W-1)
                                if s_aux3 == defs.TK_SHL_EQ then
                                    a0 := s_aux2
                                    invoke get_const_shift
                                    if r1 ~= 0 then
                                        mem64[stack + frame.rv] = r0
                                        op = mem64[stack + frame.lbl_h]
                                        a0 = mem32[op + defs.Sym.type_id]
                                        invoke sema.type_ptr
                                        kind = mem32[r0 + defs.TypeDesc.kind]
                                        if kind == defs.TY_ENUM then
                                            a0 = mem32[r0 + defs.TypeDesc.count]
                                            invoke sema.type_ptr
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
                                        addr.near @a0, s_rs_ind
                                        invoke sys.out_cstr
                                        a0 = mem64[stack + frame.lbl_c]
                                        invoke sys.out_u64
                                        addr.near @a0, s_shl_eq_sp
                                        invoke sys.out_cstr
                                        a0 = mem64[stack + frame.rv]
                                        invoke sys.out_u64
                                        invoke sys.out_nl
                                        op = mem64[stack + frame.lbl_h]
                                        a0 = mem32[op + defs.Sym.type_id]
                                        a1 = mem64[stack + frame.lbl_c]
                                        invoke normalize_rs
                                        goto .done
                                    end
                                elseif s_aux3 == defs.TK_SHR_EQ then
                                    a0 := s_aux2
                                    invoke get_const_shift
                                    if r1 ~= 0 then
                                        mem64[stack + frame.rv] = r0
                                        op = mem64[stack + frame.lbl_h]
                                        a0 = mem32[op + defs.Sym.type_id]
                                        invoke sema.type_ptr
                                        kind = mem32[r0 + defs.TypeDesc.kind]
                                        if kind == defs.TY_ENUM then
                                            a0 = mem32[r0 + defs.TypeDesc.count]
                                            invoke sema.type_ptr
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
                                        addr.near @a0, s_rs_ind
                                        invoke sys.out_cstr
                                        a0 = mem64[stack + frame.lbl_c]
                                        invoke sys.out_u64
                                        kind = mem64[stack + frame.rk]
                                        if kind == defs.TY_INT then
                                            addr.near @a0, s_sar_eq_sp
                                        else
                                            addr.near @a0, s_shr_eq_sp
                                        end
                                        invoke sys.out_cstr
                                        a0 = mem64[stack + frame.rv]
                                        invoke sys.out_u64
                                        invoke sys.out_nl
                                        goto .done
                                    end
                                end

                                a0 := s_aux2
                                invoke classify_simple_rhs
                                mem64[stack + frame.rk] = r0
                                mem64[stack + frame.rv] = r1

                                kind = mem64[stack + frame.rk]
                                if kind == 1 then
                                    op = 4095
                                    kind = mem64[stack + frame.rv]
                                    if s_aux3 == defs.TK_PLUS_EQ then
                                        if kind <=u op then
                                            if kind ~= 0 then
                                                addr.near @a0, s_rs_ind
                                                invoke sys.out_cstr
                                                a0 = mem64[stack + frame.lbl_c]
                                                invoke sys.out_u64
                                                addr.near @a0, s_add_eq_sp
                                                invoke sys.out_cstr
                                                a0 = mem64[stack + frame.rv]
                                                invoke sys.out_u64
                                                invoke sys.out_nl
                                                op = mem64[stack + frame.lbl_h]
                                                a0 = mem32[op + defs.Sym.type_id]
                                                a1 = mem64[stack + frame.lbl_c]
                                                invoke normalize_rs
                                            end
                                            goto .done
                                        end
                                    elseif s_aux3 == defs.TK_MINUS_EQ then
                                        if kind <=u op then
                                            if kind ~= 0 then
                                                addr.near @a0, s_rs_ind
                                                invoke sys.out_cstr
                                                a0 = mem64[stack + frame.lbl_c]
                                                invoke sys.out_u64
                                                addr.near @a0, s_sub_eq_sp
                                                invoke sys.out_cstr
                                                a0 = mem64[stack + frame.rv]
                                                invoke sys.out_u64
                                                invoke sys.out_nl
                                                op = mem64[stack + frame.lbl_h]
                                                a0 = mem32[op + defs.Sym.type_id]
                                                a1 = mem64[stack + frame.lbl_c]
                                                invoke normalize_rs
                                            end
                                            goto .done
                                        end
                                    elseif s_aux3 == defs.TK_SLASH_EQ then
                                        op = mem64[stack + frame.lbl_h]
                                        a0 = mem32[op + defs.Sym.type_id]
                                        invoke sema.type_ptr
                                        op = mem32[r0 + defs.TypeDesc.kind]
                                        if op == defs.TY_ENUM then
                                            a0 = mem32[r0 + defs.TypeDesc.count]
                                            invoke sema.type_ptr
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
                                                        addr.near @a0, s_rs_ind
                                                        invoke sys.out_cstr
                                                        a0 = mem64[stack + frame.lbl_c]
                                                        invoke sys.out_u64
                                                        addr.near @a0, s_shr_eq_sp
                                                        invoke sys.out_cstr
                                                        a0 = mem64[stack + frame.rk]
                                                        invoke sys.out_u64
                                                        invoke sys.out_nl
                                                    end
                                                    goto .done
                                                end
                                            end
                                        end
                                    elseif s_aux3 == defs.TK_STAR_EQ then
                                        op = mem64[stack + frame.lbl_h]
                                        a1 = mem32[op + defs.Sym.type_id]
                                        a0 := s_aux2
                                        invoke get_pow2_mul_shift
                                        if r1 ~= 0 then
                                            if r0 ~= 0 then
                                                mem64[stack + frame.rk] = r0
                                                addr.near @a0, s_rs_ind
                                                invoke sys.out_cstr
                                                a0 = mem64[stack + frame.lbl_c]
                                                invoke sys.out_u64
                                                addr.near @a0, s_shl_eq_sp
                                                invoke sys.out_cstr
                                                a0 = mem64[stack + frame.rk]
                                                invoke sys.out_u64
                                                invoke sys.out_nl
                                                op = mem64[stack + frame.lbl_h]
                                                a0 = mem32[op + defs.Sym.type_id]
                                                a1 = mem64[stack + frame.lbl_c]
                                                invoke normalize_rs
                                            end
                                            goto .done
                                        end
                                    end
                                    a0 := s_aux3
                                    invoke is_direct_rs_op
                                    if r0 ~= 0 then
                                        a0 = mem64[stack + frame.rv]
                                        invoke load_imm_t0
                                        a0 := s_aux3
                                        a1 = mem64[stack + frame.lbl_c]
                                        a2 = REG_SEL_T0
                                        op = mem64[stack + frame.lbl_h]
                                        a3 = mem32[op + defs.Sym.type_id]
                                        invoke emit_rs_op_rhs
                                        goto .done
                                    end
                                elseif kind == 2 then
                                    a0 := s_aux3
                                    invoke is_direct_rs_op
                                    if r0 ~= 0 then
                                        a0 = mem64[stack + frame.rv]
                                        invoke get_slot_reg
                                        if r0 <u GP_SLOT_LIMIT then
                                            a2 := r0
                                            a0 := s_aux3
                                            a1 = mem64[stack + frame.lbl_c]
                                            op = mem64[stack + frame.lbl_h]
                                            a3 = mem32[op + defs.Sym.type_id]
                                            invoke emit_rs_op_rhs
                                        else
                                            a0 = mem64[stack + frame.rv]
                                            invoke load_slot_t0
                                            a0 := s_aux3
                                            a1 = mem64[stack + frame.lbl_c]
                                            a2 = REG_SEL_T0
                                            op = mem64[stack + frame.lbl_h]
                                            a3 = mem32[op + defs.Sym.type_id]
                                            invoke emit_rs_op_rhs
                                        end
                                        goto .done
                                    end
                                elseif kind == 3 then
                                    a0 := s_aux3
                                    invoke is_direct_rs_op
                                    if r0 ~= 0 then
                                        a0 := s_aux3
                                        a1 = mem64[stack + frame.lbl_c]
                                        a2 = mem64[stack + frame.rv]
                                        op = mem64[stack + frame.lbl_h]
                                        a3 = mem32[op + defs.Sym.type_id]
                                        invoke emit_rs_op_rhs
                                        goto .done
                                    end
                                elseif kind == 4 then
                                    a0 := s_aux3
                                    invoke is_direct_rs_op
                                    if r0 ~= 0 then
                                        a0 = 4
                                        a1 = mem64[stack + frame.rv]
                                        invoke load_rhs_t0
                                        a0 := s_aux3
                                        a1 = mem64[stack + frame.lbl_c]
                                        a2 = REG_SEL_T0
                                        op = mem64[stack + frame.lbl_h]
                                        a3 = mem32[op + defs.Sym.type_id]
                                        invoke emit_rs_op_rhs
                                        goto .done
                                    end
                                else
                                    a0 := s_aux3
                                    invoke is_direct_rs_op
                                    if r0 ~= 0 then
                                        a0 := s_aux2
                                        a1 := s_depth
                                        invoke expr
                                        a0 := s_aux3
                                        a1 = mem64[stack + frame.lbl_c]
                                        a2 = REG_SEL_T0
                                        op = mem64[stack + frame.lbl_h]
                                        a3 = mem32[op + defs.Sym.type_id]
                                        invoke emit_rs_op_rhs
                                        goto .done
                                    end
                                end
                            end
                        end

                        if s_aux3 == defs.TK_SHL_EQ then
                            a0 := s_aux2
                            invoke get_const_shift
                            if r1 ~= 0 then
                                mem64[stack + frame.rv] = r0
                                op = mem64[stack + frame.lbl_h]
                                a0 = mem32[op + defs.Sym.slot]
                                invoke load_slot_t0
                                a2 = mem64[stack + frame.rv]
                                a0 = 0
                                op = mem64[stack + frame.lbl_h]
                                a1 = mem32[op + defs.Sym.type_id]
                                invoke shift_t0
                                goto .ident_store
                            end
                        elseif s_aux3 == defs.TK_SHR_EQ then
                            a0 := s_aux2
                            invoke get_const_shift
                            if r1 ~= 0 then
                                mem64[stack + frame.rv] = r0
                                op = mem64[stack + frame.lbl_h]
                                a0 = mem32[op + defs.Sym.slot]
                                invoke load_slot_t0
                                a2 = mem64[stack + frame.rv]
                                a0 = 1
                                op = mem64[stack + frame.lbl_h]
                                a1 = mem32[op + defs.Sym.type_id]
                                invoke shift_t0
                                goto .ident_store
                            end
                        end
                        a0 := s_aux2
                        invoke classify_simple_rhs
                        mem64[stack + frame.rk] = r0
                        mem64[stack + frame.rv] = r1
                        kind = mem64[stack + frame.rk]
                        if kind ~= 0 then
                            // Load local directly into t0
                            op = mem64[stack + frame.lbl_h]
                            a0 = mem32[op + defs.Sym.slot]
                            invoke load_slot_t0

                            kind = mem64[stack + frame.rk]
                            if kind == 1 then
                                // Immediate RHS: skip integer small-imm fast path for float types
                                op = mem64[stack + frame.lbl_h]
                                a0 = mem32[op + defs.Sym.type_id]
                                invoke sema.type_ptr
                                kind = mem32[r0 + defs.TypeDesc.kind]
                                if kind == defs.TY_FLOAT then
                                    a0 = mem64[stack + frame.rv]
                                    invoke load_imm_t1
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
                                            addr.near @a0, s_t0_add_imm
                                            invoke sys.out_cstr
                                            a0 = mem64[stack + frame.rv]
                                            invoke sys.out_u64
                                            invoke sys.out_nl
                                        end
                                        op = mem64[stack + frame.lbl_h]
                                        a0 = mem32[op + defs.Sym.type_id]
                                        invoke normalize_t0
                                    else
                                        a0 = mem64[stack + frame.rv]
                                        invoke load_imm_t1
                                        op = mem64[stack + frame.lbl_h]
                                        a1 = mem32[op + defs.Sym.type_id]
                                        a0 := s_aux3
                                        invoke compound_op
                                    end
                                elseif s_aux3 == defs.TK_MINUS_EQ then
                                    if kind <=u op then
                                        if kind ~= 0 then
                                            addr.near @a0, s_t0_sub_imm
                                            invoke sys.out_cstr
                                            a0 = mem64[stack + frame.rv]
                                            invoke sys.out_u64
                                            invoke sys.out_nl
                                        end
                                        op = mem64[stack + frame.lbl_h]
                                        a0 = mem32[op + defs.Sym.type_id]
                                        invoke normalize_t0
                                    else
                                        a0 = mem64[stack + frame.rv]
                                        invoke load_imm_t1
                                        op = mem64[stack + frame.lbl_h]
                                        a1 = mem32[op + defs.Sym.type_id]
                                        a0 := s_aux3
                                        invoke compound_op
                                    end
                                elseif s_aux3 == defs.TK_SLASH_EQ then
                                    op = mem64[stack + frame.lbl_h]
                                    a0 = mem32[op + defs.Sym.type_id]
                                    invoke sema.type_ptr
                                    op = mem32[r0 + defs.TypeDesc.kind]
                                    if op == defs.TY_ENUM then
                                        a0 = mem32[r0 + defs.TypeDesc.count]
                                        invoke sema.type_ptr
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
                                                    addr.near @a0, s_t0_shr
                                                    invoke sys.out_cstr
                                                    a0 = mem64[stack + frame.rk]
                                                    invoke sys.out_u64
                                                    invoke sys.out_nl
                                                end
                                                goto .ident_store
                                            end
                                        end
                                    end
                                    a0 = mem64[stack + frame.rv]
                                    invoke load_imm_t1
                                    op = mem64[stack + frame.lbl_h]
                                    a1 = mem32[op + defs.Sym.type_id]
                                    a0 := s_aux3
                                    invoke compound_op
                                elseif s_aux3 == defs.TK_STAR_EQ then
                                    op = mem64[stack + frame.lbl_h]
                                    a1 = mem32[op + defs.Sym.type_id]
                                    a0 := s_aux2
                                    invoke get_pow2_mul_shift
                                    if r1 ~= 0 then
                                        if r0 ~= 0 then
                                            mem64[stack + frame.rk] = r0
                                            addr.near @a0, s_t0_shl
                                            invoke sys.out_cstr
                                            a0 = mem64[stack + frame.rk]
                                            invoke sys.out_u64
                                            invoke sys.out_nl
                                            op = mem64[stack + frame.lbl_h]
                                            a0 = mem32[op + defs.Sym.type_id]
                                            invoke normalize_t0
                                        end
                                        goto .ident_store
                                    end
                                    a0 = mem64[stack + frame.rv]
                                    invoke load_imm_t1
                                    op = mem64[stack + frame.lbl_h]
                                    a1 = mem32[op + defs.Sym.type_id]
                                    a0 := s_aux3
                                    invoke compound_op
                                else
                                    a0 = mem64[stack + frame.rv]
                                    invoke load_imm_t1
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
                                invoke load_rhs_t1
                                op = mem64[stack + frame.lbl_h]
                                a1 = mem32[op + defs.Sym.type_id]
                                a0 := s_aux3
                                invoke compound_op
                            end
                        else
                            a0 := s_aux2
                            a1 := s_depth
                            invoke expr
                            addr.near @a0, s_t1_mov_t0
                            invoke sys.out_cstr
                            op = mem64[stack + frame.lbl_h]
                            a0 = mem32[op + defs.Sym.slot]
                            invoke load_slot_t0
                            op = mem64[stack + frame.lbl_h]
                            a1 = mem32[op + defs.Sym.type_id]
                            a0 := s_aux3
                            invoke compound_op
                        end
                    end
                .ident_store:
                    op = mem64[stack + frame.lbl_h]
                    a0 = mem32[op + defs.Sym.slot]
                    invoke store_slot_t0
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
                            invoke is_scalar_mem_type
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
                                    invoke disp_ok
                                    if r0 ~= 0 then
                                        op = mem64[stack + frame.lbl_e]
                                        a0 = mem32[op + defs.AstNode.a]
                                        invoke get_ptr_reg
                                        if r0 <u GP_SLOT_LIMIT then
                                            mem64[stack + frame.rk] = r0 // reg_num
                                            a0 := s_aux2
                                            a1 := s_depth
                                            invoke expr
                                            a0 = mem64[stack + frame.lbl_h]
                                            a1 = mem64[stack + frame.rk]
                                            a2 = mem64[stack + frame.rv]
                                            invoke emit_store_base_off
                                            goto .done
                                        end
                                    end
                                elseif kind == defs.NK_INDEX then
                                    a0 = mem32[r0 + defs.AstNode.b]
                                    invoke classify_simple_rhs
                                    if r0 == 1 then
                                        op = 4095
                                        if r1 <=u op then
                                            kind = mem64[stack + frame.rk]
                                            op := r1
                                            op *= kind
                                            mem64[stack + frame.rv] = op // disp
                                            a0 := op
                                            a1 := kind
                                            invoke disp_ok
                                            if r0 ~= 0 then
                                                op = mem64[stack + frame.lbl_e]
                                                a0 = mem32[op + defs.AstNode.a]
                                                invoke get_ptr_reg
                                                if r0 <u GP_SLOT_LIMIT then
                                                    mem64[stack + frame.rk] = r0 // reg_num
                                                    a0 := s_aux2
                                                    a1 := s_depth
                                                    invoke expr
                                                    a0 = mem64[stack + frame.lbl_h]
                                                    a1 = mem64[stack + frame.rk]
                                                    a2 = mem64[stack + frame.rv]
                                                    invoke emit_store_base_off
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
                                        invoke get_ptr_reg
                                        if r0 <u GP_SLOT_LIMIT then
                                            mem64[stack + frame.rk] = r0 // base_reg
                                            op = mem64[stack + frame.lbl_e]
                                            a0 = mem32[op + defs.AstNode.b]
                                            invoke get_ident_reg
                                            if r0 <u GP_SLOT_LIMIT then
                                                mem64[stack + frame.rv] = r0 // idx_reg
                                                a0 := s_aux2
                                                invoke get_ident_fp_reg
                                                if r0 ~= 0 then
                                                    a0 := r0
                                                else
                                                    a0 := s_aux2
                                                    a1 := s_depth
                                                    a2 = 0
                                                    invoke fp_expr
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
                                                invoke emit_fp_mem
                                                goto .done
                                            end
                                            a0 := s_aux2
                                            invoke get_ident_fp_reg
                                            if r0 ~= 0 then
                                                mem64[stack + frame.rv] = r0 // fp_src
                                                op = mem64[stack + frame.lbl_e]
                                                a0 = mem32[op + defs.AstNode.b]
                                                a1 := s_depth
                                                invoke expr
                                                op = mem64[stack + frame.lbl_e]
                                                a0 = mem32[op + defs.AstNode.b]
                                                invoke parser.node_ptr
                                                a0 = mem32[r0 + defs.AstNode.type_id]
                                                invoke normalize_t0
                                                a0 = mem64[stack + frame.rv]
                                                a1 = 1
                                                op = mem64[stack + frame.lbl_h]
                                                if op == defs.TY_ID_F32 then
                                                    a2 = 1
                                                else
                                                    a2 = 0
                                                end
                                                a3 = mem64[stack + frame.rk]
                                                a4 = REG_SEL_T0
                                                invoke emit_fp_mem
                                                goto .done
                                            end
                                        end
                                    end
                                    // #156: Zero-spill runtime indexed store via portable `memW[base + idx * S] = t0`
                                    op = mem64[stack + frame.lbl_e]
                                    a0 = mem32[op + defs.AstNode.a]
                                    invoke get_ptr_reg
                                    if r0 <u GP_SLOT_LIMIT then
                                        mem64[stack + frame.rk] = r0 // base_reg
                                        op = mem64[stack + frame.lbl_e]
                                        a0 = mem32[op + defs.AstNode.b]
                                        invoke get_ident_reg
                                        if r0 <u GP_SLOT_LIMIT then
                                            mem64[stack + frame.rv] = r0 // idx_reg
                                            a0 := s_aux2
                                            a1 := s_depth
                                            invoke expr
                                            a0 = mem64[stack + frame.lbl_h]
                                            a1 = mem64[stack + frame.rk]
                                            a2 = mem64[stack + frame.rv]
                                            invoke emit_store_base_idx
                                            goto .done
                                        end
                                        a0 := s_aux2
                                        invoke classify_simple_rhs
                                        if r0 ~= 0 then
                                            mem64[stack + frame.rv] = r0
                                            mem64[stack + frame.lbl_c] = r1
                                            op = mem64[stack + frame.lbl_e]
                                            a0 = mem32[op + defs.AstNode.b]
                                            a1 := s_depth
                                            invoke expr
                                            op = mem64[stack + frame.lbl_e]
                                            a0 = mem32[op + defs.AstNode.b]
                                            invoke parser.node_ptr
                                            a0 = mem32[r0 + defs.AstNode.type_id]
                                            invoke normalize_t0
                                            addr.near @a0, s_t1_mov_t0
                                            invoke sys.out_cstr
                                            a0 = mem64[stack + frame.rv]
                                            a1 = mem64[stack + frame.lbl_c]
                                            invoke load_rhs_t0
                                            a0 = mem64[stack + frame.lbl_h]
                                            a1 = mem64[stack + frame.rk]
                                            a2 = REG_SEL_T1
                                            invoke emit_store_base_idx
                                            goto .done
                                        end
                                    else
                                        op = mem64[stack + frame.lbl_e]
                                        a0 = mem32[op + defs.AstNode.a]
                                        invoke get_local_base_slot
                                        if r0 ~= 0 then
                                            mem64[stack + frame.rk] = r0 // 1=ptr, 2=arr
                                            mem64[stack + frame.lbl_c] = r1 // base_slot
                                            if r0 == 1 then
                                                a0 := r1
                                                invoke slot_is_addr_taken
                                                if r0 ~= 0 then
                                                    a0 := s_aux2
                                                    invoke expr_has_call
                                                    if r0 ~= 0 then
                                                        goto .skip_idx_ptr_fast
                                                    end
                                                end
                                            end
                                            op = mem64[stack + frame.lbl_e]
                                            a0 = mem32[op + defs.AstNode.b]
                                            invoke get_ident_reg
                                            if r0 <u GP_SLOT_LIMIT then
                                                mem64[stack + frame.rv] = r0 // idx_reg
                                                a0 := s_aux2
                                                a1 := s_depth
                                                invoke expr
                                                kind = mem64[stack + frame.rk]
                                                a0 = mem64[stack + frame.lbl_c]
                                                if kind == 1 then
                                                    invoke load_slot_t1
                                                else
                                                    addr.near @a0, s_addr_t1_l
                                                    invoke sys.out_cstr
                                                    a0 = mem64[stack + frame.lbl_c]
                                                    invoke sys.out_u64
                                                    invoke sys.out_nl
                                                end
                                                a0 = mem64[stack + frame.lbl_h]
                                                a1 = REG_SEL_T1
                                                a2 = mem64[stack + frame.rv]
                                                invoke emit_store_base_idx
                                                goto .done
                                            end
                                        .skip_idx_ptr_fast:
                                        end
                                    end
                                elseif kind == defs.NK_UNARY then
                                    op = mem32[r0 + defs.AstNode.op]
                                    if op == defs.OP_DEREF then
                                        a0 = mem32[r0 + defs.AstNode.a]
                                        invoke get_ptr_reg
                                        if r0 <u GP_SLOT_LIMIT then
                                            mem64[stack + frame.rk] = r0 // reg_num
                                            a0 := s_aux2
                                            a1 := s_depth
                                            invoke expr
                                            a0 = mem64[stack + frame.lbl_h]
                                            a1 = mem64[stack + frame.rk]
                                            a2 = 0
                                            invoke emit_store_base_off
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
                            invoke sema.type_ptr
                            kind = mem32[r0 + defs.TypeDesc.kind]
                            if kind ~= defs.TY_FLOAT then
                                a0 := s_aux
                                a1 = mem64[stack + frame.lbl_h]
                                invoke try_opt2_base_off
                                if r0 <u GP_SLOT_LIMIT then
                                    mem64[stack + frame.lbl_e] = r0 // reg_num
                                    mem64[stack + frame.lbl_c] = r1 // disp
                                    if s_aux3 == defs.TK_SHL_EQ then
                                        a0 := s_aux2
                                        invoke get_const_shift
                                        if r1 ~= 0 then
                                            mem64[stack + frame.rv] = r0
                                            a0 = mem64[stack + frame.lbl_h]
                                            a1 = mem64[stack + frame.lbl_e]
                                            a2 = mem64[stack + frame.lbl_c]
                                            invoke emit_load_base_off
                                            a0 = 0
                                            a1 = mem64[stack + frame.lbl_h]
                                            a2 = mem64[stack + frame.rv]
                                            invoke shift_t0
                                            a0 = mem64[stack + frame.lbl_h]
                                            a1 = mem64[stack + frame.lbl_e]
                                            a2 = mem64[stack + frame.lbl_c]
                                            invoke emit_store_base_off
                                            goto .done
                                        end
                                    elseif s_aux3 == defs.TK_SHR_EQ then
                                        a0 := s_aux2
                                        invoke get_const_shift
                                        if r1 ~= 0 then
                                            mem64[stack + frame.rv] = r0
                                            a0 = mem64[stack + frame.lbl_h]
                                            a1 = mem64[stack + frame.lbl_e]
                                            a2 = mem64[stack + frame.lbl_c]
                                            invoke emit_load_base_off
                                            a0 = 1
                                            a1 = mem64[stack + frame.lbl_h]
                                            a2 = mem64[stack + frame.rv]
                                            invoke shift_t0
                                            a0 = mem64[stack + frame.lbl_h]
                                            a1 = mem64[stack + frame.lbl_e]
                                            a2 = mem64[stack + frame.lbl_c]
                                            invoke emit_store_base_off
                                            goto .done
                                        end
                                    end
                                    a0 := s_aux2
                                    invoke classify_simple_rhs
                                    if r0 ~= 0 then
                                        mem64[stack + frame.rk] = r0
                                        mem64[stack + frame.rv] = r1
                                        a0 = mem64[stack + frame.lbl_h]
                                        a1 = mem64[stack + frame.lbl_e]
                                        a2 = mem64[stack + frame.lbl_c]
                                        invoke emit_load_base_off
                                        kind = mem64[stack + frame.rk]
                                        if kind == 1 then
                                            op = 4095
                                            kind = mem64[stack + frame.rv]
                                            if s_aux3 == defs.TK_PLUS_EQ then
                                                if kind <=u op then
                                                    if kind ~= 0 then
                                                        addr.near @a0, s_t0_add_imm
                                                        invoke sys.out_cstr
                                                        a0 = mem64[stack + frame.rv]
                                                        invoke sys.out_u64
                                                        invoke sys.out_nl
                                                        a0 = mem64[stack + frame.lbl_h]
                                                        invoke normalize_t0
                                                    end
                                                else
                                                    a0 = mem64[stack + frame.rv]
                                                    invoke load_imm_t1
                                                    a0 := s_aux3
                                                    a1 = mem64[stack + frame.lbl_h]
                                                    invoke compound_op
                                                end
                                            elseif s_aux3 == defs.TK_MINUS_EQ then
                                                if kind <=u op then
                                                    if kind ~= 0 then
                                                        addr.near @a0, s_t0_sub_imm
                                                        invoke sys.out_cstr
                                                        a0 = mem64[stack + frame.rv]
                                                        invoke sys.out_u64
                                                        invoke sys.out_nl
                                                        a0 = mem64[stack + frame.lbl_h]
                                                        invoke normalize_t0
                                                    end
                                                else
                                                    a0 = mem64[stack + frame.rv]
                                                    invoke load_imm_t1
                                                    a0 := s_aux3
                                                    a1 = mem64[stack + frame.lbl_h]
                                                    invoke compound_op
                                                end
                                            else
                                                a0 = mem64[stack + frame.rv]
                                                invoke load_imm_t1
                                                a0 := s_aux3
                                                a1 = mem64[stack + frame.lbl_h]
                                                invoke compound_op
                                            end
                                        else
                                            a0 = mem64[stack + frame.rk]
                                            a1 = mem64[stack + frame.rv]
                                            invoke load_rhs_t1
                                            a0 := s_aux3
                                            a1 = mem64[stack + frame.lbl_h]
                                            invoke compound_op
                                        end
                                        a0 = mem64[stack + frame.lbl_h]
                                        a1 = mem64[stack + frame.lbl_e]
                                        a2 = mem64[stack + frame.lbl_c]
                                        invoke emit_store_base_off
                                        goto .done
                                    end
                                end
                            end
                        end
                    end

                    // Zero-spill fast path for general scalar store with simple or base+off RHS (mirrors calc_spill_stmt)
                    if s_aux3 == defs.TK_EQ then
                        a0 = mem64[stack + frame.lbl_h]
                        invoke is_scalar_mem_type
                        if r0 ~= 0 then
                            a0 := s_aux2
                            invoke classify_simple_rhs
                            if r0 ~= 0 then
                                mem64[stack + frame.rk] = r0
                                mem64[stack + frame.rv] = r1
                                a0 := s_aux
                                a1 := s_depth
                                invoke addr_expr
                                addr.near @a0, s_t1_mov_t0
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.rk]
                                a1 = mem64[stack + frame.rv]
                                invoke load_rhs_t0
                                a0 = mem64[stack + frame.lbl_h]
                                invoke store_typed_t1_t0
                                goto .done
                            end
                            a0 := s_aux2
                            invoke parser.node_ptr
                            op = mem32[r0 + defs.AstNode.type_id]
                            mem64[stack + frame.lbl_c] = op
                            a0 := s_aux2
                            a1 := op
                            invoke try_opt2_base_off
                            if r0 <u GP_SLOT_LIMIT then
                                mem64[stack + frame.rk] = r0
                                mem64[stack + frame.rv] = r1
                                a0 := s_aux
                                a1 := s_depth
                                invoke addr_expr
                                addr.near @a0, s_t1_mov_t0
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.lbl_c]
                                a1 = mem64[stack + frame.rk]
                                a2 = mem64[stack + frame.rv]
                                invoke emit_load_base_off
                                a0 = mem64[stack + frame.lbl_h]
                                invoke store_typed_t1_t0
                                goto .done
                            end
                        end
                    end

                    a0 := s_aux
                    a1 := s_depth
                    invoke addr_expr
                    addr.near @a0, s_spill_e
                    invoke sys.out_cstr
                    a0 := s_depth
                    invoke sys.out_u64
                    addr.near @a0, s_spill_e_end
                    invoke sys.out_cstr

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
                        a1 := s_depth
                        a1 += 1
                        invoke expr
                    else
                        if s_aux3 == defs.TK_SHL_EQ then
                            a0 := s_aux2
                            invoke get_const_shift
                            if r1 ~= 0 then
                                mem64[stack + frame.rv] = r0
                                addr.near @a0, s_reload_t0_e
                                invoke sys.out_cstr
                                a0 := s_depth
                                invoke sys.out_u64
                                addr.near @a0, s_rbrack_nl
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.lbl_h]
                                invoke load_typed_t0
                                a2 = mem64[stack + frame.rv]
                                a0 = 0
                                a1 = mem64[stack + frame.lbl_h]
                                invoke shift_t0
                                goto .mem_store
                            end
                        elseif s_aux3 == defs.TK_SHR_EQ then
                            a0 := s_aux2
                            invoke get_const_shift
                            if r1 ~= 0 then
                                mem64[stack + frame.rv] = r0
                                addr.near @a0, s_reload_t0_e
                                invoke sys.out_cstr
                                a0 := s_depth
                                invoke sys.out_u64
                                addr.near @a0, s_rbrack_nl
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.lbl_h]
                                invoke load_typed_t0
                                a2 = mem64[stack + frame.rv]
                                a0 = 1
                                a1 = mem64[stack + frame.lbl_h]
                                invoke shift_t0
                                goto .mem_store
                            end
                        end
                        a0 := s_aux2
                        invoke classify_simple_rhs
                        mem64[stack + frame.rk] = r0
                        mem64[stack + frame.rv] = r1
                        kind = mem64[stack + frame.rk]
                        if kind ~= 0 then
                            // t0 already holds the lvalue address; load old value into t0
                            a0 = mem64[stack + frame.lbl_h]
                            invoke load_typed_t0

                            kind = mem64[stack + frame.rk]
                            if kind == 1 then
                                a0 = mem64[stack + frame.lbl_h]
                                invoke sema.type_ptr
                                kind = mem32[r0 + defs.TypeDesc.kind]
                                if kind == defs.TY_FLOAT then
                                    a0 = mem64[stack + frame.rv]
                                    invoke load_imm_t1
                                    a0 := s_aux3
                                    a1 = mem64[stack + frame.lbl_h]
                                    invoke compound_op
                                else
                                op = 4095
                                kind = mem64[stack + frame.rv]
                                if s_aux3 == defs.TK_PLUS_EQ then
                                    if kind <=u op then
                                        if kind ~= 0 then
                                            addr.near @a0, s_t0_add_imm
                                            invoke sys.out_cstr
                                            a0 = mem64[stack + frame.rv]
                                            invoke sys.out_u64
                                            invoke sys.out_nl
                                        end
                                        a0 = mem64[stack + frame.lbl_h]
                                        invoke normalize_t0
                                    else
                                        a0 = mem64[stack + frame.rv]
                                        invoke load_imm_t1
                                        a0 := s_aux3
                                        a1 = mem64[stack + frame.lbl_h]
                                        invoke compound_op
                                    end
                                elseif s_aux3 == defs.TK_MINUS_EQ then
                                    if kind <=u op then
                                        if kind ~= 0 then
                                            addr.near @a0, s_t0_sub_imm
                                            invoke sys.out_cstr
                                            a0 = mem64[stack + frame.rv]
                                            invoke sys.out_u64
                                            invoke sys.out_nl
                                        end
                                        a0 = mem64[stack + frame.lbl_h]
                                        invoke normalize_t0
                                    else
                                        a0 = mem64[stack + frame.rv]
                                        invoke load_imm_t1
                                        a0 := s_aux3
                                        a1 = mem64[stack + frame.lbl_h]
                                        invoke compound_op
                                    end
                                else
                                    a0 = mem64[stack + frame.rv]
                                    invoke load_imm_t1
                                    a0 := s_aux3
                                    a1 = mem64[stack + frame.lbl_h]
                                    invoke compound_op
                                end
                                end
                            else
                                a0 = mem64[stack + frame.rk]
                                a1 = mem64[stack + frame.rv]
                                invoke load_rhs_t1
                                a0 := s_aux3
                                a1 = mem64[stack + frame.lbl_h]
                                invoke compound_op
                            end
                        else
                            a0 := s_aux2
                            a1 := s_depth
                            a1 += 1
                            invoke expr
                            addr.near @a0, s_spill_e
                            invoke sys.out_cstr
                            a0 := s_depth
                            a0 += 1
                            invoke sys.out_u64
                            addr.near @a0, s_spill_e_end
                            invoke sys.out_cstr

                            addr.near @a0, s_reload_t0_e
                            invoke sys.out_cstr
                            a0 := s_depth
                            invoke sys.out_u64
                            addr.near @a0, s_rbrack_nl
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.lbl_h]
                            invoke load_typed_t0

                            addr.near @a0, s_reload_t1_e
                            invoke sys.out_cstr
                            a0 := s_depth
                            a0 += 1
                            invoke sys.out_u64
                            addr.near @a0, s_rbrack_nl
                            invoke sys.out_cstr

                            a0 := s_aux3
                            a1 = mem64[stack + frame.lbl_h]
                            invoke compound_op
                        end
                    end

                .mem_store:
                    addr.near @a0, s_reload_t1_e
                    invoke sys.out_cstr
                    a0 := s_depth
                    invoke sys.out_u64
                    addr.near @a0, s_rbrack_nl
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.lbl_h]
                    invoke store_typed_t1_t0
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
                            invoke sema.type_ptr
                            kind = mem32[r0 + defs.TypeDesc.kind]
                            if kind == defs.TY_FLOAT then
                                s_aux2 = 1
                            end
                        end
                    end
                elseif kind == defs.NK_CALL then
                    a0 := s_aux
                    invoke can_inline_leaf
                    if r0 == defs.INL_EXPR then
                        s_aux2 = 1
                    end
                end
                if s_aux2 ~= 0 then
                    invoke alloc_lbl
                    mem64[stack + frame.lbl_h] = r0 // lbl_else
                    a0 := s_aux
                    a1 := s_depth
                    a2 = 0
                    a3 = mem64[stack + frame.lbl_h]
                    invoke cond_jump
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 := s_depth
                    a2 = mem64[stack + frame.is_tail]
                    invoke stmt
                    s_aux = mem32[s_np + defs.AstNode.c]
                    if s_aux ~= 0 then
                        invoke alloc_lbl
                        mem64[stack + frame.lbl_e] = r0 // lbl_end
                        addr.near @a0, s_goto_l
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.lbl_e]
                        invoke sys.out_u64
                        invoke sys.out_nl
                        addr.near @a0, s_lbl_def
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.lbl_h]
                        invoke sys.out_u64
                        addr.near @a0, s_colon_nl
                        invoke sys.out_cstr
                        a0 := s_aux
                        a1 := s_depth
                        a2 = mem64[stack + frame.is_tail]
                        invoke stmt
                        addr.near @a0, s_lbl_def
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.lbl_e]
                        invoke sys.out_u64
                        addr.near @a0, s_colon_nl
                        invoke sys.out_cstr
                    else
                        addr.near @a0, s_lbl_def
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.lbl_h]
                        invoke sys.out_u64
                        addr.near @a0, s_colon_nl
                        invoke sys.out_cstr
                    end
                    goto .done
                end
                a0 := s_aux
                a1 := s_depth
                a2 = 0
                a3 = 0
                invoke cond_branch
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_depth
                a2 = mem64[stack + frame.is_tail]
                invoke stmt
                s_aux = mem32[s_np + defs.AstNode.c]
                if s_aux ~= 0 then
                    addr.near @a0, s_else_nl
                    invoke sys.out_cstr
                    a0 := s_aux
                    a1 := s_depth
                    a2 = mem64[stack + frame.is_tail]
                    invoke stmt
                end
                addr.near @a0, s_end_nl
                invoke sys.out_cstr
                goto .done
            end

            if kind == defs.NK_WHILE then
                invoke alloc_lbl
                mem64[stack + frame.lbl_h] = r0
                invoke alloc_lbl
                mem64[stack + frame.lbl_e] = r0

                op = mem64[state + defs.State.cur_brk_lbl]
                mem64[stack + frame.old_brk] = op
                op = mem64[state + defs.State.cur_cnt_lbl]
                mem64[stack + frame.old_cnt] = op

                op = mem64[stack + frame.lbl_e]
                mem64[state + defs.State.cur_brk_lbl] = op
                op = mem64[stack + frame.lbl_h]
                mem64[state + defs.State.cur_cnt_lbl] = op

                // .L<head>:
                addr.near @a0, s_lbl_def
                invoke sys.out_cstr
                a0 = mem64[stack + frame.lbl_h]
                invoke sys.out_u64
                addr.near @a0, s_colon_nl
                invoke sys.out_cstr

                // cond (direct inverted branch to .L<end>; elide unreachable exit on constant-true `while`)
                a0 = mem32[s_np + defs.AstNode.a]
                invoke try_eval_int_const
                if r0 == 0 then
                    goto .while_emit_cond
                elseif r1 == 0 then
                .while_emit_cond:
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    a2 = 1
                    a3 = mem64[stack + frame.lbl_e]
                    invoke cond_branch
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
                addr.near @a0, s_goto_l
                invoke sys.out_cstr
                a0 = mem64[stack + frame.lbl_h]
                invoke sys.out_u64
                invoke sys.out_nl

                // .L<end>:
                addr.near @a0, s_lbl_def
                invoke sys.out_cstr
                a0 = mem64[stack + frame.lbl_e]
                invoke sys.out_u64
                addr.near @a0, s_colon_nl
                invoke sys.out_cstr

                op = mem64[stack + frame.old_brk]
                mem64[state + defs.State.cur_brk_lbl] = op
                op = mem64[stack + frame.old_cnt]
                mem64[state + defs.State.cur_cnt_lbl] = op
                goto .done
            end

            if kind == defs.NK_FOR_RANGE then
                invoke alloc_lbl
                mem64[stack + frame.lbl_h] = r0
                invoke alloc_lbl
                mem64[stack + frame.lbl_c] = r0
                invoke alloc_lbl
                mem64[stack + frame.lbl_e] = r0

                a0 = mem32[s_np + defs.AstNode.d]
                invoke sema.sym_ptr
                s_aux = mem32[r0 + defs.Sym.slot]     // loop var slot
                s_aux2 = mem32[r0 + defs.Sym.type_id] // loop var type_id

                // Evaluate lo -> slot
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_depth
                invoke expr
                a0 := s_aux
                invoke store_slot_t0

                // Evaluate hi -> constant 0..4095 fast path (no spill!) or frame.e<depth>
                s_aux3 = 0
                a0 = mem32[s_np + defs.AstNode.b]
                invoke classify_simple_rhs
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
                    invoke expr
                    addr.near @a0, s_spill_e
                    invoke sys.out_cstr
                    a0 := s_depth
                    invoke sys.out_u64
                    addr.near @a0, s_spill_e_end
                    invoke sys.out_cstr
                end

                op = mem64[state + defs.State.cur_brk_lbl]
                mem64[stack + frame.old_brk] = op
                op = mem64[state + defs.State.cur_cnt_lbl]
                mem64[stack + frame.old_cnt] = op

                op = mem64[stack + frame.lbl_e]
                mem64[state + defs.State.cur_brk_lbl] = op
                op = mem64[stack + frame.lbl_c]
                mem64[state + defs.State.cur_cnt_lbl] = op

                // .L<head>:
                addr.near @a0, s_lbl_def
                invoke sys.out_cstr
                a0 = mem64[stack + frame.lbl_h]
                invoke sys.out_u64
                addr.near @a0, s_colon_nl
                invoke sys.out_cstr

                if s_aux3 ~= 0 then
                    // Constant bound 0..4095: compare loop var directly against immediate!
                    a0 := s_aux
                    invoke get_slot_reg
                    mem64[stack + frame.rk] = r0
                    if r0 <u GP_SLOT_LIMIT then
                        addr.near @a0, s_if_rs_pfx
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.rk]
                        invoke sys.out_u64
                    else
                        a0 := s_aux
                        invoke load_slot_t0
                        addr.near @a0, s_if_t0_pfx
                        invoke sys.out_cstr
                    end
                    a0 := s_aux2
                    invoke sema.type_ptr
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    a0 = defs.OP_GE
                    if kind == defs.TY_INT then
                        a1 = 1
                    else
                        a1 = 0
                    end
                    a2 = 0
                    invoke emit_cmp_op
                    a0 = mem64[stack + frame.rv]
                    invoke sys.out_u64
                    addr.near @a0, s_then_goto_l
                    invoke sys.out_cstr
                else
                    // Reload hi into t1 and exit if loop var >= hi (signed or unsigned)
                    addr.near @a0, s_reload_t1_e
                    invoke sys.out_cstr
                    a0 := s_depth
                    invoke sys.out_u64
                    addr.near @a0, s_rbrack_nl
                    invoke sys.out_cstr

                    a0 := s_aux
                    invoke get_slot_reg
                    mem64[stack + frame.rk] = r0
                    if r0 <u GP_SLOT_LIMIT then
                        addr.near @a0, s_if_rs_pfx
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.rk]
                        invoke sys.out_u64
                        a0 := s_aux2
                        invoke sema.type_ptr
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        a0 = defs.OP_GE
                        if kind == defs.TY_INT then
                            a1 = 1
                        else
                            a1 = 0
                        end
                        a2 = 0
                        invoke emit_cmp_op
                        addr.near @a0, s_t1_then_goto_l
                        invoke sys.out_cstr
                    else
                        a0 := s_aux
                        invoke load_slot_t0
                        a0 := s_aux2
                        invoke sema.type_ptr
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        if kind == defs.TY_INT then
                            addr.near @a0, s_if_ges_goto
                        else
                            addr.near @a0, s_if_geu_goto
                        end
                        invoke sys.out_cstr
                    end
                end
                a0 = mem64[stack + frame.lbl_e]
                invoke sys.out_u64
                invoke sys.out_nl
                addr.near @a0, s_end_nl
                invoke sys.out_cstr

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
                addr.near @a0, s_lbl_def
                invoke sys.out_cstr
                a0 = mem64[stack + frame.lbl_c]
                invoke sys.out_u64
                addr.near @a0, s_colon_nl
                invoke sys.out_cstr

                a0 := s_aux
                invoke get_slot_reg
                if r0 <u GP_SLOT_LIMIT then
                    mem64[stack + frame.rk] = r0
                    addr.near @a0, s_rs_ind
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.rk]
                    invoke sys.out_u64
                    addr.near @a0, s_add_eq_sp
                    invoke sys.out_cstr
                    addr.near @a0, s_one_nl
                    invoke sys.out_cstr
                    a0 := s_aux2
                    a1 = mem64[stack + frame.rk]
                    invoke normalize_rs
                else
                    a0 := s_aux
                    invoke load_slot_t0
                    addr.near @a0, s_t0_inc
                    invoke sys.out_cstr
                    a0 := s_aux2
                    invoke normalize_t0
                    a0 := s_aux
                    invoke store_slot_t0
                end

                // goto .L<head>
                addr.near @a0, s_goto_l
                invoke sys.out_cstr
                a0 = mem64[stack + frame.lbl_h]
                invoke sys.out_u64
                invoke sys.out_nl

                // .L<end>:
                addr.near @a0, s_lbl_def
                invoke sys.out_cstr
                a0 = mem64[stack + frame.lbl_e]
                invoke sys.out_u64
                addr.near @a0, s_colon_nl
                invoke sys.out_cstr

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
                addr.near @a0, s_goto_l
                invoke sys.out_cstr
                a0 = mem64[state + defs.State.cur_brk_lbl]
                invoke sys.out_u64
                invoke sys.out_nl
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
                addr.near @a0, s_goto_l
                invoke sys.out_cstr
                a0 = mem64[state + defs.State.cur_cnt_lbl]
                invoke sys.out_u64
                invoke sys.out_nl
                goto .done
            end

            if kind == defs.NK_RETURN then
                op = mem64[state + defs.State.inl_depth]
                if op ~= 0 then
                    invoke cur_inl_frame
                    mem64[stack + frame.lbl_h] = r0
                    s_aux = mem32[s_np + defs.AstNode.a]
                    if s_aux ~= 0 then
                        kind = mem64[r0 + defs.InlFrame.is_void]
                        if kind == 0 then
                            a0 := s_aux
                            a1 := s_depth
                            invoke expr
                        end
                    end
                    kind = mem64[stack + frame.is_tail]
                    if kind == 0 then
                        addr.near @a0, s_goto_l
                        invoke sys.out_cstr
                        op = mem64[stack + frame.lbl_h]
                        a0 = mem64[op + defs.InlFrame.ret_lbl]
                        invoke sys.out_u64
                        invoke sys.out_nl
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
                            invoke vec_expr
                            addr.near @a0, s_vec_to_t0_lo
                            invoke sys.out_cstr
                        else
                            a0 := s_aux
                            a1 := s_depth
                            invoke expr
                        end
                        addr.near @a0, s_spill_e
                        invoke sys.out_cstr
                        a0 := s_depth
                        invoke sys.out_u64
                        addr.near @a0, s_spill_e_end
                        invoke sys.out_cstr
                        a0 := s_aux2
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke sema.is_vec_type
                        if r0 ~= 0 then
                            a0 := s_aux2
                            a1 := s_depth
                            a1 += 1
                            a2 = 0
                            invoke vec_expr
                            addr.near @a0, s_vec_to_t0_lo
                            invoke sys.out_cstr
                        else
                            a0 := s_aux2
                            a1 := s_depth
                            a1 += 1
                            invoke expr
                        end
                        addr.near @a0, s_r1_mov_t0
                        invoke sys.out_cstr
                        addr.near @a0, s_reload_r0_e
                        invoke sys.out_cstr
                        a0 := s_depth
                        invoke sys.out_u64
                        addr.near @a0, s_rbrack_nl
                        invoke sys.out_cstr
                    else
                        a0 := s_aux
                        invoke parser.node_ptr
                        kind = mem32[r0 + defs.AstNode.kind]
                        op = mem32[r0 + defs.AstNode.op]
                        if kind == defs.NK_CALL then
                            if op == 0 then
                                a0 := s_aux
                                invoke can_inline_leaf
                                if r0 == 0 then
                                    a0 := s_aux
                                    a1 := s_depth
                                    a2 = 0
                                    invoke call_raw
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
                                            invoke sema.type_ptr
                                            kind = mem32[r0 + defs.TypeDesc.kind]
                                            op = mem32[r0 + defs.TypeDesc.size]
                                            if kind == defs.TY_INT then
                                                goto .ret_ext_norm
                                            elseif kind == defs.TY_UINT then
                                                goto .ret_ext_norm
                                            elseif kind == defs.TY_ENUM then
                                            .ret_ext_norm:
                                                if op <u 8 then
                                                    addr.near @a0, s_t0_mov_r0
                                                    invoke sys.out_cstr
                                                    a0 = mem64[stack + frame.rk]
                                                    invoke normalize_t0
                                                    addr.near @a0, s_r0_mov_t0
                                                    invoke sys.out_cstr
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
                            invoke vec_expr
                            a0 = mem64[stack + frame.rk]
                            invoke sema.type_ptr
                            kind = mem32[r0 + defs.TypeDesc.count]
                            if kind == 2 then
                                addr.near @a0, s_vec_to_r0_lo
                            else
                                addr.near @a0, s_vec_to_r01
                            end
                            invoke sys.out_cstr
                            goto .ret_val_done
                        end
                        // Direct simple returns: `return <imm>` or `return <r_sK>` without t0 bounce
                        a0 := s_aux
                        invoke classify_simple_rhs
                        if r0 == 1 then
                            op = 65535
                            if r1 <=u op then
                                mem64[stack + frame.rv] = r1
                                addr.near @a0, s_r0_eq_imm
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.rv]
                                invoke sys.out_u64
                                invoke sys.out_nl
                                goto .ret_val_done
                            end
                        elseif r0 == 2 then
                            a0 := r1
                            invoke get_slot_reg
                            if r0 <u GP_SLOT_LIMIT then
                                mem64[stack + frame.rv] = r0
                                addr.near @a0, s_r0_mov_rs
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.rv]
                                invoke sys.out_u64
                                invoke sys.out_nl
                                goto .ret_val_done
                            end
                        end
                        a0 := s_aux
                        a1 := s_depth
                        invoke expr
                        addr.near @a0, s_r0_mov_t0
                        invoke sys.out_cstr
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
                        invoke sema.type_ptr
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        if kind == defs.TY_VEC then
                            kind = mem32[r0 + defs.TypeDesc.count]
                            if kind >=u 3 then
                                op = 1
                                mem64[stack + frame.rv] = op
                            end
                        end
                    end
                    if s_aux ~= 0 then
                        addr.near @a0, s_save_dr0
                        invoke sys.out_cstr
                        op = mem64[stack + frame.rv]
                        if op ~= 0 then
                            addr.near @a0, s_save_dr1
                            invoke sys.out_cstr
                        end
                    end
                    a0 = 0
                    a1 := s_depth
                    invoke emit_defers_down_to
                    if s_aux ~= 0 then
                        addr.near @a0, s_load_dr0
                        invoke sys.out_cstr
                        op = mem64[stack + frame.rv]
                        if op ~= 0 then
                            addr.near @a0, s_load_dr1
                            invoke sys.out_cstr
                        end
                    end
                end
                kind = mem64[stack + frame.is_tail]
                if kind == 0 then
                    addr.near @a0, s_goto_l
                    invoke sys.out_cstr
                    a0 = mem64[state + defs.State.cur_ret_lbl]
                    invoke sys.out_u64
                    invoke sys.out_nl
                else
                    kind = mem64[state + defs.State.defer_cnt]
                    if kind ~= 0 then
                        addr.near @a0, s_goto_l
                        invoke sys.out_cstr
                        a0 = mem64[state + defs.State.cur_ret_lbl]
                        invoke sys.out_u64
                        invoke sys.out_nl
                    end
                end
                goto .done
            end

            if kind == defs.NK_MATCH then
                // Opt 3: Dense integer match -> PC-relative i32 jump table in rodata
                a0 := s_np
                a1 := s_depth
                a2 = mem64[stack + frame.is_tail]
                invoke try_emit_dense_match
                if r0 ~= 0 then
                    goto .done
                end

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
                        invoke expr

                        // Reserve arm_cnt consecutive labels for arm bodies: base_lbl .. base_lbl + arm_cnt - 1
                        kind = mem64[state + defs.State.next_lbl]
                        mem64[stack + frame.lbl_c] = kind
                        op := kind
                        op += s_aux3
                        mem64[state + defs.State.next_lbl] = op

                        invoke alloc_lbl
                        mem64[stack + frame.lbl_e] = r0     // match end label
                        a0 = mem32[s_np + defs.AstNode.c]
                        if a0 ~= 0 then
                            invoke alloc_lbl
                            mem64[stack + frame.lbl_h] = r0 // else label
                        else
                            kind = mem64[stack + frame.lbl_e]
                            mem64[stack + frame.lbl_h] = kind
                        end

                        addr.near @a0, s_match_t0
                        invoke sys.out_cstr

                        // Emit `when v0, v1 goto .L<base_lbl + i>` for each arm
                        s_aux = mem32[s_np + defs.AstNode.b]
                        s_aux3 = mem64[stack + frame.lbl_c] // cur arm label
                        while s_aux ~= 0 do
                            addr.near @a0, s_when_pfx
                            invoke sys.out_cstr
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
                                    addr.near @a0, s_comma_sp
                                    invoke sys.out_cstr
                                else
                                    kind = 1
                                    mem64[stack + frame.rv] = kind
                                end
                                a0 := s_aux2
                                invoke parser.node_ptr
                                a0 = mem64[r0 + defs.AstNode.val]
                                invoke sys.out_u64
                                a0 := s_aux2
                                invoke parser.node_ptr
                                s_aux2 = mem32[r0 + defs.AstNode.next]
                            end
                            addr.near @a0, s_when_goto_l
                            invoke sys.out_cstr
                            a0 := s_aux3
                            invoke sys.out_u64
                            invoke sys.out_nl

                            s_aux3 += 1
                            a0 := s_aux
                            invoke parser.node_ptr
                            s_aux = mem32[r0 + defs.AstNode.next]
                        end

                        addr.near @a0, s_else_goto_l
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.lbl_h]
                        invoke sys.out_u64
                        invoke sys.out_nl
                        addr.near @a0, s_end_nl
                        invoke sys.out_cstr

                        // Emit arm bodies
                        s_aux = mem32[s_np + defs.AstNode.b]
                        s_aux3 = mem64[stack + frame.lbl_c]
                        while s_aux ~= 0 do
                            addr.near @a0, s_lbl_def
                            invoke sys.out_cstr
                            a0 := s_aux3
                            invoke sys.out_u64
                            addr.near @a0, s_colon_nl
                            invoke sys.out_cstr

                            a0 := s_aux
                            invoke parser.node_ptr
                            a0 = mem32[r0 + defs.AstNode.b]
                            a1 := s_depth
                            a2 = mem64[stack + frame.is_tail]
                            invoke stmt

                            addr.near @a0, s_goto_l
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.lbl_e]
                            invoke sys.out_u64
                            invoke sys.out_nl

                            s_aux3 += 1
                            a0 := s_aux
                            invoke parser.node_ptr
                            s_aux = mem32[r0 + defs.AstNode.next]
                        end

                        // Optional else block
                        a0 = mem32[s_np + defs.AstNode.c]
                        if a0 ~= 0 then
                            addr.near @a0, s_lbl_def
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.lbl_h]
                            invoke sys.out_u64
                            addr.near @a0, s_colon_nl
                            invoke sys.out_cstr
                            a0 = mem32[s_np + defs.AstNode.c]
                            a1 := s_depth
                            a2 = mem64[stack + frame.is_tail]
                            invoke stmt
                        end

                        // .L<end>:
                        addr.near @a0, s_lbl_def
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.lbl_e]
                        invoke sys.out_u64
                        addr.near @a0, s_colon_nl
                        invoke sys.out_cstr
                        goto .done
                    end
                end

                // Fallback path (negative or >4095 patterns): evaluate selector once -> spill to frame.e<depth>
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_depth
                invoke expr
                addr.near @a0, s_spill_e
                invoke sys.out_cstr
                a0 := s_depth
                invoke sys.out_u64
                addr.near @a0, s_spill_e_end
                invoke sys.out_cstr

                invoke alloc_lbl
                mem64[stack + frame.lbl_e] = r0     // match end label

                s_aux = mem32[s_np + defs.AstNode.b] // cur NK_WHEN_ARM
                while s_aux ~= 0 do
                    a0 := s_aux
                    invoke parser.node_ptr
                    s_aux2 = mem32[r0 + defs.AstNode.a] // first label
                    s_aux3 = mem32[r0 + defs.AstNode.b] // arm body

                    invoke alloc_lbl
                    mem64[stack + frame.lbl_h] = r0     // next arm label

                    // Load selector into t0
                    addr.near @a0, s_reload_t0_e
                    invoke sys.out_cstr
                    a0 := s_depth
                    invoke sys.out_u64
                    addr.near @a0, s_rbrack_nl
                    invoke sys.out_cstr

                    // Check single-label vs multi-label arm
                    a0 := s_aux2
                    invoke parser.node_ptr
                    op = mem32[r0 + defs.AstNode.next]
                    if op == 0 then
                        // Single label: if t0 ~= val then goto .L<next> end
                        a0 = mem64[r0 + defs.AstNode.val]
                        invoke load_imm_t1
                        addr.near @a0, s_if_neq_goto
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.lbl_h]
                        invoke sys.out_u64
                        invoke sys.out_nl
                        addr.near @a0, s_end_nl
                        invoke sys.out_cstr
                    else
                        // Multi-label: if t0 == val_i then goto .L<body> end ... goto .L<next>; .L<body>:
                        invoke alloc_lbl
                        mem64[stack + frame.lbl_c] = r0 // body label
                        while s_aux2 ~= 0 do
                            a0 := s_aux2
                            invoke parser.node_ptr
                            a0 = mem64[r0 + defs.AstNode.val]
                            invoke load_imm_t1
                            addr.near @a0, s_if_eq_goto
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.lbl_c]
                            invoke sys.out_u64
                            invoke sys.out_nl
                            addr.near @a0, s_end_nl
                            invoke sys.out_cstr
                            a0 := s_aux2
                            invoke parser.node_ptr
                            s_aux2 = mem32[r0 + defs.AstNode.next]
                        end
                        addr.near @a0, s_goto_l
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.lbl_h]
                        invoke sys.out_u64
                        invoke sys.out_nl
                        addr.near @a0, s_lbl_def
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.lbl_c]
                        invoke sys.out_u64
                        addr.near @a0, s_colon_nl
                        invoke sys.out_cstr
                    end

                    // Arm body (scoped, no fallthrough)
                    a0 := s_aux3
                    a1 := s_depth
                    a2 = mem64[stack + frame.is_tail]
                    invoke stmt

                    addr.near @a0, s_goto_l
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.lbl_e]
                    invoke sys.out_u64
                    invoke sys.out_nl

                    addr.near @a0, s_lbl_def
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.lbl_h]
                    invoke sys.out_u64
                    addr.near @a0, s_colon_nl
                    invoke sys.out_cstr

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
                addr.near @a0, s_lbl_def
                invoke sys.out_cstr
                a0 = mem64[stack + frame.lbl_e]
                invoke sys.out_u64
                addr.near @a0, s_colon_nl
                invoke sys.out_cstr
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

            if kind == defs.NK_ASM_PORTABLE then
                a0 := s_np
                a1 := s_depth
                invoke emit_asm_portable
                goto .done
            end

            if kind == defs.NK_RAW_ASM then
                a0 = mem64[s_np + defs.AstNode.ptr]
                a1 = mem64[s_np + defs.AstNode.len]
                if a1 ~= 0 then
                    invoke sys.out_bytes
                    invoke sys.out_nl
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
                    invoke vec_expr
                else
                    a0 := s_aux
                    a1 := s_depth
                    invoke expr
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
            invoke sys.alloc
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

            invoke alloc_lbl
            mem64[stack + frame.end_lbl] = r0
            a0 = mem32[s_np + defs.AstNode.c]
            if a0 ~= 0 then
                invoke alloc_lbl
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

            a0 = JtDesc.SIZE
            invoke sys.alloc
            t0 = 0
            mem64[r0 + JtDesc.next] = t0
            t0 = mem64[stack + frame.jt_id]
            mem64[r0 + JtDesc.jt_id] = t0
            t0 = mem64[stack + frame.fn_sym_id]
            mem64[r0 + JtDesc.fn_sym_id] = t0
            t0 = mem64[stack + frame.span]
            mem64[r0 + JtDesc.span] = t0
            mem64[r0 + JtDesc.entries] = s_entries

            t0 = mem64[state + defs.State.jt_tail]
            if t0 == 0 then
                mem64[state + defs.State.jt_head] = r0
            else
                mem64[t0 + JtDesc.next] = r0
            end
            mem64[state + defs.State.jt_tail] = r0

            t0 = 1
            mem64[state + defs.State.cur_fn_has_jt] = t0

            // Evaluate selector into t0
            a0 = mem32[s_np + defs.AstNode.a]
            a1 = mem64[stack + frame.depth]
            invoke expr

            // Bias selector by min_val if min_val != 0
            t0 = mem64[stack + frame.min_val]
            if t0 ~= 0 then
                t1 = 4095
                if t0 >s 0 then
                    if t0 <=u t1 then
                        addr.near @a0, s_t0_sub_imm
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.min_val]
                        invoke sys.out_u64
                        invoke sys.out_nl
                        goto .bias_done
                    end
                elseif t0 <s 0 then
                    a0 = 0
                    a0 -= t0
                    if a0 <=u t1 then
                        mem64[stack + frame.min_val] = a0
                        addr.near @a0, s_t0_add_imm
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.min_val]
                        invoke sys.out_u64
                        invoke sys.out_nl
                        goto .bias_done
                    end
                end
                a0 = mem64[stack + frame.min_val]
                invoke load_imm_t1
                addr.near @a0, s_t0_sub_t1
                invoke sys.out_cstr
            .bias_done:
            end

            // Bounds check: if t0 >=u <span_u> then goto .L<else_lbl> end
            addr.near @a0, s_if_geu_imm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.span]
            invoke sys.out_u64
            addr.near @a0, s_then_goto_l
            invoke sys.out_cstr
            a0 = mem64[stack + frame.else_lbl]
            invoke sys.out_u64
            invoke sys.out_nl
            addr.near @a0, s_end_nl
            invoke sys.out_cstr

            // PC-relative i32 jump table dispatch
            addr.near @a0, s_jt_addr
            invoke sys.out_cstr
            a0 = mem64[stack + frame.fn_sym_id]
            invoke sym_name
            addr.near @a0, s_jt_mid
            invoke sys.out_cstr
            a0 = mem64[stack + frame.jt_id]
            invoke sys.out_u64
            invoke sys.out_nl

            addr.near @a0, s_jt_load_add
            invoke sys.out_cstr

            addr.near @a0, s_jt_disp_1
            invoke sys.out_cstr
            a0 = mem64[stack + frame.fn_sym_id]
            invoke sym_name
            addr.near @a0, s_jt_mid
            invoke sys.out_cstr
            a0 = mem64[stack + frame.jt_id]
            invoke sys.out_u64
            addr.near @a0, s_jt_disp_2
            invoke sys.out_cstr
            a0 = mem64[stack + frame.fn_sym_id]
            invoke sym_name
            addr.near @a0, s_jt_mid
            invoke sys.out_cstr
            a0 = mem64[stack + frame.jt_id]
            invoke sys.out_u64
            addr.near @a0, s_jt_disp_3
            invoke sys.out_cstr

            // Emit arm bodies
            s_arm = mem32[s_np + defs.AstNode.b]
            s_i = mem64[stack + frame.base_lbl]
            while s_arm ~= 0 do
                addr.near @a0, s_lbl_def
                invoke sys.out_cstr
                a0 := s_i
                invoke sys.out_u64
                addr.near @a0, s_colon_nl
                invoke sys.out_cstr

                a0 := s_arm
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.b]
                a1 = mem64[stack + frame.depth]
                a2 = mem64[stack + frame.is_tail]
                invoke stmt

                addr.near @a0, s_goto_l
                invoke sys.out_cstr
                a0 = mem64[stack + frame.end_lbl]
                invoke sys.out_u64
                invoke sys.out_nl

                s_i += 1
                a0 := s_arm
                invoke parser.node_ptr
                s_arm = mem32[r0 + defs.AstNode.next]
            end

            // Optional else block
            a0 = mem32[s_np + defs.AstNode.c]
            if a0 ~= 0 then
                addr.near @a0, s_lbl_def
                invoke sys.out_cstr
                a0 = mem64[stack + frame.else_lbl]
                invoke sys.out_u64
                addr.near @a0, s_colon_nl
                invoke sys.out_cstr
                a0 = mem32[s_np + defs.AstNode.c]
                a1 = mem64[stack + frame.depth]
                a2 = mem64[stack + frame.is_tail]
                invoke stmt
            end

            // .L<end_lbl>:
            addr.near @a0, s_lbl_def
            invoke sys.out_cstr
            a0 = mem64[stack + frame.end_lbl]
            invoke sys.out_u64
            addr.near @a0, s_colon_nl
            invoke sys.out_cstr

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
        let s_op @ abi.s0, s_tid @ abi.s1, kind @ abi.t0
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_op := a0
            s_tid := a1
            a0 := s_tid
            invoke sema.type_ptr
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
                invoke fp_binop
                goto .done
            end
            match s_op
            when defs.TK_PLUS_EQ then
                addr.near @a0, s_t0_add_t1
                invoke sys.out_cstr
                a0 := s_tid
                invoke normalize_t0
            when defs.TK_MINUS_EQ then
                addr.near @a0, s_t0_sub_t1
                invoke sys.out_cstr
                a0 := s_tid
                invoke normalize_t0
            when defs.TK_STAR_EQ then
                addr.near @a0, s_t0_mul_t1
                invoke sys.out_cstr
                a0 := s_tid
                invoke normalize_t0
            when defs.TK_SLASH_EQ then
                a0 = defs.OP_DIV
                a1 := s_tid
                invoke int_divmod
            when defs.TK_AMP_EQ then
                addr.near @a0, s_t0_and_t1
                invoke sys.out_cstr
            when defs.TK_PIPE_EQ then
                addr.near @a0, s_t0_or_t1
                invoke sys.out_cstr
            when defs.TK_CARET_EQ then
                addr.near @a0, s_t0_xor_t1
                invoke sys.out_cstr
            when defs.TK_SHL_EQ then
                a0 = 0
                a1 := s_tid
                invoke var_shift_t0_t1
            when defs.TK_SHR_EQ then
                a0 = 1
                a1 := s_tid
                invoke var_shift_t0_t1
            end
        .done:
        end
        ret
    end

// ---- Top-Level Struct & Function Emitters ----

contract struct_decl
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
struct_decl:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_np @ abi.s0, s_sym @ abi.s1, s_cur @ abi.s2, s_fp @ abi.s3, s_td @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ftid: u64), align 16
            invoke parser.node_ptr
            s_np := r0
            a0 = mem32[s_np + defs.AstNode.d]
            invoke sema.sym_ptr
            s_sym := r0
            a0 = mem32[s_sym + defs.Sym.flags]
            movi @a1, defs.SFLG_EMITTED
            a0 &= a1
            if a0 ~= 0 then
                goto .struct_done
            end
            a0 = mem32[s_sym + defs.Sym.flags]
            movi @a1, defs.SFLG_EMITTED
            a0 |= a1
            mem32[s_sym + defs.Sym.flags] = a0:32

            // Topological emission: emit any local by-value struct field dependencies first
            s_cur = mem32[s_np + defs.AstNode.a]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_fp := r0
                a0 = mem32[s_fp + defs.AstNode.type_id]
                if a0 == 0 then
                    a0 = mem32[s_fp + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                    end
                end
                .sd_unwrap:
                if a0 ~= 0 then
                    invoke sema.type_ptr
                    s_td := r0
                    a1 = mem32[s_td + defs.TypeDesc.kind]
                    if a1 == defs.TY_ARRAY then
                        a0 = mem32[s_td + defs.TypeDesc.elem]
                        goto .sd_unwrap
                    end
                    if a1 == defs.TY_STRUCT then
                        a0 = mem32[s_td + defs.TypeDesc.sym_id]
                        if a0 ~= 0 then
                            invoke sema.sym_ptr
                            s_td := r0
                            a0 = mem32[s_td + defs.Sym.slot]
                            if a0 ~= 0 then
                                invoke sema.sym_ptr
                                a0 = mem32[r0 + defs.Sym.kind]
                                if a0 == defs.SYMK_MODULE then
                                    goto .sd_skip_dep
                                end
                            end
                            a1 = mem32[s_td + defs.Sym.node_id]
                            if a1 ~= 0 then
                                a0 = mem32[s_td + defs.Sym.flags]
                                movi @s_td, defs.SFLG_EMITTED
                                a0 &= s_td
                                if a0 == 0 then
                                    a0 := a1
                                    invoke struct_decl
                                end
                            end
                        .sd_skip_dep:
                        end
                    end
                end
                s_cur = mem32[s_fp + defs.AstNode.next]
            end

            a0 = mem32[s_sym + defs.Sym.type_id]
            invoke sema.type_ptr
            s_td := r0

            // Union: emit optional // hydro: union metadata + alignment-preserving struct <Name>, layout=c + assert
            a0 = mem32[s_np + defs.AstNode.flags]
            movi @a1, defs.NFLG_UNION
            a0 &= a1
            if a0 ~= 0 then
                a0 = mem32[s_np + defs.AstNode.flags]
                a0 &= defs.NFLG_EXPORT
                if a0 ~= 0 then
                    addr.near @a0, s_hydro_union_pfx
                    invoke sys.out_cstr
                    a0 = mem32[s_np + defs.AstNode.d]
                    invoke sym_name
                    invoke sys.out_nl
                    s_cur = mem32[s_np + defs.AstNode.a]
                    while s_cur ~= 0 do
                        a0 := s_cur
                        invoke parser.node_ptr
                        s_fp := r0
                        addr.near @a0, s_hydro_ufld_pfx
                        invoke sys.out_cstr
                        a0 = mem64[s_fp + defs.AstNode.ptr]
                        a1 = mem64[s_fp + defs.AstNode.len]
                        invoke sys.out_bytes
                        addr.near @a0, s_colon_sp
                        invoke sys.out_cstr
                        a0 = mem32[s_fp + defs.AstNode.type_id]
                        if a0 == 0 then
                            a0 = mem32[s_fp + defs.AstNode.a]
                            invoke parser.node_ptr
                            a0 = mem32[r0 + defs.AstNode.type_id]
                        end
                        invoke hydro_type
                        invoke sys.out_nl
                        s_cur = mem32[s_fp + defs.AstNode.next]
                    end
                    addr.near @a0, s_hydro_end_nl
                    invoke sys.out_cstr
                end
                addr.near @a0, s_struct_pfx
                invoke sys.out_cstr
                a0 = mem32[s_np + defs.AstNode.d]
                invoke sym_name
                addr.near @a0, s_layout_c
                invoke sys.out_cstr
                s_cur = mem32[s_td + defs.TypeDesc.size]
                s_fp = mem32[s_td + defs.TypeDesc.align]
                if s_fp >=u 8 then
                    addr.near @a0, s_union_a64
                    invoke sys.out_cstr
                    if s_cur >u 8 then
                        addr.near @a0, s_union_r_pfx
                        invoke sys.out_cstr
                        a0 := s_cur
                        a0 -= 8
                        invoke sys.out_u64
                        addr.near @a0, s_rbrack_nl0
                        invoke sys.out_cstr
                    end
                elseif s_fp >=u 4 then
                    addr.near @a0, s_union_a32
                    invoke sys.out_cstr
                    if s_cur >u 4 then
                        addr.near @a0, s_union_r_pfx
                        invoke sys.out_cstr
                        a0 := s_cur
                        a0 -= 4
                        invoke sys.out_u64
                        addr.near @a0, s_rbrack_nl0
                        invoke sys.out_cstr
                    end
                elseif s_fp >=u 2 then
                    addr.near @a0, s_union_a16
                    invoke sys.out_cstr
                    if s_cur >u 2 then
                        addr.near @a0, s_union_r_pfx
                        invoke sys.out_cstr
                        a0 := s_cur
                        a0 -= 2
                        invoke sys.out_u64
                        addr.near @a0, s_rbrack_nl0
                        invoke sys.out_cstr
                    end
                else
                    if s_cur ~= 0 then
                        addr.near @a0, s_union_r_pfx
                        invoke sys.out_cstr
                        a0 := s_cur
                        invoke sys.out_u64
                        addr.near @a0, s_rbrack_nl0
                        invoke sys.out_cstr
                    end
                end
                addr.near @a0, s_end_top
                invoke sys.out_cstr
                addr.near @a0, s_assert_pfx
                invoke sys.out_cstr
                a0 = mem32[s_np + defs.AstNode.d]
                invoke sym_name
                addr.near @a0, s_dot_size_eq
                invoke sys.out_cstr
                a0 = mem32[s_td + defs.TypeDesc.size]
                invoke sys.out_u64
                invoke sys.out_nl
                invoke sys.out_nl
                goto .struct_done
            end

            // struct <Name>[, layout=c]
            addr.near @a0, s_struct_pfx
            invoke sys.out_cstr
            a0 = mem32[s_np + defs.AstNode.d]
            invoke sym_name
            a0 = mem32[s_np + defs.AstNode.flags]
            a0 &= defs.NFLG_PACKED
            if a0 ~= 0 then
                invoke sys.out_nl
            else
                addr.near @a0, s_layout_c
                invoke sys.out_cstr
            end

            // Fields (with lossless trailing `// hydro: <HydroType>` whenever Hydro type differs from Sapphire storage primitive)
            s_cur = mem32[s_np + defs.AstNode.a]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_fp := r0
                addr.near @a0, s_c_ind4
                invoke sys.out_cstr
                a0 = mem64[s_fp + defs.AstNode.ptr]
                a1 = mem64[s_fp + defs.AstNode.len]
                invoke sys.out_bytes
                addr.near @a0, s_colon_sp
                invoke sys.out_cstr
                a0 = mem32[s_fp + defs.AstNode.type_id]
                if a0 == 0 then
                    a0 = mem32[s_fp + defs.AstNode.a]
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                end
                mem64[stack + frame.ftid] = a0
                invoke sapphire_type
                a0 = mem64[stack + frame.ftid]
                invoke sema.type_ptr
                a1 = mem32[r0 + defs.TypeDesc.kind]
                a0 = mem64[stack + frame.ftid]
                if a1 == defs.TY_UINT then
                    if a0 == defs.TY_ID_USIZE then
                        addr.near @a0, s_hydro_cmt
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.ftid]
                        invoke hydro_type
                    end
                elseif a1 ~= defs.TY_STRUCT then
                    addr.near @a0, s_hydro_cmt
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.ftid]
                    invoke hydro_type
                end
                invoke sys.out_nl
                s_cur = mem32[s_fp + defs.AstNode.next]
            end

            addr.near @a0, s_end_top
            invoke sys.out_cstr

            // assert <Name>.SIZE == <size>
            addr.near @a0, s_assert_pfx
            invoke sys.out_cstr
            a0 = mem32[s_np + defs.AstNode.d]
            invoke sym_name
            addr.near @a0, s_dot_size_eq
            invoke sys.out_cstr
            a0 = mem32[s_td + defs.TypeDesc.size]
            invoke sys.out_u64
            invoke sys.out_nl

            // assert <Name>.<field> == <offset>
            s_cur = mem32[s_np + defs.AstNode.a]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_fp := r0
                addr.near @a0, s_assert_pfx
                invoke sys.out_cstr
                a0 = mem32[s_np + defs.AstNode.d]
                invoke sym_name
                a0 = 46 // '.'
                invoke sys.out_ch
                a0 = mem64[s_fp + defs.AstNode.ptr]
                a1 = mem64[s_fp + defs.AstNode.len]
                invoke sys.out_bytes
                addr.near @a0, s_sp_eqeq_sp
                invoke sys.out_cstr
                a0 = mem64[s_fp + defs.AstNode.val]
                invoke sys.out_u64
                invoke sys.out_nl
                s_cur = mem32[s_fp + defs.AstNode.next]
            end
            invoke sys.out_nl
        .struct_done:
        end
        ret
    end

contract func_contract
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
func_contract:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, tmp @ abi.t0
        let s_sym @ abi.s0, s_i @ abi.s1, s_n @ abi.s2, s_np @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            invoke parser.node_ptr
            s_np := r0
            s_i = mem32[s_np + defs.AstNode.d]
            a0 := s_i
            invoke sema.sym_ptr
            s_sym := r0

            // Auto-emit `// hydro: function <name_or_Type.method>(...)[: ret]` for exported functions
            a0 = mem32[s_np + defs.AstNode.flags]
            a0 &= defs.NFLG_EXPORT
            if a0 ~= 0 then
                addr.near @a0, s_hydro_fn_pfx
                invoke sys.out_cstr
                a0 = mem32[s_sym + defs.Sym.kind]
                if a0 == defs.SYMK_METHOD then
                    a0 = mem32[s_sym + defs.Sym.slot]
                    invoke sema.sym_ptr
                    a1 = mem64[r0 + defs.Sym.name_len]
                    a0 = mem64[r0 + defs.Sym.name_ptr]
                    invoke sys.out_bytes
                    a0 = 46 // '.'
                    invoke sys.out_ch
                    a1 = mem64[s_sym + defs.Sym.name_len]
                    a0 = mem64[s_sym + defs.Sym.name_ptr]
                    invoke sys.out_bytes
                else
                    a0 := s_i
                    invoke sym_name
                end
                a0 = 40 // '('
                invoke sys.out_ch

                // Params
                s_n = mem32[s_np + defs.AstNode.a]
                s_i = 0
                while s_n ~= 0 do
                    if s_i ~= 0 then
                        addr.near @a0, s_comma_sp
                        invoke sys.out_cstr
                    end
                    a0 := s_n
                    invoke parser.node_ptr
                    s_n := r0
                    a1 = mem64[s_n + defs.AstNode.len]
                    a0 = mem64[s_n + defs.AstNode.ptr]
                    invoke sys.out_bytes
                    addr.near @a0, s_colon_sp
                    invoke sys.out_cstr
                    a0 = mem32[s_n + defs.AstNode.type_id]
                    invoke hydro_type
                    s_n = mem32[s_n + defs.AstNode.next]
                    s_i = 1
                end
                a0 = 41 // ')'
                invoke sys.out_ch

                // Return type(s)
                a0 = mem32[s_sym + defs.Sym.type_id]
                s_n = mem32[s_sym + defs.Sym.ret2_type_id]
                if a0 ~= defs.TY_ID_VOID then
                    addr.near @a0, s_colon_sp
                    invoke sys.out_cstr
                    if s_n ~= 0 then
                        a0 = 40 // '('
                        invoke sys.out_ch
                        a0 = mem32[s_sym + defs.Sym.type_id]
                        invoke hydro_type
                        addr.near @a0, s_comma_sp
                        invoke sys.out_cstr
                        a0 := s_n
                        invoke hydro_type
                        a0 = 41 // ')'
                        invoke sys.out_ch
                    else
                        a0 = mem32[s_sym + defs.Sym.type_id]
                        invoke hydro_type
                    end
                end
                invoke sys.out_nl
                s_i = mem32[s_np + defs.AstNode.d]
            end

            // Determine clobber kind: 0 = tight GP, 1 = wide GP (abi.volatile_gp), 2 = FP (abi.volatile)
            // (Per-function SFLG_FP_CLOBBERS is transitive and set by sema/interop; never module-wide.)
            s_n = mem32[s_sym + defs.Sym.flags]
            s_n &= defs.SFLG_FP_CLOBBERS
            if s_n ~= 0 then
                s_n = 2
            else
                s_n = mem32[s_sym + defs.Sym.flags]
                s_n &= defs.SFLG_WIDE_CLOBBERS
                if s_n ~= 0 then
                    s_n = 1
                else
                    s_n = 0
                end
            end

            tmp = mem64[state + defs.State.target_abi]
            if tmp == defs.ABI_WIN64_X64 then
                // Concrete win64_x64 target: tight GP equals abi.volatile_gp on x86-64
                if s_n == 0 then
                    s_n = 3
                end
                a0 := s_i
                a1 := s_n
                a2 = 1
                invoke emit_contract_blk
                goto .fc_done
            elseif tmp == defs.ABI_PORTABLE then
                if s_n == 0 then
                    // Portable tight GP: abi.volatile_gp on x86-64 (identical set),
                    // explicit physical x0..x5,x9,x10 on AArch64 (keeps tightness while lint-clean).
                    addr.near @a0, s_if_arch_x86
                    invoke sys.out_cstr
                    tmp = mem64[s_sym + defs.Sym.val]
                    if tmp >=u 5 then
                        addr.near @a0, s_if_abi_win64
                        invoke sys.out_cstr
                        a0 := s_i
                        a1 = 3
                        a2 = 3
                        invoke emit_contract_blk
                        addr.near @a0, s_else_nl_col0
                        invoke sys.out_cstr
                        a0 := s_i
                        a1 = 3
                        a2 = 0
                        invoke emit_contract_blk
                        addr.near @a0, s_end_nl_col0
                        invoke sys.out_cstr
                    else
                        a0 := s_i
                        a1 = 3
                        a2 = 2
                        invoke emit_contract_blk
                    end
                    addr.near @a0, s_else_nl_col0
                    invoke sys.out_cstr
                    a0 := s_i
                    a1 = 4
                    a2 = 0
                    invoke emit_contract_blk
                    addr.near @a0, s_end_nl_col0
                    invoke sys.out_cstr
                    goto .fc_done
                end
                tmp = mem64[s_sym + defs.Sym.val]
                if tmp >=u 5 then
                    // Portable wide/FP with >=5 args: win64_x64 has only 4 GP arg regs
                    addr.near @a0, s_if_abi_win64
                    invoke sys.out_cstr
                    a0 := s_i
                    a1 := s_n
                    a2 = 3
                    invoke emit_contract_blk
                    addr.near @a0, s_else_nl_col0
                    invoke sys.out_cstr
                    a0 := s_i
                    a1 := s_n
                    a2 = 0
                    invoke emit_contract_blk
                    addr.near @a0, s_end_nl_col0
                    invoke sys.out_cstr
                    goto .fc_done
                end
            else
                // Concrete target: resolve tight GP spelling for its architecture
                if s_n == 0 then
                    if tmp == defs.ABI_SYSV_X64 then
                        s_n = 3
                    elseif tmp == defs.ABI_DARWIN_X64 then
                        s_n = 3
                    else
                        s_n = 4
                    end
                end
            end
            a0 := s_i
            a1 := s_n
            a2 = 0
            invoke emit_contract_blk
        .fc_done:
        end
        ret
    end

// emit_contract_blk(sym_id: arg0, clob_kind: arg1, mode: arg2)
// mode bit0 = win64_x64 (cap inputs<=4), bit1 = indent contract block by one level
contract emit_contract_blk
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_contract_blk:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_sid @ abi.s0, s_sym @ abi.s1, s_clob @ abi.s2, s_mode @ abi.s3, s_i @ abi.s4
        let tmp @ abi.t0, tmp2 @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_sid := a0
            s_clob := a1
            s_mode := a2
            invoke sema.sym_ptr
            s_sym := r0

            tmp := s_mode
            tmp &= 2
            if tmp ~= 0 then
                addr.near @a0, s_c_ind4
                invoke sys.out_cstr
            end
            addr.near @a0, s_contract_pfx
            invoke sys.out_cstr
            a0 := s_sid
            invoke sym_name
            invoke sys.out_nl

            // inputs
            tmp := s_mode
            tmp &= 2
            if tmp ~= 0 then
                addr.near @a0, s_c_ind4
                invoke sys.out_cstr
            end
            addr.near @a0, s_inputs_pfx
            invoke sys.out_cstr
            tmp = mem64[s_sym + defs.Sym.val]
            tmp2 := s_mode
            tmp2 &= 1
            if tmp2 ~= 0 then
                if tmp >u 4 then
                    tmp = 4
                end
            end
            if tmp == 0 then
                tmp2 = mem32[s_sym + defs.Sym.flags]
                tmp2 &= defs.SFLG_PIN_READ
                if tmp2 == 0 then
                    addr.near @a0, s_none_nl
                    invoke sys.out_cstr
                else
                    s_i = mem64[state + defs.State.pin_head]
                    if s_i == 0 then
                        addr.near @a0, s_none_nl
                        invoke sys.out_cstr
                    else
                        tmp = 0
                        while s_i ~= 0 do
                            if tmp ~= 0 then
                                addr.near @a0, s_comma_sp
                                invoke sys.out_cstr
                            end
                            a0 := s_i
                            invoke sema.sym_ptr
                            a1 = mem64[r0 + defs.Sym.name_len]
                            a0 = mem64[r0 + defs.Sym.name_ptr]
                            invoke sys.out_bytes
                            a0 := s_i
                            invoke sema.sym_ptr
                            s_i = mem64[r0 + defs.Sym.aux]
                            tmp = 1
                        end
                        invoke sys.out_nl
                    end
                end
            else
                s_i = 0
                while s_i <u tmp do
                    if s_i ~= 0 then
                        addr.near @a0, s_comma_sp
                        invoke sys.out_cstr
                    end
                    addr.near @a0, s_abi_arg
                    invoke sys.out_cstr
                    a0 := s_i
                    invoke sys.out_u64
                    s_i += 1
                    tmp = mem64[s_sym + defs.Sym.val]
                    tmp2 := s_mode
                    tmp2 &= 1
                    if tmp2 ~= 0 then
                        if tmp >u 4 then
                            tmp = 4
                        end
                    end
                end
                tmp2 = mem32[s_sym + defs.Sym.flags]
                tmp2 &= defs.SFLG_PIN_READ
                if tmp2 ~= 0 then
                    s_i = mem64[state + defs.State.pin_head]
                    while s_i ~= 0 do
                        addr.near @a0, s_comma_sp
                        invoke sys.out_cstr
                        a0 := s_i
                        invoke sema.sym_ptr
                        a1 = mem64[r0 + defs.Sym.name_len]
                        a0 = mem64[r0 + defs.Sym.name_ptr]
                        invoke sys.out_bytes
                        a0 := s_i
                        invoke sema.sym_ptr
                        s_i = mem64[r0 + defs.Sym.aux]
                    end
                end
                invoke sys.out_nl
            end

            // outputs
            tmp := s_mode
            tmp &= 2
            if tmp ~= 0 then
                addr.near @a0, s_c_ind4
                invoke sys.out_cstr
            end
            addr.near @a0, s_outputs_pfx
            invoke sys.out_cstr
            tmp = mem32[s_sym + defs.Sym.type_id]
            tmp2 = mem32[s_sym + defs.Sym.ret2_type_id]
            s_i = 0 // 1 if we emitted a return reg
            if tmp == defs.TY_ID_VOID then
                s_i = 0
            elseif tmp2 ~= 0 then
                addr.near @a0, s_ret01_pfx
                invoke sys.out_cstr
                s_i = 1
            else
                a0 := tmp
                invoke sema.type_ptr
                tmp = mem32[r0 + defs.TypeDesc.kind]
                tmp2 = mem32[r0 + defs.TypeDesc.size]
                if tmp == defs.TY_VEC then
                    if tmp2 >u 8 then
                        addr.near @a0, s_ret01_pfx
                    else
                        addr.near @a0, s_ret0_pfx
                    end
                else
                    addr.near @a0, s_ret0_pfx
                end
                invoke sys.out_cstr
                s_i = 1
            end
            tmp2 = mem32[s_sym + defs.Sym.flags]
            tmp2 &= defs.SFLG_PIN_WRITE
            if tmp2 ~= 0 then
                tmp = mem64[state + defs.State.pin_head]
                if tmp ~= 0 then
                    if s_i ~= 0 then
                        addr.near @a0, s_comma_sp
                        invoke sys.out_cstr
                    end
                    s_i = mem64[state + defs.State.pin_head]
                    tmp = 0
                    while s_i ~= 0 do
                        if tmp ~= 0 then
                            addr.near @a0, s_comma_sp
                            invoke sys.out_cstr
                        end
                        a0 := s_i
                        invoke sema.sym_ptr
                        a1 = mem64[r0 + defs.Sym.name_len]
                        a0 = mem64[r0 + defs.Sym.name_ptr]
                        invoke sys.out_bytes
                        a0 := s_i
                        invoke sema.sym_ptr
                        s_i = mem64[r0 + defs.Sym.aux]
                        tmp = 1
                    end
                    s_i = 1
                end
            end
            if s_i == 0 then
                addr.near @a0, s_none_nl
                invoke sys.out_cstr
            else
                invoke sys.out_nl
            end

            // clobbers + stack_net 0 + end
            tmp := s_mode
            tmp &= 2
            if tmp ~= 0 then
                addr.near @a0, s_c_ind4
                invoke sys.out_cstr
            end
            if s_clob == 2 then
                addr.near @a0, s_clobbers_fp_pfx
            elseif s_clob == 4 then
                addr.near @a0, s_clobbers_a64_pfx
            else
                addr.near @a0, s_clobbers_wide_pfx
            end
            invoke sys.out_cstr
            tmp2 = mem32[s_sym + defs.Sym.flags]
            tmp2 &= defs.SFLG_PIN_WRITE
            if tmp2 ~= 0 then
                s_i = mem64[state + defs.State.pin_head]
                while s_i ~= 0 do
                    addr.near @a0, s_comma_sp
                    invoke sys.out_cstr
                    a0 := s_i
                    invoke sema.sym_ptr
                    a1 = mem64[r0 + defs.Sym.name_len]
                    a0 = mem64[r0 + defs.Sym.name_ptr]
                    invoke sys.out_bytes
                    a0 := s_i
                    invoke sema.sym_ptr
                    s_i = mem64[r0 + defs.Sym.aux]
                end
            end
            invoke sys.out_nl

            tmp := s_mode
            tmp &= 2
            if tmp ~= 0 then
                addr.near @a0, s_c_ind4
                invoke sys.out_cstr
            end
            addr.near @a0, s_stack_net_0
            invoke sys.out_cstr

            tmp := s_mode
            tmp &= 2
            if tmp ~= 0 then
                addr.near @a0, s_c_ind4
                invoke sys.out_cstr
            end
            addr.near @a0, s_end_nl_col0
            invoke sys.out_cstr
        end
        ret
    end

// calc_max_for_depth(nid: arg0, state) -> max nested NK_FOR_RANGE depth: ret0
contract calc_max_for_depth
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
calc_max_for_depth:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let s_np @ abi.s0, s_cur @ abi.s1, s_max @ abi.s2, kind @ abi.t0
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            if a0 == 0 then
                r0 = 0
                goto .done
            end
            invoke parser.node_ptr
            s_np := r0
            kind = mem32[s_np + defs.AstNode.kind]
            s_max = 0
            if kind == defs.NK_BLOCK then
                s_cur = mem32[s_np + defs.AstNode.a]
                while s_cur ~= 0 do
                    a0 := s_cur
                    invoke calc_max_for_depth
                    if r0 >u s_max then
                        s_max := r0
                    end
                    a0 := s_cur
                    invoke parser.node_ptr
                    s_cur = mem32[r0 + defs.AstNode.next]
                end
            elseif kind == defs.NK_FOR_RANGE then
                a0 = mem32[s_np + defs.AstNode.c]
                invoke calc_max_for_depth
                s_max := r0
                s_max += 1
            elseif kind == defs.NK_WHILE then
                a0 = mem32[s_np + defs.AstNode.b]
                invoke calc_max_for_depth
                s_max := r0
            elseif kind == defs.NK_IF then
                a0 = mem32[s_np + defs.AstNode.b]
                invoke calc_max_for_depth
                s_max := r0
                a0 = mem32[s_np + defs.AstNode.c]
                invoke calc_max_for_depth
                if r0 >u s_max then
                    s_max := r0
                end
            elseif kind == defs.NK_MATCH then
                s_cur = mem32[s_np + defs.AstNode.b]
                while s_cur ~= 0 do
                    a0 := s_cur
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.b]
                    invoke calc_max_for_depth
                    if r0 >u s_max then
                        s_max := r0
                    end
                    a0 := s_cur
                    invoke parser.node_ptr
                    s_cur = mem32[r0 + defs.AstNode.next]
                end
                a0 = mem32[s_np + defs.AstNode.c]
                invoke calc_max_for_depth
                if r0 >u s_max then
                    s_max := r0
                end
            elseif kind == defs.NK_CONST_IF then
                kind = mem64[s_np + defs.AstNode.val]
                if kind == 1 then
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke calc_max_for_depth
                    s_max := r0
                elseif kind == 2 then
                    a0 = mem32[s_np + defs.AstNode.c]
                    invoke calc_max_for_depth
                    s_max := r0
                end
            elseif kind == defs.NK_CONST_FOR then
                s_cur = mem32[s_np + defs.AstNode.d]
                while s_cur ~= 0 do
                    a0 := s_cur
                    invoke calc_max_for_depth
                    if r0 >u s_max then
                        s_max := r0
                    end
                    a0 := s_cur
                    invoke parser.node_ptr
                    s_cur = mem32[r0 + defs.AstNode.next]
                end
            end
            r0 := s_max
        .done:
        end
        ret
    end

// compute_pin_s_mask(state) -> 5-bit mask of abi.s0..abi.s4 claimed by declared pins
contract compute_pin_s_mask
    inputs    state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
compute_pin_s_mask:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_cur @ abi.s0, s_mask @ abi.s1, s_ptr @ abi.s2, s_len @ abi.s3, s_i @ abi.s4
        let c0 @ abi.t0, c1 @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_mask = 0
            s_cur = mem64[state + defs.State.pin_head]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke sema.sym_ptr
                s_cur = mem64[r0 + defs.Sym.aux]
                a0 = mem32[r0 + defs.Sym.node_id]
                if a0 == 0 then
                    continue
                end
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.b]
                if a0 == 0 then
                    continue
                end
                invoke parser.node_ptr
                s_ptr = mem64[r0 + defs.AstNode.ptr]
                s_len = mem64[r0 + defs.AstNode.len]
                s_i = 0
                while s_i <u s_len do
                    c0 = mem8[s_ptr + s_i]
                    if c0 == 58 then // ':'
                        s_i += 1
                        while s_i <u s_len do
                            c0 = mem8[s_ptr + s_i]
                            if c0 == 32 then
                                s_i += 1
                            elseif c0 == 9 then
                                s_i += 1
                            else
                                break
                            end
                        end
                        // Recognize abi.s0..abi.s4
                        a0 := s_i
                        a0 += 6
                        if a0 <=u s_len then
                            a2 := s_ptr
                            a2 += s_i
                            c0 = mem8[a2]
                            if c0 == 97 then // 'a'
                                c1 = mem8[a2 + 1]
                                if c1 == 98 then // 'b'
                                    a1 = mem8[a2 + 2]
                                    if a1 == 105 then // 'i'
                                        c0 = mem8[a2 + 3]
                                        if c0 == 46 then // '.'
                                            c1 = mem8[a2 + 4]
                                            if c1 == 115 then // 's'
                                                a1 = mem8[a2 + 5]
                                                if a1 == 48 then // '0'
                                                    s_mask |= 1
                                                elseif a1 == 49 then // '1'
                                                    s_mask |= 2
                                                elseif a1 == 50 then // '2'
                                                    s_mask |= 4
                                                elseif a1 == 51 then // '3'
                                                    s_mask |= 8
                                                elseif a1 == 52 then // '4'
                                                    s_mask |= 16
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        a0 := s_i
                        a0 += 3
                        if a0 <=u s_len then
                            a2 := s_ptr
                            a2 += s_i
                            c0 = mem8[a2]
                            c1 = mem8[a2 + 1]
                            a1 = mem8[a2 + 2]
                            // x19..x23 -> abi.s0..s4
                            if c0 == 120 then // 'x'
                                if c1 == 49 then // '1'
                                    if a1 == 57 then // '9' -> x19
                                        s_mask |= 1
                                    end
                                elseif c1 == 50 then // '2'
                                    if a1 == 48 then // x20
                                        s_mask |= 2
                                    elseif a1 == 49 then // x21
                                        s_mask |= 4
                                    elseif a1 == 50 then // x22
                                        s_mask |= 8
                                    elseif a1 == 51 then // x23
                                        s_mask |= 16
                                    end
                                end
                            elseif c0 == 114 then // 'r'
                                if c1 == 49 then // '1'
                                    if a1 == 50 then // r12 (sysv/darwin abi.s2, win64 abi.s4)
                                        s_mask |= 4
                                        s_mask |= 16
                                    elseif a1 == 51 then // r13 (sysv/darwin abi.s3)
                                        s_mask |= 8
                                    elseif a1 == 52 then // r14 (sysv/darwin abi.s4)
                                        s_mask |= 16
                                    end
                                elseif c1 == 98 then // 'b'
                                    if a1 == 120 then // rbx (x64 abi.s0)
                                        s_mask |= 1
                                    elseif a1 == 112 then // rbp (x64 abi.s1)
                                        s_mask |= 2
                                    end
                                elseif c1 == 100 then // 'd'
                                    if a1 == 105 then // rdi (win64_x64 abi.s2)
                                        s_mask |= 4
                                    end
                                elseif c1 == 115 then // 's'
                                    if a1 == 105 then // rsi (win64_x64 abi.s3)
                                        s_mask |= 8
                                    end
                                end
                            end
                        end
                    end
                    s_i += 1
                end
            end
            r0 := s_mask
        end
        ret
    end

// ---- Opt 5: Basic-Block Store-Reload Forwarding + Unread frame.e<N> Store Deletion ----

// match_frame_store(ptr: arg0, len: arg1) -> ret0 = 0 (no) | ((src_reg << 2) | kind), ret1 = N
// kind: 1=frame.l, 2=frame.e; src_reg: 0=t0, 1=a0, 2=a1, 3=a2, 4=a3, 5=r0, 6=r1
contract match_frame_store
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
align 4
match_frame_store:
	do
		let p @ abi.arg0, n @ abi.arg1, i @ abi.arg2, acc @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		if n <u 28 then
			goto .no
		end
		addr.near @acc, s_peep_pfx
		i = 0
		while i <u 20 do
			t0 = mem8[p + i]
			t1 = mem8[acc + i]
			if t0 ~= t1 then
				goto .no
			end
			i += 1
		end
		t0 = mem8[p + 20]
		if t0 == 108 then // 'l'
			t1 = 1
		elseif t0 == 101 then // 'e'
			t1 = 2
		else
			goto .no
		end
		i = 21
		acc = 0
		while i <u n do
			t0 = mem8[p + i]
			if t0 <u 48 then
				break
			end
			if t0 >u 57 then
				break
			end
			t0 -= 48
			acc <<= 1
			t0 += acc
			acc <<= 2
			acc += t0
			i += 1
		end
		if i == 21 then
			goto .no
		end
		t0 := n
		t0 -= i
		if t0 ~= 6 then
			goto .no
		end
		p += i
		t0 = mem8[p]
		if t0 ~= 93 then // ']'
			goto .no
		end
		t0 = mem8[p + 1]
		if t0 ~= 32 then // ' '
			goto .no
		end
		t0 = mem8[p + 2]
		if t0 ~= 61 then // '='
			goto .no
		end
		t0 = mem8[p + 3]
		if t0 ~= 32 then // ' '
			goto .no
		end
		t0 = mem8[p + 4]
		i = mem8[p + 5]
		if t0 == 116 then // 't'
			if i ~= 48 then // '0'
				goto .no
			end
			r0 = 0
		elseif t0 == 97 then // 'a'
			if i <u 48 then
				goto .no
			end
			if i >u 51 then
				goto .no
			end
			r0 := i
			r0 -= 47
		elseif t0 == 114 then // 'r'
			if i == 48 then // '0'
				r0 = 5
			elseif i == 49 then // '1'
				r0 = 6
			else
				goto .no
			end
		else
			goto .no
		end
		r0 <<= 2
		r0 |= t1
		r1 := acc
		ret
	.no:
		r0 = 0
		r1 = 0
		ret
	end

// match_frame_load(ptr: arg0, len: arg1) -> ret0 = 0 (no) | 1 (frame.l) | 2 (frame.e), ret1 = N
// Matches `<dst> = mem64[stack + frame.<l|e><N>]` where <dst> in {t0, t1, r0, r1, a0, a1, a2, a3}
contract match_frame_load
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
align 4
match_frame_load:
	do
		let p @ abi.arg0, n @ abi.arg1, i @ abi.arg2, acc @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		if n <u 28 then
			goto .no
		end
		t0 = mem8[p]
		t1 = mem8[p + 1]
		if t0 == 116 then // 't'
			if t1 ~= 48 then
				if t1 ~= 49 then
					goto .no
				end
			end
		elseif t0 == 114 then // 'r'
			if t1 ~= 48 then
				if t1 ~= 49 then
					goto .no
				end
			end
		elseif t0 == 97 then // 'a'
			if t1 <u 48 then
				goto .no
			end
			if t1 >u 51 then
				goto .no
			end
		else
			goto .no
		end
		t0 = mem8[p + 2]
		if t0 ~= 32 then // ' '
			goto .no
		end
		t0 = mem8[p + 3]
		if t0 ~= 61 then // '='
			goto .no
		end
		t0 = mem8[p + 4]
		if t0 ~= 32 then // ' '
			goto .no
		end
		p += 5
		n -= 5
		addr.near @acc, s_peep_pfx
		i = 0
		while i <u 20 do
			t0 = mem8[p + i]
			t1 = mem8[acc + i]
			if t0 ~= t1 then
				goto .no
			end
			i += 1
		end
		t0 = mem8[p + 20]
		if t0 == 108 then // 'l'
			t1 = 1
		elseif t0 == 101 then // 'e'
			t1 = 2
		else
			goto .no
		end
		i = 21
		acc = 0
		while i <u n do
			t0 = mem8[p + i]
			if t0 <u 48 then
				break
			end
			if t0 >u 57 then
				break
			end
			t0 -= 48
			acc <<= 1
			t0 += acc
			acc <<= 2
			acc += t0
			i += 1
		end
		if i == 21 then
			goto .no
		end
		t0 := n
		t0 -= i
		if t0 ~= 1 then
			goto .no
		end
		t0 = mem8[p + i]
		if t0 ~= 93 then // ']'
			goto .no
		end
		r0 := t1
		r1 := acc
		ret
	.no:
		r0 = 0
		r1 = 0
		ret
	end

// cstr_match(p: arg0, avail: arg1, cstr: arg2, exact: arg3) -> ret0 = 1 if bytes match
contract cstr_match
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
cstr_match:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		t0 = 0
		t1 = mem8[a2]
		while t1 ~= 0 do
			t0 += 1
			t1 = mem8[a2 + t0]
		end
		if a3 ~= 0 then
			if t0 ~= a1 then
				r0 = 0
				ret
			end
		else
			if t0 >u a1 then
				r0 = 0
				ret
			end
		end
		while t0 >u 0 do
			t1 = mem8[a0]
			a3 = mem8[a2]
			if t1 ~= a3 then
				r0 = 0
				ret
			end
			a0 += 1
			a2 += 1
			t0 -= 1
		end
		r0 = 1
		ret
	end

// match_dedup_line(p: arg0, n: arg1) -> ret0: 0=other, 1=qualifying t0:32 predecessor, 2=self `t0:32 := t0:32`
contract match_dedup_line
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
match_dedup_line:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let s_p @ abi.s0, s_n @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_p := a0
			s_n := a1
			a0 := s_p
			a1 := s_n
			addr.near @a2, s_dedup_self
			a3 = 1
			invoke cstr_match
			if r0 ~= 0 then
				r0 = 2
				goto .done
			end
			a0 := s_p
			a1 := s_n
			addr.near @a2, s_dedup_zext8
			a3 = 1
			invoke cstr_match
			if r0 ~= 0 then
				r0 = 1
				goto .done
			end
			a0 := s_p
			a1 := s_n
			addr.near @a2, s_dedup_zext16
			a3 = 1
			invoke cstr_match
			if r0 ~= 0 then
				r0 = 1
				goto .done
			end
			if s_n >=u 13 then
				a0 := s_n
				a0 -= 1
				a1 := s_p
				a1 += a0
				t0 = mem8[a1]
				if t0 ~= 93 then // ']'
					goto .no
				end
				a0 := s_p
				a1 := s_n
				addr.near @a2, s_dedup_mem8
				a3 = 0
				invoke cstr_match
				if r0 ~= 0 then
					r0 = 1
					goto .done
				end
				a0 := s_p
				a1 := s_n
				addr.near @a2, s_dedup_mem16
				a3 = 0
				invoke cstr_match
				if r0 ~= 0 then
					r0 = 1
					goto .done
				end
				a0 := s_p
				a1 := s_n
				addr.near @a2, s_dedup_mem32
				a3 = 0
				invoke cstr_match
				if r0 ~= 0 then
					r0 = 1
					goto .done
				end
			end
		.no:
			r0 = 0
		.done:
		end
		ret
	end

// peephole_fn_body(body_start: arg0, state)
// Pass 1: In-place basic-block store-reload forwarding for frame.e<N>/frame.l<N>
// Pass 2: Global unread frame.e<N> store deletion (N < 64)
// Pass 3: Conservative local dedup of redundant `t0:32 := t0:32`
contract peephole_fn_body
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
peephole_fn_body:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1
		let s_buf @ abi.s0, s_end @ abi.s1, s_rp @ abi.s2, s_wp @ abi.s3, s_ls @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(body_start: u64, ts: u64, te: u64, last_kind: u64, last_num: u64, last_was_load: u64, last_src_reg: u64, read_e_mask: u64, prev32: u64), align 16
			s_buf = mem64[state + defs.State.out_buf]
			s_end = mem64[state + defs.State.out_len]
			if a0 >=u s_end then
				goto .done
			end
			mem64[stack + frame.body_start] = a0

			// ---- Pass 1: Basic-Block Store-Reload Forwarding ----
			s_rp := a0
			s_wp := a0
			t0 = 0
			mem64[stack + frame.last_kind] = t0
			mem64[stack + frame.last_num] = t0
			mem64[stack + frame.last_was_load] = t0
			mem64[stack + frame.last_src_reg] = t0
			while s_rp <u s_end do
				s_ls := s_rp
				while s_rp <u s_end do
					t0 = mem8[s_buf + s_rp]
					s_rp += 1
					if t0 == 10 then
						break
					end
				end

				// Trim leading spaces/tabs -> ts
				a0 := s_ls
				while a0 <u s_rp do
					t0 = mem8[s_buf + a0]
					if t0 == 32 then
						a0 += 1
					elseif t0 == 9 then
						a0 += 1
					else
						break
					end
				end
				mem64[stack + frame.ts] = a0

				// Trim trailing whitespace -> te
				a1 := s_rp
				while a1 >u a0 do
					t1 := a1
					t1 -= 1
					t0 = mem8[s_buf + t1]
					if t0 == 10 then
						a1 := t1
					elseif t0 == 13 then
						a1 := t1
					elseif t0 == 32 then
						a1 := t1
					elseif t0 == 9 then
						a1 := t1
					else
						break
					end
				end
				mem64[stack + frame.te] = a1

				// Blank line: copy verbatim, preserve last_*
				if a0 == a1 then
					goto .p1_copy
				end

				// Comment line (`// ...`): copy verbatim, preserve last_*
				a1 -= a0 // trimmed length
				if a1 >=u 2 then
					t1 := s_buf
					t1 += a0
					t0 = mem8[t1]
					if t0 == 47 then
						t0 = mem8[t1 + 1]
						if t0 == 47 then
							goto .p1_copy
						end
					end
				end

				// Check exact store: mem64[stack + frame.<l|e><N>] = <t0|a0..a3|r0|r1>
				a0 += s_buf
				invoke match_frame_store
				if r0 ~= 0 then
					a3 := r0
					a3 >>= 2
					r0 &= 3
					t0 = mem64[stack + frame.last_kind]
					if t0 == r0 then
						t1 = mem64[stack + frame.last_num]
						if t1 == r1 then
							t0 = mem64[stack + frame.last_was_load]
							if t0 == 1 then
								t1 = mem64[stack + frame.last_src_reg]
								if t1 == a3 then
									// Redundant self-store immediately after load -> DELETE line
									continue
								end
							end
						end
					end
					mem64[stack + frame.last_kind] = r0
					mem64[stack + frame.last_num] = r1
					mem64[stack + frame.last_src_reg] = a3
					t0 = 0
					mem64[stack + frame.last_was_load] = t0
					goto .p1_copy
				end

				// Check exact load: <dst> = mem64[stack + frame.<l|e><N>]
				a0 = mem64[stack + frame.ts]
				a1 = mem64[stack + frame.te]
				a1 -= a0
				a0 += s_buf
				invoke match_frame_load
				if r0 ~= 0 then
					t0 = mem64[stack + frame.last_kind]
					if t0 == r0 then
						t1 = mem64[stack + frame.last_num]
						if t1 == r1 then
							// Forwarding hit! Decode <dst> into dst_reg (0=t0, 1..4=a0..a3, 5=r0, 6=r1, 7=t1)
							a3 = mem64[stack + frame.ts]
							a3 += s_buf
							t0 = mem8[a3]
							t1 = mem8[a3 + 1]
							if t0 == 116 then // 't'
								if t1 == 48 then
									a3 = 0
								else
									a3 = 7
								end
							elseif t0 == 97 then // 'a'
								a3 := t1
								a3 -= 47
							else // 'r'
								a3 := t1
								a3 -= 43
							end
							t0 = mem64[stack + frame.last_src_reg]
							if a3 == t0 then
								// <dst> already holds frame.<X> -> DELETE line
								continue
							end
							// 6-ABI alias safety: only rewrite when src is t0 (0) OR dst is t0 (0) or t1 (7)
							if t0 ~= 0 then
								if a3 ~= 0 then
									if a3 ~= 7 then
										goto .p1_load_miss
									end
								end
							end
							// Rewrite to `<original_indent><dst> := <last_src_reg>\n` (keep last_* valid)
							a2 = mem64[stack + frame.ts]
							a3 := s_buf
							a3 += a2
							a0 = mem8[a3]
							a1 = mem8[a3 + 1]
							a3 := a0
							if s_wp == s_ls then
								s_wp := a2
							else
								a0 := s_ls
								while a0 <u a2 do
									t0 = mem8[s_buf + a0]
									mem8[s_buf + s_wp] = t0
									a0 += 1
									s_wp += 1
								end
							end
							t0 := s_buf
							t0 += s_wp
							mem8[t0] = a3
							mem8[t0 + 1] = a1
							t1 = 32 // ' '
							mem8[t0 + 2] = t1
							t1 = 58 // ':'
							mem8[t0 + 3] = t1
							t1 = 61 // '='
							mem8[t0 + 4] = t1
							t1 = 32 // ' '
							mem8[t0 + 5] = t1
							a2 = mem64[stack + frame.last_src_reg]
							match a2
							when 0 then
								t1 = 116 // 't'
								mem8[t0 + 6] = t1
								t1 = 48  // '0'
								mem8[t0 + 7] = t1
							when 1 then
								t1 = 97  // 'a'
								mem8[t0 + 6] = t1
								t1 = 48  // '0'
								mem8[t0 + 7] = t1
							when 2 then
								t1 = 97  // 'a'
								mem8[t0 + 6] = t1
								t1 = 49  // '1'
								mem8[t0 + 7] = t1
							when 3 then
								t1 = 97  // 'a'
								mem8[t0 + 6] = t1
								t1 = 50  // '2'
								mem8[t0 + 7] = t1
							when 4 then
								t1 = 97  // 'a'
								mem8[t0 + 6] = t1
								t1 = 51  // '3'
								mem8[t0 + 7] = t1
							when 5 then
								t1 = 114 // 'r'
								mem8[t0 + 6] = t1
								t1 = 48  // '0'
								mem8[t0 + 7] = t1
							else
								t1 = 114 // 'r'
								mem8[t0 + 6] = t1
								t1 = 49  // '1'
								mem8[t0 + 7] = t1
							end
							t1 = 10 // '\n'
							mem8[t0 + 8] = t1
							s_wp += 9
							continue
						end
					end
				.p1_load_miss:
					// Load miss (preserve r0/r1 across sysv_x64 and aapcs64!)
					a3 = mem64[stack + frame.ts]
					a3 += s_buf
					t0 = mem8[a3]
					t1 = mem8[a3 + 1]
					if t0 == 116 then
						if t1 == 48 then
							mem64[stack + frame.last_kind] = r0
							mem64[stack + frame.last_num] = r1
							t0 = 0
							mem64[stack + frame.last_src_reg] = t0
							t0 = 1
							mem64[stack + frame.last_was_load] = t0
							goto .p1_copy
						end
					end
					t0 = 0
					mem64[stack + frame.last_kind] = t0
					goto .p1_copy
				end

				// Any other line invalidates last_*
				t0 = 0
				mem64[stack + frame.last_kind] = t0

			.p1_copy:
				if s_wp == s_ls then
					s_wp := s_rp
				else
					a0 := s_ls
					while a0 <u s_rp do
						t0 = mem8[s_buf + a0]
						mem8[s_buf + s_wp] = t0
						a0 += 1
						s_wp += 1
					end
				end
			end
			mem64[state + defs.State.out_len] = s_wp
			s_end := s_wp

			// ---- Pass 2a: Build global read_e_mask over all non-store lines ----
			t0 = 0
			mem64[stack + frame.read_e_mask] = t0
			s_rp = mem64[stack + frame.body_start]
			while s_rp <u s_end do
				s_ls := s_rp
				while s_rp <u s_end do
					t0 = mem8[s_buf + s_rp]
					s_rp += 1
					if t0 == 10 then
						break
					end
				end
				a0 := s_ls
				while a0 <u s_rp do
					t0 = mem8[s_buf + a0]
					if t0 == 32 then
						a0 += 1
					elseif t0 == 9 then
						a0 += 1
					else
						break
					end
				end
				mem64[stack + frame.ts] = a0
				a1 := s_rp
				while a1 >u a0 do
					t1 := a1
					t1 -= 1
					t0 = mem8[s_buf + t1]
					if t0 == 10 then
						a1 := t1
					elseif t0 == 13 then
						a1 := t1
					elseif t0 == 32 then
						a1 := t1
					elseif t0 == 9 then
						a1 := t1
					else
						break
					end
				end
				mem64[stack + frame.te] = a1
				if a0 == a1 then
					continue
				end
				a1 -= a0
				if a1 >=u 2 then
					t1 := s_buf
					t1 += a0
					t0 = mem8[t1]
					if t0 == 47 then
						t0 = mem8[t1 + 1]
						if t0 == 47 then
							continue
						end
					end
				end
				// Skip exact `mem64[stack + frame.e<N>] = <reg>` stores
				a0 += s_buf
				invoke match_frame_store
				r0 &= 3
				if r0 == 2 then
					continue
				end
				// Scan line for every occurrence of `"frame.e"` + digits
				a0 = mem64[stack + frame.ts]
				a2 = mem64[stack + frame.te]
				while a0 <u a2 do
					t0 := a0
					t0 += 8
					if t0 >u a2 then
						break
					end
					t1 := s_buf
					t1 += a0
					t0 = mem8[t1]
					if t0 == 102 then // 'f'
						t0 = mem8[t1 + 1]
						if t0 == 114 then // 'r'
							t0 = mem8[t1 + 2]
							if t0 == 97 then // 'a'
								t0 = mem8[t1 + 3]
								if t0 == 109 then // 'm'
									t0 = mem8[t1 + 4]
									if t0 == 101 then // 'e'
										t0 = mem8[t1 + 5]
										if t0 == 46 then // '.'
											t0 = mem8[t1 + 6]
											if t0 == 101 then // 'e'
												t0 = mem8[t1 + 7]
												if t0 >=u 48 then
													if t0 <=u 57 then
														a0 += 7
														a1 = 0
														while a0 <u a2 do
															t0 = mem8[s_buf + a0]
															if t0 <u 48 then
																break
															end
															if t0 >u 57 then
																break
															end
															t0 -= 48
															a1 <<= 1
															t0 += a1
															a1 <<= 2
															a1 += t0
															a0 += 1
														end
														if a1 <u 64 then
															t0 = 1
															while a1 >u 0 do
																t0 <<= 1
																a1 -= 1
															end
															t1 = mem64[stack + frame.read_e_mask]
															t1 |= t0
															mem64[stack + frame.read_e_mask] = t1
														end
														continue
													end
												end
											end
										end
									end
								end
							end
						end
					end
					a0 += 1
				end
			end

			// ---- Pass 2b: Delete unread `mem64[stack + frame.e<N>] = t0` stores (N < 64) ----
			s_rp = mem64[stack + frame.body_start]
			s_wp := s_rp
			while s_rp <u s_end do
				s_ls := s_rp
				while s_rp <u s_end do
					t0 = mem8[s_buf + s_rp]
					s_rp += 1
					if t0 == 10 then
						break
					end
				end
				a0 := s_ls
				while a0 <u s_rp do
					t0 = mem8[s_buf + a0]
					if t0 == 32 then
						a0 += 1
					elseif t0 == 9 then
						a0 += 1
					else
						break
					end
				end
				a1 := s_rp
				while a1 >u a0 do
					t1 := a1
					t1 -= 1
					t0 = mem8[s_buf + t1]
					if t0 == 10 then
						a1 := t1
					elseif t0 == 13 then
						a1 := t1
					elseif t0 == 32 then
						a1 := t1
					elseif t0 == 9 then
						a1 := t1
					else
						break
					end
				end
				if a0 <u a1 then
					a1 -= a0
					a0 += s_buf
					invoke match_frame_store
					r0 &= 3
					if r0 == 2 then
						if r1 <u 64 then
							t0 = 1
							a1 := r1
							while a1 >u 0 do
								t0 <<= 1
								a1 -= 1
							end
							t1 = mem64[stack + frame.read_e_mask]
							t1 &= t0
							if t1 == 0 then
								continue
							end
						end
					end
				end
				if s_wp == s_ls then
					s_wp := s_rp
				else
					a0 := s_ls
					while a0 <u s_rp do
						t0 = mem8[s_buf + a0]
						mem8[s_buf + s_wp] = t0
						a0 += 1
						s_wp += 1
					end
				end
			end
			mem64[state + defs.State.out_len] = s_wp
			s_end := s_wp

			// ---- Pass 3: Conservative local dedup of redundant `t0:32 := t0:32` ----
			// Only delete when immediately preceded (ignoring blank/comment lines) by
			// zext8/zext16, mem8/mem16/mem32 load into t0, or another t0:32 self-zext.
			// Any other line (label/branch/control/call/if_arch/assignment) resets state.
			s_rp = mem64[stack + frame.body_start]
			s_wp := s_rp
			t0 = 0
			mem64[stack + frame.prev32] = t0
			while s_rp <u s_end do
				s_ls := s_rp
				while s_rp <u s_end do
					t0 = mem8[s_buf + s_rp]
					s_rp += 1
					if t0 == 10 then
						break
					end
				end
				a0 := s_ls
				while a0 <u s_rp do
					t0 = mem8[s_buf + a0]
					if t0 == 32 then
						a0 += 1
					elseif t0 == 9 then
						a0 += 1
					else
						break
					end
				end
				mem64[stack + frame.ts] = a0
				a1 := s_rp
				while a1 >u a0 do
					t1 := a1
					t1 -= 1
					t0 = mem8[s_buf + t1]
					if t0 == 10 then
						a1 := t1
					elseif t0 == 13 then
						a1 := t1
					elseif t0 == 32 then
						a1 := t1
					elseif t0 == 9 then
						a1 := t1
					else
						break
					end
				end
				mem64[stack + frame.te] = a1
				if a0 == a1 then
					goto .p3_copy
				end
				a1 -= a0 // trimmed length
				if a1 >=u 2 then
					t1 := s_buf
					t1 += a0
					t0 = mem8[t1]
					if t0 == 47 then
						t0 = mem8[t1 + 1]
						if t0 == 47 then
							goto .p3_copy
						end
					end
				end
				t1 := s_buf
				t1 += a0
				a0 := t1
				invoke match_dedup_line
				if r0 == 2 then
					t0 = mem64[stack + frame.prev32]
					if t0 ~= 0 then
						continue
					end
					t0 = 1
					mem64[stack + frame.prev32] = t0
					goto .p3_copy
				end
				if r0 == 1 then
					t0 = 1
					mem64[stack + frame.prev32] = t0
					goto .p3_copy
				end
				t0 = 0
				mem64[stack + frame.prev32] = t0
			.p3_copy:
				if s_wp == s_ls then
					s_wp := s_rp
				else
					a0 := s_ls
					while a0 <u s_rp do
						t0 = mem8[s_buf + a0]
						mem8[s_buf + s_wp] = t0
						a0 += 1
						s_wp += 1
					end
				end
			end
			mem64[state + defs.State.out_len] = s_wp
		.done:
		end
		ret
	end

contract func_body
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
func_body:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1
        let s_id @ abi.s0, s_np @ abi.s1, s_sym @ abi.s2, s_i @ abi.s3, s_n @ abi.s4
        let tmp @ abi.t0, tmp2 @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_val: u64, n_spills: u64, n_vspills: u64, has_vec: u64, has_calls: u64, has_frame: u64, old_arena: u64, slot_tbl: u64, n_slots: u64, n_prom: u64, n_stk_loc: u64, need_comma: u64, best_slot: u64, best_score: u64, pin_sm: u64, used_sm: u64, used_vm: u64, vol_clob: u64, max_vol: u64, argc: u64, p_idx: u64, best_lo: u64, best_hi: u64, cand_m: u64, cand_min: u64, cand_reg: u64, cand_bit: u64, fn_out_start: u64, f_bytes: u64, body_start: u64, slot_ctx: u8[16], param_slot: u32[6]), align 16
            s_id := a0
            invoke parser.node_ptr
            s_np := r0
            a0 = mem32[s_np + defs.AstNode.d]
            invoke sema.sym_ptr
            s_sym := r0
            mem64[state + defs.State.cur_fn_node] = s_id
            tmp = mem64[state + defs.State.out_len]
            mem64[stack + frame.fn_out_start] = tmp
            invoke alloc_lbl
            mem64[state + defs.State.cur_ret_lbl] = r0
            tmp = 0
            mem64[state + defs.State.cur_fn_has_jt] = tmp
            mem64[state + defs.State.jt_head] = tmp
            mem64[state + defs.State.jt_tail] = tmp

            // #164: Precompute vector spill count and whether function uses SIMD vector ops (body OR params)
            tmp = 0
            mem64[state + defs.State.cur_vdepth] = tmp
            a0 = mem32[s_np + defs.AstNode.c]
            a1 = 0
            invoke calc_vspill_stmt
            mem64[stack + frame.n_vspills] = r0
            mem64[stack + frame.has_vec] = r1
            if r1 == 0 then
                s_i = mem32[s_np + defs.AstNode.a]
                while s_i ~= 0 do
                    a0 := s_i
                    invoke parser.node_ptr
                    s_n = mem32[r0 + defs.AstNode.next]
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    invoke sema.is_vec_type
                    if r0 ~= 0 then
                        tmp = 1
                        mem64[stack + frame.has_vec] = tmp
                        break
                    end
                    s_i := s_n
                end
            end

            // Default FP scratch reservation: 2 when function uses SIMD vector ops (v2..v3 clobbered), else 0
            tmp = mem64[stack + frame.has_vec]
            if tmp ~= 0 then
                tmp2 = 2
            else
                tmp2 = 0
            end
            mem64[state + defs.State.cur_fn_n_fprom] = tmp2

            // Leaf/call status (calc_spill_stmt runs after slot promotion so promoted fast paths avoid dead e0 slots)
            tmp = mem32[s_np + defs.AstNode.flags]
            tmp &= defs.NFLG_HAS_CALLS
            mem64[stack + frame.has_calls] = tmp

            // M3B: parameter count, param_slot map, and leaf volatile-GP eligibility/clobber mask
            tmp = mem64[s_sym + defs.Sym.val]
            mem64[stack + frame.argc] = tmp
            s_i = 0
            movi @tmp, 0xffffffff
            while s_i <u 6 do
                addr_stack @tmp2, frame.param_slot
                mem32[tmp2 + s_i * 4] = tmp
                s_i += 1
            end
            tmp = 0
            mem64[stack + frame.max_vol] = tmp
            tmp = 63
            mem64[stack + frame.vol_clob] = tmp
            tmp = mem64[stack + frame.has_calls]
            if tmp ~= 0 then
                goto .no_vol_leaf
            end
            tmp = mem32[s_np + defs.AstNode.flags]
            movi @tmp2, defs.NFLG_HAS_DEFER
            tmp &= tmp2
            if tmp ~= 0 then
                goto .no_vol_leaf
            end
            a0 = mem32[s_np + defs.AstNode.c]
            invoke ast_has_raw_asm
            if r0 ~= 0 then
                goto .no_vol_leaf
            end
            tmp = mem64[state + defs.State.target_abi]
            if tmp == defs.ABI_PORTABLE then
                tmp = 4
            elseif tmp == defs.ABI_WIN64_X64 then
                tmp = 4
            else
                tmp = 6
            end
            mem64[stack + frame.max_vol] = tmp
            a0 = mem32[s_np + defs.AstNode.c]
            invoke ast_vol_clobber_mask
            mem64[stack + frame.vol_clob] = r0
        .no_vol_leaf:

            s_n = mem64[s_sym + defs.Sym.aux] // n_slots
            mem64[stack + frame.n_slots] = s_n

            tmp = 0
            mem64[stack + frame.slot_tbl] = tmp
            mem64[stack + frame.n_prom] = tmp
            mem64[stack + frame.n_stk_loc] = tmp
            mem64[stack + frame.used_sm] = tmp
            mem64[stack + frame.used_vm] = tmp
            invoke compute_pin_s_mask
            mem64[stack + frame.pin_sm] = r0

            // Tier-1 per-function slot analysis & callee-saved register promotion (abi.s0..abi.s4)
            // Uses dedicated reusable State.slot_scratch (no fragile arena_cur rewind)
            if s_n ~= 0 then
                tmp = mem64[state + defs.State.slot_scratch_cap]
                if s_n >u tmp then
                    a0 = mem64[state + defs.State.slot_scratch]
                    if a0 ~= 0 then
                        a1 := tmp
                        a1 <<= 5
                        invoke sys.munmap_anon
                    end
                    a0 := s_n
                    if a0 <u 512 then
                        a0 = 512
                    end
                    mem64[state + defs.State.slot_scratch_cap] = a0
                    a0 <<= 5
                    invoke sys.mmap_anon
                    mem64[state + defs.State.slot_scratch] = r0
                end
                r0 = mem64[state + defs.State.slot_scratch]
                mem64[stack + frame.slot_tbl] = r0

                // Initialize SlotInfo[0..n_slots-1]: size=0, flags=0, sym_id=0, frame_off=0, score=0, reg=0xffffffff, first_pos=0xffffffff, last_pos=0
                s_i = 0
                movi @a0, 0xffffffff
                while s_i <u s_n do
                    tmp := s_i
                    tmp <<= 5
                    tmp2 = mem64[stack + frame.slot_tbl]
                    tmp += tmp2
                    tmp2 = 0
                    mem32[tmp + SlotInfo.size] = tmp2
                    mem32[tmp + SlotInfo.flags] = tmp2
                    mem32[tmp + SlotInfo.sym_id] = tmp2
                    mem32[tmp + SlotInfo.frame_off] = tmp2
                    mem32[tmp + SlotInfo.score] = tmp2
                    mem32[tmp + SlotInfo.reg] = a0
                    mem32[tmp + SlotInfo.first_pos] = a0
                    mem32[tmp + SlotInfo.last_pos] = tmp2
                    s_i += 1
                end

                // Rule A: Record parameter declarations (init_weight = 1, first_pos = 0, last_pos = 0)
                tmp = 0
                mem64[stack + frame.tmp_val] = tmp // param index k
                s_i = mem32[s_np + defs.AstNode.a]
                while s_i ~= 0 do
                    a0 := s_i
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.d]
                    mem64[stack + frame.cand_reg] = a0 // save sym_id for param_slot
                    a1 = mem64[stack + frame.slot_tbl]
                    a2 = mem64[stack + frame.n_slots]
                    a3 = 1
                    invoke record_slot_decl
                    if r0 ~= 0 then
                        tmp = 0
                        mem32[r0 + SlotInfo.first_pos] = tmp
                        mem32[r0 + SlotInfo.last_pos] = tmp
                    end
                    a0 = mem64[stack + frame.cand_reg]
                    invoke sema.sym_ptr
                    tmp = mem32[r0 + defs.Sym.slot]
                    tmp2 = mem64[stack + frame.tmp_val]
                    if tmp2 <u 6 then
                        a0 := tmp2
                        a0 <<= 2
                        addr_stack @a1, frame.param_slot
                        a1 += a0
                        mem32[a1] = tmp
                        tmp2 += 1
                        mem64[stack + frame.tmp_val] = tmp2
                    end
                    a0 := s_i
                    invoke parser.node_ptr
                    s_i = mem32[r0 + defs.AstNode.next]
                end

                // Analyze function body AST (loop-weighted scores, live intervals, sizes, addr-taken)
                addr_stack @a4, frame.slot_ctx
                tmp = 0
                mem64[a4 + SlotCtx.tick] = tmp
                mem64[a4 + SlotCtx.in_defer] = tmp
                a0 = mem32[s_np + defs.AstNode.c]
                a1 = mem64[stack + frame.slot_tbl]
                a2 = mem64[stack + frame.n_slots]
                a3 = 1
                invoke analyze_slots

                // Opt 3 / M3B: Greedy disjoint-interval coloring; leaf functions try volatile GP regs (r_s5..r_s10) before callee-saved abi.s0..s4
            .color_loop:
                tmp = 0
                tmp -= 1
                mem64[stack + frame.best_slot] = tmp
                tmp = 1
                mem64[stack + frame.best_score] = tmp

                s_n = 0
                movi @a0, 0xffffffff
            .prom_scan:
                tmp = mem64[stack + frame.n_slots]
                if s_n <u tmp then
                    tmp := s_n
                    tmp <<= 5
                    tmp2 = mem64[stack + frame.slot_tbl]
                    tmp += tmp2
                    tmp2 = mem32[tmp + SlotInfo.reg]
                    if tmp2 == a0 then
                        tmp2 = mem32[tmp + SlotInfo.flags]
                        if tmp2 == 0 then
                            tmp2 = mem32[tmp + SlotInfo.first_pos]
                            if tmp2 ~= a0 then
                                tmp2 = mem32[tmp + SlotInfo.score]
                                tmp = mem64[stack + frame.best_score]
                                if tmp2 >u tmp then
                                    mem64[stack + frame.best_score] = tmp2
                                    mem64[stack + frame.best_slot] = s_n
                                end
                            end
                        end
                    end
                    s_n += 1
                    goto .prom_scan
                end

                tmp = mem64[stack + frame.best_slot]
                tmp2 = mem64[stack + frame.n_slots]
                if tmp >=u tmp2 then
                    goto .prom_done
                end
                tmp <<= 5
                tmp2 = mem64[stack + frame.slot_tbl]
                tmp += tmp2
                a2 = mem32[tmp + SlotInfo.first_pos]
                a3 = mem32[tmp + SlotInfo.last_pos]
                mem64[stack + frame.best_lo] = a2
                mem64[stack + frame.best_hi] = a3

                // Identify whether best_slot is parameter k (0..5)
                tmp = 0
                tmp -= 1
                mem64[stack + frame.p_idx] = tmp
                s_i = 0
                while s_i <u 6 do
                    addr_stack @tmp2, frame.param_slot
                    tmp = mem32[tmp2 + s_i * 4]
                    tmp2 = mem64[stack + frame.best_slot]
                    if tmp == tmp2 then
                        mem64[stack + frame.p_idx] = s_i
                        break
                    end
                    s_i += 1
                end

                // Try volatile GP registers first when leaf-eligible
                tmp = mem64[stack + frame.max_vol]
                if tmp == 0 then
                    goto .try_callee
                end
                tmp2 = mem64[stack + frame.p_idx]
                if tmp2 >=u 6 then
                    // Regular local: m = max_vol-1 down to 0
                    tmp = mem64[stack + frame.max_vol]
                    tmp -= 1
                    mem64[stack + frame.cand_m] = tmp
                    tmp2 = 0
                    mem64[stack + frame.cand_min] = tmp2
                    tmp2 = 1
                    s_i = 0
                    while s_i <u tmp do
                        tmp2 <<= 1
                        s_i += 1
                    end
                    mem64[stack + frame.cand_bit] = tmp2
                    goto .vol_desc_loop
                end

                // Parameter p_idx: try natural zero-copy home m = p_idx first (if p_idx < max_vol)
                tmp2 = mem64[stack + frame.p_idx]
                tmp = mem64[stack + frame.max_vol]
                if tmp2 >=u tmp then
                    goto .vol_param_desc
                end
                mem64[stack + frame.cand_m] = tmp2
                tmp = 1
                s_i = 0
                while s_i <u tmp2 do
                    tmp <<= 1
                    s_i += 1
                end
                mem64[stack + frame.cand_bit] = tmp
                tmp = mem64[stack + frame.vol_clob]
                tmp2 = mem64[stack + frame.cand_bit]
                tmp &= tmp2
                if tmp ~= 0 then
                    goto .vol_param_desc
                end
                tmp2 = mem64[stack + frame.cand_m]
                tmp2 += GP_VOL_BASE
                mem64[stack + frame.cand_reg] = tmp2
                a0 := tmp2
                a1 = mem64[stack + frame.best_lo]
                a2 = mem64[stack + frame.best_hi]
                a3 = mem64[stack + frame.slot_tbl]
                a4 = mem64[stack + frame.n_slots]
                invoke color_reg_conflicts
                if r0 == 0 then
                    goto .assign_cand
                end
            .vol_param_desc:
                // Parameter fallback: m = max_vol-1 down to argc (never steal live incoming a_m)
                tmp = mem64[stack + frame.max_vol]
                tmp -= 1
                mem64[stack + frame.cand_m] = tmp
                tmp2 = mem64[stack + frame.argc]
                mem64[stack + frame.cand_min] = tmp2
                tmp2 = 1
                s_i = 0
                while s_i <u tmp do
                    tmp2 <<= 1
                    s_i += 1
                end
                mem64[stack + frame.cand_bit] = tmp2
                goto .vol_desc_loop

            .vol_desc_loop:
                tmp = mem64[stack + frame.cand_m]
                tmp2 = mem64[stack + frame.cand_min]
                if tmp <u tmp2 then
                    goto .try_callee
                end
                // Skip clobbered volatile registers
                tmp = mem64[stack + frame.cand_bit]
                tmp2 = mem64[stack + frame.vol_clob]
                tmp &= tmp2
                if tmp ~= 0 then
                    goto .vol_desc_next
                end
                tmp = mem64[stack + frame.cand_m]
                tmp += GP_VOL_BASE
                mem64[stack + frame.cand_reg] = tmp
                a0 := tmp
                a1 = mem64[stack + frame.best_lo]
                a2 = mem64[stack + frame.best_hi]
                a3 = mem64[stack + frame.slot_tbl]
                a4 = mem64[stack + frame.n_slots]
                invoke color_reg_conflicts
                if r0 == 0 then
                    goto .assign_cand
                end
            .vol_desc_next:
                tmp = mem64[stack + frame.cand_m]
                tmp2 = mem64[stack + frame.cand_min]
                if tmp == tmp2 then
                    goto .try_callee
                end
                tmp -= 1
                mem64[stack + frame.cand_m] = tmp
                tmp = mem64[stack + frame.cand_bit]
                tmp >>= 1
                mem64[stack + frame.cand_bit] = tmp
                goto .vol_desc_loop

            .try_callee:
                s_i = 0
                tmp = 1
                mem64[stack + frame.cand_bit] = tmp
            .callee_loop:
                if s_i >=u GP_CALLEE_CNT then
                    goto .color_fail
                end
                tmp = mem64[stack + frame.pin_sm]
                tmp2 = mem64[stack + frame.cand_bit]
                tmp &= tmp2
                if tmp ~= 0 then
                    goto .callee_next
                end
                mem64[stack + frame.cand_reg] = s_i
                a0 := s_i
                a1 = mem64[stack + frame.best_lo]
                a2 = mem64[stack + frame.best_hi]
                a3 = mem64[stack + frame.slot_tbl]
                a4 = mem64[stack + frame.n_slots]
                invoke color_reg_conflicts
                if r0 == 0 then
                    goto .assign_cand
                end
            .callee_next:
                s_i += 1
                tmp = mem64[stack + frame.cand_bit]
                tmp += tmp
                mem64[stack + frame.cand_bit] = tmp
                goto .callee_loop

            .color_fail:
                tmp = mem64[stack + frame.best_slot]
                tmp <<= 5
                tmp2 = mem64[stack + frame.slot_tbl]
                tmp += tmp2
                movi @a0, 0xfffffffe
                mem32[tmp + SlotInfo.reg] = a0
                goto .color_loop

            .assign_cand:
                tmp = mem64[stack + frame.best_slot]
                tmp <<= 5
                tmp2 = mem64[stack + frame.slot_tbl]
                tmp += tmp2
                a0 = mem64[stack + frame.cand_reg]
                mem32[tmp + SlotInfo.reg] = a0
                if a0 <u GP_CALLEE_CNT then
                    tmp = mem64[stack + frame.used_sm]
                    tmp2 = mem64[stack + frame.cand_bit]
                    tmp |= tmp2
                    mem64[stack + frame.used_sm] = tmp
                else
                    tmp = mem64[stack + frame.used_vm]
                    tmp2 = mem64[stack + frame.cand_bit]
                    tmp |= tmp2
                    mem64[stack + frame.used_vm] = tmp
                end
                goto .color_loop
            .prom_done:
                // Reset any 0xfffffffe markers back to 0xffffffff
                s_i = 0
                s_n = mem64[stack + frame.n_slots]
                movi @a0, 0xfffffffe
                movi @a1, 0xffffffff
                while s_i <u s_n do
                    tmp := s_i
                    tmp <<= 5
                    tmp2 = mem64[stack + frame.slot_tbl]
                    tmp += tmp2
                    tmp2 = mem32[tmp + SlotInfo.reg]
                    if tmp2 == a0 then
                        mem32[tmp + SlotInfo.reg] = a1
                    end
                    s_i += 1
                end

                // #158: Promote hot TY_FLOAT locals into universal volatile FP regs (xmm2..xmm5 / s2..s5 / d2..d5)
                // in pure leaf functions (no calls, no inline asm, no SIMD vector ops); in non-leaf functions, share remaining abi.s0..s4.
                tmp = mem64[stack + frame.has_calls]
                tmp2 = mem64[stack + frame.has_vec]
                tmp |= tmp2
                if tmp == 0 then
                    a0 = mem32[s_np + defs.AstNode.c]
                    invoke ast_has_raw_asm
                    tmp := r0
                end
                if tmp == 0 then
                    s_i = 0
                    while s_i <u 4 do
                        tmp = 0
                        tmp -= 1
                        mem64[stack + frame.best_slot] = tmp
                        tmp = 1
                        mem64[stack + frame.best_score] = tmp
                        s_n = 0
                    .fprom_scan:
                        tmp = mem64[stack + frame.n_slots]
                        if s_n <u tmp then
                            tmp := s_n
                            tmp <<= 5
                            tmp2 = mem64[stack + frame.slot_tbl]
                            tmp += tmp2
                            tmp2 = mem32[tmp + SlotInfo.reg]
                            if tmp2 >=u SLOT_STACK_LIM then
                                tmp2 = mem32[tmp + SlotInfo.flags]
                                if tmp2 == SLOT_FLG_FLOAT then
                                    tmp2 = mem32[tmp + SlotInfo.score]
                                    tmp = mem64[stack + frame.best_score]
                                    if tmp2 >u tmp then
                                        mem64[stack + frame.best_score] = tmp2
                                        mem64[stack + frame.best_slot] = s_n
                                    end
                                end
                            end
                            s_n += 1
                            goto .fprom_scan
                        end
                        tmp = mem64[stack + frame.best_slot]
                        tmp2 = mem64[stack + frame.n_slots]
                        if tmp >=u tmp2 then
                            goto .fprom_done
                        end
                        tmp <<= 5
                        tmp2 = mem64[stack + frame.slot_tbl]
                        tmp += tmp2
                        tmp2 := s_i
                        tmp2 += FP_SLOT_BASE // 11..14 -> fp reg 2..5
                        mem32[tmp + SlotInfo.reg] = tmp2
                        s_i += 1
                    end
                .fprom_done:
                    mem64[state + defs.State.cur_fn_n_fprom] = s_i
                else
                    // Reserve xmm2..xmm3/v2..v3 when function uses SIMD vector ops
                    tmp = mem64[stack + frame.has_vec]
                    if tmp ~= 0 then
                        tmp2 = 2
                    else
                        tmp2 = 0
                    end
                    mem64[state + defs.State.cur_fn_n_fprom] = tmp2
                    // Non-leaf / inline-asm: allow hot float locals to use remaining unused abi.s0..abi.s4 slots (skipping pinned & GP-colored regs!)
                    s_i = 0
                    tmp = 1
                    mem64[stack + frame.need_comma] = tmp
                    while s_i <u GP_CALLEE_CNT do
                        tmp = mem64[stack + frame.need_comma]
                        tmp2 = mem64[stack + frame.pin_sm]
                        a0 = mem64[stack + frame.used_sm]
                        tmp2 |= a0
                        tmp2 &= tmp
                        if tmp2 ~= 0 then
                            tmp <<= 1
                            mem64[stack + frame.need_comma] = tmp
                            s_i += 1
                            continue
                        end
                        tmp = 0
                        tmp -= 1
                        mem64[stack + frame.best_slot] = tmp
                        tmp = 1
                        mem64[stack + frame.best_score] = tmp
                        s_n = 0
                    .fprom_gp_scan:
                        tmp = mem64[stack + frame.n_slots]
                        if s_n <u tmp then
                            tmp := s_n
                            tmp <<= 5
                            tmp2 = mem64[stack + frame.slot_tbl]
                            tmp += tmp2
                            tmp2 = mem32[tmp + SlotInfo.reg]
                            if tmp2 >=u SLOT_STACK_LIM then
                                tmp2 = mem32[tmp + SlotInfo.flags]
                                if tmp2 == SLOT_FLG_FLOAT then
                                    tmp2 = mem32[tmp + SlotInfo.score]
                                    tmp = mem64[stack + frame.best_score]
                                    if tmp2 >u tmp then
                                        mem64[stack + frame.best_score] = tmp2
                                        mem64[stack + frame.best_slot] = s_n
                                    end
                                end
                            end
                            s_n += 1
                            goto .fprom_gp_scan
                        end
                        tmp = mem64[stack + frame.best_slot]
                        tmp2 = mem64[stack + frame.n_slots]
                        if tmp >=u tmp2 then
                            goto .fprom_gp_done
                        end
                        tmp <<= 5
                        tmp2 = mem64[stack + frame.slot_tbl]
                        tmp += tmp2
                        mem32[tmp + SlotInfo.reg] = s_i
                        tmp = mem64[stack + frame.need_comma]
                        tmp2 = mem64[stack + frame.used_sm]
                        tmp2 |= tmp
                        mem64[stack + frame.used_sm] = tmp2
                        tmp <<= 1
                        mem64[stack + frame.need_comma] = tmp
                        s_i += 1
                    end
                .fprom_gp_done:
                end
            end

            // Publish active slot promotion table for codegen & exact spill-depth calculation
            tmp = mem64[stack + frame.slot_tbl]
            mem64[state + defs.State.slot_reg_tbl] = tmp
            tmp = mem64[stack + frame.n_slots]
            mem64[state + defs.State.slot_cap] = tmp

            // Issue #212: Gate M6B INL_STMTS inlining by caller GP spill pressure & per-caller expansion budget
            a1 = 0
            s_i = 0
            s_n = mem64[stack + frame.n_slots]
            while s_i <u s_n do
                tmp := s_i
                tmp <<= 5
                tmp2 = mem64[stack + frame.slot_tbl]
                tmp += tmp2
                tmp2 = mem32[tmp + SlotInfo.reg]
                if tmp2 >=u SLOT_STACK_LIM then
                    tmp2 = mem32[tmp + SlotInfo.flags]
                    if tmp2 == 0 then
                        a1 += 1
                    end
                end
                s_i += 1
            end
            a0 = mem32[s_np + defs.AstNode.c]
            invoke gate_caller_inlines

            a0 = mem32[s_np + defs.AstNode.c]
            a1 = 0
            invoke calc_spill_stmt
            mem64[stack + frame.n_spills] = r0
            tmp = mem32[s_np + defs.AstNode.flags]
            movi @a0, defs.NFLG_HAS_DEFER
            tmp &= a0
            if tmp ~= 0 then
                a0 = mem32[s_np + defs.AstNode.c]
                invoke calc_max_for_depth
                tmp = mem64[stack + frame.n_spills]
                tmp += r0
                mem64[stack + frame.n_spills] = tmp
            end

            // Compute stack frame offsets in cache-hot 3-tier order matching locals(...) emission:
            //   Tier 1: spill slots e0..e{n_spills-1} + defer slots dr0, dr1
            //   Tier 2: stack-homed scalar locals (size <= 8), 8 B each
            //   Tier 3: stack-homed aggregate locals (size > 8, rounded to 8 B)
            //           followed by vector spill slots v0..v{n_vspills-1}
            tmp = mem64[stack + frame.n_spills]
            tmp <<= 3
            tmp2 = mem32[s_np + defs.AstNode.flags]
            movi @a0, defs.NFLG_HAS_DEFER
            tmp2 &= a0
            if tmp2 ~= 0 then
                tmp += 16
            end
            mem64[stack + frame.tmp_val] = tmp // running frame_off
            s_n = 0

            // Tier 2: stack-homed scalar locals
            s_i = 0
            .stk_scalar_cnt:
                tmp = mem64[stack + frame.n_slots]
                if s_i <u tmp then
                    tmp := s_i
                    tmp <<= 5
                    tmp2 = mem64[stack + frame.slot_tbl]
                    tmp += tmp2
                    tmp2 = mem32[tmp + SlotInfo.reg]
                    if tmp2 >=u SLOT_STACK_LIM then
                        tmp2 = mem32[tmp + SlotInfo.size]
                        if tmp2 <=u 8 then
                            tmp2 = mem64[stack + frame.tmp_val]
                            mem32[tmp + SlotInfo.frame_off] = tmp2
                            tmp2 += 8
                            mem64[stack + frame.tmp_val] = tmp2
                            s_n += 1
                        end
                    end
                    s_i += 1
                    goto .stk_scalar_cnt
                end

            // Tier 3: stack-homed aggregate locals
            s_i = 0
            .stk_agg_cnt:
                tmp = mem64[stack + frame.n_slots]
                if s_i <u tmp then
                    tmp := s_i
                    tmp <<= 5
                    tmp2 = mem64[stack + frame.slot_tbl]
                    tmp += tmp2
                    tmp2 = mem32[tmp + SlotInfo.reg]
                    if tmp2 >=u SLOT_STACK_LIM then
                        tmp2 = mem32[tmp + SlotInfo.size]
                        if tmp2 >u 8 then
                            tmp2 += 7
                            tmp2 >>= 3
                            tmp2 <<= 3
                            a0 = mem64[stack + frame.tmp_val]
                            mem32[tmp + SlotInfo.frame_off] = a0
                            a0 += tmp2
                            mem64[stack + frame.tmp_val] = a0
                            s_n += 1
                        end
                    end
                    s_i += 1
                    goto .stk_agg_cnt
                end
            mem64[stack + frame.n_stk_loc] = s_n

            tmp = mem64[stack + frame.has_calls]
            tmp2 = mem64[stack + frame.used_sm]
            tmp |= tmp2
            tmp2 = mem64[stack + frame.n_stk_loc]
            tmp |= tmp2
            tmp2 = mem64[stack + frame.n_spills]
            tmp |= tmp2
            tmp2 = mem64[stack + frame.n_vspills]
            tmp |= tmp2
            tmp2 = mem32[s_np + defs.AstNode.flags]
            movi @a0, defs.NFLG_HAS_DEFER
            tmp2 &= a0
            if tmp2 ~= 0 then
                tmp = 1
            end
            mem64[stack + frame.has_frame] = tmp

            // Optional export comment
            tmp = mem32[s_np + defs.AstNode.flags]
            tmp &= defs.NFLG_EXPORT_C
            if tmp ~= 0 then
                addr.near @a0, s_export_c_cmt
                invoke sys.out_cstr
            end

            // Issue #167: Emit // @hydro-local and // @loc provenance right before function label
            a0 = mem32[s_np + defs.AstNode.d]
            a1 = mem64[stack + frame.slot_tbl]
            a2 = mem64[stack + frame.n_slots]
            invoke emit_hydro_locals
            tmp = 0
            mem64[state + defs.State.last_loc_line] = tmp
            a0 = mem32[s_np + defs.AstNode.line]
            a1 = 0
            invoke emit_loc

            // align 4 + <name>:
            addr.near @a0, s_align4
            invoke sys.out_cstr
            a0 = mem32[s_np + defs.AstNode.d]
            invoke sym_name
            addr.near @a0, s_colon_nl
            invoke sys.out_cstr

            // do portable + register aliases
            addr.near @a0, s_fn_hdr_pfx
            invoke sys.out_cstr
            tmp = mem64[state + defs.State.target_abi]
            if tmp ~= defs.ABI_PORTABLE then
                if tmp ~= defs.ABI_WIN64_X64 then
                    addr.near @a0, s_fn_hdr_a45
                    invoke sys.out_cstr
                end
            end

            // Emit promoted register aliases: `let r_s<k> @ abi.s<k>, ...` and `r_s<5+m> @ abi.arg<m>, ...`
            s_n = mem64[stack + frame.used_sm]
            tmp2 = mem64[stack + frame.used_vm]
            s_n |= tmp2
            if s_n ~= 0 then
                addr.near @a0, s_let_rs_pfx
                invoke sys.out_cstr
                tmp = 0
                mem64[stack + frame.tmp_val] = tmp
                s_i = 0
                s_n = 1
                while s_i <u GP_CALLEE_CNT do
                    tmp2 = mem64[stack + frame.used_sm]
                    tmp2 &= s_n
                    if tmp2 ~= 0 then
                        tmp = mem64[stack + frame.tmp_val]
                        if tmp ~= 0 then
                            addr.near @a0, s_comma_sp
                            invoke sys.out_cstr
                        end
                        addr.near @a0, s_rs_pfx
                        invoke sys.out_cstr
                        a0 := s_i
                        invoke sys.out_u64
                        addr.near @a0, s_at_abi_s
                        invoke sys.out_cstr
                        a0 := s_i
                        invoke sys.out_u64
                        tmp = 1
                        mem64[stack + frame.tmp_val] = tmp
                    end
                    s_n <<= 1
                    s_i += 1
                end
                s_i = 0
                s_n = 1
                while s_i <u 6 do
                    tmp2 = mem64[stack + frame.used_vm]
                    tmp2 &= s_n
                    if tmp2 ~= 0 then
                        tmp = mem64[stack + frame.tmp_val]
                        if tmp ~= 0 then
                            addr.near @a0, s_comma_sp
                            invoke sys.out_cstr
                        end
                        addr.near @a0, s_rs_pfx
                        invoke sys.out_cstr
                        a0 := s_i
                        a0 += GP_VOL_BASE
                        invoke sys.out_u64
                        addr.near @a0, s_at_abi_arg
                        invoke sys.out_cstr
                        a0 := s_i
                        invoke sys.out_u64
                        tmp = 1
                        mem64[stack + frame.tmp_val] = tmp
                    end
                    s_n <<= 1
                    s_i += 1
                end
                invoke sys.out_nl
            end

            // Win64 guard-page stack probe for frames >= 4096 bytes (runs before s_get_arg4 while t0/t1 are free)
            tmp = mem64[stack + frame.has_frame]
            if tmp ~= 0 then
                tmp2 = mem64[stack + frame.n_spills]
                tmp2 <<= 3
                tmp = mem64[stack + frame.n_vspills]
                tmp <<= 4
                tmp2 += tmp
                tmp = mem32[s_np + defs.AstNode.flags]
                tmp &= defs.NFLG_HAS_DEFER
                if tmp ~= 0 then
                    tmp2 += 16
                end
                tmp2 += 128 // headroom for saved regs + Win64 shadow/outargs
                s_i = 0
                s_n = mem64[s_sym + defs.Sym.aux]
                while s_i <u s_n do
                    tmp := s_i
                    tmp <<= 5
                    a0 = mem64[stack + frame.slot_tbl]
                    tmp += a0
                    a1 = mem32[tmp + SlotInfo.reg]
                    if a1 >=u SLOT_STACK_LIM then
                        a0 = mem32[tmp + SlotInfo.size]
                        if a0 >u 8 then
                            a0 += 7
                            a0 >>= 3
                            a0 <<= 3
                            tmp2 += a0
                        else
                            tmp2 += 8
                        end
                    end
                    s_i += 1
                end
                movi @tmp, 4096
                if tmp2 >=u tmp then
                    // Account for 4096-byte AArch64 split-frame rounding + 1 guard page
                    tmp2 += 4095
                    tmp2 >>= 12
                    tmp2 += 1
                    mem64[stack + frame.tmp_val] = tmp2
                    a0 = mem64[state + defs.State.next_lbl]
                    tmp = a0
                    tmp += 1
                    mem64[state + defs.State.next_lbl] = tmp
                    mem64[stack + frame.need_comma] = a0
                    addr.near @a0, s_w64_probe_1
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.tmp_val]
                    invoke sys.out_u64
                    addr.near @a0, s_w64_probe_2
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.need_comma]
                    invoke sys.out_u64
                    addr.near @a0, s_w64_probe_3
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.need_comma]
                    invoke sys.out_u64
                    addr.near @a0, s_w64_probe_4
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.tmp_val]
                    invoke sys.out_u64
                    addr.near @a0, s_w64_probe_5
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.need_comma]
                    invoke sys.out_u64
                    addr.near @a0, s_w64_probe_6
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.need_comma]
                    invoke sys.out_u64
                    addr.near @a0, s_w64_probe_7
                    invoke sys.out_cstr
                end
            end

            // Capture incoming 5th/6th params BEFORE frame shifts rsp (Win64 [rsp+40]/[rsp+48], SysV r8/r9, AArch64 x4/x5)
            tmp = mem64[s_sym + defs.Sym.val]
            if tmp == 5 then
                addr.near @a0, s_get_arg4
                invoke sys.out_cstr
            elseif tmp == 6 then
                addr.near @a0, s_get_arg45
                invoke sys.out_cstr
            end

            tmp = mem64[stack + frame.has_frame]
            if tmp ~= 0 then
                addr.near @a0, s_frame_pfx
                invoke sys.out_cstr

                tmp = 0
                mem64[stack + frame.need_comma] = tmp

                // Optional `save [abi.lr,] abi.s<k>, ...` (only for used_sm bits)
                tmp = mem64[stack + frame.has_calls]
                tmp2 = mem64[stack + frame.used_sm]
                tmp |= tmp2
                if tmp ~= 0 then
                    addr.near @a0, s_save_pfx
                    invoke sys.out_cstr
                    tmp = 0
                    mem64[stack + frame.tmp_val] = tmp

                    tmp = mem64[stack + frame.has_calls]
                    if tmp ~= 0 then
                        addr.near @a0, s_abi_lr
                        invoke sys.out_cstr
                        tmp = 1
                        mem64[stack + frame.tmp_val] = tmp
                    end

                    s_i = 0
                    s_n = 1
                    while s_i <u GP_CALLEE_CNT do
                        tmp2 = mem64[stack + frame.used_sm]
                        tmp2 &= s_n
                        if tmp2 ~= 0 then
                            tmp = mem64[stack + frame.tmp_val]
                            if tmp ~= 0 then
                                addr.near @a0, s_comma_sp
                                invoke sys.out_cstr
                            end
                            addr.near @a0, s_abi_s
                            invoke sys.out_cstr
                            a0 := s_i
                            invoke sys.out_u64
                            tmp = 1
                            mem64[stack + frame.tmp_val] = tmp
                        end
                        s_n <<= 1
                        s_i += 1
                    end
                    tmp = 1
                    mem64[stack + frame.need_comma] = tmp
                end

                // Optional `locals(...)` (omitted when all locals are promoted and n_spills == 0 and n_vspills == 0!)
                tmp = mem64[stack + frame.n_stk_loc]
                tmp2 = mem64[stack + frame.n_spills]
                tmp |= tmp2
                tmp2 = mem64[stack + frame.n_vspills]
                tmp |= tmp2
                tmp2 = mem32[s_np + defs.AstNode.flags]
                movi @a0, defs.NFLG_HAS_DEFER
                tmp2 &= a0
                if tmp2 ~= 0 then
                    tmp = 1
                end
                if tmp ~= 0 then
                    tmp = mem64[stack + frame.need_comma]
                    if tmp ~= 0 then
                        addr.near @a0, s_comma_sp
                        invoke sys.out_cstr
                    end
                    addr.near @a0, s_locals_pfx
                    invoke sys.out_cstr

                    tmp = 0
                    mem64[stack + frame.tmp_val] = tmp // loc_comma
                    mem64[stack + frame.f_bytes] = tmp // total frame body bytes

                    // Emit exact spill slots e0..e{n_spills-1} (Tier 1, 8 B each)
                    s_n = mem64[stack + frame.n_spills]
                    tmp := s_n
                    tmp <<= 3
                    tmp2 = mem64[stack + frame.f_bytes]
                    tmp2 += tmp
                    mem64[stack + frame.f_bytes] = tmp2
                    s_i = 0
                    while s_i <u s_n do
                        tmp = mem64[stack + frame.tmp_val]
                        if tmp ~= 0 then
                            addr.near @a0, s_comma_sp
                            invoke sys.out_cstr
                        end
                        a0 = 101 // 'e'
                        invoke sys.out_ch
                        a0 := s_i
                        invoke sys.out_u64
                        addr.near @a0, s_colon_u64
                        invoke sys.out_cstr
                        tmp = 1
                        mem64[stack + frame.tmp_val] = tmp
                        s_i += 1
                    end

                    // Emit defer return-value save slots dr0, dr1 (Tier 1, 8 B each)
                    tmp = mem32[s_np + defs.AstNode.flags]
                    movi @a0, defs.NFLG_HAS_DEFER
                    tmp &= a0
                    if tmp ~= 0 then
                        tmp2 = mem64[stack + frame.f_bytes]
                        tmp2 += 16
                        mem64[stack + frame.f_bytes] = tmp2
                        tmp = mem64[stack + frame.tmp_val]
                        if tmp ~= 0 then
                            addr.near @a0, s_comma_sp
                            invoke sys.out_cstr
                        end
                        addr.near @a0, s_defer_ret0_decl
                        invoke sys.out_cstr
                        addr.near @a0, s_comma_sp
                        invoke sys.out_cstr
                        addr.near @a0, s_defer_ret1_decl
                        invoke sys.out_cstr
                        tmp = 1
                        mem64[stack + frame.tmp_val] = tmp
                    end

                    // Emit stack-homed scalar local slots (Tier 2, size <= 8, 8 B each)
                    s_n = mem64[stack + frame.n_slots]
                    s_i = 0
                    while s_i <u s_n do
                        tmp := s_i
                        tmp <<= 5
                        tmp2 = mem64[stack + frame.slot_tbl]
                        tmp += tmp2
                        tmp2 = mem32[tmp + SlotInfo.reg]
                        if tmp2 >=u SLOT_STACK_LIM then
                            tmp2 = mem32[tmp + SlotInfo.size]
                            if tmp2 <=u 8 then
                                tmp = mem64[stack + frame.tmp_val]
                                if tmp ~= 0 then
                                    addr.near @a0, s_comma_sp
                                    invoke sys.out_cstr
                                end
                                a0 = 108 // 'l'
                                invoke sys.out_ch
                                a0 := s_i
                                invoke sys.out_u64
                                addr.near @a0, s_colon_u64
                                invoke sys.out_cstr
                                tmp2 = mem64[stack + frame.f_bytes]
                                tmp2 += 8
                                mem64[stack + frame.f_bytes] = tmp2
                                tmp = 1
                                mem64[stack + frame.tmp_val] = tmp
                            end
                        end
                        s_i += 1
                    end

                    // Emit stack-homed aggregate local slots (Tier 3, size > 8, rounded to 8 B)
                    s_n = mem64[stack + frame.n_slots]
                    s_i = 0
                    while s_i <u s_n do
                        tmp := s_i
                        tmp <<= 5
                        tmp2 = mem64[stack + frame.slot_tbl]
                        tmp += tmp2
                        tmp2 = mem32[tmp + SlotInfo.reg]
                        if tmp2 >=u SLOT_STACK_LIM then
                            tmp2 = mem32[tmp + SlotInfo.size]
                            if tmp2 >u 8 then
                                tmp2 += 7
                                tmp2 >>= 3
                                tmp2 <<= 3
                                mem64[stack + frame.need_comma] = tmp2
                                tmp = mem64[stack + frame.tmp_val]
                                if tmp ~= 0 then
                                    addr.near @a0, s_comma_sp
                                    invoke sys.out_cstr
                                end
                                a0 = 108 // 'l'
                                invoke sys.out_ch
                                a0 := s_i
                                invoke sys.out_u64
                                addr.near @a0, s_colon_sp
                                invoke sys.out_cstr
                                addr.near @a0, s_u8_lbrack
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.need_comma]
                                invoke sys.out_u64
                                a0 = 93 // ']'
                                invoke sys.out_ch
                                tmp = mem64[stack + frame.f_bytes]
                                tmp2 = mem64[stack + frame.need_comma]
                                tmp += tmp2
                                mem64[stack + frame.f_bytes] = tmp
                                tmp = 1
                                mem64[stack + frame.tmp_val] = tmp
                            end
                        end
                        s_i += 1
                    end

                    // Emit vector spill slots v0..v{n_vspills-1}: u8[16]
                    s_n = mem64[stack + frame.n_vspills]
                    tmp := s_n
                    tmp <<= 4
                    tmp2 = mem64[stack + frame.f_bytes]
                    tmp2 += tmp
                    mem64[stack + frame.f_bytes] = tmp2
                    s_i = 0
                    while s_i <u s_n do
                        tmp = mem64[stack + frame.tmp_val]
                        if tmp ~= 0 then
                            addr.near @a0, s_comma_sp
                            invoke sys.out_cstr
                        end
                        a0 = 118 // 'v'
                        invoke sys.out_ch
                        a0 := s_i
                        invoke sys.out_u64
                        addr.near @a0, s_vspill_decl
                        invoke sys.out_cstr
                        tmp = 1
                        mem64[stack + frame.tmp_val] = tmp
                        s_i += 1
                    end

                    // Account for outargs 48 when computing total AArch64 frame body size;
                    // if > 4095 bytes and not a multiple of 4096, pad to next 4096B boundary
                    // so single-instruction `sub sp, sp, #imm, lsl #12` always assembles cleanly.
                    tmp = mem32[s_np + defs.AstNode.flags]
                    tmp &= defs.NFLG_HAS_WIDE_CALL
                    if tmp ~= 0 then
                        tmp2 = mem64[state + defs.State.target_abi]
                        if tmp2 == defs.ABI_PORTABLE then
                            goto .add_outargs48_sz
                        elseif tmp2 == defs.ABI_WIN64_X64 then
                        .add_outargs48_sz:
                            tmp2 = mem64[stack + frame.f_bytes]
                            tmp2 += 48
                            mem64[stack + frame.f_bytes] = tmp2
                        end
                    end
                    tmp = mem64[stack + frame.f_bytes]
                    tmp2 = 4095
                    if tmp >u tmp2 then
                        tmp &= tmp2
                        if tmp ~= 0 then
                            tmp2 = 4096
                            tmp2 -= tmp
                            mem64[stack + frame.need_comma] = tmp2
                            tmp = mem64[stack + frame.tmp_val]
                            if tmp ~= 0 then
                                addr.near @a0, s_comma_sp
                                invoke sys.out_cstr
                            end
                            addr.near @a0, s_fpad_pfx
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.need_comma]
                            invoke sys.out_u64
                            a0 = 93 // ']'
                            invoke sys.out_ch
                        end
                    end

                    addr.near @a0, s_rparen
                    invoke sys.out_cstr
                end
                // Reserve Win64 48B outargs (32B shadow + 16B stack args 5..6) when calling >=5-arg callees
                tmp = mem32[s_np + defs.AstNode.flags]
                tmp &= defs.NFLG_HAS_WIDE_CALL
                if tmp ~= 0 then
                    tmp2 = mem64[state + defs.State.target_abi]
                    if tmp2 == defs.ABI_PORTABLE then
                        goto .emit_outargs48
                    elseif tmp2 == defs.ABI_WIN64_X64 then
                    .emit_outargs48:
                        addr.near @a0, s_comma_outargs48
                        invoke sys.out_cstr
                    end
                end
                addr.near @a0, s_comma_align16
                invoke sys.out_cstr
            end

            // Store incoming 5th/6th params (already captured in t0/t1) BEFORE params 0..3
            s_i = mem32[s_np + defs.AstNode.a]
            s_n = 0
            while s_i ~= 0 do
                if s_n >=u 4 then
                    a0 := s_i
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.d]
                    invoke sema.sym_ptr
                    tmp = mem32[r0 + defs.Sym.slot]
                    tmp2 = mem32[r0 + defs.Sym.type_id]
                    mem64[stack + frame.best_slot] = tmp
                    mem64[stack + frame.best_score] = tmp2
                    if s_n == 5 then
                        addr.near @a0, s_t0_mov_t1
                        invoke sys.out_cstr
                    end
                    a0 = mem64[stack + frame.best_score]
                    invoke sema.type_ptr
                    tmp = mem32[r0 + defs.TypeDesc.kind]
                    tmp2 = mem32[r0 + defs.TypeDesc.count]
                    if tmp == defs.TY_VEC then
                        if tmp2 >u 2 then
                            mem64[stack + frame.tmp_val] = tmp2
                            a0 = 0
                            a1 = 0
                            a2 := tmp2
                            invoke emit_vec_load_ptr
                            addr.near @a0, s_addr_l
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.best_slot]
                            invoke sys.out_u64
                            invoke sys.out_nl
                            a0 = 0
                            a1 = 0
                            a2 = mem64[stack + frame.tmp_val]
                            invoke emit_vec_store_ptr
                            goto .p45_next
                        end
                    end
                    a0 = mem64[stack + frame.best_score]
                    invoke normalize_t0
                    a0 = mem64[stack + frame.best_slot]
                    invoke store_slot_t0
                .p45_next:
                end
                a0 := s_i
                invoke parser.node_ptr
                s_i = mem32[r0 + defs.AstNode.next]
                s_n += 1
            end

            // Capture peephole start BEFORE param spills so `frame.l<K> = a<N>; t0 = frame.l<K>` folds to `t0 := a<N>`
            tmp = mem64[state + defs.State.out_len]
            mem64[stack + frame.body_start] = tmp

            // Copy incoming params a0..a{min(argc,4)-1} into promoted r_sK or frame.l<slot>
            // Normalize sub-64-bit integer params on entry so 64-bit indexed addressing is always clean
            s_i = mem32[s_np + defs.AstNode.a]
            s_n = 0
            while s_i ~= 0 do
                if s_n >=u 4 then
                    break
                end
                a0 := s_i
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.d]
                invoke sema.sym_ptr
                tmp = mem32[r0 + defs.Sym.slot]
                tmp2 = mem32[r0 + defs.Sym.type_id]
                mem64[stack + frame.best_slot] = tmp
                mem64[stack + frame.best_score] = tmp2
                a0 := tmp2
                invoke sema.type_ptr
                tmp = mem32[r0 + defs.TypeDesc.kind]
                tmp2 = mem32[r0 + defs.TypeDesc.size]
                if tmp == defs.TY_VEC then
                    if tmp2 >u 8 then
                        tmp2 = mem32[r0 + defs.TypeDesc.count]
                        mem64[stack + frame.tmp_val] = tmp2
                        addr.near @a0, s_t0_mov_a_pfx
                        invoke sys.out_cstr
                        a0 := s_n
                        invoke sys.out_u64
                        invoke sys.out_nl
                        addr.near @a0, s_addr_t1_l
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.best_slot]
                        invoke sys.out_u64
                        invoke sys.out_nl
                        a0 = 0
                        a1 = 0
                        a2 = mem64[stack + frame.tmp_val]
                        invoke emit_vec_load_ptr
                        a0 = 0
                        a1 = 1
                        a2 = mem64[stack + frame.tmp_val]
                        invoke emit_vec_store_ptr
                        goto .p_next
                    end
                end
                if tmp == defs.TY_INT then
                    goto .p_norm_chk
                elseif tmp == defs.TY_UINT then
                .p_norm_chk:
                    if tmp2 <u 8 then
                        a0 = mem64[stack + frame.best_slot]
                        invoke get_slot_reg
                        if r0 <u GP_SLOT_LIMIT then
                            a0 = mem64[stack + frame.best_slot]
                            a1 := s_n
                            invoke store_slot_arg
                            a0 = mem64[stack + frame.best_slot]
                            invoke get_slot_reg
                            a1 := r0
                            a0 = mem64[stack + frame.best_score]
                            invoke normalize_rs
                            goto .p_next
                        else
                            addr.near @a0, s_t0_mov_a_pfx
                            invoke sys.out_cstr
                            a0 := s_n
                            invoke sys.out_u64
                            invoke sys.out_nl
                            a0 = mem64[stack + frame.best_score]
                            invoke normalize_t0
                            a0 = mem64[stack + frame.best_slot]
                            invoke store_slot_t0
                            goto .p_next
                        end
                    end
                end
                a0 = mem64[stack + frame.best_slot]
                a1 := s_n
                invoke store_slot_arg
            .p_next:

                a0 := s_i
                invoke parser.node_ptr
                s_i = mem32[r0 + defs.AstNode.next]
                s_n += 1
            end

            // Emit function body (in tail position)
            // Reset defer stack and emit body (tail position = 1)
            tmp = 0
            mem64[state + defs.State.defer_cnt] = tmp
            mem64[state + defs.State.defer_loop_base] = tmp
            a0 = mem32[s_np + defs.AstNode.c]
            a1 = 0
            a2 = 1
            invoke stmt

            // Opt 5: Basic-block store-reload forwarding + unread frame.e<N> store deletion
            a0 = mem64[stack + frame.body_start]
            invoke peephole_fn_body

            // Clear active slot table (reusable slot_scratch stays owned by State)
            tmp = 0
            mem64[state + defs.State.slot_reg_tbl] = tmp
            mem64[state + defs.State.slot_cap] = tmp

            // Emit shared return label epilogue
            addr.near @a0, s_fn_ftr_lbl_pfx
            invoke sys.out_cstr
            a0 = mem64[state + defs.State.cur_ret_lbl]
            invoke sys.out_u64
            tmp = mem64[stack + frame.has_frame]
            if tmp ~= 0 then
                addr.near @a0, s_fn_ftr_framed
            else
                addr.near @a0, s_fn_ftr_frameless_tail
            end
            invoke sys.out_cstr

            // If function emitted any dense jump table, promote all local `.L<digits>` labels
            // in this function to non-dot `_L<digits>` labels so `cc_try_jumptable` proves 100%
            // without non-dot arm labels resetting dot-label scope, then flush this function's
            // jump tables inline inside the owning region (text) right after the function epilogue.
            tmp = mem64[state + defs.State.cur_fn_has_jt]
            if tmp ~= 0 then
                s_i = mem64[stack + frame.fn_out_start]
                s_n = mem64[state + defs.State.out_len]
                a0 = mem64[state + defs.State.out_buf]
                if s_n >=u 4 then
                    s_n -= 3
                    while s_i <u s_n do
                        a1 := a0
                        a1 += s_i
                        tmp = mem8[a1]
                        // Skip // comments to end of line
                        if tmp == 47 then // '/'
                            tmp2 = mem8[a1 + 1]
                            if tmp2 == 47 then
                                s_i += 2
                                while s_i <u s_n do
                                    tmp2 = mem8[a0 + s_i]
                                    if tmp2 == 10 then
                                        break
                                    end
                                    s_i += 1
                                end
                                continue
                            end
                        end
                        // Skip string literals "..."
                        if tmp == 34 then // '"'
                            s_i += 1
                            while s_i <u s_n do
                                tmp2 = mem8[a0 + s_i]
                                if tmp2 == 34 then
                                    s_i += 1
                                    break
                                elseif tmp2 == 10 then
                                    break
                                end
                                s_i += 1
                            end
                            continue
                        end
                        if tmp == 32 then
                            goto .jt_chk_dot
                        elseif tmp == 10 then
                            goto .jt_chk_dot
                        elseif tmp == 9 then
                        .jt_chk_dot:
                            tmp = mem8[a1 + 1]
                            if tmp == 46 then // '.'
                                tmp = mem8[a1 + 2]
                                if tmp == 76 then // 'L'
                                    tmp = mem8[a1 + 3]
                                    if tmp >=u 48 then // '0'
                                        if tmp <=u 57 then // '9'
                                            tmp = 95 // '_'
                                            mem8[a1 + 1] = tmp
                                        end
                                    end
                                end
                            end
                        end
                        s_i += 1
                    end
                end
                invoke emit_jump_tables
            end
        end
        ret
    end

contract func
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
func:
    do
        let a0 @ abi.arg0, s_id @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_id := a0
            invoke func_contract
            a0 := s_id
            invoke func_body
        end
        ret
    end

contract import_decl
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
import_decl:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_np @ abi.s0, s_ptr @ abi.s1, s_len @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            invoke parser.node_ptr
            s_np := r0
            addr.near @a0, s_import_pfx
            invoke sys.out_cstr
            s_ptr = mem64[s_np + defs.AstNode.ptr]
            s_len = mem64[s_np + defs.AstNode.len]
            // Direct .hydro import emits `import "<stem>.asm" as <alias>` for Sapphire separate compilation
            if s_len >=u 6 then
                a0 := s_ptr
                a0 += s_len
                a0 -= 6
                a1 = 6
                addr.near @a2, s_hydro_ext
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    a0 := s_ptr
                    a1 := s_len
                    a1 -= 6
                    invoke sys.out_bytes
                    addr.near @a0, s_asm_ext
                    invoke sys.out_cstr
                    goto .path_done
                end
            end
            a0 := s_ptr
            a1 := s_len
            invoke sys.out_bytes
        .path_done:
            addr.near @a0, s_import_as
            invoke sys.out_cstr
            a0 = mem32[s_np + defs.AstNode.a]
            if a0 ~= 0 then
                invoke parser.node_ptr
                a1 = mem64[r0 + defs.AstNode.len]
                a0 = mem64[r0 + defs.AstNode.ptr]
                invoke sys.out_bytes
            end
            s_ptr = mem64[s_np + defs.AstNode.val]
            if s_ptr ~= 0 then
                addr.near @a0, s_import_req
                invoke sys.out_cstr
                a0 := s_ptr
                a0 >>= 32
                a0 &= 0xffff
                invoke sys.out_u64
                a0 = '.'
                invoke sys.out_ch
                a0 := s_ptr
                a0 >>= 16
                a0 &= 0xffff
                invoke sys.out_u64
                a0 = '.'
                invoke sys.out_ch
                a0 := s_ptr
                a0 &= 0xffff
                invoke sys.out_u64
            end
            invoke sys.out_nl
        end
        ret
    end

contract shader_emit_decl
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
shader_emit_decl:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_np @ abi.s0
        frame save abi.lr, abi.s0, align 16
            invoke parser.node_ptr
            s_np := r0
            addr.near @a0, s_emit_pfx
            invoke sys.out_cstr
            a0 = mem64[s_np + defs.AstNode.ptr]
            a1 = mem64[s_np + defs.AstNode.len]
            invoke sys.out_bytes
            a0 = 46 // '.'
            invoke sys.out_ch
            a0 = mem32[s_np + defs.AstNode.a]
            if a0 ~= 0 then
                invoke parser.node_ptr
                a1 = mem64[r0 + defs.AstNode.len]
                a0 = mem64[r0 + defs.AstNode.ptr]
                invoke sys.out_bytes
            end
            invoke sys.out_nl
        end
        ret
    end

contract enum_decl
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
enum_decl:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_np @ abi.s0, s_sym @ abi.s1, s_cur @ abi.s2, s_vp @ abi.s3, s_signed @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            invoke parser.node_ptr
            s_np := r0
            a0 = mem32[s_np + defs.AstNode.d]
            invoke sema.sym_ptr
            s_sym := r0
            a0 = mem32[s_sym + defs.Sym.type_id]
            invoke sema.type_ptr
            a0 = mem32[r0 + defs.TypeDesc.count]
            s_vp := a0
            invoke sema.type_ptr
            s_signed = mem32[r0 + defs.TypeDesc.kind]

            // Exported enums emit `// hydro: enum <Name>: <IntType>` ... `// hydro: end`
            a0 = mem32[s_np + defs.AstNode.flags]
            a0 &= defs.NFLG_EXPORT
            if a0 ~= 0 then
                addr.near @a0, s_hydro_enum_pfx
                invoke sys.out_cstr
                a0 = mem32[s_np + defs.AstNode.d]
                invoke sym_name
                addr.near @a0, s_colon_sp
                invoke sys.out_cstr
                a0 := s_vp
                invoke hydro_type
                invoke sys.out_nl
            end

            s_cur = mem32[s_np + defs.AstNode.b]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_vp := r0
                a0 = mem32[s_np + defs.AstNode.d]
                invoke sym_name
                addr.near @a0, s_dunder
                invoke sys.out_cstr
                a0 = mem64[s_vp + defs.AstNode.ptr]
                a1 = mem64[s_vp + defs.AstNode.len]
                invoke sys.out_bytes
                addr.near @a0, s_sp_eq_sp
                invoke sys.out_cstr
                a0 = mem64[s_vp + defs.AstNode.val]
                if s_signed == defs.TY_INT then
                    invoke sys.out_i64
                else
                    invoke sys.out_u64
                end
                invoke sys.out_nl
                s_cur = mem32[s_vp + defs.AstNode.next]
            end
            a0 = mem32[s_np + defs.AstNode.flags]
            a0 &= defs.NFLG_EXPORT
            if a0 ~= 0 then
                addr.near @a0, s_hydro_end_nl
                invoke sys.out_cstr
            end
            invoke sys.out_nl
        end
        ret
    end

contract region_p1
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
region_p1:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_cur @ abi.s0, s_np @ abi.s1, s_sym @ abi.s2
        let kind @ abi.t0, body @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_cur := a0
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_np := r0
                kind = mem32[s_np + defs.AstNode.kind]
                if kind == defs.NK_IMPORT_DECL then
                    a0 := s_cur
                    invoke import_decl
                elseif kind == defs.NK_CONST_DECL then
                    a0 = mem32[s_np + defs.AstNode.d]
                    invoke sema.sym_ptr
                    s_sym := r0
                    a0 = mem32[s_np + defs.AstNode.d]
                    invoke sym_name
                    addr.near @a0, s_sp_eq_sp
                    invoke sys.out_cstr
                    a0 = mem32[s_sym + defs.Sym.type_id]
                    invoke sema.type_ptr
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    a0 = mem64[s_sym + defs.Sym.val]
                    if kind == defs.TY_INT then
                        invoke sys.out_i64
                    else
                        invoke sys.out_u64
                    end
                    invoke sys.out_nl
                elseif kind == defs.NK_ENUM_DECL then
                    a0 := s_cur
                    invoke enum_decl
                elseif kind == defs.NK_STRUCT_DECL then
                    a0 := s_cur
                    invoke struct_decl
                elseif kind == defs.NK_SHADER_DECL then
                    a0 := s_cur
                    invoke sh.emit_decl
                elseif kind == defs.NK_FUNC_DECL then
                    body = mem32[s_np + defs.AstNode.c]
                    if body ~= 0 then
                        a0 := s_cur
                        invoke func_contract
                    end
                elseif kind == defs.NK_NAMESPACE then
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke region_p1
                elseif kind == defs.NK_CONST_IF then
                    body = mem64[s_np + defs.AstNode.val]
                    if body == 1 then
                        a0 = mem32[s_np + defs.AstNode.b]
                        invoke region_p1
                    elseif body == 2 then
                        a0 = mem32[s_np + defs.AstNode.c]
                        invoke region_p1
                    end
                end
                s_cur = mem32[s_np + defs.AstNode.next]
            end
        end
        ret
    end

contract region_p2
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
region_p2:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_cur @ abi.s0, s_np @ abi.s1
        let kind @ abi.t0, body @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_cur := a0
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_np := r0
                kind = mem32[s_np + defs.AstNode.kind]
                if kind == defs.NK_FUNC_DECL then
                    body = mem32[s_np + defs.AstNode.c]
                    if body ~= 0 then
                        a0 := s_cur
                        invoke func_body
                    end
                elseif kind == defs.NK_RAW_ASM then
                    a0 = mem64[s_np + defs.AstNode.ptr]
                    a1 = mem64[s_np + defs.AstNode.len]
                    invoke sys.out_bytes
                    invoke sys.out_nl
                elseif kind == defs.NK_EMIT_DECL then
                    a0 := s_cur
                    invoke shader_emit_decl
                elseif kind == defs.NK_SHADER_EMIT then
                    a0 := s_cur
                    invoke sh.emit_artifact
                elseif kind == defs.NK_REGION_ALIGN then
                    addr.near @a0, s_reg_align_sp
                    invoke sys.out_cstr
                    a0 = mem64[s_np + defs.AstNode.val]
                    invoke sys.out_u64
                    invoke sys.out_nl
                elseif kind == defs.NK_NAMESPACE then
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke region_p2
                elseif kind == defs.NK_CONST_IF then
                    body = mem64[s_np + defs.AstNode.val]
                    if body == 1 then
                        a0 = mem32[s_np + defs.AstNode.b]
                        invoke region_p2
                    elseif body == 2 then
                        a0 = mem32[s_np + defs.AstNode.c]
                        invoke region_p2
                    end
                end
                s_cur = mem32[s_np + defs.AstNode.next]
            end
        end
        ret
    end

contract region_decl
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
region_decl:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_reg @ abi.s0
        frame save abi.lr, abi.s0, align 16
            invoke parser.node_ptr
            s_reg := r0

            // Pass 1: emit 0-byte declarations (imports, consts, enums, structs, and function contracts) outside region
            a0 = mem32[s_reg + defs.AstNode.a]
            invoke region_p1

            // region <name>
            addr.near @a0, s_region_pfx
            invoke sys.out_cstr
            a0 = mem64[s_reg + defs.AstNode.ptr]
            a1 = mem64[s_reg + defs.AstNode.len]
            invoke sys.out_bytes
            invoke sys.out_nl

            // Pass 2: emit function bodies, raw asm, and emit directives inside region
            a0 = mem32[s_reg + defs.AstNode.a]
            invoke region_p2

            addr.near @a0, s_end_top
            invoke sys.out_cstr
            invoke sys.out_nl
        end
        ret
    end

// ---- String Literal Data Pool Emitter ----

// has_region_decl(head: arg0) -> 1 if module contains any NK_REGION_DECL, else 0
contract has_region_decl
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
has_region_decl:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let s_cur @ abi.s0, s_np @ abi.s1
        let kind @ abi.t0, taken @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_cur := a0
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_np := r0
                kind = mem32[s_np + defs.AstNode.kind]
                if kind == defs.NK_REGION_DECL then
                    r0 = 1
                    goto .done
                elseif kind == defs.NK_CONST_IF then
                    taken = mem64[s_np + defs.AstNode.val]
                    if taken == 1 then
                        a0 = mem32[s_np + defs.AstNode.b]
                        invoke has_region_decl
                        if r0 ~= 0 then
                            goto .done
                        end
                    elseif taken == 2 then
                        a0 = mem32[s_np + defs.AstNode.c]
                        invoke has_region_decl
                        if r0 ~= 0 then
                            goto .done
                        end
                    end
                end
                s_cur = mem32[s_np + defs.AstNode.next]
            end
            r0 = 0
        .done:
        end
        ret
    end

// ast_calls_wide(node_id: arg0, want_mask: arg1, state) -> ret0 = bitmask of callee flags found (subset of want_mask)
contract ast_calls_wide
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
ast_calls_wide:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_np @ abi.s0, s_cur @ abi.s1, s_mask @ abi.s2, s_acc @ abi.s3
        let kind @ abi.t0, tmp @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            if a0 == 0 then
                r0 = 0
                goto .done
            end
            if a1 == 0 then
                r0 = 0
                goto .done
            end
            s_mask := a1
            s_acc = 0
            invoke parser.node_ptr
            s_np := r0
            kind = mem32[s_np + defs.AstNode.kind]

            if kind == defs.NK_CALL then
                tmp = mem32[s_np + defs.AstNode.flags]
                movi @a0, defs.NFLG_INDIRECT_CALL
                tmp &= a0
                if tmp ~= 0 then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_mask
                    invoke ast_calls_wide
                    s_acc |= r0
                    if s_acc == s_mask then
                        r0 := s_acc
                        goto .done
                    end
                end
                a0 = mem32[s_np + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sema.sym_ptr
                    tmp = mem32[r0 + defs.Sym.flags]
                    tmp &= s_mask
                    s_acc |= tmp
                    if s_acc == s_mask then
                        r0 := s_acc
                        goto .done
                    end
                end
                s_cur = mem32[s_np + defs.AstNode.b]
                while s_cur ~= 0 do
                    a0 := s_cur
                    a1 := s_mask
                    a1 ^= s_acc
                    invoke ast_calls_wide
                    s_acc |= r0
                    if s_acc == s_mask then
                        r0 := s_acc
                        goto .done
                    end
                    a0 := s_cur
                    invoke parser.node_ptr
                    s_cur = mem32[r0 + defs.AstNode.next]
                end
                r0 := s_acc
                goto .done
            end

            if kind == defs.NK_ASM_PORTABLE then
                s_cur = mem32[s_np + defs.AstNode.a]
                while s_cur ~= 0 do
                    a0 := s_cur
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.a]
                    a1 := s_mask
                    a1 ^= s_acc
                    invoke ast_calls_wide
                    s_acc |= r0
                    if s_acc == s_mask then
                        r0 := s_acc
                        goto .done
                    end
                    a0 := s_cur
                    invoke parser.node_ptr
                    s_cur = mem32[r0 + defs.AstNode.next]
                end
                r0 := s_acc
                goto .done
            end

            if kind == defs.NK_BLOCK then
                s_cur = mem32[s_np + defs.AstNode.a]
                while s_cur ~= 0 do
                    a0 := s_cur
                    a1 := s_mask
                    a1 ^= s_acc
                    invoke ast_calls_wide
                    s_acc |= r0
                    if s_acc == s_mask then
                        r0 := s_acc
                        goto .done
                    end
                    a0 := s_cur
                    invoke parser.node_ptr
                    s_cur = mem32[r0 + defs.AstNode.next]
                end
                r0 := s_acc
                goto .done
            end

            if kind == defs.NK_CONST_FOR then
                s_cur = mem32[s_np + defs.AstNode.d]
                while s_cur ~= 0 do
                    a0 := s_cur
                    a1 := s_mask
                    a1 ^= s_acc
                    invoke ast_calls_wide
                    s_acc |= r0
                    if s_acc == s_mask then
                        r0 := s_acc
                        goto .done
                    end
                    a0 := s_cur
                    invoke parser.node_ptr
                    s_cur = mem32[r0 + defs.AstNode.next]
                end
                r0 := s_acc
                goto .done
            end

            if kind == defs.NK_CONST_IF then
                tmp = mem64[s_np + defs.AstNode.val]
                if tmp == 1 then
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 := s_mask
                    invoke ast_calls_wide
                elseif tmp == 2 then
                    a0 = mem32[s_np + defs.AstNode.c]
                    a1 := s_mask
                    invoke ast_calls_wide
                else
                    r0 = 0
                end
                goto .done
            end

            if kind == defs.NK_RECORD_LIT then
                s_cur = mem32[s_np + defs.AstNode.a]
                while s_cur ~= 0 do
                    a0 := s_cur
                    a1 := s_mask
                    a1 ^= s_acc
                    invoke ast_calls_wide
                    s_acc |= r0
                    if s_acc == s_mask then
                        r0 := s_acc
                        goto .done
                    end
                    a0 := s_cur
                    invoke parser.node_ptr
                    s_cur = mem32[r0 + defs.AstNode.next]
                end
                r0 := s_acc
                goto .done
            end

            if kind == defs.NK_MATCH then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                s_acc |= r0
                if s_acc == s_mask then
                    r0 := s_acc
                    goto .done
                end
                s_cur = mem32[s_np + defs.AstNode.b]
                while s_cur ~= 0 do
                    a0 := s_cur
                    a1 := s_mask
                    a1 ^= s_acc
                    invoke ast_calls_wide
                    s_acc |= r0
                    if s_acc == s_mask then
                        r0 := s_acc
                        goto .done
                    end
                    a0 := s_cur
                    invoke parser.node_ptr
                    s_cur = mem32[r0 + defs.AstNode.next]
                end
                a0 = mem32[s_np + defs.AstNode.c]
                a1 := s_mask
                a1 ^= s_acc
                invoke ast_calls_wide
                r0 |= s_acc
                goto .done
            end

            // Nodes with child .a only: NK_DEFER, NK_EXPR_STMT, NK_UNARY, NK_CAST, NK_FIELD, NK_RECORD_FIELD
            if kind == defs.NK_DEFER then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                goto .done
            end
            if kind == defs.NK_EXPR_STMT then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                goto .done
            end
            if kind == defs.NK_UNARY then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                goto .done
            end
            if kind == defs.NK_CAST then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                goto .done
            end
            if kind == defs.NK_FIELD then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                goto .done
            end
            if kind == defs.NK_RECORD_FIELD then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                goto .done
            end

            // Nodes with child .b only: NK_LOCAL, NK_LOCAL2, NK_WHEN_ARM
            if kind == defs.NK_LOCAL then
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_mask
                invoke ast_calls_wide
                goto .done
            end
            if kind == defs.NK_LOCAL2 then
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_mask
                invoke ast_calls_wide
                goto .done
            end
            if kind == defs.NK_WHEN_ARM then
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_mask
                invoke ast_calls_wide
                goto .done
            end

            // Nodes with .a and .b: NK_ASSIGN, NK_WHILE, NK_RETURN, NK_BINARY, NK_INDEX
            if kind == defs.NK_ASSIGN then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                s_acc |= r0
                if s_acc == s_mask then
                    r0 := s_acc
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_mask
                a1 ^= s_acc
                invoke ast_calls_wide
                r0 |= s_acc
                goto .done
            end
            if kind == defs.NK_WHILE then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                s_acc |= r0
                if s_acc == s_mask then
                    r0 := s_acc
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_mask
                a1 ^= s_acc
                invoke ast_calls_wide
                r0 |= s_acc
                goto .done
            end
            if kind == defs.NK_RETURN then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                s_acc |= r0
                if s_acc == s_mask then
                    r0 := s_acc
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_mask
                a1 ^= s_acc
                invoke ast_calls_wide
                r0 |= s_acc
                goto .done
            end
            if kind == defs.NK_BINARY then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                s_acc |= r0
                if s_acc == s_mask then
                    r0 := s_acc
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_mask
                a1 ^= s_acc
                invoke ast_calls_wide
                r0 |= s_acc
                goto .done
            end
            if kind == defs.NK_INDEX then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                s_acc |= r0
                if s_acc == s_mask then
                    r0 := s_acc
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_mask
                a1 ^= s_acc
                invoke ast_calls_wide
                r0 |= s_acc
                goto .done
            end

            // Nodes with .a, .b, and .c: NK_IF, NK_FOR_RANGE
            if kind == defs.NK_IF then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                s_acc |= r0
                if s_acc == s_mask then
                    r0 := s_acc
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_mask
                a1 ^= s_acc
                invoke ast_calls_wide
                s_acc |= r0
                if s_acc == s_mask then
                    r0 := s_acc
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.c]
                a1 := s_mask
                a1 ^= s_acc
                invoke ast_calls_wide
                r0 |= s_acc
                goto .done
            end
            if kind == defs.NK_FOR_RANGE then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                s_acc |= r0
                if s_acc == s_mask then
                    r0 := s_acc
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_mask
                a1 ^= s_acc
                invoke ast_calls_wide
                s_acc |= r0
                if s_acc == s_mask then
                    r0 := s_acc
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.c]
                a1 := s_mask
                a1 ^= s_acc
                invoke ast_calls_wide
                r0 |= s_acc
                goto .done
            end

            r0 = 0
        .done:
        end
        ret
    end

// Fixed-point propagation of SFLG_WIDE_CLOBBERS, SFLG_FP_CLOBBERS, SFLG_PIN_READ, SFLG_PIN_WRITE in 1 AST pass
contract compute_wide_clobbers
    inputs    state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
compute_wide_clobbers:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_id @ abi.s0, s_cnt @ abi.s1, s_chg @ abi.s2, s_sym @ abi.s3, s_body @ abi.s4
        let kind @ abi.t0, flg @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_cnt = mem64[state + defs.State.sym_cnt]
            s_chg = 1
            while s_chg ~= 0 do
                s_chg = 0
                s_id = 1
                while s_id <u s_cnt do
                    a0 := s_id
                    invoke sema.sym_ptr
                    s_sym := r0
                    kind = mem32[s_sym + defs.Sym.kind]
                    if kind == defs.SYMK_FUNC then
                        goto .check_fn
                    end
                    if kind == defs.SYMK_METHOD then
                        goto .check_fn
                    end
                    goto .next_sym

                .check_fn:
                    flg = mem32[s_sym + defs.Sym.flags]
                    kind := flg
                    kind &= defs.SFLG_HAS_CALLS
                    if kind == 0 then
                        goto .next_sym
                    end
                    a0 = mem32[s_sym + defs.Sym.node_id]
                    if a0 == 0 then
                        goto .next_sym
                    end
                    invoke parser.node_ptr
                    s_body = mem32[r0 + defs.AstNode.c]
                    if s_body == 0 then
                        goto .next_sym
                    end

                    movi @a1, defs.SFLG_WIDE_CLOBBERS | defs.SFLG_FP_CLOBBERS | defs.SFLG_PIN_READ | defs.SFLG_PIN_WRITE
                    flg = mem32[s_sym + defs.Sym.flags]
                    kind := flg
                    kind &= a1
                    a1 ^= kind
                    if a1 ~= 0 then
                        a0 := s_body
                        invoke ast_calls_wide
                        if r0 ~= 0 then
                            flg = mem32[s_sym + defs.Sym.flags]
                            flg |= r0
                            mem32[s_sym + defs.Sym.flags] = flg:32
                            s_chg = 1
                        end
                    end

                .next_sym:
                    s_id += 1
                end
            end
        end
        ret
    end

STR_CHUNK_MAX = 256

// Emit recorded dense-match jump tables in read-only data
contract emit_jump_tables
    inputs    state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_jump_tables:
    do
        let a0 @ abi.arg0, t0 @ abi.t0
        let s_cur @ abi.s0, s_i @ abi.s1, s_span @ abi.s2, s_ent @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_cur = mem64[state + defs.State.jt_head]
            if s_cur == 0 then
                goto .done
            end
            addr.near @a0, s_align4
            invoke sys.out_cstr
            while s_cur ~= 0 do
                a0 = mem64[s_cur + JtDesc.fn_sym_id]
                invoke sym_name
                addr.near @a0, s_jt_mid
                invoke sys.out_cstr
                a0 = mem64[s_cur + JtDesc.jt_id]
                invoke sys.out_u64
                addr.near @a0, s_colon_nl
                invoke sys.out_cstr

                s_span = mem64[s_cur + JtDesc.span]
                s_ent = mem64[s_cur + JtDesc.entries]
                s_i = 0
                while s_i <u s_span do
                    addr.near @a0, s_jt_dword
                    invoke sys.out_cstr
                    a0 = mem64[s_ent + s_i * 8]
                    invoke sys.out_u64
                    addr.near @a0, s_jt_minus
                    invoke sys.out_cstr
                    a0 = mem64[s_cur + JtDesc.fn_sym_id]
                    invoke sym_name
                    addr.near @a0, s_jt_mid
                    invoke sys.out_cstr
                    a0 = mem64[s_cur + JtDesc.jt_id]
                    invoke sys.out_u64
                    invoke sys.out_nl
                    s_i += 1
                end
                s_cur = mem64[s_cur + JtDesc.next]
            end
            invoke sys.out_nl
            t0 = 0
            mem64[state + defs.State.jt_head] = t0
            mem64[state + defs.State.jt_tail] = t0
        .done:
        end
        ret
    end

contract strings
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
strings:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let s_id @ abi.s0, s_cnt @ abi.s1, s_ptr @ abi.s2, s_len @ abi.s3, s_i @ abi.s4
		let cbyte @ abi.t0, nxt @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(wrap: u64, run_end: u64), align 16
			mem64[stack + frame.wrap] = a0
			s_cnt = mem64[state + defs.State.node_cnt]
			s_id = 1
			while s_id <u s_cnt do
				a0 := s_id
				invoke parser.node_ptr
				cbyte = mem32[r0 + defs.AstNode.kind]
				if cbyte == defs.NK_STR_LIT then
					nxt = mem32[r0 + defs.AstNode.type_id]
					if nxt ~= 0 then
						s_ptr = mem64[r0 + defs.AstNode.ptr]
						s_len = mem64[r0 + defs.AstNode.len]

						cbyte = mem64[stack + frame.wrap]
						if cbyte == 1 then
							addr.near @a0, s_region_rodata
							invoke sys.out_cstr
							cbyte = 2
							mem64[stack + frame.wrap] = cbyte
						end

						addr.near @a0, s_hstr_lbl
						invoke sys.out_cstr
						a0 := s_id
						invoke sys.out_u64
						addr.near @a0, s_hstr_byte
						invoke sys.out_cstr

						s_i = 0
						while s_i <u s_len do
							// Emit printable ASCII runs as quoted "..." byte literals (split on '"', '\', <32, >=127)
							a1 := s_i
							a2 := s_i
							a2 += STR_CHUNK_MAX
							if a2 >u s_len then
								a2 := s_len
							end
							while a1 <u a2 do
								cbyte = mem8[s_ptr + a1]
								if cbyte <u 32 then
									break
								end
								if cbyte >=u 127 then
									break
								end
								if cbyte == 34 then // '"'
									break
								end
								if cbyte == 92 then // '\'
									break
								end
								a1 += 1
							end
							if a1 >u s_i then
								mem64[stack + frame.run_end] = a1
								a0 = 34 // '"'
								invoke sys.out_ch
								a0 := s_ptr
								a0 += s_i
								a1 = mem64[stack + frame.run_end]
								a1 -= s_i
								invoke sys.out_bytes
								addr.near @a0, s_quote_comma
								invoke sys.out_cstr
								s_i = mem64[stack + frame.run_end]
							else
								cbyte = mem8[s_ptr + s_i]
								if cbyte == 92 then // '\'
									s_i += 1
									if s_i <u s_len then
										nxt = mem8[s_ptr + s_i]
										if nxt == 110 then // 'n'
											cbyte = 10
										elseif nxt == 114 then // 'r'
											cbyte = 13
										elseif nxt == 116 then // 't'
											cbyte = 9
										elseif nxt == 48 then // '0'
											cbyte = 0
										else
											cbyte := nxt
										end
									end
								end
								a0 := cbyte
								invoke sys.out_u64
								addr.near @a0, s_comma_sp
								invoke sys.out_cstr
								s_i += 1
							end
						end
						addr.near @a0, s_zero_nl
						invoke sys.out_cstr
					end
				end
				s_id += 1
			end
			cbyte = mem64[stack + frame.wrap]
			if cbyte == 2 then
				addr.near @a0, s_end_top
				invoke sys.out_cstr
			end
		end
		ret
	end

// ---- Exported Entry Point: emit.module(root_node) -> ok ----

contract top_list
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
top_list:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_cur @ abi.s0, s_np @ abi.s1, s_sym @ abi.s2
        let kind @ abi.t0, body @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_cur := a0
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_np := r0
                kind = mem32[s_np + defs.AstNode.kind]

                if kind == defs.NK_IMPORT_DECL then
                    a0 := s_cur
                    invoke import_decl
                elseif kind == defs.NK_MOD_VERSION then
                    s_sym = mem64[s_np + defs.AstNode.val]
                    addr.near @a0, s_mod_ver_pfx
                    invoke sys.out_cstr
                    a0 := s_sym
                    a0 >>= 32
                    a0 &= 0xffff
                    invoke sys.out_u64
                    addr.near @a0, s_comma_sp
                    invoke sys.out_cstr
                    a0 := s_sym
                    a0 >>= 16
                    a0 &= 0xffff
                    invoke sys.out_u64
                    addr.near @a0, s_comma_sp
                    invoke sys.out_cstr
                    a0 := s_sym
                    a0 &= 0xffff
                    invoke sys.out_u64
                    invoke sys.out_nl
                elseif kind == defs.NK_EMIT_DECL then
                    a0 := s_cur
                    invoke shader_emit_decl
                elseif kind == defs.NK_SHADER_DECL then
                    a0 := s_cur
                    invoke sh.emit_decl
                elseif kind == defs.NK_SHADER_EMIT then
                    a0 := s_cur
                    invoke sh.emit_artifact
                elseif kind == defs.NK_REGION_ALIGN then
                    addr.near @a0, s_reg_align_sp
                    invoke sys.out_cstr
                    a0 = mem64[s_np + defs.AstNode.val]
                    invoke sys.out_u64
                    invoke sys.out_nl
                elseif kind == defs.NK_REGION_DECL then
                    a0 := s_cur
                    invoke region_decl
                elseif kind == defs.NK_CONST_DECL then
                    a0 = mem32[s_np + defs.AstNode.d]
                    invoke sema.sym_ptr
                    s_sym := r0
                    a0 = mem32[s_np + defs.AstNode.d]
                    invoke sym_name
                    addr.near @a0, s_sp_eq_sp
                    invoke sys.out_cstr
                    a0 = mem32[s_sym + defs.Sym.type_id]
                    invoke sema.type_ptr
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    a0 = mem64[s_sym + defs.Sym.val]
                    if kind == defs.TY_INT then
                        invoke sys.out_i64
                    else
                        invoke sys.out_u64
                    end
                    invoke sys.out_nl
                elseif kind == defs.NK_ENUM_DECL then
                    a0 := s_cur
                    invoke enum_decl
                elseif kind == defs.NK_STRUCT_DECL then
                    a0 := s_cur
                    invoke struct_decl
                elseif kind == defs.NK_RAW_ASM then
                    a0 = mem64[s_np + defs.AstNode.ptr]
                    a1 = mem64[s_np + defs.AstNode.len]
                    invoke sys.out_bytes
                    invoke sys.out_nl
                elseif kind == defs.NK_FUNC_DECL then
                    body = mem32[s_np + defs.AstNode.c]
                    if body ~= 0 then
                        a0 := s_cur
                        invoke func
                    end
                elseif kind == defs.NK_NAMESPACE then
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke top_list
                elseif kind == defs.NK_CONST_IF then
                    body = mem64[s_np + defs.AstNode.val]
                    if body == 1 then
                        a0 = mem32[s_np + defs.AstNode.b]
                        invoke top_list
                    elseif body == 2 then
                        a0 = mem32[s_np + defs.AstNode.c]
                        invoke top_list
                    end
                end

                s_cur = mem32[s_np + defs.AstNode.next]
            end
        end
        ret
    end

// ---- Structured Provenance Block Emission (Issue #91) ----

contract prov_hex32
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
prov_hex32:
	do
		let a0 @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1
		let s_p @ abi.s0, s_i @ abi.s1, s_tbl @ abi.s2, s_b @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_p := a0
			s_i = 0
			if s_p == 0 then
				while s_i <u 64 do
					a0 = '0'
					invoke sys.out_ch
					s_i += 1
				end
				goto .ret
			end
			addr.near @s_tbl, s_prov_hex
			while s_i <u 32 do
				s_b = mem8[s_p + s_i]
				t0 := s_b
				t0 >>= 4
				t0 &= 15
				a0 = mem8[s_tbl + t0]
				invoke sys.out_ch
				t1 := s_b
				t1 &= 15
				a0 = mem8[s_tbl + t1]
				invoke sys.out_ch
				s_i += 1
			end
		.ret:
		end
		ret
	end

contract prov_slice_gt
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
align 4
prov_slice_gt:
	do
		let p1 @ abi.arg0, l1 @ abi.arg1, p2 @ abi.arg2, l2 @ abi.arg3
		let idx @ abi.arg4, min_l @ abi.arg5, ch1 @ abi.t0, ch2 @ abi.t1
		let r0 @ abi.ret0
		min_l := l1
		if l2 <u min_l then
			min_l := l2
		end
		idx = 0
		while idx <u min_l do
			ch1 = mem8[p1 + idx]
			ch2 = mem8[p2 + idx]
			if ch1 ~= ch2 then
				if ch1 >u ch2 then
					r0 = 1
					ret
				end
				r0 = 0
				ret
			end
			idx += 1
		end
		if l1 >u l2 then
			r0 = 1
			ret
		end
		r0 = 0
		ret
	end

contract prov_prefix_dir_match
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
align 4
prov_prefix_dir_match:
	do
		let p @ abi.arg0, plen @ abi.arg1, d @ abi.arg2, dlen @ abi.arg3
		let idx @ abi.arg4, ch1 @ abi.t0, ch2 @ abi.t1, r0 @ abi.ret0
		if d == 0 then
			r0 = 0
			ret
		end
		if dlen == 0 then
			r0 = 0
			ret
		end
		if dlen == 1 then
			ch1 = mem8[d]
			if ch1 == '.' then
				r0 = 0
				ret
			end
			if ch1 == '/' then
				r0 = 0
				ret
			end
		end
		if plen <=u dlen then
			r0 = 0
			ret
		end
		ch1 = mem8[p + dlen]
		if ch1 ~= '/' then
			r0 = 0
			ret
		end
		idx = 0
		while idx <u dlen do
			ch1 = mem8[p + idx]
			ch2 = mem8[d + idx]
			if ch1 ~= ch2 then
				r0 = 0
				ret
			end
			idx += 1
		end
		r0 = 1
		ret
	end

contract prov_canon_path
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
// prov_canon_path(raw_cstr, std_dir, std_len, root_dir, root_dlen, scratch_8k) -> (out_ptr, out_len)
prov_canon_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let s_nbuf @ abi.s0, s_nlen @ abi.s1, s_src @ abi.s2, s_len @ abi.s3, s_i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(std_dir: u64, std_len: u64, root_dir: u64, root_dlen: u64, scratch: u64, add_std: u64), align 16
			mem64[stack + frame.std_dir] = a1
			mem64[stack + frame.std_len] = a2
			mem64[stack + frame.root_dir] = a3
			mem64[stack + frame.root_dlen] = a4
			mem64[stack + frame.scratch] = a5
			t0 = 0
			mem64[stack + frame.add_std] = t0

			s_nbuf := a5
			a1 := a0
			a0 := s_nbuf
			invoke interop.normalize_path
			s_nlen := r0

			// 1a. Under std_dir -> "std/<rel>"
			a0 := s_nbuf
			a1 := s_nlen
			a2 = mem64[stack + frame.std_dir]
			a3 = mem64[stack + frame.std_len]
			invoke prov_prefix_dir_match
			if r0 ~= 0 then
				t0 = mem64[stack + frame.std_len]
				t0 += 1
				s_src := s_nbuf
				s_src += t0
				s_len := s_nlen
				s_len -= t0
				t1 = 1
				mem64[stack + frame.add_std] = t1
				goto .copy_out
			end

			// 1b. Already starts with "std/"
			if s_nlen >=u 4 then
				t0 = mem8[s_nbuf]
				if t0 == 's' then
					t0 = mem8[s_nbuf + 1]
					if t0 == 't' then
						t0 = mem8[s_nbuf + 2]
						if t0 == 'd' then
							t0 = mem8[s_nbuf + 3]
							if t0 == '/' then
								s_src := s_nbuf
								s_len := s_nlen
								goto .copy_out
							end
						end
					end
				end
			end

			// 2. Under root file's directory -> "<rel>"
			a0 := s_nbuf
			a1 := s_nlen
			a2 = mem64[stack + frame.root_dir]
			a3 = mem64[stack + frame.root_dlen]
			invoke prov_prefix_dir_match
			if r0 ~= 0 then
				t0 = mem64[stack + frame.root_dlen]
				t0 += 1
				s_src := s_nbuf
				s_src += t0
				s_len := s_nlen
				s_len -= t0
				goto .copy_out
			end

			// 3. Under an explicit -I/--include directory -> "<rel>"
			s_i = 0
		.inc_loop:
			t0 = mem64[state + defs.State.inc_len]
			if s_i >=u t0 then
				goto .fallback
			end
			t0 = mem64[state + defs.State.inc_dirs]
			if t0 == 0 then
				goto .fallback
			end
			t1 := s_i
			t1 <<= 3
			a1 = mem64[t0 + t1]
			if a1 ~= 0 then
				a0 = mem64[stack + frame.scratch]
				movi @t0, 4096
				a0 += t0
				invoke interop.normalize_path
				s_len := r0
				a0 := s_nbuf
				a1 := s_nlen
				a2 = mem64[stack + frame.scratch]
				movi @t0, 4096
				a2 += t0
				a3 := s_len
				invoke prov_prefix_dir_match
				if r0 ~= 0 then
					t0 := s_len
					t0 += 1
					s_src := s_nbuf
					s_src += t0
					s_len := s_nlen
					s_len -= t0
					goto .copy_out
				end
			end
			s_i += 1
			goto .inc_loop

			// 4. Fallback: guarantee zero leading '/' and zero '..'
		.fallback:
			t0 = mem8[s_nbuf]
			if t0 == '/' then
				// 4a. Contains "/std/" (e.g. resolved via ancestor search without -S)
				s_i = 0
			.scan_std_loop:
				t0 := s_i
				t0 += 5
				if t0 >u s_nlen then
					goto .scan_std_done
				end
				t1 := s_nbuf
				t1 += s_i
				t0 = mem8[t1]
				if t0 == '/' then
					t0 = mem8[t1 + 1]
					if t0 == 's' then
						t0 = mem8[t1 + 2]
						if t0 == 't' then
							t0 = mem8[t1 + 3]
							if t0 == 'd' then
								t0 = mem8[t1 + 4]
								if t0 == '/' then
									t1 := s_i
									t1 += 1
									s_src := s_nbuf
									s_src += t1
									s_len := s_nlen
									s_len -= t1
									goto .copy_out
								end
							end
						end
					end
				end
				s_i += 1
				goto .scan_std_loop
			.scan_std_done:

				// 4b. Common directory prefix with absolute root_dir (depth > 0)
				a3 = mem64[stack + frame.root_dlen]
				if a3 >u 0 then
					a2 = mem64[stack + frame.root_dir]
					t0 = mem8[a2]
					if t0 == '/' then
						s_i = 0
						s_len = 0
						while s_i <u s_nlen do
							if s_i >=u a3 then
								break
							end
							t0 = mem8[s_nbuf + s_i]
							t1 = mem8[a2 + s_i]
							if t0 ~= t1 then
								break
							end
							if t0 == '/' then
								s_len := s_i
							end
							s_i += 1
						end
						if s_len >u 0 then
							t0 := s_len
							t0 += 1
							if t0 <u s_nlen then
								s_src := s_nbuf
								s_src += t0
								s_len := s_nlen
								s_len -= t0
								goto .copy_out
							end
						end
					end
				end

				// 4c. Basename after last '/'
				s_i := s_nlen
				while s_i >u 0 do
					s_i -= 1
					t0 = mem8[s_nbuf + s_i]
					if t0 == '/' then
						t0 := s_i
						t0 += 1
						if t0 <u s_nlen then
							s_src := s_nbuf
							s_src += t0
							s_len := s_nlen
							s_len -= t0
							goto .copy_out
						end
						break
					end
				end
				s_src := s_nbuf
				s_len := s_nlen
				goto .copy_out
			end

			// 4d. Relative path: strip any leading "../" or "./"
			s_i = 0
		.strip_rel:
			t0 := s_i
			t0 += 3
			if t0 <u s_nlen then
				t0 := s_nbuf
				t0 += s_i
				t1 = mem8[t0]
				if t1 == '.' then
					t1 = mem8[t0 + 1]
					if t1 == '.' then
						t1 = mem8[t0 + 2]
						if t1 == '/' then
							s_i += 3
							goto .strip_rel
						end
					end
				end
			end
			t0 := s_i
			t0 += 2
			if t0 <u s_nlen then
				t0 := s_nbuf
				t0 += s_i
				t1 = mem8[t0]
				if t1 == '.' then
					t1 = mem8[t0 + 1]
					if t1 == '/' then
						s_i += 2
						goto .strip_rel
					end
				end
			end
			s_src := s_nbuf
			s_src += s_i
			s_len := s_nlen
			s_len -= s_i

		.copy_out:
			t0 = mem64[stack + frame.add_std]
			a0 := s_len
			if t0 ~= 0 then
				a0 += 4
			end
			a0 += 1
			invoke sys.alloc
			s_i := r0
			a0 := s_i
			t0 = mem64[stack + frame.add_std]
			if t0 ~= 0 then
				addr.near @a1, s_prov_std_pfx
				a2 = 4
				invoke interop.copy_bytes
				a0 := r0
				s_len += 4
				a2 := s_len
				a2 -= 4
			else
				a2 := s_len
			end
			a1 := s_src
			invoke interop.copy_bytes
			t0 = 0
			mem8[r0] = t0
			r0 := s_i
			r1 := s_len
		end
		ret
	end

if_abi sysv_x64
	contract emit_provenance
		inputs    abi.arg0, state
		outputs   none
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, ymm0..ymm15, flags
		stack_net 0
	end
else
	contract emit_provenance
		inputs    abi.arg0, state
		outputs   none
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
		stack_net 0
	end
end
align 4
// emit_provenance(root_node: arg0) — emit deterministic zero-byte provenance trailer
emit_provenance:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let s_i @ abi.s0, s_j @ abi.s1, s_arr @ abi.s2, s_cnt @ abi.s3, s_cur @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ebuf: u8[512], tool_dig: u8[32], root_dig: u8[32], root_node: u64, std_buf: u64, std_len: u64, root_buf: u64, root_dlen: u64, scratch: u64), align 16
			mem64[stack + frame.root_node] = a0

			// Zero-initialize 32-byte digests (fallback = 64 zeros when readlink_exe == 0)
			t0 = 0
			addr_stack @a0, frame.tool_dig
			mem64[a0] = t0
			mem64[a0 + 8] = t0
			mem64[a0 + 16] = t0
			mem64[a0 + 24] = t0
			addr_stack @a0, frame.root_dig
			mem64[a0] = t0
			mem64[a0 + 8] = t0
			mem64[a0 + 16] = t0
			mem64[a0 + 24] = t0

			// Compute @hydro-tool BLAKE3 digest:
			// --reproducible: canonical cross-OS compiler identity digest ("hydro-tool:0.1.0:dev")
			// default: host hydro executable binary digest (required by sapphire status DEP0 check)
			t0 = mem64[state + defs.State.reproducible]
			if t0 ~= 0 then
				addr.near @a0, s_prov_canon_id
				a1 = 20
				addr_stack @a2, frame.tool_dig
				invoke sys.hash_blake3
			else
				addr_stack @a0, frame.ebuf
				a1 = 512
				invoke sys.readlink_exe
				if r0 ~= 0 then
					addr_stack @a0, frame.ebuf
					invoke sys.read_file
					if r0 ~= 0 then
						a0 := r0
						a1 := r1
						addr_stack @a2, frame.tool_dig
						invoke sys.hash_blake3
					end
				end
			end

			// Line 1: // @hydro-provenance v1
			addr.near @a0, s_prov_hdr
			invoke sys.out_cstr

			// Line 2: // @hydro-tool ver=M.m.p commit=dev blake3=<64hex> target=<abi>
			addr.near @a0, s_prov_tool
			invoke sys.out_cstr
			a0 = defs.HYDRO_VER_MAJOR
			invoke sys.out_u64
			a0 = '.'
			invoke sys.out_ch
			a0 = defs.HYDRO_VER_MINOR
			invoke sys.out_u64
			a0 = '.'
			invoke sys.out_ch
			a0 = defs.HYDRO_VER_PATCH
			invoke sys.out_u64
			addr.near @a0, s_prov_tool_mid
			invoke sys.out_cstr
			addr_stack @a0, frame.tool_dig
			invoke prov_hex32
			addr.near @a0, s_prov_target
			invoke sys.out_cstr
			t0 = mem64[state + defs.State.target_abi]
			match t0
			when defs.ABI_AAPCS64 then
				addr.near @a0, s_prov_aapcs64
			when defs.ABI_SYSV_X64 then
				addr.near @a0, s_prov_sysv_x64
			when defs.ABI_DARWIN_A64 then
				addr.near @a0, s_prov_darwin_a64
			when defs.ABI_WIN64_X64 then
				addr.near @a0, s_prov_win64_x64
			when defs.ABI_WIN64_A64 then
				addr.near @a0, s_prov_win64_a64
			when defs.ABI_DARWIN_X64 then
				addr.near @a0, s_prov_darwin_x64
			else
				addr.near @a0, s_prov_portable
			end
			invoke sys.out_cstr
			invoke sys.out_nl

			// Prepare normalized std_dir, root_dir, and 8 KiB path scratch in arena
			movi @a0, 4096
			invoke sys.alloc
			mem64[stack + frame.std_buf] = r0
			t0 = 0
			mem64[stack + frame.std_len] = t0
			a1 = mem64[state + defs.State.std_dir]
			if a1 ~= 0 then
				a0 = mem64[stack + frame.std_buf]
				invoke interop.normalize_path
				mem64[stack + frame.std_len] = r0
			end

			movi @a0, 4096
			invoke sys.alloc
			mem64[stack + frame.root_buf] = r0
			t0 = 0
			mem64[stack + frame.root_dlen] = t0
			a1 = mem64[state + defs.State.src_path]
			if a1 ~= 0 then
				a0 = mem64[stack + frame.root_buf]
				invoke interop.normalize_path
				s_i := r0
				s_cur = mem64[stack + frame.root_buf]
				while s_i >u 0 do
					s_i -= 1
					t0 = mem8[s_cur + s_i]
					if t0 == '/' then
						mem64[stack + frame.root_dlen] = s_i
						break
					end
				end
			end

			movi @a0, 8192
			invoke sys.alloc
			mem64[stack + frame.scratch] = r0

			// Hash root .hydro source bytes
			a0 = mem64[state + defs.State.src_ptr]
			a1 = mem64[state + defs.State.src_len]
			if a0 ~= 0 then
				addr_stack @a2, frame.root_dig
				invoke sys.hash_blake3
			end

			// Collect root .hydro + all mod_cache entries into ProvEntry[1 + mod_cache_cnt]
			s_cnt = mem64[state + defs.State.mod_cache_cnt]
			s_cnt += 1
			a0 := s_cnt
			a0 <<= 5
			invoke sys.alloc
			s_arr := r0

			// Entry 0: root .hydro file
			a0 = mem64[state + defs.State.src_path]
			a1 = mem64[stack + frame.std_buf]
			a2 = mem64[stack + frame.std_len]
			a3 = mem64[stack + frame.root_buf]
			a4 = mem64[stack + frame.root_dlen]
			a5 = mem64[stack + frame.scratch]
			invoke prov_canon_path
			mem64[s_arr + defs.ProvEntry.path_ptr] = r0
			mem32[s_arr + defs.ProvEntry.path_len] = r1:32
			t0 = defs.MOD_KIND_HYDRO
			mem32[s_arr + defs.ProvEntry.kind] = t0:32
			a0 = mem64[stack + frame.root_node]
			invoke parser.node_ptr
			t0 = mem64[r0 + defs.AstNode.val]
			mem64[s_arr + defs.ProvEntry.packed_ver] = t0
			addr_stack @t0, frame.root_dig
			mem64[s_arr + defs.ProvEntry.hash_ptr] = t0

			// Entries 1..mod_cache_cnt: transitive .hydro and .asm imports (skip shadow-only probes)
			s_cnt = 1
			s_i = 0
			s_j = mem64[state + defs.State.mod_cache_cnt]
			while s_i <u s_j do
				t0 := s_i
				t0 <<= 6
				s_cur = mem64[state + defs.State.mod_cache]
				s_cur += t0
				t1 = mem64[s_cur + defs.ModCacheEntry.hash_ptr]
				if t1 == 0 then
					s_i += 1
					continue
				end
				a0 = mem64[s_cur + defs.ModCacheEntry.path_ptr]
				a1 = mem64[stack + frame.std_buf]
				a2 = mem64[stack + frame.std_len]
				a3 = mem64[stack + frame.root_buf]
				a4 = mem64[stack + frame.root_dlen]
				a5 = mem64[stack + frame.scratch]
				invoke prov_canon_path
				t0 := s_cnt
				t0 <<= 5
				t0 += s_arr
				mem64[t0 + defs.ProvEntry.path_ptr] = r0
				mem32[t0 + defs.ProvEntry.path_len] = r1:32
				t1 = mem64[s_cur + defs.ModCacheEntry.kind]
				mem32[t0 + defs.ProvEntry.kind] = t1:32
				t1 = mem64[s_cur + defs.ModCacheEntry.packed_ver]
				mem64[t0 + defs.ProvEntry.packed_ver] = t1
				t1 = mem64[s_cur + defs.ModCacheEntry.hash_ptr]
				mem64[t0 + defs.ProvEntry.hash_ptr] = t1
				s_cnt += 1
				s_i += 1
			end

			// Insertion-sort ProvEntry[0..s_cnt-1] ascending by ASCII path
			s_i = 1
			while s_i <u s_cnt do
				s_j := s_i
				while s_j >u 0 do
					t0 := s_j
					t0 -= 1
					t0 <<= 5
					t0 += s_arr
					s_cur := t0
					s_cur += 32
					a0 = mem64[t0 + defs.ProvEntry.path_ptr]
					a1:32 = mem32[t0 + defs.ProvEntry.path_len]
					a2 = mem64[s_cur + defs.ProvEntry.path_ptr]
					a3:32 = mem32[s_cur + defs.ProvEntry.path_len]
					invoke prov_slice_gt
					if r0 == 0 then
						break
					end
					// Swap 32-byte entries at (s_cur - 32) and s_cur
					a0 := s_cur
					a0 -= 32
					t0 = mem64[a0]
					t1 = mem64[s_cur]
					mem64[a0] = t1
					mem64[s_cur] = t0
					t0 = mem64[a0 + 8]
					t1 = mem64[s_cur + 8]
					mem64[a0 + 8] = t1
					mem64[s_cur + 8] = t0
					t0 = mem64[a0 + 16]
					t1 = mem64[s_cur + 16]
					mem64[a0 + 16] = t1
					mem64[s_cur + 16] = t0
					t0 = mem64[a0 + 24]
					t1 = mem64[s_cur + 24]
					mem64[a0 + 24] = t1
					mem64[s_cur + 24] = t0
					s_j -= 1
				end
				s_i += 1
			end

			// Emit deduplicated @hydro-input lines
			s_i = 0
			while s_i <u s_cnt do
				t0 := s_i
				t0 <<= 5
				s_cur := s_arr
				s_cur += t0
				if s_i >u 0 then
					t1 := s_cur
					t1 -= 32
					a0 = mem64[t1 + defs.ProvEntry.path_ptr]
					a1:32 = mem32[t1 + defs.ProvEntry.path_len]
					a2 = mem64[s_cur + defs.ProvEntry.path_ptr]
					a3:32 = mem32[s_cur + defs.ProvEntry.path_len]
					invoke sys.streq_slice
					if r0 ~= 0 then
						s_i += 1
						continue
					end
				end

				addr.near @a0, s_prov_input
				invoke sys.out_cstr
				t0:32 = mem32[s_cur + defs.ProvEntry.kind]
				if t0 == defs.MOD_KIND_HYDRO then
					addr.near @a0, s_prov_hydro
				else
					addr.near @a0, s_prov_asm
				end
				invoke sys.out_cstr
				addr.near @a0, s_prov_path
				invoke sys.out_cstr
				a0 = mem64[s_cur + defs.ProvEntry.path_ptr]
				a1:32 = mem32[s_cur + defs.ProvEntry.path_len]
				invoke sys.out_bytes
				addr.near @a0, s_prov_ver
				invoke sys.out_cstr
				s_j = mem64[s_cur + defs.ProvEntry.packed_ver]
				a0 := s_j
				a0 >>= 32
				a0 &= 0xffff
				invoke sys.out_u64
				a0 = '.'
				invoke sys.out_ch
				a0 := s_j
				a0 >>= 16
				a0 &= 0xffff
				invoke sys.out_u64
				a0 = '.'
				invoke sys.out_ch
				a0 := s_j
				a0 &= 0xffff
				invoke sys.out_u64
				addr.near @a0, s_prov_blake3
				invoke sys.out_cstr
				a0 = mem64[s_cur + defs.ProvEntry.hash_ptr]
				invoke prov_hex32
				invoke sys.out_nl
				s_i += 1
			end

			// Footer line: // @hydro-provenance-end
			addr.near @a0, s_prov_end
			invoke sys.out_cstr
		end
		ret
	end

// ---- Dead-Import Pruning (issue #214) ----
// Emits only `import "..." as <alias>` lines whose alias appears as `<alias>.` in the emitted `.asm`
// (outside comments/strings). Type-only/const-only imports that folded away at Hydro compile time
// remain in provenance (`// @hydro-input`) but do not produce a dead `import` line.

contract _di_word_start
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_net 0
end
align 4
_di_word_start:
    do
        let chr @ abi.arg0, res @ abi.ret0
        if chr >=u 97 then
            if chr <=u 122 then
                res = 1
                ret
            end
        end
        if chr >=u 65 then
            if chr <=u 90 then
                res = 1
                ret
            end
        end
        if chr == 95 then
            res = 1
        else
            res = 0
        end
        ret
    end

contract _di_word_cont
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_net 0
end
align 4
_di_word_cont:
    do
        let chr @ abi.arg0, res @ abi.ret0
        if chr >=u 48 then
            if chr <=u 57 then
                res = 1
                ret
            end
        end
        if chr >=u 97 then
            if chr <=u 122 then
                res = 1
                ret
            end
        end
        if chr >=u 65 then
            if chr <=u 90 then
                res = 1
                ret
            end
        end
        if chr == 95 then
            res = 1
        else
            res = 0
        end
        ret
    end

// _di_scan_alias(buf, len, alias_ptr, alias_len, skip_s, skip_e) -> ret0=1 if `<alias>.` appears outside skipped line/comments/strings
contract _di_scan_alias
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
align 4
_di_scan_alias:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0
        let s_buf @ abi.s0, s_len @ abi.s1, s_ap @ abi.s2, s_an @ abi.s3, s_pos @ abi.s4
        let t0 @ abi.t0, t1 @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(skip_s: u64, skip_e: u64, in_bc: u64, wstart: u64, wlen: u64), align 16
            s_buf := a0
            s_len := a1
            s_ap := a2
            s_an := a3
            mem64[stack + frame.skip_s] = a4
            mem64[stack + frame.skip_e] = a5
            s_pos = 0
            t0 = 0
            mem64[stack + frame.in_bc] = t0
            while s_pos <u s_len do
                t0 = mem64[stack + frame.skip_s]
                if s_pos == t0 then
                    t0 = mem64[stack + frame.skip_e]
                    s_pos := t0
                    continue
                end
                t0 = mem8[s_buf + s_pos]
                if t0 == 10 then
                    s_pos += 1
                    continue
                end
                t1 = mem64[stack + frame.in_bc]
                if t1 ~= 0 then
                    if t0 == 42 then
                        t1 := s_pos
                        t1 += 1
                        if t1 <u s_len then
                            t1 = mem8[s_buf + t1]
                            if t1 == 47 then
                                t0 = 0
                                mem64[stack + frame.in_bc] = t0
                                s_pos += 2
                                continue
                            end
                        end
                    end
                    s_pos += 1
                    continue
                end
                if t0 == 47 then
                    t1 := s_pos
                    t1 += 1
                    if t1 <u s_len then
                        t1 = mem8[s_buf + t1]
                        if t1 == 47 then
                            while s_pos <u s_len do
                                t0 = mem8[s_buf + s_pos]
                                if t0 == 10 then
                                    break
                                end
                                s_pos += 1
                            end
                            continue
                        elseif t1 == 42 then
                            t0 = 1
                            mem64[stack + frame.in_bc] = t0
                            s_pos += 2
                            continue
                        end
                    end
                end
                if t0 == 34 then
                    s_pos += 1
                    while s_pos <u s_len do
                        t0 = mem8[s_buf + s_pos]
                        if t0 == 92 then
                            s_pos += 2
                            continue
                        end
                        s_pos += 1
                        if t0 == 34 then
                            break
                        end
                    end
                    continue
                end
                if t0 == 39 then
                    s_pos += 1
                    while s_pos <u s_len do
                        t0 = mem8[s_buf + s_pos]
                        if t0 == 92 then
                            s_pos += 2
                            continue
                        end
                        s_pos += 1
                        if t0 == 39 then
                            break
                        end
                    end
                    continue
                end
                a0 = t0
                invoke _di_word_start
                if r0 ~= 0 then
                    mem64[stack + frame.wstart] = s_pos
                    s_pos += 1
                    while s_pos <u s_len do
                        t0 = mem8[s_buf + s_pos]
                        a0 = t0
                        invoke _di_word_cont
                        if r0 == 0 then
                            break
                        end
                        s_pos += 1
                    end
                    t0 = s_pos
                    t1 = mem64[stack + frame.wstart]
                    t0 -= t1
                    mem64[stack + frame.wlen] = t0
                    if t0 == s_an then
                        if s_pos <u s_len then
                            t0 = mem8[s_buf + s_pos]
                            if t0 == 46 then
                                // Reject middle segments of dotted paths like `foo.S.SIZE`
                                t1 = mem64[stack + frame.wstart]
                                if t1 >u 0 then
                                    t1 -= 1
                                    t0 = mem8[s_buf + t1]
                                    if t0 == 46 then
                                        continue
                                    end
                                end
                                t1 = 0
                                while t1 <u s_an do
                                    t0 = mem64[stack + frame.wstart]
                                    t0 += t1
                                    t0 = mem8[s_buf + t0]
                                    a0 := s_ap
                                    a0 += t1
                                    a0 = mem8[a0]
                                    if t0 ~= a0 then
                                        break
                                    end
                                    t1 += 1
                                end
                                if t1 == s_an then
                                    r0 = 1
                                    goto .dsa_done
                                end
                            end
                        end
                    end
                    continue
                end
                s_pos += 1
            end
            r0 = 0
        .dsa_done:
        end
        ret
    end

contract prune_dead_imports
    inputs    state
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
align 4
prune_dead_imports:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0
        let s_buf @ abi.s0, s_len @ abi.s1, s_ls @ abi.s2, s_wp @ abi.s3, s_rp @ abi.s4
        let t0 @ abi.t0, t1 @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(line_next: u64, line_len: u64, is_imp: u64, alias_s: u64, alias_n: u64, pos: u64), align 16
            s_buf = mem64[state + defs.State.out_buf]
            s_len = mem64[state + defs.State.out_len]
            s_ls = 0
            s_wp = 0
            while s_ls <u s_len do
                s_rp := s_ls
                while s_rp <u s_len do
                    t0 = mem8[s_buf + s_rp]
                    if t0 == 10 then
                        s_rp += 1
                        break
                    end
                    s_rp += 1
                end
                mem64[stack + frame.line_next] = s_rp
                t0 = s_rp
                t0 -= s_ls
                mem64[stack + frame.line_len] = t0
                t1 = 0
                mem64[stack + frame.is_imp] = t1
                mem64[stack + frame.alias_n] = t1
                if t0 >=u 10 then
                    a0 := s_buf
                    a0 += s_ls
                    t0 = mem8[a0]
                    if t0 == 105 then // 'i'
                        t0 = mem8[a0 + 1]
                        if t0 == 109 then // 'm'
                            t0 = mem8[a0 + 2]
                            if t0 == 112 then // 'p'
                                t0 = mem8[a0 + 3]
                                if t0 == 111 then // 'o'
                                    t0 = mem8[a0 + 4]
                                    if t0 == 114 then // 'r'
                                        t0 = mem8[a0 + 5]
                                        if t0 == 116 then // 't'
                                            t0 = mem8[a0 + 6]
                                            if t0 == 32 then // ' '
                                                t0 = mem8[a0 + 7]
                                                if t0 == 34 then // '"'
                                                    // scan path to closing quote (absolute index in t0)
                                                    t0 = s_ls
                                                    t0 += 8
                                                    while t0 <u s_rp do
                                                        a1 := s_buf
                                                        a1 += t0
                                                        a1 = mem8[a1]
                                                        if a1 == 34 then
                                                            break
                                                        end
                                                        t0 += 1
                                                    end
                                                    mem64[stack + frame.pos] = t0
                                                    // closing quote at t0; require `" as <alias>`
                                                    a2 = t0
                                                    a2 += 5
                                                    if a2 <u s_rp then
                                                        a1 := s_buf
                                                        a1 += t0
                                                        t1 = mem8[a1]
                                                        if t1 == 34 then
                                                            t1 = mem8[a1 + 1]
                                                            if t1 == 32 then
                                                                t1 = mem8[a1 + 2]
                                                                if t1 == 97 then // 'a'
                                                                    t1 = mem8[a1 + 3]
                                                                    if t1 == 115 then // 's'
                                                                        t1 = mem8[a1 + 4]
                                                                        if t1 == 32 then
                                                                            t1 = mem64[stack + frame.pos]
                                                                            t1 += 5
                                                                            mem64[stack + frame.alias_s] = t1
                                                                            t0 = t1
                                                                            a2 = 0
                                                                            while t0 <u s_rp do
                                                                                a3 := s_buf
                                                                                a3 += t0
                                                                                a3 = mem8[a3]
                                                                                if a3 == 32 then
                                                                                    break
                                                                                elseif a3 == 9 then
                                                                                    break
                                                                                elseif a3 == 10 then
                                                                                    break
                                                                                end
                                                                                a2 += 1
                                                                                t0 += 1
                                                                            end
                                                                            mem64[stack + frame.alias_n] = a2
                                                                            if a2 ~= 0 then
                                                                                t0 = 1
                                                                                mem64[stack + frame.is_imp] = t0
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                t0 = mem64[stack + frame.is_imp]
                if t0 ~= 0 then
                    a0 = s_buf
                    a1 = s_len
                    a2 = mem64[stack + frame.alias_s]
                    a2 += s_buf
                    a3 = mem64[stack + frame.alias_n]
                    a4 = s_wp
                    a5 = mem64[stack + frame.line_next]
                    invoke _di_scan_alias
                    if r0 == 0 then
                        s_ls = mem64[stack + frame.line_next]
                        continue
                    end
                end
                if s_wp ~= s_ls then
                    t0 = s_ls
                    while t0 <u s_rp do
                        t1 = mem8[s_buf + t0]
                        mem8[s_buf + s_wp] = t1
                        t0 += 1
                        s_wp += 1
                    end
                else
                    s_wp = s_rp
                end
                s_ls = mem64[stack + frame.line_next]
            end
            mem64[state + defs.State.out_len] = s_wp
        end
        ret
    end

if_abi sysv_x64
    contract module
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.volatile_gp, ymm0..ymm15, flags
        stack_net 0
    end
else
    contract module
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.volatile_gp, flags
        stack_net 0
    end
end
align 4
contract emit_pin_decls
    inputs    state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_pin_decls:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_cur @ abi.s0, s_sym @ abi.s1, s_np @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_cur = mem64[state + defs.State.pin_head]
            if s_cur == 0 then
                goto .done
            end
            while s_cur ~= 0 do
                a0 := s_cur
                invoke sema.sym_ptr
                s_sym := r0
                addr.near @a0, s_pin_pfx
                invoke sys.out_cstr
                a0 = mem64[s_sym + defs.Sym.name_ptr]
                a1 = mem64[s_sym + defs.Sym.name_len]
                invoke sys.out_bytes
                addr.near @a0, s_pin_at
                invoke sys.out_cstr
                a0 = mem32[s_sym + defs.Sym.node_id]
                invoke parser.node_ptr
                s_np := r0
                a0 = mem32[s_np + defs.AstNode.b]
                if a0 ~= 0 then
                    invoke parser.node_ptr
                    a1 = mem64[r0 + defs.AstNode.len]
                    a0 = mem64[r0 + defs.AstNode.ptr]
                    invoke sys.out_bytes
                    invoke sys.out_nl
                else
                    addr.near @a0, s_pin_def6
                    invoke sys.out_cstr
                end
                s_cur = mem64[s_sym + defs.Sym.aux]
            end
            invoke sys.out_nl
        .done:
        end
        ret
    end

contract emit_cb_one
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_cb_one:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_tid @ abi.s0, s_td @ abi.s1, s_argc @ abi.s2, s_i @ abi.s3, s_mode @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_tid := a0
            s_argc := a1
            s_mode := a2
            a0 := s_tid
            invoke sema.type_ptr
            s_td := r0
            if s_mode ~= 0 then
                addr.near @a0, s_ind4
                invoke sys.out_cstr
            end
            addr.near @a0, s_contract_pfx
            invoke sys.out_cstr
            addr.near @a0, s_cb_pfx
            invoke sys.out_cstr
            a0 := s_tid
            invoke sys.out_u64
            invoke sys.out_nl
            if s_mode ~= 0 then
                addr.near @a0, s_ind4
                invoke sys.out_cstr
            end
            addr.near @a0, s_cb_kw
            invoke sys.out_cstr
            if s_mode ~= 0 then
                addr.near @a0, s_ind4
                invoke sys.out_cstr
            end
            addr.near @a0, s_inputs_pfx
            invoke sys.out_cstr
            if s_argc == 0 then
                addr.near @a0, s_none_nl
                invoke sys.out_cstr
            else
                s_i = 0
                while s_i <u s_argc do
                    if s_i ~= 0 then
                        addr.near @a0, s_comma_sp
                        invoke sys.out_cstr
                    end
                    addr.near @a0, s_abi_arg
                    invoke sys.out_cstr
                    a0 := s_i
                    invoke sys.out_u64
                    s_i += 1
                end
                invoke sys.out_nl
            end
            if s_mode ~= 0 then
                addr.near @a0, s_ind4
                invoke sys.out_cstr
            end
            addr.near @a0, s_outputs_pfx
            invoke sys.out_cstr
            a0 = mem32[s_td + defs.TypeDesc.elem]
            if a0 == defs.TY_ID_VOID then
                addr.near @a0, s_none_nl
            else
                invoke sema.type_ptr
                a1 = mem32[r0 + defs.TypeDesc.kind]
                a2 = mem32[r0 + defs.TypeDesc.size]
                if a1 == defs.TY_VEC then
                    if a2 >u 8 then
                        addr.near @a0, s_ret01_nl
                    else
                        addr.near @a0, s_ret0_nl
                    end
                else
                    addr.near @a0, s_ret0_nl
                end
            end
            invoke sys.out_cstr
            if s_mode ~= 0 then
                addr.near @a0, s_ind4
                invoke sys.out_cstr
            end
            addr.near @a0, s_clobbers_fp_line
            invoke sys.out_cstr
            if s_mode ~= 0 then
                addr.near @a0, s_ind4
                invoke sys.out_cstr
            end
            addr.near @a0, s_stack_net_0
            invoke sys.out_cstr
            if s_mode ~= 0 then
                addr.near @a0, s_ind4
                invoke sys.out_cstr
            end
            addr.near @a0, s_end_nl_col0
            invoke sys.out_cstr
        end
        ret
    end

contract emit_cb_contracts
    inputs    state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_cb_contracts:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_i @ abi.s0, s_cnt @ abi.s1, s_argc @ abi.s2, s_any @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_cnt = mem64[state + defs.State.type_cnt]
            s_i = defs.TY_FIRST_USER
            s_any = 0
            while s_i <u s_cnt do
                a0 := s_i
                invoke sema.type_ptr
                a1 = mem32[r0 + defs.TypeDesc.kind]
                if a1 == defs.TY_FN then
                    s_argc = mem32[r0 + defs.TypeDesc.count]
                    s_any = 1
                    a0 = mem64[state + defs.State.target_abi]
                    if a0 == defs.ABI_WIN64_X64 then
                        a0 := s_i
                        a1 := s_argc
                        if a1 >u 4 then
                            a1 = 4
                        end
                        a2 = 0
                        invoke emit_cb_one
                    elseif a0 == defs.ABI_PORTABLE then
                        if s_argc >=u 5 then
                            addr.near @a0, s_if_abi_win64
                            invoke sys.out_cstr
                            a0 := s_i
                            a1 = 4
                            a2 = 1
                            invoke emit_cb_one
                            addr.near @a0, s_else_nl_col0
                            invoke sys.out_cstr
                            a0 := s_i
                            a1 := s_argc
                            a2 = 1
                            invoke emit_cb_one
                            addr.near @a0, s_end_nl_col0
                            invoke sys.out_cstr
                        else
                            a0 := s_i
                            a1 := s_argc
                            a2 = 0
                            invoke emit_cb_one
                        end
                    else
                        a0 := s_i
                        a1 := s_argc
                        a2 = 0
                        invoke emit_cb_one
                    end
                end
                s_i += 1
            end
            if s_any ~= 0 then
                invoke sys.out_nl
            end
        end
        ret
    end

module:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let s_root @ abi.s0, s_head @ abi.s1, kind @ abi.t0
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_root := a0
            kind = 0
            mem64[state + defs.State.last_loc_line] = kind
            mem64[state + defs.State.jt_head] = kind
            mem64[state + defs.State.jt_tail] = kind
            mem64[state + defs.State.jt_cnt] = kind
            a0 = mem64[state + defs.State.src_path]
            invoke src_basename
            mem64[state + defs.State.src_base_ptr] = r0

            // Pre-size output buffer from src_len (~12x expansion) while out_len == 0 to avoid repeated grow_out copies
            a0 = mem64[state + defs.State.out_len]
            if a0 == 0 then
                a0 = mem64[state + defs.State.src_len]
                kind := a0
                kind <<= 3
                a0 <<= 2
                a0 += kind
                kind = mem64[state + defs.State.out_cap]
                if a0 >u kind then
                    invoke sys.grow_out
                end
            end
            a0 := s_root
            invoke parser.node_ptr
            s_head = mem32[r0 + defs.AstNode.a]

            invoke compute_wide_clobbers

            addr.near @a0, s_header
            invoke sys.out_cstr

            invoke emit_pin_decls
            invoke emit_cb_contracts

            a0 := s_head
            invoke top_list

            a0 := s_head
            invoke has_region_decl
            a0 := r0
            invoke strings

            kind = mem64[state + defs.State.err_cnt]
            if kind == 0 then
                a0 := s_root
                invoke emit_provenance
                invoke prune_dead_imports
                invoke fmt.apply
                r0 = 1
            else
                r0 = 0
            end
        end
        ret
    end

// ---- Read-Only String Constants ----

s_header:         byte "// Generated by hydro (Tier-1 portable Sapphire assembly)", 10, 10, 0
s_pin_pfx:        byte "pin ", 0
s_pin_at:         byte " @ ", 0
s_pin_def6:       byte "sysv_x64:r15, win64_x64:r15, darwin_x64:r15, aapcs64:x28, win64_a64:x28, darwin_a64:x28", 10, 0
s_cb_pfx:         byte "_hydro_cb_", 0
s_cb_kw:          byte "\tcallback", 10, 0
s_invoke_ind_cb:  byte "\t\t\tinvoke_ind @t0 // advise:contract _hydro_cb_", 0
s_addr_t0:        byte "\t\t\taddr @t0, ", 0
s_t0_eq_sp:       byte "\t\t\tt0 := ", 0
s_sp_eq_t0:       byte " := t0", 10, 0
s_union_a64:      byte "\t_a: u64", 10, 0
s_union_a32:      byte "\t_a: u32", 10, 0
s_union_a16:      byte "\t_a: u16", 10, 0
s_union_r_pfx:    byte "\t_r: u8[", 0
s_rbrack_nl0:     byte "]", 10, 0
s_hty_fn_pfx:     byte "function(", 0
s_defer_ret0_decl: byte "dr0: u64", 0
s_defer_ret1_decl: byte "dr1: u64", 0
s_save_dr0:       byte "\t\t\tmem64[stack + frame.dr0] = r0", 10, 0
s_save_dr1:       byte "\t\t\tmem64[stack + frame.dr1] = r1", 10, 0
s_load_dr0:       byte "\t\t\tr0 = mem64[stack + frame.dr0]", 10, 0
s_load_dr1:       byte "\t\t\tr1 = mem64[stack + frame.dr1]", 10, 0
s_clobbers_wide_pfx:  byte "\tclobbers  abi.volatile_gp, flags", 0
s_clobbers_fp_pfx:    byte "\tclobbers  abi.volatile, flags", 0
s_clobbers_a64_pfx:   byte "\tclobbers  x0, x1, x2, x3, x4, x5, x9, x10, flags", 0
s_hydro_fn_pfx:   byte "// hydro: function ", 0
s_hydro_cmt:      byte " // hydro: ", 0
s_hydro_enum_pfx: byte "// hydro: enum ", 0
s_hydro_union_pfx: byte "// hydro: union ", 0
s_hydro_ufld_pfx: byte "// hydro:     ", 0
s_hydro_end_nl:   byte "// hydro: end", 10, 0
s_hydro_const_pfx: byte "// hydro: const ", 0
s_hty_bool:       byte "bool", 0
s_hty_cptr:       byte "*const ", 0
s_hty_cptr_ns:    byte "const*", 0
s_at_loc:         byte "// @loc ", 0
s_at_loc_ind:     byte "\t\t// @loc ", 0
s_at_hlocal:      byte "// @hydro-local ", 0
s_hty_i8:         byte "i8", 0
s_hty_i16:        byte "i16", 0
s_hty_i32:        byte "i32", 0
s_hty_i64:        byte "i64", 0
s_hty_usize:      byte "usize", 0
s_hty_isize:      byte "isize", 0
s_hty_f32:        byte "f32", 0
s_hty_f64:        byte "f64", 0
s_struct_pfx:     byte "struct ", 0
s_import_pfx:     byte "import \"", 0
s_import_as:      byte "\" as ", 0
s_import_req:     byte " require ^", 0
s_mod_ver_pfx:    byte "module_version ", 0
s_hydro_ext:      byte ".hydro", 0
s_asm_ext:        byte ".asm", 0
s_emit_pfx:       byte "emit ", 0
s_region_pfx:     byte "region ", 0
s_region_rodata:  byte "region rodata", 10, 0
s_layout_c:       byte ", layout=c", 10, 0
s_ind4:           byte "\t", 0
s_colon_sp:       byte ": ", 0
s_colon_nl:       byte ":", 10, 0
s_comma_sp:       byte ", ", 0
s_end_top:        byte "end", 10, 0
s_assert_pfx:     byte "assert ", 0
s_dot_size_eq:    byte ".SIZE == ", 0
s_sp_eqeq_sp:     byte " == ", 0
s_sp_eq_sp:       byte " = ", 0
s_ty_u8:          byte "u8", 0
s_ty_u16:         byte "u16", 0
s_ty_u32:         byte "u32", 0
s_ty_u64:         byte "u64", 0
s_u8_lbrack:      byte "u8[", 0

s_contract_pfx:   byte "contract ", 0
s_inputs_pfx:     byte "\tinputs    ", 0
s_outputs_pfx:    byte "\toutputs   ", 0
s_abi_arg:        byte "abi.arg", 0
s_none_nl:        byte "none", 10, 0
s_ret0_nl:        byte "abi.ret0", 10, 0
s_ret01_nl:       byte "abi.ret0, abi.ret1", 10, 0
s_ret0_pfx:       byte "abi.ret0", 0
s_ret01_pfx:      byte "abi.ret0, abi.ret1", 0
s_clobbers_wide_line:   byte "\tclobbers  abi.volatile_gp, flags", 10, 0
s_clobbers_fp_line:     byte "\tclobbers  abi.volatile, flags", 10, 0
s_stack_net_0:          byte "\tstack_net 0", 10, 0
s_if_arch_x86:         byte "if_arch x86", 10, 0
s_if_abi_win64:         byte "if_abi win64_x64", 10, 0
s_else_nl_col0:         byte "else", 10, 0
s_end_nl_col0:          byte "end", 10, 0
s_c_ind4:               byte "\t", 0
s_export_c_cmt:   byte "// export \"c\"", 10, 0
s_align4:         byte "align 4", 10, 0
s_fn_hdr_pfx:     byte "\tdo", 10, "\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3", 10, "\t\tlet r0 @ abi.ret0, r1 @ abi.ret1", 10, "\t\tlet t0 @ abi.t0, t1 @ abi.t1", 10, 0
s_fn_hdr_a45:     byte "\t\tlet a4 @ abi.arg4, a5 @ abi.arg5", 10, 0
s_get_arg4:       byte "\t\tif_abi win64_x64", 10, "\t\t\tmov @t0, [rsp + 40]", 10, "\t\telseif_arch x86_64", 10, "\t\t\tmov @t0, r8", 10, "\t\telseif_arch aarch64", 10, "\t\t\tmov @t0, x4", 10, "\t\tend", 10, 0
s_get_arg45:      byte "\t\tif_abi win64_x64", 10, "\t\t\tmov @t0, [rsp + 40]", 10, "\t\t\tmov @t1, [rsp + 48]", 10, "\t\telseif_arch x86_64", 10, "\t\t\tmov @t0, r8", 10, "\t\t\tmov @t1, r9", 10, "\t\telseif_arch aarch64", 10, "\t\t\tmov @t0, x4", 10, "\t\t\tmov @t1, x5", 10, "\t\tend", 10, 0
s_put_arg4:       byte "\t\t\tif_abi win64_x64", 10, "\t\t\t\tmov [rsp + 32], @t0", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tmov r8, @t0", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\t\tmov x4, @t0", 10, "\t\t\tend", 10, 0
s_put_arg5:       byte "\t\t\tif_abi win64_x64", 10, "\t\t\t\tmov [rsp + 40], @t0", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tmov r9, @t0", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\t\tmov x5, @t0", 10, "\t\t\tend", 10, 0
s_t0_mov_t1:      byte "\t\t\tt0 := t1", 10, 0
s_rparen:         byte ")", 0
s_comma_outargs48: byte ", outargs 48", 0
s_let_rs_pfx:     byte "\t\tlet ", 0
s_rs_pfx:         byte "r_s", 0
s_at_abi_s:       byte " @ abi.s", 0
s_at_abi_arg:     byte " @ abi.arg", 0
s_abi_s:          byte "abi.s", 0
s_save_pfx:       byte "save ", 0
s_abi_lr:         byte "abi.lr", 0
s_frame_pfx:      byte "\t\tframe ", 0
s_locals_pfx:     byte "locals(", 0
s_colon_u64:      byte ": u64", 0
s_comma_align16:  byte ", align 16", 10, 0
s_fn_ftr_lbl_pfx: byte "\t\t.L", 0
s_fn_ftr_framed:  byte ":", 10, "\t\tend", 10, "\t\tret", 10, "\tend", 10, 10, 0
s_fn_ftr_frameless_tail: byte ":", 10, "\t\tret", 10, "\tend", 10, 10, 0
s_jt_mid:         byte "__jt_", 0
s_jt_addr:        byte "\t\t\taddr @t1, ", 0
s_jt_load_add:    byte "\t\t\tt0 = smem32[t1 + t0 * 4]", 10, "\t\t\tt1 += t0", 10, 0
s_jt_disp_1:      byte "\t\t\tif_arch x86", 10, "\t\t\t\tjmp @t1 // advise:jumptable ", 0
s_jt_disp_2:      byte 10, "\t\t\telseif_arch aarch64", 10, "\t\t\t\tbr @t1 // advise:jumptable ", 0
s_jt_disp_3:      byte 10, "\t\t\tend", 10, 0
s_jt_dword:       byte "\tdword _L", 0
s_jt_minus:       byte " - ", 0
s_if_geu_imm:     byte "\t\t\tif t0 >=u ", 0

s_t0_mov_rs:      byte "\t\t\tt0 := r_s", 0
s_t1_mov_rs:      byte "\t\t\tt1 := r_s", 0
s_rs_ind:         byte "\t\t\tr_s", 0
s_mov_t0_nl:      byte " := t0", 10, 0
s_mov_r0_nl:      byte " := r0", 10, 0
s_mov_r1_nl:      byte " := r1", 10, 0
s_mov_a_pfx:      byte " := a", 0

s_t0_eq:          byte "\t\t\tt0 = ", 0
s_movi_t0:        byte "\t\t\tmovi @t0, ", 0
s_reg_align_sp:   byte "\talign ", 0
s_t1_eq:          byte "\t\t\tt1 = ", 0
s_movi_t1:        byte "\t\t\tmovi @t1, ", 0
s_t0_zero:        byte "\t\t\tt0 = 0", 10, 0
s_addr_str:       byte "\t\t\taddr @t0, _hstr_", 0
s_addr_l:         byte "\t\t\taddr_stack @t0, frame.l", 0
s_addr_e:         byte "\t\t\taddr_stack @t0, frame.e", 0
s_ld_l:           byte "\t\t\tt0 = mem64[stack + frame.l", 0
s_ld_t1_l:        byte "\t\t\tt1 = mem64[stack + frame.l", 0
s_st_l:           byte "\t\t\tmem64[stack + frame.l", 0
s_eq_a:           byte "] = a", 0
s_eq_r0_nl:       byte "] = r0", 10, 0
s_eq_r1_nl:       byte "] = r1", 10, 0
s_spill_e:        byte "\t\t\tmem64[stack + frame.e", 0
s_spill_e_end:    byte "] = t0", 10, 0
s_reload_t0_e:    byte "\t\t\tt0 = mem64[stack + frame.e", 0
s_reload_t1_e:    byte "\t\t\tt1 = mem64[stack + frame.e", 0
s_reload_r0_e:    byte "\t\t\tr0 = mem64[stack + frame.e", 0
s_rbrack_nl:      byte "]", 10, 0
s_ld_arg_pfx:     byte "\t\t\ta", 0
s_ld_arg_mid:     byte " = mem64[stack + frame.e", 0
s_mov_arg_t0:     byte " := t0", 10, 0
s_invoke:         byte "\t\t\tinvoke ", 0
s_peep_pfx:       byte "mem64[stack + frame.", 0

s_t0_mov_r0:      byte "\t\t\tt0 := r0", 10, 0
s_t1_mov_t0:      byte "\t\t\tt1 := t0", 10, 0
s_r0_mov_t0:      byte "\t\t\tr0 := t0", 10, 0
s_r1_mov_t0:      byte "\t\t\tr1 := t0", 10, 0
s_t0_neg:         byte "\t\t\tt0 = -t0", 10, 0
s_t0_not:         byte "\t\t\tt0 = ~t0", 10, 0
s_bool_not:       byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tcmp @t0, 0", 10, "\t\t\t\tcset @t0:32, eq", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\ttest @t0, @t0", 10, "\t\t\t\tsete r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0

s_zext8_t0:       byte "\t\t\tt0 = zext8(t0)", 10, 0
s_zext16_t0:      byte "\t\t\tt0 = zext16(t0)", 10, 0
s_zext32_t0:      byte "\t\t\tt0:32 := t0:32", 10, 0
s_sext8_t0:       byte "\t\t\tt0 = sext8(t0)", 10, 0
s_sext16_t0:      byte "\t\t\tt0 = sext16(t0)", 10, 0
s_sext32_t0:      byte "\t\t\tt0 = sext32(t0)", 10, 0

s_ld_u8:          byte "\t\t\tt0 = mem8[t0]", 10, 0
s_ld_u16:         byte "\t\t\tt0 = mem16[t0]", 10, 0
s_ld_u32:         byte "\t\t\tt0 = mem32[t0]", 10, 0
s_ld_64:          byte "\t\t\tt0 = mem64[t0]", 10, 0
s_ld_s8:          byte "\t\t\tt0 = smem8[t0]", 10, 0
s_ld_s16:         byte "\t\t\tt0 = smem16[t0]", 10, 0
s_ld_s32:         byte "\t\t\tt0 = smem32[t0]", 10, 0

s_st_8:           byte "\t\t\tmem8[t1] = t0", 10, 0
s_st_16:          byte "\t\t\tmem16[t1] = t0", 10, 0
s_st_32:          byte "\t\t\tmem32[t1] = t0", 10, 0
s_st_64:          byte "\t\t\tmem64[t1] = t0", 10, 0

s_t0_add_imm:     byte "\t\t\tt0 += ", 0
s_t0_sub_imm:     byte "\t\t\tt0 -= ", 0
s_t0_inc:         byte "\t\t\tt0 += 1", 10, 0
s_t0_add_t1:      byte "\t\t\tt0 += t1", 10, 0
s_t0_sub_t1:      byte "\t\t\tt0 -= t1", 10, 0
s_t0_mul_t1:      byte "\t\t\tt0 *= t1", 10, 0
s_t0_and_t1:      byte "\t\t\tt0 &= t1", 10, 0
s_t0_or_t1:       byte "\t\t\tt0 |= t1", 10, 0
s_t0_xor_t1:      byte "\t\t\tt0 ~= t1", 10, 0
s_t0_shl1:        byte "\t\t\tt0 <<= 1", 10, 0
s_t0_shl2:        byte "\t\t\tt0 <<= 2", 10, 0
s_t0_shl3:        byte "\t\t\tt0 <<= 3", 10, 0
s_t0_shl:         byte "\t\t\tt0 <<= ", 0
s_t0_shr:         byte "\t\t\tt0 >>= ", 0
s_t0_sar:         byte "\t\t\tt0 >>>= ", 0
s_t1_and_7:       byte "\t\t\tt1 &= 7", 10, 0
s_t1_and_15:      byte "\t\t\tt1 &= 15", 10, 0
s_t1_and_31:      byte "\t\t\tt1 &= 31", 10, 0
s_then_nl:        byte " then", 10, 0
s_vsh_shl64:      byte "\t\t\tif_arch x86", 10, "\t\t\t\tmov rcx, @t1", 10, "\t\t\t\tshl @t0, cl", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\t\tlslv @t0, @t0, @t1", 10, "\t\t\tend", 10, 0
s_vsh_shr64:      byte "\t\t\tif_arch x86", 10, "\t\t\t\tmov rcx, @t1", 10, "\t\t\t\tshr @t0, cl", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\t\tlsrv @t0, @t0, @t1", 10, "\t\t\tend", 10, 0
s_vsh_sar64:      byte "\t\t\tif_arch x86", 10, "\t\t\t\tmov rcx, @t1", 10, "\t\t\t\tsar @t0, cl", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\t\tasrv @t0, @t0, @t1", 10, "\t\t\tend", 10, 0
s_vsh_shl32:      byte "\t\t\tif_arch x86", 10, "\t\t\t\tmov ecx, @t1:32", 10, "\t\t\t\tshl @t0:32, cl", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\t\tlslv @t0:32, @t0:32, @t1:32", 10, "\t\t\tend", 10, 0
s_vsh_shr32:      byte "\t\t\tif_arch x86", 10, "\t\t\t\tmov ecx, @t1:32", 10, "\t\t\t\tshr @t0:32, cl", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\t\tlsrv @t0:32, @t0:32, @t1:32", 10, "\t\t\tend", 10, 0

s_cmp_eq:         byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tcmp @t0, @t1", 10, "\t\t\t\tcset @t0:32, eq", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tcmp @t0, @t1", 10, "\t\t\t\tsete r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0
s_cmp_neq:        byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tcmp @t0, @t1", 10, "\t\t\t\tcset @t0:32, ne", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tcmp @t0, @t1", 10, "\t\t\t\tsetne r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0
s_cmp_ltu:        byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tcmp @t0, @t1", 10, "\t\t\t\tcset @t0:32, lo", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tcmp @t0, @t1", 10, "\t\t\t\tsetb r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0
s_cmp_leu:        byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tcmp @t0, @t1", 10, "\t\t\t\tcset @t0:32, ls", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tcmp @t0, @t1", 10, "\t\t\t\tsetbe r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0
s_cmp_gtu:        byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tcmp @t0, @t1", 10, "\t\t\t\tcset @t0:32, hi", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tcmp @t0, @t1", 10, "\t\t\t\tseta r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0
s_cmp_geu:        byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tcmp @t0, @t1", 10, "\t\t\t\tcset @t0:32, hs", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tcmp @t0, @t1", 10, "\t\t\t\tsetae r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0
s_cmp_lts:        byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tcmp @t0, @t1", 10, "\t\t\t\tcset @t0:32, lt", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tcmp @t0, @t1", 10, "\t\t\t\tsetl r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0
s_cmp_les:        byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tcmp @t0, @t1", 10, "\t\t\t\tcset @t0:32, le", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tcmp @t0, @t1", 10, "\t\t\t\tsetle r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0
s_cmp_gts:        byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tcmp @t0, @t1", 10, "\t\t\t\tcset @t0:32, gt", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tcmp @t0, @t1", 10, "\t\t\t\tsetg r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0
s_cmp_ges:        byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tcmp @t0, @t1", 10, "\t\t\t\tcset @t0:32, ge", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tcmp @t0, @t1", 10, "\t\t\t\tsetge r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0

s_if_t0_nz:       byte "\t\t\tif t0 ~= 0 then", 10, 0
s_if_eq_then:     byte "\t\t\tif t0 == t1 then", 10, 0
s_if_neq_then:    byte "\t\t\tif t0 ~= t1 then", 10, 0
s_if_ltu_then:    byte "\t\t\tif t0 <u t1 then", 10, 0
s_if_leu_then:    byte "\t\t\tif t0 <=u t1 then", 10, 0
s_if_gtu_then:    byte "\t\t\tif t0 >u t1 then", 10, 0
s_if_geu_then:    byte "\t\t\tif t0 >=u t1 then", 10, 0
s_if_lts_then:    byte "\t\t\tif t0 <s t1 then", 10, 0
s_if_les_then:    byte "\t\t\tif t0 <=s t1 then", 10, 0
s_if_gts_then:    byte "\t\t\tif t0 >s t1 then", 10, 0
s_if_ges_then:    byte "\t\t\tif t0 >=s t1 then", 10, 0
s_else_nl:        byte "\t\t\telse", 10, 0
s_end_nl:         byte "\t\t\tend", 10, 0
s_if_t0_z_goto:   byte "\t\t\tif t0 == 0 then", 10, "\t\t\t\tgoto .L", 0
s_if_t0_nz_goto:  byte "\t\t\tif t0 ~= 0 then", 10, "\t\t\t\tgoto .L", 0
s_if_eq_goto:     byte "\t\t\tif t0 == t1 then", 10, "\t\t\t\tgoto .L", 0
s_if_neq_goto:    byte "\t\t\tif t0 ~= t1 then", 10, "\t\t\t\tgoto .L", 0
s_if_ltu_goto:    byte "\t\t\tif t0 <u t1 then", 10, "\t\t\t\tgoto .L", 0
s_if_leu_goto:    byte "\t\t\tif t0 <=u t1 then", 10, "\t\t\t\tgoto .L", 0
s_if_gtu_goto:    byte "\t\t\tif t0 >u t1 then", 10, "\t\t\t\tgoto .L", 0
s_if_geu_goto:    byte "\t\t\tif t0 >=u t1 then", 10, "\t\t\t\tgoto .L", 0
s_if_lts_goto:    byte "\t\t\tif t0 <s t1 then", 10, "\t\t\t\tgoto .L", 0
s_if_les_goto:    byte "\t\t\tif t0 <=s t1 then", 10, "\t\t\t\tgoto .L", 0
s_if_gts_goto:    byte "\t\t\tif t0 >s t1 then", 10, "\t\t\t\tgoto .L", 0
s_if_ges_goto:    byte "\t\t\tif t0 >=s t1 then", 10, "\t\t\t\tgoto .L", 0
s_goto_l:         byte "\t\t\tgoto .L", 0
s_match_t0:       byte "\t\t\tmatch t0", 10, 0
s_when_pfx:       byte "\t\t\twhen ", 0
s_when_goto_l:    byte " goto .L", 0
s_else_goto_l:    byte "\t\t\telse goto .L", 0
s_lbl_def:        byte "\t\t\t.L", 0
s_hstr_lbl:       byte "_hstr_", 0
s_hstr_byte:      byte ":", 10, "\tbyte ", 0
s_quote_comma:    byte 34, ", ", 0
s_zero_nl:        byte "0", 10, 0
s_dunder:         byte "__", 0
s_st64_off:       byte "\t\t\tmem64[t1 + ", 0
s_st32_off:       byte "\t\t\tmem32[t1 + ", 0
s_st16_off:       byte "\t\t\tmem16[t1 + ", 0
s_st8_off:        byte "\t\t\tmem8[t1 + ", 0
s_a0_zero:        byte "\t\t\ta0 = 0", 10, 0
s_zloop_body:     byte "\t\t\tmem64[t0] = a0", 10, "\t\t\tt0 += 8", 10, "\t\t\tt1 -= 8", 10, "\t\t\tif t1 >=u 8 then", 10, "\t\t\t\tgoto .L", 0
s_zloop_tail4:    byte "\t\t\tmem32[t0] = a0", 10, "\t\t\tt0 += 4", 10, 0
s_zloop_tail2:    byte "\t\t\tmem16[t0] = a0", 10, "\t\t\tt0 += 2", 10, 0
s_zloop_tail1:    byte "\t\t\tmem8[t0] = a0", 10, 0
s_t1_add_imm:     byte "\t\t\tt1 += ", 0
s_movi_a0:        byte "\t\t\tmovi @a0, ", 0
s_t1_add_a0:      byte "\t\t\tt1 += a0", 10, 0
s_cp_ld64:        byte "\t\t\ta0 = mem64[t0", 0
s_cp_ld32:        byte "\t\t\ta0 = mem32[t0", 0
s_cp_ld16:        byte "\t\t\ta0 = mem16[t0", 0
s_cp_ld8:         byte "\t\t\ta0 = mem8[t0", 0
s_cp_st64:        byte "\t\t\tmem64[t1", 0
s_cp_st32:        byte "\t\t\tmem32[t1", 0
s_cp_st16:        byte "\t\t\tmem16[t1", 0
s_cp_st8:         byte "\t\t\tmem8[t1", 0
s_cp_eq_a0:       byte "] = a0", 10, 0
s_a1_eq:          byte "\t\t\ta1 = ", 0
s_movi_a1:        byte "\t\t\tmovi @a1, ", 0
s_cloop_body:     byte "\t\t\ta0 = mem64[t0]", 10, "\t\t\tmem64[t1] = a0", 10, "\t\t\tt0 += 8", 10, "\t\t\tt1 += 8", 10, "\t\t\ta1 -= 8", 10, "\t\t\tif a1 >=u 8 then", 10, "\t\t\t\tgoto .L", 0

s_f32_neg:        byte "\t\t\tt1 = 1", 10, "\t\t\tt1 <<= 31", 10, "\t\t\tt0 ~= t1", 10, "\t\t\tt0:32 := t0:32", 10, 0
s_f64_neg:        byte "\t\t\tt1 = 1", 10, "\t\t\tt1 <<= 63", 10, "\t\t\tt0 ~= t1", 10, 0

s_f32_add:        byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov s0, @t0:32", 10, "\t\t\t\tfmov s1, @t1:32", 10, "\t\t\t\tfadd s0, s0, s1", 10, "\t\t\t\tfmov @t0:32, s0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd xmm0, @t0:32", 10, "\t\t\t\tmovd xmm1, @t1:32", 10, "\t\t\t\taddss xmm0, xmm1", 10, "\t\t\t\tmovd @t0:32, xmm0", 10, "\t\t\tend", 10, 0
s_f32_sub:        byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov s0, @t0:32", 10, "\t\t\t\tfmov s1, @t1:32", 10, "\t\t\t\tfsub s0, s0, s1", 10, "\t\t\t\tfmov @t0:32, s0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd xmm0, @t0:32", 10, "\t\t\t\tmovd xmm1, @t1:32", 10, "\t\t\t\tsubss xmm0, xmm1", 10, "\t\t\t\tmovd @t0:32, xmm0", 10, "\t\t\tend", 10, 0
s_f32_mul:        byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov s0, @t0:32", 10, "\t\t\t\tfmov s1, @t1:32", 10, "\t\t\t\tfmul s0, s0, s1", 10, "\t\t\t\tfmov @t0:32, s0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd xmm0, @t0:32", 10, "\t\t\t\tmovd xmm1, @t1:32", 10, "\t\t\t\tmulss xmm0, xmm1", 10, "\t\t\t\tmovd @t0:32, xmm0", 10, "\t\t\tend", 10, 0
s_f32_div:        byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov s0, @t0:32", 10, "\t\t\t\tfmov s1, @t1:32", 10, "\t\t\t\tfdiv s0, s0, s1", 10, "\t\t\t\tfmov @t0:32, s0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd xmm0, @t0:32", 10, "\t\t\t\tmovd xmm1, @t1:32", 10, "\t\t\t\tdivss xmm0, xmm1", 10, "\t\t\t\tmovd @t0:32, xmm0", 10, "\t\t\tend", 10, 0

s_f64_add:        byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov d0, @t0", 10, "\t\t\t\tfmov d1, @t1", 10, "\t\t\t\tfadd d0, d0, d1", 10, "\t\t\t\tfmov @t0, d0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm0, @t0", 10, "\t\t\t\tmovq xmm1, @t1", 10, "\t\t\t\taddsd xmm0, xmm1", 10, "\t\t\t\tmovq @t0, xmm0", 10, "\t\t\tend", 10, 0
s_f64_sub:        byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov d0, @t0", 10, "\t\t\t\tfmov d1, @t1", 10, "\t\t\t\tfsub d0, d0, d1", 10, "\t\t\t\tfmov @t0, d0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm0, @t0", 10, "\t\t\t\tmovq xmm1, @t1", 10, "\t\t\t\tsubsd xmm0, xmm1", 10, "\t\t\t\tmovq @t0, xmm0", 10, "\t\t\tend", 10, 0
s_f64_mul:        byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov d0, @t0", 10, "\t\t\t\tfmov d1, @t1", 10, "\t\t\t\tfmul d0, d0, d1", 10, "\t\t\t\tfmov @t0, d0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm0, @t0", 10, "\t\t\t\tmovq xmm1, @t1", 10, "\t\t\t\tmulsd xmm0, xmm1", 10, "\t\t\t\tmovq @t0, xmm0", 10, "\t\t\tend", 10, 0
s_f64_div:        byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov d0, @t0", 10, "\t\t\t\tfmov d1, @t1", 10, "\t\t\t\tfdiv d0, d0, d1", 10, "\t\t\t\tfmov @t0, d0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm0, @t0", 10, "\t\t\t\tmovq xmm1, @t1", 10, "\t\t\t\tdivsd xmm0, xmm1", 10, "\t\t\t\tmovq @t0, xmm0", 10, "\t\t\tend", 10, 0

s_f32_eq:         byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov s0, @t0:32", 10, "\t\t\t\tfmov s1, @t1:32", 10, "\t\t\t\tfcmp s0, s1", 10, "\t\t\t\tcset @t0:32, eq", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd xmm0, @t0:32", 10, "\t\t\t\tmovd xmm1, @t1:32", 10, "\t\t\t\tucomiss xmm0, xmm1", 10, "\t\t\t\tsete r10b", 10, "\t\t\t\tsetnp r11b", 10, "\t\t\t\tand r10b, r11b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0
s_f32_neq:        byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov s0, @t0:32", 10, "\t\t\t\tfmov s1, @t1:32", 10, "\t\t\t\tfcmp s0, s1", 10, "\t\t\t\tcset @t0:32, ne", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd xmm0, @t0:32", 10, "\t\t\t\tmovd xmm1, @t1:32", 10, "\t\t\t\tucomiss xmm0, xmm1", 10, "\t\t\t\tsetne r10b", 10, "\t\t\t\tsetp r11b", 10, "\t\t\t\tor r10b, r11b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0
s_f32_lt:         byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov s0, @t0:32", 10, "\t\t\t\tfmov s1, @t1:32", 10, "\t\t\t\tfcmp s0, s1", 10, "\t\t\t\tcset @t0:32, mi", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd xmm0, @t0:32", 10, "\t\t\t\tmovd xmm1, @t1:32", 10, "\t\t\t\tucomiss xmm1, xmm0", 10, "\t\t\t\tseta r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0
s_f32_le:         byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov s0, @t0:32", 10, "\t\t\t\tfmov s1, @t1:32", 10, "\t\t\t\tfcmp s0, s1", 10, "\t\t\t\tcset @t0:32, ls", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd xmm0, @t0:32", 10, "\t\t\t\tmovd xmm1, @t1:32", 10, "\t\t\t\tucomiss xmm1, xmm0", 10, "\t\t\t\tsetae r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0
s_f32_gt:         byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov s0, @t0:32", 10, "\t\t\t\tfmov s1, @t1:32", 10, "\t\t\t\tfcmp s0, s1", 10, "\t\t\t\tcset @t0:32, gt", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd xmm0, @t0:32", 10, "\t\t\t\tmovd xmm1, @t1:32", 10, "\t\t\t\tucomiss xmm0, xmm1", 10, "\t\t\t\tseta r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0
s_f32_ge:         byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov s0, @t0:32", 10, "\t\t\t\tfmov s1, @t1:32", 10, "\t\t\t\tfcmp s0, s1", 10, "\t\t\t\tcset @t0:32, ge", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd xmm0, @t0:32", 10, "\t\t\t\tmovd xmm1, @t1:32", 10, "\t\t\t\tucomiss xmm0, xmm1", 10, "\t\t\t\tsetae r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0

s_f64_eq:         byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov d0, @t0", 10, "\t\t\t\tfmov d1, @t1", 10, "\t\t\t\tfcmp d0, d1", 10, "\t\t\t\tcset @t0:32, eq", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm0, @t0", 10, "\t\t\t\tmovq xmm1, @t1", 10, "\t\t\t\tucomisd xmm0, xmm1", 10, "\t\t\t\tsete r10b", 10, "\t\t\t\tsetnp r11b", 10, "\t\t\t\tand r10b, r11b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0
s_f64_neq:        byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov d0, @t0", 10, "\t\t\t\tfmov d1, @t1", 10, "\t\t\t\tfcmp d0, d1", 10, "\t\t\t\tcset @t0:32, ne", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm0, @t0", 10, "\t\t\t\tmovq xmm1, @t1", 10, "\t\t\t\tucomisd xmm0, xmm1", 10, "\t\t\t\tsetne r10b", 10, "\t\t\t\tsetp r11b", 10, "\t\t\t\tor r10b, r11b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0
s_f64_lt:         byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov d0, @t0", 10, "\t\t\t\tfmov d1, @t1", 10, "\t\t\t\tfcmp d0, d1", 10, "\t\t\t\tcset @t0:32, mi", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm0, @t0", 10, "\t\t\t\tmovq xmm1, @t1", 10, "\t\t\t\tucomisd xmm1, xmm0", 10, "\t\t\t\tseta r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0
s_f64_le:         byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov d0, @t0", 10, "\t\t\t\tfmov d1, @t1", 10, "\t\t\t\tfcmp d0, d1", 10, "\t\t\t\tcset @t0:32, ls", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm0, @t0", 10, "\t\t\t\tmovq xmm1, @t1", 10, "\t\t\t\tucomisd xmm1, xmm0", 10, "\t\t\t\tsetae r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0
s_f64_gt:         byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov d0, @t0", 10, "\t\t\t\tfmov d1, @t1", 10, "\t\t\t\tfcmp d0, d1", 10, "\t\t\t\tcset @t0:32, gt", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm0, @t0", 10, "\t\t\t\tmovq xmm1, @t1", 10, "\t\t\t\tucomisd xmm0, xmm1", 10, "\t\t\t\tseta r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0
s_f64_ge:         byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov d0, @t0", 10, "\t\t\t\tfmov d1, @t1", 10, "\t\t\t\tfcmp d0, d1", 10, "\t\t\t\tcset @t0:32, ge", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm0, @t0", 10, "\t\t\t\tmovq xmm1, @t1", 10, "\t\t\t\tucomisd xmm0, xmm1", 10, "\t\t\t\tsetae r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\tend", 10, 0

s_cast_f32_f64:   byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov s0, @t0:32", 10, "\t\t\t\tfcvt d0, s0", 10, "\t\t\t\tfmov @t0, d0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd xmm0, @t0:32", 10, "\t\t\t\tcvtss2sd xmm0, xmm0", 10, "\t\t\t\tmovq @t0, xmm0", 10, "\t\t\tend", 10, 0
s_cast_f64_f32:   byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov d0, @t0", 10, "\t\t\t\tfcvt s0, d0", 10, "\t\t\t\tfmov @t0:32, s0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm0, @t0", 10, "\t\t\t\tcvtsd2ss xmm0, xmm0", 10, "\t\t\t\tmovd @t0:32, xmm0", 10, "\t\t\tend", 10, 0
s_cast_i64_f32:   byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tscvtf s0, @t0", 10, "\t\t\t\tfmov @t0:32, s0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tcvtsi2ss xmm0, @t0", 10, "\t\t\t\tmovd @t0:32, xmm0", 10, "\t\t\tend", 10, 0
s_cast_i64_f64:   byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tscvtf d0, @t0", 10, "\t\t\t\tfmov @t0, d0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tcvtsi2sd xmm0, @t0", 10, "\t\t\t\tmovq @t0, xmm0", 10, "\t\t\tend", 10, 0
s_cast_f32_i64:   byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov s0, @t0:32", 10, "\t\t\t\tfcvtzs @t0, s0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd xmm0, @t0:32", 10, "\t\t\t\tcvttss2si @t0, xmm0", 10, "\t\t\tend", 10, 0
s_cast_f64_i64:   byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov d0, @t0", 10, "\t\t\t\tfcvtzs @t0, d0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm0, @t0", 10, "\t\t\t\tcvttsd2si @t0, xmm0", 10, "\t\t\tend", 10, 0
s_lbl_def_x86:    byte 10, "\t\t\t.L", 0
s_end_x86_lbl:    byte ":", 10, "\t\t\tend", 10, 0
s_cu64_f32_1:     byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tucvtf s0, @t0", 10, "\t\t\t\tfmov @t0:32, s0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\ttest @t0, @t0", 10, "\t\t\t\tjs .L", 0
s_cu64_f32_2:     byte 10, "\t\t\t\tcvtsi2ss xmm0, @t0", 10, "\t\t\t\tjmp .L", 0
s_cu64_f32_3:     byte ":", 10, "\t\t\t\tmov @t1, @t0", 10, "\t\t\t\tshr @t0, 1", 10, "\t\t\t\tand @t1, 1", 10, "\t\t\t\tor @t0, @t1", 10, "\t\t\t\tcvtsi2ss xmm0, @t0", 10, "\t\t\t\taddss xmm0, xmm0", 10, "\t\t\t.L", 0
s_cu64_f32_4:     byte ":", 10, "\t\t\t\tmovd @t0:32, xmm0", 10, "\t\t\tend", 10, 0
s_cu64_f64_1:     byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tucvtf d0, @t0", 10, "\t\t\t\tfmov @t0, d0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\ttest @t0, @t0", 10, "\t\t\t\tjs .L", 0
s_cu64_f64_2:     byte 10, "\t\t\t\tcvtsi2sd xmm0, @t0", 10, "\t\t\t\tjmp .L", 0
s_cu64_f64_3:     byte ":", 10, "\t\t\t\tmov @t1, @t0", 10, "\t\t\t\tshr @t0, 1", 10, "\t\t\t\tand @t1, 1", 10, "\t\t\t\tor @t0, @t1", 10, "\t\t\t\tcvtsi2sd xmm0, @t0", 10, "\t\t\t\taddsd xmm0, xmm0", 10, "\t\t\t.L", 0
s_cu64_f64_4:     byte ":", 10, "\t\t\t\tmovq @t0, xmm0", 10, "\t\t\tend", 10, 0
s_cf32_u64_1:     byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov s0, @t0:32", 10, "\t\t\t\tfcvtzu @t0, s0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd xmm0, @t0:32", 10, "\t\t\t\tmov @t1:32, 1593835520", 10, "\t\t\t\tmovd xmm1, @t1:32", 10, "\t\t\t\tucomiss xmm0, xmm1", 10, "\t\t\t\tjae .L", 0
s_cf32_u64_2:     byte 10, "\t\t\t\tcvttss2si @t0, xmm0", 10, "\t\t\t\tjmp .L", 0
s_cf32_u64_3:     byte ":", 10, "\t\t\t\tsubss xmm0, xmm1", 10, "\t\t\t\tcvttss2si @t0, xmm0", 10, "\t\t\t\tmov @t1, 1", 10, "\t\t\t\tshl @t1, 63", 10, "\t\t\t\tor @t0, @t1", 10, "\t\t\t.L", 0
s_cf64_u64_1:     byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov d0, @t0", 10, "\t\t\t\tfcvtzu @t0, d0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm0, @t0", 10, "\t\t\t\tmov @t1, 4890909195324358656", 10, "\t\t\t\tmovq xmm1, @t1", 10, "\t\t\t\tucomisd xmm0, xmm1", 10, "\t\t\t\tjae .L", 0
s_cf64_u64_2:     byte 10, "\t\t\t\tcvttsd2si @t0, xmm0", 10, "\t\t\t\tjmp .L", 0
s_cf64_u64_3:     byte ":", 10, "\t\t\t\tsubsd xmm0, xmm1", 10, "\t\t\t\tcvttsd2si @t0, xmm0", 10, "\t\t\t\tmov @t1, 1", 10, "\t\t\t\tshl @t1, 63", 10, "\t\t\t\tor @t0, @t1", 10, "\t\t\t.L", 0

s_prov_hex:       byte "0123456789abcdef"
s_prov_std_pfx:   byte "std/", 0
s_prov_hdr:       byte "// @hydro-provenance v1", 10, 0
s_prov_tool:      byte "// @hydro-tool ver=", 0
s_prov_tool_mid:  byte " commit=dev blake3=", 0
s_prov_target:    byte " target=", 0
s_prov_portable:  byte "portable", 0
s_prov_aapcs64:   byte "aapcs64", 0
s_prov_sysv_x64:  byte "sysv_x64", 0
s_prov_darwin_a64: byte "darwin_a64", 0
s_prov_win64_x64:  byte "win64_x64", 0
s_prov_win64_a64:  byte "win64_a64", 0
s_prov_darwin_x64: byte "darwin_x64", 0
s_prov_canon_id:  byte "hydro-tool:0.1.0:dev", 0
s_ld_pfx_u8:      byte "\t\t\tt0 = mem8[", 0
s_ld_pfx_u16:     byte "\t\t\tt0 = mem16[", 0
s_ld_pfx_u32:     byte "\t\t\tt0 = mem32[", 0
s_ld_pfx_64:      byte "\t\t\tt0 = mem64[", 0
s_ld_pfx_s8:      byte "\t\t\tt0 = smem8[", 0
s_ld_pfx_s16:     byte "\t\t\tt0 = smem16[", 0
s_ld_pfx_s32:     byte "\t\t\tt0 = smem32[", 0
s_ld_t1_pfx_u8:   byte "\t\t\tt1 = mem8[", 0
s_ld_t1_pfx_u16:  byte "\t\t\tt1 = mem16[", 0
s_ld_t1_pfx_u32:  byte "\t\t\tt1 = mem32[", 0
s_ld_t1_pfx_64:   byte "\t\t\tt1 = mem64[", 0
s_ld_t1_pfx_s8:   byte "\t\t\tt1 = smem8[", 0
s_ld_t1_pfx_s16:  byte "\t\t\tt1 = smem16[", 0
s_ld_t1_pfx_s32:  byte "\t\t\tt1 = smem32[", 0
s_t0_name:        byte "t0", 0
s_t1_name:        byte "t1", 0
s_plus_sp:        byte " + ", 0
s_mul_sp:         byte " * ", 0
s_st_mem_8:       byte "\t\t\tmem8[", 0
s_st_mem_16:      byte "\t\t\tmem16[", 0
s_st_mem_32:      byte "\t\t\tmem32[", 0
s_st_mem_64:      byte "\t\t\tmem64[", 0
s_addr_t1_l:      byte "\t\t\taddr_stack @t1, frame.l", 0
s_t0_mov_a_pfx:   byte "\t\t\tt0 := a", 0
s_t0_mov_r1:      byte "\t\t\tt0 := r1", 10, 0
s_fcmp_a64_32:    byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov s0, @t0:32", 10, "\t\t\t\tfmov s1, @t1:32", 10, "\t\t\t\tfcmp s0, s1", 10, 0
s_fcmp_a64_64:    byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov d0, @t0", 10, "\t\t\t\tfmov d1, @t1", 10, "\t\t\t\tfcmp d0, d1", 10, 0
s_fcmp_x64_32:    byte "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd xmm0, @t0:32", 10, "\t\t\t\tmovd xmm1, @t1:32", 10, "\t\t\t\tucomiss xmm0, xmm1", 10, 0
s_fcmp_x64_64:    byte "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm0, @t0", 10, "\t\t\t\tmovq xmm1, @t1", 10, "\t\t\t\tucomisd xmm0, xmm1", 10, 0
s_fcmp_x64_32_sw: byte "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd xmm0, @t0:32", 10, "\t\t\t\tmovd xmm1, @t1:32", 10, "\t\t\t\tucomiss xmm1, xmm0", 10, 0
s_fcmp_x64_64_sw: byte "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm0, @t0", 10, "\t\t\t\tmovq xmm1, @t1", 10, "\t\t\t\tucomisd xmm1, xmm0", 10, 0
s_br_a64_eq:      byte "\t\t\t\tb.eq .L", 0
s_br_a64_ne:      byte "\t\t\t\tb.ne .L", 0
s_br_a64_mi:      byte "\t\t\t\tb.mi .L", 0
s_br_a64_pl:      byte "\t\t\t\tb.pl .L", 0
s_br_a64_ls:      byte "\t\t\t\tb.ls .L", 0
s_br_a64_hi:      byte "\t\t\t\tb.hi .L", 0
s_br_a64_gt:      byte "\t\t\t\tb.gt .L", 0
s_br_a64_le:      byte "\t\t\t\tb.le .L", 0
s_br_a64_ge:      byte "\t\t\t\tb.ge .L", 0
s_br_a64_lt:      byte "\t\t\t\tb.lt .L", 0
s_br_x64_ja:      byte "\t\t\t\tja .L", 0
s_br_x64_jbe:     byte "\t\t\t\tjbe .L", 0
s_br_x64_jae:     byte "\t\t\t\tjae .L", 0
s_br_x64_jb:      byte "\t\t\t\tjb .L", 0
s_br_x64_je:      byte "\t\t\t\tje .L", 0
s_br_x64_jne:     byte "\t\t\t\tjne .L", 0
s_br_x64_jp:      byte "\t\t\t\tjp .L", 0
s_lbl_in_arch:    byte "\t\t\t\t.L", 0
s_if_a64_fmov:    byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov ", 0
s_if_a64_fadd:    byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfadd ", 0
s_if_a64_fsub:    byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfsub ", 0
s_if_a64_fmul:    byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmul ", 0
s_if_a64_fdiv:    byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfdiv ", 0
s_if_a64_fcmp:    byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfcmp ", 0
s_if_a64_ldr:     byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tldr ", 0
s_if_a64_str:     byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tstr ", 0
s_elif_x86_movd:  byte "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd ", 0
s_elif_x86_movq:  byte "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq ", 0
s_elif_x86_movss: byte "\t\t\telseif_arch x86", 10, "\t\t\t\tmovss ", 0
s_elif_x86_movsd: byte "\t\t\telseif_arch x86", 10, "\t\t\t\tmovsd ", 0
s_elif_x86_addss: byte "\t\t\telseif_arch x86", 10, "\t\t\t\taddss ", 0
s_elif_x86_subss: byte "\t\t\telseif_arch x86", 10, "\t\t\t\tsubss ", 0
s_elif_x86_mulss: byte "\t\t\telseif_arch x86", 10, "\t\t\t\tmulss ", 0
s_elif_x86_divss: byte "\t\t\telseif_arch x86", 10, "\t\t\t\tdivss ", 0
s_elif_x86_addsd: byte "\t\t\telseif_arch x86", 10, "\t\t\t\taddsd ", 0
s_elif_x86_subsd: byte "\t\t\telseif_arch x86", 10, "\t\t\t\tsubsd ", 0
s_elif_x86_mulsd: byte "\t\t\telseif_arch x86", 10, "\t\t\t\tmulsd ", 0
s_elif_x86_divsd: byte "\t\t\telseif_arch x86", 10, "\t\t\t\tdivsd ", 0
s_elif_x86_ucomiss: byte "\t\t\telseif_arch x86", 10, "\t\t\t\tucomiss ", 0
s_elif_x86_ucomisd: byte "\t\t\telseif_arch x86", 10, "\t\t\t\tucomisd ", 0
s_elif_x86_xorps: byte "\t\t\telseif_arch x86", 10, "\t\t\t\txorps ", 0
s_elif_x86_xorpd: byte "\t\t\telseif_arch x86", 10, "\t\t\t\txorpd ", 0
s_xmm_pfx:        byte "xmm", 0
s_colon32:        byte ":32", 0
s_at_t0:          byte "@t0", 0
s_at_t1:          byte "@t1", 0
s_at_r0:          byte "@r0", 0
s_at_r1:          byte "@r1", 0
s_at_a0:          byte "@a0", 0
s_at_a1:          byte "@a1", 0
s_at_a2:          byte "@a2", 0
s_at_a3:          byte "@a3", 0
s_at_a4:          byte "@a4", 0
s_at_a5:          byte "@a5", 0
s_comma_lbr_at:   byte ", [@", 0
s_lbr_at:         byte "[@", 0
s_comma_at:       byte ", @", 0
s_plus_at:        byte " + @", 0
s_lsl2_rbr:       byte ", lsl #2]", 10, 0
s_lsl3_rbr:       byte ", lsl #3]", 10, 0
s_mul4_rbr:       byte " * 4]", 0
s_mul8_rbr:       byte " * 8]", 0
s_comma_wzr_nl:   byte ", wzr", 10, 0
s_comma_xzr_nl:   byte ", xzr", 10, 0
s_addr_t1_e:      byte "\t\t\taddr_stack @t1, frame.e", 0
s_fp_fneg_32:     byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfneg s0, s0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tpcmpeqd xmm1, xmm1", 10, "\t\t\t\tpslld xmm1, 31", 10, "\t\t\t\txorps xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_fp_fsub_rev_32: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfsub s0, s1, s0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tsubss xmm1, xmm0", 10, "\t\t\t\tmovss xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_fp_fsub_rev_64: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfsub d0, d1, d0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tsubsd xmm1, xmm0", 10, "\t\t\t\tmovsd xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_fp_fdiv_rev_32: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfdiv s0, s1, s0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tdivss xmm1, xmm0", 10, "\t\t\t\tmovss xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_fp_fdiv_rev_64: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfdiv d0, d1, d0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tdivsd xmm1, xmm0", 10, "\t\t\t\tmovsd xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_fp_fneg_64:     byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfneg d0, d0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tpcmpeqd xmm1, xmm1", 10, "\t\t\t\tpsllq xmm1, 63", 10, "\t\t\t\txorpd xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_fp_fcvt_s2d:    byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfcvt d0, s0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tcvtss2sd xmm0, xmm0", 10, "\t\t\tend", 10, 0
s_fp_fcvt_d2s:    byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfcvt s0, d0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tcvtsd2ss xmm0, xmm0", 10, "\t\t\tend", 10, 0
s_st_pfx_8:       byte "\t\t\tmem8[r_s", 0
s_st_pfx_16:      byte "\t\t\tmem16[r_s", 0
s_st_pfx_32:      byte "\t\t\tmem32[r_s", 0
s_st_pfx_64:      byte "\t\t\tmem64[r_s", 0
s_op_eq:          byte " == ", 0
s_op_neq:         byte " ~= ", 0
s_op_ltu:         byte " <u ", 0
s_op_leu:         byte " <=u ", 0
s_op_gtu:         byte " >u ", 0
s_op_geu:         byte " >=u ", 0
s_op_lts:         byte " <s ", 0
s_op_les:         byte " <=s ", 0
s_op_gts:         byte " >s ", 0
s_op_ges:         byte " >=s ", 0
s_if_t0_pfx:      byte "\t\t\tif t0", 0
s_t1_then_nl:     byte "t1 then", 10, 0
s_then_goto_l:    byte " then", 10, "\t\t\t\tgoto .L", 0
s_t1_then_goto_l: byte "t1 then", 10, "\t\t\t\tgoto .L", 0
s_eq_sp:          byte " = ", 0
s_movi_a_pfx:     byte "\t\t\tmovi @a", 0
s_mov_rs_pfx:     byte " := r_s", 0
s_ld_arg_l:       byte " = mem64[stack + frame.l", 0
s_t0_and_imm:     byte "\t\t\tt0 &= ", 0
s_t0_or_imm:      byte "\t\t\tt0 |= ", 0
s_t0_xor_imm:     byte "\t\t\tt0 ^= ", 0
s_r0_eq_imm:      byte "\t\t\tr0 = ", 0
s_r0_mov_rs:      byte "\t\t\tr0 := r_s", 0
s_prov_input:     byte "// @hydro-input kind=", 0
s_prov_hydro:     byte "hydro", 0
s_prov_asm:       byte "asm", 0
s_prov_path:      byte " path=", 0
s_prov_ver:       byte " ver=", 0
s_prov_blake3:    byte " blake3=", 0
s_prov_end:       byte "// @hydro-provenance-end", 10, 0

// ---- Issue #104: Integer div/mod, systems intrinsics, and asm portable strings ----
s_udiv_all:       byte "\t\t\tif t1 == 0 then", 10, "\t\t\t\tt0 = 0", 10, "\t\t\telse", 10, "\t\t\t\tif_arch x86", 10, "\t\t\t\t\tmov rax, @t0", 10, "\t\t\t\t\txor edx, edx", 10, "\t\t\t\t\tdiv @t1", 10, "\t\t\t\t\tmov @t0, rax", 10, "\t\t\t\telseif_arch aarch64", 10, "\t\t\t\t\tudiv @t0, @t0, @t1", 10, "\t\t\t\tend", 10, "\t\t\tend", 10, 0
s_umod_all:       byte "\t\t\tif t1 == 0 then", 10, "\t\t\t\tt0 = 0", 10, "\t\t\telse", 10, "\t\t\t\tif_arch x86", 10, "\t\t\t\t\tmov rax, @t0", 10, "\t\t\t\t\txor edx, edx", 10, "\t\t\t\t\tdiv @t1", 10, "\t\t\t\t\tmov @t0, rdx", 10, "\t\t\t\telseif_arch aarch64", 10, "\t\t\t\t\tudiv @r0, @t0, @t1", 10, "\t\t\t\t\tmsub @t0, @r0, @t1, @t0", 10, "\t\t\t\tend", 10, "\t\t\tend", 10, 0

s_sdiv_1:         byte "\t\t\tif t1 == 0 then", 10, "\t\t\t\tt0 = 0", 10, "\t\t\telse", 10, "\t\t\t\tif_arch x86", 10, "\t\t\t\t\tcmp @t1, -1", 10, "\t\t\t\t\tje .L", 0
s_sdiv_2:         byte 10, "\t\t\t\t\tmov rax, @t0", 10, "\t\t\t\t\tcqo", 10, "\t\t\t\t\tidiv @t1", 10, "\t\t\t\t\tmov @t0, rax", 10, "\t\t\t\t\tjmp .L", 0
s_sdiv_3:         byte 10, "\t\t\t\t.L", 0
s_sdiv_4:         byte ":", 10, "\t\t\t\t\tneg @t0", 10, "\t\t\t\t.L", 0
s_sdiv_5:         byte ":", 10, "\t\t\t\telseif_arch aarch64", 10, "\t\t\t\t\tsdiv @t0, @t0, @t1", 10, "\t\t\t\tend", 10, "\t\t\tend", 10, 0

s_smod_1:         byte "\t\t\tif t1 == 0 then", 10, "\t\t\t\tt0 = 0", 10, "\t\t\telse", 10, "\t\t\t\tif_arch x86", 10, "\t\t\t\t\tcmp @t1, -1", 10, "\t\t\t\t\tje .L", 0
s_smod_2:         byte 10, "\t\t\t\t\tmov rax, @t0", 10, "\t\t\t\t\tcqo", 10, "\t\t\t\t\tidiv @t1", 10, "\t\t\t\t\tmov @t0, rdx", 10, "\t\t\t\t\tjmp .L", 0
s_smod_3:         byte 10, "\t\t\t\t.L", 0
s_smod_4:         byte ":", 10, "\t\t\t\t\txor @t0:32, @t0:32", 10, "\t\t\t\t.L", 0
s_smod_5:         byte ":", 10, "\t\t\t\telseif_arch aarch64", 10, "\t\t\t\t\tsdiv @r0, @t0, @t1", 10, "\t\t\t\t\tmsub @t0, @r0, @t1, @t0", 10, "\t\t\t\tend", 10, "\t\t\tend", 10, 0

s_bswap16:        byte "\t\t\tt0 = bswap16(t0)", 10, 0
s_bswap32:        byte "\t\t\tt0 = bswap32(t0)", 10, 0
s_bswap64:        byte "\t\t\tt0 = bswap64(t0)", 10, 0
s_clz32:          byte "\t\t\tt0 = clz32(t0)", 10, 0
s_clz64:          byte "\t\t\tt0 = clz64(t0)", 10, 0
s_ctz32:          byte "\t\t\tt0 = ctz32(t0)", 10, 0
s_ctz64:          byte "\t\t\tt0 = ctz64(t0)", 10, 0
s_popcnt32:       byte "\t\t\tt0 = popcnt32(t0)", 10, 0
s_popcnt64:       byte "\t\t\tt0 = popcnt64(t0)", 10, 0
s_rol32_pfx:      byte "\t\t\tt0 = rol32(t0, ", 0
s_rol64_pfx:      byte "\t\t\tt0 = rol64(t0, ", 0
s_ror32_pfx:      byte "\t\t\tt0 = ror32(t0, ", 0
s_ror64_pfx:      byte "\t\t\tt0 = ror64(t0, ", 0
s_mul_wu64:       byte "\t\t\tif_arch x86", 10, "\t\t\t\tmov rax, @t1", 10, "\t\t\t\tmul @t0", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\t\tmul @r0, @t1, @t0", 10, "\t\t\t\tumulh @r1, @t1, @t0", 10, "\t\t\tend", 10, "\t\t\tt0 := r0", 10, 0
s_mul_wi64:       byte "\t\t\tif_arch x86", 10, "\t\t\t\tmov rax, @t1", 10, "\t\t\t\timul @t0", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\t\tmul @r0, @t1, @t0", 10, "\t\t\t\tsmulh @r1, @t1, @t0", 10, "\t\t\tend", 10, "\t\t\tt0 := r0", 10, 0
s_dm_u64:         byte "\t\t\tif t0 == 0 then", 10, "\t\t\t\tr0 = 0", 10, "\t\t\t\tr1 = 0", 10, "\t\t\telse", 10, "\t\t\t\tif_arch x86", 10, "\t\t\t\t\tmov rax, @t1", 10, "\t\t\t\t\txor edx, edx", 10, "\t\t\t\t\tdiv @t0", 10, "\t\t\t\telseif_arch aarch64", 10, "\t\t\t\t\tudiv @r0, @t1, @t0", 10, "\t\t\t\t\tmsub @r1, @r0, @t0, @t1", 10, "\t\t\t\tend", 10, "\t\t\tend", 10, "\t\t\tt0 := r0", 10, 0
s_dm_i64_1:       byte "\t\t\tif t0 == 0 then", 10, "\t\t\t\tr0 = 0", 10, "\t\t\t\tr1 = 0", 10, "\t\t\telse", 10, "\t\t\t\tif_arch x86", 10, "\t\t\t\t\tcmp @t0, -1", 10, "\t\t\t\t\tje .L", 0
s_dm_i64_2:       byte 10, "\t\t\t\t\tmov rax, @t1", 10, "\t\t\t\t\tcqo", 10, "\t\t\t\t\tidiv @t0", 10, "\t\t\t\t\tjmp .L", 0
s_dm_i64_3:       byte 10, "\t\t\t\t.L", 0
s_dm_i64_4:       byte ":", 10, "\t\t\t\t\tmov rax, @t1", 10, "\t\t\t\t\tneg rax", 10, "\t\t\t\t\txor edx, edx", 10, "\t\t\t\t.L", 0
s_dm_i64_5:       byte ":", 10, "\t\t\t\telseif_arch aarch64", 10, "\t\t\t\t\tsdiv @r0, @t1, @t0", 10, "\t\t\t\t\tmsub @r1, @r0, @t0, @t1", 10, "\t\t\t\tend", 10, "\t\t\tend", 10, "\t\t\tt0 := r0", 10, 0

s_mmio_r8:        byte "\t\t\tt0 = mmio8[t0]", 10, 0
s_mmio_r16:       byte "\t\t\tt0 = mmio16[t0]", 10, 0
s_mmio_r32:       byte "\t\t\tt0 = mmio32[t0]", 10, 0
s_mmio_r64:       byte "\t\t\tt0 = mmio64[t0]", 10, 0
s_mmio_w8:        byte "\t\t\tmmio8[t1] = t0", 10, 0
s_mmio_w16:       byte "\t\t\tmmio16[t1] = t0", 10, 0
s_mmio_w32:       byte "\t\t\tmmio32[t1] = t0", 10, 0
s_mmio_w64:       byte "\t\t\tmmio64[t1] = t0", 10, 0

s_bar_r:          byte "\t\t\tbarrier.r", 10, 0
s_bar_w:          byte "\t\t\tbarrier.w", 10, 0
s_bar_rw:         byte "\t\t\tbarrier.rw", 10, 0
s_bar_io:         byte "\t\t\tbarrier.io", 10, 0

s_ald_u32:        byte "\t\t\tif_arch x86", 10, "\t\t\t\tmov @t0:32, [@t0]", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\t\tldar @t0:32, [@t0]", 10, "\t\t\tend", 10, 0
s_ald_u64:        byte "\t\t\tif_arch x86", 10, "\t\t\t\tmov @t0, [@t0]", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\t\tldar @t0, [@t0]", 10, "\t\t\tend", 10, 0
s_ast_u32:        byte "\t\t\tif_arch x86", 10, "\t\t\t\tmov [@t1], @t0:32", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\t\tstlr @t0:32, [@t1]", 10, "\t\t\tend", 10, 0
s_ast_u64:        byte "\t\t\tif_arch x86", 10, "\t\t\t\tmov [@t1], @t0", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\t\tstlr @t0, [@t1]", 10, "\t\t\tend", 10, 0

s_cas32_1:        byte "\t\t\tif_arch x86", 10, "\t\t\t\tmov eax, @t1:32", 10, "\t\t\t\tlock cmpxchg [@a0], @t0:32", 10, "\t\t\t\tmov @t0:32, eax", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\t.L", 0
s_cas32_2:        byte ":", 10, "\t\t\t\tldaxr w1, [@a0]", 10, "\t\t\t\tcmp w1, @t1:32", 10, "\t\t\t\tb.ne .L", 0
s_cas32_3:        byte 10, "\t\t\t\tstlxr w2, @t0:32, [@a0]", 10, "\t\t\t\tcbnz w2, .L", 0
s_cas32_4:        byte 10, "\t\t\t\tb .L", 0
s_cas32_5:        byte 10, "\t\t\t.L", 0
s_cas32_6:        byte ":", 10, "\t\t\t\tclrex", 10, "\t\t\t.L", 0
s_cas32_7:        byte ":", 10, "\t\t\t\tmov @t0:32, w1", 10, "\t\t\tend", 10, 0

s_cas64_1:        byte "\t\t\tif_arch x86", 10, "\t\t\t\tmov rax, @t1", 10, "\t\t\t\tlock cmpxchg [@a0], @t0", 10, "\t\t\t\tmov @t0, rax", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\t.L", 0
s_cas64_2:        byte ":", 10, "\t\t\t\tldaxr x1, [@a0]", 10, "\t\t\t\tcmp x1, @t1", 10, "\t\t\t\tb.ne .L", 0
s_cas64_3:        byte 10, "\t\t\t\tstlxr w2, @t0, [@a0]", 10, "\t\t\t\tcbnz w2, .L", 0
s_cas64_4:        byte 10, "\t\t\t\tb .L", 0
s_cas64_5:        byte 10, "\t\t\t.L", 0
s_cas64_6:        byte ":", 10, "\t\t\t\tclrex", 10, "\t\t\t.L", 0
s_cas64_7:        byte ":", 10, "\t\t\t\tmov @t0, x1", 10, "\t\t\tend", 10, 0

s_afa32_1:        byte "\t\t\tif_arch x86", 10, "\t\t\t\tmov eax, @t0:32", 10, "\t\t\t\tlock xadd [@t1], eax", 10, "\t\t\t\tmov @t0:32, eax", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\t.L", 0
s_afa32_2:        byte ":", 10, "\t\t\t\tldaxr w1, [@t1]", 10, "\t\t\t\tadd w2, w1, @t0:32", 10, "\t\t\t\tstlxr w0, w2, [@t1]", 10, "\t\t\t\tcbnz w0, .L", 0
s_afa32_3:        byte 10, "\t\t\t\tmov @t0:32, w1", 10, "\t\t\tend", 10, 0

s_afa64_1:        byte "\t\t\tif_arch x86", 10, "\t\t\t\tmov rax, @t0", 10, "\t\t\t\tlock xadd [@t1], rax", 10, "\t\t\t\tmov @t0, rax", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\t.L", 0
s_afa64_2:        byte ":", 10, "\t\t\t\tldaxr x1, [@t1]", 10, "\t\t\t\tadd x2, x1, @t0", 10, "\t\t\t\tstlxr w0, x2, [@t1]", 10, "\t\t\t\tcbnz w0, .L", 0
s_afa64_3:        byte 10, "\t\t\t\tmov @t0, x1", 10, "\t\t\tend", 10, 0

s_ind12:          byte "\t\t\t", 0
s_let_ind12:      byte "\t\t\tlet ", 0
s_sp_at_sp:       byte " @ ", 0
s_t0_mov_pfx:     byte "\t\t\tt0 := ", 0
s_reg_a0:         byte "a0", 0
s_reg_a1:         byte "a1", 0
s_reg_a2:         byte "a2", 0
s_reg_a3:         byte "a3", 0
s_reg_a4:         byte "a4", 0
s_reg_a5:         byte "a5", 0
s_reg_r0:         byte "r0", 0
s_reg_r1:         byte "r1", 0
s_reg_t0:         byte "t0", 0
s_reg_t1:         byte "t1", 0
s_role_a0:        byte "abi.arg0", 0
s_role_a1:        byte "abi.arg1", 0
s_role_a2:        byte "abi.arg2", 0
s_role_a3:        byte "abi.arg3", 0
s_role_a4:        byte "abi.arg4", 0
s_role_a5:        byte "abi.arg5", 0
s_role_r0:        byte "abi.ret0", 0
s_role_r1:        byte "abi.ret1", 0
s_role_t0:        byte "abi.t0", 0
s_role_t1:        byte "abi.t1", 0

// ---- Direct promoted-register codegen strings ----
s_movi_rs_pfx:    byte "\t\t\tmovi @r_s", 0
s_zext8_rs_1:     byte " = zext8(r_s", 0
s_zext16_rs_1:    byte " = zext16(r_s", 0
s_zext32_rs_1:    byte ":32 := r_s", 0
s_zext32_rs_2:    byte ":32", 10, 0
s_sext8_rs_1:     byte " = sext8(r_s", 0
s_sext16_rs_1:    byte " = sext16(r_s", 0
s_sext32_rs_1:    byte " = sext32(r_s", 0
s_rparen_nl:      byte ")", 10, 0
s_add_eq_sp:      byte " += ", 0
s_sub_eq_sp:      byte " -= ", 0
s_mul_eq_sp:      byte " *= ", 0
s_and_eq_sp:      byte " &= ", 0
s_or_eq_sp:       byte " |= ", 0
s_xor_eq_sp:      byte " ~= ", 0
s_shl_eq_sp:      byte " <<= ", 0
s_shr_eq_sp:      byte " >>= ", 0
s_sar_eq_sp:      byte " >>>= ", 0
s_t0_nl:          byte "t0", 10, 0
s_if_rs_pfx:      byte "\t\t\tif r_s", 0
s_if_rs_z_goto:   byte " == 0 then", 10, "\t\t\t\tgoto .L", 0
s_if_rs_nz_goto:  byte " ~= 0 then", 10, "\t\t\t\tgoto .L", 0
s_if_rs_nz_then:  byte " ~= 0 then", 10, 0
s_t0_add_rs:      byte "\t\t\tt0 += r_s", 0
s_t0_sub_rs:      byte "\t\t\tt0 -= r_s", 0
s_t0_mul_rs:      byte "\t\t\tt0 *= r_s", 0
s_t0_and_rs:      byte "\t\t\tt0 &= r_s", 0
s_t0_or_rs:       byte "\t\t\tt0 |= r_s", 0
s_t0_xor_rs:      byte "\t\t\tt0 ~= r_s", 0
s_one_nl:         byte "1", 10, 0

// ---- Issue #164: Fixed SIMD vector (f32x2..4, i32x2..4, u32x2..4) codegen strings ----
s_hty_f32x2:      byte "f32x2", 0
s_hty_f32x3:      byte "f32x3", 0
s_hty_f32x4:      byte "f32x4", 0
s_hty_i32x2:      byte "i32x2", 0
s_hty_i32x3:      byte "i32x3", 0
s_hty_i32x4:      byte "i32x4", 0
s_hty_u32x2:      byte "u32x2", 0
s_hty_u32x3:      byte "u32x3", 0
s_hty_u32x4:      byte "u32x4", 0
s_u32_lbrack:     byte "u32[", 0
s_vspill_decl:    byte ": u8[16]", 0
s_fpad_pfx:       byte "_fpad: u8[", 0
s_w64_probe_1:    byte "\t\tif_abi win64_x64", 10, "\t\t\tmov @t0, rsp", 10, "\t\t\tmovi @t1, ", 0
s_w64_probe_2:    byte 10, "\t\t\t.L", 0
s_w64_probe_3:    byte ":", 10, "\t\t\tsub @t0, 4096", 10, "\t\t\tmov byte [@t0], 0", 10, "\t\t\tsub @t1, 1", 10, "\t\t\tjnz .L", 0
s_w64_probe_4:    byte 10, "\t\telseif_abi win64_a64", 10, "\t\t\tmov @t0, sp", 10, "\t\t\tmovi @t1, ", 0
s_w64_probe_5:    byte 10, "\t\t\t.L", 0
s_w64_probe_6:    byte ":", 10, "\t\t\tsub @t0, @t0, #4096", 10, "\t\t\tstr xzr, [@t0]", 10, "\t\t\tsubs @t1, @t1, #1", 10, "\t\t\tb.ne .L", 0
s_w64_probe_7:    byte 10, "\t\telse", 10, "\t\tend", 10, 0
s_addr_t0_v:      byte "\t\t\taddr_stack @t0, frame.v", 0
s_addr_t1_v:      byte "\t\t\taddr_stack @t1, frame.v", 0
s_r1_mov_t1:      byte "\t\t\tr1 := t1", 10, 0
s_t0_ld32_t1:     byte "\t\t\tt0 = mem32[t1]", 10, 0
s_t0_ld32_t1_p:   byte "\t\t\tt0 = mem32[t1 + ", 0
s_t1_ld32_t1:     byte "\t\t\tt1 = mem32[t1]", 10, 0
s_t1_ld32_t1_p:   byte "\t\t\tt1 = mem32[t1 + ", 0
s_t1_sext32:      byte "\t\t\tt1 = sext32(t1)", 10, 0

// ---- M3A: Constant-divisor strength reduction + t0:32 dedup strings ----
s_t1_mul_t0:       byte "\t\t\tt1 *= t0", 10, 0
s_t1_shr:          byte "\t\t\tt1 >>= ", 0
s_r1_mul_t0:       byte "\t\t\tr1 *= t0", 10, 0
s_r1_shr:          byte "\t\t\tr1 >>= ", 0
s_r0_sub_t1:       byte "\t\t\tr0 -= t1", 10, 0
s_r0_sub_r1:       byte "\t\t\tr0 -= r1", 10, 0
s_r0_shr1:         byte "\t\t\tr0 >>= 1", 10, 0
s_r0_add_t1:       byte "\t\t\tr0 += t1", 10, 0
s_r0_add_r1:       byte "\t\t\tr0 += r1", 10, 0
s_r0_shr:          byte "\t\t\tr0 >>= ", 0
s_r0_mul_t1:       byte "\t\t\tr0 *= t1", 10, 0
s_r0_mul_r1:       byte "\t\t\tr0 *= r1", 10, 0
s_t0_sub_r0:       byte "\t\t\tt0 -= r0", 10, 0
s_cd_mulhi64_t1:   byte "\t\t\tif_arch x86", 10, "\t\t\t\tmov rax, @t1", 10, "\t\t\t\tmul @t0", 10, "\t\t\t\tmov @t1, rdx", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\t\tumulh @t1, @t1, @t0", 10, "\t\t\tend", 10, 0
s_cd_mulhi64_r1:   byte "\t\t\tif_arch x86", 10, "\t\t\t\tmov rax, @r1", 10, "\t\t\t\tmul @t0", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\t\tumulh @r1, @r1, @t0", 10, "\t\t\tend", 10, 0
s_cd_abs:          byte "\t\t\tt1 = 0", 10, "\t\t\tif t0 <s 0 then", 10, "\t\t\t\tt1 = 1", 10, "\t\t\t\tt0 = -t0", 10, "\t\t\tend", 10, 0
s_cd_t1_xor1:      byte "\t\t\tt1 ~= 1", 10, 0
s_cd_if_t1_nz_then: byte "\t\t\tif t1 ~= 0 then", 10, 0
s_cd_neg_t0_i16:   byte "\t\t\t\tt0 = -t0", 10, 0
s_end_i12:         byte "\t\t\tend", 10, 0
s_cd_intmin_div:   byte "\t\t\tif t0 == t1 then", 10, "\t\t\t\tt0 = 1", 10, "\t\t\telse", 10, "\t\t\t\tt0 = 0", 10, "\t\t\tend", 10, 0
s_cd_intmin_mod:   byte "\t\t\tif t0 == t1 then", 10, "\t\t\t\tt0 = 0", 10, "\t\t\tend", 10, 0
s_r1_eq:           byte "\t\t\tr1 = ", 0
s_movi_r1:         byte "\t\t\tmovi @r1, ", 0
s_dedup_self:      byte "t0:32 := t0:32", 0
s_dedup_zext8:     byte "t0 = zext8(t0)", 0
s_dedup_zext16:    byte "t0 = zext16(t0)", 0
s_dedup_mem8:      byte "t0 = mem8[", 0
s_dedup_mem16:     byte "t0 = mem16[", 0
s_dedup_mem32:     byte "t0 = mem32[", 0
s_vec_ld8_t0:     byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tldr d", 0
s_vec_ld8_a64_t0: byte ", [@t0]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm", 0
s_vec_ld8_x86_t0: byte ", [@t0]", 10, "\t\t\tend", 10, 0
s_vec_ld8_a64_t1: byte ", [@t1]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm", 0
s_vec_ld8_x86_t1: byte ", [@t1]", 10, "\t\t\tend", 10, 0
s_vec_ld12_t0_0:  byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tldr d0, [@t0]", 10, "\t\t\t\tldr s3, [@t0, 8]", 10, "\t\t\t\tins v0.s[2], v3.s[0]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm0, [@t0]", 10, "\t\t\t\tmovd xmm3, [@t0 + 8]", 10, "\t\t\t\tpunpcklqdq xmm0, xmm3", 10, "\t\t\tend", 10, 0
s_vec_ld12_t0_1:  byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tldr d1, [@t0]", 10, "\t\t\t\tldr s3, [@t0, 8]", 10, "\t\t\t\tins v1.s[2], v3.s[0]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm1, [@t0]", 10, "\t\t\t\tmovd xmm3, [@t0 + 8]", 10, "\t\t\t\tpunpcklqdq xmm1, xmm3", 10, "\t\t\tend", 10, 0
s_vec_ld12_t1_0:  byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tldr d0, [@t1]", 10, "\t\t\t\tldr s3, [@t1, 8]", 10, "\t\t\t\tins v0.s[2], v3.s[0]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm0, [@t1]", 10, "\t\t\t\tmovd xmm3, [@t1 + 8]", 10, "\t\t\t\tpunpcklqdq xmm0, xmm3", 10, "\t\t\tend", 10, 0
s_vec_ld12_t1_1:  byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tldr d1, [@t1]", 10, "\t\t\t\tldr s3, [@t1, 8]", 10, "\t\t\t\tins v1.s[2], v3.s[0]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm1, [@t1]", 10, "\t\t\t\tmovd xmm3, [@t1 + 8]", 10, "\t\t\t\tpunpcklqdq xmm1, xmm3", 10, "\t\t\tend", 10, 0
s_vec_ld16_a64:   byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tldr q", 0
s_vec_ld16_x86_t0: byte ", [@t0]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovups xmm", 0
s_vec_ld16_x86_t1: byte ", [@t1]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovups xmm", 0
s_vec_st8_a64:    byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tstr d", 0
s_vec_st8_x86_t0: byte ", [@t0]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq [@t0], xmm", 0
s_vec_st8_x86_t1: byte ", [@t1]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq [@t1], xmm", 0
s_vec_st12_t0_0:  byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tstr d0, [@t0]", 10, "\t\t\t\tdup s3, v0.s[2]", 10, "\t\t\t\tstr s3, [@t0, 8]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq [@t0], xmm0", 10, "\t\t\t\tmovdqa xmm3, xmm0", 10, "\t\t\t\tpsrldq xmm3, 8", 10, "\t\t\t\tmovd [@t0 + 8], xmm3", 10, "\t\t\tend", 10, 0
s_vec_st12_t0_1:  byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tstr d1, [@t0]", 10, "\t\t\t\tdup s3, v1.s[2]", 10, "\t\t\t\tstr s3, [@t0, 8]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq [@t0], xmm1", 10, "\t\t\t\tmovdqa xmm3, xmm1", 10, "\t\t\t\tpsrldq xmm3, 8", 10, "\t\t\t\tmovd [@t0 + 8], xmm3", 10, "\t\t\tend", 10, 0
s_vec_st12_t1_0:  byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tstr d0, [@t1]", 10, "\t\t\t\tdup s3, v0.s[2]", 10, "\t\t\t\tstr s3, [@t1, 8]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq [@t1], xmm0", 10, "\t\t\t\tmovdqa xmm3, xmm0", 10, "\t\t\t\tpsrldq xmm3, 8", 10, "\t\t\t\tmovd [@t1 + 8], xmm3", 10, "\t\t\tend", 10, 0
s_vec_st12_t1_1:  byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tstr d1, [@t1]", 10, "\t\t\t\tdup s3, v1.s[2]", 10, "\t\t\t\tstr s3, [@t1, 8]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq [@t1], xmm1", 10, "\t\t\t\tmovdqa xmm3, xmm1", 10, "\t\t\t\tpsrldq xmm3, 8", 10, "\t\t\t\tmovd [@t1 + 8], xmm3", 10, "\t\t\tend", 10, 0
s_vec_st16_a64:   byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tstr q", 0
s_vec_st16_x86_t0: byte ", [@t0]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovups [@t0], xmm", 0
s_vec_st16_x86_t1: byte ", [@t1]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovups [@t1], xmm", 0
s_vec_splat_0:    byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tdup v0.4s, @t0:32", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd xmm0, @t0:32", 10, "\t\t\t\tpshufd xmm0, xmm0, 0", 10, "\t\t\tend", 10, 0
s_vec_splat_1:    byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tdup v1.4s, @t0:32", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd xmm1, @t0:32", 10, "\t\t\t\tpshufd xmm1, xmm1, 0", 10, "\t\t\tend", 10, 0
s_vec_mov_10:     byte "\t\t\tif_arch aarch64", 10, "\t\t\t\torr v1.16b, v0.16b, v0.16b", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovdqa xmm1, xmm0", 10, "\t\t\tend", 10, 0
s_vec_ext0_t0:    byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tumov @t0:32, v0.s[0]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd @t0:32, xmm0", 10, "\t\t\tend", 10, 0
s_vec_extk_a64:   byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tumov @t0:32, v0.s[", 0
s_vec_extk_x86:   byte "]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tpshufd xmm3, xmm0, ", 0
s_vec_extk_end:   byte 10, "\t\t\t\tmovd @t0:32, xmm3", 10, "\t\t\tend", 10, 0
s_vec_to_t0_lo:   byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tumov @t0, v0.d[0]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq @t0, xmm0", 10, "\t\t\tend", 10, 0
s_vec_to_r0_lo:   byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tumov @r0, v0.d[0]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq @r0, xmm0", 10, "\t\t\tend", 10, 0
s_vec_to_r01:     byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tumov @r0, v0.d[0]", 10, "\t\t\t\tumov @r1, v0.d[1]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq @r0, xmm0", 10, "\t\t\t\tmovdqa xmm3, xmm0", 10, "\t\t\t\tpsrldq xmm3, 8", 10, "\t\t\t\tmovq @r1, xmm3", 10, "\t\t\tend", 10, 0
s_vec_from_r0:    byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tins v0.d[0], @r0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm0, @r0", 10, "\t\t\tend", 10, 0
s_vec_from_r01:   byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tins v0.d[0], @r0", 10, "\t\t\t\tins v0.d[1], @r1", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovq xmm0, @r0", 10, "\t\t\t\tmovq xmm1, @r1", 10, "\t\t\t\tpunpcklqdq xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_fneg:       byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfneg v0.4s, v0.4s", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tpcmpeqd xmm3, xmm3", 10, "\t\t\t\tpslld xmm3, 31", 10, "\t\t\t\txorps xmm0, xmm3", 10, "\t\t\tend", 10, 0
s_vec_ineg:       byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tneg v0.4s, v0.4s", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tpxor xmm3, xmm3", 10, "\t\t\t\tpsubd xmm3, xmm0", 10, "\t\t\t\tmovdqa xmm0, xmm3", 10, "\t\t\tend", 10, 0
s_vec_not:        byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tnot v0.16b, v0.16b", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tpcmpeqd xmm3, xmm3", 10, "\t\t\t\tpxor xmm0, xmm3", 10, "\t\t\tend", 10, 0
s_vec_fadd:       byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfadd v0.4s, v0.4s, v1.4s", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\taddps xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_fsub:       byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfsub v0.4s, v0.4s, v1.4s", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tsubps xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_fmul:       byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmul v0.4s, v0.4s, v1.4s", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmulps xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_fdiv:       byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfdiv v0.4s, v0.4s, v1.4s", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tdivps xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_iadd:       byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tadd v0.4s, v0.4s, v1.4s", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tpaddd xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_isub:       byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tsub v0.4s, v0.4s, v1.4s", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tpsubd xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_imul:       byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tmul v0.4s, v0.4s, v1.4s", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovdqa xmm2, xmm0", 10, "\t\t\t\tpmuludq xmm0, xmm1", 10, "\t\t\t\tpshufd xmm2, xmm2, 245", 10, "\t\t\t\tpshufd xmm3, xmm1, 245", 10, "\t\t\t\tpmuludq xmm2, xmm3", 10, "\t\t\t\tpshufd xmm0, xmm0, 216", 10, "\t\t\t\tpshufd xmm2, xmm2, 216", 10, "\t\t\t\tpunpckldq xmm0, xmm2", 10, "\t\t\tend", 10, 0
s_vec_fmin:       byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmin v0.4s, v0.4s, v1.4s", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tminps xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_fmax:       byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmax v0.4s, v0.4s, v1.4s", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmaxps xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_smin:       byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tsmin v0.4s, v0.4s, v1.4s", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovdqa xmm2, xmm0", 10, "\t\t\t\tpcmpgtd xmm2, xmm1", 10, "\t\t\t\tmovdqa xmm3, xmm2", 10, "\t\t\t\tpand xmm3, xmm1", 10, "\t\t\t\tpandn xmm2, xmm0", 10, "\t\t\t\tpor xmm3, xmm2", 10, "\t\t\t\tmovdqa xmm0, xmm3", 10, "\t\t\tend", 10, 0
s_vec_smax:       byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tsmax v0.4s, v0.4s, v1.4s", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovdqa xmm2, xmm0", 10, "\t\t\t\tpcmpgtd xmm2, xmm1", 10, "\t\t\t\tmovdqa xmm3, xmm2", 10, "\t\t\t\tpand xmm3, xmm0", 10, "\t\t\t\tpandn xmm2, xmm1", 10, "\t\t\t\tpor xmm3, xmm2", 10, "\t\t\t\tmovdqa xmm0, xmm3", 10, "\t\t\tend", 10, 0
s_vec_umin:       byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tumin v0.4s, v0.4s, v1.4s", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tpcmpeqd xmm3, xmm3", 10, "\t\t\t\tpslld xmm3, 31", 10, "\t\t\t\tmovdqa xmm2, xmm0", 10, "\t\t\t\tpxor xmm2, xmm3", 10, "\t\t\t\tpxor xmm3, xmm1", 10, "\t\t\t\tpcmpgtd xmm2, xmm3", 10, "\t\t\t\tmovdqa xmm3, xmm2", 10, "\t\t\t\tpand xmm3, xmm1", 10, "\t\t\t\tpandn xmm2, xmm0", 10, "\t\t\t\tpor xmm3, xmm2", 10, "\t\t\t\tmovdqa xmm0, xmm3", 10, "\t\t\tend", 10, 0
s_vec_umax:       byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tumax v0.4s, v0.4s, v1.4s", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tpcmpeqd xmm3, xmm3", 10, "\t\t\t\tpslld xmm3, 31", 10, "\t\t\t\tmovdqa xmm2, xmm0", 10, "\t\t\t\tpxor xmm2, xmm3", 10, "\t\t\t\tpxor xmm3, xmm1", 10, "\t\t\t\tpcmpgtd xmm2, xmm3", 10, "\t\t\t\tmovdqa xmm3, xmm2", 10, "\t\t\t\tpand xmm3, xmm0", 10, "\t\t\t\tpandn xmm2, xmm1", 10, "\t\t\t\tpor xmm3, xmm2", 10, "\t\t\t\tmovdqa xmm0, xmm3", 10, "\t\t\tend", 10, 0
s_vec_swz_a64_p:  byte "\t\t\tif_arch aarch64", 10, 0
s_vec_swz_ins1:   byte "\t\t\t\tins v2.s[", 0
s_vec_swz_ins2:   byte "], v0.s[", 0
s_vec_swz_ins3:   byte "]", 10, 0
s_vec_swz_x86:    byte "\t\t\t\torr v0.16b, v2.16b, v2.16b", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tpshufd xmm0, xmm0, ", 0
s_vec_feq_a64:    byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfcmeq v0.4s, v0.4s, v1.4s", 10, 0
s_vec_ieq_a64:    byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tcmeq v0.4s, v0.4s, v1.4s", 10, 0
s_vec_eq_a64_2:   byte "\t\t\t\tumov @t0:32, v0.s[0]", 10, "\t\t\t\tumov @t1:32, v0.s[1]", 10, "\t\t\t\tand @t0:32, @t0:32, @t1:32", 10, "\t\t\t\tand @t0:32, @t0:32, 1", 10, 0
s_vec_eq_a64_3:   byte "\t\t\t\tumov @t0:32, v0.s[0]", 10, "\t\t\t\tumov @t1:32, v0.s[1]", 10, "\t\t\t\tand @t0:32, @t0:32, @t1:32", 10, "\t\t\t\tumov @t1:32, v0.s[2]", 10, "\t\t\t\tand @t0:32, @t0:32, @t1:32", 10, "\t\t\t\tand @t0:32, @t0:32, 1", 10, 0
s_vec_eq_a64_4:   byte "\t\t\t\tuminv s0, v0.4s", 10, "\t\t\t\tumov @t0:32, v0.s[0]", 10, "\t\t\t\tand @t0:32, @t0:32, 1", 10, 0
s_vec_feq_x86:    byte "\t\t\telseif_arch x86", 10, "\t\t\t\tcmpps xmm0, xmm1, 0", 10, "\t\t\t\tmovmskps @t0:32, xmm0", 10, "\t\t\tend", 10, 0
s_vec_ieq_x86:    byte "\t\t\telseif_arch x86", 10, "\t\t\t\tpcmpeqd xmm0, xmm1", 10, "\t\t\t\tmovmskps @t0:32, xmm0", 10, "\t\t\tend", 10, 0
s_vec_eq_fin_2:   byte "\t\t\tif_arch x86", 10, "\t\t\t\tand @t0:32, 3", 10, "\t\t\t\tcmp @t0:32, 3", 10, "\t\t\t\tsete r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\tend", 10, 0
s_vec_eq_fin_3:   byte "\t\t\tif_arch x86", 10, "\t\t\t\tand @t0:32, 7", 10, "\t\t\t\tcmp @t0:32, 7", 10, "\t\t\t\tsete r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\tend", 10, 0
s_vec_eq_fin_4:   byte "\t\t\tif_arch x86", 10, "\t\t\t\tand @t0:32, 15", 10, "\t\t\t\tcmp @t0:32, 15", 10, "\t\t\t\tsete r10b", 10, "\t\t\t\tmovzx @t0:32, r10b", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\tend", 10, 0
s_vec_fdot_2:     byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tdup s1, v0.s[1]", 10, "\t\t\t\tfadd s0, s0, s1", 10, "\t\t\t\tfmov @t0:32, s0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tpshufd xmm1, xmm0, 1", 10, "\t\t\t\taddss xmm0, xmm1", 10, "\t\t\t\tmovd @t0:32, xmm0", 10, "\t\t\tend", 10, 0
s_vec_fdot_3:     byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov s2, s0", 10, "\t\t\t\tdup s1, v0.s[1]", 10, "\t\t\t\tfadd s2, s2, s1", 10, "\t\t\t\tdup s1, v0.s[2]", 10, "\t\t\t\tfadd s2, s2, s1", 10, "\t\t\t\tfmov @t0:32, s2", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tpshufd xmm1, xmm0, 1", 10, "\t\t\t\taddss xmm0, xmm1", 10, "\t\t\t\tpshufd xmm1, xmm0, 2", 10, "\t\t\t\taddss xmm0, xmm1", 10, "\t\t\t\tmovd @t0:32, xmm0", 10, "\t\t\tend", 10, 0
s_vec_fdot_4:     byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmov s2, s0", 10, "\t\t\t\tdup s1, v0.s[1]", 10, "\t\t\t\tfadd s2, s2, s1", 10, "\t\t\t\tdup s1, v0.s[2]", 10, "\t\t\t\tfadd s2, s2, s1", 10, "\t\t\t\tdup s1, v0.s[3]", 10, "\t\t\t\tfadd s2, s2, s1", 10, "\t\t\t\tfmov @t0:32, s2", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tpshufd xmm1, xmm0, 1", 10, "\t\t\t\taddss xmm0, xmm1", 10, "\t\t\t\tpshufd xmm1, xmm0, 2", 10, "\t\t\t\taddss xmm0, xmm1", 10, "\t\t\t\tpshufd xmm1, xmm0, 3", 10, "\t\t\t\taddss xmm0, xmm1", 10, "\t\t\t\tmovd @t0:32, xmm0", 10, "\t\t\tend", 10, 0
s_vec_idot_2:     byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tumov @t0:32, v0.s[0]", 10, "\t\t\t\tumov @t1:32, v0.s[1]", 10, "\t\t\t\tadd @t0:32, @t0:32, @t1:32", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd @t0:32, xmm0", 10, "\t\t\t\tpshufd xmm1, xmm0, 1", 10, "\t\t\t\tmovd @t1:32, xmm1", 10, "\t\t\t\tadd @t0:32, @t1:32", 10, "\t\t\tend", 10, 0
s_vec_idot_3:     byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tumov @t0:32, v0.s[0]", 10, "\t\t\t\tumov @t1:32, v0.s[1]", 10, "\t\t\t\tadd @t0:32, @t0:32, @t1:32", 10, "\t\t\t\tumov @t1:32, v0.s[2]", 10, "\t\t\t\tadd @t0:32, @t0:32, @t1:32", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd @t0:32, xmm0", 10, "\t\t\t\tpshufd xmm1, xmm0, 1", 10, "\t\t\t\tmovd @t1:32, xmm1", 10, "\t\t\t\tadd @t0:32, @t1:32", 10, "\t\t\t\tpshufd xmm1, xmm0, 2", 10, "\t\t\t\tmovd @t1:32, xmm1", 10, "\t\t\t\tadd @t0:32, @t1:32", 10, "\t\t\tend", 10, 0
s_vec_idot_4:     byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tumov @t0:32, v0.s[0]", 10, "\t\t\t\tumov @t1:32, v0.s[1]", 10, "\t\t\t\tadd @t0:32, @t0:32, @t1:32", 10, "\t\t\t\tumov @t1:32, v0.s[2]", 10, "\t\t\t\tadd @t0:32, @t0:32, @t1:32", 10, "\t\t\t\tumov @t1:32, v0.s[3]", 10, "\t\t\t\tadd @t0:32, @t0:32, @t1:32", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd @t0:32, xmm0", 10, "\t\t\t\tpshufd xmm1, xmm0, 1", 10, "\t\t\t\tmovd @t1:32, xmm1", 10, "\t\t\t\tadd @t0:32, @t1:32", 10, "\t\t\t\tpshufd xmm1, xmm0, 2", 10, "\t\t\t\tmovd @t1:32, xmm1", 10, "\t\t\t\tadd @t0:32, @t1:32", 10, "\t\t\t\tpshufd xmm1, xmm0, 3", 10, "\t\t\t\tmovd @t1:32, xmm1", 10, "\t\t\t\tadd @t0:32, @t1:32", 10, "\t\t\tend", 10, 0
