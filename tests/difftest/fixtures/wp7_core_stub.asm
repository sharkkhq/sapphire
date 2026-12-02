// Portable core stubs for WP7 difftest & cross-ABI contract verification
import "tests/difftest/fixtures/wp7_kyogre_env.asm" as kyogre

contract reg_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end
contract sym_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end
contract resolve_alias_sym
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end
contract find_ordinary_sym
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract find_local_sym
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract find_mod_in_scope
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

align 4
reg_ptr:
    do portable
        let idx @ abi.arg0, base @ abi.arg1, sz @ abi.arg2, res @ abi.ret0
        base = mem64[state + kyogre.ST_REGS]
        sz = kyogre.RG_SIZE
        sz *= idx
        sz += base
        res = sz
        ret
    end

sym_ptr:
    do portable
        let idx @ abi.arg0, base @ abi.arg1, sz @ abi.arg2, res @ abi.ret0
        base = mem64[state + kyogre.ST_SYMS]
        sz = kyogre.SM_SIZE
        sz *= idx
        sz += base
        res = sz
        ret
    end

// resolve_alias_sym stub: if SYM_ALIAS, follow SM_CACHE_LO as direct target sym_idx (or -1)
resolve_alias_sym:
    do portable
        let idx @ abi.arg0, base @ abi.arg1, sz @ abi.arg2, res @ abi.ret0
        base = mem64[state + kyogre.ST_SYMS]
        sz = kyogre.SM_SIZE
        sz *= idx
        sz += base
        base = mem64[sz + kyogre.SM_KIND]
        if base == kyogre.SYM_ALIAS then
            res = mem64[sz + kyogre.SM_CACHE_LO]
        else
            base = idx
            res = base
        end
        ret
    end

// find_ordinary_sym(mod_id, name_cstr) -> matching sym_idx or -1 (linear scan over ST_SYMS)
find_ordinary_sym:
    do portable
        let mid @ abi.arg0, name @ abi.arg1
        let syms @ abi.arg2, slen @ abi.arg3, idx @ abi.arg4, cur @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let res @ abi.ret0
        syms = mem64[state + kyogre.ST_SYMS]
        slen = mem64[state + kyogre.ST_SYM_LEN]
        idx = 0
        while idx <s slen do
            t0 = kyogre.SM_SIZE
            cur = idx
            cur *= t0
            cur += syms
            t0 = mem64[cur + kyogre.SM_MOD]
            if t0 == mid then
                t0 = mem64[cur + kyogre.SM_NAME]
                if t0 == name then
                    res = idx
                    ret
                end
            end
            idx += 1
        end
        res = -1
        ret
    end

// find_local_sym(scope, name_cstr) -> matching sym_idx or -1 (matches SM_PARENT == scope && SM_NAME == name)
find_local_sym:
    do portable
        let scope @ abi.arg0, name @ abi.arg1
        let syms @ abi.arg2, slen @ abi.arg3, idx @ abi.arg4, cur @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let res @ abi.ret0
        syms = mem64[state + kyogre.ST_SYMS]
        slen = mem64[state + kyogre.ST_SYM_LEN]
        idx = 0
        while idx <s slen do
            t0 = kyogre.SM_SIZE
            cur = idx
            cur *= t0
            cur += syms
            t0 = mem64[cur + kyogre.SM_PARENT]
            if t0 == scope then
                t0 = mem64[cur + kyogre.SM_NAME]
                if t0 == name then
                    res = idx
                    ret
                end
            end
            idx += 1
        end
        res = -1
        ret
    end

// find_mod_in_scope(cur_mod, mod_name_cstr) -> returns mod_id 1 if first byte == 'm', else -1
find_mod_in_scope:
    do portable
        let mid @ abi.arg0, name @ abi.arg1
        let t0 @ abi.arg2, res @ abi.ret0
        if name ~= 0 then
            t0:32 = mem8[name]
            if t0:32 == 'm' then
                res = 1
                ret
            end
        end
        res = -1
        ret
    end
