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
REG_SEL_RET0    = 18    // sentinel for abi.ret0 in emit_spec_expr (direct-IR leaf regalloc)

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

// Caller-owned temporary homes, shared by all expression and statement emitters.
struct TempHomes, layout=c
	regs: u8[64]
	assembly: u64
	target: u64
end
assert TempHomes.regs == 0

// Stack-allocated analysis context passed as arg4 to analyze_slots
struct SlotCtx, layout=c
	tick:     u64
	in_defer: u64
end
assert SlotCtx.SIZE == 16
SLOT_FLG_NONSCALAR = 1
SLOT_FLG_ADDR      = 2
SLOT_FLG_FLOAT     = 4
SLOT_FLG_SIGNED    = 8
SLOT_FLG_REG       = 16

// Dense match jump table record (40 bytes)
struct JtDesc, layout=c
    next:      u64      // next JtDesc* or 0
    jt_id:     u64      // 1-based module-unique jump table ID
    fn_sym_id: u64      // owning function Sym ID (for `<fn>__jt_<id>`)
    span:      u64      // table length (1..513)
    entries:   u64      // pointer to u64[span] target label numbers
end
assert JtDesc.SIZE == 40

include once "emit_slots.asm"
include once "emit_expr.asm"
include once "emit_stmt.asm"

// ---- Top-Level Struct & Function Emitters ----

contract emit_safe_ident
	inputs abi.arg0, abi.arg1, state
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
emit_safe_ident:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, names @ abi.arg2, idx @ abi.arg3, c @ abi.t0, other @ abi.t1
		let name @ abi.s0, length @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			name := a0
			length := a1
			if length <u 2 then
				goto .write
			end
			if length >u 3 then
				c = mem32[name]
				c &= 0xffffff
				movi @other, 0x5f685f // _h_: keep generated names injective
				if c == other then
					goto .escape
				end
			end
			// Numbered register families: one or two decimal digits, no leading zero.
			idx = 1
			c = mem8[name]
			c |= 32
			names = 31
			if length >=u 4 then
				other = mem16[name + 1]
				idx = 0x2020
				other |= idx
				idx = 0x6d6d // mm
				if other ~= idx then
					goto .literal
				end
				idx = 3
				if c == 120 then
					names = 15
				elseif c == 121 then
					names = 15
				elseif c ~= 122 then
					goto .literal
				end
			else
				match c
				when 98, 100, 104, 113, 115, 118 then // b d h q s v
					names = 31
				when 119, 120 then // w x
					names = 30
				when 107 then // k
					names = 7
				else
					goto .literal
				end
			end
			c = mem8[name + idx]
			c -= 48
			if c >u 9 then
				goto .literal
			end
			idx += 1
			if idx <u length then
				if c == 0 then
					goto .literal
				end
				other = mem8[name + idx]
				other -= 48
				if other >u 9 then
					goto .literal
				end
				idx += 1
				if idx ~= length then
					goto .literal
				end
				idx = 10
				c *= idx
				c += other
			end
			if c <=u names then
				goto .escape
			end
		.literal:
			addr.near @names, s_reserved
		.next:
			c = mem8[names]
			if c == 0 then
				goto .write
			end
			idx = 0
			while idx <u length do
				c = mem8[names]
				other = mem8[name + idx]
				if other >=u 65 then
					if other <=u 90 then
						other += 32
					end
				end
				if c ~= other then
					break
				end
				names += 1
				idx += 1
			end
			c = mem8[names]
			if idx == length then
				if c == 0 then
					goto .escape
				end
			end
			while c ~= 0 do
				names += 1
				c = mem8[names]
			end
			names += 1
			goto .next
		.escape:
			addr.near @a0, s_escape
			invoke hsys.out_cstr
		.write:
			a0 := name
			a1 := length
			invoke hsys.out_bytes
		end
		ret
	end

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
                    invoke emit_slots.repr_type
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
            invoke emit_slots.repr_type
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
                    invoke hsys.out_cstr
                    a0 = mem32[s_np + defs.AstNode.d]
                    invoke emit_expr.sym_name
                    invoke hsys.out_nl
                    s_cur = mem32[s_np + defs.AstNode.a]
                    while s_cur ~= 0 do
                        a0 := s_cur
                        invoke parser.node_ptr
                        s_fp := r0
                        addr.near @a0, s_hydro_ufld_pfx
                        invoke hsys.out_cstr
                        a0 = mem64[s_fp + defs.AstNode.ptr]
                        a1 = mem64[s_fp + defs.AstNode.len]
                        invoke hsys.out_bytes
                        addr.near @a0, s_colon_sp
                        invoke hsys.out_cstr
                        a0 = mem32[s_fp + defs.AstNode.type_id]
                        if a0 == 0 then
                            a0 = mem32[s_fp + defs.AstNode.a]
                            invoke parser.node_ptr
                            a0 = mem32[r0 + defs.AstNode.type_id]
                        end
                        invoke emit_slots.hydro_type
                        invoke hsys.out_nl
                        s_cur = mem32[s_fp + defs.AstNode.next]
                    end
                    addr.near @a0, s_hydro_end_nl
                    invoke hsys.out_cstr
                end
                addr.near @a0, s_struct_pfx
                invoke hsys.out_cstr
                a0 = mem32[s_np + defs.AstNode.d]
                invoke emit_expr.sym_name
                addr.near @a0, s_layout_c
                invoke hsys.out_cstr
                s_cur = mem32[s_td + defs.TypeDesc.size]
                s_fp = mem32[s_td + defs.TypeDesc.align]
                if s_fp >=u 8 then
                    addr.near @a0, s_union_a64
                    invoke hsys.out_cstr
                    if s_cur >u 8 then
                        addr.near @a0, s_union_r_pfx
                        invoke hsys.out_cstr
                        a0 := s_cur
                        a0 -= 8
                        invoke hsys.out_u64
                        addr.near @a0, s_rbrack_nl0
                        invoke hsys.out_cstr
                    end
                elseif s_fp >=u 4 then
                    addr.near @a0, s_union_a32
                    invoke hsys.out_cstr
                    if s_cur >u 4 then
                        addr.near @a0, s_union_r_pfx
                        invoke hsys.out_cstr
                        a0 := s_cur
                        a0 -= 4
                        invoke hsys.out_u64
                        addr.near @a0, s_rbrack_nl0
                        invoke hsys.out_cstr
                    end
                elseif s_fp >=u 2 then
                    addr.near @a0, s_union_a16
                    invoke hsys.out_cstr
                    if s_cur >u 2 then
                        addr.near @a0, s_union_r_pfx
                        invoke hsys.out_cstr
                        a0 := s_cur
                        a0 -= 2
                        invoke hsys.out_u64
                        addr.near @a0, s_rbrack_nl0
                        invoke hsys.out_cstr
                    end
                else
                    if s_cur ~= 0 then
                        addr.near @a0, s_union_r_pfx
                        invoke hsys.out_cstr
                        a0 := s_cur
                        invoke hsys.out_u64
                        addr.near @a0, s_rbrack_nl0
                        invoke hsys.out_cstr
                    end
                end
                addr.near @a0, s_end_top
                invoke hsys.out_cstr
                addr.near @a0, s_assert_pfx
                invoke hsys.out_cstr
                a0 = mem32[s_np + defs.AstNode.d]
                invoke emit_expr.sym_name
                addr.near @a0, s_dot_size_eq
                invoke hsys.out_cstr
                a0 = mem32[s_td + defs.TypeDesc.size]
                invoke hsys.out_u64
                invoke hsys.out_nl
                invoke hsys.out_nl
                goto .struct_done
            end

            // struct <Name>[, layout=c]
            addr.near @a0, s_struct_pfx
            invoke hsys.out_cstr
            a0 = mem32[s_np + defs.AstNode.d]
            invoke emit_expr.sym_name
            a0 = mem32[s_np + defs.AstNode.flags]
            a0 &= defs.NFLG_PACKED
            if a0 ~= 0 then
                invoke hsys.out_nl
            else
                addr.near @a0, s_layout_c
                invoke hsys.out_cstr
            end

            // Fields (with lossless trailing `// hydro: <HydroType>` whenever Hydro type differs from Sapphire storage primitive)
            s_cur = mem32[s_np + defs.AstNode.a]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_fp := r0
                addr.near @a0, s_c_ind4
                invoke hsys.out_cstr
                a0 = mem64[s_fp + defs.AstNode.ptr]
                a1 = mem64[s_fp + defs.AstNode.len]
				s_cur = mem32[s_np + defs.AstNode.flags]
				s_cur &= defs.NFLG_EXPORT
				if s_cur ~= 0 then
					invoke hsys.out_bytes
				else
					invoke emit_safe_ident
				end
                addr.near @a0, s_colon_sp
                invoke hsys.out_cstr
                a0 = mem32[s_fp + defs.AstNode.type_id]
                if a0 == 0 then
                    a0 = mem32[s_fp + defs.AstNode.a]
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                end
                mem64[stack + frame.ftid] = a0
                invoke emit_slots.sapphire_type
                a0 = mem64[stack + frame.ftid]
                invoke emit_slots.repr_type
                a1 = mem32[r0 + defs.TypeDesc.kind]
                a0 = mem64[stack + frame.ftid]
                if a1 == defs.TY_UINT then
                    if a0 == defs.TY_ID_USIZE then
                        addr.near @a0, s_hydro_cmt
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.ftid]
                        invoke emit_slots.hydro_type
                    end
                elseif a1 ~= defs.TY_STRUCT then
                    addr.near @a0, s_hydro_cmt
                    invoke hsys.out_cstr
                    a0 = mem64[stack + frame.ftid]
                    invoke emit_slots.hydro_type
                end
                invoke hsys.out_nl
                s_cur = mem32[s_fp + defs.AstNode.next]
            end

            addr.near @a0, s_end_top
            invoke hsys.out_cstr

            // assert <Name>.SIZE == <size>
            addr.near @a0, s_assert_pfx
            invoke hsys.out_cstr
            a0 = mem32[s_np + defs.AstNode.d]
            invoke emit_expr.sym_name
            addr.near @a0, s_dot_size_eq
            invoke hsys.out_cstr
            a0 = mem32[s_td + defs.TypeDesc.size]
            invoke hsys.out_u64
            invoke hsys.out_nl

            // assert <Name>.<field> == <offset>
            s_cur = mem32[s_np + defs.AstNode.a]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_fp := r0
                addr.near @a0, s_assert_pfx
                invoke hsys.out_cstr
                a0 = mem32[s_np + defs.AstNode.d]
                invoke emit_expr.sym_name
                a0 = 46 // '.'
                invoke hsys.out_ch
                a0 = mem64[s_fp + defs.AstNode.ptr]
                a1 = mem64[s_fp + defs.AstNode.len]
				s_cur = mem32[s_np + defs.AstNode.flags]
				s_cur &= defs.NFLG_EXPORT
				if s_cur ~= 0 then
					invoke hsys.out_bytes
				else
					invoke emit_safe_ident
				end
                addr.near @a0, s_sp_eqeq_sp
                invoke hsys.out_cstr
                a0 = mem64[s_fp + defs.AstNode.val]
                invoke hsys.out_u64
                invoke hsys.out_nl
                s_cur = mem32[s_fp + defs.AstNode.next]
            end
            invoke hsys.out_nl
        .struct_done:
        end
        ret
    end

// Both the contract pass and the body pass visit functions independently.
contract read_limits
	inputs abi.arg0, state
	outputs none
	clobbers abi.arg0, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
