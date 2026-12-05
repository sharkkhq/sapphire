// std/gpu/apple/msl.asm — Layer 1: Freestanding Portable ShaderIr -> Metal Shading Language (MSL) Lowerer
// Dependencies: Layer 1 (std/gpu/shader_ir.asm).
// Zero OS/Metal/vendor dependencies; 0 bytes emitted on import.
// Lowers Kyogre portable compute ShaderIrOp streams (ops 0..72) into deterministic,
// NUL-terminated MSL 2.x/3.x/4.x compute kernels for Apple Silicon (M1..M4 / AGX G13..G16).
//
// Buffer ABI (uniform across all lowered compute kernels):
//   - buf0..buf3: device uint *bufN [[buffer(0..3)]]
//   - uniforms:   constant uint *u  [[buffer(4)]]
//   - system IDs: lid [[thread_position_in_threadgroup]],
//                 wgid [[threadgroup_position_in_grid]],
//                 gid [[thread_position_in_grid]]
//
// All routines are statically contract-verified across darwin_a64, aapcs64, and sysv_x64.

import "../shader_ir.asm" as shir

// Internal MSL emitter state (caller-independent, lives on stack in msl_lower_shader_ir)
struct MslBuf
    out:     u64        // +0  u8* output buffer
    pos:     u64        // +8  current write offset
    cap:     u64        // +16 max capacity (reserves 1 byte for trailing NUL)
    ovf:     u64        // +24 non-zero if overflow occurred
    stage:   u64        // +32 SH_STAGE_COMPUTE(0) / VERTEX(1) / FRAGMENT(2)
    mrt_cfg: u64        // +40 bits[3:0]=active MRT mask, bits[8..15]=2-bit fmt per MRT
end
assert MslBuf.SIZE == 48

if_abi none
else

// ---- Machine-Checkable Contracts ----

contract msl_put_ch
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract msl_put_cstr
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 0
    stack_net 0
end

contract msl_put_u32
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, flags
    stack_max 64
    stack_net 0
end

contract msl_put_hex32
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 48
    stack_net 0
end

contract msl_put_reg
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, flags
    stack_max 96
    stack_net 0
end

contract msl_put_freg
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, flags
    stack_max 128
    stack_net 0
end

contract msl_put_fimm
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 80
    stack_net 0
end

contract msl_put_cmp_expr
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, flags
    stack_max 192
    stack_net 0
end

contract msl_lower_op
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 352
    stack_net 0
end

contract msl_lower_shader_ir
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

region text, align=16

// msl_put_ch(arg0=MslBuf*, arg1=u8 chr)
msl_put_ch:
    do
        let mb @ abi.arg0, chr @ abi.arg1, pos @ abi.arg2, cap @ abi.arg3
        pos = mem64[mb + MslBuf.pos]
        cap = mem64[mb + MslBuf.cap]
        if pos >=u cap then
            pos = 1
            mem64[mb + MslBuf.ovf] = pos
            ret
        end
        cap = mem64[mb + MslBuf.out]
        mem8[cap + pos] = chr
        pos += 1
        mem64[mb + MslBuf.pos] = pos
        ret
    end

// msl_put_cstr(arg0=MslBuf*, arg1=const char* s)
msl_put_cstr:
    do
        let mb @ abi.arg0, s @ abi.arg1, pos @ abi.arg2, cap @ abi.arg3, out @ abi.arg4, b @ abi.arg5
        pos = mem64[mb + MslBuf.pos]
        cap = mem64[mb + MslBuf.cap]
        out = mem64[mb + MslBuf.out]
        b = mem8[s]
        while b ~= 0 do
            if pos >=u cap then
                pos = 1
                mem64[mb + MslBuf.ovf] = pos
                ret
            end
            mem8[out + pos] = b
            pos += 1
            s += 1
            b = mem8[s]
        end
        mem64[mb + MslBuf.pos] = pos
        ret
    end

// msl_put_u32(arg0=MslBuf*, arg1=u32 val)
msl_put_u32:
    do
        let mb @ abi.arg0, val @ abi.arg1, rem @ abi.arg2
        let ptr @ abi.arg3, end_p @ abi.arg4, dst @ abi.arg5
        let q @ abi.ret0, ten @ abi.t0
        let mb_s @ abi.s0
        assert_distinct val, q
        assert_distinct val, rem
        assert_distinct ten, q
        assert_distinct ten, rem
        assert_distinct ptr, q
        assert_distinct ptr, rem
        assert_distinct end_p, q
        assert_distinct end_p, rem
        assert_distinct dst, q
        assert_distinct dst, rem
        frame save abi.lr, abi.s0, locals(buf: u8[16]), align 16
            mb_s = mb
            val:32 = val:32
            addr_stack @ptr, frame.buf + 15
            end_p = ptr
            ten = 10
            repeat
                if_arch aarch64
                    udiv @q, @val, @ten
                    msub @rem, @q, @ten, @val
                elseif_arch x86
                    mov rax, @val
                    xor edx, edx
                    div @ten
                end
                rem:32 += '0'
                ptr -= 1
                mem8[ptr] = rem
                val = q
            until val == 0
            dst = mem64[mb_s + MslBuf.pos]
            val = mem64[mb_s + MslBuf.cap]
            rem = mem64[mb_s + MslBuf.out]
            while ptr <u end_p do
                if dst >=u val then
                    dst = 1
                    mem64[mb_s + MslBuf.ovf] = dst
                    goto .u32_done
                end
                ten = mem8[ptr]
                mem8[rem + dst] = ten
                dst += 1
                ptr += 1
            end
            mem64[mb_s + MslBuf.pos] = dst
        .u32_done:
        end
        ret
    end

// msl_put_hex32(arg0=MslBuf*, arg1=u32 val) — emits "0xXXXXXXXXu"
msl_put_hex32:
    do
        let mb @ abi.arg0, val @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let mb_s @ abi.s0, val_s @ abi.s1, shift_s @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            mb_s = mb
            val_s:32 = val:32
            mb = mb_s
            addr.near @val, .s_0x
            invoke msl_put_cstr
            shift_s = 28
            repeat
                a2 = val_s
                a3 = shift_s
                if_arch aarch64
                    lsr @a2, @a2, @a3
                elseif_arch x86
                    shr @a2, cl
                end
                a2 &= 15
                addr.near @a4, .hex_digits
                val = mem8[a4 + a2]
                mb = mb_s
                invoke msl_put_ch
                if shift_s == 0 then
                    break
                end
                shift_s -= 4
            until shift_s <s 0
            mb = mb_s
            val = 'u'
            invoke msl_put_ch
        end
        ret
    end
.s_0x: byte "0x", 0
.hex_digits: byte "0123456789abcdef"

align 4
// msl_put_reg(arg0=MslBuf*, arg1=u32 vreg) — emits "r[N]"
msl_put_reg:
    do
        let mb @ abi.arg0, v @ abi.arg1
        let mb_s @ abi.s0, v_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            mb_s = mb
            v_s = v
            mb = mb_s
            addr.near @v, .s_r_open
            invoke msl_put_cstr
            mb = mb_s
            v = v_s
            invoke msl_put_u32
            mb = mb_s
            v = ']'
            invoke msl_put_ch
        end
        ret
    end
.s_r_open: byte "r[", 0

align 4
// msl_put_freg(arg0=MslBuf*, arg1=u32 vreg) — emits "as_type<float>(r[N])"
msl_put_freg:
    do
        let mb @ abi.arg0, v @ abi.arg1
        let mb_s @ abi.s0, v_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            mb_s = mb
            v_s = v
            mb = mb_s
            addr.near @v, .s_as_f
            invoke msl_put_cstr
            mb = mb_s
            v = v_s
            invoke msl_put_reg
            mb = mb_s
            v = ')'
            invoke msl_put_ch
        end
        ret
    end
