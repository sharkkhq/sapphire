// Simplified TOML parser for kyogre.toml & std/ + project discovery
// Pure portable Kyogre assembly (aapcs64 + sysv_x64), 100% contract-verified.

// ============================================================================
// Contracts (16 routines)
// ============================================================================

contract has_dotdot
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end

contract streq_n
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 0
    stack_net 0
end

contract add_pkg
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 176
    stack_net 0
end

contract find_pkg
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 64
    stack_net 0
end

contract is_key_start
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract is_key_char
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract skip_ws
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg2, flags
    stack_max 0
    stack_net 0
end

contract check_eol_trailing
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg2, flags
    stack_max 0
    stack_net 0
end

contract parse_quoted_val
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
    stack_max 0
    stack_net 0
end

if_arch aarch64
    contract parse_section_line
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 256
        stack_net 0
    end
    contract parse_kv_line
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 352
        stack_net 0
    end
    contract parse_toml
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 448
        stack_net 0
    end
    contract discover_and_load
        inputs    state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 528
        stack_net 0
    end
    contract probe_std_dir
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, x8, flags
        stack_max 224
        stack_net 0
    end
    contract try_std_cand
        inputs    abi.arg0, abi.arg1, abi.arg2, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, x8, flags
        stack_max 288
        stack_net 0
    end
    contract discover_std
        inputs    state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, x8, flags
        stack_max 352
        stack_net 0
    end
elseif_arch x86
    contract parse_section_line
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 256
        stack_net 0
    end
    contract parse_kv_line
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 352
        stack_net 0
    end
    contract parse_toml
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 448
        stack_net 0
    end
    contract discover_and_load
        inputs    state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 528
        stack_net 0
    end
    contract probe_std_dir
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 224
        stack_net 0
    end
    contract try_std_cand
        inputs    abi.arg0, abi.arg1, abi.arg2, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 288
        stack_net 0
    end
    contract discover_std
        inputs    state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 352
        stack_net 0
    end
end

contract relativize_to_cwd
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, flags
    stack_max 0
    stack_net 0
end

// ============================================================================
// String Literals
// ============================================================================

s_std:             byte "std", 0
s_packages:        byte "packages", 0
s_kyogre_toml:     byte "kyogre.toml", 0
s_dot:             byte ".", 0
s_abi_linux:       byte "abi/linux.asm", 0
s_rel_up_std:      byte "../std", 0
s_rel_share_std:   byte "../share/kyogre/std", 0

err_read:          byte "cannot read kyogre.toml", 0
err_sec_unterm:    byte "unterminated section header in kyogre.toml", 0
err_sec_trail:     byte "unexpected trailing tokens after section header in kyogre.toml", 0
err_sec_unknown:   byte "unknown section in kyogre.toml (only [packages] is supported)", 0
err_sec_dup:       byte "duplicate [packages] section in kyogre.toml", 0
err_kv_outside:    byte "key-value pair outside [packages] section in kyogre.toml", 0
err_key_invalid:   byte "invalid package name in kyogre.toml", 0
err_key_reserved:  byte "package name 'std' is reserved in kyogre.toml", 0
err_need_eq:       byte "expected '=' after package name in kyogre.toml", 0
err_val_quote:     byte "expected double-quoted string value in kyogre.toml", 0
err_val_unterm:    byte "unterminated string literal in kyogre.toml", 0
err_val_ctrl:      byte "invalid control character in string literal in kyogre.toml", 0
err_val_empty:     byte "empty package path in kyogre.toml", 0
err_val_abs:       byte "package path in kyogre.toml must be relative", 0
err_val_trail:     byte "unexpected trailing tokens after value in kyogre.toml", 0
err_pkg_add:       byte "duplicate package name or package limit (64) exceeded in kyogre.toml", 0

align 4

// ============================================================================
// Path & String Helpers
// ============================================================================

// has_dotdot(arg0=path_cstr) -> ret0=1 if any path component is "..", else 0
has_dotdot:
    do portable
        let a0 @ abi.arg0, p @ abi.arg1, c @ abi.arg2, res @ abi.ret0
        p = a0
        c = mem8[p]
        while c:32 ~= 0 do
            while c:32 == '/' do
                p += 1
                c = mem8[p]
            end
            if c:32 == 0 then
                break
            end
            if c:32 == '.' then
                c = mem8[p + 1]
                if c:32 == '.' then
                    c = mem8[p + 2]
                    if c:32 == 0 then
                        res = 1
                        ret
                    end
                    if c:32 == '/' then
                        res = 1
                        ret
                    end
                end
            end
            c = mem8[p]
            while c:32 ~= 0 do
                if c:32 == '/' then
                    break
                end
                p += 1
                c = mem8[p]
            end
        end
        res = 0
        ret
    end