read_limits:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, op @ abi.t0, value @ abi.t1
		frame save abi.lr, align 16
			value = 0
			mem64[state + defs.State.cur_fn_has_stack_max] = value
			mem64[state + defs.State.cur_fn_has_spills_max] = value
			mem64[state + defs.State.cur_fn_calls_none] = value
			mem64[state + defs.State.cur_fn_allocs_none] = value
			mem64[state + defs.State.cur_fn_syscalls_none] = value
			mem64[state + defs.State.cur_fn_trusted] = value
			a0 = mem32[a0 + defs.AstNode.c]
			if a0 ~= 0 then
				invoke parser.node_ptr
				a0 = mem32[r0 + defs.AstNode.a]
				while a0 ~= 0 do
					invoke parser.node_ptr
					op = mem32[r0 + defs.AstNode.kind]
					if op ~= defs.NK_FN_CONTRACT then
						break
					end
					op = mem32[r0 + defs.AstNode.op]
					value = 1
					match op
					when defs.FNC_STACK_MAX then
						mem64[state + defs.State.cur_fn_has_stack_max] = value
						value = mem64[r0 + defs.AstNode.val]
						mem64[state + defs.State.cur_fn_stack_max] = value
					when defs.FNC_SPILLS then
						mem64[state + defs.State.cur_fn_has_spills_max] = value
						value = mem64[r0 + defs.AstNode.val]
						mem64[state + defs.State.cur_fn_spills_max] = value
					when defs.FNC_CALLS_NONE then
						mem64[state + defs.State.cur_fn_calls_none] = value
					when defs.FNC_ALLOCS_NONE then
						mem64[state + defs.State.cur_fn_allocs_none] = value
					when defs.FNC_SYSCALLS_NONE then
						mem64[state + defs.State.cur_fn_syscalls_none] = value
					when defs.FNC_TRUSTED then
						mem64[state + defs.State.cur_fn_trusted] = value
					end
					a0 = mem32[r0 + defs.AstNode.next]
				end
			end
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
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, tmp @ abi.t0
        let s_sym @ abi.s0, s_i @ abi.s1, s_n @ abi.s2, s_np @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(words: u64), align 16
            invoke parser.node_ptr
            s_np := r0
            s_i = mem32[s_np + defs.AstNode.d]
            a0 := s_i
            invoke sema.sym_ptr
            s_sym := r0

            a0 := s_np
            invoke read_limits
            // Auto-emit `// hydro: function <name_or_Type.method>(...)[: ret]` for exported functions
            a0 = mem32[s_np + defs.AstNode.flags]
            a0 &= defs.NFLG_EXPORT
            if a0 ~= 0 then
                addr.near @a0, s_hydro_fn_pfx
                invoke hsys.out_cstr
                a0 = mem32[s_sym + defs.Sym.kind]
                if a0 == defs.SYMK_METHOD then
                    a0 = mem32[s_sym + defs.Sym.slot]
                    invoke sema.sym_ptr
                    a1 = mem64[r0 + defs.Sym.name_len]
                    a0 = mem64[r0 + defs.Sym.name_ptr]
                    invoke hsys.out_bytes
                    a0 = 46 // '.'
                    invoke hsys.out_ch
                    a1 = mem64[s_sym + defs.Sym.name_len]
                    a0 = mem64[s_sym + defs.Sym.name_ptr]
                    invoke hsys.out_bytes
                else
                    a0 := s_i
                    invoke emit_expr.sym_name
                end
                a0 = 40 // '('
                invoke hsys.out_ch

                // Params
                s_n = mem32[s_np + defs.AstNode.a]
                s_i = 0
                while s_n ~= 0 do
                    if s_i ~= 0 then
                        addr.near @a0, s_comma_sp
                        invoke hsys.out_cstr
                    end
                    a0 := s_n
                    invoke parser.node_ptr
                    s_n := r0
                    a1 = mem64[s_n + defs.AstNode.len]
                    a0 = mem64[s_n + defs.AstNode.ptr]
                    invoke hsys.out_bytes
                    addr.near @a0, s_colon_sp
                    invoke hsys.out_cstr
                    a0 = mem32[s_n + defs.AstNode.type_id]
                    invoke emit_slots.hydro_type
                    s_n = mem32[s_n + defs.AstNode.next]
                    s_i = 1
                end
                a0 = 41 // ')'
                invoke hsys.out_ch

                // Return type(s)
                a0 = mem32[s_sym + defs.Sym.type_id]
                s_n = mem32[s_sym + defs.Sym.ret2_type_id]
                if a0 ~= defs.TY_ID_VOID then
                    addr.near @a0, s_colon_sp
                    invoke hsys.out_cstr
                    if s_n ~= 0 then
                        a0 = 40 // '('
                        invoke hsys.out_ch
                        a0 = mem32[s_sym + defs.Sym.type_id]
                        invoke emit_slots.hydro_type
                        addr.near @a0, s_comma_sp
                        invoke hsys.out_cstr
                        a0 := s_n
                        invoke emit_slots.hydro_type
                        a0 = 41 // ')'
                        invoke hsys.out_ch
                    else
                        a0 = mem32[s_sym + defs.Sym.type_id]
                        invoke emit_slots.hydro_type
                    end
                end
                invoke hsys.out_nl
                s_i = mem32[s_np + defs.AstNode.d]
            end

            a0 := s_np
            invoke emit_slots.param_words
            mem64[stack + frame.words] = r0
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

            tmp = mem64[stack + frame.words]
            if tmp == 7 then
                tmp = mem32[s_sym + defs.Sym.flags]
                tmp &= defs.SFLG_EXPORT_C | defs.SFLG_EXTERN_C
                if tmp ~= 0 then
                    a0 := s_i
                    a1 := s_n
                    invoke seven_contract
                    goto .fc_done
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
				a3 = mem64[stack + frame.words]
				invoke emit_contract_blk
                goto .fc_done
            elseif tmp == defs.ABI_PORTABLE then
                if s_n == 0 then
                    // Portable tight GP: abi.volatile_gp on x86-64 (identical set),
                    // explicit physical x0..x5,x9,x10 on AArch64 (keeps tightness while lint-clean).
                    addr.near @a0, s_if_arch_x86
                    invoke hsys.out_cstr
                    tmp = mem64[stack + frame.words]
                    if tmp >=u 5 then
                        addr.near @a0, s_if_abi_win64
                        invoke hsys.out_cstr
                        a0 := s_i
                        a1 = 3
                        a2 = 3
						a3 = mem64[stack + frame.words]
						invoke emit_contract_blk
                        addr.near @a0, s_else_nl_col0
                        invoke hsys.out_cstr
                        a0 := s_i
                        a1 = 3
                        a2 = 0
						a3 = mem64[stack + frame.words]
						invoke emit_contract_blk
                        addr.near @a0, s_end_nl_col0
                        invoke hsys.out_cstr
                    else
                        a0 := s_i
                        a1 = 3
                        a2 = 2
						a3 = mem64[stack + frame.words]
						invoke emit_contract_blk
                    end
                    addr.near @a0, s_else_nl_col0
                    invoke hsys.out_cstr
                    a0 := s_i
                    a1 = 4
                    a2 = 0
					a3 = mem64[stack + frame.words]
					invoke emit_contract_blk
                    addr.near @a0, s_end_nl_col0
                    invoke hsys.out_cstr
                    goto .fc_done
                end
                tmp = mem64[stack + frame.words]
                if tmp >=u 5 then
                    // Portable wide/FP with >=5 args: win64_x64 has only 4 GP arg regs
                    addr.near @a0, s_if_abi_win64
                    invoke hsys.out_cstr
                    a0 := s_i
                    a1 := s_n
                    a2 = 3
					a3 = mem64[stack + frame.words]
					invoke emit_contract_blk
                    addr.near @a0, s_else_nl_col0
                    invoke hsys.out_cstr
                    a0 := s_i
                    a1 := s_n
                    a2 = 0
					a3 = mem64[stack + frame.words]
					invoke emit_contract_blk
                    addr.near @a0, s_end_nl_col0
                    invoke hsys.out_cstr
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
            a3 = mem64[stack + frame.words]
			invoke emit_contract_blk
        .fc_done:
        end
        ret
    end

// A negative clobber kind selects an abstract function-pointer contract.
contract seven_contract
	inputs abi.arg0, abi.arg1, state
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
seven_contract:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let id @ abi.s0, kind @ abi.s1, words @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			id := a0
			kind := a1
			words = 4
			addr.near @a0, s_if_abi_win64
		.loop:
			invoke hsys.out_cstr
			a0 := id
			a2 = 2
			if kind <s 0 then
				a1 := words
				invoke emit_cb_one
			else
				a1 := kind
				if words == 7 then
					a2 |= 4
				end
				a3 := words
				invoke emit_contract_blk
			end
			if words == 4 then
				words = 6
				addr.near @a0, .x86
				goto .loop
			elseif words == 6 then
				words = 7
				addr.near @a0, s_else_nl_col0
				goto .loop
			end
			addr.near @a0, s_end_nl_col0
			invoke hsys.out_cstr
		end
		ret
	end
.x86: byte "elseif_arch x86", 10, 0

