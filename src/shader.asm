// selfhost/shader.asm — First-class Portable GPU Shaders (shader compute ... end & emit ... as ...)
// Byte-for-byte mirror of src/shader.c and std/gpu/adreno/ir3.asm.
// x28 = State* throughout.

SHADER_INIT   = 32
SH_OPS_INIT   = 64
SH_ALIAS_INIT = 32

SH_VREG_MAX     = 128
SH_BUF_MAX      = 4
SH_UNIF_MAX     = 64
SH_TEX_MAX      = shir.TEX_MAX
SH_CF_MAX_DEPTH = 32

SH_CMP_LT    = 0
SH_CMP_LE    = 1
SH_CMP_GT    = 2
SH_CMP_GE    = 3
SH_CMP_EQ    = 4
SH_CMP_NE    = 5
SH_CMP_COUNT = 6

SH_CMPTYPE_U32   = 0
SH_CMPTYPE_F32   = 1
SH_CMPTYPE_S32   = 2
SH_CMPTYPE_COUNT = 3

SH_SYS_LOCAL_ID_X  = 0
SH_SYS_WG_ID_X     = 3
SH_SYS_GLOBAL_ID_X = 6
SH_SYS_IN_POS_X    = 9
SH_SYS_IN_COL_X    = 13
SH_SYS_IN_UV_X     = 17
SH_SYS_INSTANCE_ID = 21
SH_SYS_PRIM_ID     = 22
SH_SYS_VERTEX_INDEX = 23
SH_SYS_COUNT       = 24

SH_MRT_MAX          = 4
SH_MRT_MAX_EXT      = 8
SH_MRT_FMT_RGBA_F16 = 0
SH_MRT_FMT_R32U     = 1
SH_MRT_FMT_RGBA32F  = 2

SH_OP_END         = 0
SH_OP_MOV_IMM     = 1
SH_OP_MOV_UNIFORM = 2
SH_OP_MOV_SYS     = 3
SH_OP_ADD_U32     = 4
SH_OP_SUB_U32     = 5
SH_OP_MUL_U32     = 6
SH_OP_AND_U32     = 7
SH_OP_OR_U32      = 8
SH_OP_XOR_U32     = 9
SH_OP_SHL_U32_IMM = 10
SH_OP_SHR_U32_IMM = 11
SH_OP_ADD_U32_IMM = 12
SH_OP_AND_U32_IMM = 13
SH_OP_OR_U32_IMM  = 14
SH_OP_STORE_U32   = 15
SH_OP_LOAD_U32    = 16
SH_OP_MOV_REG     = 17
SH_OP_FADD        = 18
SH_OP_FSUB        = 19
SH_OP_FMUL        = 20
SH_OP_FMIN        = 21
SH_OP_FMAX        = 22
SH_OP_FMA         = 23
SH_OP_FNEG        = 24
SH_OP_FABS        = 25
SH_OP_FRCP        = 26
SH_OP_FRSQ        = 27
SH_OP_FSQRT       = 28
SH_OP_FFLOOR      = 29
SH_OP_U32_TO_F32  = 30
SH_OP_F32_TO_U32  = 31
SH_OP_S32_TO_F32  = 32
SH_OP_F32_TO_S32  = 33
SH_OP_IF          = 34
SH_OP_ELSE        = 35
SH_OP_ENDIF       = 36
SH_OP_WHILE_BEGIN      = 37
SH_OP_WHILE_COND       = 38
SH_OP_WHILE_END        = 39
SH_OP_LOAD_SHARED_U32  = 40
SH_OP_STORE_SHARED_U32 = 41
SH_OP_BARRIER          = 42
SH_OP_ATOMIC_ADD_U32   = 43
SH_OP_SHARED_BYTES     = 44
SH_OP_BARY_F           = 45
SH_OP_SAMPLE_TEX2D     = 46
SH_OP_FSIN             = 47
SH_OP_FCOS             = 48
SH_OP_FEXP2            = 49
SH_OP_FLOG2            = 50
SH_OP_FFRACT           = 51
SH_OP_SELECT           = 52
SH_OP_F16_LO_TO_F32    = 53
SH_OP_F16_HI_TO_F32    = 54
SH_OP_PACK_F16         = 55
SH_OP_DDX              = 56
SH_OP_DDY              = 57
SH_OP_CMP              = 58
SH_OP_FADD_IMM         = 59
SH_OP_FSUB_IMM         = 60
SH_OP_FMUL_IMM         = 61
SH_OP_FMIN_IMM         = 62
SH_OP_FMAX_IMM         = 63
SH_OP_FRSUB_IMM        = 64
SH_OP_FMAMK            = 65
SH_OP_FMAAK            = 66
SH_OP_FNMA             = 67
SH_OP_FSIN_TURN        = 68
SH_OP_FCOS_TURN        = 69
SH_OP_FS_OUT           = 70
SH_OP_ATOMIC_ADD_F32   = 71
SH_OP_ATOMIC_CAS_U32   = 72
SH_OP_VS_EXPORT_PRIM_ID = 73
SH_OP_BFE_U32           = 74
SH_OP_UNPACK_UNORM4X8_F32 = 75
SH_OP_PACK_UNORM4X8_F32 = 76
SH_OP_FSAT              = 77
SH_OP_DISCARD           = 91
SH_OP_SHR_S32_IMM       = 78
SH_OP_MIN_U32           = 79
SH_OP_MAX_U32           = 80
SH_OP_MIN_S32           = 81
SH_OP_MAX_S32           = 82
SH_OP_LOAD_PC_U32       = 83
SH_OP_LOAD_BDA_U32      = 89
SH_OP_STORE_BDA_U32     = 90
SH_SCRATCH_BASE         = 248
SH_MAX_SHARED_BYTES    = 32768

SH_ALIAS_VREG = 0
SH_ALIAS_BUF  = 1
SH_ALIAS_UNIF = 2
SH_ALIAS_TEX  = 3

// ShaderDecl record (128 bytes, stored in State.shaders)
SD_MOD       = 0
SD_NAME      = 8
SD_LOCAL_X   = 16
SD_LOCAL_Y   = 24
SD_LOCAL_Z   = 32
SD_NUM_BUFS  = 40
SD_STAGE     = 44               // u32: 0=compute, 1=vertex, 2=fragment
SD_OPS       = 48
SD_OP_LEN    = 56
SD_FILE      = 64               // source file path (char*)
SD_LINE      = 72               // shader decl header line
SD_EXP_ID    = 80               // expansion_id at shader decl site
SD_OP_LINES  = 88               // u32* parallel array of 1-based line numbers per IR op
SD_ALIASES   = 96               // ShAlias* array (for let alias @ vN names)
SD_ALIAS_LEN = 104              // u64 count of aliases
SD_RDNA2_ONLY = 112
SD_SIZE      = 128

// GPU target IDs for Defogger SHADERS table
GPU_TGT_SHADER_IR = 1
GPU_TGT_IR3       = 2
GPU_TGT_RDNA2     = 3
GPU_TGT_RDNA3     = 4
GPU_TGT_SPIRV10   = 5
GPU_TGT_APPLE_MSL   = 6
GPU_TGT_INTEL_XE    = 7
GPU_TGT_NVIDIA_SM80 = 8
GPU_TGT_NVIDIA_SM30 = 9
GPU_TGT_NVIDIA_SM35 = 10
GPU_TGT_NVIDIA_SM50 = 11
GPU_TGT_INTEL_GEN9  = 12
GPU_TGT_INTEL_GEN12 = 13
GPU_TGT_INTEL_XE2   = 14
GPU_TGT_DXIL        = 15
GPU_TGT_CPU_SSE2    = 16
GPU_TGT_CPU_AVX2    = 17
GPU_TGT_CPU_NEON    = 18

// ShAlias entry (24 bytes)
SA_NAME  = 0
SA_KIND  = 8
SA_INDEX = 16
SA_SIZE  = 24

// ShaderMeta (96 bytes)
SMETA_SIZE       = 0
SMETA_INSTRLEN   = 8
SMETA_FULLREGS   = 16
SMETA_CONSTVEC4S = 24
SMETA_BUF_CBASE  = 32
SMETA_USER_CBASE = 40
SMETA_OP_COUNT   = 48
SMETA_NUM_BUFS   = 56
SMETA_LOCAL_X    = 64
SMETA_LOCAL_Y    = 72
SMETA_LOCAL_Z    = 80
SMETA_BSTACK     = 88
SMETA_TOTAL      = 96

// ir3 constants (matching src/shader.c & std/gpu/adreno/ir3.asm)
IR3_V0_BASE      = 4
IR3_SCR0_LO      = 20
IR3_SCR0_HI      = 36
IR3_WGID_X       = 192
IR3_P0_X         = 248
IR3_FULL_REGS_LO = 6
IR3_FULL_REGS_HI = 10
IR3_ALIGN        = 16

IR3_TYPE_F32     = 1
IR3_TYPE_U32     = 3
IR3_TYPE_S32     = 5

IR3_ADD_F        = 0
IR3_MIN_F        = 1
IR3_MAX_F        = 2
IR3_MUL_F        = 3
IR3_CMPS_F       = 5
IR3_ABSNEG_F     = 6
IR3_FLOOR_F      = 9
IR3_ADD_U        = 16
IR3_SUB_U        = 18
IR3_CMPS_U       = 20
IR3_CMPS_S       = 21
IR3_AND_B        = 28
IR3_OR_B         = 29
IR3_XOR_B        = 31
IR3_MUL_U24      = 48
IR3_MULL_U       = 50
IR3_SHL_B        = 54
IR3_SHR_B        = 55

IR3_CAT4_RCP     = 0
IR3_CAT4_RSQ     = 1
IR3_CAT4_SQRT    = 6

IR3_CF_IF         = 1
IR3_CF_IF_ELSE    = 2
IR3_CF_WHILE_HDR  = 3
IR3_CF_WHILE_COND = 4

// ShEvalConstArgs (64 bytes, caller-owned parameter record for eval_const)
SECA_TOKS      = 0
SECA_NTOKS     = 8
SECA_POS_PTR   = 16
SECA_FILE      = 24
SECA_MID       = 32
SECA_SCOPE     = 40
SECA_ALIASES   = 48
SECA_ALIAS_LEN = 56
SECA_SIZE      = 64

// ShOpBuf (40 bytes, embedded in parse_decl frame for push_op)
SOB_OPS      = 0
SOB_LEN      = 8
SOB_CAP      = 16
SOB_LINES    = 24
SOB_CUR_LINE = 32
SOB_SIZE     = 40

// ShAliasBuf (24 bytes, embedded in parse_decl frame for push_alias)
SAB_BUF  = 0
SAB_LEN  = 8
SAB_CAP  = 16
SAB_SIZE = 24

// EmitAsArgs (96 bytes, caller-owned parameter record for emit_as)
EAA_MID        = 0
EAA_SCOPE      = 8
EAA_BITS       = 16
EAA_TARGET_MOD = 24
EAA_SH_NAME    = 32
EAA_TOKS       = 40
EAA_NTOKS      = 48
EAA_POS_PTR    = 56
EAA_FILE       = 64
EAA_LINE       = 72
EAA_PREV_LBL   = 80
EAA_CUR_REGION = 88
EAA_SIZE       = 96

// ---- Contracts for all 15 portable routines (15/15 proven on both ABIs) ----
contract eval_const
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_decl
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract emit_as
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract ptr
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.ret0, flags
	stack_max 0
	stack_net 0
end

contract find_decl
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
	stack_max 64
	stack_net 0
end

contract parse_raw_vreg
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract is_sh_reserved
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, flags
	stack_max 48
	stack_net 0
end

contract find_alias
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
	stack_max 64
	stack_net 0
end

contract resolve_vreg
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, flags
	stack_max 112
	stack_net 0
end

contract at_eol
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, flags
	stack_max 32
	stack_net 0
end

contract skip_line
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, flags
	stack_max 64
	stack_net 0
end

contract expr_uses_binding
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, flags
	stack_net 0
end

contract push_op
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 208
	stack_net 0
end

contract push_alias
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract lower_target
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 3072
	stack_net 0
end

contract _has_v2_ops
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _resolve_scratch_vregs
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _lower_v2_target
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 2560
	stack_net 0
end

align 4
// ptr(abi.arg0=idx) -> abi.ret0=ShaderDecl*
ptr:
	do
		let idx @ abi.arg0, base @ abi.arg1, res @ abi.ret0
		base = mem64[state + sapphire.ST_SHADERS]
		idx <<= 7               // * 128 (SD_SIZE)
		idx += base
		res := idx
		ret
	end

// find_decl(abi.arg0=mod_idx, abi.arg1=name) -> abi.ret0=idx or -1
find_decl:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, tmp @ abi.t0
		let mod_idx @ abi.s0, name @ abi.s1, slen @ abi.s2, idx @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			mod_idx = a0
			name = a1
			slen = mem64[state + sapphire.ST_SHADER_LEN]
			idx = 0
			while idx <s slen do
				a0 = idx
				invoke ptr
				tmp = mem64[r0 + SD_MOD]
				if tmp == mod_idx then
					a0 = mem64[r0 + SD_NAME]
					a1 = name
					invoke sys.streq
					if r0 ~= 0 then
						r0 = idx
						goto .fd_ret
					end
				end
				idx += 1
			end
			r0 = -1
			.fd_ret:
		end
		ret
	end

// parse_raw_vreg(abi.arg0=cstr) -> abi.ret0=0..127 or -1
parse_raw_vreg:
	do
		let s @ abi.arg0, c1 @ abi.arg1, val @ abi.arg2, c2 @ abi.arg3
		let c3 @ abi.arg4, ten @ abi.arg5, c4 @ abi.t0, res @ abi.ret0
		assert_distinct s, c1, val, c2, c3, ten, c4
		if s == 0 then
			goto .prv_no
		end
		c1 = mem8[s]
		if c1 ~= 'v' then
			if c1 ~= 'V' then
				goto .prv_no
			end
		end
		c1 = mem8[s + 1]
		if c1 <s '0' then
			goto .prv_no
		end
		if c1 >s '9' then
			goto .prv_no
		end
		val = c1
		val -= '0'
		c2 = mem8[s + 2]
		if c2 == 0 then
			goto .prv_ok
		end
		if val == 0 then
			goto .prv_no        // reject leading zero like v01
		end
		if c2 <s '0' then
			goto .prv_no
		end
		if c2 >s '9' then
			goto .prv_no
		end
		c3 = mem8[s + 3]
		ten = 10
		val:32 *= ten:32
		c2 -= '0'
		val:32 += c2:32
		if c3 ~= 0 then
			if c3 <s '0' then
				goto .prv_no
			end
			if c3 >s '9' then
				goto .prv_no
			end
			c4 = mem8[s + 4]
			if c4 ~= 0 then
				goto .prv_no
			end
			val:32 *= ten:32
			c3 -= '0'
			val:32 += c3:32
		end
		if val:32 >=u SH_VREG_MAX then
			goto .prv_no
		end
		.prv_ok:
		res = val
		ret
		.prv_no:
		res = -1
		ret
	end

// is_sh_reserved(abi.arg0=cstr) -> abi.ret0=1/0
is_sh_reserved:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let sptr @ abi.s0, tbl @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			sptr = a0
			invoke parse_raw_vreg
			if r0 >=s 0 then
				r0 = 1
				goto .isr_ret
			end
			addr.near @tbl, sh_res_tbl
			.isr_lp:
			a1 = mem64[tbl]
			if a1 == 0 then
				r0 = 0
				goto .isr_ret
			end
			addr.near @a2, sh_res_tbl
			a1 += a2
			tbl += 8
			a0 = sptr
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = 1
				goto .isr_ret
			end
			goto .isr_lp
			.isr_ret:
		end
		ret
	end

// find_alias(abi.arg0=arr, abi.arg1=n, abi.arg2=name, abi.arg3=kind_or_neg1) -> abi.ret0=index or -1
find_alias:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, tmp @ abi.t0
		let cur @ abi.s0, rem @ abi.s1, name @ abi.s2, kind @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			cur = a0
			rem = a1
			name = a2
			kind = a3
			while rem >s 0 do
				if kind >=s 0 then
					tmp = mem64[cur + SA_KIND]
					if tmp ~= kind then
						goto .fa_nx
					end
				end
				a0 = mem64[cur + SA_NAME]
				a1 = name
				invoke sys.streq
				if r0 ~= 0 then
					r0 = mem64[cur + SA_INDEX]
					goto .fa_ret
				end
				.fa_nx:
				cur += SA_SIZE
				rem -= 1
			end
			r0 = -1
			.fa_ret:
		end
		ret
	end

// resolve_vreg(abi.arg0=arr, abi.arg1=n, abi.arg2=name) -> abi.ret0=0..127 or -1
resolve_vreg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let arr @ abi.s0, cnt @ abi.s1, name @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			arr = a0
			cnt = a1
			name = a2
			a0 = name
			invoke parse_raw_vreg
			if r0 <s 0 then
				a0 = arr
				a1 = cnt
				a2 = name
				a3 = SH_ALIAS_VREG
				invoke find_alias
			end
		end
		ret
	end

// at_eol(abi.arg0=toks, abi.arg1=ntoks, abi.arg2=pos) -> abi.ret0=1/0
at_eol:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, tk @ abi.t0
		frame save abi.lr, align 16
			if a2 >=s a1 then
				r0 = 1
				goto .ae_ret
			end
			a1 = a2
			invoke lexer.tok_ptr
			tk = mem64[r0 + sapphire.TK_KIND]
			if tk == 0 then
				r0 = 1
				goto .ae_ret
			end
			if tk == sapphire.TOK_NEWLINE then
				r0 = 1
				goto .ae_ret
			end
			r0 = 0
			.ae_ret:
		end
		ret
	end

// skip_line(abi.arg0=toks, abi.arg1=ntoks, abi.arg2=pos_ptr)
skip_line:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, tk @ abi.t0
		let toks @ abi.s0, ntoks @ abi.s1, pos_p @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			toks = a0
			ntoks = a1
			pos_p = a2
			.sl_lp:
			a1 = mem64[pos_p]
			if a1 >=s ntoks then
				goto .sl_done
			end
			a0 = toks
			invoke lexer.tok_ptr
			tk = mem64[r0 + sapphire.TK_KIND]
			if tk == 0 then
				goto .sl_done
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			if tk == sapphire.TOK_NEWLINE then
				goto .sl_done
			end
			goto .sl_lp
			.sl_done:
		end
		ret
	end

// expr_uses_binding(abi.arg0=expr, abi.arg1=aliases_buf, abi.arg2=alias_len) -> abi.ret0=1/0
expr_uses_binding:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, tmp @ abi.t0
		let ex @ abi.s0, abuf @ abi.s1, alen @ abi.s2
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ex = a0
			abuf = a1
			alen = a2
			tmp:32 = mem32[ex + sapphire.EX_KIND]
			if tmp == sapphire.EXPR_SYM then
				a0 = mem64[ex + sapphire.EX_B]
				if a0 == 0 then
					r0 = 0
					goto .seb_ret
				end
				invoke parse_raw_vreg
				if r0 >=s 0 then
					r0 = 1
					goto .seb_ret
				end
				if abuf == 0 then
					r0 = 0
					goto .seb_ret
				end
				a0 = abuf
				a1 = alen
				a2 = mem64[ex + sapphire.EX_B]
				a3 = -1
				invoke find_alias
				if r0 >=s 0 then
					r0 = 1
				else
					r0 = 0
				end
				goto .seb_ret
			end
			if tmp == sapphire.EXPR_UNARY then
				a0 = mem64[ex + sapphire.EX_A]
				a1 = abuf
				a2 = alen
				invoke expr_uses_binding
				goto .seb_ret
			end
			if tmp == sapphire.EXPR_BINARY then
				a0 = mem64[ex + sapphire.EX_A]
				a1 = abuf
				a2 = alen
				invoke expr_uses_binding
				if r0 ~= 0 then
					r0 = 1
					goto .seb_ret
				end
				a0 = mem64[ex + sapphire.EX_B]
				a1 = abuf
				a2 = alen
				invoke expr_uses_binding
				goto .seb_ret
			end
			r0 = 0
			.seb_ret:
		end
		ret
	end

// eval_const(abi.arg0=ShEvalConstArgs*) -> (abi.ret0=lo, abi.arg1=hi, abi.arg2=ok)
eval_const:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let seca @ abi.s0, ex @ abi.s1
		assert_distinct r0, a1, a2
		frame save abi.lr, abi.s0, abi.s1, align 16
			seca = a0
			a0 = mem64[seca + SECA_TOKS]
			a1 = mem64[seca + SECA_NTOKS]
			a2 = mem64[seca + SECA_POS_PTR]
			a3 = mem64[seca + SECA_FILE]
			invoke expr.parse
			if r0 == 0 then
				goto .sec_fail
			end
			ex = r0
			a0 = ex
			a1 = mem64[seca + SECA_ALIASES]
			a2 = mem64[seca + SECA_ALIAS_LEN]
			invoke expr_uses_binding
			if r0 ~= 0 then
				goto .sec_fail
			end
			a0 = ex
			a1 = mem64[seca + SECA_MID]
			a2 = mem64[seca + SECA_SCOPE]
			invoke core.eval_layout_int
			goto .sec_ret
			.sec_fail:
			r0 = 0
			a1 = 0
			a2 = 0
			.sec_ret:
		end
		ret
	end

// push_op(abi.arg0=ShOpBuf*, abi.arg1=op, abi.arg2=dst, abi.arg3=src0, abi.arg4=src1, abi.arg5=imm32) -> abi.ret0=1
push_op:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let sob @ abi.s0, nlen @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(sp_op: u64, sp_dst: u64, sp_s0: u64, sp_s1: u64, sp_imm: u64), align 16
			sob = a0
			t0 = mem64[sob + SOB_LEN]
			t1 = mem64[sob + SOB_CAP]
			if t0 >=s t1 then
				mem64[stack + frame.sp_op] = a1
				mem64[stack + frame.sp_dst] = a2
				mem64[stack + frame.sp_s0] = a3
				mem64[stack + frame.sp_s1] = a4
				mem64[stack + frame.sp_imm] = a5
				// Grow ops_buf: new_cap = cap * 2
				t1 <<= 1
				mem64[sob + SOB_CAP] = t1
				a0 = t1
				a0 <<= 3
				invoke sys.alloc
				a1 = mem64[sob + SOB_OPS]
				nlen = mem64[sob + SOB_LEN]
				t0 = 0
				while t0 <s nlen do
					t1 = mem64[a1 + t0 * 8]
					mem64[r0 + t0 * 8] = t1
					t0 += 1
				end
				mem64[sob + SOB_OPS] = r0
				// Grow parallel op_lines_buf (u32[new_cap])
				a0 = mem64[sob + SOB_CAP]
				a0 <<= 2
				invoke sys.alloc
				a1 = mem64[sob + SOB_LINES]
				t0 = 0
				while t0 <s nlen do
					t1 = mem32[a1 + t0 * 4]
					mem32[r0 + t0 * 4] = t1
					t0 += 1
				end
				mem64[sob + SOB_LINES] = r0
				a1 = mem64[stack + frame.sp_op]
				a2 = mem64[stack + frame.sp_dst]
				a3 = mem64[stack + frame.sp_s0]
				a4 = mem64[stack + frame.sp_s1]
				a5 = mem64[stack + frame.sp_imm]
				t0 = nlen
			end
			t1 = t0
			t1 <<= 3
			a0 = mem64[sob + SOB_OPS]
			a0 += t1
			mem8[a0 + 0] = a1
			mem8[a0 + 1] = a2
			mem8[a0 + 2] = a3
			mem8[a0 + 3] = a4
			mem32[a0 + 4] = a5
			a0 = mem64[sob + SOB_LINES]
			t1 = mem64[sob + SOB_CUR_LINE]
			mem32[a0 + t0 * 4] = t1
			t0 += 1
			mem64[sob + SOB_LEN] = t0
			r0 = 1
		end
		ret
	end