// streq_n(arg0=cstr, arg1=ptr, arg2=len) -> ret0=1 if exact match, else 0
streq_n:
    do portable
        let s @ abi.arg0, p @ abi.arg1, len @ abi.arg2
        let i @ abi.arg3, c1 @ abi.arg4, c2 @ abi.arg5, res @ abi.ret0
        i = 0
        while i <s len do
            c1 = mem8[s + i]
            if c1:32 == 0 then
                res = 0
                ret
            end
            c2 = mem8[p + i]
            if c1:32 ~= c2:32 then
                res = 0
                ret
            end
            i += 1
        end
        c1 = mem8[s + len]
        if c1:32 == 0 then
            res = 1
        else
            res = 0
        end
        ret
    end

// ============================================================================
// Package Registry (ST_PKG_NAMES / ST_PKG_PATHS / ST_PKG_LEN, max 64)
// ============================================================================

// add_pkg(arg0=name_cstr, arg1=dir_cstr) -> ret0=1 (ok) / 0 (dup, "std", full)
add_pkg:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, off @ abi.arg2, paths @ abi.arg3
        let res @ abi.ret0
        let name @ abi.s0, dir @ abi.s1, names @ abi.s2, len @ abi.s3, i @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            name = a0
            dir = a1

            // Reject reserved name "std"
            a0 = name
            addr.near @a1, s_std
            invoke sys.streq
            if res ~= 0 then
                res = 0
            else
                names = mem64[state + kyogre.ST_PKG_NAMES]
                if names == 0 then
                    a0 = 64 * 8
                    invoke sys.alloc
                    names = res
                    mem64[state + kyogre.ST_PKG_NAMES] = names
                    a0 = 64 * 8
                    invoke sys.alloc
                    mem64[state + kyogre.ST_PKG_PATHS] = res
                end

                len = mem64[state + kyogre.ST_PKG_LEN]
                i = 0
                res = 0
                while i <s len do
                    off = i
                    off <<= 3
                    a0 = mem64[names + off]
                    a1 = name
                    invoke sys.streq
                    if res ~= 0 then
                        break
                    end
                    i += 1
                end

                if res ~= 0 then
                    res = 0
                elseif len >=s 64 then
                    res = 0
                else
                    paths = mem64[state + kyogre.ST_PKG_PATHS]
                    off = len
                    off <<= 3
                    mem64[names + off] = name
                    mem64[paths + off] = dir
                    len += 1
                    mem64[state + kyogre.ST_PKG_LEN] = len
                    res = 1
                end
            end
        end
        ret
    end

// find_pkg(arg0=name_ptr, arg1=name_len) -> ret0=dir_cstr_or_0
find_pkg:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, off @ abi.arg3
        let res @ abi.ret0
        let nptr @ abi.s0, nlen @ abi.s1, names @ abi.s2, len @ abi.s3, i @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            nptr = a0
            nlen = a1
            len = mem64[state + kyogre.ST_PKG_LEN]
            names = mem64[state + kyogre.ST_PKG_NAMES]
            res = 0
            if names ~= 0 then
                i = 0
                while i <s len do
                    off = i
                    off <<= 3
                    a0 = mem64[names + off]
                    a1 = nptr
                    a2 = nlen
                    invoke streq_n
                    if res ~= 0 then
                        a0 = mem64[state + kyogre.ST_PKG_PATHS]
                        off = i
                        off <<= 3
                        res = mem64[a0 + off]
                        break
                    end
                    i += 1
                end
            end
        end
        ret
    end

// ============================================================================
// TOML Lexing / Line-Parsing Helpers
// ============================================================================

// is_key_start(arg0=c) -> ret0=1 if [A-Za-z_], else 0
is_key_start:
    do portable
        let c @ abi.arg0, res @ abi.ret0
        if c:32 == '_' then
            res = 1
            ret
        end
        res := c
        res:32 |= 32
        res:32 -= 'a'
        if res:32 <u 26 then
            res = 1
            ret
        end
        res = 0
        ret
    end

