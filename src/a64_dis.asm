// AArch64 (ARMv8-A A64) Disassembler (portable assembly)

contract out_reg
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 112
    stack_net 0
end
contract out_comma
    inputs    state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, flags
    stack_max 48
    stack_net 0
end
contract sign_ext
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg3, flags
    stack_max 0
    stack_net 0
end
contract out_cond
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, flags
    stack_max 48
    stack_net 0
end
contract out_unknown
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, flags
    stack_max 80
    stack_net 0
end
contract disasm_sys_br
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 352
    stack_net 0
end
contract disasm_dp_imm
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 352
    stack_net 0
end
contract disasm_dp_reg
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 320
    stack_net 0
end
contract disasm_ldst
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 352
    stack_net 0
end
contract out_sysreg
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end
contract is_movwide
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end
contract out_prfop
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, flags
    stack_max 80
    stack_net 0
end

contract disasm_one
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1024
    stack_net 0
end
contract disasm_buffer
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1152
    stack_net 0
end

align 4
// out_reg(arg0=rnum, arg1=is64, arg2=sp_mode)
out_reg:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rnum @ abi.s0, is64 @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            rnum = a0
            rnum &= 31
            is64 = a1
            if rnum == 31 then
                if is64 == 0 then
                    if a2 ~= 0 then
                        addr.near @a0, .s_wsp
                    else
                        addr.near @a0, .s_wzr
                    end
                else
                    if a2 ~= 0 then
                        addr.near @a0, .s_sp
                    else
                        addr.near @a0, .s_xzr
                    end
                end
                invoke sys.out_cstr
            else
                if is64 ~= 0 then
                    a0:32 = 'x'
                else
                    a0:32 = 'w'
                end
                invoke sys.out_push_byte
                a0 = rnum
                invoke sys.out_dec
            end
        end
        ret
    end
.s_xzr: byte "xzr", 0
.s_sp:  byte "sp", 0
.s_wzr: byte "wzr", 0
.s_wsp: byte "wsp", 0

align 4
// out_comma()
out_comma:
    do
        let a0 @ abi.arg0
        addr.near @a0, .s_cm
        tail_invoke sys.out_cstr
    end
.s_cm: byte ", ", 0

align 4
// sign_ext(arg0=val, arg1=bits) -> ret0
sign_ext:
    do
        let val @ abi.arg0, nbits @ abi.arg1, sh @ abi.arg3, res @ abi.ret0
        sh = 64
        sh -= nbits
        if_arch aarch64
            lsl @val, @val, @sh
            asr @val, @val, @sh
        elseif_arch x86
            shl @val, cl
            sar @val, cl
            mov @res, @val
        end
        ret
    end

align 4
// out_cond(arg0=cond 0..15)
out_cond:
    do
        let a0 @ abi.arg0, tbl @ abi.arg1
        a0 &= 15
        addr.near @tbl, .cond_names
        a0 = mem64[tbl + a0 * 8]
        tail_invoke sys.out_cstr
    end

.cn0:  byte "eq", 0
.cn1:  byte "ne", 0
.cn2:  byte "hs", 0
.cn3:  byte "lo", 0
.cn4:  byte "mi", 0
.cn5:  byte "pl", 0
.cn6:  byte "vs", 0
.cn7:  byte "vc", 0
.cn8:  byte "hi", 0
.cn9:  byte "ls", 0
.cn10: byte "ge", 0
.cn11: byte "lt", 0
.cn12: byte "gt", 0
.cn13: byte "le", 0
.cn14: byte "al", 0
.cn15: byte "nv", 0
align 8
.cond_names:
    qword .cn0, .cn1, .cn2, .cn3, .cn4, .cn5, .cn6, .cn7
    qword .cn8, .cn9, .cn10, .cn11, .cn12, .cn13, .cn14, .cn15

t_sh0: byte "lsl", 0
t_sh1: byte "lsr", 0
t_sh2: byte "asr", 0
t_sh3: byte "ror", 0
align 8
t_sh_names:
    qword t_sh0, t_sh1, t_sh2, t_sh3

t_ex0: byte "uxtb", 0
t_ex1: byte "uxth", 0
t_ex2: byte "uxtw", 0
t_ex3: byte "uxtx", 0
t_ex4: byte "sxtb", 0
t_ex5: byte "sxth", 0
t_ex6: byte "sxtw", 0
t_ex7: byte "sxtx", 0
align 8
t_ext_names:
    qword t_ex0, t_ex1, t_ex2, t_ex3, t_ex4, t_ex5, t_ex6, t_ex7

align 4
// out_unknown(arg0=word) — emits "dword 0xXXXXXXXX"
out_unknown:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, insn @ abi.s0
        frame save abi.lr, abi.s0, align 16
            insn = a0
            addr.near @a0, t_s_dword_sp
            invoke sys.out_cstr
            a0 = insn
            a1 = 8
            invoke sys.out_hex_pad
        end
        ret
    end

align 4
// disasm_sys_br(arg0=word, arg1=pc) -> ret0=handled(1/0)
// Decodes fixed encodings, hints, barriers, MSR/MRS, SYS, exceptions, branches, ADR/ADRP.
disasm_sys_br:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let tmp @ abi.arg3, tmp2 @ abi.arg4, mask @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let insn @ abi.s0, rd @ abi.s1, rn @ abi.s2, sf @ abi.s3, aux @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pc_slot: u64), align 16
            insn:32 = a0:32
            mem64[stack + frame.pc_slot] = a1
            rd = insn
            rd &= 31
            rn = insn
            rn >>= 5
            rn &= 31
            sf = insn
            sf >>= 31

            // ---- 1. Exact fixed encodings ----
            movi @tmp, 0xd503201f
            if insn == tmp then
                addr.near @a0, t_s_nop
                invoke sys.out_cstr
                r0 = 1
                goto .ret
            end
            movi @tmp, 0xd503203f
            if insn == tmp then
                addr.near @a0, t_s_yield
                invoke sys.out_cstr
                r0 = 1
                goto .ret
            end
            movi @tmp, 0xd503205f
            if insn == tmp then
                addr.near @a0, t_s_wfe
                invoke sys.out_cstr
                r0 = 1
                goto .ret
            end
            movi @tmp, 0xd503207f
            if insn == tmp then
                addr.near @a0, t_s_wfi
                invoke sys.out_cstr
                r0 = 1
                goto .ret
            end
            movi @tmp, 0xd503209f
            if insn == tmp then
                addr.near @a0, t_s_sev
                invoke sys.out_cstr
                r0 = 1
                goto .ret
            end
            movi @tmp, 0xd50320bf
            if insn == tmp then
                addr.near @a0, t_s_sevl
                invoke sys.out_cstr
                r0 = 1
                goto .ret
            end
            movi @tmp, 0xd69f03e0
            if insn == tmp then
                addr.near @a0, t_s_eret
                invoke sys.out_cstr
                r0 = 1
                goto .ret
            end
            movi @tmp, 0xd5033fdf
            if insn == tmp then
                addr.near @a0, t_s_isb
                invoke sys.out_cstr
                r0 = 1
                goto .ret
            end
            movi @tmp, 0xd5033f5f
            if insn == tmp then
                addr.near @a0, t_s_clrex
                invoke sys.out_cstr
                r0 = 1
                goto .ret
            end
            movi @tmp, 0xd6bf03e0
            if insn == tmp then
                addr.near @a0, t_s_drps
                invoke sys.out_cstr
                r0 = 1
                goto .ret
            end
            movi @tmp, 0xd503309f
            if insn == tmp then
                addr.near @a0, t_s_ssbb
                invoke sys.out_cstr
                r0 = 1
                goto .ret
            end
            movi @tmp, 0xd503349f
            if insn == tmp then
                addr.near @a0, t_s_pssbb
                invoke sys.out_cstr
                r0 = 1
                goto .ret
            end

            // Fixed PAuth encodings (13 hints + retaa/retab/eretaa/eretab)
            addr.near @aux, t_pauth_fixed_tbl
            tmp = mem64[aux]
            while tmp ~= 0 do
                if insn == tmp then
                    a0 = mem64[aux + 8]
                    invoke sys.out_cstr
                    r0 = 1
                    goto .ret
                end
                aux += 16
                tmp = mem64[aux]
            end

            // WFET / WFIT: (w & 0xffffffc0) == 0xd5031000
            movi @mask, 0xffffffc0
            tmp = insn
            tmp &= mask
            movi @tmp2, 0xd5031000
            if tmp == tmp2 then
                tmp = insn
                tmp &= 32
                if tmp ~= 0 then
                    addr.near @a0, t_s_wfit_op
                else
                    addr.near @a0, t_s_wfet_op
                end
                invoke sys.out_cstr
                a0 = rd
                a1 = 1
                a2 = 0
                invoke out_reg
                r0 = 1
                goto .ret
            end

            // UDF #imm16: (w & 0xffff0000) == 0x00000000
            tmp = insn
            tmp >>= 16
            if tmp == 0 then
                addr.near @a0, t_s_udf_sp
                invoke sys.out_cstr
                a0 = insn
                a0 &= 0xffff
                invoke sys.out_hex
                r0 = 1
                goto .ret
            end

            // HINT #imm7: (w & 0xfffff01f) == 0xd503201f
            movi @mask, 0xfffff01f
            tmp = insn
            tmp &= mask
            movi @tmp2, 0xd503201f
            if tmp == tmp2 then
                addr.near @a0, t_s_hint_sp
                invoke sys.out_cstr
                a0 = insn
                a0 >>= 5
                a0 &= 0x7f
                invoke sys.out_dec
                r0 = 1
                goto .ret
            end

            // CLREX #imm4: (w & 0xfffff0ff) == 0xd503305f
            movi @mask, 0xfffff0ff
            tmp = insn
            tmp &= mask
            movi @tmp2, 0xd503305f
            if tmp == tmp2 then
                addr.near @a0, t_s_clrex_sp
                invoke sys.out_cstr
                a0 = insn
                a0 >>= 8
                a0 &= 15
                invoke sys.out_dec
                r0 = 1
                goto .ret
            end

            // Barriers: dsb/dmb/isb (reuses tmp = word & 0xfffff0ff)
            movi @tmp2, 0xd503309f
            if tmp == tmp2 then
                addr.near @a0, t_s_dsb_sp
                goto .d_bar_go
            end
            movi @tmp2, 0xd50330bf
            if tmp == tmp2 then
                addr.near @a0, t_s_dmb_sp
                goto .d_bar_go
            end
            movi @tmp2, 0xd50330df
            if tmp == tmp2 then
                addr.near @a0, t_s_isb_sp
            .d_bar_go:
                invoke sys.out_cstr
                a0 = insn
                a0 >>= 8
                a0 &= 15
                addr.near @a1, t_bar_names
                a2 = mem64[a1 + a0 * 8]
                if a2 ~= 0 then
                    a0 = a2
                    invoke sys.out_cstr
                else
                    invoke sys.out_hex
                end
                r0 = 1
                goto .ret
            end

            // MSR PSTATE immediate: 0xd500401f | (op1<<16) | (crm<<8) | (op2<<5)
            movi @mask, 0xfff8f01f
            tmp = insn
            tmp &= mask
            movi @tmp2, 0xd500401f
            if tmp == tmp2 then
                tmp = insn
                tmp >>= 16
                tmp &= 7
                tmp2 = insn
                tmp2 >>= 5
                tmp2 &= 7
                if tmp == 0 then
                    if tmp2 == 5 then
                        addr.near @a0, t_s_msr_spsel
                        goto .ps_go
                    elseif tmp2 == 4 then
                        addr.near @a0, t_s_msr_pan
                        goto .ps_go
                    end
                elseif tmp == 3 then
                    if tmp2 == 6 then
                        addr.near @a0, t_s_msr_dset
                        goto .ps_go
                    elseif tmp2 == 7 then
                        addr.near @a0, t_s_msr_dclr
                    .ps_go:
                        invoke sys.out_cstr
                        a0 = insn
                        a0 >>= 8
                        a0 &= 15
                        invoke sys.out_hex
                        r0 = 1
                        goto .ret
                    end
                end
            end

            // SYS aliases: ic / dc / tlbi / at (0xd5080000..0xd50fffff)
            movi @mask, 0xfff80000
            tmp = insn
            tmp &= mask
            movi @tmp2, 0xd5080000
            if tmp == tmp2 then
                addr.near @aux, a64_enc.a64_sysop_tbl
                tmp = mem64[aux]
                while tmp ~= 0 do
                    tmp2 = mem64[aux + 16]
                    t0 = mem64[aux + 24]
                    if t0 == 0 then
                        if insn == tmp2 then
                            a0 = tmp
                            invoke sys.out_cstr
                            a0:32 = ' '
                            invoke sys.out_push_byte
                            a0 = mem64[aux + 8]
                            invoke sys.out_cstr
                            r0 = 1
                            goto .ret
                        end
                    else
                        t1 = insn
                        t1 &= ~31
                        if t1 == tmp2 then
                            a0 = tmp
                            invoke sys.out_cstr
                            a0:32 = ' '
                            invoke sys.out_push_byte
                            a0 = mem64[aux + 8]
                            invoke sys.out_cstr
                            invoke out_comma
                            a0 = rd
                            a1 = 1
                            a2 = 0
                            invoke out_reg
                            r0 = 1
                            goto .ret
                        end
                    end
                    aux += 32
                    tmp = mem64[aux]
                end
            end

            // Generic SYS / SYSL: (w & 0xffd80000) == 0xd5080000
            movi @mask, 0xffd80000
            tmp = insn
            tmp &= mask
            movi @tmp2, 0xd5080000
            if tmp == tmp2 then
                tmp = insn
                tmp &= 1 << 21
                if tmp == 0 then
                    addr.near @a0, t_s_sys_sp
                    invoke sys.out_cstr
                    a0 = insn
                    a0 >>= 16
                    a0 &= 7
                    invoke sys.out_dec
                    invoke out_comma
                    a0:32 = 'c'
                    invoke sys.out_push_byte
                    a0 = insn
                    a0 >>= 12
                    a0 &= 15
                    invoke sys.out_dec
                    invoke out_comma
                    a0:32 = 'c'
                    invoke sys.out_push_byte
                    a0 = insn
                    a0 >>= 8
                    a0 &= 15
                    invoke sys.out_dec
                    invoke out_comma
                    a0 = insn
                    a0 >>= 5
                    a0 &= 7
                    invoke sys.out_dec
                    if rd ~= 31 then
                        invoke out_comma
                        a0 = rd
                        a1 = 1
                        a2 = 0
                        invoke out_reg
                    end
                else
                    addr.near @a0, t_s_sysl_sp
                    invoke sys.out_cstr
                    a0 = rd
                    a1 = 1
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = insn
                    a0 >>= 16
                    a0 &= 7
                    invoke sys.out_dec
                    invoke out_comma
                    a0:32 = 'c'
                    invoke sys.out_push_byte
                    a0 = insn
                    a0 >>= 12
                    a0 &= 15
                    invoke sys.out_dec
                    invoke out_comma
                    a0:32 = 'c'
                    invoke sys.out_push_byte
                    a0 = insn
                    a0 >>= 8
                    a0 &= 15
                    invoke sys.out_dec
                    invoke out_comma
                    a0 = insn
                    a0 >>= 5
                    a0 &= 7
                    invoke sys.out_dec
                end
                r0 = 1
                goto .ret
            end

            // MRS / MSR
            movi @mask, 0xfff00000
            tmp = insn
            tmp &= mask
            movi @tmp2, 0xd5300000
            if tmp == tmp2 then
                addr.near @a0, t_s_mrs_sp
                invoke sys.out_cstr
                a0 = rd
                a1 = 1
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = insn
                a0 >>= 5
                a0 &= 0x7fff
                a1 = 0
                invoke out_sysreg
                r0 = 1
                goto .ret
            end
            movi @tmp2, 0xd5100000
            if tmp == tmp2 then
                addr.near @a0, t_s_msr_sp
                invoke sys.out_cstr
                a0 = insn
                a0 >>= 5
                a0 &= 0x7fff
                a1 = 1
                invoke out_sysreg
                invoke out_comma
                a0 = rd
                a1 = 1
                a2 = 0
                invoke out_reg
                r0 = 1
                goto .ret
            end

            // Exceptions: svc/hvc/smc/brk/hlt/dcps1-3
            movi @mask, 0xffe0001f
            tmp = insn
            tmp &= mask
            movi @tmp2, 0xd4000001
            if tmp == tmp2 then
                addr.near @a0, t_s_svc_sp
                goto .d_exc_go
            end
            movi @tmp2, 0xd4000002
            if tmp == tmp2 then
                addr.near @a0, t_s_hvc_sp
                goto .d_exc_go
            end
            movi @tmp2, 0xd4000003
            if tmp == tmp2 then
                addr.near @a0, t_s_smc_sp
                goto .d_exc_go
            end
            movi @tmp2, 0xd4200000
            if tmp == tmp2 then
                addr.near @a0, t_s_brk_sp
                goto .d_exc_go
            end
            movi @tmp2, 0xd4400000
            if tmp == tmp2 then
                addr.near @a0, t_s_hlt_sp
            .d_exc_go:
                invoke sys.out_cstr
                a0 = insn
                a0 >>= 5
                a0 &= 0xffff
                invoke sys.out_hex
                r0 = 1
                goto .ret
            end
            movi @tmp2, 0xd4a00001
            if tmp == tmp2 then
                addr.near @a0, t_s_dcps1
                goto .d_dcps_go
            end
            movi @tmp2, 0xd4a00002
            if tmp == tmp2 then
                addr.near @a0, t_s_dcps2
                goto .d_dcps_go
            end
            movi @tmp2, 0xd4a00003
            if tmp == tmp2 then
                addr.near @a0, t_s_dcps3
            .d_dcps_go:
                invoke sys.out_cstr
                tmp = insn
                tmp >>= 5
                tmp &= 0xffff
                if tmp ~= 0 then
                    a0:32 = ' '
                    invoke sys.out_push_byte
                    a0 = insn
                    a0 >>= 5
                    a0 &= 0xffff
                    invoke sys.out_hex
                end
                r0 = 1
                goto .ret
            end

            // br / blr / ret
            movi @mask, 0xfffffc1f
            tmp = insn
            tmp &= mask
            movi @tmp2, 0xd61f0000
            if tmp == tmp2 then
                addr.near @a0, t_s_br_sp
                goto .d_rbr_go
            end
            movi @tmp2, 0xd63f0000
            if tmp == tmp2 then
                addr.near @a0, t_s_blr_sp
                goto .d_rbr_go
            end
            movi @tmp2, 0xd65f0000
            if tmp == tmp2 then
                if rn == 30 then
                    addr.near @a0, t_s_ret
                    invoke sys.out_cstr
                    r0 = 1
                    goto .ret
                end
                addr.near @a0, t_s_ret_sp
            .d_rbr_go:
                invoke sys.out_cstr
                a0 = rn
                a1 = 1
                a2 = 0
                invoke out_reg
                r0 = 1
                goto .ret
            end

            // PAuth indirect branches: braaz/brabz/blraaz/blrabz & braa/brab/blraa/blrab
            movi @mask, 0xffdffbff
            tmp = insn
            tmp &= mask
            movi @tmp2, 0xd61f081f
            if tmp == tmp2 then
                tmp = insn
                tmp >>= 21
                tmp &= 1
                tmp <<= 1
                tmp2 = insn
                tmp2 >>= 10
                tmp2 &= 1
                tmp |= tmp2
                addr.near @mask, t_brz_names
                a0 = mem64[mask + tmp * 8]
                goto .d_rbr_go
            end
            movi @mask, 0xffdffbe0
            tmp = insn
            tmp &= mask
            movi @tmp2, 0xd71f0800
            if tmp == tmp2 then
                tmp = insn
                tmp >>= 21
                tmp &= 1
                tmp <<= 1
                tmp2 = insn
                tmp2 >>= 10
                tmp2 &= 1
                tmp |= tmp2
                addr.near @mask, t_bra_names
                a0 = mem64[mask + tmp * 8]
                invoke sys.out_cstr
                a0 = rn
                a1 = 1
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = rd
                a1 = 1
                a2 = 1
                invoke out_reg
                r0 = 1
                goto .ret
            end

            // B / BL
            movi @mask, 0x7c000000
            tmp = insn
            tmp &= mask
            movi @tmp2, 0x14000000
            if tmp == tmp2 then
                if sf ~= 0 then
                    addr.near @a0, t_s_bl_sp
                else
                    addr.near @a0, t_s_b_sp
                end
                invoke sys.out_cstr
                a0 = insn
                a0 &= 0x3ffffff
                a1 = 26
                invoke sign_ext
                r0 <<= 2
                tmp = mem64[stack + frame.pc_slot]
                r0 += tmp
                a0 := r0
                invoke sys.out_hex
                r0 = 1
                goto .ret
            end

            // B.cond
            movi @mask, 0xff000010
            tmp = insn
            tmp &= mask
            movi @tmp2, 0x54000000
            if tmp == tmp2 then
                addr.near @a0, t_s_bdot
                invoke sys.out_cstr
                a0 = insn
                a0 &= 15
                invoke out_cond
                a0:32 = ' '
                invoke sys.out_push_byte
                a0 = insn
                a0 >>= 5
                a0 &= 0x7ffff
                a1 = 19
                invoke sign_ext
                r0 <<= 2
                tmp = mem64[stack + frame.pc_slot]
                r0 += tmp
                a0 := r0
                invoke sys.out_hex
                r0 = 1
                goto .ret
            end

            // CBZ / CBNZ
            movi @mask, 0x7e000000
            tmp = insn
            tmp &= mask
            movi @tmp2, 0x34000000
            if tmp == tmp2 then
                tmp2 = insn
                tmp2 &= 1 << 24
                if tmp2 ~= 0 then
                    addr.near @a0, t_s_cbnz_sp
                else
                    addr.near @a0, t_s_cbz_sp
                end
                invoke sys.out_cstr
                a0 = rd
                a1 = sf
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = insn
                a0 >>= 5
                a0 &= 0x7ffff
                a1 = 19
                invoke sign_ext
                r0 <<= 2
                tmp = mem64[stack + frame.pc_slot]
                r0 += tmp
                a0 := r0
                invoke sys.out_hex
                r0 = 1
                goto .ret
            end

            // TBZ / TBNZ (reuses tmp = word & 0x7e000000)
            movi @tmp2, 0x36000000
            if tmp == tmp2 then
                tmp2 = insn
                tmp2 &= 1 << 24
                if tmp2 ~= 0 then
                    addr.near @a0, t_s_tbnz_sp
                else
                    addr.near @a0, t_s_tbz_sp
                end
                invoke sys.out_cstr
                aux = sf
                aux <<= 5
                tmp2 = insn
                tmp2 >>= 19
                tmp2 &= 31
                aux |= tmp2
                a0 = rd
                a1 = sf
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = aux
                invoke sys.out_dec
                invoke out_comma
                a0 = insn
                a0 >>= 5
                a0 &= 0x3fff
                a1 = 14
                invoke sign_ext
                r0 <<= 2
                tmp = mem64[stack + frame.pc_slot]
                r0 += tmp
                a0 := r0
                invoke sys.out_hex
                r0 = 1
                goto .ret
            end

            // ADR / ADRP
            movi @mask, 0x1f000000
            tmp = insn
            tmp &= mask
            movi @tmp2, 0x10000000
            if tmp == tmp2 then
                if sf ~= 0 then
                    addr.near @a0, t_s_adrp_sp
                else
                    addr.near @a0, t_s_adr_sp
                end
                invoke sys.out_cstr
                a0 = rd
                a1 = 1
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = insn
                a0 >>= 5
                a0 &= 0x7ffff
                a0 <<= 2
                tmp2 = insn
                tmp2 >>= 29
                tmp2 &= 3
                a0 |= tmp2
                a1 = 21
                invoke sign_ext
                tmp = mem64[stack + frame.pc_slot]
                if sf == 0 then
                    r0 += tmp
                else
                    tmp &= ~0xfff
                    r0 <<= 12
                    r0 += tmp
                end
                a0 := r0
                invoke sys.out_hex
                r0 = 1
                goto .ret
            end

            r0 = 0
        .ret:
        end
        ret
    end

