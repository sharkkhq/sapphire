// Negative: ALU immediate 4096 exceeds 0..4095 portable limit
bad_imm:
    do portable
        let x @ abi.arg0
        x += 4096
        ret
    end
