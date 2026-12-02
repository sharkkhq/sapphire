// Negative: physical register operand in addr_stack
fn:
    do portable
        frame locals(buf: u8[16]), align 16
            addr_stack rdi, frame.buf
        end
        ret
    end
