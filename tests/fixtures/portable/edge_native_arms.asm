// Edge-case fixture: nested native arms (active & inactive), @name:32 in memory-free
// and two-operand native forms, if_abi + else arms, movi @alias, and inactive top-level do portable.

if_abi win64_x64
    do portable
        let dead @ abi.arg0
        if_arch x86
            nop
        end
        ret
    end
end

edge_native:
    do portable
        let a @ abi.arg0, b @ abi.arg1, t @ abi.t0, res @ abi.ret0
        movi @t, 0x123456
        if_arch aarch64
            if_abi aapcs64
                rev @a:32, @a:32
                add @a:32, @a:32, @b:32
                mov @res:32, @a:32
            else
                // inactive nested arm with invalid instruction must be skipped
                not_a_real_insn x0, 999999
            end
        elseif_arch x86
            if_abi darwin_x64
                // inactive nested arm must be skipped
                not_a_real_insn eax, 999999
            elseif_abi sysv_x64
                bswap @a:32
                add @a:32, @b:32
                mov @res:32, @a:32
            else
                not_a_real_insn eax, 999999
            end
        else
            if_abi aapcs64
                not_a_real_insn x0, 999999
            end
        end
        res += t
        ret
    end