// emit_contract_blk(sym_id: arg0, clob_kind: arg1, mode: arg2, argument_words: arg3)
// mode bit0 = win64_x64, bit1 = indent, bit2 = native AArch64 seventh word
contract emit_contract_blk
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_contract_blk:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let s_sid @ abi.s0, s_sym @ abi.s1, s_clob @ abi.s2, s_mode @ abi.s3, s_i @ abi.s4
        let tmp @ abi.t0, tmp2 @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(words: u64, sec_n: u64), align 16
            s_sid := a0
            s_clob := a1
            s_mode := a2
            mem64[stack + frame.words] = a3
            invoke sema.sym_ptr
            s_sym := r0

            tmp := s_mode
            tmp &= 2
            if tmp ~= 0 then
                addr.near @a0, s_c_ind4
                invoke hsys.out_cstr
            end
            addr.near @a0, s_contract_pfx
            invoke hsys.out_cstr
            a0 := s_sid
            invoke emit_expr.sym_name
            invoke hsys.out_nl

            // inputs
            tmp := s_mode
            tmp &= 2
            if tmp ~= 0 then
                addr.near @a0, s_c_ind4
                invoke hsys.out_cstr
            end
            addr.near @a0, s_inputs_pfx
            invoke hsys.out_cstr
            tmp = mem64[stack + frame.words]
            tmp2 := s_mode
            tmp2 &= 1
            if tmp2 ~= 0 then
                if tmp >u 4 then
                    tmp = 4
                end
            end
            // >6 internal params use 5 GP args + arg5 pack pointer => at most 6 contract inputs
            if tmp >u 6 then
                tmp = 6
            end
            if tmp == 0 then
                tmp2 = mem32[s_sym + defs.Sym.flags]
                tmp2 &= defs.SFLG_PIN_READ
                if tmp2 == 0 then
                    addr.near @a0, s_none_nl
                    invoke hsys.out_cstr
                else
                    s_i = mem64[state + defs.State.pin_head]
                    if s_i == 0 then
                        addr.near @a0, s_none_nl
                        invoke hsys.out_cstr
                    else
                        tmp = 0
                        while s_i ~= 0 do
                            if tmp ~= 0 then
                                addr.near @a0, s_comma_sp
                                invoke hsys.out_cstr
                            end
                            a0 := s_i
                            invoke sema.sym_ptr
                            a1 = mem64[r0 + defs.Sym.name_len]
                            a0 = mem64[r0 + defs.Sym.name_ptr]
                            invoke hsys.out_bytes
                            a0 := s_i
                            invoke sema.sym_ptr
                            s_i = mem64[r0 + defs.Sym.aux]
                            tmp = 1
                        end
                        invoke hsys.out_nl
                    end
                end
            else
                s_i = 0
                while s_i <u tmp do
                    if s_i ~= 0 then
                        addr.near @a0, s_comma_sp
                        invoke hsys.out_cstr
                    end
                    addr.near @a0, s_abi_arg
                    invoke hsys.out_cstr
                    a0 := s_i
                    invoke hsys.out_u64
                    s_i += 1
                    tmp = mem64[stack + frame.words]
                    tmp2 := s_mode
                    tmp2 &= 1
                    if tmp2 ~= 0 then
                        if tmp >u 4 then
                            tmp = 4
                        end
                    end
                    if tmp >u 6 then
                        tmp = 6
                    end
                end
                tmp2 := s_mode
                tmp2 &= 4
                if tmp2 ~= 0 then
                    addr.near @a0, s_input_x6
                    invoke hsys.out_cstr
                end
                tmp2 = mem32[s_sym + defs.Sym.flags]
                tmp2 &= defs.SFLG_PIN_READ
                if tmp2 ~= 0 then
                    s_i = mem64[state + defs.State.pin_head]
                    while s_i ~= 0 do
                        addr.near @a0, s_comma_sp
                        invoke hsys.out_cstr
                        a0 := s_i
                        invoke sema.sym_ptr
                        a1 = mem64[r0 + defs.Sym.name_len]
                        a0 = mem64[r0 + defs.Sym.name_ptr]
                        invoke hsys.out_bytes
                        a0 := s_i
                        invoke sema.sym_ptr
                        s_i = mem64[r0 + defs.Sym.aux]
                    end
                end
                invoke hsys.out_nl
            end

            // outputs
            tmp := s_mode
            tmp &= 2
            if tmp ~= 0 then
                addr.near @a0, s_c_ind4
                invoke hsys.out_cstr
            end
            addr.near @a0, s_outputs_pfx
            invoke hsys.out_cstr
            tmp = mem32[s_sym + defs.Sym.type_id]
            tmp2 = mem32[s_sym + defs.Sym.ret2_type_id]
            s_i = 0 // 1 if we emitted a return reg
            if tmp == defs.TY_ID_VOID then
                s_i = 0
            elseif tmp2 ~= 0 then
                addr.near @a0, s_ret01_pfx
                invoke hsys.out_cstr
                s_i = 1
            else
                a0 := tmp
                invoke emit_slots.repr_type
                tmp = mem32[r0 + defs.TypeDesc.kind]
                tmp2 = mem32[r0 + defs.TypeDesc.size]
                if tmp == defs.TY_SPAN then
                    addr.near @a0, s_ret01_pfx
                elseif tmp == defs.TY_CONST_SPAN then
                    addr.near @a0, s_ret01_pfx
                elseif tmp == defs.TY_VEC then
                    if tmp2 >u 8 then
                        addr.near @a0, s_ret01_pfx
                    else
                        addr.near @a0, s_ret0_pfx
                    end
                else
                    addr.near @a0, s_ret0_pfx
                end
                invoke hsys.out_cstr
                s_i = 1
            end
            tmp2 = mem32[s_sym + defs.Sym.flags]
            tmp2 &= defs.SFLG_PIN_WRITE
            if tmp2 ~= 0 then
                tmp = mem64[state + defs.State.pin_head]
                if tmp ~= 0 then
                    if s_i ~= 0 then
                        addr.near @a0, s_comma_sp
                        invoke hsys.out_cstr
                    end
                    s_i = mem64[state + defs.State.pin_head]
                    tmp = 0
                    while s_i ~= 0 do
                        if tmp ~= 0 then
                            addr.near @a0, s_comma_sp
                            invoke hsys.out_cstr
                        end
                        a0 := s_i
                        invoke sema.sym_ptr
                        a1 = mem64[r0 + defs.Sym.name_len]
                        a0 = mem64[r0 + defs.Sym.name_ptr]
                        invoke hsys.out_bytes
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
                invoke hsys.out_cstr
            else
                invoke hsys.out_nl
            end

            // clobbers + stack_net 0 + end
            tmp := s_mode
            tmp &= 2
            if tmp ~= 0 then
                addr.near @a0, s_c_ind4
                invoke hsys.out_cstr
            end
            if s_clob == 2 then
                addr.near @a0, s_clobbers_fp_pfx
            elseif s_clob == 4 then
                addr.near @a0, s_clobbers_a64_pfx
            else
                addr.near @a0, s_clobbers_wide_pfx
            end
            invoke hsys.out_cstr
            tmp2 = mem32[s_sym + defs.Sym.flags]
            tmp2 &= defs.SFLG_PIN_WRITE
            if tmp2 ~= 0 then
                s_i = mem64[state + defs.State.pin_head]
                while s_i ~= 0 do
                    addr.near @a0, s_comma_sp
                    invoke hsys.out_cstr
                    a0 := s_i
                    invoke sema.sym_ptr
                    a1 = mem64[r0 + defs.Sym.name_len]
                    a0 = mem64[r0 + defs.Sym.name_ptr]
                    invoke hsys.out_bytes
                    a0 := s_i
                    invoke sema.sym_ptr
                    s_i = mem64[r0 + defs.Sym.aux]
                end
            end
            invoke hsys.out_nl

            tmp := s_mode
            tmp &= 2
            if tmp ~= 0 then
                addr.near @a0, s_c_ind4
                invoke hsys.out_cstr
            end
			tmp = mem64[state + defs.State.cur_fn_has_stack_max]
			if tmp ~= 0 then
				addr.near @a0, s_stack_max
				invoke hsys.out_cstr
				a0 = mem64[state + defs.State.cur_fn_stack_max]
				invoke hsys.out_u64
				invoke hsys.out_nl
				tmp := s_mode
				tmp &= 2
				if tmp ~= 0 then
					addr.near @a0, s_c_ind4
					invoke hsys.out_cstr
				end
			end
            addr.near @a0, s_stack_net_0
            invoke hsys.out_cstr

            // Emit machine & effect contract clauses when declared
            tmp = mem64[state + defs.State.cur_fn_calls_none]
            if tmp ~= 0 then
                tmp := s_mode
                tmp &= 2
                if tmp ~= 0 then
                    addr.near @a0, s_c_ind4
                    invoke hsys.out_cstr
                end
                addr.near @a0, s_ct_calls_none
                invoke hsys.out_cstr
            end
            tmp = mem64[state + defs.State.cur_fn_allocs_none]
            if tmp ~= 0 then
                tmp := s_mode
                tmp &= 2
                if tmp ~= 0 then
                    addr.near @a0, s_c_ind4
                    invoke hsys.out_cstr
                end
                addr.near @a0, s_ct_allocs_none
                invoke hsys.out_cstr
            end
            tmp = mem64[state + defs.State.cur_fn_syscalls_none]
            if tmp ~= 0 then
                tmp := s_mode
                tmp &= 2
                if tmp ~= 0 then
                    addr.near @a0, s_c_ind4
                    invoke hsys.out_cstr
                end
                addr.near @a0, s_ct_syscalls_none
                invoke hsys.out_cstr
            end
            tmp = mem64[state + defs.State.cur_fn_has_spills_max]
            if tmp ~= 0 then
                tmp := s_mode
                tmp &= 2
                if tmp ~= 0 then
                    addr.near @a0, s_c_ind4
                    invoke hsys.out_cstr
                end
                addr.near @a0, s_ct_spills
                invoke hsys.out_cstr
                a0 = mem64[state + defs.State.cur_fn_spills_max]
                invoke hsys.out_u64
                invoke hsys.out_nl
            end
            tmp = mem64[state + defs.State.cur_fn_trusted]
            if tmp ~= 0 then
                tmp := s_mode
                tmp &= 2
                if tmp ~= 0 then
                    addr.near @a0, s_c_ind4
                    invoke hsys.out_cstr
                end
                addr.near @a0, s_ct_trusted
                invoke hsys.out_cstr
            end

            // Emit formal verification clauses (requires / ensures / reads / writes / disjoint)
            a0 = mem32[s_sym + defs.Sym.node_id]
            if a0 ~= 0 then
                invoke parser.node_ptr
                s_clob := r0 // reuse s_clob to hold fn_node*
                a0 = mem32[s_clob + defs.AstNode.c]
                if a0 ~= 0 then
                    invoke parser.node_ptr
                    s_i = mem32[r0 + defs.AstNode.a]
                    while s_i ~= 0 do
                        a0 := s_i
                        invoke parser.node_ptr
                        tmp = mem32[r0 + defs.AstNode.kind]
                        if tmp ~= defs.NK_FN_CONTRACT then
                            break
                        end
                        tmp2 = mem32[r0 + defs.AstNode.op]
                        if tmp2 == defs.FNC_REQUIRES then
                            tmp := s_mode
                            tmp &= 2
                            if tmp ~= 0 then
                                addr.near @a0, s_c_ind4
                                invoke hsys.out_cstr
                            end
                            addr.near @a0, s_ct_requires
                            invoke hsys.out_cstr
                            a0 := s_i
                            invoke parser.node_ptr
                            a0 = mem32[r0 + defs.AstNode.a]
                            a1 := s_clob
                            a2 = 0
                            invoke emit_spec_expr
                            invoke hsys.out_nl
                        elseif tmp2 == defs.FNC_ENSURES then
                            tmp := s_mode
                            tmp &= 2
                            if tmp ~= 0 then
                                addr.near @a0, s_c_ind4
                                invoke hsys.out_cstr
                            end
                            addr.near @a0, s_ct_ensures
                            invoke hsys.out_cstr
                            a0 := s_i
                            invoke parser.node_ptr
                            a0 = mem32[r0 + defs.AstNode.a]
                            a1 := s_clob
                            a2 = 2
                            invoke emit_spec_expr
                            invoke hsys.out_nl
                        elseif tmp2 == defs.FNC_READS then
                            tmp := s_mode
                            tmp &= 2
                            if tmp ~= 0 then
                                addr.near @a0, s_c_ind4
                                invoke hsys.out_cstr
                            end
                            addr.near @a0, s_ct_reads
                            invoke hsys.out_cstr
                            a0 := s_i
                            invoke parser.node_ptr
                            tmp = mem32[r0 + defs.AstNode.b]
                            a0 = mem32[r0 + defs.AstNode.a]
                            if tmp ~= 0 then
                                a1 := s_clob
                                a2 = 0
                                invoke emit_spec_expr
                                addr.near @a0, s_comma_sp
                                invoke hsys.out_cstr
                                a0 := s_i
                                invoke parser.node_ptr
                                a0 = mem32[r0 + defs.AstNode.b]
                                a1 := s_clob
                                a2 = 0
                                invoke emit_spec_expr
                            else
                                a1 := s_clob
                                invoke emit_spec_range
                            end
                            invoke hsys.out_nl
                        elseif tmp2 == defs.FNC_WRITES then
                            tmp := s_mode
                            tmp &= 2
                            if tmp ~= 0 then
                                addr.near @a0, s_c_ind4
                                invoke hsys.out_cstr
                            end
                            addr.near @a0, s_ct_writes
                            invoke hsys.out_cstr
                            a0 := s_i
                            invoke parser.node_ptr
                            tmp = mem32[r0 + defs.AstNode.b]
                            a0 = mem32[r0 + defs.AstNode.a]
                            if tmp ~= 0 then
                                a1 := s_clob
                                a2 = 0
                                invoke emit_spec_expr
                                addr.near @a0, s_comma_sp
                                invoke hsys.out_cstr
                                a0 := s_i
                                invoke parser.node_ptr
                                a0 = mem32[r0 + defs.AstNode.b]
                                a1 := s_clob
                                a2 = 0
                                invoke emit_spec_expr
                            else
                                a1 := s_clob
                                invoke emit_spec_range
                            end
                            invoke hsys.out_nl
                        elseif tmp2 == defs.FNC_DISJOINT then
                            tmp := s_mode
                            tmp &= 2
                            if tmp ~= 0 then
                                addr.near @a0, s_c_ind4
                                invoke hsys.out_cstr
                            end
                            addr.near @a0, s_ct_disjoint
                            invoke hsys.out_cstr
                            a0 := s_i
                            invoke parser.node_ptr
                            a0 = mem32[r0 + defs.AstNode.a]
                            a1 := s_clob
                            a2 = 0
                            invoke emit_spec_expr
                            addr.near @a0, s_comma_sp
                            invoke hsys.out_cstr
                            a0 := s_i
                            invoke parser.node_ptr
                            a0 = mem32[r0 + defs.AstNode.b]
                            a1 := s_clob
                            a2 = 0
                            invoke emit_spec_expr
                            addr.near @a0, s_comma_sp
                            invoke hsys.out_cstr
                            a0 := s_i
                            invoke parser.node_ptr
                            a0 = mem32[r0 + defs.AstNode.c]
                            a1 := s_clob
                            a2 = 0
                            invoke emit_spec_expr
                            addr.near @a0, s_comma_sp
                            invoke hsys.out_cstr
                            a0 := s_i
                            invoke parser.node_ptr
                            a0 = mem32[r0 + defs.AstNode.d]
                            a1 := s_clob
                            a2 = 0
                            invoke emit_spec_expr
                            invoke hsys.out_nl
                        elseif tmp2 == defs.FNC_SECRET then
                            tmp := s_mode
                            tmp &= 2
                            if tmp ~= 0 then
                                addr.near @a0, s_c_ind4
                                invoke hsys.out_cstr
                            end
                            addr.near @a0, s_prove_secret
                            goto .emit_ct_secrets
                        elseif tmp2 == defs.FNC_SECRET_MEM then
                            tmp := s_mode
                            tmp &= 2
                            if tmp ~= 0 then
                                addr.near @a0, s_c_ind4
                                invoke hsys.out_cstr
                            end
                            addr.near @a0, s_prove_secret_mem
                        .emit_ct_secrets:
                            invoke hsys.out_cstr
                            a0 := s_i
                            invoke parser.node_ptr
                            tmp = mem32[r0 + defs.AstNode.a]
                            mem64[stack + frame.sec_n] = tmp
                            while tmp ~= 0 do
                                a0 := tmp
                                invoke parser.node_ptr
                                tmp = mem32[r0 + defs.AstNode.next]
                                mem64[stack + frame.sec_n] = tmp
                                a1 = mem32[r0 + defs.AstNode.line]
                                a0 = mem64[r0 + defs.AstNode.val]
                                a2 = 0
                                invoke emit_spec_arg_reg
                                tmp = mem64[stack + frame.sec_n]
                                if tmp ~= 0 then
                                    addr.near @a0, s_comma_sp
                                    invoke hsys.out_cstr
                                    tmp = mem64[stack + frame.sec_n]
                                end
                            end
                            invoke hsys.out_nl
                        end
                        a0 := s_i
                        invoke parser.node_ptr
                        s_i = mem32[r0 + defs.AstNode.next]
                    end
                end
            end

            tmp := s_mode
            tmp &= 2
            if tmp ~= 0 then
                addr.near @a0, s_c_ind4
                invoke hsys.out_cstr
            end
            addr.near @a0, s_end_nl_col0
            invoke hsys.out_cstr
        end
        ret
    end

