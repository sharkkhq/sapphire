// Negative: invalid operand in selected native arm
bad_native_arm:
    do portable
        let v @ abi.arg2
        if_arch aarch64
            rev @v:32, #1
        elseif_arch x86
            bswap @v:32, @v:32
        end
        ret
    end