// push_alias(abi.arg0=ShAliasBuf*, abi.arg1=name, abi.arg2=kind, abi.arg3=index)
push_alias:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let sab @ abi.s0, nlen @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(sp_name: u64, sp_kind: u64, sp_idx: u64), align 16
			sab = a0
			t0 = mem64[sab + SAB_LEN]
			t1 = mem64[sab + SAB_CAP]
			if t0 >=s t1 then
				mem64[stack + frame.sp_name] = a1
				mem64[stack + frame.sp_kind] = a2
				mem64[stack + frame.sp_idx] = a3
				t1 <<= 1
				mem64[sab + SAB_CAP] = t1
				a0 = t1
				a1 = SA_SIZE
				a0 *= a1
				invoke sys.alloc
				a1 = mem64[sab + SAB_BUF]
				nlen = mem64[sab + SAB_LEN]
				a2 = r0
				t0 = 0
				while t0 <s nlen do
					t1 = mem64[a1 + 0]
					mem64[a2 + 0] = t1
					t1 = mem64[a1 + 8]
					mem64[a2 + 8] = t1
					t1 = mem64[a1 + 16]
					mem64[a2 + 16] = t1
					a1 += SA_SIZE
					a2 += SA_SIZE
					t0 += 1
				end
				mem64[sab + SAB_BUF] = r0
				a1 = mem64[stack + frame.sp_name]
				a2 = mem64[stack + frame.sp_kind]
				a3 = mem64[stack + frame.sp_idx]
				t0 = nlen
			end
			a4 = mem64[sab + SAB_BUF]
			a5 = SA_SIZE
			t1 = t0
			t1 *= a5
			a4 += t1
			mem64[a4 + SA_NAME] = a1
			mem64[a4 + SA_KIND] = a2
			mem64[a4 + SA_INDEX] = a3
			t0 += 1
			mem64[sab + SAB_LEN] = t0
		end
		ret
	end

