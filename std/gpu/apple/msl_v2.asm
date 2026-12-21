// std/gpu/apple/msl_v2.asm — Layer 1: Unbounded Bindless Metal 3.1 (ShaderIr2) Lowering Backend
// Dependencies: Layer 1 (std/gpu/shader_ir.asm). 0 bytes on import, 6-ABI pin-safe.

module_version 1, 0, 0

import "../shader_ir.asm" as shir

// Internal MSL v2 emitter state (64 bytes, 6-ABI, unbounded)
struct MslBuf2
	out:         u64        // +0  u8* output buffer
	pos:         u64        // +8  current write offset
	cap:         u64        // +16 max capacity (reserves 1 byte for trailing NUL)
	ovf:         u64        // +24 non-zero if overflow occurred
	stage:       u32        // +32 SH_STAGE_COMPUTE(0) / VERTEX(1) / FRAGMENT(2)
	local_x:     u32        // +36 workgroup local_x
	num_mrts:    u32        // +40 active MRT count (unbounded)
	flags:       u32        // +44 bit 0: has_bindless
	mrt_fmts:    u64        // +48 4-bit format per MRT (0..15)
	atomic_mask: u64        // +56 bitmask for buffers 0..63 used by atomic ops
end
assert MslBuf2.SIZE == 64