// spec_param_word(sym_id: arg0, fn_node*: arg1) -> word_idx: ret0 (0..63, or 0xffffffff if not found)
contract spec_param_word
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
spec_param_word:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_sid @ abi.s0, s_cur @ abi.s1, s_w @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_sid := a0
            s_w = 0
            if a1 == 0 then
                goto .not_found
            end
            s_cur = mem32[a1 + defs.AstNode.a]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                t0 = mem32[r0 + defs.AstNode.d]
                if t0 == s_sid then
                    r0 := s_w
                    goto .ret
                end
                a0 = mem32[r0 + defs.AstNode.type_id]
                invoke emit_slots.repr_type
                t0 = mem32[r0 + defs.TypeDesc.kind]
                t1 = mem32[r0 + defs.TypeDesc.size]
                if t0 == defs.TY_SPAN then
                    s_w += 2
                elseif t0 == defs.TY_CONST_SPAN then
                    s_w += 2
                elseif t0 == defs.TY_VEC then
                    if t1 >u 8 then
                        s_w += 2
                    else
                        s_w += 1
                    end
                else
                    s_w += 1
                end
                a0 := s_cur
                invoke parser.node_ptr
                s_cur = mem32[r0 + defs.AstNode.next]
            end
        .not_found:
            r0 = 0
            r0 -= 1
        .ret:
        end
        ret
    end

// emit_spec_mem_pfx(type_id: arg0): emits "mem8[", "mem16[", "mem32[", or "mem64["
contract emit_spec_mem_pfx
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_spec_mem_pfx:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        frame save abi.lr, align 16
            invoke emit_slots.repr_type
            t0 = mem32[r0 + defs.TypeDesc.size]
            if t0 == 1 then
                addr.near @a0, s_spec_mem8
            elseif t0 == 2 then
                addr.near @a0, s_spec_mem16
            elseif t0 == 4 then
                addr.near @a0, s_spec_mem32
            else
                addr.near @a0, s_spec_mem64
            end
            invoke hsys.out_cstr
        end
        ret
    end

// emit_spec_ext_pfx(type_id: arg0) -> wrapped: ret0
// Emits "sext8("/"sext16("/"sext32(" or "zext8("/"zext16("/"zext32(" for narrow integers.
contract emit_spec_ext_pfx
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
emit_spec_ext_pfx:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			invoke emit_slots.repr_type
			t0 = mem32[r0 + defs.TypeDesc.kind]
			t1 = mem32[r0 + defs.TypeDesc.size]
			if t0 == defs.TY_INT then
				if t1 == 1 then
					addr.near @a0, s_spec_sext8
					invoke hsys.out_cstr
					r0 = 1
					goto .ret
				elseif t1 == 2 then
					addr.near @a0, s_spec_sext16
					invoke hsys.out_cstr
					r0 = 1
					goto .ret
				elseif t1 == 4 then
					addr.near @a0, s_spec_sext32
					invoke hsys.out_cstr
					r0 = 1
					goto .ret
				end
			elseif t0 == defs.TY_UINT then
				if t1 == 1 then
					addr.near @a0, s_spec_zext8
					invoke hsys.out_cstr
					r0 = 1
					goto .ret
				elseif t1 == 2 then
					addr.near @a0, s_spec_zext16
					invoke hsys.out_cstr
					r0 = 1
					goto .ret
				elseif t1 == 4 then
					addr.near @a0, s_spec_zext32
					invoke hsys.out_cstr
					r0 = 1
					goto .ret
				end
			end
			r0 = 0
		.ret:
		end
		ret
	end

// emit_spec_arg_reg(word_idx: arg0, line: arg1, wrap_old: arg2)
// Emits "abi.arg<w>" or "old(abi.arg<w>)" with Win64 4-reg & 6-arg bounds guards.
contract emit_spec_arg_reg
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
emit_spec_arg_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
		let s_w @ abi.s0, s_wrap @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_w := a0
			s_wrap := a2
			t0 = mem64[state + defs.State.target_abi]
			if t0 == defs.ABI_WIN64_X64 then
				if s_w >=u 4 then
					a0 := a1
					addr.near @a1, m_spec_win64_arg
					invoke hsys.diag_err
					goto .ret
				end
			end
			if s_w >=u 6 then
				a0 := a1
				addr.near @a1, m_spec_unlowerable
				invoke hsys.diag_err
				goto .ret
			end
			if s_wrap ~= 0 then
				addr.near @a0, s_spec_old_lp
				invoke hsys.out_cstr
			end
			addr.near @a0, s_abi_arg
			invoke hsys.out_cstr
			a0 := s_w
			invoke hsys.out_u64
			if s_wrap ~= 0 then
				a0 = 41 // ')'
				invoke hsys.out_ch
			end
		.ret:
		end
		ret
	end