align 4
// disasm_dp_imm(arg0=word) -> ret0=handled(1/0)
// Decodes Add/Sub imm, Logical imm, Move wide, Bitfield, Extract.
disasm_dp_imm:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let tmp @ abi.arg4, mask @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
        let insn @ abi.s0, rd @ abi.s1, rn @ abi.s2, sf @ abi.s3, aux @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sp0: u64, sp1: u64), align 16
            insn:32 = a0:32
            rd = insn
            rd &= 31
            rn = insn
            rn >>= 5
            rn &= 31
            sf = insn
            sf >>= 31

            // Common mask 0x1f800000 for Add/Sub imm, Logical imm, Move wide, Bitfield
            movi @mask, 0x1f800000
            tmp = insn
            tmp &= mask

            // ---- Add/Sub imm ----
            movi @t0, 0x11000000
            if tmp == t0 then
                aux = insn
                aux >>= 29
                aux &= 3                // (op<<1)|S
                t0 = insn
                t0 >>= 10
                t0 &= 0xfff             // unshifted imm12
                mem64[stack + frame.sp0] = t0
                t1 = insn
                t1 &= 1 << 22           // sh (lsl #12)
                // mov sp alias: add rd, rn, #0 (sh==0) with rd==31 or rn==31
                if aux == 0 then
                    if t0 == 0 then
                        if t1 == 0 then
                            if rd == 31 then
                                goto .asi_movsp
                            end
                            if rn == 31 then
                            .asi_movsp:
                                addr.near @a0, t_s_mov_sp
                                invoke sys.out_cstr
                                a0 = rd
                                a1 = sf
                                a2 = 1
                                invoke out_reg
                                invoke out_comma
                                a0 = rn
                                a1 = sf
                                a2 = 1
                                invoke out_reg
                                r0 = 1
                                goto .ret
                            end
                        end
                    end
                end
                // cmp/cmn if S==1 and rd==31
                t0 = aux
                t0 &= 1
                if t0 ~= 0 then
                    if rd == 31 then
                        t0 = aux
                        t0 &= 2
                        if t0 ~= 0 then
                            addr.near @a0, t_s_cmp_sp
                        else
                            addr.near @a0, t_s_cmn_sp
                        end
                        invoke sys.out_cstr
                        a0 = rn
                        a1 = sf
                        a2 = 1
                        invoke out_reg
                        invoke out_comma
                        a0 = mem64[stack + frame.sp0]
                        invoke sys.out_hex
                        t0 = insn
                        t0 &= 1 << 22
                        if t0 ~= 0 then
                            addr.near @a0, t_s_lsl_sp
                            invoke sys.out_cstr
                            a0 = 12
                            invoke sys.out_dec
                        end
                        r0 = 1
                        goto .ret
                    end
                end
                // 3-op add/adds/sub/subs
                addr.near @t0, t_as_names
                a0 = mem64[t0 + aux * 8]
                invoke sys.out_cstr
                a0 = rd
                a1 = sf
                a2 = aux
                a2 ~= 1
                a2 &= 1
                invoke out_reg
                invoke out_comma
                a0 = rn
                a1 = sf
                a2 = 1
                invoke out_reg
                invoke out_comma
                a0 = mem64[stack + frame.sp0]
                invoke sys.out_hex
                t0 = insn
                t0 &= 1 << 22
                if t0 ~= 0 then
                    addr.near @a0, t_s_lsl_sp
                    invoke sys.out_cstr
                    a0 = 12
                    invoke sys.out_dec
                end
                r0 = 1
                goto .ret
            end

            // ---- Logical immediate ----
            movi @t0, 0x12000000
            if tmp == t0 then
                a0 = insn
                a0 >>= 22
                a0 &= 1
                a1 = insn
                a1 >>= 16
                a1 &= 0x3f
                a2 = insn
                a2 >>= 10
                a2 &= 0x3f
                if sf == 0 then
                    a3 = 32
                else
                    a3 = 64
                end
                invoke a64_enc.decode_bitmask
                if r0 == 0 then
                    goto .unk
                end
                mem64[stack + frame.sp0] = r1   // val
                aux = insn
                aux >>= 29
                aux &= 3
                if aux == 1 then
                    if rn == 31 then
                        // Only alias ORR (imm) to MOV if Rd==31 (SP/WSP) OR value is NOT encodable as MOVZ/MOVN
                        if rd == 31 then
                            goto .li_mov_alias
                        end
                        a0 = mem64[stack + frame.sp0]
                        a1 = sf
                        invoke is_movwide
                        if r0 == 0 then
                        .li_mov_alias:
                            addr.near @a0, t_s_mov_sp
                            invoke sys.out_cstr
                            a0 = rd
                            a1 = sf
                            a2 = 1
                            invoke out_reg
                            invoke out_comma
                            a0 = mem64[stack + frame.sp0]
                            invoke sys.out_hex
                            r0 = 1
                            goto .ret
                        end
                    end
                elseif aux == 3 then
                    // tst alias: ands xzr/wzr, rn, #imm
                    if rd == 31 then
                        addr.near @a0, t_s_tst_sp
                        invoke sys.out_cstr
                        a0 = rn
                        a1 = sf
                        a2 = 0
                        invoke out_reg
                        invoke out_comma
                        a0 = mem64[stack + frame.sp0]
                        invoke sys.out_hex
                        r0 = 1
                        goto .ret
                    end
                end
                addr.near @t0, t_li_names
                a0 = mem64[t0 + aux * 8]
                invoke sys.out_cstr
                a0 = rd
                a1 = sf
                if aux ~= 3 then
                    a2 = 1
                else
                    a2 = 0
                end
                invoke out_reg
                invoke out_comma
                a0 = rn
                a1 = sf
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = mem64[stack + frame.sp0]
                invoke sys.out_hex
                r0 = 1
                goto .ret
            end

            // ---- Move wide (movn/movz/movk) ----
            movi @t0, 0x12800000
            if tmp == t0 then
                aux = insn
                aux >>= 29
                aux &= 3                // opc
                if aux == 1 then
                    goto .unk
                end
                t0 = insn
                t0 >>= 21
                t0 &= 3                 // hw
                if sf == 0 then
                    if t0 >=u 2 then
                        goto .unk       // 32-bit movn/movz/movk with hw>=2 is unallocated
                    end
                end
                mem64[stack + frame.sp1] = t0
                t1 = insn
                t1 >>= 5
                t1 &= 0xffff            // imm16
                // Preferred MOV alias for MOVZ (opc==2) and MOVN (opc==0)
                if aux == 2 then
                    if t1 == 0 then
                        if t0 ~= 0 then
                            goto .mw_raw
                        end
                    end
                    if t0 == 1 then
                        t1 <<= 16
                    elseif t0 == 2 then
                        t1 <<= 32
                    elseif t0 == 3 then
                        t1 <<= 48
                    end
                    goto .mw_emit_mov
                end
                if aux == 0 then
                    if t1 == 0 then
                        if t0 ~= 0 then
                            goto .mw_raw
                        end
                    end
                    if sf == 0 then
                        a3 = 0xffff
                        if t1 == a3 then
                            goto .mw_raw
                        end
                    end
                    if t0 == 1 then
                        t1 <<= 16
                    elseif t0 == 2 then
                        t1 <<= 32
                    elseif t0 == 3 then
                        t1 <<= 48
                    end
                    t1 = ~t1
                    if sf == 0 then
                        t1:32 = t1:32
                    end
                .mw_emit_mov:
                    mem64[stack + frame.sp0] = t1
                    addr.near @a0, t_s_mov_sp
                    invoke sys.out_cstr
                    a0 = rd
                    a1 = sf
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = mem64[stack + frame.sp0]
                    invoke sys.out_hex
                    r0 = 1
                    goto .ret
                end
            .mw_raw:
                addr.near @t0, t_mw_names
                a0 = mem64[t0 + aux * 8]
                invoke sys.out_cstr
                a0 = rd
                a1 = sf
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = insn
                a0 >>= 5
                a0 &= 0xffff
                invoke sys.out_hex
                t0 = mem64[stack + frame.sp1]
                if t0 ~= 0 then
                    addr.near @a0, t_s_lsl_sp
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.sp1]
                    a0 <<= 4
                    invoke sys.out_dec
                end
                r0 = 1
                goto .ret
            end

            // ---- Bitfield (sbfm/bfm/ubfm + preferred aliases) ----
            movi @t0, 0x13000000
            if tmp == t0 then
                aux = insn
                aux >>= 29
                aux &= 3                // opc: 0=sbfm, 1=bfm, 2=ubfm
                if aux == 3 then
                    goto .unk
                end
                // Architectural N == sf check
                t0 = insn
                t0 >>= 22
                t0 &= 1
                if t0 ~= sf then
                    goto .unk
                end
                t0 = insn
                t0 >>= 16
                t0 &= 0x3f              // immr
                t1 = insn
                t1 >>= 10
                t1 &= 0x3f              // imms
                if sf == 0 then
                    a2 = 32
                else
                    a2 = 64
                end
                a3 = a2
                a3 -= 1                 // max = 31 or 63
                if t0 >=s a2 then
                    goto .unk
                end
                if t1 >=s a2 then
                    goto .unk
                end
                if aux == 0 then
                    // sbfm
                    if t1 == a3 then
                        addr.near @a0, t_s_asr_op
                        goto .bf_emit_sh
                    end
                    if t0 == 0 then
                        if t1 == 7 then
                            addr.near @a0, t_s_sxtb_op
                            goto .bf_emit_extw
                        elseif t1 == 15 then
                            addr.near @a0, t_s_sxth_op
                            goto .bf_emit_extw
                        elseif t1 == 31 then
                            if sf ~= 0 then
                                addr.near @a0, t_s_sxtw_op
                                goto .bf_emit_extw
                            end
                        end
                    end
                    if t1 <s t0 then
                        addr.near @a0, t_s_sbfiz_op
                        goto .bf_emit_iz
                    end
                    addr.near @a0, t_s_sbfx_op
                    goto .bf_emit_x
                elseif aux == 2 then
                    // ubfm
                    if t1 == a3 then
                        addr.near @a0, t_s_lsr_op
                        goto .bf_emit_sh
                    end
                    tmp = t1
                    tmp += 1
                    if tmp == t0 then
                        addr.near @a0, t_s_lsl_op
                        t0 = a3
                        t0 -= t1        // shift = max - imms
                        goto .bf_emit_sh
                    end
                    if sf == 0 then
                        if t0 == 0 then
                            if t1 == 7 then
                                addr.near @a0, t_s_uxtb_op
                                goto .bf_emit_extw
                            elseif t1 == 15 then
                                addr.near @a0, t_s_uxth_op
                                goto .bf_emit_extw
                            end
                        end
                    end
                    if t1 <s t0 then
                        addr.near @a0, t_s_ubfiz_op
                        goto .bf_emit_iz
                    end
                    addr.near @a0, t_s_ubfx_op
                    goto .bf_emit_x
                end
                // opc == 1 (bfm): bfi if imms < immr, else bfxil
                if t1 >=s t0 then
                    addr.near @a0, t_s_bfxil_op
                    goto .bf_emit_x
                end
                if rn == 31 then
                    // bfc Rd, lsb, width (no Rn)
                    tmp = a2
                    tmp -= t0
                    tmp &= a3           // lsb
                    t1 += 1             // width
                    mem64[stack + frame.sp0] = tmp
                    mem64[stack + frame.sp1] = t1
                    addr.near @a0, t_s_bfc_op
                    invoke sys.out_cstr
                    a0 = rd
                    a1 = sf
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = mem64[stack + frame.sp0]
                    invoke sys.out_dec
                    invoke out_comma
                    a0 = mem64[stack + frame.sp1]
                    invoke sys.out_dec
                    r0 = 1
                    goto .ret
                end
                addr.near @a0, t_s_bfi_op
                goto .bf_emit_iz

            .bf_emit_extw:
                invoke sys.out_cstr
                a0 = rd
                a1 = sf
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = rn
                a1 = 0                  // source is always Wn
                a2 = 0
                invoke out_reg
                r0 = 1
                goto .ret

            .bf_emit_sh:
                mem64[stack + frame.sp0] = t0
                invoke sys.out_cstr
                a0 = rd
                a1 = sf
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = rn
                a1 = sf
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = mem64[stack + frame.sp0]
                invoke sys.out_dec
                r0 = 1
                goto .ret

            .bf_emit_x:
                // lsb = immr (t0), width = imms - immr + 1
                t1 -= t0
                t1 += 1
                goto .bf_emit_2imm
            .bf_emit_iz:
                // lsb = (width - immr) % width, width = imms + 1
                tmp = a2
                tmp -= t0
                t0 = tmp
                t0 &= a3                // lsb
                t1 += 1                 // width
            .bf_emit_2imm:
                mem64[stack + frame.sp0] = t0
                mem64[stack + frame.sp1] = t1
                invoke sys.out_cstr
                a0 = rd
                a1 = sf
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = rn
                a1 = sf
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = mem64[stack + frame.sp0]
                invoke sys.out_dec
                invoke out_comma
                a0 = mem64[stack + frame.sp1]
                invoke sys.out_dec
                r0 = 1
                goto .ret
            end

            // ---- Extract (extr / ror imm) ----
            movi @mask, 0x7fa00000
            tmp = insn
            tmp &= mask
            movi @t0, 0x13800000
            if tmp == t0 then
                // Architectural N == sf and o0 == 0 check
                t0 = insn
                t0 >>= 22
                t0 &= 1
                if t0 ~= sf then
                    goto .unk
                end
                aux = insn
                aux >>= 10
                aux &= 0x3f             // imms
                if sf == 0 then
                    if aux >=s 32 then
                        goto .unk
                    end
                end
                t0 = insn
                t0 >>= 16
                t0 &= 31                // rm
                mem64[stack + frame.sp0] = t0
                if rn == t0 then
                    addr.near @a0, t_s_ror_op
                    invoke sys.out_cstr
                    a0 = rd
                    a1 = sf
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = rn
                    a1 = sf
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = aux
                    invoke sys.out_dec
                else
                    addr.near @a0, t_s_extr_op
                    invoke sys.out_cstr
                    a0 = rd
                    a1 = sf
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = rn
                    a1 = sf
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = mem64[stack + frame.sp0]
                    a1 = sf
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = aux
                    invoke sys.out_dec
                end
                r0 = 1
                goto .ret
            end

            r0 = 0
            goto .ret
        .unk:
            a0 = insn
            invoke out_unknown
            r0 = 1
        .ret:
        end
        ret
    end

