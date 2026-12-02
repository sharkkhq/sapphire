// Negative: register-named alias `ch` (x86 8-bit register) must fail on EVERY target
bad_alias:
    do portable
        let ch @ abi.arg0
        ret
    end
