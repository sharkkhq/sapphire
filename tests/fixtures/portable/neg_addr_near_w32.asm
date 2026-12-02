// Negative: 32-bit @alias:32 operand in addr.near
fn:
    do portable
        let p @ abi.ret0
        addr.near @p:32, sym
        ret
    end
sym:
    qword 0
