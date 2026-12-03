// Native AArch64 golden for strlen (36 bytes, exact copy of src/sys.asm strlen)
strlen:
    do native
        let start @ x0, p @ x1, ch @ x2
        p = start
        ch = mem8[p]
        if ch ~= 0 then
            repeat
                p = p + 1
                ch = mem8[p]
            until ch == 0
        end
        p = p - start
        start = p
        ret
    end