align 4
// disasm_dp_reg(arg0=word) -> ret0=handled(1/0)
// Decodes Logical shifted, Add/Sub shifted/extended, ADC/SBC, CSEL/aliases,
// CCMP/CCMN, RMIF, SETF, DP 2-source (incl. CRC32/PACGA), DP 1-source (incl. PAuth),
// Multiply 3-source, Widening multiply, UMULH/SMULH.
disasm_dp_reg:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let tmp @ abi.arg4, mask @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let insn @ abi.s0, rd @ abi.s1, rn @ abi.s2, sf @ abi.s3, aux @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rm_slot: u64, sp0: u64, sp1: u64), align 16
            insn:32 = a0:32
            rd = insn
            rd &= 31
            rn = insn
            rn >>= 5
            rn &= 31
            t0 = insn
            t0 >>= 16
            t0 &= 31
            mem64[stack + frame.rm_slot] = t0
            sf = insn
            sf >>= 31

            // Common mask 0x1f000000 for Logical shifted & Add/Sub shifted/extended
            movi @mask, 0x1f000000
            tmp = insn
            tmp &= mask

            // ---- Logical shifted register ----
            movi @t0, 0x0a000000
            if tmp == t0 then
                aux = insn
                aux >>= 29
                aux &= 3
                aux <<= 1
                t0 = insn
                t0 >>= 21
                t0 &= 1
                aux |= t0
                t1 = insn
                t1 >>= 10
                t1 &= 0x3f              // amt
                if sf == 0 then
                    if t1 >=u 32 then
                        goto .unk
                    end
                end
                mem64[stack + frame.sp1] = t1
                t0 = insn
                t0 >>= 22
                t0 &= 3                 // sh
                // mov reg alias: orr (idx=2), rn=31, sh=0, amt=0
                if aux == 2 then
                    if rn == 31 then
                        if t0 == 0 then
                            if t1 == 0 then
                                addr.near @a0, t_s_mov_sp
                                invoke sys.out_cstr
                                a0 = rd
                                a1 = sf
                                a2 = 0
                                invoke out_reg
                                invoke out_comma
                                a0 = mem64[stack + frame.rm_slot]
                                a1 = sf
                                a2 = 0
                                invoke out_reg
                                r0 = 1
                                goto .ret
                            end
                        end
                    end
                end
                mem64[stack + frame.sp0] = t0
                // tst alias: ands (idx==6) with Rd==31
                if aux == 6 then
                    if rd == 31 then
                        addr.near @a0, t_s_tst_sp
                        invoke sys.out_cstr
                        a0 = rn
                        a1 = sf
                        a2 = 0
                        invoke out_reg
                        invoke out_comma
                        a0 = mem64[stack + frame.rm_slot]
                        a1 = sf
                        a2 = 0
                        invoke out_reg
                        goto .lr_sh_tail
                    end
                elseif aux == 3 then
                    // mvn alias: orn (idx==3) with Rn==31
                    if rn == 31 then
                        addr.near @a0, t_s_mvn_sp
                        invoke sys.out_cstr
                        a0 = rd
                        a1 = sf
                        a2 = 0
                        invoke out_reg
                        invoke out_comma
                        a0 = mem64[stack + frame.rm_slot]
                        a1 = sf
                        a2 = 0
                        invoke out_reg
                        goto .lr_sh_tail
                    end
                end
                addr.near @t0, t_lr_names
                a0 = mem64[t0 + aux * 8]
                invoke sys.out_cstr
                a0 = rd
                a1 = sf
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = rn
                a1 = sf
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = mem64[stack + frame.rm_slot]
                a1 = sf
                a2 = 0
                invoke out_reg
            .lr_sh_tail:
                t0 = mem64[stack + frame.sp0]
                t1 = mem64[stack + frame.sp1]
                tmp = t0
                tmp |= t1
                if tmp ~= 0 then
                    invoke out_comma
                    t0 = mem64[stack + frame.sp0]
                    addr.near @t1, t_sh_names
                    a0 = mem64[t1 + t0 * 8]
                    invoke sys.out_cstr
                    a0:32 = ' '
                    invoke sys.out_push_byte
                    a0 = mem64[stack + frame.sp1]
                    invoke sys.out_dec
                end
                r0 = 1
                goto .ret
            end

            // ---- Add/Sub shifted or extended register ----
            movi @t0, 0x0b000000
            if tmp == t0 then
                aux = insn
                aux >>= 29
                aux &= 3
                t0 = insn
                t0 &= 1 << 21
                if t0 == 0 then
                    // Shifted register
                    t1 = insn
                    t1 >>= 10
                    t1 &= 0x3f          // amt
                    t0 = insn
                    t0 >>= 22
                    t0 &= 3             // sh
                    if t0 == 3 then
                        goto .unk
                    end
                    if sf == 0 then
                        if t1 >=u 32 then
                            goto .unk
                        end
                    end
                    mem64[stack + frame.sp0] = t0
                    mem64[stack + frame.sp1] = t1
                    // cmp/cmn alias: S==1 (aux & 1) and Rd==31
                    t0 = aux
                    t0 &= 1
                    if t0 ~= 0 then
                        if rd == 31 then
                            t0 = aux
                            t0 &= 2
                            if t0 ~= 0 then
                                addr.near @a0, t_s_cmp_sp
                            else
                                addr.near @a0, t_s_cmn_sp
                            end
                            invoke sys.out_cstr
                            a0 = rn
                            a1 = sf
                            a2 = 0
                            invoke out_reg
                            invoke out_comma
                            a0 = mem64[stack + frame.rm_slot]
                            a1 = sf
                            a2 = 0
                            invoke out_reg
                            goto .lr_sh_tail
                        end
                    end
                    // neg/negs alias: op==1 (aux & 2) and Rn==31
                    t0 = aux
                    t0 &= 2
                    if t0 ~= 0 then
                        if rn == 31 then
                            t0 = aux
                            t0 &= 1
                            if t0 ~= 0 then
                                addr.near @a0, t_s_negs_sp
                            else
                                addr.near @a0, t_s_neg_sp
                            end
                            invoke sys.out_cstr
                            a0 = rd
                            a1 = sf
                            a2 = 0
                            invoke out_reg
                            invoke out_comma
                            a0 = mem64[stack + frame.rm_slot]
                            a1 = sf
                            a2 = 0
                            invoke out_reg
                            goto .lr_sh_tail
                        end
                    end
                    addr.near @t0, t_as_names
                    a0 = mem64[t0 + aux * 8]
                    invoke sys.out_cstr
                    a0 = rd
                    a1 = sf
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = rn
                    a1 = sf
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = mem64[stack + frame.rm_slot]
                    a1 = sf
                    a2 = 0
                    invoke out_reg
                    goto .lr_sh_tail
                end

                // Extended register
                t0 = insn
                t0 >>= 22
                t0 &= 3
                if t0 ~= 0 then
                    goto .unk
                end
                t1 = insn
                t1 >>= 13
                t1 &= 7                 // option
                t0 = insn
                t0 >>= 10
                t0 &= 7                 // imm3
                if t0 >u 4 then
                    goto .unk
                end
                mem64[stack + frame.sp0] = t0
                mem64[stack + frame.sp1] = t1
                // cmp/cmn alias: S==1 (aux & 1) and Rd==31
                t0 = aux
                t0 &= 1
                if t0 ~= 0 then
                    if rd == 31 then
                        t0 = aux
                        t0 &= 2
                        if t0 ~= 0 then
                            addr.near @a0, t_s_cmp_sp
                        else
                            addr.near @a0, t_s_cmn_sp
                        end
                        invoke sys.out_cstr
                        a0 = rn
                        a1 = sf
                        a2 = 1
                        invoke out_reg
                        goto .ae_rm_part
                    end
                end
                addr.near @t0, t_as_names
                a0 = mem64[t0 + aux * 8]
                invoke sys.out_cstr
                a0 = rd
                a1 = sf
                a2 = aux
                a2 ~= 1
                a2 &= 1
                invoke out_reg
                invoke out_comma
                a0 = rn
                a1 = sf
                a2 = 1
                invoke out_reg
            .ae_rm_part:
                invoke out_comma
                t1 = mem64[stack + frame.sp1]
                a1 = 0
                if t1 == 3 then
                    a1 = sf
                elseif t1 == 7 then
                    a1 = sf
                end
                a0 = mem64[stack + frame.rm_slot]
                a2 = 0
                invoke out_reg
                // Preferred LSL / omitted extend when SP/WSP is involved and option == (sf ? 3 : 2)
                t1 = mem64[stack + frame.sp1]
                t0 = sf
                t0 += 2
                if t1 == t0 then
                    // Is SP/WSP involved? Rn==31, or (S==0 && Rd==31)
                    if rn == 31 then
                        goto .ae_is_sp
                    end
                    t0 = aux
                    t0 &= 1
                    if t0 == 0 then
                        if rd == 31 then
                        .ae_is_sp:
                            t0 = mem64[stack + frame.sp0]
                            if t0 ~= 0 then
                                addr.near @a0, t_s_lsl_sp
                                invoke sys.out_cstr
                                a0 = mem64[stack + frame.sp0]
                                invoke sys.out_dec
                            end
                            r0 = 1
                            goto .ret
                        end
                    end
                end
                invoke out_comma
                t1 = mem64[stack + frame.sp1]
                addr.near @t0, t_ext_names
                a0 = mem64[t0 + t1 * 8]
                invoke sys.out_cstr
                t0 = mem64[stack + frame.sp0]
                if t0 ~= 0 then
                    a0:32 = ' '
                    invoke sys.out_push_byte
                    a0 = mem64[stack + frame.sp0]
                    invoke sys.out_dec
                end
                r0 = 1
                goto .ret
            end

            // ---- ADC / SBC / NGC / NGCS ----
            movi @mask, 0x1fe0fc00
            tmp = insn
            tmp &= mask
            movi @t0, 0x1a000000
            if tmp == t0 then
                aux = insn
                aux >>= 29
                aux &= 3
                // ngc/ngcs alias: op==1 (aux & 2) and Rn==31
                t0 = aux
                t0 &= 2
                if t0 ~= 0 then
                    if rn == 31 then
                        t0 = aux
                        t0 &= 1
                        if t0 ~= 0 then
                            addr.near @a0, t_s_ngcs_sp
                        else
                            addr.near @a0, t_s_ngc_sp
                        end
                        invoke sys.out_cstr
                        a0 = rd
                        a1 = sf
                        a2 = 0
                        invoke out_reg
                        invoke out_comma
                        a0 = mem64[stack + frame.rm_slot]
                        a1 = sf
                        a2 = 0
                        invoke out_reg
                        r0 = 1
                        goto .ret
                    end
                end
                addr.near @t0, t_adc_names
                a0 = mem64[t0 + aux * 8]
                invoke sys.out_cstr
                a0 = rd
                a1 = sf
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = rn
                a1 = sf
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = mem64[stack + frame.rm_slot]
                a1 = sf
                a2 = 0
                invoke out_reg
                r0 = 1
                goto .ret
            end

            // ---- CSEL / CSINC / CSINV / CSNEG + aliases ----
            movi @mask, 0x3fe00800
            tmp = insn
            tmp &= mask
            movi @t0, 0x1a800000
            if tmp == t0 then
                aux = insn
                aux >>= 30
                aux &= 1
                aux <<= 1
                t0 = insn
                t0 >>= 10
                t0 &= 1
                aux |= t0               // 0=csel, 1=csinc, 2=csinv, 3=csneg
                t0 = insn
                t0 >>= 12
                t0 &= 15                // cond
                // Preferred aliases require aux != 0, cond < 14, and Rn == Rm
                if aux ~= 0 then
                    if t0 <u 14 then
                        t1 = mem64[stack + frame.rm_slot]
                        if rn == t1 then
                            if rn == 31 then
                                if aux ~= 3 then
                                    mem64[stack + frame.sp0] = t0
                                    if aux == 2 then
                                        addr.near @a0, t_s_csetm_sp
                                    else
                                        addr.near @a0, t_s_cset_sp
                                    end
                                    invoke sys.out_cstr
                                    a0 = rd
                                    a1 = sf
                                    a2 = 0
                                    invoke out_reg
                                    invoke out_comma
                                    a0 = mem64[stack + frame.sp0]
                                    a0 ~= 1
                                    invoke out_cond
                                    r0 = 1
                                    goto .ret
                                end
                            else
                                mem64[stack + frame.sp0] = t0
                                if aux == 1 then
                                    addr.near @a0, t_s_cinc_sp
                                elseif aux == 2 then
                                    addr.near @a0, t_s_cinv_sp
                                else
                                    addr.near @a0, t_s_cneg_sp
                                end
                                invoke sys.out_cstr
                                a0 = rd
                                a1 = sf
                                a2 = 0
                                invoke out_reg
                                invoke out_comma
                                a0 = rn
                                a1 = sf
                                a2 = 0
                                invoke out_reg
                                invoke out_comma
                                a0 = mem64[stack + frame.sp0]
                                a0 ~= 1
                                invoke out_cond
                                r0 = 1
                                goto .ret
                            end
                        end
                    end
                end
                addr.near @t0, t_csel_names
                a0 = mem64[t0 + aux * 8]
                invoke sys.out_cstr
                a0 = rd
                a1 = sf
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = rn
                a1 = sf
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = mem64[stack + frame.rm_slot]
                a1 = sf
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = insn
                a0 >>= 12
                a0 &= 15
                invoke out_cond
                r0 = 1
                goto .ret
            end

            // ---- Conditional compare (ccmn / ccmp, reg & imm) ----
            movi @mask, 0x3fe00410
            tmp = insn
            tmp &= mask
            movi @t0, 0x3a400000
            if tmp == t0 then
                t0 = insn
                t0 &= 1 << 30
                if t0 ~= 0 then
                    addr.near @a0, t_s_ccmp_op
                else
                    addr.near @a0, t_s_ccmn_op
                end
                invoke sys.out_cstr
                a0 = rn
                a1 = sf
                a2 = 0
                invoke out_reg
                invoke out_comma
                t0 = insn
                t0 &= 1 << 11
                if t0 == 0 then
                    a0 = mem64[stack + frame.rm_slot]
                    a1 = sf
                    a2 = 0
                    invoke out_reg
                else
                    a0 = mem64[stack + frame.rm_slot]
                    invoke sys.out_hex
                end
                invoke out_comma
                a0 = insn
                a0 &= 15
                invoke sys.out_hex
                invoke out_comma
                a0 = insn
                a0 >>= 12
                a0 &= 15
                invoke out_cond
                r0 = 1
                goto .ret
            end

            // ---- RMIF: (w & 0xffe07c10) == 0xba000400 ----
            movi @mask, 0xffe07c10
            tmp = insn
            tmp &= mask
            movi @t0, 0xba000400
            if tmp == t0 then
                addr.near @a0, t_s_rmif_op
                invoke sys.out_cstr
                a0 = rn
                a1 = 1
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = insn
                a0 >>= 15
                a0 &= 0x3f
                invoke sys.out_dec
                invoke out_comma
                a0 = insn
                a0 &= 15
                invoke sys.out_hex
                r0 = 1
                goto .ret
            end

            // ---- SETF8 / SETF16: (w & 0xffffbc1f) == 0x3a00080d ----
            movi @mask, 0xffffbc1f
            tmp = insn
            tmp &= mask
            movi @t0, 0x3a00080d
            if tmp == t0 then
                t0 = insn
                t0 &= 1 << 14
                if t0 ~= 0 then
                    addr.near @a0, t_s_setf16_op
                else
                    addr.near @a0, t_s_setf8_op
                end
                invoke sys.out_cstr
                a0 = rn
                a1 = 0
                a2 = 0
                invoke out_reg
                r0 = 1
                goto .ret
            end

            // ---- Data proc 2-source (udiv/sdiv/lsl/lsr/asr/ror/pacga/crc32) ----
            movi @mask, 0x7fe00000
            tmp = insn
            tmp &= mask
            movi @t0, 0x1ac00000
            if tmp == t0 then
                aux = insn
                aux >>= 10
                aux &= 0x3f
                if aux == 2 then
                    addr.near @a0, t_s_udiv_op
                    goto .dp2_go
                elseif aux == 3 then
                    addr.near @a0, t_s_sdiv_op
                    goto .dp2_go
                elseif aux == 8 then
                    addr.near @a0, t_s_lsl_op
                    goto .dp2_go
                elseif aux == 9 then
                    addr.near @a0, t_s_lsr_op
                    goto .dp2_go
                elseif aux == 10 then
                    addr.near @a0, t_s_asr_op
                    goto .dp2_go
                elseif aux == 11 then
                    addr.near @a0, t_s_ror_op
                .dp2_go:
                    invoke sys.out_cstr
                    a0 = rd
                    a1 = sf
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = rn
                    a1 = sf
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = mem64[stack + frame.rm_slot]
                    a1 = sf
                    a2 = 0
                    invoke out_reg
                    r0 = 1
                    goto .ret
                elseif aux == 12 then
                    // pacga (opcode==12, sf==1)
                    if sf == 0 then
                        goto .unk
                    end
                    addr.near @a0, t_s_pacga_op
                    invoke sys.out_cstr
                    a0 = rd
                    a1 = 1
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = rn
                    a1 = 1
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = mem64[stack + frame.rm_slot]
                    a1 = 1
                    a2 = 1
                    invoke out_reg
                    r0 = 1
                    goto .ret
                end
                // crc32[c]{b,h,w,x}: opcode 16..23
                if aux <s 16 then
                    goto .unk
                end
                if aux >s 23 then
                    goto .unk
                end
                t0 = aux
                t0 &= 3                 // sz
                if t0 == 3 then
                    t1 = 1
                else
                    t1 = 0
                end
                if t1 ~= sf then
                    goto .unk
                end
                t0 = aux
                t0 -= 16
                addr.near @t1, t_crc_names
                a0 = mem64[t1 + t0 * 8]
                invoke sys.out_cstr
                a0 = rd
                a1 = 0                  // Rd always W
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = rn
                a1 = 0                  // Rn always W
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = mem64[stack + frame.rm_slot]
                a1 = sf                 // Rm is X for crc32[c]x, W otherwise
                a2 = 0
                invoke out_reg
                r0 = 1
                goto .ret
            end

            // ---- Data proc 1-source: PAuth (0xdac1xxxx) ----
            t0 = insn
            t0 >>= 16
            t1 = 0xdac1
            if t0 == t1 then
                aux = insn
                aux >>= 10
                aux &= 0x3f             // opcode
                if aux <s 8 then
                    // 2-op PAuth (pacia..autdb): Xd, Xn|sp
                    addr.near @t0, t_pa2_names
                    a0 = mem64[t0 + aux * 8]
                    invoke sys.out_cstr
                    a0 = rd
                    a1 = 1
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = rn
                    a1 = 1
                    a2 = 1              // Rn allows SP
                    invoke out_reg
                    r0 = 1
                    goto .ret
                end
                if aux >=s 18 then
                    goto .unk
                end
                // 1-op PAuth (paciza..autdzb, xpaci, xpacd): require Rn == 31
                if rn ~= 31 then
                    goto .unk
                end
                t0 = aux
                t0 -= 8
                addr.near @t1, t_pa1_names
                a0 = mem64[t1 + t0 * 8]
                invoke sys.out_cstr
                a0 = rd
                a1 = 1
                a2 = 0
                invoke out_reg
                r0 = 1
                goto .ret
            end

            // ---- Data proc 1-source (rbit/rev16/rev/rev32/clz/cls) ----
            movi @mask, 0x7fff0000
            tmp = insn
            tmp &= mask
            movi @t0, 0x5ac00000
            if tmp == t0 then
                aux = insn
                aux >>= 10
                aux &= 0x3f
                if aux == 0 then
                    addr.near @a0, t_s_rbit_op
                elseif aux == 1 then
                    addr.near @a0, t_s_rev16_op
                elseif aux == 4 then
                    addr.near @a0, t_s_clz_op
                elseif aux == 5 then
                    addr.near @a0, t_s_cls_op
                elseif aux == 3 then
                    if sf == 0 then
                        goto .unk
                    end
                    addr.near @a0, t_s_rev_op
                elseif aux == 2 then
                    if sf ~= 0 then
                        addr.near @a0, t_s_rev32_op
                    else
                        addr.near @a0, t_s_rev_op
                    end
                else
                    goto .unk
                end
                invoke sys.out_cstr
                a0 = rd
                a1 = sf
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = rn
                a1 = sf
                a2 = 0
                invoke out_reg
                r0 = 1
                goto .ret
            end

            // ---- Multiply 3-source (mul/mneg/madd/msub) ----
            movi @mask, 0x7fe00000
            tmp = insn
            tmp &= mask
            movi @t0, 0x1b000000
            if tmp == t0 then
                aux = insn
                aux >>= 10
                aux &= 31               // ra
                t0 = insn
                t0 &= 1 << 15
                if t0 == 0 then
                    if aux == 31 then
                        addr.near @a0, t_s_mul_op
                    else
                        addr.near @a0, t_s_madd_op
                    end
                else
                    if aux == 31 then
                        addr.near @a0, t_s_mneg_op
                    else
                        addr.near @a0, t_s_msub_op
                    end
                end
                invoke sys.out_cstr
                a0 = rd
                a1 = sf
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = rn
                a1 = sf
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = mem64[stack + frame.rm_slot]
                a1 = sf
                a2 = 0
                invoke out_reg
                if aux ~= 31 then
                    invoke out_comma
                    a0 = aux
                    a1 = sf
                    a2 = 0
                    invoke out_reg
                end
                r0 = 1
                goto .ret
            end

            // ---- Widening multiply: smull/umull/smnegl/umnegl/smaddl/umaddl/smsubl/umsubl ----
            movi @mask, 0xff600000
            tmp = insn
            tmp &= mask
            movi @t0, 0x9b200000
            if tmp == t0 then
                aux = insn
                aux >>= 10
                aux &= 31               // ra
                t0 = insn
                t0 >>= 23
                t0 &= 1
                t0 <<= 1
                t1 = insn
                t1 >>= 15
                t1 &= 1
                t0 |= t1                // idx 0..3
                if aux == 31 then
                    addr.near @t1, t_mull_names
                else
                    addr.near @t1, t_maddl_names
                end
                a0 = mem64[t1 + t0 * 8]
                invoke sys.out_cstr
                a0 = rd
                a1 = 1
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = rn
                a1 = 0
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = mem64[stack + frame.rm_slot]
                a1 = 0
                a2 = 0
                invoke out_reg
                if aux ~= 31 then
                    invoke out_comma
                    a0 = aux
                    a1 = 1
                    a2 = 0
                    invoke out_reg
                end
                r0 = 1
                goto .ret
            end

            // ---- UMULH / SMULH ----
            movi @mask, 0xff60fc00
            tmp = insn
            tmp &= mask
            movi @t0, 0x9b407c00
            if tmp == t0 then
                t0 = insn
                t0 &= 1 << 23
                if t0 ~= 0 then
                    addr.near @a0, t_s_umulh_op
                else
                    addr.near @a0, t_s_smulh_op
                end
                invoke sys.out_cstr
                a0 = rd
                a1 = 1
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = rn
                a1 = 1
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = mem64[stack + frame.rm_slot]
                a1 = 1
                a2 = 0
                invoke out_reg
                r0 = 1
                goto .ret
            end

            r0 = 0
            goto .ret
        .unk:
            a0 = insn
            invoke out_unknown
            r0 = 1
        .ret:
        end
        ret
    end

