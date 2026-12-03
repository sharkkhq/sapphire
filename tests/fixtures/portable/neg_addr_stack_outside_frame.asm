// Negative: addr_stack outside a frame block
fn:
    do
        let p @ abi.ret0
        addr_stack @p, 0
        ret
    end