// is_key_char(arg0=c) -> ret0=1 if [A-Za-z0-9_-], else 0
is_key_char:
    do portable
        let c @ abi.arg0, res @ abi.ret0
        if c:32 == '_' then
            res = 1
            ret
        end
        if c:32 == '-' then
            res = 1
            ret
        end
        res := c
        res:32 -= '0'
        if res:32 <u 10 then
            res = 1
            ret
        end
        res:32 += '0'
        res:32 |= 32
        res:32 -= 'a'
        if res:32 <u 26 then
            res = 1
            ret
        end
        res = 0
        ret
    end

// skip_ws(arg0=ptr, arg1=end) -> ret0=ptr advanced past ' ' and '\t'
skip_ws:
    do portable
        let p @ abi.arg0, lim @ abi.arg1, c @ abi.arg2, res @ abi.ret0
        while p <s lim do
            c = mem8[p]
            if c:32 == ' ' then
                p += 1
            elseif c:32 == 9 then
                p += 1
            else
                break
            end
        end
        res := p
        ret
    end

// check_eol_trailing(arg0=ptr, arg1=end) -> ret0=1 if only ws / # comment, else 0
check_eol_trailing:
    do portable
        let p @ abi.arg0, lim @ abi.arg1, c @ abi.arg2, res @ abi.ret0
        while p <s lim do
            c = mem8[p]
            if c:32 == ' ' then
                p += 1
            elseif c:32 == 9 then
                p += 1
            elseif c:32 == '#' then
                res = 1
                ret
            else
                res = 0
                ret
            end
        end
        res = 1
        ret
    end

// parse_quoted_val(arg0=ptr, arg1=end) -> ret0=val_start (or 0), ret1=val_len (or err 1..6)
// Error codes when ret0 == 0:
//   1 = missing opening '"'
//   2 = unterminated '"'
//   3 = control char < 0x20
//   4 = empty string
//   5 = leading '/' (absolute path rejected)
//   6 = trailing non-comment tokens after closing '"'
parse_quoted_val:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1
        let cur @ abi.arg3, lim @ abi.arg4, start @ abi.arg5, c @ abi.t0
        let res0 @ abi.ret0, res1 @ abi.ret1
        cur = a0
        lim = a1
        if cur >=s lim then
            res0 = 0
            res1 = 1
            ret
        end
        c = mem8[cur]
        if c:32 ~= '"' then
            res0 = 0
            res1 = 1
            ret
        end
        cur += 1
        start = cur
        while cur <s lim do
            c = mem8[cur]
            if c:32 == '"' then
                break
            end
            if c:32 <u 32 then
                res0 = 0
                res1 = 3
                ret
            end
            cur += 1
        end
        if cur >=s lim then
            res0 = 0
            res1 = 2
            ret
        end
        if cur == start then
            res0 = 0
            res1 = 4
            ret
        end
        c = mem8[start]
        if c:32 == '/' then
            res0 = 0
            res1 = 5
            ret
        end
        res1 = cur
        res1 -= start
        cur += 1
        while cur <s lim do
            c = mem8[cur]
            if c:32 == ' ' then
                cur += 1
            elseif c:32 == 9 then
                cur += 1
            elseif c:32 == '#' then
                break
            else
                res0 = 0
                res1 = 6
                ret
            end
        end
        res0 = start
        ret
    end

// ============================================================================
// TOML Section & Key-Value Parsers
// ============================================================================