// ============================================================================
// parse_decl(abi.arg0=mid, abi.arg1=scope, abi.arg2=toks, abi.arg3=ntoks, abi.arg4=pos_ptr, abi.arg5=file)
// Parses `shader <compute|vertex|fragment> <name> ... end` and stores ShaderDecl.
// ============================================================================
parse_decl:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let toks @ abi.s0, ntoks @ abi.s1, pos_p @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mid: u64, scope: u64, file: u64, sh_name: u64, kw_line: u64, decl_exp: u64, num_bufs: u64, shared_b: u64, stage: u64, had_err: u64, closed: u64, cf_depth: u64, tmp0: u64, tmp1: u64, tmp2: u64, tmp3: u64, lline: u64, sign_m: u64, probe: u64, imm_v: u64, lo_v: u64, hi_v: u64, local_dim: u64[3], cf_stack: u8[32], sob: u64[5], sab: u64[3], seca: u64[8], rdna2_only: u64), align 16
			mem64[stack + frame.mid] = a0
			mem64[stack + frame.scope] = a1
			toks = a2
			ntoks = a3
			pos_p = a4
			mem64[stack + frame.file] = a5
			t0 = mem64[state + sapphire.ST_CUR_EXP]
			mem64[stack + frame.decl_exp] = t0

			// Initialize invariant fields of ShEvalConstArgs
			mem64[stack + frame.seca + SECA_TOKS] = toks
			mem64[stack + frame.seca + SECA_NTOKS] = ntoks
			mem64[stack + frame.seca + SECA_POS_PTR] = pos_p
			mem64[stack + frame.seca + SECA_FILE] = a5
			mem64[stack + frame.seca + SECA_MID] = a0
			mem64[stack + frame.seca + SECA_SCOPE] = a1
			t0 = 0
			mem64[stack + frame.seca + SECA_ALIASES] = t0
			mem64[stack + frame.seca + SECA_ALIAS_LEN] = t0

			// Capture kw_line & consume 'shader'
			a1 = mem64[pos_p]
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_LINE]
			mem64[stack + frame.kw_line] = t0
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1

			// Expect 'compute', 'vertex', or 'fragment'
			if a1 >=s ntoks then
				goto .pd_hdr_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pd_hdr_err
			end
			sv3 = mem64[r0 + sapphire.TK_TEXT]
			sv4 = 0                  // stage: 0=compute, 1=vertex, 2=fragment
			a0 = sv3
			addr.near @a1, sh_s_compute
			invoke sys.strcaseeq
			if r0 == 0 then
				sv4 = 1
				a0 = sv3
				addr.near @a1, sh_s_vertex
				invoke sys.strcaseeq
				if r0 == 0 then
					sv4 = 2
					a0 = sv3
					addr.near @a1, sh_s_fragment
					invoke sys.strcaseeq
					if r0 == 0 then
						goto .pd_hdr_err
					end
				end
			end
			mem64[stack + frame.stage] = sv4
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1

			// Expect shader <name>
			if a1 >=s ntoks then
				goto .pd_hdr_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pd_hdr_err
			end
			t0 = mem64[r0 + sapphire.TK_TEXT]
			mem64[stack + frame.sh_name] = t0
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1

			// For vertex/fragment stages: local=(1,1,1), shared=0, expect EOL directly
			if sv4 ~= 0 then
				t0 = 1
				mem64[stack + frame.local_dim + 0] = t0
				mem64[stack + frame.local_dim + 8] = t0
				mem64[stack + frame.local_dim + 16] = t0
				t0 = 0
				mem64[stack + frame.shared_b] = t0
				goto .pd_hdr_eol
			end

			// Expect ',' 'local' '=' '('
			if a1 >=s ntoks then
				goto .pd_hdr_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_COMMA then
				goto .pd_hdr_err
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1

			if a1 >=s ntoks then
				goto .pd_hdr_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pd_hdr_err
			end
			a0 = mem64[r0 + sapphire.TK_TEXT]
			addr.near @a1, sh_s_local
			invoke sys.strcaseeq
			if r0 == 0 then
				goto .pd_hdr_err
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1

			if a1 >=s ntoks then
				goto .pd_hdr_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_EQ then
				goto .pd_hdr_err
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1

			if a1 >=s ntoks then
				goto .pd_hdr_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_LPAREN then
				goto .pd_hdr_err
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1

			// Parse 3 local dimensions: lx, ly, lz
			sv3 = 0                  // d = 0..2
			.pd_dim_lp:
			addr_stack @a0, frame.seca
			invoke eval_const
			if a2 == 0 then
				goto .pd_hdr_err
			end
			if a1 ~= 0 then
				goto .pd_hdr_err
			end
			if r0 == 0 then
				goto .pd_hdr_err
			end
			if r0 >u 1024 then
				goto .pd_hdr_err
			end
			addr_stack @t0, frame.local_dim
			mem64[t0 + sv3 * 8] = r0
			if sv3 >=s 2 then
				goto .pd_dim_end
			end
			a1 = mem64[pos_p]
			if a1 >=s ntoks then
				goto .pd_hdr_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_COMMA then
				goto .pd_hdr_err
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			sv3 += 1
			goto .pd_dim_lp
			.pd_dim_end:

			// Validate local_x * local_y * local_z <= 1024
			t0 = mem64[stack + frame.local_dim + 0]
			t1 = mem64[stack + frame.local_dim + 8]
			t0 *= t1
			t1 = mem64[stack + frame.local_dim + 16]
			t0 *= t1
			if t0 >u 1024 then
				goto .pd_hdr_err
			end

			// Expect ')', optional `, shared=<bytes>`, and EOL
			a1 = mem64[pos_p]
			if a1 >=s ntoks then
				goto .pd_hdr_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_RPAREN then
				goto .pd_hdr_err
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			t0 = 0
			mem64[stack + frame.shared_b] = t0

			// Optional `, shared=<expr>`
			a0 = toks
			a1 = ntoks
			a2 = mem64[pos_p]
			invoke at_eol
			if r0 == 0 then
				a1 = mem64[pos_p]
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_hdr_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_hdr_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_hdr_err
				end
				a0 = mem64[r0 + sapphire.TK_TEXT]
				addr.near @a1, sh_s_shared
				invoke sys.strcaseeq
				if r0 == 0 then
					goto .pd_hdr_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_hdr_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_EQ then
					goto .pd_hdr_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				addr_stack @a0, frame.seca
				invoke eval_const
				if a2 == 0 then
					goto .pd_hdr_err
				end
				if a1 ~= 0 then
					goto .pd_hdr_err
				end
				t0 = r0
				t0 &= 3
				if t0 ~= 0 then
					goto .pd_hdr_err
				end
				movi @t1, SH_MAX_SHARED_BYTES
				if r0 >u t1 then
					goto .pd_hdr_err
				end
				mem64[stack + frame.shared_b] = r0
			end

			.pd_hdr_eol:
			a0 = toks
			a1 = ntoks
			a2 = mem64[pos_p]
			invoke at_eol
			if r0 == 0 then
				goto .pd_hdr_err
			end
			a0 = toks
			a1 = ntoks
			a2 = pos_p
			invoke skip_line

			// Allocate ops_buf, parallel op_lines_buf, and aliases_buf
			a0 = SH_OPS_INIT * 8
			invoke sys.alloc
			mem64[stack + frame.sob + SOB_OPS] = r0
			t0 = 0
			mem64[stack + frame.sob + SOB_LEN] = t0
			mem64[stack + frame.rdna2_only] = t0
			t0 = SH_OPS_INIT
			mem64[stack + frame.sob + SOB_CAP] = t0
			a0 = SH_OPS_INIT * 4
			invoke sys.alloc
			mem64[stack + frame.sob + SOB_LINES] = r0
			t0 = mem64[stack + frame.kw_line]
			mem64[stack + frame.sob + SOB_CUR_LINE] = t0

			a0 = SH_ALIAS_INIT * SA_SIZE
			invoke sys.alloc
			mem64[stack + frame.sab + SAB_BUF] = r0
			t0 = 0
			mem64[stack + frame.sab + SAB_LEN] = t0
			t0 = SH_ALIAS_INIT
			mem64[stack + frame.sab + SAB_CAP] = t0

			t0 = 0
			mem64[stack + frame.num_bufs] = t0
			mem64[stack + frame.had_err] = t0
			mem64[stack + frame.closed] = t0
			mem64[stack + frame.cf_depth] = t0

			// If shared_bytes > 0, emit SH_OP_SHARED_BYTES as op 0
			a5 = mem64[stack + frame.shared_b]
			if a5 ~= 0 then
				addr_stack @a0, frame.sob
				a1 = SH_OP_SHARED_BYTES
				a2 = 0
				a3 = 0
				a4 = 0
				invoke push_op
			end

			// ---- Body statement loop ----
			.pd_body:
			a1 = mem64[pos_p]
			if a1 >=s ntoks then
				goto .pd_body_done
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == 0 then
				goto .pd_body_done
			end
			if t0 == sapphire.TOK_NEWLINE then
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				goto .pd_body
			end

			t1 = mem64[r0 + sapphire.TK_LINE]
			mem64[stack + frame.lline] = t1
			mem64[stack + frame.sob + SOB_CUR_LINE] = t1
			if t0 == sapphire.TOK_LPAREN then
				goto .pd_tuple_sample
			end
			if t0 ~= sapphire.TOK_IDENT then
				goto .pd_line_err
			end
			sv3 = mem64[r0 + sapphire.TK_TEXT]     // kw

			// Check `end` (at EOL): closes innermost if/while when cf_depth > 0, else closes shader
			a0 = sv3
			addr.near @a1, sh_s_end
			invoke sys.streq
			if r0 ~= 0 then
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				a2 += 1
				invoke at_eol
				if r0 ~= 0 then
					a0 = toks
					a1 = ntoks
					a2 = pos_p
					invoke skip_line
					t0 = mem64[stack + frame.cf_depth]
					if t0 == 0 then
						t0 = 1
						mem64[stack + frame.closed] = t0
						goto .pd_body_done
					end
					t0 -= 1
					mem64[stack + frame.cf_depth] = t0
					addr_stack @t1, frame.cf_stack
					a1 = mem8[t1 + t0]
					if a1 == 3 then
						a1 = SH_OP_WHILE_END
					else
						a1 = SH_OP_ENDIF
					end
					addr_stack @a0, frame.sob
					a2 = 0
					a3 = 0
					a4 = 0
					a5 = 0
					invoke push_op
					goto .pd_body
				end
			end

			// Check `else` (at EOL)
			a0 = sv3
			addr.near @a1, sh_s_else
			invoke sys.streq
			if r0 ~= 0 then
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				a2 += 1
				invoke at_eol
				if r0 ~= 0 then
					a0 = toks
					a1 = ntoks
					a2 = pos_p
					invoke skip_line
					t0 = mem64[stack + frame.cf_depth]
					if t0 == 0 then
						goto .pd_line_err_noskip
					end
					t0 -= 1
					addr_stack @t1, frame.cf_stack
					a1 = mem8[t1 + t0]
					if a1 ~= 1 then
						goto .pd_line_err_noskip
					end
					a1 = 2
					mem8[t1 + t0] = a1
					addr_stack @a0, frame.sob
					a1 = SH_OP_ELSE
					a2 = 0
					a3 = 0
					a4 = 0
					a5 = 0
					invoke push_op
					goto .pd_body
				end
			end

			// Check `if` or `while`: <if|while> <u32|f32|s32> <a> <cmp> <b> <then|do>
			a0 = sv3
			addr.near @a1, sh_s_if
			invoke sys.streq
			if r0 ~= 0 then
				t0 = 0
				goto .pd_cf_common
			end
			a0 = sv3
			addr.near @a1, sh_s_while
			invoke sys.streq
			if r0 ~= 0 then
				t0 = 1
				goto .pd_cf_common
			end
			goto .pd_not_cf

			.pd_cf_common:
			mem64[stack + frame.tmp0] = t0      // 0=if, 1=while, 0x10000|dst=cmp expr
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			if t0 <u 2 then
				t1 = mem64[stack + frame.cf_depth]
				if t1 >=u SH_CF_MAX_DEPTH then
					goto .pd_line_err
				end
			end
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pd_line_err
			end
			sv4 = mem64[r0 + sapphire.TK_TEXT]
			a0 = sv4
			addr.near @a1, sh_s_u32
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = SH_CMPTYPE_U32
			else
				a0 = sv4
				addr.near @a1, sh_s_f32
				invoke sys.strcaseeq
				if r0 ~= 0 then
					t0 = SH_CMPTYPE_F32
				else
					a0 = sv4
					addr.near @a1, sh_s_s32
					invoke sys.strcaseeq
					if r0 == 0 then
						goto .pd_line_err
					end
					t0 = SH_CMPTYPE_S32
				end
			end
			mem64[stack + frame.tmp1] = t0      // cmptype
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pd_line_err
			end
			a2 = mem64[r0 + sapphire.TK_TEXT]
			a0 = mem64[stack + frame.sab + SAB_BUF]
			a1 = mem64[stack + frame.sab + SAB_LEN]
			invoke resolve_vreg
			if r0 <s 0 then
				goto .pd_line_err
			end
			mem64[stack + frame.tmp2] = r0      // lhs_v
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_LT then
				t1 = SH_CMP_LT
				goto .cf_cmp1
			end
			if t0 == sapphire.TOK_LE then
				t1 = SH_CMP_LE
				goto .cf_cmp1
			end
			if t0 == sapphire.TOK_GT then
				t1 = SH_CMP_GT
				goto .cf_cmp1
			end
			if t0 == sapphire.TOK_GE then
				t1 = SH_CMP_GE
				goto .cf_cmp1
			end
			if t0 == sapphire.TOK_EQEQ then
				t1 = SH_CMP_EQ
				goto .cf_cmp1
			end
			if t0 == sapphire.TOK_NEQ then
				t1 = SH_CMP_NE
				goto .cf_cmp1
			end
			if t0 ~= sapphire.TOK_BANG then
				goto .pd_line_err
			end
			a1 = mem64[pos_p]
			a1 += 1
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_EQ then
				goto .pd_line_err
			end
			a1 = mem64[pos_p]
			a1 += 2
			mem64[pos_p] = a1
			t1 = SH_CMP_NE
			goto .cf_cmp_ok
			.cf_cmp1:
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			.cf_cmp_ok:
			t0 = mem64[stack + frame.tmp1]      // cmptype
			t0 <<= 8
			t1 |= t0
			mem64[stack + frame.tmp1] = t1      // imm32 = cmp | (cmptype << 8)
			// Parse rhs_v
			a1 = mem64[pos_p]
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pd_line_err
			end
			a2 = mem64[r0 + sapphire.TK_TEXT]
			a0 = mem64[stack + frame.sab + SAB_BUF]
			a1 = mem64[stack + frame.sab + SAB_LEN]
			invoke resolve_vreg
			if r0 <s 0 then
				goto .pd_line_err
			end
			mem64[stack + frame.tmp3] = r0      // rhs_v
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			// Check if this is `vD = cmp <type> <vA> <op> <vB>` (0x10000 | dst_v)
			t0 = mem64[stack + frame.tmp0]
			if t0 >=u 2 then
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sob
				a1 = SH_OP_CMP
				a2 = mem64[stack + frame.tmp0]
				a2 &= 0xff
				a3 = mem64[stack + frame.tmp2]
				a4 = mem64[stack + frame.tmp3]
				a5 = mem64[stack + frame.tmp1]
				invoke push_op
				goto .pd_body
			end
			// Expect 'then' (if) or 'do' (while) + EOL
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pd_line_err
			end
			a0 = mem64[r0 + sapphire.TK_TEXT]
			t0 = mem64[stack + frame.tmp0]
			if t0 == 0 then
				addr.near @a1, sh_s_then
			else
				addr.near @a1, sh_s_do
			end
			invoke sys.streq
			if r0 == 0 then
				goto .pd_line_err
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			a0 = toks
			a1 = ntoks
			a2 = mem64[pos_p]
			invoke at_eol
			if r0 == 0 then
				goto .pd_line_err
			end
			a0 = toks
			a1 = ntoks
			a2 = pos_p
			invoke skip_line
			// Push CF frame and emit IR ops
			t0 = mem64[stack + frame.cf_depth]
			addr_stack @t1, frame.cf_stack
			a2 = mem64[stack + frame.tmp0]
			if a2 == 0 then
				a3 = 1
				mem8[t1 + t0] = a3
				t0 += 1
				mem64[stack + frame.cf_depth] = t0
				addr_stack @a0, frame.sob
				a1 = SH_OP_IF
				a2 = 0
				a3 = mem64[stack + frame.tmp2]
				a4 = mem64[stack + frame.tmp3]
				a5 = mem64[stack + frame.tmp1]
				invoke push_op
				goto .pd_body
			end
			a3 = 3
			mem8[t1 + t0] = a3
			t0 += 1
			mem64[stack + frame.cf_depth] = t0
			addr_stack @a0, frame.sob
			a1 = SH_OP_WHILE_BEGIN
			a2 = 0
			a3 = 0
			a4 = 0
			a5 = 0
			invoke push_op
			addr_stack @a0, frame.sob
			a1 = SH_OP_WHILE_COND
			a2 = 0
			a3 = mem64[stack + frame.tmp2]
			a4 = mem64[stack + frame.tmp3]
			a5 = mem64[stack + frame.tmp1]
			invoke push_op
			goto .pd_body
			.pd_not_cf:

			// Check `end_shader`
			a0 = sv3
			addr.near @a1, sh_s_end_shader
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				t0 = mem64[stack + frame.cf_depth]
				if t0 ~= 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sob
				a1 = SH_OP_END
				a2 = 0
				a3 = 0
				a4 = 0
				a5 = 0
				invoke push_op
				goto .pd_body
			end

			// Check `export_prim_id` (vertex stage only; emits SH_OP_VS_EXPORT_PRIM_ID)
			a0 = sv3
			addr.near @a1, sh_s_exp_pid
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.stage]
				if t0 ~= 1 then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sob
				a1 = SH_OP_VS_EXPORT_PRIM_ID
				a2 = 0
				a3 = 0
				a4 = 0
				a5 = 0
				invoke push_op
				goto .pd_body
			end

			// Check `mrt <0..7>, <rgba|r32u|rgba32f>` (fragment stage only; emits SH_OP_FS_OUT)
			a0 = sv3
			addr.near @a1, sh_s_mrt
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.stage]
				if t0 ~= 2 then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				t0 = mem64[stack + frame.sab + SAB_BUF]
				mem64[stack + frame.seca + SECA_ALIASES] = t0
				t0 = mem64[stack + frame.sab + SAB_LEN]
				mem64[stack + frame.seca + SECA_ALIAS_LEN] = t0
				addr_stack @a0, frame.seca
				invoke eval_const
				if a2 == 0 then
					goto .pd_line_err
				end
				if a1 ~= 0 then
					goto .pd_line_err
				end
				if r0 >=u SH_MRT_MAX_EXT then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp0] = r0      // mrt_idx
				// Reject duplicate MRT slot in this shader
				a2 = mem64[stack + frame.sob + SOB_OPS]
				a3 = mem64[stack + frame.sob + SOB_LEN]
				t0 = 0
				while t0 <u a3 do
					t1 = t0
					t1 <<= 3
					t1 += a2
					a4:32 = mem8[t1 + 0]
					if a4:32 == SH_OP_FS_OUT then
						a5:32 = mem8[t1 + 1]
						if a5 == r0 then
							goto .pd_line_err
						end
					end
					t0 += 1
				end
				a1 = mem64[pos_p]
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				sv4 = mem64[r0 + sapphire.TK_TEXT]
				a0 = sv4
				addr.near @a1, sh_s_rgba
				invoke sys.strcaseeq
				if r0 ~= 0 then
					t0 = SH_MRT_FMT_RGBA_F16
				else
					a0 = sv4
					addr.near @a1, sh_s_r32u
					invoke sys.strcaseeq
					if r0 ~= 0 then
						t0 = SH_MRT_FMT_R32U
					else
						a0 = sv4
						addr.near @a1, sh_s_rgba32f
						invoke sys.strcaseeq
						if r0 ~= 0 then
							t0 = SH_MRT_FMT_RGBA32F
						else
							goto .pd_line_err
						end
					end
				end
				mem64[stack + frame.tmp1] = t0      // fmt
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sob
				a1 = SH_OP_FS_OUT
				a2 = mem64[stack + frame.tmp0]
				a3 = mem64[stack + frame.tmp1]
				a4 = 0
				a5 = 0
				invoke push_op
				goto .pd_body
			end

			// Check `buffer <alias> @ <id>`
			a0 = sv3
			addr.near @a1, sh_s_buffer
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				sv4 = mem64[r0 + sapphire.TK_TEXT]
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = sv4
				invoke is_sh_reserved
				if r0 ~= 0 then
					goto .pd_line_err
				end
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				a2 = sv4
				a3 = -1
				invoke find_alias
				if r0 >=s 0 then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_AT then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				t0 = mem64[stack + frame.sab + SAB_BUF]
				mem64[stack + frame.seca + SECA_ALIASES] = t0
				t0 = mem64[stack + frame.sab + SAB_LEN]
				mem64[stack + frame.seca + SECA_ALIAS_LEN] = t0
				addr_stack @a0, frame.seca
				invoke eval_const
				if a2 == 0 then
					goto .pd_line_err
				end
				if a1 ~= 0 then
					goto .pd_line_err
				end
				if r0 >=u SH_BUF_MAX then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp0] = r0
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sab
				a1 = sv4
				a2 = SH_ALIAS_BUF
				a3 = mem64[stack + frame.tmp0]
				invoke push_alias
				t0 = mem64[stack + frame.tmp0]
				t0 += 1
				t1 = mem64[stack + frame.num_bufs]
				if t0 >u t1 then
					mem64[stack + frame.num_bufs] = t0
				end
				goto .pd_body
			end

			// Check `uniform <alias> @ <slot>`
			a0 = sv3
			addr.near @a1, sh_s_uniform
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				sv4 = mem64[r0 + sapphire.TK_TEXT]
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = sv4
				invoke is_sh_reserved
				if r0 ~= 0 then
					goto .pd_line_err
				end
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				a2 = sv4
				a3 = -1
				invoke find_alias
				if r0 >=s 0 then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_AT then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				t0 = mem64[stack + frame.sab + SAB_BUF]
				mem64[stack + frame.seca + SECA_ALIASES] = t0
				t0 = mem64[stack + frame.sab + SAB_LEN]
				mem64[stack + frame.seca + SECA_ALIAS_LEN] = t0
				addr_stack @a0, frame.seca
				invoke eval_const
				if a2 == 0 then
					goto .pd_line_err
				end
				if a1 ~= 0 then
					goto .pd_line_err
				end
				if r0 >=u SH_UNIF_MAX then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp0] = r0
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sab
				a1 = sv4
				a2 = SH_ALIAS_UNIF
				a3 = mem64[stack + frame.tmp0]
				invoke push_alias
				goto .pd_body
			end

			// Check `texture <alias> @ <slot>` (portable IR field: 0..255).
			a0 = sv3
			addr.near @a1, sh_s_texture
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				sv4 = mem64[r0 + sapphire.TK_TEXT]
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = sv4
				invoke is_sh_reserved
				if r0 ~= 0 then
					goto .pd_line_err
				end
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				a2 = sv4
				a3 = -1
				invoke find_alias
				if r0 >=s 0 then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_AT then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				t0 = mem64[stack + frame.sab + SAB_BUF]
				mem64[stack + frame.seca + SECA_ALIASES] = t0
				t0 = mem64[stack + frame.sab + SAB_LEN]
				mem64[stack + frame.seca + SECA_ALIAS_LEN] = t0
				addr_stack @a0, frame.seca
				invoke eval_const
				if a2 == 0 then
					goto .pd_line_err
				end
				if a1 ~= 0 then
					goto .pd_line_err
				end
				if r0 >=u SH_TEX_MAX then
					addr.near @a2, sh_m_tex_slot
					goto .pd_line_diag
				end
				mem64[stack + frame.tmp0] = r0
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sab
				a1 = sv4
				a2 = SH_ALIAS_TEX
				a3 = mem64[stack + frame.tmp0]
				invoke push_alias
				goto .pd_body
			end

			// Check `let <alias> @ vN [, ...]`
			a0 = sv3
			addr.near @a1, sh_s_let
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				.pd_let_lp:
				a1 = mem64[pos_p]
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				sv4 = mem64[r0 + sapphire.TK_TEXT]
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = sv4
				invoke is_sh_reserved
				if r0 ~= 0 then
					goto .pd_line_err
				end
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				a2 = sv4
				a3 = -1
				invoke find_alias
				if r0 >=s 0 then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_AT then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a0 = mem64[r0 + sapphire.TK_TEXT]
				invoke parse_raw_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a3 = r0
				addr_stack @a0, frame.sab
				a1 = sv4
				a2 = SH_ALIAS_VREG
				invoke push_alias
				a1 = mem64[pos_p]
				if a1 >=s ntoks then
					goto .pd_let_done
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_let_done
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				goto .pd_let_lp
				.pd_let_done:
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				goto .pd_body
			end

			// Check `store32 <buf>[<off>], <val>`
			a0 = sv3
			addr.near @a1, sh_s_store32
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				a3 = SH_ALIAS_BUF
				invoke find_alias
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp0] = r0      // bid
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_LBRACKET then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp1] = r0      // off_v
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_RBRACKET then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				sv4 = r0                             // val_v
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sob
				a1 = SH_OP_STORE_U32
				a2 = mem64[stack + frame.tmp0]
				a3 = mem64[stack + frame.tmp1]
				a4 = sv4
				a5 = 0
				invoke push_op
				goto .pd_body
			end

			// Check `image2d_store(<tex>, <vx>, <vy>, <val_base>)`
			a0 = sv3
			addr.near @a1, sh_s_image2d_store
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_LPAREN then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				a3 = SH_ALIAS_TEX
				invoke find_alias
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp1] = r0      // tex_idx
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp2] = r0      // vx
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp3] = r0      // vy
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				if r0 >=u SH_VREG_MAX - 3 then
					goto .pd_line_err
				end
				sv4 = r0                             // val_base
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_RPAREN then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				t0 = shir.SH_OP_IMAGE2D_STORE
				mem64[stack + frame.rdna2_only] = t0
				addr_stack @a0, frame.sob
				a1 = shir.SH_OP_IMAGE2D_STORE
				a2 = sv4
				a3 = mem64[stack + frame.tmp2]
				a4 = mem64[stack + frame.tmp3]
				a5 = mem64[stack + frame.tmp1]
				invoke push_op
				goto .pd_body
			end

			// Check `store32_bda <lo_vreg>, <hi_vreg>, <imm_byte_off>, <val_vreg>`
			a0 = sv3
			addr.near @a1, sh_s_store32_bda
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp0] = r0
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp1] = r0
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				t0 = mem64[stack + frame.sab + SAB_BUF]
				mem64[stack + frame.seca + SECA_ALIASES] = t0
				t0 = mem64[stack + frame.sab + SAB_LEN]
				mem64[stack + frame.seca + SECA_ALIAS_LEN] = t0
				addr_stack @a0, frame.seca
				invoke eval_const
				if a2 == 0 then
					goto .pd_line_err
				end
				if a1 ~= 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp2] = r0
				a1 = mem64[pos_p]
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				sv4 = r0
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sob
				a1 = SH_OP_STORE_BDA_U32
				a2 = sv4
				a3 = mem64[stack + frame.tmp0]
				a4 = mem64[stack + frame.tmp1]
				a5 = mem64[stack + frame.tmp2]
				invoke push_op
				goto .pd_body
			end

			// Check `store16 <buf>[<off>], <val>` (portable race-free f16 CAS loop)
			a0 = sv3
			addr.near @a1, sh_s_store16
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				a3 = SH_ALIAS_BUF
				invoke find_alias
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp0] = r0
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_LBRACKET then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp1] = r0
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_RBRACKET then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				sv4 = r0
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sob
				a1 = SH_OP_AND_U32_IMM
				a2 = SH_SCRATCH_BASE + 0
				a3 = mem64[stack + frame.tmp1]
				a4 = 0
				movi @a5, 0xFFFFFFFC
				invoke push_op
				addr_stack @a0, frame.sob
				a1 = SH_OP_AND_U32_IMM
				a2 = SH_SCRATCH_BASE + 1
				a3 = mem64[stack + frame.tmp1]
				a4 = 0
				a5 = 2
				invoke push_op
				addr_stack @a0, frame.sob
				a1 = SH_OP_PACK_F16
				a2 = SH_SCRATCH_BASE + 2
				a3 = sv4
				a4 = sv4
				a5 = 0
				invoke push_op
				addr_stack @a0, frame.sob
				a1 = SH_OP_MOV_IMM
				a2 = SH_SCRATCH_BASE + 3
				a3 = 0
				a4 = 0
				movi @a5, 0x0000FFFF
				invoke push_op
				addr_stack @a0, frame.sob
				a1 = SH_OP_MOV_IMM
				a2 = SH_SCRATCH_BASE + 4
				a3 = 0
				a4 = 0
				movi @a5, 0xFFFF0000
				invoke push_op
				addr_stack @a0, frame.sob
				a1 = SH_OP_SELECT
				a2 = SH_SCRATCH_BASE + 5
				a3 = SH_SCRATCH_BASE + 1
				a4 = SH_SCRATCH_BASE + 3
				a5 = SH_SCRATCH_BASE + 4
				invoke push_op
				addr_stack @a0, frame.sob
				a1 = SH_OP_SELECT
				a2 = SH_SCRATCH_BASE + 6
				a3 = SH_SCRATCH_BASE + 1
				a4 = SH_SCRATCH_BASE + 4
				a5 = SH_SCRATCH_BASE + 3
				invoke push_op
				addr_stack @a0, frame.sob
				a1 = SH_OP_AND_U32
				a2 = SH_SCRATCH_BASE + 2
				a3 = SH_SCRATCH_BASE + 2
				a4 = SH_SCRATCH_BASE + 6
				a5 = 0
				invoke push_op
				addr_stack @a0, frame.sob
				a1 = SH_OP_MOV_IMM
				a2 = SH_SCRATCH_BASE + 1
				a3 = 0
				a4 = 0
				a5 = 0
				invoke push_op
				addr_stack @a0, frame.sob
				a1 = SH_OP_MOV_IMM
				a2 = SH_SCRATCH_BASE + 6
				a3 = 0
				a4 = 0
				a5 = 0
				invoke push_op
				addr_stack @a0, frame.sob
				a1 = SH_OP_WHILE_BEGIN
				a2 = 0
				a3 = 0
				a4 = 0
				a5 = 0
				invoke push_op
				addr_stack @a0, frame.sob
				a1 = SH_OP_WHILE_COND
				a2 = 0
				a3 = SH_SCRATCH_BASE + 1
				a4 = SH_SCRATCH_BASE + 6
				a5 = SH_CMP_EQ | (SH_CMPTYPE_U32 << 8)
				invoke push_op
				addr_stack @a0, frame.sob
				a1 = SH_OP_LOAD_U32
				a2 = SH_SCRATCH_BASE + 3
				a3 = mem64[stack + frame.tmp0]
				a4 = SH_SCRATCH_BASE + 0
				a5 = 0
				invoke push_op
				addr_stack @a0, frame.sob
				a1 = SH_OP_AND_U32
				a2 = SH_SCRATCH_BASE + 4
				a3 = SH_SCRATCH_BASE + 3
				a4 = SH_SCRATCH_BASE + 5
				a5 = 0
				invoke push_op
				addr_stack @a0, frame.sob
				a1 = SH_OP_OR_U32
				a2 = SH_SCRATCH_BASE + 4
				a3 = SH_SCRATCH_BASE + 4
				a4 = SH_SCRATCH_BASE + 2
				a5 = 0
				invoke push_op
				a5 = mem64[stack + frame.tmp0]
				a5 <<= 8
				a5 |= SH_SCRATCH_BASE + 4
				addr_stack @a0, frame.sob
				a1 = SH_OP_ATOMIC_CAS_U32
				a2 = SH_SCRATCH_BASE + 1
				a3 = SH_SCRATCH_BASE + 0
				a4 = SH_SCRATCH_BASE + 3
				invoke push_op
				addr_stack @a0, frame.sob
				a1 = SH_OP_CMP
				a2 = SH_SCRATCH_BASE + 1
				a3 = SH_SCRATCH_BASE + 1
				a4 = SH_SCRATCH_BASE + 3
				a5 = SH_CMP_EQ | (SH_CMPTYPE_U32 << 8)
				invoke push_op
				addr_stack @a0, frame.sob
				a1 = SH_OP_WHILE_END
				a2 = 0
				a3 = 0
				a4 = 0
				a5 = 0
				invoke push_op
				goto .pd_body
			end

			// Check `store_shared32 [<off>], <val>`
			a0 = sv3
			addr.near @a1, sh_s_st_sh32
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.shared_b]
				if t0 == 0 then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_LBRACKET then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp1] = r0      // off_v
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_RBRACKET then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				sv4 = r0                             // val_v
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sob
				a1 = SH_OP_STORE_SHARED_U32
				a2 = 0
				a3 = mem64[stack + frame.tmp1]
				a4 = sv4
				a5 = 0
				invoke push_op
				goto .pd_body
			end

			// Check `barrier` (compute stage only)
			a0 = sv3
			addr.near @a1, sh_s_barrier
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.stage]
				if t0 ~= 0 then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sob
				a1 = SH_OP_BARRIER
				a2 = 0
				a3 = 0
				a4 = 0
				a5 = 0
				invoke push_op
				goto .pd_body
			end

			// Check `discard` (fragment stage only)
			a0 = sv3
			addr.near @a1, sh_s_discard
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.stage]
				if t0 ~= 2 then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sob
				a1 = SH_OP_DISCARD
				a2 = 0
				a3 = 0
				a4 = 0
				a5 = 0
				invoke push_op
				goto .pd_body
			end

			// Assignment: <dst_vreg> = <rhs>
			a0 = mem64[stack + frame.sab + SAB_BUF]
			a1 = mem64[stack + frame.sab + SAB_LEN]
			a2 = sv3
			invoke resolve_vreg
			if r0 <s 0 then
				goto .pd_line_err
			end
			mem64[stack + frame.tmp0] = r0          // dst_v
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_EQ then
				goto .pd_line_err
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			a0 = toks
			a1 = ntoks
			a2 = mem64[pos_p]
			invoke at_eol
			if r0 ~= 0 then
				goto .pd_line_err
			end

			// Inspect first RHS token
			a0 = toks
			a1 = mem64[pos_p]
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pd_rhs_const
			end
			sv3 = mem64[r0 + sapphire.TK_TEXT]

			// RHS Form 1: load32 <buf>[<off_vreg>]
			a0 = sv3
			addr.near @a1, sh_s_load32
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				a3 = SH_ALIAS_BUF
				invoke find_alias
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp1] = r0      // bid
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_LBRACKET then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				sv4 = r0                             // off_v
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_RBRACKET then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sob
				a1 = SH_OP_LOAD_U32
				a2 = mem64[stack + frame.tmp0]
				a3 = mem64[stack + frame.tmp1]
				a4 = sv4
				a5 = 0
				invoke push_op
				goto .pd_body
			end

			// RHS Form 1b: load32_bda <lo_vreg>, <hi_vreg>, <imm_byte_off>
			a0 = sv3
			addr.near @a1, sh_s_load32_bda
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp1] = r0
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				sv4 = r0
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				t0 = mem64[stack + frame.sab + SAB_BUF]
				mem64[stack + frame.seca + SECA_ALIASES] = t0
				t0 = mem64[stack + frame.sab + SAB_LEN]
				mem64[stack + frame.seca + SECA_ALIAS_LEN] = t0
				addr_stack @a0, frame.seca
				invoke eval_const
				if a2 == 0 then
					goto .pd_line_err
				end
				if a1 ~= 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp2] = r0
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sob
				a1 = SH_OP_LOAD_BDA_U32
				a2 = mem64[stack + frame.tmp0]
				a3 = mem64[stack + frame.tmp1]
				a4 = sv4
				a5 = mem64[stack + frame.tmp2]
				invoke push_op
				goto .pd_body
			end

			// RHS Form 1c: load16 <buf>[<off_vreg>] -> f32
			a0 = sv3
			addr.near @a1, sh_s_load16
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				a3 = SH_ALIAS_BUF
				invoke find_alias
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp1] = r0
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_LBRACKET then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				sv4 = r0
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_RBRACKET then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sob
				a1 = SH_OP_AND_U32_IMM
				a2 = SH_SCRATCH_BASE + 0
				a3 = sv4
				a4 = 0
				movi @a5, 0xFFFFFFFC
				invoke push_op
				addr_stack @a0, frame.sob
				a1 = SH_OP_LOAD_U32
				a2 = SH_SCRATCH_BASE + 1
				a3 = mem64[stack + frame.tmp1]
				a4 = SH_SCRATCH_BASE + 0
				a5 = 0
				invoke push_op
				addr_stack @a0, frame.sob
				a1 = SH_OP_F16_LO_TO_F32
				a2 = SH_SCRATCH_BASE + 0
				a3 = SH_SCRATCH_BASE + 1
				a4 = 0
				a5 = 0
				invoke push_op
				addr_stack @a0, frame.sob
				a1 = SH_OP_F16_HI_TO_F32
				a2 = SH_SCRATCH_BASE + 1
				a3 = SH_SCRATCH_BASE + 1
				a4 = 0
				a5 = 0
				invoke push_op
				addr_stack @a0, frame.sob
				a1 = SH_OP_AND_U32_IMM
				a2 = SH_SCRATCH_BASE + 2
				a3 = sv4
				a4 = 0
				a5 = 2
				invoke push_op
				addr_stack @a0, frame.sob
				a1 = SH_OP_SELECT
				a2 = mem64[stack + frame.tmp0]
				a3 = SH_SCRATCH_BASE + 2
				a4 = SH_SCRATCH_BASE + 1
				a5 = SH_SCRATCH_BASE + 0
				invoke push_op
				goto .pd_body
			end

			// RHS Form 1d: load16_bda <lo_vreg>, <hi_vreg>, <imm_byte_off> -> f32
			a0 = sv3
			addr.near @a1, sh_s_load16_bda
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp1] = r0
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				sv4 = r0
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				t0 = mem64[stack + frame.sab + SAB_BUF]
				mem64[stack + frame.seca + SECA_ALIASES] = t0
				t0 = mem64[stack + frame.sab + SAB_LEN]
				mem64[stack + frame.seca + SECA_ALIAS_LEN] = t0
				addr_stack @a0, frame.seca
				invoke eval_const
				if a2 == 0 then
					goto .pd_line_err
				end
				if a1 ~= 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp2] = r0
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				a5 = mem64[stack + frame.tmp2]
				movi @t0, 0xFFFFFFFC
				a5 &= t0
				addr_stack @a0, frame.sob
				a1 = SH_OP_LOAD_BDA_U32
				a2 = mem64[stack + frame.tmp0]
				a3 = mem64[stack + frame.tmp1]
				a4 = sv4
				invoke push_op
				t0 = mem64[stack + frame.tmp2]
				t0 &= 2
				if t0 ~= 0 then
					a1 = SH_OP_F16_HI_TO_F32
				else
					a1 = SH_OP_F16_LO_TO_F32
				end
				addr_stack @a0, frame.sob
				a2 = mem64[stack + frame.tmp0]
				a3 = mem64[stack + frame.tmp0]
				a4 = 0
				a5 = 0
				invoke push_op
				goto .pd_body
			end

			// RHS Form 1a: load_shared32 [<off_vreg>]
			a0 = sv3
			addr.near @a1, sh_s_ld_sh32
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.shared_b]
				if t0 == 0 then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_LBRACKET then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				sv4 = r0                             // off_v
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_RBRACKET then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sob
				a1 = SH_OP_LOAD_SHARED_U32
				a2 = mem64[stack + frame.tmp0]
				a3 = sv4
				a4 = 0
				a5 = 0
				invoke push_op
				goto .pd_body
			end

			// RHS Form 1a2: atomic_add32 <buf>[<off_vreg>], <val_vreg>
			a0 = sv3
			addr.near @a1, sh_s_atom_add
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				a3 = SH_ALIAS_BUF
				invoke find_alias
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp1] = r0      // bid
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_LBRACKET then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp2] = r0      // off_v
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_RBRACKET then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				sv4 = r0                             // val_v
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sob
				a1 = SH_OP_ATOMIC_ADD_U32
				a2 = mem64[stack + frame.tmp0]
				a3 = mem64[stack + frame.tmp2]
				a4 = sv4
				a5 = mem64[stack + frame.tmp1]
				invoke push_op
				goto .pd_body
			end

			// RHS Form 1a2b: image2d_atomic_add(<tex>, <vx>, <vy>, <val_vreg>)
			a0 = sv3
			addr.near @a1, sh_s_image2d_atomic_add
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_LPAREN then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				a3 = SH_ALIAS_TEX
				invoke find_alias
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp1] = r0      // tex_idx
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp2] = r0      // vx
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp3] = r0      // vy
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				sv4 = r0                             // val_vreg
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_RPAREN then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				t0 = shir.SH_OP_IMAGE2D_ATOMIC_ADD
				mem64[stack + frame.rdna2_only] = t0
				sv4 <<= 8
				t0 = mem64[stack + frame.tmp1]
				sv4 |= t0
				addr_stack @a0, frame.sob
				a1 = shir.SH_OP_IMAGE2D_ATOMIC_ADD
				a2 = mem64[stack + frame.tmp0]
				a3 = mem64[stack + frame.tmp2]
				a4 = mem64[stack + frame.tmp3]
				a5 = sv4
				invoke push_op
				goto .pd_body
			end

			// RHS Form 1a2b: atomic_add_f32 <buf>[<off_vreg>], <val_vreg>
			a0 = sv3
			addr.near @a1, sh_s_atom_f32
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				a3 = SH_ALIAS_BUF
				invoke find_alias
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp1] = r0      // bid
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_LBRACKET then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp2] = r0      // off_v
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_RBRACKET then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				sv4 = r0                             // val_v
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sob
				a1 = SH_OP_ATOMIC_ADD_F32
				a2 = mem64[stack + frame.tmp0]
				a3 = mem64[stack + frame.tmp2]
				a4 = sv4
				a5 = mem64[stack + frame.tmp1]
				invoke push_op
				goto .pd_body
			end

			// RHS Form 1a2c: atomic_cas32 <buf>[<off_vreg>], <expected_vreg>, <desired_vreg>
			a0 = sv3
			addr.near @a1, sh_s_atom_cas
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				a3 = SH_ALIAS_BUF
				invoke find_alias
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp1] = r0      // bid
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_LBRACKET then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp2] = r0      // off_v
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_RBRACKET then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp3] = r0      // expected_v
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .pd_line_err
				end
				a2 = mem64[r0 + sapphire.TK_TEXT]
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				invoke resolve_vreg
				if r0 <s 0 then
					goto .pd_line_err
				end
				sv4 = r0                             // desired_v
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				a5 = mem64[stack + frame.tmp1]
				a5 <<= 8
				a5 |= sv4                            // imm32 = desired_v | (bid << 8)
				addr_stack @a0, frame.sob
				a1 = SH_OP_ATOMIC_CAS_U32
				a2 = mem64[stack + frame.tmp0]
				a3 = mem64[stack + frame.tmp2]
				a4 = mem64[stack + frame.tmp3]
				invoke push_op
				goto .pd_body
			end

			// RHS Form 1a: `vD = cmp <u32|f32|s32> <vA> <op> <vB>`
			a0 = sv3
			addr.near @a1, sh_s_cmp
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.tmp0]
				t0 |= 0x10000
				goto .pd_cf_common
			end

			// RHS Form 1b: Builtins fn(...) and bary(slot)/bary_last(slot)
			a1 = mem64[pos_p]
			a1 += 1
			if a1 >=s ntoks then
				goto .pd_rhs_sys
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_LPAREN then
				goto .pd_rhs_sys
			end

			// Check bary(slot) / bary_last(slot)
			a0 = sv3
			addr.near @a1, sh_s_bary
			invoke sys.strcaseeq
			if r0 ~= 0 then
				sv4 = 0                              // ei = 0
				goto .pd_bary_parse
			end
			a0 = sv3
			addr.near @a1, sh_s_bary_last
			invoke sys.strcaseeq
			if r0 ~= 0 then
				sv4 = 1                              // ei = 1
				goto .pd_bary_parse
			end
			goto .pd_not_bary

			.pd_bary_parse:
			t0 = mem64[stack + frame.stage]
			if t0 ~= 2 then
				goto .pd_line_err
			end
			a1 = mem64[pos_p]
			a1 += 2
			mem64[pos_p] = a1
			t0 = mem64[stack + frame.sab + SAB_BUF]
			mem64[stack + frame.seca + SECA_ALIASES] = t0
			t0 = mem64[stack + frame.sab + SAB_LEN]
			mem64[stack + frame.seca + SECA_ALIAS_LEN] = t0
			addr_stack @a0, frame.seca
			invoke eval_const
			if a2 == 0 then
				goto .pd_line_err
			end
			if a1 ~= 0 then
				goto .pd_line_err
			end
			if r0 >=u 64 then
				goto .pd_line_err
			end
			mem64[stack + frame.tmp1] = r0          // vpc_slot
			a1 = mem64[pos_p]
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_RPAREN then
				goto .pd_line_err
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			a0 = toks
			a1 = ntoks
			a2 = mem64[pos_p]
			invoke at_eol
			if r0 == 0 then
				goto .pd_line_err
			end
			a0 = toks
			a1 = ntoks
			a2 = pos_p
			invoke skip_line
			addr_stack @a0, frame.sob
			a1 = SH_OP_BARY_F
			a2 = mem64[stack + frame.tmp0]
			a3 = mem64[stack + frame.tmp1]
			a4 = 0
			a5 = sv4
			invoke push_op
			goto .pd_body

			.pd_not_bary:
			// Lookup builtin in sh_builtin_tbl ({cstr_off, op_id, arity})
			addr.near @sv4, sh_builtin_tbl
			.bi_lp:
			a1 = mem64[sv4 + 0]
			if a1 == 0 then
				goto .pd_line_err
			end
			addr.near @a2, sh_builtin_tbl
			a1 += a2
			a0 = sv3
			invoke sys.strcaseeq
			if r0 == 0 then
				sv4 += 24
				goto .bi_lp
			end
			t0 = mem64[sv4 + 8]                      // op_id
			t1 = mem64[sv4 + 16]                     // arity (1, 2, or 3)
			mem64[stack + frame.tmp1] = t0
			mem64[stack + frame.tmp2] = t1
			if t0 >=u shir.SH_OP_DOT4_I8 then
				if t0 <=u shir.SH_OP_SUBGROUP_EXCLUSIVE_FMAX then
					if t0 >=u shir.SH_OP_SUBGROUP_BALLOT then
						t1 = mem64[stack + frame.stage]
						if t1 ~= shir.SH_STAGE_COMPUTE then
							goto .pd_line_err
						end
					end
					mem64[stack + frame.rdna2_only] = t0
				end
			end
			// Consume fn and '('
			a1 = mem64[pos_p]
			a1 += 2
			mem64[pos_p] = a1
			// Parse arg0 (for fsub(imm, vA), arg0 may be an immediate -> SH_OP_FRSUB_IMM)
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .bi_arg0_imm
			end
			a2 = mem64[r0 + sapphire.TK_TEXT]
			a0 = mem64[stack + frame.sab + SAB_BUF]
			a1 = mem64[stack + frame.sab + SAB_LEN]
			invoke resolve_vreg
			if r0 <s 0 then
				goto .bi_arg0_imm
			end
			sv4 = r0                                 // arg0 = vreg
			t0 = mem64[stack + frame.tmp1]
			if t0 == SH_OP_PACK_UNORM4X8_F32 then
				if sv4 >=u SH_VREG_MAX - 3 then
					a0 = toks
					a1 = ntoks
					a2 = pos_p
					invoke skip_line
					t0 = 1
					mem64[stack + frame.had_err] = t0
					a0 = mem64[stack + frame.file]
					a1 = mem64[stack + frame.lline]
					addr.near @a2, sh_m_pk_u4x8_oob
					invoke sys.diag_err
					goto .pd_body
				end
			end
			t0 = 0
			mem64[stack + frame.tmp3] = t0          // arg1 = 0
			mem64[stack + frame.imm_v] = t0         // arg2/imm = 0
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			goto .bi_after_arg0

			.bi_arg0_imm:
			t0 = mem64[stack + frame.tmp1]
			if t0 ~= SH_OP_FSUB then
				goto .pd_line_err
			end
			t0 = SH_OP_FRSUB_IMM
			mem64[stack + frame.tmp1] = t0
			a1 = mem64[pos_p]
			t0 = 0
			mem64[stack + frame.sign_m] = t0
			mem64[stack + frame.probe] = a1
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_MINUS then
				movi @t1, 0x80000000
				mem64[stack + frame.sign_m] = t1
				t1 = mem64[stack + frame.probe]
				t1 += 1
				mem64[stack + frame.probe] = t1
			elseif t0 == sapphire.TOK_PLUS then
				t1 = mem64[stack + frame.probe]
				t1 += 1
				mem64[stack + frame.probe] = t1
			end
			a1 = mem64[stack + frame.probe]
			if a1 >=s ntoks then
				goto .bi0_int
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_FLOAT then
				goto .bi0_int
			end
			a0 = mem64[r0 + sapphire.TK_TEXT]
			a1 = 1
			invoke ieee.parse_float_bits
			if r1 == 0 then
				goto .pd_line_err
			end
			t0 = mem64[stack + frame.sign_m]
			r0:32 ~= t0:32
			mem64[stack + frame.imm_v] = r0
			t1 = mem64[stack + frame.probe]
			t1 += 1
			mem64[pos_p] = t1
			goto .bi0_comma
			.bi0_int:
			t0 = mem64[stack + frame.sab + SAB_BUF]
			mem64[stack + frame.seca + SECA_ALIASES] = t0
			t0 = mem64[stack + frame.sab + SAB_LEN]
			mem64[stack + frame.seca + SECA_ALIAS_LEN] = t0
			addr_stack @a0, frame.seca
			invoke eval_const
			if a2 == 0 then
				goto .pd_line_err
			end
			mem64[stack + frame.imm_v] = r0
			a0 := r0
			a2 = 32
			invoke sys.i128_fits_data_width
			if r0 == 0 then
				goto .pd_line_err
			end
			.bi0_comma:
			a1 = mem64[pos_p]
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_COMMA then
				goto .pd_line_err
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pd_line_err
			end
			a2 = mem64[r0 + sapphire.TK_TEXT]
			a0 = mem64[stack + frame.sab + SAB_BUF]
			a1 = mem64[stack + frame.sab + SAB_LEN]
			invoke resolve_vreg
			if r0 <s 0 then
				goto .pd_line_err
			end
			sv4 = r0                                 // src0 = vA
			t0 = 0
			mem64[stack + frame.tmp3] = t0          // arg1 = 0
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			goto .bi_rparen

			.bi_after_arg0:
			t0 = mem64[stack + frame.tmp2]
			if t0 == 1 then
				goto .bi_rparen
			end
			// Expect ',' + arg1
			a1 = mem64[pos_p]
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_COMMA then
				goto .pd_line_err
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			// Arity 4: (vreg, imm) -> shr_s32 / unpack_unorm4x8; Arity 5: (vreg, off, width) -> bfe_u32
			t0 = mem64[stack + frame.tmp2]
			if t0 >=u 4 then
				t1 = mem64[stack + frame.sab + SAB_BUF]
				mem64[stack + frame.seca + SECA_ALIASES] = t1
				t1 = mem64[stack + frame.sab + SAB_LEN]
				mem64[stack + frame.seca + SECA_ALIAS_LEN] = t1
				addr_stack @a0, frame.seca
				invoke eval_const
				if a2 == 0 then
					goto .pd_line_err
				end
				t0 = mem64[stack + frame.tmp2]
				if t0 == 4 then
					mem64[stack + frame.imm_v] = r0
					goto .bi_rparen
				end
				r0:32 &= 31
				mem64[stack + frame.imm_v] = r0
				// Expect ',' + width const for bfe_u32
				a1 = mem64[pos_p]
				if a1 >=s ntoks then
					goto .pd_line_err
				end
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				t1 = mem64[stack + frame.sab + SAB_BUF]
				mem64[stack + frame.seca + SECA_ALIASES] = t1
				t1 = mem64[stack + frame.sab + SAB_LEN]
				mem64[stack + frame.seca + SECA_ALIAS_LEN] = t1
				addr_stack @a0, frame.seca
				invoke eval_const
				if a2 == 0 then
					goto .pd_line_err
				end
				r0:32 &= 31
				r0:32 <<= 8
				t1 = mem64[stack + frame.imm_v]
				t1:32 |= r0:32
				mem64[stack + frame.imm_v] = t1
				goto .bi_rparen
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .bi_arg1_imm
			end
			a2 = mem64[r0 + sapphire.TK_TEXT]
			a0 = mem64[stack + frame.sab + SAB_BUF]
			a1 = mem64[stack + frame.sab + SAB_LEN]
			invoke resolve_vreg
			if r0 <s 0 then
				goto .bi_arg1_imm
			end
			mem64[stack + frame.tmp3] = r0          // arg1 = vreg
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			t0 = mem64[stack + frame.tmp2]
			if t0 == 2 then
				goto .bi_rparen
			end
			goto .bi_arg2_parse

			.bi_arg1_imm:
			t0 = mem64[stack + frame.tmp1]
			if t0 == SH_OP_FMA then
				t0 = SH_OP_FMAMK
				mem64[stack + frame.tmp1] = t0
			else
				if t0 <u SH_OP_FADD then
					goto .pd_line_err
				end
				if t0 >u SH_OP_FMAX then
					goto .pd_line_err
				end
				t0 += SH_OP_FADD_IMM - SH_OP_FADD
				mem64[stack + frame.tmp1] = t0
			end
			a1 = mem64[pos_p]
			t0 = 0
			mem64[stack + frame.sign_m] = t0
			mem64[stack + frame.probe] = a1
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_MINUS then
				movi @t1, 0x80000000
				mem64[stack + frame.sign_m] = t1
				t1 = mem64[stack + frame.probe]
				t1 += 1
				mem64[stack + frame.probe] = t1
			elseif t0 == sapphire.TOK_PLUS then
				t1 = mem64[stack + frame.probe]
				t1 += 1
				mem64[stack + frame.probe] = t1
			end
			a1 = mem64[stack + frame.probe]
			if a1 >=s ntoks then
				goto .bi_imm_int
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_FLOAT then
				goto .bi_imm_int
			end
			a0 = mem64[r0 + sapphire.TK_TEXT]
			a1 = 1
			invoke ieee.parse_float_bits
			if r1 == 0 then
				goto .pd_line_err
			end
			t0 = mem64[stack + frame.sign_m]
			r0:32 ~= t0:32
			mem64[stack + frame.imm_v] = r0
			t1 = mem64[stack + frame.probe]
			t1 += 1
			mem64[pos_p] = t1
			goto .bi_arg1_imm_done
			.bi_imm_int:
			t0 = mem64[stack + frame.sab + SAB_BUF]
			mem64[stack + frame.seca + SECA_ALIASES] = t0
			t0 = mem64[stack + frame.sab + SAB_LEN]
			mem64[stack + frame.seca + SECA_ALIAS_LEN] = t0
			addr_stack @a0, frame.seca
			invoke eval_const
			if a2 == 0 then
				goto .pd_line_err
			end
			mem64[stack + frame.imm_v] = r0
			a0 := r0
			a2 = 32
			invoke sys.i128_fits_data_width
			if r0 == 0 then
				goto .pd_line_err
			end
			.bi_arg1_imm_done:
			t0 = mem64[stack + frame.tmp1]
			if t0 ~= SH_OP_FMAMK then
				t1 = 0
				mem64[stack + frame.tmp3] = t1
				goto .bi_rparen
			end
			// Expect ',' + vC (stored in tmp3; imm32 stays in imm_v)
			a1 = mem64[pos_p]
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_COMMA then
				goto .pd_line_err
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pd_line_err
			end
			a2 = mem64[r0 + sapphire.TK_TEXT]
			a0 = mem64[stack + frame.sab + SAB_BUF]
			a1 = mem64[stack + frame.sab + SAB_LEN]
			invoke resolve_vreg
			if r0 <s 0 then
				goto .pd_line_err
			end
			mem64[stack + frame.tmp3] = r0          // src1 = vC
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			goto .bi_rparen

			.bi_arg2_parse:
			a1 = mem64[pos_p]
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_COMMA then
				goto .pd_line_err
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .bi_arg2_imm
			end
			a2 = mem64[r0 + sapphire.TK_TEXT]
			a0 = mem64[stack + frame.sab + SAB_BUF]
			a1 = mem64[stack + frame.sab + SAB_LEN]
			invoke resolve_vreg
			if r0 <s 0 then
				goto .bi_arg2_imm
			end
			mem64[stack + frame.imm_v] = r0         // arg2 = vreg
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			goto .bi_rparen

			.bi_arg2_imm:
			t0 = mem64[stack + frame.tmp1]
			if t0 ~= SH_OP_FMA then
				goto .pd_line_err
			end
			t0 = SH_OP_FMAAK
			mem64[stack + frame.tmp1] = t0
			a1 = mem64[pos_p]
			t0 = 0
			mem64[stack + frame.sign_m] = t0
			mem64[stack + frame.probe] = a1
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_MINUS then
				movi @t1, 0x80000000
				mem64[stack + frame.sign_m] = t1
				t1 = mem64[stack + frame.probe]
				t1 += 1
				mem64[stack + frame.probe] = t1
			elseif t0 == sapphire.TOK_PLUS then
				t1 = mem64[stack + frame.probe]
				t1 += 1
				mem64[stack + frame.probe] = t1
			end
			a1 = mem64[stack + frame.probe]
			if a1 >=s ntoks then
				goto .bi2_int
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_FLOAT then
				goto .bi2_int
			end
			a0 = mem64[r0 + sapphire.TK_TEXT]
			a1 = 1
			invoke ieee.parse_float_bits
			if r1 == 0 then
				goto .pd_line_err
			end
			t0 = mem64[stack + frame.sign_m]
			r0:32 ~= t0:32
			mem64[stack + frame.imm_v] = r0
			t1 = mem64[stack + frame.probe]
			t1 += 1
			mem64[pos_p] = t1
			goto .bi_rparen
			.bi2_int:
			t0 = mem64[stack + frame.sab + SAB_BUF]
			mem64[stack + frame.seca + SECA_ALIASES] = t0
			t0 = mem64[stack + frame.sab + SAB_LEN]
			mem64[stack + frame.seca + SECA_ALIAS_LEN] = t0
			addr_stack @a0, frame.seca
			invoke eval_const
			if a2 == 0 then
				goto .pd_line_err
			end
			mem64[stack + frame.imm_v] = r0
			a0 := r0
			a2 = 32
			invoke sys.i128_fits_data_width
			if r0 == 0 then
				goto .pd_line_err
			end

			.bi_rparen:
			a1 = mem64[pos_p]
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_RPAREN then
				goto .pd_line_err
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			a0 = toks
			a1 = ntoks
			a2 = mem64[pos_p]
			invoke at_eol
			if r0 == 0 then
				goto .pd_line_err
			end
			a0 = toks
			a1 = ntoks
			a2 = pos_p
			invoke skip_line
			addr_stack @a0, frame.sob
			a1 = mem64[stack + frame.tmp1]
			a2 = mem64[stack + frame.tmp0]
			a3 = sv4
			a4 = mem64[stack + frame.tmp3]
			a5 = mem64[stack + frame.imm_v]
			invoke push_op
			goto .pd_body

			// RHS Form 2: instance_id | vertex_index | local_id/wg_id/global_id.{x,y,z} | in_pos/col/uv.{x,y,z,w}
			.pd_rhs_sys:
			a0 = sv3
			addr.near @a1, sh_s_vertex_index
			invoke sys.strcaseeq
			if r0 ~= 0 then
				sv4 = SH_SYS_VERTEX_INDEX
				goto .pd_vs_scalar
			end
			a0 = sv3
			addr.near @a1, sh_s_instance_id
			invoke sys.strcaseeq
			if r0 ~= 0 then
				sv4 = SH_SYS_INSTANCE_ID
			.pd_vs_scalar:
				t0 = mem64[stack + frame.stage]
				if t0 ~= 1 then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sob
				a1 = SH_OP_MOV_SYS
				a2 = mem64[stack + frame.tmp0]
				a3 = sv4
				a4 = 0
				a5 = 0
				invoke push_op
				goto .pd_body
			end

			a0 = sv3
			addr.near @a1, sh_s_prim_id
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.stage]
				if t0 ~= 2 then
					goto .pd_line_err
				end
				a1 = mem64[pos_p]
				a1 += 1
				mem64[pos_p] = a1
				a0 = toks
				a1 = ntoks
				a2 = mem64[pos_p]
				invoke at_eol
				if r0 == 0 then
					goto .pd_line_err
				end
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sob
				a1 = SH_OP_MOV_SYS
				a2 = mem64[stack + frame.tmp0]
				a3 = SH_SYS_PRIM_ID
				a4 = 0
				a5 = 0
				invoke push_op
				goto .pd_body
			end

			t0 = mem64[pos_p]
			t1 = t0
			t1 += 2
			if t1 >=s ntoks then
				goto .pd_rhs_unif
			end
			a0 = toks
			a1 = t0
			a1 += 1
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_DOT then
				goto .pd_rhs_unif
			end
			a0 = sv3
			addr.near @a1, sh_s_local_id
			invoke sys.strcaseeq
			if r0 ~= 0 then
				sv4 = SH_SYS_LOCAL_ID_X
				goto .pd_sys_ax3
			end
			a0 = sv3
			addr.near @a1, sh_s_wg_id
			invoke sys.strcaseeq
			if r0 ~= 0 then
				sv4 = SH_SYS_WG_ID_X
				goto .pd_sys_ax3
			end
			a0 = sv3
			addr.near @a1, sh_s_global_id
			invoke sys.strcaseeq
			if r0 ~= 0 then
				sv4 = SH_SYS_GLOBAL_ID_X
				goto .pd_sys_ax3
			end
			a0 = sv3
			addr.near @a1, sh_s_in_pos
			invoke sys.strcaseeq
			if r0 ~= 0 then
				sv4 = SH_SYS_IN_POS_X
				goto .pd_sys_ax4
			end
			a0 = sv3
			addr.near @a1, sh_s_in_col
			invoke sys.strcaseeq
			if r0 ~= 0 then
				sv4 = SH_SYS_IN_COL_X
				goto .pd_sys_ax4
			end
			a0 = sv3
			addr.near @a1, sh_s_in_uv
			invoke sys.strcaseeq
			if r0 ~= 0 then
				sv4 = SH_SYS_IN_UV_X
				goto .pd_sys_ax4
			end
			goto .pd_rhs_unif

			.pd_sys_ax3:
			t0 = mem64[stack + frame.stage]
			if t0 ~= 0 then
				goto .pd_line_err
			end
			t0 = 0
			goto .pd_sys_ax
			.pd_sys_ax4:
			t0 = mem64[stack + frame.stage]
			if t0 ~= 1 then
				goto .pd_line_err
			end
			t0 = 1
			.pd_sys_ax:
			mem64[stack + frame.tmp1] = t0
			a0 = toks
			a1 = mem64[pos_p]
			a1 += 2
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pd_line_err
			end
			a2 = mem64[r0 + sapphire.TK_TEXT]
			t0 = mem8[a2 + 0]
			t1 = mem8[a2 + 1]
			if t1 ~= 0 then
				goto .pd_line_err
			end
			if t0 == 'x' then
				goto .pd_ax_ok
			end
			sv4 += 1
			if t0 == 'y' then
				goto .pd_ax_ok
			end
			sv4 += 1
			if t0 == 'z' then
				goto .pd_ax_ok
			end
			t1 = mem64[stack + frame.tmp1]
			if t1 == 0 then
				goto .pd_line_err
			end
			sv4 += 1
			if t0 ~= 'w' then
				goto .pd_line_err
			end
			.pd_ax_ok:
			a1 = mem64[pos_p]
			a1 += 3
			mem64[pos_p] = a1
			a0 = toks
			a1 = ntoks
			a2 = mem64[pos_p]
			invoke at_eol
			if r0 == 0 then
				goto .pd_line_err
			end
			a0 = toks
			a1 = ntoks
			a2 = pos_p
			invoke skip_line
			addr_stack @a0, frame.sob
			a1 = SH_OP_MOV_SYS
			a2 = mem64[stack + frame.tmp0]
			a3 = sv4
			a4 = 0
			a5 = 0
			invoke push_op
			goto .pd_body

			// RHS Form 3: <uniform_alias> alone
			.pd_rhs_unif:
			a0 = toks
			a1 = ntoks
			a2 = mem64[pos_p]
			a2 += 1
			invoke at_eol
			if r0 ~= 0 then
				a0 = mem64[stack + frame.sab + SAB_BUF]
				a1 = mem64[stack + frame.sab + SAB_LEN]
				a2 = sv3
				a3 = SH_ALIAS_UNIF
				invoke find_alias
				if r0 >=s 0 then
					sv4 = r0
					a0 = toks
					a1 = ntoks
					a2 = pos_p
					invoke skip_line
					addr_stack @a0, frame.sob
					a1 = SH_OP_MOV_UNIFORM
					a2 = mem64[stack + frame.tmp0]
					a3 = sv4
					a4 = 0
					a5 = 0
					invoke push_op
					goto .pd_body
				end
			end

			// RHS Form 4: starts with <vreg>
			a0 = mem64[stack + frame.sab + SAB_BUF]
			a1 = mem64[stack + frame.sab + SAB_LEN]
			a2 = sv3
			invoke resolve_vreg
			if r0 <s 0 then
				goto .pd_rhs_const
			end
			mem64[stack + frame.tmp1] = r0          // lhs_v
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			a0 = toks
			a1 = ntoks
			a2 = mem64[pos_p]
			invoke at_eol
			if r0 ~= 0 then
				a0 = toks
				a1 = ntoks
				a2 = pos_p
				invoke skip_line
				addr_stack @a0, frame.sob
				a1 = SH_OP_MOV_REG
				a2 = mem64[stack + frame.tmp0]
				a3 = mem64[stack + frame.tmp1]
				a4 = 0
				a5 = 0
				invoke push_op
				goto .pd_body
			end

			// Binary op: <lhs_v> <op> <rhs_v | const_expr>
			a0 = toks
			a1 = mem64[pos_p]
			invoke lexer.tok_ptr
			sv4 = mem64[r0 + sapphire.TK_KIND]         // op_kind
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			a0 = toks
			a1 = ntoks
			a2 = mem64[pos_p]
			invoke at_eol
			if r0 ~= 0 then
				goto .pd_line_err
			end

			// Check if RHS operand is a single <vreg> before EOL
			a0 = toks
			a1 = ntoks
			a2 = mem64[pos_p]
			a2 += 1
			invoke at_eol
			if r0 == 0 then
				goto .pd_rhs_imm
			end
			a0 = toks
			a1 = mem64[pos_p]
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pd_rhs_imm
			end
			a2 = mem64[r0 + sapphire.TK_TEXT]
			a0 = mem64[stack + frame.sab + SAB_BUF]
			a1 = mem64[stack + frame.sab + SAB_LEN]
			invoke resolve_vreg
			if r0 <s 0 then
				goto .pd_rhs_imm
			end
			sv3 = r0                                 // rhs_v
			if sv4 == sapphire.TOK_PLUS then
				t0 = SH_OP_ADD_U32
			elseif sv4 == sapphire.TOK_MINUS then
				t0 = SH_OP_SUB_U32
			elseif sv4 == sapphire.TOK_STAR then
				t0 = SH_OP_MUL_U32
			elseif sv4 == sapphire.TOK_AMP then
				t0 = SH_OP_AND_U32
			elseif sv4 == sapphire.TOK_PIPE then
				t0 = SH_OP_OR_U32
			elseif sv4 == sapphire.TOK_CARET then
				t0 = SH_OP_XOR_U32
			else
				goto .pd_line_err
			end
			mem64[stack + frame.tmp2] = t0
			a0 = toks
			a1 = ntoks
			a2 = pos_p
			invoke skip_line
			addr_stack @a0, frame.sob
			a1 = mem64[stack + frame.tmp2]
			a2 = mem64[stack + frame.tmp0]
			a3 = mem64[stack + frame.tmp1]
			a4 = sv3
			a5 = 0
			invoke push_op
			goto .pd_body

			// Right operand is compile-time constant expression
			.pd_rhs_imm:
			t0 = mem64[stack + frame.sab + SAB_BUF]
			mem64[stack + frame.seca + SECA_ALIASES] = t0
			t0 = mem64[stack + frame.sab + SAB_LEN]
			mem64[stack + frame.seca + SECA_ALIAS_LEN] = t0
			addr_stack @a0, frame.seca
			invoke eval_const
			if a2 == 0 then
				goto .pd_line_err
			end
			mem64[stack + frame.lo_v] = r0
			mem64[stack + frame.hi_v] = a1
			a0 = toks
			a1 = ntoks
			a2 = mem64[pos_p]
			invoke at_eol
			if r0 == 0 then
				goto .pd_line_err
			end
			a0 = toks
			a1 = ntoks
			a2 = pos_p
			invoke skip_line

			if sv4 == sapphire.TOK_SHL then
				goto .io_shift
			end
			if sv4 == sapphire.TOK_SHR then
				goto .io_shift
			end
			// Check 32-bit fit
			a0 = mem64[stack + frame.lo_v]
			a1 = mem64[stack + frame.hi_v]
			a2 = 32
			invoke sys.i128_fits_data_width
			if r0 == 0 then
				goto .pd_line_err_noskip
			end
			a5 = mem64[stack + frame.lo_v]
			if sv4 == sapphire.TOK_PLUS then
				a1 = SH_OP_ADD_U32_IMM
			elseif sv4 == sapphire.TOK_MINUS then
				a5:32 = -a5:32
				a1 = SH_OP_ADD_U32_IMM
			elseif sv4 == sapphire.TOK_AMP then
				a1 = SH_OP_AND_U32_IMM
			elseif sv4 == sapphire.TOK_PIPE then
				a1 = SH_OP_OR_U32_IMM
			else
				goto .pd_line_err_noskip
			end
			goto .io_emit

			.io_shift:
			t0 = mem64[stack + frame.hi_v]
			if t0 ~= 0 then
				goto .pd_line_err_noskip
			end
			a5 = mem64[stack + frame.lo_v]
			if a5 >=u 32 then
				goto .pd_line_err_noskip
			end
			if sv4 == sapphire.TOK_SHL then
				a1 = SH_OP_SHL_U32_IMM
			else
				a1 = SH_OP_SHR_U32_IMM
			end
			.io_emit:
			addr_stack @a0, frame.sob
			a2 = mem64[stack + frame.tmp0]
			a3 = mem64[stack + frame.tmp1]
			a4 = 0
			invoke push_op
			goto .pd_body

			// RHS Form 4b: IEEE-754 f32 literal: [+-] TOK_FLOAT -> SH_OP_MOV_IMM
			.pd_rhs_const:
			a1 = mem64[pos_p]
			sv4 = 0                                  // fneg = 0
			if a1 >=s ntoks then
				goto .pd_rhs_int
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_MINUS then
				sv4 = 1
				a1 = mem64[pos_p]
				a1 += 1
				if a1 >=s ntoks then
					goto .pd_rhs_int
				end
				mem64[stack + frame.probe] = a1
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
			elseif t0 == sapphire.TOK_PLUS then
				a1 = mem64[pos_p]
				a1 += 1
				if a1 >=s ntoks then
					goto .pd_rhs_int
				end
				mem64[stack + frame.probe] = a1
				a0 = toks
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
			else
				a1 = mem64[pos_p]
				mem64[stack + frame.probe] = a1
			end
			if t0 ~= sapphire.TOK_FLOAT then
				goto .pd_rhs_int
			end
			a0 = mem64[r0 + sapphire.TK_TEXT]
			a1 = 1
			invoke ieee.parse_float_bits
			if r1 == 0 then
				goto .pd_line_err
			end
			if sv4 ~= 0 then
				movi @t0, 0x80000000
				r0:32 ~= t0:32
			end
			sv4 = r0                                 // fbits
			t0 = mem64[stack + frame.probe]
			t0 += 1
			mem64[pos_p] = t0
			a0 = toks
			a1 = ntoks
			a2 = mem64[pos_p]
			invoke at_eol
			if r0 == 0 then
				goto .pd_line_err
			end
			a0 = toks
			a1 = ntoks
			a2 = pos_p
			invoke skip_line
			addr_stack @a0, frame.sob
			a1 = SH_OP_MOV_IMM
			a2 = mem64[stack + frame.tmp0]
			a3 = 0
			a4 = 0
			a5 = sv4
			invoke push_op
			goto .pd_body

			// RHS Form 5: compile-time constant expression -> SH_OP_MOV_IMM
			.pd_rhs_int:
			t0 = mem64[stack + frame.sab + SAB_BUF]
			mem64[stack + frame.seca + SECA_ALIASES] = t0
			t0 = mem64[stack + frame.sab + SAB_LEN]
			mem64[stack + frame.seca + SECA_ALIAS_LEN] = t0
			addr_stack @a0, frame.seca
			invoke eval_const
			if a2 == 0 then
				goto .pd_line_err
			end
			mem64[stack + frame.lo_v] = r0
			a0 := r0
			a2 = 32
			invoke sys.i128_fits_data_width
			if r0 == 0 then
				goto .pd_line_err
			end
			sv4 = mem64[stack + frame.lo_v]
			a0 = toks
			a1 = ntoks
			a2 = mem64[pos_p]
			invoke at_eol
			if r0 == 0 then
				goto .pd_line_err
			end
			a0 = toks
			a1 = ntoks
			a2 = pos_p
			invoke skip_line
			addr_stack @a0, frame.sob
			a1 = SH_OP_MOV_IMM
			a2 = mem64[stack + frame.tmp0]
			a3 = 0
			a4 = 0
			a5 = sv4
			invoke push_op
			goto .pd_body

			// ---- Tuple Texture Sample: (r, g, b, a) = sample2d(tex_alias, u, v) ----
			.pd_tuple_sample:
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			sv4 = 0                                  // idx 0..3
			.ts_rlp:
			a1 = mem64[pos_p]
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pd_line_err
			end
			a2 = mem64[r0 + sapphire.TK_TEXT]
			a0 = mem64[stack + frame.sab + SAB_BUF]
			a1 = mem64[stack + frame.sab + SAB_LEN]
			invoke resolve_vreg
			if r0 <s 0 then
				goto .pd_line_err
			end
			if sv4 == 0 then
				if r0 >=u SH_VREG_MAX - 3 then
					goto .pd_line_err
				end
				mem64[stack + frame.tmp0] = r0  // dst_base
			else
				t0 = mem64[stack + frame.tmp0]
				t0 += sv4
				if r0 ~= t0 then
					goto .pd_line_err
				end
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if sv4 == 3 then
				if t0 ~= sapphire.TOK_RPAREN then
					goto .pd_line_err
				end
				goto .ts_rparen
			end
			if t0 ~= sapphire.TOK_COMMA then
				goto .pd_line_err
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			sv4 += 1
			goto .ts_rlp
			.ts_rparen:
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_EQ then
				goto .pd_line_err
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pd_line_err
			end
			sv3 = mem64[r0 + sapphire.TK_TEXT]
			addr.near @sv4, sh_tuple_tbl
			.ts_lookup:
			a1 = mem64[sv4]
			if a1 == 0 then
				goto .pd_line_err
			end
			addr.near @a2, sh_tuple_tbl
			a1 += a2
			a0 = sv3
			invoke sys.strcaseeq
			if r0 == 0 then
				sv4 += 16
				goto .ts_lookup
			end
			sv4 = mem64[sv4 + 8]
			if sv4 ~= SH_OP_SAMPLE_TEX2D then
				mem64[stack + frame.rdna2_only] = sv4
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_LPAREN then
				goto .pd_line_err
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pd_line_err
			end
			a2 = mem64[r0 + sapphire.TK_TEXT]
			a0 = mem64[stack + frame.sab + SAB_BUF]
			a1 = mem64[stack + frame.sab + SAB_LEN]
			a3 = SH_ALIAS_TEX
			invoke find_alias
			if r0 <s 0 then
				goto .pd_line_err
			end
			mem64[stack + frame.tmp1] = r0          // tex_idx
			sv3 = 0
			.ts_coord:
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_COMMA then
				goto .pd_line_err
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pd_line_err
			end
			a2 = mem64[r0 + sapphire.TK_TEXT]
			a0 = mem64[stack + frame.sab + SAB_BUF]
			a1 = mem64[stack + frame.sab + SAB_LEN]
			invoke resolve_vreg
			if r0 <s 0 then
				goto .pd_line_err
			end
			if sv3 == 0 then
				mem64[stack + frame.tmp2] = r0 // u
				sv3 = 1
				goto .ts_coord
			elseif sv3 == 1 then
				mem64[stack + frame.tmp3] = r0 // v
				match sv4
					when shir.SH_OP_SAMPLE_C_TEX2D, shir.SH_OP_SAMPLE_C_TEX2D_LZ, shir.SH_OP_GATHER_C_TEX2D, shir.SH_OP_GATHER_C_TEX2D_LZ then
						sv3 = 2
						goto .ts_coord
				end
			else
				r0 <<= 8 // comparison reference
				t0 = mem64[stack + frame.tmp1]
				t0 |= r0
				mem64[stack + frame.tmp1] = t0
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			match sv4
				when shir.SH_OP_GATHER_TEX2D, shir.SH_OP_GATHER_TEX2D_LZ then
					if a1 >=s ntoks then
						goto .pd_line_err
					end
					a0 = toks
					invoke lexer.tok_ptr
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 ~= sapphire.TOK_COMMA then
						goto .pd_line_err
					end
					a1 = mem64[pos_p]
					a1 += 1
					mem64[pos_p] = a1
					t0 = mem64[stack + frame.sab + SAB_BUF]
					mem64[stack + frame.seca + SECA_ALIASES] = t0
					t0 = mem64[stack + frame.sab + SAB_LEN]
					mem64[stack + frame.seca + SECA_ALIAS_LEN] = t0
					addr_stack @a0, frame.seca
					invoke eval_const
					if a2 == 0 then
						goto .pd_line_err
					end
					if a1 ~= 0 then
						goto .pd_line_err
					end
					if r0 >u 3 then
						goto .pd_line_err
					end
					t0 = mem64[stack + frame.tmp1]
					if t0 >=u shir.TEX_GATHER_MAX then
						addr.near @a2, sh_m_gather_tex
						goto .pd_line_diag
					end
					r0 <<= 4
					t0 |= r0
					mem64[stack + frame.tmp1] = t0
					a1 = mem64[pos_p]
			end
			if a1 >=s ntoks then
				goto .pd_line_err
			end
			a0 = toks
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_RPAREN then
				goto .pd_line_err
			end
			a1 = mem64[pos_p]
			a1 += 1
			mem64[pos_p] = a1
			a0 = toks
			a1 = ntoks
			a2 = mem64[pos_p]
			invoke at_eol
			if r0 == 0 then
				goto .pd_line_err
			end
			a0 = toks
			a1 = ntoks
			a2 = pos_p
			invoke skip_line
			addr_stack @a0, frame.sob
			a1 = sv4
			a2 = mem64[stack + frame.tmp0]
			a3 = mem64[stack + frame.tmp2]
			a4 = mem64[stack + frame.tmp3]
			a5 = mem64[stack + frame.tmp1]
			invoke push_op
			goto .pd_body

			.pd_line_diag:
			mem64[stack + frame.tmp0] = a2
			a0 = toks
			a1 = ntoks
			a2 = pos_p
			invoke skip_line
			t0 = 1
			mem64[stack + frame.had_err] = t0
			a0 = mem64[stack + frame.file]
			a1 = mem64[stack + frame.lline]
			a2 = mem64[stack + frame.tmp0]
			invoke sys.diag_err
			goto .pd_body

			.pd_line_err:
			a0 = toks
			a1 = ntoks
			a2 = pos_p
			invoke skip_line
			.pd_line_err_noskip:
			t0 = 1
			mem64[stack + frame.had_err] = t0
			a0 = mem64[stack + frame.file]
			a1 = mem64[stack + frame.lline]
			addr.near @a2, sh_m_sh_stmt
			invoke sys.diag_err
			goto .pd_body

			.pd_hdr_err:
			a0 = mem64[stack + frame.file]
			a1 = mem64[stack + frame.kw_line]
			addr.near @a2, sh_m_sh_hdr
			invoke sys.diag_err
			a0 = toks
			a1 = ntoks
			a2 = pos_p
			invoke skip_line
			goto .pd_ret

			.pd_body_done:
			t0 = mem64[stack + frame.closed]
			if t0 == 0 then
				a0 = mem64[stack + frame.file]
				a1 = mem64[stack + frame.kw_line]
				addr.near @a2, sh_m_sh_eof
				invoke sys.diag_err
				goto .pd_ret
			end
			t0 = mem64[stack + frame.had_err]
			if t0 ~= 0 then
				goto .pd_ret
			end
			// Check duplicate shader name in module
			a0 = mem64[stack + frame.mid]
			a1 = mem64[stack + frame.sh_name]
			invoke find_decl
			if r0 >=s 0 then
				a0 = mem64[stack + frame.file]
				a1 = mem64[stack + frame.kw_line]
				addr.near @a2, sh_m_sh_dup
				invoke sys.diag_err
				goto .pd_ret
			end

			// Store ShaderDecl (grow ST_SHADERS if needed)
			sv3 = mem64[state + sapphire.ST_SHADER_LEN]
			t1 = mem64[state + sapphire.ST_SHADER_CAP]
			if sv3 >=s t1 then
				t1 <<= 1
				mem64[state + sapphire.ST_SHADER_CAP] = t1
				a0 = t1
				a0 <<= 7
				invoke sys.alloc
				a1 = mem64[state + sapphire.ST_SHADERS]
				a2 = sv3
				a2 <<= 4                            // qwords = len * 16
				t0 = 0
				while t0 <s a2 do
					t1 = mem64[a1 + t0 * 8]
					mem64[r0 + t0 * 8] = t1
					t0 += 1
				end
				mem64[state + sapphire.ST_SHADERS] = r0
			end
			t1 = sv3
			t1 += 1
			mem64[state + sapphire.ST_SHADER_LEN] = t1
			a0 = sv3
			invoke ptr
			t0 = mem64[stack + frame.mid]
			mem64[r0 + SD_MOD] = t0
			t0 = mem64[stack + frame.sh_name]
			mem64[r0 + SD_NAME] = t0
			t0 = mem64[stack + frame.local_dim + 0]
			mem64[r0 + SD_LOCAL_X] = t0
			t0 = mem64[stack + frame.local_dim + 8]
			mem64[r0 + SD_LOCAL_Y] = t0
			t0 = mem64[stack + frame.local_dim + 16]
			mem64[r0 + SD_LOCAL_Z] = t0
			t0 = mem64[stack + frame.num_bufs]
			mem32[r0 + SD_NUM_BUFS] = t0
			t0 = mem64[stack + frame.stage]
			mem32[r0 + SD_STAGE] = t0
			t0 = mem64[stack + frame.sob + SOB_OPS]
			a0 = t0
			a1 = mem64[stack + frame.sob + SOB_LEN]
			invoke _resolve_scratch_vregs
			a0 = sv3
			invoke ptr
			t0 = mem64[stack + frame.sob + SOB_OPS]
			mem64[r0 + SD_OPS] = t0
			t0 = mem64[stack + frame.sob + SOB_LEN]
			mem64[r0 + SD_OP_LEN] = t0
			t0 = mem64[stack + frame.file]
			mem64[r0 + SD_FILE] = t0
			t0 = mem64[stack + frame.kw_line]
			mem64[r0 + SD_LINE] = t0
			t0 = mem64[stack + frame.decl_exp]
			mem64[r0 + SD_EXP_ID] = t0
			t0 = mem64[stack + frame.sob + SOB_LINES]
			mem64[r0 + SD_OP_LINES] = t0
			t0 = mem64[stack + frame.sab + SAB_BUF]
			mem64[r0 + SD_ALIASES] = t0
			t0 = mem64[stack + frame.sab + SAB_LEN]
			mem64[r0 + SD_ALIAS_LEN] = t0
			t0 = mem64[stack + frame.rdna2_only]
			mem64[r0 + SD_RDNA2_ONLY] = t0
			.pd_ret:
		end
		ret
	end

