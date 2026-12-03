// Structured Stack Frame Blocks (`frame save ... locals(...) align 16 ... end`)
// and Mechanical Instruction Expansions (`addr`, `ldsym`, `movi`, `call`, `tail`, `vcall`, `sys_trap`).
// Deterministic prologue/epilogue expansion matching C17 src/asm_core.c byte-for-byte.

FRAME_CONST_MAX = 4096
FC_BUCKETS      = 1024
FC_BUCKET_MASK  = 1023
FC_HEADS_OFF    = 0
FC_TAILS_OFF    = 8192
FC_ENTRIES_OFF  = 16384

struct ActiveFrame
    active:       u64
    frame_id:     u64
    cond_depth:   u64
    open_line:    u64
    n_saved:      u64
    n_saved_d:    u64
    outargs_size: u64
    locals_size:  u64
    save_base:    u64
    dsave_base:   u64
    save_area:    u64
    split_sub:    u64
    frame_size:   u64
    a64_preidx:   u64
    call_align:   u64
    save_regs:    u8[32]
    save_dregs:   u8[32]
end
assert ActiveFrame.SIZE == 184

FR_ACTIVE     = ActiveFrame.active
FR_ID         = ActiveFrame.frame_id
FR_CDEPTH     = ActiveFrame.cond_depth
FR_LINE       = ActiveFrame.open_line
FR_NSAVED     = ActiveFrame.n_saved
FR_NSAVED_D   = ActiveFrame.n_saved_d
FR_OUTARGS_SZ = ActiveFrame.outargs_size
FR_LOCALS_SZ  = ActiveFrame.locals_size
FR_SAVE_BASE  = ActiveFrame.save_base
FR_DSAVE_BASE = ActiveFrame.dsave_base
FR_SAVE_AREA  = ActiveFrame.save_area
FR_SPLIT_SUB  = ActiveFrame.split_sub
FR_FRAME_SZ   = ActiveFrame.frame_size
FR_A64_PRE    = ActiveFrame.a64_preidx
FR_CALL_ALIGN = ActiveFrame.call_align
FR_SAVED      = ActiveFrame.save_regs
FR_SAVED_D    = ActiveFrame.save_dregs
FR_SIZE       = ActiveFrame.SIZE

struct FrameConst
    frame_id: u64
    name:     u64
    val:      u64
    next:     u64
end
assert FrameConst.SIZE == 32

FC_FID  = FrameConst.frame_id
FC_NAME = FrameConst.name
FC_VAL  = FrameConst.val
FC_NEXT = FrameConst.next
FC_SIZE = FrameConst.SIZE

// Parameter record for frames.parse_open / frames.parse_open_portable / frames.parse_open_impl
struct ParseOpenArgs
    mod:         u64
    scope:       u64
    bits:        u64
    toks:        u64
    ntoks:       u64
    pos_ptr:     u64
    file:        u64
    kw_line:     u64
    cond_depth:  u64
    out_fr:      u64
    is_portable: u64
end
assert ParseOpenArgs.SIZE == 88

POA_MOD        = ParseOpenArgs.mod
POA_SCOPE      = ParseOpenArgs.scope
POA_BITS       = ParseOpenArgs.bits
POA_TOKS       = ParseOpenArgs.toks
POA_NTOKS      = ParseOpenArgs.ntoks
POA_POS_PTR    = ParseOpenArgs.pos_ptr
POA_FILE       = ParseOpenArgs.file
POA_KW_LINE    = ParseOpenArgs.kw_line
POA_COND_DEPTH = ParseOpenArgs.cond_depth
POA_OUT_FR     = ParseOpenArgs.out_fr
POA_PORTABLE   = ParseOpenArgs.is_portable
POA_SIZE       = ParseOpenArgs.SIZE

// Internal state for parse_open_save / parse_open_locals helpers
struct ParseOpenCtx
    args:        u64
    seen_save:   u64
    seen_save_d: u64
    want_align:  u64
    tmp_lname:   u64
    saw_lr_noop: u64
end
assert ParseOpenCtx.SIZE == 48

POC_ARGS       = ParseOpenCtx.args
POC_SEEN_SAVE  = ParseOpenCtx.seen_save
POC_SEEN_SAVED = ParseOpenCtx.seen_save_d
POC_WANT_ALIGN = ParseOpenCtx.want_align
POC_TMP_LNAME  = ParseOpenCtx.tmp_lname
POC_SAW_LR     = ParseOpenCtx.saw_lr_noop
POC_SIZE       = ParseOpenCtx.SIZE

// Parameter record for internal emit_a64_pair
struct EmitA64PairArgs
    op_str: u64
    reg_ch: u64
    r0:     u64
    r1:     u64
    off:    u64
    mode:   u64
    ctx:    u64
end
assert EmitA64PairArgs.SIZE == 56

EPA_OP   = EmitA64PairArgs.op_str
EPA_CH   = EmitA64PairArgs.reg_ch
EPA_R0   = EmitA64PairArgs.r0
EPA_R1   = EmitA64PairArgs.r1
EPA_OFF  = EmitA64PairArgs.off
EPA_MODE = EmitA64PairArgs.mode
EPA_CTX  = EmitA64PairArgs.ctx
EPA_SIZE = EmitA64PairArgs.SIZE

// Parameter record for frames.try_expand_mech_insn
struct MechArgs
    toks:    u64
    ntoks:   u64
    pos_ptr: u64
    file:    u64
    mod:     u64
    scope:   u64
    bits:    u64
end
assert MechArgs.SIZE == 56

MA_TOKS    = MechArgs.toks
MA_NTOKS   = MechArgs.ntoks
MA_POS_PTR = MechArgs.pos_ptr
MA_FILE    = MechArgs.file
MA_MOD     = MechArgs.mod
MA_SCOPE   = MechArgs.scope
MA_BITS    = MechArgs.bits
MA_SIZE    = MechArgs.SIZE

// Internal context shared by mech_expand_* helpers
struct MechCtx
    args:       u64
    expr_buf:   u64
    line_buf:   u64
    kind:       u64
    line:       u64
    reg_name:   u64
    is64:       u64
    rnum:       u64
    expr_start: u64
    expr_end:   u64
    aux0:       u64
    aux1:       u64
end
assert MechCtx.SIZE == 96

MCX_ARGS       = MechCtx.args
MCX_EXPR_BUF   = MechCtx.expr_buf
MCX_LINE_BUF   = MechCtx.line_buf
MCX_KIND       = MechCtx.kind
MCX_LINE       = MechCtx.line
MCX_REG_NAME   = MechCtx.reg_name
MCX_IS64       = MechCtx.is64
MCX_RNUM       = MechCtx.rnum
MCX_EXPR_START = MechCtx.expr_start
MCX_EXPR_END   = MechCtx.expr_end
MCX_AUX0       = MechCtx.aux0
MCX_AUX1       = MechCtx.aux1
MCX_SIZE       = MechCtx.SIZE

// ============================================================================
// Portable Contracts (all 31 routines unconditionally proven on both ABIs)
// ============================================================================

contract add_const
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract lookup_const
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract buf_cstr
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract buf_u64
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

contract parse_a64_dreg
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract parse_save_reg
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract is_portable_save_role
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract buf_hex
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

contract parse_mech_gp_reg
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract format_tok_span
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract a64_fits_single_mov
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

if_arch aarch64
    contract emit_synth_str
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract emit_a64_pair
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract emit_a64_single
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract emit_prefix_u64
        inputs    abi.arg0, abi.arg1, abi.arg2, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract emit_prefix_str
        inputs    abi.arg0, abi.arg1, abi.arg2, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract emit_x64_xmm
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract emit_prologue
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract emit_epilogue
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract parse_open
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract parse_open_portable
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract parse_open_save
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract parse_open_locals
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract parse_open_impl
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract try_eval_const_quiet
        inputs    abi.arg0, abi.arg1, abi.arg2, state
        outputs   abi.ret0, abi.arg1, abi.arg2
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract mech_expand_addr_ldsym
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract mech_expand_movi
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract mech_expand_calltail
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract mech_expand_vcall
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract mech_expand_systrap
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract try_expand_mech_insn
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
elseif_arch x86
    contract emit_synth_str
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract emit_a64_pair
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract emit_a64_single
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract emit_prefix_u64
        inputs    abi.arg0, abi.arg1, abi.arg2, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract emit_prefix_str
        inputs    abi.arg0, abi.arg1, abi.arg2, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract emit_x64_xmm
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract emit_prologue
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract emit_epilogue
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract parse_open
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract parse_open_portable
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract parse_open_save
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract parse_open_locals
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract parse_open_impl
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract try_eval_const_quiet
        inputs    abi.arg0, abi.arg1, abi.arg2, state
        outputs   abi.ret0, abi.arg1, abi.arg2
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract mech_expand_addr_ldsym
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract mech_expand_movi
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract mech_expand_calltail
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract mech_expand_vcall
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract mech_expand_systrap
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract try_expand_mech_insn
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
end

align 4
// add_const(a0=frame_id, a1=name, a2=val)
add_const:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_fid @ abi.s0, s_name @ abi.s1, s_val @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_fid = a0
            s_name = a1
            s_val = a2
            a0 = mem64[state + kyogre.ST_FRAME_CONSTS]
            if a0 == 0 then
                movi @a0, FC_ENTRIES_OFF + FRAME_CONST_MAX * FC_SIZE
                invoke sys.alloc
                mem64[state + kyogre.ST_FRAME_CONSTS] = r0
                a0 := r0
            end
            a1 = mem64[state + kyogre.ST_FRAME_CONST_LEN]
            t0 = FRAME_CONST_MAX
            if a1 <s t0 then
                a2 = FC_ENTRIES_OFF
                a2 += a0
                t1 = a1
                t1 <<= 5
                t1 += a2
                mem64[t1 + FC_FID] = s_fid
                mem64[t1 + FC_NAME] = s_name
                mem64[t1 + FC_VAL] = s_val
                t0 = 0
                mem64[t1 + FC_NEXT] = t0
                a1 += 1
                mem64[state + kyogre.ST_FRAME_CONST_LEN] = a1

                a3 = s_fid
                a3 &= FC_BUCKET_MASK
                a3 <<= 3
                a3 += a0
                t0 = FC_TAILS_OFF
                t0 += a3
                t1 = mem64[t0]
                if t1 == 0 then
                    mem64[a3] = a1
                    mem64[t0] = a1
                else
                    t1 -= 1
                    t1 <<= 5
                    t1 += a2
                    mem64[t1 + FC_NEXT] = a1
                    mem64[t0] = a1
                end
            end
        end
        ret
    end

// lookup_const(a0=frame_id, a1=name) -> r0=val, r1=found(1/0)
lookup_const:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
        let s_fid @ abi.s0, s_name @ abi.s1, s_entries @ abi.s2, s_ent @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_fid = a0
            s_name = a1
            t0 = mem64[state + kyogre.ST_FRAME_CONSTS]
            if t0 == 0 then
                r0 = 0
                r1 = 0
                goto .lc_ret
            end
            t1 = s_fid
            t1 &= FC_BUCKET_MASK
            t1 <<= 3
            t1 += t0
            t1 = mem64[t1]
            s_entries = FC_ENTRIES_OFF
            s_entries += t0
            while t1 ~= 0 do
                s_ent = t1
                s_ent -= 1
                s_ent <<= 5
                s_ent += s_entries
                t0 = mem64[s_ent + FC_FID]
                if t0 == s_fid then
                    a0 = mem64[s_ent + FC_NAME]
                    a1 = s_name
                    invoke sys.streq
                    if r0 ~= 0 then
                        r0 = mem64[s_ent + FC_VAL]
                        r1 = 1
                        goto .lc_ret
                    end
                end
                t1 = mem64[s_ent + FC_NEXT]
            end
            r0 = 0
            r1 = 0
        .lc_ret:
        end
        ret
    end

// ---- Local String Buffer Formatting Helpers ----
// buf_cstr(a0=dst_ptr, a1=cstr) -> r0=new_dst_ptr
buf_cstr:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r0 @ abi.ret0, t0 @ abi.t0
        assert_distinct r0, a1, t0
        r0 := a0
        t0 = mem8[a1]
        while t0 ~= 0 do
            mem8[r0] = t0
            r0 += 1
            a1 += 1
            t0 = mem8[a1]
        end
        t0 = 0
        mem8[r0] = t0
        ret
    end

// buf_u64(a0=dst_ptr, a1=u64 val) -> r0=new_dst_ptr
buf_u64:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
        assert_distinct r0, r1, a3, a4, a5, t0, t1
        frame locals(dig: u8[32])
            a3 = a0
            r0 = a1
            addr_stack @a4, frame.dig
            a4 += 32
            a5 = a4
            t0 = 10
            repeat
                if_arch aarch64
                    udiv @t1, @r0, @t0
                    msub @r1, @t1, @t0, @r0
                    mov @r0, @t1
                elseif_arch x86
                    xor edx, edx
                    div @t0
                end
                r1 += '0'
                a4 -= 1
                mem8[a4] = r1
            until r0 == 0
            while a4 <u a5 do
                t0 = mem8[a4]
                mem8[a3] = t0
                a4 += 1
                a3 += 1
            end
            t0 = 0
            mem8[a3] = t0
            r0 = a3
        end
        ret
    end

// emit_synth_str(a0=text, a1=mod, a2=scope, a3=bits, a4=file, a5=line) -> r0=stmt_or_0
emit_synth_str:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let s_text @ abi.s0, s_mod @ abi.s1, s_scope @ abi.s2
        let s_bits @ abi.s3, s_file @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(line_sp: u64, pos_sp: u64), align 16
            s_text = a0
            s_mod = a1
            s_scope = a2
            s_bits = a3
            s_file = a4
            mem64[stack + frame.line_sp] = a5
            t0 = 0
            mem64[stack + frame.pos_sp] = t0

            a0 := s_text
            invoke sys.strlen
            a2 = r0
            a0 = s_file
            if a0 == 0 then
                addr.near @a0, _s_frame_file
            end
            a1 = s_text
            invoke lexer.lex_source
            a0 := r0
            a1 := r1
            addr_stack @a2, frame.pos_sp
            a3 = s_file
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_AARCH64 then
                invoke a64_enc.parse_insn
            else
                a4 = s_bits
                invoke x86_enc.parse_insn
            end
            if r0 ~= 0 then
                a0 := r0
                a1 = s_mod
                a2 = s_scope
                a3 = s_bits
                a4 = s_file
                a5 = mem64[stack + frame.line_sp]
                invoke core.emit_insn_stmt
            end
        end
        ret
    end

_s_frame_file: byte "<frame>", 0

align 4
// parse_a64_dreg(a0=name) -> r0=rnum (0..31) or -1
parse_a64_dreg:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        assert_distinct r0, a1, a2, a3, t0, t1
        t0 = mem8[a0]
        t0 |= 32
        if t0 ~= 'd' then
            r0 = -1
            ret
        end
        t0 = mem8[a0 + 1]
        if t0 <u '0' then
            r0 = -1
            ret
        end
        if t0 >u '9' then
            r0 = -1
            ret
        end
        if t0 == '0' then
            t1 = mem8[a0 + 2]
            if t1 ~= 0 then
                r0 = -1
                ret
            end
        end
        a1 = a0
        a1 += 1
        a2 = 0
        a3 = 10
        t0 = mem8[a1]
        while t0 ~= 0 do
            t0 -= '0'
            if t0 >u 9 then
                r0 = -1
                ret
            end
            a2 *= a3
            a2 += t0
            if a2 >s 31 then
                r0 = -1
                ret
            end
            a1 += 1
            t0 = mem8[a1]
        end
        r0 = a2
        ret
    end

// parse_save_reg(a0=name) -> r0=rnum (or -1), r1=is_dreg(0/1)
parse_save_reg:
    do portable
        let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let s_name @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_name = a0
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_AARCH64 then
                invoke a64_enc.parse_reg
                if r0 == a64_enc.RCLS_X then
                    if r1 <s 31 then
                        r0 = r1
                        r1 = 0
                        goto .psr_ret
                    end
                    r0 = -1
                    r1 = 0
                    goto .psr_ret
                end
                a0 = s_name
                invoke parse_a64_dreg
                if r0 >=s 0 then
                    r1 = 1
                    goto .psr_ret
                end
                r0 = -1
                r1 = 0
                goto .psr_ret
            end
            invoke x86_enc.parse_reg
            if r0 == x86_enc.XR_GP64 then
                if r1 ~= 4 then
                    r0 = r1
                    r1 = 0
                    goto .psr_ret
                end
                r0 = -1
                r1 = 0
                goto .psr_ret
            end
            if r0 == x86_enc.XR_XMM then
                if r1 <s 16 then
                    r0 = r1
                    r1 = 1
                    goto .psr_ret
                end
            end
            r0 = -1
            r1 = 0
        .psr_ret:
        end
        ret
    end