.s_as_f: byte "as_type<float>(", 0

align 4
// msl_put_fimm(arg0=MslBuf*, arg1=u32 imm_bits) — emits "as_type<float>(0xXXXXXXXXu)"
msl_put_fimm:
    do
        let mb @ abi.arg0, fval @ abi.arg1
        let mb_s @ abi.s0, b_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            mb_s = mb
            b_s = fval
            mb = mb_s
            addr.near @fval, .s_as_fi
            invoke msl_put_cstr
            mb = mb_s
            fval = b_s
            invoke msl_put_hex32
            mb = mb_s
            fval = ')'
            invoke msl_put_ch
        end
        ret
    end
.s_as_fi: byte "as_type<float>(", 0

align 4
// msl_put_cmp_expr(arg0=MslBuf*, arg1=s0, arg2=s1, arg3=imm32(cmp | (cmptype<<8)))
msl_put_cmp_expr:
    do
        let mb @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let mb_s @ abi.s0, s0_s @ abi.s1, s1_s @ abi.s2, cmp_s @ abi.s3, ct_s @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            mb_s = mb
            s0_s = a1
            s1_s = a2
            cmp_s = a3
            cmp_s &= 0xff
            ct_s = a3
            ct_s >>= 8
            ct_s &= 0xff

            // Emit LHS
            if ct_s == shir.SH_CMPTYPE_F32 then
                mb = mb_s
                a1 = s0_s
                invoke msl_put_freg
            elseif ct_s == shir.SH_CMPTYPE_S32 then
                mb = mb_s
                addr.near @a1, .s_as_i
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                invoke msl_put_reg
                mb = mb_s
                a1 = ')'
                invoke msl_put_ch
            else
                mb = mb_s
                a1 = s0_s
                invoke msl_put_reg
            end

            // Emit operator
            mb = mb_s
            if cmp_s == shir.SH_CMP_LT then
                addr.near @a1, .op_lt
            elseif cmp_s == shir.SH_CMP_LE then
                addr.near @a1, .op_le
            elseif cmp_s == shir.SH_CMP_GT then
                addr.near @a1, .op_gt
            elseif cmp_s == shir.SH_CMP_GE then
                addr.near @a1, .op_ge
            elseif cmp_s == shir.SH_CMP_EQ then
                addr.near @a1, .op_eq
            else
                addr.near @a1, .op_ne
            end
            invoke msl_put_cstr

            // Emit RHS
            if ct_s == shir.SH_CMPTYPE_F32 then
                mb = mb_s
                a1 = s1_s
                invoke msl_put_freg
            elseif ct_s == shir.SH_CMPTYPE_S32 then
                mb = mb_s
                addr.near @a1, .s_as_i
                invoke msl_put_cstr
                mb = mb_s
                a1 = s1_s
                invoke msl_put_reg
                mb = mb_s
                a1 = ')'
                invoke msl_put_ch
            else
                mb = mb_s
                a1 = s1_s
                invoke msl_put_reg
            end
        end
        ret
    end
.s_as_i: byte "as_type<int>(", 0
.op_lt:  byte "<", 0
.op_le:  byte "<=", 0
.op_gt:  byte ">", 0
.op_ge:  byte ">=", 0
.op_eq:  byte "==", 0
.op_ne:  byte "!=", 0

