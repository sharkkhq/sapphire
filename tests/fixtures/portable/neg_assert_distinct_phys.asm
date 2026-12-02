// Negative: assert_distinct in a portable block must not accept physical registers
bad_assert:
    do portable
        let src @ abi.arg0
        assert_distinct src, rax
        ret
    end
