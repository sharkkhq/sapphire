// std/cli_posix.asm — Layer 1: Portable POSIX argv/envp CLI & Environment Parser
// Dependencies: none (genuinely freestanding, OS-independent)
// Regions: text (0 bytes emitted on import)

if_arch x86
    bits 64
end

// ---- Routine Contracts ----

// hydro: function argv_has_flag(argc: u64, argv: **const u8, flag: *const u8): u64
contract argv_has_flag
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function argv_find_flag(argc: u64, argv: **const u8, flag: *const u8): *const u8
contract argv_find_flag
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function env_get(envp: **const u8, key: *const u8): *const u8
contract env_get
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 0
    stack_net 0
end

region text

align 4
// argv_has_flag(arg0=argc, arg1=argv, arg2=flag) -> ret0=1 if found in argv[1..argc-1] before "--", else 0
argv_has_flag:
    do
        let argc @ abi.arg0, argv @ abi.arg1, flag @ abi.arg2
        let i @ abi.arg3, s @ abi.arg4, j @ abi.arg5
        let c1 @ abi.t0, c2 @ abi.t1, res @ abi.ret0
        i = 1
        while i <u argc do
            s = mem64[argv + i * 8]
            if s == 0 then
                break
            end
            // Stop at end-of-options sentinel "--"
            c1 = mem8[s]
            if c1:32 == '-' then
                c1 = mem8[s + 1]
                if c1:32 == '-' then
                    c1 = mem8[s + 2]
                    if c1:32 == 0 then
                        break
                    end
                end
            end
            // Exact C-string compare s == flag
            j = 0
            repeat
                c1 = mem8[s + j]
                c2 = mem8[flag + j]
                if c1:32 ~= c2:32 then
                    break
                end
                if c1:32 == 0 then
                    res = 1
                    ret
                end
                j += 1
            until j <s 0
            i += 1
        end
        res = 0
        ret
    end

// argv_find_flag(arg0=argc, arg1=argv, arg2=flag) -> ret0=value cstr ptr or 0
// Supports "--flag val" and "--flag=val"; stops at "--".
argv_find_flag:
    do
        let argc @ abi.arg0, argv @ abi.arg1, flag @ abi.arg2
        let i @ abi.arg3, s @ abi.arg4, j @ abi.arg5
        let c1 @ abi.t0, c2 @ abi.t1, res @ abi.ret0
        i = 1
        while i <u argc do
            s = mem64[argv + i * 8]
            if s == 0 then
                break
            end
            // Stop at end-of-options sentinel "--"
            c1 = mem8[s]
            if c1:32 == '-' then
                c1 = mem8[s + 1]
                if c1:32 == '-' then
                    c1 = mem8[s + 2]
                    if c1:32 == 0 then
                        break
                    end
                end
            end
            // Match flag prefix against s
            j = 0
            repeat
                c2 = mem8[flag + j]
                if c2:32 == 0 then
                    c1 = mem8[s + j]
                    if c1:32 == '=' then
                        s += j
                        s += 1
                        res = s
                        ret
                    end
                    if c1:32 == 0 then
                        i += 1
                        if i <u argc then
                            res = mem64[argv + i * 8]
                            ret
                        end
                        res = 0
                        ret
                    end
                    break
                end
                c1 = mem8[s + j]
                if c1:32 ~= c2:32 then
                    break
                end
                j += 1
            until j <s 0
            i += 1
        end
        res = 0
        ret
    end

// env_get(arg0=envp, arg1=key) -> ret0=pointer to VALUE in "KEY=VALUE" or 0
env_get:
    do
        let envp @ abi.arg0, key @ abi.arg1
        let entry @ abi.arg2, j @ abi.arg3, c1 @ abi.arg4, c2 @ abi.arg5
        let res @ abi.ret0
        if envp == 0 then
            res = 0
            ret
        end
        c2 = mem8[key]
        if c2:32 == 0 then
            res = 0
            ret
        end
        entry = mem64[envp]
        while entry ~= 0 do
            j = 0
            repeat
                c2 = mem8[key + j]
                if c2:32 == 0 then
                    c1 = mem8[entry + j]
                    if c1:32 == '=' then
                        entry += j
                        entry += 1
                        res = entry
                        ret
                    end
                    break
                end
                c1 = mem8[entry + j]
                if c1:32 ~= c2:32 then
                    break
                end
                j += 1
            until j <s 0
            envp += 8
            entry = mem64[envp]
        end
        res = 0
        ret
    end

end