align 4
// msl_lower_op(arg0=MslBuf*, arg1=const ShaderIrOp*) -> ret0=0 on success, -1 on unsupported op
msl_lower_op:
    do
        let mb @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0
        let mb_s @ abi.s0, op_s @ abi.s1, dst_s @ abi.s2, s0_s @ abi.s3, s1_s @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(imm: u64), align 16
            mb_s = mb
            op_s = mem8[a1 + shir.ShaderIrOp.op]
            dst_s = mem8[a1 + shir.ShaderIrOp.dst]
            s0_s = mem8[a1 + shir.ShaderIrOp.src0]
            s1_s = mem8[a1 + shir.ShaderIrOp.src1]
            t0:32 = mem32[a1 + shir.ShaderIrOp.imm32]
            mem64[stack + frame.imm] = t0

            // Declarative / no-op ops
            if op_s == shir.SH_OP_SHARED_BYTES then
                r0 = 0
                goto .op_done
            end
            if op_s == shir.SH_OP_FS_OUT then
                r0 = 0
                goto .op_done
            end
            if op_s == shir.SH_OP_VS_EXPORT_PRIM_ID then
                r0 = 0
                goto .op_done
            end

            // SH_OP_END
            if op_s == shir.SH_OP_END then
                t0 = mem64[mb_s + MslBuf.stage]
                if t0 == shir.SH_STAGE_VERTEX then
                    mb = mb_s
                    addr.near @a1, .s_vs_ret
                    invoke msl_put_cstr
                elseif t0 == shir.SH_STAGE_FRAGMENT then
                    mb = mb_s
                    addr.near @a1, .s_fs_ret0
                    invoke msl_put_cstr
                    // Emit active MRTs 0..3 from mb.mrt_cfg
                    dst_s = 0
                    while dst_s <u 4 do
                        s0_s = mem64[mb_s + MslBuf.mrt_cfg]
                        s1_s = 1
                        if dst_s == 1 then
                            s1_s = 2
                        elseif dst_s == 2 then
                            s1_s = 4
                        elseif dst_s == 3 then
                            s1_s = 8
                        end
                        s1_s &= s0_s
                        if s1_s ~= 0 then
                            // Extract 2-bit fmt for MRT dst_s: (mrt_cfg >> (8 + dst_s*2)) & 3
                            s1_s = s0_s
                            s1_s >>= 8
                            if dst_s == 1 then
                                s1_s >>= 2
                            elseif dst_s == 2 then
                                s1_s >>= 4
                            elseif dst_s == 3 then
                                s1_s >>= 6
                            end
                            s1_s &= 3
                            mb = mb_s
                            addr.near @a1, .s_fs_oc
                            invoke msl_put_cstr
                            mb = mb_s
                            a1 = dst_s
                            invoke msl_put_u32
                            if s1_s == shir.SH_MRT_FMT_R32U then
                                mb = mb_s
                                a1 = '='
                                invoke msl_put_ch
                                mb = mb_s
                                a1 = dst_s
                                a1 <<= 2
                                invoke msl_put_reg
                                mb = mb_s
                                addr.near @a1, .s_semi_nl
                                invoke msl_put_cstr
                            else
                                mb = mb_s
                                addr.near @a1, .s_fs_f4
                                invoke msl_put_cstr
                                mb = mb_s
                                a1 = dst_s
                                a1 <<= 2
                                invoke msl_put_freg
                                mb = mb_s
                                a1 = ','
                                invoke msl_put_ch
                                mb = mb_s
                                a1 = dst_s
                                a1 <<= 2
                                a1 += 1
                                invoke msl_put_freg
                                mb = mb_s
                                a1 = ','
                                invoke msl_put_ch
                                mb = mb_s
                                a1 = dst_s
                                a1 <<= 2
                                a1 += 2
                                invoke msl_put_freg
                                mb = mb_s
                                a1 = ','
                                invoke msl_put_ch
                                mb = mb_s
                                a1 = dst_s
                                a1 <<= 2
                                a1 += 3
                                invoke msl_put_freg
                                mb = mb_s
                                addr.near @a1, .s_rp_semi
                                invoke msl_put_cstr
                            end
                        end
                        dst_s += 1
                    end
                    mb = mb_s
                    addr.near @a1, .s_fs_ret1
                    invoke msl_put_cstr
                else
                    mb = mb_s
                    addr.near @a1, .s_ret
                    invoke msl_put_cstr
                end
                r0 = 0
                goto .op_done
            end

            // SH_OP_MOV_IMM: r[d] = 0xXXXXu;
            if op_s == shir.SH_OP_MOV_IMM then
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                a1 = '='
                invoke msl_put_ch
                mb = mb_s
                a1 = mem64[stack + frame.imm]
                invoke msl_put_hex32
                mb = mb_s
                addr.near @a1, .s_semi_nl
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end

            // SH_OP_MOV_UNIFORM: r[d] = u[s0];
            if op_s == shir.SH_OP_MOV_UNIFORM then
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_eq_u
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                invoke msl_put_u32
                mb = mb_s
                addr.near @a1, .s_rb_semi
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end

            // SH_OP_MOV_SYS
            if op_s == shir.SH_OP_MOV_SYS then
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                a1 = '='
                invoke msl_put_ch
                mb = mb_s
                if s0_s == shir.SH_SYS_LOCAL_ID_X then
                    addr.near @a1, .s_lid_x
                elseif s0_s == shir.SH_SYS_LOCAL_ID_Y then
                    addr.near @a1, .s_lid_y
                elseif s0_s == shir.SH_SYS_LOCAL_ID_Z then
                    addr.near @a1, .s_lid_z
                elseif s0_s == shir.SH_SYS_WG_ID_X then
                    addr.near @a1, .s_wg_x
                elseif s0_s == shir.SH_SYS_WG_ID_Y then
                    addr.near @a1, .s_wg_y
                elseif s0_s == shir.SH_SYS_WG_ID_Z then
                    addr.near @a1, .s_wg_z
                elseif s0_s == shir.SH_SYS_GLOBAL_ID_X then
                    addr.near @a1, .s_gid_x
                elseif s0_s == shir.SH_SYS_GLOBAL_ID_Y then
                    addr.near @a1, .s_gid_y
                elseif s0_s == shir.SH_SYS_GLOBAL_ID_Z then
                    addr.near @a1, .s_gid_z
                elseif s0_s == shir.SH_SYS_INSTANCE_ID then
                    addr.near @a1, .s_iid
                elseif s0_s == shir.SH_SYS_PRIM_ID then
                    addr.near @a1, .s_pid
                elseif s0_s >=u shir.SH_SYS_IN_POS_X then
                    if s0_s <=u shir.SH_SYS_IN_UV_W then
                        addr.near @a1, .s_vb_pre
                        invoke msl_put_cstr
                        mb = mb_s
                        a1 = s0_s
                        a1 -= shir.SH_SYS_IN_POS_X
                        invoke msl_put_u32
                        mb = mb_s
                        addr.near @a1, .s_rb_semi
                        invoke msl_put_cstr
                        r0 = 0
                        goto .op_done
                    end
                    r0 = -1
                    goto .op_done
                else
                    r0 = -1
                    goto .op_done
                end
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end

            // SH_OP_MOV_REG: r[d] = r[s0];
            if op_s == shir.SH_OP_MOV_REG then
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                a1 = '='
                invoke msl_put_ch
                mb = mb_s
                a1 = s0_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_semi_nl
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end

            // Binary u32 ALU: ADD/SUB/MUL/AND/OR/XOR (opcodes 4..9)
            if op_s >=u shir.SH_OP_ADD_U32 then
                if op_s <=u shir.SH_OP_XOR_U32 then
                    mb = mb_s
                    a1 = dst_s
                    invoke msl_put_reg
                    mb = mb_s
                    a1 = '='
                    invoke msl_put_ch
                    mb = mb_s
                    a1 = s0_s
                    invoke msl_put_reg
                    mb = mb_s
                    if op_s == shir.SH_OP_ADD_U32 then
                        a1 = '+'
                    elseif op_s == shir.SH_OP_SUB_U32 then
                        a1 = '-'
                    elseif op_s == shir.SH_OP_MUL_U32 then
                        a1 = '*'
                    elseif op_s == shir.SH_OP_AND_U32 then
                        a1 = '&'
                    elseif op_s == shir.SH_OP_OR_U32 then
                        a1 = '|'
                    else
                        a1 = '^'
                    end
                    invoke msl_put_ch
                    mb = mb_s
                    a1 = s1_s
                    invoke msl_put_reg
                    mb = mb_s
                    addr.near @a1, .s_semi_nl
                    invoke msl_put_cstr
                    r0 = 0
                    goto .op_done
                end
            end

            // Immediate u32 ALU & shifts (opcodes 10..14)
            if op_s >=u shir.SH_OP_SHL_U32_IMM then
                if op_s <=u shir.SH_OP_OR_U32_IMM then
                    mb = mb_s
                    a1 = dst_s
                    invoke msl_put_reg
                    mb = mb_s
                    a1 = '='
                    invoke msl_put_ch
                    mb = mb_s
                    a1 = s0_s
                    invoke msl_put_reg
                    mb = mb_s
                    if op_s == shir.SH_OP_SHL_U32_IMM then
                        addr.near @a1, .s_shl
                        invoke msl_put_cstr
                        mb = mb_s
                        a1 = mem64[stack + frame.imm]
                        a1 &= 31
                        invoke msl_put_u32
                    elseif op_s == shir.SH_OP_SHR_U32_IMM then
                        addr.near @a1, .s_shr
                        invoke msl_put_cstr
                        mb = mb_s
                        a1 = mem64[stack + frame.imm]
                        a1 &= 31
                        invoke msl_put_u32
                    else
                        if op_s == shir.SH_OP_ADD_U32_IMM then
                            a1 = '+'
                        elseif op_s == shir.SH_OP_AND_U32_IMM then
                            a1 = '&'
                        else
                            a1 = '|'
                        end
                        invoke msl_put_ch
                        mb = mb_s
                        a1 = mem64[stack + frame.imm]
                        invoke msl_put_hex32
                    end
                    mb = mb_s
                    addr.near @a1, .s_semi_nl
                    invoke msl_put_cstr
                    r0 = 0
                    goto .op_done
                end
            end

            // SH_OP_STORE_U32: buf<dst>[r[s0]>>2] = r[s1];
            if op_s == shir.SH_OP_STORE_U32 then
                mb = mb_s
                addr.near @a1, .s_buf
                invoke msl_put_cstr
                mb = mb_s
                a1 = dst_s
                invoke msl_put_u32
                mb = mb_s
                a1 = '['
                invoke msl_put_ch
                mb = mb_s
                a1 = s0_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_shr2_eq
                invoke msl_put_cstr
                mb = mb_s
                a1 = s1_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_semi_nl
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end

            // SH_OP_LOAD_U32: r[dst] = buf<s0>[r[s1]>>2];
            if op_s == shir.SH_OP_LOAD_U32 then
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_eq_buf
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                invoke msl_put_u32
                mb = mb_s
                a1 = '['
                invoke msl_put_ch
                mb = mb_s
                a1 = s1_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_shr2_rb
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end

            // Binary f32 ops: FADD/FSUB/FMUL (18..20)
            if op_s >=u shir.SH_OP_FADD then
                if op_s <=u shir.SH_OP_FMUL then
                    mb = mb_s
                    a1 = dst_s
                    invoke msl_put_reg
                    mb = mb_s
                    addr.near @a1, .s_eq_asu
                    invoke msl_put_cstr
                    mb = mb_s
                    a1 = s0_s
                    invoke msl_put_freg
                    mb = mb_s
                    if op_s == shir.SH_OP_FADD then
                        a1 = '+'
                    elseif op_s == shir.SH_OP_FSUB then
                        a1 = '-'
                    else
                        a1 = '*'
                    end
                    invoke msl_put_ch
                    mb = mb_s
                    a1 = s1_s
                    invoke msl_put_freg
                    mb = mb_s
                    addr.near @a1, .s_rp_semi
                    invoke msl_put_cstr
                    r0 = 0
                    goto .op_done
                end
            end

            // FMIN / FMAX (21..22)
            if op_s == shir.SH_OP_FMIN then
                goto .op_fminmax
            end
            if op_s == shir.SH_OP_FMAX then
            .op_fminmax:
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                if op_s == shir.SH_OP_FMIN then
                    addr.near @a1, .s_eq_fmin
                else
                    addr.near @a1, .s_eq_fmax
                end
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                invoke msl_put_freg
                mb = mb_s
                a1 = ','
                invoke msl_put_ch
                mb = mb_s
                a1 = s1_s
                invoke msl_put_freg
                mb = mb_s
                addr.near @a1, .s_rp2_semi
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end

            // FMA / FNMA: r[d] = as_type<uint>(fma(±f(s0), f(s1), f(imm32)))
            if op_s == shir.SH_OP_FMA then
                goto .op_fma
            end
            if op_s == shir.SH_OP_FNMA then
            .op_fma:
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                if op_s == shir.SH_OP_FMA then
                    addr.near @a1, .s_eq_fma
                else
                    addr.near @a1, .s_eq_fnma
                end
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                invoke msl_put_freg
                mb = mb_s
                a1 = ','
                invoke msl_put_ch
                mb = mb_s
                a1 = s1_s
                invoke msl_put_freg
                mb = mb_s
                a1 = ','
                invoke msl_put_ch
                mb = mb_s
                a1 = mem64[stack + frame.imm]
                invoke msl_put_freg
                mb = mb_s
                addr.near @a1, .s_rp2_semi
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end

            // Unary f32 ops: FNEG..FFLOOR (24..29), FSIN..FFRACT (47..51), FSIN_TURN/FCOS_TURN (68..69)
            if op_s >=u shir.SH_OP_FNEG then
                if op_s <=u shir.SH_OP_FFLOOR then
                    goto .op_funary
                end
            end
            if op_s >=u shir.SH_OP_FSIN then
                if op_s <=u shir.SH_OP_FFRACT then
                    goto .op_funary
                end
            end
            if op_s == shir.SH_OP_FSIN_TURN then
                goto .op_funary
            end
            if op_s == shir.SH_OP_FCOS_TURN then
            .op_funary:
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                if op_s == shir.SH_OP_FNEG then
                    addr.near @a1, .s_eq_fneg
                elseif op_s == shir.SH_OP_FABS then
                    addr.near @a1, .s_eq_fabs
                elseif op_s == shir.SH_OP_FRCP then
                    addr.near @a1, .s_eq_frcp
                elseif op_s == shir.SH_OP_FRSQ then
                    addr.near @a1, .s_eq_frsq
                elseif op_s == shir.SH_OP_FSQRT then
                    addr.near @a1, .s_eq_fsqrt
                elseif op_s == shir.SH_OP_FFLOOR then
                    addr.near @a1, .s_eq_ffloor
                elseif op_s == shir.SH_OP_FSIN then
                    addr.near @a1, .s_eq_fsin
                elseif op_s == shir.SH_OP_FCOS then
                    addr.near @a1, .s_eq_fcos
                elseif op_s == shir.SH_OP_FEXP2 then
                    addr.near @a1, .s_eq_fexp2
                elseif op_s == shir.SH_OP_FLOG2 then
                    addr.near @a1, .s_eq_flog2
                elseif op_s == shir.SH_OP_FFRACT then
                    addr.near @a1, .s_eq_ffract
                elseif op_s == shir.SH_OP_FSIN_TURN then
                    addr.near @a1, .s_eq_fsint
                else
                    addr.near @a1, .s_eq_fcost
                end
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                invoke msl_put_freg
                mb = mb_s
                if op_s == shir.SH_OP_FNEG then
                    addr.near @a1, .s_rp_semi
                elseif op_s == shir.SH_OP_FRCP then
                    addr.near @a1, .s_rp_semi
                else
                    addr.near @a1, .s_rp2_semi
                end
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end

            // Conversions (30..33)
            if op_s == shir.SH_OP_U32_TO_F32 then
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_u2f
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_rp2_semi
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end
            if op_s == shir.SH_OP_F32_TO_U32 then
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_f2u
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                invoke msl_put_freg
                mb = mb_s
                addr.near @a1, .s_rp_semi
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end
            if op_s == shir.SH_OP_S32_TO_F32 then
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_s2f
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_rp3_semi
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end
            if op_s == shir.SH_OP_F32_TO_S32 then
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_f2s
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                invoke msl_put_freg
                mb = mb_s
                addr.near @a1, .s_rp2_semi
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end

            // Control flow: IF / ELSE / ENDIF / WHILE_BEGIN / WHILE_COND / WHILE_END (34..39)
            if op_s == shir.SH_OP_IF then
                mb = mb_s
                addr.near @a1, .s_if_open
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                a2 = s1_s
                a3 = mem64[stack + frame.imm]
                invoke msl_put_cmp_expr
                mb = mb_s
                addr.near @a1, .s_rp_lb
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end
            if op_s == shir.SH_OP_ELSE then
                mb = mb_s
                addr.near @a1, .s_else
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end
            if op_s == shir.SH_OP_ENDIF then
                mb = mb_s
                addr.near @a1, .s_rb_nl
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end
            if op_s == shir.SH_OP_WHILE_BEGIN then
                mb = mb_s
                addr.near @a1, .s_while_bg
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end
            if op_s == shir.SH_OP_WHILE_COND then
                mb = mb_s
                addr.near @a1, .s_if_not
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                a2 = s1_s
                a3 = mem64[stack + frame.imm]
                invoke msl_put_cmp_expr
                mb = mb_s
                addr.near @a1, .s_brk
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end
            if op_s == shir.SH_OP_WHILE_END then
                mb = mb_s
                addr.near @a1, .s_rb_nl
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end

            // Shared memory & barrier & atomics (40..43)
            if op_s == shir.SH_OP_LOAD_SHARED_U32 then
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_eq_lds
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_shr2_rb
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end
            if op_s == shir.SH_OP_STORE_SHARED_U32 then
                mb = mb_s
                addr.near @a1, .s_lds
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_shr2_eq
                invoke msl_put_cstr
                mb = mb_s
                a1 = s1_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_semi_nl
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end
            if op_s == shir.SH_OP_BARRIER then
                mb = mb_s
                addr.near @a1, .s_bar
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end
            if op_s == shir.SH_OP_ATOMIC_ADD_U32 then
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_atadd
                invoke msl_put_cstr
                mb = mb_s
                a1 = mem64[stack + frame.imm]
                invoke msl_put_u32
                mb = mb_s
                a1 = '['
                invoke msl_put_ch
                mb = mb_s
                a1 = s0_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_atmid
                invoke msl_put_cstr
                mb = mb_s
                a1 = s1_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_atend
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end

            // SELECT (52): r[d] = (r[s0]!=0)?r[s1]:r[imm];
            if op_s == shir.SH_OP_SELECT then
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_eq_lp
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_ne0_q
                invoke msl_put_cstr
                mb = mb_s
                a1 = s1_s
                invoke msl_put_reg
                mb = mb_s
                a1 = ':'
                invoke msl_put_ch
                mb = mb_s
                a1 = mem64[stack + frame.imm]
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_semi_nl
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end

            // FP16 pack/unpack (53..55)
            if op_s == shir.SH_OP_F16_LO_TO_F32 then
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_f16_pre
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_f16_lo
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end
            if op_s == shir.SH_OP_F16_HI_TO_F32 then
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_f16_pre
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_f16_hi
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end
            if op_s == shir.SH_OP_PACK_F16 then
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_pack16
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                invoke msl_put_freg
                mb = mb_s
                a1 = ','
                invoke msl_put_ch
                mb = mb_s
                a1 = s1_s
                invoke msl_put_freg
                mb = mb_s
                addr.near @a1, .s_rp2_semi
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end

            // CMP (58): r[d] = (cmp_expr)?1u:0u;
            if op_s == shir.SH_OP_CMP then
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_eq_lp
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                a2 = s1_s
                a3 = mem64[stack + frame.imm]
                invoke msl_put_cmp_expr
                mb = mb_s
                addr.near @a1, .s_cmp_end
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end

            // Immediate f32 ALU (59..66): FADD_IMM..FMAAK
            if op_s >=u shir.SH_OP_FADD_IMM then
                if op_s <=u shir.SH_OP_FMUL_IMM then
                    mb = mb_s
                    a1 = dst_s
                    invoke msl_put_reg
                    mb = mb_s
                    addr.near @a1, .s_eq_asu
                    invoke msl_put_cstr
                    mb = mb_s
                    a1 = s0_s
                    invoke msl_put_freg
                    mb = mb_s
                    if op_s == shir.SH_OP_FADD_IMM then
                        a1 = '+'
                    elseif op_s == shir.SH_OP_FSUB_IMM then
                        a1 = '-'
                    else
                        a1 = '*'
                    end
                    invoke msl_put_ch
                    mb = mb_s
                    a1 = mem64[stack + frame.imm]
                    invoke msl_put_fimm
                    mb = mb_s
                    addr.near @a1, .s_rp_semi
                    invoke msl_put_cstr
                    r0 = 0
                    goto .op_done
                end
            end
            if op_s == shir.SH_OP_FMIN_IMM then
                goto .op_fmm_imm
            end
            if op_s == shir.SH_OP_FMAX_IMM then
            .op_fmm_imm:
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                if op_s == shir.SH_OP_FMIN_IMM then
                    addr.near @a1, .s_eq_fmin
                else
                    addr.near @a1, .s_eq_fmax
                end
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                invoke msl_put_freg
                mb = mb_s
                a1 = ','
                invoke msl_put_ch
                mb = mb_s
                a1 = mem64[stack + frame.imm]
                invoke msl_put_fimm
                mb = mb_s
                addr.near @a1, .s_rp2_semi
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end
            if op_s == shir.SH_OP_FRSUB_IMM then
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_eq_asu
                invoke msl_put_cstr
                mb = mb_s
                a1 = mem64[stack + frame.imm]
                invoke msl_put_fimm
                mb = mb_s
                a1 = '-'
                invoke msl_put_ch
                mb = mb_s
                a1 = s0_s
                invoke msl_put_freg
                mb = mb_s
                addr.near @a1, .s_rp_semi
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end
            if op_s == shir.SH_OP_FMAMK then
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_eq_fma
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                invoke msl_put_freg
                mb = mb_s
                a1 = ','
                invoke msl_put_ch
                mb = mb_s
                a1 = mem64[stack + frame.imm]
                invoke msl_put_fimm
                mb = mb_s
                a1 = ','
                invoke msl_put_ch
                mb = mb_s
                a1 = s1_s
                invoke msl_put_freg
                mb = mb_s
                addr.near @a1, .s_rp2_semi
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end
            if op_s == shir.SH_OP_FMAAK then
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_eq_fma
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                invoke msl_put_freg
                mb = mb_s
                a1 = ','
                invoke msl_put_ch
                mb = mb_s
                a1 = s1_s
                invoke msl_put_freg
                mb = mb_s
                a1 = ','
                invoke msl_put_ch
                mb = mb_s
                a1 = mem64[stack + frame.imm]
                invoke msl_put_fimm
                mb = mb_s
                addr.near @a1, .s_rp2_semi
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end

            // DDX (56) / DDY (57): native dfdx/dfdy in FS; 32-lane SIMD quad shuffle in CS
            if op_s == shir.SH_OP_DDX then
                goto .op_ddxy
            end
            if op_s == shir.SH_OP_DDY then
            .op_ddxy:
                t0 = mem64[mb_s + MslBuf.stage]
                if t0 == shir.SH_STAGE_FRAGMENT then
                    mb = mb_s
                    a1 = dst_s
                    invoke msl_put_reg
                    mb = mb_s
                    if op_s == shir.SH_OP_DDX then
                        addr.near @a1, .s_eq_dfdx
                    else
                        addr.near @a1, .s_eq_dfdy
                    end
                    invoke msl_put_cstr
                    mb = mb_s
                    a1 = s0_s
                    invoke msl_put_freg
                    mb = mb_s
                    addr.near @a1, .s_rp2_semi
                    invoke msl_put_cstr
                    r0 = 0
                    goto .op_done
                end
                mb = mb_s
                addr.near @a1, .s_dd_pre
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                invoke msl_put_freg
                mb = mb_s
                if op_s == shir.SH_OP_DDX then
                    addr.near @a1, .s_ddx_mid
                else
                    addr.near @a1, .s_ddy_mid
                end
                invoke msl_put_cstr
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                if op_s == shir.SH_OP_DDX then
                    addr.near @a1, .s_ddx_end
                else
                    addr.near @a1, .s_ddy_end
                end
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end

            // SH_OP_BARY_F (45): r[dst] = as_type<uint>(in.v<slot>>2>.<xyzw[slot&3]>);
            if op_s == shir.SH_OP_BARY_F then
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_bary_pre
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                a1 >>= 2
                invoke msl_put_u32
                mb = mb_s
                a1 = s0_s
                a1 &= 3
                if a1 == 0 then
                    addr.near @a1, .s_comp_x
                elseif a1 == 1 then
                    addr.near @a1, .s_comp_y
                elseif a1 == 2 then
                    addr.near @a1, .s_comp_z
                else
                    addr.near @a1, .s_comp_w
                end
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end

            // SH_OP_SAMPLE_TEX2D (46): (dst..dst+3) = tex<imm>.sample(samp<imm>, float2(u, v)[, level(0.0f)])
            if op_s == shir.SH_OP_SAMPLE_TEX2D then
                mb = mb_s
                addr.near @a1, .s_tex_pre
                invoke msl_put_cstr
                mb = mb_s
                a1 = mem64[stack + frame.imm]
                invoke msl_put_u32
                mb = mb_s
                addr.near @a1, .s_tex_m1
                invoke msl_put_cstr
                mb = mb_s
                a1 = mem64[stack + frame.imm]
                invoke msl_put_u32
                mb = mb_s
                addr.near @a1, .s_tex_m2
                invoke msl_put_cstr
                mb = mb_s
                a1 = s0_s
                invoke msl_put_freg
                mb = mb_s
                a1 = ','
                invoke msl_put_ch
                mb = mb_s
                a1 = s1_s
                invoke msl_put_freg
                mb = mb_s
                t0 = mem64[mb_s + MslBuf.stage]
                if t0 == shir.SH_STAGE_FRAGMENT then
                    addr.near @a1, .s_tex_fs
                else
                    addr.near @a1, .s_tex_lod0
                end
                invoke msl_put_cstr
                // Store _t.x/y/z/w into r[dst..dst+3]
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_tex_rx
                invoke msl_put_cstr
                mb = mb_s
                a1 = dst_s
                a1 += 1
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_tex_ry
                invoke msl_put_cstr
                mb = mb_s
                a1 = dst_s
                a1 += 2
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_tex_rz
                invoke msl_put_cstr
                mb = mb_s
                a1 = dst_s
                a1 += 3
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_tex_rw
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end

            // ATOMIC_ADD_F32 (71): CAS loop over device atomic_uint
            if op_s == shir.SH_OP_ATOMIC_ADD_F32 then
                mb = mb_s
                addr.near @a1, .s_atf_pre
                invoke msl_put_cstr
                mb = mb_s
                a1 = mem64[stack + frame.imm]
                invoke msl_put_u32
                mb = mb_s
                a1 = '['
                invoke msl_put_ch
                mb = mb_s
                a1 = s0_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_atf_mid
                invoke msl_put_cstr
                mb = mb_s
                a1 = s1_s
                invoke msl_put_freg
                mb = mb_s
                addr.near @a1, .s_atf_end
                invoke msl_put_cstr
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_atf_fin
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end

            // ATOMIC_CAS_U32 (72): buf=(imm>>8)&0xff, expected=s1, desired=imm&0xff
            if op_s == shir.SH_OP_ATOMIC_CAS_U32 then
                mb = mb_s
                addr.near @a1, .s_cas_pre
                invoke msl_put_cstr
                mb = mb_s
                a1 = s1_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_cas_m1
                invoke msl_put_cstr
                mb = mb_s
                a1 = mem64[stack + frame.imm]
                a1 >>= 8
                a1 &= 0xff
                invoke msl_put_u32
                mb = mb_s
                a1 = '['
                invoke msl_put_ch
                mb = mb_s
                a1 = s0_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_cas_m2
                invoke msl_put_cstr
                mb = mb_s
                a1 = mem64[stack + frame.imm]
                a1 &= 0xff
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_cas_m3
                invoke msl_put_cstr
                mb = mb_s
                a1 = dst_s
                invoke msl_put_reg
                mb = mb_s
                addr.near @a1, .s_cas_fin
                invoke msl_put_cstr
                r0 = 0
                goto .op_done
            end

            r0 = -1
        .op_done:
        end
        ret
    end

