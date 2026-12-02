// Negative: physical register outside native arm
bad_phys:
    do portable
        let x @ abi.arg0
        x += rdi
        ret
    end