// parse_section_line(arg0=p, arg1=eol, arg2=in_pkg, arg3=path, arg4=line_no) -> ret0=1/0
parse_section_line:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let c @ abi.t0, res @ abi.ret0
        let p @ abi.s0, eol @ abi.s1, nstart @ abi.s2, nlen @ abi.s3, in_pkg @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(path: u64, lno: u64), align 16
            p = a0
            eol = a1
            in_pkg = a2
            mem64[stack + frame.path] = a3
            mem64[stack + frame.lno] = a4

            p += 1
            a0 = p
            a1 = eol
            invoke skip_ws
            p = res
            nstart = p
            while p <s eol do
                c = mem8[p]
                if c:32 == ']' then
                    break
                end
                if c:32 == ' ' then
                    break
                end
                if c:32 == 9 then
                    break
                end
                p += 1
            end
            nlen = p
            nlen -= nstart

            a0 = p
            a1 = eol
            invoke skip_ws
            p = res

            res = 0
            if p >=s eol then
                a0 = mem64[stack + frame.path]
                a1 = mem64[stack + frame.lno]
                addr.near @a2, err_sec_unterm
                invoke sys.diag_err
                res = 0
            else
                c = mem8[p]
                if c:32 ~= ']' then
                    a0 = mem64[stack + frame.path]
                    a1 = mem64[stack + frame.lno]
                    addr.near @a2, err_sec_unterm
                    invoke sys.diag_err
                    res = 0
                else
                    p += 1
                    a0 = p
                    a1 = eol
                    invoke check_eol_trailing
                    if res == 0 then
                        a0 = mem64[stack + frame.path]
                        a1 = mem64[stack + frame.lno]
                        addr.near @a2, err_sec_trail
                        invoke sys.diag_err
                        res = 0
                    else
                        addr.near @a0, s_packages
                        a1 = nstart
                        a2 = nlen
                        invoke streq_n
                        if res == 0 then
                            a0 = mem64[stack + frame.path]
                            a1 = mem64[stack + frame.lno]
                            addr.near @a2, err_sec_unknown
                            invoke sys.diag_err
                            res = 0
                        elseif in_pkg ~= 0 then
                            a0 = mem64[stack + frame.path]
                            a1 = mem64[stack + frame.lno]
                            addr.near @a2, err_sec_dup
                            invoke sys.diag_err
                            res = 0
                        else
                            res = 1
                        end
                    end
                end
            end
        end
        ret
    end

// parse_kv_line(arg0=p, arg1=eol, arg2=path, arg3=line_no, arg4=base_dir) -> ret0=1/0
parse_kv_line:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res0 @ abi.ret0, res1 @ abi.ret1
        let p @ abi.s0, eol @ abi.s1, kstart @ abi.s2, klen @ abi.s3, vstart @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(path: u64, lno: u64, bdir: u64, vlen: u64), align 16
            p = a0
            eol = a1
            mem64[stack + frame.path] = a2
            mem64[stack + frame.lno] = a3
            mem64[stack + frame.bdir] = a4

            kstart = p
            a0 = mem8[p]
            invoke is_key_start
            if res0 == 0 then
                a0 = mem64[stack + frame.path]
                a1 = mem64[stack + frame.lno]
                addr.near @a2, err_key_invalid
                invoke sys.diag_err
                res0 = 0
            else
                p += 1
                while p <s eol do
                    a0 = mem8[p]
                    invoke is_key_char
                    if res0 == 0 then
                        break
                    end
                    p += 1
                end
                klen = p
                klen -= kstart

                addr.near @a0, s_std
                a1 = kstart
                a2 = klen
                invoke streq_n
                if res0 ~= 0 then
                    a0 = mem64[stack + frame.path]
                    a1 = mem64[stack + frame.lno]
                    addr.near @a2, err_key_reserved
                    invoke sys.diag_err
                    res0 = 0
                else
                    a0 = p
                    a1 = eol
                    invoke skip_ws
                    p = res0
                    a0 = 0
                    if p <s eol then
                        a0 = mem8[p]
                    end
                    if a0:32 ~= '=' then
                        a0 = mem64[stack + frame.path]
                        a1 = mem64[stack + frame.lno]
                        addr.near @a2, err_need_eq
                        invoke sys.diag_err
                        res0 = 0
                    else
                        p += 1
                        a0 = p
                        a1 = eol
                        invoke skip_ws
                        a0 := res0
                        a1 = eol
                        invoke parse_quoted_val
                        vstart = res0
                        mem64[stack + frame.vlen] = res1
                        if vstart == 0 then
                            a3 = mem64[stack + frame.vlen]
                            if a3 == 1 then
                                addr.near @a2, err_val_quote
                            elseif a3 == 2 then
                                addr.near @a2, err_val_unterm
                            elseif a3 == 3 then
                                addr.near @a2, err_val_ctrl
                            elseif a3 == 4 then
                                addr.near @a2, err_val_empty
                            elseif a3 == 5 then
                                addr.near @a2, err_val_abs
                            else
                                addr.near @a2, err_val_trail
                            end
                            a0 = mem64[stack + frame.path]
                            a1 = mem64[stack + frame.lno]
                            invoke sys.diag_err
                            res0 = 0
                        else
                            a0 = kstart
                            a1 = klen
                            invoke sys.strndup
                            kstart = res0

                            a0 = vstart
                            a1 = mem64[stack + frame.vlen]
                            invoke sys.strndup
                            a1 := res0
                            a0 = mem64[stack + frame.bdir]
                            invoke sys.path_join
                            a0 := res0
                            invoke sys.path_normalize
                            a1 := res0
                            a0 = kstart
                            invoke add_pkg
                            if res0 == 0 then
                                a0 = mem64[stack + frame.path]
                                a1 = mem64[stack + frame.lno]
                                addr.near @a2, err_pkg_add
                                invoke sys.diag_err
                                res0 = 0
                            else
                                res0 = 1
                            end
                        end
                    end
                end
            end
        end
        ret
    end

