// Minimal a64_enc, x86_enc, x86_dis, debug_info, core_decl mocks for WP12 difftest
RCLS_X = 1
XR_GP64 = 4
XR_XMM  = 7
EXP_FRAME = 1

align 4
// a64_enc.parse_reg(a0=name) -> (r0=cls, r1=num)
a64_parse_reg:
    do portable
        let a0 @ abi.arg0, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
        assert_distinct r0, r1, a3, t0, t1
        a3 = a0
        t0 = mem8[a3]
        t0 |= 32
        if t0 ~= 'x' then
            r0 = 0
            r1 = 0
            ret
        end
        t0 = mem8[a3 + 1]
        t0 -= '0'
        if t0 >u 9 then
            r0 = 0
            r1 = 0
            ret
        end
        t1 = mem8[a3 + 2]
        if t1 ~= 0 then
            t1 -= '0'
            if t1 >u 9 then
                r0 = 0
                r1 = 0
                ret
            end
            r1 = mem8[a3 + 3]
            if r1 ~= 0 then
                r0 = 0
                r1 = 0
                ret
            end
            r1 = 10
            t0 *= r1
            t0 += t1
            if t0 >u 31 then
                r0 = 0
                r1 = 0
                ret
            end
        end
        r0 = RCLS_X
        r1 = t0
        ret
    end

// x86_enc.parse_reg(a0=name) -> (r0=cls, r1=num)
x86_parse_reg:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let s_name @ abi.s0, s_i @ abi.s1, s_tbl @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_name = a0
            addr.near @s_tbl, _x86_gp_tbl
            s_i = 0
            while s_i <s 16 do
                a0 = s_name
                a1 = mem64[s_tbl + s_i * 8]
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    r0 = XR_GP64
                    r1 = s_i
                    goto .xpr_ret
                end
                s_i += 1
            end
            // Check xmm0..xmm15
            t0 = mem8[s_name]
            t0 |= 32
            if t0 == 'x' then
                t0 = mem8[s_name + 1]
                t0 |= 32
                if t0 == 'm' then
                    t0 = mem8[s_name + 2]
                    t0 |= 32
                    if t0 == 'm' then
                        t0 = mem8[s_name + 3]
                        t0 -= '0'
                        if t0 <=u 9 then
                            a0 = mem8[s_name + 4]
                            if a0 == 0 then
                                r0 = XR_XMM
                                r1 = t0
                                goto .xpr_ret
                            end
                            a0 -= '0'
                            if a0 <=u 9 then
                                a1 = mem8[s_name + 5]
                                if a1 == 0 then
                                    a1 = 10
                                    t0 *= a1
                                    t0 += a0
                                    if t0 <u 16 then
                                        r0 = XR_XMM
                                        r1 = t0
                                        goto .xpr_ret
                                    end
                                end
                            end
                        end
                    end
                end
            end
            r0 = 0
            r1 = 0
        .xpr_ret:
        end
        ret
    end

// x86_dis.gp_name(a0=sz, a1=rnum, a2=rex) -> r0=cstr
gp_name:
    do portable
        let a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
        addr.near @t0, _x86_gp_tbl
        r0 = mem64[t0 + a1 * 8]
        ret
    end

// a64_enc.encode_bitmask(a0=val, a1=bits) -> r0=1/0 (simple subset for difftest)
encode_bitmask:
    do portable
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        // Accept power-of-two-minus-one masks (0x1, 0x3, 0x7, ..., 0x7FFFFFFF) for testing
        if a0 == 0 then
            r0 = 0
            ret
        end
        t0 = a0
        t0 += 1
        t0 &= a0
        if t0 == 0 then
            r0 = 1
            ret
        end
        r0 = 0
        ret
    end

record_frame:
    do portable
        ret
    end

push_exp:
    do portable
        ret
    end

lookup_prim_type:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_nm @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_nm = a0
            addr.near @a1, _pt_u8
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 1
                goto .lpt_ret
            end
            a0 = s_nm
            addr.near @a1, _pt_u64
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 8
                goto .lpt_ret
            end
            r0 = 0
        .lpt_ret:
        end
        ret
    end

_pt_u8:  byte "u8", 0
_pt_u64: byte "u64", 0
_xg_rax: byte "rax",0
_xg_rcx: byte "rcx",0
_xg_rdx: byte "rdx",0
_xg_rbx: byte "rbx",0
_xg_rsp: byte "rsp",0
_xg_rbp: byte "rbp",0
_xg_rsi: byte "rsi",0
_xg_rdi: byte "rdi",0
_xg_r8:  byte "r8",0
_xg_r9:  byte "r9",0
_xg_r10: byte "r10",0
_xg_r11: byte "r11",0
_xg_r12: byte "r12",0
_xg_r13: byte "r13",0
_xg_r14: byte "r14",0
_xg_r15: byte "r15",0
align 8
_x86_gp_tbl:
    qword _xg_rax,_xg_rcx,_xg_rdx,_xg_rbx,_xg_rsp,_xg_rbp,_xg_rsi,_xg_rdi
    qword _xg_r8,_xg_r9,_xg_r10,_xg_r11,_xg_r12,_xg_r13,_xg_r14,_xg_r15