align 4
// disasm_ldst(arg0=word, arg1=pc) -> ret0=handled(1/0)
// Decodes Literal LDR/PRFM, Load/Store Pair, LDAPR, Single-register Load/Store
// (incl. LDRAA/LDRAB, LSE LD<op>/ST<op>/SWP, PRFM/PRFUM), and Exclusive/Acquire/Release/CAS/CASP.
disasm_ldst:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let tmp @ abi.arg4, mask @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let insn @ abi.s0, rd @ abi.s1, rn @ abi.s2, r64 @ abi.s3, aux @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pc_slot: u64, rm_slot: u64, sp0: u64, sp1: u64), align 16
            insn:32 = a0:32
            mem64[stack + frame.pc_slot] = a1
            rd = insn
            rd &= 31
            rn = insn
            rn >>= 5
            rn &= 31
            t0 = insn
            t0 >>= 16
            t0 &= 31
            mem64[stack + frame.rm_slot] = t0

            // ---- Literal LDR / LDRSW / PRFM ----
            movi @mask, 0x3f000000
            tmp = insn
            tmp &= mask
            movi @t0, 0x18000000
            if tmp == t0 then
                aux = insn
                aux >>= 30
                if aux == 3 then
                    addr.near @a0, t_s_prfm_op
                    invoke sys.out_cstr
                    a0 = rd
                    if rd == 24 then
                        // 'ir' (24) is only named on prfm (immediate), not literal
                        invoke sys.out_hex
                    else
                        invoke out_prfop
                    end
                else
                    if aux == 2 then
                        addr.near @a0, t_s_ldrsw_op
                    else
                        addr.near @a0, t_s_ldr_op
                    end
                    invoke sys.out_cstr
                    a0 = rd
                    if aux ~= 0 then
                        a1 = 1
                    else
                        a1 = 0
                    end
                    a2 = 0
                    invoke out_reg
                end
                invoke out_comma
                a0 = insn
                a0 >>= 5
                a0 &= 0x7ffff
                a1 = 19
                invoke sign_ext
                r0 <<= 2
                t0 = mem64[stack + frame.pc_slot]
                r0 += t0
                a0 := r0
                invoke sys.out_hex
                r0 = 1
                goto .ret
            end

            // Common mask 0x3e000000 for Load/Store Pair & Single-register Load/Store
            movi @mask, 0x3e000000
            tmp = insn
            tmp &= mask

            // ---- Load/Store Pair ----
            movi @t0, 0x28000000
            if tmp == t0 then
                aux = insn
                aux >>= 30              // opc
                t1 = insn
                t1 >>= 23
                t1 &= 3                 // mode
                mem64[stack + frame.sp1] = t1
                t0 = insn
                t0 &= 1 << 22           // is_load (nonzero if load)
                if aux == 3 then
                    goto .unk
                end
                if aux == 1 then
                    if t0 == 0 then
                        goto .unk
                    end
                    if t1 == 0 then
                        goto .unk
                    end
                    addr.near @a0, t_s_ldpsw_op
                elseif t1 == 0 then
                    if t0 ~= 0 then
                        addr.near @a0, t_s_ldnp_op
                    else
                        addr.near @a0, t_s_stnp_op
                    end
                else
                    if t0 ~= 0 then
                        addr.near @a0, t_s_ldp_op
                    else
                        addr.near @a0, t_s_stp_op
                    end
                end
                // Reject architecturally unpredictable load-pair (Rt == Rt2) and writeback (Rt/Rt2 == Rn && Rn != 31)
                a3 = insn
                a3 >>= 10
                a3 &= 31                // Rt2
                if t0 ~= 0 then
                    if a3 == rd then
                        goto .unk
                    end
                end
                if t1 == 1 then
                    goto .pr_wb_rn
                end
                if t1 == 3 then
                .pr_wb_rn:
                    if rn ~= 31 then
                        if rd == rn then
                            goto .unk
                        end
                        if a3 == rn then
                            goto .unk
                        end
                    end
                end
                invoke sys.out_cstr
                if aux ~= 0 then
                    r64 = 1
                else
                    r64 = 0
                end
                a0 = rd
                a1 = r64
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = insn
                a0 >>= 10
                a0 &= 31
                a1 = r64
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0:32 = '['
                invoke sys.out_push_byte
                a0 = rn
                a1 = 1
                a2 = 1
                invoke out_reg
                a0 = insn
                a0 >>= 15
                a0 &= 0x7f
                a1 = 7
                invoke sign_ext
                if aux == 2 then
                    r0 <<= 3
                else
                    r0 <<= 2
                end
                aux = r0                // signed offset
                t1 = mem64[stack + frame.sp1]
                if t1 == 1 then
                    a0:32 = ']'
                    invoke sys.out_push_byte
                    invoke out_comma
                    a0 = aux
                    invoke sys.out_dec
                else
                    if aux ~= 0 then
                        invoke out_comma
                        a0 = aux
                        invoke sys.out_dec
                    elseif t1 == 3 then
                        // pre-index always prints ", 0"
                        invoke out_comma
                        a0 = aux
                        invoke sys.out_dec
                    end
                    a0:32 = ']'
                    invoke sys.out_push_byte
                    t1 = mem64[stack + frame.sp1]
                    if t1 == 3 then
                        a0:32 = '!'
                        invoke sys.out_push_byte
                    end
                end
                r0 = 1
                goto .ret
            end

            // ---- LDAPR / LDAPRB / LDAPRH: (w & 0x3ffffc00) == 0x38bfc000 ----
            movi @mask, 0x3ffffc00
            t0 = insn
            t0 &= mask
            movi @t1, 0x38bfc000
            if t0 == t1 then
                aux = insn
                aux >>= 30
                if aux == 3 then
                    r64 = 1
                else
                    r64 = 0
                end
                addr.near @a0, t_s_ldapr_base
                invoke sys.out_cstr
                if aux == 0 then
                    a0:32 = 'b'
                    invoke sys.out_push_byte
                elseif aux == 1 then
                    a0:32 = 'h'
                    invoke sys.out_push_byte
                end
                a0:32 = ' '
                invoke sys.out_push_byte
                a0 = rd
                a1 = r64
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0:32 = '['
                invoke sys.out_push_byte
                a0 = rn
                a1 = 1
                a2 = 1
                invoke out_reg
                a0:32 = ']'
                invoke sys.out_push_byte
                r0 = 1
                goto .ret
            end

            // ---- Single-register Load/Store (+ LDRAA/LDRAB + LSE LD<op>/ST<op>/SWP) ----
            movi @t0, 0x38000000
            if tmp == t0 then
                // Check LDRAA / LDRAB: (w & 0xff200400) == 0xf8200400
                movi @mask, 0xff200400
                t0 = insn
                t0 &= mask
                movi @t1, 0xf8200400
                if t0 == t1 then
                    t0 = insn
                    t0 &= 1 << 23
                    if t0 ~= 0 then
                        addr.near @a0, t_s_ldrab_op
                    else
                        addr.near @a0, t_s_ldraa_op
                    end
                    invoke sys.out_cstr
                    a0 = rd
                    a1 = 1
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0:32 = '['
                    invoke sys.out_push_byte
                    a0 = rn
                    a1 = 1
                    a2 = 1
                    invoke out_reg
                    // simm10 = SignExtend(S:imm9, 10) * 8
                    a0 = insn
                    a0 >>= 22
                    a0 &= 1
                    a0 <<= 9
                    t0 = insn
                    t0 >>= 12
                    t0 &= 0x1ff
                    a0 |= t0
                    a1 = 10
                    invoke sign_ext
                    r0 <<= 3
                    aux = r0
                    if aux ~= 0 then
                        invoke out_comma
                        a0 = aux
                        invoke sys.out_dec
                    else
                        t0 = insn
                        t0 &= 1 << 11
                        if t0 ~= 0 then
                            invoke out_comma
                            a0 = aux
                            invoke sys.out_dec
                        end
                    end
                    a0:32 = ']'
                    invoke sys.out_push_byte
                    t0 = insn
                    t0 &= 1 << 11
                    if t0 ~= 0 then
                        a0:32 = '!'
                        invoke sys.out_push_byte
                    end
                    r0 = 1
                    goto .ret
                end

                // LSE LD<op> / ST<op> / SWP: (w & 0x3b200c00) == 0x38200000
                movi @mask, 0x3b200c00
                t0 = insn
                t0 &= mask
                movi @t1, 0x38200000
                if t0 == t1 then
                    aux = insn
                    aux >>= 30          // size 0..3
                    if aux == 3 then
                        r64 = 1
                    else
                        r64 = 0
                    end
                    t0 = insn
                    t0 &= 1 << 23       // A
                    mem64[stack + frame.sp0] = t0
                    t1 = insn
                    t1 &= 1 << 22       // R
                    mem64[stack + frame.sp1] = t1
                    a3 = insn
                    a3 >>= 12
                    a3 &= 7             // opc
                    tmp = insn
                    tmp &= 1 << 15
                    if tmp ~= 0 then
                        // SWP
                        if a3 ~= 0 then
                            goto .unk   // swp requires bits 14:12 == 0
                        end
                        addr.near @a0, t_s_swp_base
                        invoke sys.out_cstr
                        goto .d_lse_ld_suf
                    end
                    // Preferred ST<op> alias: A==0 && Rt==31
                    if t0 == 0 then
                        if rd == 31 then
                            addr.near @t1, t_stop_names
                            a0 = mem64[t1 + a3 * 8]
                            invoke sys.out_cstr
                            t1 = mem64[stack + frame.sp1]
                            if t1 ~= 0 then
                                a0:32 = 'l'
                                invoke sys.out_push_byte
                            end
                            if aux == 0 then
                                a0:32 = 'b'
                                invoke sys.out_push_byte
                            elseif aux == 1 then
                                a0:32 = 'h'
                                invoke sys.out_push_byte
                            end
                            a0:32 = ' '
                            invoke sys.out_push_byte
                            a0 = mem64[stack + frame.rm_slot]
                            a1 = r64
                            a2 = 0
                            invoke out_reg
                            invoke out_comma
                            a0:32 = '['
                            invoke sys.out_push_byte
                            a0 = rn
                            a1 = 1
                            a2 = 1
                            invoke out_reg
                            a0:32 = ']'
                            invoke sys.out_push_byte
                            r0 = 1
                            goto .ret
                        end
                    end
                    addr.near @t1, t_ldop_names
                    a0 = mem64[t1 + a3 * 8]
                    invoke sys.out_cstr
                .d_lse_ld_suf:
                    t0 = mem64[stack + frame.sp0]
                    if t0 ~= 0 then
                        a0:32 = 'a'
                        invoke sys.out_push_byte
                    end
                    t1 = mem64[stack + frame.sp1]
                    if t1 ~= 0 then
                        a0:32 = 'l'
                        invoke sys.out_push_byte
                    end
                    if aux == 0 then
                        a0:32 = 'b'
                        invoke sys.out_push_byte
                    elseif aux == 1 then
                        a0:32 = 'h'
                        invoke sys.out_push_byte
                    end
                    a0:32 = ' '
                    invoke sys.out_push_byte
                    a0 = mem64[stack + frame.rm_slot]
                    a1 = r64
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = rd
                    a1 = r64
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0:32 = '['
                    invoke sys.out_push_byte
                    a0 = rn
                    a1 = 1
                    a2 = 1
                    invoke out_reg
                    a0:32 = ']'
                    invoke sys.out_push_byte
                    r0 = 1
                    goto .ret
                end

                // Standard single-register Load/Store (+ PRFM / PRFUM)
                aux = insn
                aux >>= 30              // sz
                t1 = insn
                t1 >>= 22
                t1 &= 3                 // opc
                r64 = 0
                if aux == 0 then
                    if t1 == 0 then
                        addr.near @a0, t_s_strb_op
                    elseif t1 == 1 then
                        addr.near @a0, t_s_ldrb_op
                    else
                        addr.near @a0, t_s_ldrsb_op
                        if t1 == 2 then
                            r64 = 1
                        end
                    end
                elseif aux == 1 then
                    if t1 == 0 then
                        addr.near @a0, t_s_strh_op
                    elseif t1 == 1 then
                        addr.near @a0, t_s_ldrh_op
                    else
                        addr.near @a0, t_s_ldrsh_op
                        if t1 == 2 then
                            r64 = 1
                        end
                    end
                elseif aux == 2 then
                    if t1 == 0 then
                        addr.near @a0, t_s_str_op
                    elseif t1 == 1 then
                        addr.near @a0, t_s_ldr_op
                    elseif t1 == 2 then
                        r64 = 1
                        addr.near @a0, t_s_ldrsw_op
                    else
                        goto .unk
                    end
                else
                    // aux == 3
                    r64 = 1
                    if t1 == 0 then
                        addr.near @a0, t_s_str_op
                    elseif t1 == 1 then
                        addr.near @a0, t_s_ldr_op
                    elseif t1 == 2 then
                        // PRFM / PRFUM (size=3, opc=2)
                        t0 = insn
                        t0 &= 1 << 24
                        if t0 ~= 0 then
                            // PRFM unsigned offset
                            addr.near @a0, t_s_prfm_op
                            invoke sys.out_cstr
                            a0 = rd
                            invoke out_prfop
                            invoke out_comma
                            a0:32 = '['
                            invoke sys.out_push_byte
                            a0 = rn
                            a1 = 1
                            a2 = 1
                            invoke out_reg
                            t0 = insn
                            t0 >>= 10
                            t0 &= 0xfff
                            t0 <<= 3
                            if t0 ~= 0 then
                                mem64[stack + frame.sp0] = t0
                                invoke out_comma
                                a0 = mem64[stack + frame.sp0]
                                invoke sys.out_hex
                            end
                            a0:32 = ']'
                            invoke sys.out_push_byte
                            r0 = 1
                            goto .ret
                        end
                        // PRFUM: bit21==0 && bits[11:10]==00
                        movi @mask, 0x00200c00
                        t0 = insn
                        t0 &= mask
                        if t0 == 0 then
                            addr.near @a0, t_s_prfum_op
                            invoke sys.out_cstr
                            a0 = rd
                            if rd == 24 then
                                invoke sys.out_hex
                            else
                                invoke out_prfop
                            end
                            invoke out_comma
                            a0:32 = '['
                            invoke sys.out_push_byte
                            a0 = rn
                            a1 = 1
                            a2 = 1
                            invoke out_reg
                            a0 = insn
                            a0 >>= 12
                            a0 &= 0x1ff
                            a1 = 9
                            invoke sign_ext
                            if r0 ~= 0 then
                                mem64[stack + frame.sp0] = r0
                                invoke out_comma
                                a0 = mem64[stack + frame.sp0]
                                invoke sys.out_dec
                            end
                            a0:32 = ']'
                            invoke sys.out_push_byte
                            r0 = 1
                            goto .ret
                        end
                        // PRFM reg offset
                        movi @t1, 0x00200800
                        if t0 ~= t1 then
                            goto .unk
                        end
                        t1 = insn
                        t1 >>= 13
                        t1 &= 7         // option
                        t0 = t1
                        t0 &= 3
                        if t0 <u 2 then
                            goto .unk
                        end
                        mem64[stack + frame.sp1] = t1
                        addr.near @a0, t_s_prfm_op
                        invoke sys.out_cstr
                        a0 = rd
                        invoke out_prfop
                        invoke out_comma
                        a0:32 = '['
                        invoke sys.out_push_byte
                        a0 = rn
                        a1 = 1
                        a2 = 1
                        invoke out_reg
                        invoke out_comma
                        goto .lr_reg_idx
                    else
                        goto .unk
                    end
                end

                // Mnemonic ptr is in a0; check addressing mode
                t0 = insn
                t0 &= 1 << 24
                if t0 ~= 0 then
                    // Unsigned offset
                    invoke sys.out_cstr
                    a0 = rd
                    a1 = r64
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0:32 = '['
                    invoke sys.out_push_byte
                    a0 = rn
                    a1 = 1
                    a2 = 1
                    invoke out_reg
                    t0 = insn
                    t0 >>= 10
                    t0 &= 0xfff
                    if aux == 1 then
                        t0 <<= 1
                    elseif aux == 2 then
                        t0 <<= 2
                    elseif aux == 3 then
                        t0 <<= 3
                    end
                    if t0 ~= 0 then
                        mem64[stack + frame.sp0] = t0
                        invoke out_comma
                        a0 = mem64[stack + frame.sp0]
                        invoke sys.out_hex
                    end
                    a0:32 = ']'
                    invoke sys.out_push_byte
                    r0 = 1
                    goto .ret
                end

                // Reg offset?
                movi @mask, 0x00200c00
                t0 = insn
                t0 &= mask
                movi @t1, 0x00200800
                if t0 == t1 then
                    // ARMv8 register-offset option ([15:13]) must be 010(uxtw), 011(lsl), 110(sxtw), or 111(sxtx)
                    t1 = insn
                    t1 >>= 13
                    t1 &= 7
                    t0 = t1
                    t0 &= 3
                    if t0 <u 2 then
                        goto .unk
                    end
                    mem64[stack + frame.sp1] = t1
                    invoke sys.out_cstr
                    a0 = rd
                    a1 = r64
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0:32 = '['
                    invoke sys.out_push_byte
                    a0 = rn
                    a1 = 1
                    a2 = 1
                    invoke out_reg
                    invoke out_comma
                .lr_reg_idx:
                    t1 = mem64[stack + frame.sp1]
                    a1 = 0
                    if t1 == 3 then
                        a1 = 1
                    elseif t1 == 7 then
                        a1 = 1
                    end
                    a0 = mem64[stack + frame.rm_slot]
                    a2 = 0
                    invoke out_reg
                    t0 = insn
                    t0 &= 1 << 12       // S
                    t1 = mem64[stack + frame.sp1]
                    if t1 == 3 then
                        if t0 ~= 0 then
                            addr.near @a0, t_s_lsl_sp
                            invoke sys.out_cstr
                            a0 = aux
                            invoke sys.out_dec
                        end
                    else
                        mem64[stack + frame.sp0] = t0
                        invoke out_comma
                        t1 = mem64[stack + frame.sp1]
                        addr.near @t0, t_ext_names
                        a0 = mem64[t0 + t1 * 8]
                        invoke sys.out_cstr
                        t0 = mem64[stack + frame.sp0]
                        if t0 ~= 0 then
                            a0:32 = ' '
                            invoke sys.out_push_byte
                            a0 = aux
                            invoke sys.out_dec
                        end
                    end
                    a0:32 = ']'
                    invoke sys.out_push_byte
                    r0 = 1
                    goto .ret
                end

                // Unscaled (0) / post (1) / unprivileged ldtr/sttr (2) / pre (3)
                t0 = insn
                t0 &= 1 << 21
                if t0 ~= 0 then
                    goto .unk
                end
                t1 = insn
                t1 >>= 10
                t1 &= 3                 // mode
                mem64[stack + frame.sp1] = t1
                if t1 == 0 then
                    // Unscaled: emit m[0], m[1], "ur", m[3..]
                    mem64[stack + frame.sp0] = a0
                    a0 = mem8[a0]
                    invoke sys.out_push_byte
                    t0 = mem64[stack + frame.sp0]
                    a0 = mem8[t0 + 1]
                    invoke sys.out_push_byte
                    a0:32 = 'u'
                    invoke sys.out_push_byte
                    a0:32 = 'r'
                    invoke sys.out_push_byte
                    a0 = mem64[stack + frame.sp0]
                    a0 += 3
                elseif t1 == 2 then
                    // Unprivileged: emit m[0], m[1], "tr", m[3..]
                    mem64[stack + frame.sp0] = a0
                    a0 = mem8[a0]
                    invoke sys.out_push_byte
                    t0 = mem64[stack + frame.sp0]
                    a0 = mem8[t0 + 1]
                    invoke sys.out_push_byte
                    a0:32 = 't'
                    invoke sys.out_push_byte
                    a0:32 = 'r'
                    invoke sys.out_push_byte
                    a0 = mem64[stack + frame.sp0]
                    a0 += 3
                end
                invoke sys.out_cstr
                a0 = rd
                a1 = r64
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0:32 = '['
                invoke sys.out_push_byte
                a0 = rn
                a1 = 1
                a2 = 1
                invoke out_reg
                a0 = insn
                a0 >>= 12
                a0 &= 0x1ff
                a1 = 9
                invoke sign_ext
                aux = r0
                t1 = mem64[stack + frame.sp1]
                if t1 == 1 then
                    a0:32 = ']'
                    invoke sys.out_push_byte
                    invoke out_comma
                    a0 = aux
                    invoke sys.out_dec
                else
                    if aux ~= 0 then
                        invoke out_comma
                        a0 = aux
                        invoke sys.out_dec
                    elseif t1 == 3 then
                        invoke out_comma
                        a0 = aux
                        invoke sys.out_dec
                    end
                    a0:32 = ']'
                    invoke sys.out_push_byte
                    t1 = mem64[stack + frame.sp1]
                    if t1 == 3 then
                        a0:32 = '!'
                        invoke sys.out_push_byte
                    end
                end
                r0 = 1
                goto .ret
            end

            // ---- Exclusive / Load-Acquire / Store-Release / CAS / CASP / LDXP / STXP ----
            movi @mask, 0x3f000000
            tmp = insn
            tmp &= mask
            movi @t0, 0x08000000
            if tmp == t0 then
                aux = insn
                aux >>= 30              // size: 0=b, 1=h, 2=w, 3=x
                if aux == 3 then
                    r64 = 1
                else
                    r64 = 0
                end
                a3 = insn
                a3 &= 1 << 23           // o2
                t0 = insn
                t0 &= 1 << 22           // L
                mem64[stack + frame.sp0] = t0
                t1 = insn
                t1 &= 1 << 15           // o0
                mem64[stack + frame.sp1] = t1
                tmp = insn
                tmp &= 1 << 21          // o1
                if tmp == 0 then
                    // Single-register exclusive/acquire/release requires Rt2 ([14:10]) == 31
                    mask = insn
                    mask >>= 10
                    mask &= 31
                    if mask ~= 31 then
                        goto .unk
                    end
                    if a3 ~= 0 then
                        // ldar/stlr require o0 == 1 and Rs == 31
                        if t1 == 0 then
                            goto .unk
                        end
                        mask = mem64[stack + frame.rm_slot]
                        if mask ~= 31 then
                            goto .unk
                        end
                        if t0 ~= 0 then
                            addr.near @a0, t_s_ldar_base
                        else
                            addr.near @a0, t_s_stlr_base
                        end
                        invoke sys.out_cstr
                        goto .ex_suf_1r
                    end
                    if t0 ~= 0 then
                        // ldxr/ldaxr require Rs == 31
                        mask = mem64[stack + frame.rm_slot]
                        if mask ~= 31 then
                            goto .unk
                        end
                        if t1 ~= 0 then
                            addr.near @a0, t_s_ldaxr_base
                        else
                            addr.near @a0, t_s_ldxr_base
                        end
                        invoke sys.out_cstr
                    .ex_suf_1r:
                        if aux == 0 then
                            a0:32 = 'b'
                            invoke sys.out_push_byte
                        elseif aux == 1 then
                            a0:32 = 'h'
                            invoke sys.out_push_byte
                        end
                        a0:32 = ' '
                        invoke sys.out_push_byte
                        a0 = rd
                        a1 = r64
                        a2 = 0
                        invoke out_reg
                        invoke out_comma
                        a0:32 = '['
                        invoke sys.out_push_byte
                        a0 = rn
                        a1 = 1
                        a2 = 1
                        invoke out_reg
                        a0:32 = ']'
                        invoke sys.out_push_byte
                        r0 = 1
                        goto .ret
                    end
                    // stxr / stlxr
                    if t1 ~= 0 then
                        addr.near @a0, t_s_stlxr_base
                    else
                        addr.near @a0, t_s_stxr_base
                    end
                    invoke sys.out_cstr
                    if aux == 0 then
                        a0:32 = 'b'
                        invoke sys.out_push_byte
                    elseif aux == 1 then
                        a0:32 = 'h'
                        invoke sys.out_push_byte
                    end
                    a0:32 = ' '
                    invoke sys.out_push_byte
                    a0 = mem64[stack + frame.rm_slot]
                    a1 = 0
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = rd
                    a1 = r64
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0:32 = '['
                    invoke sys.out_push_byte
                    a0 = rn
                    a1 = 1
                    a2 = 1
                    invoke out_reg
                    a0:32 = ']'
                    invoke sys.out_push_byte
                    r0 = 1
                    goto .ret
                end

                // o1 == 1: CAS (o2!=0), CASP (o2==0 && size<2), or LDXP/STXP (o2==0 && size>=2)
                if a3 ~= 0 then
                    // CAS[A][L][B|H] Rs, Rt, [Rn]: Rt2([14:10]) must be 31
                    mask = insn
                    mask >>= 10
                    mask &= 31
                    if mask ~= 31 then
                        goto .unk
                    end
                    addr.near @a0, t_s_cas_base
                    invoke sys.out_cstr
                    t0 = mem64[stack + frame.sp0]
                    if t0 ~= 0 then
                        a0:32 = 'a'
                        invoke sys.out_push_byte
                    end
                    t1 = mem64[stack + frame.sp1]
                    if t1 ~= 0 then
                        a0:32 = 'l'
                        invoke sys.out_push_byte
                    end
                    if aux == 0 then
                        a0:32 = 'b'
                        invoke sys.out_push_byte
                    elseif aux == 1 then
                        a0:32 = 'h'
                        invoke sys.out_push_byte
                    end
                    a0:32 = ' '
                    invoke sys.out_push_byte
                    a0 = mem64[stack + frame.rm_slot]
                    a1 = r64
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = rd
                    a1 = r64
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0:32 = '['
                    invoke sys.out_push_byte
                    a0 = rn
                    a1 = 1
                    a2 = 1
                    invoke out_reg
                    a0:32 = ']'
                    invoke sys.out_push_byte
                    r0 = 1
                    goto .ret
                end

                if aux <s 2 then
                    // CASP[A][L] Rs, Rs+1, Rt, Rt+1, [Rn]: Rt2==31, Rs even, Rt even
                    mask = insn
                    mask >>= 10
                    mask &= 31
                    if mask ~= 31 then
                        goto .unk
                    end
                    mask = mem64[stack + frame.rm_slot]
                    mask &= 1
                    if mask ~= 0 then
                        goto .unk
                    end
                    mask = rd
                    mask &= 1
                    if mask ~= 0 then
                        goto .unk
                    end
                    if aux == 1 then
                        r64 = 1
                    else
                        r64 = 0
                    end
                    addr.near @a0, t_s_casp_base
                    invoke sys.out_cstr
                    t0 = mem64[stack + frame.sp0]
                    if t0 ~= 0 then
                        a0:32 = 'a'
                        invoke sys.out_push_byte
                    end
                    t1 = mem64[stack + frame.sp1]
                    if t1 ~= 0 then
                        a0:32 = 'l'
                        invoke sys.out_push_byte
                    end
                    a0:32 = ' '
                    invoke sys.out_push_byte
                    a0 = mem64[stack + frame.rm_slot]
                    a1 = r64
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = mem64[stack + frame.rm_slot]
                    a0 += 1
                    a1 = r64
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = rd
                    a1 = r64
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = rd
                    a0 += 1
                    a1 = r64
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0:32 = '['
                    invoke sys.out_push_byte
                    a0 = rn
                    a1 = 1
                    a2 = 1
                    invoke out_reg
                    a0:32 = ']'
                    invoke sys.out_push_byte
                    r0 = 1
                    goto .ret
                end

                // LDXP / STXP
                aux = insn
                aux >>= 10
                aux &= 31               // Rt2
                if t0 ~= 0 then
                    // ldxp / ldaxp require Rs == 31
                    mask = mem64[stack + frame.rm_slot]
                    if mask ~= 31 then
                        goto .unk
                    end
                    if t1 ~= 0 then
                        addr.near @a0, t_s_ldaxp_op
                    else
                        addr.near @a0, t_s_ldxp_op
                    end
                    invoke sys.out_cstr
                    a0 = rd
                    a1 = r64
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0 = aux
                    a1 = r64
                    a2 = 0
                    invoke out_reg
                    invoke out_comma
                    a0:32 = '['
                    invoke sys.out_push_byte
                    a0 = rn
                    a1 = 1
                    a2 = 1
                    invoke out_reg
                    a0:32 = ']'
                    invoke sys.out_push_byte
                    r0 = 1
                    goto .ret
                end
                // stxp / stlxp
                if t1 ~= 0 then
                    addr.near @a0, t_s_stlxp_op
                else
                    addr.near @a0, t_s_stxp_op
                end
                invoke sys.out_cstr
                a0 = mem64[stack + frame.rm_slot]
                a1 = 0
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = rd
                a1 = r64
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0 = aux
                a1 = r64
                a2 = 0
                invoke out_reg
                invoke out_comma
                a0:32 = '['
                invoke sys.out_push_byte
                a0 = rn
                a1 = 1
                a2 = 1
                invoke out_reg
                a0:32 = ']'
                invoke sys.out_push_byte
                r0 = 1
                goto .ret
            end

            r0 = 0
            goto .ret
        .unk:
            a0 = insn
            invoke out_unknown
            r0 = 1
        .ret:
        end
        ret
    end