// ---- Emit Helpers for Prologue & Epilogue ----
// emit_a64_pair(a0=EmitA64PairArgs*)
emit_a64_pair:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0
        let s_args @ abi.s0, s_buf @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(buf: u8[104]), align 16
            s_args = a0
            addr_stack @s_buf, frame.buf

            a0 = s_buf
            a1 = mem64[s_args + EPA_OP]
            invoke buf_cstr
            t0 = mem64[s_args + EPA_CH]
            mem8[r0] = t0
            r0 += 1
            a0 := r0
            a1 = mem64[s_args + EPA_R0]
            invoke buf_u64
            a0 := r0
            addr.near @a1, s_cm
            invoke buf_cstr
            t0 = mem64[s_args + EPA_CH]
            mem8[r0] = t0
            r0 += 1
            a0 := r0
            a1 = mem64[s_args + EPA_R1]
            invoke buf_u64
            a0 := r0
            t0 = mem64[s_args + EPA_MODE]
            if t0 == 1 then
                addr.near @a1, s_sp_neg
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_args + EPA_OFF]
                invoke buf_u64
                a0 := r0
                addr.near @a1, s_rbb
                invoke buf_cstr
            elseif t0 == 2 then
                addr.near @a1, s_sp_post
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_args + EPA_OFF]
                invoke buf_u64
            else
                addr.near @a1, s_sp_off
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_args + EPA_OFF]
                invoke buf_u64
                a0 := r0
                addr.near @a1, s_rb
                invoke buf_cstr
            end
            t0 = mem64[s_args + EPA_CTX]
            a0 = s_buf
            a1 = mem64[t0 + 0]
            a2 = mem64[t0 + 8]
            a3 = mem64[t0 + 16]
            a4 = mem64[t0 + 24]
            a5 = mem64[t0 + 32]
            invoke emit_synth_str
        end
        ret
    end

// emit_a64_single(a0=op_str, a1=reg_ch('x'|'d'), a2=r, a3=off, a4=ctx_ptr)
emit_a64_single:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0
        let s_ch @ abi.s0, s_r @ abi.s1, s_off @ abi.s2, s_ctx @ abi.s3, s_buf @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf: u8[104]), align 16
            s_ch = a1
            s_r = a2
            s_off = a3
            s_ctx = a4
            addr_stack @s_buf, frame.buf

            a1 = a0
            a0 = s_buf
            invoke buf_cstr
            mem8[r0] = s_ch
            r0 += 1
            a0 := r0
            a1 = s_r
            invoke buf_u64
            a0 := r0
            addr.near @a1, s_sp_off
            invoke buf_cstr
            a0 := r0
            a1 = s_off
            invoke buf_u64
            a0 := r0
            addr.near @a1, s_rb
            invoke buf_cstr

            a0 = s_buf
            a1 = mem64[s_ctx + 0]
            a2 = mem64[s_ctx + 8]
            a3 = mem64[s_ctx + 16]
            a4 = mem64[s_ctx + 24]
            a5 = mem64[s_ctx + 32]
            invoke emit_synth_str
        end
        ret
    end

// emit_prefix_u64(a0=prefix_str, a1=val, a2=ctx_ptr)
emit_prefix_u64:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0
        let s_val @ abi.s0, s_ctx @ abi.s1, s_buf @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(buf: u8[104]), align 16
            s_val = a1
            s_ctx = a2
            addr_stack @s_buf, frame.buf

            a1 = a0
            a0 = s_buf
            invoke buf_cstr
            a0 := r0
            a1 = s_val
            invoke buf_u64
            a0 = s_buf
            a1 = mem64[s_ctx + 0]
            a2 = mem64[s_ctx + 8]
            a3 = mem64[s_ctx + 16]
            a4 = mem64[s_ctx + 24]
            a5 = mem64[s_ctx + 32]
            invoke emit_synth_str
        end
        ret
    end

// emit_prefix_str(a0=prefix_str, a1=suffix_str, a2=ctx_ptr)
emit_prefix_str:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0
        let s_suf @ abi.s0, s_ctx @ abi.s1, s_buf @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(buf: u8[104]), align 16
            s_suf = a1
            s_ctx = a2
            addr_stack @s_buf, frame.buf

            a1 = a0
            a0 = s_buf
            invoke buf_cstr
            a0 := r0
            a1 = s_suf
            invoke buf_cstr
            a0 = s_buf
            a1 = mem64[s_ctx + 0]
            a2 = mem64[s_ctx + 8]
            a3 = mem64[s_ctx + 16]
            a4 = mem64[s_ctx + 24]
            a5 = mem64[s_ctx + 32]
            invoke emit_synth_str
        end
        ret
    end

s_stp:      byte "stp ", 0
s_ldp:      byte "ldp ", 0
s_str:      byte "str ", 0
s_ldr:      byte "ldr ", 0
s_cm:       byte ", ", 0
s_sp_off:   byte ", [sp, ", 0
s_sp_neg:   byte ", [sp, -", 0
s_sp_post:  byte ", [sp], ", 0
s_rb:       byte "]", 0
s_rbb:      byte "]!", 0
s_a64_sub:  byte "sub sp, sp, ", 0
s_a64_add:  byte "add sp, sp, ", 0
s_x64_sub:  byte "sub rsp, ", 0
s_x64_add:  byte "add rsp, ", 0
s_x64_push: byte "push ", 0
s_x64_pop:  byte "pop ", 0

align 4
// emit_x64_xmm(a0=is_load(0=store,1=load), a1=rnum, a2=off, a3=ctx_ptr)
emit_x64_xmm:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0
        let s_rnum @ abi.s0, s_off @ abi.s1, s_ctx @ abi.s2, s_buf @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(buf: u8[128]), align 16
            s_rnum = a1
            s_off = a2
            s_ctx = a3
            addr_stack @s_buf, frame.buf
            if a0 == 0 then
                a0 = s_buf
                addr.near @a1, s_x64_mdu_st
                invoke buf_cstr
                if s_off ~= 0 then
                    a0 := r0
                    addr.near @a1, s_plus
                    invoke buf_cstr
                    a0 := r0
                    a1 = s_off
                    invoke buf_u64
                end
                a0 := r0
                addr.near @a1, s_rbr_xmm
                invoke buf_cstr
                a0 := r0
                a1 = s_rnum
                invoke buf_u64
            else
                a0 = s_buf
                addr.near @a1, s_x64_mdu_ld
                invoke buf_cstr
                a0 := r0
                a1 = s_rnum
                invoke buf_u64
                a0 := r0
                addr.near @a1, s_cm_owrsp
                invoke buf_cstr
                if s_off ~= 0 then
                    a0 := r0
                    addr.near @a1, s_plus
                    invoke buf_cstr
                    a0 := r0
                    a1 = s_off
                    invoke buf_u64
                end
                t0 = ']'
                mem8[r0] = t0
                r0 += 1
                t0 = 0
                mem8[r0] = t0
            end
            a0 = s_buf
            a1 = mem64[s_ctx + 0]
            a2 = mem64[s_ctx + 8]
            a3 = mem64[s_ctx + 16]
            a4 = mem64[s_ctx + 24]
            a5 = mem64[s_ctx + 32]
            invoke emit_synth_str
        end
        ret
    end

s_x64_mdu_st: byte "movdqu oword [rsp", 0
s_x64_mdu_ld: byte "movdqu xmm", 0
s_cm_owrsp:   byte ", oword [rsp", 0
s_rbr_xmm:    byte "], xmm", 0
s_plus:       byte " + ", 0
align 4

// emit_prologue(a0=mod, a1=scope, a2=bits, a3=fr*, a4=file, a5=line)
emit_prologue:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_fr @ abi.s0, s_ctx @ abi.s1, s_cnt @ abi.s2, s_idx @ abi.s3, s_base @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: u64[5], epa: EmitA64PairArgs), align 16
            addr_stack @s_ctx, frame.ctx
            mem64[s_ctx + 0] = a0
            mem64[s_ctx + 8] = a1
            mem64[s_ctx + 16] = a2
            mem64[s_ctx + 24] = a4
            mem64[s_ctx + 32] = a5
            s_fr = a3
            mem64[stack + frame.epa + EPA_CTX] = s_ctx

            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                // x86-64 prologue
                s_cnt = mem64[s_fr + FR_NSAVED]
                s_idx = 0
                while s_idx <s s_cnt do
                    t0 = s_fr
                    t0 += FR_SAVED
                    a1 = mem8[t0 + s_idx]
                    a0 = 8
                    a2 = 1
                    invoke x86_dis.gp_name
                    a1 = r0
                    addr.near @a0, s_x64_push
                    a2 = s_ctx
                    invoke emit_prefix_str
                    s_idx += 1
                end
                t0 = mem64[s_fr + FR_FRAME_SZ]
                if t0 ~= 0 then
                    addr.near @a0, s_x64_sub
                    a1 = t0
                    a2 = s_ctx
                    invoke emit_prefix_u64
                    s_cnt = mem64[s_fr + FR_NSAVED_D]
                    if s_cnt ~= 0 then
                        s_base = mem64[s_fr + FR_DSAVE_BASE]
                        s_idx = 0
                        while s_idx <s s_cnt do
                            t0 = s_fr
                            t0 += FR_SAVED_D
                            a1 = mem8[t0 + s_idx]
                            a2 = s_idx
                            a2 <<= 4
                            a2 += s_base
                            a0 = 0
                            a3 = s_ctx
                            invoke emit_x64_xmm
                            s_idx += 1
                        end
                    end
                end
                goto .pr_ret
            end

            // AArch64 prologue
            t0 = mem64[s_fr + FR_FRAME_SZ]
            if t0 == 0 then
                goto .pr_ret
            end
            s_cnt = mem64[s_fr + FR_NSAVED]
            t0 = mem64[s_fr + FR_A64_PRE]
            if t0 ~= 0 then
                // Pre-index path: stp x[0], x[1], [sp, -save_area]!
                addr.near @t0, s_stp
                mem64[stack + frame.epa + EPA_OP] = t0
                t0 = 'x'
                mem64[stack + frame.epa + EPA_CH] = t0
                t1 = s_fr
                t1 += FR_SAVED
                t0 = mem8[t1 + 0]
                mem64[stack + frame.epa + EPA_R0] = t0
                t0 = mem8[t1 + 1]
                mem64[stack + frame.epa + EPA_R1] = t0
                t0 = mem64[s_fr + FR_SAVE_AREA]
                mem64[stack + frame.epa + EPA_OFF] = t0
                t0 = 1
                mem64[stack + frame.epa + EPA_MODE] = t0
                addr_stack @a0, frame.epa
                invoke emit_a64_pair
                s_idx = 2
                t0 = s_idx
                t0 += 1
                while t0 <s s_cnt do
                    addr.near @t0, s_stp
                    mem64[stack + frame.epa + EPA_OP] = t0
                    t0 = 'x'
                    mem64[stack + frame.epa + EPA_CH] = t0
                    t1 = s_fr
                    t1 += FR_SAVED
                    t0 = mem8[t1 + s_idx]
                    mem64[stack + frame.epa + EPA_R0] = t0
                    t1 += s_idx
                    t0 = mem8[t1 + 1]
                    mem64[stack + frame.epa + EPA_R1] = t0
                    t0 = s_idx
                    t0 <<= 3
                    mem64[stack + frame.epa + EPA_OFF] = t0
                    t0 = 0
                    mem64[stack + frame.epa + EPA_MODE] = t0
                    addr_stack @a0, frame.epa
                    invoke emit_a64_pair
                    s_idx += 2
                    t0 = s_idx
                    t0 += 1
                end
                t0 = s_cnt
                t0 &= 1
                if t0 ~= 0 then
                    s_idx = s_cnt
                    s_idx -= 1
                    addr.near @a0, s_str
                    a1 = 'x'
                    t1 = s_fr
                    t1 += FR_SAVED
                    a2 = mem8[t1 + s_idx]
                    a3 = s_idx
                    a3 <<= 3
                    a4 = s_ctx
                    invoke emit_a64_single
                end
            else
                addr.near @a0, s_a64_sub
                a1 = mem64[s_fr + FR_SAVE_AREA]
                a2 = s_ctx
                invoke emit_prefix_u64
                s_base = mem64[s_fr + FR_SAVE_BASE]
                s_idx = 0
                t0 = s_idx
                t0 += 1
                while t0 <s s_cnt do
                    addr.near @t0, s_stp
                    mem64[stack + frame.epa + EPA_OP] = t0
                    t0 = 'x'
                    mem64[stack + frame.epa + EPA_CH] = t0
                    t1 = s_fr
                    t1 += FR_SAVED
                    t0 = mem8[t1 + s_idx]
                    mem64[stack + frame.epa + EPA_R0] = t0
                    t1 += s_idx
                    t0 = mem8[t1 + 1]
                    mem64[stack + frame.epa + EPA_R1] = t0
                    t0 = s_idx
                    t0 <<= 3
                    t0 += s_base
                    mem64[stack + frame.epa + EPA_OFF] = t0
                    t0 = 0
                    mem64[stack + frame.epa + EPA_MODE] = t0
                    addr_stack @a0, frame.epa
                    invoke emit_a64_pair
                    s_idx += 2
                    t0 = s_idx
                    t0 += 1
                end
                t0 = s_cnt
                t0 &= 1
                if t0 ~= 0 then
                    s_idx = s_cnt
                    s_idx -= 1
                    addr.near @a0, s_str
                    a1 = 'x'
                    t1 = s_fr
                    t1 += FR_SAVED
                    a2 = mem8[t1 + s_idx]
                    a3 = s_idx
                    a3 <<= 3
                    a3 += s_base
                    a4 = s_ctx
                    invoke emit_a64_single
                end
            end

            // AArch64 d-register saves
            s_cnt = mem64[s_fr + FR_NSAVED_D]
            if s_cnt ~= 0 then
                s_base = mem64[s_fr + FR_DSAVE_BASE]
                s_idx = 0
                t0 = s_idx
                t0 += 1
                while t0 <s s_cnt do
                    addr.near @t0, s_stp
                    mem64[stack + frame.epa + EPA_OP] = t0
                    t0 = 'd'
                    mem64[stack + frame.epa + EPA_CH] = t0
                    t1 = s_fr
                    t1 += FR_SAVED_D
                    t0 = mem8[t1 + s_idx]
                    mem64[stack + frame.epa + EPA_R0] = t0
                    t1 += s_idx
                    t0 = mem8[t1 + 1]
                    mem64[stack + frame.epa + EPA_R1] = t0
                    t0 = s_idx
                    t0 <<= 3
                    t0 += s_base
                    mem64[stack + frame.epa + EPA_OFF] = t0
                    t0 = 0
                    mem64[stack + frame.epa + EPA_MODE] = t0
                    addr_stack @a0, frame.epa
                    invoke emit_a64_pair
                    s_idx += 2
                    t0 = s_idx
                    t0 += 1
                end
                t0 = s_cnt
                t0 &= 1
                if t0 ~= 0 then
                    s_idx = s_cnt
                    s_idx -= 1
                    addr.near @a0, s_str
                    a1 = 'd'
                    t1 = s_fr
                    t1 += FR_SAVED_D
                    a2 = mem8[t1 + s_idx]
                    a3 = s_idx
                    a3 <<= 3
                    a3 += s_base
                    a4 = s_ctx
                    invoke emit_a64_single
                end
            end

            // AArch64 split sub
            t0 = mem64[s_fr + FR_SPLIT_SUB]
            if t0 ~= 0 then
                addr.near @a0, s_a64_sub
                a1 = t0
                a2 = s_ctx
                invoke emit_prefix_u64
            end
        .pr_ret:
        end
        ret
    end

