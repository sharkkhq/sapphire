// Minimal contracted a64_dis helpers for WP19 standalone specs & contract proofs
contract out_reg
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end
contract out_comma
    inputs    state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, flags
    stack_max 64
    stack_net 0
end
contract sign_ext
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract out_cond
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, flags
    stack_max 64
    stack_net 0
end

align 4
out_reg:
    do portable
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
                goto .done
            end
            if is64 == 0 then
                a0:32 = 'w'
            else
                a0:32 = 'x'
            end
            invoke sys.out_push_byte
            a0 = rnum
            invoke sys.out_dec
        .done:
        end
        ret
    end
.s_sp:  byte "sp", 0
.s_xzr: byte "xzr", 0
.s_wsp: byte "wsp", 0
.s_wzr: byte "wzr", 0

align 4
out_comma:
    do portable
        let a0 @ abi.arg0
        addr.near @a0, .s_cm
        tail_invoke sys.out_cstr
    end
.s_cm: byte ", ", 0

align 4
sign_ext:
    do portable
        let val @ abi.arg0, nbits @ abi.arg1
        let sh @ abi.arg3
        let res @ abi.ret0
        res := val
        sh = 64
        sh -= nbits
        if_arch aarch64
            lsl @res, @res, @sh
            asr @res, @res, @sh
        elseif_arch x86
            shl @res, cl
            sar @res, cl
        end
        ret
    end

align 4
out_cond:
    do portable
        let a0 @ abi.arg0, t0 @ abi.t0
        a0 &= 15
        addr.near @t0, .c_tbl
        a0 = mem64[t0 + a0 * 8]
        tail_invoke sys.out_cstr
    end
.c_eq: byte "eq", 0
.c_ne: byte "ne", 0
.c_cs: byte "cs", 0
.c_cc: byte "cc", 0
.c_mi: byte "mi", 0
.c_pl: byte "pl", 0
.c_vs: byte "vs", 0
.c_vc: byte "vc", 0
.c_hi: byte "hi", 0
.c_ls: byte "ls", 0
.c_ge: byte "ge", 0
.c_lt: byte "lt", 0
.c_gt: byte "gt", 0
.c_le: byte "le", 0
.c_al: byte "al", 0
.c_nv: byte "nv", 0
align 8
.c_tbl:
    qword .c_eq, .c_ne, .c_cs, .c_cc, .c_mi, .c_pl, .c_vs, .c_vc
    qword .c_hi, .c_ls, .c_ge, .c_lt, .c_gt, .c_le, .c_al, .c_nv

t_s_lsl_sp: byte "lsl ", 0
_e_uxtb: byte "uxtb", 0
_e_uxth: byte "uxth", 0
_e_uxtw: byte "uxtw", 0
_e_uxtx: byte "uxtx", 0
_e_sxtb: byte "sxtb", 0
_e_sxth: byte "sxth", 0
_e_sxtw: byte "sxtw", 0
_e_sxtx: byte "sxtx", 0
align 8
t_ext_names:
    qword _e_uxtb, _e_uxth, _e_uxtw, _e_uxtx, _e_sxtb, _e_sxth, _e_sxtw, _e_sxtx