align 4
// disasm_one(arg0=word, arg1=pc) — appends decoded instruction text to ST_OUT_BUF
disasm_one:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let insn @ abi.s0, pc_val @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            insn:32 = a0:32
            pc_val = a1
            a0 = insn
            a1 = pc_val
            invoke disasm_sys_br
            if r0 == 0 then
                a0 = insn
                invoke disasm_dp_imm
                if r0 == 0 then
                    a0 = insn
                    invoke disasm_dp_reg
                    if r0 == 0 then
                        a0:32 = insn:32
                        a1 = pc_val
                        invoke a64_simd.disasm_fp_simd
                        if r0 == 0 then
                            a0 = insn
                            a1 = pc_val
                            invoke disasm_ldst
                            if r0 == 0 then
                                a0 = insn
                                invoke out_unknown
                            end
                        end
                    end
                end
            end
        end
        ret
    end

align 4
// out_sysreg(arg0=enc15, arg1=is_msr)
out_sysreg:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let tmp @ abi.arg3, tmp2 @ abi.arg4
        let enc @ abi.s0, aux @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            enc = a0
            enc &= 0x7fff
            aux = a1
            // Special case: 0x1828 is dbgdtrrx_el0 (mrs) / dbgdtrtx_el0 (msr)
            tmp = 0x1828
            if enc == tmp then
                if aux ~= 0 then
                    addr.near @a0, .s_dtrtx
                else
                    addr.near @a0, .s_dtrrx
                end
                invoke sys.out_cstr
                goto .ret
            end

            addr.near @aux, a64_enc.a64_sys_tbl
            a1 = mem64[aux]
            while a1 ~= 0 do
                a2 = mem64[aux + 8]
                if a2 == enc then
                    a0 = a1
                    invoke sys.out_cstr
                    goto .ret
                end
                aux += 16
                a1 = mem64[aux]
            end

            // Indexed debug regs: op0=2, op1=0, crn=0, op2 in 4..7 -> enc15 in 0x0004..0x007f with bit2=1
            tmp = enc
            tmp &= 0x7f80
            if tmp == 0 then
                tmp = enc
                tmp &= 4
                if tmp ~= 0 then
                    tmp = enc
                    tmp &= 3
                    addr.near @tmp2, .dbg_names
                    a0 = mem64[tmp2 + tmp * 8]
                    invoke sys.out_cstr
                    a0 = enc
                    a0 >>= 3
                    a0 &= 15
                    invoke sys.out_dec
                    addr.near @a0, .s_el1
                    invoke sys.out_cstr
                    goto .ret
                end
                goto .raw
            end

            // Indexed PMU regs: pmevcntr0..30 (0x5f40..0x5f5e), pmevtyper0..30 (0x5f60..0x5f7e)
            tmp = 0x5f40
            if enc >=s tmp then
                tmp2 = 0x5f5e
                if enc <=s tmp2 then
                    aux = enc
                    aux -= tmp
                    addr.near @a0, .s_pmevcntr
                    invoke sys.out_cstr
                    a0 = aux
                    invoke sys.out_dec
                    addr.near @a0, .s_el0
                    invoke sys.out_cstr
                    goto .ret
                end
                tmp = 0x5f60
                if enc >=s tmp then
                    tmp2 = 0x5f7e
                    if enc <=s tmp2 then
                        aux = enc
                        aux -= tmp
                        addr.near @a0, .s_pmevtyper
                        invoke sys.out_cstr
                        a0 = aux
                        invoke sys.out_dec
                        addr.near @a0, .s_el0
                        invoke sys.out_cstr
                        goto .ret
                    end
                end
            end

        .raw:
            // Generic s<op0>_<op1>_c<crn>_c<crm>_<op2>
            a0:32 = 's'
            invoke sys.out_push_byte
            a0 = enc
            a0 >>= 14
            a0 &= 1
            a0 += 2
            invoke sys.out_dec
            a0:32 = '_'
            invoke sys.out_push_byte
            a0 = enc
            a0 >>= 11
            a0 &= 7
            invoke sys.out_dec
            addr.near @a0, .s_uc
            invoke sys.out_cstr
            a0 = enc
            a0 >>= 7
            a0 &= 15
            invoke sys.out_dec
            addr.near @a0, .s_uc
            invoke sys.out_cstr
            a0 = enc
            a0 >>= 3
            a0 &= 15
            invoke sys.out_dec
            a0:32 = '_'
            invoke sys.out_push_byte
            a0 = enc
            a0 &= 7
            invoke sys.out_dec
        .ret:
        end
        ret
    end