// _has_v2_ops(ops: arg0, count: arg1) -> 1 if any ShaderIr2-only op (83..90) present, else 0
align 4
_has_v2_ops:
	do
		let ops @ abi.arg0, cnt @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		t0 = 0
		while t0 <u cnt do
			t1 = t0
			t1 <<= 3
			t1 += ops
			t1:32 = mem8[t1 + 0]
			if t1:32 >=u SH_OP_LOAD_PC_U32 then
				if t1:32 <=u SH_OP_STORE_BDA_U32 then
					r0 = 1
					ret
				end
			end
			t0 += 1
		end
		r0 = 0
		ret
	end

// _resolve_scratch_vregs(ops: arg0, count: arg1) — rewrites placeholder vregs 248..255 to max_user_vreg + 1 + k
align 4
_resolve_scratch_vregs:
	do
		let ops @ abi.arg0, cnt @ abi.arg1, maxv @ abi.arg2, has_sc @ abi.arg3
		let opv @ abi.arg4, vv @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1
		maxv = 0
		has_sc = 0
		t0 = 0
		while t0 <u cnt do
			t1 = t0
			t1 <<= 3
			t1 += ops
			opv:32 = mem8[t1 + 0]
			vv:32 = mem8[t1 + 1]
			if vv:32 >=u SH_SCRATCH_BASE then
				has_sc = 1
			elseif vv:32 <u 128 then
				if opv:32 ~= SH_OP_STORE_U32 then
					if opv:32 ~= SH_OP_SHARED_BYTES then
						if opv:32 ~= SH_OP_FS_OUT then
							match opv
								when SH_OP_SAMPLE_TEX2D, shir.SH_OP_SAMPLE_BINDLESS_2D, shir.SH_OP_SAMPLE_TEX2D_LZ, shir.SH_OP_GATHER_TEX2D, shir.SH_OP_GATHER_TEX2D_LZ, shir.SH_OP_SAMPLE_C_TEX2D, shir.SH_OP_SAMPLE_C_TEX2D_LZ, shir.SH_OP_GATHER_C_TEX2D, shir.SH_OP_GATHER_C_TEX2D_LZ, shir.SH_OP_IMAGE2D_LOAD, shir.SH_OP_IMAGE2D_STORE then
									vv:32 += 3
							end
							if vv:32 >u maxv:32 then
								maxv:32 = vv:32
							end
						end
					end
				end
			end
			vv:32 = mem8[t1 + 2]
			if vv:32 >=u SH_SCRATCH_BASE then
				has_sc = 1
			elseif vv:32 <u 128 then
				if opv:32 ~= SH_OP_LOAD_U32 then
					if opv:32 ~= SH_OP_MOV_UNIFORM then
						if opv:32 ~= SH_OP_MOV_SYS then
							if opv:32 ~= SH_OP_BARY_F then
								if opv:32 == SH_OP_PACK_UNORM4X8_F32 then
									vv:32 += 3
								end
								if vv:32 >u maxv:32 then
									maxv:32 = vv:32
								end
							end
						end
					end
				end
			end
			vv:32 = mem8[t1 + 3]
			if vv:32 >=u SH_SCRATCH_BASE then
				has_sc = 1
			elseif vv:32 <u 128 then
				if vv:32 >u maxv:32 then
					maxv:32 = vv:32
				end
			end
			match opv
				when shir.SH_OP_SAMPLE_C_TEX2D, shir.SH_OP_SAMPLE_C_TEX2D_LZ, shir.SH_OP_GATHER_C_TEX2D, shir.SH_OP_GATHER_C_TEX2D_LZ, shir.SH_OP_IMAGE2D_ATOMIC_ADD then
					vv:32 = mem8[t1 + 5]
					if vv:32 >u maxv:32 then
						maxv:32 = vv:32
					end
			end
			// Track 4th vreg operand packed in imm32 low byte (FMA/FNMA/DOT4/SELECT/ATOMIC_CAS)
			match opv
				when SH_OP_FMA, shir.SH_OP_FNMA, shir.SH_OP_DOT4_I8, shir.SH_OP_DOT4_U8, SH_OP_SELECT, SH_OP_ATOMIC_CAS_U32 then
					vv:32 = mem8[t1 + 4]
					if vv:32 >=u SH_SCRATCH_BASE then
						has_sc = 1
					elseif vv:32 <u 128 then
						if vv:32 >u maxv:32 then
							maxv:32 = vv:32
						end
					end
			end
			t0 += 1
		end
		if has_sc == 0 then
			ret
		end
		maxv += 1
		t0 = 0
		while t0 <u cnt do
			t1 = t0
			t1 <<= 3
			t1 += ops
			opv:32 = mem8[t1 + 0]
			vv:32 = mem8[t1 + 1]
			if vv:32 >=u SH_SCRATCH_BASE then
				vv:32 -= SH_SCRATCH_BASE
				vv:32 += maxv:32
				mem8[t1 + 1] = vv:32
			end
			vv:32 = mem8[t1 + 2]
			if vv:32 >=u SH_SCRATCH_BASE then
				vv:32 -= SH_SCRATCH_BASE
				vv:32 += maxv:32
				mem8[t1 + 2] = vv:32
			end
			vv:32 = mem8[t1 + 3]
			if vv:32 >=u SH_SCRATCH_BASE then
				vv:32 -= SH_SCRATCH_BASE
				vv:32 += maxv:32
				mem8[t1 + 3] = vv:32
			end
			match opv
				when SH_OP_FMA, shir.SH_OP_FNMA, shir.SH_OP_DOT4_I8, shir.SH_OP_DOT4_U8, SH_OP_SELECT, SH_OP_ATOMIC_CAS_U32 then
					vv:32 = mem8[t1 + 4]
					if vv:32 >=u SH_SCRATCH_BASE then
						vv:32 -= SH_SCRATCH_BASE
						vv:32 += maxv:32
						mem8[t1 + 4] = vv:32
					end
			end
			t0 += 1
		end
		ret
	end