// emit_spec_expr(node_id: arg0, fn_node*: arg1, mode: arg2)
// mode: 0 = entry (requires/reads/writes/disjoint/old), 1 = body (invariant/decreases/assume), 2 = ensures
// Translates a Hydro AST expression into Sapphire prover expression syntax.
contract emit_spec_expr
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_spec_expr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_nid @ abi.s0, s_np @ abi.s1, s_fn @ abi.s2, s_body @ abi.s3, s_aux @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(wrap: u64), align 16
            if a0 == 0 then
                goto .ret
            end
            s_nid := a0
            s_fn := a1
            s_body := a2
            invoke parser.node_ptr
            s_np := r0
            t0 = mem32[s_np + defs.AstNode.kind]

            if t0 == defs.NK_INT_LIT then
                a0 = mem64[s_np + defs.AstNode.val]
                invoke hsys.out_u64
                goto .ret
            end
            if t0 == defs.NK_BOOL_LIT then
                t1 = mem64[s_np + defs.AstNode.val]
                if t1 ~= 0 then
                    addr.near @a0, s_spec_true
                else
                    addr.near @a0, s_spec_false
                end
                invoke hsys.out_cstr
                goto .ret
            end
            if t0 == defs.NK_NIL_LIT then
                a0 = 0
                invoke hsys.out_u64
                goto .ret
            end
            if t0 == defs.NK_CAST then
                a0 = mem32[s_np + defs.AstNode.type_id]
                invoke emit_spec_ext_pfx
                mem64[stack + frame.wrap] = r0
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_fn
                a2 := s_body
                invoke emit_spec_expr
                t0 = mem64[stack + frame.wrap]
                if t0 ~= 0 then
                    a0 = 41 // ')'
                    invoke hsys.out_ch
                end
                goto .ret
            end
            if t0 == defs.NK_IDENT then
                s_aux = mem32[s_np + defs.AstNode.d]
                if s_aux == 0 then
                    a0 = mem32[s_np + defs.AstNode.line]
                    addr.near @a1, m_spec_unlowerable
                    invoke hsys.diag_err
                    goto .ret
                end
                a0 := s_aux
                invoke sema.sym_ptr
                t0 = mem32[r0 + defs.Sym.kind]
                if t0 == defs.SYMK_CONST then
                    a0 = mem64[r0 + defs.Sym.val]
                    invoke hsys.out_u64
                    goto .ret
                end
                if t0 == defs.SYMK_PIN then
                    a1 = mem64[r0 + defs.Sym.name_len]
                    a0 = mem64[r0 + defs.Sym.name_ptr]
                    invoke hsys.out_bytes
                    goto .ret
                end
                t1 = mem32[r0 + defs.Sym.slot]
                // 0xffffffff sentinel = synthetic `result` in ensures
                movi @a0, 0xffffffff
                if t1 == a0 then
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_spec_ext_pfx
                    mem64[stack + frame.wrap] = r0
                    addr.near @a0, s_ret0_pfx
                    invoke hsys.out_cstr
                    t0 = mem64[stack + frame.wrap]
                    if t0 ~= 0 then
                        a0 = 41 // ')'
                        invoke hsys.out_ch
                    end
                    goto .ret
                end
                if s_body == 0 then
                    goto .ident_param
                elseif s_body == 2 then
                .ident_param:
                    a0 := s_aux
                    a1 := s_fn
                    invoke spec_param_word
                    if r0 <u 64 then
                        s_aux := r0
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        invoke emit_spec_ext_pfx
                        mem64[stack + frame.wrap] = r0
                        a0 := s_aux
                        a1 = mem32[s_np + defs.AstNode.line]
                        if s_body == 2 then
                            a2 = 1
                        else
                            a2 = 0
                        end
                        invoke emit_spec_arg_reg
                        t0 = mem64[stack + frame.wrap]
                        if t0 ~= 0 then
                            a0 = 41 // ')'
                            invoke hsys.out_ch
                        end
                    else
                        a0 = mem32[s_np + defs.AstNode.line]
                        addr.near @a1, m_spec_unlowerable
                        invoke hsys.diag_err
                    end
                    goto .ret
                end
                // in_body == 1: look up current register for slot
                s_aux := t1
                a0 := t1
                invoke emit_slots.get_slot_info
                if r0 <u GP_CALLEE_CNT then
                    s_aux := r0
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_spec_ext_pfx
                    mem64[stack + frame.wrap] = r0
                    addr.near @a0, s_abi_s
                    invoke hsys.out_cstr
                    a0 := s_aux
                    invoke hsys.out_u64
                    t0 = mem64[stack + frame.wrap]
                    if t0 ~= 0 then
                        a0 = 41 // ')'
                        invoke hsys.out_ch
                    end
                elseif r0 <u GP_SLOT_LIMIT then
                    s_aux := r0
                    s_aux -= GP_CALLEE_CNT
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_spec_ext_pfx
                    mem64[stack + frame.wrap] = r0
                    a0 := s_aux
                    a1 = mem32[s_np + defs.AstNode.line]
                    a2 = 0
                    invoke emit_spec_arg_reg
                    t0 = mem64[stack + frame.wrap]
                    if t0 ~= 0 then
                        a0 = 41 // ')'
                        invoke hsys.out_ch
                    end
                elseif r0 == REG_SEL_RET0 then
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_spec_ext_pfx
                    mem64[stack + frame.wrap] = r0
                    addr.near @a0, s_abi_ret0
                    invoke hsys.out_cstr
                    t0 = mem64[stack + frame.wrap]
                    if t0 ~= 0 then
                        a0 = 41 // ')'
                        invoke hsys.out_ch
                    end
                elseif r0 >=u 32 then
                    if r0 <u 60 then
                        s_aux := r0
                        s_aux -= 32
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        invoke emit_spec_ext_pfx
                        mem64[stack + frame.wrap] = r0
                        a0 = 120 // 'x'
                        invoke hsys.out_ch
                        a0 := s_aux
                        invoke hsys.out_u64
                        t0 = mem64[stack + frame.wrap]
                        if t0 ~= 0 then
                            a0 = 41 // ')'
                            invoke hsys.out_ch
                        end
                        goto .ret
                    end
                    goto .unlowerable
                else
                    .unlowerable:
                    // Not in a GP register: allow param if slot table inactive or immutable span param
                    a0 = mem32[s_np + defs.AstNode.d]
                    a1 := s_fn
                    invoke spec_param_word
                    if r0 <u 64 then
                        s_aux := r0
                        t0 = mem64[state + defs.State.slot_reg_tbl]
                        if t0 == 0 then
                            a0 = mem32[s_np + defs.AstNode.type_id]
                            invoke emit_spec_ext_pfx
                            mem64[stack + frame.wrap] = r0
                            a0 := s_aux
                            a1 = mem32[s_np + defs.AstNode.line]
                            a2 = 0
                            invoke emit_spec_arg_reg
                            t0 = mem64[stack + frame.wrap]
                            if t0 ~= 0 then
                                a0 = 41 // ')'
                                invoke hsys.out_ch
                            end
                            goto .ret
                        end
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        invoke emit_slots.repr_type
                        t0 = mem32[r0 + defs.TypeDesc.kind]
                        if t0 == defs.TY_SPAN then
                            goto .body_span_param
                        elseif t0 == defs.TY_CONST_SPAN then
                        .body_span_param:
                            a0 := s_aux
                            a1 = mem32[s_np + defs.AstNode.line]
                            a2 = 1
                            invoke emit_spec_arg_reg
                            goto .ret
                        end
                    end
                    a0 = mem32[s_np + defs.AstNode.line]
                    addr.near @a1, m_spec_unlowerable
                    invoke hsys.diag_err
                end
                goto .ret
            end

            if t0 == defs.NK_FIELD then
                // First try constant evaluation (usize.max, u8.max, enum variants, module consts)
                a0 := s_nid
                invoke emit_expr.try_eval_int_const
                if r0 ~= 0 then
                    a0 := r1
                    invoke hsys.out_u64
                    goto .ret
                end
                a0 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                s_aux := r0 // base_np
                a0 = mem32[s_aux + defs.AstNode.type_id]
                invoke emit_slots.repr_type
                t0 = mem32[r0 + defs.TypeDesc.kind]
                if t0 == defs.TY_SPAN then
                    goto .spec_span_fld
                elseif t0 == defs.TY_CONST_SPAN then
                .spec_span_fld:
                    a0 = mem32[s_aux + defs.AstNode.d]
                    a1 := s_fn
                    invoke spec_param_word
                    if r0 <u 64 then
                        s_aux := r0
                        t1 = mem64[s_np + defs.AstNode.val] // 0 = .ptr, 8 = .len
                        if t1 ~= 0 then
                            s_aux += 1
                        end
                        a0 := s_aux
                        a1 = mem32[s_np + defs.AstNode.line]
                        if s_body == 0 then
                            a2 = 0
                        else
                            a2 = 1
                        end
                        invoke emit_spec_arg_reg
                    else
                        a0 = mem32[s_np + defs.AstNode.line]
                        addr.near @a1, m_spec_unlowerable
                        invoke hsys.diag_err
                    end
                    goto .ret
                end
                if t0 == defs.TY_PTR then
                    goto .spec_ptr_fld
                elseif t0 == defs.TY_CONST_PTR then
                .spec_ptr_fld:
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_spec_ext_pfx
                    mem64[stack + frame.wrap] = r0
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_spec_mem_pfx
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_fn
                    a2 := s_body
                    invoke emit_spec_expr
                    t1 = mem64[s_np + defs.AstNode.val]
                    if t1 ~= 0 then
                        addr.near @a0, s_spec_add
                        invoke hsys.out_cstr
                        a0 = mem64[s_np + defs.AstNode.val]
                        invoke hsys.out_u64
                    end
                    a0 = 93 // ']'
                    invoke hsys.out_ch
                    t0 = mem64[stack + frame.wrap]
                    if t0 ~= 0 then
                        a0 = 41 // ')'
                        invoke hsys.out_ch
                    end
                    goto .ret
                end
                goto .ret
            end

            if t0 == defs.NK_INDEX then
                a0 = mem32[s_np + defs.AstNode.type_id]
                invoke emit_spec_ext_pfx
                mem64[stack + frame.wrap] = r0
                a0 = mem32[s_np + defs.AstNode.type_id]
                invoke emit_spec_mem_pfx
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_fn
                a2 := s_body
                invoke emit_spec_expr
                addr.near @a0, s_spec_add
                invoke hsys.out_cstr
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_fn
                a2 := s_body
                invoke emit_spec_expr
                a0 = mem32[s_np + defs.AstNode.type_id]
                invoke emit_slots.repr_type
                t0 = mem32[r0 + defs.TypeDesc.size]
                if t0 >u 1 then
                    s_aux := t0
                    addr.near @a0, s_spec_mul
                    invoke hsys.out_cstr
                    a0 := s_aux
                    invoke hsys.out_u64
                end
                a0 = 93 // ']'
                invoke hsys.out_ch
                t0 = mem64[stack + frame.wrap]
                if t0 ~= 0 then
                    a0 = 41 // ')'
                    invoke hsys.out_ch
                end
                goto .ret
            end

            if t0 == defs.NK_UNARY then
                t1 = mem32[s_np + defs.AstNode.op]
                if t1 == defs.OP_DEREF then
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_spec_ext_pfx
                    mem64[stack + frame.wrap] = r0
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_spec_mem_pfx
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_fn
                    a2 := s_body
                    invoke emit_spec_expr
                    a0 = 93 // ']'
                    invoke hsys.out_ch
                    t0 = mem64[stack + frame.wrap]
                    if t0 ~= 0 then
                        a0 = 41 // ')'
                        invoke hsys.out_ch
                    end
                    goto .ret
                end
                a0 = 40 // '('
                invoke hsys.out_ch
                t1 = mem32[s_np + defs.AstNode.op]
                if t1 == defs.OP_NOT then
                    a0 = 33 // '!'
                elseif t1 == defs.OP_NEG then
                    a0 = 45 // '-'
                else
                    a0 = 126 // '~'
                end
                invoke hsys.out_ch
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_fn
                a2 := s_body
                invoke emit_spec_expr
                a0 = 41 // ')'
                invoke hsys.out_ch
                goto .ret
            end

            if t0 == defs.NK_BINARY then
                t1 = mem32[s_np + defs.AstNode.op]
                // Check signedness of LHS
                a0 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.type_id]
                invoke emit_slots.repr_type
                s_aux = 0
                t0 = mem32[r0 + defs.TypeDesc.kind]
                if t0 == defs.TY_INT then
                    s_aux = 1
                end
                t1 = mem32[s_np + defs.AstNode.op]
                // Function-form operators: udiv/sdiv/urem/srem/asr
                if t1 == defs.OP_DIV then
                    if s_aux ~= 0 then
                        addr.near @a0, s_spec_sdiv
                    else
                        addr.near @a0, s_spec_udiv
                    end
                    goto .bin_fn
                elseif t1 == defs.OP_MOD then
                    if s_aux ~= 0 then
                        addr.near @a0, s_spec_srem
                    else
                        addr.near @a0, s_spec_urem
                    end
                    goto .bin_fn
                elseif t1 == defs.OP_SHR then
                    if s_aux ~= 0 then
                        addr.near @a0, s_spec_asr
                    .bin_fn:
                        invoke hsys.out_cstr
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_fn
                        a2 := s_body
                        invoke emit_spec_expr
                        addr.near @a0, s_comma_sp
                        invoke hsys.out_cstr
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_fn
                        a2 := s_body
                        invoke emit_spec_expr
                        a0 = 41 // ')'
                        invoke hsys.out_ch
                        goto .ret
                    end
                end
                t0 = 0
                mem64[stack + frame.wrap] = t0
                t1 = mem32[s_np + defs.AstNode.op]
                if t1 == defs.OP_ADD then
                    goto .bin_wrap
                elseif t1 == defs.OP_SUB then
                    goto .bin_wrap
                elseif t1 == defs.OP_MUL then
                    goto .bin_wrap
                elseif t1 == defs.OP_SHL then
                .bin_wrap:
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_spec_ext_pfx
                    mem64[stack + frame.wrap] = r0
                end
                a0 = 40 // '('
                invoke hsys.out_ch
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_fn
                a2 := s_body
                invoke emit_spec_expr
                t1 = mem32[s_np + defs.AstNode.op]
                if t1 == defs.OP_ADD then
                    addr.near @a0, s_spec_add
                elseif t1 == defs.OP_SUB then
                    addr.near @a0, s_spec_sub
                elseif t1 == defs.OP_MUL then
                    addr.near @a0, s_spec_mul
                elseif t1 == defs.OP_BITAND then
                    addr.near @a0, s_spec_bitand
                elseif t1 == defs.OP_BITOR then
                    addr.near @a0, s_spec_bitor
                elseif t1 == defs.OP_BITXOR then
                    addr.near @a0, s_spec_bitxor
                elseif t1 == defs.OP_SHL then
                    addr.near @a0, s_spec_shl
                elseif t1 == defs.OP_SHR then
                    addr.near @a0, s_spec_shr
                elseif t1 == defs.OP_AND then
                    addr.near @a0, s_spec_and
                elseif t1 == defs.OP_OR then
                    addr.near @a0, s_spec_or
                elseif t1 == defs.OP_EQ then
                    addr.near @a0, s_spec_eq
                elseif t1 == defs.OP_NEQ then
                    addr.near @a0, s_spec_neq
                elseif t1 == defs.OP_LT then
                    if s_aux ~= 0 then
                        addr.near @a0, s_spec_lts
                    else
                        addr.near @a0, s_spec_ltu
                    end
                elseif t1 == defs.OP_LE then
                    if s_aux ~= 0 then
                        addr.near @a0, s_spec_les
                    else
                        addr.near @a0, s_spec_leu
                    end
                elseif t1 == defs.OP_GT then
                    if s_aux ~= 0 then
                        addr.near @a0, s_spec_gts
                    else
                        addr.near @a0, s_spec_gtu
                    end
                else
                    if s_aux ~= 0 then
                        addr.near @a0, s_spec_ges
                    else
                        addr.near @a0, s_spec_geu
                    end
                end
                invoke hsys.out_cstr
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_fn
                a2 := s_body
                invoke emit_spec_expr
                a0 = 41 // ')'
                invoke hsys.out_ch
                t0 = mem64[stack + frame.wrap]
                if t0 ~= 0 then
                    a0 = 41 // ')'
                    invoke hsys.out_ch
                end
                goto .ret
            end

            if t0 == defs.NK_CALL then
                a0 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                s_aux := r0
                a0 = mem64[s_aux + defs.AstNode.ptr]
                a1 = mem64[s_aux + defs.AstNode.len]
                addr.near @a2, s_spec_old
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    addr.near @a0, s_spec_old_lp
                    invoke hsys.out_cstr
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 := s_fn
                    a2 = 0 // inside old(...), evaluate in entry state!
                    invoke emit_spec_expr
                    a0 = 41 // ')'
                    invoke hsys.out_ch
                    goto .ret
                end
                // Other spec builtins: no_uadd_ovf, no_sadd_ovf, no_umul_ovf, no_smul_ovf, in_range
                a1 = mem64[s_aux + defs.AstNode.len]
                a0 = mem64[s_aux + defs.AstNode.ptr]
                invoke hsys.out_bytes
                a0 = 40 // '('
                invoke hsys.out_ch
                s_aux = mem32[s_np + defs.AstNode.b]
                t1 = 0
                while s_aux ~= 0 do
                    if t1 ~= 0 then
                        addr.near @a0, s_comma_sp
                        invoke hsys.out_cstr
                    end
                    a0 := s_aux
                    a1 := s_fn
                    a2 := s_body
                    invoke emit_spec_expr
                    a0 := s_aux
                    invoke parser.node_ptr
                    s_aux = mem32[r0 + defs.AstNode.next]
                    t1 = 1
                end
                a0 = 41 // ')'
                invoke hsys.out_ch
            end
        .ret:
        end
        ret
    end