.s_ret:      byte "return;\n", 0
.s_semi_nl:  byte ";\n", 0
.s_eq_u:     byte "=u[", 0
.s_rb_semi:  byte "];\n", 0
.s_lid_x:    byte "lid.x;\n", 0
.s_lid_y:    byte "lid.y;\n", 0
.s_lid_z:    byte "lid.z;\n", 0
.s_wg_x:     byte "wgid.x;\n", 0
.s_wg_y:     byte "wgid.y;\n", 0
.s_wg_z:     byte "wgid.z;\n", 0
.s_gid_x:    byte "gid.x;\n", 0
.s_gid_y:    byte "gid.y;\n", 0
.s_gid_z:    byte "gid.z;\n", 0
.s_shl:      byte "<<", 0
.s_shr:      byte ">>", 0
.s_buf:      byte "buf", 0
.s_eq_buf:   byte "=buf", 0
.s_shr2_eq:  byte ">>2]=", 0
.s_shr2_rb:  byte ">>2];\n", 0
.s_eq_asu:   byte "=as_type<uint>(", 0
.s_rp_semi:  byte ");\n", 0
.s_rp2_semi: byte "));\n", 0
.s_rp3_semi: byte ")));\n", 0
.s_eq_fmin:  byte "=as_type<uint>(min(", 0
.s_eq_fmax:  byte "=as_type<uint>(max(", 0
.s_eq_fma:   byte "=as_type<uint>(fma(", 0
.s_eq_fnma:  byte "=as_type<uint>(fma(-", 0
.s_eq_fneg:  byte "=as_type<uint>(-", 0
.s_eq_fabs:  byte "=as_type<uint>(abs(", 0
.s_eq_frcp:  byte "=as_type<uint>(1.0f/", 0
.s_eq_frsq:  byte "=as_type<uint>(rsqrt(", 0
.s_eq_fsqrt: byte "=as_type<uint>(sqrt(", 0
.s_eq_ffloor: byte "=as_type<uint>(floor(", 0
.s_eq_fsin:  byte "=as_type<uint>(sin(", 0
.s_eq_fcos:  byte "=as_type<uint>(cos(", 0
.s_eq_fexp2: byte "=as_type<uint>(exp2(", 0
.s_eq_flog2: byte "=as_type<uint>(log2(", 0
.s_eq_ffract: byte "=as_type<uint>(fract(", 0
.s_eq_fsint: byte "=as_type<uint>(sinpi(2.0f*", 0
.s_eq_fcost: byte "=as_type<uint>(cospi(2.0f*", 0
.s_u2f:      byte "=as_type<uint>(float(", 0
.s_f2u:      byte "=uint(", 0
.s_s2f:      byte "=as_type<uint>(float(as_type<int>(", 0
.s_f2s:      byte "=as_type<uint>(int(", 0
.s_if_open:  byte "if(", 0
.s_rp_lb:    byte "){\n", 0
.s_else:     byte "}else{\n", 0
.s_rb_nl:    byte "}\n", 0
.s_while_bg: byte "for(;;){\n", 0
.s_if_not:   byte "if(!(", 0
.s_brk:      byte "))break;\n", 0
.s_eq_lds:   byte "=lds[", 0
.s_lds:      byte "lds[", 0
.s_bar:      byte "threadgroup_barrier(mem_flags::mem_device|mem_flags::mem_threadgroup);\n", 0
.s_atadd:    byte "=atomic_fetch_add_explicit((device atomic_uint*)&buf", 0
.s_atmid:    byte ">>2],", 0
.s_atend:    byte ",memory_order_relaxed);\n", 0
.s_eq_lp:    byte "=(", 0
.s_ne0_q:    byte "!=0)?", 0
.s_f16_pre:  byte "=as_type<uint>(float(as_type<half2>(", 0
.s_f16_lo:   byte ").x));\n", 0
.s_f16_hi:   byte ").y));\n", 0
.s_pack16:   byte "=as_type<uint>(half2(", 0
.s_cmp_end:  byte ")?1u:0u;\n", 0
.s_dd_pre:   byte "{float _v=", 0
.s_ddx_mid:  byte ";float _p=simd_shuffle_xor(_v,(ushort)1);", 0
.s_ddy_mid:  byte ";float _p=simd_shuffle_xor(_v,_lx);", 0
.s_ddx_end:  byte "=as_type<uint>((lid.x&1u)?(_v-_p):(_p-_v));}\n", 0
.s_ddy_end:  byte "=as_type<uint>((lid.y&1u)?(_v-_p):(_p-_v));}\n", 0
.s_atf_pre:  byte "{device atomic_uint*_a=(device atomic_uint*)&buf", 0
.s_atf_mid:  byte ">>2];uint _o=atomic_load_explicit(_a,memory_order_relaxed);while(!atomic_compare_exchange_weak_explicit(_a,&_o,as_type<uint>(as_type<float>(_o)+", 0
.s_atf_end:  byte "),memory_order_relaxed,memory_order_relaxed)){}", 0
.s_atf_fin:  byte "=_o;}\n", 0
.s_cas_pre:  byte "{uint _e=", 0
.s_cas_m1:   byte ";uint _x=_e;while(!atomic_compare_exchange_weak_explicit((device atomic_uint*)&buf", 0
.s_cas_m2:   byte ">>2],&_e,", 0
.s_cas_m3:   byte ",memory_order_relaxed,memory_order_relaxed)&&_e==_x){}", 0
.s_cas_fin:  byte "=_e;}\n", 0
.s_iid:      byte "iid;\n", 0
.s_pid:      byte "pid;\n", 0
.s_vb_pre:   byte "vb[vid*vb_stride_u32+", 0
.s_eq_dfdx:  byte "=as_type<uint>(dfdx(", 0
.s_eq_dfdy:  byte "=as_type<uint>(dfdy(", 0
.s_bary_pre: byte "=as_type<uint>(in.v", 0
.s_comp_x:   byte ".x);\n", 0
.s_comp_y:   byte ".y);\n", 0
.s_comp_z:   byte ".z);\n", 0
.s_comp_w:   byte ".w);\n", 0
.s_tex_pre:  byte "{float4 _t=tex", 0
.s_tex_m1:   byte ".sample(samp", 0
.s_tex_m2:   byte ",float2(", 0
.s_tex_fs:   byte "));", 0
.s_tex_lod0: byte "),level(0.0f));", 0
.s_tex_rx:   byte "=as_type<uint>(_t.x);", 0
.s_tex_ry:   byte "=as_type<uint>(_t.y);", 0
.s_tex_rz:   byte "=as_type<uint>(_t.z);", 0
.s_tex_rw:   byte "=as_type<uint>(_t.w);}\n", 0
.s_vs_ret:
    byte "KyogreVOut _o;"
    byte "_o.pos=float4(as_type<float>(r[4]),as_type<float>(r[5]),as_type<float>(r[6]),as_type<float>(r[7]));"
    byte "_o.v0=float4(as_type<float>(r[8]),as_type<float>(r[9]),as_type<float>(r[10]),as_type<float>(r[11]));"
    byte "_o.v1=float4(as_type<float>(r[12]),as_type<float>(r[13]),as_type<float>(r[14]),as_type<float>(r[15]));"
    byte "_o.v2=float4(as_type<float>(r[16]),as_type<float>(r[17]),as_type<float>(r[18]),as_type<float>(r[19]));"
    byte "return _o;\n", 0