// _lower_v2_target(sd: arg0, backend_id: arg1, out_buf: arg2, out_cap: arg3, art_p: arg4) -> code_bytes (>0) or <=0
// backend_id: 0=ir3_2, 1=spv2, 2=msl2, 3=eu2, 4=rdna2
align 4
_lower_v2_target:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let sd @ abi.s0, bk @ abi.s1, obuf @ abi.s2, ocap @ abi.s3, art @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sh_ir: shir.ShaderIr, ir2: shir.ShaderIr2, desc: shir.ShaderLowerDesc, ops2: u64, scr: u64), align 16
			sd := a0
			bk := a1
			obuf := a2
			ocap := a3
			art := a4
			t0 = mem64[sd + SD_OP_LEN]
			a0 = t0
			t1 = shir.ShaderIrOp2.SIZE
			a0 *= t1
			if a0 == 0 then
				a0 = shir.ShaderIrOp2.SIZE
			end
			invoke sys.alloc
			mem64[stack + frame.ops2] = r0
			movi @a0, 65536
			invoke sys.alloc
			mem64[stack + frame.scr] = r0

			t0 = mem64[sd + SD_OPS]
			mem64[stack + frame.sh_ir + shir.ShaderIr.ops] = t0
			t0 = mem64[sd + SD_OP_LEN]
			mem64[stack + frame.sh_ir + shir.ShaderIr.count] = t0
			mem64[stack + frame.sh_ir + shir.ShaderIr.cap] = t0
			t0 = mem32[sd + SD_LOCAL_X]
			mem32[stack + frame.sh_ir + shir.ShaderIr.local_x] = t0
			t0 = mem32[sd + SD_LOCAL_Y]
			mem32[stack + frame.sh_ir + shir.ShaderIr.local_y] = t0
			t0 = mem32[sd + SD_LOCAL_Z]
			mem32[stack + frame.sh_ir + shir.ShaderIr.local_z] = t0
			t0 = mem32[sd + SD_NUM_BUFS]
			t1 = mem32[sd + SD_STAGE]
			t1:32 <<= 8
			t0:32 |= t1:32
			mem32[stack + frame.sh_ir + shir.ShaderIr.num_bufs] = t0

			addr_stack @a0, frame.sh_ir
			addr_stack @a1, frame.ir2
			a2 = mem64[stack + frame.ops2]
			a3 = mem64[sd + SD_OP_LEN]
			invoke shir.upgrade_v1_to_v2
			if r0 == 0 then
				r0 = 0
				goto .done
			end

			addr_stack @t0, frame.ir2
			mem64[stack + frame.desc + shir.ShaderLowerDesc.ir_ptr] = t0
			mem64[stack + frame.desc + shir.ShaderLowerDesc.out_buf] = obuf
			mem64[stack + frame.desc + shir.ShaderLowerDesc.out_cap] = ocap
			t0 = mem64[stack + frame.scr]
			mem64[stack + frame.desc + shir.ShaderLowerDesc.scratch] = t0
			movi @t0, 65536
			mem64[stack + frame.desc + shir.ShaderLowerDesc.scratch_bytes] = t0
			mem64[stack + frame.desc + shir.ShaderLowerDesc.artifact] = art

			addr_stack @a0, frame.desc
			if bk == 0 then
				invoke gpu_ir3_2.lower_v2
			elseif bk == 1 then
				invoke gpu_spv2.lower_v2
			elseif bk == 2 then
				invoke gpu_msl2.lower_v2
				if r0 >s 0 then
					if r0 <u ocap then
						t0 = 0
						mem8[obuf + r0] = t0:32
					end
				end
			elseif bk == 3 then
				invoke gpu_eu2.lower_v2
			else
				invoke gpu_rdna2.lower_v2
			end
			.done:
		end
		ret
	end

