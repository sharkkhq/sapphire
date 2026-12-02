// Negative: malformed @alias:16 width in native arm (only @name and @name:32 allowed)
bad_at_w:
    do portable
        let v @ abi.arg0
        if_arch aarch64
            rev @v:16, @v:16
        elseif_arch x86
            bswap @v:16
        end
        ret
    end