.s_fs_ret0:  byte "KyogreFOut _o;\n", 0
.s_fs_oc:    byte "_o.c", 0
.s_fs_f4:    byte "=float4(", 0
.s_fs_ret1:  byte "return _o;\n", 0

align 4
// msl_lower_shader_ir(arg0=ShaderIr*, arg1=out_buf*, arg2=out_cap, arg3=ShaderArtifact*) -> ret0=0 / neg err
msl_lower_shader_ir:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let ir @ abi.s0, art @ abi.s1, idx @ abi.s2, cnt @ abi.s3, max_v @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mb: u8[48], shared_b: u64, ops: u64, stage: u64, mrt_cfg: u64), align 16
            if a0 == 0 then
                r0 = -1
                goto .low_ret
            end
            if a1 == 0 then
                r0 = -1
                goto .low_ret
            end
            if a2 <u 2 then
                r0 = -2
                goto .low_ret
            end
            ir = a0
            art = a3

            // Extract shader stage (bits[15:8] of num_bufs: 0=CS, 1=VS, 2=FS)
            t0:32 = mem32[ir + shir.ShaderIr.num_bufs]
            t0 >>= 8
            t0 &= 0xff
            mem64[stack + frame.stage] = t0

            // Initialize MslBuf (reserve 1 byte for trailing NUL)
            addr_stack @t0, frame.mb
            mem64[t0 + MslBuf.out] = a1
            t1 = 0
            mem64[t0 + MslBuf.pos] = t1
            a2 -= 1
            mem64[t0 + MslBuf.cap] = a2
            mem64[t0 + MslBuf.ovf] = t1
            t1 = mem64[stack + frame.stage]
            mem64[t0 + MslBuf.stage] = t1
            t1 = 0
            mem64[t0 + MslBuf.mrt_cfg] = t1
            mem64[stack + frame.mrt_cfg] = t1

            // Pass 0: scan ops for max vreg, SH_OP_SHARED_BYTES, and SH_OP_FS_OUT
            t0 = mem64[ir + shir.ShaderIr.ops]
            mem64[stack + frame.ops] = t0
            cnt = mem64[ir + shir.ShaderIr.count]
            t1 = 0
            mem64[stack + frame.shared_b] = t1
            max_v = 15
            t0 = mem64[stack + frame.stage]
            if t0 == shir.SH_STAGE_VERTEX then
                max_v = 19
            end
            idx = 0
            while idx <u cnt do
                t0 = idx
                t0 <<= 3
                t1 = mem64[stack + frame.ops]
                t0 += t1
                a1 = mem8[t0 + shir.ShaderIrOp.op]
                if a1 == shir.SH_OP_SHARED_BYTES then
                    a2:32 = mem32[t0 + shir.ShaderIrOp.imm32]
                    mem64[stack + frame.shared_b] = a2
                elseif a1 == shir.SH_OP_FS_OUT then
                    a2 = mem8[t0 + shir.ShaderIrOp.dst]
                    a3 = mem8[t0 + shir.ShaderIrOp.src0]
                    if a2 <u 4 then
                        t1 = mem64[stack + frame.mrt_cfg]
                        if a2 == 0 then
                            t1 |= 1
                            a3 &= 3
                            a3 <<= 8
                            t1 |= a3
                        elseif a2 == 1 then
                            t1 |= 2
                            a3 &= 3
                            a3 <<= 10
                            t1 |= a3
                        elseif a2 == 2 then
                            t1 |= 4
                            a3 &= 3
                            a3 <<= 12
                            t1 |= a3
                        else
                            t1 |= 8
                            a3 &= 3
                            a3 <<= 14
                            t1 |= a3
                        end
                        mem64[stack + frame.mrt_cfg] = t1
                    end
                else
                    a2 = mem8[t0 + shir.ShaderIrOp.dst]
                    if a1 == shir.SH_OP_SAMPLE_TEX2D then
                        a2 += 3
                    end
                    if a2 <u shir.VREG_MAX then
                        if a2 >u max_v then
                            max_v = a2
                        end
                    end
                    a2 = mem8[t0 + shir.ShaderIrOp.src0]
                    if a2 <u shir.VREG_MAX then
                        if a2 >u max_v then
                            max_v = a2
                        end
                    end
                    a2 = mem8[t0 + shir.ShaderIrOp.src1]
                    if a2 <u shir.VREG_MAX then
                        if a2 >u max_v then
                            max_v = a2
                        end
                    end
                    // 3rd vreg operand encoded in imm32 for FMA, FNMA, SELECT, ATOMIC_CAS_U32
                    if a1 == shir.SH_OP_FMA then
                        goto .p0_imm_vreg
                    elseif a1 == shir.SH_OP_FNMA then
                        goto .p0_imm_vreg
                    elseif a1 == shir.SH_OP_SELECT then
                        goto .p0_imm_vreg
                    elseif a1 == shir.SH_OP_ATOMIC_CAS_U32 then
                    .p0_imm_vreg:
                        a2:32 = mem32[t0 + shir.ShaderIrOp.imm32]
                        a2 &= 0xff
                        if a2 <u shir.VREG_MAX then
                            if a2 >u max_v then
                                max_v = a2
                            end
                        end
                    end
                end
                idx += 1
            end

            // Default FS MRT0 = RGBA_F16 if no SH_OP_FS_OUT was declared
            t0 = mem64[stack + frame.mrt_cfg]
            if t0 == 0 then
                t0 = 1
                mem64[stack + frame.mrt_cfg] = t0
            end
            addr_stack @t1, frame.mb
            mem64[t1 + MslBuf.mrt_cfg] = t0

            // Emit stage-specific MSL header + entry signature
            t0 = mem64[stack + frame.stage]
            if t0 == shir.SH_STAGE_VERTEX then
                addr_stack @a0, frame.mb
                addr.near @a1, .s_hdr_vs
                invoke msl_put_cstr
            elseif t0 == shir.SH_STAGE_FRAGMENT then
                addr_stack @a0, frame.mb
                addr.near @a1, .s_hdr_fs0
                invoke msl_put_cstr
                // Emit KyogreFOut fields for active MRTs 0..3
                idx = 0
                while idx <u 4 do
                    t0 = mem64[stack + frame.mrt_cfg]
                    t1 = 1
                    if idx == 1 then
                        t1 = 2
                    elseif idx == 2 then
                        t1 = 4
                    elseif idx == 3 then
                        t1 = 8
                    end
                    t1 &= t0
                    if t1 ~= 0 then
                        t1 = t0
                        t1 >>= 8
                        if idx == 1 then
                            t1 >>= 2
                        elseif idx == 2 then
                            t1 >>= 4
                        elseif idx == 3 then
                            t1 >>= 6
                        end
                        t1 &= 3
                        addr_stack @a0, frame.mb
                        if t1 == shir.SH_MRT_FMT_R32U then
                            addr.near @a1, .s_mrt_u32
                        else
                            addr.near @a1, .s_mrt_f4
                        end
                        invoke msl_put_cstr
                        addr_stack @a0, frame.mb
                        a1 = idx
                        invoke msl_put_u32
                        addr_stack @a0, frame.mb
                        addr.near @a1, .s_mrt_col
                        invoke msl_put_cstr
                        addr_stack @a0, frame.mb
                        a1 = idx
                        invoke msl_put_u32
                        addr_stack @a0, frame.mb
                        addr.near @a1, .s_mrt_end
                        invoke msl_put_cstr
                    end
                    idx += 1
                end
                addr_stack @a0, frame.mb
                addr.near @a1, .s_hdr_fs1
                invoke msl_put_cstr
            else
                addr_stack @a0, frame.mb
                addr.near @a1, .s_hdr
                invoke msl_put_cstr
            end

            // Declare zero-initialized virtual register array: uint r[max_v+1]={};
            addr_stack @a0, frame.mb
            addr.near @a1, .s_rdecl
            invoke msl_put_cstr
            addr_stack @a0, frame.mb
            a1 = max_v
            a1 += 1
            invoke msl_put_u32
            addr_stack @a0, frame.mb
            addr.near @a1, .s_rdecl_z
            invoke msl_put_cstr

            t0 = mem64[stack + frame.stage]
            if t0 == shir.SH_STAGE_COMPUTE then
                addr_stack @a0, frame.mb
                addr.near @a1, .s_lx_decl
                invoke msl_put_cstr
                addr_stack @a0, frame.mb
                a1:32 = mem32[ir + shir.ShaderIr.local_x]
                if a1:32 == 0 then
                    a1 = 8
                end
                invoke msl_put_u32
                addr_stack @a0, frame.mb
                addr.near @a1, .s_lx_end
                invoke msl_put_cstr
            end

            // Optional threadgroup shared memory
            t0 = mem64[stack + frame.shared_b]
            if t0 ~= 0 then
                addr_stack @a0, frame.mb
                addr.near @a1, .s_lds_decl
                invoke msl_put_cstr
                addr_stack @a0, frame.mb
                a1 = mem64[stack + frame.shared_b]
                a1 += 3
                a1 >>= 2
                invoke msl_put_u32
                addr_stack @a0, frame.mb
                addr.near @a1, .s_rdecl_end
                invoke msl_put_cstr
            end

            // Pass 1: lower each ShaderIrOp
            idx = 0
            while idx <u cnt do
                t0 = idx
                t0 <<= 3
                t1 = mem64[stack + frame.ops]
                t0 += t1
                addr_stack @a0, frame.mb
                a1 = t0
                invoke msl_lower_op
                if r0 <s 0 then
                    goto .low_ret
                end
                idx += 1
            end

            // Close kernel function
            addr_stack @a0, frame.mb
            addr.near @a1, .s_footer
            invoke msl_put_cstr

            // Check overflow & NUL-terminate
            addr_stack @t0, frame.mb
            t1 = mem64[t0 + MslBuf.ovf]
            if t1 ~= 0 then
                r0 = -2
                goto .low_ret
            end
            a1 = mem64[t0 + MslBuf.out]
            a2 = mem64[t0 + MslBuf.pos]
            t1 = 0
            mem8[a1 + a2] = t1

            // Populate optional ShaderArtifact
            if art ~= 0 then
                mem64[art + shir.ShaderArtifact.code_bytes] = a2
                mem32[art + shir.ShaderArtifact.instr_units] = cnt:32
                t0 = max_v
                t0 += 1
                mem32[art + shir.ShaderArtifact.full_regs] = t0:32
                t0 = 16
                mem32[art + shir.ShaderArtifact.const_vec4s] = t0:32
                t0 = 0
                mem32[art + shir.ShaderArtifact.buf_cbase] = t0:32
                t0 = 4
                mem32[art + shir.ShaderArtifact.user_cbase] = t0:32
                t0 = 0
                mem32[art + shir.ShaderArtifact.flags] = t0:32
            end
            r0 = 0
        .low_ret:
        end
        ret
    end