// emit_epilogue(a0=mod, a1=scope, a2=bits, a3=fr*, a4=file, a5=line)
emit_epilogue:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_fr @ abi.s0, s_ctx @ abi.s1, s_cnt @ abi.s2, s_idx @ abi.s3, s_base @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: u64[5], epa: EmitA64PairArgs), align 16
            addr_stack @s_ctx, frame.ctx
            mem64[s_ctx + 0] = a0
            mem64[s_ctx + 8] = a1
            mem64[s_ctx + 16] = a2
            mem64[s_ctx + 24] = a4
            mem64[s_ctx + 32] = a5
            s_fr = a3
            mem64[stack + frame.epa + EPA_CTX] = s_ctx

            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                // x86-64 epilogue
                s_cnt = mem64[s_fr + FR_NSAVED_D]
                if s_cnt ~= 0 then
                    s_base = mem64[s_fr + FR_DSAVE_BASE]
                    s_idx = s_cnt
                    s_idx -= 1
                    while s_idx >=s 0 do
                        t0 = s_fr
                        t0 += FR_SAVED_D
                        a1 = mem8[t0 + s_idx]
                        a2 = s_idx
                        a2 <<= 4
                        a2 += s_base
                        a0 = 1
                        a3 = s_ctx
                        invoke emit_x64_xmm
                        s_idx -= 1
                    end
                end
                t0 = mem64[s_fr + FR_FRAME_SZ]
                if t0 ~= 0 then
                    addr.near @a0, s_x64_add
                    a1 = t0
                    a2 = s_ctx
                    invoke emit_prefix_u64
                end
                s_cnt = mem64[s_fr + FR_NSAVED]
                s_idx = s_cnt
                s_idx -= 1
                while s_idx >=s 0 do
                    t0 = s_fr
                    t0 += FR_SAVED
                    a1 = mem8[t0 + s_idx]
                    a0 = 8
                    a2 = 1
                    invoke x86_dis.gp_name
                    a1 = r0
                    addr.near @a0, s_x64_pop
                    a2 = s_ctx
                    invoke emit_prefix_str
                    s_idx -= 1
                end
                goto .ep_ret
            end

            // AArch64 epilogue
            t0 = mem64[s_fr + FR_FRAME_SZ]
            if t0 == 0 then
                goto .ep_ret
            end
            t0 = mem64[s_fr + FR_SPLIT_SUB]
            if t0 ~= 0 then
                addr.near @a0, s_a64_add
                a1 = t0
                a2 = s_ctx
                invoke emit_prefix_u64
            end

            // Restore d-registers in reverse order
            s_cnt = mem64[s_fr + FR_NSAVED_D]
            if s_cnt ~= 0 then
                s_base = mem64[s_fr + FR_DSAVE_BASE]
                t0 = s_cnt
                t0 &= 1
                if t0 ~= 0 then
                    s_idx = s_cnt
                    s_idx -= 1
                    addr.near @a0, s_ldr
                    a1 = 'd'
                    t1 = s_fr
                    t1 += FR_SAVED_D
                    a2 = mem8[t1 + s_idx]
                    a3 = s_idx
                    a3 <<= 3
                    a3 += s_base
                    a4 = s_ctx
                    invoke emit_a64_single
                end
                s_idx = s_cnt
                s_idx &= ~1
                s_idx -= 2
                while s_idx >=s 0 do
                    addr.near @t0, s_ldp
                    mem64[stack + frame.epa + EPA_OP] = t0
                    t0 = 'd'
                    mem64[stack + frame.epa + EPA_CH] = t0
                    t1 = s_fr
                    t1 += FR_SAVED_D
                    t0 = mem8[t1 + s_idx]
                    mem64[stack + frame.epa + EPA_R0] = t0
                    t1 += s_idx
                    t0 = mem8[t1 + 1]
                    mem64[stack + frame.epa + EPA_R1] = t0
                    t0 = s_idx
                    t0 <<= 3
                    t0 += s_base
                    mem64[stack + frame.epa + EPA_OFF] = t0
                    t0 = 0
                    mem64[stack + frame.epa + EPA_MODE] = t0
                    addr_stack @a0, frame.epa
                    invoke emit_a64_pair
                    s_idx -= 2
                end
            end

            // Restore GP registers
            s_cnt = mem64[s_fr + FR_NSAVED]
            t0 = mem64[s_fr + FR_A64_PRE]
            if t0 ~= 0 then
                t0 = s_cnt
                t0 &= 1
                if t0 ~= 0 then
                    s_idx = s_cnt
                    s_idx -= 1
                    addr.near @a0, s_ldr
                    a1 = 'x'
                    t1 = s_fr
                    t1 += FR_SAVED
                    a2 = mem8[t1 + s_idx]
                    a3 = s_idx
                    a3 <<= 3
                    a4 = s_ctx
                    invoke emit_a64_single
                end
                s_idx = s_cnt
                s_idx &= ~1
                s_idx -= 2
                while s_idx >=s 2 do
                    addr.near @t0, s_ldp
                    mem64[stack + frame.epa + EPA_OP] = t0
                    t0 = 'x'
                    mem64[stack + frame.epa + EPA_CH] = t0
                    t1 = s_fr
                    t1 += FR_SAVED
                    t0 = mem8[t1 + s_idx]
                    mem64[stack + frame.epa + EPA_R0] = t0
                    t1 += s_idx
                    t0 = mem8[t1 + 1]
                    mem64[stack + frame.epa + EPA_R1] = t0
                    t0 = s_idx
                    t0 <<= 3
                    mem64[stack + frame.epa + EPA_OFF] = t0
                    t0 = 0
                    mem64[stack + frame.epa + EPA_MODE] = t0
                    addr_stack @a0, frame.epa
                    invoke emit_a64_pair
                    s_idx -= 2
                end
                addr.near @t0, s_ldp
                mem64[stack + frame.epa + EPA_OP] = t0
                t0 = 'x'
                mem64[stack + frame.epa + EPA_CH] = t0
                t1 = s_fr
                t1 += FR_SAVED
                t0 = mem8[t1 + 0]
                mem64[stack + frame.epa + EPA_R0] = t0
                t0 = mem8[t1 + 1]
                mem64[stack + frame.epa + EPA_R1] = t0
                t0 = mem64[s_fr + FR_SAVE_AREA]
                mem64[stack + frame.epa + EPA_OFF] = t0
                t0 = 2
                mem64[stack + frame.epa + EPA_MODE] = t0
                addr_stack @a0, frame.epa
                invoke emit_a64_pair
            else
                s_base = mem64[s_fr + FR_SAVE_BASE]
                t0 = s_cnt
                t0 &= 1
                if t0 ~= 0 then
                    s_idx = s_cnt
                    s_idx -= 1
                    addr.near @a0, s_ldr
                    a1 = 'x'
                    t1 = s_fr
                    t1 += FR_SAVED
                    a2 = mem8[t1 + s_idx]
                    a3 = s_idx
                    a3 <<= 3
                    a3 += s_base
                    a4 = s_ctx
                    invoke emit_a64_single
                end
                s_idx = s_cnt
                s_idx &= ~1
                s_idx -= 2
                while s_idx >=s 0 do
                    addr.near @t0, s_ldp
                    mem64[stack + frame.epa + EPA_OP] = t0
                    t0 = 'x'
                    mem64[stack + frame.epa + EPA_CH] = t0
                    t1 = s_fr
                    t1 += FR_SAVED
                    t0 = mem8[t1 + s_idx]
                    mem64[stack + frame.epa + EPA_R0] = t0
                    t1 += s_idx
                    t0 = mem8[t1 + 1]
                    mem64[stack + frame.epa + EPA_R1] = t0
                    t0 = s_idx
                    t0 <<= 3
                    t0 += s_base
                    mem64[stack + frame.epa + EPA_OFF] = t0
                    t0 = 0
                    mem64[stack + frame.epa + EPA_MODE] = t0
                    addr_stack @a0, frame.epa
                    invoke emit_a64_pair
                    s_idx -= 2
                end
                addr.near @a0, s_a64_add
                a1 = mem64[s_fr + FR_SAVE_AREA]
                a2 = s_ctx
                invoke emit_prefix_u64
            end
        .ep_ret:
        end
        ret
    end

// is_portable_save_role(a0=role) -> r0=1 if lr, s0..s5, arg0..arg5, ret0..ret1, t0..t1 else 0
is_portable_save_role:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        assert_distinct r0, a1, t0, t1
        a1 = a0
        t0 = mem8[a1]
        if t0 == 'l' then
            t1 = mem8[a1 + 1]
            if t1 == 'r' then
                t1 = mem8[a1 + 2]
                if t1 == 0 then
                    r0 = 1
                    ret
                end
            end
            r0 = 0
            ret
        end
        if t0 == 's' then
            t1 = mem8[a1 + 1]
            t1 -= '0'
            if t1 <=u 5 then
                t1 = mem8[a1 + 2]
                if t1 == 0 then
                    r0 = 1
                    ret
                end
            end
            r0 = 0
            ret
        end
        if t0 == 't' then
            t1 = mem8[a1 + 1]
            t1 -= '0'
            if t1 <=u 1 then
                t1 = mem8[a1 + 2]
                if t1 == 0 then
                    r0 = 1
                    ret
                end
            end
            r0 = 0
            ret
        end
        if t0 == 'a' then
            t1 = mem8[a1 + 1]
            if t1 == 'r' then
                t1 = mem8[a1 + 2]
                if t1 == 'g' then
                    t1 = mem8[a1 + 3]
                    t1 -= '0'
                    if t1 <=u 5 then
                        t1 = mem8[a1 + 4]
                        if t1 == 0 then
                            r0 = 1
                            ret
                        end
                    end
                end
            end
            r0 = 0
            ret
        end
        if t0 == 'r' then
            t1 = mem8[a1 + 1]
            if t1 == 'e' then
                t1 = mem8[a1 + 2]
                if t1 == 't' then
                    t1 = mem8[a1 + 3]
                    t1 -= '0'
                    if t1 <=u 1 then
                        t1 = mem8[a1 + 4]
                        if t1 == 0 then
                            r0 = 1
                            ret
                        end
                    end
                end
            end
        end
        r0 = 0
        ret
    end

// ---- Parse `frame [save ...] [locals(...)] [outargs ...] [align 16]` ----
// parse_open(a0=ParseOpenArgs*) -> r0=ok(1/0)
parse_open:
    do portable
        let a0 @ abi.arg0, t0 @ abi.t0
        t0 = 0
        mem64[a0 + POA_PORTABLE] = t0
        tail_invoke parse_open_impl
    end

// parse_open_portable(a0=ParseOpenArgs*) -> r0=ok(1/0)
parse_open_portable:
    do portable
        let a0 @ abi.arg0, t0 @ abi.t0
        t0 = 1
        mem64[a0 + POA_PORTABLE] = t0
        tail_invoke parse_open_impl
    end

// parse_open_save(a0=ParseOpenCtx*) -> r0: 0=ok, 1=already-reported error, else err_msg cstr
parse_open_save:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_args @ abi.s1, s_txt @ abi.s2, s_rs @ abi.s3, s_re @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_dreg: u64, role_nm: u64), align 16
            s_ctx = a0
            s_args = mem64[s_ctx + POC_ARGS]

        .sv_lp:
            t0 = mem64[s_args + POA_POS_PTR]
            a1 = mem64[t0]
            t1 = mem64[s_args + POA_NTOKS]
            if a1 >=s t1 then
                addr.near @r0, _po_m_save_reg
                goto .sv_ret
            end
            a0 = mem64[s_args + POA_TOKS]
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                addr.near @r0, _po_m_save_reg
                goto .sv_ret
            end
            s_txt = mem64[r0 + kyogre.TK_TEXT]

            // Stop if next clause keyword ('locals', 'outargs', or 'align')
            a0 = s_txt
            addr.near @a1, _po_kw_locals
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = 0
                goto .sv_ret
            end
            a0 = s_txt
            addr.near @a1, _po_kw_outargs
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = 0
                goto .sv_ret
            end
            a0 = s_txt
            addr.near @a1, _po_kw_align
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = 0
                goto .sv_ret
            end

            // Check abi.<role>
            a0 = s_txt
            addr.near @a1, _po_kw_abi
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[s_args + POA_POS_PTR]
                s_rs = mem64[t0]
                t1 = s_rs
                t1 += 2
                a1 = mem64[s_args + POA_NTOKS]
                if t1 <s a1 then
                    a0 = mem64[s_args + POA_TOKS]
                    a1 = s_rs
                    a1 += 1
                    invoke lexer.tok_ptr
                    t0 = mem64[r0 + kyogre.TK_KIND]
                    if t0 == kyogre.TOK_DOT then
                        a0 = mem64[s_args + POA_TOKS]
                        a1 = s_rs
                        a1 += 2
                        invoke lexer.tok_ptr
                        t0 = mem64[r0 + kyogre.TK_KIND]
                        if t0 ~= kyogre.TOK_IDENT then
                            addr.near @r0, _po_m_save_reg
                            goto .sv_ret
                        end
                        s_txt = mem64[r0 + kyogre.TK_TEXT]
                        mem64[stack + frame.role_nm] = s_txt
                        t0 = mem64[s_args + POA_POS_PTR]
                        s_rs += 3
                        mem64[t0] = s_rs
                        t0 = mem64[s_args + POA_PORTABLE]
                        if t0 ~= 0 then
                            a0 = s_txt
                            invoke is_portable_save_role
                            if r0 == 0 then
                                addr.near @r0, _po_m_port_role
                                goto .sv_ret
                            end
                        end
                        a0 = s_txt
                        invoke core_abi.abi_resolve_role
                        if r0 == 0 then
                            addr.near @r0, _po_m_save_reg
                            goto .sv_ret
                        end
                        if r0 == 4 then
                            t0 = 1
                            mem64[s_ctx + POC_SAW_LR] = t0
                            goto .sv_after_reg
                        end
                        if r0 == 1 then
                            s_rs = a1
                            t0 = mem64[s_args + POA_PORTABLE]
                            if t0 ~= 0 then
                                a0 = mem64[state + kyogre.ST_ABI]
                                a1 = s_rs
                                invoke core_abi.pin_find_by_reg
                                if r0 ~= 0 then
                                    a4 = mem64[r0 + core_abi.PIN_NAME]
                                    a0 = mem64[s_args + POA_FILE]
                                    a1 = mem64[s_args + POA_KW_LINE]
                                    a2 = s_rs
                                    a3 = mem64[stack + frame.role_nm]
                                    invoke core_abi.err_pin_reserved
                                    r0 = 1
                                    goto .sv_ret
                                end
                                // Cross-arch invariant: check counterpart portable profile for pin collision
                                t0 = mem64[state + kyogre.ST_ABI]
                                if t0 == kyogre.ABI_AAPCS64 then
                                    a0 = kyogre.ABI_SYSV_X64
                                else
                                    a0 = kyogre.ABI_AAPCS64
                                end
                                a1 = mem64[stack + frame.role_nm]
                                invoke core_abi.abi_resolve_role_for
                                if r0 == 1 then
                                    a2 = a1
                                    t0 = mem64[state + kyogre.ST_ABI]
                                    if t0 == kyogre.ABI_AAPCS64 then
                                        a0 = kyogre.ABI_SYSV_X64
                                    else
                                        a0 = kyogre.ABI_AAPCS64
                                    end
                                    a1 = a2
                                    mem64[stack + frame.is_dreg] = a2
                                    invoke core_abi.pin_find_by_reg
                                    if r0 ~= 0 then
                                        a4 = mem64[r0 + core_abi.PIN_NAME]
                                        t0 = mem64[state + kyogre.ST_ABI]
                                        if t0 == kyogre.ABI_AAPCS64 then
                                            a5 = kyogre.ABI_SYSV_X64
                                        else
                                            a5 = kyogre.ABI_AAPCS64
                                        end
                                        a0 = mem64[s_args + POA_FILE]
                                        a1 = mem64[s_args + POA_KW_LINE]
                                        a2 = mem64[stack + frame.is_dreg]
                                        a3 = mem64[stack + frame.role_nm]
                                        invoke core_abi.err_pin_reserved_for
                                        r0 = 1
                                        goto .sv_ret
                                    end
                                end
                            end
                            t0 = 0
                            mem64[stack + frame.is_dreg] = t0
                            s_re = s_rs
                            goto .sv_add_range
                        end
                        if r0 == 2 then
                            t0 = mem64[s_args + POA_PORTABLE]
                            if t0 ~= 0 then
                                addr.near @r0, _po_m_port_role
                                goto .sv_ret
                            end
                            s_rs = a1
                            t0 = 1
                            mem64[stack + frame.is_dreg] = t0
                            s_re = s_rs
                            goto .sv_add_range
                        end
                        addr.near @r0, _po_m_save_reg
                        goto .sv_ret
                    end
                end
            end

            // Physical register (or pin rejection in portable mode)
            t0 = mem64[s_args + POA_PORTABLE]
            if t0 ~= 0 then
                a0 = s_txt
                invoke core_abi.pin_find
                if r0 == 0 then
                    addr.near @r0, _po_m_port_phys
                    goto .sv_ret
                end
                a0 := r0
                invoke core_abi.pin_active_reg
                if r0 <s 0 then
                    a0 = mem64[s_args + POA_FILE]
                    a1 = mem64[s_args + POA_KW_LINE]
                    a2 = s_txt
                    invoke core_abi.err_pin_unmapped
                    r0 = 1
                    goto .sv_ret
                end
                a2 = r0
                a0 = mem64[s_args + POA_FILE]
                a1 = mem64[s_args + POA_KW_LINE]
                a3 = 0
                a4 = s_txt
                invoke core_abi.err_pin_reserved
                r0 = 1
                goto .sv_ret
            end

            a0 = s_txt
            invoke parse_save_reg
            if r0 <s 0 then
                addr.near @r0, _po_m_save_reg
                goto .sv_ret
            end
            s_rs = r0
            mem64[stack + frame.is_dreg] = r1
            t0 = mem64[s_args + POA_POS_PTR]
            t1 = mem64[t0]
            t1 += 1
            mem64[t0] = t1

            // Check optional `..reg2` (tokenized as TOK_DOT + TOK_DOT_IDENT)
            s_re = s_rs
            t0 = t1
            t0 += 1
            a1 = mem64[s_args + POA_NTOKS]
            if t0 <s a1 then
                a0 = mem64[s_args + POA_TOKS]
                a1 = t1
                invoke lexer.tok_ptr
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_DOT then
                    t0 = mem64[s_args + POA_POS_PTR]
                    a1 = mem64[t0]
                    a1 += 1
                    a0 = mem64[s_args + POA_TOKS]
                    invoke lexer.tok_ptr
                    t0 = mem64[r0 + kyogre.TK_KIND]
                    if t0 == kyogre.TOK_DOT_IDENT then
                        a0 = mem64[r0 + kyogre.TK_TEXT]
                        a0 += 1
                        invoke parse_save_reg
                        if r0 <s 0 then
                            addr.near @r0, _po_m_save_rng
                            goto .sv_ret
                        end
                        t0 = mem64[stack + frame.is_dreg]
                        if r1 ~= t0 then
                            addr.near @r0, _po_m_save_rng
                            goto .sv_ret
                        end
                        if r0 <s s_rs then
                            addr.near @r0, _po_m_save_rng
                            goto .sv_ret
                        end
                        s_re = r0
                        t0 = mem64[s_args + POA_POS_PTR]
                        t1 = mem64[t0]
                        t1 += 2
                        mem64[t0] = t1
                    end
                end
            end

        .sv_add_range:
            while s_rs <=s s_re do
                t0 = 1
                a3 = s_rs
                if_arch aarch64
                    lsl @t0, @t0, @a3
                elseif_arch x86
                    shl @t0, cl
                end
                t1 = mem64[stack + frame.is_dreg]
                a0 = mem64[s_args + POA_OUT_FR]
                if t1 == 0 then
                    a1 = mem64[s_ctx + POC_SEEN_SAVE]
                    a2 = a1
                    a2 &= t0
                    if a2 ~= 0 then
                        addr.near @r0, _po_m_save_dup
                        goto .sv_ret
                    end
                    a1 |= t0
                    mem64[s_ctx + POC_SEEN_SAVE] = a1
                    a1 = mem64[a0 + FR_NSAVED]
                    if a1 >=s 32 then
                        addr.near @r0, _po_m_save_reg
                        goto .sv_ret
                    end
                    a2 = a0
                    a2 += FR_SAVED
                    mem8[a2 + a1] = s_rs
                    a1 += 1
                    mem64[a0 + FR_NSAVED] = a1
                else
                    a1 = mem64[s_ctx + POC_SEEN_SAVED]
                    a2 = a1
                    a2 &= t0
                    if a2 ~= 0 then
                        addr.near @r0, _po_m_save_dup
                        goto .sv_ret
                    end
                    a1 |= t0
                    mem64[s_ctx + POC_SEEN_SAVED] = a1
                    a1 = mem64[a0 + FR_NSAVED_D]
                    if a1 >=s 32 then
                        addr.near @r0, _po_m_save_reg
                        goto .sv_ret
                    end
                    a2 = a0
                    a2 += FR_SAVED_D
                    mem8[a2 + a1] = s_rs
                    a1 += 1
                    mem64[a0 + FR_NSAVED_D] = a1
                end
                s_rs += 1
            end

        .sv_after_reg:
            t0 = mem64[s_args + POA_POS_PTR]
            a1 = mem64[t0]
            t1 = mem64[s_args + POA_NTOKS]
            if a1 >=s t1 then
                r0 = 0
                goto .sv_ret
            end
            a0 = mem64[s_args + POA_TOKS]
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_COMMA then
                r0 = 0
                goto .sv_ret
            end
            t0 = mem64[s_args + POA_POS_PTR]
            a1 = mem64[t0]
            a1 += 1
            mem64[t0] = a1
            t1 = mem64[s_args + POA_NTOKS]
            if a1 >=s t1 then
                r0 = 0
                goto .sv_ret
            end
            a0 = mem64[s_args + POA_TOKS]
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .sv_lp
            end
            s_txt = mem64[r0 + kyogre.TK_TEXT]
            a0 = s_txt
            addr.near @a1, _po_kw_locals
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = 0
                goto .sv_ret
            end
            a0 = s_txt
            addr.near @a1, _po_kw_outargs
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = 0
                goto .sv_ret
            end
            a0 = s_txt
            addr.near @a1, _po_kw_align
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = 0
                goto .sv_ret
            end
            goto .sv_lp
        .sv_ret:
        end
        ret
    end

