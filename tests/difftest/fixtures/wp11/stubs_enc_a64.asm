// Minimal WP11 a64_enc mock
is_reg:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1
        addr.near @a1, _a64_r0
        tail_invoke sys.strcaseeq
    end
_a64_r0: byte "x0", 0
align 4

parse_insn:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        frame save abi.lr, align 16
            invoke core.skip_eol
            r0 = 0x1001
        end
        ret
    end