.s_hdr:
    byte "#include <metal_stdlib>\nusing namespace metal;\n"
    byte "kernel void kyogre_main(\n"
    byte "  device uint *buf0 [[buffer(0)]],\n"
    byte "  device uint *buf1 [[buffer(1)]],\n"
    byte "  device uint *buf2 [[buffer(2)]],\n"
    byte "  device uint *buf3 [[buffer(3)]],\n"
    byte "  constant uint *u [[buffer(4)]],\n"
    byte "  uint3 lid [[thread_position_in_threadgroup]],\n"
    byte "  uint3 wgid [[threadgroup_position_in_grid]],\n"
    byte "  uint3 gid [[thread_position_in_grid]]){\n", 0
.s_hdr_vs:
    byte "#include <metal_stdlib>\nusing namespace metal;\n"
    byte "struct KyogreVOut{float4 pos [[position]];float4 v0 [[user(loc0)]];float4 v1 [[user(loc1)]];float4 v2 [[user(loc2)]];};\n"
    byte "vertex KyogreVOut kyogre_main(\n"
    byte "  device uint *buf0 [[buffer(0)]],\n"
    byte "  device uint *buf1 [[buffer(1)]],\n"
    byte "  device uint *buf2 [[buffer(2)]],\n"
    byte "  device uint *buf3 [[buffer(3)]],\n"
    byte "  constant uint *u [[buffer(4)]],\n"
    byte "  const device uint *vb [[buffer(5)]],\n"
    byte "  constant uint &vb_stride_u32 [[buffer(6)]],\n"
    byte "  texture2d<float> tex0 [[texture(0)]], sampler samp0 [[sampler(0)]],\n"
    byte "  uint vid [[vertex_id]], uint iid [[instance_id]]){\n", 0
