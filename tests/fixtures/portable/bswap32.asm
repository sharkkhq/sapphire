// Portable native-escape fixture: 32-bit byte swap on abi.arg2 -> abi.ret0
contract bswap32
    inputs abi.arg2
    outputs abi.ret0
    clobbers abi.arg2
    stack_max 0
    stack_net 0
end

bswap32:
    do portable
        let value @ abi.arg2, result @ abi.ret0
        if_arch aarch64
            rev @value:32, @value:32
        elseif_arch x86
            bswap @value:32
        end
        result = value
        ret
    end