// parse_open_locals(a0=ParseOpenCtx*) -> r0: 0=ok, 1=already-reported error, else err_msg cstr
parse_open_locals:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_args @ abi.s1, s_txt @ abi.s2, s_esz @ abi.s3, s_cnt @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmod: u64, ntype: u64), align 16
            s_ctx = a0
            s_args = mem64[s_ctx + POC_ARGS]

            t0 = mem64[s_args + POA_POS_PTR]
            a1 = mem64[t0]
            t1 = mem64[s_args + POA_NTOKS]
            if a1 >=s t1 then
                addr.near @r0, _po_m_loc_lp
                goto .loc_ret
            end
            a0 = mem64[s_args + POA_TOKS]
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_LPAREN then
                addr.near @r0, _po_m_loc_lp
                goto .loc_ret
            end
            t0 = mem64[s_args + POA_POS_PTR]
            t1 = mem64[t0]
            t1 += 1
            mem64[t0] = t1

        .loc_lp:
            t0 = mem64[s_args + POA_POS_PTR]
            a1 = mem64[t0]
            t1 = mem64[s_args + POA_NTOKS]
            if a1 >=s t1 then
                addr.near @r0, _po_m_loc_rp
                goto .loc_ret
            end
            a0 = mem64[s_args + POA_TOKS]
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_RPAREN then
                t0 = mem64[s_args + POA_POS_PTR]
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
                r0 = 0
                goto .loc_ret
            end
            if t0 == kyogre.TOK_NEWLINE then
                addr.near @r0, _po_m_loc_rp
                goto .loc_ret
            end
            if t0 == 0 then
                addr.near @r0, _po_m_loc_rp
                goto .loc_ret
            end
            if t0 ~= kyogre.TOK_IDENT then
                addr.near @r0, _po_m_loc_syn
                goto .loc_ret
            end
            t0 = mem64[r0 + kyogre.TK_TEXT]
            mem64[s_ctx + POC_TMP_LNAME] = t0

            // Expect ':'
            t0 = mem64[s_args + POA_POS_PTR]
            a1 = mem64[t0]
            a1 += 1
            mem64[t0] = a1
            t1 = mem64[s_args + POA_NTOKS]
            if a1 >=s t1 then
                addr.near @r0, _po_m_loc_syn
                goto .loc_ret
            end
            a0 = mem64[s_args + POA_TOKS]
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_COLON then
                addr.near @r0, _po_m_loc_syn
                goto .loc_ret
            end

            // Expect type ident
            t0 = mem64[s_args + POA_POS_PTR]
            a1 = mem64[t0]
            a1 += 1
            mem64[t0] = a1
            t1 = mem64[s_args + POA_NTOKS]
            if a1 >=s t1 then
                addr.near @r0, _po_m_loc_syn
                goto .loc_ret
            end
            a0 = mem64[s_args + POA_TOKS]
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                addr.near @r0, _po_m_loc_syn
                goto .loc_ret
            end
            s_txt = mem64[r0 + kyogre.TK_TEXT]
            t0 = mem64[s_args + POA_POS_PTR]
            t1 = mem64[t0]
            t1 += 1
            mem64[t0] = t1

            // Primitive type lookup
            a0 = s_txt
            a1 = mem64[s_args + POA_BITS]
            invoke core_decl.lookup_prim_type
            if r0 ~= 0 then
                s_esz = r0
            else
                // Struct type: TypeName or mod.TypeName -> lookup <TypeName>.SIZE
                t0 = mem64[s_args + POA_MOD]
                mem64[stack + frame.tmod] = t0
                t0 = mem64[s_args + POA_POS_PTR]
                a1 = mem64[t0]
                t1 = a1
                t1 += 1
                t0 = mem64[s_args + POA_NTOKS]
                if t1 <s t0 then
                    a0 = mem64[s_args + POA_TOKS]
                    invoke lexer.tok_ptr
                    t0 = mem64[r0 + kyogre.TK_KIND]
                    if t0 == kyogre.TOK_DOT then
                        t0 = mem64[s_args + POA_POS_PTR]
                        a1 = mem64[t0]
                        a1 += 1
                        a0 = mem64[s_args + POA_TOKS]
                        invoke lexer.tok_ptr
                        t0 = mem64[r0 + kyogre.TK_KIND]
                        if t0 == kyogre.TOK_IDENT then
                            t0 = mem64[r0 + kyogre.TK_TEXT]
                            mem64[stack + frame.ntype] = t0
                            t0 = mem64[s_args + POA_POS_PTR]
                            t1 = mem64[t0]
                            t1 += 2
                            mem64[t0] = t1
                            a0 = mem64[stack + frame.tmod]
                            a1 = s_txt
                            invoke core.find_mod_in_scope
                            if r0 <s 0 then
                                addr.near @r0, _po_m_loc_type
                                goto .loc_ret
                            end
                            mem64[stack + frame.tmod] = r0
                            s_txt = mem64[stack + frame.ntype]
                        end
                    end
                end
                a0 = s_txt
                addr.near @a1, _po_s_SIZE
                invoke sys.str_join_dot
                a1 = r0
                a0 = mem64[stack + frame.tmod]
                invoke core.find_ordinary_sym
                if r0 <s 0 then
                    addr.near @r0, _po_m_loc_type
                    goto .loc_ret
                end
                a0 := r0
                invoke core.sym_ptr
                t0 = mem64[r0 + kyogre.SM_KIND]
                if t0 ~= kyogre.SYM_CONST then
                    addr.near @r0, _po_m_loc_type
                    goto .loc_ret
                end
                a0 = mem64[r0 + kyogre.SM_ADDR]
                a1 = mem64[stack + frame.tmod]
                a2 = -1
                invoke core.eval_layout_int
                if a2 == 0 then
                    r0 = 1
                    goto .loc_ret
                end
                if a1 ~= 0 then
                    addr.near @r0, _po_m_loc_type
                    goto .loc_ret
                end
                s_esz = r0
            end

            // Optional array count `[expr]`
            s_cnt = 1
            t0 = mem64[s_args + POA_POS_PTR]
            a1 = mem64[t0]
            t1 = mem64[s_args + POA_NTOKS]
            if a1 <s t1 then
                a0 = mem64[s_args + POA_TOKS]
                invoke lexer.tok_ptr
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_LBRACKET then
                    t0 = mem64[s_args + POA_POS_PTR]
                    t1 = mem64[t0]
                    t1 += 1
                    mem64[t0] = t1
                    a0 = mem64[s_args + POA_TOKS]
                    a1 = mem64[s_args + POA_NTOKS]
                    a2 = mem64[s_args + POA_POS_PTR]
                    a3 = mem64[s_args + POA_FILE]
                    invoke expr.parse
                    if r0 == 0 then
                        r0 = 1
                        goto .loc_ret
                    end
                    a0 := r0
                    a1 = mem64[s_args + POA_MOD]
                    a2 = mem64[s_args + POA_SCOPE]
                    invoke core.eval_layout_int
                    if a2 == 0 then
                        r0 = 1
                        goto .loc_ret
                    end
                    if a1 ~= 0 then
                        addr.near @r0, _po_m_loc_syn
                        goto .loc_ret
                    end
                    s_cnt = r0
                    t0 = mem64[s_args + POA_POS_PTR]
                    a1 = mem64[t0]
                    t1 = mem64[s_args + POA_NTOKS]
                    if a1 >=s t1 then
                        addr.near @r0, _po_m_loc_syn
                        goto .loc_ret
                    end
                    a0 = mem64[s_args + POA_TOKS]
                    invoke lexer.tok_ptr
                    t0 = mem64[r0 + kyogre.TK_KIND]
                    if t0 ~= kyogre.TOK_RBRACKET then
                        addr.near @r0, _po_m_loc_syn
                        goto .loc_ret
                    end
                    t0 = mem64[s_args + POA_POS_PTR]
                    t1 = mem64[t0]
                    t1 += 1
                    mem64[t0] = t1
                end
            end

            // Register frame.<lname> constant and advance locals_size
            t0 = mem64[s_args + POA_OUT_FR]
            a0 = mem64[t0 + FR_ID]
            a1 = mem64[s_ctx + POC_TMP_LNAME]
            a2 = mem64[t0 + FR_LOCALS_SZ]
            invoke add_const
            s_esz *= s_cnt
            t0 = mem64[s_args + POA_OUT_FR]
            t1 = mem64[t0 + FR_LOCALS_SZ]
            t1 += s_esz
            mem64[t0 + FR_LOCALS_SZ] = t1

            // Optional trailing comma
            t0 = mem64[s_args + POA_POS_PTR]
            a1 = mem64[t0]
            t1 = mem64[s_args + POA_NTOKS]
            if a1 <s t1 then
                a0 = mem64[s_args + POA_TOKS]
                invoke lexer.tok_ptr
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_COMMA then
                    t0 = mem64[s_args + POA_POS_PTR]
                    t1 = mem64[t0]
                    t1 += 1
                    mem64[t0] = t1
                end
            end
            goto .loc_lp
        .loc_ret:
        end
        ret
    end

