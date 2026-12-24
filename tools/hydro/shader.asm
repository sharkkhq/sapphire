// tools/hydro/shader.asm — Hydro First-Class GPU Compute Shader Sema, Vreg Allocation & Lowering
// Pure portable Sapphire assembly (do portable, frame, contract; never uses abi.s5).
// Lowers `shader compute ... end` and `[lbl:] emit <name> as <target>` directly to Sapphire shader IR assembly.

// Canonical Bifrost stage/binding/access/shape encodings for the emitted reflection constants.
import "std/bifrost/types.asm" as bt

// ---- Internal Context Structs (stack-allocated, 0 global state) ----

struct ShSemaCtx, layout=c
	next_local:     u64
	max_temps:      u64
	cur_temp_base:  u64
	inline_depth:   u64
	stmt_idx:       u64
	num_loc_syms:   u64
	cap_loc_syms:   u64
	loc_syms_ptr:   u64
	bary_used_mask: u64
	has_vary_in:    u64
	vary_in_bp:     u64
	stage:          u64
	has_shared:     u64
	in_helper:      u64
	helper_ret_tid: u64
	cur_mod_sym:    u64
	binds_head:     u64
	active_fn_syms: u32[16]
end

SH_INTR_NONE        = 0
SH_INTR_FSAT        = 1
SH_INTR_MIN_U32     = 2
SH_INTR_MAX_U32     = 3
SH_INTR_MIN_S32     = 4
SH_INTR_MAX_S32     = 5
SH_INTR_SHR_S32     = 6
SH_INTR_UNPACK_U4X8 = 7
SH_INTR_BFE_U32     = 8
SH_INTR_PACK_U4X8   = 9
SH_INTR_SAMPLE2D    = 10
SH_INTR_BARY        = 11
SH_INTR_BARY_LAST   = 12
SH_INTR_DDX         = 13
SH_INTR_DDY         = 14
SH_INTR_VEC_CTOR    = 15
SH_INTR_FABS        = 16
SH_INTR_FSQRT       = 17
SH_INTR_FRSQ        = 18
SH_INTR_FRCP        = 19
SH_INTR_FFLOOR      = 20
SH_INTR_FFRACT      = 21
SH_INTR_FSIN        = 22
SH_INTR_FCOS        = 23
SH_INTR_FSIN_TURN   = 24
SH_INTR_FCOS_TURN   = 25
SH_INTR_FEXP2       = 26
SH_INTR_FLOG2       = 27
SH_INTR_F16_LO      = 28
SH_INTR_F16_HI      = 29
SH_INTR_PACK_F16    = 30
SH_INTR_MIN         = 31
SH_INTR_MAX         = 32
SH_INTR_CLAMP       = 33
SH_INTR_FMA         = 34
SH_INTR_FNMA        = 35
SH_INTR_MIX         = 36
SH_INTR_SELECT      = 37
SH_INTR_DOT         = 38
SH_INTR_LENGTH      = 39
SH_INTR_CROSS       = 40
SH_INTR_NORMALIZE   = 41
SH_INTR_LOAD_SH32   = 42
SH_INTR_ATOM_ADD32  = 43
SH_INTR_ATOM_ADDF32 = 44
SH_INTR_ATOM_CAS32  = 45
SH_INTR_LOAD32_BDA  = 46
SH_INTR_LOAD16      = 47
SH_INTR_LOAD16_BDA  = 48

SH_STMT_BARRIER     = 1
SH_STMT_DISCARD     = 2
SH_STMT_EXP_PID     = 3
SH_STMT_STORE_SH32  = 4
SH_STMT_STORE32_BDA = 5
SH_STMT_STORE16     = 6
SH_STMT_IMAGE_STORE = 7

// Texture-binding usage bits (AstNode.flags of a SHB_TEXTURE binding; buffers use SHB_READONLY|SHB_WRITEONLY).
SHB_FLG_IMG         = 4   // written by image_store() -> storage image binding
SHB_FLG_SMP         = 8   // read by sample2d() -> sampled texture binding

struct ShInlineBind, layout=c
    name_ptr: u64
    name_len: u64
    vreg:     u64
    type_id:  u64
end
assert ShInlineBind.SIZE == 32

struct ShEmitCtx, layout=c
	num_locals:     u64
	inl_cnt:        u64
	inl_cap:        u64
	inl_frame_base: u64
	binds_ptr:      u64
	inl_ret_vreg:   u64
	in_inline:      u64
	inl_tbase:      u64
	inl_ret_done:   u64
	inl_ret_lanes:  u64
end

// ---- Contracts ----

contract is_shader_scalar
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract concretize_type
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract unify_types
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract sh_vec_elem_type
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract sh_make_vec_type
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract unify_binop_types
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

contract tk_asg_to_op
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract is_valid_mrt_fmt
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, flags
    stack_max 64
    stack_net 0
end

contract emit_scalar_binop_regs
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 640
    stack_net 0
end

contract block_has_early_ret
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
    stack_net 0
end

contract try_static_vreg
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_net 0
end

contract emit_poly_math_lane
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 640
    stack_net 0
end

contract resolve_uniform_access
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.t0, abi.t1, flags
    stack_net 0
end

contract out_uniform_slot
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

contract emit_buf_stride_off
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 640
    stack_net 0
end

contract is_shader_meta_field
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, flags
    stack_max 64
    stack_net 0
end

contract shader_field_eq
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

contract shader_reflect_value
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 640
    stack_net 0
end

contract record_temps
    inputs    abi.arg0, abi.arg1
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract is_sys_base
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, flags
    stack_max 64
    stack_net 0
end

contract is_sys_comp
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

contract is_valid_target
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, flags
    stack_max 64
    stack_net 0
end

contract lookup_sh_intrinsic
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, flags
	stack_max 96
	stack_net 0
end

contract _lookup_mod_helper
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, abi.ret1, abi.lr, flags
	stack_max 96
	stack_net 0
end

contract lookup_sh_semantic
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, flags
    stack_max 64
    stack_net 0
end

contract sh_type_lanes
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

contract parse_sh_swizzle
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

contract emit_vec_expr
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract out_vreg
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

contract out_indent
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

contract out_cmp_op
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

contract out_cf_type
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

contract emit_reflect_head
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

contract lookup_inline
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract push_loc_sym
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 320
	stack_net 0
end

contract push_inline_bind
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 352
	stack_net 0
end

contract resolve_buf_access
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.t0, abi.t1, flags
	stack_net 0
end

contract is_float_lit_bits
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, abi.t1, flags
	stack_max 128
	stack_net 0
end

contract try_const_imm
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.t0, abi.t1, flags
	stack_max 128
	stack_net 0
end

contract check_header
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract check_emit
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract check_expr
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_net 0
end

contract check_stmt
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract check_block
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract check_body
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract emit_expr
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract emit_stmt
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract emit_block
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract emit_decl
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract emit_artifact
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

// ---- String Constants ----

s_global_id:   byte "global_id", 0
s_local_id:    byte "local_id", 0
s_wg_id:       byte "wg_id", 0
s_barrier:     byte "barrier", 0

s_tgt_adreno:  byte "adreno_a7xx", 0
s_tgt_rdna2:   byte "amd_rdna2", 0
s_tgt_rdna3:   byte "amd_rdna3", 0
s_tgt_spirv:   byte "spirv10", 0
s_tgt_ir:      byte "shader_ir", 0
s_tgt_msl:     byte "apple_msl", 0
s_tgt_xe:      byte "intel_xe", 0
s_tgt_gen9:    byte "intel_gen9", 0
s_tgt_gen12:   byte "intel_gen12", 0
s_tgt_xe2:     byte "intel_xe2", 0
s_tgt_nv80:    byte "nvidia_sm80", 0
s_tgt_nv30:    byte "nvidia_sm30", 0
s_tgt_nv35:    byte "nvidia_sm35", 0
s_tgt_nv50:    byte "nvidia_sm50", 0
s_gpu_target:  byte "gpu.target", 0
s_intr_fsat:   byte "fsat", 0
s_intr_minu:   byte "min_u32", 0
s_intr_maxu:   byte "max_u32", 0
s_intr_mins:   byte "min_s32", 0
s_intr_maxs:   byte "max_s32", 0
s_intr_shrs:   byte "shr_s32", 0
s_intr_unp4:   byte "unpack_unorm4x8", 0
s_intr_bfe:    byte "bfe_u32", 0
s_intr_pk4:    byte "pack_unorm4x8", 0
s_intr_samp2d: byte "sample2d", 0
s_intr_bary:   byte "bary", 0
s_intr_bary_l: byte "bary_last", 0
s_intr_ddx:    byte "ddx", 0
s_intr_ddy:    byte "ddy", 0
s_intr_abs:    byte "abs", 0
s_intr_fabs:   byte "fabs", 0
s_intr_sqrt:   byte "sqrt", 0
s_intr_fsqrt:  byte "fsqrt", 0
s_intr_rsqrt:  byte "rsqrt", 0
s_intr_frsq:   byte "frsq", 0
s_intr_rcp:    byte "rcp", 0
s_intr_frcp:   byte "frcp", 0
s_intr_floor:  byte "floor", 0
s_intr_ffloor: byte "ffloor", 0
s_intr_fract:  byte "fract", 0
s_intr_ffract: byte "ffract", 0
s_intr_sin:    byte "sin", 0
s_intr_fsin:   byte "fsin", 0
s_intr_cos:    byte "cos", 0
s_intr_fcos:   byte "fcos", 0
s_intr_sint:   byte "sin_turn", 0
s_intr_fsint:  byte "fsin_turn", 0
s_intr_cost:   byte "cos_turn", 0
s_intr_fcost:  byte "fcos_turn", 0
s_intr_exp2:   byte "exp2", 0
s_intr_fexp2:  byte "fexp2", 0
s_intr_log2:   byte "log2", 0
s_intr_flog2:  byte "flog2", 0
s_intr_sat:    byte "saturate", 0
s_intr_f16lo:  byte "f16_lo", 0
s_intr_f16hi:  byte "f16_hi", 0
s_intr_pkf16:  byte "pack_f16", 0
s_intr_min:    byte "min", 0
s_intr_max:    byte "max", 0
s_intr_fmin:   byte "fmin", 0
s_intr_fmax:   byte "fmax", 0
s_intr_clamp:  byte "clamp", 0
s_intr_fma:    byte "fma", 0
s_intr_fnma:   byte "fnma", 0
s_intr_mix:    byte "mix", 0
s_intr_lerp:   byte "lerp", 0
s_intr_select: byte "select", 0
s_intr_sel:    byte "sel", 0
s_intr_dot:    byte "dot", 0
s_intr_length: byte "length", 0
s_intr_cross:  byte "cross", 0
s_intr_norm:   byte "normalize", 0
s_intr_ldsh32: byte "load_shared32", 0
s_intr_stsh32: byte "store_shared32", 0
s_intr_aadd32: byte "atomic_add32", 0
s_intr_aaddf:  byte "atomic_add_f32", 0
s_intr_acas32: byte "atomic_cas32", 0
s_intr_ldbda:  byte "load32_bda", 0
s_intr_stbda:  byte "store32_bda", 0
s_intr_ld16:   byte "load16", 0
s_intr_ld16b:  byte "load16_bda", 0
s_intr_st16:   byte "store16", 0
s_intr_imgst:  byte "image_store", 0
s_stmt_disc:   byte "discard", 0
s_stmt_epid:   byte "export_prim_id", 0
s_disc_ln:     byte "discard\n", 0
s_epid_ln:     byte "export_prim_id\n", 0
s_ldsh32_sp:   byte "load_shared32 [", 0
s_stsh32_sp:   byte "store_shared32 [", 0
s_ldbda_sp:    byte "load32_bda ", 0
s_stbda_sp:    byte "store32_bda ", 0
s_ld16_sp:     byte "load16 ", 0
s_ld16b_sp:    byte "load16_bda ", 0
s_st16_sp:     byte "store16 ", 0
s_imgst_sp:    byte "image_store ", 0
s_imgst4_sp:   byte "image_store4 ", 0
s_aadd32_sp:   byte "atomic_add32 ", 0
s_aaddf_sp:    byte "atomic_add_f32 ", 0
s_acas32_sp:   byte "atomic_cas32 ", 0
s_tgt_dxil:    byte "dxil", 0
s_tgt_cpu:     byte "cpu", 0
s_tgt_cpu_sse: byte "cpu_x64_sse2", 0
s_tgt_cpu_avx: byte "cpu_x64_avx2", 0
s_tgt_cpu_neo: byte "cpu_a64_neon", 0
s_mf_size:     byte "SIZE", 0
s_mf_ilen:     byte "INSTRLEN", 0
s_mf_fregs:    byte "FULLREGS", 0
s_mf_cv4:      byte "CONSTVEC4S", 0
s_mf_bcb:      byte "BUF_CBASE", 0
s_mf_ucb:      byte "USER_CBASE", 0
s_mf_opc:      byte "OP_COUNT", 0
s_mf_nbuf:     byte "NUM_BUFS", 0
s_mf_lx:       byte "LOCAL_X", 0
s_mf_ly:       byte "LOCAL_Y", 0
s_mf_lz:       byte "LOCAL_Z", 0
s_mf_bstack:   byte "BRANCHSTACK", 0

s_sem_in_pos:  byte "in_pos", 0
s_sem_in_col:  byte "in_col", 0
s_sem_in_uv:   byte "in_uv", 0
s_sem_inst_id: byte "instance_id", 0
s_sem_prim_id: byte "prim_id", 0
s_sem_vary:    byte "varyings", 0
s_sem_clip:    byte "clip_pos", 0
s_sem_mrt0:    byte "mrt0", 0
s_sem_mrt1:    byte "mrt1", 0
s_sem_mrt2:    byte "mrt2", 0
s_sem_mrt3:    byte "mrt3", 0

s_sh_hdr:      byte "shader compute ", 0
s_sh_vs_hdr:   byte "shader vertex ", 0
s_sh_fs_hdr:   byte "shader fragment ", 0
s_sh_tex:      byte "    texture ", 0
s_sh_mrt:      byte "    mrt ", 0
s_sh_bary_p:   byte "bary(", 0
s_sh_baryl_p:  byte "bary_last(", 0
s_sh_ddx_p:    byte "ddx(", 0
s_sh_ddy_p:    byte "ddy(", 0
s_sh_samp_eq:  byte ") = sample2d(", 0
s_sh_f32_zero: byte "0.0\n", 0
s_sh_f32_one:  byte "1.0\n", 0
s_sh_xyzw:     byte "xyzw", 0
s_sh_loc:      byte ", local=(", 0
s_sh_comma:    byte ", ", 0
s_sh_shared:   byte ", shared=", 0
s_sh_buf:      byte "    buffer ", 0
s_sh_uni:      byte "    uniform ", 0
s_sh_at:       byte " @ ", 0
s_sh_end_op:   byte "    end_shader\nend\n\n", 0
s_rf_slot:     byte "_SLOT", 0
s_rf_base:     byte "_BASE", 0
s_rf_words:    byte "_WORDS", 0
s_rf_end:      byte "_END", 0
s_rf_kind:     byte "_KIND", 0
s_rf_access:   byte "_ACCESS", 0
s_rf_shape:    byte "_SHAPE", 0
s_rf_stage:    byte "_STAGE", 0
s_rf_nbind:    byte "_NUM_BINDINGS", 0
s_rf_nbuf:     byte "_NUM_BUFS", 0
s_rf_ntex:     byte "_NUM_TEXS", 0
s_rf_nuni:     byte "_NUM_UNIFORMS", 0
s_rf_uwords:   byte "_UNIFORM_WORDS", 0
s_emit_ind:    byte "    emit ", 0
s_emit_bare:   byte "emit ", 0
s_sp_as_sp:    byte " as ", 0
s_eq_sp:       byte " = ", 0
s_sp_plus_sp:  byte " + ", 0
s_sp_sub_sp:   byte " - ", 0
s_sp_mul_sp:   byte " * ", 0
s_sp_and_sp:   byte " & ", 0
s_sp_or_sp:    byte " | ", 0
s_sp_xor_sp:   byte " ^ ", 0
s_sp_shl_sp:   byte " << ", 0
s_sp_shr_sp:   byte " >> ", 0
s_fadd:        byte "fadd(", 0
s_fsub:        byte "fsub(", 0
s_fmul:        byte "fmul(", 0
s_frcp:        byte "frcp(", 0
s_fneg:        byte "fneg(", 0
s_mrt_rgba:    byte "rgba", 0
s_mrt_r32u:    byte "r32u", 0
s_mrt_rgba32f: byte "rgba32f", 0
s_one_nl:      byte "1\n", 0
s_u32_to_f32:  byte "u32_to_f32(", 0
s_s32_to_f32:  byte "s32_to_f32(", 0
s_f32_to_u32:  byte "f32_to_u32(", 0
s_f32_to_s32:  byte "f32_to_s32(", 0
s_load32:      byte "load32 ", 0
s_store32:     byte "store32 ", 0
s_rb_comma:    byte "], ", 0
s_barrier_ln:  byte "barrier\n", 0
s_if_sp:       byte "if ", 0
s_while_sp:    byte "while ", 0
s_sp_then:     byte " then\n", 0
s_sp_do:       byte " do\n", 0
s_else_ln:     byte "else\n", 0
s_end_ln:      byte "end\n", 0
s_ty_u32:      byte "u32", 0
s_ty_s32:      byte "s32", 0
s_ty_f32:      byte "f32", 0
s_cmp_lt:      byte " < ", 0
s_cmp_le:      byte " <= ", 0
s_cmp_gt:      byte " > ", 0
s_cmp_ge:      byte " >= ", 0
s_cmp_eq:      byte " == ", 0
s_cmp_ne:      byte " != ", 0
s_zero_nl:     byte "0\n", 0
s_allones_nl:  byte "4294967295\n", 0
s_shl2_nl:     byte " << 2\n", 0
s_cmp_sp:      byte "cmp ", 0

m_bad_local_dim: byte "shader local workgroup dimensions must be 1..1024 (product <= 1024)", 0
m_bad_max_vregs: byte "shader max_vregs must be 1..128", 0
m_bad_shared:    byte "shader shared size must be a 4-byte aligned value <= 32768", 0
m_bad_sh_ty:     byte "shader type must be u32, i32, or f32", 0
m_bad_uni_slot:  byte "shader uniform slot must be 0..63", 0
m_bad_buf_slot:  byte "shader buffer slot must be 0..3", 0
m_bad_tex_slot:  byte "shader texture slot must be 0..15", 0
m_unk_shader:    byte "unknown shader", 0
m_unk_sh_tgt:    byte "unknown shader target", 0
m_dup_sh_bind:   byte "duplicate shader binding name", 0
m_vreg_budget:   byte "shader exceeds max_vregs budget", 0
m_vreg_limit:    byte "shader exceeds 128 virtual register limit", 0
m_ro_write:      byte "cannot write to readonly shader buffer", 0
m_wo_read:       byte "cannot read from writeonly shader buffer", 0
m_buf_noindex:   byte "shader buffer must be indexed with buf[idx]", 0
m_bad_sys_id:    byte "unknown shader field or system ID", 0
m_bad_sh_expr:   byte "unsupported expression in shader", 0
m_bad_sh_stmt:   byte "unsupported statement in shader", 0
m_bad_sh_shift:  byte "shader shift count must be a constant 0..31", 0
m_bad_sh_cond:   byte "shader if/while condition must be a comparison (a <cmp> b)", 0
m_bad_sh_call:   byte "shader call target must be barrier() or a scalar helper function", 0
m_sh_rec_call:   byte "recursive or too-deep helper call in shader", 0
m_bad_sample_tex: byte "sample2d() first argument must be a declared texture binding", 0
m_bad_image_tex:  byte "image_store() first argument must be a declared texture binding", 0
m_vary_limit:    byte "@ varyings struct exceeds maximum of 16 float lanes", 0
m_dup_vary:      byte "duplicate @ varyings input in shader", 0
m_bary_conflict: byte "cannot call explicit bary() when @ varyings input is declared", 0
m_bad_mrt_fmt:   byte "shader mrt format must be rgba, r32u, or rgba32f", 0
m_bad_sh_stage:  byte "shader binding or semantic is invalid for this shader stage", 0
m_bad_swz_lhs:   byte "invalid swizzle write-mask (cannot assign to 0, 1, or duplicate lanes)", 0
m_bad_vec_ctor:  byte "vector constructor lane count or element type mismatch", 0
m_bad_bary_slot: byte "bary() slot must be a constant 0..15", 0
m_bad_lane:      byte "unpack_unorm4x8 lane must be a constant 0..3", 0
m_bad_bfe:       byte "bfe_u32 offset and width must be constants 0..31", 0
m_dup_sh_slot:   byte "duplicate shader binding slot", 0

align 4

// ---- Small Pure Helpers ----

is_shader_scalar:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        if a0 == defs.TY_ID_U32 then
            r0 = 1
            ret
        end
        if a0 == defs.TY_ID_I32 then
            r0 = 1
            ret
        end
        if a0 == defs.TY_ID_F32 then
            r0 = 1
            ret
        end
        r0 = 0
        ret
    end

concretize_type:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        if a0 == defs.TY_ID_UNTYPED_INT then
            r0 = defs.TY_ID_U32
            ret
        end
        if a0 == defs.TY_ID_UNTYPED_FLOAT then
            r0 = defs.TY_ID_F32
            ret
        end
        r0 := a0
        ret
    end

// unify_types(t1: arg0, t2: arg1) -> tid: ret0 (0 on mismatch)
unify_types:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        if a0 == 0 then
            r0 = 0
            ret
        end
        if a1 == 0 then
            r0 = 0
            ret
        end
        if a0 == a1 then
            r0 := a0
            ret
        end
        if a0 == defs.TY_ID_UNTYPED_INT then
            if a1 == defs.TY_ID_U32 then
                r0 = defs.TY_ID_U32
                ret
            end
            if a1 == defs.TY_ID_I32 then
                r0 = defs.TY_ID_I32
                ret
            end
            r0 = 0
            ret
        end
        if a1 == defs.TY_ID_UNTYPED_INT then
            if a0 == defs.TY_ID_U32 then
                r0 = defs.TY_ID_U32
                ret
            end
            if a0 == defs.TY_ID_I32 then
                r0 = defs.TY_ID_I32
                ret
            end
            r0 = 0
            ret
        end
        if a0 == defs.TY_ID_UNTYPED_FLOAT then
            if a1 == defs.TY_ID_F32 then
                r0 = defs.TY_ID_F32
                ret
            end
            r0 = 0
            ret
        end
        if a1 == defs.TY_ID_UNTYPED_FLOAT then
            if a0 == defs.TY_ID_F32 then
                r0 = defs.TY_ID_F32
                ret
            end
            r0 = 0
            ret
        end
        r0 = 0
        ret
    end

// sh_vec_elem_type(tid: arg0) -> elem_tid (TY_ID_F32/I32/U32) or 0 if not a vector
sh_vec_elem_type:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        if a0 >=u defs.TY_ID_F32X2 then
            if a0 <=u defs.TY_ID_F32X4 then
                r0 = defs.TY_ID_F32
                ret
            end
        end
        if a0 >=u defs.TY_ID_I32X2 then
            if a0 <=u defs.TY_ID_I32X4 then
                r0 = defs.TY_ID_I32
                ret
            end
        end
        if a0 >=u defs.TY_ID_U32X2 then
            if a0 <=u defs.TY_ID_U32X4 then
                r0 = defs.TY_ID_U32
                ret
            end
        end
        r0 = 0
        ret
    end

// sh_make_vec_type(elem_tid: arg0, lanes: arg1) -> tid: ret0 (0 on invalid)
sh_make_vec_type:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        if a1 == 1 then
            r0 := a0
            ret
        end
        if a1 <u 2 then
            r0 = 0
            ret
        end
        if a1 >u 4 then
            r0 = 0
            ret
        end
        if a0 == defs.TY_ID_F32 then
            r0 = defs.TY_ID_F32X2
            r0 += a1
            r0 -= 2
            ret
        end
        if a0 == defs.TY_ID_I32 then
            r0 = defs.TY_ID_I32X2
            r0 += a1
            r0 -= 2
            ret
        end
        if a0 == defs.TY_ID_U32 then
            r0 = defs.TY_ID_U32X2
            r0 += a1
            r0 -= 2
            ret
        end
        r0 = 0
        ret
    end

// unify_binop_types(lt: arg0, rt: arg1) -> res_tid: ret0 (handles scalar+scalar, vec+vec, vec+scalar, scalar+vec)
unify_binop_types:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_l @ abi.s0, s_r @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_l := a0
            s_r := a1
            invoke unify_types
            if r0 ~= 0 then
                goto .ret
            end
            // vec + scalar broadcast
            a0 := s_l
            invoke sh_vec_elem_type
            if r0 ~= 0 then
                a0 := r0
                a1 := s_r
                invoke unify_types
                if r0 ~= 0 then
                    r0 := s_l
                    goto .ret
                end
            end
            // scalar + vec broadcast
            a0 := s_r
            invoke sh_vec_elem_type
            if r0 ~= 0 then
                a1 := r0
                a0 := s_l
                invoke unify_types
                if r0 ~= 0 then
                    r0 := s_r
                    goto .ret
                end
            end
            r0 = 0
        .ret:
        end
        ret
    end

// tk_asg_to_op(tk: arg0) -> OP_*: ret0
tk_asg_to_op:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        if a0 == defs.TK_PLUS_EQ then
            r0 = defs.OP_ADD
            ret
        end
        if a0 == defs.TK_MINUS_EQ then
            r0 = defs.OP_SUB
            ret
        end
        if a0 == defs.TK_STAR_EQ then
            r0 = defs.OP_MUL
            ret
        end
        if a0 == defs.TK_SLASH_EQ then
            r0 = defs.OP_DIV
            ret
        end
        if a0 == defs.TK_AMP_EQ then
            r0 = defs.OP_BITAND
            ret
        end
        if a0 == defs.TK_PIPE_EQ then
            r0 = defs.OP_BITOR
            ret
        end
        if a0 == defs.TK_CARET_EQ then
            r0 = defs.OP_BITXOR
            ret
        end
        r0 = defs.OP_NONE
        ret
    end

// is_valid_mrt_fmt(ptr: arg0, len: arg1) -> bool: ret0
is_valid_mrt_fmt:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_p @ abi.s0, s_l @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_p := a0
            s_l := a1
            addr.near @a2, s_mrt_rgba
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_mrt_r32u
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_mrt_rgba32f
            invoke sys.streq_cstr
        .ret:
        end
        ret
    end

// emit_scalar_binop_regs(packed: arg0 = op | (elem_tid<<16) | (tmp_v<<32), dst: arg1, lhs_v: arg2, rhs_v: arg3, ind: arg4, state)
emit_scalar_binop_regs:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        let s_op @ abi.s0, s_dst @ abi.s1, s_lhs @ abi.s2, s_rhs @ abi.s3, s_ind @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ety: u64, tv: u64), align 16
            s_op := a0
            s_op &= 0xFFFF
            t0 := a0
            t0 >>= 16
            t0 &= 0xFFFF
            mem64[stack + frame.ety] = t0
            t1 := a0
            t1 >>= 32
            mem64[stack + frame.tv] = t1
            s_dst := a1
            s_lhs := a2
            s_rhs := a3
            s_ind := a4

            t0 = mem64[stack + frame.ety]
            if t0 == defs.TY_ID_F32 then
                goto .do_fp
            end
            if t0 == defs.TY_ID_UNTYPED_FLOAT then
                goto .do_fp
            end

            // Integer ALU: vDst = vLhs <op> vRhs
            a0 := s_ind
            invoke out_indent
            a0 := s_dst
            invoke out_vreg
            addr.near @a0, s_eq_sp
            invoke sys.out_cstr
            a0 := s_lhs
            invoke out_vreg
            if s_op == defs.OP_ADD then
                addr.near @a0, s_sp_plus_sp
            elseif s_op == defs.OP_SUB then
                addr.near @a0, s_sp_sub_sp
            elseif s_op == defs.OP_MUL then
                addr.near @a0, s_sp_mul_sp
            elseif s_op == defs.OP_BITAND then
                addr.near @a0, s_sp_and_sp
            elseif s_op == defs.OP_BITOR then
                addr.near @a0, s_sp_or_sp
            else
                addr.near @a0, s_sp_xor_sp
            end
            invoke sys.out_cstr
            a0 := s_rhs
            invoke out_vreg
            invoke sys.out_nl
            goto .ret

        .do_fp:
            if s_op == defs.OP_DIV then
                // vTmp = frcp(vRhs); vDst = fmul(vLhs, vTmp)
                a0 := s_ind
                invoke out_indent
                a0 = mem64[stack + frame.tv]
                invoke out_vreg
                addr.near @a0, s_eq_sp
                invoke sys.out_cstr
                addr.near @a0, s_frcp
                invoke sys.out_cstr
                a0 := s_rhs
                invoke out_vreg
                a0 = 41 // ')'
                invoke sys.out_ch
                invoke sys.out_nl
                s_rhs = mem64[stack + frame.tv]
                s_op = defs.OP_MUL
            end
            a0 := s_ind
            invoke out_indent
            a0 := s_dst
            invoke out_vreg
            addr.near @a0, s_eq_sp
            invoke sys.out_cstr
            if s_op == defs.OP_ADD then
                addr.near @a0, s_fadd
            elseif s_op == defs.OP_SUB then
                addr.near @a0, s_fsub
            else
                addr.near @a0, s_fmul
            end
            invoke sys.out_cstr
            a0 := s_lhs
            invoke out_vreg
            addr.near @a0, s_sh_comma
            invoke sys.out_cstr
            a0 := s_rhs
            invoke out_vreg
            a0 = 41 // ')'
            invoke sys.out_ch
            invoke sys.out_nl
        .ret:
        end
        ret
    end

// block_has_early_ret(blk_nid: arg0, nested: arg1, state) -> bool: ret0
// Returns 1 if blk_nid contains an NK_RETURN inside nested CF or non-tail position
block_has_early_ret:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_cur @ abi.s0, s_nest @ abi.s1, s_np @ abi.s2, s_el @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            if a0 == 0 then
                r0 = 0
                goto .ret
            end
            s_nest := a1
            invoke parser.node_ptr
            s_cur:32 = mem32[r0 + defs.AstNode.a]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_np := r0
                t0:32 = mem32[s_np + defs.AstNode.kind]
                t1:32 = mem32[s_np + defs.AstNode.next]
                if t0 == defs.NK_RETURN then
                    if s_nest ~= 0 then
                        r0 = 1
                        goto .ret
                    end
                    if t1 ~= 0 then
                        r0 = 1
                        goto .ret
                    end
                elseif t0 == defs.NK_IF then
                    s_el := s_np
                    .if_chk:
                    a0:32 = mem32[s_el + defs.AstNode.b]
                    a1 = 1
                    invoke block_has_early_ret
                    if r0 ~= 0 then
                        goto .ret
                    end
                    a0:32 = mem32[s_el + defs.AstNode.c]
                    if a0 ~= 0 then
                        invoke parser.node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.kind]
                        if t0 == defs.NK_IF then
                            s_el := r0
                            goto .if_chk
                        end
                        a0:32 = mem32[s_el + defs.AstNode.c]
                        a1 = 1
                        invoke block_has_early_ret
                        if r0 ~= 0 then
                            goto .ret
                        end
                    end
                elseif t0 == defs.NK_WHILE then
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    a1 = 1
                    invoke block_has_early_ret
                    if r0 ~= 0 then
                        goto .ret
                    end
                elseif t0 == defs.NK_FOR_RANGE then
                    a0:32 = mem32[s_np + defs.AstNode.c]
                    a1 = 1
                    invoke block_has_early_ret
                    if r0 ~= 0 then
                        goto .ret
                    end
                elseif t0 == defs.NK_CONST_IF then
                    s_el := s_np
                    .cif_chk:
                    t0 = mem64[s_el + defs.AstNode.val]
                    if t0 == 1 then
                        a0:32 = mem32[s_el + defs.AstNode.b]
                        a1 := s_nest
                        t1:32 = mem32[s_np + defs.AstNode.next]
                        if t1 ~= 0 then
                            a1 = 1
                        end
                        invoke block_has_early_ret
                        if r0 ~= 0 then
                            goto .ret
                        end
                    elseif t0 == 2 then
                        a0:32 = mem32[s_el + defs.AstNode.c]
                        if a0 ~= 0 then
                            invoke parser.node_ptr
                            t0:32 = mem32[r0 + defs.AstNode.kind]
                            if t0 == defs.NK_CONST_IF then
                                s_el := r0
                                goto .cif_chk
                            end
                            a0:32 = mem32[s_el + defs.AstNode.c]
                            a1 := s_nest
                            t1:32 = mem32[s_np + defs.AstNode.next]
                            if t1 ~= 0 then
                                a1 = 1
                            end
                            invoke block_has_early_ret
                            if r0 ~= 0 then
                                goto .ret
                            end
                        end
                    end
                end
                s_cur:32 = mem32[s_np + defs.AstNode.next]
            end
            r0 = 0
        .ret:
        end
        ret
    end

// try_static_vreg(nid: arg0, ctx: arg1, state) -> (ok: ret0, vreg: ret1)
// Returns (1, vreg) if expr lives directly in contiguous static vregs (zero temps, zero side effects).
// ctx may be 0 during sema (skips inline lookup).
try_static_vreg:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_np @ abi.s0, s_ctx @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            if a0 == 0 then
                r0 = 0
                r1 = 0
                goto .ret
            end
            s_ctx := a1
            invoke parser.node_ptr
            s_np := r0
            t0:32 = mem32[s_np + defs.AstNode.kind]
            if t0 == defs.NK_IDENT then
                if s_ctx ~= 0 then
                    t1 = mem64[s_ctx + ShEmitCtx.in_inline]
                    if t1 ~= 0 then
                        a0 := s_ctx
                        a1 = mem64[s_np + defs.AstNode.ptr]
                        a2 = mem64[s_np + defs.AstNode.len]
                        invoke lookup_inline
                        if r0 ~= 0 then
                            goto .ret
                        end
                    end
                end
                a0:32 = mem32[s_np + defs.AstNode.d]
                if a0 == 0 then
                    r0 = 0
                    r1 = 0
                    goto .ret
                end
                invoke sema.sym_ptr
                t1:32 = mem32[r0 + defs.Sym.kind]
                if t1 == defs.SYMK_LOCAL then
                    r1:32 = mem32[r0 + defs.Sym.slot]
                    r0 = 1
                    goto .ret
                elseif t1 == defs.SYMK_SH_OUTPUT then
                    r1:32 = mem32[r0 + defs.Sym.slot]
                    r0 = 1
                    goto .ret
                elseif t1 == defs.SYMK_SH_INPUT then
                    t0:32 = mem32[r0 + defs.Sym.flags]
                    if t0 == defs.SHSEM_VARYINGS then
                        r1:32 = mem32[r0 + defs.Sym.slot]
                        r0 = 1
                        goto .ret
                    end
                end
                r0 = 0
                r1 = 0
                goto .ret
            elseif t0 == defs.NK_FIELD then
                t1:32 = mem32[s_np + defs.AstNode.op]
                if t1 == 3 then
                    // Struct field on static base
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 := s_ctx
                    invoke try_static_vreg
                    if r0 ~= 0 then
                        t0 = mem64[s_np + defs.AstNode.val]
                        r1 += t0
                        goto .ret
                    end
                elseif t1 == 2 then
                    // 1-lane swizzle (lane < 4) on static base
                    a0:32 = mem32[s_np + defs.AstNode.type_id]
                    invoke sh_type_lanes
                    if r0 == 1 then
                        t0 = mem64[s_np + defs.AstNode.val]
                        t0 &= 15
                        if t0 <u 4 then
                            a0:32 = mem32[s_np + defs.AstNode.a]
                            a1 := s_ctx
                            invoke try_static_vreg
                            if r0 ~= 0 then
                                t0 = mem64[s_np + defs.AstNode.val]
                                t0 &= 15
                                r1 += t0
                                goto .ret
                            end
                        end
                    end
                end
            elseif t0 == defs.NK_INDEX then
                t1:32 = mem32[s_np + defs.AstNode.op]
                if t1 == 4 then
                    // Const array index on static base
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 := s_ctx
                    invoke try_static_vreg
                    if r0 ~= 0 then
                        t0 = mem64[s_np + defs.AstNode.val]
                        r1 += t0
                        goto .ret
                    end
                end
            end
            r0 = 0
            r1 = 0
        .ret:
        end
        ret
    end

// emit_poly_math_lane(packed: arg0 = intr | (ety<<16) | (ind<<32) | (vtmp<<48), dst: arg1, vA: arg2, vB: arg3, vC: arg4, state)
// Emits 1 lane of any unary (1..29), binary (30..32), or ternary (33..37) shader math intrinsic!
emit_poly_math_lane:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        let s_intr @ abi.s0, s_dst @ abi.s1, s_a @ abi.s2, s_b @ abi.s3, s_c @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ety: u64, ind: u64, vtmp: u64, vmid: u64), align 16
            s_intr := a0
            s_intr &= 0xFFFF
            t0 := a0
            t0 >>= 16
            t0 &= 0xFFFF
            mem64[stack + frame.ety] = t0
            t1 := a0
            t1 >>= 32
            t1 &= 0xFFFF
            mem64[stack + frame.ind] = t1
            t1 := a0
            t1 >>= 48
            mem64[stack + frame.vtmp] = t1
            s_dst := a1
            s_a := a2
            s_b := a3
            s_c := a4

            // Compound 2-op intrinsics: CLAMP and MIX (C1 alias-safe via vmid = vtmp when s_dst aliases late input)
            if s_intr == SH_INTR_CLAMP then
                // vMid = max(vA, vB); vDst = min(vMid, vC)
                t0 := s_dst
                if s_dst == s_c then
                    t0 = mem64[stack + frame.vtmp]
                end
                mem64[stack + frame.vmid] = t0
                a0 = mem64[stack + frame.ind]
                invoke out_indent
                a0 = mem64[stack + frame.vmid]
                invoke out_vreg
                addr.near @a0, s_eq_sp
                invoke sys.out_cstr
                t0 = mem64[stack + frame.ety]
                if t0 == defs.TY_ID_U32 then
                    addr.near @a0, s_intr_maxu
                elseif t0 == defs.TY_ID_I32 then
                    addr.near @a0, s_intr_maxs
                else
                    addr.near @a0, s_intr_fmax
                end
                invoke sys.out_cstr
                a0 = 40
                invoke sys.out_ch
                a0 := s_a
                invoke out_vreg
                addr.near @a0, s_sh_comma
                invoke sys.out_cstr
                a0 := s_b
                invoke out_vreg
                a0 = 41
                invoke sys.out_ch
                invoke sys.out_nl

                a0 = mem64[stack + frame.ind]
                invoke out_indent
                a0 := s_dst
                invoke out_vreg
                addr.near @a0, s_eq_sp
                invoke sys.out_cstr
                t0 = mem64[stack + frame.ety]
                if t0 == defs.TY_ID_U32 then
                    addr.near @a0, s_intr_minu
                elseif t0 == defs.TY_ID_I32 then
                    addr.near @a0, s_intr_mins
                else
                    addr.near @a0, s_intr_fmin
                end
                invoke sys.out_cstr
                a0 = 40
                invoke sys.out_ch
                a0 = mem64[stack + frame.vmid]
                invoke out_vreg
                addr.near @a0, s_sh_comma
                invoke sys.out_cstr
                a0 := s_c
                invoke out_vreg
                a0 = 41
                invoke sys.out_ch
                invoke sys.out_nl
                goto .ret
            elseif s_intr == SH_INTR_MIX then
                // vMid = fsub(vB, vA); vDst = fma(vMid, vC, vA)
                t0 := s_dst
                if s_dst == s_a then
                    t0 = mem64[stack + frame.vtmp]
                elseif s_dst == s_c then
                    t0 = mem64[stack + frame.vtmp]
                end
                mem64[stack + frame.vmid] = t0
                a0 = mem64[stack + frame.ind]
                invoke out_indent
                a0 = mem64[stack + frame.vmid]
                invoke out_vreg
                addr.near @a0, s_eq_sp
                invoke sys.out_cstr
                addr.near @a0, s_fsub
                invoke sys.out_cstr
                a0 := s_b
                invoke out_vreg
                addr.near @a0, s_sh_comma
                invoke sys.out_cstr
                a0 := s_a
                invoke out_vreg
                a0 = 41
                invoke sys.out_ch
                invoke sys.out_nl

                a0 = mem64[stack + frame.ind]
                invoke out_indent
                a0 := s_dst
                invoke out_vreg
                addr.near @a0, s_eq_sp
                invoke sys.out_cstr
                addr.near @a0, s_intr_fma
                invoke sys.out_cstr
                a0 = 40
                invoke sys.out_ch
                a0 = mem64[stack + frame.vmid]
                invoke out_vreg
                addr.near @a0, s_sh_comma
                invoke sys.out_cstr
                a0 := s_c
                invoke out_vreg
                addr.near @a0, s_sh_comma
                invoke sys.out_cstr
                a0 := s_a
                invoke out_vreg
                a0 = 41
                invoke sys.out_ch
                invoke sys.out_nl
                goto .ret
            end

            // Common header: <indent>vDst = <op>(
            a0 = mem64[stack + frame.ind]
            invoke out_indent
            a0 := s_dst
            invoke out_vreg
            addr.near @a0, s_eq_sp
            invoke sys.out_cstr

            if s_intr == SH_INTR_FSAT then
                addr.near @a0, s_intr_fsat
            elseif s_intr == SH_INTR_FABS then
                addr.near @a0, s_intr_fabs
            elseif s_intr == SH_INTR_FSQRT then
                addr.near @a0, s_intr_fsqrt
            elseif s_intr == SH_INTR_FRSQ then
                addr.near @a0, s_intr_frsq
            elseif s_intr == SH_INTR_FRCP then
                addr.near @a0, s_intr_frcp
            elseif s_intr == SH_INTR_FFLOOR then
                addr.near @a0, s_intr_ffloor
            elseif s_intr == SH_INTR_FFRACT then
                addr.near @a0, s_intr_ffract
            elseif s_intr == SH_INTR_FSIN then
                addr.near @a0, s_intr_fsin
            elseif s_intr == SH_INTR_FCOS then
                addr.near @a0, s_intr_fcos
            elseif s_intr == SH_INTR_FSIN_TURN then
                addr.near @a0, s_intr_fsint
            elseif s_intr == SH_INTR_FCOS_TURN then
                addr.near @a0, s_intr_fcost
            elseif s_intr == SH_INTR_FEXP2 then
                addr.near @a0, s_intr_fexp2
            elseif s_intr == SH_INTR_FLOG2 then
                addr.near @a0, s_intr_flog2
            elseif s_intr == SH_INTR_F16_LO then
                addr.near @a0, s_intr_f16lo
            elseif s_intr == SH_INTR_F16_HI then
                addr.near @a0, s_intr_f16hi
            elseif s_intr == SH_INTR_PACK_F16 then
                addr.near @a0, s_intr_pkf16
            elseif s_intr == SH_INTR_MIN then
                t0 = mem64[stack + frame.ety]
                if t0 == defs.TY_ID_U32 then
                    addr.near @a0, s_intr_minu
                elseif t0 == defs.TY_ID_I32 then
                    addr.near @a0, s_intr_mins
                else
                    addr.near @a0, s_intr_fmin
                end
            elseif s_intr == SH_INTR_MAX then
                t0 = mem64[stack + frame.ety]
                if t0 == defs.TY_ID_U32 then
                    addr.near @a0, s_intr_maxu
                elseif t0 == defs.TY_ID_I32 then
                    addr.near @a0, s_intr_maxs
                else
                    addr.near @a0, s_intr_fmax
                end
            elseif s_intr == SH_INTR_FMA then
                addr.near @a0, s_intr_fma
            elseif s_intr == SH_INTR_FNMA then
                addr.near @a0, s_intr_fnma
            else
                addr.near @a0, s_intr_sel
            end
            invoke sys.out_cstr
            a0 = 40 // '('
            invoke sys.out_ch
            a0 := s_a
            invoke out_vreg

            // Binary or ternary?
            if s_intr >=u SH_INTR_PACK_F16 then
                addr.near @a0, s_sh_comma
                invoke sys.out_cstr
                a0 := s_b
                invoke out_vreg
                if s_intr >=u SH_INTR_FMA then
                    addr.near @a0, s_sh_comma
                    invoke sys.out_cstr
                    a0 := s_c
                    invoke out_vreg
                end
            end

            a0 = 41 // ')'
            invoke sys.out_ch
            invoke sys.out_nl
        .ret:
        end
        ret
    end

// record_temps(ctx: arg0, need: arg1)
record_temps:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let t0 @ abi.t0, t1 @ abi.t1
        t0 = mem64[a0 + ShSemaCtx.cur_temp_base]
        t0 += a1
        t1 = mem64[a0 + ShSemaCtx.max_temps]
        if t0 >u t1 then
            mem64[a0 + ShSemaCtx.max_temps] = t0
        end
        ret
    end

// is_sys_base(ptr: arg0, len: arg1) -> bool: ret0
is_sys_base:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_p @ abi.s0, s_l @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_p := a0
            s_l := a1
            addr.near @a2, s_global_id
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_local_id
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_wg_id
            invoke sys.streq_cstr
        .ret:
        end
        ret
    end

// is_sys_comp(ptr: arg0, len: arg1) -> bool: ret0
is_sys_comp:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
        if a1 ~= 1 then
            r0 = 0
            ret
        end
        t0 = mem8[a0]
        if t0 == 120 then // 'x'
            r0 = 1
            ret
        end
        if t0 == 121 then // 'y'
            r0 = 1
            ret
        end
        if t0 == 122 then // 'z'
            r0 = 1
            ret
        end
        r0 = 0
        ret
    end

// is_valid_target(ptr: arg0, len: arg1) -> bool: ret0
is_valid_target:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_p @ abi.s0, s_l @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_p := a0
            s_l := a1
            addr.near @a2, s_tgt_adreno
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_tgt_rdna2
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_tgt_rdna3
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_tgt_spirv
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_tgt_ir
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_tgt_msl
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_tgt_xe
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_tgt_gen9
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_tgt_gen12
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_tgt_xe2
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_tgt_nv80
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_tgt_nv30
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_tgt_nv35
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_tgt_nv50
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_tgt_dxil
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_tgt_cpu
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_tgt_cpu_sse
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_tgt_cpu_avx
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_tgt_cpu_neo
            invoke sys.streq_cstr
        .ret:
        end
        ret
    end

// Table-driven shader intrinsic lookup: (cstr_offset_from_tbl, SH_INTR_*)
align 8
sh_intr_tbl:
    qword s_intr_fsat - sh_intr_tbl,   SH_INTR_FSAT
    qword s_intr_sat - sh_intr_tbl,    SH_INTR_FSAT
    qword s_intr_minu - sh_intr_tbl,   SH_INTR_MIN_U32
    qword s_intr_maxu - sh_intr_tbl,   SH_INTR_MAX_U32
    qword s_intr_mins - sh_intr_tbl,   SH_INTR_MIN_S32
    qword s_intr_maxs - sh_intr_tbl,   SH_INTR_MAX_S32
    qword s_intr_shrs - sh_intr_tbl,   SH_INTR_SHR_S32
    qword s_intr_unp4 - sh_intr_tbl,   SH_INTR_UNPACK_U4X8
    qword s_intr_bfe - sh_intr_tbl,    SH_INTR_BFE_U32
    qword s_intr_pk4 - sh_intr_tbl,    SH_INTR_PACK_U4X8
    qword s_intr_samp2d - sh_intr_tbl, SH_INTR_SAMPLE2D
    qword s_intr_bary - sh_intr_tbl,   SH_INTR_BARY
    qword s_intr_bary_l - sh_intr_tbl, SH_INTR_BARY_LAST
    qword s_intr_ddx - sh_intr_tbl,    SH_INTR_DDX
    qword s_intr_ddy - sh_intr_tbl,    SH_INTR_DDY
    qword s_intr_abs - sh_intr_tbl,    SH_INTR_FABS
    qword s_intr_fabs - sh_intr_tbl,   SH_INTR_FABS
    qword s_intr_sqrt - sh_intr_tbl,   SH_INTR_FSQRT
    qword s_intr_fsqrt - sh_intr_tbl,  SH_INTR_FSQRT
    qword s_intr_rsqrt - sh_intr_tbl,  SH_INTR_FRSQ
    qword s_intr_frsq - sh_intr_tbl,   SH_INTR_FRSQ
    qword s_intr_rcp - sh_intr_tbl,    SH_INTR_FRCP
    qword s_intr_frcp - sh_intr_tbl,   SH_INTR_FRCP
    qword s_intr_floor - sh_intr_tbl,  SH_INTR_FFLOOR
    qword s_intr_ffloor - sh_intr_tbl, SH_INTR_FFLOOR
    qword s_intr_fract - sh_intr_tbl,  SH_INTR_FFRACT
    qword s_intr_ffract - sh_intr_tbl, SH_INTR_FFRACT
    qword s_intr_sin - sh_intr_tbl,    SH_INTR_FSIN
    qword s_intr_fsin - sh_intr_tbl,   SH_INTR_FSIN
    qword s_intr_cos - sh_intr_tbl,    SH_INTR_FCOS
    qword s_intr_fcos - sh_intr_tbl,   SH_INTR_FCOS
    qword s_intr_sint - sh_intr_tbl,   SH_INTR_FSIN_TURN
    qword s_intr_fsint - sh_intr_tbl,  SH_INTR_FSIN_TURN
    qword s_intr_cost - sh_intr_tbl,   SH_INTR_FCOS_TURN
    qword s_intr_fcost - sh_intr_tbl,  SH_INTR_FCOS_TURN
    qword s_intr_exp2 - sh_intr_tbl,   SH_INTR_FEXP2
    qword s_intr_fexp2 - sh_intr_tbl,  SH_INTR_FEXP2
    qword s_intr_log2 - sh_intr_tbl,   SH_INTR_FLOG2
    qword s_intr_flog2 - sh_intr_tbl,  SH_INTR_FLOG2
    qword s_intr_f16lo - sh_intr_tbl,  SH_INTR_F16_LO
    qword s_intr_f16hi - sh_intr_tbl,  SH_INTR_F16_HI
    qword s_intr_pkf16 - sh_intr_tbl,  SH_INTR_PACK_F16
    qword s_intr_min - sh_intr_tbl,    SH_INTR_MIN
    qword s_intr_fmin - sh_intr_tbl,   SH_INTR_MIN
    qword s_intr_max - sh_intr_tbl,    SH_INTR_MAX
    qword s_intr_fmax - sh_intr_tbl,   SH_INTR_MAX
    qword s_intr_clamp - sh_intr_tbl,  SH_INTR_CLAMP
    qword s_intr_fma - sh_intr_tbl,    SH_INTR_FMA
    qword s_intr_fnma - sh_intr_tbl,   SH_INTR_FNMA
    qword s_intr_mix - sh_intr_tbl,    SH_INTR_MIX
    qword s_intr_lerp - sh_intr_tbl,   SH_INTR_MIX
    qword s_intr_select - sh_intr_tbl, SH_INTR_SELECT
    qword s_intr_sel - sh_intr_tbl,    SH_INTR_SELECT
    qword s_intr_dot - sh_intr_tbl,    SH_INTR_DOT
    qword s_intr_length - sh_intr_tbl, SH_INTR_LENGTH
    qword s_intr_cross - sh_intr_tbl,  SH_INTR_CROSS
    qword s_intr_norm - sh_intr_tbl,   SH_INTR_NORMALIZE
    qword s_intr_ldsh32 - sh_intr_tbl, SH_INTR_LOAD_SH32
    qword s_intr_aadd32 - sh_intr_tbl, SH_INTR_ATOM_ADD32
    qword s_intr_aaddf - sh_intr_tbl,  SH_INTR_ATOM_ADDF32
    qword s_intr_acas32 - sh_intr_tbl, SH_INTR_ATOM_CAS32
    qword s_intr_ldbda - sh_intr_tbl,  SH_INTR_LOAD32_BDA
    qword s_intr_ld16 - sh_intr_tbl,   SH_INTR_LOAD16
    qword s_intr_ld16b - sh_intr_tbl,  SH_INTR_LOAD16_BDA
    qword 0, 0

// lookup_sh_intrinsic(ptr: arg0, len: arg1) -> SH_INTR_*: ret0
lookup_sh_intrinsic:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let s_p @ abi.s0, s_l @ abi.s1, s_tb @ abi.s2, s_cur @ abi.s3, s_c0 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			// Length pre-filter: shortest intrinsic is 3 chars, longest is 15 chars
			if a1 <u 3 then
				r0 = SH_INTR_NONE
				goto .ret
			end
			if a1 >u 15 then
				r0 = SH_INTR_NONE
				goto .ret
			end
			// Fast reject 5-char vector constructors: f32xN / i32xN / u32xN
			if a1 == 5 then
				t0:32 = mem8[a0 + 1]
				if t0 == 51 then // '3'
					t0:32 = mem8[a0 + 2]
					if t0 == 50 then // '2'
						t0:32 = mem8[a0 + 3]
						if t0 == 120 then // 'x'
							r0 = SH_INTR_NONE
							goto .ret
						end
					end
				end
			end
			s_p := a0
			s_l := a1
			s_c0:32 = mem8[s_p]
			addr.near @s_tb, sh_intr_tbl
			s_cur := s_tb
			.lp:
			t0 = mem64[s_cur]
			if t0 == 0 then
				r0 = SH_INTR_NONE
				goto .ret
			end
			a2 := s_tb
			a2 += t0
			t0:32 = mem8[a2]
			if t0 == s_c0 then
				a0 := s_p
				a1 := s_l
				invoke sys.streq_cstr
				if r0 ~= 0 then
					r0 = mem64[s_cur + 8]
					goto .ret
				end
			end
			s_cur += 16
			goto .lp
		.ret:
		end
		ret
	end

// _lookup_mod_helper(mod_sym_id: arg0, ptr: arg1, len: arg2) -> sym_id: ret0
// Finds exported members via interop.lookup_mod_member, plus module-private SYMK_FUNC helpers (Sym.slot == mod_sym_id)
_lookup_mod_helper:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_mod @ abi.s0, s_p @ abi.s1, s_l @ abi.s2, s_i @ abi.s3, s_cnt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_mod := a0
			s_p := a1
			s_l := a2
			invoke interop.lookup_mod_member
			if r0 ~= 0 then
				goto .ret
			end
			s_cnt = mem64[state + defs.State.sym_cnt]
			s_i = 1
			while s_i <u s_cnt do
				a0 := s_i
				invoke sema.sym_ptr
				t0:32 = mem32[r0 + defs.Sym.slot]
				if t0 == s_mod then
					t1:32 = mem32[r0 + defs.Sym.kind]
					if t1 == defs.SYMK_FUNC then
						t0 := r0
						a0 = mem64[t0 + defs.Sym.name_ptr]
						a1 = mem64[t0 + defs.Sym.name_len]
						a2 := s_p
						a3 := s_l
						invoke sys.streq_slice
						if r0 ~= 0 then
							r0 := s_i
							goto .ret
						end
					end
				end
				s_i += 1
			end
			r0 = 0
		.ret:
		end
		ret
	end

align 8
sh_meta_tbl:
    qword s_mf_size - sh_meta_tbl
    qword s_mf_ilen - sh_meta_tbl
    qword s_mf_fregs - sh_meta_tbl
    qword s_mf_cv4 - sh_meta_tbl
    qword s_mf_bcb - sh_meta_tbl
    qword s_mf_ucb - sh_meta_tbl
    qword s_mf_opc - sh_meta_tbl
    qword s_mf_nbuf - sh_meta_tbl
    qword s_mf_lx - sh_meta_tbl
    qword s_mf_ly - sh_meta_tbl
    qword s_mf_lz - sh_meta_tbl
    qword s_mf_bstack - sh_meta_tbl
    qword 0

// is_shader_meta_field(ptr: arg0, len: arg1) -> bool: ret0
is_shader_meta_field:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
        let s_p @ abi.s0, s_l @ abi.s1, s_tb @ abi.s2, s_cur @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_p := a0
            s_l := a1
            addr.near @s_tb, sh_meta_tbl
            s_cur := s_tb
            .lp:
            t0 = mem64[s_cur]
            if t0 == 0 then
                r0 = 0
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            a2 := s_tb
            a2 += t0
            invoke sys.streq_cstr
            if r0 ~= 0 then
                r0 = 1
                goto .ret
            end
            s_cur += 8
            goto .lp
        .ret:
        end
        ret
    end

// sh_stage_const(stage: arg0) -> bt.STAGE_*: ret0
// Maps the parser's SH_STAGE_* ordinal onto the canonical Bifrost stage value (VTX=1, FRAG=2, CS=4).
sh_stage_const:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        if a0 == defs.SH_STAGE_VERTEX then
            r0 = bt.STAGE_VERTEX
            ret
        end
        if a0 == defs.SH_STAGE_FRAGMENT then
            r0 = bt.STAGE_FRAGMENT
            ret
        end
        r0 = bt.STAGE_COMPUTE
        ret
    end

// sh_bind_kind(bp: arg0) -> bt.BIND_*: ret0
// Buffers are storage buffers; textures are sampled texture bindings unless image_store() writes them.
sh_bind_kind:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        t0:32 = mem32[a0 + defs.AstNode.op]
        if t0 == defs.SHB_TEXTURE then
            t0:32 = mem32[a0 + defs.AstNode.flags]
            t0 &= SHB_FLG_IMG
            if t0 == 0 then
                r0 = bt.BIND_SAMPLED_TEX
            else
                r0 = bt.BIND_STORAGE_IMG
            end
            ret
        end
        r0 = bt.BIND_STORAGE_BUF
        ret
    end

// sh_bind_access(bp: arg0) -> bt.ACCESS_*: ret0
// Buffers honour readonly/writeonly (default read-write). Textures read as sampled, write through
// image_store(); a texture touched both ways reports ACCESS_READ_WRITE.
sh_bind_access:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        t0:32 = mem32[a0 + defs.AstNode.op]
        if t0 == defs.SHB_TEXTURE then
            t0:32 = mem32[a0 + defs.AstNode.flags]
            t1:32 = mem32[a0 + defs.AstNode.flags]
            t0 &= SHB_FLG_IMG
            t1 &= SHB_FLG_SMP
            if t0 == 0 then
                r0 = bt.ACCESS_READ
                ret
            end
            if t1 == 0 then
                r0 = bt.ACCESS_WRITE
                ret
            end
            r0 = bt.ACCESS_READ_WRITE
            ret
        end
        t0:32 = mem32[a0 + defs.AstNode.flags]
        t0 &= defs.SHB_READONLY
        if t0 ~= 0 then
            r0 = bt.ACCESS_READ
            ret
        end
        t0:32 = mem32[a0 + defs.AstNode.flags]
        t0 &= defs.SHB_WRITEONLY
        if t0 ~= 0 then
            r0 = bt.ACCESS_WRITE
            ret
        end
        r0 = bt.ACCESS_READ_WRITE
        ret
    end

// sh_bind_shape(bp: arg0) -> bt.SHAPE_*: ret0
// Hydro declares buffers as raw [T] element arrays and textures as texture2d.
sh_bind_shape:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        t0:32 = mem32[a0 + defs.AstNode.op]
        if t0 == defs.SHB_TEXTURE then
            r0 = bt.SHAPE_TEX_2D
            ret
        end
        r0 = bt.SHAPE_RAW_BUF
        ret
    end

// mark_tex_use(binds_head: arg0, bind_sym: arg1, flag: arg2)
// Sets `flag` on the texture binding node named by `bind_sym` so reflection can tell sampled
// reads from image_store() writes (bindings_head == 0 means no binding list to scan).
mark_tex_use:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_cur @ abi.s0, s_sym @ abi.s1, s_flg @ abi.s2, s_bp @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_cur := a0
            s_sym := a1
            s_flg := a2
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_bp := r0
                a0:32 = mem32[s_bp + defs.AstNode.d]
                if a0 == s_sym then
                    t1:32 = mem32[s_bp + defs.AstNode.op]
                    if t1 == defs.SHB_TEXTURE then
                        t0:32 = mem32[s_bp + defs.AstNode.flags]
                        t0 |= s_flg
                        mem32[s_bp + defs.AstNode.flags] = t0:32
                        goto .ret
                    end
                end
                s_cur:32 = mem32[s_bp + defs.AstNode.next]
            end
        .ret:
        end
        ret
    end

// mark_tex_use_name(binds_head: arg0, name_ptr: arg1, name_len: arg2, flag: arg3)
mark_tex_use_name:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_cur @ abi.s0, s_np @ abi.s1, s_nl @ abi.s2, s_flg @ abi.s3, s_bp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_cur := a0
            s_np := a1
            s_nl := a2
            s_flg := a3
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_bp := r0
                t0:32 = mem32[s_bp + defs.AstNode.op]
                if t0 == defs.SHB_TEXTURE then
                    a0 = mem64[s_bp + defs.AstNode.ptr]
                    a1 = mem64[s_bp + defs.AstNode.len]
                    a2 := s_np
                    a3 := s_nl
                    invoke sys.streq_slice
                    if r0 ~= 0 then
                        t0:32 = mem32[s_bp + defs.AstNode.flags]
                        t0 |= s_flg
                        mem32[s_bp + defs.AstNode.flags] = t0:32
                        goto .ret
                    end
                end
                s_cur:32 = mem32[s_bp + defs.AstNode.next]
            end
        .ret:
        end
        ret
    end

// scan_tex_uses(binds_head: arg0, nid: arg1)
// Pre-scans a shader body during check_header so image_store() / sample2d() texture flags
// are ready for top-level `const assert(sh.tex_KIND == ...)` before Pass-3 body checking.
scan_tex_uses:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_bh @ abi.s0, s_cur @ abi.s1, s_np @ abi.s2, s_flg @ abi.s3, s_k @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_bh := a0
            s_cur := a1
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_np := r0
                s_k:32 = mem32[s_np + defs.AstNode.kind]
                if s_k == defs.NK_CALL then
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke parser.node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.kind]
                        if t0 == defs.NK_IDENT then
                            s_flg = 0
                            a1 = mem64[r0 + defs.AstNode.len]
                            a0 = mem64[r0 + defs.AstNode.ptr]
                            addr.near @a2, s_intr_imgst
                            invoke sys.streq_cstr
                            if r0 ~= 0 then
                                s_flg = SHB_FLG_IMG
                            else
                                a0:32 = mem32[s_np + defs.AstNode.a]
                                invoke parser.node_ptr
                                a1 = mem64[r0 + defs.AstNode.len]
                                a0 = mem64[r0 + defs.AstNode.ptr]
                                addr.near @a2, s_intr_samp2d
                                invoke sys.streq_cstr
                                if r0 ~= 0 then
                                    s_flg = SHB_FLG_SMP
                                end
                            end
                            if s_flg ~= 0 then
                                a0:32 = mem32[s_np + defs.AstNode.b]
                                if a0 ~= 0 then
                                    invoke parser.node_ptr
                                    t0:32 = mem32[r0 + defs.AstNode.kind]
                                    if t0 == defs.NK_IDENT then
                                        a1 = mem64[r0 + defs.AstNode.ptr]
                                        a2 = mem64[r0 + defs.AstNode.len]
                                        a0 := s_bh
                                        a3 := s_flg
                                        invoke mark_tex_use_name
                                    end
                                end
                            end
                        end
                    end
                end
                // Recurse into child subtrees a, b, c (skipping leaf literals & identifiers)
                if s_k ~= defs.NK_IDENT then
                    if s_k ~= defs.NK_INT_LIT then
                        if s_k ~= defs.NK_FLOAT_LIT then
                            if s_k ~= defs.NK_STR_LIT then
                                if s_k ~= defs.NK_BOOL_LIT then
                                    if s_k ~= defs.NK_NIL_LIT then
                                        a1:32 = mem32[s_np + defs.AstNode.a]
                                        if a1 ~= 0 then
                                            a0 := s_bh
                                            invoke scan_tex_uses
                                        end
                                        a1:32 = mem32[s_np + defs.AstNode.b]
                                        if a1 ~= 0 then
                                            a0 := s_bh
                                            invoke scan_tex_uses
                                        end
                                        if s_k ~= defs.NK_CALL then
                                            a1:32 = mem32[s_np + defs.AstNode.c]
                                            if a1 ~= 0 then
                                                a0 := s_bh
                                                invoke scan_tex_uses
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                s_cur:32 = mem32[s_np + defs.AstNode.next]
            end
        end
        ret
    end

// shader_field_eq(bind_ptr: arg0, bind_len: arg1, field_ptr: arg2, field_len: arg3, suffix: arg4) -> bool: ret0
// True iff field is exactly `<bind_name><suffix>`.
shader_field_eq:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_bp @ abi.s0, s_bl @ abi.s1, s_fp @ abi.s2, s_fl @ abi.s3, s_suf @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_bp := a0
            s_bl := a1
            s_fp := a2
            s_fl := a3
            s_suf := a4
            a0 := s_suf
            invoke sys.strlen
            t0 := r0
            a0 := s_bl
            a0 += t0
            if a0 ~= s_fl then
                r0 = 0
                goto .ret
            end
            a0 := s_fp
            a1 := s_bl
            a2 := s_bp
            a3 := s_bl
            invoke sys.streq_slice
            if r0 == 0 then
                r0 = 0
                goto .ret
            end
            a0 := s_fp
            a0 += s_bl
            a1 := t0
            a2 := s_suf
            a3 := t0
            invoke sys.streq_slice
        .ret:
        end
        ret
    end

// sh_bind_meta_field(bp: arg0, field_ptr: arg1, field_len: arg2) -> (which: ret0, value: ret1)
// which: 1 = `_KIND`, 2 = `_ACCESS`, 3 = `_SHAPE`, 0 = not a binding metadata field.
sh_bind_meta_field:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1
        let s_bp @ abi.s0, s_fp @ abi.s1, s_fl @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_bp := a0
            s_fp := a1
            s_fl := a2

            a0 = mem64[s_bp + defs.AstNode.ptr]
            a1 = mem64[s_bp + defs.AstNode.len]
            a2 := s_fp
            a3 := s_fl
            addr.near @a4, s_rf_kind
            invoke shader_field_eq
            if r0 ~= 0 then
                a0 := s_bp
                invoke sh_bind_kind
                r1 := r0
                r0 = 1
                goto .ret
            end

            a0 = mem64[s_bp + defs.AstNode.ptr]
            a1 = mem64[s_bp + defs.AstNode.len]
            a2 := s_fp
            a3 := s_fl
            addr.near @a4, s_rf_access
            invoke shader_field_eq
            if r0 ~= 0 then
                a0 := s_bp
                invoke sh_bind_access
                r1 := r0
                r0 = 2
                goto .ret
            end

            a0 = mem64[s_bp + defs.AstNode.ptr]
            a1 = mem64[s_bp + defs.AstNode.len]
            a2 := s_fp
            a3 := s_fl
            addr.near @a4, s_rf_shape
            invoke shader_field_eq
            if r0 ~= 0 then
                a0 := s_bp
                invoke sh_bind_shape
                r1 := r0
                r0 = 3
                goto .ret
            end
            r0 = 0
            r1 = 0
        .ret:
        end
        ret
    end

// shader_summary_value(shader_nid: arg0, field_ptr: arg1, field_len: arg2) -> (found: ret0, value: ret1)
// Per-shader summaries: `_STAGE`, `_NUM_BINDINGS`, `_NUM_BUFS`, `_NUM_TEXS`, `_NUM_UNIFORMS`
// and `_UNIFORM_WORDS` (highest `base + words` in dwords; 0 when no uniform is declared).
shader_summary_value:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_np @ abi.s0, s_fp @ abi.s1, s_fl @ abi.s2, s_cur @ abi.s3, s_bp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sel: u64, n_bind: u64, n_buf: u64, n_tex: u64, n_uni: u64, u_words: u64), align 16
            s_fp := a1
            s_fl := a2
            invoke parser.node_ptr
            s_np := r0

            // `_STAGE` needs no binding scan.
            a0 := s_fp
            a1 := s_fl
            addr.near @a2, s_rf_stage
            a2 += 1
            invoke sys.streq_cstr
            if r0 ~= 0 then
                a0:32 = mem32[s_np + defs.AstNode.op]
                invoke sh_stage_const
                r1 := r0
                r0 = 1
                goto .ret
            end

            // Select the counter-backed summary: 1 bindings, 2 bufs, 3 texs, 4 uniforms, 5 uniform words.
            t0 = 0
            mem64[stack + frame.sel] = t0
            a0 := s_fp
            a1 := s_fl
            addr.near @a2, s_rf_nbind
            a2 += 1
            invoke sys.streq_cstr
            if r0 ~= 0 then
                t0 = 1
                mem64[stack + frame.sel] = t0
            end
            a0 := s_fp
            a1 := s_fl
            addr.near @a2, s_rf_nbuf
            a2 += 1
            invoke sys.streq_cstr
            if r0 ~= 0 then
                t0 = 2
                mem64[stack + frame.sel] = t0
            end
            a0 := s_fp
            a1 := s_fl
            addr.near @a2, s_rf_ntex
            a2 += 1
            invoke sys.streq_cstr
            if r0 ~= 0 then
                t0 = 3
                mem64[stack + frame.sel] = t0
            end
            a0 := s_fp
            a1 := s_fl
            addr.near @a2, s_rf_nuni
            a2 += 1
            invoke sys.streq_cstr
            if r0 ~= 0 then
                t0 = 4
                mem64[stack + frame.sel] = t0
            end
            a0 := s_fp
            a1 := s_fl
            addr.near @a2, s_rf_uwords
            a2 += 1
            invoke sys.streq_cstr
            if r0 ~= 0 then
                t0 = 5
                mem64[stack + frame.sel] = t0
            end
            t0 = mem64[stack + frame.sel]
            if t0 == 0 then
                r0 = 0
                r1 = 0
                goto .ret
            end

            // One pass over the declared bindings feeds every counter.
            t0 = 0
            mem64[stack + frame.n_bind] = t0
            mem64[stack + frame.n_buf] = t0
            mem64[stack + frame.n_tex] = t0
            mem64[stack + frame.n_uni] = t0
            mem64[stack + frame.u_words] = t0
            s_cur:32 = mem32[s_np + defs.AstNode.a]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_bp := r0
                t0:32 = mem32[s_bp + defs.AstNode.op]
                if t0 == defs.SHB_BUFFER then
                    t0 = mem64[stack + frame.n_bind]
                    t0 += 1
                    mem64[stack + frame.n_bind] = t0
                    t0 = mem64[stack + frame.n_buf]
                    t0 += 1
                    mem64[stack + frame.n_buf] = t0
                elseif t0 == defs.SHB_TEXTURE then
                    t0 = mem64[stack + frame.n_bind]
                    t0 += 1
                    mem64[stack + frame.n_bind] = t0
                    t0 = mem64[stack + frame.n_tex]
                    t0 += 1
                    mem64[stack + frame.n_tex] = t0
                elseif t0 == defs.SHB_UNIFORM then
                    t0 = mem64[stack + frame.n_uni]
                    t0 += 1
                    mem64[stack + frame.n_uni] = t0
                    a0:32 = mem32[s_bp + defs.AstNode.type_id]
                    invoke sh_type_lanes
                    t0 = mem64[s_bp + defs.AstNode.val]
                    t0 += r0
                    t1 = mem64[stack + frame.u_words]
                    if t0 >u t1 then
                        mem64[stack + frame.u_words] = t0
                    end
                end
                s_cur:32 = mem32[s_bp + defs.AstNode.next]
            end

            t0 = mem64[stack + frame.sel]
            if t0 == 1 then
                r1 = mem64[stack + frame.n_bind]
            elseif t0 == 2 then
                r1 = mem64[stack + frame.n_buf]
            elseif t0 == 3 then
                r1 = mem64[stack + frame.n_tex]
            elseif t0 == 4 then
                r1 = mem64[stack + frame.n_uni]
            else
                r1 = mem64[stack + frame.u_words]
            end
            r0 = 1
        .ret:
        end
        ret
    end

// shader_reflect_value(shader_nid: arg0, field_ptr: arg1, field_len: arg2, state) -> (found: ret0, value: ret1)
// Resolves the per-shader summaries (`_STAGE`, `_NUM_*`, `_UNIFORM_WORDS`), per-binding `_SLOT`,
// `_KIND`, `_ACCESS`, `_SHAPE` and per-uniform `_BASE`, `_WORDS`, `_END` reflection fields.
shader_reflect_value:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0
        let s_nid @ abi.s0, s_fp @ abi.s1, s_fl @ abi.s2, s_bp @ abi.s3, s_cur @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(words: u64), align 16
            s_nid := a0
            s_fp := a1
            s_fl := a2
            if s_nid == 0 then
                r0 = 0
                r1 = 0
                goto .ret
            end
            a0 := s_nid
            invoke parser.node_ptr
            t0:32 = mem32[r0 + defs.AstNode.flags]
            movi @a1, defs.NFLG_SHADER_READY
            t0 &= a1
            if t0 == 0 then
                r0 = 2
                r1 = 0
                goto .ret
            end
            a0 := s_nid
            a1 := s_fp
            a2 := s_fl
            invoke shader_summary_value
            if r0 ~= 0 then
                goto .ret
            end
            a0 := s_nid
            invoke parser.node_ptr
            s_cur:32 = mem32[r0 + defs.AstNode.a]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_bp := r0
                t0:32 = mem32[s_bp + defs.AstNode.op]
                if t0 == defs.SHB_TEXTURE then
                    goto .chk_slot
                elseif t0 == defs.SHB_BUFFER then
                    goto .chk_slot
                elseif t0 == defs.SHB_UNIFORM then
                    goto .chk_uniform
                end
                goto .next
            .chk_slot:
                a0 = mem64[s_bp + defs.AstNode.ptr]
                a1 = mem64[s_bp + defs.AstNode.len]
                a2 := s_fp
                a3 := s_fl
                addr.near @a4, s_rf_slot
                invoke shader_field_eq
                if r0 ~= 0 then
                    r0 = 1
                    r1 = mem64[s_bp + defs.AstNode.val]
                    goto .ret
                end
                a0 := s_bp
                a1 := s_fp
                a2 := s_fl
                invoke sh_bind_meta_field
                if r0 ~= 0 then
                    r0 = 1
                    goto .ret
                end
                goto .next
            .chk_uniform:
                a0:32 = mem32[s_bp + defs.AstNode.type_id]
                invoke sh_type_lanes
                mem64[stack + frame.words] = r0
                a0 = mem64[s_bp + defs.AstNode.ptr]
                a1 = mem64[s_bp + defs.AstNode.len]
                a2 := s_fp
                a3 := s_fl
                addr.near @a4, s_rf_base
                invoke shader_field_eq
                if r0 ~= 0 then
                    r0 = 1
                    r1 = mem64[s_bp + defs.AstNode.val]
                    goto .ret
                end
                a0 = mem64[s_bp + defs.AstNode.ptr]
                a1 = mem64[s_bp + defs.AstNode.len]
                a2 := s_fp
                a3 := s_fl
                addr.near @a4, s_rf_words
                invoke shader_field_eq
                if r0 ~= 0 then
                    r0 = 1
                    r1 = mem64[stack + frame.words]
                    goto .ret
                end
                a0 = mem64[s_bp + defs.AstNode.ptr]
                a1 = mem64[s_bp + defs.AstNode.len]
                a2 := s_fp
                a3 := s_fl
                addr.near @a4, s_rf_end
                invoke shader_field_eq
                if r0 ~= 0 then
                    r0 = 1
                    r1 = mem64[s_bp + defs.AstNode.val]
                    t0 = mem64[stack + frame.words]
                    r1 += t0
                    goto .ret
                end
            .next:
                s_cur:32 = mem32[s_bp + defs.AstNode.next]
            end
            r0 = 0
            r1 = 0
        .ret:
        end
        ret
    end

// lookup_sh_semantic(ptr: arg0, len: arg1) -> SHSEM_*: ret0
lookup_sh_semantic:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_p @ abi.s0, s_l @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_p := a0
            s_l := a1
            addr.near @a2, s_sem_in_pos
            invoke sys.streq_cstr
            if r0 ~= 0 then
                r0 = defs.SHSEM_IN_POS
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_sem_in_col
            invoke sys.streq_cstr
            if r0 ~= 0 then
                r0 = defs.SHSEM_IN_COL
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_sem_in_uv
            invoke sys.streq_cstr
            if r0 ~= 0 then
                r0 = defs.SHSEM_IN_UV
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_sem_inst_id
            invoke sys.streq_cstr
            if r0 ~= 0 then
                r0 = defs.SHSEM_INSTANCE_ID
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_sem_prim_id
            invoke sys.streq_cstr
            if r0 ~= 0 then
                r0 = defs.SHSEM_PRIM_ID
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_sem_vary
            invoke sys.streq_cstr
            if r0 ~= 0 then
                r0 = defs.SHSEM_VARYINGS
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_sem_clip
            invoke sys.streq_cstr
            if r0 ~= 0 then
                r0 = defs.SHSEM_CLIP_POS
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_sem_mrt0
            invoke sys.streq_cstr
            if r0 ~= 0 then
                r0 = defs.SHSEM_MRT0
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_sem_mrt1
            invoke sys.streq_cstr
            if r0 ~= 0 then
                r0 = defs.SHSEM_MRT1
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_sem_mrt2
            invoke sys.streq_cstr
            if r0 ~= 0 then
                r0 = defs.SHSEM_MRT2
                goto .ret
            end
            a0 := s_p
            a1 := s_l
            addr.near @a2, s_sem_mrt3
            invoke sys.streq_cstr
            if r0 ~= 0 then
                r0 = defs.SHSEM_MRT3
                goto .ret
            end
            r0 = defs.SHSEM_NONE
        .ret:
        end
        ret
    end

// sh_type_lanes(tid: arg0, state) -> lanes (1 for scalar, 2..4 for vec, size/4 for struct, 0 invalid)
sh_type_lanes:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        frame save abi.lr, align 16
            if a0 == defs.TY_ID_U32 then
                r0 = 1
                goto .ret
            end
            if a0 == defs.TY_ID_I32 then
                r0 = 1
                goto .ret
            end
            if a0 == defs.TY_ID_F32 then
                r0 = 1
                goto .ret
            end
            if a0 == defs.TY_ID_BOOL then
                r0 = 1
                goto .ret
            end
            if a0 == 0 then
                r0 = 0
                goto .ret
            end
            invoke sema.type_ptr
            t0:32 = mem32[r0 + defs.TypeDesc.kind]
            if t0 == defs.TY_VEC then
                t1:32 = mem32[r0 + defs.TypeDesc.elem]
                if t1 == defs.TY_ID_U8 then
                    r0 = 0
                    goto .ret
                end
                r0:32 = mem32[r0 + defs.TypeDesc.count]
                goto .ret
            end
            if t0 == defs.TY_STRUCT then
                r0:32 = mem32[r0 + defs.TypeDesc.size]
                t1 := r0
                t1 &= 3
                if t1 ~= 0 then
                    r0 = 0
                    goto .ret
                end
                r0 >>= 2
                goto .ret
            end
            if t0 == defs.TY_ARRAY then
                r0:32 = mem32[r0 + defs.TypeDesc.size]
                t1 := r0
                t1 &= 3
                if t1 ~= 0 then
                    r0 = 0
                    goto .ret
                end
                r0 >>= 2
                goto .ret
            end
            r0 = 0
        .ret:
        end
        ret
    end

// resolve_uniform_access(nid: arg0, state) -> (sym_ptr: ret0, word_off: ret1)
// Returns (sym_ptr, word_off) if nid accesses a SYMK_SH_UNIFORM directly, via struct field(s), or via const array index.
resolve_uniform_access:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_np @ abi.s0
        frame save abi.lr, abi.s0, align 16
            if a0 == 0 then
                r0 = 0
                r1 = 0
                goto .ret
            end
            invoke parser.node_ptr
            s_np := r0
            t0:32 = mem32[s_np + defs.AstNode.kind]
            if t0 == defs.NK_IDENT then
                a0:32 = mem32[s_np + defs.AstNode.d]
                if a0 == 0 then
                    r0 = 0
                    r1 = 0
                    goto .ret
                end
                invoke sema.sym_ptr
                t1:32 = mem32[r0 + defs.Sym.kind]
                if t1 == defs.SYMK_SH_UNIFORM then
                    r1 = 0
                    goto .ret
                end
                r0 = 0
                r1 = 0
                goto .ret
            elseif t0 == defs.NK_FIELD then
                t1:32 = mem32[s_np + defs.AstNode.op]
                if t1 == 3 then
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    invoke resolve_uniform_access
                    if r0 ~= 0 then
                        t0 = mem64[s_np + defs.AstNode.val]
                        r1 += t0
                        goto .ret
                    end
                elseif t1 == 2 then
                    // Single-lane swizzle on uniform vector (e.g. u.cam_pos_metal.w) -> direct 1-slot load!
                    a0:32 = mem32[s_np + defs.AstNode.type_id]
                    invoke sh_type_lanes
                    if r0 == 1 then
                        t0 = mem64[s_np + defs.AstNode.val]
                        if t0 <u 4 then
                            a0:32 = mem32[s_np + defs.AstNode.a]
                            invoke resolve_uniform_access
                            if r0 ~= 0 then
                                t0 = mem64[s_np + defs.AstNode.val]
                                r1 += t0
                                goto .ret
                            end
                        end
                    end
                end
            elseif t0 == defs.NK_INDEX then
                t1:32 = mem32[s_np + defs.AstNode.op]
                if t1 == 4 then
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    invoke resolve_uniform_access
                    if r0 ~= 0 then
                        t0 = mem64[s_np + defs.AstNode.val]
                        r1 += t0
                        goto .ret
                    end
                end
            end
            r0 = 0
            r1 = 0
        .ret:
        end
        ret
    end

// out_uniform_slot(sym_ptr: arg0, word_off: arg1, state)
// Emits `<name>` for 1-word scalar uniform, or `<name>_<word_off>` for structured/vector/array uniform!
out_uniform_slot:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_sym @ abi.s0, s_off @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_sym := a0
            s_off := a1
            a0 = mem64[s_sym + defs.Sym.name_ptr]
            a1 = mem64[s_sym + defs.Sym.name_len]
            invoke sys.out_bytes
            a0:32 = mem32[s_sym + defs.Sym.type_id]
            invoke sh_type_lanes
            if r0 >u 1 then
                a0 = 95 // '_'
                invoke sys.out_ch
                a0 := s_off
                invoke sys.out_u64
            end
        end
        ret
    end

// emit_buf_stride_off(v_idx: arg0, stride_bytes: arg1, extra_bytes: arg2, v_tmp: arg3, ind: arg4, state)
// Computes in-place: v_idx = v_idx * stride_bytes + extra_bytes (uses << ctz(stride) for any power-of-2 stride!)
emit_buf_stride_off:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		let s_v @ abi.s0, s_st @ abi.s1, s_ex @ abi.s2, s_tm @ abi.s3, s_ind @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_v := a0
			s_st := a1
			s_ex := a2
			s_tm := a3
			s_ind := a4
			// Power-of-2 stride? (s_st > 0 && (s_st & (s_st - 1)) == 0)
			if s_st >u 0 then
				t0 := s_st
				t0 -= 1
				t0 &= s_st
				if t0 == 0 then
					// Compute ctz(s_st)
					t0 := s_st
					t1 = 0
					while t0 >u 1 do
						t0 >>= 1
						t1 += 1
					end
					if t1 >u 0 then
						s_st := t1
						a0 := s_ind
						invoke out_indent
						a0 := s_v
						invoke out_vreg
						addr.near @a0, s_eq_sp
						invoke sys.out_cstr
						a0 := s_v
						invoke out_vreg
						addr.near @a0, s_sp_shl_sp
						invoke sys.out_cstr
						a0 := s_st
						invoke sys.out_u64
						invoke sys.out_nl
					end
					goto .do_extra
				end
			end
			a0 := s_ind
			invoke out_indent
			a0 := s_tm
			invoke out_vreg
			addr.near @a0, s_eq_sp
			invoke sys.out_cstr
			a0 := s_st
			invoke sys.out_u64
			invoke sys.out_nl
			a0 := s_ind
			invoke out_indent
			a0 := s_v
			invoke out_vreg
			addr.near @a0, s_eq_sp
			invoke sys.out_cstr
			a0 := s_v
			invoke out_vreg
			addr.near @a0, s_sp_mul_sp
			invoke sys.out_cstr
			a0 := s_tm
			invoke out_vreg
			invoke sys.out_nl
		.do_extra:
			if s_ex ~= 0 then
				a0 := s_ind
				invoke out_indent
				a0 := s_v
				invoke out_vreg
				addr.near @a0, s_eq_sp
				invoke sys.out_cstr
				a0 := s_v
				invoke out_vreg
				addr.near @a0, s_sp_plus_sp
				invoke sys.out_cstr
				a0 := s_ex
				invoke sys.out_u64
				invoke sys.out_nl
			end
		end
		ret
	end

// parse_sh_swizzle(ptr: arg0, len: arg1, base_lanes: arg2) -> (packed_4bit: ret0, out_lanes: ret1)
parse_sh_swizzle:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
        if a1 == 0 then
            r0 = 0
            r1 = 0
            ret
        end
        if a1 >u 4 then
            r0 = 0
            r1 = 0
            ret
        end
        a3 = 0          // i
        a4 = 0          // packed
        while a3 <u a1 do
            t0:32 = mem8[a0 + a3]
            if t0 == 120 then       // 'x'
                t1 = 0
            elseif t0 == 121 then   // 'y'
                t1 = 1
            elseif t0 == 122 then   // 'z'
                t1 = 2
            elseif t0 == 119 then   // 'w'
                t1 = 3
            elseif t0 == 114 then   // 'r'
                t1 = 0
            elseif t0 == 103 then   // 'g'
                t1 = 1
            elseif t0 == 98 then    // 'b'
                t1 = 2
            elseif t0 == 97 then    // 'a'
                t1 = 3
            elseif t0 == 48 then    // '0'
                t1 = 4
            elseif t0 == 49 then    // '1'
                t1 = 5
            else
                r0 = 0
                r1 = 0
                ret
            end
            if t1 <u 4 then
                if t1 >=u a2 then
                    r0 = 0
                    r1 = 0
                    ret
                end
            end
            t0 := a3
            t0 <<= 2
            // Shift t1 by t0 (0, 4, 8, 12)
            if a3 == 1 then
                t1 <<= 4
            elseif a3 == 2 then
                t1 <<= 8
            elseif a3 == 3 then
                t1 <<= 12
            end
            a4 |= t1
            a3 += 1
        end
        r0 := a4
        r1 := a1
        ret
    end

// ---- Output Helpers ----

out_vreg:
    do
        let a0 @ abi.arg0, s_v @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_v := a0
            a0 = 118 // 'v'
            invoke sys.out_ch
            a0 := s_v
            invoke sys.out_u64
        end
        ret
    end

out_indent:
    do
        let a0 @ abi.arg0, s_n @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_n := a0
            s_n <<= 2
            while s_n >u 0 do
                a0 = 32 // ' '
                invoke sys.out_ch
                s_n -= 1
            end
        end
        ret
    end

out_cmp_op:
    do
        let a0 @ abi.arg0
        frame save abi.lr, align 16
            if a0 == defs.OP_LT then
                addr.near @a0, s_cmp_lt
            elseif a0 == defs.OP_LE then
                addr.near @a0, s_cmp_le
            elseif a0 == defs.OP_GT then
                addr.near @a0, s_cmp_gt
            elseif a0 == defs.OP_GE then
                addr.near @a0, s_cmp_ge
            elseif a0 == defs.OP_EQ then
                addr.near @a0, s_cmp_eq
            else
                addr.near @a0, s_cmp_ne
            end
            invoke sys.out_cstr
        end
        ret
    end

out_cf_type:
    do
        let a0 @ abi.arg0
        frame save abi.lr, align 16
            if a0 == defs.TY_ID_F32 then
                addr.near @a0, s_ty_f32
            elseif a0 == defs.TY_ID_I32 then
                addr.near @a0, s_ty_s32
            else
                addr.near @a0, s_ty_u32
            end
            invoke sys.out_cstr
        end
        ret
    end

// emit_reflect_head(shader_ptr: arg0, shader_len: arg1, bind_ptr: arg2, bind_len: arg3, suffix: arg4)
// Prefix the shader length so foo_bar.baz and foo.bar_baz stay distinct.
// bind_len == 0 emits a shader-level summary constant (no `_<binding>` segment).
emit_reflect_head:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0
        let s_hp @ abi.s0, s_hl @ abi.s1, s_bp @ abi.s2, s_bl @ abi.s3, s_suf @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_hp := a0
            s_hl := a1
            s_bp := a2
            s_bl := a3
            s_suf := a4
            a0 = 115 // 's'
            invoke sys.out_ch
            a0 := s_hl
            invoke sys.out_u64
            a0 = 95
            invoke sys.out_ch
            a0 := s_hp
            a1 := s_hl
            invoke sys.out_bytes
            t0 = s_bl
            if t0 == 0 then
                goto .suffix
            end
            a0 = 95 // '_'
            invoke sys.out_ch
            a0 := s_bp
            a1 := s_bl
            invoke sys.out_bytes
        .suffix:
            a0 := s_suf
            invoke sys.out_cstr
        end
        ret
    end

// out_reflect_eq(value: arg0)
// Closes a reflection constant line with ` = <value>` plus a newline.
out_reflect_eq:
    do
        let a0 @ abi.arg0
        let s_v @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_v := a0
            addr.near @a0, s_eq_sp
            invoke sys.out_cstr
            a0 := s_v
            invoke sys.out_u64
            invoke sys.out_nl
        end
        ret
    end

// emit_reflect_bind_line(shader_ptr: arg0, shader_len: arg1, bp: arg2, suffix: arg3, value: arg4)
// Emits `s<shader_len>_<shader>_<binding><suffix> = <value>` — a zero-byte Sapphire constant.
emit_reflect_bind_line:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let s_bp @ abi.s0, s_suf @ abi.s1, s_v @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_bp := a2
            s_suf := a3
            s_v := a4
            a2 = mem64[s_bp + defs.AstNode.ptr]
            a3 = mem64[s_bp + defs.AstNode.len]
            a4 := s_suf
            invoke emit_reflect_head
            a0 := s_v
            invoke out_reflect_eq
        end
        ret
    end

// emit_reflect_consts(shader_nid: arg0)
// Emits the zero-byte Sapphire reflection surface of one shader: shader summaries
// (`_STAGE`, `_NUM_BINDINGS`, `_NUM_BUFS`, `_NUM_TEXS`, `_NUM_UNIFORMS`, `_UNIFORM_WORDS`),
// per-binding `_SLOT`/`_KIND`/`_ACCESS`/`_SHAPE` and per-uniform `_BASE`/`_WORDS`/`_END`.
emit_reflect_consts:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_np @ abi.s0, s_hp @ abi.s1, s_hl @ abi.s2, s_cur @ abi.s3, s_bp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(n_bind: u64, n_buf: u64, n_tex: u64, n_uni: u64, u_words: u64, lanes: u64, meta: u64), align 16
            invoke parser.node_ptr
            s_np := r0
            s_hp = mem64[s_np + defs.AstNode.ptr]
            s_hl = mem64[s_np + defs.AstNode.len]

            // Pass 1: count bindings/buffers/textures/uniforms and the uniform word ceiling.
            t0 = 0
            mem64[stack + frame.n_bind] = t0
            mem64[stack + frame.n_buf] = t0
            mem64[stack + frame.n_tex] = t0
            mem64[stack + frame.n_uni] = t0
            mem64[stack + frame.u_words] = t0
            s_cur:32 = mem32[s_np + defs.AstNode.a]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_bp := r0
                t0:32 = mem32[s_bp + defs.AstNode.op]
                if t0 == defs.SHB_BUFFER then
                    t0 = mem64[stack + frame.n_bind]
                    t0 += 1
                    mem64[stack + frame.n_bind] = t0
                    t0 = mem64[stack + frame.n_buf]
                    t0 += 1
                    mem64[stack + frame.n_buf] = t0
                elseif t0 == defs.SHB_TEXTURE then
                    t0 = mem64[stack + frame.n_bind]
                    t0 += 1
                    mem64[stack + frame.n_bind] = t0
                    t0 = mem64[stack + frame.n_tex]
                    t0 += 1
                    mem64[stack + frame.n_tex] = t0
                elseif t0 == defs.SHB_UNIFORM then
                    t0 = mem64[stack + frame.n_uni]
                    t0 += 1
                    mem64[stack + frame.n_uni] = t0
                    a0:32 = mem32[s_bp + defs.AstNode.type_id]
                    invoke sh_type_lanes
                    t0 = mem64[s_bp + defs.AstNode.val]
                    t0 += r0
                    t1 = mem64[stack + frame.u_words]
                    if t0 >u t1 then
                        mem64[stack + frame.u_words] = t0
                    end
                end
                s_cur:32 = mem32[s_bp + defs.AstNode.next]
            end

            // Shader summaries.
            a0 := s_hp
            a1 := s_hl
            a2 := s_hp
            a3 = 0
            addr.near @a4, s_rf_stage
            invoke emit_reflect_head
            a0:32 = mem32[s_np + defs.AstNode.op]
            invoke sh_stage_const
            a0 := r0
            invoke out_reflect_eq

            a0 := s_hp
            a1 := s_hl
            a2 := s_hp
            a3 = 0
            addr.near @a4, s_rf_nbind
            invoke emit_reflect_head
            a0 = mem64[stack + frame.n_bind]
            invoke out_reflect_eq

            a0 := s_hp
            a1 := s_hl
            a2 := s_hp
            a3 = 0
            addr.near @a4, s_rf_nbuf
            invoke emit_reflect_head
            a0 = mem64[stack + frame.n_buf]
            invoke out_reflect_eq

            a0 := s_hp
            a1 := s_hl
            a2 := s_hp
            a3 = 0
            addr.near @a4, s_rf_ntex
            invoke emit_reflect_head
            a0 = mem64[stack + frame.n_tex]
            invoke out_reflect_eq

            a0 := s_hp
            a1 := s_hl
            a2 := s_hp
            a3 = 0
            addr.near @a4, s_rf_nuni
            invoke emit_reflect_head
            a0 = mem64[stack + frame.n_uni]
            invoke out_reflect_eq

            a0 := s_hp
            a1 := s_hl
            a2 := s_hp
            a3 = 0
            addr.near @a4, s_rf_uwords
            invoke emit_reflect_head
            a0 = mem64[stack + frame.u_words]
            invoke out_reflect_eq

            // Pass 2: per-binding slot/metadata and per-uniform ranges.
            s_cur:32 = mem32[s_np + defs.AstNode.a]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_bp := r0
                t0:32 = mem32[s_bp + defs.AstNode.op]
                if t0 == defs.SHB_TEXTURE then
                    goto .reflect_bind
                elseif t0 == defs.SHB_BUFFER then
                .reflect_bind:
                    a0 := s_hp
                    a1 := s_hl
                    a2 := s_bp
                    addr.near @a3, s_rf_slot
                    a4 = mem64[s_bp + defs.AstNode.val]
                    invoke emit_reflect_bind_line

                    a0 := s_bp
                    invoke sh_bind_kind
                    mem64[stack + frame.meta] = r0
                    a0 := s_hp
                    a1 := s_hl
                    a2 := s_bp
                    addr.near @a3, s_rf_kind
                    a4 = mem64[stack + frame.meta]
                    invoke emit_reflect_bind_line

                    a0 := s_bp
                    invoke sh_bind_access
                    mem64[stack + frame.meta] = r0
                    a0 := s_hp
                    a1 := s_hl
                    a2 := s_bp
                    addr.near @a3, s_rf_access
                    a4 = mem64[stack + frame.meta]
                    invoke emit_reflect_bind_line

                    a0 := s_bp
                    invoke sh_bind_shape
                    mem64[stack + frame.meta] = r0
                    a0 := s_hp
                    a1 := s_hl
                    a2 := s_bp
                    addr.near @a3, s_rf_shape
                    a4 = mem64[stack + frame.meta]
                    invoke emit_reflect_bind_line
                elseif t0 == defs.SHB_UNIFORM then
                    a0:32 = mem32[s_bp + defs.AstNode.type_id]
                    invoke sh_type_lanes
                    mem64[stack + frame.lanes] = r0

                    a0 := s_hp
                    a1 := s_hl
                    a2 := s_bp
                    addr.near @a3, s_rf_base
                    a4 = mem64[s_bp + defs.AstNode.val]
                    invoke emit_reflect_bind_line

                    a0 := s_hp
                    a1 := s_hl
                    a2 := s_bp
                    addr.near @a3, s_rf_words
                    a4 = mem64[stack + frame.lanes]
                    invoke emit_reflect_bind_line

                    a0 := s_hp
                    a1 := s_hl
                    a2 := s_bp
                    addr.near @a3, s_rf_end
                    a4 = mem64[s_bp + defs.AstNode.val]
                    t0 = mem64[stack + frame.lanes]
                    a4 += t0
                    invoke emit_reflect_bind_line
                end
                s_cur:32 = mem32[s_bp + defs.AstNode.next]
            end
        end
        ret
    end

// lookup_inline(ctx: arg0, ptr: arg1, len: arg2) -> (found: ret0, vreg: ret1)
// Searches only the active inline frame [ctx.inl_frame_base .. ctx.inl_cnt - 1]
lookup_inline:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_p @ abi.s1, s_l @ abi.s2, s_i @ abi.s3, s_ep @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_ctx := a0
			s_p := a1
			s_l := a2
			s_i = mem64[s_ctx + ShEmitCtx.inl_cnt]
			.lp:
			t1 = mem64[s_ctx + ShEmitCtx.inl_frame_base]
			if s_i <=u t1 then
				r0 = 0
				r1 = 0
				goto .ret
			end
			s_i -= 1
			t0 := s_i
			t0 <<= 5
			s_ep = mem64[s_ctx + ShEmitCtx.binds_ptr]
			s_ep += t0
			a0 := s_p
			a1 := s_l
			a2 = mem64[s_ep + ShInlineBind.name_ptr]
			a3 = mem64[s_ep + ShInlineBind.name_len]
			invoke sys.streq_slice
			if r0 ~= 0 then
				r0 = 1
				r1 = mem64[s_ep + ShInlineBind.vreg]
				goto .ret
			end
			goto .lp
		.ret:
		end
		ret
	end

// push_loc_sym(ctx: arg0, sym_id: arg1, state)
// Uncapped arena-backed dynamic u32 array for top-level shader locals (starts at 64 entries)
push_loc_sym:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_sym @ abi.s1, s_old @ abi.s2, s_cnt @ abi.s3, s_cap @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_ctx := a0
			s_sym := a1
			s_cnt = mem64[s_ctx + ShSemaCtx.num_loc_syms]
			s_cap = mem64[s_ctx + ShSemaCtx.cap_loc_syms]
			if s_cnt >=u s_cap then
				s_old = mem64[s_ctx + ShSemaCtx.loc_syms_ptr]
				if s_cap == 0 then
					s_cap = 64
				else
					s_cap <<= 1
				end
				a0 := s_cap
				a0 <<= 2
				invoke sys.alloc
				t0 = 0
				while t0 <u s_cnt do
					t1:32 = mem32[s_old + t0 * 4]
					mem32[r0 + t0 * 4] = t1:32
					t0 += 1
				end
				mem64[s_ctx + ShSemaCtx.loc_syms_ptr] = r0
				mem64[s_ctx + ShSemaCtx.cap_loc_syms] = s_cap
			end
			t0 = mem64[s_ctx + ShSemaCtx.loc_syms_ptr]
			mem32[t0 + s_cnt * 4] = s_sym:32
			s_cnt += 1
			mem64[s_ctx + ShSemaCtx.num_loc_syms] = s_cnt
		end
		ret
	end

// push_inline_bind(ctx: arg0, name_ptr: arg1, name_len: arg2, vreg: arg3, tid: arg4, state)
// Uncapped arena-backed dynamic ShInlineBind array (starts at 16 entries * 32B)
push_inline_bind:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_np @ abi.s1, s_nl @ abi.s2, s_vr @ abi.s3, s_tid @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(oldp: u64, cnt: u64, ncap: u64), align 16
			s_ctx := a0
			s_np := a1
			s_nl := a2
			s_vr := a3
			s_tid := a4
			t0 = mem64[s_ctx + ShEmitCtx.inl_cnt]
			t1 = mem64[s_ctx + ShEmitCtx.inl_cap]
			mem64[stack + frame.cnt] = t0
			if t0 >=u t1 then
				a0 = mem64[s_ctx + ShEmitCtx.binds_ptr]
				mem64[stack + frame.oldp] = a0
				if t1 == 0 then
					t1 = 16
				else
					t1 <<= 1
				end
				mem64[stack + frame.ncap] = t1
				a0 := t1
				a0 <<= 5
				invoke sys.alloc
				a1 = mem64[stack + frame.oldp]
				a2 = mem64[stack + frame.cnt]
				a2 <<= 2 // 4 qwords per 32B ShInlineBind
				t0 = 0
				while t0 <u a2 do
					t1 = mem64[a1 + t0 * 8]
					mem64[r0 + t0 * 8] = t1
					t0 += 1
				end
				mem64[s_ctx + ShEmitCtx.binds_ptr] = r0
				t1 = mem64[stack + frame.ncap]
				mem64[s_ctx + ShEmitCtx.inl_cap] = t1
			end
			t0 = mem64[stack + frame.cnt]
			t1 := t0
			t1 += 1
			mem64[s_ctx + ShEmitCtx.inl_cnt] = t1
			t0 <<= 5
			t1 = mem64[s_ctx + ShEmitCtx.binds_ptr]
			t1 += t0
			mem64[t1 + ShInlineBind.name_ptr] = s_np
			mem64[t1 + ShInlineBind.name_len] = s_nl
			mem64[t1 + ShInlineBind.vreg] = s_vr
			mem64[t1 + ShInlineBind.type_id] = s_tid
		end
		ret
	end

// resolve_buf_access(nid: arg0, state) -> (idx_nid: ret0, extra_bytes: ret1)
// Walks nested NK_FIELD (op==3) and NK_INDEX (op==4) down to a SYMK_SH_BUFFER NK_INDEX (op==0) base,
// accumulating byte offsets for e.g. verts[i].sub.x or verts[i].arr[2].y!
resolve_buf_access:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let s_nid @ abi.s0, s_np @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			if a0 == 0 then
				r0 = 0
				r1 = 0
				goto .ret
			end
			s_nid := a0
			invoke parser.node_ptr
			s_np := r0
			t0:32 = mem32[s_np + defs.AstNode.kind]
			if t0 == defs.NK_INDEX then
				t1:32 = mem32[s_np + defs.AstNode.op]
				if t1 == 0 then
					// Direct buffer index buf[i]
					r0 := s_nid
					r1 = 0
					goto .ret
				elseif t1 == 4 then
					a0:32 = mem32[s_np + defs.AstNode.a]
					invoke resolve_buf_access
					if r0 ~= 0 then
						t0 = mem64[s_np + defs.AstNode.val]
						t0 <<= 2
						r1 += t0
						goto .ret
					end
				end
			elseif t0 == defs.NK_FIELD then
				t1:32 = mem32[s_np + defs.AstNode.op]
				if t1 == 3 then
					a0:32 = mem32[s_np + defs.AstNode.a]
					invoke resolve_buf_access
					if r0 ~= 0 then
						t0 = mem64[s_np + defs.AstNode.val]
						t0 <<= 2
						r1 += t0
						goto .ret
					end
				end
			end
			r0 = 0
			r1 = 0
		.ret:
		end
		ret
	end

// is_float_lit_bits(nid: arg0, bits: arg1, state) -> bool: ret0
is_float_lit_bits:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let s_bits @ abi.s0
		frame save abi.lr, abi.s0, align 16
			if a0 == 0 then
				r0 = 0
				goto .ret
			end
			s_bits := a1
			invoke parser.node_ptr
			t0:32 = mem32[r0 + defs.AstNode.kind]
			if t0 == defs.NK_FLOAT_LIT then
				t0:32 = mem32[r0 + defs.AstNode.a]
				if t0 == s_bits then
					r0 = 1
					goto .ret
				end
			end
			r0 = 0
		.ret:
		end
		ret
	end

// try_const_imm(nid: arg0, state) -> (kind: ret0 [0=no, 1=int32, 2=f32bits], val: ret1)
try_const_imm:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let s_np @ abi.s0
		frame save abi.lr, abi.s0, align 16
			if a0 == 0 then
				r0 = 0
				r1 = 0
				goto .ret
			end
			invoke parser.node_ptr
			s_np := r0
			t0:32 = mem32[s_np + defs.AstNode.kind]
			if t0 == defs.NK_INT_LIT then
				r1 = mem64[s_np + defs.AstNode.val]
				r1:32 := r1:32
				r0 = 1
				goto .ret
			elseif t0 == defs.NK_FLOAT_LIT then
				r1:32 = mem32[s_np + defs.AstNode.a]
				r0 = 2
				goto .ret
			elseif t0 == defs.NK_IDENT then
				a0:32 = mem32[s_np + defs.AstNode.d]
				if a0 ~= 0 then
					invoke sema.sym_ptr
					t1:32 = mem32[r0 + defs.Sym.kind]
					if t1 == defs.SYMK_CONST then
						r1 = mem64[r0 + defs.Sym.val]
						r1:32 := r1:32
						r0 = 1
						goto .ret
					end
				end
			elseif t0 == defs.NK_UNARY then
				a0:32 = mem32[s_np + defs.AstNode.a]
				if a0 ~= 0 then
					invoke parser.node_ptr
					t0:32 = mem32[r0 + defs.AstNode.kind]
					t1:32 = mem32[s_np + defs.AstNode.op]
					if t1 == defs.OP_NEG then
						if t0 == defs.NK_INT_LIT then
							r1 = mem64[r0 + defs.AstNode.val]
							r1:32 = -r1:32
							r0 = 1
							goto .ret
						elseif t0 == defs.NK_FLOAT_LIT then
							r1:32 = mem32[r0 + defs.AstNode.a]
							movi @t0, 0x80000000
							r1:32 ^= t0:32
							r0 = 2
							goto .ret
						end
					elseif t1 == defs.OP_BITNOT then
						if t0 == defs.NK_INT_LIT then
							r1 = mem64[r0 + defs.AstNode.val]
							r1:32 = ~r1:32
							r0 = 1
							goto .ret
						end
					end
				end
			end
			r0 = 0
			r1 = 0
		.ret:
		end
		ret
	end

// ---- Sema Pass 1c: Header & Emit Validation ----

// check_header(shader_nid: arg0)
check_header:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let s_np @ abi.s0, s_mp @ abi.s1, s_cur @ abi.s2, s_bp @ abi.s3, s_line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lx: u64, ly: u64, lz: u64, mv: u64, shb: u64, buf_m: u64, tex_m: u64, mrt_m: u64, uni_m: u64), align 16
			invoke parser.node_ptr
			s_np := r0
			s_line:32 = mem32[s_np + defs.AstNode.line]
			t0 = 0
			mem64[stack + frame.buf_m] = t0
			mem64[stack + frame.tex_m] = t0
			mem64[stack + frame.mrt_m] = t0
			mem64[stack + frame.uni_m] = t0
			a0:32 = mem32[s_np + defs.AstNode.c]
			if a0 ~= 0 then
				invoke parser.node_ptr
				s_mp := r0

				// Evaluate lx, ly, lz only for compute stage
				t0:32 = mem32[s_np + defs.AstNode.op]
				if t0 ~= defs.SH_STAGE_COMPUTE then
					goto .skip_loc_chk
				end

				// Evaluate lx, ly, lz
				t0 = 1
				mem64[stack + frame.lx] = t0
				mem64[stack + frame.ly] = t0
				mem64[stack + frame.lz] = t0
				a0:32 = mem32[s_mp + defs.AstNode.a]
				if a0 ~= 0 then
					invoke sema.eval_const_expr
					if r1 == 0 then
						goto .bad_loc
					end
					mem64[stack + frame.lx] = r0
				end
				a0:32 = mem32[s_mp + defs.AstNode.b]
				if a0 ~= 0 then
					invoke sema.eval_const_expr
					if r1 == 0 then
						goto .bad_loc
					end
					mem64[stack + frame.ly] = r0
				end
				a0:32 = mem32[s_mp + defs.AstNode.c]
				if a0 ~= 0 then
					invoke sema.eval_const_expr
					if r1 == 0 then
						goto .bad_loc
					end
					mem64[stack + frame.lz] = r0
				end

				// Validate 1..1024 and product <= 1024
				t0 = mem64[stack + frame.lx]
				if t0 == 0 then
					goto .bad_loc
				end
				if t0 >u 1024 then
					goto .bad_loc
				end
				t1 = mem64[stack + frame.ly]
				if t1 == 0 then
					goto .bad_loc
				end
				if t1 >u 1024 then
					goto .bad_loc
				end
				t0 *= t1
				t1 = mem64[stack + frame.lz]
				if t1 == 0 then
					goto .bad_loc
				end
				if t1 >u 1024 then
					goto .bad_loc
				end
				t0 *= t1
				if t0 >u 1024 then
					goto .bad_loc
				end
				goto .loc_ok
			.bad_loc:
				a0 := s_line
				addr.near @a1, m_bad_local_dim
				invoke sys.diag_err
			.loc_ok:
				t0 = mem64[stack + frame.lx]
				mem32[s_mp + defs.AstNode.a] = t0:32
				t0 = mem64[stack + frame.ly]
				mem32[s_mp + defs.AstNode.b] = t0:32
				t0 = mem64[stack + frame.lz]
				mem32[s_mp + defs.AstNode.c] = t0:32
			.skip_loc_chk:

				// Optional max_vregs=N
				t0:32 = mem32[s_mp + defs.AstNode.flags]
				t0 &= defs.SHM_HAS_MAX_VREGS
				if t0 ~= 0 then
					a0:32 = mem32[s_mp + defs.AstNode.d]
					invoke sema.eval_const_expr
					mem64[stack + frame.mv] = r0
					if r1 == 0 then
						a0 := s_line
						addr.near @a1, m_bad_max_vregs
						invoke sys.diag_err
					elseif r0 == 0 then
						a0 := s_line
						addr.near @a1, m_bad_max_vregs
						invoke sys.diag_err
					elseif r0 >u 128 then
						a0 := s_line
						addr.near @a1, m_bad_max_vregs
						invoke sys.diag_err
					end
					t0 = mem64[stack + frame.mv]
					mem32[s_mp + defs.AstNode.d] = t0:32
				end

				// Optional shared=B
				t0:32 = mem32[s_mp + defs.AstNode.flags]
				t0 &= defs.SHM_HAS_SHARED
				if t0 ~= 0 then
					a0:32 = mem32[s_mp + defs.AstNode.op]
					invoke sema.eval_const_expr
					mem64[stack + frame.shb] = r0
					if r1 == 0 then
						a0 := s_line
						addr.near @a1, m_bad_shared
						invoke sys.diag_err
					else
						t0 := r0
						t0 &= 3
						if t0 ~= 0 then
							a0 := s_line
							addr.near @a1, m_bad_shared
							invoke sys.diag_err
						else
							movi @t1, 32768
							if r0 >u t1 then
								a0 := s_line
								addr.near @a1, m_bad_shared
								invoke sys.diag_err
							end
						end
					end
					t0 = mem64[stack + frame.shb]
					mem32[s_mp + defs.AstNode.op] = t0:32
				end
			end

			// Resolve binding types and slots
			s_cur:32 = mem32[s_np + defs.AstNode.a]
			while s_cur ~= 0 do
				a0 := s_cur
				invoke parser.node_ptr
				s_bp := r0
				s_line:32 = mem32[s_bp + defs.AstNode.line]

				t0:32 = mem32[s_bp + defs.AstNode.op]
				if t0 == defs.SHB_TEXTURE then
					a0:32 = mem32[s_bp + defs.AstNode.b]
					invoke sema.eval_const_expr
					mem64[s_bp + defs.AstNode.val] = r0
					if r1 == 0 then
						a0 := s_line
						addr.near @a1, m_bad_tex_slot
						invoke sys.diag_err
					elseif r0 >u 15 then
						a0 := s_line
						addr.near @a1, m_bad_tex_slot
						invoke sys.diag_err
					else
						t0 = 1
						t0 <<= r0
						t1 = mem64[stack + frame.tex_m]
						a0 := t1
						a0 &= t0
						if a0 ~= 0 then
							a0 := s_line
							addr.near @a1, m_dup_sh_slot
							invoke sys.diag_err
						else
							t1 |= t0
							mem64[stack + frame.tex_m] = t1
						end
					end
					s_cur:32 = mem32[s_bp + defs.AstNode.next]
					continue
				elseif t0 == defs.SHB_MRT then
					t1:32 = mem32[s_np + defs.AstNode.op]
					if t1 ~= defs.SH_STAGE_FRAGMENT then
						a0 := s_line
						addr.near @a1, m_bad_sh_stage
						invoke sys.diag_err
					end
					a0 = mem64[s_bp + defs.AstNode.ptr]
					a1 = mem64[s_bp + defs.AstNode.len]
					invoke is_valid_mrt_fmt
					if r0 == 0 then
						a0 := s_line
						addr.near @a1, m_bad_mrt_fmt
						invoke sys.diag_err
					end
					a0:32 = mem32[s_bp + defs.AstNode.b]
					invoke sema.eval_const_expr
					mem64[s_bp + defs.AstNode.val] = r0
					if r1 == 0 then
						a0 := s_line
						addr.near @a1, m_bad_buf_slot
						invoke sys.diag_err
					elseif r0 >u 3 then
						a0 := s_line
						addr.near @a1, m_bad_buf_slot
						invoke sys.diag_err
					else
						t0 = 1
						t0 <<= r0
						t1 = mem64[stack + frame.mrt_m]
						a0 := t1
						a0 &= t0
						if a0 ~= 0 then
							a0 := s_line
							addr.near @a1, m_dup_sh_slot
							invoke sys.diag_err
						else
							t1 |= t0
							mem64[stack + frame.mrt_m] = t1
						end
					end
					s_cur:32 = mem32[s_bp + defs.AstNode.next]
					continue
				elseif t0 == defs.SHB_INPUT then
					goto .chk_io_bind
				elseif t0 == defs.SHB_OUTPUT then
				.chk_io_bind:
					a0:32 = mem32[s_bp + defs.AstNode.a]
					invoke sema.resolve_type
					mem32[s_bp + defs.AstNode.type_id] = r0:32
					a0:32 = mem32[s_bp + defs.AstNode.b]
					if a0 ~= 0 then
						invoke parser.node_ptr
						a1 = mem64[r0 + defs.AstNode.len]
						a0 = mem64[r0 + defs.AstNode.ptr]
						invoke lookup_sh_semantic
						mem32[s_bp + defs.AstNode.flags] = r0:32
						if r0 == defs.SHSEM_NONE then
							a0 := s_line
							addr.near @a1, m_bad_sys_id
							invoke sys.diag_err
						else
							// Stage & direction validation (t0 = sem, t1 = stage, a0 = bind_op)
							t0 := r0
							t1:32 = mem32[s_np + defs.AstNode.op]
							a0:32 = mem32[s_bp + defs.AstNode.op]
							if t0 >=u defs.SHSEM_IN_POS then
								if t0 <=u defs.SHSEM_INSTANCE_ID then
									if t1 ~= defs.SH_STAGE_VERTEX then
										goto .bad_io_stage
									end
									if a0 ~= defs.SHB_INPUT then
										goto .bad_io_stage
									end
									goto .io_sem_done
								end
							end
							if t0 == defs.SHSEM_CLIP_POS then
								if t1 ~= defs.SH_STAGE_VERTEX then
									goto .bad_io_stage
								end
								if a0 ~= defs.SHB_OUTPUT then
									goto .bad_io_stage
								end
							elseif t0 == defs.SHSEM_PRIM_ID then
								if t1 ~= defs.SH_STAGE_FRAGMENT then
									goto .bad_io_stage
								end
								if a0 ~= defs.SHB_INPUT then
									goto .bad_io_stage
								end
							elseif t0 == defs.SHSEM_VARYINGS then
								if a0 == defs.SHB_INPUT then
									if t1 ~= defs.SH_STAGE_FRAGMENT then
										goto .bad_io_stage
									end
								else
									if t1 ~= defs.SH_STAGE_VERTEX then
										goto .bad_io_stage
									end
								end
							elseif t0 >=u defs.SHSEM_MRT0 then
								if t1 ~= defs.SH_STAGE_FRAGMENT then
									goto .bad_io_stage
								end
								if a0 ~= defs.SHB_OUTPUT then
									goto .bad_io_stage
								end
							end
							goto .io_sem_done
						.bad_io_stage:
							a0 := s_line
							addr.near @a1, m_bad_sh_stage
							invoke sys.diag_err
						.io_sem_done:
						end
					end
					s_cur:32 = mem32[s_bp + defs.AstNode.next]
					continue
				end

				a0:32 = mem32[s_bp + defs.AstNode.a]
				invoke sema.resolve_type
				mem32[s_bp + defs.AstNode.type_id] = r0:32
				a0 := r0
				invoke sh_type_lanes
				mem64[stack + frame.shb] = r0 // word count (lanes)
				if r0 == 0 then
					a0 := s_line
					addr.near @a1, m_bad_sh_ty
					invoke sys.diag_err
				end

				a0:32 = mem32[s_bp + defs.AstNode.b]
				invoke sema.eval_const_expr
				mem64[s_bp + defs.AstNode.val] = r0
				t0:32 = mem32[s_bp + defs.AstNode.op]
				if t0 == defs.SHB_UNIFORM then
					if r1 == 0 then
						a0 := s_line
						addr.near @a1, m_bad_uni_slot
						invoke sys.diag_err
					elseif r0 >=u 64 then
						a0 := s_line
						addr.near @a1, m_bad_uni_slot
						invoke sys.diag_err
					else
						mem64[stack + frame.mv] = r0 // base slot
						t1 = mem64[stack + frame.shb]
						t0 := r0
						t0 += t1
						if t0 >u 64 then
							a0 := s_line
							addr.near @a1, m_bad_uni_slot
							invoke sys.diag_err
						else
							// Mark lanes bits [mv .. mv + shb - 1] in uni_m
							a1 = 0
							.uni_m_lp:
							t1 = mem64[stack + frame.shb]
							if a1 >=u t1 then
								goto .uni_m_done
							end
							t0 = 1
							a0 = mem64[stack + frame.mv]
							a0 += a1
							t0 <<= a0
							t1 = mem64[stack + frame.uni_m]
							a0 := t1
							a0 &= t0
							if a0 ~= 0 then
								a0 := s_line
								addr.near @a1, m_dup_sh_slot
								invoke sys.diag_err
								goto .uni_m_done
							end
							t1 |= t0
							mem64[stack + frame.uni_m] = t1
							a1 += 1
							goto .uni_m_lp
							.uni_m_done:
						end
					end
				else
					if r1 == 0 then
						a0 := s_line
						addr.near @a1, m_bad_buf_slot
						invoke sys.diag_err
					elseif r0 >u 7 then
						a0 := s_line
						addr.near @a1, m_bad_buf_slot
						invoke sys.diag_err
					else
						t0 = 1
						t0 <<= r0
						t1 = mem64[stack + frame.buf_m]
						a0 := t1
						a0 &= t0
						if a0 ~= 0 then
							a0 := s_line
							addr.near @a1, m_dup_sh_slot
							invoke sys.diag_err
						else
							t1 |= t0
							mem64[stack + frame.buf_m] = t1
						end
					end
				end

				s_cur:32 = mem32[s_bp + defs.AstNode.next]
			end
			a0:32 = mem32[s_np + defs.AstNode.a]
			a1:32 = mem32[s_np + defs.AstNode.b]
			if a0 ~= 0 then
				if a1 ~= 0 then
					invoke scan_tex_uses
				end
			end
		end
		ret
	end

// check_emit(emit_nid: arg0)
check_emit:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_np @ abi.s0, s_line @ abi.s1, s_sid @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            invoke parser.node_ptr
            s_np := r0
            s_line:32 = mem32[s_np + defs.AstNode.line]

            // Lookup shader symbol
            a0:32 = mem32[s_np + defs.AstNode.a]
            if a0 == 0 then
                a0 := s_line
                addr.near @a1, m_unk_shader
                invoke sys.diag_err
                goto .chk_tgt
            end
            invoke parser.node_ptr
            a1 = mem64[r0 + defs.AstNode.len]
            a0 = mem64[r0 + defs.AstNode.ptr]
            invoke sema.lookup_sym
            if r0 == 0 then
                a0 := s_line
                addr.near @a1, m_unk_shader
                invoke sys.diag_err
                goto .chk_tgt
            end
            s_sid := r0
            a0 := s_sid
            invoke sema.sym_ptr
            t0:32 = mem32[r0 + defs.Sym.kind]
            if t0 ~= defs.SYMK_SHADER then
                a0 := s_line
                addr.near @a1, m_unk_shader
                invoke sys.diag_err
                goto .chk_tgt
            end
            mem32[s_np + defs.AstNode.d] = s_sid:32

        .chk_tgt:
            t0:32 = mem32[s_np + defs.AstNode.op]
            if t0 == 0 then
                a0:32 = mem32[s_np + defs.AstNode.b]
                if a0 == 0 then
                    a0 := s_line
                    addr.near @a1, m_unk_sh_tgt
                    invoke sys.diag_err
                else
                    invoke parser.node_ptr
                    a1 = mem64[r0 + defs.AstNode.len]
                    a0 = mem64[r0 + defs.AstNode.ptr]
                    invoke is_valid_target
                    if r0 == 0 then
                        a0 := s_line
                        addr.near @a1, m_unk_sh_tgt
                        invoke sys.diag_err
                    end
                end
            end
        end
        ret
    end

// ---- Sema Pass 2: Shader Body Type Checking & Vreg Budget Verification ----

// check_expr(nid: arg0, ctx: arg1) -> (tid: ret0, temps: ret1)
check_expr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_np @ abi.s0, s_ctx @ abi.s1, s_kind @ abi.s2, s_line @ abi.s3, s_tmp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lt: u64, rt: u64, ltmp: u64, rtmp: u64, pcur: u64, acur: u64, fn_sym: u64, maxt: u64, sv_inh: u64, sv_hrt: u64, sv_pnode: u64, sv_sidx: u64, sv_bary: u64, sv_mod: u64), align 16
            if a0 == 0 then
                r0 = 0
                r1 = 0
                goto .ret
            end
            s_ctx := a1
            invoke parser.node_ptr
            s_np := r0
            s_kind:32 = mem32[s_np + defs.AstNode.kind]
            s_line:32 = mem32[s_np + defs.AstNode.line]

            if s_kind == defs.NK_INT_LIT then
                t0 = defs.TY_ID_UNTYPED_INT
                mem32[s_np + defs.AstNode.type_id] = t0:32
                r0 = defs.TY_ID_UNTYPED_INT
                r1 = 0
                goto .ret
            end

            if s_kind == defs.NK_FLOAT_LIT then
                t0 = defs.TY_ID_UNTYPED_FLOAT
                mem32[s_np + defs.AstNode.type_id] = t0:32
                r0 = defs.TY_ID_UNTYPED_FLOAT
                r1 = 0
                goto .ret
            end

            if s_kind == defs.NK_BOOL_LIT then
                t0 = defs.TY_ID_BOOL
                mem32[s_np + defs.AstNode.type_id] = t0:32
                r0 = defs.TY_ID_BOOL
                r1 = 0
                goto .ret
            end

            if s_kind == defs.NK_IDENT then
                a0 = mem64[s_np + defs.AstNode.ptr]
                a1 = mem64[s_np + defs.AstNode.len]
                invoke sema.lookup_sym
                if r0 == 0 then
                    t0 = mem64[s_ctx + ShSemaCtx.cur_mod_sym]
                    if t0 ~= 0 then
                        a0 := t0
                        a1 = mem64[s_np + defs.AstNode.ptr]
                        a2 = mem64[s_np + defs.AstNode.len]
                        invoke _lookup_mod_helper
                    else
                        r0 = 0
                    end
                end
                if r0 == 0 then
                    a0 := s_line
                    addr.near @a1, sema.m_unk_ident
                    invoke sys.diag_err
                    r0 = 0
                    r1 = 0
                    goto .ret
                end
                mem32[s_np + defs.AstNode.d] = r0:32
                a0 := r0
                invoke sema.sym_ptr
                s_tmp := r0
                t0:32 = mem32[s_tmp + defs.Sym.kind]
                if t0 == defs.SYMK_SH_BUFFER then
                    a0 := s_line
                    addr.near @a1, m_buf_noindex
                    invoke sys.diag_err
                    r0 = 0
                    r1 = 0
                    goto .ret
                end
                if t0 == defs.SYMK_LOCAL then
                    // Record liveness last_use = max(last_use, ctx.stmt_idx)
                    t0 = mem64[s_ctx + ShSemaCtx.stmt_idx]
                    t1 = mem64[s_tmp + defs.Sym.val]
                    a0 := t1
                    a0 >>= 32
                    if t0 >u a0 then
                        t1:32 = t1:32
                        t0 <<= 32
                        t1 |= t0
                        mem64[s_tmp + defs.Sym.val] = t1
                    end
                    goto .id_ok
                end
                if t0 == defs.SYMK_SH_UNIFORM then
                    goto .id_ok
                end
                if t0 == defs.SYMK_SH_INPUT then
                    // C9: mark all sh_type_lanes bits in bary_used_mask when referencing @ varyings input
                    t0:32 = mem32[s_tmp + defs.Sym.flags]
                    if t0 == defs.SHSEM_VARYINGS then
                        a0:32 = mem32[s_tmp + defs.Sym.type_id]
                        invoke sh_type_lanes
                        if r0 <u 64 then
                            a2 = 1
                            a2 <<= r0
                        else
                            a2 = 0
                        end
                        a2 -= 1
                        t1 = mem64[s_ctx + ShSemaCtx.bary_used_mask]
                        t1 |= a2
                        mem64[s_ctx + ShSemaCtx.bary_used_mask] = t1
                    end
                    goto .id_ok
                end
                if t0 == defs.SYMK_SH_OUTPUT then
                    goto .id_ok
                end
                if t0 == defs.SYMK_SH_TEXTURE then
                    goto .id_ok
                end
                if t0 == defs.SYMK_CONST then
                    // M1: validate SYMK_CONST type is shader-compatible
                    a0:32 = mem32[s_tmp + defs.Sym.type_id]
                    invoke sh_type_lanes
                    if r0 == 0 then
                        a0 := s_line
                        addr.near @a1, m_bad_sh_ty
                        invoke sys.diag_err
                    end
                    goto .id_ok
                end
                a0 := s_line
                addr.near @a1, m_bad_sh_expr
                invoke sys.diag_err
                r0 = 0
                r1 = 0
                goto .ret
            .id_ok:
                r0:32 = mem32[s_tmp + defs.Sym.type_id]
                mem32[s_np + defs.AstNode.type_id] = r0:32
                r1 = 0
                goto .ret
            end

            // Builtin system IDs, varying struct fields (link.uv), and vector swizzles (tex.rgb1, pos.xyz1, pos.x)
            if s_kind == defs.NK_FIELD then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                s_tmp := r0
                t0:32 = mem32[s_tmp + defs.AstNode.kind]
                if t0 == defs.NK_IDENT then
                    a0 = mem64[s_tmp + defs.AstNode.ptr]
                    a1 = mem64[s_tmp + defs.AstNode.len]
                    invoke is_sys_base
                    if r0 ~= 0 then
                        a0 = mem64[s_np + defs.AstNode.ptr]
                        a1 = mem64[s_np + defs.AstNode.len]
                        invoke is_sys_comp
                        if r0 ~= 0 then
                            // H4: global_id / local_id / wg_id are valid in compute stage only
                            t0 = mem64[s_ctx + ShSemaCtx.stage]
                            if t0 ~= defs.SH_STAGE_COMPUTE then
                                a0 := s_line
                                addr.near @a1, m_bad_sh_stage
                                invoke sys.diag_err
                            end
                            t0 = 1
                            mem32[s_np + defs.AstNode.op] = t0:32
                            t0 = defs.TY_ID_U32
                            mem32[s_np + defs.AstNode.type_id] = t0:32
                            r0 = defs.TY_ID_U32
                            r1 = 0
                            goto .ret
                        end
                    end
                end
                // Save bary_used_mask before checking base so link.uv / v.xy marks only used lanes (C9)
                t0 = mem64[s_ctx + ShSemaCtx.bary_used_mask]
                mem64[stack + frame.sv_bary] = t0
                // Check base expression for varying struct field or vector swizzle
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                invoke check_expr
                mem64[stack + frame.lt] = r0
                mem64[stack + frame.pcur] = r1
                if r0 ~= 0 then
                    a0 := r0
                    invoke sema.type_ptr
                    t0:32 = mem32[r0 + defs.TypeDesc.kind]
                    if t0 == defs.TY_STRUCT then
                        a0 = mem64[stack + frame.lt]
                        a1 = mem64[s_np + defs.AstNode.ptr]
                        a2 = mem64[s_np + defs.AstNode.len]
                        invoke sema.lookup_field
                        if r0 ~= 0 then
                            mem32[s_np + defs.AstNode.d] = r0:32
                            a0 := r0
                            invoke sema.sym_ptr
                            t0 = 3
                            mem32[s_np + defs.AstNode.op] = t0:32
                            t1:32 = mem32[r0 + defs.Sym.slot]
                            t1 >>= 2
                            mem64[s_np + defs.AstNode.val] = t1
                            r0:32 = mem32[r0 + defs.Sym.type_id]
                            mem32[s_np + defs.AstNode.type_id] = r0:32
                            mem64[stack + frame.lt] = r0
                            // Track used @ varyings lanes in ctx.bary_used_mask
                            a0:32 = mem32[s_np + defs.AstNode.a]
                            invoke parser.node_ptr
                            t0:32 = mem32[r0 + defs.AstNode.kind]
                            if t0 == defs.NK_IDENT then
                                a0:32 = mem32[r0 + defs.AstNode.d]
                                if a0 ~= 0 then
                                    invoke sema.sym_ptr
                                    t0:32 = mem32[r0 + defs.Sym.kind]
                                    if t0 == defs.SYMK_SH_INPUT then
                                        t0:32 = mem32[r0 + defs.Sym.flags]
                                        if t0 == defs.SHSEM_VARYINGS then
                                            // Restore pre-base mask and mark only this field's lanes
                                            t0 = mem64[stack + frame.sv_bary]
                                            mem64[s_ctx + ShSemaCtx.bary_used_mask] = t0
                                            a0 = mem64[stack + frame.lt]
                                            invoke sh_type_lanes
                                            t0 = mem64[s_np + defs.AstNode.val]
                                            a1 = 0
                                            while a1 <u r0 do
                                                a2 = 1
                                                t1 := t0
                                                t1 += a1
                                                if t1 >=u 64 then
                                                    break
                                                end
                                                a2 <<= t1
                                                t1 = mem64[s_ctx + ShSemaCtx.bary_used_mask]
                                                t1 |= a2
                                                mem64[s_ctx + ShSemaCtx.bary_used_mask] = t1
                                                a1 += 1
                                            end
                                        end
                                    end
                                end
                            end
                            r0 = mem64[stack + frame.lt]
                            r1 = mem64[stack + frame.pcur]
                            goto .ret
                        end
                    elseif t0 == defs.TY_VEC then
                        a2:32 = mem32[r0 + defs.TypeDesc.count]
                        a0 = mem64[s_np + defs.AstNode.ptr]
                        a1 = mem64[s_np + defs.AstNode.len]
                        invoke parse_sh_swizzle
                        if r1 ~= 0 then
                            t0 = 2
                            mem32[s_np + defs.AstNode.op] = t0:32
                            mem64[s_np + defs.AstNode.val] = r0
                            mem64[stack + frame.rtmp] = r1
                            // C9: if base is direct @ varyings input, mark only swizzled lanes < 4
                            a0:32 = mem32[s_np + defs.AstNode.a]
                            invoke parser.node_ptr
                            t0:32 = mem32[r0 + defs.AstNode.kind]
                            if t0 == defs.NK_IDENT then
                                a0:32 = mem32[r0 + defs.AstNode.d]
                                if a0 ~= 0 then
                                    invoke sema.sym_ptr
                                    t0:32 = mem32[r0 + defs.Sym.kind]
                                    if t0 == defs.SYMK_SH_INPUT then
                                        t0:32 = mem32[r0 + defs.Sym.flags]
                                        if t0 == defs.SHSEM_VARYINGS then
                                            t0 = mem64[stack + frame.sv_bary]
                                            mem64[s_ctx + ShSemaCtx.bary_used_mask] = t0
                                            a3 = mem64[s_np + defs.AstNode.val]
                                            a1 = 0
                                            a4 = mem64[stack + frame.rtmp]
                                            while a1 <u a4 do
                                                t0 := a3
                                                t0 &= 15
                                                a3 >>= 4
                                                if t0 <u 4 then
                                                    a2 = 1
                                                    a2 <<= t0
                                                    t1 = mem64[s_ctx + ShSemaCtx.bary_used_mask]
                                                    t1 |= a2
                                                    mem64[s_ctx + ShSemaCtx.bary_used_mask] = t1
                                                end
                                                a1 += 1
                                            end
                                        end
                                    end
                                end
                            end
                            a0 = mem64[stack + frame.lt]
                            invoke sh_vec_elem_type
                            if r0 == 0 then
                                r0 = defs.TY_ID_F32
                            end
                            a0 := r0
                            a1 = mem64[stack + frame.rtmp]
                            invoke sh_make_vec_type
                            mem32[s_np + defs.AstNode.type_id] = r0:32
                            mem64[stack + frame.lt] = r0
                            // Zero extra temps when base is a direct static vreg (or 1-lane swizzle of in_pos/col/uv)
                            a0:32 = mem32[s_np + defs.AstNode.a]
                            a1 = 0
                            invoke try_static_vreg
                            if r0 ~= 0 then
                                r0 = mem64[stack + frame.lt]
                                r1 = mem64[stack + frame.pcur]
                                goto .ret
                            end
                            r0 = mem64[stack + frame.lt]
                            r1 = mem64[stack + frame.pcur]
                            r1 += 4
                            goto .ret
                        end
                    end
                end
                a0 := s_line
                addr.near @a1, m_bad_sys_id
                invoke sys.diag_err
                r0 = 0
                r1 = 0
                goto .ret
            end

            // Buffer load: buf[idx]  |  Uniform array const index: u.mvp[k] or arr[k]
            if s_kind == defs.NK_INDEX then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                s_tmp := r0
                t0:32 = mem32[s_tmp + defs.AstNode.kind]
                if t0 == defs.NK_IDENT then
                    a0 = mem64[s_tmp + defs.AstNode.ptr]
                    a1 = mem64[s_tmp + defs.AstNode.len]
                    invoke sema.lookup_sym
                    if r0 ~= 0 then
                        mem64[stack + frame.fn_sym] = r0
                        a0 := r0
                        invoke sema.sym_ptr
                        t1:32 = mem32[r0 + defs.Sym.kind]
                        if t1 == defs.SYMK_SH_BUFFER then
                            t0 = mem64[stack + frame.fn_sym]
                            mem32[s_tmp + defs.AstNode.d] = t0:32
                            s_tmp := r0
                            // Reject reads from writeonly buffers!
                            t0:32 = mem32[s_tmp + defs.Sym.flags]
                            t0 &= defs.SHB_WRITEONLY
                            if t0 ~= 0 then
                                a0 := s_line
                                addr.near @a1, m_wo_read
                                invoke sys.diag_err
                            end
                            t0:32 = mem32[s_tmp + defs.Sym.type_id]
                            mem64[stack + frame.lt] = t0
                            t0 = 0
                            mem32[s_np + defs.AstNode.op] = t0:32
                            // Check index expression
                            a0:32 = mem32[s_np + defs.AstNode.b]
                            a1 := s_ctx
                            invoke check_expr
                            mem64[stack + frame.rtmp] = r1
                            if r0 ~= defs.TY_ID_U32 then
                                if r0 ~= defs.TY_ID_I32 then
                                    if r0 ~= defs.TY_ID_UNTYPED_INT then
                                        if r0 ~= 0 then
                                            a0 := s_line
                                            addr.near @a1, sema.m_bad_idx_ty
                                            invoke sys.diag_err
                                        end
                                    end
                                end
                            end
                            r0 = mem64[stack + frame.lt]
                            mem32[s_np + defs.AstNode.type_id] = r0:32
                            r1 = mem64[stack + frame.rtmp]
                            r1 += 3
                            goto .ret
                        end
                    end
                end
                // Otherwise check if base is a uniform/struct TY_ARRAY with constant index!
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                invoke check_expr
                mem64[stack + frame.lt] = r0
                mem64[stack + frame.rtmp] = r1
                if r0 ~= 0 then
                    a0 := r0
                    invoke sema.type_ptr
                    t0:32 = mem32[r0 + defs.TypeDesc.kind]
                    if t0 == defs.TY_ARRAY then
                        t1:32 = mem32[r0 + defs.TypeDesc.elem]
                        mem64[stack + frame.rt] = t1
                        t1:32 = mem32[r0 + defs.TypeDesc.count]
                        mem64[stack + frame.maxt] = t1
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        invoke sema.eval_const_expr
                        if r1 == 0 then
                            a0 := s_line
                            addr.near @a1, sema.m_bad_idx_ty
                            invoke sys.diag_err
                            r0 = 0
                        else
                            t1 = mem64[stack + frame.maxt]
                            if r0 >=u t1 then
                                a0 := s_line
                                addr.near @a1, sema.m_bad_index
                                invoke sys.diag_err
                                r0 = 0
                            end
                        end
                        mem64[stack + frame.pcur] = r0 // const index
                        a0 = mem64[stack + frame.rt]
                        invoke sh_type_lanes
                        if r0 == 0 then
                            r0 = 1
                        end
                        t0 = mem64[stack + frame.pcur]
                        t0 *= r0
                        mem64[s_np + defs.AstNode.val] = t0 // word offset
                        t0 = 4
                        mem32[s_np + defs.AstNode.op] = t0:32
                        r0 = mem64[stack + frame.rt]
                        mem32[s_np + defs.AstNode.type_id] = r0:32
                        r1 = mem64[stack + frame.rtmp]
                        goto .ret
                    end
                end
                a0 := s_line
                addr.near @a1, sema.m_bad_index
                invoke sys.diag_err
                r0 = 0
                r1 = 0
                goto .ret
            end

            // Unary: -x, ~x (supports scalars and vectors!)
            if s_kind == defs.NK_UNARY then
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                invoke check_expr
                mem64[stack + frame.lt] = r0
                mem64[stack + frame.ltmp] = r1
                a0 := r0
                invoke sh_vec_elem_type
                if r0 == 0 then
                    r0 = mem64[stack + frame.lt]
                end
                t0:32 = mem32[s_np + defs.AstNode.op]
                if t0 == defs.OP_NEG then
                    if r0 == defs.TY_ID_F32 then
                        goto .un_ok
                    end
                    if r0 == defs.TY_ID_UNTYPED_FLOAT then
                        goto .un_ok
                    end
                    if r0 == defs.TY_ID_I32 then
                        goto .un_ok
                    end
                    if r0 == defs.TY_ID_U32 then
                        goto .un_ok
                    end
                    if r0 == defs.TY_ID_UNTYPED_INT then
                        // H2: concretize unary '-' on untyped int literal to i32 so (-1) as f32 == -1.0 and (-1) < 0 is true!
                        t1 = defs.TY_ID_I32
                        mem64[stack + frame.lt] = t1
                        goto .un_ok
                    end
                elseif t0 == defs.OP_BITNOT then
                    if r0 == defs.TY_ID_U32 then
                        goto .un_ok
                    end
                    if r0 == defs.TY_ID_I32 then
                        goto .un_ok
                    end
                    if r0 == defs.TY_ID_UNTYPED_INT then
                        goto .un_ok
                    end
                elseif t0 == defs.OP_NOT then
                    if r0 == defs.TY_ID_BOOL then
                        goto .un_ok
                    end
                end
                t0 = mem64[stack + frame.lt]
                if t0 ~= 0 then
                    a0 := s_line
                    addr.near @a1, sema.m_bad_unary
                    invoke sys.diag_err
                end
                r0 = 0
                r1 = 1
                goto .ret
            .un_ok:
                r0 = mem64[stack + frame.lt]
                mem32[s_np + defs.AstNode.type_id] = r0:32
                // H1: scalar integer/bool unary evaluates operand into s_tb with tbase=s_tb+1 -> 1 + ltmp
                a0 := r0
                invoke sh_vec_elem_type
                if r0 == 0 then
                    t0 = mem64[stack + frame.lt]
                    if t0 ~= defs.TY_ID_F32 then
                        if t0 ~= defs.TY_ID_UNTYPED_FLOAT then
                            r0 := t0
                            r1 = mem64[stack + frame.ltmp]
                            r1 += 1
                            goto .ret
                        end
                    end
                end
                r0 = mem64[stack + frame.lt]
                r1 = mem64[stack + frame.ltmp]
                if r1 <u 1 then
                    r1 = 1
                end
                goto .ret
            end

            // Cast: x as u32|i32|f32
            if s_kind == defs.NK_CAST then
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                invoke check_expr
                mem64[stack + frame.lt] = r0
                mem64[stack + frame.ltmp] = r1
                if r0 ~= 0 then
                    if r0 ~= defs.TY_ID_UNTYPED_INT then
                        if r0 ~= defs.TY_ID_UNTYPED_FLOAT then
                            a0 := r0
                            invoke is_shader_scalar
                            if r0 == 0 then
                                a0 := s_line
                                addr.near @a1, sema.m_bad_cast
                                invoke sys.diag_err
                                r0 = 0
                                r1 = mem64[stack + frame.ltmp]
                                goto .ret
                            end
                        end
                    end
                end
                a0:32 = mem32[s_np + defs.AstNode.b]
                invoke sema.resolve_type
                mem64[stack + frame.rt] = r0
                a0 := r0
                invoke is_shader_scalar
                if r0 == 0 then
                    a0 := s_line
                    addr.near @a1, sema.m_bad_cast
                    invoke sys.diag_err
                    r0 = 0
                    r1 = mem64[stack + frame.ltmp]
                    goto .ret
                end
                r0 = mem64[stack + frame.rt]
                mem32[s_np + defs.AstNode.type_id] = r0:32
                r1 = mem64[stack + frame.ltmp]
                goto .ret
            end

            // Binary ALU & comparisons (supports scalars, vectors, scalar<->vector broadcast, and f32 division)
            if s_kind == defs.NK_BINARY then
                s_tmp:32 = mem32[s_np + defs.AstNode.op]

                // Shifts: a << k, a >> k (constant k in 0..31)
                if s_tmp == defs.OP_SHL then
                    goto .bin_shift
                end
                if s_tmp == defs.OP_SHR then
                    goto .bin_shift
                end
                goto .bin_nonshift

            .bin_shift:
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                invoke check_expr
                mem64[stack + frame.lt] = r0
                mem64[stack + frame.ltmp] = r1
                a0 := r0
                invoke sh_vec_elem_type
                if r0 == 0 then
                    r0 = mem64[stack + frame.lt]
                end
                if r0 ~= defs.TY_ID_U32 then
                    if r0 ~= defs.TY_ID_I32 then
                        if r0 ~= defs.TY_ID_UNTYPED_INT then
                            if r0 ~= 0 then
                                a0 := s_line
                                addr.near @a1, sema.m_bad_binary
                                invoke sys.diag_err
                            end
                        end
                    end
                end
                a0:32 = mem32[s_np + defs.AstNode.b]
                invoke sema.eval_const_expr
                if r1 == 0 then
                    a0 := s_line
                    addr.near @a1, m_bad_sh_shift
                    invoke sys.diag_err
                    r0 = 0
                elseif r0 >u 31 then
                    a0 := s_line
                    addr.near @a1, m_bad_sh_shift
                    invoke sys.diag_err
                    r0 = 0
                end
                mem64[s_np + defs.AstNode.val] = r0
                r0 = mem64[stack + frame.lt]
                mem32[s_np + defs.AstNode.type_id] = r0:32
                r1 = mem64[stack + frame.ltmp]
                goto .ret

            .bin_nonshift:
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                invoke check_expr
                mem64[stack + frame.lt] = r0
                mem64[stack + frame.ltmp] = r1

                a0:32 = mem32[s_np + defs.AstNode.b]
                a1 := s_ctx
                invoke check_expr
                mem64[stack + frame.rt] = r0
                mem64[stack + frame.rtmp] = r1

                a0 = mem64[stack + frame.lt]
                a1 = mem64[stack + frame.rt]
                invoke unify_binop_types
                if r0 == 0 then
                    t0 = mem64[stack + frame.lt]
                    t1 = mem64[stack + frame.rt]
                    if t0 ~= 0 then
                        if t1 ~= 0 then
                            a0 := s_line
                            addr.near @a1, sema.m_bad_binary
                            invoke sys.diag_err
                        end
                    end
                    r0 = 0
                    r1 = 2
                    goto .ret
                end
                mem64[stack + frame.pcur] = r0 // unified result type

                // Determine element type (scalar or vec element)
                a0 := r0
                invoke sh_vec_elem_type
                if r0 == 0 then
                    r0 = mem64[stack + frame.pcur]
                end
                mem64[stack + frame.acur] = r0 // element type

                // Comparisons: ==, ~=, <, <=, >, >= (scalar numeric only; ==/~= also allow bool)
                if s_tmp >=u defs.OP_EQ then
                    if s_tmp <=u defs.OP_GE then
                        a0 = mem64[stack + frame.pcur]
                        invoke concretize_type
                        mem64[stack + frame.acur] = r0
                        a0 := r0
                        invoke is_shader_scalar
                        if r0 == 0 then
                            t0 = mem64[stack + frame.acur]
                            if t0 == defs.TY_ID_BOOL then
                                if s_tmp == defs.OP_EQ then
                                    goto .cmp_ty_ok
                                elseif s_tmp == defs.OP_NEQ then
                                    goto .cmp_ty_ok
                                end
                            end
                            a0 := s_line
                            addr.near @a1, sema.m_bad_binary
                            invoke sys.diag_err
                            r0 = 0
                            r1 = 2
                            goto .ret
                        end
                    .cmp_ty_ok:
                        r0 = mem64[stack + frame.acur]
                        mem64[s_np + defs.AstNode.val] = r0
                        t0 = defs.TY_ID_BOOL
                        mem32[s_np + defs.AstNode.type_id] = t0:32
                        r0 = defs.TY_ID_BOOL
                        t0 = mem64[stack + frame.ltmp]
                        t0 += 1
                        t1 = mem64[stack + frame.rtmp]
                        t1 += 2
                        if t1 >u t0 then
                            t0 := t1
                        end
                        r1 := t0
                        goto .ret
                    end
                end

                // Logical and / or (bool only)
                if s_tmp == defs.OP_AND then
                    goto .bin_logic
                end
                if s_tmp == defs.OP_OR then
                .bin_logic:
                    t0 = mem64[stack + frame.pcur]
                    if t0 ~= defs.TY_ID_BOOL then
                        a0 := s_line
                        addr.near @a1, sema.m_bad_binary
                        invoke sys.diag_err
                        r0 = 0
                        r1 = 2
                        goto .ret
                    end
                    goto .bin_alu_ok
                end

                // Bitwise ops require integer element type (u32/i32/untyped_int)
                if s_tmp == defs.OP_BITAND then
                    goto .bin_bit
                end
                if s_tmp == defs.OP_BITOR then
                    goto .bin_bit
                end
                if s_tmp == defs.OP_BITXOR then
                    goto .bin_bit
                end
                if s_tmp == defs.OP_DIV then
                    t0 = mem64[stack + frame.acur]
                    if t0 == defs.TY_ID_F32 then
                        goto .bin_alu_ok
                    end
                    if t0 == defs.TY_ID_UNTYPED_FLOAT then
                        goto .bin_alu_ok
                    end
                    a0 := s_line
                    addr.near @a1, sema.m_bad_binary
                    invoke sys.diag_err
                    r0 = 0
                    r1 = 2
                    goto .ret
                end
                if s_tmp == defs.OP_ADD then
                    goto .bin_num
                end
                if s_tmp == defs.OP_SUB then
                    goto .bin_num
                end
                if s_tmp == defs.OP_MUL then
                .bin_num:
                    // H6: require numeric shader scalar element type (u32/i32/f32/untyped)
                    a0 = mem64[stack + frame.acur]
                    invoke concretize_type
                    a0 := r0
                    invoke is_shader_scalar
                    if r0 ~= 0 then
                        goto .bin_alu_ok
                    end
                end
                a0 := s_line
                addr.near @a1, sema.m_bad_binary
                invoke sys.diag_err
                r0 = 0
                r1 = 2
                goto .ret

            .bin_bit:
                // H6: bitwise ops require integer element type (u32/i32/untyped_int)
                a0 = mem64[stack + frame.acur]
                invoke concretize_type
                if r0 ~= defs.TY_ID_U32 then
                    if r0 ~= defs.TY_ID_I32 then
                        a0 := s_line
                        addr.near @a1, sema.m_bad_binary
                        invoke sys.diag_err
                        r0 = 0
                        r1 = 2
                        goto .ret
                    end
                end

            .bin_alu_ok:
                r0 = mem64[stack + frame.pcur]
                mem32[s_np + defs.AstNode.type_id] = r0:32
                a0 := r0
                invoke sh_vec_elem_type
                if r0 ~= 0 then
                    // Vector binary op temps: max(L_lhs + rtmp, ltmp, L_lhs + L_rhs + 1)
                    a0 = mem64[stack + frame.lt]
                    invoke sh_type_lanes
                    if r0 == 0 then
                        r0 = 1
                    end
                    mem64[stack + frame.maxt] = r0 // L_lhs
                    a0 = mem64[stack + frame.rt]
                    invoke sh_type_lanes
                    if r0 == 0 then
                        r0 = 1
                    end
                    a1 := r0                       // L_rhs
                    t0 = mem64[stack + frame.maxt] // L_lhs
                    t1 := t0
                    t1 += a1
                    t1 += 1                        // L_lhs + L_rhs + 1 (for OP_DIV scratch)
                    a0 = mem64[stack + frame.ltmp]
                    a0 += t0
                    if a0 >u t1 then
                        t1 := a0
                    end
                    a0 = mem64[stack + frame.rtmp]
                    a0 += t0
                    a0 += a1
                    if a0 >u t1 then
                        t1 := a0
                    end
                    r0 = mem64[stack + frame.pcur]
                    r1 := t1
                    goto .ret
                end
                // Exact scalar binary temp count (static operands use 0 temp slots)
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 = 0
                invoke try_static_vreg
                if r0 == 0 then
                    t0 = mem64[stack + frame.ltmp]
                    t0 += 1
                    t1 = 1
                else
                    t0 = 0
                    t1 = 0
                end
                mem64[stack + frame.maxt] = t0     // peak
                mem64[stack + frame.acur] = t1     // cursor after lhs
                a0:32 = mem32[s_np + defs.AstNode.b]
                a1 = 0
                invoke try_static_vreg
                t0 = mem64[stack + frame.maxt]
                if r0 == 0 then
                    t1 = mem64[stack + frame.rtmp]
                    a0 = mem64[stack + frame.acur]
                    t1 += a0
                    t1 += 1
                    if s_tmp == defs.OP_DIV then
                        t1 += 1
                    end
                    if t1 >u t0 then
                        t0 := t1
                    end
                elseif s_tmp == defs.OP_DIV then
                    a0 = mem64[stack + frame.acur]
                    a0 += 1
                    if a0 >u t0 then
                        t0 := a0
                    end
                end
                r0 = mem64[stack + frame.pcur]
                r1 := t0
                goto .ret
            end

            // Shared CPU/GPU helper function call (inlined during lowering, same-module OR imported mod.fn)
            if s_kind == defs.NK_CALL then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                s_tmp := r0
                t0:32 = mem32[s_tmp + defs.AstNode.kind]
                if t0 == defs.NK_FIELD then
                    t0 = 0
                    mem32[s_np + defs.AstNode.op] = t0:32
                    a0:32 = mem32[s_tmp + defs.AstNode.a]
                    invoke parser.node_ptr
                    t0:32 = mem32[r0 + defs.AstNode.kind]
                    if t0 ~= defs.NK_IDENT then
                        a0 := s_line
                        addr.near @a1, m_bad_sh_call
                        invoke sys.diag_err
                        r0 = 0
                        r1 = 0
                        goto .ret
                    end
                    a1 = mem64[r0 + defs.AstNode.len]
                    a0 = mem64[r0 + defs.AstNode.ptr]
                    invoke sema.lookup_sym
                    if r0 == 0 then
                        a0 := s_line
                        addr.near @a1, m_bad_sh_call
                        invoke sys.diag_err
                        r0 = 0
                        r1 = 0
                        goto .ret
                    end
                    mem64[stack + frame.lt] = r0
                    a0 := r0
                    invoke sema.sym_ptr
                    t0:32 = mem32[r0 + defs.Sym.kind]
                    if t0 ~= defs.SYMK_MODULE then
                        if t0 ~= defs.SYMK_NAMESPACE then
                            a0 := s_line
                            addr.near @a1, m_bad_sh_call
                            invoke sys.diag_err
                            r0 = 0
                            r1 = 0
                            goto .ret
                        end
                    end
                    a0 = mem64[stack + frame.lt]
                    a1 = mem64[s_tmp + defs.AstNode.ptr]
                    a2 = mem64[s_tmp + defs.AstNode.len]
                    invoke interop.lookup_mod_member
                    if r0 == 0 then
                        a0 := s_line
                        addr.near @a1, m_bad_sh_call
                        invoke sys.diag_err
                        r0 = 0
                        r1 = 0
                        goto .ret
                    end
                    goto .call_sym_resolved
                end
                if t0 ~= defs.NK_IDENT then
                    a0 := s_line
                    addr.near @a1, m_bad_sh_call
                    invoke sys.diag_err
                    r0 = 0
                    r1 = 0
                    goto .ret
                end
                a0 = mem64[s_tmp + defs.AstNode.ptr]
                a1 = mem64[s_tmp + defs.AstNode.len]
                invoke lookup_sh_intrinsic
                if r0 ~= SH_INTR_NONE then
                    mem32[s_np + defs.AstNode.op] = r0:32
                    mem64[stack + frame.fn_sym] = r0 // save intrinsic id
                    // Check arg count & types per intrinsic
                    t1:32 = mem32[s_np + defs.AstNode.c]
                    if r0 == SH_INTR_FSAT then
                        goto .chk_unary_f32
                    elseif r0 <=u SH_INTR_MAX_S32 then
                        // 2-arg binary: min_u32 / max_u32 / min_s32 / max_s32
                        if t1 ~= 2 then
                            a0 := s_line
                            addr.near @a1, sema.m_bad_argc
                            invoke sys.diag_err
                            r0 = 0
                            r1 = 0
                            goto .ret
                        end
                        t0 = mem64[stack + frame.fn_sym]
                        if t0 <=u SH_INTR_MAX_U32 then
                            t0 = defs.TY_ID_U32
                        else
                            t0 = defs.TY_ID_I32
                        end
                        mem64[stack + frame.lt] = t0
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        invoke check_expr
                        mem64[stack + frame.pcur] = r1
                        a1 := r0
                        a0 = mem64[stack + frame.lt]
                        invoke unify_types
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, sema.m_ty_mismatch
                            invoke sys.diag_err
                        end
                        a0 = mem64[stack + frame.acur]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.next]
                        a1 := s_ctx
                        invoke check_expr
                        mem64[stack + frame.rtmp] = r1
                        a1 := r0
                        a0 = mem64[stack + frame.lt]
                        invoke unify_types
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, sema.m_ty_mismatch
                            invoke sys.diag_err
                        end
                        t0 = mem64[stack + frame.pcur]
                        r1 = mem64[stack + frame.rtmp]
                        if r1 >u t0 then
                            t0 := r1
                        end
                        r1 := t0
                        r1 += 2
                        r0 = mem64[stack + frame.lt]
                        mem32[s_np + defs.AstNode.type_id] = r0:32
                        goto .ret
                    elseif r0 <=u SH_INTR_UNPACK_U4X8 then
                        // 2-arg imm: shr_s32(v, shift) / unpack_unorm4x8(v, lane)
                        if t1 ~= 2 then
                            a0 := s_line
                            addr.near @a1, sema.m_bad_argc
                            invoke sys.diag_err
                            r0 = 0
                            r1 = 0
                            goto .ret
                        end
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        invoke check_expr
                        mem64[stack + frame.pcur] = r1
                        a1 := r0
                        t0 = mem64[stack + frame.fn_sym]
                        if t0 == SH_INTR_SHR_S32 then
                            a0 = defs.TY_ID_I32
                        else
                            a0 = defs.TY_ID_U32
                        end
                        invoke unify_types
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, sema.m_ty_mismatch
                            invoke sys.diag_err
                        end
                        a0 = mem64[stack + frame.acur]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.next]
                        invoke sema.eval_const_expr
                        t0 = mem64[stack + frame.fn_sym]
                        if t0 == SH_INTR_SHR_S32 then
                            if r1 == 0 then
                                a0 := s_line
                                addr.near @a1, m_bad_sh_shift
                                invoke sys.diag_err
                                r0 = 0
                            elseif r0 >u 31 then
                                a0 := s_line
                                addr.near @a1, m_bad_sh_shift
                                invoke sys.diag_err
                                r0 = 0
                            end
                        else
                            if r1 == 0 then
                                a0 := s_line
                                addr.near @a1, m_bad_lane
                                invoke sys.diag_err
                                r0 = 0
                            elseif r0 >u 3 then
                                a0 := s_line
                                addr.near @a1, m_bad_lane
                                invoke sys.diag_err
                                r0 = 0
                            end
                        end
                        mem64[s_np + defs.AstNode.val] = r0
                        t0 = mem64[stack + frame.fn_sym]
                        if t0 == SH_INTR_SHR_S32 then
                            r0 = defs.TY_ID_I32
                        else
                            r0 = defs.TY_ID_F32
                        end
                        mem32[s_np + defs.AstNode.type_id] = r0:32
                        r1 = mem64[stack + frame.pcur]
                        r1 += 1
                        goto .ret
                    elseif r0 == SH_INTR_BFE_U32 then
                        // 3-arg: bfe_u32(v, off, width)
                        if t1 ~= 3 then
                            a0 := s_line
                            addr.near @a1, sema.m_bad_argc
                            invoke sys.diag_err
                            r0 = 0
                            r1 = 0
                            goto .ret
                        end
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        invoke check_expr
                        mem64[stack + frame.pcur] = r1
                        a1 := r0
                        a0 = defs.TY_ID_U32
                        invoke unify_types
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, sema.m_ty_mismatch
                            invoke sys.diag_err
                        end
                        a0 = mem64[stack + frame.acur]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.next]
                        mem64[stack + frame.acur] = a0
                        invoke sema.eval_const_expr
                        if r1 == 0 then
                            a0 := s_line
                            addr.near @a1, m_bad_bfe
                            invoke sys.diag_err
                            r0 = 0
                        elseif r0 >u 31 then
                            a0 := s_line
                            addr.near @a1, m_bad_bfe
                            invoke sys.diag_err
                            r0 = 0
                        end
                        mem64[s_np + defs.AstNode.val] = r0
                        a0 = mem64[stack + frame.acur]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.next]
                        invoke sema.eval_const_expr
                        if r1 == 0 then
                            a0 := s_line
                            addr.near @a1, m_bad_bfe
                            invoke sys.diag_err
                            r0 = 0
                        elseif r0 >u 31 then
                            a0 := s_line
                            addr.near @a1, m_bad_bfe
                            invoke sys.diag_err
                            r0 = 0
                        end
                        r0 <<= 8
                        t0 = mem64[s_np + defs.AstNode.val]
                        t0 |= r0
                        mem64[s_np + defs.AstNode.val] = t0
                        r0 = defs.TY_ID_U32
                        mem32[s_np + defs.AstNode.type_id] = r0:32
                        r1 = mem64[stack + frame.pcur]
                        r1 += 1
                        goto .ret
                    elseif r0 == SH_INTR_SAMPLE2D then
                        // sample2d(tex, uv: f32x2) OR sample2d(tex, u: f32, v: f32) -> f32x4
                        if t1 ~= 2 then
                            if t1 ~= 3 then
                                a0 := s_line
                                addr.near @a1, sema.m_bad_argc
                                invoke sys.diag_err
                                r0 = 0
                                r1 = 0
                                goto .ret
                            end
                        end
                        // Verify arg 0 is a declared SYMK_SH_TEXTURE binding
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        invoke check_expr
                        a0 = mem64[stack + frame.acur]
                        invoke parser.node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.kind]
                        t1:32 = mem32[r0 + defs.AstNode.next]
                        mem64[stack + frame.acur] = t1
                        if t0 ~= defs.NK_IDENT then
                            a0 := s_line
                            addr.near @a1, m_bad_sample_tex
                            invoke sys.diag_err
                        else
                            a0:32 = mem32[r0 + defs.AstNode.d]
                            if a0 == 0 then
                                a0 := s_line
                                addr.near @a1, m_bad_sample_tex
                                invoke sys.diag_err
                            else
                                mem64[stack + frame.pcur] = a0
                                invoke sema.sym_ptr
                                t0:32 = mem32[r0 + defs.Sym.kind]
                                if t0 ~= defs.SYMK_SH_TEXTURE then
                                    a0 := s_line
                                    addr.near @a1, m_bad_sample_tex
                                    invoke sys.diag_err
                                else
                                    a0 = mem64[s_ctx + ShSemaCtx.binds_head]
                                    a1 = mem64[stack + frame.pcur]
                                    a2 = SHB_FLG_SMP
                                    invoke mark_tex_use
                                end
                            end
                        end
                        // Check coordinate arg(s)
                        a0 = mem64[stack + frame.acur]
                        a1 := s_ctx
                        invoke check_expr
                        mem64[stack + frame.pcur] = r1
                        t1:32 = mem32[s_np + defs.AstNode.c]
                        if t1 == 2 then
                            if r0 ~= defs.TY_ID_F32X2 then
                                a0 := s_line
                                addr.near @a1, sema.m_ty_mismatch
                                invoke sys.diag_err
                            end
                        else
                            a1 := r0
                            a0 = defs.TY_ID_F32
                            invoke unify_types
                            if r0 == 0 then
                                a0 := s_line
                                addr.near @a1, sema.m_ty_mismatch
                                invoke sys.diag_err
                            end
                            a0 = mem64[stack + frame.acur]
                            invoke parser.node_ptr
                            a0:32 = mem32[r0 + defs.AstNode.next]
                            a1 := s_ctx
                            invoke check_expr
                            t0 = mem64[stack + frame.pcur]
                            if r1 >u t0 then
                                mem64[stack + frame.pcur] = r1
                            end
                            a1 := r0
                            a0 = defs.TY_ID_F32
                            invoke unify_types
                            if r0 == 0 then
                                a0 := s_line
                                addr.near @a1, sema.m_ty_mismatch
                                invoke sys.diag_err
                            end
                        end
                        r0 = defs.TY_ID_F32X4
                        mem32[s_np + defs.AstNode.type_id] = r0:32
                        r1 = mem64[stack + frame.pcur]
                        r1 += 6
                        goto .ret
                    elseif r0 == SH_INTR_BARY then
                        goto .chk_bary
                    elseif r0 == SH_INTR_BARY_LAST then
                    .chk_bary:
                        t0 = mem64[s_ctx + ShSemaCtx.stage]
                        if t0 ~= defs.SH_STAGE_FRAGMENT then
                            a0 := s_line
                            addr.near @a1, m_bad_sh_stage
                            invoke sys.diag_err
                        end
                        t0 = mem64[s_ctx + ShSemaCtx.has_vary_in]
                        if t0 ~= 0 then
                            a0 := s_line
                            addr.near @a1, m_bary_conflict
                            invoke sys.diag_err
                        end
                        t1:32 = mem32[s_np + defs.AstNode.c]
                        if t1 ~= 1 then
                            a0 := s_line
                            addr.near @a1, sema.m_bad_argc
                            invoke sys.diag_err
                            r0 = 0
                            r1 = 0
                            goto .ret
                        end
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        invoke sema.eval_const_expr
                        if r1 == 0 then
                            a0 := s_line
                            addr.near @a1, m_bad_bary_slot
                            invoke sys.diag_err
                            r0 = 0
                        elseif r0 >u 15 then
                            a0 := s_line
                            addr.near @a1, m_bad_bary_slot
                            invoke sys.diag_err
                            r0 = 0
                        end
                        mem64[s_np + defs.AstNode.val] = r0
                        r0 = defs.TY_ID_F32
                        mem32[s_np + defs.AstNode.type_id] = r0:32
                        r1 = 1
                        goto .ret
                    elseif r0 == SH_INTR_DDX then
                        goto .chk_deriv
                    elseif r0 == SH_INTR_DDY then
                    .chk_deriv:
                        t0 = mem64[s_ctx + ShSemaCtx.stage]
                        if t0 ~= defs.SH_STAGE_FRAGMENT then
                            a0 := s_line
                            addr.near @a1, m_bad_sh_stage
                            invoke sys.diag_err
                        end
                        t1:32 = mem32[s_np + defs.AstNode.c]
                        if t1 ~= 1 then
                            a0 := s_line
                            addr.near @a1, sema.m_bad_argc
                            invoke sys.diag_err
                            r0 = 0
                            r1 = 0
                            goto .ret
                        end
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        a1 := s_ctx
                        invoke check_expr
                        mem64[stack + frame.pcur] = r1
                        a1 := r0
                        a0 = defs.TY_ID_F32
                        invoke unify_types
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, sema.m_ty_mismatch
                            invoke sys.diag_err
                        end
                        r0 = defs.TY_ID_F32
                        mem32[s_np + defs.AstNode.type_id] = r0:32
                        r1 = mem64[stack + frame.pcur]
                        r1 += 1
                        goto .ret
                    elseif r0 == SH_INTR_PACK_U4X8 then
                        // SH_INTR_PACK_U4X8: pack_unorm4x8(r, g, b, a)
                        if t1 ~= 4 then
                            a0 := s_line
                            addr.near @a1, sema.m_bad_argc
                            invoke sys.diag_err
                            r0 = 0
                            r1 = 0
                            goto .ret
                        end
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.acur] = a0
                        t0 = 0
                        mem64[stack + frame.pcur] = t0
                        t1 = 0
                        while t1 <u 4 do
                            mem64[stack + frame.fn_sym] = t1
                            a0 = mem64[stack + frame.acur]
                            a1 := s_ctx
                            invoke check_expr
                            mem64[stack + frame.rtmp] = r1
                            a1 := r0
                            a0 = defs.TY_ID_F32
                            invoke unify_types
                            if r0 == 0 then
                                a0 := s_line
                                addr.near @a1, sema.m_ty_mismatch
                                invoke sys.diag_err
                            end
                            r1 = mem64[stack + frame.rtmp]
                            t0 = mem64[stack + frame.fn_sym]
                            r1 += t0
                            r1 += 1
                            t0 = mem64[stack + frame.pcur]
                            if r1 >u t0 then
                                mem64[stack + frame.pcur] = r1
                            end
                            a0 = mem64[stack + frame.acur]
                            invoke parser.node_ptr
                            t0:32 = mem32[r0 + defs.AstNode.next]
                            mem64[stack + frame.acur] = t0
                            t1 = mem64[stack + frame.fn_sym]
                            t1 += 1
                        end
                        r0 = defs.TY_ID_U32
                        mem32[s_np + defs.AstNode.type_id] = r0:32
                        r1 = mem64[stack + frame.pcur]
                        if r1 <u 4 then
                            r1 = 4
                        end
                        goto .ret
                    elseif r0 <=u SH_INTR_FLOG2 then
                    .chk_unary_f32:
                        // Polymorphic 1-arg f32 / f32x2..4: saturate/abs/sqrt/rsqrt/rcp/floor/fract/sin/cos/exp2/log2
                        if t1 ~= 1 then
                            a0 := s_line
                            addr.near @a1, sema.m_bad_argc
                            invoke sys.diag_err
                            r0 = 0
                            r1 = 0
                            goto .ret
                        end
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        a1 := s_ctx
                        invoke check_expr
                        mem64[stack + frame.lt] = r0
                        mem64[stack + frame.pcur] = r1
                        a0 := r0
                        invoke sh_vec_elem_type
                        if r0 == 0 then
                            r0 = mem64[stack + frame.lt]
                        end
                        a1 := r0
                        a0 = defs.TY_ID_F32
                        invoke unify_types
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, sema.m_ty_mismatch
                            invoke sys.diag_err
                            r0 = defs.TY_ID_F32
                        else
                            a0 = mem64[stack + frame.lt]
                            invoke concretize_type
                        end
                        mem32[s_np + defs.AstNode.type_id] = r0:32
                        r1 = mem64[stack + frame.pcur]
                        r1 += 4
                        goto .ret
                    elseif r0 <=u SH_INTR_F16_HI then
                        // f16_lo(u32) / f16_hi(u32) -> f32
                        if t1 ~= 1 then
                            a0 := s_line
                            addr.near @a1, sema.m_bad_argc
                            invoke sys.diag_err
                            r0 = 0
                            r1 = 0
                            goto .ret
                        end
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        a1 := s_ctx
                        invoke check_expr
                        mem64[stack + frame.pcur] = r1
                        a1 := r0
                        a0 = defs.TY_ID_U32
                        invoke unify_types
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, sema.m_ty_mismatch
                            invoke sys.diag_err
                        end
                        r0 = defs.TY_ID_F32
                        mem32[s_np + defs.AstNode.type_id] = r0:32
                        r1 = mem64[stack + frame.pcur]
                        r1 += 1
                        goto .ret
                    elseif r0 == SH_INTR_PACK_F16 then
                        // pack_f16(lo: f32, hi: f32) -> u32
                        if t1 ~= 2 then
                            a0 := s_line
                            addr.near @a1, sema.m_bad_argc
                            invoke sys.diag_err
                            r0 = 0
                            r1 = 0
                            goto .ret
                        end
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        invoke check_expr
                        mem64[stack + frame.pcur] = r1
                        a1 := r0
                        a0 = defs.TY_ID_F32
                        invoke unify_types
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, sema.m_ty_mismatch
                            invoke sys.diag_err
                        end
                        a0 = mem64[stack + frame.acur]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.next]
                        a1 := s_ctx
                        invoke check_expr
                        mem64[stack + frame.rtmp] = r1
                        a1 := r0
                        a0 = defs.TY_ID_F32
                        invoke unify_types
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, sema.m_ty_mismatch
                            invoke sys.diag_err
                        end
                        r0 = defs.TY_ID_U32
                        mem32[s_np + defs.AstNode.type_id] = r0:32
                        r1 = mem64[stack + frame.pcur]
                        t0 = mem64[stack + frame.rtmp]
                        if t0 >u r1 then
                            r1 := t0
                        end
                        r1 += 2
                        goto .ret
                    elseif r0 <=u SH_INTR_MAX then
                        // Polymorphic min(a, b) / max(a, b) over f32/i32/u32 scalars & vectors (+ broadcast)
                        if t1 ~= 2 then
                            a0 := s_line
                            addr.near @a1, sema.m_bad_argc
                            invoke sys.diag_err
                            r0 = 0
                            r1 = 0
                            goto .ret
                        end
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        invoke check_expr
                        mem64[stack + frame.lt] = r0
                        mem64[stack + frame.ltmp] = r1
                        a0 = mem64[stack + frame.acur]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.next]
                        a1 := s_ctx
                        invoke check_expr
                        mem64[stack + frame.rt] = r0
                        mem64[stack + frame.rtmp] = r1
                        a1 := r0
                        a0 = mem64[stack + frame.lt]
                        invoke unify_binop_types
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, sema.m_ty_mismatch
                            invoke sys.diag_err
                            r0 = 0
                        else
                            a0 := r0
                            invoke concretize_type
                            // H6: min/max require numeric shader scalar element type (u32/i32/f32)
                            mem64[stack + frame.pcur] = r0
                            a0 := r0
                            invoke sh_vec_elem_type
                            if r0 == 0 then
                                r0 = mem64[stack + frame.pcur]
                            end
                            a0 := r0
                            invoke is_shader_scalar
                            if r0 == 0 then
                                a0 := s_line
                                addr.near @a1, sema.m_ty_mismatch
                                invoke sys.diag_err
                            end
                            r0 = mem64[stack + frame.pcur]
                        end
                        mem32[s_np + defs.AstNode.type_id] = r0:32
                        mem64[stack + frame.pcur] = r0
                        // H1: exact temp formula max(l0 + ltmp, l0 + l1 + rtmp)
                        a0 = mem64[stack + frame.lt]
                        invoke sh_type_lanes
                        if r0 == 0 then
                            r0 = 1
                        end
                        mem64[stack + frame.maxt] = r0 // l0
                        a0 = mem64[stack + frame.rt]
                        invoke sh_type_lanes
                        if r0 == 0 then
                            r0 = 1
                        end
                        t0 = mem64[stack + frame.maxt] // l0
                        r1 = mem64[stack + frame.ltmp]
                        r1 += t0
                        t1 = mem64[stack + frame.rtmp]
                        t1 += t0
                        t1 += r0
                        if t1 >u r1 then
                            r1 := t1
                        end
                        r0 = mem64[stack + frame.pcur]
                        goto .ret
                    elseif r0 <=u SH_INTR_SELECT then
                        // 3-arg polymorphic: clamp(x, lo, hi) / fma(a, b, c) / fnma(a, b, c) / mix(a, b, t) / select(cond, a, b)
                        if t1 ~= 3 then
                            a0 := s_line
                            addr.near @a1, sema.m_bad_argc
                            invoke sys.diag_err
                            r0 = 0
                            r1 = 0
                            goto .ret
                        end
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        invoke check_expr
                        mem64[stack + frame.lt] = r0   // arg0 ty
                        mem64[stack + frame.maxt] = r1
                        a0 = mem64[stack + frame.acur]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.next]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        invoke check_expr
                        mem64[stack + frame.rt] = r0   // arg1 ty
                        mem64[stack + frame.ltmp] = r1 // arg1 temps
                        a0 = mem64[stack + frame.acur]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.next]
                        a1 := s_ctx
                        invoke check_expr
                        mem64[stack + frame.pcur] = r0 // arg2 ty
                        mem64[stack + frame.rtmp] = r1 // arg2 temps

                        t0 = mem64[stack + frame.fn_sym]
                        if t0 == SH_INTR_SELECT then
                            // select(cond: u32|bool, a: T, b: T) -> T
                            a0 = mem64[stack + frame.lt]
                            if a0 ~= defs.TY_ID_BOOL then
                                a1 := a0
                                a0 = defs.TY_ID_U32
                                invoke unify_types
                                if r0 == 0 then
                                    a0 := s_line
                                    addr.near @a1, sema.m_ty_mismatch
                                    invoke sys.diag_err
                                end
                            end
                            a0 = mem64[stack + frame.rt]
                            a1 = mem64[stack + frame.pcur]
                            invoke unify_binop_types
                        else
                            // clamp / fma / fnma / mix: unify arg0 & arg1, then unify with arg2
                            a0 = mem64[stack + frame.lt]
                            a1 = mem64[stack + frame.rt]
                            invoke unify_binop_types
                            if r0 ~= 0 then
                                a0 := r0
                                a1 = mem64[stack + frame.pcur]
                                invoke unify_binop_types
                            end
                        end
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, sema.m_ty_mismatch
                            invoke sys.diag_err
                            r0 = 0
                        else
                            a0 := r0
                            invoke concretize_type
                            // fma/fnma/mix require f32 / f32x*; clamp requires numeric u32/i32/f32
                            mem64[stack + frame.sv_pnode] = r0
                            t0 = mem64[stack + frame.fn_sym]
                            if t0 == SH_INTR_CLAMP then
                                a0 := r0
                                invoke sh_vec_elem_type
                                if r0 == 0 then
                                    r0 = mem64[stack + frame.sv_pnode]
                                end
                                a0 := r0
                                invoke is_shader_scalar
                                if r0 == 0 then
                                    a0 := s_line
                                    addr.near @a1, sema.m_ty_mismatch
                                    invoke sys.diag_err
                                end
                            elseif t0 >=u SH_INTR_FMA then
                                if t0 <=u SH_INTR_MIX then
                                    a0 := r0
                                    invoke sh_vec_elem_type
                                    if r0 == 0 then
                                        r0 = mem64[stack + frame.sv_pnode]
                                    end
                                    if r0 ~= defs.TY_ID_F32 then
                                        a0 := s_line
                                        addr.near @a1, sema.m_ty_mismatch
                                        invoke sys.diag_err
                                    end
                                end
                            end
                            r0 = mem64[stack + frame.sv_pnode]
                        end
                        mem32[s_np + defs.AstNode.type_id] = r0:32
                        mem64[stack + frame.sv_pnode] = r0
                        a0 := r0
                        invoke sh_type_lanes
                        if r0 == 0 then
                            r0 = 1
                        end
                        // Exact temp bound matching emit_expr / emit_vec_expr (+1 scratch for C1 CLAMP/MIX aliasing)
                        if r0 == 1 then
                            a0:32 = mem32[s_np + defs.AstNode.b]
                            mem64[stack + frame.acur] = a0
                            a1 = 0
                            invoke try_static_vreg
                            if r0 == 0 then
                                t1 = mem64[stack + frame.maxt]
                                t1 += 1
                                r1 := t1
                                t0 = 1
                            else
                                r1 = 0
                                t0 = 0
                            end
                            mem64[stack + frame.pcur] = t0
                            mem64[stack + frame.maxt] = r1
                            a0 = mem64[stack + frame.acur]
                            invoke parser.node_ptr
                            a0:32 = mem32[r0 + defs.AstNode.next]
                            mem64[stack + frame.acur] = a0
                            a1 = 0
                            invoke try_static_vreg
                            t0 = mem64[stack + frame.pcur]
                            r1 = mem64[stack + frame.maxt]
                            if r0 == 0 then
                                t1 = mem64[stack + frame.ltmp]
                                t1 += t0
                                t1 += 1
                                if t1 >u r1 then
                                    r1 := t1
                                end
                                t0 += 1
                            end
                            mem64[stack + frame.pcur] = t0
                            mem64[stack + frame.maxt] = r1
                            a0 = mem64[stack + frame.acur]
                            invoke parser.node_ptr
                            a0:32 = mem32[r0 + defs.AstNode.next]
                            a1 = 0
                            invoke try_static_vreg
                            t0 = mem64[stack + frame.pcur]
                            r1 = mem64[stack + frame.maxt]
                            if r0 == 0 then
                                t1 = mem64[stack + frame.rtmp]
                                t1 += t0
                                t1 += 1
                                if t1 >u r1 then
                                    r1 := t1
                                end
                                t0 += 1
                            end
                            t1 = mem64[stack + frame.fn_sym]
                            if t1 == SH_INTR_CLAMP then
                                t0 += 1
                            elseif t1 == SH_INTR_MIX then
                                t0 += 1
                            end
                            if t0 >u r1 then
                                r1 := t0
                            end
                        else
                            // H1 + C1: max(l0 + t0, l0 + l1 + t1, l0 + l1 + l2 + t2, l0 + l1 + l2 + 1)
                            a0 = mem64[stack + frame.lt]
                            invoke sh_type_lanes
                            if r0 == 0 then
                                r0 = 1
                            end
                            mem64[stack + frame.lt] = r0     // l0
                            a0 = mem64[stack + frame.rt]
                            invoke sh_type_lanes
                            if r0 == 0 then
                                r0 = 1
                            end
                            mem64[stack + frame.rt] = r0     // l1
                            a0 = mem64[stack + frame.pcur]
                            invoke sh_type_lanes
                            if r0 == 0 then
                                r0 = 1
                            end
                            mem64[stack + frame.pcur] = r0   // l2
                            t0 = mem64[stack + frame.lt]     // l0
                            r1 = mem64[stack + frame.maxt]   // t0
                            r1 += t0                         // l0 + t0
                            t1 = mem64[stack + frame.rt]     // l1
                            t0 += t1                         // l0 + l1
                            a0 = mem64[stack + frame.ltmp]   // t1
                            a0 += t0                         // l0 + l1 + t1
                            if a0 >u r1 then
                                r1 := a0
                            end
                            t1 = mem64[stack + frame.pcur]   // l2
                            t0 += t1                         // l0 + l1 + l2
                            a0 = mem64[stack + frame.rtmp]   // t2
                            a0 += t0                         // l0 + l1 + l2 + t2
                            if a0 >u r1 then
                                r1 := a0
                            end
                            t0 += 1                          // +1 scratch for C1 CLAMP/MIX
                            if t0 >u r1 then
                                r1 := t0
                            end
                        end
                        r0 = mem64[stack + frame.sv_pnode]
                        goto .ret
                    elseif r0 <=u SH_INTR_NORMALIZE then
                        // Geometric vector builtins: dot(a,b)->f32, length(v)->f32, cross(a,b)->f32x3, normalize(v)->f32xN
                        t0 = mem64[stack + frame.fn_sym]
                        if t0 == SH_INTR_DOT then
                            goto .chk_geom2
                        elseif t0 == SH_INTR_CROSS then
                        .chk_geom2:
                            if t1 ~= 2 then
                                a0 := s_line
                                addr.near @a1, sema.m_bad_argc
                                invoke sys.diag_err
                                r0 = 0
                                r1 = 0
                                goto .ret
                            end
                            a0:32 = mem32[s_np + defs.AstNode.b]
                            mem64[stack + frame.acur] = a0
                            a1 := s_ctx
                            invoke check_expr
                            mem64[stack + frame.lt] = r0
                            mem64[stack + frame.ltmp] = r1
                            a0 = mem64[stack + frame.acur]
                            invoke parser.node_ptr
                            a0:32 = mem32[r0 + defs.AstNode.next]
                            a1 := s_ctx
                            invoke check_expr
                            mem64[stack + frame.rt] = r0
                            mem64[stack + frame.rtmp] = r1
                            a1 := r0
                            a0 = mem64[stack + frame.lt]
                            invoke unify_types
                            t0 = mem64[stack + frame.fn_sym]
                            if t0 == SH_INTR_CROSS then
                                if r0 ~= defs.TY_ID_F32X3 then
                                    a0 := s_line
                                    addr.near @a1, sema.m_ty_mismatch
                                    invoke sys.diag_err
                                end
                                r0 = defs.TY_ID_F32X3
                            else
                                a0 := r0
                                invoke sh_vec_elem_type
                                if r0 ~= defs.TY_ID_F32 then
                                    a0 := s_line
                                    addr.near @a1, sema.m_ty_mismatch
                                    invoke sys.diag_err
                                end
                                r0 = defs.TY_ID_F32
                            end
                            mem32[s_np + defs.AstNode.type_id] = r0:32
                            mem64[stack + frame.lt] = r0
                            r1 = mem64[stack + frame.ltmp]
                            t0 = mem64[stack + frame.rtmp]
                            if t0 >u r1 then
                                r1 := t0
                            end
                            r1 += 10
                            r0 = mem64[stack + frame.lt]
                            goto .ret
                        else
                            // length(v) -> f32  |  normalize(v) -> typeof(v)
                            if t1 ~= 1 then
                                a0 := s_line
                                addr.near @a1, sema.m_bad_argc
                                invoke sys.diag_err
                                r0 = 0
                                r1 = 0
                                goto .ret
                            end
                            a0:32 = mem32[s_np + defs.AstNode.b]
                            a1 := s_ctx
                            invoke check_expr
                            mem64[stack + frame.lt] = r0
                            mem64[stack + frame.pcur] = r1
                            a0 := r0
                            invoke sh_vec_elem_type
                            if r0 ~= defs.TY_ID_F32 then
                                a0 := s_line
                                addr.near @a1, sema.m_ty_mismatch
                                invoke sys.diag_err
                            end
                            t0 = mem64[stack + frame.fn_sym]
                            if t0 == SH_INTR_LENGTH then
                                r0 = defs.TY_ID_F32
                            else
                                r0 = mem64[stack + frame.lt]
                            end
                            mem32[s_np + defs.AstNode.type_id] = r0:32
                            r1 = mem64[stack + frame.pcur]
                            r1 += 6
                            goto .ret
                        end
                    elseif r0 == SH_INTR_LOAD_SH32 then
                        // load_shared32(byte_off: u32) -> u32 (H4: compute stage with shared= only)
                        t0 = mem64[s_ctx + ShSemaCtx.stage]
                        if t0 ~= defs.SH_STAGE_COMPUTE then
                            a0 := s_line
                            addr.near @a1, m_bad_sh_stage
                            invoke sys.diag_err
                        else
                            t0 = mem64[s_ctx + ShSemaCtx.has_shared]
                            if t0 == 0 then
                                a0 := s_line
                                addr.near @a1, m_bad_sh_stage
                                invoke sys.diag_err
                            end
                        end
                        t1:32 = mem32[s_np + defs.AstNode.c]
                        if t1 ~= 1 then
                            a0 := s_line
                            addr.near @a1, sema.m_bad_argc
                            invoke sys.diag_err
                            r0 = 0
                            r1 = 0
                            goto .ret
                        end
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        a1 := s_ctx
                        invoke check_expr
                        mem64[stack + frame.pcur] = r1
                        a1 := r0
                        a0 = defs.TY_ID_U32
                        invoke unify_types
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, sema.m_ty_mismatch
                            invoke sys.diag_err
                        end
                        r0 = defs.TY_ID_U32
                        mem32[s_np + defs.AstNode.type_id] = r0:32
                        r1 = mem64[stack + frame.pcur]
                        r1 += 1
                        goto .ret
                    elseif r0 == SH_INTR_LOAD32_BDA then
                        goto .chk_load_bda
                    elseif r0 == SH_INTR_LOAD16_BDA then
                    .chk_load_bda:
                        if t1 ~= 3 then
                            a0 := s_line
                            addr.near @a1, sema.m_bad_argc
                            invoke sys.diag_err
                            r0 = 0
                            r1 = 0
                            goto .ret
                        end
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        invoke check_expr
                        mem64[stack + frame.pcur] = r1
                        a1 := r0
                        a0 = defs.TY_ID_U32
                        invoke unify_types
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, sema.m_ty_mismatch
                            invoke sys.diag_err
                        end
                        a0 = mem64[stack + frame.acur]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.next]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        invoke check_expr
                        mem64[stack + frame.rtmp] = r1
                        a1 := r0
                        a0 = defs.TY_ID_U32
                        invoke unify_types
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, sema.m_ty_mismatch
                            invoke sys.diag_err
                        end
                        a0 = mem64[stack + frame.acur]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.next]
                        invoke sema.eval_const_expr
                        if r1 == 0 then
                            a0 := s_line
                            addr.near @a1, m_bad_sh_expr
                            invoke sys.diag_err
                            r0 = 0
                        end
                        mem64[s_np + defs.AstNode.val] = r0
                        t0 = mem64[stack + frame.fn_sym]
                        if t0 == SH_INTR_LOAD16_BDA then
                            r0 = defs.TY_ID_F32
                        else
                            r0 = defs.TY_ID_U32
                        end
                        mem32[s_np + defs.AstNode.type_id] = r0:32
                        t0 = mem64[stack + frame.pcur]
                        t0 += 1
                        t1 = mem64[stack + frame.rtmp]
                        t1 += 2
                        if t1 >u t0 then
                            t0 := t1
                        end
                        r1 := t0
                        goto .ret
                    elseif r0 == SH_INTR_LOAD16 then
                        if t1 ~= 2 then
                            a0 := s_line
                            addr.near @a1, sema.m_bad_argc
                            invoke sys.diag_err
                            r0 = 0
                            r1 = 0
                            goto .ret
                        end
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.acur] = a0
                        invoke parser.node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.kind]
                        if t0 ~= defs.NK_IDENT then
                            a0 := s_line
                            addr.near @a1, m_bad_sh_call
                            invoke sys.diag_err
                            r0 = 0
                            r1 = 0
                            goto .ret
                        end
                        mem64[stack + frame.sv_pnode] = r0
                        a1 = mem64[r0 + defs.AstNode.len]
                        a0 = mem64[r0 + defs.AstNode.ptr]
                        invoke sema.lookup_sym
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, sema.m_unk_ident
                            invoke sys.diag_err
                            r0 = 0
                            r1 = 0
                            goto .ret
                        end
                        t1 = mem64[stack + frame.sv_pnode]
                        mem32[t1 + defs.AstNode.d] = r0:32
                        a0 := r0
                        invoke sema.sym_ptr
                        t0:32 = mem32[r0 + defs.Sym.kind]
                        if t0 ~= defs.SYMK_SH_BUFFER then
                            a0 := s_line
                            addr.near @a1, m_bad_sh_call
                            invoke sys.diag_err
                        end
                        t1 = mem64[stack + frame.sv_pnode]
                        a0:32 = mem32[t1 + defs.AstNode.next]
                        a1 := s_ctx
                        invoke check_expr
                        mem64[stack + frame.pcur] = r1
                        if r0 ~= defs.TY_ID_U32 then
                            if r0 ~= defs.TY_ID_I32 then
                                if r0 ~= defs.TY_ID_UNTYPED_INT then
                                    if r0 ~= 0 then
                                        a0 := s_line
                                        addr.near @a1, sema.m_ty_mismatch
                                        invoke sys.diag_err
                                    end
                                end
                            end
                        end
                        r0 = defs.TY_ID_F32
                        mem32[s_np + defs.AstNode.type_id] = r0:32
                        r1 = mem64[stack + frame.pcur]
                        r1 += 1
                        goto .ret
                    else
                        // Atomics: atomic_add32(buf, idx, val), atomic_add_f32(buf, idx, val), atomic_cas32(buf, idx, cmp, val)
                        t0 = mem64[stack + frame.fn_sym]
                        if t0 == SH_INTR_ATOM_CAS32 then
                            a0 = 4
                        else
                            a0 = 3
                        end
                        if t1 ~= a0 then
                            a0 := s_line
                            addr.near @a1, sema.m_bad_argc
                            invoke sys.diag_err
                            r0 = 0
                            r1 = 0
                            goto .ret
                        end
                        // Arg 0 must be a non-readonly SYMK_SH_BUFFER ident
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.acur] = a0
                        invoke parser.node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.kind]
                        if t0 ~= defs.NK_IDENT then
                            a0 := s_line
                            addr.near @a1, m_bad_sh_call
                            invoke sys.diag_err
                            r0 = 0
                            r1 = 0
                            goto .ret
                        end
                        mem64[stack + frame.sv_pnode] = r0
                        a1 = mem64[r0 + defs.AstNode.len]
                        a0 = mem64[r0 + defs.AstNode.ptr]
                        invoke sema.lookup_sym
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, sema.m_unk_ident
                            invoke sys.diag_err
                            r0 = 0
                            r1 = 0
                            goto .ret
                        end
                        t1 = mem64[stack + frame.sv_pnode]
                        mem32[t1 + defs.AstNode.d] = r0:32
                        a0 := r0
                        invoke sema.sym_ptr
                        t0 = defs.TY_ID_U32
                        mem64[stack + frame.lt] = t0
                        t0:32 = mem32[r0 + defs.Sym.kind]
                        if t0 ~= defs.SYMK_SH_BUFFER then
                            a0 := s_line
                            addr.near @a1, m_bad_sh_call
                            invoke sys.diag_err
                        else
                            t1:32 = mem32[r0 + defs.Sym.type_id]
                            mem64[stack + frame.lt] = t1
                            t0:32 = mem32[r0 + defs.Sym.flags]
                            t0 &= defs.SHB_READONLY
                            if t0 ~= 0 then
                                a0 := s_line
                                addr.near @a1, m_ro_write
                                invoke sys.diag_err
                            end
                            // H5: validate buffer elem type matches atomic kind (f32 vs u32/i32)
                            t0 = mem64[stack + frame.fn_sym]
                            t1 = mem64[stack + frame.lt]
                            if t0 == SH_INTR_ATOM_ADDF32 then
                                if t1 ~= defs.TY_ID_F32 then
                                    a0 := s_line
                                    addr.near @a1, sema.m_ty_mismatch
                                    invoke sys.diag_err
                                end
                            else
                                if t1 ~= defs.TY_ID_U32 then
                                    if t1 ~= defs.TY_ID_I32 then
                                        a0 := s_line
                                        addr.near @a1, sema.m_ty_mismatch
                                        invoke sys.diag_err
                                    end
                                end
                            end
                        end
                        // Check arg1 (idx: int)
                        t1 = mem64[stack + frame.sv_pnode]
                        a0:32 = mem32[t1 + defs.AstNode.next]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        invoke check_expr
                        mem64[stack + frame.maxt] = r1
                        if r0 ~= defs.TY_ID_U32 then
                            if r0 ~= defs.TY_ID_I32 then
                                if r0 ~= defs.TY_ID_UNTYPED_INT then
                                    if r0 ~= 0 then
                                        a0 := s_line
                                        addr.near @a1, sema.m_bad_idx_ty
                                        invoke sys.diag_err
                                    end
                                end
                            end
                        end
                        // Check arg2 (val or cmp) matches buffer elem type
                        a0 = mem64[stack + frame.acur]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.next]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        invoke check_expr
                        t0 = mem64[stack + frame.maxt]
                        if r1 >u t0 then
                            mem64[stack + frame.maxt] = r1
                        end
                        if r0 ~= 0 then
                            a1 := r0
                            a0 = mem64[stack + frame.lt]
                            invoke unify_types
                            if r0 == 0 then
                                a0 := s_line
                                addr.near @a1, sema.m_ty_mismatch
                                invoke sys.diag_err
                            end
                        end
                        t0 = mem64[stack + frame.fn_sym]
                        if t0 == SH_INTR_ATOM_CAS32 then
                            // Check arg3 (val) matches buffer elem type
                            a0 = mem64[stack + frame.acur]
                            invoke parser.node_ptr
                            a0:32 = mem32[r0 + defs.AstNode.next]
                            a1 := s_ctx
                            invoke check_expr
                            t0 = mem64[stack + frame.maxt]
                            if r1 >u t0 then
                                mem64[stack + frame.maxt] = r1
                            end
                            if r0 ~= 0 then
                                a1 := r0
                                a0 = mem64[stack + frame.lt]
                                invoke unify_types
                                if r0 == 0 then
                                    a0 := s_line
                                    addr.near @a1, sema.m_ty_mismatch
                                    invoke sys.diag_err
                                end
                            end
                        end
                        t0 = mem64[stack + frame.fn_sym]
                        if t0 == SH_INTR_ATOM_ADDF32 then
                            r0 = defs.TY_ID_F32
                        else
                            r0 = defs.TY_ID_U32
                        end
                        mem32[s_np + defs.AstNode.type_id] = r0:32
                        r1 = mem64[stack + frame.maxt]
                        r1 += 4
                        goto .ret
                    end
                end
                // Check vector constructors: f32x2..4(...), i32x2..4(...), u32x2..4(...)
                // Supports 1-arg scalar splat OR exact lane-count composition with element type checking!
                a0 = mem64[s_tmp + defs.AstNode.ptr]
                a1 = mem64[s_tmp + defs.AstNode.len]
                invoke sema.resolve_prim_name
                if r0 ~= 0 then
                    mem64[stack + frame.lt] = r0 // target vec tid
                    a0 := r0
                    invoke sema.is_vec_type
                    if r0 ~= 0 then
                        t0 = SH_INTR_VEC_CTOR
                        mem32[s_np + defs.AstNode.op] = t0:32
                        a0 = mem64[stack + frame.lt]
                        invoke sh_vec_elem_type
                        mem64[stack + frame.rt] = r0 // target elem tid
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.acur] = a0
                        t0 = 0
                        mem64[stack + frame.pcur] = t0 // max arg temps
                        mem64[stack + frame.maxt] = t0 // accumulated lanes
                        while a0 ~= 0 do
                            a1 := s_ctx
                            invoke check_expr
                            mem64[stack + frame.ltmp] = r0 // arg tid
                            mem64[stack + frame.rtmp] = r1 // arg temps
                            // Check element type compatibility
                            a0 := r0
                            invoke sh_vec_elem_type
                            if r0 == 0 then
                                r0 = mem64[stack + frame.ltmp]
                            end
                            a1 := r0
                            a0 = mem64[stack + frame.rt]
                            invoke unify_types
                            if r0 == 0 then
                                t0 = mem64[stack + frame.ltmp]
                                if t0 ~= 0 then
                                    a0 := s_line
                                    addr.near @a1, m_bad_vec_ctor
                                    invoke sys.diag_err
                                end
                            end
                            // Accumulate lane count
                            a0 = mem64[stack + frame.ltmp]
                            if a0 == defs.TY_ID_UNTYPED_INT then
                                r0 = 1
                            elseif a0 == defs.TY_ID_UNTYPED_FLOAT then
                                r0 = 1
                            else
                                invoke sh_type_lanes
                            end
                            t0 = mem64[stack + frame.maxt]
                            t0 += r0
                            mem64[stack + frame.maxt] = t0
                            r1 = mem64[stack + frame.rtmp]
                            t0 = mem64[stack + frame.pcur]
                            if r1 >u t0 then
                                mem64[stack + frame.pcur] = r1
                            end
                            a0 = mem64[stack + frame.acur]
                            invoke parser.node_ptr
                            a0:32 = mem32[r0 + defs.AstNode.next]
                            mem64[stack + frame.acur] = a0
                        end
                        a0 = mem64[stack + frame.lt]
                        invoke sh_type_lanes
                        t0 = mem64[stack + frame.maxt] // total lanes
                        t1:32 = mem32[s_np + defs.AstNode.c] // argc
                        // Valid iff (argc == 1 && total_lanes == 1) [splat] OR total_lanes == target_lanes
                        if t0 ~= r0 then
                            if t1 ~= 1 then
                                a0 := s_line
                                addr.near @a1, m_bad_vec_ctor
                                invoke sys.diag_err
                            elseif t0 ~= 1 then
                                a0 := s_line
                                addr.near @a1, m_bad_vec_ctor
                                invoke sys.diag_err
                            end
                        end
                        r0 = mem64[stack + frame.lt]
                        mem32[s_np + defs.AstNode.type_id] = r0:32
                        r1 = mem64[stack + frame.pcur]
                        goto .ret
                    end
                end
                t0 = 0
                mem32[s_np + defs.AstNode.op] = t0:32
                t0 = mem64[s_ctx + ShSemaCtx.cur_mod_sym]
                if t0 ~= 0 then
                    a0 := t0
                    a1 = mem64[s_tmp + defs.AstNode.ptr]
                    a2 = mem64[s_tmp + defs.AstNode.len]
                    invoke _lookup_mod_helper
                    if r0 ~= 0 then
                        goto .call_sym_resolved
                    end
                end
                a0 = mem64[s_tmp + defs.AstNode.ptr]
                a1 = mem64[s_tmp + defs.AstNode.len]
                invoke sema.lookup_sym
                if r0 == 0 then
                    a0 := s_line
                    addr.near @a1, m_bad_sh_call
                    invoke sys.diag_err
                    r0 = 0
                    r1 = 0
                    goto .ret
                end
            .call_sym_resolved:
                mem32[s_np + defs.AstNode.d] = r0:32
                a0 := r0
                invoke sema.sym_ptr
                mem64[stack + frame.fn_sym] = r0
                t0:32 = mem32[r0 + defs.Sym.kind]
                if t0 ~= defs.SYMK_FUNC then
                    if t0 ~= defs.SYMK_IMPORT_FUNC then
                        a0 := s_line
                        addr.near @a1, m_bad_sh_call
                        invoke sys.diag_err
                        r0 = 0
                        r1 = 0
                        goto .ret
                    end
                end
                // Recursion / cycle & depth guard (BEFORE sema.clone_ast to prevent O(2^16) blowup!)
                t0 = mem64[s_ctx + ShSemaCtx.inline_depth]
                if t0 >=u 16 then
                    a0 := s_line
                    addr.near @a1, m_sh_rec_call
                    invoke sys.diag_err
                    r0 = 0
                    r1 = 0
                    goto .ret
                end
                a1:32 = mem32[s_np + defs.AstNode.d] // fn_sym_id
                a2 = 0
                while a2 <u t0 do
                    a0 := a2
                    a0 <<= 2
                    a0 += s_ctx
                    a0 += ShSemaCtx.active_fn_syms
                    t1:32 = mem32[a0]
                    if t1 == a1 then
                        a0 := s_line
                        addr.near @a1, m_sh_rec_call
                        invoke sys.diag_err
                        r0 = 0
                        r1 = 0
                        goto .ret
                    end
                    a2 += 1
                end
                // Must have body, single scalar or vector return
                s_tmp = mem64[stack + frame.fn_sym]
                t0:32 = mem32[s_tmp + defs.Sym.ret2_type_id]
                if t0 ~= defs.TY_ID_VOID then
                    a0 := s_line
                    addr.near @a1, m_bad_sh_call
                    invoke sys.diag_err
                    r0 = 0
                    r1 = 0
                    goto .ret
                end
                a0:32 = mem32[s_tmp + defs.Sym.type_id]
                invoke is_shader_scalar
                if r0 == 0 then
                    a0:32 = mem32[s_tmp + defs.Sym.type_id]
                    invoke sh_vec_elem_type
                    if r0 == 0 then
                        a0 := s_line
                        addr.near @a1, m_bad_sh_call
                        invoke sys.diag_err
                        r0 = 0
                        r1 = 0
                        goto .ret
                    end
                end

                // Check arg count
                s_tmp = mem64[stack + frame.fn_sym]
                t0 = mem64[s_tmp + defs.Sym.val]
                t1:32 = mem32[s_np + defs.AstNode.c]
                if t0 ~= t1 then
                    a0 := s_line
                    addr.near @a1, sema.m_bad_argc
                    invoke sys.diag_err
                    r0 = 0
                    r1 = 0
                    goto .ret
                end

                // Check each argument type against NK_PARAM list
                a0:32 = mem32[s_tmp + defs.Sym.node_id]
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.c]
                if t0 == 0 then
                    a0 := s_line
                    addr.near @a1, m_bad_sh_call
                    invoke sys.diag_err
                    r0 = 0
                    r1 = 0
                    goto .ret
                end
                t0:32 = mem32[r0 + defs.AstNode.a]
                mem64[stack + frame.pcur] = t0
                t0:32 = mem32[s_np + defs.AstNode.b]
                mem64[stack + frame.acur] = t0
                t0 = 0
                mem64[stack + frame.maxt] = t0
                mem64[stack + frame.ltmp] = t0 // cumulative arg lanes

            .call_arg_loop:
                t0 = mem64[stack + frame.acur]
                if t0 == 0 then
                    goto .call_args_done
                end
                a0 := t0
                a1 := s_ctx
                invoke check_expr
                mem64[stack + frame.lt] = r0
                mem64[stack + frame.rtmp] = r1

                a0 = mem64[stack + frame.pcur]
                invoke parser.node_ptr
                a1:32 = mem32[r0 + defs.AstNode.type_id]
                mem64[stack + frame.rt] = a1
                // M1: validate helper param type is shader-compatible
                a0 := a1
                invoke sh_type_lanes
                if r0 == 0 then
                    a0 := s_line
                    addr.near @a1, m_bad_sh_ty
                    invoke sys.diag_err
                    r0 = 1
                end
                mem64[stack + frame.sv_pnode] = r0 // param_lanes

                a0 = mem64[stack + frame.lt]
                a1 = mem64[stack + frame.rt]
                invoke unify_types
                if r0 == 0 then
                    a0 := s_line
                    addr.near @a1, sema.m_ty_mismatch
                    invoke sys.diag_err
                end

                // H1: exact peak = cum_lanes + param_lanes + arg_temps
                t0 = mem64[stack + frame.ltmp]
                t1 = mem64[stack + frame.sv_pnode]
                t0 += t1
                mem64[stack + frame.ltmp] = t0
                t1 = mem64[stack + frame.rtmp]
                t0 += t1
                t1 = mem64[stack + frame.maxt]
                if t0 >u t1 then
                    mem64[stack + frame.maxt] = t0
                end

                a0 = mem64[stack + frame.pcur]
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.next]
                mem64[stack + frame.pcur] = t0
                a0 = mem64[stack + frame.acur]
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.next]
                mem64[stack + frame.acur] = t0
                goto .call_arg_loop

            .call_args_done:
                // Clone helper body so GPU shader sema/emit annotations NEVER collide with CPU sema/emit!
                s_tmp = mem64[stack + frame.fn_sym]
                a0:32 = mem32[s_tmp + defs.Sym.node_id]
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.a]
                mem64[stack + frame.pcur] = t0 // param list
                a0:32 = mem32[r0 + defs.AstNode.c]
                invoke sema.clone_ast
                mem64[s_np + defs.AstNode.val] = r0
                mem64[stack + frame.acur] = r0 // private cloned body block

                // Save caller ShSemaCtx fields in stack locals (including stmt_idx for C3!)
                t0 = mem64[s_ctx + ShSemaCtx.next_local]
                mem64[stack + frame.lt] = t0
                t0 = mem64[s_ctx + ShSemaCtx.max_temps]
                mem64[stack + frame.rt] = t0
                t0 = mem64[s_ctx + ShSemaCtx.cur_temp_base]
                mem64[stack + frame.rtmp] = t0
                t0 = mem64[s_ctx + ShSemaCtx.in_helper]
                mem64[stack + frame.sv_inh] = t0
                t0 = mem64[s_ctx + ShSemaCtx.helper_ret_tid]
                mem64[stack + frame.sv_hrt] = t0
                t0 = mem64[s_ctx + ShSemaCtx.stmt_idx]
                mem64[stack + frame.sv_sidx] = t0
                t0 = mem64[s_ctx + ShSemaCtx.cur_mod_sym]
                mem64[stack + frame.sv_mod] = t0
                s_tmp = mem64[stack + frame.fn_sym]
                t0:32 = mem32[s_tmp + defs.Sym.slot]
                if t0 ~= 0 then
                    mem64[s_ctx + ShSemaCtx.cur_mod_sym] = t0
                end

                t0 = mem64[s_ctx + ShSemaCtx.inline_depth]
                // Push fn_sym_id onto active_fn_syms[inline_depth]
                a0 := t0
                a0 <<= 2
                a0 += s_ctx
                a0 += ShSemaCtx.active_fn_syms
                a1:32 = mem32[s_np + defs.AstNode.d]
                mem32[a0] = a1:32
                t0 += 1
                mem64[s_ctx + ShSemaCtx.inline_depth] = t0
                t0 = mem64[stack + frame.ltmp] // param lanes
                mem64[s_ctx + ShSemaCtx.next_local] = t0
                t0 = 0
                mem64[s_ctx + ShSemaCtx.max_temps] = t0
                mem64[s_ctx + ShSemaCtx.cur_temp_base] = t0
                t0 = 1
                mem64[s_ctx + ShSemaCtx.in_helper] = t0
                s_tmp = mem64[stack + frame.fn_sym]
                t0:32 = mem32[s_tmp + defs.Sym.type_id]
                mem64[s_ctx + ShSemaCtx.helper_ret_tid] = t0

                invoke sema.open_scope
                // Bind params as SYMK_LOCAL in temporary scope
                .bind_hp_lp:
                t0 = mem64[stack + frame.pcur]
                if t0 == 0 then
                    goto .bind_hp_done
                end
                a0 := t0
                invoke parser.node_ptr
                mem64[stack + frame.sv_pnode] = r0
                t0 := r0
                a0 = defs.SYMK_LOCAL
                a1 = mem64[state + defs.State.cur_scope]
                a2 = mem64[t0 + defs.AstNode.ptr]
                a3 = mem64[t0 + defs.AstNode.len]
                a4:32 = mem32[t0 + defs.AstNode.line]
                invoke sema.alloc_sym
                if r0 ~= 0 then
                    a0 := r0
                    invoke sema.sym_ptr
                    t1 = mem64[stack + frame.sv_pnode]
                    t0:32 = mem32[t1 + defs.AstNode.type_id]
                    mem32[r0 + defs.Sym.type_id] = t0:32
                end
                t1 = mem64[stack + frame.sv_pnode]
                t0:32 = mem32[t1 + defs.AstNode.next]
                mem64[stack + frame.pcur] = t0
                goto .bind_hp_lp
                .bind_hp_done:

                a0 = mem64[stack + frame.acur]
                a1 := s_ctx
                invoke check_block
                invoke sema.close_scope

                // Total helper temps = helper_locals + helper_max_temps + 2 (early-ret guard headroom)
                t0 = mem64[s_ctx + ShSemaCtx.next_local]
                t1 = mem64[s_ctx + ShSemaCtx.max_temps]
                t0 += t1
                t0 += 2
                t1 = mem64[stack + frame.maxt]
                if t1 >u t0 then
                    t0 := t1
                end
                mem64[stack + frame.maxt] = t0

                // Restore caller ShSemaCtx fields (including stmt_idx for C3!)
                t0 = mem64[s_ctx + ShSemaCtx.inline_depth]
                t0 -= 1
                mem64[s_ctx + ShSemaCtx.inline_depth] = t0
                t0 = mem64[stack + frame.lt]
                mem64[s_ctx + ShSemaCtx.next_local] = t0
                t0 = mem64[stack + frame.rt]
                mem64[s_ctx + ShSemaCtx.max_temps] = t0
                t0 = mem64[stack + frame.rtmp]
                mem64[s_ctx + ShSemaCtx.cur_temp_base] = t0
                t0 = mem64[stack + frame.sv_inh]
                mem64[s_ctx + ShSemaCtx.in_helper] = t0
                t0 = mem64[stack + frame.sv_hrt]
                mem64[s_ctx + ShSemaCtx.helper_ret_tid] = t0
                t0 = mem64[stack + frame.sv_sidx]
                mem64[s_ctx + ShSemaCtx.stmt_idx] = t0
                t0 = mem64[stack + frame.sv_mod]
                mem64[s_ctx + ShSemaCtx.cur_mod_sym] = t0

                s_tmp = mem64[stack + frame.fn_sym]
                r0:32 = mem32[s_tmp + defs.Sym.type_id]
                mem32[s_np + defs.AstNode.type_id] = r0:32
                r1 = mem64[stack + frame.maxt]
                goto .ret
            end

            a0 := s_line
            addr.near @a1, m_bad_sh_expr
            invoke sys.diag_err
            r0 = 0
            r1 = 0
        .ret:
        end
        ret
    end

// check_stmt(nid: arg0, ctx: arg1)
check_stmt:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_np @ abi.s0, s_ctx @ abi.s1, s_kind @ abi.s2, s_line @ abi.s3, s_tmp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tid: u64, itid: u64, tmp1: u64, tmp2: u64, image_arg: u64), align 16
            if a0 == 0 then
                goto .ret
            end
            s_ctx := a1
            invoke parser.node_ptr
            s_np := r0
            s_kind:32 = mem32[s_np + defs.AstNode.kind]
            s_line:32 = mem32[s_np + defs.AstNode.line]
            t0 = mem64[s_ctx + ShSemaCtx.stmt_idx]
            t0 += 1
            mem64[s_ctx + ShSemaCtx.stmt_idx] = t0

            // local <name> [: T] = <expr>
            if s_kind == defs.NK_LOCAL then
                t0 = 0
                mem64[stack + frame.tid] = t0
                a0:32 = mem32[s_np + defs.AstNode.a]
                if a0 ~= 0 then
                    invoke sema.resolve_type
                    mem64[stack + frame.tid] = r0
                    a0 := r0
                    invoke sh_type_lanes
                    if r0 == 0 then
                        a0 := s_line
                        addr.near @a1, m_bad_sh_ty
                        invoke sys.diag_err
                    end
                end
                t0 = 0
                mem64[stack + frame.itid] = t0
                mem64[stack + frame.tmp1] = t0
                a0:32 = mem32[s_np + defs.AstNode.b]
                if a0 ~= 0 then
                    a1 := s_ctx
                    invoke check_expr
                    mem64[stack + frame.itid] = r0
                    mem64[stack + frame.tmp1] = r1
                    a0 := s_ctx
                    a1 := r1
                    invoke record_temps
                end
                t0 = mem64[stack + frame.tid]
                t1 = mem64[stack + frame.itid]
                if t0 == 0 then
                    if t1 == 0 then
                        a0 := s_line
                        addr.near @a1, sema.m_uninit_noty
                        invoke sys.diag_err
                        t0 = defs.TY_ID_U32
                        mem64[stack + frame.tid] = t0
                    else
                        a0 := t1
                        invoke concretize_type
                        mem64[stack + frame.tid] = r0
                        // M1: validate inferred NK_LOCAL type is shader-compatible
                        a0 := r0
                        invoke sh_type_lanes
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, m_bad_sh_ty
                            invoke sys.diag_err
                        end
                    end
                else
                    if t1 ~= 0 then
                        a0 := t0
                        a1 := t1
                        invoke unify_types
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, sema.m_ty_mismatch
                            invoke sys.diag_err
                        end
                    end
                end

                // Check duplicate in current scope
                a0 = mem64[s_np + defs.AstNode.ptr]
                a1 = mem64[s_np + defs.AstNode.len]
                a2 = mem64[state + defs.State.cur_scope]
                invoke sema.lookup_sym_in_scope
                if r0 ~= 0 then
                    a0 := s_line
                    addr.near @a1, sema.m_dup_local
                    invoke sys.diag_err
                    goto .ret
                end

                // Register SYMK_LOCAL and assign next virtual register!
                a0 = defs.SYMK_LOCAL
                a1 = mem64[state + defs.State.cur_scope]
                a2 = mem64[s_np + defs.AstNode.ptr]
                a3 = mem64[s_np + defs.AstNode.len]
                a4 := s_line
                invoke sema.alloc_sym
                if r0 ~= 0 then
                    mem32[s_np + defs.AstNode.d] = r0:32
                    t0 = mem64[stack + frame.tid]
                    mem32[s_np + defs.AstNode.type_id] = t0:32
                    a0 := r0
                    invoke sema.sym_ptr
                    t0 = mem64[stack + frame.tid]
                    mem32[r0 + defs.Sym.type_id] = t0:32
                    t0 = mem64[s_ctx + ShSemaCtx.next_local]
                    mem32[r0 + defs.Sym.slot] = t0:32
                    mem64[stack + frame.tmp2] = r0
                    a0 = mem64[stack + frame.tid]
                    invoke sh_type_lanes
                    if r0 == 0 then
                        r0 = 1
                    end
                    t0 = mem64[s_ctx + ShSemaCtx.next_local]
                    t0 += r0
                    mem64[s_ctx + ShSemaCtx.next_local] = t0
                    r0 = mem64[stack + frame.tmp2]
                    t1 = defs.SFLG_INIT
                    mem32[r0 + defs.Sym.flags] = t1:32
                    // Record liveness interval [def_stmt, def_stmt] and register sym in ctx.loc_syms (top-level shader only)
                    t0 = mem64[s_ctx + ShSemaCtx.stmt_idx]
                    t1 := t0
                    t1 <<= 32
                    t0 |= t1
                    mem64[r0 + defs.Sym.val] = t0
                    t1 = mem64[s_ctx + ShSemaCtx.in_helper]
                    if t1 == 0 then
                        a0 := s_ctx
                        a1:32 = mem32[s_np + defs.AstNode.d]
                        invoke push_loc_sym
                    end
                end
                goto .ret
            end

            // return <expr> (valid inside inlined helpers only)
            if s_kind == defs.NK_RETURN then
                t0 = mem64[s_ctx + ShSemaCtx.in_helper]
                if t0 == 0 then
                    a0 := s_line
                    addr.near @a1, m_bad_sh_stmt
                    invoke sys.diag_err
                    goto .ret
                end
                a0:32 = mem32[s_np + defs.AstNode.a]
                if a0 == 0 then
                    a0 := s_line
                    addr.near @a1, sema.m_ty_mismatch
                    invoke sys.diag_err
                    goto .ret
                end
                a1 := s_ctx
                invoke check_expr
                mem64[stack + frame.tmp1] = r1
                a1 := r0
                a0 = mem64[s_ctx + ShSemaCtx.helper_ret_tid]
                invoke unify_types
                if r0 == 0 then
                    a0 := s_line
                    addr.near @a1, sema.m_ty_mismatch
                    invoke sys.diag_err
                end
                a0 := s_ctx
                a1 = mem64[stack + frame.tmp1]
                invoke record_temps
                goto .ret
            end

            // Assignment: buf[idx] = val  |  local_var = expr  |  local_var op= expr
            if s_kind == defs.NK_ASSIGN then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                s_tmp := r0
                t0:32 = mem32[s_tmp + defs.AstNode.kind]

                // Case 1: Buffer store buf[idx] = val
                if t0 == defs.NK_INDEX then
                    t1:32 = mem32[s_np + defs.AstNode.op]
                    if t1 ~= defs.TK_EQ then
                        a0 := s_line
                        addr.near @a1, m_bad_sh_stmt
                        invoke sys.diag_err
                        goto .ret
                    end
                    a0:32 = mem32[s_tmp + defs.AstNode.a]
                    invoke parser.node_ptr
                    t1:32 = mem32[r0 + defs.AstNode.kind]
                    if t1 ~= defs.NK_IDENT then
                        a0 := s_line
                        addr.near @a1, sema.m_not_lval
                        invoke sys.diag_err
                        goto .ret
                    end
                    mem64[stack + frame.tmp2] = r0
                    a1 = mem64[r0 + defs.AstNode.len]
                    a0 = mem64[r0 + defs.AstNode.ptr]
                    invoke sema.lookup_sym
                    if r0 == 0 then
                        a0 := s_line
                        addr.near @a1, sema.m_unk_ident
                        invoke sys.diag_err
                        goto .ret
                    end
                    t1 = mem64[stack + frame.tmp2]
                    mem32[t1 + defs.AstNode.d] = r0:32
                    a0 := r0
                    invoke sema.sym_ptr
                    t1:32 = mem32[r0 + defs.Sym.kind]
                    if t1 ~= defs.SYMK_SH_BUFFER then
                        a0 := s_line
                        addr.near @a1, sema.m_not_lval
                        invoke sys.diag_err
                        goto .ret
                    end
                    // Save element type before potentially calling diag_err (which clobbers r0)
                    t1:32 = mem32[r0 + defs.Sym.type_id]
                    mem64[stack + frame.tid] = t1
                    // Reject writes to readonly buffers!
                    t1:32 = mem32[r0 + defs.Sym.flags]
                    t1 &= defs.SHB_READONLY
                    if t1 ~= 0 then
                        a0 := s_line
                        addr.near @a1, m_ro_write
                        invoke sys.diag_err
                    end

                    // Check idx
                    a0:32 = mem32[s_tmp + defs.AstNode.b]
                    a1 := s_ctx
                    invoke check_expr
                    mem64[stack + frame.tmp1] = r1
                    if r0 ~= defs.TY_ID_U32 then
                        if r0 ~= defs.TY_ID_I32 then
                            if r0 ~= defs.TY_ID_UNTYPED_INT then
                                if r0 ~= 0 then
                                    a0 := s_line
                                    addr.near @a1, sema.m_bad_idx_ty
                                    invoke sys.diag_err
                                end
                            end
                        end
                    end

                    // Check val
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    a1 := s_ctx
                    invoke check_expr
                    mem64[stack + frame.tmp2] = r1
                    a1 := r0
                    a0 = mem64[stack + frame.tid]
                    invoke unify_types
                    if r0 == 0 then
                        a0 := s_line
                        addr.near @a1, sema.m_ty_mismatch
                        invoke sys.diag_err
                    end

                    // Temps needed: max(1 + idx_temps, 1 + lanes + val_temps)
                    a0 = mem64[stack + frame.tid]
                    invoke sh_type_lanes
                    if r0 == 0 then
                        r0 = 1
                    end
                    t0 = mem64[stack + frame.tmp1]
                    t0 += 1
                    t1 = mem64[stack + frame.tmp2]
                    t1 += r0
                    t1 += 1
                    if t1 >u t0 then
                        t0 := t1
                    end
                    a0 := s_ctx
                    a1 := t0
                    invoke record_temps
                    goto .ret
                end

                // Case 2: Output/varying/local field or swizzle assignment (link.uv = ..., clip.x = ..., p.yx = ..., v.x += 1.0)
                if t0 == defs.NK_FIELD then
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 := s_ctx
                    invoke check_expr
                    mem64[stack + frame.tid] = r0
                    // Validate LHS base is a writable SYMK_LOCAL or SYMK_SH_OUTPUT
                    a0:32 = mem32[s_tmp + defs.AstNode.a]
                    invoke parser.node_ptr
                    t0:32 = mem32[r0 + defs.AstNode.kind]
                    if t0 ~= defs.NK_IDENT then
                        a0 := s_line
                        addr.near @a1, sema.m_not_lval
                        invoke sys.diag_err
                        goto .ret
                    end
                    a0:32 = mem32[r0 + defs.AstNode.d]
                    if a0 == 0 then
                        a0 := s_line
                        addr.near @a1, sema.m_not_lval
                        invoke sys.diag_err
                        goto .ret
                    end
                    invoke sema.sym_ptr
                    t0:32 = mem32[r0 + defs.Sym.kind]
                    if t0 ~= defs.SYMK_LOCAL then
                        if t0 ~= defs.SYMK_SH_OUTPUT then
                            a0 := s_line
                            addr.near @a1, sema.m_not_lval
                            invoke sys.diag_err
                            goto .ret
                        end
                    end
                    // Extend liveness of assigned base local & reject SFLG_READONLY
                    if t0 == defs.SYMK_LOCAL then
                        t0:32 = mem32[r0 + defs.Sym.flags]
                        t0 &= defs.SFLG_READONLY
                        if t0 ~= 0 then
                            a0 := s_line
                            addr.near @a1, sema.m_readonly
                            invoke sys.diag_err
                            goto .ret
                        end
                        t0 = mem64[s_ctx + ShSemaCtx.stmt_idx]
                        t1 = mem64[r0 + defs.Sym.val]
                        a1 := t1
                        a1 >>= 32
                        if t0 >u a1 then
                            t1:32 = t1:32
                            t0 <<= 32
                            t1 |= t0
                            mem64[r0 + defs.Sym.val] = t1
                        end
                    end
                    // If swizzle (op == 2), reject 0/1 constants and duplicate lanes on LHS!
                    t0:32 = mem32[s_tmp + defs.AstNode.op]
                    if t0 == 2 then
                        a0 = mem64[stack + frame.tid]
                        invoke sh_type_lanes
                        a2 := r0             // out_lanes (1..4)
                        a3 = mem64[s_tmp + defs.AstNode.val]
                        a4 = 0               // seen bitmask
                        t0 = 0
                        while t0 <u a2 do
                            t1 := a3
                            t1 &= 15
                            a3 >>= 4
                            if t1 >=u 4 then
                                a0 := s_line
                                addr.near @a1, m_bad_swz_lhs
                                invoke sys.diag_err
                                goto .ret
                            end
                            a0 = 1
                            if t1 == 1 then
                                a0 = 2
                            elseif t1 == 2 then
                                a0 = 4
                            elseif t1 == 3 then
                                a0 = 8
                            end
                            a1 := a4
                            a1 &= a0
                            if a1 ~= 0 then
                                a0 := s_line
                                addr.near @a1, m_bad_swz_lhs
                                invoke sys.diag_err
                                goto .ret
                            end
                            a4 |= a0
                            t0 += 1
                        end
                    end
                    // Reject shift compound assign on fields for now
                    t1:32 = mem32[s_np + defs.AstNode.op]
                    if t1 == defs.TK_SHL_EQ then
                        a0 := s_line
                        addr.near @a1, m_bad_sh_stmt
                        invoke sys.diag_err
                        goto .ret
                    end
                    if t1 == defs.TK_SHR_EQ then
                        a0 := s_line
                        addr.near @a1, m_bad_sh_stmt
                        invoke sys.diag_err
                        goto .ret
                    end
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    a1 := s_ctx
                    invoke check_expr
                    mem64[stack + frame.tmp1] = r1
                    t1:32 = mem32[s_np + defs.AstNode.op]
                    if t1 == defs.TK_EQ then
                        a1 := r0
                        a0 = mem64[stack + frame.tid]
                        invoke unify_types
                    else
                        a1 := r0
                        a0 = mem64[stack + frame.tid]
                        invoke unify_binop_types
                        if r0 ~= 0 then
                            // Must keep LHS type (cannot widen scalar LHS to vector RHS!)
                            t0 = mem64[stack + frame.tid]
                            if r0 ~= t0 then
                                r0 = 0
                            end
                        end
                    end
                    if r0 == 0 then
                        a0 := s_line
                        addr.near @a1, sema.m_ty_mismatch
                        invoke sys.diag_err
                    end
                    // Check element type for /= and bitwise compound ops
                    t1:32 = mem32[s_np + defs.AstNode.op]
                    if t1 ~= defs.TK_EQ then
                        a0 = mem64[stack + frame.tid]
                        invoke sh_vec_elem_type
                        if r0 == 0 then
                            r0 = mem64[stack + frame.tid]
                        end
                        t1:32 = mem32[s_np + defs.AstNode.op]
                        if t1 == defs.TK_SLASH_EQ then
                            if r0 ~= defs.TY_ID_F32 then
                                a0 := s_line
                                addr.near @a1, sema.m_bad_binary
                                invoke sys.diag_err
                            end
                        elseif t1 == defs.TK_AMP_EQ then
                            if r0 == defs.TY_ID_F32 then
                                a0 := s_line
                                addr.near @a1, sema.m_bad_binary
                                invoke sys.diag_err
                            end
                        elseif t1 == defs.TK_PIPE_EQ then
                            if r0 == defs.TY_ID_F32 then
                                a0 := s_line
                                addr.near @a1, sema.m_bad_binary
                                invoke sys.diag_err
                            end
                        elseif t1 == defs.TK_CARET_EQ then
                            if r0 == defs.TY_ID_F32 then
                                a0 := s_line
                                addr.near @a1, sema.m_bad_binary
                                invoke sys.diag_err
                            end
                        end
                    end
                    // C2 & H1: temp budget = rhs_temps + lhs_lanes + 1
                    a0 = mem64[stack + frame.tid]
                    invoke sh_type_lanes
                    if r0 == 0 then
                        r0 = 1
                    end
                    a1 = mem64[stack + frame.tmp1]
                    a1 += r0
                    a1 += 1
                    a0 := s_ctx
                    invoke record_temps
                    goto .ret
                end

                // Case 3: Local or output variable assignment
                if t0 == defs.NK_IDENT then
                    a0 = mem64[s_tmp + defs.AstNode.ptr]
                    a1 = mem64[s_tmp + defs.AstNode.len]
                    invoke sema.lookup_sym
                    if r0 == 0 then
                        a0 := s_line
                        addr.near @a1, sema.m_unk_ident
                        invoke sys.diag_err
                        goto .ret
                    end
                    mem32[s_tmp + defs.AstNode.d] = r0:32
                    a0 := r0
                    invoke sema.sym_ptr
                    t0:32 = mem32[r0 + defs.Sym.kind]
                    if t0 ~= defs.SYMK_LOCAL then
                        if t0 ~= defs.SYMK_SH_OUTPUT then
                            a0 := s_line
                            addr.near @a1, sema.m_not_lval
                            invoke sys.diag_err
                            goto .ret
                        end
                    else
                        // M3: reject assignment to SFLG_READONLY (e.g. for-loop induction var)
                        t0:32 = mem32[r0 + defs.Sym.flags]
                        t0 &= defs.SFLG_READONLY
                        if t0 ~= 0 then
                            a0 := s_line
                            addr.near @a1, sema.m_readonly
                            invoke sys.diag_err
                            goto .ret
                        end
                    end
                    t0:32 = mem32[r0 + defs.Sym.type_id]
                    mem64[stack + frame.tid] = t0
                    mem32[s_tmp + defs.AstNode.type_id] = t0:32
                    // Extend liveness of assigned local to current stmt_idx
                    t0 = mem64[s_ctx + ShSemaCtx.stmt_idx]
                    t1 = mem64[r0 + defs.Sym.val]
                    a1 := t1
                    a1 >>= 32
                    if t0 >u a1 then
                        t1:32 = t1:32
                        t0 <<= 32
                        t1 |= t0
                        mem64[r0 + defs.Sym.val] = t1
                    end

                    // Compound shift <<= / >>=
                    t1:32 = mem32[s_np + defs.AstNode.op]
                    if t1 == defs.TK_SHL_EQ then
                        goto .asg_shift
                    end
                    if t1 == defs.TK_SHR_EQ then
                        goto .asg_shift
                    end
                    goto .asg_norm

                .asg_shift:
                    // H3: validate LHS element type is u32 or i32
                    a0 = mem64[stack + frame.tid]
                    invoke sh_vec_elem_type
                    if r0 == 0 then
                        r0 = mem64[stack + frame.tid]
                    end
                    if r0 ~= defs.TY_ID_U32 then
                        if r0 ~= defs.TY_ID_I32 then
                            a0 := s_line
                            addr.near @a1, sema.m_bad_binary
                            invoke sys.diag_err
                        end
                    end
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    invoke sema.eval_const_expr
                    if r1 == 0 then
                        a0 := s_line
                        addr.near @a1, m_bad_sh_shift
                        invoke sys.diag_err
                        r0 = 0
                    elseif r0 >u 31 then
                        a0 := s_line
                        addr.near @a1, m_bad_sh_shift
                        invoke sys.diag_err
                        r0 = 0
                    end
                    mem64[s_np + defs.AstNode.val] = r0
                    goto .ret

                .asg_norm:
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    a1 := s_ctx
                    invoke check_expr
                    mem64[stack + frame.tmp1] = r1
                    t1:32 = mem32[s_np + defs.AstNode.op]
                    if t1 == defs.TK_EQ then
                        a1 := r0
                        a0 = mem64[stack + frame.tid]
                        invoke unify_types
                    else
                        a1 := r0
                        a0 = mem64[stack + frame.tid]
                        invoke unify_binop_types
                        if r0 ~= 0 then
                            t0 = mem64[stack + frame.tid]
                            if r0 ~= t0 then
                                r0 = 0
                            end
                        end
                    end
                    if r0 == 0 then
                        a0 := s_line
                        addr.near @a1, sema.m_ty_mismatch
                        invoke sys.diag_err
                    end
                    t1:32 = mem32[s_np + defs.AstNode.op]
                    if t1 ~= defs.TK_EQ then
                        a0 = mem64[stack + frame.tid]
                        invoke sh_vec_elem_type
                        if r0 == 0 then
                            r0 = mem64[stack + frame.tid]
                        end
                        t1:32 = mem32[s_np + defs.AstNode.op]
                        if t1 == defs.TK_SLASH_EQ then
                            if r0 ~= defs.TY_ID_F32 then
                                a0 := s_line
                                addr.near @a1, sema.m_bad_binary
                                invoke sys.diag_err
                            end
                        elseif t1 == defs.TK_AMP_EQ then
                            if r0 == defs.TY_ID_F32 then
                                a0 := s_line
                                addr.near @a1, sema.m_bad_binary
                                invoke sys.diag_err
                            end
                        elseif t1 == defs.TK_PIPE_EQ then
                            if r0 == defs.TY_ID_F32 then
                                a0 := s_line
                                addr.near @a1, sema.m_bad_binary
                                invoke sys.diag_err
                            end
                        elseif t1 == defs.TK_CARET_EQ then
                            if r0 == defs.TY_ID_F32 then
                                a0 := s_line
                                addr.near @a1, sema.m_bad_binary
                                invoke sys.diag_err
                            end
                        end
                    end
                    t0 = mem64[stack + frame.tmp1]
                    t1:32 = mem32[s_np + defs.AstNode.op]
                    if t1 ~= defs.TK_EQ then
                        t0 += 2
                    end
                    mem64[stack + frame.tmp1] = t0
                    a0 = mem64[stack + frame.tid]
                    invoke sh_type_lanes
                    t0 = mem64[stack + frame.tmp1]
                    if r0 >u 1 then
                        t0 += 5
                    end
                    a0 := s_ctx
                    a1 := t0
                    invoke record_temps
                    goto .ret
                end

                a0 := s_line
                addr.near @a1, sema.m_not_lval
                invoke sys.diag_err
                goto .ret
            end

            // if <bool_expr> then ... [elseif ... | else ...] end
            if s_kind == defs.NK_IF then
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                invoke check_expr
                mem64[stack + frame.tmp1] = r1
                if r0 ~= defs.TY_ID_BOOL then
                    if r0 ~= 0 then
                        a0 := s_line
                        addr.near @a1, m_bad_sh_cond
                        invoke sys.diag_err
                    end
                end
                a0 := s_ctx
                a1 = mem64[stack + frame.tmp1]
                a1 += 2
                invoke record_temps
                invoke sema.open_scope
                a0:32 = mem32[s_np + defs.AstNode.b]
                a1 := s_ctx
                invoke check_block
                invoke sema.close_scope
                a0:32 = mem32[s_np + defs.AstNode.c]
                if a0 ~= 0 then
                    invoke parser.node_ptr
                    t0:32 = mem32[r0 + defs.AstNode.kind]
                    if t0 == defs.NK_IF then
                        a0:32 = mem32[s_np + defs.AstNode.c]
                        a1 := s_ctx
                        invoke check_stmt
                    else
                        invoke sema.open_scope
                        a0:32 = mem32[s_np + defs.AstNode.c]
                        a1 := s_ctx
                        invoke check_block
                        invoke sema.close_scope
                    end
                end
                goto .ret
            end

            // while <bool_expr> do ... end
            if s_kind == defs.NK_WHILE then
                t0 = mem64[s_ctx + ShSemaCtx.stmt_idx]
                mem64[stack + frame.tmp1] = t0 // loop_start stmt_idx
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                invoke check_expr
                mem64[stack + frame.tmp2] = r1
                if r0 ~= defs.TY_ID_BOOL then
                    if r0 ~= 0 then
                        a0 := s_line
                        addr.near @a1, m_bad_sh_cond
                        invoke sys.diag_err
                    end
                end
                a0 := s_ctx
                a1 = mem64[stack + frame.tmp2]
                a1 += 2
                invoke record_temps
                // Reserve up to 2 temps for loop condition operands across loop body
                t0 = mem64[s_ctx + ShSemaCtx.cur_temp_base]
                t0 += 2
                mem64[s_ctx + ShSemaCtx.cur_temp_base] = t0
                invoke sema.open_scope
                a0:32 = mem32[s_np + defs.AstNode.b]
                a1 := s_ctx
                invoke check_block
                invoke sema.close_scope
                // Extend liveness of outer locals referenced inside loop to loop_end (C3: skip inside inlined helpers!)
                t0 = mem64[s_ctx + ShSemaCtx.in_helper]
                if t0 ~= 0 then
                    goto .wh_live_done
                end
                t0 = 0
                mem64[stack + frame.tmp2] = t0
                .wh_live_lp:
                t0 = mem64[stack + frame.tmp2]
                t1 = mem64[s_ctx + ShSemaCtx.num_loc_syms]
                if t0 >=u t1 then
                    goto .wh_live_done
                end
                t1 := t0
                t1 <<= 2
                a0 = mem64[s_ctx + ShSemaCtx.loc_syms_ptr]
                t1 += a0
                a0:32 = mem32[t1]
                invoke sema.sym_ptr
                t0 = mem64[r0 + defs.Sym.val]
                a1:32 = t0:32                 // def_stmt
                t1 = mem64[stack + frame.tmp1] // loop_start
                if a1 <u t1 then
                    a2 := t0
                    a2 >>= 32                 // last_use
                    if a2 >=u t1 then
                        a3 = mem64[s_ctx + ShSemaCtx.stmt_idx] // loop_end
                        if a3 >u a2 then
                            a3 <<= 32
                            a1 |= a3
                            mem64[r0 + defs.Sym.val] = a1
                        end
                    end
                end
                t0 = mem64[stack + frame.tmp2]
                t0 += 1
                mem64[stack + frame.tmp2] = t0
                goto .wh_live_lp
                .wh_live_done:
                t0 = mem64[s_ctx + ShSemaCtx.cur_temp_base]
                t0 -= 2
                mem64[s_ctx + ShSemaCtx.cur_temp_base] = t0
                goto .ret
            end

            // for i in lo ..< hi do ... end
            if s_kind == defs.NK_FOR_RANGE then
                t0 = mem64[s_ctx + ShSemaCtx.stmt_idx]
                mem64[stack + frame.tmp1] = t0 // loop_start
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                invoke check_expr
                mem64[stack + frame.tid] = r0
                a0 := s_ctx
                a1 := r1
                invoke record_temps
                a0:32 = mem32[s_np + defs.AstNode.b]
                a1 := s_ctx
                invoke check_expr
                mem64[stack + frame.itid] = r0
                a0 := s_ctx
                a1 := r1
                a1 += 2
                invoke record_temps
                a0 = mem64[stack + frame.tid]
                a1 = mem64[stack + frame.itid]
                invoke unify_types
                if r0 == 0 then
                    a0 := s_line
                    addr.near @a1, sema.m_ty_mismatch
                    invoke sys.diag_err
                    r0 = defs.TY_ID_U32
                else
                    a0 := r0
                    invoke concretize_type
                end
                if r0 ~= defs.TY_ID_U32 then
                    if r0 ~= defs.TY_ID_I32 then
                        a0 := s_line
                        addr.near @a1, sema.m_ty_mismatch
                        invoke sys.diag_err
                        r0 = defs.TY_ID_U32
                    end
                end
                mem64[stack + frame.tid] = r0
                mem32[s_np + defs.AstNode.type_id] = r0:32

                invoke sema.open_scope
                a0 = defs.SYMK_LOCAL
                a1 = mem64[state + defs.State.cur_scope]
                a2 = mem64[s_np + defs.AstNode.ptr]
                a3 = mem64[s_np + defs.AstNode.len]
                a4 := s_line
                invoke sema.alloc_sym
                if r0 ~= 0 then
                    mem32[s_np + defs.AstNode.d] = r0:32
                    a0 := r0
                    invoke sema.sym_ptr
                    t0 = mem64[stack + frame.tid]
                    mem32[r0 + defs.Sym.type_id] = t0:32
                    t0 = mem64[s_ctx + ShSemaCtx.next_local]
                    mem32[r0 + defs.Sym.slot] = t0:32
                    t0 += 1
                    mem64[s_ctx + ShSemaCtx.next_local] = t0
                    t1 = defs.SFLG_INIT | defs.SFLG_READONLY
                    mem32[r0 + defs.Sym.flags] = t1:32
                    t0 = mem64[stack + frame.tmp1]
                    t1 := t0
                    t1 <<= 32
                    t0 |= t1
                    mem64[r0 + defs.Sym.val] = t0
                    t1 = mem64[s_ctx + ShSemaCtx.in_helper]
                    if t1 == 0 then
                        a0 := s_ctx
                        a1:32 = mem32[s_np + defs.AstNode.d]
                        invoke push_loc_sym
                    end
                end

                t0 = mem64[s_ctx + ShSemaCtx.cur_temp_base]
                t0 += 2
                mem64[s_ctx + ShSemaCtx.cur_temp_base] = t0
                a0:32 = mem32[s_np + defs.AstNode.c]
                a1 := s_ctx
                invoke check_block
                // Extend loop var + outer locals liveness to loop_end
                t0 = mem64[s_ctx + ShSemaCtx.stmt_idx]
                t0 += 1
                mem64[s_ctx + ShSemaCtx.stmt_idx] = t0
                a0:32 = mem32[s_np + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sema.sym_ptr
                    t0 = mem64[r0 + defs.Sym.val]
                    t0:32 = t0:32
                    t1 = mem64[s_ctx + ShSemaCtx.stmt_idx]
                    t1 <<= 32
                    t0 |= t1
                    mem64[r0 + defs.Sym.val] = t0
                end
                // C3: skip caller loc_syms loop extension when inside inlined helper
                t0 = mem64[s_ctx + ShSemaCtx.in_helper]
                if t0 ~= 0 then
                    goto .for_live_done
                end
                t0 = 0
                mem64[stack + frame.tmp2] = t0
                .for_live_lp:
                t0 = mem64[stack + frame.tmp2]
                t1 = mem64[s_ctx + ShSemaCtx.num_loc_syms]
                if t0 >=u t1 then
                    goto .for_live_done
                end
                t1 := t0
                t1 <<= 2
                a0 = mem64[s_ctx + ShSemaCtx.loc_syms_ptr]
                t1 += a0
                a0:32 = mem32[t1]
                invoke sema.sym_ptr
                t0 = mem64[r0 + defs.Sym.val]
                a1:32 = t0:32
                t1 = mem64[stack + frame.tmp1]
                if a1 <u t1 then
                    a2 := t0
                    a2 >>= 32
                    if a2 >=u t1 then
                        a3 = mem64[s_ctx + ShSemaCtx.stmt_idx]
                        if a3 >u a2 then
                            a3 <<= 32
                            a1 |= a3
                            mem64[r0 + defs.Sym.val] = a1
                        end
                    end
                end
                t0 = mem64[stack + frame.tmp2]
                t0 += 1
                mem64[stack + frame.tmp2] = t0
                goto .for_live_lp
                .for_live_done:
                invoke sema.close_scope
                t0 = mem64[s_ctx + ShSemaCtx.cur_temp_base]
                t0 -= 2
                mem64[s_ctx + ShSemaCtx.cur_temp_base] = t0
                goto .ret
            end

            // const if <const_expr> then ... [else ...] end
            if s_kind == defs.NK_CONST_IF then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke sema.eval_const_expr
                if r1 == 0 then
                    a0 := s_line
                    addr.near @a1, sema.m_not_const
                    invoke sys.diag_err
                    goto .ret
                end
                if r0 ~= 0 then
                    t0 = 1
                    mem64[s_np + defs.AstNode.val] = t0
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    a1 := s_ctx
                    invoke check_block
                else
                    t0 = 2
                    mem64[s_np + defs.AstNode.val] = t0
                    a0:32 = mem32[s_np + defs.AstNode.c]
                    if a0 ~= 0 then
                        invoke parser.node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.kind]
                        if t0 == defs.NK_CONST_IF then
                            a0:32 = mem32[s_np + defs.AstNode.c]
                            a1 := s_ctx
                            invoke check_stmt
                        else
                            a0:32 = mem32[s_np + defs.AstNode.c]
                            a1 := s_ctx
                            invoke check_block
                        end
                    end
                end
                goto .ret
            end

            // Expression statement: barrier() | discard() | export_prim_id() | store_shared32(off, val) | atomic_*()
            if s_kind == defs.NK_EXPR_STMT then
                a0:32 = mem32[s_np + defs.AstNode.a]
                if a0 ~= 0 then
                    invoke parser.node_ptr
                    s_tmp := r0
                    t0:32 = mem32[s_tmp + defs.AstNode.kind]
                    if t0 == defs.NK_CALL then
                        a0:32 = mem32[s_tmp + defs.AstNode.a]
                        invoke parser.node_ptr
                        mem64[stack + frame.tmp2] = r0
                        t0:32 = mem32[r0 + defs.AstNode.kind]
                        if t0 == defs.NK_IDENT then
                            a1 = mem64[r0 + defs.AstNode.len]
                            a0 = mem64[r0 + defs.AstNode.ptr]
                            addr.near @a2, s_barrier
                            invoke sys.streq_cstr
                            if r0 ~= 0 then
                                t0 = mem64[s_ctx + ShSemaCtx.stage]
                                if t0 ~= defs.SH_STAGE_COMPUTE then
                                    a0 := s_line
                                    addr.near @a1, m_bad_sh_stage
                                    invoke sys.diag_err
                                end
                                t0:32 = mem32[s_tmp + defs.AstNode.c]
                                if t0 ~= 0 then
                                    a0 := s_line
                                    addr.near @a1, sema.m_bad_argc
                                    invoke sys.diag_err
                                end
                                t0 = SH_STMT_BARRIER
                                mem32[s_tmp + defs.AstNode.op] = t0:32
                                goto .ret
                            end
                            t1 = mem64[stack + frame.tmp2]
                            a0 = mem64[t1 + defs.AstNode.ptr]
                            a1 = mem64[t1 + defs.AstNode.len]
                            addr.near @a2, s_stmt_disc
                            invoke sys.streq_cstr
                            if r0 ~= 0 then
                                t0 = mem64[s_ctx + ShSemaCtx.stage]
                                if t0 ~= defs.SH_STAGE_FRAGMENT then
                                    a0 := s_line
                                    addr.near @a1, m_bad_sh_stage
                                    invoke sys.diag_err
                                end
                                t0:32 = mem32[s_tmp + defs.AstNode.c]
                                if t0 ~= 0 then
                                    a0 := s_line
                                    addr.near @a1, sema.m_bad_argc
                                    invoke sys.diag_err
                                end
                                t0 = SH_STMT_DISCARD
                                mem32[s_tmp + defs.AstNode.op] = t0:32
                                goto .ret
                            end
                            t1 = mem64[stack + frame.tmp2]
                            a0 = mem64[t1 + defs.AstNode.ptr]
                            a1 = mem64[t1 + defs.AstNode.len]
                            addr.near @a2, s_stmt_epid
                            invoke sys.streq_cstr
                            if r0 ~= 0 then
                                t0 = mem64[s_ctx + ShSemaCtx.stage]
                                if t0 ~= defs.SH_STAGE_VERTEX then
                                    a0 := s_line
                                    addr.near @a1, m_bad_sh_stage
                                    invoke sys.diag_err
                                end
                                t0:32 = mem32[s_tmp + defs.AstNode.c]
                                if t0 ~= 0 then
                                    a0 := s_line
                                    addr.near @a1, sema.m_bad_argc
                                    invoke sys.diag_err
                                end
                                t0 = SH_STMT_EXP_PID
                                mem32[s_tmp + defs.AstNode.op] = t0:32
                                goto .ret
                            end
                            t1 = mem64[stack + frame.tmp2]
                            a0 = mem64[t1 + defs.AstNode.ptr]
                            a1 = mem64[t1 + defs.AstNode.len]
                            addr.near @a2, s_intr_stsh32
                            invoke sys.streq_cstr
                            if r0 ~= 0 then
                                // H4: store_shared32 requires compute stage + shared=
                                t0 = mem64[s_ctx + ShSemaCtx.stage]
                                if t0 ~= defs.SH_STAGE_COMPUTE then
                                    a0 := s_line
                                    addr.near @a1, m_bad_sh_stage
                                    invoke sys.diag_err
                                else
                                    t0 = mem64[s_ctx + ShSemaCtx.has_shared]
                                    if t0 == 0 then
                                        a0 := s_line
                                        addr.near @a1, m_bad_sh_stage
                                        invoke sys.diag_err
                                    end
                                end
                                t0:32 = mem32[s_tmp + defs.AstNode.c]
                                if t0 ~= 2 then
                                    a0 := s_line
                                    addr.near @a1, sema.m_bad_argc
                                    invoke sys.diag_err
                                    goto .ret
                                end
                                a0:32 = mem32[s_tmp + defs.AstNode.b]
                                mem64[stack + frame.tid] = a0
                                a1 := s_ctx
                                invoke check_expr
                                mem64[stack + frame.tmp1] = r1
                                // H5: off must be integer (u32/i32/untyped_int)
                                if r0 ~= defs.TY_ID_U32 then
                                    if r0 ~= defs.TY_ID_I32 then
                                        if r0 ~= defs.TY_ID_UNTYPED_INT then
                                            if r0 ~= 0 then
                                                a0 := s_line
                                                addr.near @a1, sema.m_ty_mismatch
                                                invoke sys.diag_err
                                            end
                                        end
                                    end
                                end
                                a0 = mem64[stack + frame.tid]
                                invoke parser.node_ptr
                                a0:32 = mem32[r0 + defs.AstNode.next]
                                a1 := s_ctx
                                invoke check_expr
                                mem64[stack + frame.itid] = r0
                                t0 = mem64[stack + frame.tmp1]
                                if r1 >u t0 then
                                    t0 := r1
                                end
                                t0 += 2
                                mem64[stack + frame.tmp1] = t0
                                // H5: val must be shader scalar (u32/i32/f32/untyped)
                                a0 = mem64[stack + frame.itid]
                                if a0 ~= 0 then
                                    invoke concretize_type
                                    a0 := r0
                                    invoke is_shader_scalar
                                    if r0 == 0 then
                                        a0 := s_line
                                        addr.near @a1, sema.m_ty_mismatch
                                        invoke sys.diag_err
                                    end
                                end
                                a0 := s_ctx
                                a1 = mem64[stack + frame.tmp1]
                                invoke record_temps
                                t0 = SH_STMT_STORE_SH32
                                mem32[s_tmp + defs.AstNode.op] = t0:32
                                goto .ret
                            end
                            // store32_bda(lo: u32, hi: u32, off: const u32, val: u32)
                            t1 = mem64[stack + frame.tmp2]
                            a0 = mem64[t1 + defs.AstNode.ptr]
                            a1 = mem64[t1 + defs.AstNode.len]
                            addr.near @a2, s_intr_stbda
                            invoke sys.streq_cstr
                            if r0 ~= 0 then
                                t0:32 = mem32[s_tmp + defs.AstNode.c]
                                if t0 ~= 4 then
                                    a0 := s_line
                                    addr.near @a1, sema.m_bad_argc
                                    invoke sys.diag_err
                                    goto .ret
                                end
                                a0:32 = mem32[s_tmp + defs.AstNode.b]
                                mem64[stack + frame.tid] = a0
                                a1 := s_ctx
                                invoke check_expr
                                mem64[stack + frame.tmp1] = r1
                                a1 := r0
                                a0 = defs.TY_ID_U32
                                invoke unify_types
                                if r0 == 0 then
                                    a0 := s_line
                                    addr.near @a1, sema.m_ty_mismatch
                                    invoke sys.diag_err
                                end
                                a0 = mem64[stack + frame.tid]
                                invoke parser.node_ptr
                                a0:32 = mem32[r0 + defs.AstNode.next]
                                mem64[stack + frame.tid] = a0
                                a1 := s_ctx
                                invoke check_expr
                                t0 = mem64[stack + frame.tmp1]
                                if r1 >u t0 then
                                    t0 := r1
                                end
                                mem64[stack + frame.tmp1] = t0
                                a1 := r0
                                a0 = defs.TY_ID_U32
                                invoke unify_types
                                if r0 == 0 then
                                    a0 := s_line
                                    addr.near @a1, sema.m_ty_mismatch
                                    invoke sys.diag_err
                                end
                                a0 = mem64[stack + frame.tid]
                                invoke parser.node_ptr
                                a0:32 = mem32[r0 + defs.AstNode.next]
                                mem64[stack + frame.tid] = a0
                                invoke sema.eval_const_expr
                                if r1 == 0 then
                                    a0 := s_line
                                    addr.near @a1, m_bad_sh_expr
                                    invoke sys.diag_err
                                    r0 = 0
                                end
                                mem64[s_tmp + defs.AstNode.val] = r0
                                a0 = mem64[stack + frame.tid]
                                invoke parser.node_ptr
                                a0:32 = mem32[r0 + defs.AstNode.next]
                                a1 := s_ctx
                                invoke check_expr
                                mem64[stack + frame.itid] = r0
                                t0 = mem64[stack + frame.tmp1]
                                if r1 >u t0 then
                                    t0 := r1
                                end
                                t0 += 3
                                mem64[stack + frame.tmp1] = t0
                                a0 = mem64[stack + frame.itid]
                                if a0 ~= 0 then
                                    invoke concretize_type
                                    a0 := r0
                                    invoke is_shader_scalar
                                    if r0 == 0 then
                                        a0 := s_line
                                        addr.near @a1, sema.m_ty_mismatch
                                        invoke sys.diag_err
                                    end
                                end
                                a0 := s_ctx
                                a1 = mem64[stack + frame.tmp1]
                                invoke record_temps
                                t0 = SH_STMT_STORE32_BDA
                                mem32[s_tmp + defs.AstNode.op] = t0:32
                                goto .ret
                            end
                            // store16(buf, byte_off: u32, val: f32)
                            t1 = mem64[stack + frame.tmp2]
                            a0 = mem64[t1 + defs.AstNode.ptr]
                            a1 = mem64[t1 + defs.AstNode.len]
                            addr.near @a2, s_intr_st16
                            invoke sys.streq_cstr
                            if r0 ~= 0 then
                                t0:32 = mem32[s_tmp + defs.AstNode.c]
                                if t0 ~= 3 then
                                    a0 := s_line
                                    addr.near @a1, sema.m_bad_argc
                                    invoke sys.diag_err
                                    goto .ret
                                end
                                a0:32 = mem32[s_tmp + defs.AstNode.b]
                                mem64[stack + frame.tid] = a0
                                invoke parser.node_ptr
                                t0:32 = mem32[r0 + defs.AstNode.kind]
                                if t0 ~= defs.NK_IDENT then
                                    a0 := s_line
                                    addr.near @a1, m_bad_sh_call
                                    invoke sys.diag_err
                                    goto .ret
                                end
                                mem64[stack + frame.itid] = r0
                                a1 = mem64[r0 + defs.AstNode.len]
                                a0 = mem64[r0 + defs.AstNode.ptr]
                                invoke sema.lookup_sym
                                if r0 == 0 then
                                    a0 := s_line
                                    addr.near @a1, sema.m_unk_ident
                                    invoke sys.diag_err
                                    goto .ret
                                end
                                t1 = mem64[stack + frame.itid]
                                mem32[t1 + defs.AstNode.d] = r0:32
                                a0 := r0
                                invoke sema.sym_ptr
                                t0:32 = mem32[r0 + defs.Sym.kind]
                                if t0 ~= defs.SYMK_SH_BUFFER then
                                    a0 := s_line
                                    addr.near @a1, m_bad_sh_call
                                    invoke sys.diag_err
                                else
                                    t0:32 = mem32[r0 + defs.Sym.flags]
                                    t0 &= defs.SHB_READONLY
                                    if t0 ~= 0 then
                                        a0 := s_line
                                        addr.near @a1, m_ro_write
                                        invoke sys.diag_err
                                    end
                                end
                                t1 = mem64[stack + frame.itid]
                                a0:32 = mem32[t1 + defs.AstNode.next]
                                mem64[stack + frame.tid] = a0
                                a1 := s_ctx
                                invoke check_expr
                                mem64[stack + frame.tmp1] = r1
                                if r0 ~= defs.TY_ID_U32 then
                                    if r0 ~= defs.TY_ID_I32 then
                                        if r0 ~= defs.TY_ID_UNTYPED_INT then
                                            if r0 ~= 0 then
                                                a0 := s_line
                                                addr.near @a1, sema.m_ty_mismatch
                                                invoke sys.diag_err
                                            end
                                        end
                                    end
                                end
                                a0 = mem64[stack + frame.tid]
                                invoke parser.node_ptr
                                a0:32 = mem32[r0 + defs.AstNode.next]
                                a1 := s_ctx
                                invoke check_expr
                                t0 = mem64[stack + frame.tmp1]
                                if r1 >u t0 then
                                    t0 := r1
                                end
                                t0 += 2
                                mem64[stack + frame.tmp1] = t0
                                a1 := r0
                                a0 = defs.TY_ID_F32
                                invoke unify_types
                                if r0 == 0 then
                                    a0 := s_line
                                    addr.near @a1, sema.m_ty_mismatch
                                    invoke sys.diag_err
                                end
                                a0 := s_ctx
                                a1 = mem64[stack + frame.tmp1]
                                invoke record_temps
                                t0 = SH_STMT_STORE16
                                mem32[s_tmp + defs.AstNode.op] = t0:32
                                goto .ret
                            end
                            // image_store(tex: texture2d, x: u32, y: u32, value: u32/f32 scalar or 4-lane vector)
                            t1 = mem64[stack + frame.tmp2]
                            a0 = mem64[t1 + defs.AstNode.ptr]
                            a1 = mem64[t1 + defs.AstNode.len]
                            addr.near @a2, s_intr_imgst
                            invoke sys.streq_cstr
                            if r0 ~= 0 then
                                t0 = mem64[s_ctx + ShSemaCtx.stage]
                                if t0 ~= defs.SH_STAGE_COMPUTE then
                                    a0 := s_line
                                    addr.near @a1, m_bad_sh_stage
                                    invoke sys.diag_err
                                end
                                t0:32 = mem32[s_tmp + defs.AstNode.c]
                                if t0 ~= 4 then
                                    a0 := s_line
                                    addr.near @a1, sema.m_bad_argc
                                    invoke sys.diag_err
                                    goto .ret
                                end
                                // arg0 must be a declared SYMK_SH_TEXTURE binding
                                a0:32 = mem32[s_tmp + defs.AstNode.b]
                                mem64[stack + frame.tid] = a0
                                invoke parser.node_ptr
                                t0:32 = mem32[r0 + defs.AstNode.kind]
                                if t0 ~= defs.NK_IDENT then
                                    a0 := s_line
                                    addr.near @a1, m_bad_image_tex
                                    invoke sys.diag_err
                                else
                                    a1 = mem64[r0 + defs.AstNode.len]
                                    a0 = mem64[r0 + defs.AstNode.ptr]
                                    invoke sema.lookup_sym
                                    if r0 == 0 then
                                        a0 := s_line
                                        addr.near @a1, m_bad_image_tex
                                        invoke sys.diag_err
                                    else
                                        mem64[stack + frame.itid] = r0
                                        a0 := r0
                                        invoke sema.sym_ptr
                                        t0:32 = mem32[r0 + defs.Sym.kind]
                                        if t0 ~= defs.SYMK_SH_TEXTURE then
                                            a0 := s_line
                                            addr.near @a1, m_bad_image_tex
                                            invoke sys.diag_err
                                        else
                                            t0:32 = mem32[r0 + defs.Sym.slot]
                                            mem64[s_tmp + defs.AstNode.val] = t0
                                            a0 = mem64[s_ctx + ShSemaCtx.binds_head]
                                            a1 = mem64[stack + frame.itid]
                                            a2 = SHB_FLG_IMG
                                            invoke mark_tex_use
                                        end
                                    end
                                end
                                // Count only materialized operands; earlier results stay live.
                                t0 = 0
                                mem64[stack + frame.tmp1] = t0
                                mem64[stack + frame.image_arg] = t0
                                while t0 <u 3 do
                                    a0 = mem64[stack + frame.tid]
                                    invoke parser.node_ptr
                                    a0:32 = mem32[r0 + defs.AstNode.next]
                                    mem64[stack + frame.tid] = a0
                                    a1 := s_ctx
                                    invoke check_expr
                                    mem64[stack + frame.itid] = r0
                                    mem64[stack + frame.tmp2] = r1
                                    t0 = mem64[stack + frame.image_arg]
                                    if t0 <u 2 then
                                        a1 := r0
                                        a0 = defs.TY_ID_U32
                                        invoke unify_types
                                        if r0 == 0 then
                                            a0 := s_line
                                            addr.near @a1, sema.m_ty_mismatch
                                            invoke sys.diag_err
                                        end
                                    else
                                        match r0
                                            when 0, defs.TY_ID_U32, defs.TY_ID_F32, defs.TY_ID_U32X4, defs.TY_ID_F32X4, defs.TY_ID_UNTYPED_INT, defs.TY_ID_UNTYPED_FLOAT goto .image_type_ok
                                            else
                                                a0 := s_line
                                                addr.near @a1, sema.m_ty_mismatch
                                                invoke sys.diag_err
                                        end
                                    end
                                    .image_type_ok:
                                    a0 = mem64[stack + frame.tid]
                                    a1 = 0
                                    invoke try_static_vreg
                                    if r0 == 0 then
                                        t0 = mem64[stack + frame.tmp1]
                                        t1 = mem64[stack + frame.itid]
                                        if t1 == defs.TY_ID_U32X4 then
                                            t0 += 4
                                        elseif t1 == defs.TY_ID_F32X4 then
                                            t0 += 4
                                        else
                                            t0 += 1
                                        end
                                        mem64[stack + frame.tmp1] = t0
                                        a1 = mem64[stack + frame.tmp2]
                                        a1 += t0
                                        a0 := s_ctx
                                        invoke record_temps
                                    end
                                    t0 = mem64[stack + frame.image_arg]
                                    t0 += 1
                                    mem64[stack + frame.image_arg] = t0
                                end
                                t0 = SH_STMT_IMAGE_STORE
                                mem32[s_tmp + defs.AstNode.op] = t0:32
                                goto .ret
                            end
                            // H5: allow atomic_*() as standalone expression statement
                            t1 = mem64[stack + frame.tmp2]
                            a0 = mem64[t1 + defs.AstNode.ptr]
                            a1 = mem64[t1 + defs.AstNode.len]
                            invoke lookup_sh_intrinsic
                            if r0 >=u SH_INTR_ATOM_ADD32 then
                                if r0 <=u SH_INTR_ATOM_CAS32 then
                                    a0:32 = mem32[s_np + defs.AstNode.a]
                                    a1 := s_ctx
                                    invoke check_expr
                                    a0 := s_ctx
                                    a1 := r1
                                    a1 += 1
                                    invoke record_temps
                                    goto .ret
                                end
                            end
                        end
                    end
                end
                a0 := s_line
                addr.near @a1, m_bad_sh_stmt
                invoke sys.diag_err
                goto .ret
            end

            a0 := s_line
            addr.near @a1, m_bad_sh_stmt
            invoke sys.diag_err
        .ret:
        end
        ret
    end

// check_block(blk_nid: arg0, ctx: arg1)
check_block:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_cur @ abi.s0, s_ctx @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            if a0 == 0 then
                goto .ret
            end
            s_ctx := a1
            invoke parser.node_ptr
            s_cur:32 = mem32[r0 + defs.AstNode.a]
            while s_cur ~= 0 do
                a0 := s_cur
                a1 := s_ctx
                invoke check_stmt
                a0 := s_cur
                invoke parser.node_ptr
                s_cur:32 = mem32[r0 + defs.AstNode.next]
            end
        .ret:
        end
        ret
    end

// check_body(shader_nid: arg0)
check_body:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_np @ abi.s0, s_cur @ abi.s1, s_bp @ abi.s2, s_ctx @ abi.s3, s_line @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(c_sym: u64, c_lanes: u64, c_def: u64, c_end: u64, mrt_hi: u64, vary_lanes: u64, ctx: ShSemaCtx, slot_end: u32[128]), align 16
            invoke parser.node_ptr
            s_np := r0
            s_line:32 = mem32[s_np + defs.AstNode.line]
            addr_stack @s_ctx, frame.ctx
            t0 = 0
            mem64[s_ctx + ShSemaCtx.next_local] = t0
            mem64[s_ctx + ShSemaCtx.max_temps] = t0
            mem64[s_ctx + ShSemaCtx.cur_temp_base] = t0
            mem64[s_ctx + ShSemaCtx.inline_depth] = t0
            mem64[s_ctx + ShSemaCtx.stmt_idx] = t0
            mem64[s_ctx + ShSemaCtx.num_loc_syms] = t0
            mem64[s_ctx + ShSemaCtx.cap_loc_syms] = t0
            mem64[s_ctx + ShSemaCtx.loc_syms_ptr] = t0
            mem64[s_ctx + ShSemaCtx.bary_used_mask] = t0
            mem64[s_ctx + ShSemaCtx.has_vary_in] = t0
            mem64[s_ctx + ShSemaCtx.vary_in_bp] = t0
            mem64[s_ctx + ShSemaCtx.has_shared] = t0
            mem64[s_ctx + ShSemaCtx.in_helper] = t0
            mem64[s_ctx + ShSemaCtx.helper_ret_tid] = t0
            mem64[s_ctx + ShSemaCtx.cur_mod_sym] = t0
            mem64[stack + frame.vary_lanes] = t0
            // Head of the binding list: lets texture usage (sample2d / image_store) be recorded
            // on the declared binding nodes for compile-time reflection.
            t0:32 = mem32[s_np + defs.AstNode.a]
            mem64[s_ctx + ShSemaCtx.binds_head] = t0
            a0:32 = mem32[s_np + defs.AstNode.c]
            if a0 ~= 0 then
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.flags]
                t0 &= defs.SHM_HAS_SHARED
                if t0 ~= 0 then
                    t0 = 1
                    mem64[s_ctx + ShSemaCtx.has_shared] = t0
                end
            end
            t0 = 4
            mem64[stack + frame.mrt_hi] = t0
            t0:32 = mem32[s_np + defs.AstNode.op]
            mem64[s_ctx + ShSemaCtx.stage] = t0

            // For fragment shaders, pre-scan declared MRTs to find minimal mrt_hi (4..16)
            if t0 == defs.SH_STAGE_FRAGMENT then
                s_cur:32 = mem32[s_np + defs.AstNode.a]
                while s_cur ~= 0 do
                    a0 := s_cur
                    invoke parser.node_ptr
                    s_bp := r0
                    t0:32 = mem32[s_bp + defs.AstNode.op]
                    if t0 == defs.SHB_MRT then
                        t1 = mem64[s_bp + defs.AstNode.val]
                        t1 += 1
                        t1 <<= 2
                        t0 = mem64[stack + frame.mrt_hi]
                        if t1 >u t0 then
                            mem64[stack + frame.mrt_hi] = t1
                        end
                    elseif t0 == defs.SHB_OUTPUT then
                        t0:32 = mem32[s_bp + defs.AstNode.flags]
                        if t0 >=u defs.SHSEM_MRT0 then
                            t1 := t0
                            t1 -= defs.SHSEM_MRT0
                            t1 += 1
                            t1 <<= 2
                            t0 = mem64[stack + frame.mrt_hi]
                            if t1 >u t0 then
                                mem64[stack + frame.mrt_hi] = t1
                            end
                        end
                    end
                    s_cur:32 = mem32[s_bp + defs.AstNode.next]
                end
            end

            invoke sema.open_scope

            // Register shader bindings in scope 1
            t0:32 = mem32[s_np + defs.AstNode.op]
            if t0 == defs.SH_STAGE_VERTEX then
                t1 = 20
                mem64[s_ctx + ShSemaCtx.next_local] = t1
            elseif t0 == defs.SH_STAGE_FRAGMENT then
                t1 = mem64[stack + frame.mrt_hi]
                mem64[s_ctx + ShSemaCtx.next_local] = t1
            end
            s_cur:32 = mem32[s_np + defs.AstNode.a]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_bp := r0
                t0:32 = mem32[s_bp + defs.AstNode.op]
                if t0 == defs.SHB_MRT then
                    s_cur:32 = mem32[s_bp + defs.AstNode.next]
                    continue
                end
                a0 = mem64[s_bp + defs.AstNode.ptr]
                a1 = mem64[s_bp + defs.AstNode.len]
                a2 = mem64[state + defs.State.cur_scope]
                invoke sema.lookup_sym_in_scope
                if r0 ~= 0 then
                    a0:32 = mem32[s_bp + defs.AstNode.line]
                    addr.near @a1, m_dup_sh_bind
                    invoke sys.diag_err
                else
                    t0:32 = mem32[s_bp + defs.AstNode.op]
                    if t0 == defs.SHB_UNIFORM then
                        a0 = defs.SYMK_SH_UNIFORM
                    elseif t0 == defs.SHB_TEXTURE then
                        a0 = defs.SYMK_SH_TEXTURE
                    elseif t0 == defs.SHB_INPUT then
                        a0 = defs.SYMK_SH_INPUT
                    elseif t0 == defs.SHB_OUTPUT then
                        a0 = defs.SYMK_SH_OUTPUT
                    else
                        a0 = defs.SYMK_SH_BUFFER
                    end
                    a1 = mem64[state + defs.State.cur_scope]
                    a2 = mem64[s_bp + defs.AstNode.ptr]
                    a3 = mem64[s_bp + defs.AstNode.len]
                    a4:32 = mem32[s_bp + defs.AstNode.line]
                    invoke sema.alloc_sym
                    if r0 ~= 0 then
                        mem32[s_bp + defs.AstNode.d] = r0:32
                        a0 := r0
                        invoke sema.sym_ptr
                        t0:32 = mem32[s_bp + defs.AstNode.type_id]
                        mem32[r0 + defs.Sym.type_id] = t0:32
                        t0:32 = mem32[s_bp + defs.AstNode.flags]
                        mem32[r0 + defs.Sym.flags] = t0:32
                        t1:32 = mem32[s_bp + defs.AstNode.op]
                        if t1 == defs.SHB_OUTPUT then
                            if t0 == defs.SHSEM_CLIP_POS then
                                t1 = 4
                                mem32[r0 + defs.Sym.slot] = t1:32
                            elseif t0 == defs.SHSEM_VARYINGS then
                                t1 = 8
                                mem32[r0 + defs.Sym.slot] = t1:32
                                a0:32 = mem32[s_bp + defs.AstNode.type_id]
                                invoke sh_type_lanes
                                mem64[stack + frame.vary_lanes] = r0
                                if r0 >u 16 then
                                    a0:32 = mem32[s_bp + defs.AstNode.line]
                                    addr.near @a1, m_vary_limit
                                    invoke sys.diag_err
                                end
                            elseif t0 == defs.SHSEM_MRT0 then
                                t1 = 0
                                mem32[r0 + defs.Sym.slot] = t1:32
                            elseif t0 == defs.SHSEM_MRT1 then
                                t1 = 4
                                mem32[r0 + defs.Sym.slot] = t1:32
                            elseif t0 == defs.SHSEM_MRT2 then
                                t1 = 8
                                mem32[r0 + defs.Sym.slot] = t1:32
                            elseif t0 == defs.SHSEM_MRT3 then
                                t1 = 12
                                mem32[r0 + defs.Sym.slot] = t1:32
                            else
                                a0:32 = mem32[s_bp + defs.AstNode.line]
                                addr.near @a1, m_bad_sys_id
                                invoke sys.diag_err
                            end
                        elseif t1 == defs.SHB_INPUT then
                            if t0 == defs.SHSEM_VARYINGS then
                                t1 = mem64[stack + frame.mrt_hi]
                                mem32[r0 + defs.Sym.slot] = t1:32
                                t0 = mem64[s_ctx + ShSemaCtx.has_vary_in]
                                if t0 ~= 0 then
                                    a0:32 = mem32[s_bp + defs.AstNode.line]
                                    addr.near @a1, m_dup_vary
                                    invoke sys.diag_err
                                else
                                    t0 = 1
                                    mem64[s_ctx + ShSemaCtx.has_vary_in] = t0
                                    mem64[s_ctx + ShSemaCtx.vary_in_bp] = s_bp
                                end
                                a0:32 = mem32[s_bp + defs.AstNode.type_id]
                                invoke sh_type_lanes
                                mem64[stack + frame.c_lanes] = r0
                                mem64[stack + frame.vary_lanes] = r0
                                if r0 >u 16 then
                                    a0:32 = mem32[s_bp + defs.AstNode.line]
                                    addr.near @a1, m_vary_limit
                                    invoke sys.diag_err
                                end
                                t0:32 = mem32[s_np + defs.AstNode.op]
                                if t0 == defs.SH_STAGE_VERTEX then
                                    t0 = 8
                                else
                                    t0 = mem64[stack + frame.mrt_hi]
                                end
                                t1 = mem64[stack + frame.c_lanes]
                                t0 += t1
                                t1 = mem64[s_ctx + ShSemaCtx.next_local]
                                if t0 >u t1 then
                                    mem64[s_ctx + ShSemaCtx.next_local] = t0
                                end
                            elseif t0 == defs.SHSEM_IN_POS then
                            elseif t0 == defs.SHSEM_IN_COL then
                            elseif t0 == defs.SHSEM_IN_UV then
                            elseif t0 == defs.SHSEM_INSTANCE_ID then
                            elseif t0 == defs.SHSEM_PRIM_ID then
                            else
                                // H4: reject invalid input semantics
                                a0:32 = mem32[s_bp + defs.AstNode.line]
                                addr.near @a1, m_bad_sys_id
                                invoke sys.diag_err
                            end
                        else
                            t0 = mem64[s_bp + defs.AstNode.val]
                            mem32[r0 + defs.Sym.slot] = t0:32
                        end
                    end
                end
                s_cur:32 = mem32[s_bp + defs.AstNode.next]
            end

            // Check shader body statements
            a0:32 = mem32[s_np + defs.AstNode.b]
            a1 := s_ctx
            invoke check_block

            // Save bary_used_mask on @ varyings input binding (if any)
            t0 = mem64[s_ctx + ShSemaCtx.vary_in_bp]
            if t0 ~= 0 then
                t1 = mem64[s_ctx + ShSemaCtx.bary_used_mask]
                mem64[t0 + defs.AstNode.val] = t1
            end

            invoke sema.close_scope

            // Linear-scan liveness compaction across ALL 3 stages (compute, vertex, fragment)!
            // Fixed hardware I/O vregs are marked permanently occupied (0xFFFFFFFF) so locals pack around them tightly.
            t0 = mem64[s_ctx + ShSemaCtx.num_loc_syms]
            if t0 == 0 then
                // P8: reclaim wasted VS vregs (v(8+vary_lanes)..v19) when shader has 0 locals
                t0:32 = mem32[s_np + defs.AstNode.op]
                if t0 == defs.SH_STAGE_VERTEX then
                    t0 = mem64[stack + frame.vary_lanes]
                    t0 += 8
                    mem64[s_ctx + ShSemaCtx.next_local] = t0
                end
            else
                // C7: uncapped — iterate ALL 0..num_loc_syms-1 via arena-backed loc_syms_ptr!
                // Zero slot_end[0..127]
                addr_stack @a0, frame.slot_end
                a1 = 0
                t1 = 0
                while a1 <u 128 do
                    mem32[a0 + a1 * 4] = t1:32
                    a1 += 1
                end
                s_bp = 0         // max_slots (high-water mark for temps)
                t0:32 = mem32[s_np + defs.AstNode.op]
                if t0 == defs.SH_STAGE_VERTEX then
                    // Reserve v4..v(8 + vary_lanes - 1) (clip_pos + active varyings only); v0..v3 & above are free!
                    t0 = mem64[stack + frame.vary_lanes]
                    t0 += 8
                    s_bp := t0
                    a1 = 4
                    movi @t1, 0xFFFFFFFF
                    while a1 <u t0 do
                        mem32[a0 + a1 * 4] = t1:32
                        a1 += 1
                    end
                elseif t0 == defs.SH_STAGE_FRAGMENT then
                    // Reserve v0..v(mrt_hi + vary_lanes - 1); everything above is free for compaction!
                    t0 = mem64[stack + frame.mrt_hi]
                    t1 = mem64[stack + frame.vary_lanes]
                    t0 += t1
                    s_bp := t0
                    a1 = 0
                    movi @t1, 0xFFFFFFFF
                    while a1 <u t0 do
                        mem32[a0 + a1 * 4] = t1:32
                        a1 += 1
                    end
                end
                s_cur = 0        // i = local index
                .compact_lp:
                t0 = mem64[s_ctx + ShSemaCtx.num_loc_syms]
                if s_cur >=u t0 then
                    goto .compact_done
                end
                t0 := s_cur
                t0 <<= 2
                a0 = mem64[s_ctx + ShSemaCtx.loc_syms_ptr]
                t0 += a0
                a0:32 = mem32[t0]
                invoke sema.sym_ptr
                mem64[stack + frame.c_sym] = r0
                t0 = mem64[r0 + defs.Sym.val]
                a1:32 = t0:32         // def_stmt
                a2 := t0
                a2 >>= 32             // last_use_stmt
                mem64[stack + frame.c_def] = a1
                mem64[stack + frame.c_end] = a2
                a0:32 = mem32[r0 + defs.Sym.type_id]
                invoke sh_type_lanes
                if r0 == 0 then
                    r0 = 1
                end
                mem64[stack + frame.c_lanes] = r0
                addr_stack @a3, frame.slot_end
                a1 = mem64[stack + frame.c_def]
                a4 = 0                // candidate vreg k
                .compact_find:
                t0 := a4
                a0 = mem64[stack + frame.c_lanes]
                t0 += a0
                if t0 >u 128 then
                    goto .compact_found
                end
                // Check all `lanes` consecutive slots a4 .. a4+lanes-1 are free (< def_stmt)
                a0 = 0
                a2 = mem64[stack + frame.c_lanes]
                while a0 <u a2 do
                    t0 := a4
                    t0 += a0
                    t1:32 = mem32[a3 + t0 * 4]
                    if t1 >=u a1 then
                        a4 := t0
                        a4 += 1
                        goto .compact_find
                    end
                    a0 += 1
                end
                .compact_found:
                t0 := a4
                a2 = mem64[stack + frame.c_lanes]
                t0 += a2
                if t0 <=u 128 then
                    t1 = mem64[stack + frame.c_sym]
                    mem32[t1 + defs.Sym.slot] = a4:32
                    a0 = 0
                    a1 = mem64[stack + frame.c_end]
                    while a0 <u a2 do
                        t1 := a4
                        t1 += a0
                        mem32[a3 + t1 * 4] = a1:32
                        a0 += 1
                    end
                    if t0 >u s_bp then
                        s_bp := t0
                    end
                else
                    // C7: cannot fit in 128 hardware vregs -> force m_vreg_limit instead of aliasing!
                    s_bp = 129
                end
                s_cur += 1
                goto .compact_lp
                .compact_done:
                mem64[s_ctx + ShSemaCtx.next_local] = s_bp
            end

            // Save num_locals in shader_node.val and verify vreg budget
            s_cur = mem64[s_ctx + ShSemaCtx.next_local]
            mem64[s_np + defs.AstNode.val] = s_cur
            t1 = mem64[s_ctx + ShSemaCtx.max_temps]
            s_cur += t1

            if s_cur >u 128 then
                a0 := s_line
                addr.near @a1, m_vreg_limit
                invoke sys.diag_err
            else
                a0:32 = mem32[s_np + defs.AstNode.c]
                if a0 ~= 0 then
                    invoke parser.node_ptr
                    t1:32 = mem32[r0 + defs.AstNode.flags]
                    t1 &= defs.SHM_HAS_MAX_VREGS
                    if t1 ~= 0 then
                        t1:32 = mem32[r0 + defs.AstNode.d]
                        if s_cur >u t1 then
                            a0 := s_line
                            addr.near @a1, m_vreg_budget
                            invoke sys.diag_err
                        end
                    end
                end
            end
        end
        ret
    end

// ---- Codegen: Lower Shader AST to Idiomatic Sapphire `shader compute ... end` ----

// emit_vec_expr(nid: arg0, ctx: arg1, dst: arg2, tbase: arg3, indent: arg4)
// Emits a 2..4-lane shader vector expression into contiguous vregs v(dst)..v(dst+lanes-1)
emit_vec_expr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_np @ abi.s0, s_ctx @ abi.s1, s_dst @ abi.s2, s_tb @ abi.s3, s_ind @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(i: u64, lanes: u64, src: u64, sem: u64, pack: u64, acur: u64, ll: u64, rl: u64, ety: u64, op: u64, pcur: u64, fbody: u64, sv_cnt: u64, sv_in: u64, sv_ret: u64, sv_itb: u64, sv_rd: u64, sv_rl: u64, sv_fb: u64, v0: u64, v1: u64, v2: u64, cur_tb: u64), align 16
            if a0 == 0 then
                goto .ret
            end
            mem64[stack + frame.src] = a0
            s_ctx := a1
            s_dst := a2
            s_tb := a3
            s_ind := a4
            invoke parser.node_ptr
            s_np := r0
            a0:32 = mem32[s_np + defs.AstNode.type_id]
            invoke sh_type_lanes
            mem64[stack + frame.lanes] = r0

            t0:32 = mem32[s_np + defs.AstNode.kind]
            // P8: gate resolve_uniform_access on NK_IDENT / NK_FIELD / NK_INDEX
            if t0 == defs.NK_IDENT then
                goto .ve_chk_uni
            elseif t0 == defs.NK_FIELD then
                goto .ve_chk_uni
            elseif t0 == defs.NK_INDEX then
            .ve_chk_uni:
                a0 = mem64[stack + frame.src]
                invoke resolve_uniform_access
                if r0 ~= 0 then
                    mem64[stack + frame.src] = r0 // sym_ptr
                    mem64[stack + frame.sem] = r1 // base word_off
                    t0 = 0
                    mem64[stack + frame.i] = t0
                    .ve_uni_lp:
                    t0 = mem64[stack + frame.i]
                    t1 = mem64[stack + frame.lanes]
                    if t0 >=u t1 then
                        goto .ret
                    end
                    a0 := s_ind
                    invoke out_indent
                    a0 := s_dst
                    t0 = mem64[stack + frame.i]
                    a0 += t0
                    invoke out_vreg
                    addr.near @a0, s_eq_sp
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.src]
                    a1 = mem64[stack + frame.sem]
                    t0 = mem64[stack + frame.i]
                    a1 += t0
                    invoke out_uniform_slot
                    invoke sys.out_nl
                    t0 = mem64[stack + frame.i]
                    t0 += 1
                    mem64[stack + frame.i] = t0
                    goto .ve_uni_lp
                end
            end

            t0:32 = mem32[s_np + defs.AstNode.kind]
            // C10: Multi-lane buffer load (direct buf[i], nested verts[i].sub.x, or buf[i].arr[k])
            if t0 == defs.NK_INDEX then
                goto .ve_chk_buf
            elseif t0 == defs.NK_FIELD then
                t1:32 = mem32[s_np + defs.AstNode.op]
                if t1 == 3 then
                .ve_chk_buf:
                    a0 = mem64[stack + frame.src]
                    invoke resolve_buf_access
                    if r0 ~= 0 then
                        mem64[stack + frame.pack] = r1 // extra_bytes
                        a0 := r0
                        invoke parser.node_ptr
                        mem64[stack + frame.acur] = r0 // NK_INDEX node ptr
                        a0:32 = mem32[r0 + defs.AstNode.type_id]
                        invoke sh_type_lanes
                        mem64[stack + frame.sem] = r0 // struct/elem words
                        t1 = mem64[stack + frame.acur]
                        a0:32 = mem32[t1 + defs.AstNode.b]
                        a1 := s_ctx
                        a2 := s_tb
                        a3 := s_tb
                        a3 += 1
                        a4 := s_ind
                        invoke emit_expr
                        a0 := s_tb
                        a1 = mem64[stack + frame.sem]
                        a1 <<= 2
                        a2 = mem64[stack + frame.pack]
                        a3 := s_tb
                        a3 += 1
                        a4 := s_ind
                        invoke emit_buf_stride_off
                        t0 = 0
                        mem64[stack + frame.i] = t0
                        .ve_bld_lp:
                        t0 = mem64[stack + frame.i]
                        t1 = mem64[stack + frame.lanes]
                        if t0 >=u t1 then
                            goto .ret
                        end
                        if t0 >u 0 then
                            a0 := s_ind
                            invoke out_indent
                            a0 := s_tb
                            invoke out_vreg
                            addr.near @a0, s_eq_sp
                            invoke sys.out_cstr
                            a0 := s_tb
                            invoke out_vreg
                            addr.near @a0, s_sp_plus_sp
                            invoke sys.out_cstr
                            a0 = 4
                            invoke sys.out_u64
                            invoke sys.out_nl
                        end
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        t0 = mem64[stack + frame.i]
                        a0 += t0
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        addr.near @a0, s_load32
                        invoke sys.out_cstr
                        t1 = mem64[stack + frame.acur]
                        a0:32 = mem32[t1 + defs.AstNode.a]
                        invoke parser.node_ptr
                        a1 = mem64[r0 + defs.AstNode.len]
                        a0 = mem64[r0 + defs.AstNode.ptr]
                        invoke sys.out_bytes
                        a0 = 91 // '['
                        invoke sys.out_ch
                        a0 := s_tb
                        invoke out_vreg
                        a0 = 93 // ']'
                        invoke sys.out_ch
                        invoke sys.out_nl
                        t0 = mem64[stack + frame.i]
                        t0 += 1
                        mem64[stack + frame.i] = t0
                        goto .ve_bld_lp
                    end
                    // Static nested struct field / inline helper struct field / const array index on static base
                    a0 = mem64[stack + frame.src]
                    a1 := s_ctx
                    invoke try_static_vreg
                    if r0 ~= 0 then
                        mem64[stack + frame.src] = r1
                        t0 = 0
                        mem64[stack + frame.i] = t0
                        goto .ve_cp_lp
                    end
                end
            end
            t0:32 = mem32[s_np + defs.AstNode.kind]
            if t0 == defs.NK_IDENT then
                t1 = mem64[s_ctx + ShEmitCtx.in_inline]
                if t1 ~= 0 then
                    a0 := s_ctx
                    a1 = mem64[s_np + defs.AstNode.ptr]
                    a2 = mem64[s_np + defs.AstNode.len]
                    invoke lookup_inline
                    if r0 ~= 0 then
                        mem64[stack + frame.src] = r1
                        t0 = 0
                        mem64[stack + frame.i] = t0
                        goto .ve_cp_lp
                    end
                end
                a0:32 = mem32[s_np + defs.AstNode.d]
                invoke sema.sym_ptr
                t1:32 = mem32[r0 + defs.Sym.kind]
                if t1 == defs.SYMK_SH_INPUT then
                    t0:32 = mem32[r0 + defs.Sym.flags]
                    if t0 ~= defs.SHSEM_VARYINGS then
                        mem64[stack + frame.sem] = t0
                        t0 = 0
                        mem64[stack + frame.i] = t0
                        .ve_in_lp:
                        t0 = mem64[stack + frame.i]
                        t1 = mem64[stack + frame.lanes]
                        if t0 >=u t1 then
                            goto .ret
                        end
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        t0 = mem64[stack + frame.i]
                        a0 += t0
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        t0 = mem64[stack + frame.sem]
                        if t0 == defs.SHSEM_IN_POS then
                            addr.near @a0, s_sem_in_pos
                        elseif t0 == defs.SHSEM_IN_COL then
                            addr.near @a0, s_sem_in_col
                        else
                            addr.near @a0, s_sem_in_uv
                        end
                        invoke sys.out_cstr
                        a0 = 46 // '.'
                        invoke sys.out_ch
                        addr.near @a1, s_sh_xyzw
                        t0 = mem64[stack + frame.i]
                        a0:32 = mem8[a1 + t0]
                        invoke sys.out_ch
                        invoke sys.out_nl
                        t0 = mem64[stack + frame.i]
                        t0 += 1
                        mem64[stack + frame.i] = t0
                        goto .ve_in_lp
                    end
                end
                t0:32 = mem32[r0 + defs.Sym.slot]
                mem64[stack + frame.src] = t0
                t0 = 0
                mem64[stack + frame.i] = t0
                .ve_cp_lp:
                t0 = mem64[stack + frame.i]
                t1 = mem64[stack + frame.lanes]
                if t0 >=u t1 then
                    goto .ret
                end
                a0 := s_dst
                a0 += t0
                a1 = mem64[stack + frame.src]
                a1 += t0
                if a0 ~= a1 then
                    a0 := s_ind
                    invoke out_indent
                    a0 := s_dst
                    t0 = mem64[stack + frame.i]
                    a0 += t0
                    invoke out_vreg
                    addr.near @a0, s_eq_sp
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.src]
                    t0 = mem64[stack + frame.i]
                    a0 += t0
                    invoke out_vreg
                    invoke sys.out_nl
                end
                t0 = mem64[stack + frame.i]
                t0 += 1
                mem64[stack + frame.i] = t0
                goto .ve_cp_lp
            end

            // Unary vector op: -v, ~v
            if t0 == defs.NK_UNARY then
                t1:32 = mem32[s_np + defs.AstNode.op]
                mem64[stack + frame.op] = t1
                a0:32 = mem32[s_np + defs.AstNode.type_id]
                invoke sh_vec_elem_type
                mem64[stack + frame.ety] = r0
                // Emit operand into s_dst
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                a2 := s_dst
                a3 := s_tb
                a4 := s_ind
                invoke emit_vec_expr
                // P4: hoist s_tb = 0 / ~0 out of integer vector unary lane loop
                t1 = mem64[stack + frame.ety]
                if t1 ~= defs.TY_ID_F32 then
                    a0 := s_ind
                    invoke out_indent
                    a0 := s_tb
                    invoke out_vreg
                    addr.near @a0, s_eq_sp
                    invoke sys.out_cstr
                    t1 = mem64[stack + frame.op]
                    if t1 == defs.OP_BITNOT then
                        addr.near @a0, s_allones_nl
                    else
                        addr.near @a0, s_zero_nl
                    end
                    invoke sys.out_cstr
                end
                t0 = 0
                mem64[stack + frame.i] = t0
                .ve_un_lp:
                t0 = mem64[stack + frame.i]
                t1 = mem64[stack + frame.lanes]
                if t0 >=u t1 then
                    goto .ret
                end
                t1 = mem64[stack + frame.ety]
                if t1 == defs.TY_ID_F32 then
                    a0 := s_ind
                    invoke out_indent
                    a0 := s_dst
                    t0 = mem64[stack + frame.i]
                    a0 += t0
                    invoke out_vreg
                    addr.near @a0, s_eq_sp
                    invoke sys.out_cstr
                    addr.near @a0, s_fneg
                    invoke sys.out_cstr
                    a0 := s_dst
                    t0 = mem64[stack + frame.i]
                    a0 += t0
                    invoke out_vreg
                    a0 = 41 // ')'
                    invoke sys.out_ch
                    invoke sys.out_nl
                else
                    // vDst_i = s_tb (- or ^) vDst_i
                    a0 := s_ind
                    invoke out_indent
                    a0 := s_dst
                    t0 = mem64[stack + frame.i]
                    a0 += t0
                    invoke out_vreg
                    addr.near @a0, s_eq_sp
                    invoke sys.out_cstr
                    a0 := s_tb
                    invoke out_vreg
                    t1 = mem64[stack + frame.op]
                    if t1 == defs.OP_BITNOT then
                        addr.near @a0, s_sp_xor_sp
                    else
                        addr.near @a0, s_sp_sub_sp
                    end
                    invoke sys.out_cstr
                    a0 := s_dst
                    t0 = mem64[stack + frame.i]
                    a0 += t0
                    invoke out_vreg
                    invoke sys.out_nl
                end
                t0 = mem64[stack + frame.i]
                t0 += 1
                mem64[stack + frame.i] = t0
                goto .ve_un_lp
            end

            // Binary vector op: v+v, v+s, s+v, v<<k, v>>k
            if t0 == defs.NK_BINARY then
                t1:32 = mem32[s_np + defs.AstNode.op]
                mem64[stack + frame.op] = t1
                a0:32 = mem32[s_np + defs.AstNode.type_id]
                invoke sh_vec_elem_type
                mem64[stack + frame.ety] = r0

                if t1 == defs.OP_SHL then
                    goto .ve_shift
                end
                if t1 == defs.OP_SHR then
                    goto .ve_shift
                end
                goto .ve_bin2

            .ve_shift:
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                a2 := s_dst
                a3 := s_tb
                a4 := s_ind
                invoke emit_vec_expr
                t0 = 0
                mem64[stack + frame.i] = t0
                .ve_sh_lp:
                t0 = mem64[stack + frame.i]
                t1 = mem64[stack + frame.lanes]
                if t0 >=u t1 then
                    goto .ret
                end
                a0 := s_ind
                invoke out_indent
                a0 := s_dst
                t0 = mem64[stack + frame.i]
                a0 += t0
                invoke out_vreg
                addr.near @a0, s_eq_sp
                invoke sys.out_cstr
                t1 = mem64[stack + frame.op]
                if t1 == defs.OP_SHR then
                    t0 = mem64[stack + frame.ety]
                    if t0 == defs.TY_ID_I32 then
                        addr.near @a0, s_intr_shrs
                        invoke sys.out_cstr
                        a0 = 40 // '('
                        invoke sys.out_ch
                        a0 := s_dst
                        t0 = mem64[stack + frame.i]
                        a0 += t0
                        invoke out_vreg
                        addr.near @a0, s_sh_comma
                        invoke sys.out_cstr
                        a0 = mem64[s_np + defs.AstNode.val]
                        invoke sys.out_u64
                        a0 = 41 // ')'
                        invoke sys.out_ch
                        invoke sys.out_nl
                        goto .ve_sh_next
                    end
                end
                a0 := s_dst
                t0 = mem64[stack + frame.i]
                a0 += t0
                invoke out_vreg
                t1 = mem64[stack + frame.op]
                if t1 == defs.OP_SHL then
                    addr.near @a0, s_sp_shl_sp
                else
                    addr.near @a0, s_sp_shr_sp
                end
                invoke sys.out_cstr
                a0 = mem64[s_np + defs.AstNode.val]
                invoke sys.out_u64
                invoke sys.out_nl
                .ve_sh_next:
                t0 = mem64[stack + frame.i]
                t0 += 1
                mem64[stack + frame.i] = t0
                goto .ve_sh_lp

            .ve_bin2:
                // Determine LHS and RHS lane counts (1 for scalar broadcast, lanes for vector)
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                a0:32 = mem32[r0 + defs.AstNode.type_id]
                invoke sh_type_lanes
                if r0 == 0 then
                    r0 = 1
                end
                mem64[stack + frame.ll] = r0

                a0:32 = mem32[s_np + defs.AstNode.b]
                invoke parser.node_ptr
                a0:32 = mem32[r0 + defs.AstNode.type_id]
                invoke sh_type_lanes
                if r0 == 0 then
                    r0 = 1
                end
                mem64[stack + frame.rl] = r0

                // P2: Forward static LHS / RHS via try_static_vreg with strict aliasing safety!
                mem64[stack + frame.cur_tb] = s_tb
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                invoke try_static_vreg
                if r0 ~= 0 then
                    t0 = mem64[stack + frame.ll]
                    if t0 >u 1 then
                        // Multi-lane: safe iff vOp >= s_dst || vOp + lanes <= s_dst
                        if r1 >=u s_dst then
                            mem64[stack + frame.v0] = r1
                            goto .ve_bin_got_l
                        end
                        t1 := r1
                        a0 = mem64[stack + frame.lanes]
                        t1 += a0
                        if t1 <=u s_dst then
                            mem64[stack + frame.v0] = r1
                            goto .ve_bin_got_l
                        end
                    else
                        // Scalar broadcast: safe iff vOp < s_dst || vOp >= s_dst + lanes - 1
                        if r1 <u s_dst then
                            mem64[stack + frame.v0] = r1
                            goto .ve_bin_got_l
                        end
                        t1 := s_dst
                        a0 = mem64[stack + frame.lanes]
                        t1 += a0
                        t1 -= 1
                        if r1 >=u t1 then
                            mem64[stack + frame.v0] = r1
                            goto .ve_bin_got_l
                        end
                    end
                end
                t0 = mem64[stack + frame.cur_tb]
                mem64[stack + frame.v0] = t0
                t1 = mem64[stack + frame.ll]
                a3 := t0
                a3 += t1
                mem64[stack + frame.cur_tb] = a3
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                a2 := t0
                a4 := s_ind
                if t1 >u 1 then
                    invoke emit_vec_expr
                else
                    invoke emit_expr
                end
            .ve_bin_got_l:

                a0:32 = mem32[s_np + defs.AstNode.b]
                a1 := s_ctx
                invoke try_static_vreg
                if r0 ~= 0 then
                    t0 = mem64[stack + frame.rl]
                    if t0 >u 1 then
                        if r1 >=u s_dst then
                            mem64[stack + frame.v1] = r1
                            goto .ve_bin_got_r
                        end
                        t1 := r1
                        a0 = mem64[stack + frame.lanes]
                        t1 += a0
                        if t1 <=u s_dst then
                            mem64[stack + frame.v1] = r1
                            goto .ve_bin_got_r
                        end
                    else
                        if r1 <u s_dst then
                            mem64[stack + frame.v1] = r1
                            goto .ve_bin_got_r
                        end
                        t1 := s_dst
                        a0 = mem64[stack + frame.lanes]
                        t1 += a0
                        t1 -= 1
                        if r1 >=u t1 then
                            mem64[stack + frame.v1] = r1
                            goto .ve_bin_got_r
                        end
                    end
                end
                t0 = mem64[stack + frame.cur_tb]
                mem64[stack + frame.v1] = t0
                t1 = mem64[stack + frame.rl]
                a3 := t0
                a3 += t1
                mem64[stack + frame.cur_tb] = a3
                a0:32 = mem32[s_np + defs.AstNode.b]
                a1 := s_ctx
                a2 := t0
                a4 := s_ind
                if t1 >u 1 then
                    invoke emit_vec_expr
                else
                    invoke emit_expr
                end
            .ve_bin_got_r:

                // P3: Hoist single frcp(v_rhs) for scalar-broadcast vector division (v / s)!
                t0 = mem64[stack + frame.op]
                if t0 == defs.OP_DIV then
                    t1 = mem64[stack + frame.rl]
                    if t1 == 1 then
                        a0 := s_ind
                        invoke out_indent
                        a0 = mem64[stack + frame.cur_tb]
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        addr.near @a0, s_frcp
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.v1]
                        invoke out_vreg
                        a0 = 41 // ')'
                        invoke sys.out_ch
                        invoke sys.out_nl
                        t0 = mem64[stack + frame.cur_tb]
                        mem64[stack + frame.v1] = t0
                        t0 = defs.OP_MUL
                        mem64[stack + frame.op] = t0
                    end
                end

                // Componentwise op loop i = 0..lanes-1
                t0 = 0
                mem64[stack + frame.i] = t0
                .ve_bin_lp:
                t0 = mem64[stack + frame.i]
                t1 = mem64[stack + frame.lanes]
                if t0 >=u t1 then
                    goto .ret
                end
                // scratch vreg for OP_DIV = cur_tb
                a0 = mem64[stack + frame.cur_tb]
                a0 <<= 32
                t1 = mem64[stack + frame.ety]
                t1 <<= 16
                a0 |= t1
                t1 = mem64[stack + frame.op]
                a0 |= t1
                a1 := s_dst
                a1 += t0
                a2 = mem64[stack + frame.v0]
                t1 = mem64[stack + frame.ll]
                if t1 >u 1 then
                    a2 += t0
                end
                a3 = mem64[stack + frame.v1]
                t1 = mem64[stack + frame.rl]
                if t1 >u 1 then
                    a3 += t0
                end
                a4 := s_ind
                invoke emit_scalar_binop_regs
                t0 = mem64[stack + frame.i]
                t0 += 1
                mem64[stack + frame.i] = t0
                goto .ve_bin_lp
            end

            if t0 == defs.NK_FIELD then
                // Vector swizzle (op == 2): read directly from static base if non-overlapping, else emit into s_tb
                a0:32 = mem32[s_np + defs.AstNode.type_id]
                invoke sh_vec_elem_type
                mem64[stack + frame.ety] = r0
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                invoke try_static_vreg
                if r0 ~= 0 then
                    // Check if [s_dst, s_dst+lanes) overlaps [r1, r1+base_lanes)
                    mem64[stack + frame.src] = r1
                    t0 := s_dst
                    t1 = mem64[stack + frame.lanes]
                    t0 += t1
                    if t0 <=u r1 then
                        goto .ve_swz_go
                    end
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    invoke parser.node_ptr
                    a0:32 = mem32[r0 + defs.AstNode.type_id]
                    invoke sh_type_lanes
                    if r0 == 0 then
                        r0 = 4
                    end
                    t0 = mem64[stack + frame.src]
                    t0 += r0
                    if s_dst >=u t0 then
                        goto .ve_swz_go
                    end
                end
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                a2 := s_tb
                a3 := s_tb
                a3 += 4
                a4 := s_ind
                invoke emit_vec_expr
                mem64[stack + frame.src] = s_tb
                .ve_swz_go:
                t0 = mem64[s_np + defs.AstNode.val]
                mem64[stack + frame.pack] = t0
                t0 = 0
                mem64[stack + frame.i] = t0
                .ve_swz_lp:
                t0 = mem64[stack + frame.i]
                t1 = mem64[stack + frame.lanes]
                if t0 >=u t1 then
                    goto .ret
                end
                t0 = mem64[stack + frame.pack]
                t1 := t0
                t1 &= 15
                t0 >>= 4
                mem64[stack + frame.pack] = t0
                mem64[stack + frame.sem] = t1
                // Elide self-copy vX = vX
                if t1 <u 4 then
                    a0 := s_dst
                    a1 = mem64[stack + frame.i]
                    a0 += a1
                    a1 = mem64[stack + frame.src]
                    a1 += t1
                    if a0 == a1 then
                        goto .ve_swz_nx
                    end
                end
                a0 := s_ind
                invoke out_indent
                a0 := s_dst
                t0 = mem64[stack + frame.i]
                a0 += t0
                invoke out_vreg
                addr.near @a0, s_eq_sp
                invoke sys.out_cstr
                t1 = mem64[stack + frame.sem]
                if t1 == 4 then
                    // C8: emit 0.0 for float vectors, 0 for integer vectors
                    t0 = mem64[stack + frame.ety]
                    if t0 == defs.TY_ID_F32 then
                        addr.near @a0, s_sh_f32_zero
                    else
                        addr.near @a0, s_zero_nl
                    end
                    invoke sys.out_cstr
                elseif t1 == 5 then
                    // C8: emit 1.0 for float vectors, 1 for integer vectors
                    t0 = mem64[stack + frame.ety]
                    if t0 == defs.TY_ID_F32 then
                        addr.near @a0, s_sh_f32_one
                    else
                        addr.near @a0, s_one_nl
                    end
                    invoke sys.out_cstr
                else
                    a0 = mem64[stack + frame.src]
                    a0 += t1
                    invoke out_vreg
                    invoke sys.out_nl
                end
                .ve_swz_nx:
                t0 = mem64[stack + frame.i]
                t0 += 1
                mem64[stack + frame.i] = t0
                goto .ve_swz_lp
            end

            if t0 == defs.NK_CALL then
                t1:32 = mem32[s_np + defs.AstNode.op]
                if t1 == SH_INTR_SAMPLE2D then
                    // sample2d(tex, uv) or sample2d(tex, u, v)
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    mem64[stack + frame.src] = a0           // tex arg node
                    invoke parser.node_ptr
                    a0:32 = mem32[r0 + defs.AstNode.next]
                    mem64[stack + frame.acur] = a0          // 2nd arg (uv or u)
                    t0:32 = mem32[s_np + defs.AstNode.c]
                    if t0 == 2 then
                        // 2-arg: uv: f32x2 -> s_tb, s_tb+1
                        a1 := s_ctx
                        a2 := s_tb
                        a3 := s_tb
                        a3 += 2
                        a4 := s_ind
                        invoke emit_vec_expr
                    else
                        // 3-arg: u -> s_tb, v -> s_tb+1
                        a1 := s_ctx
                        a2 := s_tb
                        a3 := s_tb
                        a3 += 2
                        a4 := s_ind
                        invoke emit_expr
                        a0 = mem64[stack + frame.acur]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.next]
                        a1 := s_ctx
                        a2 := s_tb
                        a2 += 1
                        a3 := s_tb
                        a3 += 2
                        a4 := s_ind
                        invoke emit_expr
                    end
                    // Emit: (vD, vD+1, vD+2, vD+3) = sample2d(<tex>, v<tb>, v<tb+1>)
                    a0 := s_ind
                    invoke out_indent
                    a0 = 40 // '('
                    invoke sys.out_ch
                    a0 := s_dst
                    invoke out_vreg
                    addr.near @a0, s_sh_comma
                    invoke sys.out_cstr
                    a0 := s_dst
                    a0 += 1
                    invoke out_vreg
                    addr.near @a0, s_sh_comma
                    invoke sys.out_cstr
                    a0 := s_dst
                    a0 += 2
                    invoke out_vreg
                    addr.near @a0, s_sh_comma
                    invoke sys.out_cstr
                    a0 := s_dst
                    a0 += 3
                    invoke out_vreg
                    addr.near @a0, s_sh_samp_eq
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.src]
                    invoke parser.node_ptr
                    a1 = mem64[r0 + defs.AstNode.len]
                    a0 = mem64[r0 + defs.AstNode.ptr]
                    invoke sys.out_bytes
                    addr.near @a0, s_sh_comma
                    invoke sys.out_cstr
                    a0 := s_tb
                    invoke out_vreg
                    addr.near @a0, s_sh_comma
                    invoke sys.out_cstr
                    a0 := s_tb
                    a0 += 1
                    invoke out_vreg
                    a0 = 41 // ')'
                    invoke sys.out_ch
                    invoke sys.out_nl
                    goto .ret
                elseif t1 == SH_INTR_VEC_CTOR then
                    // Flatten scalar and sub-vector args into v(dst + i); 1-arg scalar splats across all lanes!
                    t0 = 0
                    mem64[stack + frame.i] = t0
                    t0:32 = mem32[s_np + defs.AstNode.b]
                    mem64[stack + frame.acur] = t0
                    .ve_ctor_lp:
                    t0 = mem64[stack + frame.acur]
                    if t0 == 0 then
                        // If only 1 lane was emitted (1-arg scalar splat), replicate s_dst -> s_dst+1..s_dst+lanes-1
                        t0 = mem64[stack + frame.i]
                        if t0 == 1 then
                            .ve_splat_lp:
                            t0 = mem64[stack + frame.i]
                            t1 = mem64[stack + frame.lanes]
                            if t0 >=u t1 then
                                goto .ret
                            end
                            a0 := s_ind
                            invoke out_indent
                            a0 := s_dst
                            t0 = mem64[stack + frame.i]
                            a0 += t0
                            invoke out_vreg
                            addr.near @a0, s_eq_sp
                            invoke sys.out_cstr
                            a0 := s_dst
                            invoke out_vreg
                            invoke sys.out_nl
                            t0 = mem64[stack + frame.i]
                            t0 += 1
                            mem64[stack + frame.i] = t0
                            goto .ve_splat_lp
                        end
                        goto .ret
                    end
                    a0 := t0
                    invoke parser.node_ptr
                    t1:32 = mem32[r0 + defs.AstNode.next]
                    mem64[stack + frame.src] = t1
                    a0:32 = mem32[r0 + defs.AstNode.type_id]
                    invoke sh_type_lanes
                    if r0 == 0 then
                        r0 = 1
                    end
                    mem64[stack + frame.sem] = r0
                    a0 = mem64[stack + frame.acur]
                    a1 := s_ctx
                    a2 := s_dst
                    t0 = mem64[stack + frame.i]
                    a2 += t0
                    a3 := s_tb
                    a4 := s_ind
                    t0 = mem64[stack + frame.sem]
                    if t0 >u 1 then
                        invoke emit_vec_expr
                    else
                        invoke emit_expr
                    end
                    t0 = mem64[stack + frame.i]
                    t1 = mem64[stack + frame.sem]
                    t0 += t1
                    mem64[stack + frame.i] = t0
                    t0 = mem64[stack + frame.src]
                    mem64[stack + frame.acur] = t0
                    goto .ve_ctor_lp
                elseif t1 == 0 then
                    // Vector-returning inlined helper call!
                    a0:32 = mem32[s_np + defs.AstNode.d]
                    invoke sema.sym_ptr
                    a0:32 = mem32[r0 + defs.Sym.node_id]
                    invoke parser.node_ptr
                    t0:32 = mem32[r0 + defs.AstNode.a]
                    mem64[stack + frame.pcur] = t0
                    t0 = mem64[s_np + defs.AstNode.val]
                    mem64[stack + frame.fbody] = t0
                    t0:32 = mem32[s_np + defs.AstNode.b]
                    mem64[stack + frame.acur] = t0

                    t0 = mem64[s_ctx + ShEmitCtx.inl_cnt]
                    mem64[stack + frame.sv_cnt] = t0
                    t0 = mem64[s_ctx + ShEmitCtx.inl_frame_base]
                    mem64[stack + frame.sv_fb] = t0
                    t0 = mem64[s_ctx + ShEmitCtx.in_inline]
                    mem64[stack + frame.sv_in] = t0
                    t0 = mem64[s_ctx + ShEmitCtx.inl_ret_vreg]
                    mem64[stack + frame.sv_ret] = t0
                    t0 = mem64[s_ctx + ShEmitCtx.inl_tbase]
                    mem64[stack + frame.sv_itb] = t0
                    t0 = mem64[s_ctx + ShEmitCtx.inl_ret_done]
                    mem64[stack + frame.sv_rd] = t0
                    t0 = mem64[s_ctx + ShEmitCtx.inl_ret_lanes]
                    mem64[stack + frame.sv_rl] = t0

                    // Pass 1: evaluate all args in caller's inline frame into s_tb..
                    t0 = mem64[stack + frame.pcur]
                    mem64[stack + frame.v0] = t0 // save head of param list
                    mem64[stack + frame.src] = s_tb
                .ve_inl_arg:
                    t0 = mem64[stack + frame.acur]
                    if t0 == 0 then
                        goto .ve_inl_bind_lp
                    end
                    a0 = mem64[stack + frame.pcur]
                    invoke parser.node_ptr
                    a0:32 = mem32[r0 + defs.AstNode.type_id]
                    invoke sh_type_lanes
                    if r0 == 0 then
                        r0 = 1
                    end
                    mem64[stack + frame.sem] = r0
                    t0 := r0
                    a0 = mem64[stack + frame.acur]
                    a1 := s_ctx
                    a2 = mem64[stack + frame.src]
                    a3 := a2
                    a3 += t0
                    a4 := s_ind
                    if t0 >u 1 then
                        invoke emit_vec_expr
                    else
                        invoke emit_expr
                    end
                    t0 = mem64[stack + frame.src]
                    t1 = mem64[stack + frame.sem]
                    t0 += t1
                    mem64[stack + frame.src] = t0
                    a0 = mem64[stack + frame.pcur]
                    invoke parser.node_ptr
                    t0:32 = mem32[r0 + defs.AstNode.next]
                    mem64[stack + frame.pcur] = t0
                    a0 = mem64[stack + frame.acur]
                    invoke parser.node_ptr
                    t0:32 = mem32[r0 + defs.AstNode.next]
                    mem64[stack + frame.acur] = t0
                    goto .ve_inl_arg

                    // Pass 2: push param bindings into new inline frame [sv_cnt ..]
                .ve_inl_bind_lp:
                    t0 = mem64[stack + frame.v0]
                    mem64[stack + frame.pcur] = t0
                    mem64[stack + frame.v1] = s_tb
                .ve_inl_b2:
                    t0 = mem64[stack + frame.pcur]
                    if t0 == 0 then
                        goto .ve_inl_go
                    end
                    a0 := t0
                    invoke parser.node_ptr
                    mem64[stack + frame.acur] = r0 // param node ptr
                    a0:32 = mem32[r0 + defs.AstNode.type_id]
                    invoke sh_type_lanes
                    if r0 == 0 then
                        r0 = 1
                    end
                    mem64[stack + frame.sem] = r0
                    t1 = mem64[stack + frame.acur]
                    a0 := s_ctx
                    a1 = mem64[t1 + defs.AstNode.ptr]
                    a2 = mem64[t1 + defs.AstNode.len]
                    a3 = mem64[stack + frame.v1]
                    a4:32 = mem32[t1 + defs.AstNode.type_id]
                    invoke push_inline_bind
                    t0 = mem64[stack + frame.v1]
                    t1 = mem64[stack + frame.sem]
                    t0 += t1
                    mem64[stack + frame.v1] = t0
                    t1 = mem64[stack + frame.acur]
                    t0:32 = mem32[t1 + defs.AstNode.next]
                    mem64[stack + frame.pcur] = t0
                    goto .ve_inl_b2

                .ve_inl_go:
                    // Check if helper needs early-return guard vregs (v_done, v_zero)
                    a0 = mem64[stack + frame.fbody]
                    a1 = 0
                    invoke block_has_early_ret
                    if r0 ~= 0 then
                        t0 = mem64[stack + frame.src]
                        mem64[s_ctx + ShEmitCtx.inl_ret_done] = t0
                        a0 := s_ind
                        invoke out_indent
                        a0 = mem64[stack + frame.src]
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        addr.near @a0, s_zero_nl
                        invoke sys.out_cstr
                        a0 := s_ind
                        invoke out_indent
                        a0 = mem64[stack + frame.src]
                        a0 += 1
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        addr.near @a0, s_zero_nl
                        invoke sys.out_cstr
                        t0 = mem64[stack + frame.src]
                        t0 += 2
                        mem64[stack + frame.src] = t0
                    else
                        t0 = 0
                        mem64[s_ctx + ShEmitCtx.inl_ret_done] = t0
                    end
                    t0 = 1
                    mem64[s_ctx + ShEmitCtx.in_inline] = t0
                    t0 = mem64[stack + frame.sv_cnt]
                    mem64[s_ctx + ShEmitCtx.inl_frame_base] = t0
                    mem64[s_ctx + ShEmitCtx.inl_ret_vreg] = s_dst
                    t0 = mem64[stack + frame.lanes]
                    mem64[s_ctx + ShEmitCtx.inl_ret_lanes] = t0
                    t0 = mem64[stack + frame.src]
                    mem64[s_ctx + ShEmitCtx.inl_tbase] = t0

                    a0 = mem64[stack + frame.fbody]
                    a1 := s_ctx
                    a2 = mem64[stack + frame.src]
                    a3 := s_ind
                    invoke emit_block

                    t0 = mem64[stack + frame.sv_cnt]
                    mem64[s_ctx + ShEmitCtx.inl_cnt] = t0
                    t0 = mem64[stack + frame.sv_fb]
                    mem64[s_ctx + ShEmitCtx.inl_frame_base] = t0
                    t0 = mem64[stack + frame.sv_in]
                    mem64[s_ctx + ShEmitCtx.in_inline] = t0
                    t0 = mem64[stack + frame.sv_ret]
                    mem64[s_ctx + ShEmitCtx.inl_ret_vreg] = t0
                    t0 = mem64[stack + frame.sv_itb]
                    mem64[s_ctx + ShEmitCtx.inl_tbase] = t0
                    t0 = mem64[stack + frame.sv_rd]
                    mem64[s_ctx + ShEmitCtx.inl_ret_done] = t0
                    t0 = mem64[stack + frame.sv_rl]
                    mem64[s_ctx + ShEmitCtx.inl_ret_lanes] = t0
                    goto .ret
                elseif t1 == SH_INTR_FSAT then
                    goto .ve_un_intr
                elseif t1 >=u SH_INTR_FABS then
                    if t1 <=u SH_INTR_FLOG2 then
                    .ve_un_intr:
                        // Polymorphic unary f32 vector math (saturate/abs/sqrt/rsqrt/rcp/floor/fract/sin/cos/exp2/log2)
                        mem64[stack + frame.op] = t1
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        a1 := s_ctx
                        a2 := s_dst
                        a3 := s_tb
                        a4 := s_ind
                        invoke emit_vec_expr
                        t0 = 0
                        mem64[stack + frame.i] = t0
                        .ve_ui_lp:
                        t0 = mem64[stack + frame.i]
                        t1 = mem64[stack + frame.lanes]
                        if t0 >=u t1 then
                            goto .ret
                        end
                        a0 := s_ind
                        a0 <<= 32
                        a1 = defs.TY_ID_F32
                        a1 <<= 16
                        a0 |= a1
                        t1 = mem64[stack + frame.op]
                        a0 |= t1
                        a1 := s_dst
                        a1 += t0
                        a2 := a1
                        a3 = 0
                        a4 = 0
                        invoke emit_poly_math_lane
                        t0 = mem64[stack + frame.i]
                        t0 += 1
                        mem64[stack + frame.i] = t0
                        goto .ve_ui_lp
                    elseif t1 <=u SH_INTR_MAX then
                        // Polymorphic binary vector min/max (+ scalar broadcast)
                        mem64[stack + frame.op] = t1
                        a0:32 = mem32[s_np + defs.AstNode.type_id]
                        invoke sh_vec_elem_type
                        mem64[stack + frame.ety] = r0
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.acur] = a0
                        invoke parser.node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.next]
                        mem64[stack + frame.pcur] = t0
                        a0:32 = mem32[r0 + defs.AstNode.type_id]
                        invoke sh_type_lanes
                        if r0 == 0 then
                            r0 = 1
                        end
                        mem64[stack + frame.ll] = r0
                        a0 = mem64[stack + frame.pcur]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.type_id]
                        invoke sh_type_lanes
                        if r0 == 0 then
                            r0 = 1
                        end
                        mem64[stack + frame.rl] = r0
                        // P2: Forward static arg0 / arg1 with strict aliasing safety!
                        mem64[stack + frame.cur_tb] = s_tb
                        a0 = mem64[stack + frame.acur]
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            t0 = mem64[stack + frame.ll]
                            if t0 >u 1 then
                                if r1 >=u s_dst then
                                    mem64[stack + frame.v0] = r1
                                    goto .ve_mm_got0
                                end
                                t1 := r1
                                a0 = mem64[stack + frame.lanes]
                                t1 += a0
                                if t1 <=u s_dst then
                                    mem64[stack + frame.v0] = r1
                                    goto .ve_mm_got0
                                end
                            else
                                if r1 <u s_dst then
                                    mem64[stack + frame.v0] = r1
                                    goto .ve_mm_got0
                                end
                                t1 := s_dst
                                a0 = mem64[stack + frame.lanes]
                                t1 += a0
                                t1 -= 1
                                if r1 >=u t1 then
                                    mem64[stack + frame.v0] = r1
                                    goto .ve_mm_got0
                                end
                            end
                        end
                        t0 = mem64[stack + frame.cur_tb]
                        mem64[stack + frame.v0] = t0
                        t1 = mem64[stack + frame.ll]
                        a3 := t0
                        a3 += t1
                        mem64[stack + frame.cur_tb] = a3
                        a0 = mem64[stack + frame.acur]
                        a1 := s_ctx
                        a2 := t0
                        a4 := s_ind
                        if t1 >u 1 then
                            invoke emit_vec_expr
                        else
                            invoke emit_expr
                        end
                    .ve_mm_got0:
                        a0 = mem64[stack + frame.pcur]
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            t0 = mem64[stack + frame.rl]
                            if t0 >u 1 then
                                if r1 >=u s_dst then
                                    mem64[stack + frame.v1] = r1
                                    goto .ve_mm_got1
                                end
                                t1 := r1
                                a0 = mem64[stack + frame.lanes]
                                t1 += a0
                                if t1 <=u s_dst then
                                    mem64[stack + frame.v1] = r1
                                    goto .ve_mm_got1
                                end
                            else
                                if r1 <u s_dst then
                                    mem64[stack + frame.v1] = r1
                                    goto .ve_mm_got1
                                end
                                t1 := s_dst
                                a0 = mem64[stack + frame.lanes]
                                t1 += a0
                                t1 -= 1
                                if r1 >=u t1 then
                                    mem64[stack + frame.v1] = r1
                                    goto .ve_mm_got1
                                end
                            end
                        end
                        t0 = mem64[stack + frame.cur_tb]
                        mem64[stack + frame.v1] = t0
                        t1 = mem64[stack + frame.rl]
                        a3 := t0
                        a3 += t1
                        mem64[stack + frame.cur_tb] = a3
                        a0 = mem64[stack + frame.pcur]
                        a1 := s_ctx
                        a2 := t0
                        a4 := s_ind
                        if t1 >u 1 then
                            invoke emit_vec_expr
                        else
                            invoke emit_expr
                        end
                    .ve_mm_got1:
                        t0 = 0
                        mem64[stack + frame.i] = t0
                        .ve_mm_lp:
                        t0 = mem64[stack + frame.i]
                        t1 = mem64[stack + frame.lanes]
                        if t0 >=u t1 then
                            goto .ret
                        end
                        a0 := s_ind
                        a0 <<= 32
                        t1 = mem64[stack + frame.ety]
                        t1 <<= 16
                        a0 |= t1
                        t1 = mem64[stack + frame.op]
                        a0 |= t1
                        a1 := s_dst
                        a1 += t0
                        a2 = mem64[stack + frame.v0]
                        t1 = mem64[stack + frame.ll]
                        if t1 >u 1 then
                            a2 += t0
                        end
                        a3 = mem64[stack + frame.v1]
                        t1 = mem64[stack + frame.rl]
                        if t1 >u 1 then
                            a3 += t0
                        end
                        a4 = 0
                        invoke emit_poly_math_lane
                        t0 = mem64[stack + frame.i]
                        t0 += 1
                        mem64[stack + frame.i] = t0
                        goto .ve_mm_lp
                    elseif t1 <=u SH_INTR_SELECT then
                        // 3-arg polymorphic vector: clamp / fma / fnma / mix / select (+ scalar broadcast!)
                        mem64[stack + frame.op] = t1
                        a0:32 = mem32[s_np + defs.AstNode.type_id]
                        invoke sh_vec_elem_type
                        mem64[stack + frame.ety] = r0
                        // Grab 3 arg nodes: acur = a0, pcur = a1, fbody = a2
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.acur] = a0
                        invoke parser.node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.next]
                        mem64[stack + frame.pcur] = t0
                        a0:32 = mem32[r0 + defs.AstNode.type_id]
                        invoke sh_type_lanes
                        if r0 == 0 then
                            r0 = 1
                        end
                        mem64[stack + frame.ll] = r0   // l0
                        a0 = mem64[stack + frame.pcur]
                        invoke parser.node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.next]
                        mem64[stack + frame.fbody] = t0
                        a0:32 = mem32[r0 + defs.AstNode.type_id]
                        invoke sh_type_lanes
                        if r0 == 0 then
                            r0 = 1
                        end
                        mem64[stack + frame.rl] = r0   // l1
                        a0 = mem64[stack + frame.fbody]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.type_id]
                        invoke sh_type_lanes
                        if r0 == 0 then
                            r0 = 1
                        end
                        mem64[stack + frame.sem] = r0  // l2
                        // P1: fold vector clamp(x, 0.0, 1.0) -> fsat(x)!
                        t0 = mem64[stack + frame.op]
                        if t0 == SH_INTR_CLAMP then
                            t1 = mem64[stack + frame.ety]
                            if t1 == defs.TY_ID_F32 then
                                a0 = mem64[stack + frame.pcur]
                                a1 = 0
                                invoke is_float_lit_bits
                                if r0 ~= 0 then
                                    a0 = mem64[stack + frame.fbody]
                                    movi @a1, 0x3f800000
                                    invoke is_float_lit_bits
                                    if r0 ~= 0 then
                                        t1 = SH_INTR_FSAT
                                        goto .ve_un_intr
                                    end
                                end
                            end
                        end
                        // P2: Forward static a0 / a1 / a2 with strict aliasing safety!
                        mem64[stack + frame.cur_tb] = s_tb
                        a0 = mem64[stack + frame.acur]
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            t0 = mem64[stack + frame.ll]
                            if t0 >u 1 then
                                if r1 >=u s_dst then
                                    mem64[stack + frame.v0] = r1
                                    goto .ve_t3_got0
                                end
                                t1 := r1
                                a0 = mem64[stack + frame.lanes]
                                t1 += a0
                                if t1 <=u s_dst then
                                    mem64[stack + frame.v0] = r1
                                    goto .ve_t3_got0
                                end
                            else
                                if r1 <u s_dst then
                                    mem64[stack + frame.v0] = r1
                                    goto .ve_t3_got0
                                end
                                t1 := s_dst
                                a0 = mem64[stack + frame.lanes]
                                t1 += a0
                                t1 -= 1
                                if r1 >=u t1 then
                                    mem64[stack + frame.v0] = r1
                                    goto .ve_t3_got0
                                end
                            end
                        end
                        t0 = mem64[stack + frame.cur_tb]
                        mem64[stack + frame.v0] = t0
                        t1 = mem64[stack + frame.ll]
                        a3 := t0
                        a3 += t1
                        mem64[stack + frame.cur_tb] = a3
                        a0 = mem64[stack + frame.acur]
                        a1 := s_ctx
                        a2 := t0
                        a4 := s_ind
                        if t1 >u 1 then
                            invoke emit_vec_expr
                        else
                            invoke emit_expr
                        end
                    .ve_t3_got0:
                        a0 = mem64[stack + frame.pcur]
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            t0 = mem64[stack + frame.rl]
                            if t0 >u 1 then
                                if r1 >=u s_dst then
                                    mem64[stack + frame.v1] = r1
                                    goto .ve_t3_got1
                                end
                                t1 := r1
                                a0 = mem64[stack + frame.lanes]
                                t1 += a0
                                if t1 <=u s_dst then
                                    mem64[stack + frame.v1] = r1
                                    goto .ve_t3_got1
                                end
                            else
                                if r1 <u s_dst then
                                    mem64[stack + frame.v1] = r1
                                    goto .ve_t3_got1
                                end
                                t1 := s_dst
                                a0 = mem64[stack + frame.lanes]
                                t1 += a0
                                t1 -= 1
                                if r1 >=u t1 then
                                    mem64[stack + frame.v1] = r1
                                    goto .ve_t3_got1
                                end
                            end
                        end
                        t0 = mem64[stack + frame.cur_tb]
                        mem64[stack + frame.v1] = t0
                        t1 = mem64[stack + frame.rl]
                        a3 := t0
                        a3 += t1
                        mem64[stack + frame.cur_tb] = a3
                        a0 = mem64[stack + frame.pcur]
                        a1 := s_ctx
                        a2 := t0
                        a4 := s_ind
                        if t1 >u 1 then
                            invoke emit_vec_expr
                        else
                            invoke emit_expr
                        end
                    .ve_t3_got1:
                        a0 = mem64[stack + frame.fbody]
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            t0 = mem64[stack + frame.sem]
                            if t0 >u 1 then
                                if r1 >=u s_dst then
                                    mem64[stack + frame.v2] = r1
                                    goto .ve_t3_got2
                                end
                                t1 := r1
                                a0 = mem64[stack + frame.lanes]
                                t1 += a0
                                if t1 <=u s_dst then
                                    mem64[stack + frame.v2] = r1
                                    goto .ve_t3_got2
                                end
                            else
                                if r1 <u s_dst then
                                    mem64[stack + frame.v2] = r1
                                    goto .ve_t3_got2
                                end
                                t1 := s_dst
                                a0 = mem64[stack + frame.lanes]
                                t1 += a0
                                t1 -= 1
                                if r1 >=u t1 then
                                    mem64[stack + frame.v2] = r1
                                    goto .ve_t3_got2
                                end
                            end
                        end
                        t0 = mem64[stack + frame.cur_tb]
                        mem64[stack + frame.v2] = t0
                        t1 = mem64[stack + frame.sem]
                        a3 := t0
                        a3 += t1
                        mem64[stack + frame.cur_tb] = a3
                        a0 = mem64[stack + frame.fbody]
                        a1 := s_ctx
                        a2 := t0
                        a4 := s_ind
                        if t1 >u 1 then
                            invoke emit_vec_expr
                        else
                            invoke emit_expr
                        end
                    .ve_t3_got2:
                        t0 = 0
                        mem64[stack + frame.i] = t0
                        .ve_t3_lp:
                        t0 = mem64[stack + frame.i]
                        t1 = mem64[stack + frame.lanes]
                        if t0 >=u t1 then
                            goto .ret
                        end
                        // Pack cur_tb (C1 scratch v_tmp) in bits 48..63
                        a0 = mem64[stack + frame.cur_tb]
                        a0 <<= 48
                        t1 := s_ind
                        t1 <<= 32
                        a0 |= t1
                        t1 = mem64[stack + frame.ety]
                        t1 <<= 16
                        a0 |= t1
                        t1 = mem64[stack + frame.op]
                        a0 |= t1
                        a1 := s_dst
                        a1 += t0
                        a2 = mem64[stack + frame.v0]
                        t1 = mem64[stack + frame.ll]
                        if t1 >u 1 then
                            a2 += t0
                        end
                        a3 = mem64[stack + frame.v1]
                        t1 = mem64[stack + frame.rl]
                        if t1 >u 1 then
                            a3 += t0
                        end
                        a4 = mem64[stack + frame.v2]
                        t1 = mem64[stack + frame.sem]
                        if t1 >u 1 then
                            a4 += t0
                        end
                        invoke emit_poly_math_lane
                        t0 = mem64[stack + frame.i]
                        t0 += 1
                        mem64[stack + frame.i] = t0
                        goto .ve_t3_lp
                    elseif t1 == SH_INTR_CROSS then
                        // cross(a: f32x3, b: f32x3) -> s_dst..s_dst+2 using 6 insns (fmul + fnma)!
                        // P2: forward static a / b ONLY if [vOp, vOp+3) is completely disjoint from [s_dst, s_dst+3)!
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.acur] = a0
                        invoke parser.node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.next]
                        mem64[stack + frame.pcur] = t0
                        mem64[stack + frame.cur_tb] = s_tb
                        a0 = mem64[stack + frame.acur]
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            t0 := r1
                            t0 += 3
                            if t0 <=u s_dst then
                                mem64[stack + frame.v0] = r1
                                goto .ve_cr_got0
                            end
                            t0 := s_dst
                            t0 += 3
                            if r1 >=u t0 then
                                mem64[stack + frame.v0] = r1
                                goto .ve_cr_got0
                            end
                        end
                        t0 = mem64[stack + frame.cur_tb]
                        mem64[stack + frame.v0] = t0
                        a3 := t0
                        a3 += 3
                        mem64[stack + frame.cur_tb] = a3
                        a0 = mem64[stack + frame.acur]
                        a1 := s_ctx
                        a2 := t0
                        a4 := s_ind
                        invoke emit_vec_expr
                    .ve_cr_got0:
                        a0 = mem64[stack + frame.pcur]
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            t0 := r1
                            t0 += 3
                            if t0 <=u s_dst then
                                mem64[stack + frame.v1] = r1
                                goto .ve_cr_got1
                            end
                            t0 := s_dst
                            t0 += 3
                            if r1 >=u t0 then
                                mem64[stack + frame.v1] = r1
                                goto .ve_cr_got1
                            end
                        end
                        t0 = mem64[stack + frame.cur_tb]
                        mem64[stack + frame.v1] = t0
                        a3 := t0
                        a3 += 3
                        mem64[stack + frame.cur_tb] = a3
                        a0 = mem64[stack + frame.pcur]
                        a1 := s_ctx
                        a2 := t0
                        a4 := s_ind
                        invoke emit_vec_expr
                    .ve_cr_got1:
                        // dst.x = fmul(a.y, b.z); dst.x = fnma(a.z, b.y, dst.x)
                        movi @a0, defs.OP_MUL | (defs.TY_ID_F32 << 16)
                        a1 := s_dst
                        a2 = mem64[stack + frame.v0]
                        a2 += 1
                        a3 = mem64[stack + frame.v1]
                        a3 += 2
                        a4 := s_ind
                        invoke emit_scalar_binop_regs
                        a0 := s_ind
                        a0 <<= 32
                        movi @t1, SH_INTR_FNMA | (defs.TY_ID_F32 << 16)
                        a0 |= t1
                        a1 := s_dst
                        a2 = mem64[stack + frame.v0]
                        a2 += 2
                        a3 = mem64[stack + frame.v1]
                        a3 += 1
                        a4 := s_dst
                        invoke emit_poly_math_lane
                        // dst.y = fmul(a.z, b.x); dst.y = fnma(a.x, b.z, dst.y)
                        movi @a0, defs.OP_MUL | (defs.TY_ID_F32 << 16)
                        a1 := s_dst
                        a1 += 1
                        a2 = mem64[stack + frame.v0]
                        a2 += 2
                        a3 = mem64[stack + frame.v1]
                        a4 := s_ind
                        invoke emit_scalar_binop_regs
                        a0 := s_ind
                        a0 <<= 32
                        movi @t1, SH_INTR_FNMA | (defs.TY_ID_F32 << 16)
                        a0 |= t1
                        a1 := s_dst
                        a1 += 1
                        a2 = mem64[stack + frame.v0]
                        a3 = mem64[stack + frame.v1]
                        a3 += 2
                        a4 := s_dst
                        a4 += 1
                        invoke emit_poly_math_lane
                        // dst.z = fmul(a.x, b.y); dst.z = fnma(a.y, b.x, dst.z)
                        movi @a0, defs.OP_MUL | (defs.TY_ID_F32 << 16)
                        a1 := s_dst
                        a1 += 2
                        a2 = mem64[stack + frame.v0]
                        a3 = mem64[stack + frame.v1]
                        a3 += 1
                        a4 := s_ind
                        invoke emit_scalar_binop_regs
                        a0 := s_ind
                        a0 <<= 32
                        movi @t1, SH_INTR_FNMA | (defs.TY_ID_F32 << 16)
                        a0 |= t1
                        a1 := s_dst
                        a1 += 2
                        a2 = mem64[stack + frame.v0]
                        a2 += 1
                        a3 = mem64[stack + frame.v1]
                        a4 := s_dst
                        a4 += 2
                        invoke emit_poly_math_lane
                        goto .ret
                    elseif t1 == SH_INTR_NORMALIZE then
                        // normalize(v) -> emit v to s_dst, s_tb = dot(s_dst, s_dst), s_tb = frsq(s_tb), s_dst[i] *= s_tb
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        a1 := s_ctx
                        a2 := s_dst
                        a3 := s_tb
                        a4 := s_ind
                        invoke emit_vec_expr
                        // s_tb = fmul(s_dst, s_dst)
                        movi @a0, defs.OP_MUL | (defs.TY_ID_F32 << 16)
                        a1 := s_tb
                        a2 := s_dst
                        a3 := s_dst
                        a4 := s_ind
                        invoke emit_scalar_binop_regs
                        t0 = 1
                        mem64[stack + frame.i] = t0
                        .ve_nrm_d:
                        t0 = mem64[stack + frame.i]
                        t1 = mem64[stack + frame.lanes]
                        if t0 >=u t1 then
                            goto .ve_nrm_s
                        end
                        a0 := s_ind
                        a0 <<= 32
                        movi @t1, SH_INTR_FMA | (defs.TY_ID_F32 << 16)
                        a0 |= t1
                        a1 := s_tb
                        a2 := s_dst
                        a2 += t0
                        a3 := a2
                        a4 := s_tb
                        invoke emit_poly_math_lane
                        t0 = mem64[stack + frame.i]
                        t0 += 1
                        mem64[stack + frame.i] = t0
                        goto .ve_nrm_d
                        .ve_nrm_s:
                        a0 := s_ind
                        a0 <<= 32
                        movi @t1, SH_INTR_FRSQ | (defs.TY_ID_F32 << 16)
                        a0 |= t1
                        a1 := s_tb
                        a2 := s_tb
                        a3 = 0
                        a4 = 0
                        invoke emit_poly_math_lane
                        t0 = 0
                        mem64[stack + frame.i] = t0
                        .ve_nrm_m:
                        t0 = mem64[stack + frame.i]
                        t1 = mem64[stack + frame.lanes]
                        if t0 >=u t1 then
                            goto .ret
                        end
                        movi @a0, defs.OP_MUL | (defs.TY_ID_F32 << 16)
                        a1 := s_dst
                        a1 += t0
                        a2 := a1
                        a3 := s_tb
                        a4 := s_ind
                        invoke emit_scalar_binop_regs
                        t0 = mem64[stack + frame.i]
                        t0 += 1
                        mem64[stack + frame.i] = t0
                        goto .ve_nrm_m
                    end
                end
            end
        .ret:
        end
        ret
    end

// emit_expr(nid: arg0, ctx: arg1, dst: arg2, tbase: arg3, indent: arg4)
emit_expr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_np @ abi.s0, s_ctx @ abi.s1, s_dst @ abi.s2, s_tb @ abi.s3, s_ind @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(kind: u64, op: u64, tid: u64, v1: u64, v2: u64, pcur: u64, acur: u64, saved_cnt: u64, saved_in: u64, saved_ret: u64, saved_itb: u64, saved_rd: u64, saved_rl: u64, saved_fb: u64, fbody: u64, alanes: u64), align 16
            if a0 == 0 then
                goto .ret
            end
            mem64[stack + frame.v1] = a0 // save nid for uniform/buf/static access checks
            s_ctx := a1
            s_dst := a2
            s_tb := a3
            s_ind := a4
            invoke parser.node_ptr
            s_np := r0

            t0:32 = mem32[s_np + defs.AstNode.kind]
            mem64[stack + frame.kind] = t0

            // P8: gate resolve_uniform_access on NK_IDENT / NK_FIELD / NK_INDEX
            if t0 == defs.NK_IDENT then
                goto .ee_chk_uni
            elseif t0 == defs.NK_FIELD then
                goto .ee_chk_uni
            elseif t0 == defs.NK_INDEX then
            .ee_chk_uni:
                a0 = mem64[stack + frame.v1]
                invoke resolve_uniform_access
                if r0 ~= 0 then
                    mem64[stack + frame.v1] = r0
                    mem64[stack + frame.v2] = r1
                    a0 := s_ind
                    invoke out_indent
                    a0 := s_dst
                    invoke out_vreg
                    addr.near @a0, s_eq_sp
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.v1]
                    a1 = mem64[stack + frame.v2]
                    invoke out_uniform_slot
                    invoke sys.out_nl
                    goto .ret
                end
            end

            t0 = mem64[stack + frame.kind]

            // Bool literal: true -> 1, false -> 0
            if t0 == defs.NK_BOOL_LIT then
                a0 := s_ind
                invoke out_indent
                a0 := s_dst
                invoke out_vreg
                addr.near @a0, s_eq_sp
                invoke sys.out_cstr
                a0 = mem64[s_np + defs.AstNode.val]
                invoke sys.out_u64
                invoke sys.out_nl
                goto .ret
            end

            // Integer literal: vD = <u32>
            if t0 == defs.NK_INT_LIT then
                a0 := s_ind
                invoke out_indent
                a0 := s_dst
                invoke out_vreg
                addr.near @a0, s_eq_sp
                invoke sys.out_cstr
                a0 = mem64[s_np + defs.AstNode.val]
                a0:32 := a0:32
                invoke sys.out_u64
                invoke sys.out_nl
                goto .ret
            end

            // Float literal: vD = <f32 IEEE-754 bits>
            if t0 == defs.NK_FLOAT_LIT then
                a0 := s_ind
                invoke out_indent
                a0 := s_dst
                invoke out_vreg
                addr.near @a0, s_eq_sp
                invoke sys.out_cstr
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke sys.out_u64
                invoke sys.out_nl
                goto .ret
            end

            // Identifier: inline bind / local / uniform / const
            if t0 == defs.NK_IDENT then
                t1 = mem64[s_ctx + ShEmitCtx.in_inline]
                if t1 ~= 0 then
                    a0 := s_ctx
                    a1 = mem64[s_np + defs.AstNode.ptr]
                    a2 = mem64[s_np + defs.AstNode.len]
                    invoke lookup_inline
                    if r0 ~= 0 then
                        if r1 ~= s_dst then
                            mem64[stack + frame.v1] = r1
                            a0 := s_ind
                            invoke out_indent
                            a0 := s_dst
                            invoke out_vreg
                            addr.near @a0, s_eq_sp
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.v1]
                            invoke out_vreg
                            invoke sys.out_nl
                        end
                        goto .ret
                    end
                end
                a0:32 = mem32[s_np + defs.AstNode.d]
                invoke sema.sym_ptr
                mem64[stack + frame.v1] = r0
                t1:32 = mem32[r0 + defs.Sym.kind]
                if t1 == defs.SYMK_SH_INPUT then
                    t0:32 = mem32[r0 + defs.Sym.flags]
                    if t0 == defs.SHSEM_INSTANCE_ID then
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        addr.near @a0, s_sem_inst_id
                        invoke sys.out_cstr
                        invoke sys.out_nl
                        goto .ret
                    elseif t0 == defs.SHSEM_PRIM_ID then
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        addr.near @a0, s_sem_prim_id
                        invoke sys.out_cstr
                        invoke sys.out_nl
                        goto .ret
                    end
                    goto .emit_slot_id
                end
                if t1 == defs.SYMK_SH_OUTPUT then
                    goto .emit_slot_id
                end
                if t1 == defs.SYMK_LOCAL then
                .emit_slot_id:
                    t0:32 = mem32[r0 + defs.Sym.slot]
                    if t0 ~= s_dst then
                        mem64[stack + frame.v2] = t0
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.v2]
                        invoke out_vreg
                        invoke sys.out_nl
                    end
                    goto .ret
                end
                if t1 == defs.SYMK_SH_UNIFORM then
                    a0 := s_ind
                    invoke out_indent
                    a0 := s_dst
                    invoke out_vreg
                    addr.near @a0, s_eq_sp
                    invoke sys.out_cstr
                    t0 = mem64[stack + frame.v1]
                    a0 = mem64[t0 + defs.Sym.name_ptr]
                    a1 = mem64[t0 + defs.Sym.name_len]
                    invoke sys.out_bytes
                    invoke sys.out_nl
                    goto .ret
                end
                // SYMK_CONST
                a0 := s_ind
                invoke out_indent
                a0 := s_dst
                invoke out_vreg
                addr.near @a0, s_eq_sp
                invoke sys.out_cstr
                t0 = mem64[stack + frame.v1]
                a0 = mem64[t0 + defs.Sym.val]
                a0:32 := a0:32
                invoke sys.out_u64
                invoke sys.out_nl
                goto .ret
            end

            // Builtin system ID, scalar struct field (op==3), or 1-lane vector swizzle (op==2)
            if t0 == defs.NK_FIELD then
                t1:32 = mem32[s_np + defs.AstNode.op]
                if t1 == 3 then
                    // C10: nested buffer struct/array field load (e.g. verts[i].sub.x)
                    a0 = mem64[stack + frame.v1]
                    invoke resolve_buf_access
                    if r0 ~= 0 then
                        mem64[stack + frame.v2] = r1 // extra_bytes
                        a0 := r0
                        invoke parser.node_ptr
                        mem64[stack + frame.acur] = r0 // NK_INDEX node ptr
                        a0:32 = mem32[r0 + defs.AstNode.type_id]
                        invoke sh_type_lanes
                        mem64[stack + frame.alanes] = r0
                        t1 = mem64[stack + frame.acur]
                        a0:32 = mem32[t1 + defs.AstNode.b]
                        a1 := s_ctx
                        a2 := s_dst
                        a3 := s_tb
                        a4 := s_ind
                        invoke emit_expr
                        a0 := s_dst
                        a1 = mem64[stack + frame.alanes]
                        a1 <<= 2
                        a2 = mem64[stack + frame.v2]
                        a3 := s_tb
                        a4 := s_ind
                        invoke emit_buf_stride_off
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        addr.near @a0, s_load32
                        invoke sys.out_cstr
                        t1 = mem64[stack + frame.acur]
                        a0:32 = mem32[t1 + defs.AstNode.a]
                        invoke parser.node_ptr
                        a1 = mem64[r0 + defs.AstNode.len]
                        a0 = mem64[r0 + defs.AstNode.ptr]
                        invoke sys.out_bytes
                        a0 = 91 // '['
                        invoke sys.out_ch
                        a0 := s_dst
                        invoke out_vreg
                        a0 = 93 // ']'
                        invoke sys.out_ch
                        invoke sys.out_nl
                        goto .ret
                    end
                    // C10: nested static struct field / inline helper struct field via try_static_vreg
                    a0 = mem64[stack + frame.v1]
                    a1 := s_ctx
                    invoke try_static_vreg
                    if r0 ~= 0 then
                        if r1 ~= s_dst then
                            mem64[stack + frame.v2] = r1
                            a0 := s_ind
                            invoke out_indent
                            a0 := s_dst
                            invoke out_vreg
                            addr.near @a0, s_eq_sp
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.v2]
                            invoke out_vreg
                            invoke sys.out_nl
                        end
                    end
                    goto .ret
                elseif t1 == 2 then
                    // 1-lane swizzle (e.g. pos.x, tex.r, link.uv.x)
                    t0 = mem64[s_np + defs.AstNode.val]
                    t0 &= 15
                    mem64[stack + frame.v2] = t0
                    if t0 == 4 then
                        // C8: emit 0.0 for float, 0 for integer
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        t0:32 = mem32[s_np + defs.AstNode.type_id]
                        if t0 == defs.TY_ID_F32 then
                            addr.near @a0, s_sh_f32_zero
                        else
                            addr.near @a0, s_zero_nl
                        end
                        invoke sys.out_cstr
                        goto .ret
                    elseif t0 == 5 then
                        // C8: emit 1.0 for float, 1 for integer
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        t0:32 = mem32[s_np + defs.AstNode.type_id]
                        if t0 == defs.TY_ID_F32 then
                            addr.near @a0, s_sh_f32_one
                        else
                            addr.near @a0, s_one_nl
                        end
                        invoke sys.out_cstr
                        goto .ret
                    end
                    // Direct 0-temp path for static base (local/output/varying/field) or vertex input (in_pos/col/uv)!
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 := s_ctx
                    invoke try_static_vreg
                    if r0 ~= 0 then
                        t0 = mem64[stack + frame.v2]
                        r1 += t0
                        if r1 ~= s_dst then
                            mem64[stack + frame.v1] = r1
                            a0 := s_ind
                            invoke out_indent
                            a0 := s_dst
                            invoke out_vreg
                            addr.near @a0, s_eq_sp
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.v1]
                            invoke out_vreg
                            invoke sys.out_nl
                        end
                        goto .ret
                    end
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    invoke parser.node_ptr
                    t0:32 = mem32[r0 + defs.AstNode.kind]
                    if t0 == defs.NK_IDENT then
                        a0:32 = mem32[r0 + defs.AstNode.d]
                        if a0 ~= 0 then
                            invoke sema.sym_ptr
                            t1:32 = mem32[r0 + defs.Sym.kind]
                            if t1 == defs.SYMK_SH_INPUT then
                                t0:32 = mem32[r0 + defs.Sym.flags]
                                if t0 ~= defs.SHSEM_VARYINGS then
                                    mem64[stack + frame.v1] = t0
                                    a0 := s_ind
                                    invoke out_indent
                                    a0 := s_dst
                                    invoke out_vreg
                                    addr.near @a0, s_eq_sp
                                    invoke sys.out_cstr
                                    t0 = mem64[stack + frame.v1]
                                    if t0 == defs.SHSEM_IN_POS then
                                        addr.near @a0, s_sem_in_pos
                                    elseif t0 == defs.SHSEM_IN_COL then
                                        addr.near @a0, s_sem_in_col
                                    else
                                        addr.near @a0, s_sem_in_uv
                                    end
                                    invoke sys.out_cstr
                                    a0 = 46 // '.'
                                    invoke sys.out_ch
                                    addr.near @a1, s_sh_xyzw
                                    t0 = mem64[stack + frame.v2]
                                    a0:32 = mem8[a1 + t0]
                                    invoke sys.out_ch
                                    invoke sys.out_nl
                                    goto .ret
                                end
                            end
                        end
                    end
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 := s_ctx
                    a2 := s_tb
                    a3 := s_tb
                    a3 += 4
                    a4 := s_ind
                    invoke emit_vec_expr
                    a0 := s_ind
                    invoke out_indent
                    a0 := s_dst
                    invoke out_vreg
                    addr.near @a0, s_eq_sp
                    invoke sys.out_cstr
                    a0 := s_tb
                    t0 = mem64[stack + frame.v2]
                    a0 += t0
                    invoke out_vreg
                    invoke sys.out_nl
                    goto .ret
                end
                a0 := s_ind
                invoke out_indent
                a0 := s_dst
                invoke out_vreg
                addr.near @a0, s_eq_sp
                invoke sys.out_cstr
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                a1 = mem64[r0 + defs.AstNode.len]
                a0 = mem64[r0 + defs.AstNode.ptr]
                invoke sys.out_bytes
                a0 = 46 // '.'
                invoke sys.out_ch
                a0 = mem64[s_np + defs.AstNode.ptr]
                a1 = mem64[s_np + defs.AstNode.len]
                invoke sys.out_bytes
                invoke sys.out_nl
                goto .ret
            end

            // Buffer load OR const array index (C10: supports verts[i].arr[k] and local_arr[k])
            if t0 == defs.NK_INDEX then
                a0 = mem64[stack + frame.v1]
                invoke resolve_buf_access
                if r0 ~= 0 then
                    mem64[stack + frame.v2] = r1 // extra_bytes
                    a0 := r0
                    invoke parser.node_ptr
                    mem64[stack + frame.acur] = r0
                    a0:32 = mem32[r0 + defs.AstNode.type_id]
                    invoke sh_type_lanes
                    if r0 == 0 then
                        r0 = 1
                    end
                    mem64[stack + frame.alanes] = r0
                    t1 = mem64[stack + frame.acur]
                    a0:32 = mem32[t1 + defs.AstNode.b]
                    a1 := s_ctx
                    a2 := s_dst
                    a3 := s_tb
                    a4 := s_ind
                    invoke emit_expr
                    a0 := s_dst
                    a1 = mem64[stack + frame.alanes]
                    a1 <<= 2
                    a2 = mem64[stack + frame.v2]
                    a3 := s_tb
                    a4 := s_ind
                    invoke emit_buf_stride_off
                    a0 := s_ind
                    invoke out_indent
                    a0 := s_dst
                    invoke out_vreg
                    addr.near @a0, s_eq_sp
                    invoke sys.out_cstr
                    addr.near @a0, s_load32
                    invoke sys.out_cstr
                    t1 = mem64[stack + frame.acur]
                    a0:32 = mem32[t1 + defs.AstNode.a]
                    invoke parser.node_ptr
                    a1 = mem64[r0 + defs.AstNode.len]
                    a0 = mem64[r0 + defs.AstNode.ptr]
                    invoke sys.out_bytes
                    a0 = 91 // '['
                    invoke sys.out_ch
                    a0 := s_dst
                    invoke out_vreg
                    a0 = 93 // ']'
                    invoke sys.out_ch
                    invoke sys.out_nl
                    goto .ret
                end
                // Static array index (e.g. local_arr[k] or inline param arr[k])
                a0 = mem64[stack + frame.v1]
                a1 := s_ctx
                invoke try_static_vreg
                if r0 ~= 0 then
                    if r1 ~= s_dst then
                        mem64[stack + frame.v2] = r1
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.v2]
                        invoke out_vreg
                        invoke sys.out_nl
                    end
                end
                goto .ret
            end

            // Unary: -x, ~x, not x (P4: fold literals into single MOV_IMM!)
            if t0 == defs.NK_UNARY then
                t1:32 = mem32[s_np + defs.AstNode.op]
                mem64[stack + frame.op] = t1
                t1:32 = mem32[s_np + defs.AstNode.type_id]
                mem64[stack + frame.tid] = t1

                // P4: fold unary op on literal directly to vDst = <folded_imm>
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.kind]
                t1 = mem64[stack + frame.op]
                if t0 == defs.NK_INT_LIT then
                    a0 = mem64[r0 + defs.AstNode.val]
                    if t1 == defs.OP_NEG then
                        a0:32 = -a0:32
                        mem64[stack + frame.v2] = a0
                        goto .un_fold_imm
                    elseif t1 == defs.OP_BITNOT then
                        a0:32 = ~a0:32
                        mem64[stack + frame.v2] = a0
                        goto .un_fold_imm
                    end
                elseif t0 == defs.NK_FLOAT_LIT then
                    if t1 == defs.OP_NEG then
                        a0:32 = mem32[r0 + defs.AstNode.a]
                        movi @t0, 0x80000000
                        a0:32 ^= t0:32
                        mem64[stack + frame.v2] = a0
                        goto .un_fold_imm
                    end
                elseif t0 == defs.NK_BOOL_LIT then
                    if t1 == defs.OP_NOT then
                        a0 = mem64[r0 + defs.AstNode.val]
                        a0 ^= 1
                        mem64[stack + frame.v2] = a0
                        goto .un_fold_imm
                    end
                end
                goto .un_no_fold
            .un_fold_imm:
                a0 := s_ind
                invoke out_indent
                a0 := s_dst
                invoke out_vreg
                addr.near @a0, s_eq_sp
                invoke sys.out_cstr
                a0 = mem64[stack + frame.v2]
                invoke sys.out_u64
                invoke sys.out_nl
                goto .ret
            .un_no_fold:
                t1 = mem64[stack + frame.tid]

                if t1 == defs.TY_ID_F32 then
                    goto .un_fneg
                end
                if t1 == defs.TY_ID_UNTYPED_FLOAT then
                    goto .un_fneg
                end
                // Integer unary: evaluate operand into s_tb
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                a2 := s_tb
                a3 := s_tb
                a3 += 1
                a4 := s_ind
                invoke emit_expr

                a0 := s_ind
                invoke out_indent
                a0 := s_dst
                invoke out_vreg
                addr.near @a0, s_eq_sp
                invoke sys.out_cstr
                t1 = mem64[stack + frame.op]
                if t1 == defs.OP_BITNOT then
                    addr.near @a0, s_allones_nl
                elseif t1 == defs.OP_NOT then
                    addr.near @a0, s_one_nl
                else
                    addr.near @a0, s_zero_nl
                end
                invoke sys.out_cstr

                a0 := s_ind
                invoke out_indent
                a0 := s_dst
                invoke out_vreg
                addr.near @a0, s_eq_sp
                invoke sys.out_cstr
                a0 := s_dst
                invoke out_vreg
                t1 = mem64[stack + frame.op]
                if t1 == defs.OP_BITNOT then
                    addr.near @a0, s_sp_xor_sp
                elseif t1 == defs.OP_NOT then
                    addr.near @a0, s_sp_xor_sp
                else
                    addr.near @a0, s_sp_sub_sp
                end
                invoke sys.out_cstr
                a0 := s_tb
                invoke out_vreg
                invoke sys.out_nl
                goto .ret

            .un_fneg:
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                a2 := s_dst
                a3 := s_tb
                a4 := s_ind
                invoke emit_expr
                a0 := s_ind
                invoke out_indent
                a0 := s_dst
                invoke out_vreg
                addr.near @a0, s_eq_sp
                invoke sys.out_cstr
                addr.near @a0, s_fneg
                invoke sys.out_cstr
                a0 := s_dst
                invoke out_vreg
                a0 = 41 // ')'
                invoke sys.out_ch
                invoke sys.out_nl
                goto .ret
            end

            // Cast: x as T
            if t0 == defs.NK_CAST then
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                a2 := s_dst
                a3 := s_tb
                a4 := s_ind
                invoke emit_expr

                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                a0:32 = mem32[r0 + defs.AstNode.type_id]
                invoke concretize_type
                mem64[stack + frame.v1] = r0            // src_ty
                t1:32 = mem32[s_np + defs.AstNode.type_id] // dst_ty
                mem64[stack + frame.v2] = t1

                if t1 == defs.TY_ID_F32 then
                    if r0 == defs.TY_ID_U32 then
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        addr.near @a0, s_u32_to_f32
                        invoke sys.out_cstr
                        a0 := s_dst
                        invoke out_vreg
                        a0 = 41 // ')'
                        invoke sys.out_ch
                        invoke sys.out_nl
                    elseif r0 == defs.TY_ID_I32 then
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        addr.near @a0, s_s32_to_f32
                        invoke sys.out_cstr
                        a0 := s_dst
                        invoke out_vreg
                        a0 = 41 // ')'
                        invoke sys.out_ch
                        invoke sys.out_nl
                    end
                elseif r0 == defs.TY_ID_F32 then
                    if t1 == defs.TY_ID_U32 then
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        addr.near @a0, s_f32_to_u32
                        invoke sys.out_cstr
                        a0 := s_dst
                        invoke out_vreg
                        a0 = 41 // ')'
                        invoke sys.out_ch
                        invoke sys.out_nl
                    elseif t1 == defs.TY_ID_I32 then
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        addr.near @a0, s_f32_to_s32
                        invoke sys.out_cstr
                        a0 := s_dst
                        invoke out_vreg
                        a0 = 41 // ')'
                        invoke sys.out_ch
                        invoke sys.out_nl
                    end
                end
                goto .ret
            end

            // Binary ALU
            if t0 == defs.NK_BINARY then
                t1:32 = mem32[s_np + defs.AstNode.op]
                mem64[stack + frame.op] = t1
                t0:32 = mem32[s_np + defs.AstNode.type_id]
                mem64[stack + frame.tid] = t0

                // Constant shifts: vD = vD << k  |  vD = vD >> k
                if t1 == defs.OP_SHL then
                    goto .emit_sh
                end
                if t1 == defs.OP_SHR then
                    goto .emit_sh
                end
                goto .emit_bin2

            .emit_sh:
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                a2 := s_dst
                a3 := s_tb
                a4 := s_ind
                invoke emit_expr
                a0 := s_ind
                invoke out_indent
                a0 := s_dst
                invoke out_vreg
                addr.near @a0, s_eq_sp
                invoke sys.out_cstr
                t1 = mem64[stack + frame.op]
                if t1 == defs.OP_SHR then
                    t0 = mem64[stack + frame.tid]
                    if t0 == defs.TY_ID_I32 then
                        addr.near @a0, s_intr_shrs
                        invoke sys.out_cstr
                        a0 = 40 // '('
                        invoke sys.out_ch
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_sh_comma
                        invoke sys.out_cstr
                        a0 = mem64[s_np + defs.AstNode.val]
                        invoke sys.out_u64
                        a0 = 41 // ')'
                        invoke sys.out_ch
                        invoke sys.out_nl
                        goto .ret
                    end
                end
                a0 := s_dst
                invoke out_vreg
                t1 = mem64[stack + frame.op]
                if t1 == defs.OP_SHL then
                    addr.near @a0, s_sp_shl_sp
                else
                    addr.near @a0, s_sp_shr_sp
                end
                invoke sys.out_cstr
                a0 = mem64[s_np + defs.AstNode.val]
                invoke sys.out_u64
                invoke sys.out_nl
                goto .ret

            .emit_bin2:
                // Forward direct static vreg operands without copying to scratch!
                mem64[stack + frame.alanes] = s_tb // next free temp cursor
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                invoke try_static_vreg
                if r0 ~= 0 then
                    mem64[stack + frame.v1] = r1
                else
                    t0 = mem64[stack + frame.alanes]
                    mem64[stack + frame.v1] = t0
                    t0 += 1
                    mem64[stack + frame.alanes] = t0
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 := s_ctx
                    a2 = mem64[stack + frame.v1]
                    a3 = mem64[stack + frame.alanes]
                    a4 := s_ind
                    invoke emit_expr
                end

                // P1: Native Sapphire IR immediate ALU forms when RHS is a literal constant!
                t1 = mem64[stack + frame.op]
                t0 = mem64[stack + frame.tid]
                if t0 == defs.TY_ID_F32 then
                    goto .bin_try_fimm
                elseif t0 == defs.TY_ID_UNTYPED_FLOAT then
                .bin_try_fimm:
                    if t1 == defs.OP_ADD then
                        goto .bin_chk_fimm
                    elseif t1 == defs.OP_SUB then
                        goto .bin_chk_fimm
                    elseif t1 == defs.OP_MUL then
                    .bin_chk_fimm:
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        invoke try_const_imm
                        if r0 == 2 then
                            mem64[stack + frame.v2] = r1
                            a0 := s_ind
                            invoke out_indent
                            a0 := s_dst
                            invoke out_vreg
                            addr.near @a0, s_eq_sp
                            invoke sys.out_cstr
                            t1 = mem64[stack + frame.op]
                            if t1 == defs.OP_ADD then
                                addr.near @a0, s_fadd
                            elseif t1 == defs.OP_SUB then
                                addr.near @a0, s_fsub
                            else
                                addr.near @a0, s_fmul
                            end
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.v1]
                            invoke out_vreg
                            addr.near @a0, s_sh_comma
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.v2]
                            invoke sys.out_u64
                            a0 = 41 // ')'
                            invoke sys.out_ch
                            invoke sys.out_nl
                            goto .ret
                        end
                    end
                    goto .bin_rhs_reg
                end
                // Integer immediate forms: +, -, &, | (supported by Sapphire src/shader.asm)
                if t1 == defs.OP_ADD then
                    goto .bin_chk_iimm
                elseif t1 == defs.OP_SUB then
                    goto .bin_chk_iimm
                elseif t1 == defs.OP_BITAND then
                    goto .bin_chk_iimm
                elseif t1 == defs.OP_BITOR then
                    goto .bin_chk_iimm
                elseif t1 == defs.OP_AND then
                    goto .bin_chk_iimm
                elseif t1 == defs.OP_OR then
                .bin_chk_iimm:
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    invoke try_const_imm
                    if r0 == 1 then
                        mem64[stack + frame.v2] = r1
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.v1]
                        invoke out_vreg
                        t1 = mem64[stack + frame.op]
                        if t1 == defs.OP_ADD then
                            addr.near @a0, s_sp_plus_sp
                        elseif t1 == defs.OP_SUB then
                            addr.near @a0, s_sp_sub_sp
                        elseif t1 == defs.OP_BITAND then
                            addr.near @a0, s_sp_and_sp
                        elseif t1 == defs.OP_AND then
                            addr.near @a0, s_sp_and_sp
                        else
                            addr.near @a0, s_sp_or_sp
                        end
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.v2]
                        invoke sys.out_u64
                        invoke sys.out_nl
                        goto .ret
                    end
                end
            .bin_rhs_reg:
                a0:32 = mem32[s_np + defs.AstNode.b]
                a1 := s_ctx
                invoke try_static_vreg
                if r0 ~= 0 then
                    mem64[stack + frame.v2] = r1
                else
                    t0 = mem64[stack + frame.alanes]
                    mem64[stack + frame.v2] = t0
                    t0 += 1
                    mem64[stack + frame.alanes] = t0
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    a1 := s_ctx
                    a2 = mem64[stack + frame.v2]
                    a3 = mem64[stack + frame.alanes]
                    a4 := s_ind
                    invoke emit_expr
                end

                // Value-position comparison -> vDst = cmp <u32|s32|f32> v1 <op> v2
                t1 = mem64[stack + frame.op]
                if t1 >=u defs.OP_EQ then
                    if t1 <=u defs.OP_GE then
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        addr.near @a0, s_cmp_sp
                        invoke sys.out_cstr
                        a0 = mem64[s_np + defs.AstNode.val]
                        invoke out_cf_type
                        a0 = 32 // ' '
                        invoke sys.out_ch
                        a0 = mem64[stack + frame.v1]
                        invoke out_vreg
                        a0 = mem64[stack + frame.op]
                        invoke out_cmp_op
                        a0 = mem64[stack + frame.v2]
                        invoke out_vreg
                        invoke sys.out_nl
                        goto .ret
                    end
                end
                // Map logical OP_AND / OP_OR to bitwise OP_BITAND / OP_BITOR on 0/1 bools
                if t1 == defs.OP_AND then
                    t1 = defs.OP_BITAND
                elseif t1 == defs.OP_OR then
                    t1 = defs.OP_BITOR
                end

                a0 = mem64[stack + frame.alanes]
                a0 <<= 32
                t0 = mem64[stack + frame.tid]
                t0 <<= 16
                a0 |= t0
                a0 |= t1
                a1 := s_dst
                a2 = mem64[stack + frame.v1]
                a3 = mem64[stack + frame.v2]
                a4 := s_ind
                invoke emit_scalar_binop_regs
                goto .ret
            end

            // Inline helper function call OR built-in shader intrinsic!
            if t0 == defs.NK_CALL then
                t1:32 = mem32[s_np + defs.AstNode.op]
                if t1 ~= SH_INTR_NONE then
                    mem64[stack + frame.v2] = t1
                    if t1 == SH_INTR_BARY then
                        goto .emit_bary
                    elseif t1 == SH_INTR_BARY_LAST then
                    .emit_bary:
                        mem64[stack + frame.op] = t1
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        t1 = mem64[stack + frame.op]
                        if t1 == SH_INTR_BARY then
                            addr.near @a0, s_sh_bary_p
                        else
                            addr.near @a0, s_sh_baryl_p
                        end
                        invoke sys.out_cstr
                        a0 = mem64[s_np + defs.AstNode.val]
                        invoke sys.out_u64
                        a0 = 41 // ')'
                        invoke sys.out_ch
                        invoke sys.out_nl
                        goto .ret
                    elseif t1 == SH_INTR_DDX then
                        goto .emit_deriv
                    elseif t1 == SH_INTR_DDY then
                    .emit_deriv:
                        mem64[stack + frame.op] = t1
                        // P5: forward static arg via try_static_vreg
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            mem64[stack + frame.v1] = r1
                        else
                            mem64[stack + frame.v1] = s_tb
                            a0:32 = mem32[s_np + defs.AstNode.b]
                            a1 := s_ctx
                            a2 := s_tb
                            a3 := s_tb
                            a3 += 1
                            a4 := s_ind
                            invoke emit_expr
                        end
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        t1 = mem64[stack + frame.op]
                        if t1 == SH_INTR_DDX then
                            addr.near @a0, s_sh_ddx_p
                        else
                            addr.near @a0, s_sh_ddy_p
                        end
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.v1]
                        invoke out_vreg
                        a0 = 41 // ')'
                        invoke sys.out_ch
                        invoke sys.out_nl
                        goto .ret
                    elseif t1 == SH_INTR_FSAT then
                        // P5: forward static arg via try_static_vreg
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            mem64[stack + frame.v1] = r1
                        else
                            mem64[stack + frame.v1] = s_tb
                            a0:32 = mem32[s_np + defs.AstNode.b]
                            a1 := s_ctx
                            a2 := s_tb
                            a3 := s_tb
                            a3 += 1
                            a4 := s_ind
                            invoke emit_expr
                        end
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        addr.near @a0, s_intr_fsat
                        invoke sys.out_cstr
                        a0 = 40 // '('
                        invoke sys.out_ch
                        a0 = mem64[stack + frame.v1]
                        invoke out_vreg
                        a0 = 41 // ')'
                        invoke sys.out_ch
                        a0 = 10
                        invoke sys.out_ch
                        goto .ret
                    elseif t1 <=u SH_INTR_MAX_S32 then
                        // 2-arg binary: min_u32 / max_u32 / min_s32 / max_s32 (P5: forward static args!)
                        mem64[stack + frame.alanes] = s_tb
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            mem64[stack + frame.v1] = r1
                        else
                            t0 = mem64[stack + frame.alanes]
                            mem64[stack + frame.v1] = t0
                            t1 := t0
                            t1 += 1
                            mem64[stack + frame.alanes] = t1
                            a0 = mem64[stack + frame.acur]
                            a1 := s_ctx
                            a2 := t0
                            a3 := t1
                            a4 := s_ind
                            invoke emit_expr
                        end
                        a0 = mem64[stack + frame.acur]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.next]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            mem64[stack + frame.pcur] = r1
                        else
                            t0 = mem64[stack + frame.alanes]
                            mem64[stack + frame.pcur] = t0
                            t1 := t0
                            t1 += 1
                            mem64[stack + frame.alanes] = t1
                            a0 = mem64[stack + frame.acur]
                            a1 := s_ctx
                            a2 := t0
                            a3 := t1
                            a4 := s_ind
                            invoke emit_expr
                        end
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        t1 = mem64[stack + frame.v2]
                        if t1 == SH_INTR_MIN_U32 then
                            addr.near @a0, s_intr_minu
                        elseif t1 == SH_INTR_MAX_U32 then
                            addr.near @a0, s_intr_maxu
                        elseif t1 == SH_INTR_MIN_S32 then
                            addr.near @a0, s_intr_mins
                        else
                            addr.near @a0, s_intr_maxs
                        end
                        invoke sys.out_cstr
                        a0 = 40 // '('
                        invoke sys.out_ch
                        a0 = mem64[stack + frame.v1]
                        invoke out_vreg
                        addr.near @a0, s_sh_comma
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.pcur]
                        invoke out_vreg
                        a0 = 41 // ')'
                        invoke sys.out_ch
                        a0 = 10
                        invoke sys.out_ch
                        goto .ret
                    elseif t1 <=u SH_INTR_UNPACK_U4X8 then
                        // shr_s32(v, imm) / unpack_unorm4x8(v, lane)
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        a1 := s_ctx
                        a2 := s_tb
                        a3 := s_tb
                        a3 += 1
                        a4 := s_ind
                        invoke emit_expr
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        t1 = mem64[stack + frame.v2]
                        if t1 == SH_INTR_SHR_S32 then
                            addr.near @a0, s_intr_shrs
                        else
                            addr.near @a0, s_intr_unp4
                        end
                        invoke sys.out_cstr
                        a0 = 40 // '('
                        invoke sys.out_ch
                        a0 := s_tb
                        invoke out_vreg
                        addr.near @a0, s_sh_comma
                        invoke sys.out_cstr
                        a0 = mem64[s_np + defs.AstNode.val]
                        invoke sys.out_u64
                        a0 = 41 // ')'
                        invoke sys.out_ch
                        a0 = 10
                        invoke sys.out_ch
                        goto .ret
                    elseif t1 == SH_INTR_BFE_U32 then
                        // bfe_u32(v, off, width)
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        a1 := s_ctx
                        a2 := s_tb
                        a3 := s_tb
                        a3 += 1
                        a4 := s_ind
                        invoke emit_expr
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        addr.near @a0, s_intr_bfe
                        invoke sys.out_cstr
                        a0 = 40 // '('
                        invoke sys.out_ch
                        a0 := s_tb
                        invoke out_vreg
                        addr.near @a0, s_sh_comma
                        invoke sys.out_cstr
                        a0 = mem64[s_np + defs.AstNode.val]
                        a0 &= 31
                        invoke sys.out_u64
                        addr.near @a0, s_sh_comma
                        invoke sys.out_cstr
                        a0 = mem64[s_np + defs.AstNode.val]
                        a0 >>= 8
                        a0 &= 31
                        invoke sys.out_u64
                        a0 = 41 // ')'
                        invoke sys.out_ch
                        a0 = 10
                        invoke sys.out_ch
                        goto .ret
                    elseif t1 == SH_INTR_PACK_U4X8 then
                        // pack_unorm4x8(r, g, b, a) -> evaluate into s_tb..s_tb+3, emit vDst = pack_unorm4x8(v<s_tb>)
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.acur] = a0
                        mem64[stack + frame.v1] = s_tb
                        t0 = 0
                        mem64[stack + frame.v2] = t0
                        .pk4_lp:
                        t0 = mem64[stack + frame.v2]
                        if t0 >=u 4 then
                            goto .pk4_done
                        end
                        a0 = mem64[stack + frame.acur]
                        a1 := s_ctx
                        a2 = mem64[stack + frame.v1]
                        a3 := a2
                        a3 += 1
                        a4 := s_ind
                        invoke emit_expr
                        a0 = mem64[stack + frame.acur]
                        invoke parser.node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.next]
                        mem64[stack + frame.acur] = t0
                        t0 = mem64[stack + frame.v1]
                        t0 += 1
                        mem64[stack + frame.v1] = t0
                        t0 = mem64[stack + frame.v2]
                        t0 += 1
                        mem64[stack + frame.v2] = t0
                        goto .pk4_lp
                        .pk4_done:
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        addr.near @a0, s_intr_pk4
                        invoke sys.out_cstr
                        a0 = 40 // '('
                        invoke sys.out_ch
                        a0 := s_tb
                        invoke out_vreg
                        a0 = 41 // ')'
                        invoke sys.out_ch
                        a0 = 10
                        invoke sys.out_ch
                        goto .ret
                    elseif t1 <=u SH_INTR_F16_HI then
                        // Unary scalar math (16..29: fabs..flog2, f16_lo, f16_hi) — P5: forward static arg!
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            mem64[stack + frame.v1] = r1
                        else
                            mem64[stack + frame.v1] = s_tb
                            a0:32 = mem32[s_np + defs.AstNode.b]
                            a1 := s_ctx
                            a2 := s_tb
                            a3 := s_tb
                            a3 += 1
                            a4 := s_ind
                            invoke emit_expr
                        end
                        a0 := s_ind
                        a0 <<= 32
                        a1 = defs.TY_ID_F32
                        a1 <<= 16
                        a0 |= a1
                        t1 = mem64[stack + frame.v2]
                        a0 |= t1
                        a1 := s_dst
                        a2 = mem64[stack + frame.v1]
                        a3 = 0
                        a4 = 0
                        invoke emit_poly_math_lane
                        goto .ret
                    elseif t1 <=u SH_INTR_MAX then
                        // Binary scalar math (30..32: pack_f16, min, max) — forward static vregs & P1 fmin/fmax imm!
                        mem64[stack + frame.alanes] = s_tb
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            mem64[stack + frame.v1] = r1
                        else
                            t0 = mem64[stack + frame.alanes]
                            mem64[stack + frame.v1] = t0
                            t1 := t0
                            t1 += 1
                            mem64[stack + frame.alanes] = t1
                            a0 = mem64[stack + frame.acur]
                            a1 := s_ctx
                            a2 := t0
                            a3 := t1
                            a4 := s_ind
                            invoke emit_expr
                        end
                        a0 = mem64[stack + frame.acur]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.next]
                        mem64[stack + frame.acur] = a0
                        // P1: emit fmin(v1, imm) / fmax(v1, imm) when float literal arg1!
                        t1 = mem64[stack + frame.v2]
                        if t1 >=u SH_INTR_MIN then
                            t0:32 = mem32[s_np + defs.AstNode.type_id]
                            if t0 == defs.TY_ID_F32 then
                                a0 = mem64[stack + frame.acur]
                                invoke try_const_imm
                                if r0 == 2 then
                                    mem64[stack + frame.pcur] = r1
                                    a0 := s_ind
                                    invoke out_indent
                                    a0 := s_dst
                                    invoke out_vreg
                                    addr.near @a0, s_eq_sp
                                    invoke sys.out_cstr
                                    t1 = mem64[stack + frame.v2]
                                    if t1 == SH_INTR_MIN then
                                        addr.near @a0, s_intr_fmin
                                    else
                                        addr.near @a0, s_intr_fmax
                                    end
                                    invoke sys.out_cstr
                                    a0 = 40 // '('
                                    invoke sys.out_ch
                                    a0 = mem64[stack + frame.v1]
                                    invoke out_vreg
                                    addr.near @a0, s_sh_comma
                                    invoke sys.out_cstr
                                    a0 = mem64[stack + frame.pcur]
                                    invoke sys.out_u64
                                    a0 = 41 // ')'
                                    invoke sys.out_ch
                                    invoke sys.out_nl
                                    goto .ret
                                end
                            end
                        end
                        a0 = mem64[stack + frame.acur]
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            mem64[stack + frame.pcur] = r1
                        else
                            t0 = mem64[stack + frame.alanes]
                            mem64[stack + frame.pcur] = t0
                            t1 := t0
                            t1 += 1
                            mem64[stack + frame.alanes] = t1
                            a0 = mem64[stack + frame.acur]
                            a1 := s_ctx
                            a2 := t0
                            a3 := t1
                            a4 := s_ind
                            invoke emit_expr
                        end
                        a0 := s_ind
                        a0 <<= 32
                        t0:32 = mem32[s_np + defs.AstNode.type_id]
                        t0 <<= 16
                        a0 |= t0
                        t1 = mem64[stack + frame.v2]
                        a0 |= t1
                        a1 := s_dst
                        a2 = mem64[stack + frame.v1]
                        a3 = mem64[stack + frame.pcur]
                        a4 = 0
                        invoke emit_poly_math_lane
                        goto .ret
                    elseif t1 <=u SH_INTR_SELECT then
                        // Ternary scalar math (33..37: clamp, fma, fnma, mix, select) — forward static vregs!
                        // P1: fold scalar clamp(x, 0.0, 1.0) -> fsat(x)!
                        if t1 == SH_INTR_CLAMP then
                            t0:32 = mem32[s_np + defs.AstNode.type_id]
                            if t0 == defs.TY_ID_F32 then
                                a0:32 = mem32[s_np + defs.AstNode.b]
                                invoke parser.node_ptr
                                a0:32 = mem32[r0 + defs.AstNode.next]
                                mem64[stack + frame.pcur] = a0
                                a1 = 0
                                invoke is_float_lit_bits
                                if r0 ~= 0 then
                                    a0 = mem64[stack + frame.pcur]
                                    invoke parser.node_ptr
                                    a0:32 = mem32[r0 + defs.AstNode.next]
                                    movi @a1, 0x3f800000
                                    invoke is_float_lit_bits
                                    if r0 ~= 0 then
                                        a0:32 = mem32[s_np + defs.AstNode.b]
                                        a1 := s_ctx
                                        invoke try_static_vreg
                                        if r0 ~= 0 then
                                            mem64[stack + frame.v1] = r1
                                        else
                                            mem64[stack + frame.v1] = s_tb
                                            a0:32 = mem32[s_np + defs.AstNode.b]
                                            a1 := s_ctx
                                            a2 := s_tb
                                            a3 := s_tb
                                            a3 += 1
                                            a4 := s_ind
                                            invoke emit_expr
                                        end
                                        a0 := s_ind
                                        invoke out_indent
                                        a0 := s_dst
                                        invoke out_vreg
                                        addr.near @a0, s_eq_sp
                                        invoke sys.out_cstr
                                        addr.near @a0, s_intr_fsat
                                        invoke sys.out_cstr
                                        a0 = 40 // '('
                                        invoke sys.out_ch
                                        a0 = mem64[stack + frame.v1]
                                        invoke out_vreg
                                        a0 = 41 // ')'
                                        invoke sys.out_ch
                                        invoke sys.out_nl
                                        goto .ret
                                    end
                                end
                            end
                        end
                        mem64[stack + frame.alanes] = s_tb // next free temp cursor
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            mem64[stack + frame.v1] = r1
                        else
                            t0 = mem64[stack + frame.alanes]
                            mem64[stack + frame.v1] = t0
                            t0 += 1
                            mem64[stack + frame.alanes] = t0
                            a0 = mem64[stack + frame.acur]
                            a1 := s_ctx
                            a2 = mem64[stack + frame.v1]
                            a3 = mem64[stack + frame.alanes]
                            a4 := s_ind
                            invoke emit_expr
                        end
                        a0 = mem64[stack + frame.acur]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.next]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            mem64[stack + frame.pcur] = r1
                        else
                            t0 = mem64[stack + frame.alanes]
                            mem64[stack + frame.pcur] = t0
                            t0 += 1
                            mem64[stack + frame.alanes] = t0
                            a0 = mem64[stack + frame.acur]
                            a1 := s_ctx
                            a2 = mem64[stack + frame.pcur]
                            a3 = mem64[stack + frame.alanes]
                            a4 := s_ind
                            invoke emit_expr
                        end
                        a0 = mem64[stack + frame.acur]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.next]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            mem64[stack + frame.op] = r1
                        else
                            t0 = mem64[stack + frame.alanes]
                            mem64[stack + frame.op] = t0
                            t0 += 1
                            mem64[stack + frame.alanes] = t0
                            a0 = mem64[stack + frame.acur]
                            a1 := s_ctx
                            a2 = mem64[stack + frame.op]
                            a3 = mem64[stack + frame.alanes]
                            a4 := s_ind
                            invoke emit_expr
                        end
                        // C1: pass scratch v_tmp = alanes in bits 48..63 of a0!
                        a0 = mem64[stack + frame.alanes]
                        a0 <<= 48
                        t0 := s_ind
                        t0 <<= 32
                        a0 |= t0
                        t0:32 = mem32[s_np + defs.AstNode.type_id]
                        t0 <<= 16
                        a0 |= t0
                        t1 = mem64[stack + frame.v2]
                        a0 |= t1
                        a1 := s_dst
                        a2 = mem64[stack + frame.v1]
                        a3 = mem64[stack + frame.pcur]
                        a4 = mem64[stack + frame.op]
                        invoke emit_poly_math_lane
                        goto .ret
                    elseif t1 <=u SH_INTR_LENGTH then
                        // dot(a, b) or length(v) -> f32 (P2: forward static vector operands with alias safety!)
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.acur] = a0
                        invoke parser.node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.next]
                        mem64[stack + frame.pcur] = t0
                        a0:32 = mem32[r0 + defs.AstNode.type_id]
                        invoke sh_type_lanes
                        mem64[stack + frame.alanes] = r0
                        mem64[stack + frame.tid] = s_tb // next free temp cursor
                        // Try static forward for a: safe iff s_dst <= vA || s_dst >= vA + L
                        a0 = mem64[stack + frame.acur]
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            if s_dst <=u r1 then
                                mem64[stack + frame.fbody] = r1
                                goto .dot_got_a
                            end
                            t0 := r1
                            t1 = mem64[stack + frame.alanes]
                            t0 += t1
                            if s_dst >=u t0 then
                                mem64[stack + frame.fbody] = r1
                                goto .dot_got_a
                            end
                        end
                        t0 = mem64[stack + frame.tid]
                        mem64[stack + frame.fbody] = t0
                        t1 = mem64[stack + frame.alanes]
                        a3 := t0
                        a3 += t1
                        mem64[stack + frame.tid] = a3
                        a0 = mem64[stack + frame.acur]
                        a1 := s_ctx
                        a2 := t0
                        a4 := s_ind
                        invoke emit_vec_expr
                    .dot_got_a:
                        t0 = mem64[stack + frame.v2]
                        if t0 == SH_INTR_DOT then
                            // Try static forward for b: safe iff s_dst <= vB || s_dst >= vB + L
                            a0 = mem64[stack + frame.pcur]
                            a1 := s_ctx
                            invoke try_static_vreg
                            if r0 ~= 0 then
                                if s_dst <=u r1 then
                                    mem64[stack + frame.v1] = r1
                                    goto .dot_got_b
                                end
                                t0 := r1
                                t1 = mem64[stack + frame.alanes]
                                t0 += t1
                                if s_dst >=u t0 then
                                    mem64[stack + frame.v1] = r1
                                    goto .dot_got_b
                                end
                            end
                            t0 = mem64[stack + frame.tid]
                            mem64[stack + frame.v1] = t0
                            t1 = mem64[stack + frame.alanes]
                            a3 := t0
                            a3 += t1
                            mem64[stack + frame.tid] = a3
                            a0 = mem64[stack + frame.pcur]
                            a1 := s_ctx
                            a2 := t0
                            a4 := s_ind
                            invoke emit_vec_expr
                        else
                            t0 = mem64[stack + frame.fbody]
                            mem64[stack + frame.v1] = t0
                        end
                    .dot_got_b:
                        // s_dst = fmul(a[0], b[0])
                        movi @a0, defs.OP_MUL | (defs.TY_ID_F32 << 16)
                        a1 := s_dst
                        a2 = mem64[stack + frame.fbody]
                        a3 = mem64[stack + frame.v1]
                        a4 := s_ind
                        invoke emit_scalar_binop_regs
                        t0 = 1
                        mem64[stack + frame.op] = t0
                        .dot_lp:
                        t0 = mem64[stack + frame.op]
                        t1 = mem64[stack + frame.alanes]
                        if t0 >=u t1 then
                            goto .dot_done
                        end
                        a0 := s_ind
                        a0 <<= 32
                        movi @t1, SH_INTR_FMA | (defs.TY_ID_F32 << 16)
                        a0 |= t1
                        a1 := s_dst
                        a2 = mem64[stack + frame.fbody]
                        a2 += t0
                        a3 = mem64[stack + frame.v1]
                        a3 += t0
                        a4 := s_dst
                        invoke emit_poly_math_lane
                        t0 = mem64[stack + frame.op]
                        t0 += 1
                        mem64[stack + frame.op] = t0
                        goto .dot_lp
                        .dot_done:
                        t0 = mem64[stack + frame.v2]
                        if t0 == SH_INTR_LENGTH then
                            a0 := s_ind
                            a0 <<= 32
                            movi @t1, SH_INTR_FSQRT | (defs.TY_ID_F32 << 16)
                            a0 |= t1
                            a1 := s_dst
                            a2 := s_dst
                            a3 = 0
                            a4 = 0
                            invoke emit_poly_math_lane
                        end
                        goto .ret
                    elseif t1 == SH_INTR_LOAD_SH32 then
                        // load_shared32(byte_off) — P5: forward static arg!
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            mem64[stack + frame.v1] = r1
                        else
                            mem64[stack + frame.v1] = s_tb
                            a0:32 = mem32[s_np + defs.AstNode.b]
                            a1 := s_ctx
                            a2 := s_tb
                            a3 := s_tb
                            a3 += 1
                            a4 := s_ind
                            invoke emit_expr
                        end
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        addr.near @a0, s_ldsh32_sp
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.v1]
                        invoke out_vreg
                        a0 = 93 // ']'
                        invoke sys.out_ch
                        invoke sys.out_nl
                        goto .ret
                    elseif t1 == SH_INTR_LOAD32_BDA then
                        goto .emit_ld_bda
                    elseif t1 == SH_INTR_LOAD16_BDA then
                    .emit_ld_bda:
                        mem64[stack + frame.alanes] = s_tb
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            mem64[stack + frame.v1] = r1
                        else
                            t0 = mem64[stack + frame.alanes]
                            mem64[stack + frame.v1] = t0
                            t1 := t0
                            t1 += 1
                            mem64[stack + frame.alanes] = t1
                            a0 = mem64[stack + frame.acur]
                            a1 := s_ctx
                            a2 := t0
                            a3 := t1
                            a4 := s_ind
                            invoke emit_expr
                        end
                        a0 = mem64[stack + frame.acur]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.next]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            mem64[stack + frame.pcur] = r1
                        else
                            t0 = mem64[stack + frame.alanes]
                            mem64[stack + frame.pcur] = t0
                            t1 := t0
                            t1 += 1
                            mem64[stack + frame.alanes] = t1
                            a0 = mem64[stack + frame.acur]
                            a1 := s_ctx
                            a2 := t0
                            a3 := t1
                            a4 := s_ind
                            invoke emit_expr
                        end
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        t0 = mem64[stack + frame.v2]
                        if t0 == SH_INTR_LOAD16_BDA then
                            addr.near @a0, s_ld16b_sp
                        else
                            addr.near @a0, s_ldbda_sp
                        end
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.v1]
                        invoke out_vreg
                        addr.near @a0, s_sh_comma
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.pcur]
                        invoke out_vreg
                        addr.near @a0, s_sh_comma
                        invoke sys.out_cstr
                        a0 = mem64[s_np + defs.AstNode.val]
                        invoke sys.out_u64
                        invoke sys.out_nl
                        goto .ret
                    elseif t1 == SH_INTR_LOAD16 then
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.pcur] = a0
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.next]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        invoke try_static_vreg
                        if r0 ~= 0 then
                            mem64[stack + frame.v1] = r1
                        else
                            mem64[stack + frame.v1] = s_tb
                            a0 = mem64[stack + frame.acur]
                            a1 := s_ctx
                            a2 := s_tb
                            a3 := s_tb
                            a3 += 1
                            a4 := s_ind
                            invoke emit_expr
                        end
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        addr.near @a0, s_ld16_sp
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.pcur]
                        invoke parser.node_ptr
                        a1 = mem64[r0 + defs.AstNode.len]
                        a0 = mem64[r0 + defs.AstNode.ptr]
                        invoke sys.out_bytes
                        a0 = 91
                        invoke sys.out_ch
                        a0 = mem64[stack + frame.v1]
                        invoke out_vreg
                        a0 = 93
                        invoke sys.out_ch
                        invoke sys.out_nl
                        goto .ret
                    elseif t1 >=u SH_INTR_ATOM_ADD32 then
                        // atomic_add32 / atomic_add_f32 / atomic_cas32(buf, idx, val_or_cmp [, val])
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.pcur] = a0 // buf arg node
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.next]
                        mem64[stack + frame.acur] = a0 // idx arg node
                        a1 := s_ctx
                        a2 := s_tb
                        a3 := s_tb
                        a3 += 1
                        a4 := s_ind
                        invoke emit_expr
                        // s_tb = s_tb << 2 (word index -> byte offset)
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_tb
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        a0 := s_tb
                        invoke out_vreg
                        addr.near @a0, s_shl2_nl
                        invoke sys.out_cstr
                        // Arg 2 -> s_tb + 1
                        a0 = mem64[stack + frame.acur]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.next]
                        mem64[stack + frame.acur] = a0
                        a1 := s_ctx
                        a2 := s_tb
                        a2 += 1
                        a3 := s_tb
                        a3 += 2
                        a4 := s_ind
                        invoke emit_expr
                        t0 = mem64[stack + frame.v2]
                        if t0 == SH_INTR_ATOM_CAS32 then
                            a0 = mem64[stack + frame.acur]
                            invoke parser.node_ptr
                            a0:32 = mem32[r0 + defs.AstNode.next]
                            a1 := s_ctx
                            a2 := s_tb
                            a2 += 2
                            a3 := s_tb
                            a3 += 3
                            a4 := s_ind
                            invoke emit_expr
                        end
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_dst
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        t0 = mem64[stack + frame.v2]
                        if t0 == SH_INTR_ATOM_ADD32 then
                            addr.near @a0, s_aadd32_sp
                        elseif t0 == SH_INTR_ATOM_ADDF32 then
                            addr.near @a0, s_aaddf_sp
                        else
                            addr.near @a0, s_acas32_sp
                        end
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.pcur]
                        invoke parser.node_ptr
                        a1 = mem64[r0 + defs.AstNode.len]
                        a0 = mem64[r0 + defs.AstNode.ptr]
                        invoke sys.out_bytes
                        a0 = 91 // '['
                        invoke sys.out_ch
                        a0 := s_tb
                        invoke out_vreg
                        addr.near @a0, s_rb_comma
                        invoke sys.out_cstr
                        a0 := s_tb
                        a0 += 1
                        invoke out_vreg
                        t0 = mem64[stack + frame.v2]
                        if t0 == SH_INTR_ATOM_CAS32 then
                            addr.near @a0, s_sh_comma
                            invoke sys.out_cstr
                            a0 := s_tb
                            a0 += 2
                            invoke out_vreg
                        end
                        invoke sys.out_nl
                        goto .ret
                    else
                        goto .ret
                    end
                end
                a0:32 = mem32[s_np + defs.AstNode.d]
                invoke sema.sym_ptr
                a0:32 = mem32[r0 + defs.Sym.node_id]
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.a]
                mem64[stack + frame.pcur] = t0
                t0 = mem64[s_np + defs.AstNode.val]
                mem64[stack + frame.fbody] = t0
                t0:32 = mem32[s_np + defs.AstNode.b]
                mem64[stack + frame.acur] = t0

                // Save inline context state (including inl_frame_base for C11!)
                t0 = mem64[s_ctx + ShEmitCtx.inl_cnt]
                mem64[stack + frame.saved_cnt] = t0
                t0 = mem64[s_ctx + ShEmitCtx.inl_frame_base]
                mem64[stack + frame.saved_fb] = t0
                t0 = mem64[s_ctx + ShEmitCtx.in_inline]
                mem64[stack + frame.saved_in] = t0
                t0 = mem64[s_ctx + ShEmitCtx.inl_ret_vreg]
                mem64[stack + frame.saved_ret] = t0
                t0 = mem64[s_ctx + ShEmitCtx.inl_tbase]
                mem64[stack + frame.saved_itb] = t0
                t0 = mem64[s_ctx + ShEmitCtx.inl_ret_done]
                mem64[stack + frame.saved_rd] = t0
                t0 = mem64[s_ctx + ShEmitCtx.inl_ret_lanes]
                mem64[stack + frame.saved_rl] = t0

                // Pass 1: evaluate each arg in caller's inline frame into consecutive vregs starting at s_tb
                t0 = mem64[stack + frame.pcur]
                mem64[stack + frame.op] = t0 // save head of param list
                mem64[stack + frame.v1] = s_tb
            .inl_arg_loop:
                t0 = mem64[stack + frame.acur]
                if t0 == 0 then
                    goto .inl_bind_init
                end
                a0 = mem64[stack + frame.pcur]
                invoke parser.node_ptr
                a0:32 = mem32[r0 + defs.AstNode.type_id]
                invoke sh_type_lanes
                if r0 == 0 then
                    r0 = 1
                end
                mem64[stack + frame.alanes] = r0
                t0 := r0
                a0 = mem64[stack + frame.acur]
                a1 := s_ctx
                a2 = mem64[stack + frame.v1]
                a3 := a2
                a3 += t0
                a4 := s_ind
                if t0 >u 1 then
                    invoke emit_vec_expr
                else
                    invoke emit_expr
                end
                t0 = mem64[stack + frame.v1]
                t1 = mem64[stack + frame.alanes]
                t0 += t1
                mem64[stack + frame.v1] = t0
                a0 = mem64[stack + frame.pcur]
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.next]
                mem64[stack + frame.pcur] = t0
                a0 = mem64[stack + frame.acur]
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.next]
                mem64[stack + frame.acur] = t0
                goto .inl_arg_loop

                // Pass 2: push param bindings via uncapped push_inline_bind (C7/C11)
            .inl_bind_init:
                t0 = mem64[stack + frame.op]
                mem64[stack + frame.pcur] = t0
                mem64[stack + frame.v2] = s_tb
            .inl_bind_lp:
                t0 = mem64[stack + frame.pcur]
                if t0 == 0 then
                    goto .inl_arg_done
                end
                a0 := t0
                invoke parser.node_ptr
                mem64[stack + frame.acur] = r0 // param node ptr
                a0:32 = mem32[r0 + defs.AstNode.type_id]
                invoke sh_type_lanes
                if r0 == 0 then
                    r0 = 1
                end
                mem64[stack + frame.alanes] = r0
                t1 = mem64[stack + frame.acur]
                a0 := s_ctx
                a1 = mem64[t1 + defs.AstNode.ptr]
                a2 = mem64[t1 + defs.AstNode.len]
                a3 = mem64[stack + frame.v2]
                a4:32 = mem32[t1 + defs.AstNode.type_id]
                invoke push_inline_bind
                t0 = mem64[stack + frame.v2]
                t1 = mem64[stack + frame.alanes]
                t0 += t1
                mem64[stack + frame.v2] = t0
                t1 = mem64[stack + frame.acur]
                t0:32 = mem32[t1 + defs.AstNode.next]
                mem64[stack + frame.pcur] = t0
                goto .inl_bind_lp

            .inl_arg_done:
                // Check if helper needs early-return guard vregs (v_done, v_zero)
                a0 = mem64[stack + frame.fbody]
                a1 = 0
                invoke block_has_early_ret
                if r0 ~= 0 then
                    t0 = mem64[stack + frame.v1]
                    mem64[s_ctx + ShEmitCtx.inl_ret_done] = t0
                    a0 := s_ind
                    invoke out_indent
                    a0 = mem64[stack + frame.v1]
                    invoke out_vreg
                    addr.near @a0, s_eq_sp
                    invoke sys.out_cstr
                    addr.near @a0, s_zero_nl
                    invoke sys.out_cstr
                    a0 := s_ind
                    invoke out_indent
                    a0 = mem64[stack + frame.v1]
                    a0 += 1
                    invoke out_vreg
                    addr.near @a0, s_eq_sp
                    invoke sys.out_cstr
                    addr.near @a0, s_zero_nl
                    invoke sys.out_cstr
                    t0 = mem64[stack + frame.v1]
                    t0 += 2
                    mem64[stack + frame.v1] = t0
                else
                    t0 = 0
                    mem64[s_ctx + ShEmitCtx.inl_ret_done] = t0
                end
                t0 = 1
                mem64[s_ctx + ShEmitCtx.in_inline] = t0
                t0 = mem64[stack + frame.saved_cnt]
                mem64[s_ctx + ShEmitCtx.inl_frame_base] = t0
                mem64[s_ctx + ShEmitCtx.inl_ret_vreg] = s_dst
                t0 = 1
                mem64[s_ctx + ShEmitCtx.inl_ret_lanes] = t0
                t0 = mem64[stack + frame.v1]
                mem64[s_ctx + ShEmitCtx.inl_tbase] = t0

                a0 = mem64[stack + frame.fbody]
                a1 := s_ctx
                a2 = mem64[stack + frame.v1]
                a3 := s_ind
                invoke emit_block

                // Restore inline context state
                t0 = mem64[stack + frame.saved_cnt]
                mem64[s_ctx + ShEmitCtx.inl_cnt] = t0
                t0 = mem64[stack + frame.saved_fb]
                mem64[s_ctx + ShEmitCtx.inl_frame_base] = t0
                t0 = mem64[stack + frame.saved_in]
                mem64[s_ctx + ShEmitCtx.in_inline] = t0
                t0 = mem64[stack + frame.saved_ret]
                mem64[s_ctx + ShEmitCtx.inl_ret_vreg] = t0
                t0 = mem64[stack + frame.saved_itb]
                mem64[s_ctx + ShEmitCtx.inl_tbase] = t0
                t0 = mem64[stack + frame.saved_rd]
                mem64[s_ctx + ShEmitCtx.inl_ret_done] = t0
                t0 = mem64[stack + frame.saved_rl]
                mem64[s_ctx + ShEmitCtx.inl_ret_lanes] = t0
                goto .ret
            end

        .ret:
        end
        ret
    end

// emit_stmt(nid: arg0, ctx: arg1, tbase: arg2, indent: arg3)
emit_stmt:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_np @ abi.s0, s_ctx @ abi.s1, s_tb @ abi.s2, s_ind @ abi.s3, s_tmp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(v1: u64, v2: u64, vl_is_loc: u64, vr_is_loc: u64, cond_p: u64, tid: u64, op: u64, body_tb: u64, ety: u64, rlanes: u64, lmap: u8[8]), align 16
            if a0 == 0 then
                goto .ret
            end
            s_ctx := a1
            s_tb := a2
            // Inside inlined helpers, always allocate temps above ctx.inl_tbase so inline locals are never clobbered!
            t0 = mem64[s_ctx + ShEmitCtx.in_inline]
            if t0 ~= 0 then
                t1 = mem64[s_ctx + ShEmitCtx.inl_tbase]
                if t1 >u s_tb then
                    s_tb := t1
                end
            end
            s_ind := a3
            invoke parser.node_ptr
            s_np := r0
            t0:32 = mem32[s_np + defs.AstNode.kind]

            // local <name> = <expr>
            if t0 == defs.NK_LOCAL then
                t1 = mem64[s_ctx + ShEmitCtx.in_inline]
                if t1 ~= 0 then
                    // Allocate inline local vreg(s) from ctx.inl_tbase and push binding
                    a0:32 = mem32[s_np + defs.AstNode.type_id]
                    invoke sh_type_lanes
                    if r0 == 0 then
                        r0 = 1
                    end
                    mem64[stack + frame.v2] = r0
                    t0 = mem64[s_ctx + ShEmitCtx.inl_tbase]
                    mem64[stack + frame.v1] = t0
                    t1 := t0
                    t1 += r0
                    mem64[s_ctx + ShEmitCtx.inl_tbase] = t1
                    a0 := s_ctx
                    a1 = mem64[s_np + defs.AstNode.ptr]
                    a2 = mem64[s_np + defs.AstNode.len]
                    a3 = mem64[stack + frame.v1]
                    a4:32 = mem32[s_np + defs.AstNode.type_id]
                    invoke push_inline_bind
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    if a0 ~= 0 then
                        a1 := s_ctx
                        a2 = mem64[stack + frame.v1]
                        a3 = mem64[s_ctx + ShEmitCtx.inl_tbase]
                        a4 := s_ind
                        t0 = mem64[stack + frame.v2]
                        if t0 >u 1 then
                            invoke emit_vec_expr
                        else
                            invoke emit_expr
                        end
                    end
                    goto .ret
                end
                a0:32 = mem32[s_np + defs.AstNode.d]
                invoke sema.sym_ptr
                t0:32 = mem32[r0 + defs.Sym.slot]
                mem64[stack + frame.v1] = t0
                a0:32 = mem32[r0 + defs.Sym.type_id]
                invoke sh_type_lanes
                mem64[stack + frame.v2] = r0
                a0:32 = mem32[s_np + defs.AstNode.b]
                if a0 ~= 0 then
                    a1 := s_ctx
                    a2 = mem64[stack + frame.v1]
                    a3 := s_tb
                    a4 := s_ind
                    t0 = mem64[stack + frame.v2]
                    if t0 >u 1 then
                        invoke emit_vec_expr
                    else
                        invoke emit_expr
                    end
                end
                goto .ret
            end

            // return <expr> (inside inlined helper; sets v_done = 1 if early-ret guard active)
            if t0 == defs.NK_RETURN then
                a0:32 = mem32[s_np + defs.AstNode.a]
                if a0 ~= 0 then
                    a1 := s_ctx
                    a2 = mem64[s_ctx + ShEmitCtx.inl_ret_vreg]
                    a3 = mem64[s_ctx + ShEmitCtx.inl_tbase]
                    a4 := s_ind
                    t0 = mem64[s_ctx + ShEmitCtx.inl_ret_lanes]
                    if t0 >u 1 then
                        invoke emit_vec_expr
                    else
                        invoke emit_expr
                    end
                end
                t0 = mem64[s_ctx + ShEmitCtx.inl_ret_done]
                if t0 ~= 0 then
                    a0 := s_ind
                    invoke out_indent
                    a0 = mem64[s_ctx + ShEmitCtx.inl_ret_done]
                    invoke out_vreg
                    addr.near @a0, s_eq_sp
                    invoke sys.out_cstr
                    addr.near @a0, s_one_nl
                    invoke sys.out_cstr
                end
                goto .ret
            end

            // Assignment: buf[idx] = val  |  field/swizzle =/op= expr  |  local =/op= expr
            if t0 == defs.NK_ASSIGN then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                s_tmp := r0
                t1:32 = mem32[s_tmp + defs.AstNode.kind]

                // Field / swizzle assignment: link.uv = ..., clip.x = ..., p.yx = ..., v.xy += ...
                if t1 == defs.NK_FIELD then
                    // Resolve base vreg slot (supports inline locals & regular locals/outputs)
                    a0:32 = mem32[s_tmp + defs.AstNode.a]
                    invoke parser.node_ptr
                    mem64[stack + frame.cond_p] = r0
                    t0 = mem64[s_ctx + ShEmitCtx.in_inline]
                    if t0 ~= 0 then
                        a0 := s_ctx
                        t1 = mem64[stack + frame.cond_p]
                        a1 = mem64[t1 + defs.AstNode.ptr]
                        a2 = mem64[t1 + defs.AstNode.len]
                        invoke lookup_inline
                        if r0 ~= 0 then
                            mem64[stack + frame.v1] = r1
                            goto .fld_got_base
                        end
                    end
                    t1 = mem64[stack + frame.cond_p]
                    a0:32 = mem32[t1 + defs.AstNode.d]
                    invoke sema.sym_ptr
                    t0:32 = mem32[r0 + defs.Sym.slot]
                    mem64[stack + frame.v1] = t0
                .fld_got_base:
                    t0:32 = mem32[s_tmp + defs.AstNode.type_id]
                    mem64[stack + frame.tid] = t0
                    a0 := t0
                    invoke sh_vec_elem_type
                    if r0 == 0 then
                        r0 = mem64[stack + frame.tid]
                    end
                    mem64[stack + frame.ety] = r0
                    a0 = mem64[stack + frame.tid]
                    invoke sh_type_lanes
                    if r0 == 0 then
                        r0 = 1
                    end
                    mem64[stack + frame.v2] = r0 // LHS lanes (1..4)

                    // C2: For struct fields (op == 3), compute base_vreg + field_word_off + i directly (NO lmap write — avoids overflow on >8-lane structs!).
                    // Keep lmap strictly for swizzles (op == 2, guaranteed <= 4 lanes).
                    t1:32 = mem32[s_tmp + defs.AstNode.op]
                    mem64[stack + frame.cond_p] = t1 // save op (2 = swizzle, 3 = struct field)
                    if t1 == 3 then
                        a3 = mem64[s_tmp + defs.AstNode.val]
                        mem64[stack + frame.vr_is_loc] = a3 // field_word_off
                    else
                        addr_stack @a2, frame.lmap
                        a3 = mem64[s_tmp + defs.AstNode.val]
                        t0 = 0
                        while t0 <u r0 do
                            t1 := a3
                            t1 &= 15
                            mem8[a2 + t0] = t1:32
                            a3 >>= 4
                            t0 += 1
                        end
                    end

                    // Determine RHS lane count & evaluate RHS into s_tb..s_tb+rlanes-1 (alias-safe!)
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    invoke parser.node_ptr
                    a0:32 = mem32[r0 + defs.AstNode.type_id]
                    invoke sh_type_lanes
                    if r0 == 0 then
                        r0 = 1
                    end
                    mem64[stack + frame.rlanes] = r0
                    t0 := r0
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    a1 := s_ctx
                    a2 := s_tb
                    a3 := s_tb
                    a3 += t0
                    a4 := s_ind
                    if t0 >u 1 then
                        invoke emit_vec_expr
                    else
                        invoke emit_expr
                    end

                    // Apply = or compound op to each lane
                    t1:32 = mem32[s_np + defs.AstNode.op]
                    mem64[stack + frame.op] = t1
                    s_tmp = 0
                    .fld_wr_lp:
                    t0 = mem64[stack + frame.v2]
                    if s_tmp >=u t0 then
                        goto .ret
                    end
                    t0 = mem64[stack + frame.cond_p]
                    if t0 == 3 then
                        t0 = mem64[stack + frame.vr_is_loc]
                        t0 += s_tmp
                    else
                        addr_stack @a0, frame.lmap
                        t0:32 = mem8[a0 + s_tmp]
                    end
                    t1 = mem64[stack + frame.v1]
                    t1 += t0 // dst_lane_vreg
                    mem64[stack + frame.body_tb] = t1
                    a3 := s_tb
                    t0 = mem64[stack + frame.rlanes]
                    if t0 >u 1 then
                        a3 += s_tmp
                    end
                    mem64[stack + frame.vl_is_loc] = a3 // rhs_lane_vreg
                    t0 = mem64[stack + frame.op]
                    if t0 == defs.TK_EQ then
                        if t1 ~= a3 then
                            a0 := s_ind
                            invoke out_indent
                            a0 = mem64[stack + frame.body_tb]
                            invoke out_vreg
                            addr.near @a0, s_eq_sp
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.vl_is_loc]
                            invoke out_vreg
                            invoke sys.out_nl
                        end
                    else
                        a0 := t0
                        invoke tk_asg_to_op
                        a2 := s_tb
                        t0 = mem64[stack + frame.rlanes]
                        a2 += t0 // scratch vreg for OP_DIV
                        a2 <<= 32
                        t1 = mem64[stack + frame.ety]
                        t1 <<= 16
                        a2 |= t1
                        a0 := r0
                        a0 |= a2
                        a1 = mem64[stack + frame.body_tb]
                        a2 := a1
                        a3 = mem64[stack + frame.vl_is_loc]
                        a4 := s_ind
                        invoke emit_scalar_binop_regs
                    end
                    s_tmp += 1
                    goto .fld_wr_lp
                end

                // Buffer store: buf[idx] = val (supports scalar & multi-lane vector buffers!)
                if t1 == defs.NK_INDEX then
                    a0:32 = mem32[s_tmp + defs.AstNode.a]
                    invoke parser.node_ptr
                    a0:32 = mem32[r0 + defs.AstNode.d]
                    invoke sema.sym_ptr
                    a0:32 = mem32[r0 + defs.Sym.type_id]
                    invoke sh_type_lanes
                    if r0 == 0 then
                        r0 = 1
                    end
                    mem64[stack + frame.rlanes] = r0

                    // Evaluate idx -> s_tb, compute byte offset = idx * (rlanes * 4)
                    a0:32 = mem32[s_tmp + defs.AstNode.b]
                    a1 := s_ctx
                    a2 := s_tb
                    a3 := s_tb
                    a3 += 1
                    a4 := s_ind
                    invoke emit_expr
                    a0 := s_tb
                    a1 = mem64[stack + frame.rlanes]
                    a1 <<= 2
                    a2 = 0
                    a3 := s_tb
                    a3 += 1
                    a4 := s_ind
                    invoke emit_buf_stride_off

                    // Evaluate val -> s_tb + 1 .. s_tb + rlanes
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    a1 := s_ctx
                    a2 := s_tb
                    a2 += 1
                    a3 := a2
                    t0 = mem64[stack + frame.rlanes]
                    a3 += t0
                    a4 := s_ind
                    if t0 >u 1 then
                        invoke emit_vec_expr
                    else
                        invoke emit_expr
                    end

                    t0 = 0
                    mem64[stack + frame.v2] = t0
                    .bst_lp:
                    t0 = mem64[stack + frame.v2]
                    t1 = mem64[stack + frame.rlanes]
                    if t0 >=u t1 then
                        goto .ret
                    end
                    if t0 >u 0 then
                        a0 := s_ind
                        invoke out_indent
                        a0 := s_tb
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        a0 := s_tb
                        invoke out_vreg
                        addr.near @a0, s_sp_plus_sp
                        invoke sys.out_cstr
                        a0 = 4
                        invoke sys.out_u64
                        invoke sys.out_nl
                    end
                    a0 := s_ind
                    invoke out_indent
                    addr.near @a0, s_store32
                    invoke sys.out_cstr
                    a0:32 = mem32[s_tmp + defs.AstNode.a]
                    invoke parser.node_ptr
                    a1 = mem64[r0 + defs.AstNode.len]
                    a0 = mem64[r0 + defs.AstNode.ptr]
                    invoke sys.out_bytes
                    a0 = 91 // '['
                    invoke sys.out_ch
                    a0 := s_tb
                    invoke out_vreg
                    addr.near @a0, s_rb_comma
                    invoke sys.out_cstr
                    a0 := s_tb
                    a0 += 1
                    t0 = mem64[stack + frame.v2]
                    a0 += t0
                    invoke out_vreg
                    invoke sys.out_nl
                    t0 = mem64[stack + frame.v2]
                    t0 += 1
                    mem64[stack + frame.v2] = t0
                    goto .bst_lp
                end

                // Local assignment
                t1 = mem64[s_ctx + ShEmitCtx.in_inline]
                if t1 ~= 0 then
                    a0 := s_ctx
                    a1 = mem64[s_tmp + defs.AstNode.ptr]
                    a2 = mem64[s_tmp + defs.AstNode.len]
                    invoke lookup_inline
                    if r0 ~= 0 then
                        mem64[stack + frame.v1] = r1
                        goto .asg_got_vreg
                    end
                end
                a0:32 = mem32[s_tmp + defs.AstNode.d]
                invoke sema.sym_ptr
                t0:32 = mem32[r0 + defs.Sym.slot]
                mem64[stack + frame.v1] = t0
            .asg_got_vreg:
                t0:32 = mem32[s_tmp + defs.AstNode.type_id]
                mem64[stack + frame.tid] = t0
                t1:32 = mem32[s_np + defs.AstNode.op]
                mem64[stack + frame.op] = t1

                if t1 == defs.TK_EQ then
                    a0 = mem64[stack + frame.tid]
                    invoke sh_type_lanes
                    mem64[stack + frame.v2] = r0
                    t0 := r0
                    if t0 >u 1 then
                        // Alias-safe vector assignment: evaluate RHS into s_tb..s_tb+lanes-1 first, then copy to dst
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        a1 := s_ctx
                        a2 := s_tb
                        a3 := s_tb
                        a3 += t0
                        a4 := s_ind
                        invoke emit_vec_expr
                        s_tmp = 0
                        .asg_vec_cp:
                        t0 = mem64[stack + frame.v2]
                        if s_tmp >=u t0 then
                            goto .ret
                        end
                        a0 := s_ind
                        invoke out_indent
                        a0 = mem64[stack + frame.v1]
                        a0 += s_tmp
                        invoke out_vreg
                        addr.near @a0, s_eq_sp
                        invoke sys.out_cstr
                        a0 := s_tb
                        a0 += s_tmp
                        invoke out_vreg
                        invoke sys.out_nl
                        s_tmp += 1
                        goto .asg_vec_cp
                    else
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        a1 := s_ctx
                        a2 = mem64[stack + frame.v1]
                        a3 := s_tb
                        a4 := s_ind
                        invoke emit_expr
                    end
                    goto .ret
                end

                // H3: Compound shift <<= / >>= (loops over all 0..lanes-1 and checks element type for shr_s32!)
                if t1 == defs.TK_SHL_EQ then
                    goto .asg_sh_emit
                end
                if t1 == defs.TK_SHR_EQ then
                .asg_sh_emit:
                    a0 = mem64[stack + frame.tid]
                    invoke sh_type_lanes
                    if r0 == 0 then
                        r0 = 1
                    end
                    mem64[stack + frame.v2] = r0
                    a0 = mem64[stack + frame.tid]
                    invoke sh_vec_elem_type
                    if r0 == 0 then
                        r0 = mem64[stack + frame.tid]
                    end
                    mem64[stack + frame.ety] = r0
                    s_tmp = 0
                    .asg_sh_lp:
                    t0 = mem64[stack + frame.v2]
                    if s_tmp >=u t0 then
                        goto .ret
                    end
                    a0 := s_ind
                    invoke out_indent
                    a0 = mem64[stack + frame.v1]
                    a0 += s_tmp
                    invoke out_vreg
                    addr.near @a0, s_eq_sp
                    invoke sys.out_cstr
                    t1 = mem64[stack + frame.op]
                    if t1 == defs.TK_SHR_EQ then
                        t0 = mem64[stack + frame.ety]
                        if t0 == defs.TY_ID_I32 then
                            addr.near @a0, s_intr_shrs
                            invoke sys.out_cstr
                            a0 = 40 // '('
                            invoke sys.out_ch
                            a0 = mem64[stack + frame.v1]
                            a0 += s_tmp
                            invoke out_vreg
                            addr.near @a0, s_sh_comma
                            invoke sys.out_cstr
                            a0 = mem64[s_np + defs.AstNode.val]
                            invoke sys.out_u64
                            a0 = 41 // ')'
                            invoke sys.out_ch
                            invoke sys.out_nl
                            goto .asg_sh_nx
                        end
                    end
                    a0 = mem64[stack + frame.v1]
                    a0 += s_tmp
                    invoke out_vreg
                    t1 = mem64[stack + frame.op]
                    if t1 == defs.TK_SHL_EQ then
                        addr.near @a0, s_sp_shl_sp
                    else
                        addr.near @a0, s_sp_shr_sp
                    end
                    invoke sys.out_cstr
                    a0 = mem64[s_np + defs.AstNode.val]
                    invoke sys.out_u64
                    invoke sys.out_nl
                    .asg_sh_nx:
                    s_tmp += 1
                    goto .asg_sh_lp
                end

                // Other compound ops (+=, -=, *=, /=, &=, |=, ^=) — supports scalars, vectors, and vector op= scalar broadcast!
                a0 = mem64[stack + frame.tid]
                invoke sh_type_lanes
                if r0 == 0 then
                    r0 = 1
                end
                mem64[stack + frame.v2] = r0 // LHS lanes
                a0 = mem64[stack + frame.tid]
                invoke sh_vec_elem_type
                if r0 == 0 then
                    r0 = mem64[stack + frame.tid]
                end
                mem64[stack + frame.ety] = r0

                a0:32 = mem32[s_np + defs.AstNode.b]
                invoke parser.node_ptr
                a0:32 = mem32[r0 + defs.AstNode.type_id]
                invoke sh_type_lanes
                if r0 == 0 then
                    r0 = 1
                end
                mem64[stack + frame.rlanes] = r0
                t0 := r0

                a0:32 = mem32[s_np + defs.AstNode.b]
                a1 := s_ctx
                a2 := s_tb
                a3 := s_tb
                a3 += t0
                a4 := s_ind
                if t0 >u 1 then
                    invoke emit_vec_expr
                else
                    invoke emit_expr
                end

                // P3: Hoist single frcp(s_tb) for vector /= scalar broadcast (acc /= s)!
                t0 = mem64[stack + frame.op]
                if t0 == defs.TK_SLASH_EQ then
                    t0 = mem64[stack + frame.rlanes]
                    if t0 == 1 then
                        t1 = mem64[stack + frame.v2]
                        if t1 >u 1 then
                            a0 := s_ind
                            invoke out_indent
                            a0 := s_tb
                            invoke out_vreg
                            addr.near @a0, s_eq_sp
                            invoke sys.out_cstr
                            addr.near @a0, s_frcp
                            invoke sys.out_cstr
                            a0 := s_tb
                            invoke out_vreg
                            a0 = 41 // ')'
                            invoke sys.out_ch
                            invoke sys.out_nl
                            t0 = defs.TK_STAR_EQ
                            mem64[stack + frame.op] = t0
                        end
                    end
                end

                s_tmp = 0
                .asg_cmp_lp:
                t0 = mem64[stack + frame.v2]
                if s_tmp >=u t0 then
                    goto .ret
                end
                a0 = mem64[stack + frame.op]
                invoke tk_asg_to_op
                a2 := s_tb
                t0 = mem64[stack + frame.rlanes]
                a2 += t0 // scratch vreg for OP_DIV
                a2 <<= 32
                t1 = mem64[stack + frame.ety]
                t1 <<= 16
                a2 |= t1
                a0 := r0
                a0 |= a2
                a1 = mem64[stack + frame.v1]
                a1 += s_tmp
                a2 := a1
                a3 := s_tb
                t0 = mem64[stack + frame.rlanes]
                if t0 >u 1 then
                    a3 += s_tmp
                end
                a4 := s_ind
                invoke emit_scalar_binop_regs
                s_tmp += 1
                goto .asg_cmp_lp
            end

            // if <bool_expr> then ... [else ...] end
            if t0 == defs.NK_IF then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                mem64[stack + frame.cond_p] = r0
                mem64[stack + frame.body_tb] = s_tb

                // Fast path: direct comparison a <cmp> b (0 extra ops!)
                t0:32 = mem32[r0 + defs.AstNode.kind]
                if t0 == defs.NK_BINARY then
                    t1:32 = mem32[r0 + defs.AstNode.op]
                    if t1 >=u defs.OP_EQ then
                        if t1 <=u defs.OP_GE then
                            a0:32 = mem32[r0 + defs.AstNode.a]
                            a1 := s_ctx
                            invoke try_static_vreg
                            if r0 ~= 0 then
                                mem64[stack + frame.v1] = r1
                            else
                                t0 = mem64[stack + frame.body_tb]
                                mem64[stack + frame.v1] = t0
                                t0 += 1
                                mem64[stack + frame.body_tb] = t0
                                t1 = mem64[stack + frame.cond_p]
                                a0:32 = mem32[t1 + defs.AstNode.a]
                                a1 := s_ctx
                                a2 = mem64[stack + frame.v1]
                                a3 = mem64[stack + frame.body_tb]
                                a4 := s_ind
                                invoke emit_expr
                            end

                            t0 = mem64[stack + frame.cond_p]
                            a0:32 = mem32[t0 + defs.AstNode.b]
                            a1 := s_ctx
                            invoke try_static_vreg
                            if r0 ~= 0 then
                                mem64[stack + frame.v2] = r1
                            else
                                t0 = mem64[stack + frame.body_tb]
                                mem64[stack + frame.v2] = t0
                                t0 += 1
                                mem64[stack + frame.body_tb] = t0
                                t1 = mem64[stack + frame.cond_p]
                                a0:32 = mem32[t1 + defs.AstNode.b]
                                a1 := s_ctx
                                a2 = mem64[stack + frame.v2]
                                a3 = mem64[stack + frame.body_tb]
                                a4 := s_ind
                                invoke emit_expr
                            end

                            a0 := s_ind
                            invoke out_indent
                            addr.near @a0, s_if_sp
                            invoke sys.out_cstr
                            t0 = mem64[stack + frame.cond_p]
                            a0 = mem64[t0 + defs.AstNode.val]
                            invoke out_cf_type
                            a0 = 32 // ' '
                            invoke sys.out_ch
                            a0 = mem64[stack + frame.v1]
                            invoke out_vreg
                            t0 = mem64[stack + frame.cond_p]
                            a0:32 = mem32[t0 + defs.AstNode.op]
                            invoke out_cmp_op
                            a0 = mem64[stack + frame.v2]
                            invoke out_vreg
                            addr.near @a0, s_sp_then
                            invoke sys.out_cstr
                            goto .if_hdr_done
                        end
                    end
                end

                // General bool condition: eval cond -> s_tb, s_tb+1 = 0, if u32 s_tb != s_tb+1 then
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                a2 := s_tb
                a3 := s_tb
                a3 += 1
                a4 := s_ind
                invoke emit_expr
                a0 := s_ind
                invoke out_indent
                a0 := s_tb
                a0 += 1
                invoke out_vreg
                addr.near @a0, s_eq_sp
                invoke sys.out_cstr
                addr.near @a0, s_zero_nl
                invoke sys.out_cstr
                a0 := s_ind
                invoke out_indent
                addr.near @a0, s_if_sp
                invoke sys.out_cstr
                addr.near @a0, s_ty_u32
                invoke sys.out_cstr
                a0 = 32
                invoke sys.out_ch
                a0 := s_tb
                invoke out_vreg
                addr.near @a0, s_cmp_ne
                invoke sys.out_cstr
                a0 := s_tb
                a0 += 1
                invoke out_vreg
                addr.near @a0, s_sp_then
                invoke sys.out_cstr
                .if_hdr_done:

                // Then body
                a0:32 = mem32[s_np + defs.AstNode.b]
                a1 := s_ctx
                a2 := s_tb
                a3 := s_ind
                a3 += 1
                invoke emit_block

                // Optional else / elseif
                a0:32 = mem32[s_np + defs.AstNode.c]
                if a0 ~= 0 then
                    a0 := s_ind
                    invoke out_indent
                    addr.near @a0, s_else_ln
                    invoke sys.out_cstr

                    a0:32 = mem32[s_np + defs.AstNode.c]
                    invoke parser.node_ptr
                    t0:32 = mem32[r0 + defs.AstNode.kind]
                    if t0 == defs.NK_IF then
                        a0:32 = mem32[s_np + defs.AstNode.c]
                        a1 := s_ctx
                        a2 := s_tb
                        a3 := s_ind
                        a3 += 1
                        invoke emit_stmt
                    else
                        a0:32 = mem32[s_np + defs.AstNode.c]
                        a1 := s_ctx
                        a2 := s_tb
                        a3 := s_ind
                        a3 += 1
                        invoke emit_block
                    end
                end

                a0 := s_ind
                invoke out_indent
                addr.near @a0, s_end_ln
                invoke sys.out_cstr
                goto .ret
            end

            // while <bool_expr> do ... end
            if t0 == defs.NK_WHILE then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                mem64[stack + frame.cond_p] = r0

                // C6: When inl_ret_done ~= 0, always use general bool path so v_done == 0 is folded into the while condition!
                t0 = mem64[s_ctx + ShEmitCtx.inl_ret_done]
                if t0 == 0 then
                    t0:32 = mem32[r0 + defs.AstNode.kind]
                    if t0 == defs.NK_BINARY then
                        t1:32 = mem32[r0 + defs.AstNode.op]
                        if t1 >=u defs.OP_EQ then
                            if t1 <=u defs.OP_GE then
                                goto .wh_fast_cmp
                            end
                        end
                    end
                end
                // General bool while: s_tb = cond [& (v_done == v_zero)], s_tb+1 = 0, while u32 s_tb != s_tb+1 do <body>; re-eval end
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                a2 := s_tb
                a3 := s_tb
                a3 += 2
                a4 := s_ind
                invoke emit_expr
                t0 = mem64[s_ctx + ShEmitCtx.inl_ret_done]
                if t0 ~= 0 then
                    a0 := s_ind
                    invoke out_indent
                    a0 := s_tb
                    a0 += 1
                    invoke out_vreg
                    addr.near @a0, s_eq_sp
                    invoke sys.out_cstr
                    addr.near @a0, s_cmp_sp
                    invoke sys.out_cstr
                    addr.near @a0, s_ty_u32
                    invoke sys.out_cstr
                    a0 = 32
                    invoke sys.out_ch
                    a0 = mem64[s_ctx + ShEmitCtx.inl_ret_done]
                    invoke out_vreg
                    addr.near @a0, s_cmp_eq
                    invoke sys.out_cstr
                    a0 = mem64[s_ctx + ShEmitCtx.inl_ret_done]
                    a0 += 1
                    invoke out_vreg
                    invoke sys.out_nl
                    a0 := s_ind
                    invoke out_indent
                    a0 := s_tb
                    invoke out_vreg
                    addr.near @a0, s_eq_sp
                    invoke sys.out_cstr
                    a0 := s_tb
                    invoke out_vreg
                    addr.near @a0, s_sp_and_sp
                    invoke sys.out_cstr
                    a0 := s_tb
                    a0 += 1
                    invoke out_vreg
                    invoke sys.out_nl
                end
                a0 := s_ind
                invoke out_indent
                a0 := s_tb
                a0 += 1
                invoke out_vreg
                addr.near @a0, s_eq_sp
                invoke sys.out_cstr
                addr.near @a0, s_zero_nl
                invoke sys.out_cstr
                a0 := s_ind
                invoke out_indent
                addr.near @a0, s_while_sp
                invoke sys.out_cstr
                addr.near @a0, s_ty_u32
                invoke sys.out_cstr
                a0 = 32
                invoke sys.out_ch
                a0 := s_tb
                invoke out_vreg
                addr.near @a0, s_cmp_ne
                invoke sys.out_cstr
                a0 := s_tb
                a0 += 1
                invoke out_vreg
                addr.near @a0, s_sp_do
                invoke sys.out_cstr
                // C4: advance ctx.inl_tbase across while body
                t0 = mem64[s_ctx + ShEmitCtx.inl_tbase]
                mem64[stack + frame.vl_is_loc] = t0
                t1 := s_tb
                t1 += 2
                if t1 >u t0 then
                    mem64[s_ctx + ShEmitCtx.inl_tbase] = t1
                end
                t0 = mem64[s_ctx + ShEmitCtx.inl_ret_done]
                if t0 ~= 0 then
                    a0 := s_ind
                    a0 += 1
                    invoke out_indent
                    addr.near @a0, s_if_sp
                    invoke sys.out_cstr
                    addr.near @a0, s_ty_u32
                    invoke sys.out_cstr
                    a0 = 32
                    invoke sys.out_ch
                    a0 = mem64[s_ctx + ShEmitCtx.inl_ret_done]
                    invoke out_vreg
                    addr.near @a0, s_cmp_eq
                    invoke sys.out_cstr
                    a0 = mem64[s_ctx + ShEmitCtx.inl_ret_done]
                    a0 += 1
                    invoke out_vreg
                    addr.near @a0, s_sp_then
                    invoke sys.out_cstr
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    a1 := s_ctx
                    a2 := s_tb
                    a2 += 2
                    a3 := s_ind
                    a3 += 2
                    invoke emit_block
                    a0 := s_ind
                    a0 += 1
                    invoke out_indent
                    addr.near @a0, s_end_ln
                    invoke sys.out_cstr
                else
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    a1 := s_ctx
                    a2 := s_tb
                    a2 += 2
                    a3 := s_ind
                    a3 += 1
                    invoke emit_block
                end
                t0 = mem64[stack + frame.vl_is_loc]
                mem64[s_ctx + ShEmitCtx.inl_tbase] = t0
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_ctx
                a2 := s_tb
                a3 := s_tb
                a3 += 2
                a4 := s_ind
                a4 += 1
                invoke emit_expr
                t0 = mem64[s_ctx + ShEmitCtx.inl_ret_done]
                if t0 ~= 0 then
                    a0 := s_ind
                    a0 += 1
                    invoke out_indent
                    a0 := s_tb
                    a0 += 1
                    invoke out_vreg
                    addr.near @a0, s_eq_sp
                    invoke sys.out_cstr
                    addr.near @a0, s_cmp_sp
                    invoke sys.out_cstr
                    addr.near @a0, s_ty_u32
                    invoke sys.out_cstr
                    a0 = 32
                    invoke sys.out_ch
                    a0 = mem64[s_ctx + ShEmitCtx.inl_ret_done]
                    invoke out_vreg
                    addr.near @a0, s_cmp_eq
                    invoke sys.out_cstr
                    a0 = mem64[s_ctx + ShEmitCtx.inl_ret_done]
                    a0 += 1
                    invoke out_vreg
                    invoke sys.out_nl
                    a0 := s_ind
                    a0 += 1
                    invoke out_indent
                    a0 := s_tb
                    invoke out_vreg
                    addr.near @a0, s_eq_sp
                    invoke sys.out_cstr
                    a0 := s_tb
                    invoke out_vreg
                    addr.near @a0, s_sp_and_sp
                    invoke sys.out_cstr
                    a0 := s_tb
                    a0 += 1
                    invoke out_vreg
                    invoke sys.out_nl
                    a0 := s_ind
                    a0 += 1
                    invoke out_indent
                    a0 := s_tb
                    a0 += 1
                    invoke out_vreg
                    addr.near @a0, s_eq_sp
                    invoke sys.out_cstr
                    addr.near @a0, s_zero_nl
                    invoke sys.out_cstr
                end
                a0 := s_ind
                invoke out_indent
                addr.near @a0, s_end_ln
                invoke sys.out_cstr
                goto .ret

                .wh_fast_cmp:

                t0 = 0
                mem64[stack + frame.vl_is_loc] = t0
                mem64[stack + frame.vr_is_loc] = t0
                mem64[stack + frame.body_tb] = s_tb

                // Check if LHS is an inline local or shader local (C4: check lookup_inline before Sym.slot!)
                t0 = mem64[stack + frame.cond_p]
                a0:32 = mem32[t0 + defs.AstNode.a]
                invoke parser.node_ptr
                mem64[stack + frame.tid] = r0
                t1:32 = mem32[r0 + defs.AstNode.kind]
                if t1 == defs.NK_IDENT then
                    t0 = mem64[s_ctx + ShEmitCtx.in_inline]
                    if t0 ~= 0 then
                        a0 := s_ctx
                        t1 = mem64[stack + frame.tid]
                        a1 = mem64[t1 + defs.AstNode.ptr]
                        a2 = mem64[t1 + defs.AstNode.len]
                        invoke lookup_inline
                        if r0 ~= 0 then
                            mem64[stack + frame.v1] = r1
                            t0 = 1
                            mem64[stack + frame.vl_is_loc] = t0
                            goto .wh_got_lhs
                        end
                    end
                    t1 = mem64[stack + frame.tid]
                    a0:32 = mem32[t1 + defs.AstNode.d]
                    if a0 ~= 0 then
                        invoke sema.sym_ptr
                        t1:32 = mem32[r0 + defs.Sym.kind]
                        if t1 == defs.SYMK_LOCAL then
                            t0:32 = mem32[r0 + defs.Sym.slot]
                            mem64[stack + frame.v1] = t0
                            t0 = 1
                            mem64[stack + frame.vl_is_loc] = t0
                            goto .wh_got_lhs
                        end
                    end
                end
                t0 = mem64[stack + frame.body_tb]
                mem64[stack + frame.v1] = t0
                t0 += 1
                mem64[stack + frame.body_tb] = t0
                t1 = mem64[stack + frame.cond_p]
                a0:32 = mem32[t1 + defs.AstNode.a]
                a1 := s_ctx
                a2 = mem64[stack + frame.v1]
                a3 = mem64[stack + frame.body_tb]
                a4 := s_ind
                invoke emit_expr
            .wh_got_lhs:

                // Check if RHS is an inline local or shader local (C4: check lookup_inline before Sym.slot!)
                t0 = mem64[stack + frame.cond_p]
                a0:32 = mem32[t0 + defs.AstNode.b]
                invoke parser.node_ptr
                mem64[stack + frame.tid] = r0
                t1:32 = mem32[r0 + defs.AstNode.kind]
                if t1 == defs.NK_IDENT then
                    t0 = mem64[s_ctx + ShEmitCtx.in_inline]
                    if t0 ~= 0 then
                        a0 := s_ctx
                        t1 = mem64[stack + frame.tid]
                        a1 = mem64[t1 + defs.AstNode.ptr]
                        a2 = mem64[t1 + defs.AstNode.len]
                        invoke lookup_inline
                        if r0 ~= 0 then
                            mem64[stack + frame.v2] = r1
                            t0 = 1
                            mem64[stack + frame.vr_is_loc] = t0
                            goto .wh_got_rhs
                        end
                    end
                    t1 = mem64[stack + frame.tid]
                    a0:32 = mem32[t1 + defs.AstNode.d]
                    if a0 ~= 0 then
                        invoke sema.sym_ptr
                        t1:32 = mem32[r0 + defs.Sym.kind]
                        if t1 == defs.SYMK_LOCAL then
                            t0:32 = mem32[r0 + defs.Sym.slot]
                            mem64[stack + frame.v2] = t0
                            t0 = 1
                            mem64[stack + frame.vr_is_loc] = t0
                            goto .wh_got_rhs
                        end
                    end
                end
                t0 = mem64[stack + frame.body_tb]
                mem64[stack + frame.v2] = t0
                t0 += 1
                mem64[stack + frame.body_tb] = t0
                t1 = mem64[stack + frame.cond_p]
                a0:32 = mem32[t1 + defs.AstNode.b]
                a1 := s_ctx
                a2 = mem64[stack + frame.v2]
                a3 = mem64[stack + frame.body_tb]
                a4 := s_ind
                invoke emit_expr
            .wh_got_rhs:

                // Emit while <ty> v1 <cmp> v2 do
                a0 := s_ind
                invoke out_indent
                addr.near @a0, s_while_sp
                invoke sys.out_cstr
                t0 = mem64[stack + frame.cond_p]
                a0 = mem64[t0 + defs.AstNode.val]
                invoke out_cf_type
                a0 = 32 // ' '
                invoke sys.out_ch
                a0 = mem64[stack + frame.v1]
                invoke out_vreg
                t0 = mem64[stack + frame.cond_p]
                a0:32 = mem32[t0 + defs.AstNode.op]
                invoke out_cmp_op
                a0 = mem64[stack + frame.v2]
                invoke out_vreg
                addr.near @a0, s_sp_do
                invoke sys.out_cstr

                // C4: advance ctx.inl_tbase = max(ctx.inl_tbase, body_tb) across emit_block
                t0 = mem64[s_ctx + ShEmitCtx.inl_tbase]
                mem64[stack + frame.ety] = t0
                t1 = mem64[stack + frame.body_tb]
                if t1 >u t0 then
                    mem64[s_ctx + ShEmitCtx.inl_tbase] = t1
                end
                // Emit loop body with temp_base above v1/v2
                a0:32 = mem32[s_np + defs.AstNode.b]
                a1 := s_ctx
                a2 = mem64[stack + frame.body_tb]
                a3 := s_ind
                a3 += 1
                invoke emit_block
                t0 = mem64[stack + frame.ety]
                mem64[s_ctx + ShEmitCtx.inl_tbase] = t0

                // Re-evaluate non-local, non-invariant condition operands at bottom of loop (P6: skip literals/const/uniform/sys-id!)
                t0 = mem64[stack + frame.vl_is_loc]
                if t0 == 0 then
                    t1 = mem64[stack + frame.cond_p]
                    a0:32 = mem32[t1 + defs.AstNode.a]
                    invoke parser.node_ptr
                    t1:32 = mem32[r0 + defs.AstNode.kind]
                    if t1 == defs.NK_INT_LIT then
                        goto .wh_skip_rl
                    elseif t1 == defs.NK_FLOAT_LIT then
                        goto .wh_skip_rl
                    elseif t1 == defs.NK_BOOL_LIT then
                        goto .wh_skip_rl
                    elseif t1 == defs.NK_FIELD then
                        t0:32 = mem32[r0 + defs.AstNode.op]
                        if t0 == 1 then
                            goto .wh_skip_rl
                        end
                    elseif t1 == defs.NK_IDENT then
                        a0:32 = mem32[r0 + defs.AstNode.d]
                        if a0 ~= 0 then
                            invoke sema.sym_ptr
                            t0:32 = mem32[r0 + defs.Sym.kind]
                            if t0 == defs.SYMK_CONST then
                                goto .wh_skip_rl
                            elseif t0 == defs.SYMK_SH_UNIFORM then
                                goto .wh_skip_rl
                            end
                        end
                    end
                    t1 = mem64[stack + frame.cond_p]
                    a0:32 = mem32[t1 + defs.AstNode.a]
                    a1 := s_ctx
                    a2 = mem64[stack + frame.v1]
                    a3 = mem64[stack + frame.body_tb]
                    a4 := s_ind
                    a4 += 1
                    invoke emit_expr
                .wh_skip_rl:
                end
                t0 = mem64[stack + frame.vr_is_loc]
                if t0 == 0 then
                    t1 = mem64[stack + frame.cond_p]
                    a0:32 = mem32[t1 + defs.AstNode.b]
                    invoke parser.node_ptr
                    t1:32 = mem32[r0 + defs.AstNode.kind]
                    if t1 == defs.NK_INT_LIT then
                        goto .wh_skip_rr
                    elseif t1 == defs.NK_FLOAT_LIT then
                        goto .wh_skip_rr
                    elseif t1 == defs.NK_BOOL_LIT then
                        goto .wh_skip_rr
                    elseif t1 == defs.NK_FIELD then
                        t0:32 = mem32[r0 + defs.AstNode.op]
                        if t0 == 1 then
                            goto .wh_skip_rr
                        end
                    elseif t1 == defs.NK_IDENT then
                        a0:32 = mem32[r0 + defs.AstNode.d]
                        if a0 ~= 0 then
                            invoke sema.sym_ptr
                            t0:32 = mem32[r0 + defs.Sym.kind]
                            if t0 == defs.SYMK_CONST then
                                goto .wh_skip_rr
                            elseif t0 == defs.SYMK_SH_UNIFORM then
                                goto .wh_skip_rr
                            end
                        end
                    end
                    t1 = mem64[stack + frame.cond_p]
                    a0:32 = mem32[t1 + defs.AstNode.b]
                    a1 := s_ctx
                    a2 = mem64[stack + frame.v2]
                    a3 = mem64[stack + frame.body_tb]
                    a4 := s_ind
                    a4 += 1
                    invoke emit_expr
                .wh_skip_rr:
                end

                a0 := s_ind
                invoke out_indent
                addr.near @a0, s_end_ln
                invoke sys.out_cstr
                goto .ret
            end

            // for i in lo ..< hi do ... end (C5: inline helper support, C6: early-ret guard, P1: v_i = v_i + 1!)
            if t0 == defs.NK_FOR_RANGE then
                t1 = mem64[s_ctx + ShEmitCtx.in_inline]
                if t1 ~= 0 then
                    t0 = mem64[s_ctx + ShEmitCtx.inl_tbase]
                    mem64[stack + frame.vl_is_loc] = t0 // saved inl_tbase
                    t1 = mem64[s_ctx + ShEmitCtx.inl_cnt]
                    mem64[stack + frame.vr_is_loc] = t1 // saved inl_cnt
                    mem64[stack + frame.v1] = t0        // loop var i
                    t1 := t0
                    t1 += 1
                    mem64[stack + frame.v2] = t1        // bound hi
                    t1 += 1
                    mem64[stack + frame.body_tb] = t1   // body_tb
                    mem64[s_ctx + ShEmitCtx.inl_tbase] = t1
                    // Emit lo -> v1 and hi -> v2 BEFORE pushing i so lo/hi see outer scope
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 := s_ctx
                    a2 = mem64[stack + frame.v1]
                    a3 = mem64[stack + frame.body_tb]
                    a4 := s_ind
                    invoke emit_expr
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    a1 := s_ctx
                    a2 = mem64[stack + frame.v2]
                    a3 = mem64[stack + frame.body_tb]
                    a4 := s_ind
                    invoke emit_expr
                    a0 := s_ctx
                    a1 = mem64[s_np + defs.AstNode.ptr]
                    a2 = mem64[s_np + defs.AstNode.len]
                    a3 = mem64[stack + frame.v1]
                    a4:32 = mem32[s_np + defs.AstNode.type_id]
                    invoke push_inline_bind
                else
                    a0:32 = mem32[s_np + defs.AstNode.d]
                    invoke sema.sym_ptr
                    t0:32 = mem32[r0 + defs.Sym.slot]
                    mem64[stack + frame.v1] = t0 // loop var vreg
                    mem64[stack + frame.v2] = s_tb
                    t1 := s_tb
                    t1 += 1
                    mem64[stack + frame.body_tb] = t1
                    // Emit lo -> v1
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 := s_ctx
                    a2 = mem64[stack + frame.v1]
                    a3 := s_tb
                    a4 := s_ind
                    invoke emit_expr
                    // Emit hi -> v2 (s_tb)
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    a1 := s_ctx
                    a2 = mem64[stack + frame.v2]
                    a3 = mem64[stack + frame.body_tb]
                    a4 := s_ind
                    invoke emit_expr
                end
                // while <u32|s32> v1 < v2 do
                a0 := s_ind
                invoke out_indent
                addr.near @a0, s_while_sp
                invoke sys.out_cstr
                a0:32 = mem32[s_np + defs.AstNode.type_id]
                invoke out_cf_type
                a0 = 32
                invoke sys.out_ch
                a0 = mem64[stack + frame.v1]
                invoke out_vreg
                addr.near @a0, s_cmp_lt
                invoke sys.out_cstr
                a0 = mem64[stack + frame.v2]
                invoke out_vreg
                addr.near @a0, s_sp_do
                invoke sys.out_cstr
                // C6: if inl_ret_done ~= 0, guard loop body with `if u32 v_done == v_zero then ... end`
                t0 = mem64[s_ctx + ShEmitCtx.inl_ret_done]
                if t0 ~= 0 then
                    a0 := s_ind
                    a0 += 1
                    invoke out_indent
                    addr.near @a0, s_if_sp
                    invoke sys.out_cstr
                    addr.near @a0, s_ty_u32
                    invoke sys.out_cstr
                    a0 = 32
                    invoke sys.out_ch
                    a0 = mem64[s_ctx + ShEmitCtx.inl_ret_done]
                    invoke out_vreg
                    addr.near @a0, s_cmp_eq
                    invoke sys.out_cstr
                    a0 = mem64[s_ctx + ShEmitCtx.inl_ret_done]
                    a0 += 1
                    invoke out_vreg
                    addr.near @a0, s_sp_then
                    invoke sys.out_cstr
                    a0:32 = mem32[s_np + defs.AstNode.c]
                    a1 := s_ctx
                    a2 = mem64[stack + frame.body_tb]
                    a3 := s_ind
                    a3 += 2
                    invoke emit_block
                    a0 := s_ind
                    a0 += 1
                    invoke out_indent
                    addr.near @a0, s_end_ln
                    invoke sys.out_cstr
                else
                    a0:32 = mem32[s_np + defs.AstNode.c]
                    a1 := s_ctx
                    a2 = mem64[stack + frame.body_tb]
                    a3 := s_ind
                    a3 += 1
                    invoke emit_block
                end
                // P1: native immediate increment: v1 = v1 + 1
                a0 := s_ind
                a0 += 1
                invoke out_indent
                a0 = mem64[stack + frame.v1]
                invoke out_vreg
                addr.near @a0, s_eq_sp
                invoke sys.out_cstr
                a0 = mem64[stack + frame.v1]
                invoke out_vreg
                addr.near @a0, s_sp_plus_sp
                invoke sys.out_cstr
                addr.near @a0, s_one_nl
                invoke sys.out_cstr
                a0 := s_ind
                invoke out_indent
                addr.near @a0, s_end_ln
                invoke sys.out_cstr
                // C5: pop inline loop var i and restore inl_tbase
                t1 = mem64[s_ctx + ShEmitCtx.in_inline]
                if t1 ~= 0 then
                    t0 = mem64[stack + frame.vr_is_loc]
                    mem64[s_ctx + ShEmitCtx.inl_cnt] = t0
                    t0 = mem64[stack + frame.vl_is_loc]
                    mem64[s_ctx + ShEmitCtx.inl_tbase] = t0
                end
                goto .ret
            end

            // const if <const_expr> then ... [else ...] end
            if t0 == defs.NK_CONST_IF then
                t1 = mem64[s_np + defs.AstNode.val]
                if t1 == 1 then
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    a1 := s_ctx
                    a2 := s_tb
                    a3 := s_ind
                    invoke emit_block
                elseif t1 == 2 then
                    a0:32 = mem32[s_np + defs.AstNode.c]
                    if a0 ~= 0 then
                        invoke parser.node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.kind]
                        if t0 == defs.NK_CONST_IF then
                            a0:32 = mem32[s_np + defs.AstNode.c]
                            a1 := s_ctx
                            a2 := s_tb
                            a3 := s_ind
                            invoke emit_stmt
                        else
                            a0:32 = mem32[s_np + defs.AstNode.c]
                            a1 := s_ctx
                            a2 := s_tb
                            a3 := s_ind
                            invoke emit_block
                        end
                    end
                end
                goto .ret
            end

            // barrier() | discard() | export_prim_id() | store_shared32(off, val)
            if t0 == defs.NK_EXPR_STMT then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                s_tmp := r0
                t1:32 = mem32[s_tmp + defs.AstNode.op]
                if t1 == SH_STMT_DISCARD then
                    a0 := s_ind
                    invoke out_indent
                    addr.near @a0, s_disc_ln
                    invoke sys.out_cstr
                elseif t1 == SH_STMT_EXP_PID then
                    a0 := s_ind
                    invoke out_indent
                    addr.near @a0, s_epid_ln
                    invoke sys.out_cstr
                elseif t1 == SH_STMT_STORE_SH32 then
                    // P5: forward static off & val args via try_static_vreg
                    mem64[stack + frame.body_tb] = s_tb
                    a0:32 = mem32[s_tmp + defs.AstNode.b]
                    mem64[stack + frame.cond_p] = a0
                    a1 := s_ctx
                    invoke try_static_vreg
                    if r0 ~= 0 then
                        mem64[stack + frame.v1] = r1
                    else
                        t0 = mem64[stack + frame.body_tb]
                        mem64[stack + frame.v1] = t0
                        t1 := t0
                        t1 += 1
                        mem64[stack + frame.body_tb] = t1
                        a0 = mem64[stack + frame.cond_p]
                        a1 := s_ctx
                        a2 := t0
                        a3 := t1
                        a4 := s_ind
                        invoke emit_expr
                    end
                    a0 = mem64[stack + frame.cond_p]
                    invoke parser.node_ptr
                    a0:32 = mem32[r0 + defs.AstNode.next]
                    mem64[stack + frame.cond_p] = a0
                    a1 := s_ctx
                    invoke try_static_vreg
                    if r0 ~= 0 then
                        mem64[stack + frame.v2] = r1
                    else
                        t0 = mem64[stack + frame.body_tb]
                        mem64[stack + frame.v2] = t0
                        t1 := t0
                        t1 += 1
                        mem64[stack + frame.body_tb] = t1
                        a0 = mem64[stack + frame.cond_p]
                        a1 := s_ctx
                        a2 := t0
                        a3 := t1
                        a4 := s_ind
                        invoke emit_expr
                    end
                    a0 := s_ind
                    invoke out_indent
                    addr.near @a0, s_stsh32_sp
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.v1]
                    invoke out_vreg
                    addr.near @a0, s_rb_comma
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.v2]
                    invoke out_vreg
                    invoke sys.out_nl
                elseif t1 == SH_STMT_STORE32_BDA then
                    mem64[stack + frame.body_tb] = s_tb
                    a0:32 = mem32[s_tmp + defs.AstNode.b]
                    mem64[stack + frame.cond_p] = a0
                    a1 := s_ctx
                    invoke try_static_vreg
                    if r0 ~= 0 then
                        mem64[stack + frame.v1] = r1
                    else
                        t0 = mem64[stack + frame.body_tb]
                        mem64[stack + frame.v1] = t0
                        t1 := t0
                        t1 += 1
                        mem64[stack + frame.body_tb] = t1
                        a0 = mem64[stack + frame.cond_p]
                        a1 := s_ctx
                        a2 := t0
                        a3 := t1
                        a4 := s_ind
                        invoke emit_expr
                    end
                    a0 = mem64[stack + frame.cond_p]
                    invoke parser.node_ptr
                    a0:32 = mem32[r0 + defs.AstNode.next]
                    mem64[stack + frame.cond_p] = a0
                    a1 := s_ctx
                    invoke try_static_vreg
                    if r0 ~= 0 then
                        mem64[stack + frame.v2] = r1
                    else
                        t0 = mem64[stack + frame.body_tb]
                        mem64[stack + frame.v2] = t0
                        t1 := t0
                        t1 += 1
                        mem64[stack + frame.body_tb] = t1
                        a0 = mem64[stack + frame.cond_p]
                        a1 := s_ctx
                        a2 := t0
                        a3 := t1
                        a4 := s_ind
                        invoke emit_expr
                    end
                    a0 = mem64[stack + frame.cond_p]
                    invoke parser.node_ptr
                    a0:32 = mem32[r0 + defs.AstNode.next]
                    invoke parser.node_ptr
                    a0:32 = mem32[r0 + defs.AstNode.next]
                    mem64[stack + frame.cond_p] = a0
                    a1 := s_ctx
                    invoke try_static_vreg
                    if r0 ~= 0 then
                        mem64[stack + frame.body_tb] = r1
                    else
                        t0 = mem64[stack + frame.body_tb]
                        t1 := t0
                        t1 += 1
                        a0 = mem64[stack + frame.cond_p]
                        a1 := s_ctx
                        a2 := t0
                        a3 := t1
                        a4 := s_ind
                        invoke emit_expr
                    end
                    a0 := s_ind
                    invoke out_indent
                    addr.near @a0, s_stbda_sp
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.v1]
                    invoke out_vreg
                    addr.near @a0, s_sh_comma
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.v2]
                    invoke out_vreg
                    addr.near @a0, s_sh_comma
                    invoke sys.out_cstr
                    a0 = mem64[s_tmp + defs.AstNode.val]
                    invoke sys.out_u64
                    addr.near @a0, s_sh_comma
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.body_tb]
                    invoke out_vreg
                    invoke sys.out_nl
                elseif t1 == SH_STMT_STORE16 then
                    mem64[stack + frame.body_tb] = s_tb
                    a0:32 = mem32[s_tmp + defs.AstNode.b]
                    invoke parser.node_ptr
                    a0:32 = mem32[r0 + defs.AstNode.next]
                    mem64[stack + frame.cond_p] = a0
                    a1 := s_ctx
                    invoke try_static_vreg
                    if r0 ~= 0 then
                        mem64[stack + frame.v1] = r1
                    else
                        t0 = mem64[stack + frame.body_tb]
                        mem64[stack + frame.v1] = t0
                        t1 := t0
                        t1 += 1
                        mem64[stack + frame.body_tb] = t1
                        a0 = mem64[stack + frame.cond_p]
                        a1 := s_ctx
                        a2 := t0
                        a3 := t1
                        a4 := s_ind
                        invoke emit_expr
                    end
                    a0 = mem64[stack + frame.cond_p]
                    invoke parser.node_ptr
                    a0:32 = mem32[r0 + defs.AstNode.next]
                    mem64[stack + frame.cond_p] = a0
                    a1 := s_ctx
                    invoke try_static_vreg
                    if r0 ~= 0 then
                        mem64[stack + frame.v2] = r1
                    else
                        t0 = mem64[stack + frame.body_tb]
                        mem64[stack + frame.v2] = t0
                        t1 := t0
                        t1 += 1
                        mem64[stack + frame.body_tb] = t1
                        a0 = mem64[stack + frame.cond_p]
                        a1 := s_ctx
                        a2 := t0
                        a3 := t1
                        a4 := s_ind
                        invoke emit_expr
                    end
                    a0 := s_ind
                    invoke out_indent
                    addr.near @a0, s_st16_sp
                    invoke sys.out_cstr
                    a0:32 = mem32[s_tmp + defs.AstNode.b]
                    invoke parser.node_ptr
                    a1 = mem64[r0 + defs.AstNode.len]
                    a0 = mem64[r0 + defs.AstNode.ptr]
                    invoke sys.out_bytes
                    a0 = 91
                    invoke sys.out_ch
                    a0 = mem64[stack + frame.v1]
                    invoke out_vreg
                    addr.near @a0, s_rb_comma
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.v2]
                    invoke out_vreg
                    invoke sys.out_nl
                elseif t1 == SH_STMT_IMAGE_STORE then
                    mem64[stack + frame.body_tb] = s_tb
                    // Resolve arg1 (x)
                    a0:32 = mem32[s_tmp + defs.AstNode.b]
                    invoke parser.node_ptr
                    a0:32 = mem32[r0 + defs.AstNode.next]
                    mem64[stack + frame.cond_p] = a0
                    a1 := s_ctx
                    invoke try_static_vreg
                    if r0 ~= 0 then
                        mem64[stack + frame.v1] = r1
                    else
                        t0 = mem64[stack + frame.body_tb]
                        mem64[stack + frame.v1] = t0
                        t1 := t0
                        t1 += 1
                        mem64[stack + frame.body_tb] = t1
                        a0 = mem64[stack + frame.cond_p]
                        a1 := s_ctx
                        a2 := t0
                        a3 := t1
                        a4 := s_ind
                        invoke emit_expr
                    end
                    // Resolve arg2 (y)
                    a0 = mem64[stack + frame.cond_p]
                    invoke parser.node_ptr
                    a0:32 = mem32[r0 + defs.AstNode.next]
                    mem64[stack + frame.cond_p] = a0
                    a1 := s_ctx
                    invoke try_static_vreg
                    if r0 ~= 0 then
                        mem64[stack + frame.v2] = r1
                    else
                        t0 = mem64[stack + frame.body_tb]
                        mem64[stack + frame.v2] = t0
                        t1 := t0
                        t1 += 1
                        mem64[stack + frame.body_tb] = t1
                        a0 = mem64[stack + frame.cond_p]
                        a1 := s_ctx
                        a2 := t0
                        a3 := t1
                        a4 := s_ind
                        invoke emit_expr
                    end
                    // Resolve arg3 (value)
                    a0 = mem64[stack + frame.cond_p]
                    invoke parser.node_ptr
                    a0:32 = mem32[r0 + defs.AstNode.next]
                    mem64[stack + frame.cond_p] = a0
                    invoke parser.node_ptr
                    a0:32 = mem32[r0 + defs.AstNode.type_id]
                    invoke sh_type_lanes
                    if r0 == 4 then
                        t0 = 1
                        mem64[stack + frame.ety] = t0
                        t0 = 4
                    else
                        t0 = 0
                        mem64[stack + frame.ety] = t0
                        t0 = 1
                    end
                    mem64[stack + frame.op] = t0
                    a0 = mem64[stack + frame.cond_p]
                    a1 := s_ctx
                    invoke try_static_vreg
                    if r0 ~= 0 then
                        mem64[stack + frame.vl_is_loc] = r1
                    else
                        t0 = mem64[stack + frame.body_tb]
                        mem64[stack + frame.vl_is_loc] = t0
                        t1 := t0
                        t0 = mem64[stack + frame.op]
                        t1 += t0
                        mem64[stack + frame.body_tb] = t1
                        a0 = mem64[stack + frame.cond_p]
                        a1 := s_ctx
                        a2 = mem64[stack + frame.vl_is_loc]
                        a3 := t1
                        a4 := s_ind
                        t0 = mem64[stack + frame.op]
                        if t0 >u 1 then
                            invoke emit_vec_expr
                        else
                            invoke emit_expr
                        end
                    end
                    a0 := s_ind
                    invoke out_indent
                    t0 = mem64[stack + frame.ety]
                    if t0 ~= 0 then
                        addr.near @a0, s_imgst4_sp
                    else
                        addr.near @a0, s_imgst_sp
                    end
                    invoke sys.out_cstr
                    a0 = mem64[s_tmp + defs.AstNode.val]
                    invoke sys.out_u64
                    addr.near @a0, s_sh_comma
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.v1]
                    invoke out_vreg
                    addr.near @a0, s_sh_comma
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.v2]
                    invoke out_vreg
                    addr.near @a0, s_sh_comma
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.vl_is_loc]
                    invoke out_vreg
                    invoke sys.out_nl
                elseif t1 >=u SH_INTR_ATOM_ADD32 then
                    // H5: standalone atomic_*() expression statement (discard result into s_tb)
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 := s_ctx
                    a2 := s_tb
                    a3 := s_tb
                    a3 += 1
                    a4 := s_ind
                    invoke emit_expr
                else
                    a0 := s_ind
                    invoke out_indent
                    addr.near @a0, s_barrier_ln
                    invoke sys.out_cstr
                end
                goto .ret
            end

        .ret:
        end
        ret
    end

// emit_block(blk_nid: arg0, ctx: arg1, tbase: arg2, indent: arg3)
emit_block:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_cur @ abi.s0, s_ctx @ abi.s1, s_tb @ abi.s2, s_ind @ abi.s3, s_gd @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sv_cnt: u64), align 16
            if a0 == 0 then
                goto .ret
            end
            s_ctx := a1
            s_tb := a2
            s_ind := a3
            s_gd = 0
            // C11: save ctx.inl_cnt on every block entry so block-scoped inline locals never leak
            t0 = mem64[s_ctx + ShEmitCtx.inl_cnt]
            mem64[stack + frame.sv_cnt] = t0
            invoke parser.node_ptr
            s_cur:32 = mem32[r0 + defs.AstNode.a]
            while s_cur ~= 0 do
                a0 := s_cur
                a1 := s_ctx
                a2 := s_tb
                a3 := s_ind
                invoke emit_stmt
                a0 := s_cur
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.kind]
                s_cur:32 = mem32[r0 + defs.AstNode.next]
                // If inside an early-return helper and this stmt could have returned, guard remaining stmts!
                if s_cur ~= 0 then
                    t1 = mem64[s_ctx + ShEmitCtx.inl_ret_done]
                    if t1 ~= 0 then
                        if t0 == defs.NK_RETURN then
                            goto .open_gd
                        elseif t0 == defs.NK_IF then
                            goto .open_gd
                        elseif t0 == defs.NK_WHILE then
                            goto .open_gd
                        elseif t0 == defs.NK_FOR_RANGE then
                            goto .open_gd
                        elseif t0 == defs.NK_CONST_IF then
                        .open_gd:
                            a0 := s_ind
                            invoke out_indent
                            addr.near @a0, s_if_sp
                            invoke sys.out_cstr
                            addr.near @a0, s_ty_u32
                            invoke sys.out_cstr
                            a0 = 32 // ' '
                            invoke sys.out_ch
                            a0 = mem64[s_ctx + ShEmitCtx.inl_ret_done]
                            invoke out_vreg
                            addr.near @a0, s_cmp_eq
                            invoke sys.out_cstr
                            a0 = mem64[s_ctx + ShEmitCtx.inl_ret_done]
                            a0 += 1
                            invoke out_vreg
                            addr.near @a0, s_sp_then
                            invoke sys.out_cstr
                            s_ind += 1
                            s_gd += 1
                        end
                    end
                end
            end
            while s_gd >u 0 do
                s_gd -= 1
                s_ind -= 1
                a0 := s_ind
                invoke out_indent
                addr.near @a0, s_end_ln
                invoke sys.out_cstr
            end
            t0 = mem64[stack + frame.sv_cnt]
            mem64[s_ctx + ShEmitCtx.inl_cnt] = t0
        .ret:
        end
        ret
    end

// emit_decl(shader_nid: arg0)
emit_decl:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_np @ abi.s0, s_mp @ abi.s1, s_cur @ abi.s2, s_bp @ abi.s3, s_ctx @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: ShEmitCtx, sh_nid: u64), align 16
            mem64[stack + frame.sh_nid] = a0
            invoke parser.node_ptr
            s_np := r0

            // shader compute|vertex|fragment <name> [, local=(lx, ly, lz)] [, shared=B]
            t0:32 = mem32[s_np + defs.AstNode.op]
            if t0 == defs.SH_STAGE_VERTEX then
                addr.near @a0, s_sh_vs_hdr
            elseif t0 == defs.SH_STAGE_FRAGMENT then
                addr.near @a0, s_sh_fs_hdr
            else
                addr.near @a0, s_sh_hdr
            end
            invoke sys.out_cstr
            a0 = mem64[s_np + defs.AstNode.ptr]
            a1 = mem64[s_np + defs.AstNode.len]
            invoke sys.out_bytes
            t0:32 = mem32[s_np + defs.AstNode.op]
            if t0 == defs.SH_STAGE_COMPUTE then
                addr.near @a0, s_sh_loc
                invoke sys.out_cstr
                a0:32 = mem32[s_np + defs.AstNode.c]
                invoke parser.node_ptr
                s_mp := r0
                a0:32 = mem32[s_mp + defs.AstNode.a]
                invoke sys.out_u64
                addr.near @a0, s_sh_comma
                invoke sys.out_cstr
                a0:32 = mem32[s_mp + defs.AstNode.b]
                invoke sys.out_u64
                addr.near @a0, s_sh_comma
                invoke sys.out_cstr
                a0:32 = mem32[s_mp + defs.AstNode.c]
                invoke sys.out_u64
                a0 = 41 // ')'
                invoke sys.out_ch

                t0:32 = mem32[s_mp + defs.AstNode.flags]
                t0 &= defs.SHM_HAS_SHARED
                if t0 ~= 0 then
                    addr.near @a0, s_sh_shared
                    invoke sys.out_cstr
                    a0:32 = mem32[s_mp + defs.AstNode.op]
                    invoke sys.out_u64
                end
            end
            invoke sys.out_nl

            // Emit buffer, uniform, texture, and mrt bindings
            s_cur:32 = mem32[s_np + defs.AstNode.a]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_bp := r0
                t0:32 = mem32[s_bp + defs.AstNode.op]
                if t0 == defs.SHB_INPUT then
                    s_cur:32 = mem32[s_bp + defs.AstNode.next]
                    continue
                elseif t0 == defs.SHB_OUTPUT then
                    s_cur:32 = mem32[s_bp + defs.AstNode.next]
                    continue
                elseif t0 == defs.SHB_MRT then
                    addr.near @a0, s_sh_mrt
                    invoke sys.out_cstr
                    a0 = mem64[s_bp + defs.AstNode.val]
                    invoke sys.out_u64
                    addr.near @a0, s_sh_comma
                    invoke sys.out_cstr
                    a0 = mem64[s_bp + defs.AstNode.ptr]
                    a1 = mem64[s_bp + defs.AstNode.len]
                    invoke sys.out_bytes
                    invoke sys.out_nl
                    s_cur:32 = mem32[s_bp + defs.AstNode.next]
                    continue
                elseif t0 == defs.SHB_TEXTURE then
                    addr.near @a0, s_sh_tex
                    invoke sys.out_cstr
                    a0 = mem64[s_bp + defs.AstNode.ptr]
                    a1 = mem64[s_bp + defs.AstNode.len]
                    invoke sys.out_bytes
                    addr.near @a0, s_sh_at
                    invoke sys.out_cstr
                    a0 = mem64[s_bp + defs.AstNode.val]
                    invoke sys.out_u64
                    invoke sys.out_nl
                elseif t0 == defs.SHB_UNIFORM then
                    a0:32 = mem32[s_bp + defs.AstNode.type_id]
                    invoke sh_type_lanes
                    if r0 <=u 1 then
                        addr.near @a0, s_sh_uni
                        invoke sys.out_cstr
                        a0 = mem64[s_bp + defs.AstNode.ptr]
                        a1 = mem64[s_bp + defs.AstNode.len]
                        invoke sys.out_bytes
                        addr.near @a0, s_sh_at
                        invoke sys.out_cstr
                        a0 = mem64[s_bp + defs.AstNode.val]
                        invoke sys.out_u64
                        invoke sys.out_nl
                    else
                        // Structured / vector / array uniform: emit `<name>_<k> @ <slot + k>`
                        s_mp := r0
                        s_ctx = 0
                        while s_ctx <u s_mp do
                            addr.near @a0, s_sh_uni
                            invoke sys.out_cstr
                            a0 = mem64[s_bp + defs.AstNode.ptr]
                            a1 = mem64[s_bp + defs.AstNode.len]
                            invoke sys.out_bytes
                            a0 = 95 // '_'
                            invoke sys.out_ch
                            a0 := s_ctx
                            invoke sys.out_u64
                            addr.near @a0, s_sh_at
                            invoke sys.out_cstr
                            a0 = mem64[s_bp + defs.AstNode.val]
                            a0 += s_ctx
                            invoke sys.out_u64
                            invoke sys.out_nl
                            s_ctx += 1
                        end
                    end
                else
                    addr.near @a0, s_sh_buf
                    invoke sys.out_cstr
                    a0 = mem64[s_bp + defs.AstNode.ptr]
                    a1 = mem64[s_bp + defs.AstNode.len]
                    invoke sys.out_bytes
                    addr.near @a0, s_sh_at
                    invoke sys.out_cstr
                    a0 = mem64[s_bp + defs.AstNode.val]
                    invoke sys.out_u64
                    invoke sys.out_nl
                end
                s_cur:32 = mem32[s_bp + defs.AstNode.next]
            end

            // Automatic fragment varying prologue: emit bary(i) ONLY for actually used lanes, with bary_last on final used lane!
            t0:32 = mem32[s_np + defs.AstNode.op]
            if t0 == defs.SH_STAGE_FRAGMENT then
                s_cur:32 = mem32[s_np + defs.AstNode.a]
                while s_cur ~= 0 do
                    a0 := s_cur
                    invoke parser.node_ptr
                    s_bp := r0
                    t0:32 = mem32[s_bp + defs.AstNode.op]
                    if t0 == defs.SHB_INPUT then
                        t0:32 = mem32[s_bp + defs.AstNode.flags]
                        if t0 == defs.SHSEM_VARYINGS then
                            a0:32 = mem32[s_bp + defs.AstNode.type_id]
                            invoke sh_type_lanes
                            s_mp := r0      // total varying lanes N
                            // Find highest used lane index (if bary_used_mask == 0, emit nothing!)
                            a2 = mem64[s_bp + defs.AstNode.val]
                            if a2 ~= 0 then
                                s_ctx = 0
                                while s_ctx <u s_mp do
                                    a1 = 1
                                    a3 = 0
                                    while a3 <u s_ctx do
                                        a1 <<= 1
                                        a3 += 1
                                    end
                                    a2 = mem64[s_bp + defs.AstNode.val]
                                    a0 := a2
                                    a0 &= a1
                                    if a0 ~= 0 then
                                        a0 = 1
                                        invoke out_indent
                                        a0:32 = mem32[s_bp + defs.AstNode.d]
                                        invoke sema.sym_ptr
                                        a0:32 = mem32[r0 + defs.Sym.slot]
                                        a0 += s_ctx
                                        invoke out_vreg
                                        addr.near @a0, s_eq_sp
                                        invoke sys.out_cstr
                                        // Check if any higher bit > s_ctx is set in bary_used_mask
                                        a1 = 1
                                        a3 = 0
                                        t0 := s_ctx
                                        t0 += 1
                                        while a3 <u t0 do
                                            a1 <<= 1
                                            a3 += 1
                                        end
                                        a1 -= 1
                                        a1 = ~a1
                                        a2 = mem64[s_bp + defs.AstNode.val]
                                        a2 &= a1
                                        if a2 == 0 then
                                            addr.near @a0, s_sh_baryl_p
                                        else
                                            addr.near @a0, s_sh_bary_p
                                        end
                                        invoke sys.out_cstr
                                        a0 := s_ctx
                                        invoke sys.out_u64
                                        a0 = 41 // ')'
                                        invoke sys.out_ch
                                        invoke sys.out_nl
                                    end
                                    s_ctx += 1
                                end
                            end
                        end
                    end
                    s_cur:32 = mem32[s_bp + defs.AstNode.next]
                end
            end

            // Init ShEmitCtx and emit body
            addr_stack @s_ctx, frame.ctx
            t0 = mem64[s_np + defs.AstNode.val]
            mem64[s_ctx + ShEmitCtx.num_locals] = t0
            t0 = 0
            mem64[s_ctx + ShEmitCtx.inl_cnt] = t0
            mem64[s_ctx + ShEmitCtx.inl_cap] = t0
            mem64[s_ctx + ShEmitCtx.inl_frame_base] = t0
            mem64[s_ctx + ShEmitCtx.binds_ptr] = t0
            mem64[s_ctx + ShEmitCtx.inl_ret_vreg] = t0
            mem64[s_ctx + ShEmitCtx.in_inline] = t0
            mem64[s_ctx + ShEmitCtx.inl_tbase] = t0
            mem64[s_ctx + ShEmitCtx.inl_ret_done] = t0
            mem64[s_ctx + ShEmitCtx.inl_ret_lanes] = t0

            a0:32 = mem32[s_np + defs.AstNode.b]
            a1 := s_ctx
            a2 = mem64[s_np + defs.AstNode.val]
            a3 = 1
            invoke emit_block

            addr.near @a0, s_sh_end_op
            invoke sys.out_cstr

            // Resource reflection: zero-byte Sapphire constants for every declared binding.
            a0 = mem64[stack + frame.sh_nid]
            invoke emit_reflect_consts
        end
        ret
    end

// emit_artifact(emit_nid: arg0)
emit_artifact:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_np @ abi.s0
        frame save abi.lr, abi.s0, align 16
            invoke parser.node_ptr
            s_np := r0
            t0 = mem64[s_np + defs.AstNode.len]
            if t0 ~= 0 then
                a0 = mem64[s_np + defs.AstNode.ptr]
                a1 := t0
                invoke sys.out_bytes
                a0 = 58 // ':'
                invoke sys.out_ch
                invoke sys.out_nl
                addr.near @a0, s_emit_ind
                invoke sys.out_cstr
            else
                addr.near @a0, s_emit_bare
                invoke sys.out_cstr
            end
            a0:32 = mem32[s_np + defs.AstNode.a]
            invoke parser.node_ptr
            a1 = mem64[r0 + defs.AstNode.len]
            a0 = mem64[r0 + defs.AstNode.ptr]
            invoke sys.out_bytes
            addr.near @a0, s_sp_as_sp
            invoke sys.out_cstr
            t0:32 = mem32[s_np + defs.AstNode.op]
            if t0 ~= 0 then
                addr.near @a0, s_gpu_target
                invoke sys.out_cstr
            else
                a0:32 = mem32[s_np + defs.AstNode.b]
                invoke parser.node_ptr
                a1 = mem64[r0 + defs.AstNode.len]
                a0 = mem64[r0 + defs.AstNode.ptr]
                invoke sys.out_bytes
            end
            invoke sys.out_nl
        end
        ret
    end