// emit_spec_range(node_id: arg0, fn_node*: arg1)
// Translates 1-arg `reads <x>` / `writes <x>` into `<base>, <len>`.
contract emit_spec_range
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_spec_range:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_nid @ abi.s0, s_np @ abi.s1, s_fn @ abi.s2, s_sz @ abi.s3, s_esz @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            if a0 == 0 then
                goto .ret
            end
            s_nid := a0
            s_fn := a1
            invoke parser.node_ptr
            s_np := r0
            t0 = mem32[s_np + defs.AstNode.kind]
            if t0 == defs.NK_INDEX then
                // a[i] -> a + i * elem_size, elem_size
                a0 = mem32[s_np + defs.AstNode.type_id]
                invoke emit_slots.repr_type
                s_sz = mem32[r0 + defs.TypeDesc.size]
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_fn
                a2 = 0
                invoke emit_spec_expr
                addr.near @a0, s_spec_add
                invoke hsys.out_cstr
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_fn
                a2 = 0
                invoke emit_spec_expr
                if s_sz >u 1 then
                    addr.near @a0, s_spec_mul
                    invoke hsys.out_cstr
                    a0 := s_sz
                    invoke hsys.out_u64
                end
                addr.near @a0, s_comma_sp
                invoke hsys.out_cstr
                a0 := s_sz
                invoke hsys.out_u64
                goto .ret
            end
            a0 = mem32[s_np + defs.AstNode.type_id]
            invoke emit_slots.repr_type
            t0 = mem32[r0 + defs.TypeDesc.kind]
            if t0 == defs.TY_SPAN then
                goto .span_rng
            elseif t0 == defs.TY_CONST_SPAN then
            .span_rng:
                a0 = mem32[r0 + defs.TypeDesc.elem]
                invoke emit_slots.repr_type
                s_esz = mem32[r0 + defs.TypeDesc.size]
                if s_esz == 0 then
                    s_esz = 1
                end
                a0 = mem32[s_np + defs.AstNode.d]
                a1 := s_fn
                invoke spec_param_word
                if r0 <u 64 then
                    s_sz := r0
                    a0 := s_sz
                    a1 = mem32[s_np + defs.AstNode.line]
                    a2 = 0
                    invoke emit_spec_arg_reg
                    addr.near @a0, s_comma_sp
                    invoke hsys.out_cstr
                    if s_esz >u 1 then
                        a0 = 40 // '('
                        invoke hsys.out_ch
                        a0 := s_sz
                        a0 += 1
                        a1 = mem32[s_np + defs.AstNode.line]
                        a2 = 0
                        invoke emit_spec_arg_reg
                        addr.near @a0, s_spec_mul
                        invoke hsys.out_cstr
                        a0 := s_esz
                        invoke hsys.out_u64
                        a0 = 41 // ')'
                        invoke hsys.out_ch
                    else
                        a0 := s_sz
                        a0 += 1
                        a1 = mem32[s_np + defs.AstNode.line]
                        a2 = 0
                        invoke emit_spec_arg_reg
                    end
                else
                    a0 = mem32[s_np + defs.AstNode.line]
                    addr.near @a1, m_spec_unlowerable
                    invoke hsys.diag_err
                end
                goto .ret
            end
            if t0 == defs.TY_PTR then
                goto .ptr_rng
            elseif t0 == defs.TY_CONST_PTR then
            .ptr_rng:
                a0 = mem32[r0 + defs.TypeDesc.elem]
                invoke emit_slots.repr_type
                s_sz = mem32[r0 + defs.TypeDesc.size]
                if s_sz == 0 then
                    s_sz = 1
                end
                a0 := s_nid
                a1 := s_fn
                a2 = 0
                invoke emit_spec_expr
                addr.near @a0, s_comma_sp
                invoke hsys.out_cstr
                a0 := s_sz
                invoke hsys.out_u64
                goto .ret
            end
            a0 := s_nid
            a1 := s_fn
            a2 = 0
            invoke emit_spec_expr
            addr.near @a0, s_comma_sp
            invoke hsys.out_cstr
            a0 = 8
            invoke hsys.out_u64
        .ret:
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

include once "emit_post.asm"

contract module
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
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
                invoke hsys.out_cstr
                a0 = mem64[s_sym + defs.Sym.name_ptr]
                a1 = mem64[s_sym + defs.Sym.name_len]
                invoke hsys.out_bytes
                addr.near @a0, s_pin_at
                invoke hsys.out_cstr
                a0 = mem32[s_sym + defs.Sym.node_id]
                invoke parser.node_ptr
                s_np := r0
                a0 = mem32[s_np + defs.AstNode.b]
                if a0 ~= 0 then
                    invoke parser.node_ptr
                    a1 = mem64[r0 + defs.AstNode.len]
                    a0 = mem64[r0 + defs.AstNode.ptr]
                    invoke hsys.out_bytes
                    invoke hsys.out_nl
                else
                    addr.near @a0, s_pin_def6
                    invoke hsys.out_cstr
                end
                s_cur = mem64[s_sym + defs.Sym.aux]
            end
            invoke hsys.out_nl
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
            invoke emit_slots.repr_type
            s_td := r0
            if s_mode ~= 0 then
                addr.near @a0, s_ind4
                invoke hsys.out_cstr
            end
            addr.near @a0, s_contract_pfx
            invoke hsys.out_cstr
            addr.near @a0, s_cb_pfx
            invoke hsys.out_cstr
            a0 := s_tid
            invoke hsys.out_u64
            invoke hsys.out_nl
            if s_mode ~= 0 then
                addr.near @a0, s_ind4
                invoke hsys.out_cstr
            end
            addr.near @a0, s_cb_kw
            invoke hsys.out_cstr
            if s_mode ~= 0 then
                addr.near @a0, s_ind4
                invoke hsys.out_cstr
            end
            addr.near @a0, s_inputs_pfx
            invoke hsys.out_cstr
            if s_argc == 0 then
                addr.near @a0, s_none_nl
                invoke hsys.out_cstr
            else
                s_i = 0
                while s_i <u s_argc do
                    if s_i == 6 then
                        addr.near @a0, s_input_x6
                        invoke hsys.out_cstr
                        break
                    end
                    if s_i ~= 0 then
                        addr.near @a0, s_comma_sp
                        invoke hsys.out_cstr
                    end
                    addr.near @a0, s_abi_arg
                    invoke hsys.out_cstr
                    a0 := s_i
                    invoke hsys.out_u64
                    s_i += 1
                end
                invoke hsys.out_nl
            end
            if s_mode ~= 0 then
                addr.near @a0, s_ind4
                invoke hsys.out_cstr
            end
            addr.near @a0, s_outputs_pfx
            invoke hsys.out_cstr
            a0 = mem32[s_td + defs.TypeDesc.elem]
            if a0 == defs.TY_ID_VOID then
                addr.near @a0, s_none_nl
            else
                a1 = mem64[s_td + defs.TypeDesc.name_ptr]
                a1:32 = mem32[a1 + defs.FN_RET2]
                if a1 ~= 0 then
                    addr.near @a0, s_ret01_nl
                else
                    invoke emit_slots.repr_type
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
            end
            invoke hsys.out_cstr
            if s_mode ~= 0 then
                addr.near @a0, s_ind4
                invoke hsys.out_cstr
            end
            addr.near @a0, s_clobbers_fp_line
            invoke hsys.out_cstr
            if s_mode ~= 0 then
                addr.near @a0, s_ind4
                invoke hsys.out_cstr
            end
            addr.near @a0, s_stack_net_0
            invoke hsys.out_cstr
            if s_mode ~= 0 then
                addr.near @a0, s_ind4
                invoke hsys.out_cstr
            end
            addr.near @a0, s_end_nl_col0
            invoke hsys.out_cstr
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
                invoke emit_slots.repr_type
                a1 = mem32[r0 + defs.TypeDesc.kind]
                if a1 == defs.TY_FN then
                    s_argc = mem32[r0 + defs.TypeDesc.count]
                    s_any = 1
                    a0 = mem64[state + defs.State.target_abi]
                    if s_argc == 7 then
                        a0 := s_i
                        a1 = -1
                        invoke seven_contract
                    elseif a0 == defs.ABI_WIN64_X64 then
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
                            invoke hsys.out_cstr
                            a0 := s_i
                            a1 = 4
                            a2 = 1
                            invoke emit_cb_one
                            addr.near @a0, s_else_nl_col0
                            invoke hsys.out_cstr
                            a0 := s_i
                            a1 := s_argc
                            a2 = 1
                            invoke emit_cb_one
                            addr.near @a0, s_end_nl_col0
                            invoke hsys.out_cstr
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
                invoke hsys.out_nl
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
            invoke emit_slots.src_basename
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
                    invoke hsys.grow_out
                end
            end
            a0 := s_root
            invoke parser.node_ptr
            s_head = mem32[r0 + defs.AstNode.a]

            invoke emit_post.compute_wide_clobbers

            addr.near @a0, s_header
            invoke hsys.out_cstr

            invoke emit_pin_decls
            invoke emit_cb_contracts

            a0 := s_head
            invoke emit_post.top_list

            a0 := s_head
            invoke emit_post.has_region_decl
            a0 := r0
            invoke emit_post.strings

            kind = mem64[state + defs.State.err_cnt]
            if kind == 0 then
                // The provenance trailer is comments only; avoid rescanning it for every alias.
                invoke emit_post.prune_dead_imports
                a0 := s_root
                invoke emit_post.emit_provenance
				// Exact arms can contain significant whitespace. The formatter has
				// no source-range exclusions, so keep the emitter's original text.
				s_head = mem64[state + defs.State.node_cnt]
				while s_head >u 1 do
					s_head -= 1
					a0 := s_head
					invoke parser.node_ptr
					kind = mem32[r0 + defs.AstNode.kind]
					if kind == defs.NK_ASM_TARGET then
						goto .exact
					end
				end
                invoke fmt.apply
			.exact:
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
s_enum_pfx:       byte "enum ", 0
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
s_emit_pfx:       byte "emit ", 0
s_region_pfx:     byte "region ", 0
s_region_rodata:  byte "region rodata", 10, 0
s_ra_exec:        byte ", exec", 0
s_ra_alloc:       byte ", alloc", 0
s_ra_write:       byte ", write", 0
s_ra_nobits:      byte ", nobits", 0
s_ra_relro:       byte ", relro", 0
s_ra_allow_simd:  byte ", allow_simd", 0
s_ra_align:       byte ", align=", 0
s_ra_req:         byte ", requires=", 0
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
s_input_x6: byte ", x6", 0
s_abi_arg:        byte "abi.arg", 0
s_none_nl:        byte "none", 10, 0
s_ret0_nl:        byte "abi.ret0", 10, 0
s_ret01_nl:       byte "abi.ret0, abi.ret1", 10, 0
s_ret0_pfx:       byte "abi.ret0", 0
s_ret01_pfx:      byte "abi.ret0, abi.ret1", 0
s_clobbers_wide_line:   byte "\tclobbers  abi.volatile_gp, flags", 10, 0
s_clobbers_fp_line:     byte "\tclobbers  abi.volatile, flags", 10, 0
s_span_clamp_hi: byte "\t\t\tif t0 >u t1 then",10,"\t\t\t\tt0 := t1",10,"\t\t\tend",10,0
s_span_clamp_lo: byte "\t\t\tif t1 >u t0 then",10,"\t\t\t\tt1 := t0",10,"\t\t\tend",10,0
s_span_load: byte "\t\t\tt1 = mem64[t0 + 8]",10,"\t\t\tt0 = mem64[t0]",10,0
s_span_ret: byte "\t\t\tr0 := t0",10,"\t\t\tr1 := t1",10,0
s_span_result: byte "\t\t\tt0 := r0",10,"\t\t\tt1 := r1",10,0
s_span_zero: byte "\t\t\tt0 = 0",10,"\t\t\tt1 = 0",10,0
s_span_read_length: byte " + 8]",10,0
s_span_length: byte " + 8] = t1",10,0
s_span_arg_len: byte " + 8] = t0",10,0
s_span_ty: byte "u64[2]",0
s_span_prefix: byte "[]",0
s_const_span_prefix_ns: byte "[]const",0
s_const_span_prefix: byte "[]const ",0
s_escape: byte "_h_", 0
s_reserved: byte "al",0,"ah",0,"bl",0,"bh",0,"cl",0,"ch",0,"dl",0,"dh",0,"fs",0,"ds",0,"cs",0,"es",0,"gs",0,"ss",0,"lr",0,"sp",0
	byte "ax",0,"bx",0,"cx",0,"dx",0,"si",0,"di",0,"bp",0,"spl",0,"bpl",0,"sil",0,"dil",0,"xzr",0,"wzr",0,"wsp",0
	byte "eax",0,"ebx",0,"ecx",0,"edx",0,"esi",0,"edi",0,"ebp",0,"esp",0,"rax",0,"rbx",0,"rcx",0,"rdx",0,"rsi",0,"rdi",0,"rbp",0,"rsp",0,"rip",0
	byte "r8",0,"r9",0,"r10",0,"r11",0,"r12",0,"r13",0,"r14",0,"r15",0
	byte "eip",0,"fp",0,"f32",0,"f64",0,"flags",0,"align",0,"contract",0,"ret",0,"do",0,"end",0
	byte "r8b",0,"r8d",0,"r8w",0,"r9b",0,"r9d",0,"r9w",0,"r10b",0,"r10d",0,"r10w",0,"r11b",0
	byte "r11d",0,"r11w",0,"r12b",0,"r12d",0,"r12w",0,"r13b",0,"r13d",0,"r13w",0,"r14b",0,"r14d",0
	byte "r14w",0,"r15b",0,"r15d",0,"r15w",0,"cr0",0,"cr2",0,"cr3",0,"cr4",0,"cr8",0,"dr0",0
	byte "dr1",0,"dr2",0,"dr3",0,"dr6",0,"dr7",0,"mm0",0,"mm1",0,"mm2",0,"mm3",0,"mm4",0
	byte "mm5",0,"mm6",0,"mm7",0,"st0",0,"st1",0,"st2",0,"st3",0,"st4",0,"st5",0,"st6",0
	byte "st7",0
	byte "byte",0,"word",0,"dword",0,"qword",0,"frame",0,"pin",0,"match",0,"when",0,"emit",0,"fill",0,"reserve",0,"stack",0,"str",0,"push",0,"pop",0,"goto",0,"continue",0,"break",0,0