// parse_open_impl(a0=ParseOpenArgs*) -> r0=ok(1/0)
parse_open_impl:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_args @ abi.s0, s_fr @ abi.s1, s_ctx @ abi.s2, s_txt @ abi.s3, s_tmp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(poc: ParseOpenCtx), align 16
            s_args = a0
            s_fr = mem64[s_args + POA_OUT_FR]
            addr_stack @s_ctx, frame.poc
            mem64[s_ctx + POC_ARGS] = s_args
            t0 = 0
            mem64[s_ctx + POC_SEEN_SAVE] = t0
            mem64[s_ctx + POC_SEEN_SAVED] = t0
            mem64[s_ctx + POC_WANT_ALIGN] = t0
            mem64[s_ctx + POC_TMP_LNAME] = t0
            mem64[s_ctx + POC_SAW_LR] = t0

            // Check 64-bit mode on x86 (ARCH_X86 == 0)
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == 0 then
                t1 = mem64[s_args + POA_BITS]
                if t1 ~= 64 then
                    addr.near @a2, _po_m_bits64
                    goto .err_emit
                end
            end

            // Zero ActiveFrame struct (184 bytes)
            t0 = 0
            t1 = 0
            while t0 <u FR_SIZE do
                mem64[s_fr + t0] = t1
                t0 += 8
            end

            t0 = mem64[state + kyogre.ST_NEXT_FRAME]
            t0 += 1
            mem64[state + kyogre.ST_NEXT_FRAME] = t0
            mem64[s_fr + FR_ID] = t0
            t0 = mem64[s_args + POA_COND_DEPTH]
            mem64[s_fr + FR_CDEPTH] = t0
            t0 = mem64[s_args + POA_KW_LINE]
            mem64[s_fr + FR_LINE] = t0

        .po_clause_lp:
            t0 = mem64[s_args + POA_POS_PTR]
            a1 = mem64[t0]
            t1 = mem64[s_args + POA_NTOKS]
            if a1 >=s t1 then
                goto .po_hdr_done
            end
            a0 = mem64[s_args + POA_TOKS]
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_NEWLINE then
                goto .po_hdr_done
            end
            if t0 == 0 then
                goto .po_hdr_done
            end
            if t0 == kyogre.TOK_COMMA then
                t0 = mem64[s_args + POA_POS_PTR]
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
                goto .po_clause_lp
            end
            if t0 ~= kyogre.TOK_IDENT then
                addr.near @a2, _po_m_hdr
                goto .err_emit
            end
            s_txt = mem64[r0 + kyogre.TK_TEXT]
            t0 = mem64[s_args + POA_POS_PTR]
            t1 = mem64[t0]
            t1 += 1
            mem64[t0] = t1

            a0 = s_txt
            addr.near @a1, _po_kw_save
            invoke sys.strcaseeq
            if r0 ~= 0 then
                a0 = s_ctx
                invoke parse_open_save
                if r0 == 0 then
                    goto .po_clause_lp
                end
                if r0 == 1 then
                    goto .fail_skip
                end
                a2 = r0
                goto .err_emit
            end

            a0 = s_txt
            addr.near @a1, _po_kw_locals
            invoke sys.strcaseeq
            if r0 ~= 0 then
                a0 = s_ctx
                invoke parse_open_locals
                if r0 == 0 then
                    goto .po_clause_lp
                end
                if r0 == 1 then
                    goto .fail_skip
                end
                a2 = r0
                goto .err_emit
            end

            a0 = s_txt
            addr.near @a1, _po_kw_outargs
            invoke sys.strcaseeq
            if r0 ~= 0 then
                a0 = mem64[s_args + POA_TOKS]
                a1 = mem64[s_args + POA_NTOKS]
                a2 = mem64[s_args + POA_POS_PTR]
                a3 = mem64[s_args + POA_FILE]
                invoke expr.parse
                if r0 == 0 then
                    goto .fail_skip
                end
                a0 := r0
                a1 = mem64[s_args + POA_MOD]
                a2 = mem64[s_args + POA_SCOPE]
                invoke core.eval_layout_int
                if a2 == 0 then
                    goto .fail_skip
                end
                if a1 ~= 0 then
                    addr.near @a2, _po_m_outargs
                    goto .err_emit
                end
                r0 += 7
                r0 &= ~7
                mem64[s_fr + FR_OUTARGS_SZ] = r0
                goto .po_clause_lp
            end

            a0 = s_txt
            addr.near @a1, _po_kw_align
            invoke sys.strcaseeq
            if r0 ~= 0 then
                a0 = mem64[s_args + POA_TOKS]
                a1 = mem64[s_args + POA_NTOKS]
                a2 = mem64[s_args + POA_POS_PTR]
                a3 = mem64[s_args + POA_FILE]
                invoke expr.parse
                if r0 == 0 then
                    goto .fail_skip
                end
                a0 := r0
                a1 = mem64[s_args + POA_MOD]
                a2 = mem64[s_args + POA_SCOPE]
                invoke core.eval_layout_int
                if a2 == 0 then
                    goto .fail_skip
                end
                if a1 ~= 0 then
                    addr.near @a2, _po_m_align
                    goto .err_emit
                end
                if r0 ~= 16 then
                    addr.near @a2, _po_m_align
                    goto .err_emit
                end
                t0 = 1
                mem64[s_ctx + POC_WANT_ALIGN] = t0
                mem64[s_fr + FR_CALL_ALIGN] = t0
                goto .po_clause_lp
            end

            addr.near @a2, _po_m_clause
            goto .err_emit

        // ---- Compute Layout & Emit Prologue ----
        .po_hdr_done:
            a0 = mem64[s_args + POA_TOKS]
            a1 = mem64[s_args + POA_NTOKS]
            a2 = mem64[s_args + POA_POS_PTR]
            a3 = mem64[s_args + POA_FILE]
            invoke core.expect_eol

            // Shift local constants by outargs_size (clause-order independent)
            a0 = mem64[s_fr + FR_OUTARGS_SZ]
            if a0 ~= 0 then
                a1 = mem64[state + kyogre.ST_FRAME_CONSTS]
                if a1 ~= 0 then
                    a3 = mem64[s_fr + FR_ID]
                    a4 = a3
                    a4 &= FC_BUCKET_MASK
                    a4 <<= 3
                    a4 += a1
                    a4 = mem64[a4]
                    a2 = FC_ENTRIES_OFF
                    a2 += a1
                    while a4 ~= 0 do
                        t0 = a4
                        t0 -= 1
                        t0 <<= 5
                        t0 += a2
                        t1 = mem64[t0 + FC_FID]
                        if t1 == a3 then
                            t1 = mem64[t0 + FC_VAL]
                            t1 += a0
                            mem64[t0 + FC_VAL] = t1
                        end
                        a4 = mem64[t0 + FC_NEXT]
                    end
                end
            end

            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_AARCH64 then
                // AArch64 layout: body_size = outargs_size + locals_size
                a0 = mem64[s_fr + FR_OUTARGS_SZ]
                t0 = mem64[s_fr + FR_LOCALS_SZ]
                a0 += t0                // body_size
                a1 = a0
                a1 += 7
                a1 &= ~7                // save_base
                mem64[s_fr + FR_SAVE_BASE] = a1
                a2 = mem64[s_fr + FR_NSAVED]
                t0 = a2
                t0 <<= 3
                a3 = a1
                a3 += t0                // dsave_base
                mem64[s_fr + FR_DSAVE_BASE] = a3
                a4 = mem64[s_fr + FR_NSAVED_D]
                t0 = a4
                t0 <<= 3
                a5 = a3
                a5 += t0                // raw_sz
                s_tmp = a2
                s_tmp += a4             // total saved regs

                if s_tmp ~= 0 then
                    if a5 >u 504 then
                        // Automatic >504B split frame
                        t0 = 0
                        mem64[s_fr + FR_SAVE_BASE] = t0
                        t0 = a2
                        t0 <<= 3
                        mem64[s_fr + FR_DSAVE_BASE] = t0
                        a3 = s_tmp
                        a3 <<= 3
                        a3 += 15
                        a3 &= ~15       // save_area
                        a4 = a0
                        a4 += 15
                        a4 &= ~15       // split_sub
                        a5 = a3
                        a5 += a4        // frame_size
                        mem64[s_fr + FR_SAVE_AREA] = a3
                        mem64[s_fr + FR_SPLIT_SUB] = a4
                        mem64[s_fr + FR_FRAME_SZ] = a5
                        // Validate split_sub as AArch64 add/sub imm
                        if a4 >u 4095 then
                            t0 = a4
                            t0 &= 0xFFF
                            if t0 ~= 0 then
                                goto .err_a64_sz
                            end
                            t0 = a4
                            t0 >>= 12
                            if t0 >u 4095 then
                                goto .err_a64_sz
                            end
                        end
                        t0 = 0
                        if a2 >=s 2 then
                            if a3 <=u 504 then
                                t0 = 1
                            end
                        end
                        mem64[s_fr + FR_A64_PRE] = t0
                        goto .lay_consts
                    end
                end

                // Single AArch64 frame
                a3 = a5
                a3 += 15
                a3 &= ~15               // frame_size
                mem64[s_fr + FR_FRAME_SZ] = a3
                mem64[s_fr + FR_SAVE_AREA] = a3
                t0 = 0
                mem64[s_fr + FR_SPLIT_SUB] = t0
                if a3 >u 4095 then
                    t0 = a3
                    t0 &= 0xFFF
                    if t0 ~= 0 then
                        goto .err_a64_sz
                    end
                    t0 = a3
                    t0 >>= 12
                    if t0 >u 4095 then
                        goto .err_a64_sz
                    end
                end
                t0 = 0
                if a0 == 0 then
                    if a2 >=s 2 then
                        if a3 <=u 504 then
                            t0 = 1
                        end
                    end
                end
                mem64[s_fr + FR_A64_PRE] = t0
            else
                // x86-64 layout
                a0 = mem64[s_fr + FR_OUTARGS_SZ]
                t0 = mem64[s_fr + FR_LOCALS_SZ]
                a0 += t0                // body_size
                a1 = mem64[s_fr + FR_NSAVED_D]
                if a1 ~= 0 then
                    a2 = a0
                    a2 += 15
                    a2 &= ~15           // dsave_base
                    mem64[s_fr + FR_DSAVE_BASE] = a2
                    t0 = a1
                    t0 <<= 4
                    a0 = a2
                    a0 += t0
                end
                a1 = 0                  // sub_b
                if a0 ~= 0 then
                    a1 = a0
                    a1 += 15
                    a1 &= ~15
                end
                t0 = mem64[s_ctx + POC_WANT_ALIGN]
                if t0 ~= 0 then
                    t1 = mem64[s_fr + FR_NSAVED]
                    t1 <<= 3
                    t1 += a1
                    t1 &= 15
                    if t1 ~= 8 then
                        a1 += 8
                    end
                end
                mem64[s_fr + FR_FRAME_SZ] = a1
                // Cross-arch invariant: validate AArch64 frame size in portable mode
                t0 = mem64[s_args + POA_PORTABLE]
                if t0 ~= 0 then
                    a0 = mem64[s_fr + FR_OUTARGS_SZ]
                    t0 = mem64[s_fr + FR_LOCALS_SZ]
                    a0 += t0                // body_size
                    a2 = mem64[s_fr + FR_NSAVED]
                    t0 = mem64[s_ctx + POC_SAW_LR]
                    a2 += t0                // a64_n_saved
                    a1 = a0
                    a1 += 7
                    a1 &= ~7                // a64_save_base
                    t0 = a2
                    t0 <<= 3
                    a5 = a1
                    a5 += t0                // a64_raw_sz
                    if a2 ~= 0 then
                        if a5 >u 504 then
                            a4 = a0
                            a4 += 15
                            a4 &= ~15       // a64_split_sub
                            if a4 >u 4095 then
                                t0 = a4
                                t0 &= 0xFFF
                                if t0 ~= 0 then
                                    goto .err_a64_sz
                                end
                                t0 = a4
                                t0 >>= 12
                                if t0 >u 4095 then
                                    goto .err_a64_sz
                                end
                            end
                            goto .lay_consts
                        end
                    end
                    a3 = a5
                    a3 += 15
                    a3 &= ~15               // a64_fsz
                    if a3 >u 4095 then
                        t0 = a3
                        t0 &= 0xFFF
                        if t0 ~= 0 then
                            goto .err_a64_sz
                        end
                        t0 = a3
                        t0 >>= 12
                        if t0 >u 4095 then
                            goto .err_a64_sz
                        end
                    end
                end
            end

        .lay_consts:
            a0 = mem64[s_fr + FR_ID]
            addr.near @a1, _po_s_SIZE
            a2 = mem64[s_fr + FR_FRAME_SZ]
            invoke add_const
            a0 = mem64[s_fr + FR_ID]
            addr.near @a1, _po_s_LOCALS
            a2 = mem64[s_fr + FR_LOCALS_SZ]
            invoke add_const
            a0 = mem64[s_fr + FR_ID]
            addr.near @a1, _po_s_OUTARGS
            a2 = mem64[s_fr + FR_OUTARGS_SZ]
            invoke add_const

            t0 = 1
            mem64[s_fr + FR_ACTIVE] = t0
            t0 = mem64[s_fr + FR_ID]
            mem64[state + kyogre.ST_ACT_FRAME] = t0

            a0 = s_fr
            a1 = mem64[s_args + POA_MOD]
            a2 = mem64[s_args + POA_SCOPE]
            a3 = mem64[s_args + POA_FILE]
            a4 = mem64[s_args + POA_KW_LINE]
            invoke debug_info.record_frame
            a0 = debug_info.EXP_FRAME
            a1 = mem64[s_args + POA_FILE]
            a2 = mem64[s_args + POA_KW_LINE]
            a3 = 0
            a4 = mem64[s_fr + FR_ID]
            invoke debug_info.push_exp

            a0 = mem64[s_args + POA_MOD]
            a1 = mem64[s_args + POA_SCOPE]
            a2 = mem64[s_args + POA_BITS]
            a3 = s_fr
            a4 = mem64[s_args + POA_FILE]
            a5 = mem64[s_args + POA_KW_LINE]
            invoke emit_prologue
            r0 = 1
            goto .po_ret

        .err_a64_sz:
            a0 = mem64[s_args + POA_FILE]
            a1 = mem64[s_args + POA_KW_LINE]
            addr.near @a2, _po_m_a64_sz
            invoke sys.diag_err
            r0 = 0
            goto .po_ret
        .err_emit:
            a0 = mem64[s_args + POA_FILE]
            a1 = mem64[s_args + POA_KW_LINE]
            invoke sys.diag_err
        .fail_skip:
            a0 = mem64[s_args + POA_TOKS]
            a1 = mem64[s_args + POA_NTOKS]
            a2 = mem64[s_args + POA_POS_PTR]
            invoke core.skip_eol
            r0 = 0
        .po_ret:
        end
        ret
    end

_po_kw_save:    byte "save", 0
_po_kw_locals:  byte "locals", 0
_po_kw_outargs: byte "outargs", 0
_po_kw_align:   byte "align", 0
_po_kw_abi:     byte "abi", 0
_po_s_SIZE:     byte "SIZE", 0
_po_s_LOCALS:   byte "LOCALS", 0
_po_s_OUTARGS:  byte "OUTARGS", 0
_po_m_bits64:   byte "'frame' requires 64-bit mode", 0
_po_m_hdr:      byte "unexpected token in 'frame' header", 0
_po_m_clause:   byte "unknown clause in 'frame' (expected save, locals, or align)", 0
_po_m_save_reg: byte "invalid register in 'frame save'", 0
_po_m_port_phys: byte "physical register not allowed in portable 'frame save'", 0
_po_m_port_role: byte "unavailable or unsupported ABI role in portable 'frame save'", 0
_po_m_save_rng: byte "invalid register range in 'frame save'", 0
_po_m_save_dup: byte "duplicate register in 'frame save'", 0
_po_m_loc_lp:   byte "expected '(' after 'locals' in 'frame'", 0
_po_m_loc_rp:   byte "expected ')' to close 'frame locals(...)'", 0
_po_m_loc_syn:  byte "malformed local declaration in 'frame locals(...)'", 0
_po_m_loc_type: byte "unknown type in 'frame locals(...)'", 0
_po_m_outargs:  byte "'frame outargs' requires a nonnegative integer size", 0
_po_m_align:    byte "'frame align' currently supports 'align 16'", 0
_po_m_a64_sz:   byte "AArch64 'frame' size exceeds single-instruction addressing range", 0

// ============================================================================
// Mechanical Instruction Expansions: addr, ldsym, movi, call, tail, vcall, sys_trap
// ============================================================================

align 4
// buf_hex(a0=dst, a1=val) -> r0=new_dst (writes "0x" + lowercase hex)
buf_hex:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        assert_distinct r0, a1, a3, a4, t0, t1
        frame locals(dig: u8[32])
            r0 := a0
            t0 = '0'
            mem8[r0] = t0
            r0 += 1
            t0 = 'x'
            mem8[r0] = t0
            r0 += 1
            addr_stack @a3, frame.dig
            a3 += 32
            a4 = a3
            repeat
                t0 = a1
                t0 &= 0xF
                if t0 <u 10 then
                    t0 += '0'
                else
                    t0 += 87
                end
                a3 -= 1
                mem8[a3] = t0
                a1 >>= 4
            until a1 == 0
            while a3 <u a4 do
                t0 = mem8[a3]
                mem8[r0] = t0
                a3 += 1
                r0 += 1
            end
            t0 = 0
            mem8[r0] = t0
        end
        ret
    end

align 4
// parse_mech_gp_reg(a0=name) -> r0=ok(1/0), a1=is64(1/0), a2=rnum
parse_mech_gp_reg:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_name @ abi.s0, s_tbl @ abi.s1, s_idx @ abi.s2
        assert_distinct r0, a1, a2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_name = a0
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_AARCH64 then
                t0 = mem8[s_name + 0]
                t0 |= 32
                if t0 == 'x' then
                    s_tbl = 1
                elseif t0 == 'w' then
                    s_tbl = 0
                else
                    goto .pm_no
                end
                t0 = mem8[s_name + 1]
                t0 -= '0'
                if t0 >u 9 then
                    goto .pm_no
                end
                t1 = mem8[s_name + 2]
                if t1 ~= 0 then
                    t1 -= '0'
                    if t1 >u 9 then
                        goto .pm_no
                    end
                    a0 = mem8[s_name + 3]
                    if a0 ~= 0 then
                        goto .pm_no
                    end
                    a0 = 10
                    t0 *= a0
                    t0 += t1
                    if t0 <u 10 then
                        goto .pm_no
                    end
                    if t0 >u 30 then
                        goto .pm_no
                    end
                end
                r0 = 1
                a1 = s_tbl
                a2 = t0
                goto .pm_ret
            end

            // x86-64: check r64 table then r32 table
            addr.near @s_tbl, mech_x64_r64_tbl
            s_idx = 0
            while s_idx <s 16 do
                a1 = mem64[s_tbl + s_idx * 8]
                a0 = s_name
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    r0 = 1
                    a1 = 1
                    a2 = s_idx
                    goto .pm_ret
                end
                s_idx += 1
            end
            addr.near @s_tbl, mech_x64_r32_tbl
            s_idx = 0
            while s_idx <s 16 do
                a1 = mem64[s_tbl + s_idx * 8]
                a0 = s_name
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    r0 = 1
                    a1 = 0
                    a2 = s_idx
                    goto .pm_ret
                end
                s_idx += 1
            end
        .pm_no:
            r0 = 0
            a1 = 0
            a2 = -1
        .pm_ret:
        end
        ret
    end

align 4
// format_tok_span(a0=toks, a1=start, a2=end, a3=buf, a4=cap) -> r0=ok(1/0)
format_tok_span:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_toks @ abi.s0, s_end @ abi.s1, s_cur @ abi.s2, s_i @ abi.s3, s_prev @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(start_sp: u64, buf_sp: u64, lim_sp: u64), align 16
            s_toks = a0
            mem64[stack + frame.start_sp] = a1
            s_end = a2
            mem64[stack + frame.buf_sp] = a3
            t0 = a3
            t0 += a4
            t0 -= 16
            mem64[stack + frame.lim_sp] = t0
            s_cur = a3
            t0 = 0
            mem8[s_cur] = t0
            s_i = a1
            s_prev = -1

            while s_i <s s_end do
                t0 = mem64[stack + frame.lim_sp]
                if s_cur >=u t0 then
                    r0 = 0
                    goto .ft_ret
                end
                a0 = s_toks
                a1 = s_i
                invoke lexer.tok_ptr
                t0 = mem64[r0 + kyogre.TK_KIND]

                // Prepend space unless start / dot / rparen / after dot or lparen
                t1 = mem64[stack + frame.start_sp]
                if s_i ~= t1 then
                    if t0 ~= kyogre.TOK_DOT then
                        if t0 ~= kyogre.TOK_RPAREN then
                            if s_prev ~= kyogre.TOK_DOT then
                                if s_prev ~= kyogre.TOK_LPAREN then
                                    t1 = ' '
                                    mem8[s_cur] = t1
                                    s_cur += 1
                                end
                            end
                        end
                    end
                end
                s_prev = t0

                if t0 == kyogre.TOK_IDENT then
                    a1 = mem64[r0 + kyogre.TK_TEXT]
                    a0 = s_cur
                    invoke buf_cstr
                    s_cur = r0
                elseif t0 == kyogre.TOK_DOT_IDENT then
                    a1 = mem64[r0 + kyogre.TK_TEXT]
                    a0 = s_cur
                    invoke buf_cstr
                    s_cur = r0
                elseif t0 == kyogre.TOK_INT then
                    a1 = mem64[r0 + kyogre.TK_LO]
                    a0 = s_cur
                    invoke buf_u64
                    s_cur = r0
                else
                    if t0 == kyogre.TOK_DOT then
                        addr.near @a1, mech_op_dot
                    elseif t0 == kyogre.TOK_DOLLAR then
                        addr.near @a1, mech_op_dol
                    elseif t0 == kyogre.TOK_LPAREN then
                        addr.near @a1, mech_op_lp
                    elseif t0 == kyogre.TOK_RPAREN then
                        addr.near @a1, mech_op_rp
                    elseif t0 == kyogre.TOK_PLUS then
                        addr.near @a1, mech_op_plus
                    elseif t0 == kyogre.TOK_MINUS then
                        addr.near @a1, mech_op_minus
                    elseif t0 == kyogre.TOK_STAR then
                        addr.near @a1, mech_op_star
                    elseif t0 == kyogre.TOK_TILDE then
                        addr.near @a1, mech_op_tilde
                    elseif t0 == kyogre.TOK_AMP then
                        addr.near @a1, mech_op_amp
                    elseif t0 == kyogre.TOK_CARET then
                        addr.near @a1, mech_op_caret
                    elseif t0 == kyogre.TOK_PIPE then
                        addr.near @a1, mech_op_pipe
                    elseif t0 == kyogre.TOK_SHL then
                        addr.near @a1, mech_op_shl
                    elseif t0 == kyogre.TOK_SHR then
                        addr.near @a1, mech_op_shr
                    else
                        r0 = 0
                        goto .ft_ret
                    end
                    a0 = s_cur
                    invoke buf_cstr
                    s_cur = r0
                end
                s_i += 1
            end

            t0 = 0
            mem8[s_cur] = t0
            t0 = mem64[stack + frame.buf_sp]
            if s_cur >u t0 then
                r0 = 1
            else
                r0 = 0
            end
        .ft_ret:
        end
        ret
    end

align 4
// a64_fits_single_mov(a0=val, a1=is64) -> r0=1/0
a64_fits_single_mov:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        frame save abi.lr, align 16
            if a1 == 0 then
                a0:32 = a0:32
                a2 = a0
                a2 = ~a2
                a2:32 = a2:32
                a3 = 2
                a1 = 32
            else
                a2 = a0
                a2 = ~a2
                a3 = 4
                a1 = 64
            end
            a4 = 0xFFFF
            while a3 >s 0 do
                t0 = a4
                t0 = ~t0
                t1 = a0
                t1 &= t0
                if t1 == 0 then
                    r0 = 1
                    goto .fsm_ret
                end
                t1 = a2
                t1 &= t0
                if t1 == 0 then
                    r0 = 1
                    goto .fsm_ret
                end
                a4 <<= 16
                a3 -= 1
            end
            invoke a64_enc.encode_bitmask
        .fsm_ret:
        end
        ret
    end

