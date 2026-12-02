// Negative: addr_stack offset at/past end of frame locals
fn:
    do portable
        let p @ abi.ret0
        frame locals(buf: u8[16]), align 16
            addr_stack @p, frame.buf + 16
        end
        ret
    end