// parse_toml(arg0=path_cstr, arg1=src_ptr, arg2=src_len, arg3=base_dir_cstr) -> ret0=1/0
parse_toml:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let c @ abi.t0, res @ abi.ret0
        let cur @ abi.s0, src_end @ abi.s1, eol @ abi.s2, next_cur @ abi.s3, lno @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(path: u64, bdir: u64, in_pkg: u64), align 16
            mem64[stack + frame.path] = a0
            cur = a1
            src_end = a1
            src_end += a2
            mem64[stack + frame.bdir] = a3
            a0 = 0
            mem64[stack + frame.in_pkg] = a0
            lno = 1
            res = 1

            while cur <s src_end do
                eol = cur
                while eol <s src_end do
                    c = mem8[eol]
                    if c:32 == 10 then
                        break
                    end
                    eol += 1
                end
                next_cur = eol
                if next_cur <s src_end then
                    next_cur += 1
                end
                if eol >s cur then
                    c = mem8[eol - 1]
                    if c:32 == 13 then
                        eol -= 1
                    end
                end

                a0 = cur
                a1 = eol
                invoke skip_ws
                cur = res
                if cur <s eol then
                    c = mem8[cur]
                    if c:32 == '#' then
                        res = 1
                    elseif c:32 == '[' then
                        a0 = cur
                        a1 = eol
                        a2 = mem64[stack + frame.in_pkg]
                        a3 = mem64[stack + frame.path]
                        a4 = lno
                        invoke parse_section_line
                        if res == 0 then
                            break
                        end
                        a0 = 1
                        mem64[stack + frame.in_pkg] = a0
                    else
                        a0 = mem64[stack + frame.in_pkg]
                        if a0 == 0 then
                            a0 = mem64[stack + frame.path]
                            a1 = lno
                            addr.near @a2, err_kv_outside
                            invoke sys.diag_err
                            res = 0
                            break
                        end
                        a0 = cur
                        a1 = eol
                        a2 = mem64[stack + frame.path]
                        a3 = lno
                        a4 = mem64[stack + frame.bdir]
                        invoke parse_kv_line
                        if res == 0 then
                            break
                        end
                    end
                else
                    res = 1
                end

                cur = next_cur
                lno += 1
            end
        end
        ret
    end

// ============================================================================
// Project & Standard Library Discovery
// ============================================================================

// discover_and_load() -> ret0=1 (ok) / 0 (parse or read error)
discover_and_load:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res0 @ abi.ret0, res1 @ abi.ret1
        let cwd @ abi.s0, cur @ abi.s1, depth @ abi.s2, cand @ abi.s3, parent @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            invoke sys.getcwd
            if res0 == 0 then
                res0 = 1
            else
                cwd = res0
                cur = cwd
                depth = 0
                cand = 0
                while depth <s 32 do
                    a0 = cur
                    addr.near @a1, s_kyogre_toml
                    invoke sys.path_join
                    cand = res0
                    a0 := res0
                    invoke sys.file_exists
                    if res0 ~= 0 then
                        if depth == 0 then
                            addr.near @cur, s_dot
                            addr.near @cand, s_kyogre_toml
                        end
                        mem64[state + kyogre.ST_PROJ_ROOT] = cur
                        mem64[state + kyogre.ST_CONFIG_PATH] = cand
                        a0 = cand
                        invoke sys.read_file
                        if res0 == 0 then
                            a0 = cand
                            a1 = 1
                            addr.near @a2, err_read
                            invoke sys.diag_err
                            res0 = 0
                        else
                            a2 := res1
                            a1 := res0
                            a0 = cand
                            a3 = cur
                            invoke parse_toml
                        end
                        depth = 99
                        break
                    end

                    a0 = cur
                    invoke sys.path_dirname
                    parent = res0
                    a0 = parent
                    a1 = cur
                    invoke sys.streq
                    if res0 ~= 0 then
                        break
                    end
                    a0 = parent
                    addr.near @a1, s_dot
                    invoke sys.streq
                    if res0 ~= 0 then
                        break
                    end
                    cur = parent
                    depth += 1
                end

                if depth ~= 99 then
                    addr.near @a0, s_dot
                    mem64[state + kyogre.ST_PROJ_ROOT] = a0
                    a0 = 0
                    mem64[state + kyogre.ST_CONFIG_PATH] = a0
                    res0 = 1
                end
            end
        end
        ret
    end