.s_dtrrx:     byte "dbgdtrrx_el0", 0
.s_dtrtx:     byte "dbgdtrtx_el0", 0
.s_dbgbvr:    byte "dbgbvr", 0
.s_dbgbcr:    byte "dbgbcr", 0
.s_dbgwvr:    byte "dbgwvr", 0
.s_dbgwcr:    byte "dbgwcr", 0
.s_pmevcntr:  byte "pmevcntr", 0
.s_pmevtyper: byte "pmevtyper", 0
.s_el1:       byte "_el1", 0
.s_el0:       byte "_el0", 0
.s_uc:        byte "_c", 0
align 8
.dbg_names:
    qword .s_dbgbvr, .s_dbgbcr, .s_dbgwvr, .s_dbgwcr

align 4
// is_movwide(arg0=val, arg1=sf) -> ret0=1 if val is encodable as a single MOVZ or MOVN
is_movwide:
    do
        let val @ abi.arg0, sf @ abi.arg1, tmp @ abi.arg2, tmp2 @ abi.arg3
        let res @ abi.ret0
        if sf == 0 then
            val:32 = val:32
            tmp = val
            tmp >>= 16
            if tmp == 0 then
                res = 1
                ret
            end
            tmp = val
            tmp &= 0xffff
            if tmp == 0 then
                res = 1
                ret
            end
            val:32 = ~val:32
            tmp = val
            tmp >>= 16
            if tmp == 0 then
                res = 1
                ret
            end
            tmp = val
            tmp &= 0xffff
            if tmp == 0 then
                res = 1
                ret
            end
            res = 0
            ret
        end
        // 64-bit: check val (pass 0) and ~val (pass 1) across 4 16-bit lanes
        tmp2 = 2
        repeat
            tmp = val
            tmp >>= 16
            if tmp == 0 then
                res = 1
                ret
            end
            tmp = val
            tmp &= 0xffff
            if tmp == 0 then
                tmp = val
                tmp >>= 32
                if tmp == 0 then
                    res = 1
                    ret
                end
            end
            if val:32 == 0 then
                tmp = val
                tmp >>= 48
                if tmp == 0 then
                    res = 1
                    ret
                end
            end
            tmp = val
            tmp <<= 16
            if tmp == 0 then
                res = 1
                ret
            end
            val = ~val
            tmp2 -= 1
        until tmp2 == 0
        res = 0
        ret
    end