// ============================================================================
// lower_target(abi.arg0=ShaderDecl*, abi.arg1=target, abi.arg2=ShaderMeta*, abi.arg3=ShaderProvSink*_or_0)
//   -> (abi.ret0=bytes_ptr, abi.arg1=bytes_len, abi.arg2=gpu_target_id (1..5))
// ============================================================================
lower_target:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let sd @ abi.s0, tgt @ abi.s1, meta @ abi.s2, out_buf @ abi.s3, slen @ abi.s4
		assert_distinct r0, a1, a2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(prov_sink: u64, cap_u: u64, is_r3: u64, sh_ir: u64[5], art: u64[4]), align 16
			sd = a0
			tgt = a1
			meta = a2
			mem64[stack + frame.prov_sink] = a3

			// Populate common meta fields
			t0 = mem64[sd + SD_OP_LEN]
			mem64[meta + SMETA_OP_COUNT] = t0
			t0 = mem32[sd + SD_NUM_BUFS]
			mem64[meta + SMETA_NUM_BUFS] = t0
			t1 = 0
			mem64[meta + SMETA_BUF_CBASE] = t1
			t0 <<= 1
			mem64[meta + SMETA_USER_CBASE] = t0
			t0 = mem64[sd + SD_LOCAL_X]
			mem64[meta + SMETA_LOCAL_X] = t0
			t0 = mem64[sd + SD_LOCAL_Y]
			mem64[meta + SMETA_LOCAL_Y] = t0
			t0 = mem64[sd + SD_LOCAL_Z]
			mem64[meta + SMETA_LOCAL_Z] = t0
			mem64[meta + SMETA_FULLREGS] = t1
			mem64[meta + SMETA_CONSTVEC4S] = t1
			mem64[meta + SMETA_BSTACK] = t1

			// Target 1: shader_ir
			a0 = tgt
			addr.near @a1, sh_s_tgt_ir
			invoke sys.strcaseeq
			if r0 ~= 0 then
				slen = mem64[sd + SD_OP_LEN]
				t0 = slen
				t0 <<= 3            // bytes = op_len * 8
				mem64[stack + frame.cap_u] = t0
				a0 = t0
				if a0 == 0 then
					a0 = 8
				end
				invoke sys.alloc
				out_buf = r0
				a1 = mem64[sd + SD_OPS]
				t0 = 0
				while t0 <s slen do
					t1 = mem64[a1 + t0 * 8]
					mem64[out_buf + t0 * 8] = t1
					t0 += 1
				end
				a1 = mem64[stack + frame.prov_sink]
				if a1 ~= 0 then
					a2 = mem64[a1 + shir.ShaderProvSink.recs]
					if a2 ~= 0 then
						a3 = mem64[a1 + shir.ShaderProvSink.rec_cap]
						t0 = 0
						while t0 <s slen do
							if t0 >=u a3 then
								break
							end
							t1 = t0
							t1 <<= 4
							a4 = a2
							a4 += t1
							t1 = t0
							t1 <<= 3
							mem32[a4 + shir.ShaderProvRec.byte_off] = t1
							t1 = 8
							mem32[a4 + shir.ShaderProvRec.byte_len] = t1
							mem32[a4 + shir.ShaderProvRec.ir_op_idx] = t0
							t1 = 0
							mem32[a4 + shir.ShaderProvRec.flags] = t1
							t0 += 1
						end
						mem64[a1 + shir.ShaderProvSink.rec_cnt] = t0
					end
				end
				a1 = mem64[stack + frame.cap_u]
				mem64[meta + SMETA_SIZE] = a1
				mem64[meta + SMETA_INSTRLEN] = slen
				r0 = out_buf
				a2 = GPU_TGT_SHADER_IR
				goto .lt_ret
			end

			// Reject RDNA2-only operations before dispatch, including mixed V2 shaders.
			t0 = mem64[sd + SD_RDNA2_ONLY]
			if t0 ~= 0 then
				a0 = tgt
				addr.near @a1, sh_s_tgt_r2
				invoke sys.strcaseeq
				if r0 == 0 then
					a1 = 0
					a2 = 2
					goto .lt_ret
				end
				goto .lt_rdna2
			end

			// Target 2: adreno_a7xx (delegates to std/gpu/adreno/ir3.asm)
			a0 = tgt
			addr.near @a1, sh_s_tgt_a7
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = mem64[sd + SD_OPS]
				a1 = mem64[sd + SD_OP_LEN]
				a2 = 16
				invoke shir.native_texture_slot
				if r0 ~= 0 then
					goto .lt_texture_limit
				end
				slen = mem64[sd + SD_OP_LEN]
				t0 = slen
				t0 <<= 4
				t0 += 32            // cap_insns
				mem64[stack + frame.cap_u] = t0
				a0 = t0
				a0 <<= 3
				invoke sys.alloc
				out_buf = r0

				t0 = mem64[sd + SD_OPS]
				mem64[stack + frame.sh_ir + shir.ShaderIr.ops] = t0
				mem64[stack + frame.sh_ir + shir.ShaderIr.count] = slen
				mem64[stack + frame.sh_ir + shir.ShaderIr.cap] = slen
				t0 = mem32[sd + SD_LOCAL_X]
				mem32[stack + frame.sh_ir + shir.ShaderIr.local_x] = t0
				t0 = mem32[sd + SD_LOCAL_Y]
				mem32[stack + frame.sh_ir + shir.ShaderIr.local_y] = t0
				t0 = mem32[sd + SD_LOCAL_Z]
				mem32[stack + frame.sh_ir + shir.ShaderIr.local_z] = t0
				t0 = mem32[sd + SD_NUM_BUFS]
				t1 = mem32[sd + SD_STAGE]
				t1:32 <<= 8
				t0:32 |= t1:32
				mem32[stack + frame.sh_ir + shir.ShaderIr.num_bufs] = t0

				a0 = mem64[sd + SD_OPS]
				a1 = slen
				invoke _has_v2_ops
				if r0 ~= 0 then
					a0 = sd
					a1 = 0
					a2 = out_buf
					a3 = mem64[stack + frame.cap_u]
					a3 <<= 3
					addr_stack @a4, frame.art
					invoke _lower_v2_target
					if r0 <=s 0 then
						goto .lt_fail
					end
				else
					addr_stack @a0, frame.sh_ir
					a1 = out_buf
					a2 = mem64[stack + frame.cap_u]
					addr_stack @a3, frame.art
					a4 = mem64[stack + frame.prov_sink]
					invoke gpu_ir3.lower_with_prov
					if r0 == 0 then
						goto .lt_fail
					end
				end

				a1 = mem64[stack + frame.art + shir.ShaderArtifact.code_bytes]
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.instr_units]
				mem64[meta + SMETA_SIZE] = a1
				mem64[meta + SMETA_INSTRLEN] = t0
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.full_regs]
				mem64[meta + SMETA_FULLREGS] = t0
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.const_vec4s]
				mem64[meta + SMETA_CONSTVEC4S] = t0
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.flags]
				t1 = mem32[sd + SD_STAGE]
				if t1:32 ~= shir.SH_STAGE_COMPUTE then
					t0:32 &= 0x7f
				end
				mem64[meta + SMETA_BSTACK] = t0
				r0 = out_buf
				a2 = GPU_TGT_IR3
				goto .lt_ret
			end

			// Target 3: spirv10 (delegates to std/gpu/spirv.asm)
			a0 = tgt
			addr.near @a1, sh_s_tgt_spv
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = mem64[sd + SD_OPS]
				a1 = mem64[sd + SD_OP_LEN]
				a2 = 4
				invoke shir.native_texture_slot
				if r0 ~= 0 then
					goto .lt_texture_limit4
				end
				slen = mem64[sd + SD_OP_LEN]
				t0 = slen
				t0 <<= 7
				t0 += 1024          // cap_words
				mem64[stack + frame.cap_u] = t0
				a0 = t0
				a0 <<= 2
				invoke sys.alloc
				out_buf = r0

				t0 = mem64[sd + SD_OPS]
				mem64[stack + frame.sh_ir + shir.ShaderIr.ops] = t0
				mem64[stack + frame.sh_ir + shir.ShaderIr.count] = slen
				mem64[stack + frame.sh_ir + shir.ShaderIr.cap] = slen
				t0 = mem32[sd + SD_LOCAL_X]
				mem32[stack + frame.sh_ir + shir.ShaderIr.local_x] = t0
				t0 = mem32[sd + SD_LOCAL_Y]
				mem32[stack + frame.sh_ir + shir.ShaderIr.local_y] = t0
				t0 = mem32[sd + SD_LOCAL_Z]
				mem32[stack + frame.sh_ir + shir.ShaderIr.local_z] = t0
				t0 = mem32[sd + SD_NUM_BUFS]
				t1 = mem32[sd + SD_STAGE]
				t1:32 <<= 8
				t0:32 |= t1:32
				mem32[stack + frame.sh_ir + shir.ShaderIr.num_bufs] = t0

				a0 = mem64[sd + SD_OPS]
				a1 = slen
				invoke _has_v2_ops
				if r0 ~= 0 then
					a0 = sd
					a1 = 1
					a2 = out_buf
					a3 = mem64[stack + frame.cap_u]
					a3 <<= 2
					addr_stack @a4, frame.art
					invoke _lower_v2_target
					if r0 <=s 0 then
						goto .lt_fail
					end
				else
					addr_stack @a0, frame.sh_ir
					a1 = out_buf
					a2 = mem64[stack + frame.cap_u]
					addr_stack @a3, frame.art
					a4 = mem64[stack + frame.prov_sink]
					invoke gpu_spv.lower_with_prov
					if r0 == 0 then
						goto .lt_fail
					end
				end

				a1 = mem64[stack + frame.art + shir.ShaderArtifact.code_bytes]
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.instr_units]
				mem64[meta + SMETA_SIZE] = a1
				mem64[meta + SMETA_INSTRLEN] = t0
				r0 = out_buf
				a2 = GPU_TGT_SPIRV10
				goto .lt_ret
			end

			// Target 6: apple_msl (delegates to std/gpu/apple/msl.asm; emits NUL-terminated MSL text)
			a0 = tgt
			addr.near @a1, sh_s_tgt_msl
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = mem64[sd + SD_OPS]
				a1 = mem64[sd + SD_OP_LEN]
				a2 = 16
				invoke shir.native_texture_slot
				if r0 ~= 0 then
					goto .lt_texture_limit
				end
				slen = mem64[sd + SD_OP_LEN]
				t0 = slen
				t0 <<= 8
				t0 += 4095          // generous cap_bytes for lowered MSL text
				mem64[stack + frame.cap_u] = t0
				a0 = t0
				invoke sys.alloc
				out_buf = r0

				t0 = mem64[sd + SD_OPS]
				mem64[stack + frame.sh_ir + shir.ShaderIr.ops] = t0
				mem64[stack + frame.sh_ir + shir.ShaderIr.count] = slen
				mem64[stack + frame.sh_ir + shir.ShaderIr.cap] = slen
				t0 = mem32[sd + SD_LOCAL_X]
				mem32[stack + frame.sh_ir + shir.ShaderIr.local_x] = t0
				t0 = mem32[sd + SD_LOCAL_Y]
				mem32[stack + frame.sh_ir + shir.ShaderIr.local_y] = t0
				t0 = mem32[sd + SD_LOCAL_Z]
				mem32[stack + frame.sh_ir + shir.ShaderIr.local_z] = t0
				t0 = mem32[sd + SD_NUM_BUFS]
				t1 = mem32[sd + SD_STAGE]
				t1:32 <<= 8
				t0:32 |= t1:32
				mem32[stack + frame.sh_ir + shir.ShaderIr.num_bufs] = t0

				a0 = mem64[sd + SD_OPS]
				a1 = slen
				invoke _has_v2_ops
				if r0 ~= 0 then
					a0 = sd
					a1 = 2
					a2 = out_buf
					a3 = mem64[stack + frame.cap_u]
					addr_stack @a4, frame.art
					invoke _lower_v2_target
					if r0 <=s 0 then
						goto .lt_fail
					end
				else
					addr_stack @a0, frame.sh_ir
					a1 = out_buf
					a2 = mem64[stack + frame.cap_u]
					addr_stack @a3, frame.art
					invoke gpu_msl.lower
					if r0 <s 0 then
						goto .lt_fail
					end
				end

				a1 = mem64[stack + frame.art + shir.ShaderArtifact.code_bytes]
				a1 += 1             // include trailing NUL so emitted blob is directly usable as C string
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.instr_units]
				mem64[meta + SMETA_SIZE] = a1
				mem64[meta + SMETA_INSTRLEN] = t0
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.full_regs]
				mem64[meta + SMETA_FULLREGS] = t0
				r0 = out_buf
				a2 = GPU_TGT_APPLE_MSL
				goto .lt_ret
			end

			// Target 15: dxil (delegates to std/gpu/dxil.asm; emits signed DXBC/DXIL container)
			a0 = tgt
			addr.near @a1, sh_s_tgt_dxil
			invoke sys.strcaseeq
			if r0 ~= 0 then
				slen = mem64[sd + SD_OP_LEN]
				t0 = slen
				t0 <<= 7
				movi @t1, 16384
				t0 += t1            // generous cap_bytes for DXBC + LLVM 3.7 bitcode
				mem64[stack + frame.cap_u] = t0
				a0 = t0
				invoke sys.alloc
				out_buf = r0

				t0 = mem64[sd + SD_OPS]
				mem64[stack + frame.sh_ir + shir.ShaderIr.ops] = t0
				mem64[stack + frame.sh_ir + shir.ShaderIr.count] = slen
				mem64[stack + frame.sh_ir + shir.ShaderIr.cap] = slen
				t0 = mem32[sd + SD_LOCAL_X]
				mem32[stack + frame.sh_ir + shir.ShaderIr.local_x] = t0
				t0 = mem32[sd + SD_LOCAL_Y]
				mem32[stack + frame.sh_ir + shir.ShaderIr.local_y] = t0
				t0 = mem32[sd + SD_LOCAL_Z]
				mem32[stack + frame.sh_ir + shir.ShaderIr.local_z] = t0
				t0 = mem32[sd + SD_NUM_BUFS]
				t1 = mem32[sd + SD_STAGE]
				t1:32 <<= 8
				t0:32 |= t1:32
				mem32[stack + frame.sh_ir + shir.ShaderIr.num_bufs] = t0

				addr_stack @a0, frame.sh_ir
				a1 = out_buf
				a2 = mem64[stack + frame.cap_u]
				addr_stack @a3, frame.art
				invoke gpu_dxil.lower
				if r0 <s 0 then
					goto .lt_fail
				end

				a1 = mem64[stack + frame.art + shir.ShaderArtifact.code_bytes]
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.instr_units]
				mem64[meta + SMETA_SIZE] = a1
				mem64[meta + SMETA_INSTRLEN] = t0
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.full_regs]
				mem64[meta + SMETA_FULLREGS] = t0
				r0 = out_buf
				a2 = GPU_TGT_DXIL
				goto .lt_ret
			end

			// Targets 16, 17, 18 & portable `cpu` alias (delegates to std/gpu/cpu/{x64_sse2,x64_avx2,a64_neon}.asm)
			a0 = tgt
			addr.near @a1, sh_s_tgt_cpu
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[state + sapphire.ST_ARCH]
				if t0 == sapphire.ARCH_AARCH64 then
					a2 = GPU_TGT_CPU_NEON
				else
					a2 = GPU_TGT_CPU_SSE2
				end
				goto .lt_cpu_go
			end
			a0 = tgt
			addr.near @a1, sh_s_tgt_csse2
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a2 = GPU_TGT_CPU_SSE2
				goto .lt_cpu_go
			end
			a0 = tgt
			addr.near @a1, sh_s_tgt_cavx2
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a2 = GPU_TGT_CPU_AVX2
				goto .lt_cpu_go
			end
			a0 = tgt
			addr.near @a1, sh_s_tgt_cneon
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a2 = GPU_TGT_CPU_NEON
				goto .lt_cpu_go
			end
			goto .lt_not_cpu

			.lt_cpu_go:
			mem64[stack + frame.cap_u] = a2 // save chosen GPU_TGT_CPU_* temporarily
			slen = mem64[sd + SD_OP_LEN]
			t0 = slen
			t0 <<= 8
			movi @t1, 8192
			t0 += t1            // generous cap_bytes for native AOT CPU SIMD machine code
			mem64[stack + frame.art + 0] = t0 // save cap_bytes
			a0 = t0
			invoke sys.alloc
			out_buf = r0

			t0 = mem64[sd + SD_OPS]
			mem64[stack + frame.sh_ir + shir.ShaderIr.ops] = t0
			mem64[stack + frame.sh_ir + shir.ShaderIr.count] = slen
			mem64[stack + frame.sh_ir + shir.ShaderIr.cap] = slen
			t0 = mem32[sd + SD_LOCAL_X]
			mem32[stack + frame.sh_ir + shir.ShaderIr.local_x] = t0
			t0 = mem32[sd + SD_LOCAL_Y]
			mem32[stack + frame.sh_ir + shir.ShaderIr.local_y] = t0
			t0 = mem32[sd + SD_LOCAL_Z]
			mem32[stack + frame.sh_ir + shir.ShaderIr.local_z] = t0
			t0 = mem32[sd + SD_NUM_BUFS]
			t1 = mem32[sd + SD_STAGE]
			t1:32 <<= 8
			t0:32 |= t1:32
			mem32[stack + frame.sh_ir + shir.ShaderIr.num_bufs] = t0

			a2 = mem64[stack + frame.art + 0] // cap_bytes
			t0 = mem64[stack + frame.cap_u]   // GPU_TGT_CPU_*
			addr_stack @a0, frame.sh_ir
			a1 = out_buf
			addr_stack @a3, frame.art
			if t0 == GPU_TGT_CPU_NEON then
				invoke gpu_cpu_neon.lower
			elseif t0 == GPU_TGT_CPU_AVX2 then
				t1 = mem64[state + sapphire.ST_ABI]
				if t1 == sapphire.ABI_WIN64_X64 then
					invoke gpu_cpu_avx2.lower_win64
				else
					invoke gpu_cpu_avx2.lower
				end
			else
				t1 = mem64[state + sapphire.ST_ABI]
				if t1 == sapphire.ABI_WIN64_X64 then
					invoke gpu_cpu_sse2.lower_win64
				else
					invoke gpu_cpu_sse2.lower
				end
			end
			if r0 <s 0 then
				goto .lt_fail
			end

			a1 = mem64[stack + frame.art + shir.ShaderArtifact.code_bytes]
			t0 = mem32[stack + frame.art + shir.ShaderArtifact.instr_units]
			mem64[meta + SMETA_SIZE] = a1
			mem64[meta + SMETA_INSTRLEN] = t0
			t0 = mem32[stack + frame.art + shir.ShaderArtifact.full_regs]
			mem64[meta + SMETA_FULLREGS] = t0
			r0 = out_buf
			a2 = mem64[stack + frame.cap_u]
			goto .lt_ret

			.lt_not_cpu:

			// Targets 7, 12, 13, 14: intel_xe, intel_gen9, intel_gen12, intel_xe2 (delegates to std/gpu/intel/eu.asm)
			t1 = 0
			a0 = tgt
			addr.near @a1, sh_s_tgt_xe
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = gpu_eu.ISA_XE
				t1 = GPU_TGT_INTEL_XE
			else
				a0 = tgt
				addr.near @a1, sh_s_tgt_gen9
				invoke sys.strcaseeq
				if r0 ~= 0 then
					t0 = gpu_eu.ISA_GEN9
					t1 = GPU_TGT_INTEL_GEN9
				else
					a0 = tgt
					addr.near @a1, sh_s_tgt_gen12
					invoke sys.strcaseeq
					if r0 ~= 0 then
						t0 = gpu_eu.ISA_GEN12
						t1 = GPU_TGT_INTEL_GEN12
					else
						a0 = tgt
						addr.near @a1, sh_s_tgt_xe2
						invoke sys.strcaseeq
						if r0 ~= 0 then
							t0 = gpu_eu.ISA_XE2
							t1 = GPU_TGT_INTEL_XE2
						end
					end
				end
			end
			if t1 ~= 0 then
				mem64[stack + frame.is_r3] = t0
				mem64[stack + frame.cap_u] = t1
				slen = mem64[sd + SD_OP_LEN]
				t0 = slen
				t0 <<= 9            // generous cap_bytes (512 bytes/op for multi-insn ops like pack_unorm4x8)
				t0 += 512
				a0 = t0
				invoke sys.alloc
				out_buf = r0

				t0 = mem64[sd + SD_OPS]
				mem64[stack + frame.sh_ir + shir.ShaderIr.ops] = t0
				mem64[stack + frame.sh_ir + shir.ShaderIr.count] = slen
				mem64[stack + frame.sh_ir + shir.ShaderIr.cap] = slen
				t0 = mem32[sd + SD_LOCAL_X]
				mem32[stack + frame.sh_ir + shir.ShaderIr.local_x] = t0
				t0 = mem32[sd + SD_LOCAL_Y]
				mem32[stack + frame.sh_ir + shir.ShaderIr.local_y] = t0
				t0 = mem32[sd + SD_LOCAL_Z]
				mem32[stack + frame.sh_ir + shir.ShaderIr.local_z] = t0
				t0 = mem32[sd + SD_NUM_BUFS]
				t1 = mem32[sd + SD_STAGE]
				t1:32 <<= 8
				t0:32 |= t1:32
				mem32[stack + frame.sh_ir + shir.ShaderIr.num_bufs] = t0

				a0 = mem64[sd + SD_OPS]
				a1 = slen
				invoke _has_v2_ops
				if r0 ~= 0 then
					a0 = sd
					a1 = 3
					a2 = out_buf
					a3 = slen
					a3 <<= 9
					a3 += 512
					addr_stack @a4, frame.art
					invoke _lower_v2_target
					if r0 <=s 0 then
						goto .lt_fail
					end
				else
					addr_stack @a0, frame.sh_ir
					a1 = out_buf
					a2 = slen
					a2 <<= 9
					a2 += 512
					addr_stack @a3, frame.art
					a4 = mem64[stack + frame.is_r3]
					invoke gpu_eu.lower_isa
					if r0 ~= 0 then
						goto .lt_fail
					end
				end

				a1 = mem64[stack + frame.art + shir.ShaderArtifact.code_bytes]
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.instr_units]
				mem64[meta + SMETA_SIZE] = a1
				mem64[meta + SMETA_INSTRLEN] = t0
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.full_regs]
				mem64[meta + SMETA_FULLREGS] = t0
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.const_vec4s]
				mem64[meta + SMETA_CONSTVEC4S] = t0
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.buf_cbase]
				mem64[meta + SMETA_BUF_CBASE] = t0
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.user_cbase]
				mem64[meta + SMETA_USER_CBASE] = t0
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.flags]
				mem64[meta + SMETA_BSTACK] = t0
				r0 = out_buf
				a2 = mem64[stack + frame.cap_u]
				goto .lt_ret
			end

			// Target 8: nvidia_sm80 (delegates to std/gpu/nvidia/sass.asm)
			a0 = tgt
			addr.near @a1, sh_s_tgt_nv80
			invoke sys.strcaseeq
			if r0 ~= 0 then
				slen = mem64[sd + SD_OP_LEN]
				t0 = slen
				t0 <<= 9            // generous cap_bytes (512 bytes/op for multi-insn ops)
				t0 += 512
				mem64[stack + frame.cap_u] = t0
				a0 = t0
				invoke sys.alloc
				out_buf = r0

				t0 = mem64[sd + SD_OPS]
				mem64[stack + frame.sh_ir + shir.ShaderIr.ops] = t0
				mem64[stack + frame.sh_ir + shir.ShaderIr.count] = slen
				mem64[stack + frame.sh_ir + shir.ShaderIr.cap] = slen
				t0 = mem32[sd + SD_LOCAL_X]
				mem32[stack + frame.sh_ir + shir.ShaderIr.local_x] = t0
				t0 = mem32[sd + SD_LOCAL_Y]
				mem32[stack + frame.sh_ir + shir.ShaderIr.local_y] = t0
				t0 = mem32[sd + SD_LOCAL_Z]
				mem32[stack + frame.sh_ir + shir.ShaderIr.local_z] = t0
				t0 = mem32[sd + SD_NUM_BUFS]
				t1 = mem32[sd + SD_STAGE]
				t1:32 <<= 8
				t0:32 |= t1:32
				mem32[stack + frame.sh_ir + shir.ShaderIr.num_bufs] = t0

				addr_stack @a0, frame.sh_ir
				a1 = out_buf
				a2 = mem64[stack + frame.cap_u]
				addr_stack @a3, frame.art
				a4 = 80
				a5 = mem64[stack + frame.prov_sink]
				invoke gpu_sass.lower_with_prov
				if r0 <s 0 then
					goto .lt_fail
				end

				a1 = mem64[stack + frame.art + shir.ShaderArtifact.code_bytes]
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.instr_units]
				mem64[meta + SMETA_SIZE] = a1
				mem64[meta + SMETA_INSTRLEN] = t0
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.full_regs]
				mem64[meta + SMETA_FULLREGS] = t0
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.const_vec4s]
				mem64[meta + SMETA_CONSTVEC4S] = t0
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.buf_cbase]
				mem64[meta + SMETA_BUF_CBASE] = t0
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.user_cbase]
				mem64[meta + SMETA_USER_CBASE] = t0
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.flags]
				mem64[meta + SMETA_BSTACK] = t0
				r0 = out_buf
				a2 = GPU_TGT_NVIDIA_SM80
				goto .lt_ret
			end

			// Targets 9, 10, 11: nvidia_sm30, nvidia_sm35, nvidia_sm50 (delegates to std/gpu/nvidia/sass64.asm)
			t0 = 0
			a0 = tgt
			addr.near @a1, sh_s_tgt_nv30
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = 30
				t1 = GPU_TGT_NVIDIA_SM30
			else
				a0 = tgt
				addr.near @a1, sh_s_tgt_nv35
				invoke sys.strcaseeq
				if r0 ~= 0 then
					t0 = 35
					t1 = GPU_TGT_NVIDIA_SM35
				else
					a0 = tgt
					addr.near @a1, sh_s_tgt_nv50
					invoke sys.strcaseeq
					if r0 ~= 0 then
						t0 = 50
						t1 = GPU_TGT_NVIDIA_SM50
					else
						t0 = 0
					end
				end
			end
			if t0 ~= 0 then
				mem64[stack + frame.is_r3] = t0
				mem64[stack + frame.cap_u] = t1
				slen = mem64[sd + SD_OP_LEN]
				t0 = slen
				t0 <<= 9            // generous cap_bytes (512 bytes/op for multi-insn ops)
				t0 += 512
				a0 = t0
				invoke sys.alloc
				out_buf = r0

				t0 = mem64[sd + SD_OPS]
				mem64[stack + frame.sh_ir + shir.ShaderIr.ops] = t0
				mem64[stack + frame.sh_ir + shir.ShaderIr.count] = slen
				mem64[stack + frame.sh_ir + shir.ShaderIr.cap] = slen
				t0 = mem32[sd + SD_LOCAL_X]
				mem32[stack + frame.sh_ir + shir.ShaderIr.local_x] = t0
				t0 = mem32[sd + SD_LOCAL_Y]
				mem32[stack + frame.sh_ir + shir.ShaderIr.local_y] = t0
				t0 = mem32[sd + SD_LOCAL_Z]
				mem32[stack + frame.sh_ir + shir.ShaderIr.local_z] = t0
				t0 = mem32[sd + SD_NUM_BUFS]
				t1 = mem32[sd + SD_STAGE]
				t1:32 <<= 8
				t0:32 |= t1:32
				mem32[stack + frame.sh_ir + shir.ShaderIr.num_bufs] = t0

				addr_stack @a0, frame.sh_ir
				a1 = out_buf
				a2 = slen
				a2 <<= 9
				a2 += 512
				addr_stack @a3, frame.art
				a4 = mem64[stack + frame.is_r3]
				a5 = mem64[stack + frame.prov_sink]
				invoke gpu_sass64.lower_with_prov
				if r0 <s 0 then
					goto .lt_fail
				end

				a1 = mem64[stack + frame.art + shir.ShaderArtifact.code_bytes]
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.instr_units]
				mem64[meta + SMETA_SIZE] = a1
				mem64[meta + SMETA_INSTRLEN] = t0
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.full_regs]
				mem64[meta + SMETA_FULLREGS] = t0
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.const_vec4s]
				mem64[meta + SMETA_CONSTVEC4S] = t0
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.buf_cbase]
				mem64[meta + SMETA_BUF_CBASE] = t0
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.user_cbase]
				mem64[meta + SMETA_USER_CBASE] = t0
				t0 = mem32[stack + frame.art + shir.ShaderArtifact.flags]
				mem64[meta + SMETA_BSTACK] = t0
				r0 = out_buf
				a2 = mem64[stack + frame.cap_u]
				goto .lt_ret
			end

			// Targets 4 & 5: amd_rdna2 & amd_rdna3 (delegates to std/gpu/amd/rdna.asm)
			a0 = tgt
			addr.near @a1, sh_s_tgt_r2
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = tgt
				addr.near @a1, sh_s_tgt_r3
				invoke sys.strcaseeq
				if r0 == 0 then
					goto .lt_bad
				end
				t0 = 1
			else
				.lt_rdna2:
				t0 = 0
			end
			mem64[stack + frame.is_r3] = t0

			a0 = mem64[sd + SD_OPS]
			a1 = mem64[sd + SD_OP_LEN]
			a2 = 16
			invoke shir.native_texture_slot
			if r0 ~= 0 then
				goto .lt_texture_limit
			end
			slen = mem64[sd + SD_OP_LEN]
			t0 = slen
			t0 <<= 5                // 27 dwords for exclusive f32 extrema + 3 for reload + 2 for spill
			t0 += 128               // prologue and alignment
			mem64[stack + frame.cap_u] = t0
			a0 = t0
			a0 <<= 2
			invoke sys.alloc
			out_buf = r0

			t0 = mem64[sd + SD_OPS]
			mem64[stack + frame.sh_ir + shir.ShaderIr.ops] = t0
			mem64[stack + frame.sh_ir + shir.ShaderIr.count] = slen
			mem64[stack + frame.sh_ir + shir.ShaderIr.cap] = slen
			t0 = mem32[sd + SD_LOCAL_X]
			mem32[stack + frame.sh_ir + shir.ShaderIr.local_x] = t0
			t0 = mem32[sd + SD_LOCAL_Y]
			mem32[stack + frame.sh_ir + shir.ShaderIr.local_y] = t0
			t0 = mem32[sd + SD_LOCAL_Z]
			mem32[stack + frame.sh_ir + shir.ShaderIr.local_z] = t0
			t0 = mem32[sd + SD_NUM_BUFS]
			t1 = mem32[sd + SD_STAGE]
			t1:32 <<= 8
			t0:32 |= t1:32
			mem32[stack + frame.sh_ir + shir.ShaderIr.num_bufs] = t0

			a0 = mem64[sd + SD_OPS]
			a1 = slen
			invoke _has_v2_ops
			if r0 ~= 0 then
				a0 = sd
				a1 = 4
				a2 = out_buf
				a3 = mem64[stack + frame.cap_u]
				a3 <<= 2
				addr_stack @a4, frame.art
				invoke _lower_v2_target
				if r0 <=s 0 then
					goto .lt_fail
				end
			else
				addr_stack @a0, frame.sh_ir
				a1 = out_buf
				a2 = mem64[stack + frame.cap_u]
				addr_stack @a3, frame.art
				t0 = mem64[stack + frame.is_r3]
				if t0 ~= 0 then
					a4 = gpu_rdna.RDNA_GEN_3
				else
					a4 = gpu_rdna.RDNA_GEN_2
				end
				a5 = mem64[stack + frame.prov_sink]
				invoke gpu_rdna.lower_with_prov
				if r0 == 0 then
					goto .lt_fail
				end
			end

			a1 = mem64[stack + frame.art + shir.ShaderArtifact.code_bytes]
			t0 = mem32[stack + frame.art + shir.ShaderArtifact.instr_units]
			mem64[meta + SMETA_SIZE] = a1
			mem64[meta + SMETA_INSTRLEN] = t0
			t0 = mem32[stack + frame.art + shir.ShaderArtifact.full_regs]
			mem64[meta + SMETA_FULLREGS] = t0
			t0 = mem32[stack + frame.art + shir.ShaderArtifact.const_vec4s]
			mem64[meta + SMETA_CONSTVEC4S] = t0
			t0 = mem32[stack + frame.art + shir.ShaderArtifact.buf_cbase]
			mem64[meta + SMETA_BUF_CBASE] = t0
			t0 = mem32[stack + frame.art + shir.ShaderArtifact.user_cbase]
			mem64[meta + SMETA_USER_CBASE] = t0
			t0 = mem32[stack + frame.art + shir.ShaderArtifact.flags]
			mem64[meta + SMETA_BSTACK] = t0
			r0 = out_buf
			t0 = mem64[stack + frame.is_r3]
			if t0 ~= 0 then
				a2 = GPU_TGT_RDNA3
			else
				a2 = GPU_TGT_RDNA2
			end
			goto .lt_ret

			.lt_texture_limit4:
			r0 = 0
			a1 = 0
			a2 = 5
			goto .lt_ret
			.lt_texture_limit:
			r0 = 0
			a1 = 0
			a2 = 4
			goto .lt_ret
			.lt_fail:
			a2 = 1
			movi @t0, -8
			if r0 == t0 then
				a2 = 3 // GPU_ERR_UNSUPPORTED
			end
			r0 = 0
			a1 = 0
			goto .lt_ret
			.lt_bad:
			r0 = 0
			a1 = 0
			a2 = 0
			.lt_ret:
		end
		ret
	end