// relativize_to_cwd(arg0=path_cstr, arg1=cwd_cstr) -> ret0=relative_or_orig_cstr
relativize_to_cwd:
    do portable
        let p @ abi.arg0, cwd @ abi.arg1, idx @ abi.arg2, cp @ abi.arg3, cc @ abi.t0, res @ abi.ret0
        if cwd == 0 then
            res := p
            ret
        end
        idx = 0
        repeat
            cc = mem8[cwd + idx]
            if cc:32 == 0 then
                cp = mem8[p + idx]
                if cp:32 == 0 then
                    addr.near @res, s_dot
                    ret
                end
                if cp:32 == '/' then
                    idx += 1
                    cp = mem8[p + idx]
                    if cp:32 ~= 0 then
                        res := p
                        res += idx
                        ret
                    end
                end
                res := p
                ret
            end
            cp = mem8[p + idx]
            if cp:32 ~= cc:32 then
                res := p
                ret
            end
            idx += 1
        until idx <s 0
        res := p
        ret
    end

// probe_std_dir(arg0=dir) -> ret0=1 if <dir>/abi/linux.asm exists, else 0
probe_std_dir:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
        frame save abi.lr, align 16
            addr.near @a1, s_abi_linux
            invoke sys.path_join
            a0 := res
            invoke sys.file_exists
        end
        ret
    end

// try_std_cand(arg0=base_dir, arg1=rel_sub, arg2=cwd_or_0) -> ret0=1 if found & stored in ST_STD_DIR, else 0
try_std_cand:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
        let cand @ abi.s0, cwd @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            cwd = a2
            invoke sys.path_join
            a0 := res
            invoke sys.path_normalize
            cand = res
            a0 := res
            invoke probe_std_dir
            if res ~= 0 then
                a0 = cand
                a1 = cwd
                invoke relativize_to_cwd
                mem64[state + kyogre.ST_STD_DIR] = res
                res = 1
            end
        end
        ret
    end

// discover_std() -> ret0=1
discover_std:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
        let exe_dir @ abi.s0, done @ abi.s1, cwd @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            a0 = mem64[state + kyogre.ST_STD_DIR]
            if a0 == 0 then
                done = 0
                invoke sys.getcwd
                cwd = res
                invoke sys.readlink_exe
                if res ~= 0 then
                    a0 := res
                    invoke sys.path_dirname
                    exe_dir = res

                    a0 = exe_dir
                    addr.near @a1, s_std
                    a2 = cwd
                    invoke try_std_cand
                    if res ~= 0 then
                        done = 1
                    end
                    if done == 0 then
                        a0 = exe_dir
                        addr.near @a1, s_rel_up_std
                        a2 = cwd
                        invoke try_std_cand
                        if res ~= 0 then
                            done = 1
                        end
                    end
                    if done == 0 then
                        a0 = exe_dir
                        addr.near @a1, s_rel_share_std
                        a2 = cwd
                        invoke try_std_cand
                        if res ~= 0 then
                            done = 1
                        end
                    end
                end
                if done == 0 then
                    a0 = mem64[state + kyogre.ST_PROJ_ROOT]
                    if a0 ~= 0 then
                        addr.near @a1, s_std
                        a2 = cwd
                        invoke try_std_cand
                    end
                end
            end
            res = 1
        end
        ret
    end