align 4
// out_prfop(arg0=op 0..31)
out_prfop:
    do
        let a0 @ abi.arg0, tbl @ abi.arg1, name @ abi.arg2
        a0 &= 31
        addr.near @tbl, t_prfop_names
        name = mem64[tbl + a0 * 8]
        if name ~= 0 then
            a0 = name
            tail_invoke sys.out_cstr
        end
        tail_invoke sys.out_hex
    end

align 4
// disasm_buffer(arg0=code, arg1=len)
disasm_buffer:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, tmp @ abi.arg2
        let code @ abi.s0, len @ abi.s1, org_val @ abi.s2, dis_src @ abi.s3, off @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cur: u64), align 16
            code = a0
            len = a1
            org_val = mem64[state + kyogre.ST_ORG]
            dis_src = mem64[state + kyogre.ST_DIS_SRC]

            if dis_src ~= 0 then
                addr.near @a0, t_s_hdr64
                invoke sys.out_cstr
                if org_val ~= 0 then
                    addr.near @a0, t_s_org_sp
                    invoke sys.out_cstr
                    a0 = org_val
                    invoke sys.out_hex
                    a0:32 = 10
                    invoke sys.out_push_byte
                end
                a0:32 = 10
                invoke sys.out_push_byte
            end

            off = 0
            tmp = 4
            while tmp <=s len do
                a0:32 = mem32[code + off]
                mem64[stack + frame.cur] = a0
                if dis_src == 0 then
                    a0 = org_val
                    a0 += off
                    a1 = 8
                    movi @tmp, 0xffffffff
                    if a0 >u tmp then
                        a1 = 16
                    end
                    invoke sys.out_hex_pad
                    addr.near @a0, t_s_col2
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.cur]
                    a1 = 8
                    invoke sys.out_hex_pad
                    addr.near @a0, t_s_sp3
                    invoke sys.out_cstr
                else
                    a0:32 = 9
                    invoke sys.out_push_byte
                end
                a0 = mem64[stack + frame.cur]
                a1 = org_val
                a1 += off
                invoke disasm_one
                a0:32 = 10
                invoke sys.out_push_byte
                off += 4
                tmp = off
                tmp += 4
            end

            while off <s len do
                a0 = mem8[code + off]
                mem64[stack + frame.cur] = a0
                if dis_src == 0 then
                    a0 = org_val
                    a0 += off
                    a1 = 8
                    movi @tmp, 0xffffffff
                    if a0 >u tmp then
                        a1 = 16
                    end
                    invoke sys.out_hex_pad
                    addr.near @a0, t_s_col2
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.cur]
                    a1 = 2
                    invoke sys.out_hex_pad
                    addr.near @a0, t_s_sp9
                    invoke sys.out_cstr
                else
                    a0:32 = 9
                    invoke sys.out_push_byte
                end
                addr.near @a0, t_s_byte_sp
                invoke sys.out_cstr
                a0 = mem64[stack + frame.cur]
                invoke sys.out_hex
                a0:32 = 10
                invoke sys.out_push_byte
                off += 1
            end
        end
        ret
    end

t_s_hdr64:   byte "bits 64\n", 0
t_s_org_sp:  byte "org ", 0
t_s_col2:    byte ":  ", 0
t_s_sp3:     byte "   ", 0
t_s_sp9:     byte "         ", 0
t_s_byte_sp: byte "byte ", 0
t_s_dword_sp: byte "dword 0x", 0
t_s_nop:     byte "nop", 0
t_s_yield:   byte "yield", 0
t_s_wfe:     byte "wfe", 0
t_s_wfi:     byte "wfi", 0
t_s_sev:     byte "sev", 0
t_s_sevl:    byte "sevl", 0
t_s_ret:     byte "ret", 0
t_s_eret:    byte "eret", 0
t_s_drps:    byte "drps", 0
t_s_isb:     byte "isb", 0
t_s_isb_sp:  byte "isb ", 0
t_s_clrex:   byte "clrex", 0
t_s_dmb_sp:  byte "dmb ", 0
t_s_dsb_sp:  byte "dsb ", 0
t_s_mrs_sp:  byte "mrs ", 0
t_s_msr_sp:  byte "msr ", 0
t_s_msr_spsel: byte "msr spsel, ", 0
t_s_msr_pan:   byte "msr pan, ", 0
t_s_msr_dset:  byte "msr daifset, ", 0
t_s_msr_dclr:  byte "msr daifclr, ", 0
t_s_svc_sp:  byte "svc ", 0
t_s_hvc_sp:  byte "hvc ", 0
t_s_smc_sp:  byte "smc ", 0
t_s_brk_sp:  byte "brk ", 0
t_s_hlt_sp:  byte "hlt ", 0
t_s_dcps1:   byte "dcps1", 0
t_s_dcps2:   byte "dcps2", 0
t_s_dcps3:   byte "dcps3", 0
t_bn_oshld:  byte "oshld", 0
t_bn_oshst:  byte "oshst", 0
t_bn_osh:    byte "osh", 0
t_bn_nshld:  byte "nshld", 0
t_bn_nshst:  byte "nshst", 0
t_bn_nsh:    byte "nsh", 0
t_bn_ishld:  byte "ishld", 0
t_bn_ishst:  byte "ishst", 0
t_bn_ish:    byte "ish", 0
t_bn_ld:     byte "ld", 0
t_bn_st:     byte "st", 0
t_bn_sy:     byte "sy", 0
align 8
t_bar_names:
    qword 0, t_bn_oshld, t_bn_oshst, t_bn_osh
    qword 0, t_bn_nshld, t_bn_nshst, t_bn_nsh
    qword 0, t_bn_ishld, t_bn_ishst, t_bn_ish
    qword 0, t_bn_ld, t_bn_st, t_bn_sy