if_abi none
else

	// ShaderIr v2 Contracts (<= 4 GP args, full 6-ABI parity)
	contract _v2_put_ch
		inputs    abi.arg0, abi.arg1
		clobbers  abi.arg2, abi.arg3, flags
		stack_max 0
		stack_net 0
	end

	contract _v2_put_cstr
		inputs    abi.arg0, abi.arg1
		clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _v2_put_u32
		inputs    abi.arg0, abi.arg1
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	contract _v2_put_hex32
		inputs    abi.arg0, abi.arg1
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	contract _v2_put_reg
		inputs    abi.arg0, abi.arg1
		clobbers  abi.volatile_gp, flags
		stack_max 160
		stack_net 0
	end

	contract _v2_put_freg
		inputs    abi.arg0, abi.arg1
		clobbers  abi.volatile_gp, flags
		stack_max 224
		stack_net 0
	end

	contract _v2_put_fimm
		inputs    abi.arg0, abi.arg1
		clobbers  abi.volatile_gp, flags
		stack_max 128
		stack_net 0
	end

	contract _v2_put_cmp
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		clobbers  abi.volatile_gp, flags
		stack_max 304
		stack_net 0
	end

	contract _v2_lower_op
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 480
		stack_net 0
	end

	// hydro: function lower_v2(desc: *const shir.ShaderLowerDesc): i64
	contract lower_v2
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 768
		stack_net 0
	end


	region text, align=4

	// ============================================================================
	// ShaderIr v2 Implementation (all 6 ABIs, <= 4 GP args, pin-safe, unbounded)
	// ============================================================================

	align 4
	// _v2_put_ch(arg0=MslBuf2*, arg1=u8 chr)
	_v2_put_ch:
		do
			let mb @ abi.arg0, chr @ abi.arg1, pos @ abi.arg2, cap @ abi.arg3
			pos = mem64[mb + MslBuf2.pos]
			cap = mem64[mb + MslBuf2.cap]
			if pos >=u cap then
				pos = 1
				mem64[mb + MslBuf2.ovf] = pos
				ret
			end
			cap = mem64[mb + MslBuf2.out]
			mem8[cap + pos] = chr
			pos += 1
			mem64[mb + MslBuf2.pos] = pos
			ret
		end

	align 4
	// _v2_put_cstr(arg0=MslBuf2*, arg1=const char* s)
	_v2_put_cstr:
		do
			let mb @ abi.arg0, s @ abi.arg1, pos @ abi.arg2, cap @ abi.arg3
			let out @ abi.t0, b @ abi.t1
			pos = mem64[mb + MslBuf2.pos]
			cap = mem64[mb + MslBuf2.cap]
			out = mem64[mb + MslBuf2.out]
			b = mem8[s]
			while b ~= 0 do
				if pos >=u cap then
					pos = 1
					mem64[mb + MslBuf2.ovf] = pos
					ret
				end
				mem8[out + pos] = b
				pos += 1
				s += 1
				b = mem8[s]
			end
			mem64[mb + MslBuf2.pos] = pos
			ret
		end

	align 4
	// _v2_put_u32(arg0=MslBuf2*, arg1=u32 val)
	_v2_put_u32:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, q @ abi.ret0, ten @ abi.t0, tmp @ abi.t1
			let mb_s @ abi.s0, val_s @ abi.s1, rem_s @ abi.s2, ptr_s @ abi.s3, end_s @ abi.s4
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf: u8[16]), align 16
				mb_s = a0
				val_s:32 = a1:32
				addr_stack @ptr_s, frame.buf + 15
				end_s = ptr_s
				ten = 10
				repeat
					if_arch aarch64
						udiv @q, @val_s, @ten
						msub @rem_s, @q, @ten, @val_s
					elseif_arch x86
						mov rax, @val_s
						xor edx, edx
						div @ten
						mov @rem_s, rdx
					end
					rem_s:32 += '0'
					ptr_s -= 1
					mem8[ptr_s] = rem_s
					val_s = q
				until val_s == 0
				val_s = mem64[mb_s + MslBuf2.pos]
				rem_s = mem64[mb_s + MslBuf2.cap]
				ten = mem64[mb_s + MslBuf2.out]
				while ptr_s <u end_s do
					if val_s >=u rem_s then
						val_s = 1
						mem64[mb_s + MslBuf2.ovf] = val_s
						goto .v2_u32_done
					end
					tmp = mem8[ptr_s]
					mem8[ten + val_s] = tmp
					val_s += 1
					ptr_s += 1
				end
				mem64[mb_s + MslBuf2.pos] = val_s
				.v2_u32_done:
			end
			ret
		end

	align 4
	// _v2_put_hex32(arg0=MslBuf2*, arg1=u32 val) — emits "0xXXXXXXXXu"
	_v2_put_hex32:
		do
			let mb @ abi.arg0, val @ abi.arg1, nib @ abi.t0, tbl @ abi.t1
			let mb_s @ abi.s0, val_s @ abi.s1, cnt_s @ abi.s2
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				mb_s = mb
				val_s:32 = val:32
				mb = mb_s
				addr.near @val, .v2_s_0x
				invoke _v2_put_cstr
				cnt_s = 8
				while cnt_s ~= 0 do
					nib:32 = val_s:32
					nib:32 >>= 28
					nib:32 &= 15
					addr.near @tbl, .v2_hex_digits
					val = mem8[tbl + nib]
					mb = mb_s
					invoke _v2_put_ch
					val_s:32 <<= 4
					cnt_s -= 1
				end
				mb = mb_s
				val = 'u'
				invoke _v2_put_ch
			end
			ret
		end
	.v2_s_0x:      byte "0x", 0
	.v2_hex_digits: byte "0123456789abcdef"

	align 4
	// _v2_put_reg(arg0=MslBuf2*, arg1=u32 vreg) — emits "r[N]"
	_v2_put_reg:
		do
			let mb @ abi.arg0, v @ abi.arg1
			let mb_s @ abi.s0, v_s @ abi.s1
			frame save abi.lr, abi.s0, abi.s1, align 16
				mb_s = mb
				v_s:32 = v:32
				mb = mb_s
				addr.near @v, .v2_s_r_open
				invoke _v2_put_cstr
				mb = mb_s
				v:32 = v_s:32
				invoke _v2_put_u32
				mb = mb_s
				v = ']'
				invoke _v2_put_ch
			end
			ret
		end
	.v2_s_r_open: byte "r[", 0

	align 4
	// _v2_put_freg(arg0=MslBuf2*, arg1=u32 vreg) — emits "as_type<float>(r[N])"
	_v2_put_freg:
		do
			let mb @ abi.arg0, v @ abi.arg1
			let mb_s @ abi.s0, v_s @ abi.s1
			frame save abi.lr, abi.s0, abi.s1, align 16
				mb_s = mb
				v_s:32 = v:32
				mb = mb_s
				addr.near @v, .v2_s_as_f
				invoke _v2_put_cstr
				mb = mb_s
				v:32 = v_s:32
				invoke _v2_put_reg
				mb = mb_s
				v = ')'
				invoke _v2_put_ch
			end
			ret
		end
	.v2_s_as_f: byte "as_type<float>(", 0

	align 4
	// _v2_put_fimm(arg0=MslBuf2*, arg1=u32 imm_bits) — emits "as_type<float>(0xXXXXXXXXu)"
	_v2_put_fimm:
		do
			let mb @ abi.arg0, fval @ abi.arg1
			let mb_s @ abi.s0, b_s @ abi.s1
			frame save abi.lr, abi.s0, abi.s1, align 16
				mb_s = mb
				b_s:32 = fval:32
				mb = mb_s
				addr.near @fval, .v2_s_as_fi
				invoke _v2_put_cstr
				mb = mb_s
				fval:32 = b_s:32
				invoke _v2_put_hex32
				mb = mb_s
				fval = ')'
				invoke _v2_put_ch
			end
			ret
		end
	.v2_s_as_fi: byte "as_type<float>(", 0

	align 4
	// _v2_put_cmp(arg0=MslBuf2*, arg1=s0, arg2=s1, arg3=imm32(cmp | (cmptype<<8)))
	_v2_put_cmp:
		do
			let mb @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let mb_s @ abi.s0, s0_s @ abi.s1, s1_s @ abi.s2, cmp_s @ abi.s3, ct_s @ abi.s4
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				mb_s = mb
				s0_s:32 = a1:32
				s1_s:32 = a2:32
				cmp_s:32 = a3:32
				cmp_s:32 &= 0xff
				ct_s:32 = a3:32
				ct_s:32 >>= 8
				ct_s:32 &= 0xff

				if ct_s == shir.SH_CMPTYPE_F32 then
					mb = mb_s
					a1:32 = s0_s:32
					invoke _v2_put_freg
				elseif ct_s == shir.SH_CMPTYPE_S32 then
					mb = mb_s
					addr.near @a1, .v2_s_as_i
					invoke _v2_put_cstr
					mb = mb_s
					a1:32 = s0_s:32
					invoke _v2_put_reg
					mb = mb_s
					a1 = ')'
					invoke _v2_put_ch
				else
					mb = mb_s
					a1:32 = s0_s:32
					invoke _v2_put_reg
				end

				mb = mb_s
				match cmp_s
					when shir.SH_CMP_LT then
						addr.near @a1, .v2_op_lt
					when shir.SH_CMP_LE then
						addr.near @a1, .v2_op_le
					when shir.SH_CMP_GT then
						addr.near @a1, .v2_op_gt
					when shir.SH_CMP_GE then
						addr.near @a1, .v2_op_ge
					when shir.SH_CMP_EQ then
						addr.near @a1, .v2_op_eq
					else
						addr.near @a1, .v2_op_ne
				end
				invoke _v2_put_cstr

				if ct_s == shir.SH_CMPTYPE_F32 then
					mb = mb_s
					a1:32 = s1_s:32
					invoke _v2_put_freg
				elseif ct_s == shir.SH_CMPTYPE_S32 then
					mb = mb_s
					addr.near @a1, .v2_s_as_i
					invoke _v2_put_cstr
					mb = mb_s
					a1:32 = s1_s:32
					invoke _v2_put_reg
					mb = mb_s
					a1 = ')'
					invoke _v2_put_ch
				else
					mb = mb_s
					a1:32 = s1_s:32
					invoke _v2_put_reg
				end
			end
			ret
		end
	.v2_s_as_i: byte "as_type<int>(", 0
	.v2_op_lt:  byte "<", 0
	.v2_op_le:  byte "<=", 0
	.v2_op_gt:  byte ">", 0
	.v2_op_ge:  byte ">=", 0
	.v2_op_eq:  byte "==", 0
	.v2_op_ne:  byte "!=", 0

	align 4
	// _v2_lower_op(arg0=MslBuf2*, arg1=const ShaderIrOp2*) -> ret0=0 ok / -1 unsupported
	_v2_lower_op:
		do
			let mb @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let mb_s @ abi.s0, op_s @ abi.s1, dst_s @ abi.s2, s0_s @ abi.s3, s1_s @ abi.s4
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(imm: u64, op_flg: u64), align 16
				mb_s = mb
				op_s:32 = mem16[a1 + shir.ShaderIrOp2.op]
				t0:32 = mem16[a1 + shir.ShaderIrOp2.flags]
				mem64[stack + frame.op_flg] = t0
				dst_s:32 = mem32[a1 + shir.ShaderIrOp2.dst]
				s0_s:32 = mem32[a1 + shir.ShaderIrOp2.src0]
				s1_s:32 = mem32[a1 + shir.ShaderIrOp2.src1]
				t0:32 = mem32[a1 + shir.ShaderIrOp2.imm32]
				mem64[stack + frame.imm] = t0

				match op_s
					when shir.SH_OP_SHARED_BYTES, shir.SH_OP_FS_OUT, shir.SH_OP_VS_EXPORT_PRIM_ID then
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_DISCARD then
						t0:32 = mem32[mb_s + MslBuf2.stage]
						if t0:32 ~= shir.SH_STAGE_FRAGMENT then
							r0 = -1
							goto .v2_op_done
						end
						mb = mb_s
						addr.near @a1, .v2_s_discard
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_END then
						t0:32 = mem32[mb_s + MslBuf2.stage]
						if t0:32 == shir.SH_STAGE_VERTEX then
							mb = mb_s
							addr.near @a1, .v2_s_vs_ret
							invoke _v2_put_cstr
						elseif t0:32 == shir.SH_STAGE_FRAGMENT then
							mb = mb_s
							addr.near @a1, .v2_s_fs_ret0
							invoke _v2_put_cstr
							s0_s:32 = mem32[mb_s + MslBuf2.num_mrts]
							if s0_s:32 == 0 then
								s0_s:32 = 1
							end
							dst_s = 0
							while dst_s <u s0_s do
								s1_s = shir.SH_MRT_FMT_RGBA_F16
								if dst_s <u 16 then
									s1_s = mem64[mb_s + MslBuf2.mrt_fmts]
									t0 = dst_s
									while t0 ~= 0 do
										s1_s >>= 4
										t0 -= 1
									end
									s1_s &= 0xf
								end
								mb = mb_s
								addr.near @a1, .v2_s_fs_oc
								invoke _v2_put_cstr
								mb = mb_s
								a1:32 = dst_s:32
								invoke _v2_put_u32
								if s1_s == shir.SH_MRT_FMT_R32U then
									mb = mb_s
									a1 = '='
									invoke _v2_put_ch
									mb = mb_s
									a1:32 = dst_s:32
									a1:32 <<= 2
									invoke _v2_put_reg
									mb = mb_s
									addr.near @a1, .v2_s_semi_nl
									invoke _v2_put_cstr
								else
									mb = mb_s
									addr.near @a1, .v2_s_fs_f4
									invoke _v2_put_cstr
									mb = mb_s
									a1:32 = dst_s:32
									a1:32 <<= 2
									invoke _v2_put_freg
									mb = mb_s
									a1 = ','
									invoke _v2_put_ch
									mb = mb_s
									a1:32 = dst_s:32
									a1:32 <<= 2
									a1:32 += 1
									invoke _v2_put_freg
									mb = mb_s
									a1 = ','
									invoke _v2_put_ch
									mb = mb_s
									a1:32 = dst_s:32
									a1:32 <<= 2
									a1:32 += 2
									invoke _v2_put_freg
									mb = mb_s
									a1 = ','
									invoke _v2_put_ch
									mb = mb_s
									a1:32 = dst_s:32
									a1:32 <<= 2
									a1:32 += 3
									invoke _v2_put_freg
									mb = mb_s
									addr.near @a1, .v2_s_rp_semi
									invoke _v2_put_cstr
								end
								dst_s += 1
							end
							mb = mb_s
							addr.near @a1, .v2_s_fs_ret1
							invoke _v2_put_cstr
						else
							mb = mb_s
							addr.near @a1, .v2_s_ret
							invoke _v2_put_cstr
						end
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_MOV_IMM then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						a1 = '='
						invoke _v2_put_ch
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						invoke _v2_put_hex32
						mb = mb_s
						addr.near @a1, .v2_s_semi_nl
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_MOV_UNIFORM then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_eq_u
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_u32
						mb = mb_s
						addr.near @a1, .v2_s_rb_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_MOV_SYS then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						a1 = '='
						invoke _v2_put_ch
						mb = mb_s
						match s0_s
							when shir.SH_SYS_LOCAL_ID_X then
								addr.near @a1, .v2_s_lid_x
							when shir.SH_SYS_LOCAL_ID_Y then
								addr.near @a1, .v2_s_lid_y
							when shir.SH_SYS_LOCAL_ID_Z then
								addr.near @a1, .v2_s_lid_z
							when shir.SH_SYS_WG_ID_X then
								addr.near @a1, .v2_s_wg_x
							when shir.SH_SYS_WG_ID_Y then
								addr.near @a1, .v2_s_wg_y
							when shir.SH_SYS_WG_ID_Z then
								addr.near @a1, .v2_s_wg_z
							when shir.SH_SYS_GLOBAL_ID_X then
								addr.near @a1, .v2_s_gid_x
							when shir.SH_SYS_GLOBAL_ID_Y then
								addr.near @a1, .v2_s_gid_y
							when shir.SH_SYS_GLOBAL_ID_Z then
								addr.near @a1, .v2_s_gid_z
							when shir.SH_SYS_INSTANCE_ID then
								addr.near @a1, .v2_s_iid
							when shir.SH_SYS_PRIM_ID then
								addr.near @a1, .v2_s_pid
							else
								if s0_s >=u shir.SH_SYS_IN_POS_X then
									if s0_s <=u shir.SH_SYS_IN_UV_W then
										addr.near @a1, .v2_s_vb_pre
										invoke _v2_put_cstr
										mb = mb_s
										a1:32 = s0_s:32
										a1:32 -= shir.SH_SYS_IN_POS_X
										invoke _v2_put_u32
										mb = mb_s
										addr.near @a1, .v2_s_rb_semi
										invoke _v2_put_cstr
										r0 = 0
										goto .v2_op_done
									end
								end
								r0 = -1
								goto .v2_op_done
						end
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_MOV_REG then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						a1 = '='
						invoke _v2_put_ch
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_semi_nl
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_ADD_U32, shir.SH_OP_SUB_U32, shir.SH_OP_MUL_U32, shir.SH_OP_AND_U32, shir.SH_OP_OR_U32, shir.SH_OP_XOR_U32 then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						a1 = '='
						invoke _v2_put_ch
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						match op_s
							when shir.SH_OP_ADD_U32 then
								a1 = '+'
							when shir.SH_OP_SUB_U32 then
								a1 = '-'
							when shir.SH_OP_MUL_U32 then
								a1 = '*'
							when shir.SH_OP_AND_U32 then
								a1 = '&'
							when shir.SH_OP_OR_U32 then
								a1 = '|'
							else
								a1 = '^'
						end
						invoke _v2_put_ch
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_semi_nl
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_SHL_U32_IMM, shir.SH_OP_SHR_U32_IMM, shir.SH_OP_ADD_U32_IMM, shir.SH_OP_AND_U32_IMM, shir.SH_OP_OR_U32_IMM then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						a1 = '='
						invoke _v2_put_ch
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						match op_s
							when shir.SH_OP_SHL_U32_IMM then
								addr.near @a1, .v2_s_shl
								invoke _v2_put_cstr
								mb = mb_s
								a1 = mem64[stack + frame.imm]
								a1 &= 31
								invoke _v2_put_u32
							when shir.SH_OP_SHR_U32_IMM then
								addr.near @a1, .v2_s_shr
								invoke _v2_put_cstr
								mb = mb_s
								a1 = mem64[stack + frame.imm]
								a1 &= 31
								invoke _v2_put_u32
							else
								match op_s
									when shir.SH_OP_ADD_U32_IMM then
										a1 = '+'
									when shir.SH_OP_AND_U32_IMM then
										a1 = '&'
									else
										a1 = '|'
								end
								invoke _v2_put_ch
								mb = mb_s
								a1 = mem64[stack + frame.imm]
								invoke _v2_put_hex32
						end
						mb = mb_s
						addr.near @a1, .v2_s_semi_nl
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_STORE_U32 then
						t0 = 0
						if dst_s <u 64 then
							t0 = mem64[mb_s + MslBuf2.atomic_mask]
							t1 = dst_s
							while t1 ~= 0 do
								t0 >>= 1
								t1 -= 1
							end
							t0 &= 1
						end
						if t0 ~= 0 then
							mb = mb_s
							addr.near @a1, .v2_s_atst_pre
							invoke _v2_put_cstr
							mb = mb_s
							a1:32 = dst_s:32
							invoke _v2_put_u32
							mb = mb_s
							a1 = '['
							invoke _v2_put_ch
							mb = mb_s
							a1:32 = s0_s:32
							invoke _v2_put_reg
							mb = mb_s
							addr.near @a1, .v2_s_atmid
							invoke _v2_put_cstr
							mb = mb_s
							a1:32 = s1_s:32
							invoke _v2_put_reg
							mb = mb_s
							addr.near @a1, .v2_s_atend
							invoke _v2_put_cstr
						else
							mb = mb_s
							addr.near @a1, .v2_s_buf
							invoke _v2_put_cstr
							mb = mb_s
							a1:32 = dst_s:32
							invoke _v2_put_u32
							mb = mb_s
							a1 = '['
							invoke _v2_put_ch
							mb = mb_s
							a1:32 = s0_s:32
							invoke _v2_put_reg
							mb = mb_s
							addr.near @a1, .v2_s_shr2_eq
							invoke _v2_put_cstr
							mb = mb_s
							a1:32 = s1_s:32
							invoke _v2_put_reg
							mb = mb_s
							addr.near @a1, .v2_s_semi_nl
							invoke _v2_put_cstr
						end
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_LOAD_U32 then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						t0 = 0
						if s0_s <u 64 then
							t0 = mem64[mb_s + MslBuf2.atomic_mask]
							t1 = s0_s
							while t1 ~= 0 do
								t0 >>= 1
								t1 -= 1
							end
							t0 &= 1
						end
						if t0 ~= 0 then
							mb = mb_s
							addr.near @a1, .v2_s_atld_pre
							invoke _v2_put_cstr
							mb = mb_s
							a1:32 = s0_s:32
							invoke _v2_put_u32
							mb = mb_s
							a1 = '['
							invoke _v2_put_ch
							mb = mb_s
							a1:32 = s1_s:32
							invoke _v2_put_reg
							mb = mb_s
							addr.near @a1, .v2_s_atld_end
							invoke _v2_put_cstr
						else
							mb = mb_s
							addr.near @a1, .v2_s_eq_buf
							invoke _v2_put_cstr
							mb = mb_s
							a1:32 = s0_s:32
							invoke _v2_put_u32
							mb = mb_s
							a1 = '['
							invoke _v2_put_ch
							mb = mb_s
							a1:32 = s1_s:32
							invoke _v2_put_reg
							mb = mb_s
							addr.near @a1, .v2_s_shr2_rb
							invoke _v2_put_cstr
						end
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_FADD, shir.SH_OP_FSUB, shir.SH_OP_FMUL then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_eq_asu
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_freg
						mb = mb_s
						match op_s
							when shir.SH_OP_FADD then
								a1 = '+'
							when shir.SH_OP_FSUB then
								a1 = '-'
							else
								a1 = '*'
						end
						invoke _v2_put_ch
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_freg
						mb = mb_s
						addr.near @a1, .v2_s_rp_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_FMIN, shir.SH_OP_FMAX then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						if op_s == shir.SH_OP_FMIN then
							addr.near @a1, .v2_s_eq_fmin
						else
							addr.near @a1, .v2_s_eq_fmax
						end
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_freg
						mb = mb_s
						a1 = ','
						invoke _v2_put_ch
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_freg
						mb = mb_s
						addr.near @a1, .v2_s_rp2_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_FMA, shir.SH_OP_FNMA then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						if op_s == shir.SH_OP_FMA then
							addr.near @a1, .v2_s_eq_fma
						else
							addr.near @a1, .v2_s_eq_fnma
						end
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_freg
						mb = mb_s
						a1 = ','
						invoke _v2_put_ch
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_freg
						mb = mb_s
						a1 = ','
						invoke _v2_put_ch
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						invoke _v2_put_freg
						mb = mb_s
						addr.near @a1, .v2_s_rp2_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_FNEG, shir.SH_OP_FABS, shir.SH_OP_FRCP, shir.SH_OP_FRSQ, shir.SH_OP_FSQRT, shir.SH_OP_FFLOOR, shir.SH_OP_FSIN, shir.SH_OP_FCOS, shir.SH_OP_FEXP2, shir.SH_OP_FLOG2, shir.SH_OP_FFRACT, shir.SH_OP_FSIN_TURN, shir.SH_OP_FCOS_TURN then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						match op_s
							when shir.SH_OP_FNEG then
								addr.near @a1, .v2_s_eq_fneg
							when shir.SH_OP_FABS then
								addr.near @a1, .v2_s_eq_fabs
							when shir.SH_OP_FRCP then
								addr.near @a1, .v2_s_eq_frcp
							when shir.SH_OP_FRSQ then
								addr.near @a1, .v2_s_eq_frsq
							when shir.SH_OP_FSQRT then
								addr.near @a1, .v2_s_eq_fsqrt
							when shir.SH_OP_FFLOOR then
								addr.near @a1, .v2_s_eq_ffloor
							when shir.SH_OP_FSIN then
								addr.near @a1, .v2_s_eq_fsin
							when shir.SH_OP_FCOS then
								addr.near @a1, .v2_s_eq_fcos
							when shir.SH_OP_FEXP2 then
								addr.near @a1, .v2_s_eq_fexp2
							when shir.SH_OP_FLOG2 then
								addr.near @a1, .v2_s_eq_flog2
							when shir.SH_OP_FFRACT then
								addr.near @a1, .v2_s_eq_ffract
							when shir.SH_OP_FSIN_TURN then
								addr.near @a1, .v2_s_eq_fsint
							else
								addr.near @a1, .v2_s_eq_fcost
						end
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_freg
						mb = mb_s
						match op_s
							when shir.SH_OP_FNEG, shir.SH_OP_FRCP then
								addr.near @a1, .v2_s_rp_semi
							else
								addr.near @a1, .v2_s_rp2_semi
						end
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_U32_TO_F32 then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_u2f
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_rp2_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_F32_TO_U32 then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_f2u
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_freg
						mb = mb_s
						addr.near @a1, .v2_s_rp_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_S32_TO_F32 then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_s2f
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_rp3_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_F32_TO_S32 then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_f2s
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_freg
						mb = mb_s
						addr.near @a1, .v2_s_rp2_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_IF then
						mb = mb_s
						addr.near @a1, .v2_s_if_open
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						a2:32 = s1_s:32
						a3 = mem64[stack + frame.imm]
						invoke _v2_put_cmp
						mb = mb_s
						addr.near @a1, .v2_s_rp_lb
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_ELSE then
						mb = mb_s
						addr.near @a1, .v2_s_else
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_ENDIF then
						mb = mb_s
						addr.near @a1, .v2_s_rb_nl
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_WHILE_BEGIN then
						mb = mb_s
						addr.near @a1, .v2_s_while_bg
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_WHILE_COND then
						mb = mb_s
						addr.near @a1, .v2_s_if_not
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						a2:32 = s1_s:32
						a3 = mem64[stack + frame.imm]
						invoke _v2_put_cmp
						mb = mb_s
						addr.near @a1, .v2_s_brk
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_WHILE_END then
						mb = mb_s
						addr.near @a1, .v2_s_rb_nl
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_LOAD_SHARED_U32 then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_eq_lds
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_shr2_rb
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_STORE_SHARED_U32 then
						mb = mb_s
						addr.near @a1, .v2_s_lds
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_shr2_eq
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_semi_nl
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_BARRIER then
						mb = mb_s
						addr.near @a1, .v2_s_bar
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_ATOMIC_ADD_U32 then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_atadd
						invoke _v2_put_cstr
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						invoke _v2_put_u32
						mb = mb_s
						a1 = '['
						invoke _v2_put_ch
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_atmid
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_atend
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_SELECT then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_eq_lp
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_ne0_q
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_reg
						mb = mb_s
						a1 = ':'
						invoke _v2_put_ch
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_semi_nl
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_F16_LO_TO_F32 then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_f16_pre
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_f16_lo
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_F16_HI_TO_F32 then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_f16_pre
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_f16_hi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_PACK_F16 then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_pack16
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_freg
						mb = mb_s
						a1 = ','
						invoke _v2_put_ch
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_freg
						mb = mb_s
						addr.near @a1, .v2_s_rp2_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_CMP then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_eq_lp
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						a2:32 = s1_s:32
						a3 = mem64[stack + frame.imm]
						invoke _v2_put_cmp
						mb = mb_s
						addr.near @a1, .v2_s_cmp_end
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_FADD_IMM, shir.SH_OP_FSUB_IMM, shir.SH_OP_FMUL_IMM then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_eq_asu
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_freg
						mb = mb_s
						match op_s
							when shir.SH_OP_FADD_IMM then
								a1 = '+'
							when shir.SH_OP_FSUB_IMM then
								a1 = '-'
							else
								a1 = '*'
						end
						invoke _v2_put_ch
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						invoke _v2_put_fimm
						mb = mb_s
						addr.near @a1, .v2_s_rp_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_FMIN_IMM, shir.SH_OP_FMAX_IMM then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						if op_s == shir.SH_OP_FMIN_IMM then
							addr.near @a1, .v2_s_eq_fmin
						else
							addr.near @a1, .v2_s_eq_fmax
						end
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_freg
						mb = mb_s
						a1 = ','
						invoke _v2_put_ch
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						invoke _v2_put_fimm
						mb = mb_s
						addr.near @a1, .v2_s_rp2_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_FRSUB_IMM then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_eq_asu
						invoke _v2_put_cstr
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						invoke _v2_put_fimm
						mb = mb_s
						a1 = '-'
						invoke _v2_put_ch
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_freg
						mb = mb_s
						addr.near @a1, .v2_s_rp_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_FMAMK then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_eq_fma
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_freg
						mb = mb_s
						a1 = ','
						invoke _v2_put_ch
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						invoke _v2_put_fimm
						mb = mb_s
						a1 = ','
						invoke _v2_put_ch
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_freg
						mb = mb_s
						addr.near @a1, .v2_s_rp2_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_FMAAK then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_eq_fma
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_freg
						mb = mb_s
						a1 = ','
						invoke _v2_put_ch
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_freg
						mb = mb_s
						a1 = ','
						invoke _v2_put_ch
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						invoke _v2_put_fimm
						mb = mb_s
						addr.near @a1, .v2_s_rp2_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_DDX, shir.SH_OP_DDY then
						t0:32 = mem32[mb_s + MslBuf2.stage]
						if t0:32 == shir.SH_STAGE_FRAGMENT then
							mb = mb_s
							a1:32 = dst_s:32
							invoke _v2_put_reg
							mb = mb_s
							if op_s == shir.SH_OP_DDX then
								addr.near @a1, .v2_s_eq_dfdx
							else
								addr.near @a1, .v2_s_eq_dfdy
							end
							invoke _v2_put_cstr
							mb = mb_s
							a1:32 = s0_s:32
							invoke _v2_put_freg
							mb = mb_s
							addr.near @a1, .v2_s_rp2_semi
							invoke _v2_put_cstr
							r0 = 0
							goto .v2_op_done
						end
						if t0:32 ~= shir.SH_STAGE_COMPUTE then
							r0 = -1
							goto .v2_op_done
						end
						mb = mb_s
						addr.near @a1, .v2_s_dd_pre
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_freg
						mb = mb_s
						if op_s == shir.SH_OP_DDX then
							addr.near @a1, .v2_s_ddx_mid
						else
							addr.near @a1, .v2_s_ddy_mid
						end
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						if op_s == shir.SH_OP_DDX then
							addr.near @a1, .v2_s_ddx_end
						else
							addr.near @a1, .v2_s_ddy_end
						end
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_BARY_F then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_bary_pre
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						a1:32 >>= 2
						invoke _v2_put_u32
						mb = mb_s
						a1:32 = s0_s:32
						a1:32 &= 3
						if a1:32 == 0 then
							addr.near @a1, .v2_s_comp_x
						elseif a1:32 == 1 then
							addr.near @a1, .v2_s_comp_y
						elseif a1:32 == 2 then
							addr.near @a1, .v2_s_comp_z
						else
							addr.near @a1, .v2_s_comp_w
						end
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_SAMPLE_TEX2D then
						mb = mb_s
						addr.near @a1, .v2_s_tex_pre
						invoke _v2_put_cstr
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						invoke _v2_put_u32
						mb = mb_s
						addr.near @a1, .v2_s_tex_m1
						invoke _v2_put_cstr
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						invoke _v2_put_u32
						mb = mb_s
						addr.near @a1, .v2_s_tex_m2
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_freg
						mb = mb_s
						a1 = ','
						invoke _v2_put_ch
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_freg
						mb = mb_s
						t0:32 = mem32[mb_s + MslBuf2.stage]
						if t0:32 == shir.SH_STAGE_FRAGMENT then
							addr.near @a1, .v2_s_tex_fs
						else
							addr.near @a1, .v2_s_tex_lod0
						end
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_tex_rx
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = dst_s:32
						a1:32 += 1
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_tex_ry
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = dst_s:32
						a1:32 += 2
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_tex_rz
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = dst_s:32
						a1:32 += 3
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_tex_rw
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_ATOMIC_ADD_F32 then
						mb = mb_s
						addr.near @a1, .v2_s_atf_pre
						invoke _v2_put_cstr
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						invoke _v2_put_u32
						mb = mb_s
						a1 = '['
						invoke _v2_put_ch
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_atf_mid
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_freg
						mb = mb_s
						addr.near @a1, .v2_s_atf_end
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_atf_fin
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_ATOMIC_CAS_U32 then
						mb = mb_s
						addr.near @a1, .v2_s_cas_pre
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_cas_m1
						invoke _v2_put_cstr
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						a1 >>= 8
						a1 &= 0xff
						invoke _v2_put_u32
						mb = mb_s
						a1 = '['
						invoke _v2_put_ch
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_cas_m2
						invoke _v2_put_cstr
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						a1 &= 0xff
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_cas_m3
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_cas_fin
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_BFE_U32 then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_bfe_pre
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_shr
						invoke _v2_put_cstr
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						a1 &= 31
						invoke _v2_put_u32
						mb = mb_s
						addr.near @a1, .v2_s_bfe_mid
						invoke _v2_put_cstr
						t0 = mem64[stack + frame.imm]
						t0 >>= 8
						t0 &= 31
						a1 = 1
						while t0 ~= 0 do
							a1 <<= 1
							t0 -= 1
						end
						a1 -= 1
						mb = mb_s
						invoke _v2_put_hex32
						mb = mb_s
						addr.near @a1, .v2_s_rp_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_UNPACK_UNORM4X8_F32 then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_unp_pre
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_shr
						invoke _v2_put_cstr
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						a1 &= 3
						a1 <<= 3
						invoke _v2_put_u32
						mb = mb_s
						addr.near @a1, .v2_s_unp_end
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_PACK_UNORM4X8_F32 then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_pk4_pre
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_freg
						mb = mb_s
						a1 = ','
						invoke _v2_put_ch
						mb = mb_s
						a1:32 = s0_s:32
						a1:32 += 1
						invoke _v2_put_freg
						mb = mb_s
						a1 = ','
						invoke _v2_put_ch
						mb = mb_s
						a1:32 = s0_s:32
						a1:32 += 2
						invoke _v2_put_freg
						mb = mb_s
						a1 = ','
						invoke _v2_put_ch
						mb = mb_s
						a1:32 = s0_s:32
						a1:32 += 3
						invoke _v2_put_freg
						mb = mb_s
						addr.near @a1, .v2_s_rp2_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_FSAT then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_fsat_pre
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_freg
						mb = mb_s
						addr.near @a1, .v2_s_rp2_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_SHR_S32_IMM then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_ashr_pre
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_ashr_mid
						invoke _v2_put_cstr
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						a1 &= 31
						invoke _v2_put_u32
						mb = mb_s
						addr.near @a1, .v2_s_rp_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_MIN_U32, shir.SH_OP_MAX_U32 then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						if op_s == shir.SH_OP_MIN_U32 then
							addr.near @a1, .v2_s_eq_umin
						else
							addr.near @a1, .v2_s_eq_umax
						end
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						a1 = ','
						invoke _v2_put_ch
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_rp_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					when shir.SH_OP_MIN_S32, shir.SH_OP_MAX_S32 then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						if op_s == shir.SH_OP_MIN_S32 then
							addr.near @a1, .v2_s_eq_smin
						else
							addr.near @a1, .v2_s_eq_smax
						end
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_smin_mid
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_rp3_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

						// ---- Bindless, Push-Constant & BDA Opcodes (83..90) ----

						// SH_OP_LOAD_PC_U32 (83): r[dst] = pc[(imm>>2) (+ (r[src0]>>2))]
					when shir.SH_OP_LOAD_PC_U32 then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_eq_pc
						invoke _v2_put_cstr
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						a1 >>= 2
						invoke _v2_put_u32
						t0:32 = s0_s:32
						t0:32 += 1
						if t0:32 ~= 0 then
							mb = mb_s
							addr.near @a1, .v2_s_plus_lp
							invoke _v2_put_cstr
							mb = mb_s
							a1:32 = s0_s:32
							invoke _v2_put_reg
							mb = mb_s
							addr.near @a1, .v2_s_shr2_rp
							invoke _v2_put_cstr
						end
						mb = mb_s
						addr.near @a1, .v2_s_rb_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

						// SH_OP_LOAD_BINDLESS_U32 (84): r[dst] = heap.bufs[r[s0]][r[s1]>>2];
					when shir.SH_OP_LOAD_BINDLESS_U32 then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_eq_hbuf
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_rblb
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_shr2_rb
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

						// SH_OP_STORE_BINDLESS_U32 (85): heap.bufs[r[dst]][r[s0]>>2] = r[s1];
					when shir.SH_OP_STORE_BINDLESS_U32 then
						mb = mb_s
						addr.near @a1, .v2_s_hbuf
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_rblb
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_shr2_eq
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_semi_nl
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

						// SH_OP_ATOMIC_BINDLESS_U32 (86): imm32 = val_vreg | (atom_op<<24)
					when shir.SH_OP_ATOMIC_BINDLESS_U32 then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						t0 = mem64[stack + frame.imm]
						t0 >>= 24
						t0 &= 0xff
						mb = mb_s
						match t0
							when 1 then
								addr.near @a1, .v2_s_bat_sub
							when 2 then
								addr.near @a1, .v2_s_bat_and
							when 3 then
								addr.near @a1, .v2_s_bat_or
							when 4 then
								addr.near @a1, .v2_s_bat_xor
							when 5 then
								addr.near @a1, .v2_s_bat_min
							when 6 then
								addr.near @a1, .v2_s_bat_max
							when 7 then
								addr.near @a1, .v2_s_bat_xchg
							else
								addr.near @a1, .v2_s_bat_add
						end
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_rblb
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_atmid
						invoke _v2_put_cstr
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						movi @t0:32, 0xffffff
						a1:32 &= t0:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_atend
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

						// SH_OP_ATOMIC_CAS_BINDLESS (87): imm32 = exp_v | (des_v<<16)
					when shir.SH_OP_ATOMIC_CAS_BINDLESS then
						mb = mb_s
						addr.near @a1, .v2_s_cas_pre
						invoke _v2_put_cstr
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						a1:32 &= 0xffff
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_bcas_m1
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_rblb
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_cas_m2
						invoke _v2_put_cstr
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						a1:32 >>= 16
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_cas_m3
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_cas_fin
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

						// SH_OP_SAMPLE_BINDLESS_2D (88): heap.texs[r[t]].sample(heap.samps[r[s]], float2(u, v))
					when shir.SH_OP_SAMPLE_BINDLESS_2D then
						mb = mb_s
						addr.near @a1, .v2_s_btex_pre
						invoke _v2_put_cstr
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						a1:32 &= 0xffff
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_btex_m1
						invoke _v2_put_cstr
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						a1:32 >>= 16
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_btex_m2
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_freg
						mb = mb_s
						a1 = ','
						invoke _v2_put_ch
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_freg
						mb = mb_s
						t0:32 = mem32[mb_s + MslBuf2.stage]
						if t0:32 == shir.SH_STAGE_FRAGMENT then
							addr.near @a1, .v2_s_tex_fs
						else
							addr.near @a1, .v2_s_tex_lod0
						end
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_tex_rx
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = dst_s:32
						a1:32 += 1
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_tex_ry
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = dst_s:32
						a1:32 += 2
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_tex_rz
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = dst_s:32
						a1:32 += 3
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_tex_rw
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

						// SH_OP_LOAD_BDA_U32 (89): r[dst] = *((device uint*)((((ulong)r[s1]<<32)|(ulong)r[s0])+imm));
					when shir.SH_OP_LOAD_BDA_U32 then
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_eq_bda
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_bda_m1
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_bda_m2
						invoke _v2_put_cstr
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						invoke _v2_put_hex32
						mb = mb_s
						addr.near @a1, .v2_s_rp2_semi
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

						// SH_OP_STORE_BDA_U32 (90): *((device uint*)((((ulong)r[s1]<<32)|(ulong)r[s0])+imm)) = r[dst];
					when shir.SH_OP_STORE_BDA_U32 then
						mb = mb_s
						addr.near @a1, .v2_s_st_bda
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s1_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_bda_m1
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = s0_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_bda_m2
						invoke _v2_put_cstr
						mb = mb_s
						a1 = mem64[stack + frame.imm]
						invoke _v2_put_hex32
						mb = mb_s
						addr.near @a1, .v2_s_bda_eq
						invoke _v2_put_cstr
						mb = mb_s
						a1:32 = dst_s:32
						invoke _v2_put_reg
						mb = mb_s
						addr.near @a1, .v2_s_semi_nl
						invoke _v2_put_cstr
						r0 = 0
						goto .v2_op_done

					else
						r0 = -1
				end
				.v2_op_done:
			end
			ret
		end

	.v2_s_ret:      byte "return;\n", 0
	.v2_s_semi_nl:  byte ";\n", 0
	.v2_s_eq_u:     byte "=u[", 0
	.v2_s_rb_semi:  byte "];\n", 0
	.v2_s_lid_x:    byte "lid.x;\n", 0
	.v2_s_lid_y:    byte "lid.y;\n", 0
	.v2_s_lid_z:    byte "lid.z;\n", 0
	.v2_s_wg_x:     byte "wgid.x;\n", 0
	.v2_s_wg_y:     byte "wgid.y;\n", 0
	.v2_s_wg_z:     byte "wgid.z;\n", 0
	.v2_s_gid_x:    byte "gid.x;\n", 0
	.v2_s_gid_y:    byte "gid.y;\n", 0
	.v2_s_gid_z:    byte "gid.z;\n", 0
	.v2_s_shl:      byte "<<", 0
	.v2_s_shr:      byte ">>", 0
	.v2_s_buf:      byte "buf", 0
	.v2_s_eq_buf:   byte "=buf", 0
	.v2_s_shr2_eq:  byte ">>2]=", 0
	.v2_s_shr2_rb:  byte ">>2];\n", 0
	.v2_s_eq_asu:   byte "=as_type<uint>(", 0
	.v2_s_rp_semi:  byte ");\n", 0
	.v2_s_rp2_semi: byte "));\n", 0
	.v2_s_rp3_semi: byte ")));\n", 0
	.v2_s_eq_fmin:  byte "=as_type<uint>(min(", 0
	.v2_s_eq_fmax:  byte "=as_type<uint>(max(", 0
	.v2_s_eq_fma:   byte "=as_type<uint>(fma(", 0
	.v2_s_eq_fnma:  byte "=as_type<uint>(fma(-", 0
	.v2_s_eq_fneg:  byte "=as_type<uint>(-", 0
	.v2_s_eq_fabs:  byte "=as_type<uint>(abs(", 0
	.v2_s_eq_frcp:  byte "=as_type<uint>(1.0f/", 0
	.v2_s_eq_frsq:  byte "=as_type<uint>(rsqrt(", 0
	.v2_s_eq_fsqrt: byte "=as_type<uint>(sqrt(", 0
	.v2_s_eq_ffloor: byte "=as_type<uint>(floor(", 0
	.v2_s_eq_fsin:  byte "=as_type<uint>(sin(", 0
	.v2_s_eq_fcos:  byte "=as_type<uint>(cos(", 0
	.v2_s_eq_fexp2: byte "=as_type<uint>(exp2(", 0
	.v2_s_eq_flog2: byte "=as_type<uint>(log2(", 0
	.v2_s_eq_ffract: byte "=as_type<uint>(fract(", 0
	.v2_s_eq_fsint: byte "=as_type<uint>(sinpi(2.0f*", 0
	.v2_s_eq_fcost: byte "=as_type<uint>(cospi(2.0f*", 0
	.v2_s_u2f:      byte "=as_type<uint>(float(", 0
	.v2_s_f2u:      byte "=uint(", 0
	.v2_s_s2f:      byte "=as_type<uint>(float(as_type<int>(", 0
	.v2_s_f2s:      byte "=as_type<uint>(int(", 0
	.v2_s_if_open:  byte "if(", 0
	.v2_s_rp_lb:    byte "){\n", 0
	.v2_s_else:     byte "}else{\n", 0
	.v2_s_rb_nl:    byte "}\n", 0
	.v2_s_while_bg: byte "for(;;){\n", 0
	.v2_s_if_not:   byte "if(!(", 0
	.v2_s_brk:      byte "))break;\n", 0
	.v2_s_eq_lds:   byte "=lds[", 0
	.v2_s_lds:      byte "lds[", 0
	.v2_s_bar:      byte "threadgroup_barrier(mem_flags::mem_device|mem_flags::mem_threadgroup);\n", 0
	.v2_s_atadd:    byte "=atomic_fetch_add_explicit(&buf", 0
	.v2_s_atst_pre: byte "atomic_store_explicit(&buf", 0
	.v2_s_atld_pre: byte "=atomic_load_explicit(&buf", 0
	.v2_s_atld_end: byte ">>2],memory_order_relaxed);\n", 0
	.v2_s_atmid:    byte ">>2],", 0
	.v2_s_atend:    byte ",memory_order_relaxed);\n", 0
	.v2_s_eq_lp:    byte "=(", 0
	.v2_s_ne0_q:    byte "!=0)?", 0
	.v2_s_f16_pre:  byte "=as_type<uint>(float(as_type<half2>(", 0
	.v2_s_f16_lo:   byte ").x));\n", 0
	.v2_s_f16_hi:   byte ").y));\n", 0
	.v2_s_pack16:   byte "=as_type<uint>(half2(", 0
	.v2_s_cmp_end:  byte ")?1u:0u;\n", 0
	.v2_s_dd_pre:   byte "{float _v=", 0
	.v2_s_ddx_mid:  byte ";float _p=simd_shuffle_xor(_v,(ushort)1);", 0
	.v2_s_ddy_mid:  byte ";float _p=simd_shuffle_xor(_v,_lx);", 0
	.v2_s_ddx_end:  byte "=as_type<uint>((lid.x&1u)?(_v-_p):(_p-_v));}\n", 0
	.v2_s_ddy_end:  byte "=as_type<uint>((lid.y&1u)?(_v-_p):(_p-_v));}\n", 0
	.v2_s_atf_pre:  byte "{device atomic_uint*_a=&buf", 0
	.v2_s_atf_mid:  byte ">>2];uint _o=atomic_load_explicit(_a,memory_order_relaxed);while(!atomic_compare_exchange_weak_explicit(_a,&_o,as_type<uint>(as_type<float>(_o)+", 0
	.v2_s_atf_end:  byte "),memory_order_relaxed,memory_order_relaxed)){}", 0
	.v2_s_atf_fin:  byte "=_o;}\n", 0
	.v2_s_cas_pre:  byte "{uint _e=", 0
	.v2_s_cas_m1:   byte ";uint _x=_e;while(!atomic_compare_exchange_weak_explicit(&buf", 0
	.v2_s_cas_m2:   byte ">>2],&_e,", 0
	.v2_s_cas_m3:   byte ",memory_order_relaxed,memory_order_relaxed)&&_e==_x){}", 0
	.v2_s_cas_fin:  byte "=_e;}\n", 0
	.v2_s_bfe_pre:  byte "=((", 0
	.v2_s_bfe_mid:  byte ")&", 0
	.v2_s_unp_pre:  byte "=as_type<uint>(float((", 0
	.v2_s_unp_end:  byte ")&0xffu)*(1.0f/255.0f));\n", 0
	.v2_s_pk4_pre:  byte "=pack_float_to_unorm4x8(float4(", 0
	.v2_s_fsat_pre: byte "=as_type<uint>(saturate(", 0
	.v2_s_ashr_pre: byte "=as_type<uint>(as_type<int>(", 0
	.v2_s_ashr_mid: byte ")>>", 0
	.v2_s_eq_umin:  byte "=min(", 0
	.v2_s_eq_umax:  byte "=max(", 0
	.v2_s_eq_smin:  byte "=as_type<uint>(min(as_type<int>(", 0
	.v2_s_eq_smax:  byte "=as_type<uint>(max(as_type<int>(", 0
	.v2_s_smin_mid: byte "),as_type<int>(", 0
	.v2_s_iid:      byte "iid;\n", 0
	.v2_s_pid:      byte "pid;\n", 0
	.v2_s_vb_pre:   byte "vb[vid*vb_stride_u32+", 0
	.v2_s_eq_dfdx:  byte "=as_type<uint>(dfdx(", 0
	.v2_s_eq_dfdy:  byte "=as_type<uint>(dfdy(", 0
	.v2_s_bary_pre: byte "=as_type<uint>(in.v", 0
	.v2_s_comp_x:   byte ".x);\n", 0
	.v2_s_comp_y:   byte ".y);\n", 0
	.v2_s_comp_z:   byte ".z);\n", 0
	.v2_s_comp_w:   byte ".w);\n", 0
	.v2_s_tex_pre:  byte "{float4 _t=tex", 0
	.v2_s_tex_m1:   byte ".sample(samp", 0
	.v2_s_tex_m2:   byte ",float2(", 0
	.v2_s_tex_fs:   byte "));", 0
	.v2_s_tex_lod0: byte "),level(0.0f));", 0
	.v2_s_tex_rx:   byte "=as_type<uint>(_t.x);", 0
	.v2_s_tex_ry:   byte "=as_type<uint>(_t.y);", 0
	.v2_s_tex_rz:   byte "=as_type<uint>(_t.z);", 0
	.v2_s_tex_rw:   byte "=as_type<uint>(_t.w);}\n", 0
	.v2_s_vs_ret:
		byte "SapphireVOut _o;"
		byte "_o.pos=float4(as_type<float>(r[4]),as_type<float>(r[5]),as_type<float>(r[6]),as_type<float>(r[7]));"
		byte "_o.v0=float4(as_type<float>(r[8]),as_type<float>(r[9]),as_type<float>(r[10]),as_type<float>(r[11]));"
		byte "_o.v1=float4(as_type<float>(r[12]),as_type<float>(r[13]),as_type<float>(r[14]),as_type<float>(r[15]));"
		byte "_o.v2=float4(as_type<float>(r[16]),as_type<float>(r[17]),as_type<float>(r[18]),as_type<float>(r[19]));"
		byte "_o.v3=float4(as_type<float>(r[20]),as_type<float>(r[21]),as_type<float>(r[22]),as_type<float>(r[23]));"
		byte "return _o;\n", 0
	.v2_s_fs_ret0:  byte "SapphireFOut _o;\n", 0
	.v2_s_fs_oc:    byte "_o.c", 0
	.v2_s_fs_f4:    byte "=float4(", 0
	.v2_s_fs_ret1:  byte "return _o;\n", 0
	.v2_s_discard:  byte "discard_fragment();\n", 0
	.v2_s_eq_pc:    byte "=pc[", 0
	.v2_s_plus_lp:  byte "+(", 0
	.v2_s_shr2_rp:  byte ">>2)", 0
	.v2_s_eq_hbuf:  byte "=heap.bufs[", 0
	.v2_s_hbuf:     byte "heap.bufs[", 0
	.v2_s_rblb:     byte "][", 0
	.v2_s_bat_add:  byte "=atomic_fetch_add_explicit((device atomic_uint*)&heap.bufs[", 0
	.v2_s_bat_sub:  byte "=atomic_fetch_sub_explicit((device atomic_uint*)&heap.bufs[", 0
	.v2_s_bat_and:  byte "=atomic_fetch_and_explicit((device atomic_uint*)&heap.bufs[", 0
	.v2_s_bat_or:   byte "=atomic_fetch_or_explicit((device atomic_uint*)&heap.bufs[", 0
	.v2_s_bat_xor:  byte "=atomic_fetch_xor_explicit((device atomic_uint*)&heap.bufs[", 0
	.v2_s_bat_min:  byte "=atomic_fetch_min_explicit((device atomic_uint*)&heap.bufs[", 0
	.v2_s_bat_max:  byte "=atomic_fetch_max_explicit((device atomic_uint*)&heap.bufs[", 0
	.v2_s_bat_xchg: byte "=atomic_exchange_explicit((device atomic_uint*)&heap.bufs[", 0
	.v2_s_bcas_m1:  byte ";uint _x=_e;while(!atomic_compare_exchange_weak_explicit((device atomic_uint*)&heap.bufs[", 0
	.v2_s_btex_pre: byte "{float4 _t=heap.texs[", 0
	.v2_s_btex_m1:  byte "].sample(heap.samps[", 0
	.v2_s_btex_m2:  byte "],float2(", 0
	.v2_s_eq_bda:   byte "=*((device uint*)((((ulong)", 0
	.v2_s_st_bda:   byte "*((device uint*)((((ulong)", 0
	.v2_s_bda_m1:   byte "<<32)|(ulong)", 0
	.v2_s_bda_m2:   byte ")+", 0
	.v2_s_bda_eq:   byte "))=", 0

	align 4
	// lower_v2(arg0=const ShaderLowerDesc*) -> ret0=code_bytes (>0) / neg err
	lower_v2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let ir @ abi.s0, art @ abi.s1, idx @ abi.s2, cnt @ abi.s3, max_v @ abi.s4
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mb: u8[64], shared_b: u64, ops: u64, num_bufs: u64, num_unifs: u64, num_texs: u64, buf_slot: u64, saw_end: u64), align 16
				if a0 == 0 then
					r0 = -1
					goto .v2_low_ret
				end
				ir = mem64[a0 + shir.ShaderLowerDesc.ir_ptr]
				a1 = mem64[a0 + shir.ShaderLowerDesc.out_buf]
				a2 = mem64[a0 + shir.ShaderLowerDesc.out_cap]
				art = mem64[a0 + shir.ShaderLowerDesc.artifact]
				if ir == 0 then
					r0 = -1
					goto .v2_low_ret
				end
				if a1 == 0 then
					r0 = -1
					goto .v2_low_ret
				end
				if a2 <u 2 then
					r0 = -2
					goto .v2_low_ret
				end

				// Validate SHIR_V2_MAGIC ("SIR2")
				t0:32 = mem32[ir + shir.ShaderIr2.magic]
				movi @t1:32, shir.SHIR_V2_MAGIC
				if t0:32 ~= t1:32 then
					r0 = -1
					goto .v2_low_ret
				end

				t0:32 = mem16[ir + shir.ShaderIr2.stage]
				if t0:32 >=u shir.SH_STAGE_COUNT then
					r0 = -1
					goto .v2_low_ret
				end

				// Initialize MslBuf2
				addr_stack @t1, frame.mb
				mem64[t1 + MslBuf2.out] = a1
				mem32[t1 + MslBuf2.stage] = t0:32
				a2 -= 1
				mem64[t1 + MslBuf2.cap] = a2
				t0 = 0
				mem64[t1 + MslBuf2.pos] = t0
				mem64[t1 + MslBuf2.ovf] = t0
				mem64[t1 + MslBuf2.atomic_mask] = t0
				t0:32 = mem32[ir + shir.ShaderIr2.local_x]
				mem32[t1 + MslBuf2.local_x] = t0:32
				t0:32 = mem32[ir + shir.ShaderIr2.num_mrts]
				mem32[t1 + MslBuf2.num_mrts] = t0:32
				t0 = mem64[ir + shir.ShaderIr2.mrt_fmts]
				mem64[t1 + MslBuf2.mrt_fmts] = t0
				t0:32 = mem16[ir + shir.ShaderIr2.flags]
				t0:32 &= shir.SHIR_FLG_BINDLESS
				mem32[t1 + MslBuf2.flags] = t0:32

				t0 = mem64[ir + shir.ShaderIr2.ops]
				cnt = mem64[ir + shir.ShaderIr2.count]
				if t0 == 0 then
					r0 = -1
					goto .v2_low_ret
				end
				if cnt == 0 then
					r0 = -1
					goto .v2_low_ret
				end
				mem64[stack + frame.ops] = t0
				t0:32 = mem32[ir + shir.ShaderIr2.shared_bytes]
				mem64[stack + frame.shared_b] = t0
				t0:32 = mem32[ir + shir.ShaderIr2.num_bufs]
				mem64[stack + frame.num_bufs] = t0
				t0:32 = mem32[ir + shir.ShaderIr2.num_unifs]
				mem64[stack + frame.num_unifs] = t0
				t0:32 = mem32[ir + shir.ShaderIr2.num_texs]
				mem64[stack + frame.num_texs] = t0
				t0 = 0
				mem64[stack + frame.saw_end] = t0

				max_v:32 = mem32[ir + shir.ShaderIr2.max_vreg]
				t0:32 = mem32[t1 + MslBuf2.stage]
				if t0:32 == shir.SH_STAGE_VERTEX then
					if max_v:32 <u 23 then
						max_v:32 = 23
					end
				elseif t0:32 == shir.SH_STAGE_FRAGMENT then
					if max_v:32 <u 3 then
						max_v:32 = 3
					end
				end

				// Pass 0: scan ops for saw_end, bindless ops, atomic_mask, shared_bytes, max_v
				idx = 0
				while idx <u cnt do
					t0 = idx
					t0 <<= 4
					t1 = idx
					t1 <<= 2
					t0 += t1
					t1 = mem64[stack + frame.ops]
					t0 += t1
					a1:32 = mem16[t0 + shir.ShaderIrOp2.op]
					// Recompute max_v if ir2.max_vreg was stale
					if a1:32 ~= shir.SH_OP_END then
						if a1:32 ~= shir.SH_OP_STORE_U32 then
							if a1:32 ~= shir.SH_OP_FS_OUT then
								if a1:32 ~= shir.SH_OP_SHARED_BYTES then
									if a1:32 ~= shir.SH_OP_BARRIER then
										if a1:32 ~= shir.SH_OP_IF then
											if a1:32 ~= shir.SH_OP_ELSE then
												if a1:32 ~= shir.SH_OP_ENDIF then
													if a1:32 ~= shir.SH_OP_WHILE_BEGIN then
														if a1:32 ~= shir.SH_OP_WHILE_COND then
															if a1:32 ~= shir.SH_OP_WHILE_END then
																if a1:32 ~= shir.SH_OP_STORE_SHARED_U32 then
																	if a1:32 ~= shir.SH_OP_VS_EXPORT_PRIM_ID then
																		a2:32 = mem32[t0 + shir.ShaderIrOp2.dst]
																		a3:32 = a2:32
																		a3:32 += 1
																		if a3:32 ~= 0 then
																			if a1:32 == shir.SH_OP_SAMPLE_TEX2D then
																				a2:32 += 3
																			elseif a1:32 == shir.SH_OP_SAMPLE_BINDLESS_2D then
																				a2:32 += 3
																			end
																			if a2:32 >u max_v:32 then
																				max_v:32 = a2:32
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
					if a1:32 == shir.SH_OP_END then
						t1 = 1
						mem64[stack + frame.saw_end] = t1
					elseif a1:32 == shir.SH_OP_SHARED_BYTES then
						a2:32 = mem32[t0 + shir.ShaderIrOp2.imm32]
						t1 = mem64[stack + frame.shared_b]
						if a2 >u t1 then
							mem64[stack + frame.shared_b] = a2
						end
					elseif a1:32 >=u shir.SH_OP_LOAD_PC_U32 then
						if a1:32 <=u shir.SH_OP_STORE_BDA_U32 then
							addr_stack @a0, frame.mb
							t1:32 = mem32[a0 + MslBuf2.flags]
							t1:32 |= 1
							mem32[a0 + MslBuf2.flags] = t1:32
						end
					else
						match a1
							when shir.SH_OP_ATOMIC_ADD_U32, shir.SH_OP_ATOMIC_ADD_F32, shir.SH_OP_ATOMIC_CAS_U32 then
								a2:32 = mem32[t0 + shir.ShaderIrOp2.imm32]
								if a1:32 == shir.SH_OP_ATOMIC_CAS_U32 then
									a2:32 >>= 8
									a2:32 &= 0xff
								end
								if a2 <u 64 then
									t1 = 1
									a3 = a2
									while a3 ~= 0 do
										t1 <<= 1
										a3 -= 1
									end
									addr_stack @a0, frame.mb
									a3 = mem64[a0 + MslBuf2.atomic_mask]
									a3 |= t1
									mem64[a0 + MslBuf2.atomic_mask] = a3
								end
						end
					end
					idx += 1
				end

				t0 = mem64[stack + frame.saw_end]
				if t0 == 0 then
					r0 = -1
					goto .v2_low_ret
				end

				// Emit MSL header + optional Metal 3.1 Argument Buffer SapphireHeap
				addr_stack @a0, frame.mb
				addr.near @a1, .v2_s_hdr_inc
				invoke _v2_put_cstr

				addr_stack @t1, frame.mb
				t0:32 = mem32[t1 + MslBuf2.flags]
				t0:32 &= 1
				if t0:32 ~= 0 then
					addr_stack @a0, frame.mb
					addr.near @a1, .v2_s_heap_struct
					invoke _v2_put_cstr
				end

				addr_stack @t1, frame.mb
				t0:32 = mem32[t1 + MslBuf2.stage]
				if t0:32 == shir.SH_STAGE_VERTEX then
					addr_stack @a0, frame.mb
					addr.near @a1, .v2_s_hdr_vs0
					invoke _v2_put_cstr
				elseif t0:32 == shir.SH_STAGE_FRAGMENT then
					addr_stack @a0, frame.mb
					addr.near @a1, .v2_s_hdr_fs0
					invoke _v2_put_cstr
					addr_stack @t1, frame.mb
					t0:32 = mem32[t1 + MslBuf2.num_mrts]
					if t0:32 == 0 then
						t0:32 = 1
						mem32[t1 + MslBuf2.num_mrts] = t0:32
					end
					idx = 0
					while idx <u t0 do
						addr_stack @a0, frame.mb
						a2 = shir.SH_MRT_FMT_RGBA_F16
						if idx <u 16 then
							a2 = mem64[a0 + MslBuf2.mrt_fmts]
							a3 = idx
							while a3 ~= 0 do
								a2 >>= 4
								a3 -= 1
							end
							a2 &= 0xf
						end
						if a2 == shir.SH_MRT_FMT_R32U then
							addr.near @a1, .v2_s_mrt_u32
						else
							addr.near @a1, .v2_s_mrt_f4
						end
						invoke _v2_put_cstr
						addr_stack @a0, frame.mb
						a1:32 = idx:32
						invoke _v2_put_u32
						addr_stack @a0, frame.mb
						addr.near @a1, .v2_s_mrt_col
						invoke _v2_put_cstr
						addr_stack @a0, frame.mb
						a1:32 = idx:32
						invoke _v2_put_u32
						addr_stack @a0, frame.mb
						addr.near @a1, .v2_s_mrt_end
						invoke _v2_put_cstr
						addr_stack @t1, frame.mb
						t0:32 = mem32[t1 + MslBuf2.num_mrts]
						idx += 1
					end
					addr_stack @a0, frame.mb
					addr.near @a1, .v2_s_hdr_fs1
					invoke _v2_put_cstr
				else
					addr_stack @a0, frame.mb
					addr.near @a1, .v2_s_hdr_cs0
					invoke _v2_put_cstr
				end

				// Emit bindless heap + push constant params when bindless active
				t0 = 0
				mem64[stack + frame.buf_slot] = t0
				addr_stack @t1, frame.mb
				t0:32 = mem32[t1 + MslBuf2.flags]
				t0:32 &= 1
				if t0:32 ~= 0 then
					addr_stack @a0, frame.mb
					addr.near @a1, .v2_s_p_heap
					invoke _v2_put_cstr
					t0 = 2
					mem64[stack + frame.buf_slot] = t0
				end

				// Emit unbounded bound buffers buf0..buf(num_bufs-1)
				idx = 0
				.v2_buf_lp:
				t0 = mem64[stack + frame.num_bufs]
				if idx >=u t0 then
					goto .v2_buf_done
				end
				addr_stack @a0, frame.mb
				t0 = 0
				if idx <u 64 then
					t0 = mem64[a0 + MslBuf2.atomic_mask]
					t1 = idx
					while t1 ~= 0 do
						t0 >>= 1
						t1 -= 1
					end
					t0 &= 1
				end
				if t0 ~= 0 then
					addr.near @a1, .v2_s_p_abuf
				else
					addr.near @a1, .v2_s_p_buf
				end
				invoke _v2_put_cstr
				addr_stack @a0, frame.mb
				a1:32 = idx:32
				invoke _v2_put_u32
				addr_stack @a0, frame.mb
				addr.near @a1, .v2_s_p_bmid
				invoke _v2_put_cstr
				addr_stack @a0, frame.mb
				a1 = mem64[stack + frame.buf_slot]
				t0 = a1
				t0 += 1
				mem64[stack + frame.buf_slot] = t0
				invoke _v2_put_u32
				addr_stack @a0, frame.mb
				addr.near @a1, .v2_s_p_bend
				invoke _v2_put_cstr
				idx += 1
				goto .v2_buf_lp
				.v2_buf_done:

				// Emit uniform buffer if num_unifs > 0
				t0 = mem64[stack + frame.num_unifs]
				if t0 ~= 0 then
					addr_stack @a0, frame.mb
					addr.near @a1, .v2_s_p_unif0
					invoke _v2_put_cstr
					addr_stack @a0, frame.mb
					a1 = mem64[stack + frame.buf_slot]
					t0 = a1
					t0 += 1
					mem64[stack + frame.buf_slot] = t0
					invoke _v2_put_u32
					addr_stack @a0, frame.mb
					addr.near @a1, .v2_s_p_bend
					invoke _v2_put_cstr
				end

				// Vertex buffer for VS
				addr_stack @t1, frame.mb
				t0:32 = mem32[t1 + MslBuf2.stage]
				if t0:32 == shir.SH_STAGE_VERTEX then
					addr_stack @a0, frame.mb
					addr.near @a1, .v2_s_p_vb0
					invoke _v2_put_cstr
					addr_stack @a0, frame.mb
					a1 = mem64[stack + frame.buf_slot]
					t0 = a1
					t0 += 1
					mem64[stack + frame.buf_slot] = t0
					invoke _v2_put_u32
					addr_stack @a0, frame.mb
					addr.near @a1, .v2_s_p_vb1
					invoke _v2_put_cstr
					addr_stack @a0, frame.mb
					a1 = mem64[stack + frame.buf_slot]
					t0 = a1
					t0 += 1
					mem64[stack + frame.buf_slot] = t0
					invoke _v2_put_u32
					addr_stack @a0, frame.mb
					addr.near @a1, .v2_s_p_bend
					invoke _v2_put_cstr
				end

				// Emit unbounded bound textures tex0..tex(num_texs-1)
				idx = 0
				.v2_tex_lp:
				t0 = mem64[stack + frame.num_texs]
				if idx >=u t0 then
					goto .v2_tex_done
				end
				addr_stack @a0, frame.mb
				addr.near @a1, .v2_s_p_tex0
				invoke _v2_put_cstr
				addr_stack @a0, frame.mb
				a1:32 = idx:32
				invoke _v2_put_u32
				addr_stack @a0, frame.mb
				addr.near @a1, .v2_s_p_tex1
				invoke _v2_put_cstr
				addr_stack @a0, frame.mb
				a1:32 = idx:32
				invoke _v2_put_u32
				addr_stack @a0, frame.mb
				addr.near @a1, .v2_s_p_tex2
				invoke _v2_put_cstr
				addr_stack @a0, frame.mb
				a1:32 = idx:32
				invoke _v2_put_u32
				addr_stack @a0, frame.mb
				addr.near @a1, .v2_s_p_tex3
				invoke _v2_put_cstr
				addr_stack @a0, frame.mb
				a1:32 = idx:32
				invoke _v2_put_u32
				addr_stack @a0, frame.mb
				addr.near @a1, .v2_s_p_bend
				invoke _v2_put_cstr
				idx += 1
				goto .v2_tex_lp
				.v2_tex_done:

				// Stage-specific parameter tail
				addr_stack @t1, frame.mb
				t0:32 = mem32[t1 + MslBuf2.stage]
				addr_stack @a0, frame.mb
				if t0:32 == shir.SH_STAGE_VERTEX then
					addr.near @a1, .v2_s_hdr_vs1
				elseif t0:32 == shir.SH_STAGE_FRAGMENT then
					addr.near @a1, .v2_s_hdr_fs2
				else
					addr.near @a1, .v2_s_hdr_cs1
				end
				invoke _v2_put_cstr

				// Declare unbounded virtual register array: uint r[max_v+1]={};
				addr_stack @a0, frame.mb
				addr.near @a1, .v2_s_rdecl
				invoke _v2_put_cstr
				addr_stack @a0, frame.mb
				a1:32 = max_v:32
				a1:32 += 1
				invoke _v2_put_u32
				addr_stack @a0, frame.mb
				addr.near @a1, .v2_s_rdecl_z
				invoke _v2_put_cstr

				addr_stack @t1, frame.mb
				t0:32 = mem32[t1 + MslBuf2.stage]
				if t0:32 == shir.SH_STAGE_COMPUTE then
					addr_stack @a0, frame.mb
					addr.near @a1, .v2_s_lx_decl
					invoke _v2_put_cstr
					addr_stack @a0, frame.mb
					a1:32 = mem32[ir + shir.ShaderIr2.local_x]
					if a1:32 == 0 then
						a1 = 8
					end
					invoke _v2_put_u32
					addr_stack @a0, frame.mb
					addr.near @a1, .v2_s_lx_end
					invoke _v2_put_cstr
				end

				t0 = mem64[stack + frame.shared_b]
				if t0 ~= 0 then
					addr_stack @a0, frame.mb
					addr.near @a1, .v2_s_lds_decl
					invoke _v2_put_cstr
					addr_stack @a0, frame.mb
					a1 = mem64[stack + frame.shared_b]
					a1 += 3
					a1 >>= 2
					invoke _v2_put_u32
					addr_stack @a0, frame.mb
					addr.near @a1, .v2_s_rdecl_end
					invoke _v2_put_cstr
				end

				// Pass 1: lower each 20-byte ShaderIrOp2
				idx = 0
				while idx <u cnt do
					t0 = idx
					t0 <<= 4
					t1 = idx
					t1 <<= 2
					t0 += t1
					t1 = mem64[stack + frame.ops]
					t0 += t1
					addr_stack @a0, frame.mb
					a1 = t0
					invoke _v2_lower_op
					if r0 <s 0 then
						goto .v2_low_ret
					end
					idx += 1
				end

				// Close function
				addr_stack @a0, frame.mb
				addr.near @a1, .v2_s_footer
				invoke _v2_put_cstr

				// Check overflow & NUL-terminate
				addr_stack @t0, frame.mb
				t1 = mem64[t0 + MslBuf2.ovf]
				if t1 ~= 0 then
					r0 = -2
					goto .v2_low_ret
				end
				a1 = mem64[t0 + MslBuf2.out]
				a2 = mem64[t0 + MslBuf2.pos]
				t1 = 0
				mem8[a1 + a2] = t1

				// Populate optional ShaderArtifact
				if art ~= 0 then
					mem64[art + shir.ShaderArtifact.code_bytes] = a2
					mem32[art + shir.ShaderArtifact.instr_units] = cnt:32
					t0:32 = max_v:32
					t0:32 += 1
					mem32[art + shir.ShaderArtifact.full_regs] = t0:32
					t0 = mem64[stack + frame.num_unifs]
					t0 += 3
					t0 >>= 2
					mem32[art + shir.ShaderArtifact.const_vec4s] = t0:32
					t0 = mem64[stack + frame.num_bufs]
					mem32[art + shir.ShaderArtifact.buf_cbase] = t0:32
					t0 = mem64[stack + frame.num_unifs]
					t1 = t0
					t1 >>= 16
					if t1 == 0 then
						t1 = mem64[stack + frame.num_texs]
						t1 <<= 16
						t0 |= t1
					end
					mem32[art + shir.ShaderArtifact.user_cbase] = t0:32
					addr_stack @a0, frame.mb
					t0:32 = mem32[a0 + MslBuf2.stage]
					t1:32 = mem32[a0 + MslBuf2.flags]
					t1:32 <<= 2
					t0:32 |= t1:32
					mem32[art + shir.ShaderArtifact.flags] = t0:32
				end
				r0 = a2
				.v2_low_ret:
			end
			ret
		end

	.v2_s_hdr_inc:
		byte "#include <metal_stdlib>\nusing namespace metal;\n", 0
	.v2_s_heap_struct:
		byte "struct SapphireHeap{device uint *bufs[1];array<texture2d<float>, 1024> texs;array<sampler, 256> samps;};\n", 0
	.v2_s_hdr_cs0:
		byte "kernel void sapphire_main(\n", 0
	.v2_s_hdr_cs1:
		byte "  uint3 lid [[thread_position_in_threadgroup]],\n"
		byte "  uint3 wgid [[threadgroup_position_in_grid]],\n"
		byte "  uint3 gid [[thread_position_in_grid]]){\n", 0
	.v2_s_hdr_vs0:
		byte "struct SapphireVOut{float4 pos [[position]];float4 v0 [[user(loc0)]];float4 v1 [[user(loc1)]];float4 v2 [[user(loc2)]];float4 v3 [[user(loc3)]];};\n"
		byte "vertex SapphireVOut sapphire_main(\n", 0
	.v2_s_hdr_vs1:
		byte "  uint vid [[vertex_id]], uint iid [[instance_id]]){\n", 0
	.v2_s_hdr_fs0:
		byte "struct SapphireVOut{float4 pos [[position]];float4 v0 [[user(loc0)]];float4 v1 [[user(loc1)]];float4 v2 [[user(loc2)]];float4 v3 [[user(loc3)]];};\n"
		byte "struct SapphireFOut{\n", 0
	.v2_s_mrt_f4:    byte "  float4 c", 0
	.v2_s_mrt_u32:   byte "  uint c", 0
	.v2_s_mrt_col:   byte " [[color(", 0
	.v2_s_mrt_end:   byte ")]];\n", 0
	.v2_s_hdr_fs1:
		byte "};\nfragment SapphireFOut sapphire_main(\n"
		byte "  SapphireVOut in [[stage_in]],\n", 0
	.v2_s_hdr_fs2:
		byte "  uint pid [[primitive_id]]){\n", 0
	.v2_s_p_heap:
		byte "  constant SapphireHeap &heap [[buffer(0)]],\n"
		byte "  constant uint *pc [[buffer(1)]],\n", 0
	.v2_s_p_buf:     byte "  device uint *buf", 0
	.v2_s_p_abuf:    byte "  device atomic_uint *buf", 0
	.v2_s_p_bmid:    byte " [[buffer(", 0
	.v2_s_p_bend:    byte ")]],\n", 0
	.v2_s_p_unif0:   byte "  constant uint *u [[buffer(", 0
	.v2_s_p_vb0:     byte "  const device uint *vb [[buffer(", 0
	.v2_s_p_vb1:     byte ")]],\n  constant uint &vb_stride_u32 [[buffer(", 0
	.v2_s_p_tex0:    byte "  texture2d<float> tex", 0
	.v2_s_p_tex1:    byte " [[texture(", 0
	.v2_s_p_tex2:    byte ")]], sampler samp", 0
	.v2_s_p_tex3:    byte " [[sampler(", 0
	.v2_s_rdecl:     byte "uint r[", 0
	.v2_s_rdecl_z:   byte "]={};\n", 0
	.v2_s_rdecl_end: byte "];\n", 0
	.v2_s_lx_decl:   byte "const ushort _lx=", 0
	.v2_s_lx_end:    byte ";\n", 0
	.v2_s_lds_decl:  byte "threadgroup uint lds[", 0
	.v2_s_footer:    byte "}\n", 0

	end
end