s_unresolved_asm_output: byte "asm output has no resolved local or parameter", 0
s_target_guards: byte "\t\t\tif_arch x86_64",10,0,"\t\t\tif_arch aarch64",10,0
	byte "\t\t\tif_abi sysv_x64",10,0,"\t\t\tif_abi win64_x64",10,0,"\t\t\tif_abi darwin_x64",10,0
	byte "\t\t\tif_abi aapcs64",10,0,"\t\t\tif_abi win64_a64",10,0,"\t\t\tif_abi darwin_a64",10,0
s_stack_max: byte "\tstack_max ", 0
s_ct_calls_none:    byte "\tcalls none", 10, 0
s_ct_allocs_none:   byte "\tallocations none", 10, 0
s_ct_syscalls_none: byte "\tsyscalls none", 10, 0
s_ct_spills:        byte "\tspills ", 0
s_ct_trusted:       byte "\ttrusted", 10, 0
s_ct_requires:      byte "\trequires ", 0
s_ct_ensures:       byte "\tensures ", 0
s_ct_reads:         byte "\treads ", 0
s_ct_writes:        byte "\twrites ", 0
s_ct_disjoint:      byte "\tdisjoint ", 0
s_prove_inv:        byte "\t\t\t// prove: invariant ", 0
s_prove_dec:        byte "\t\t\t// prove: decreases ", 0
s_prove_secret:     byte "\t// prove: secret ", 0
s_prove_secret_mem: byte "\t// prove: secret_mem ", 0
s_prove_assume:     byte "\t\t\t// prove: assume ", 0
s_spec_true:        byte "true", 0
s_spec_false:       byte "false", 0
s_spec_mem8:        byte "mem8[", 0
s_spec_mem16:       byte "mem16[", 0
s_spec_mem32:       byte "mem32[", 0
s_spec_mem64:       byte "mem64[", 0
s_spec_sext8:       byte "sext8(", 0
s_spec_sext16:      byte "sext16(", 0
s_spec_sext32:      byte "sext32(", 0
s_spec_zext8:       byte "zext8(", 0
s_spec_zext16:      byte "zext16(", 0
s_spec_zext32:      byte "zext32(", 0
m_spec_unlowerable: byte "specification expression cannot be lowered to prover syntax", 0
m_spec_win64_arg:   byte "specification references parameter beyond win64_x64 4-register limit", 0
s_spec_stk_l:       byte "mem64[stack + frame.l", 0
s_spec_plus8:       byte " + 8", 0
s_spec_old:         byte "old", 0
s_spec_old_lp:      byte "old(", 0
s_spec_udiv:        byte "udiv(", 0
s_spec_sdiv:        byte "sdiv(", 0
s_spec_urem:        byte "urem(", 0
s_spec_srem:        byte "srem(", 0
s_spec_asr:         byte "asr(", 0
s_spec_add:         byte " + ", 0
s_spec_sub:         byte " - ", 0
s_spec_mul:         byte " * ", 0
s_spec_bitand:      byte " & ", 0
s_spec_bitor:       byte " | ", 0
s_spec_bitxor:      byte " ^ ", 0
s_spec_shl:         byte " << ", 0
s_spec_shr:         byte " >> ", 0
s_spec_and:         byte " && ", 0
s_spec_or:          byte " || ", 0
s_spec_eq:          byte " == ", 0
s_spec_neq:         byte " != ", 0
s_spec_ltu:         byte " <u ", 0
s_spec_leu:         byte " <=u ", 0
s_spec_gtu:         byte " >u ", 0
s_spec_geu:         byte " >=u ", 0
s_spec_lts:         byte " <s ", 0
s_spec_les:         byte " <=s ", 0
s_spec_gts:         byte " >s ", 0
s_spec_ges:         byte " >=s ", 0
s_limit_stack: byte "stack_max violated: aligned frame including saved registers exceeds byte budget", 0
s_limit_spills: byte "spills violated: total spills exceed spill budget", 0
s_limit_calls: byte "calls none violated: function performs a call", 0
s_reg_budget: byte "reg local exceeds available callee-saved register budget", 0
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
s_capture_arg6: byte "\t\tif_abi win64_x64", 10, "\t\t\tmov rax, [rsp + 56]", 10, "\t\telseif_arch x86", 10, "\t\t\tmov rax, [rsp + 8]", 10, "\t\telse", 10, "\t\tend", 10, 0
s_get_arg6: byte "\t\t\tif_arch x86", 10, "\t\t\t\tmov @t0, rax", 10, "\t\t\telse", 10, "\t\t\t\tmov @t0, x6", 10, "\t\t\tend", 10, 0
s_put_arg6: byte "\t\t\tif_abi win64_x64", 10, "\t\t\t\tmov [rsp + 48], @t0", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmov [rsp], @t0", 10, "\t\t\telse", 10, "\t\t\t\tmov x6, @t0", 10, "\t\t\tend", 10, 0
s_outargs64: byte ", outargs 64", 0
s_outargs16: byte ", outargs 16", 0
s_t0_mov_t1:      byte "\t\t\tt0 := t1", 10, 0
s_rparen:         byte ")", 0
s_comma_outargs48: byte ", outargs 48", 0
s_let_rs_pfx:     byte "\t\tlet ", 0
s_rs_pfx:         byte "r_s", 0
s_at_abi_s:       byte " @ abi.s", 0
s_at_abi_arg:     byte " @ abi.arg", 0
s_abi_s:          byte "abi.s", 0
s_abi_ret0:       byte "abi.ret0", 0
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
s_addr_t0_xargs:  byte "\t\t\taddr_stack @t0, frame.xargs", 10, 0
s_addr_t1_xargs:  byte "\t\t\taddr_stack @t1, frame.xargs", 10, 0
s_xargs_pfx:      byte "xargs: u64[", 0
s_t0_ld64_t1:     byte "\t\t\tt0 = mem64[t1]", 10, 0
s_t0_ld64_t1_p:   byte "\t\t\tt0 = mem64[t1 + ", 0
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
s_prov_canon_id:  byte "hydro-tool:0.4.0:dev", 0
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
s_ld_arg_l_u32:   byte " = mem32[stack + frame.l", 0
s_ld_arg_l_s32:   byte " = smem32[stack + frame.l", 0
s_ld_arg_l_u16:   byte " = mem16[stack + frame.l", 0
s_ld_arg_l_s16:   byte " = smem16[stack + frame.l", 0
s_ld_arg_l_u8:    byte " = mem8[stack + frame.l", 0
s_ld_arg_l_s8:    byte " = smem8[stack + frame.l", 0
s_st_l_32:        byte "\t\t\tmem32[stack + frame.l", 0
s_st_l_16:        byte "\t\t\tmem16[stack + frame.l", 0
s_st_l_8:         byte "\t\t\tmem8[stack + frame.l", 0
s_ind_t0:         byte "\t\t\tt0", 0
s_ind_t1:         byte "\t\t\tt1", 0
s_t0_and_imm:     byte "\t\t\tt0 &= ", 0
s_t0_or_imm:      byte "\t\t\tt0 |= ", 0
s_t0_xor_imm:     byte "\t\t\tt0 ^= ", 0
s_r0_eq_imm:      byte "\t\t\tr0 = ", 0
s_a0_mov_rs: byte "\t\t\ta0 := r_s",0
s_reload_a0_e: byte "\t\t\ta0 = mem64[stack + frame.e",0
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
s_clear_lowest:   byte "\t\t\tif_arch x86", 10, "\t\t\t\tlea @t1, [@t0 - 1]", 10, "\t\t\t\tand @t0, @t1", 10, "\t\t\telseif_arch aarch64", 10, "\t\t\t\tsub @t1, @t0, 1", 10, "\t\t\t\tand @t0, @t0, @t1", 10, "\t\t\tend", 10, 0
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
s_asm_do: byte "\t\t\tdo", 10, 0
s_asm_let: byte "\t\t\t\tlet ", 0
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
s_hty_u8x16:      byte "u8x16", 0
s_hty_u8x32:      byte "u8x32", 0
s_u32_lbrack:     byte "u32[", 0
s_vspill_decl:    byte ": u8[16]", 0
s_vspill_wide:    byte ": u8[32]", 0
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
s_dedup_t0_32:     byte "t0:32 ", 0
s_dedup_mem8:      byte "t0 = mem8[", 0
s_dedup_mem16:     byte "t0 = mem16[", 0
s_dedup_mem32:     byte "t0 = mem32[", 0
// ---- Milestone B: Native 32-bit u32 & copy-zext32 fusion strings ----
s_t0_32_mov_r0:    byte "\t\t\tt0:32 := r0:32", 10, 0
s_t0_32_mov_r1:    byte "\t\t\tt0:32 := r1:32", 10, 0
s_t0_32_mov_a_pfx: byte "\t\t\tt0:32 := a", 0
s_t0_32_mov_rs:    byte "\t\t\tt0:32 := r_s", 0
s_colon32_mov_a:   byte ":32 := a", 0
s_t0_32_nl:        byte "t0:32", 10, 0
s_t0_32_neg:       byte "\t\t\tt0:32 = -t0:32", 10, 0
s_t0_32_not:       byte "\t\t\tt0:32 = ~t0:32", 10, 0
s_t0_32_add_imm:   byte "\t\t\tt0:32 += ", 0
s_t0_32_sub_imm:   byte "\t\t\tt0:32 -= ", 0
s_t0_32_inc:       byte "\t\t\tt0:32 += 1", 10, 0
s_t0_32_and_imm:   byte "\t\t\tt0:32 &= ", 0
s_t0_32_or_imm:    byte "\t\t\tt0:32 |= ", 0
s_t0_32_xor_imm:   byte "\t\t\tt0:32 ~= ", 0
s_t0_32_shl:       byte "\t\t\tt0:32 <<= ", 0
s_t0_32_add_t1:    byte "\t\t\tt0:32 += t1:32", 10, 0
s_t0_32_sub_t1:    byte "\t\t\tt0:32 -= t1:32", 10, 0
s_t0_32_mul_t1:    byte "\t\t\tt0:32 *= t1:32", 10, 0
s_t0_32_and_t1:    byte "\t\t\tt0:32 &= t1:32", 10, 0
s_t0_32_or_t1:     byte "\t\t\tt0:32 |= t1:32", 10, 0
s_t0_32_xor_t1:    byte "\t\t\tt0:32 ~= t1:32", 10, 0
s_t0_32_add_rs:    byte "\t\t\tt0:32 += r_s", 0
s_t0_32_sub_rs:    byte "\t\t\tt0:32 -= r_s", 0
s_t0_32_mul_rs:    byte "\t\t\tt0:32 *= r_s", 0
s_t0_32_and_rs:    byte "\t\t\tt0:32 &= r_s", 0
s_t0_32_or_rs:     byte "\t\t\tt0:32 |= r_s", 0
s_t0_32_xor_rs:    byte "\t\t\tt0:32 ~= r_s", 0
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
s_vec_ld32_0:      byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tldr q0, [@t0]", 10, "\t\t\t\tldr q1, [@t0, 16]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tvmovdqu ymm0, [@t0]", 10, "\t\t\tend", 10, 0
s_vec_ld32_1:      byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tldr q2, [@t0]", 10, "\t\t\t\tldr q3, [@t0, 16]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tvmovdqu ymm1, [@t0]", 10, "\t\t\tend", 10, 0
s_vec_st32_t0:      byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tstr q0, [@t0]", 10, "\t\t\t\tstr q1, [@t0, 16]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tvmovdqu [@t0], ymm0", 10, "\t\t\tend", 10, 0
s_vec_st32_t1:      byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tstr q0, [@t1]", 10, "\t\t\t\tstr q1, [@t1, 16]", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tvmovdqu [@t1], ymm0", 10, "\t\t\tend", 10, 0
// Pack each sign bit into its lane number with pairwise shifts. The low
// byte of each 64-bit half then holds eight sign bits; UZP1 gathers them.
s_vec_mask16:
	byte "\t\t\tif_arch x86", 10
	byte "\t\t\t\tpmovmskb @t0:32, xmm0", 10
	byte "\t\t\telseif_arch aarch64", 10
	byte "\t\t\t\tushr v0.16b, v0.16b, 7", 10
	byte "\t\t\t\tusra v0.8h, v0.8h, 7", 10
	byte "\t\t\t\tusra v0.4s, v0.4s, 14", 10
	byte "\t\t\t\tusra v0.2d, v0.2d, 28", 10
	byte "\t\t\t\tuzp1 v0.16b, v0.16b, v0.16b", 10
	byte "\t\t\t\tuzp1 v0.16b, v0.16b, v0.16b", 10
	byte "\t\t\t\tuzp1 v0.16b, v0.16b, v0.16b", 10
	byte "\t\t\t\tumov @t0:32, v0.h[0]", 10
	byte "\t\t\tend", 10
	byte 0