t_s_br_sp:   byte "br ", 0
t_s_blr_sp:  byte "blr ", 0
t_s_ret_sp:  byte "ret ", 0
t_s_b_sp:    byte "b ", 0
t_s_bl_sp:   byte "bl ", 0
t_s_bdot:    byte "b.", 0
t_s_cbz_sp:  byte "cbz ", 0
t_s_cbnz_sp: byte "cbnz ", 0
t_s_tbz_sp:  byte "tbz ", 0
t_s_tbnz_sp: byte "tbnz ", 0
t_s_adr_sp:  byte "adr ", 0
t_s_adrp_sp: byte "adrp ", 0
t_s_mov_sp:  byte "mov ", 0
t_s_cmp_sp:  byte "cmp ", 0
t_s_cmn_sp:  byte "cmn ", 0
t_s_lsl_sp:  byte ", lsl ", 0
t_s_lsl_op:  byte "lsl ", 0
t_s_lsr_op:  byte "lsr ", 0
t_s_asr_op:  byte "asr ", 0
t_s_ror_op:  byte "ror ", 0
t_s_udiv_op: byte "udiv ", 0
t_s_sdiv_op: byte "sdiv ", 0
t_s_rbit_op: byte "rbit ", 0
t_s_rev16_op: byte "rev16 ", 0
t_s_rev32_op: byte "rev32 ", 0
t_s_rev_op:  byte "rev ", 0
t_s_clz_op:  byte "clz ", 0
t_s_cls_op:  byte "cls ", 0
t_s_mul_op:  byte "mul ", 0
t_s_mneg_op: byte "mneg ", 0
t_s_madd_op: byte "madd ", 0
t_s_msub_op: byte "msub ", 0
t_s_smulh_op: byte "smulh ", 0
t_s_umulh_op: byte "umulh ", 0
t_s_ldr_op:  byte "ldr ", 0
t_s_str_op:  byte "str ", 0
t_s_ldrb_op: byte "ldrb ", 0
t_s_strb_op: byte "strb ", 0
t_s_ldrh_op: byte "ldrh ", 0
t_s_strh_op: byte "strh ", 0
t_s_ldrsb_op: byte "ldrsb ", 0
t_s_ldrsh_op: byte "ldrsh ", 0
t_s_ldrsw_op: byte "ldrsw ", 0
t_s_ldp_op:  byte "ldp ", 0
t_s_stp_op:  byte "stp ", 0
t_s_ldnp_op: byte "ldnp ", 0
t_s_stnp_op: byte "stnp ", 0
t_s_ldpsw_op: byte "ldpsw ", 0
t_s_ldxr_op: byte "ldxr ", 0
t_s_ldaxr_op: byte "ldaxr ", 0
t_s_stxr_op: byte "stxr ", 0
t_s_stlxr_op: byte "stlxr ", 0
t_s_ldar_op: byte "ldar ", 0
t_s_stlr_op: byte "stlr ", 0

t_an0: byte "add ", 0
t_an1: byte "adds ", 0
t_an2: byte "sub ", 0
t_an3: byte "subs ", 0
align 8
t_as_names: qword t_an0, t_an1, t_an2, t_an3

t_li0: byte "and ", 0
t_li1: byte "orr ", 0
t_li2: byte "eor ", 0
t_li3: byte "ands ", 0
align 8
t_li_names: qword t_li0, t_li1, t_li2, t_li3

t_mw0: byte "movn ", 0
t_mw1: byte "movz ", 0
t_mw2: byte "movk ", 0
align 8
t_mw_names: qword t_mw0, t_mw0, t_mw1, t_mw2

t_lr0: byte "and ", 0
t_lr1: byte "bic ", 0
t_lr2: byte "orr ", 0
t_lr3: byte "orn ", 0
t_lr4: byte "eor ", 0
t_lr5: byte "eon ", 0
t_lr6: byte "ands ", 0
t_lr7: byte "bics ", 0
align 8
t_lr_names: qword t_lr0, t_lr1, t_lr2, t_lr3, t_lr4, t_lr5, t_lr6, t_lr7

t_ad0: byte "adc ", 0
t_ad1: byte "adcs ", 0
t_ad2: byte "sbc ", 0
t_ad3: byte "sbcs ", 0
align 8
t_adc_names: qword t_ad0, t_ad1, t_ad2, t_ad3

t_cs0: byte "csel ", 0
t_cs1: byte "csinc ", 0
t_cs2: byte "csinv ", 0
t_cs3: byte "csneg ", 0
align 8
t_csel_names: qword t_cs0, t_cs1, t_cs2, t_cs3

t_s_udf_sp:    byte "udf ", 0
t_s_ssbb:      byte "ssbb", 0
t_s_pssbb:     byte "pssbb", 0
t_s_tst_sp:    byte "tst ", 0
t_s_mvn_sp:    byte "mvn ", 0
t_s_neg_sp:    byte "neg ", 0
t_s_negs_sp:   byte "negs ", 0
t_s_ngc_sp:    byte "ngc ", 0
t_s_ngcs_sp:   byte "ngcs ", 0
t_s_cset_sp:   byte "cset ", 0
t_s_csetm_sp:  byte "csetm ", 0
t_s_cinc_sp:   byte "cinc ", 0
t_s_cinv_sp:   byte "cinv ", 0
t_s_cneg_sp:   byte "cneg ", 0
t_s_hint_sp:   byte "hint ", 0
t_s_clrex_sp:  byte "clrex ", 0
t_s_sys_sp:    byte "sys ", 0
t_s_sysl_sp:   byte "sysl ", 0
t_s_extr_op:   byte "extr ", 0
t_s_sbfx_op:   byte "sbfx ", 0
t_s_ubfx_op:   byte "ubfx ", 0
t_s_sbfiz_op:  byte "sbfiz ", 0
t_s_ubfiz_op:  byte "ubfiz ", 0
t_s_bfi_op:    byte "bfi ", 0
t_s_bfxil_op:  byte "bfxil ", 0
t_s_sxtb_op:   byte "sxtb ", 0
t_s_sxth_op:   byte "sxth ", 0
t_s_sxtw_op:   byte "sxtw ", 0
t_s_uxtb_op:   byte "uxtb ", 0
t_s_uxth_op:   byte "uxth ", 0
t_s_ccmn_op:   byte "ccmn ", 0
t_s_ccmp_op:   byte "ccmp ", 0
t_s_prfm_op:   byte "prfm ", 0
t_s_prfum_op:  byte "prfum ", 0
t_s_wfet_op:   byte "wfet ", 0
t_s_wfit_op:   byte "wfit ", 0
t_s_rmif_op:   byte "rmif ", 0
t_s_setf8_op:  byte "setf8 ", 0
t_s_setf16_op: byte "setf16 ", 0
t_s_ldxr_base:  byte "ldxr", 0
t_s_ldaxr_base: byte "ldaxr", 0
t_s_stxr_base:  byte "stxr", 0
t_s_stlxr_base: byte "stlxr", 0
t_s_ldar_base:  byte "ldar", 0
t_s_stlr_base:  byte "stlr", 0
t_s_ldxp_op:   byte "ldxp ", 0
t_s_ldaxp_op:  byte "ldaxp ", 0
t_s_stxp_op:   byte "stxp ", 0
t_s_stlxp_op:  byte "stlxp ", 0

t_mull0: byte "smull ", 0
t_mull1: byte "smnegl ", 0
t_mull2: byte "umull ", 0
t_mull3: byte "umnegl ", 0
align 8
t_mull_names: qword t_mull0, t_mull1, t_mull2, t_mull3

t_maddl0: byte "smaddl ", 0
t_maddl1: byte "smsubl ", 0
t_maddl2: byte "umaddl ", 0
t_maddl3: byte "umsubl ", 0
align 8
t_maddl_names: qword t_maddl0, t_maddl1, t_maddl2, t_maddl3

t_pf0:  byte "pldl1keep", 0
t_pf1:  byte "pldl1strm", 0
t_pf2:  byte "pldl2keep", 0
t_pf3:  byte "pldl2strm", 0
t_pf4:  byte "pldl3keep", 0
t_pf5:  byte "pldl3strm", 0
t_pf6:  byte "pldslckeep", 0
t_pf7:  byte "pldslcstrm", 0
t_pf8:  byte "plil1keep", 0
t_pf9:  byte "plil1strm", 0
t_pf10: byte "plil2keep", 0
t_pf11: byte "plil2strm", 0
t_pf12: byte "plil3keep", 0
t_pf13: byte "plil3strm", 0
t_pf14: byte "plislckeep", 0
t_pf15: byte "plislcstrm", 0
t_pf16: byte "pstl1keep", 0
t_pf17: byte "pstl1strm", 0
t_pf18: byte "pstl2keep", 0
t_pf19: byte "pstl2strm", 0
t_pf20: byte "pstl3keep", 0
t_pf21: byte "pstl3strm", 0
t_pf22: byte "pstslckeep", 0
t_pf23: byte "pstslcstrm", 0
t_pf24: byte "ir", 0
align 8
t_prfop_names:
    qword t_pf0, t_pf1, t_pf2, t_pf3, t_pf4, t_pf5, t_pf6, t_pf7
    qword t_pf8, t_pf9, t_pf10, t_pf11, t_pf12, t_pf13, t_pf14, t_pf15
    qword t_pf16, t_pf17, t_pf18, t_pf19, t_pf20, t_pf21, t_pf22, t_pf23
    qword t_pf24, 0, 0, 0, 0, 0, 0, 0

t_s_bfc_op:     byte "bfc ", 0
t_s_pacga_op:   byte "pacga ", 0
t_s_ldapr_base: byte "ldapr", 0
t_s_ldraa_op:   byte "ldraa ", 0
t_s_ldrab_op:   byte "ldrab ", 0
t_s_cas_base:   byte "cas", 0
t_s_casp_base:  byte "casp", 0
t_s_swp_base:   byte "swp", 0

t_ld0: byte "ldadd", 0
t_ld1: byte "ldclr", 0
t_ld2: byte "ldeor", 0
t_ld3: byte "ldset", 0
t_ld4: byte "ldsmax", 0
t_ld5: byte "ldsmin", 0
t_ld6: byte "ldumax", 0
t_ld7: byte "ldumin", 0
align 8
t_ldop_names: qword t_ld0, t_ld1, t_ld2, t_ld3, t_ld4, t_ld5, t_ld6, t_ld7

t_st0: byte "stadd", 0
t_st1: byte "stclr", 0
t_st2: byte "steor", 0
t_st3: byte "stset", 0
t_st4: byte "stsmax", 0
t_st5: byte "stsmin", 0
t_st6: byte "stumax", 0
t_st7: byte "stumin", 0
align 8
t_stop_names: qword t_st0, t_st1, t_st2, t_st3, t_st4, t_st5, t_st6, t_st7

t_crc0: byte "crc32b ", 0
t_crc1: byte "crc32h ", 0
t_crc2: byte "crc32w ", 0
t_crc3: byte "crc32x ", 0
t_crc4: byte "crc32cb ", 0
t_crc5: byte "crc32ch ", 0
t_crc6: byte "crc32cw ", 0
t_crc7: byte "crc32cx ", 0
align 8
t_crc_names: qword t_crc0, t_crc1, t_crc2, t_crc3, t_crc4, t_crc5, t_crc6, t_crc7

t_brz0: byte "braaz ", 0
t_brz1: byte "brabz ", 0
t_brz2: byte "blraaz ", 0
t_brz3: byte "blrabz ", 0
align 8
t_brz_names: qword t_brz0, t_brz1, t_brz2, t_brz3

t_bra0: byte "braa ", 0
t_bra1: byte "brab ", 0
t_bra2: byte "blraa ", 0
t_bra3: byte "blrab ", 0
align 8
t_bra_names: qword t_bra0, t_bra1, t_bra2, t_bra3

t_pa2_0: byte "pacia ", 0
t_pa2_1: byte "pacib ", 0
t_pa2_2: byte "pacda ", 0
t_pa2_3: byte "pacdb ", 0
t_pa2_4: byte "autia ", 0
t_pa2_5: byte "autib ", 0
t_pa2_6: byte "autda ", 0
t_pa2_7: byte "autdb ", 0
align 8
t_pa2_names: qword t_pa2_0, t_pa2_1, t_pa2_2, t_pa2_3, t_pa2_4, t_pa2_5, t_pa2_6, t_pa2_7

t_pa1_0: byte "paciza ", 0
t_pa1_1: byte "pacizb ", 0
t_pa1_2: byte "pacdza ", 0
t_pa1_3: byte "pacdzb ", 0
t_pa1_4: byte "autiza ", 0
t_pa1_5: byte "autizb ", 0
t_pa1_6: byte "autdza ", 0
t_pa1_7: byte "autdzb ", 0
t_pa1_8: byte "xpaci ", 0
t_pa1_9: byte "xpacd ", 0
align 8
t_pa1_names:
    qword t_pa1_0, t_pa1_1, t_pa1_2, t_pa1_3, t_pa1_4
    qword t_pa1_5, t_pa1_6, t_pa1_7, t_pa1_8, t_pa1_9

t_pf_xpaclri:   byte "xpaclri", 0
t_pf_pacia1716: byte "pacia1716", 0
t_pf_pacib1716: byte "pacib1716", 0
t_pf_autia1716: byte "autia1716", 0
t_pf_autib1716: byte "autib1716", 0
t_pf_paciaz:    byte "paciaz", 0
t_pf_paciasp:   byte "paciasp", 0
t_pf_pacibz:    byte "pacibz", 0
t_pf_pacibsp:   byte "pacibsp", 0
t_pf_autiaz:    byte "autiaz", 0
t_pf_autiasp:   byte "autiasp", 0
t_pf_autibz:    byte "autibz", 0
t_pf_autibsp:   byte "autibsp", 0
t_pf_retaa:     byte "retaa", 0
t_pf_retab:     byte "retab", 0
t_pf_eretaa:    byte "eretaa", 0
t_pf_eretab:    byte "eretab", 0
t_pf_bti_r:     byte "bti r", 0
t_pf_bti_c:     byte "bti c", 0
t_pf_bti_j:     byte "bti j", 0
t_pf_bti_jc:    byte "bti jc", 0
t_pf_sb:        byte "sb", 0
t_pf_csdb:      byte "csdb", 0
t_pf_esb:       byte "esb", 0
t_pf_psb:       byte "psb csync", 0
t_pf_tsb:       byte "tsb csync", 0
t_pf_dgh:       byte "dgh", 0
t_pf_cfinv:     byte "cfinv", 0
t_pf_axflag:    byte "axflag", 0
t_pf_xaflag:    byte "xaflag", 0
align 8
t_pauth_fixed_tbl:
    qword 0xd50320ff, t_pf_xpaclri
    qword 0xd503211f, t_pf_pacia1716
    qword 0xd503215f, t_pf_pacib1716
    qword 0xd503219f, t_pf_autia1716
    qword 0xd50321df, t_pf_autib1716
    qword 0xd503231f, t_pf_paciaz
    qword 0xd503233f, t_pf_paciasp
    qword 0xd503235f, t_pf_pacibz
    qword 0xd503237f, t_pf_pacibsp
    qword 0xd503239f, t_pf_autiaz
    qword 0xd50323bf, t_pf_autiasp
    qword 0xd50323df, t_pf_autibz
    qword 0xd50323ff, t_pf_autibsp
    qword 0xd65f0bff, t_pf_retaa
    qword 0xd65f0fff, t_pf_retab
    qword 0xd69f0bff, t_pf_eretaa
    qword 0xd69f0fff, t_pf_eretab
    qword 0xd503241f, t_pf_bti_r
    qword 0xd503245f, t_pf_bti_c
    qword 0xd503249f, t_pf_bti_j
    qword 0xd50324df, t_pf_bti_jc
    qword 0xd50330ff, t_pf_sb
    qword 0xd503229f, t_pf_csdb
    qword 0xd503221f, t_pf_esb
    qword 0xd503223f, t_pf_psb
    qword 0xd503225f, t_pf_tsb
    qword 0xd50320df, t_pf_dgh
    qword 0xd500401f, t_pf_cfinv
    qword 0xd500405f, t_pf_axflag
    qword 0xd500403f, t_pf_xaflag
    qword 0, 0