.s_hdr_fs0:
    byte "#include <metal_stdlib>\nusing namespace metal;\n"
    byte "struct KyogreVOut{float4 pos [[position]];float4 v0 [[user(loc0)]];float4 v1 [[user(loc1)]];float4 v2 [[user(loc2)]];};\n"
    byte "struct KyogreFOut{\n", 0
.s_mrt_f4:    byte "  float4 c", 0
.s_mrt_u32:   byte "  uint c", 0
.s_mrt_col:   byte " [[color(", 0
.s_mrt_end:   byte ")]];\n", 0
.s_hdr_fs1:
    byte "};\nfragment KyogreFOut kyogre_main(\n"
    byte "  KyogreVOut in [[stage_in]],\n"
    byte "  device uint *buf0 [[buffer(0)]],\n"
    byte "  device uint *buf1 [[buffer(1)]],\n"
    byte "  device uint *buf2 [[buffer(2)]],\n"
    byte "  device uint *buf3 [[buffer(3)]],\n"
    byte "  constant uint *u [[buffer(4)]],\n"
    byte "  texture2d<float> tex0 [[texture(0)]], sampler samp0 [[sampler(0)]],\n"
    byte "  texture2d<float> tex1 [[texture(1)]], sampler samp1 [[sampler(1)]],\n"
    byte "  texture2d<float> tex2 [[texture(2)]], sampler samp2 [[sampler(2)]],\n"
    byte "  texture2d<float> tex3 [[texture(3)]], sampler samp3 [[sampler(3)]],\n"
    byte "  uint pid [[primitive_id]]){\n", 0
.s_rdecl:     byte "uint r[", 0
.s_rdecl_z:   byte "]={};\n", 0
.s_rdecl_end: byte "];\n", 0
.s_lx_decl:   byte "const ushort _lx=", 0
.s_lx_end:    byte ";\n", 0
.s_lds_decl:  byte "threadgroup uint lds[", 0
.s_footer:    byte "}\n", 0

end
end