// ============================================================================
// emit_as(abi.arg0=EmitAsArgs*)
// ============================================================================
emit_as:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let eaa @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(meta_pfx: u64, prov_sink: u64, sd: u64, bptr: u64, blen: u64, gtgt: u64, smeta: u64[12], sea: u64[8], acia: u64[7]), align 16
			eaa = a0
			t0 = 0
			mem64[stack + frame.meta_pfx] = t0

			// Consume 'as'
			sv1 = mem64[eaa + EAA_POS_PTR]
			t0 = mem64[sv1]
			t0 += 1
			mem64[sv1] = t0

			// Reject inside nobits or address region
			a0 = mem64[eaa + EAA_CUR_REGION]
			if a0 >=s 0 then
				invoke core.reg_ptr
				t0 = mem64[r0 + sapphire.RG_ATTRS]
				t1 = sapphire.REG_ATTR_NOBITS | sapphire.REG_ATTR_ADDRESS
				t0 &= t1
				if t0 ~= 0 then
					goto .ea_err_nobits
				end
			end

			// Parse target name (or `gpu.target` when --gpu is active)
			sv2 = mem64[eaa + EAA_TOKS]
			sv3 = mem64[eaa + EAA_NTOKS]
			a1 = mem64[sv1]
			if a1 >=s sv3 then
				goto .ea_err_syn
			end
			a0 = sv2
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .ea_err_syn
			end
			sv4 = mem64[r0 + sapphire.TK_TEXT]    // target_name
			t0 = mem64[sv1]
			t0 += 1
			mem64[sv1] = t0

			// Check `gpu.target`
			a0 = sv4
			addr.near @a1, sh_s_gpu_ns
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[sv1]
				t1 = t0
				t1 += 1
				if t1 <s sv3 then
					a0 = sv2
					a1 = t0
					invoke lexer.tok_ptr
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 == sapphire.TOK_DOT then
						a0 = sv2
						a1 = mem64[sv1]
						a1 += 1
						invoke lexer.tok_ptr
						t0 = mem64[r0 + sapphire.TK_KIND]
						if t0 ~= sapphire.TOK_IDENT then
							goto .ea_err_syn
						end
						a0 = mem64[r0 + sapphire.TK_TEXT]
						addr.near @a1, sh_s_target
						invoke sys.strcaseeq
						if r0 == 0 then
							goto .ea_err_syn
						end
						t0 = mem64[sv1]
						t0 += 2
						mem64[sv1] = t0
						sv4 = mem64[state + sapphire.ST_GPU_NAME]
						if sv4 == 0 then
							goto .ea_err_tgt
						end
					end
				end
			end

			// Optional `, meta=<prefix>`
			a1 = mem64[sv1]
			if a1 <s sv3 then
				a0 = sv2
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_COMMA then
					t0 = mem64[sv1]
					t0 += 1
					mem64[sv1] = t0
					t1 = t0
					t1 += 2
					if t1 >=s sv3 then
						goto .ea_err_syn
					end
					a0 = sv2
					a1 = t0
					invoke lexer.tok_ptr
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 ~= sapphire.TOK_IDENT then
						goto .ea_err_syn
					end
					a0 = mem64[r0 + sapphire.TK_TEXT]
					addr.near @a1, sh_s_meta
					invoke sys.strcaseeq
					if r0 == 0 then
						goto .ea_err_syn
					end
					a0 = sv2
					a1 = mem64[sv1]
					a1 += 1
					invoke lexer.tok_ptr
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 ~= sapphire.TOK_EQ then
						goto .ea_err_syn
					end
					a0 = sv2
					a1 = mem64[sv1]
					a1 += 2
					invoke lexer.tok_ptr
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 ~= sapphire.TOK_IDENT then
						goto .ea_err_syn
					end
					t0 = mem64[r0 + sapphire.TK_TEXT]
					mem64[stack + frame.meta_pfx] = t0
					t1 = mem64[sv1]
					t1 += 3
					mem64[sv1] = t1
					a0 = t0
					invoke core.is_reserved
					if r0 ~= 0 then
						goto .ea_err_meta
					end
					a0 = mem64[eaa + EAA_MID]
					a1 = mem64[stack + frame.meta_pfx]
					invoke core.find_mod_in_scope
					if r0 >=s 0 then
						goto .ea_err_meta
					end
				end
			end

			// Expect EOL and skip line
			a0 = sv2
			a1 = sv3
			a2 = mem64[sv1]
			invoke at_eol
			if r0 == 0 then
				goto .ea_err_syn
			end
			a0 = sv2
			a1 = sv3
			a2 = sv1
			invoke skip_line

			// Lookup shader declaration
			a0 = mem64[eaa + EAA_TARGET_MOD]
			a1 = mem64[eaa + EAA_SH_NAME]
			invoke find_decl
			if r0 <s 0 then
				goto .ea_err_unk
			end
			a0 := r0
			invoke ptr
			sv1 = r0                     // ShaderDecl*
			mem64[stack + frame.sd] = sv1

			// Allocate ShaderProvSink only when --defogger is active
			t0 = 0
			mem64[stack + frame.prov_sink] = t0
			t0 = mem64[state + sapphire.ST_DEFOGGER_PATH]
			if t0 ~= 0 then
				a0 = shir.ShaderProvSink.SIZE
				invoke sys.alloc
				sv2 = r0                 // prov_sink*
				mem64[stack + frame.prov_sink] = sv2
				t0 = mem64[sv1 + SD_OP_LEN]
				t0 <<= 5                // op_len * 32
				t0 += 512               // rec_cap
				mem64[sv2 + shir.ShaderProvSink.rec_cap] = t0
				t1 = 0
				mem64[sv2 + shir.ShaderProvSink.rec_cnt] = t1
				a0 = t0
				a0 <<= 4                // * 16 bytes
				invoke sys.alloc
				mem64[sv2 + shir.ShaderProvSink.recs] = r0
				t0 = 256                // reg_cap
				mem64[sv2 + shir.ShaderProvSink.reg_cap] = t0
				t1 = 0
				mem64[sv2 + shir.ShaderProvSink.reg_cnt] = t1
				a0 = t0
				a0 <<= 4
				invoke sys.alloc
				mem64[sv2 + shir.ShaderProvSink.regs] = r0
			end

			// Lower shader to target bytes
			a0 = sv1                     // ShaderDecl*
			a1 = sv4                     // target_name
			addr_stack @a2, frame.smeta
			a3 = mem64[stack + frame.prov_sink]
			invoke lower_target
			if r0 == 0 then
				if a2 == 2 then
					a0 = mem64[eaa + EAA_FILE]
					a1 = mem64[eaa + EAA_LINE]
					addr.near @a2, sh_m_rdna2_target
					invoke sys.diag_err
					goto .ea_ret
				elseif a2 == 5 then
					a0 = mem64[eaa + EAA_FILE]
					a1 = mem64[eaa + EAA_LINE]
					addr.near @a2, sh_m_spv_tex
					invoke sys.diag_err
					goto .ea_ret
				elseif a2 == 4 then
					a0 = mem64[eaa + EAA_FILE]
					a1 = mem64[eaa + EAA_LINE]
					addr.near @a2, sh_m_native_tex
					invoke sys.diag_err
					goto .ea_ret
				elseif a2 == 3 then
					a0 = mem64[eaa + EAA_FILE]
					a1 = mem64[eaa + EAA_LINE]
					addr.near @a2, sh_m_unsupported
					invoke sys.diag_err
					goto .ea_ret
				elseif a2 ~= 0 then
					goto .ea_err_low
				end
				goto .ea_err_tgt
			end
			mem64[stack + frame.bptr] = r0
			mem64[stack + frame.blen] = a1
			mem64[stack + frame.gtgt] = a2

			// Emit single STMT_DATA with single DI_KIND=1 raw byte buffer
			invoke core.mark_org_blocked
			a0 = sapphire.DI_SIZE
			invoke sys.alloc
			sv2 = r0                     // DataItem*
			t0 = 1
			mem64[sv2 + sapphire.DI_KIND] = t0
			t0 = mem64[eaa + EAA_LINE]
			mem64[sv2 + sapphire.DI_LINE] = t0
			t0 = mem64[stack + frame.bptr]
			mem64[sv2 + sapphire.DI_PTR] = t0
			t0 = mem64[stack + frame.blen]
			mem64[sv2 + sapphire.DI_LEN] = t0

			a0 = sapphire.STMT_DATA
			a1 = mem64[eaa + EAA_FILE]
			a2 = mem64[eaa + EAA_LINE]
			a3 = mem64[eaa + EAA_MID]
			a4 = mem64[eaa + EAA_SCOPE]
			a5 = mem64[eaa + EAA_BITS]
			invoke core.add_stmt
			t0 = 1
			mem64[r0 + sapphire.SN_ARG1] = t0     // data_width = 1
			mem64[r0 + sapphire.SN_ARG2] = sv2     // data_items = DataItem*
			mem64[r0 + sapphire.SN_ARG3] = t0     // data_count = 1

			// Record shader provenance for Defogger when --defogger is active
			t0 = mem64[stack + frame.prov_sink]
			if t0 ~= 0 then
				mem64[stack + frame.sea + debug_info.SEA_DATA_ITEM] = sv2
				t1 = mem64[stack + frame.sd]
				mem64[stack + frame.sea + debug_info.SEA_DECL] = t1
				t1 = mem64[stack + frame.gtgt]
				mem64[stack + frame.sea + debug_info.SEA_TARGET] = t1
				addr_stack @t1, frame.smeta
				mem64[stack + frame.sea + debug_info.SEA_META] = t1
				mem64[stack + frame.sea + debug_info.SEA_PROV] = t0
				t1 = mem64[eaa + EAA_FILE]
				mem64[stack + frame.sea + debug_info.SEA_EMIT_FILE] = t1
				t1 = mem64[eaa + EAA_LINE]
				mem64[stack + frame.sea + debug_info.SEA_EMIT_LINE] = t1
				t1 = mem64[state + sapphire.ST_CUR_EXP]
				mem64[stack + frame.sea + debug_info.SEA_EMIT_EXP] = t1
				addr_stack @a0, frame.sea
				invoke debug_info.record_shader_emit
			end

			// Determine metadata prefix: explicit meta= or immediately preceding non-local label
			sv3 = mem64[stack + frame.meta_pfx]
			if sv3 == 0 then
				a0 = mem64[eaa + EAA_PREV_LBL]
				if a0 <s 0 then
					goto .ea_ret
				end
				invoke core.sym_ptr
				t0 = mem64[r0 + sapphire.SM_KIND]
				if t0 ~= sapphire.SYM_LABEL then
					goto .ea_ret
				end
				sv3 = mem64[r0 + sapphire.SM_NAME]
				a0 = mem64[eaa + EAA_MID]
				a1 = sv3
				invoke core.find_mod_in_scope
				if r0 >=s 0 then
					goto .ea_ret
				end
			end

			// Define all 12 metadata constants from ShaderMeta table
			addr.near @sv2, sh_meta_fields
			sv4 = 0
			while sv4 <s 12 do
				a1 = mem64[sv2 + sv4 * 8]
				a1 += sv2
				a0 = sv3
				invoke sys.str_join_dot
				t0 = mem64[eaa + EAA_MID]
				mem64[stack + frame.acia + core_decl.ACIA_MOD] = t0
				t0 = mem64[eaa + EAA_SCOPE]
				mem64[stack + frame.acia + core_decl.ACIA_SCOPE] = t0
				mem64[stack + frame.acia + core_decl.ACIA_NAME] = r0
				addr_stack @t1, frame.smeta
				t0 = mem64[t1 + sv4 * 8]
				mem64[stack + frame.acia + core_decl.ACIA_LO] = t0
				t0 = 0
				mem64[stack + frame.acia + core_decl.ACIA_HI] = t0
				t0 = mem64[eaa + EAA_FILE]
				mem64[stack + frame.acia + core_decl.ACIA_FILE] = t0
				t0 = mem64[eaa + EAA_LINE]
				mem64[stack + frame.acia + core_decl.ACIA_LINE] = t0
				addr_stack @a0, frame.acia
				invoke core_decl.add_const_int
				sv4 += 1
			end
			goto .ea_ret

			.ea_err_nobits:
			a0 = mem64[eaa + EAA_FILE]
			a1 = mem64[eaa + EAA_LINE]
			addr.near @a2, sh_m_ea_nobits
			invoke sys.diag_err
			goto .ea_skip_ret
			.ea_err_meta:
			a0 = mem64[eaa + EAA_FILE]
			a1 = mem64[eaa + EAA_LINE]
			addr.near @a2, sh_m_ea_meta
			invoke sys.diag_err
			goto .ea_skip_ret
			.ea_err_syn:
			a0 = mem64[eaa + EAA_FILE]
			a1 = mem64[eaa + EAA_LINE]
			addr.near @a2, sh_m_ea_syn
			invoke sys.diag_err
			.ea_skip_ret:
			a0 = mem64[eaa + EAA_TOKS]
			a1 = mem64[eaa + EAA_NTOKS]
			a2 = mem64[eaa + EAA_POS_PTR]
			invoke skip_line
			goto .ea_ret
			.ea_err_unk:
			a0 = mem64[eaa + EAA_FILE]
			a1 = mem64[eaa + EAA_LINE]
			addr.near @a2, sh_m_ea_unk
			invoke sys.diag_err
			goto .ea_ret
			.ea_err_tgt:
			a0 = mem64[eaa + EAA_FILE]
			a1 = mem64[eaa + EAA_LINE]
			addr.near @a2, sh_m_ea_tgt
			invoke sys.diag_err
			goto .ea_ret
			.ea_err_low:
			a0 = mem64[eaa + EAA_FILE]
			a1 = mem64[eaa + EAA_LINE]
			addr.near @a2, sh_m_ea_low
			invoke sys.diag_err
			.ea_ret:
		end
		ret
	end

