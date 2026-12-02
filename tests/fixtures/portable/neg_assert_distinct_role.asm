// Negative: assert_distinct in a portable block accepts only portable ABI roles (abi.lr is not one)
f:
    do portable
        let s @ abi.arg0
        assert_distinct s, abi.lr
        ret
    end