align 4
// try_eval_const_quiet(a0=expr, a1=mod, a2=scope) -> r0=lo, a1=hi, a2=ok(1/0)
try_eval_const_quiet:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0
        let s_ex @ abi.s0, s_ec @ abi.s1
        assert_distinct r0, a1, a2
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_ex = a0
            s_ec = mem64[state + kyogre.ST_ERR_COUNT]
            mem64[state + kyogre.ST_CUR_MOD] = a1
            mem64[state + kyogre.ST_CUR_SCOPE] = a2
            t0 = 1
            mem64[state + kyogre.ST_LAYOUT_ONLY] = t0
            mem64[state + kyogre.ST_ALLOW_UNRES] = t0
            mem64[state + kyogre.ST_DIAG_QUIET] = t0
            t0 = mem64[state + kyogre.ST_PARSE_ORD]
            mem64[state + kyogre.ST_MAX_ORD] = t0
            invoke core.reset_const_caches
            a0 = s_ex
            invoke expr.eval
            t0 = 0
            mem64[state + kyogre.ST_DIAG_QUIET] = t0
            mem64[state + kyogre.ST_LAYOUT_ONLY] = t0
            mem64[state + kyogre.ST_ALLOW_UNRES] = t0
            t0 = mem64[state + kyogre.ST_ERR_COUNT]
            if t0 == s_ec then
                if a3 ~= 0 then
                    t0 = a2
                    t0 &= kyogre.EVF_UNRES | kyogre.EVF_ADDR | kyogre.EVF_LABEL_DEP
                    if t0 == 0 then
                        a2 = 1
                        goto .tcq_ret
                    end
                end
            end
            mem64[state + kyogre.ST_ERR_COUNT] = s_ec
            r0 = 0
            a1 = 0
            a2 = 0
        .tcq_ret:
        end
        ret
    end

align 4
// mech_expand_addr_ldsym(a0=MechCtx*)
mech_expand_addr_ldsym:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0
        let s_mc @ abi.s0, s_args @ abi.s1, s_lbuf @ abi.s2, s_ebuf @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_mc = a0
            s_args = mem64[s_mc + MCX_ARGS]
            s_lbuf = mem64[s_mc + MCX_LINE_BUF]
            s_ebuf = mem64[s_mc + MCX_EXPR_BUF]

            t0 = mem64[s_args + MA_POS_PTR]
            a0 = mem64[s_mc + MCX_EXPR_END]
            mem64[t0] = a0
            a0 = mem64[s_args + MA_TOKS]
            a1 = mem64[s_args + MA_NTOKS]
            a2 = mem64[s_args + MA_POS_PTR]
            a3 = mem64[s_args + MA_FILE]
            invoke core.expect_eol

            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == 0 then
                // x86-64: lea/mov <reg>, [rel <expr>]
                a0 = s_lbuf
                t0 = mem64[s_mc + MCX_KIND]
                if t0 == 1 then
                    addr.near @a1, _tm_s_lea_sp
                else
                    addr.near @a1, _tm_s_mov_sp
                end
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_REG_NAME]
                invoke buf_cstr
                a0 := r0
                addr.near @a1, _tm_s_rip_l
                invoke buf_cstr
                a0 := r0
                a1 = s_ebuf
                invoke buf_cstr
                a0 := r0
                addr.near @a1, _tm_s_rbr
                invoke buf_cstr
                a0 = s_lbuf
                a1 = mem64[s_args + MA_MOD]
                a2 = mem64[s_args + MA_SCOPE]
                a3 = mem64[s_args + MA_BITS]
                a4 = mem64[s_args + MA_FILE]
                a5 = mem64[s_mc + MCX_LINE]
                invoke emit_synth_str
                goto .mal_ret
            end

            // AArch64: adrp x<n>, <expr>
            a0 = s_lbuf
            addr.near @a1, _tm_s_adrp_x
            invoke buf_cstr
            a0 := r0
            a1 = mem64[s_mc + MCX_RNUM]
            invoke buf_u64
            a0 := r0
            addr.near @a1, _tm_s_cm_sp
            invoke buf_cstr
            a0 := r0
            a1 = s_ebuf
            invoke buf_cstr
            a0 = s_lbuf
            a1 = mem64[s_args + MA_MOD]
            a2 = mem64[s_args + MA_SCOPE]
            a3 = mem64[s_args + MA_BITS]
            a4 = mem64[s_args + MA_FILE]
            a5 = mem64[s_mc + MCX_LINE]
            invoke emit_synth_str

            // Second instruction: addr -> add, ldsym -> ldr; raw vs elf64-obj
            a0 = s_lbuf
            t0 = mem64[s_mc + MCX_KIND]
            if t0 == 1 then
                addr.near @a1, _tm_s_add_x
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_RNUM]
                invoke buf_u64
                a0 := r0
                addr.near @a1, _tm_s_cm_x
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_RNUM]
                invoke buf_u64
                a0 := r0
                t0 = mem64[state + kyogre.ST_OUT_FMT]
                if t0 == kyogre.FMT_ELF64_OBJ then
                    addr.near @a1, _tm_s_cm_lo12
                    invoke buf_cstr
                    a0 := r0
                    a1 = s_ebuf
                    invoke buf_cstr
                    a0 := r0
                    addr.near @a1, _tm_s_rp
                    invoke buf_cstr
                else
                    addr.near @a1, _tm_s_cm_lp
                    invoke buf_cstr
                    a0 := r0
                    a1 = s_ebuf
                    invoke buf_cstr
                    a0 := r0
                    addr.near @a1, _tm_s_and_fff
                    invoke buf_cstr
                end
            else
                t0 = mem64[s_mc + MCX_IS64]
                if t0 == 0 then
                    addr.near @a1, _tm_s_ldr_w
                else
                    addr.near @a1, _tm_s_ldr_x
                end
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_RNUM]
                invoke buf_u64
                a0 := r0
                addr.near @a1, _tm_s_cm_lbr_x
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_RNUM]
                invoke buf_u64
                a0 := r0
                t0 = mem64[state + kyogre.ST_OUT_FMT]
                if t0 == kyogre.FMT_ELF64_OBJ then
                    addr.near @a1, _tm_s_cm_lo12
                    invoke buf_cstr
                    a0 := r0
                    a1 = s_ebuf
                    invoke buf_cstr
                    a0 := r0
                    addr.near @a1, _tm_s_rp_rb
                    invoke buf_cstr
                else
                    addr.near @a1, _tm_s_cm_lp
                    invoke buf_cstr
                    a0 := r0
                    a1 = s_ebuf
                    invoke buf_cstr
                    a0 := r0
                    addr.near @a1, _tm_s_and_fff_rb
                    invoke buf_cstr
                end
            end
            a0 = s_lbuf
            a1 = mem64[s_args + MA_MOD]
            a2 = mem64[s_args + MA_SCOPE]
            a3 = mem64[s_args + MA_BITS]
            a4 = mem64[s_args + MA_FILE]
            a5 = mem64[s_mc + MCX_LINE]
            invoke emit_synth_str
        .mal_ret:
        end
        ret
    end

align 4
// mech_expand_movi(a0=MechCtx*)
mech_expand_movi:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_mc @ abi.s0, s_args @ abi.s1, s_lbuf @ abi.s2, s_val @ abi.s3, s_i @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(use_movn: u64, nc: u64, first: u64, ch_sp: u64), align 16
            s_mc = a0
            s_args = mem64[s_mc + MCX_ARGS]
            s_lbuf = mem64[s_mc + MCX_LINE_BUF]

            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_X86 then
                t0 = mem64[s_args + MA_POS_PTR]
                t1 = mem64[s_mc + MCX_EXPR_END]
                mem64[t0] = t1
                a0 = mem64[s_args + MA_TOKS]
                a1 = mem64[s_args + MA_NTOKS]
                a2 = mem64[s_args + MA_POS_PTR]
                a3 = mem64[s_args + MA_FILE]
                invoke core.expect_eol
                a0 = s_lbuf
                addr.near @a1, _tm_s_mov_sp
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_REG_NAME]
                invoke buf_cstr
                a0 := r0
                addr.near @a1, _tm_s_cm_sp
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_EXPR_BUF]
                invoke buf_cstr
                a0 = s_lbuf
                a1 = mem64[s_args + MA_MOD]
                a2 = mem64[s_args + MA_SCOPE]
                a3 = mem64[s_args + MA_BITS]
                a4 = mem64[s_args + MA_FILE]
                a5 = mem64[s_mc + MCX_LINE]
                invoke emit_synth_str
                goto .mm_ret
            end

            // AArch64 movi
            a0 = mem64[s_args + MA_TOKS]
            a1 = mem64[s_args + MA_NTOKS]
            a2 = mem64[s_args + MA_POS_PTR]
            a3 = mem64[s_args + MA_FILE]
            invoke expr.parse
            s_val = r0
            a0 = mem64[s_args + MA_TOKS]
            a1 = mem64[s_args + MA_NTOKS]
            a2 = mem64[s_args + MA_POS_PTR]
            a3 = mem64[s_args + MA_FILE]
            invoke core.expect_eol
            if s_val == 0 then
                goto .mm_ret
            end

            a0 = s_val
            a1 = mem64[s_args + MA_MOD]
            a2 = mem64[s_args + MA_SCOPE]
            invoke try_eval_const_quiet
            if a2 == 0 then
                // Forward-label fallback: 2 insns (w) or 4 insns (x)
                t0 = mem64[s_mc + MCX_IS64]
                if t0 == 0 then
                    t1 = 2
                else
                    t1 = 4
                end
                mem64[stack + frame.nc] = t1
                s_i = 0
                t0 = mem64[stack + frame.nc]
                while s_i <s t0 do
                    a0 = s_lbuf
                    t1 = mem64[s_mc + MCX_IS64]
                    if s_i == 0 then
                        if t1 == 0 then
                            addr.near @a1, _tm_s_movz_w
                        else
                            addr.near @a1, _tm_s_movz_x
                        end
                    else
                        if t1 == 0 then
                            addr.near @a1, _tm_s_movk_w
                        else
                            addr.near @a1, _tm_s_movk_x
                        end
                    end
                    invoke buf_cstr
                    a0 := r0
                    a1 = mem64[s_mc + MCX_RNUM]
                    invoke buf_u64
                    a0 := r0
                    if s_i == 0 then
                        addr.near @a1, _tm_s_cm_lp
                        invoke buf_cstr
                        a0 := r0
                        a1 = mem64[s_mc + MCX_EXPR_BUF]
                        invoke buf_cstr
                        a0 := r0
                        addr.near @a1, _tm_s_and_ffff
                        invoke buf_cstr
                    else
                        addr.near @a1, _tm_s_cm_lplp
                        invoke buf_cstr
                        a0 := r0
                        a1 = mem64[s_mc + MCX_EXPR_BUF]
                        invoke buf_cstr
                        a0 := r0
                        addr.near @a1, _tm_s_shr_sp
                        invoke buf_cstr
                        a0 := r0
                        a1 = s_i
                        a1 <<= 4
                        invoke buf_u64
                        a0 := r0
                        addr.near @a1, _tm_s_and_ffff_lsl
                        invoke buf_cstr
                        a0 := r0
                        a1 = s_i
                        a1 <<= 4
                        invoke buf_u64
                    end
                    a0 = s_lbuf
                    a1 = mem64[s_args + MA_MOD]
                    a2 = mem64[s_args + MA_SCOPE]
                    a3 = mem64[s_args + MA_BITS]
                    a4 = mem64[s_args + MA_FILE]
                    a5 = mem64[s_mc + MCX_LINE]
                    invoke emit_synth_str
                    s_i += 1
                    t0 = mem64[stack + frame.nc]
                end
                goto .mm_ret
            end

            // Constant value in r0; mask if 32-bit
            a1 = mem64[s_mc + MCX_IS64]
            if a1 == 0 then
                r0:32 = r0:32
            end
            s_val = r0

            a0 := s_val
            invoke a64_fits_single_mov
            if r0 ~= 0 then
                // Single-instruction mov <w|x><n>, 0x<hex>
                a0 = s_lbuf
                t0 = mem64[s_mc + MCX_IS64]
                if t0 == 0 then
                    addr.near @a1, _tm_s_mov_w
                else
                    addr.near @a1, _tm_s_mov_x
                end
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_RNUM]
                invoke buf_u64
                a0 := r0
                addr.near @a1, _tm_s_cm_sp
                invoke buf_cstr
                a0 := r0
                a1 = s_val
                invoke buf_hex
                a0 = s_lbuf
                a1 = mem64[s_args + MA_MOD]
                a2 = mem64[s_args + MA_SCOPE]
                a3 = mem64[s_args + MA_BITS]
                a4 = mem64[s_args + MA_FILE]
                a5 = mem64[s_mc + MCX_LINE]
                invoke emit_synth_str
                goto .mm_ret
            end

            // Multi-instruction movz/movn + movk
            t0 = mem64[s_mc + MCX_IS64]
            if t0 == 0 then
                a0 = 2
            else
                a0 = 4
            end
            mem64[stack + frame.nc] = a0
            a1 = 0              // nz
            a2 = 0              // nf
            a3 = 0              // i
            a4 = s_val          // shifting copy
            while a3 <s a0 do
                t0 = a4
                t0 &= 0xFFFF
                if t0 ~= 0 then
                    a1 += 1
                end
                t1 = 0xFFFF
                if t0 ~= t1 then
                    a2 += 1
                end
                a4 >>= 16
                a3 += 1
            end
            if a2 <s a1 then
                t0 = 1
            else
                t0 = 0
            end
            mem64[stack + frame.use_movn] = t0
            t0 = 1
            mem64[stack + frame.first] = t0
            s_i = 0
            t0 = mem64[stack + frame.nc]
            while s_i <s t0 do
                t1 = s_val
                t1 &= 0xFFFF
                s_val >>= 16
                a0 = mem64[stack + frame.use_movn]
                if a0 ~= 0 then
                    a1 = 0xFFFF
                    if t1 == a1 then
                        goto .mm_em_nx
                    end
                else
                    if t1 == 0 then
                        goto .mm_em_nx
                    end
                end
                mem64[stack + frame.ch_sp] = t1
                a0 = s_lbuf
                a2 = mem64[s_mc + MCX_IS64]
                a3 = mem64[stack + frame.first]
                if a3 == 0 then
                    if a2 == 0 then
                        addr.near @a1, _tm_s_movk_w
                    else
                        addr.near @a1, _tm_s_movk_x
                    end
                else
                    a3 = mem64[stack + frame.use_movn]
                    if a3 ~= 0 then
                        if a2 == 0 then
                            addr.near @a1, _tm_s_movn_w
                        else
                            addr.near @a1, _tm_s_movn_x
                        end
                        t1 = ~t1
                        t1 &= 0xFFFF
                        mem64[stack + frame.ch_sp] = t1
                    else
                        if a2 == 0 then
                            addr.near @a1, _tm_s_movz_w
                        else
                            addr.near @a1, _tm_s_movz_x
                        end
                    end
                end
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_RNUM]
                invoke buf_u64
                a0 := r0
                addr.near @a1, _tm_s_cm_sp
                invoke buf_cstr
                a0 := r0
                a1 = mem64[stack + frame.ch_sp]
                invoke buf_hex
                if s_i ~= 0 then
                    a0 := r0
                    addr.near @a1, _tm_s_cm_lsl
                    invoke buf_cstr
                    a0 := r0
                    a1 = s_i
                    a1 <<= 4
                    invoke buf_u64
                end
                t0 = 0
                mem64[stack + frame.first] = t0
                a0 = s_lbuf
                a1 = mem64[s_args + MA_MOD]
                a2 = mem64[s_args + MA_SCOPE]
                a3 = mem64[s_args + MA_BITS]
                a4 = mem64[s_args + MA_FILE]
                a5 = mem64[s_mc + MCX_LINE]
                invoke emit_synth_str
            .mm_em_nx:
                s_i += 1
                t0 = mem64[stack + frame.nc]
            end
        .mm_ret:
        end
        ret
    end

