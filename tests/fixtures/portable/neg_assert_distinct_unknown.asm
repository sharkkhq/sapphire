// Negative: assert_distinct in a portable block reports an unknown non-register name as unknown
f:
    do
        let s @ abi.arg0
        assert_distinct s, nope
        ret
    end