s_vec_mask32:
	byte "\t\t\tif_arch x86", 10
	byte "\t\t\t\tvpmovmskb @t0:32, ymm0", 10
	byte "\t\t\telseif_arch aarch64", 10
	byte "\t\t\t\tushr v0.16b, v0.16b, 7", 10
	byte "\t\t\t\tushr v1.16b, v1.16b, 7", 10
	byte "\t\t\t\tusra v0.8h, v0.8h, 7", 10
	byte "\t\t\t\tusra v1.8h, v1.8h, 7", 10
	byte "\t\t\t\tusra v0.4s, v0.4s, 14", 10
	byte "\t\t\t\tusra v1.4s, v1.4s, 14", 10
	byte "\t\t\t\tusra v0.2d, v0.2d, 28", 10
	byte "\t\t\t\tusra v1.2d, v1.2d, 28", 10
	byte "\t\t\t\tuzp1 v0.16b, v0.16b, v1.16b", 10
	byte "\t\t\t\tuzp1 v0.16b, v0.16b, v0.16b", 10
	byte "\t\t\t\tuzp1 v0.16b, v0.16b, v0.16b", 10
	byte "\t\t\t\tumov @t0:32, v0.s[0]", 10
	byte "\t\t\tend", 10
	byte 0
s_vec_splat_0:    byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tdup v0.4s, @t0:32", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd xmm0, @t0:32", 10, "\t\t\t\tpshufd xmm0, xmm0, 0", 10, "\t\t\tend", 10, 0
s_vec_splat_1:    byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tdup v1.4s, @t0:32", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd xmm1, @t0:32", 10, "\t\t\t\tpshufd xmm1, xmm1, 0", 10, "\t\t\tend", 10, 0
s_vec_bcast16:    byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tdup v0.16b, @t0:32", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovd xmm0, @t0:32", 10, "\t\t\t\tpunpcklbw xmm0, xmm0", 10, "\t\t\t\tpshuflw xmm0, xmm0, 0", 10, "\t\t\t\tpshufd xmm0, xmm0, 0", 10, "\t\t\tend", 10, 0
s_vec_bcast32:    byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tdup v0.16b, @t0:32", 10, "\t\t\t\tdup v1.16b, @t0:32", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tvmovd xmm0, @t0:32", 10, "\t\t\t\tvpbroadcastb ymm0, xmm0", 10, "\t\t\tend", 10, 0
s_byte_move32: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\torr v2.16b, v0.16b, v0.16b", 10, "\t\t\t\torr v3.16b, v1.16b, v1.16b", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tvmovdqa ymm1, ymm0", 10, "\t\t\tend", 10, 0
s_byte_and16: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tand v0.16b, v0.16b, v1.16b", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tpand xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_byte_or16: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\torr v0.16b, v0.16b, v1.16b", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tpor xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_byte_xor16: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\teor v0.16b, v0.16b, v1.16b", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tpxor xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_byte_eq16: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tcmeq v0.16b, v0.16b, v1.16b", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tpcmpeqb xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_byte_and32: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tand v0.16b, v0.16b, v2.16b", 10, "\t\t\t\tand v1.16b, v1.16b, v3.16b", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tvpand ymm0, ymm0, ymm1", 10, "\t\t\tend", 10, 0
s_byte_or32: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\torr v0.16b, v0.16b, v2.16b", 10, "\t\t\t\torr v1.16b, v1.16b, v3.16b", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tvpor ymm0, ymm0, ymm1", 10, "\t\t\tend", 10, 0
s_byte_xor32: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\teor v0.16b, v0.16b, v2.16b", 10, "\t\t\t\teor v1.16b, v1.16b, v3.16b", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tvpxor ymm0, ymm0, ymm1", 10, "\t\t\tend", 10, 0
s_byte_eq32: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tcmeq v0.16b, v0.16b, v2.16b", 10, "\t\t\t\tcmeq v1.16b, v1.16b, v3.16b", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tvpcmpeqb ymm0, ymm0, ymm1", 10, "\t\t\tend", 10, 0
s_byte_not32: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tnot v0.16b, v0.16b", 10, "\t\t\t\tnot v1.16b, v1.16b", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tvpcmpeqd ymm1, ymm1, ymm1", 10, "\t\t\t\tvpxor ymm0, ymm0, ymm1", 10, "\t\t\tend", 10, 0
s_byte_left: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tshl v0.16b, v0.16b, ", 0
s_byte_right: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tushr v0.16b, v0.16b, ", 0
s_byte_left_hi: byte 10, "\t\t\t\tshl v1.16b, v1.16b, ", 0
s_byte_right_hi: byte 10, "\t\t\t\tushr v1.16b, v1.16b, ", 0
s_byte_left16: byte 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tpsllw xmm0, ", 0
s_byte_right16: byte 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tpsrlw xmm0, ", 0
s_byte_left32: byte 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tvpsllw ymm0, ymm0, ", 0
s_byte_right32: byte 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tvpsrlw ymm0, ymm0, ", 0
s_byte_mask_imm: byte "\t\t\t\tmov @t0:32, ", 0
s_byte_mask16: byte 10, "\t\t\t\tmovd xmm1, @t0:32", 10, "\t\t\t\tpshufd xmm1, xmm1, 0", 10, "\t\t\t\tpand xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_byte_mask32: byte 10, "\t\t\t\tvmovd xmm1, @t0:32", 10, "\t\t\t\tvpbroadcastb ymm1, xmm1", 10, "\t\t\t\tvpand ymm0, ymm0, ymm1", 10, "\t\t\tend", 10, 0
// TBL zeros out-of-range indices. Preserve bit 7 and the low nibble to
// match PSHUFB, with independent tables for the two halves of a u8x32.
s_vec_shuffle_move16: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tmovi v2.16b, 143", 10, "\t\t\t\tand v1.16b, v0.16b, v2.16b", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tmovdqa xmm1, xmm0", 10, "\t\t\tend", 10, 0
s_vec_shuffle16:   byte "\t\t\tif_arch aarch64", 10, "\t\t\t\ttbl v0.16b, {v0.16b}, v1.16b", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tpshufb xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_shuffle_move32: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tmovi v4.16b, 143", 10, "\t\t\t\tand v2.16b, v0.16b, v4.16b", 10, "\t\t\t\tand v3.16b, v1.16b, v4.16b", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tvmovdqa ymm1, ymm0", 10, "\t\t\tend", 10, 0
s_vec_shuffle32:   byte "\t\t\tif_arch aarch64", 10, "\t\t\t\ttbl v0.16b, {v0.16b}, v2.16b", 10, "\t\t\t\ttbl v1.16b, {v1.16b}, v3.16b", 10, "\t\t\telseif_arch x86", 10, "\t\t\t\tvpshufb ymm0, ymm0, ymm1", 10, "\t\t\tend", 10, 0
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
s_vec_h_add: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tadd v0.8h, v0.8h, v1.8h", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tpaddw xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_h_sub: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tsub v0.8h, v0.8h, v1.8h", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tpsubw xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_h_mul: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tmul v0.8h, v0.8h, v1.8h", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tpmullw xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_h_cmeq: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tcmeq v0.8h, v0.8h, v1.8h", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tpcmpeqw xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_h_smin: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tsmin v0.8h, v0.8h, v1.8h", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tpminsw xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_h_smax: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tsmax v0.8h, v0.8h, v1.8h", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tpmaxsw xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_h_umin: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tumin v0.8h, v0.8h, v1.8h", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tpcmpeqd xmm2, xmm2", 10, "\t\t\t\tpsllw xmm2, 15", 10, "\t\t\t\tpxor xmm0, xmm2", 10, "\t\t\t\tpxor xmm1, xmm2", 10, "\t\t\t\tpminsw xmm0, xmm1", 10, "\t\t\t\tpxor xmm0, xmm2", 10, "\t\t\tend", 10, 0
s_vec_h_umax: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tumax v0.8h, v0.8h, v1.8h", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tpcmpeqd xmm2, xmm2", 10, "\t\t\t\tpsllw xmm2, 15", 10, "\t\t\t\tpxor xmm0, xmm2", 10, "\t\t\t\tpxor xmm1, xmm2", 10, "\t\t\t\tpmaxsw xmm0, xmm1", 10, "\t\t\t\tpxor xmm0, xmm2", 10, "\t\t\tend", 10, 0
s_vec_b_add: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tadd v0.16b, v0.16b, v1.16b", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tpaddb xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_b_sub: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tsub v0.16b, v0.16b, v1.16b", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tpsubb xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_b_umin: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tumin v0.16b, v0.16b, v1.16b", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tpminub xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_b_umax: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tumax v0.16b, v0.16b, v1.16b", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tpmaxub xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_q_add: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tadd v0.2d, v0.2d, v1.2d", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tpaddq xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_q_sub: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tsub v0.2d, v0.2d, v1.2d", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tpsubq xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_q_cmeq: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tcmeq v0.2d, v0.2d, v1.2d", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tpcmpeqd xmm0, xmm1", 10, "\t\t\t\tpshufd xmm1, xmm0, 0xb1", 10, "\t\t\t\tpand xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_d_fadd: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfadd v0.2d, v0.2d, v1.2d", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\taddpd xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_d_fsub: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfsub v0.2d, v0.2d, v1.2d", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tsubpd xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_d_fmul: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmul v0.2d, v0.2d, v1.2d", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tmulpd xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_d_fdiv: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfdiv v0.2d, v0.2d, v1.2d", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tdivpd xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_d_fminnm: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfminnm v0.2d, v0.2d, v1.2d", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tminpd xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_d_fmaxnm: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tfmaxnm v0.2d, v0.2d, v1.2d", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tmaxpd xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_w_cmeq: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tcmeq v0.4s, v0.4s, v1.4s", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tpcmpeqd xmm0, xmm1", 10, "\t\t\tend", 10, 0
s_vec_h_splat_0: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tdup v0.8h, @t0:32", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tmovd xmm0, @t0:32", 10, "\t\t\t\tpshuflw xmm0, xmm0, 0", 10, "\t\t\t\tpshufd xmm0, xmm0, 0", 10, "\t\t\tend", 10, 0
s_vec_q_splat_0: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tdup v0.2d, @t0", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tmovq xmm0, @t0", 10, "\t\t\t\tpunpcklqdq xmm0, xmm0", 10, "\t\t\tend", 10, 0
s_vec_h_splat_1: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tdup v1.8h, @t0:32", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tmovd xmm1, @t0:32", 10, "\t\t\t\tpshuflw xmm1, xmm1, 0", 10, "\t\t\t\tpshufd xmm1, xmm1, 0", 10, "\t\t\tend", 10, 0
s_vec_q_splat_1: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tdup v1.2d, @t0", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tmovq xmm1, @t0", 10, "\t\t\t\tpunpcklqdq xmm1, xmm1", 10, "\t\t\tend", 10, 0
s_vec_b_splat_1: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tdup v1.16b, @t0:32", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tmovd xmm1, @t0:32", 10, "\t\t\t\tpunpcklbw xmm1, xmm1", 10, "\t\t\t\tpshuflw xmm1, xmm1, 0", 10, "\t\t\t\tpshufd xmm1, xmm1, 0", 10, "\t\t\tend", 10, 0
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