align 4
// mech_expand_calltail(a0=MechCtx*) -> r0: 0=not handled, 1=handled, else err_msg cstr
mech_expand_calltail:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_mc @ abi.s0, s_args @ abi.s1, s_lbuf @ abi.s2, s_est @ abi.s3, s_rbr @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(has_using: u64, ep_pos: u64, ep_expr: u64), align 16
            s_mc = a0
            s_args = mem64[s_mc + MCX_ARGS]
            s_lbuf = mem64[s_mc + MCX_LINE_BUF]

            // Must be followed by '['
            t0 = mem64[s_args + MA_POS_PTR]
            a1 = mem64[t0]
            a1 += 1
            t1 = mem64[s_args + MA_NTOKS]
            if a1 >=s t1 then
                r0 = 0
                goto .mct_ret
            end
            a0 = mem64[s_args + MA_TOKS]
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_LBRACKET then
                r0 = 0
                goto .mct_ret
            end

            // Scan from expr_start = pos+2 to matching ']'
            t0 = mem64[s_args + MA_POS_PTR]
            s_est = mem64[t0]
            s_est += 2
            s_rbr = s_est
            t1 = mem64[s_args + MA_NTOKS]
            while s_rbr <s t1 do
                a0 = mem64[s_args + MA_TOKS]
                a1 = s_rbr
                invoke lexer.tok_ptr
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_RBRACKET then
                    goto .mct_scand
                end
                if t0 == kyogre.TOK_NEWLINE then
                    goto .mct_scand
                end
                if t0 == 0 then
                    goto .mct_scand
                end
                s_rbr += 1
                t1 = mem64[s_args + MA_NTOKS]
            end
        .mct_scand:
            // Check has_using = (rbr < ntoks && toks[rbr]==']' && rbr+1 < ntoks && toks[rbr+1]=="using")
            t0 = 0
            mem64[stack + frame.has_using] = t0
            t1 = mem64[s_args + MA_NTOKS]
            if s_rbr <s t1 then
                a0 = mem64[s_args + MA_TOKS]
                a1 = s_rbr
                invoke lexer.tok_ptr
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_RBRACKET then
                    a1 = s_rbr
                    a1 += 1
                    t1 = mem64[s_args + MA_NTOKS]
                    if a1 <s t1 then
                        a0 = mem64[s_args + MA_TOKS]
                        invoke lexer.tok_ptr
                        t0 = mem64[r0 + kyogre.TK_KIND]
                        if t0 == kyogre.TOK_IDENT then
                            a0 = mem64[r0 + kyogre.TK_TEXT]
                            addr.near @a1, _tm_kw_using
                            invoke sys.strcaseeq
                            mem64[stack + frame.has_using] = r0
                        end
                    end
                end
            end

            // On x86, `call [...]` without `using` must fall through to raw x86 `call [rax]`
            t0 = mem64[s_mc + MCX_KIND]
            if t0 == 4 then
                t1 = mem64[state + kyogre.ST_ARCH]
                if t1 == 0 then
                    t0 = mem64[stack + frame.has_using]
                    if t0 == 0 then
                        r0 = 0
                        goto .mct_ret
                    end
                end
            end

            // Require 64-bit mode on x86
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == 0 then
                t1 = mem64[s_args + MA_BITS]
                if t1 ~= 64 then
                    addr.near @r0, _tm_m_mech_64
                    goto .mct_ret
                end
            end

            // Validate non-empty [...] span
            t1 = mem64[s_args + MA_NTOKS]
            if s_rbr >=s t1 then
                addr.near @r0, _tm_m_mech_syn
                goto .mct_ret
            end
            if s_rbr == s_est then
                addr.near @r0, _tm_m_mech_syn
                goto .mct_ret
            end
            a0 = mem64[s_args + MA_TOKS]
            a1 = s_rbr
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_RBRACKET then
                addr.near @r0, _tm_m_mech_syn
                goto .mct_ret
            end

            // Format expr_start..rbr into expr_buf
            a0 = mem64[s_args + MA_TOKS]
            a1 = s_est
            a2 = s_rbr
            a3 = mem64[s_mc + MCX_EXPR_BUF]
            a4 = 512
            invoke format_tok_span
            if r0 == 0 then
                addr.near @r0, _tm_m_mech_syn
                goto .mct_ret
            end

            // Parse original expression for contract-aware mechanical call analysis
            mem64[stack + frame.ep_pos] = s_est
            a0 = mem64[s_args + MA_TOKS]
            a1 = mem64[s_args + MA_NTOKS]
            addr_stack @a2, frame.ep_pos
            a3 = mem64[s_args + MA_FILE]
            invoke expr.parse
            mem64[stack + frame.ep_expr] = r0
            t0 = mem64[stack + frame.ep_pos]
            if t0 ~= s_rbr then
                addr.near @r0, _tm_m_mech_syn
                goto .mct_ret
            end

            // Advance pos to rbr + 1
            t0 = mem64[s_args + MA_POS_PTR]
            t1 = s_rbr
            t1 += 1
            mem64[t0] = t1

            t0 = mem64[stack + frame.has_using]
            if t0 == 0 then
                t1 = mem64[state + kyogre.ST_ARCH]
                if t1 ~= 0 then
                    addr.near @r0, _tm_m_mech_reg
                    goto .mct_ret
                end
            else
                // Consume 'using' and parse 64-bit GP reg
                t0 = mem64[s_args + MA_POS_PTR]
                a1 = mem64[t0]
                a1 += 1
                mem64[t0] = a1
                t1 = mem64[s_args + MA_NTOKS]
                if a1 >=s t1 then
                    addr.near @r0, _tm_m_mech_reg
                    goto .mct_ret
                end
                a0 = mem64[s_args + MA_TOKS]
                invoke lexer.tok_ptr
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 ~= kyogre.TOK_IDENT then
                    addr.near @r0, _tm_m_mech_reg
                    goto .mct_ret
                end
                a0 = mem64[r0 + kyogre.TK_TEXT]
                invoke parse_mech_gp_reg
                if r0 == 0 then
                    addr.near @r0, _tm_m_mech_reg
                    goto .mct_ret
                end
                if a1 == 0 then
                    addr.near @r0, _tm_m_mech_reg
                    goto .mct_ret
                end
                mem64[s_mc + MCX_RNUM] = a2
                t0 = mem64[s_args + MA_POS_PTR]
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            end

            a0 = mem64[s_args + MA_TOKS]
            a1 = mem64[s_args + MA_NTOKS]
            a2 = mem64[s_args + MA_POS_PTR]
            a3 = mem64[s_args + MA_FILE]
            invoke core.expect_eol

            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == 0 then
                // x86-64: call/jmp qword [rel <expr>]
                a0 = s_lbuf
                t0 = mem64[s_mc + MCX_KIND]
                if t0 == 4 then
                    addr.near @a1, _tm_s_call_qrel
                else
                    addr.near @a1, _tm_s_jmp_qrel
                end
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_EXPR_BUF]
                invoke buf_cstr
                a0 := r0
                addr.near @a1, _tm_s_rbr
                invoke buf_cstr
                a0 = s_lbuf
                a1 = mem64[s_args + MA_MOD]
                a2 = mem64[s_args + MA_SCOPE]
                a3 = mem64[s_args + MA_BITS]
                a4 = mem64[s_args + MA_FILE]
                a5 = mem64[s_mc + MCX_LINE]
                invoke emit_synth_str
                s_est = r0
            else
                // AArch64: adrp x<r>, <expr>
                a0 = s_lbuf
                addr.near @a1, _tm_s_adrp_x
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_RNUM]
                invoke buf_u64
                a0 := r0
                addr.near @a1, _tm_s_cm_sp
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_EXPR_BUF]
                invoke buf_cstr
                a0 = s_lbuf
                a1 = mem64[s_args + MA_MOD]
                a2 = mem64[s_args + MA_SCOPE]
                a3 = mem64[s_args + MA_BITS]
                a4 = mem64[s_args + MA_FILE]
                a5 = mem64[s_mc + MCX_LINE]
                invoke emit_synth_str

                // ldr x<r>, [x<r>, (<expr>) & 0xFFF]  OR  lo12(<expr>)
                a0 = s_lbuf
                addr.near @a1, _tm_s_ldr_x
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_RNUM]
                invoke buf_u64
                a0 := r0
                addr.near @a1, _tm_s_cm_lbr_x
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_RNUM]
                invoke buf_u64
                a0 := r0
                t0 = mem64[state + kyogre.ST_OUT_FMT]
                if t0 == kyogre.FMT_ELF64_OBJ then
                    addr.near @a1, _tm_s_cm_lo12
                    invoke buf_cstr
                    a0 := r0
                    a1 = mem64[s_mc + MCX_EXPR_BUF]
                    invoke buf_cstr
                    a0 := r0
                    addr.near @a1, _tm_s_rp_rb
                    invoke buf_cstr
                else
                    addr.near @a1, _tm_s_cm_lp
                    invoke buf_cstr
                    a0 := r0
                    a1 = mem64[s_mc + MCX_EXPR_BUF]
                    invoke buf_cstr
                    a0 := r0
                    addr.near @a1, _tm_s_and_fff_rb
                    invoke buf_cstr
                end
                a0 = s_lbuf
                a1 = mem64[s_args + MA_MOD]
                a2 = mem64[s_args + MA_SCOPE]
                a3 = mem64[s_args + MA_BITS]
                a4 = mem64[s_args + MA_FILE]
                a5 = mem64[s_mc + MCX_LINE]
                invoke emit_synth_str

                // blr x<r> or br x<r>
                a0 = s_lbuf
                t0 = mem64[s_mc + MCX_KIND]
                if t0 == 4 then
                    addr.near @a1, _tm_s_blr_x
                else
                    addr.near @a1, _tm_s_br_x
                end
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_RNUM]
                invoke buf_u64
                a0 = s_lbuf
                a1 = mem64[s_args + MA_MOD]
                a2 = mem64[s_args + MA_SCOPE]
                a3 = mem64[s_args + MA_BITS]
                a4 = mem64[s_args + MA_FILE]
                a5 = mem64[s_mc + MCX_LINE]
                invoke emit_synth_str
                s_est = r0
            end

            // Attach SN_MECH_CALL metadata to emitted call/tail statement
            a0 = 16
            invoke sys.alloc
            t0 = mem64[s_mc + MCX_KIND]
            if t0 == 4 then
                t1 = 1
            else
                t1 = 2
            end
            mem64[r0 + 0] = t1
            t1 = mem64[stack + frame.ep_expr]
            mem64[r0 + 8] = t1
            mem64[s_est + kyogre.SN_MECH_CALL] = r0
            r0 = 1
        .mct_ret:
        end
        ret
    end

align 4
// mech_expand_vcall(a0=MechCtx*) -> r0: 1=handled, else err_msg cstr
mech_expand_vcall:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_mc @ abi.s0, s_args @ abi.s1, s_lbuf @ abi.s2, s_est @ abi.s3, s_upos @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_mc = a0
            s_args = mem64[s_mc + MCX_ARGS]
            s_lbuf = mem64[s_mc + MCX_LINE_BUF]

            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == 0 then
                t1 = mem64[s_args + MA_BITS]
                if t1 ~= 64 then
                    addr.near @r0, _tm_m_mech_64
                    goto .mvc_ret
                end
            end

            // Parse obj_reg
            t0 = mem64[s_args + MA_POS_PTR]
            a1 = mem64[t0]
            a1 += 1
            mem64[t0] = a1
            t1 = mem64[s_args + MA_NTOKS]
            if a1 >=s t1 then
                addr.near @r0, _tm_m_mech_reg
                goto .mvc_ret
            end
            a0 = mem64[s_args + MA_TOKS]
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                addr.near @r0, _tm_m_mech_reg
                goto .mvc_ret
            end
            a0 = mem64[r0 + kyogre.TK_TEXT]
            mem64[s_mc + MCX_REG_NAME] = a0     // obj_name
            invoke parse_mech_gp_reg
            if r0 == 0 then
                addr.near @r0, _tm_m_mech_reg
                goto .mvc_ret
            end
            if a1 == 0 then
                addr.near @r0, _tm_m_mech_reg
                goto .mvc_ret
            end
            mem64[s_mc + MCX_AUX0] = a2         // obj_num

            // Expect ','
            t0 = mem64[s_args + MA_POS_PTR]
            a1 = mem64[t0]
            a1 += 1
            mem64[t0] = a1
            t1 = mem64[s_args + MA_NTOKS]
            if a1 >=s t1 then
                addr.near @r0, _tm_m_mech_syn
                goto .mvc_ret
            end
            a0 = mem64[s_args + MA_TOKS]
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_COMMA then
                addr.near @r0, _tm_m_mech_syn
                goto .mvc_ret
            end

            // Scan for 'using'
            t0 = mem64[s_args + MA_POS_PTR]
            s_est = mem64[t0]
            s_est += 1
            mem64[t0] = s_est
            s_upos = s_est
            t1 = mem64[s_args + MA_NTOKS]
            while s_upos <s t1 do
                a0 = mem64[s_args + MA_TOKS]
                a1 = s_upos
                invoke lexer.tok_ptr
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_NEWLINE then
                    addr.near @r0, _tm_m_mech_syn
                    goto .mvc_ret
                end
                if t0 == 0 then
                    addr.near @r0, _tm_m_mech_syn
                    goto .mvc_ret
                end
                if t0 == kyogre.TOK_IDENT then
                    a0 = mem64[r0 + kyogre.TK_TEXT]
                    addr.near @a1, _tm_kw_using
                    invoke sys.strcaseeq
                    if r0 ~= 0 then
                        goto .mvc_found
                    end
                end
                s_upos += 1
                t1 = mem64[s_args + MA_NTOKS]
            end
            addr.near @r0, _tm_m_mech_syn
            goto .mvc_ret

        .mvc_found:
            if s_upos == s_est then
                addr.near @r0, _tm_m_mech_syn
                goto .mvc_ret
            end
            a0 = mem64[s_args + MA_TOKS]
            a1 = s_est
            a2 = s_upos
            a3 = mem64[s_mc + MCX_EXPR_BUF]
            a4 = 512
            invoke format_tok_span
            if r0 == 0 then
                addr.near @r0, _tm_m_mech_syn
                goto .mvc_ret
            end

            // Parse scratch reg after 'using'
            t0 = mem64[s_args + MA_POS_PTR]
            a1 = s_upos
            a1 += 1
            mem64[t0] = a1
            t1 = mem64[s_args + MA_NTOKS]
            if a1 >=s t1 then
                addr.near @r0, _tm_m_mech_reg
                goto .mvc_ret
            end
            a0 = mem64[s_args + MA_TOKS]
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                addr.near @r0, _tm_m_mech_reg
                goto .mvc_ret
            end
            a0 = mem64[r0 + kyogre.TK_TEXT]
            mem64[s_mc + MCX_AUX1] = a0         // scr_name
            invoke parse_mech_gp_reg
            if r0 == 0 then
                addr.near @r0, _tm_m_mech_reg
                goto .mvc_ret
            end
            if a1 == 0 then
                addr.near @r0, _tm_m_mech_reg
                goto .mvc_ret
            end
            mem64[s_mc + MCX_RNUM] = a2         // scr_num

            t0 = mem64[s_args + MA_POS_PTR]
            t1 = mem64[t0]
            t1 += 1
            mem64[t0] = t1
            a0 = mem64[s_args + MA_TOKS]
            a1 = mem64[s_args + MA_NTOKS]
            a2 = mem64[s_args + MA_POS_PTR]
            a3 = mem64[s_args + MA_FILE]
            invoke core.expect_eol

            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == 0 then
                // x86-64: mov <scr>, qword [<obj>] ; call qword [<scr> + (<expr>)]
                a0 = s_lbuf
                addr.near @a1, _tm_s_mov_sp
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_AUX1]
                invoke buf_cstr
                a0 := r0
                addr.near @a1, _tm_s_cm_qlbr
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_REG_NAME]
                invoke buf_cstr
                a0 := r0
                addr.near @a1, _tm_s_rbr
                invoke buf_cstr
                a0 = s_lbuf
                a1 = mem64[s_args + MA_MOD]
                a2 = mem64[s_args + MA_SCOPE]
                a3 = mem64[s_args + MA_BITS]
                a4 = mem64[s_args + MA_FILE]
                a5 = mem64[s_mc + MCX_LINE]
                invoke emit_synth_str

                a0 = s_lbuf
                addr.near @a1, _tm_s_call_qlbr
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_AUX1]
                invoke buf_cstr
                a0 := r0
                addr.near @a1, _tm_s_plus_lp
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_EXPR_BUF]
                invoke buf_cstr
                a0 := r0
                addr.near @a1, _tm_s_rp_rb
                invoke buf_cstr
                a0 = s_lbuf
                a1 = mem64[s_args + MA_MOD]
                a2 = mem64[s_args + MA_SCOPE]
                a3 = mem64[s_args + MA_BITS]
                a4 = mem64[s_args + MA_FILE]
                a5 = mem64[s_mc + MCX_LINE]
                invoke emit_synth_str
            else
                // AArch64: ldr x<snum>, [x<onum>]
                a0 = s_lbuf
                addr.near @a1, _tm_s_ldr_x
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_RNUM]
                invoke buf_u64
                a0 := r0
                addr.near @a1, _tm_s_cm_lbr_x
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_AUX0]
                invoke buf_u64
                a0 := r0
                addr.near @a1, _tm_s_rbr
                invoke buf_cstr
                a0 = s_lbuf
                a1 = mem64[s_args + MA_MOD]
                a2 = mem64[s_args + MA_SCOPE]
                a3 = mem64[s_args + MA_BITS]
                a4 = mem64[s_args + MA_FILE]
                a5 = mem64[s_mc + MCX_LINE]
                invoke emit_synth_str

                // ldr x<snum>, [x<snum>, <expr>]
                a0 = s_lbuf
                addr.near @a1, _tm_s_ldr_x
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_RNUM]
                invoke buf_u64
                a0 := r0
                addr.near @a1, _tm_s_cm_lbr_x
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_RNUM]
                invoke buf_u64
                a0 := r0
                addr.near @a1, _tm_s_cm_sp
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_EXPR_BUF]
                invoke buf_cstr
                a0 := r0
                addr.near @a1, _tm_s_rbr
                invoke buf_cstr
                a0 = s_lbuf
                a1 = mem64[s_args + MA_MOD]
                a2 = mem64[s_args + MA_SCOPE]
                a3 = mem64[s_args + MA_BITS]
                a4 = mem64[s_args + MA_FILE]
                a5 = mem64[s_mc + MCX_LINE]
                invoke emit_synth_str

                // blr x<snum>
                a0 = s_lbuf
                addr.near @a1, _tm_s_blr_x
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_RNUM]
                invoke buf_u64
                a0 = s_lbuf
                a1 = mem64[s_args + MA_MOD]
                a2 = mem64[s_args + MA_SCOPE]
                a3 = mem64[s_args + MA_BITS]
                a4 = mem64[s_args + MA_FILE]
                a5 = mem64[s_mc + MCX_LINE]
                invoke emit_synth_str
            end
            r0 = 1
        .mvc_ret:
        end
        ret
    end