// ---- String Tables ----
sh_s_compute:    byte "compute", 0
sh_s_vertex:     byte "vertex", 0
sh_s_fragment:   byte "fragment", 0
sh_s_local:      byte "local", 0
sh_s_end:        byte "end", 0
sh_s_end_shader: byte "end_shader", 0
sh_s_buffer:     byte "buffer", 0
sh_s_uniform:    byte "uniform", 0
sh_s_texture:    byte "texture", 0
sh_s_sample2d:   byte "sample2d", 0
sh_s_sample2d_c: byte "sample2d_c", 0
sh_s_sample2d_c_lz: byte "sample2d_c_lz", 0
sh_s_gather2d_c: byte "gather2d_c", 0
sh_s_gather2d_c_lz: byte "gather2d_c_lz", 0
sh_s_sample2d_lz: byte "sample2d_lz", 0
sh_s_gather2d: byte "gather2d", 0
sh_s_gather2d_lz: byte "gather2d_lz", 0
sh_s_image2d_load: byte "image2d_load", 0
sh_s_image2d_store: byte "image2d_store", 0
sh_s_image2d_atomic_add: byte "image2d_atomic_add", 0
sh_s_let:        byte "let", 0
sh_s_load32:     byte "load32", 0
sh_s_store32:    byte "store32", 0
sh_s_load32_bda: byte "load32_bda", 0
sh_s_store32_bda: byte "store32_bda", 0
sh_s_load16:     byte "load16", 0
sh_s_load16_bda: byte "load16_bda", 0
sh_s_store16:    byte "store16", 0
sh_s_shared:     byte "shared", 0
sh_s_ld_sh32:    byte "load_shared32", 0
sh_s_st_sh32:    byte "store_shared32", 0
sh_s_barrier:    byte "barrier", 0
sh_s_discard:    byte "discard", 0
sh_s_atom_add:   byte "atomic_add32", 0
sh_s_atom_f32:   byte "atomic_add_f32", 0
sh_s_atom_cas:   byte "atomic_cas32", 0
sh_s_mrt:        byte "mrt", 0
sh_s_rgba:       byte "rgba", 0
sh_s_r32u:       byte "r32u", 0
sh_s_rgba32f:    byte "rgba32f", 0
sh_s_exp_pid:    byte "export_prim_id", 0
sh_s_prim_id:    byte "prim_id", 0
sh_s_bary:       byte "bary", 0
sh_s_bary_last:  byte "bary_last", 0
sh_s_local_id:   byte "local_id", 0
sh_s_wg_id:      byte "wg_id", 0
sh_s_global_id:  byte "global_id", 0
sh_s_in_pos:     byte "in_pos", 0
sh_s_in_col:     byte "in_col", 0
sh_s_in_uv:      byte "in_uv", 0
sh_s_vertex_index: byte "vertex_index", 0
sh_s_instance_id: byte "instance_id", 0
sh_s_shader:     byte "shader", 0
sh_s_as:         byte "as", 0
sh_s_meta:       byte "meta", 0
sh_s_if:         byte "if", 0
sh_s_then:       byte "then", 0
sh_s_else:       byte "else", 0
sh_s_elseif:     byte "elseif", 0
sh_s_while:      byte "while", 0
sh_s_do:         byte "do", 0
sh_s_repeat:     byte "repeat", 0
sh_s_until:      byte "until", 0
sh_s_match:      byte "match", 0
sh_s_when:       byte "when", 0
sh_s_u32:        byte "u32", 0
sh_s_f32:        byte "f32", 0
sh_s_s32:        byte "s32", 0
sh_s_fadd:       byte "fadd", 0
sh_s_fsub:       byte "fsub", 0
sh_s_fmul:       byte "fmul", 0
sh_s_fmin:       byte "fmin", 0
sh_s_fmax:       byte "fmax", 0
sh_s_ballot: byte "subgroup_ballot", 0
sh_s_broadcast_first: byte "subgroup_broadcast_first", 0
sh_s_count: byte "subgroup_count", 0
sh_s_exclusive_count: byte "subgroup_exclusive_count", 0
sh_s_add: byte "subgroup_add", 0
sh_s_inclusive_add: byte "subgroup_inclusive_add", 0
sh_s_exclusive_add: byte "subgroup_exclusive_add", 0
sh_s_subgroup_fadd: byte "subgroup_fadd", 0
sh_s_subgroup_inclusive_fadd: byte "subgroup_inclusive_fadd", 0
sh_s_subgroup_exclusive_fadd: byte "subgroup_exclusive_fadd", 0
sh_s_subgroup_umin: byte "subgroup_umin", 0
sh_s_subgroup_inclusive_umin: byte "subgroup_inclusive_umin", 0
sh_s_subgroup_exclusive_umin: byte "subgroup_exclusive_umin", 0
sh_s_subgroup_umax: byte "subgroup_umax", 0
sh_s_subgroup_inclusive_umax: byte "subgroup_inclusive_umax", 0
sh_s_subgroup_exclusive_umax: byte "subgroup_exclusive_umax", 0
sh_s_subgroup_smin: byte "subgroup_smin", 0
sh_s_subgroup_inclusive_smin: byte "subgroup_inclusive_smin", 0
sh_s_subgroup_exclusive_smin: byte "subgroup_exclusive_smin", 0
sh_s_subgroup_smax: byte "subgroup_smax", 0
sh_s_subgroup_inclusive_smax: byte "subgroup_inclusive_smax", 0
sh_s_subgroup_exclusive_smax: byte "subgroup_exclusive_smax", 0
sh_s_subgroup_fmin: byte "subgroup_fmin", 0
sh_s_subgroup_inclusive_fmin: byte "subgroup_inclusive_fmin", 0
sh_s_subgroup_exclusive_fmin: byte "subgroup_exclusive_fmin", 0
sh_s_subgroup_fmax: byte "subgroup_fmax", 0
sh_s_subgroup_inclusive_fmax: byte "subgroup_inclusive_fmax", 0
sh_s_subgroup_exclusive_fmax: byte "subgroup_exclusive_fmax", 0
sh_s_shuffle: byte "subgroup_shuffle", 0
sh_s_dot4_i8:    byte "dot4_i8", 0
sh_s_dot4_u8:    byte "dot4_u8", 0
sh_s_fma:        byte "fma", 0
sh_s_fnma:       byte "fnma", 0
sh_s_fneg:       byte "fneg", 0
sh_s_fabs:       byte "fabs", 0
sh_s_frcp:       byte "frcp", 0
sh_s_frsq:       byte "frsq", 0
sh_s_fsqrt:      byte "fsqrt", 0
sh_s_ffloor:     byte "ffloor", 0
sh_s_fsin:       byte "fsin", 0
sh_s_fsin_t:     byte "fsin_turn", 0
sh_s_fcos_t:     byte "fcos_turn", 0
sh_s_fcos:       byte "fcos", 0
sh_s_fexp2:      byte "fexp2", 0
sh_s_flog2:      byte "flog2", 0
sh_s_ffract:     byte "ffract", 0
sh_s_sel:        byte "sel", 0
sh_s_f16_lo:     byte "f16_lo", 0
sh_s_f16_hi:     byte "f16_hi", 0
sh_s_pack_f16:   byte "pack_f16", 0
sh_s_ddx:        byte "ddx", 0
sh_s_ddy:        byte "ddy", 0
sh_s_cmp:        byte "cmp", 0
sh_s_u2f:        byte "u32_to_f32", 0
sh_s_f2u:        byte "f32_to_u32", 0
sh_s_s2f:        byte "s32_to_f32", 0
sh_s_f2s:        byte "f32_to_s32", 0
sh_s_bfe_u32:    byte "bfe_u32", 0
sh_s_unp_u4x8:   byte "unpack_unorm4x8", 0
sh_s_pk_u4x8:    byte "pack_unorm4x8", 0
sh_s_fsat:       byte "fsat", 0
sh_s_shr_s32:    byte "shr_s32", 0
sh_s_min_u32:    byte "min_u32", 0
sh_s_max_u32:    byte "max_u32", 0
sh_s_min_s32:    byte "min_s32", 0
sh_s_max_s32:    byte "max_s32", 0
sh_s_tgt_ir:     byte "shader_ir", 0
sh_s_tgt_a7:     byte "adreno_a7xx", 0
sh_s_tgt_spv:    byte "spirv10", 0
sh_s_tgt_msl:    byte "apple_msl", 0
sh_s_tgt_dxil:   byte "dxil", 0
sh_s_tgt_cpu:    byte "cpu", 0
sh_s_tgt_csse2:  byte "cpu_x64_sse2", 0
sh_s_tgt_cavx2:  byte "cpu_x64_avx2", 0
sh_s_tgt_cneon:  byte "cpu_a64_neon", 0
sh_s_tgt_xe:     byte "intel_xe", 0
sh_s_tgt_gen9:   byte "intel_gen9", 0
sh_s_tgt_gen12:  byte "intel_gen12", 0
sh_s_tgt_xe2:    byte "intel_xe2", 0
sh_s_tgt_nv80:   byte "nvidia_sm80", 0
sh_s_tgt_nv30:   byte "nvidia_sm30", 0
sh_s_tgt_nv35:   byte "nvidia_sm35", 0
sh_s_tgt_nv50:   byte "nvidia_sm50", 0
sh_s_tgt_r2:     byte "amd_rdna2", 0
sh_s_tgt_r3:     byte "amd_rdna3", 0
sh_s_gpu_ns:     byte "gpu", 0
sh_s_target:     byte "target", 0

sh_mf_size:      byte "SIZE", 0
sh_mf_ilen:      byte "INSTRLEN", 0
sh_mf_fregs:     byte "FULLREGS", 0
sh_mf_cv4:       byte "CONSTVEC4S", 0
sh_mf_bcb:       byte "BUF_CBASE", 0
sh_mf_ucb:       byte "USER_CBASE", 0
sh_mf_opc:       byte "OP_COUNT", 0
sh_mf_nbuf:      byte "NUM_BUFS", 0
sh_mf_lx:        byte "LOCAL_X", 0
sh_mf_ly:        byte "LOCAL_Y", 0
sh_mf_lz:        byte "LOCAL_Z", 0
sh_mf_bstack:    byte "BRANCHSTACK", 0

sh_m_sh_hdr:     byte "malformed 'shader compute <name>, local=(lx, ly, lz)' header", 0
sh_m_sh_stmt:    byte "invalid statement inside 'shader' block", 0
sh_m_tex_slot:   byte "shader texture slot outside source/IR range (effective limit 256; maximum index 255)", 0
sh_m_spv_tex: byte "SPIR-V shader texture slot >= effective limit 4 (maximum index 3); requested slot outside implemented texture resources", 0
sh_m_gather_tex: byte "gather2d shader texture slot outside packed range (effective limit 16; maximum index 15)", 0
sh_m_native_tex: byte "shader texture slot >= native GPU effective limit 16 (maximum index 15); use shader_ir or CPU, or query texture_slot_check for the requested slot and backend", 0
sh_m_sh_eof:     byte "unterminated 'shader' block (missing 'end')", 0
sh_m_sh_dup:     byte "duplicate shader declaration in module", 0
sh_m_sh_lim:     byte "exceeded maximum shader declarations", 0
sh_m_pk_u4x8_oob: byte "pack_unorm4x8 source vreg must be <= v124 (reads 4 consecutive lanes)", 0
sh_m_ea_nobits:  byte "shader 'emit ... as ...' is not allowed inside an address or nobits region", 0
sh_m_ea_meta:    byte "shader meta prefix cannot be a reserved name or module alias", 0
sh_m_ea_syn:     byte "malformed shader 'emit <name> as <target> [, meta=<prefix>]'", 0
sh_m_ea_unk:     byte "unknown shader in 'emit ... as ...'", 0
sh_m_ea_tgt:     byte "unknown shader emit target (supported: adreno_a7xx, amd_rdna2, amd_rdna3, spirv10, shader_ir, apple_msl, dxil, intel_gen9, intel_gen12, intel_xe, intel_xe2, nvidia_sm80, nvidia_sm50, nvidia_sm35, nvidia_sm30, cpu, cpu_x64_sse2, cpu_x64_avx2, cpu_a64_neon)", 0
sh_m_rdna2_target: byte "Packed dot products, Wave32 operations, gathers, comparison and explicit LOD-zero samples require amd_rdna2 or shader_ir", 0
sh_m_unsupported: byte "shader operation unsupported by selected target", 0
sh_m_ea_low:     byte "shader lowering failed for target", 0

align 8
sh_tuple_tbl:
	qword sh_s_sample2d_c - sh_tuple_tbl, shir.SH_OP_SAMPLE_C_TEX2D
	qword sh_s_sample2d_c_lz - sh_tuple_tbl, shir.SH_OP_SAMPLE_C_TEX2D_LZ
	qword sh_s_gather2d_c - sh_tuple_tbl, shir.SH_OP_GATHER_C_TEX2D
	qword sh_s_gather2d_c_lz - sh_tuple_tbl, shir.SH_OP_GATHER_C_TEX2D_LZ
	qword sh_s_sample2d - sh_tuple_tbl, SH_OP_SAMPLE_TEX2D
	qword sh_s_sample2d_lz - sh_tuple_tbl, shir.SH_OP_SAMPLE_TEX2D_LZ
	qword sh_s_gather2d - sh_tuple_tbl, shir.SH_OP_GATHER_TEX2D
	qword sh_s_gather2d_lz - sh_tuple_tbl, shir.SH_OP_GATHER_TEX2D_LZ
	qword sh_s_image2d_load - sh_tuple_tbl, shir.SH_OP_IMAGE2D_LOAD
	qword 0
sh_res_tbl:
	qword sh_s_sample2d_c - sh_res_tbl, sh_s_sample2d_c_lz - sh_res_tbl, sh_s_gather2d_c - sh_res_tbl, sh_s_gather2d_c_lz - sh_res_tbl
	qword sh_s_sample2d_lz - sh_res_tbl, sh_s_gather2d - sh_res_tbl, sh_s_gather2d_lz - sh_res_tbl
	qword sh_s_image2d_load - sh_res_tbl, sh_s_image2d_store - sh_res_tbl, sh_s_image2d_atomic_add - sh_res_tbl
	qword sh_s_count - sh_res_tbl, sh_s_exclusive_count - sh_res_tbl
	qword sh_s_add - sh_res_tbl, sh_s_inclusive_add - sh_res_tbl, sh_s_exclusive_add - sh_res_tbl
	qword sh_s_subgroup_fadd - sh_res_tbl, sh_s_subgroup_inclusive_fadd - sh_res_tbl, sh_s_subgroup_exclusive_fadd - sh_res_tbl
	qword sh_s_subgroup_umin - sh_res_tbl, sh_s_subgroup_inclusive_umin - sh_res_tbl, sh_s_subgroup_exclusive_umin - sh_res_tbl
	qword sh_s_subgroup_umax - sh_res_tbl, sh_s_subgroup_inclusive_umax - sh_res_tbl, sh_s_subgroup_exclusive_umax - sh_res_tbl
	qword sh_s_subgroup_smin - sh_res_tbl, sh_s_subgroup_inclusive_smin - sh_res_tbl, sh_s_subgroup_exclusive_smin - sh_res_tbl
	qword sh_s_subgroup_smax - sh_res_tbl, sh_s_subgroup_inclusive_smax - sh_res_tbl, sh_s_subgroup_exclusive_smax - sh_res_tbl
	qword sh_s_subgroup_fmin - sh_res_tbl, sh_s_subgroup_inclusive_fmin - sh_res_tbl, sh_s_subgroup_exclusive_fmin - sh_res_tbl
	qword sh_s_subgroup_fmax - sh_res_tbl, sh_s_subgroup_inclusive_fmax - sh_res_tbl, sh_s_subgroup_exclusive_fmax - sh_res_tbl
	qword sh_s_ballot - sh_res_tbl, sh_s_broadcast_first - sh_res_tbl, sh_s_shuffle - sh_res_tbl
	qword sh_s_dot4_i8 - sh_res_tbl, sh_s_dot4_u8 - sh_res_tbl
	qword sh_s_local_id - sh_res_tbl, sh_s_wg_id - sh_res_tbl, sh_s_global_id - sh_res_tbl, sh_s_in_pos - sh_res_tbl, sh_s_in_col - sh_res_tbl, sh_s_in_uv - sh_res_tbl, sh_s_instance_id - sh_res_tbl, sh_s_vertex_index - sh_res_tbl, sh_s_prim_id - sh_res_tbl
	qword sh_s_buffer - sh_res_tbl, sh_s_uniform - sh_res_tbl, sh_s_texture - sh_res_tbl, sh_s_sample2d - sh_res_tbl, sh_s_let - sh_res_tbl, sh_s_mrt - sh_res_tbl, sh_s_exp_pid - sh_res_tbl
	qword sh_s_load32 - sh_res_tbl, sh_s_store32 - sh_res_tbl, sh_s_load32_bda - sh_res_tbl, sh_s_store32_bda - sh_res_tbl, sh_s_load16 - sh_res_tbl, sh_s_load16_bda - sh_res_tbl, sh_s_store16 - sh_res_tbl, sh_s_end_shader - sh_res_tbl, sh_s_end - sh_res_tbl
	qword sh_s_shared - sh_res_tbl, sh_s_ld_sh32 - sh_res_tbl, sh_s_st_sh32 - sh_res_tbl, sh_s_barrier - sh_res_tbl, sh_s_atom_add - sh_res_tbl, sh_s_atom_f32 - sh_res_tbl, sh_s_atom_cas - sh_res_tbl
	qword sh_s_bary - sh_res_tbl, sh_s_bary_last - sh_res_tbl
	qword sh_s_shader - sh_res_tbl, sh_s_compute - sh_res_tbl, sh_s_vertex - sh_res_tbl, sh_s_fragment - sh_res_tbl, sh_s_local - sh_res_tbl, sh_s_as - sh_res_tbl, sh_s_meta - sh_res_tbl
	qword sh_s_if - sh_res_tbl, sh_s_then - sh_res_tbl, sh_s_else - sh_res_tbl, sh_s_elseif - sh_res_tbl, sh_s_while - sh_res_tbl, sh_s_do - sh_res_tbl
	qword sh_s_repeat - sh_res_tbl, sh_s_until - sh_res_tbl, sh_s_match - sh_res_tbl, sh_s_when - sh_res_tbl
	qword sh_s_u32 - sh_res_tbl, sh_s_f32 - sh_res_tbl, sh_s_s32 - sh_res_tbl
	qword sh_s_fadd - sh_res_tbl, sh_s_fsub - sh_res_tbl, sh_s_fmul - sh_res_tbl, sh_s_fmin - sh_res_tbl, sh_s_fmax - sh_res_tbl, sh_s_fma - sh_res_tbl, sh_s_fnma - sh_res_tbl
	qword sh_s_fneg - sh_res_tbl, sh_s_fabs - sh_res_tbl, sh_s_frcp - sh_res_tbl, sh_s_frsq - sh_res_tbl, sh_s_fsqrt - sh_res_tbl, sh_s_ffloor - sh_res_tbl
	qword sh_s_fsin - sh_res_tbl, sh_s_fcos - sh_res_tbl, sh_s_fsin_t - sh_res_tbl, sh_s_fcos_t - sh_res_tbl, sh_s_fexp2 - sh_res_tbl, sh_s_flog2 - sh_res_tbl, sh_s_ffract - sh_res_tbl, sh_s_sel - sh_res_tbl
	qword sh_s_f16_lo - sh_res_tbl, sh_s_f16_hi - sh_res_tbl, sh_s_pack_f16 - sh_res_tbl, sh_s_ddx - sh_res_tbl, sh_s_ddy - sh_res_tbl, sh_s_cmp - sh_res_tbl
	qword sh_s_u2f - sh_res_tbl, sh_s_f2u - sh_res_tbl, sh_s_s2f - sh_res_tbl, sh_s_f2s - sh_res_tbl
	qword sh_s_bfe_u32 - sh_res_tbl, sh_s_unp_u4x8 - sh_res_tbl, sh_s_pk_u4x8 - sh_res_tbl, sh_s_fsat - sh_res_tbl, sh_s_shr_s32 - sh_res_tbl
	qword sh_s_min_u32 - sh_res_tbl, sh_s_max_u32 - sh_res_tbl, sh_s_min_s32 - sh_res_tbl, sh_s_max_s32 - sh_res_tbl, 0

align 8
sh_builtin_tbl:
	qword sh_s_count - sh_builtin_tbl, shir.SH_OP_SUBGROUP_COUNT, 1
	qword sh_s_exclusive_count - sh_builtin_tbl, shir.SH_OP_SUBGROUP_EXCLUSIVE_COUNT, 1
	qword sh_s_add - sh_builtin_tbl, shir.SH_OP_SUBGROUP_ADD, 1
	qword sh_s_inclusive_add - sh_builtin_tbl, shir.SH_OP_SUBGROUP_INCLUSIVE_ADD, 1
	qword sh_s_exclusive_add - sh_builtin_tbl, shir.SH_OP_SUBGROUP_EXCLUSIVE_ADD, 1
	qword sh_s_subgroup_fadd - sh_builtin_tbl, shir.SH_OP_SUBGROUP_FADD, 1
	qword sh_s_subgroup_inclusive_fadd - sh_builtin_tbl, shir.SH_OP_SUBGROUP_INCLUSIVE_FADD, 1
	qword sh_s_subgroup_exclusive_fadd - sh_builtin_tbl, shir.SH_OP_SUBGROUP_EXCLUSIVE_FADD, 1
	qword sh_s_subgroup_umin - sh_builtin_tbl, shir.SH_OP_SUBGROUP_UMIN, 1
	qword sh_s_subgroup_inclusive_umin - sh_builtin_tbl, shir.SH_OP_SUBGROUP_INCLUSIVE_UMIN, 1
	qword sh_s_subgroup_exclusive_umin - sh_builtin_tbl, shir.SH_OP_SUBGROUP_EXCLUSIVE_UMIN, 1
	qword sh_s_subgroup_umax - sh_builtin_tbl, shir.SH_OP_SUBGROUP_UMAX, 1
	qword sh_s_subgroup_inclusive_umax - sh_builtin_tbl, shir.SH_OP_SUBGROUP_INCLUSIVE_UMAX, 1
	qword sh_s_subgroup_exclusive_umax - sh_builtin_tbl, shir.SH_OP_SUBGROUP_EXCLUSIVE_UMAX, 1
	qword sh_s_subgroup_smin - sh_builtin_tbl, shir.SH_OP_SUBGROUP_SMIN, 1
	qword sh_s_subgroup_inclusive_smin - sh_builtin_tbl, shir.SH_OP_SUBGROUP_INCLUSIVE_SMIN, 1
	qword sh_s_subgroup_exclusive_smin - sh_builtin_tbl, shir.SH_OP_SUBGROUP_EXCLUSIVE_SMIN, 1
	qword sh_s_subgroup_smax - sh_builtin_tbl, shir.SH_OP_SUBGROUP_SMAX, 1
	qword sh_s_subgroup_inclusive_smax - sh_builtin_tbl, shir.SH_OP_SUBGROUP_INCLUSIVE_SMAX, 1
	qword sh_s_subgroup_exclusive_smax - sh_builtin_tbl, shir.SH_OP_SUBGROUP_EXCLUSIVE_SMAX, 1
	qword sh_s_subgroup_fmin - sh_builtin_tbl, shir.SH_OP_SUBGROUP_FMIN, 1
	qword sh_s_subgroup_inclusive_fmin - sh_builtin_tbl, shir.SH_OP_SUBGROUP_INCLUSIVE_FMIN, 1
	qword sh_s_subgroup_exclusive_fmin - sh_builtin_tbl, shir.SH_OP_SUBGROUP_EXCLUSIVE_FMIN, 1
	qword sh_s_subgroup_fmax - sh_builtin_tbl, shir.SH_OP_SUBGROUP_FMAX, 1
	qword sh_s_subgroup_inclusive_fmax - sh_builtin_tbl, shir.SH_OP_SUBGROUP_INCLUSIVE_FMAX, 1
	qword sh_s_subgroup_exclusive_fmax - sh_builtin_tbl, shir.SH_OP_SUBGROUP_EXCLUSIVE_FMAX, 1
	qword sh_s_ballot - sh_builtin_tbl, shir.SH_OP_SUBGROUP_BALLOT, 1
	qword sh_s_broadcast_first - sh_builtin_tbl, shir.SH_OP_SUBGROUP_BROADCAST_FIRST, 1
	qword sh_s_shuffle - sh_builtin_tbl, shir.SH_OP_SUBGROUP_SHUFFLE, 2
	qword sh_s_dot4_i8 - sh_builtin_tbl, shir.SH_OP_DOT4_I8, 3
	qword sh_s_dot4_u8 - sh_builtin_tbl, shir.SH_OP_DOT4_U8, 3
	qword sh_s_fadd - sh_builtin_tbl,   SH_OP_FADD,       2
	qword sh_s_fsub - sh_builtin_tbl,   SH_OP_FSUB,       2
	qword sh_s_fmul - sh_builtin_tbl,   SH_OP_FMUL,       2
	qword sh_s_fmin - sh_builtin_tbl,   SH_OP_FMIN,       2
	qword sh_s_fmax - sh_builtin_tbl,   SH_OP_FMAX,       2
	qword sh_s_fma - sh_builtin_tbl,    SH_OP_FMA,        3
	qword sh_s_fnma - sh_builtin_tbl,   SH_OP_FNMA,       3
	qword sh_s_sel - sh_builtin_tbl,    SH_OP_SELECT,     3
	qword sh_s_fneg - sh_builtin_tbl,   SH_OP_FNEG,       1
	qword sh_s_fabs - sh_builtin_tbl,   SH_OP_FABS,       1
	qword sh_s_frcp - sh_builtin_tbl,   SH_OP_FRCP,       1
	qword sh_s_frsq - sh_builtin_tbl,   SH_OP_FRSQ,       1
	qword sh_s_fsqrt - sh_builtin_tbl,  SH_OP_FSQRT,      1
	qword sh_s_ffloor - sh_builtin_tbl, SH_OP_FFLOOR,     1
	qword sh_s_fsin - sh_builtin_tbl,   SH_OP_FSIN,       1
	qword sh_s_fcos - sh_builtin_tbl,   SH_OP_FCOS,       1
	qword sh_s_fsin_t - sh_builtin_tbl, SH_OP_FSIN_TURN,  1
	qword sh_s_fcos_t - sh_builtin_tbl, SH_OP_FCOS_TURN,  1
	qword sh_s_fexp2 - sh_builtin_tbl,  SH_OP_FEXP2,      1
	qword sh_s_flog2 - sh_builtin_tbl,  SH_OP_FLOG2,      1
	qword sh_s_ffract - sh_builtin_tbl, SH_OP_FFRACT,     1
	qword sh_s_f16_lo - sh_builtin_tbl, SH_OP_F16_LO_TO_F32, 1
	qword sh_s_f16_hi - sh_builtin_tbl, SH_OP_F16_HI_TO_F32, 1
	qword sh_s_pack_f16 - sh_builtin_tbl, SH_OP_PACK_F16, 2
	qword sh_s_ddx - sh_builtin_tbl,    SH_OP_DDX,        1
	qword sh_s_ddy - sh_builtin_tbl,    SH_OP_DDY,        1
	qword sh_s_u2f - sh_builtin_tbl,    SH_OP_U32_TO_F32, 1
	qword sh_s_f2u - sh_builtin_tbl,    SH_OP_F32_TO_U32, 1
	qword sh_s_s2f - sh_builtin_tbl,    SH_OP_S32_TO_F32, 1
	qword sh_s_f2s - sh_builtin_tbl,    SH_OP_F32_TO_S32, 1
	qword sh_s_bfe_u32 - sh_builtin_tbl, SH_OP_BFE_U32,   5
	qword sh_s_unp_u4x8 - sh_builtin_tbl, SH_OP_UNPACK_UNORM4X8_F32, 4
	qword sh_s_pk_u4x8 - sh_builtin_tbl, SH_OP_PACK_UNORM4X8_F32, 1
	qword sh_s_fsat - sh_builtin_tbl,   SH_OP_FSAT,       1
	qword sh_s_shr_s32 - sh_builtin_tbl, SH_OP_SHR_S32_IMM, 4
	qword sh_s_min_u32 - sh_builtin_tbl, SH_OP_MIN_U32,   2
	qword sh_s_max_u32 - sh_builtin_tbl, SH_OP_MAX_U32,   2
	qword sh_s_min_s32 - sh_builtin_tbl, SH_OP_MIN_S32,   2
	qword sh_s_max_s32 - sh_builtin_tbl, SH_OP_MAX_S32,   2
	qword 0, 0, 0

sh_meta_fields:
	qword sh_mf_size - sh_meta_fields, sh_mf_ilen - sh_meta_fields, sh_mf_fregs - sh_meta_fields, sh_mf_cv4 - sh_meta_fields, sh_mf_bcb - sh_meta_fields, sh_mf_ucb - sh_meta_fields
	qword sh_mf_opc - sh_meta_fields, sh_mf_nbuf - sh_meta_fields, sh_mf_lx - sh_meta_fields, sh_mf_ly - sh_meta_fields, sh_mf_lz - sh_meta_fields, sh_mf_bstack - sh_meta_fields
