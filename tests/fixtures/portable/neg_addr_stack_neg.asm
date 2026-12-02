// Negative: negative addr_stack offset
fn:
    do portable
        let p @ abi.ret0
        frame locals(buf: u8[16]), align 16
            addr_stack @p, frame.buf - 1
        end
        ret
    end