align 4
// mech_expand_systrap(a0=MechCtx*) -> r0: 1=handled, else err_msg cstr
mech_expand_systrap:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_mc @ abi.s0, s_args @ abi.s1, s_lbuf @ abi.s2, s_est @ abi.s3, s_eend @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_mc = a0
            s_args = mem64[s_mc + MCX_ARGS]
            s_lbuf = mem64[s_mc + MCX_LINE_BUF]

            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == 0 then
                t1 = mem64[s_args + MA_BITS]
                if t1 ~= 64 then
                    addr.near @r0, _tm_m_mech_64
                    goto .mst_ret
                end
            end

            t0 = mem64[s_args + MA_POS_PTR]
            s_est = mem64[t0]
            s_est += 1
            s_eend = s_est
            t1 = mem64[s_args + MA_NTOKS]
            while s_eend <s t1 do
                a0 = mem64[s_args + MA_TOKS]
                a1 = s_eend
                invoke lexer.tok_ptr
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_NEWLINE then
                    goto .mst_scand
                end
                if t0 == 0 then
                    goto .mst_scand
                end
                s_eend += 1
                t1 = mem64[s_args + MA_NTOKS]
            end
        .mst_scand:
            if s_eend == s_est then
                addr.near @r0, _tm_m_mech_syn
                goto .mst_ret
            end
            a0 = mem64[s_args + MA_TOKS]
            a1 = s_est
            a2 = s_eend
            a3 = mem64[s_mc + MCX_EXPR_BUF]
            a4 = 512
            invoke format_tok_span
            if r0 == 0 then
                addr.near @r0, _tm_m_mech_syn
                goto .mst_ret
            end
            t0 = mem64[s_args + MA_POS_PTR]
            mem64[t0] = s_eend
            a0 = mem64[s_args + MA_TOKS]
            a1 = mem64[s_args + MA_NTOKS]
            a2 = mem64[s_args + MA_POS_PTR]
            a3 = mem64[s_args + MA_FILE]
            invoke core.expect_eol

            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == 0 then
                // x86-64: mov eax, <expr> ; syscall
                a0 = s_lbuf
                addr.near @a1, _tm_s_mov_eax
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_EXPR_BUF]
                invoke buf_cstr
                a0 = s_lbuf
                a1 = mem64[s_args + MA_MOD]
                a2 = mem64[s_args + MA_SCOPE]
                a3 = mem64[s_args + MA_BITS]
                a4 = mem64[s_args + MA_FILE]
                a5 = mem64[s_mc + MCX_LINE]
                invoke emit_synth_str
                addr.near @a0, _tm_s_syscall
                a1 = mem64[s_args + MA_MOD]
                a2 = mem64[s_args + MA_SCOPE]
                a3 = mem64[s_args + MA_BITS]
                a4 = mem64[s_args + MA_FILE]
                a5 = mem64[s_mc + MCX_LINE]
                invoke emit_synth_str
            else
                // AArch64: mov x8, <expr> ; svc 0
                a0 = s_lbuf
                addr.near @a1, _tm_s_mov_x8
                invoke buf_cstr
                a0 := r0
                a1 = mem64[s_mc + MCX_EXPR_BUF]
                invoke buf_cstr
                a0 = s_lbuf
                a1 = mem64[s_args + MA_MOD]
                a2 = mem64[s_args + MA_SCOPE]
                a3 = mem64[s_args + MA_BITS]
                a4 = mem64[s_args + MA_FILE]
                a5 = mem64[s_mc + MCX_LINE]
                invoke emit_synth_str
                addr.near @a0, _tm_s_svc0
                a1 = mem64[s_args + MA_MOD]
                a2 = mem64[s_args + MA_SCOPE]
                a3 = mem64[s_args + MA_BITS]
                a4 = mem64[s_args + MA_FILE]
                a5 = mem64[s_mc + MCX_LINE]
                invoke emit_synth_str
            end
            r0 = 1
        .mst_ret:
        end
        ret
    end

align 4
// try_expand_mech_insn(a0=MechArgs*) -> r0=handled(1/0)
try_expand_mech_insn:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_args @ abi.s0, s_mc @ abi.s1, s_txt @ abi.s2, s_est @ abi.s3, s_eend @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mc: MechCtx, expr_buf: u8[512], line_buf: u8[512]), align 16
            s_args = a0
            addr_stack @s_mc, frame.mc
            mem64[s_mc + MCX_ARGS] = s_args
            addr_stack @t0, frame.expr_buf
            mem64[s_mc + MCX_EXPR_BUF] = t0
            addr_stack @t0, frame.line_buf
            mem64[s_mc + MCX_LINE_BUF] = t0

            t0 = mem64[s_args + MA_POS_PTR]
            a1 = mem64[t0]
            t1 = mem64[s_args + MA_NTOKS]
            if a1 >=s t1 then
                r0 = 0
                goto .tm_ret
            end
            a0 = mem64[s_args + MA_TOKS]
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                r0 = 0
                goto .tm_ret
            end
            t0 = mem64[r0 + kyogre.TK_LINE]
            mem64[s_mc + MCX_LINE] = t0
            s_txt = mem64[r0 + kyogre.TK_TEXT]

            // Match addr (1), ldsym (2), movi (3), call (4), tail (5), vcall (6), sys_trap (7)
            a0 = s_txt
            addr.near @a1, _tm_kw_addr
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 1
                mem64[s_mc + MCX_KIND] = t0
                goto .tm_go
            end
            a0 = s_txt
            addr.near @a1, _tm_kw_ldsym
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 2
                mem64[s_mc + MCX_KIND] = t0
                goto .tm_go
            end
            a0 = s_txt
            addr.near @a1, _tm_kw_movi
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 3
                mem64[s_mc + MCX_KIND] = t0
                goto .tm_go
            end
            a0 = s_txt
            addr.near @a1, _tm_kw_call
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 4
                mem64[s_mc + MCX_KIND] = t0
                a0 = s_mc
                invoke mech_expand_calltail
                if r0 <=u 1 then
                    goto .tm_ret
                end
                a2 = r0
                goto .tm_err
            end
            a0 = s_txt
            addr.near @a1, _tm_kw_tail
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 5
                mem64[s_mc + MCX_KIND] = t0
                a0 = s_mc
                invoke mech_expand_calltail
                if r0 <=u 1 then
                    goto .tm_ret
                end
                a2 = r0
                goto .tm_err
            end
            a0 = s_txt
            addr.near @a1, _tm_kw_vcall
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 6
                mem64[s_mc + MCX_KIND] = t0
                a0 = s_mc
                invoke mech_expand_vcall
                if r0 == 1 then
                    goto .tm_ret
                end
                a2 = r0
                goto .tm_err
            end
            a0 = s_txt
            addr.near @a1, _tm_kw_systrap
            invoke sys.strcaseeq
            if r0 ~= 0 then
                a0 = s_mc
                invoke mech_expand_systrap
                if r0 == 1 then
                    goto .tm_ret
                end
                a2 = r0
                goto .tm_err
            end
            r0 = 0
            goto .tm_ret

        .tm_go:
            // Disambiguate GP `movi xN/wN, imm` from native AArch64 NEON `movi vN.T/dN, imm`
            t0 = mem64[s_mc + MCX_KIND]
            if t0 == 3 then
                t1 = mem64[state + kyogre.ST_ARCH]
                if t1 == kyogre.ARCH_AARCH64 then
                    t0 = mem64[s_args + MA_POS_PTR]
                    a1 = mem64[t0]
                    a1 += 1
                    t1 = mem64[s_args + MA_NTOKS]
                    if a1 <s t1 then
                        a0 = mem64[s_args + MA_TOKS]
                        invoke lexer.tok_ptr
                        t0 = mem64[r0 + kyogre.TK_KIND]
                        if t0 == kyogre.TOK_IDENT then
                            a0 = mem64[r0 + kyogre.TK_TEXT]
                            invoke parse_mech_gp_reg
                            if r0 == 0 then
                                r0 = 0
                                goto .tm_ret
                            end
                        end
                    end
                end
            end

            // x86 requires 64-bit mode
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == 0 then
                t1 = mem64[s_args + MA_BITS]
                if t1 ~= 64 then
                    addr.near @a2, _tm_m_mech_64
                    goto .tm_err
                end
            end

            // Advance past keyword -> expect register ident
            t0 = mem64[s_args + MA_POS_PTR]
            a1 = mem64[t0]
            a1 += 1
            mem64[t0] = a1
            t1 = mem64[s_args + MA_NTOKS]
            if a1 >=s t1 then
                addr.near @a2, _tm_m_mech_reg
                goto .tm_err
            end
            a0 = mem64[s_args + MA_TOKS]
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                addr.near @a2, _tm_m_mech_reg
                goto .tm_err
            end
            a0 = mem64[r0 + kyogre.TK_TEXT]
            mem64[s_mc + MCX_REG_NAME] = a0
            invoke parse_mech_gp_reg
            if r0 == 0 then
                addr.near @a2, _tm_m_mech_reg
                goto .tm_err
            end
            mem64[s_mc + MCX_IS64] = a1
            mem64[s_mc + MCX_RNUM] = a2
            t0 = mem64[s_mc + MCX_KIND]
            if t0 == 1 then
                if a1 == 0 then
                    addr.near @a2, _tm_m_mech_reg
                    goto .tm_err
                end
            end

            // Expect ','
            t0 = mem64[s_args + MA_POS_PTR]
            a1 = mem64[t0]
            a1 += 1
            mem64[t0] = a1
            t1 = mem64[s_args + MA_NTOKS]
            if a1 >=s t1 then
                addr.near @a2, _tm_m_mech_syn
                goto .tm_err
            end
            a0 = mem64[s_args + MA_TOKS]
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_COMMA then
                addr.near @a2, _tm_m_mech_syn
                goto .tm_err
            end
            t0 = mem64[s_args + MA_POS_PTR]
            a1 = mem64[t0]
            a1 += 1
            mem64[t0] = a1

            // Optional '#' for movi
            t0 = mem64[s_mc + MCX_KIND]
            if t0 == 3 then
                t1 = mem64[s_args + MA_NTOKS]
                if a1 >=s t1 then
                    addr.near @a2, _tm_m_mech_syn
                    goto .tm_err
                end
                a0 = mem64[s_args + MA_TOKS]
                invoke lexer.tok_ptr
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_HASH then
                    t0 = mem64[s_args + MA_POS_PTR]
                    t1 = mem64[t0]
                    t1 += 1
                    mem64[t0] = t1
                end
            end

            // Scan expression token span to EOL
            t0 = mem64[s_args + MA_POS_PTR]
            s_est = mem64[t0]
            s_eend = s_est
            t1 = mem64[s_args + MA_NTOKS]
            while s_eend <s t1 do
                a0 = mem64[s_args + MA_TOKS]
                a1 = s_eend
                invoke lexer.tok_ptr
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_NEWLINE then
                    goto .tm_scan_d
                end
                if t0 == 0 then
                    goto .tm_scan_d
                end
                s_eend += 1
                t1 = mem64[s_args + MA_NTOKS]
            end
        .tm_scan_d:
            if s_eend == s_est then
                addr.near @a2, _tm_m_mech_syn
                goto .tm_err
            end
            mem64[s_mc + MCX_EXPR_START] = s_est
            mem64[s_mc + MCX_EXPR_END] = s_eend
            a0 = mem64[s_args + MA_TOKS]
            a1 = s_est
            a2 = s_eend
            a3 = mem64[s_mc + MCX_EXPR_BUF]
            a4 = 512
            invoke format_tok_span
            if r0 == 0 then
                addr.near @a2, _tm_m_mech_syn
                goto .tm_err
            end

            a0 = s_mc
            t0 = mem64[s_mc + MCX_KIND]
            if t0 == 3 then
                invoke mech_expand_movi
            else
                invoke mech_expand_addr_ldsym
            end
            r0 = 1
            goto .tm_ret

        .tm_err:
            a0 = mem64[s_args + MA_FILE]
            a1 = mem64[s_mc + MCX_LINE]
            invoke sys.diag_err
            a0 = mem64[s_args + MA_TOKS]
            a1 = mem64[s_args + MA_NTOKS]
            a2 = mem64[s_args + MA_POS_PTR]
            invoke core.skip_eol
            r0 = 1
        .tm_ret:
        end
        ret
    end

_tm_kw_addr:       byte "addr", 0
_tm_kw_ldsym:      byte "ldsym", 0
_tm_kw_movi:       byte "movi", 0
_tm_kw_call:       byte "call", 0
_tm_kw_tail:       byte "tail", 0
_tm_kw_vcall:      byte "vcall", 0
_tm_kw_systrap:    byte "sys_trap", 0
_tm_kw_using:      byte "using", 0
_tm_s_mov_eax:     byte "mov eax, ", 0
_tm_s_syscall:     byte "syscall", 0
_tm_s_mov_x8:      byte "mov x8, ", 0
_tm_s_svc0:        byte "svc 0", 0
_tm_s_call_qrel:   byte "call qword [rel ", 0
_tm_s_jmp_qrel:    byte "jmp qword [rel ", 0
_tm_s_call_qlbr:   byte "call qword [", 0
_tm_s_cm_qlbr:     byte ", qword [", 0
_tm_s_plus_lp:     byte " + (", 0
_tm_s_blr_x:       byte "blr x", 0
_tm_s_br_x:        byte "br x", 0
_tm_s_lea_sp:      byte "lea ", 0
_tm_s_mov_sp:      byte "mov ", 0
_tm_s_rip_l:       byte ", [rel ", 0
_tm_s_rbr:         byte "]", 0
_tm_s_adrp_x:      byte "adrp x", 0
_tm_s_add_x:       byte "add x", 0
_tm_s_ldr_x:       byte "ldr x", 0
_tm_s_ldr_w:       byte "ldr w", 0
_tm_s_mov_x:       byte "mov x", 0
_tm_s_mov_w:       byte "mov w", 0
_tm_s_movz_x:      byte "movz x", 0
_tm_s_movz_w:      byte "movz w", 0
_tm_s_movn_x:      byte "movn x", 0
_tm_s_movn_w:      byte "movn w", 0
_tm_s_movk_x:      byte "movk x", 0
_tm_s_movk_w:      byte "movk w", 0
_tm_s_cm_sp:       byte ", ", 0
_tm_s_cm_x:        byte ", x", 0
_tm_s_cm_lp:       byte ", (", 0
_tm_s_cm_lplp:     byte ", ((", 0
_tm_s_cm_lbr_x:    byte ", [x", 0
_tm_s_cm_page:     byte ", page(", 0
_tm_s_cm_lo12:     byte ", lo12(", 0
_tm_s_cm_lsl:      byte ", lsl ", 0
_tm_s_rp:          byte ")", 0
_tm_s_rp_rb:       byte ")]", 0
_tm_s_and_fff:     byte ") & 0xFFF", 0
_tm_s_and_fff_rb:  byte ") & 0xFFF]", 0
_tm_s_and_ffff:    byte ") & 0xFFFF", 0
_tm_s_shr_sp:      byte ") >> ", 0
_tm_s_and_ffff_lsl: byte ") & 0xFFFF, lsl ", 0
_tm_m_mech_64:     byte "addr/ldsym/movi requires 64-bit mode on x86", 0
_tm_m_mech_reg:    byte "invalid destination register in addr/ldsym/movi", 0
_tm_m_mech_syn:    byte "malformed addr/ldsym/movi statement", 0

mech_op_dot:    byte ".", 0
mech_op_dol:    byte "$", 0
mech_op_lp:     byte "(", 0
mech_op_rp:     byte ")", 0
mech_op_plus:   byte "+", 0
mech_op_minus:  byte "-", 0
mech_op_star:   byte "*", 0
mech_op_tilde:  byte "~", 0
mech_op_amp:    byte "&", 0
mech_op_caret:  byte "^", 0
mech_op_pipe:   byte "|", 0
mech_op_shl:    byte "<<", 0
mech_op_shr:    byte ">>", 0

mech_xr_rax: byte "rax",0
mech_xr_rcx: byte "rcx",0
mech_xr_rdx: byte "rdx",0
mech_xr_rbx: byte "rbx",0
mech_xr_rsp: byte "rsp",0
mech_xr_rbp: byte "rbp",0
mech_xr_rsi: byte "rsi",0
mech_xr_rdi: byte "rdi",0
mech_xr_r8:  byte "r8",0
mech_xr_r9:  byte "r9",0
mech_xr_r10: byte "r10",0
mech_xr_r11: byte "r11",0
mech_xr_r12: byte "r12",0
mech_xr_r13: byte "r13",0
mech_xr_r14: byte "r14",0
mech_xr_r15: byte "r15",0
mech_xr_eax: byte "eax",0
mech_xr_ecx: byte "ecx",0
mech_xr_edx: byte "edx",0
mech_xr_ebx: byte "ebx",0
mech_xr_esp: byte "esp",0
mech_xr_ebp: byte "ebp",0
mech_xr_rsi_e: byte "esi",0
mech_xr_rdi_e: byte "edi",0
mech_xr_r8d: byte "r8d",0
mech_xr_r9d: byte "r9d",0
mech_xr_r10d: byte "r10d",0
mech_xr_r11d: byte "r11d",0
mech_xr_r12d: byte "r12d",0
mech_xr_r13d: byte "r13d",0
mech_xr_r14d: byte "r14d",0
mech_xr_r15d: byte "r15d",0
align 8
mech_x64_r64_tbl:
    qword mech_xr_rax,mech_xr_rcx,mech_xr_rdx,mech_xr_rbx,mech_xr_rsp,mech_xr_rbp,mech_xr_rsi,mech_xr_rdi
    qword mech_xr_r8,mech_xr_r9,mech_xr_r10,mech_xr_r11,mech_xr_r12,mech_xr_r13,mech_xr_r14,mech_xr_r15
mech_x64_r32_tbl:
    qword mech_xr_eax,mech_xr_ecx,mech_xr_edx,mech_xr_ebx,mech_xr_esp,mech_xr_ebp,mech_xr_rsi_e,mech_xr_rdi_e
    qword mech_xr_r8d,mech_xr_r9d,mech_xr_r10d,mech_xr_r11d,mech_xr_r12d,mech_xr_r13d,mech_xr_r14d,mech_xr_r15d
