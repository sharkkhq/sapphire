// Minimal portable x86_enc stub for WP9 difftest & contract verification
XR_NONE = 0
XR_GP8  = 1
XR_GP8H = 2
XR_GP16 = 3
XR_GP32 = 4
XR_GP64 = 5
XR_SEG  = 6
XR_CR   = 7
XR_DR   = 8
XR_XMM  = 9
XR_RIP  = 10
XR_YMM  = 11

contract parse_reg
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

align 4
// parse_reg(arg0=cstr) -> (ret0=XR_*, ret1=reg_num)
parse_reg:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        let name @ abi.s0, tbl @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            name = a0
            addr.near @tbl, .xtbl
        .lp:
            a1 = mem64[tbl]
            if a1 == 0 then
                r0 = XR_NONE
                r1 = 0
                goto .ret
            end
            a0 = name
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = mem64[tbl + 8]
                r1 = mem64[tbl + 16]
                goto .ret
            end
            tbl += 24
            goto .lp
        .ret:
        end
        ret
    end
.s_rax:   byte "rax", 0
.s_rcx:   byte "rcx", 0
.s_rdx:   byte "rdx", 0
.s_rbx:   byte "rbx", 0
.s_rsp:   byte "rsp", 0
.s_rbp:   byte "rbp", 0
.s_rsi:   byte "rsi", 0
.s_rdi:   byte "rdi", 0
.s_r8:    byte "r8", 0
.s_r9:    byte "r9", 0
.s_r10:   byte "r10", 0
.s_r11:   byte "r11", 0
.s_r12:   byte "r12", 0
.s_r13:   byte "r13", 0
.s_r14:   byte "r14", 0
.s_r15:   byte "r15", 0
.s_eax:   byte "eax", 0
.s_al:    byte "al", 0
.s_xmm0:  byte "xmm0", 0
.s_xmm1:  byte "xmm1", 0
.s_xmm6:  byte "xmm6", 0
.s_ymm0:  byte "ymm0", 0
align 8
.xtbl:
    qword .s_rax, XR_GP64, 0,  .s_rcx, XR_GP64, 1,  .s_rdx, XR_GP64, 2,  .s_rbx, XR_GP64, 3
    qword .s_rsp, XR_GP64, 4,  .s_rbp, XR_GP64, 5,  .s_rsi, XR_GP64, 6,  .s_rdi, XR_GP64, 7
    qword .s_r8,  XR_GP64, 8,  .s_r9,  XR_GP64, 9,  .s_r10, XR_GP64, 10, .s_r11, XR_GP64, 11
    qword .s_r12, XR_GP64, 12, .s_r13, XR_GP64, 13, .s_r14, XR_GP64, 14, .s_r15, XR_GP64, 15
    qword .s_eax, XR_GP32, 0,  .s_al,  XR_GP8,  0
    qword .s_xmm0, XR_XMM, 0,  .s_xmm1, XR_XMM, 1,  .s_xmm6, XR_XMM, 6,  .s_ymm0, XR_YMM, 0
    qword 0, 0, 0
