// std/toml.asm — Layer 1: Pure-assembly dual-arch streaming TOML pull-parser
// Dependencies: none (genuinely freestanding; 0 bytes emitted on import)
// Regions: text

if_arch x86
    bits 64
end

// ---- Event Kinds ----
TOML_EOF     = 0
TOML_TABLE   = 1
TOML_KV_STR  = 2
TOML_KV_INT  = 3
TOML_KV_BOOL = 4
TOML_ERR     = -1

// ---- Struct Definitions ----
struct TomlParser, layout=c
    src:  u64
    len:  u64
    pos:  u64
    line: u64
end
assert TomlParser.SIZE == 32
assert TomlParser.src  == 0
assert TomlParser.len  == 8
assert TomlParser.pos  == 16
assert TomlParser.line == 24

struct TomlEvent, layout=c
    kind:    i64
    line:    u64
    key_ptr: u64
    key_len: u64
    val_ptr: u64
    val_len: u64
    int_val: i64
end
assert TomlEvent.SIZE    == 56
assert TomlEvent.kind    == 0
assert TomlEvent.line    == 8
assert TomlEvent.key_ptr == 16
assert TomlEvent.key_len == 24
assert TomlEvent.val_ptr == 32
assert TomlEvent.val_len == 40
assert TomlEvent.int_val == 48

// ---- Public Contracts ----

// hydro: function toml_init(p: *TomlParser, src: *const u8, len: usize)
contract toml_init
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function toml_next(p: *TomlParser, ev: *TomlEvent): i64
contract toml_next
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

// hydro: function toml_unescape(src: *const u8, len: usize, dst: *u8, cap: usize): (usize, bool)
contract toml_unescape
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// ---- Internal Contracts ----

contract _toml_is_key_char
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

contract _toml_consume_eol
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg4, abi.arg5, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract _toml_parse_table
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end

contract _toml_parse_kv
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

region text
    align 4

    // _toml_is_key_char(c: arg0) -> 1 if [A-Za-z0-9_-], else 0
    _toml_is_key_char:
        do
            let c @ abi.arg0
            let t0 @ abi.t0
            let res @ abi.ret0

            t0 = c
            if t0 >=u 97 then
                if t0 <=u 122 then
                    res = 1
                    ret
                end
            end
            if t0 >=u 65 then
                if t0 <=u 90 then
                    res = 1
                    ret
                end
            end
            if t0 >=u 48 then
                if t0 <=u 57 then
                    res = 1
                    ret
                end
            end
            if t0 == 95 then
                res = 1
                ret
            end
            if t0 == 45 then
                res = 1
                ret
            end
            res = 0
            ret
        end

    // _toml_consume_eol(src: arg0, len: arg1, pos: arg2, line: arg3) -> (new_pos_or_neg1: ret0, new_line: ret1)
    _toml_consume_eol:
        do
            let src @ abi.arg0, len @ abi.arg1, pos_in @ abi.arg2, line_in @ abi.arg3
            let cur @ abi.arg4, ln @ abi.arg5
            let cb @ abi.t0
            let res0 @ abi.ret0, res1 @ abi.ret1

            cur = pos_in
            ln = line_in

            // Skip horizontal whitespace (' ' or '\t')
            while cur <u len do
                cb = mem8[src + cur]
                if cb == 32 then
                    cur += 1
                elseif cb == 9 then
                    cur += 1
                else
                    break
                end
            end

            // EOF is valid end-of-line
            if cur >=u len then
                res0 = cur
                res1 = ln
                ret
            end

            cb = mem8[src + cur]
            // Comment '#' runs until '\n' or EOF
            if cb == 35 then
                while cur <u len do
                    cb = mem8[src + cur]
                    if cb == 10 then
                        cur += 1
                        ln += 1
                        break
                    end
                    cur += 1
                end
                res0 = cur
                res1 = ln
                ret
            end

            // LF '\n'
            if cb == 10 then
                cur += 1
                ln += 1
                res0 = cur
                res1 = ln
                ret
            end

            // CRLF '\r\n'
            if cb == 13 then
                cur += 1
                if cur <u len then
                    cb = mem8[src + cur]
                    if cb == 10 then
                        cur += 1
                        ln += 1
                        res0 = cur
                        res1 = ln
                        ret
                    end
                end
                res0 = -1
                res1 = ln
                ret
            end

            // Trailing garbage
            res0 = -1
            res1 = ln
            ret
        end

    // toml_init(p: arg0, src: arg1, len: arg2)
    toml_init:
        do
            let p @ abi.arg0, src @ abi.arg1, len @ abi.arg2
            let t0 @ abi.t0

            if p == 0 then
                ret
            end
            mem64[p + TomlParser.src] = src
            mem64[p + TomlParser.len] = len
            t0 = 0
            mem64[p + TomlParser.pos] = t0
            t0 = 1
            mem64[p + TomlParser.line] = t0
            ret
        end

    // toml_unescape(src: arg0, len: arg1, dst: arg2, cap: arg3) -> (written: ret0, ok: ret1)
    toml_unescape:
        do
            let src @ abi.arg0, len @ abi.arg1, dst @ abi.arg2, cap @ abi.arg3
            let idx @ abi.arg4, out_n @ abi.arg5
            let cb @ abi.t0, esc @ abi.t1
            let res_len @ abi.ret0, res_ok @ abi.ret1

            if len == 0 then
                res_len = 0
                res_ok = 1
                ret
            end
            if src == 0 then
                res_len = 0
                res_ok = 0
                ret
            end
            if dst == 0 then
                res_len = 0
                res_ok = 0
                ret
            end

            idx = 0
            out_n = 0
            while idx <u len do
                cb = mem8[src + idx]
                idx += 1
                if cb == 92 then
                    if idx >=u len then
                        res_len = 0
                        res_ok = 0
                        ret
                    end
                    esc = mem8[src + idx]
                    idx += 1
                    if esc == 34 then
                        cb = 34
                    elseif esc == 92 then
                        cb = 92
                    elseif esc == 110 then
                        cb = 10
                    elseif esc == 114 then
                        cb = 13
                    elseif esc == 116 then
                        cb = 9
                    else
                        res_len = 0
                        res_ok = 0
                        ret
                    end
                end
                if out_n >=u cap then
                    res_len = 0
                    res_ok = 0
                    ret
                end
                mem8[dst + out_n] = cb
                out_n += 1
            end

            res_len = out_n
            res_ok = 1
            ret
        end

    // toml_next(p: arg0, ev: arg1) -> ev.kind (i64)
    toml_next:
        do
            let p @ abi.arg0, ev @ abi.arg1
            let src @ abi.arg2, len @ abi.arg3, pos @ abi.arg4, ln @ abi.arg5
            let cb @ abi.t0, z @ abi.t1
            let res @ abi.ret0

            if ev == 0 then
                res = TOML_ERR
                ret
            end

            // Zero event struct
            z = 0
            mem64[ev + TomlEvent.kind]    = z
            mem64[ev + TomlEvent.line]    = z
            mem64[ev + TomlEvent.key_ptr] = z
            mem64[ev + TomlEvent.key_len] = z
            mem64[ev + TomlEvent.val_ptr] = z
            mem64[ev + TomlEvent.val_len] = z
            mem64[ev + TomlEvent.int_val] = z

            if p == 0 then
                z = TOML_ERR
                mem64[ev + TomlEvent.kind] = z
                res = TOML_ERR
                ret
            end

            src = mem64[p + TomlParser.src]
            len = mem64[p + TomlParser.len]
            pos = mem64[p + TomlParser.pos]
            ln  = mem64[p + TomlParser.line]
            mem64[ev + TomlEvent.line] = ln

            if src == 0 then
                if len >u 0 then
                    z = TOML_ERR
                    mem64[ev + TomlEvent.kind] = z
                    res = TOML_ERR
                    ret
                end
            end

            // Skip blank lines, horizontal whitespace, and # comments
            while pos <u len do
                cb = mem8[src + pos]
                if cb == 32 then
                    pos += 1
                elseif cb == 9 then
                    pos += 1
                elseif cb == 10 then
                    pos += 1
                    ln += 1
                elseif cb == 13 then
                    pos += 1
                    if pos <u len then
                        cb = mem8[src + pos]
                        if cb == 10 then
                            pos += 1
                            ln += 1
                        else
                            mem64[p + TomlParser.pos]  = pos
                            mem64[p + TomlParser.line] = ln
                            mem64[ev + TomlEvent.line] = ln
                            z = TOML_ERR
                            mem64[ev + TomlEvent.kind] = z
                            res = TOML_ERR
                            ret
                        end
                    else
                        mem64[p + TomlParser.pos]  = pos
                        mem64[p + TomlParser.line] = ln
                        mem64[ev + TomlEvent.line] = ln
                        z = TOML_ERR
                        mem64[ev + TomlEvent.kind] = z
                        res = TOML_ERR
                        ret
                    end
                elseif cb == 35 then
                    // Comment until '\n' or EOF
                    while pos <u len do
                        cb = mem8[src + pos]
                        if cb == 10 then
                            pos += 1
                            ln += 1
                            break
                        end
                        pos += 1
                    end
                else
                    break
                end
            end

            mem64[p + TomlParser.pos]  = pos
            mem64[p + TomlParser.line] = ln
            mem64[ev + TomlEvent.line] = ln

            if pos >=u len then
                z = TOML_EOF
                mem64[ev + TomlEvent.kind] = z
                res = TOML_EOF
                ret
            end

            cb = mem8[src + pos]
            if cb == 91 then
                tail_invoke _toml_parse_table
            end
            tail_invoke _toml_parse_kv
        end

    // _toml_parse_table(p: arg0, ev: arg1) -> TOML_TABLE or TOML_ERR
    _toml_parse_table:
        do
            let p_in @ abi.arg0, ev_in @ abi.arg1
            let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
            let r0 @ abi.ret0, r1 @ abi.ret1
            let src @ abi.s0, len @ abi.s1, pos @ abi.s2, ln @ abi.s3
            let ev @ abi.s4, p @ abi.s5
            let cb @ abi.t0, tmp @ abi.t1

            frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(k_start: u64, k_len: u64, last_dot: u64, ok: u64), align 16
                p = p_in
                ev = ev_in
                src = mem64[p + TomlParser.src]
                len = mem64[p + TomlParser.len]
                pos = mem64[p + TomlParser.pos]
                ln  = mem64[p + TomlParser.line]

                // Consume '['
                pos += 1
                // Skip optional horizontal whitespace
                while pos <u len do
                    cb = mem8[src + pos]
                    if cb == 32 then
                        pos += 1
                    elseif cb == 9 then
                        pos += 1
                    else
                        break
                    end
                end

                mem64[stack + frame.k_start] = pos
                tmp = 0
                mem64[stack + frame.k_len] = tmp
                mem64[stack + frame.ok] = tmp
                tmp = 1
                mem64[stack + frame.last_dot] = tmp

                // Scan section name: [A-Za-z0-9_-]+ ('.' [A-Za-z0-9_-]+)*
                tmp = 0
                while pos <u len do
                    cb = mem8[src + pos]
                    if cb == 46 then
                        tmp = mem64[stack + frame.last_dot]
                        if tmp ~= 0 then
                            // Leading dot or consecutive '..'
                            tmp = 1
                            mem64[stack + frame.last_dot] = tmp
                            break
                        end
                        tmp = 1
                        mem64[stack + frame.last_dot] = tmp
                        pos += 1
                        tmp = mem64[stack + frame.k_len]
                        tmp += 1
                        mem64[stack + frame.k_len] = tmp
                    else
                        a0 = cb
                        invoke _toml_is_key_char
                        if r0 == 0 then
                            break
                        end
                        tmp = 0
                        mem64[stack + frame.last_dot] = tmp
                        pos += 1
                        tmp = mem64[stack + frame.k_len]
                        tmp += 1
                        mem64[stack + frame.k_len] = tmp
                    end
                end

                // Validate non-empty and no trailing dot
                tmp = mem64[stack + frame.k_len]
                cb = mem64[stack + frame.last_dot]
                if tmp >u 0 then
                    if cb == 0 then
                        // Skip optional horizontal whitespace before ']'
                        while pos <u len do
                            cb = mem8[src + pos]
                            if cb == 32 then
                                pos += 1
                            elseif cb == 9 then
                                pos += 1
                            else
                                break
                            end
                        end
                        if pos <u len then
                            cb = mem8[src + pos]
                            if cb == 93 then
                                pos += 1
                                a0 = src
                                a1 = len
                                a2 = pos
                                a3 = ln
                                invoke _toml_consume_eol
                                if r0 >=s 0 then
                                    pos = r0
                                    ln = r1
                                    tmp = 1
                                    mem64[stack + frame.ok] = tmp
                                end
                            end
                        end
                    end
                end

                mem64[p + TomlParser.pos]  = pos
                mem64[p + TomlParser.line] = ln

                tmp = mem64[stack + frame.ok]
                if tmp ~= 0 then
                    cb = TOML_TABLE
                    mem64[ev + TomlEvent.kind] = cb
                    tmp = mem64[stack + frame.k_start]
                    tmp += src
                    mem64[ev + TomlEvent.key_ptr] = tmp
                    tmp = mem64[stack + frame.k_len]
                    mem64[ev + TomlEvent.key_len] = tmp
                    r0 = TOML_TABLE
                else
                    cb = TOML_ERR
                    mem64[ev + TomlEvent.kind] = cb
                    r0 = TOML_ERR
                end
            end
            ret
        end

    // _toml_parse_kv(p: arg0, ev: arg1) -> TOML_KV_STR / TOML_KV_INT / TOML_KV_BOOL / TOML_ERR
    _toml_parse_kv:
        do
            let p_in @ abi.arg0, ev_in @ abi.arg1
            let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
            let r0 @ abi.ret0, r1 @ abi.ret1
            let src @ abi.s0, len @ abi.s1, pos @ abi.s2, ln @ abi.s3
            let ev @ abi.s4, p @ abi.s5
            let cb @ abi.t0, tmp @ abi.t1

            frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(k_start: u64, k_len: u64, last_dot: u64, v_start: u64, v_len: u64, res_kind: u64, int_acc: u64, flags_loc: u64), align 16
                p = p_in
                ev = ev_in
                src = mem64[p + TomlParser.src]
                len = mem64[p + TomlParser.len]
                pos = mem64[p + TomlParser.pos]
                ln  = mem64[p + TomlParser.line]

                tmp = TOML_ERR
                mem64[stack + frame.res_kind] = tmp
                mem64[stack + frame.k_start] = pos
                tmp = 0
                mem64[stack + frame.k_len] = tmp
                mem64[stack + frame.v_start] = tmp
                mem64[stack + frame.v_len] = tmp
                mem64[stack + frame.int_acc] = tmp
                tmp = 1
                mem64[stack + frame.last_dot] = tmp

                // Single-iteration structured block so any error cleanly breaks to epilogue
                tmp = 0
                repeat
                    // 1. Parse key: [A-Za-z0-9_-]+ ('.' [A-Za-z0-9_-]+)*
                    while pos <u len do
                        cb = mem8[src + pos]
                        if cb == 46 then
                            tmp = mem64[stack + frame.last_dot]
                            if tmp ~= 0 then
                                tmp = 1
                                mem64[stack + frame.last_dot] = tmp
                                break
                            end
                            tmp = 1
                            mem64[stack + frame.last_dot] = tmp
                            pos += 1
                            tmp = mem64[stack + frame.k_len]
                            tmp += 1
                            mem64[stack + frame.k_len] = tmp
                        else
                            a0 = cb
                            invoke _toml_is_key_char
                            if r0 == 0 then
                                break
                            end
                            tmp = 0
                            mem64[stack + frame.last_dot] = tmp
                            pos += 1
                            tmp = mem64[stack + frame.k_len]
                            tmp += 1
                            mem64[stack + frame.k_len] = tmp
                        end
                    end

                    tmp = mem64[stack + frame.k_len]
                    if tmp == 0 then
                        break
                    end
                    tmp = mem64[stack + frame.last_dot]
                    if tmp ~= 0 then
                        break
                    end

                    // 2. Skip horizontal whitespace and expect '='
                    while pos <u len do
                        cb = mem8[src + pos]
                        if cb == 32 then
                            pos += 1
                        elseif cb == 9 then
                            pos += 1
                        else
                            break
                        end
                    end
                    if pos >=u len then
                        break
                    end
                    cb = mem8[src + pos]
                    if cb ~= 61 then
                        break
                    end
                    pos += 1

                    // 3. Skip horizontal whitespace before value
                    while pos <u len do
                        cb = mem8[src + pos]
                        if cb == 32 then
                            pos += 1
                        elseif cb == 9 then
                            pos += 1
                        else
                            break
                        end
                    end
                    if pos >=u len then
                        break
                    end

                    cb = mem8[src + pos]

                    // 4a. Basic string "..."
                    if cb == 34 then
                        pos += 1
                        mem64[stack + frame.v_start] = pos
                        tmp = 0
                        mem64[stack + frame.flags_loc] = tmp
                        while pos <u len do
                            cb = mem8[src + pos]
                            if cb == 34 then
                                tmp = pos
                                cb = mem64[stack + frame.v_start]
                                tmp -= cb
                                mem64[stack + frame.v_len] = tmp
                                pos += 1
                                tmp = 1
                                mem64[stack + frame.flags_loc] = tmp
                                break
                            elseif cb == 10 then
                                break
                            elseif cb == 13 then
                                break
                            elseif cb == 92 then
                                pos += 1
                                if pos >=u len then
                                    break
                                end
                                cb = mem8[src + pos]
                                if cb == 34 then
                                    pos += 1
                                elseif cb == 92 then
                                    pos += 1
                                elseif cb == 110 then
                                    pos += 1
                                elseif cb == 114 then
                                    pos += 1
                                elseif cb == 116 then
                                    pos += 1
                                else
                                    break
                                end
                            else
                                if cb <u 32 then
                                    if cb ~= 9 then
                                        break
                                    end
                                end
                                pos += 1
                            end
                        end
                        tmp = mem64[stack + frame.flags_loc]
                        if tmp == 0 then
                            break
                        end
                        a0 = src
                        a1 = len
                        a2 = pos
                        a3 = ln
                        invoke _toml_consume_eol
                        if r0 <s 0 then
                            break
                        end
                        pos = r0
                        ln = r1
                        tmp = TOML_KV_STR
                        mem64[stack + frame.res_kind] = tmp
                        break
                    end

                    // 4b. Literal string '...'
                    if cb == 39 then
                        pos += 1
                        mem64[stack + frame.v_start] = pos
                        tmp = 0
                        mem64[stack + frame.flags_loc] = tmp
                        while pos <u len do
                            cb = mem8[src + pos]
                            if cb == 39 then
                                tmp = pos
                                cb = mem64[stack + frame.v_start]
                                tmp -= cb
                                mem64[stack + frame.v_len] = tmp
                                pos += 1
                                tmp = 1
                                mem64[stack + frame.flags_loc] = tmp
                                break
                            elseif cb == 10 then
                                break
                            elseif cb == 13 then
                                break
                            else
                                pos += 1
                            end
                        end
                        tmp = mem64[stack + frame.flags_loc]
                        if tmp == 0 then
                            break
                        end
                        a0 = src
                        a1 = len
                        a2 = pos
                        a3 = ln
                        invoke _toml_consume_eol
                        if r0 <s 0 then
                            break
                        end
                        pos = r0
                        ln = r1
                        tmp = TOML_KV_STR
                        mem64[stack + frame.res_kind] = tmp
                        break
                    end

                    // 4c. Boolean: true
                    if cb == 116 then
                        tmp = pos
                        tmp += 4
                        if tmp >u len then
                            break
                        end
                        cb = mem8[src + pos]
                        if cb ~= 116 then
                            break
                        end
                        tmp = pos
                        tmp += 1
                        cb = mem8[src + tmp]
                        if cb ~= 114 then
                            break
                        end
                        tmp += 1
                        cb = mem8[src + tmp]
                        if cb ~= 117 then
                            break
                        end
                        tmp += 1
                        cb = mem8[src + tmp]
                        if cb ~= 101 then
                            break
                        end
                        pos += 4
                        a0 = src
                        a1 = len
                        a2 = pos
                        a3 = ln
                        invoke _toml_consume_eol
                        if r0 <s 0 then
                            break
                        end
                        pos = r0
                        ln = r1
                        tmp = 1
                        mem64[stack + frame.int_acc] = tmp
                        tmp = TOML_KV_BOOL
                        mem64[stack + frame.res_kind] = tmp
                        break
                    end

                    // 4d. Boolean: false
                    if cb == 102 then
                        tmp = pos
                        tmp += 5
                        if tmp >u len then
                            break
                        end
                        tmp = pos
                        tmp += 1
                        cb = mem8[src + tmp]
                        if cb ~= 97 then
                            break
                        end
                        tmp += 1
                        cb = mem8[src + tmp]
                        if cb ~= 108 then
                            break
                        end
                        tmp += 1
                        cb = mem8[src + tmp]
                        if cb ~= 115 then
                            break
                        end
                        tmp += 1
                        cb = mem8[src + tmp]
                        if cb ~= 101 then
                            break
                        end
                        pos += 5
                        a0 = src
                        a1 = len
                        a2 = pos
                        a3 = ln
                        invoke _toml_consume_eol
                        if r0 <s 0 then
                            break
                        end
                        pos = r0
                        ln = r1
                        tmp = 0
                        mem64[stack + frame.int_acc] = tmp
                        tmp = TOML_KV_BOOL
                        mem64[stack + frame.res_kind] = tmp
                        break
                    end

                    // 4e. Integer: optional sign, hex 0x..., or decimal with '_'
                    // flags_loc bit 0 = neg, bit 1 = had_sign
                    tmp = 0
                    if cb == 45 then
                        tmp = 3
                        pos += 1
                    elseif cb == 43 then
                        tmp = 2
                        pos += 1
                    end
                    mem64[stack + frame.flags_loc] = tmp

                    if pos >=u len then
                        break
                    end

                    // Check for 0x / 0X hex prefix (only if unsigned)
                    a2 = 0
                    if tmp == 0 then
                        cb = mem8[src + pos]
                        if cb == 48 then
                            tmp = pos
                            tmp += 1
                            if tmp <u len then
                                cb = mem8[src + tmp]
                                if cb == 120 then
                                    a2 = 1
                                elseif cb == 88 then
                                    a2 = 1
                                end
                            end
                        end
                    end

                    if a2 ~= 0 then
                        // Hex integer
                        pos += 2
                        a0 = 0          // acc
                        a1 = 0          // digits
                        a3 = 1          // last_us (reject leading '_')
                        while pos <u len do
                            cb = mem8[src + pos]
                            if cb == 95 then
                                if a3 ~= 0 then
                                    a3 = 1
                                    break
                                end
                                a3 = 1
                                pos += 1
                            elseif cb >=u 48 then
                                if cb <=u 57 then
                                    cb -= 48
                                    a0 <<= 4
                                    a0 |= cb
                                    a1 += 1
                                    a3 = 0
                                    pos += 1
                                elseif cb >=u 65 then
                                    if cb <=u 70 then
                                        cb -= 55
                                        a0 <<= 4
                                        a0 |= cb
                                        a1 += 1
                                        a3 = 0
                                        pos += 1
                                    elseif cb >=u 97 then
                                        if cb <=u 102 then
                                            cb -= 87
                                            a0 <<= 4
                                            a0 |= cb
                                            a1 += 1
                                            a3 = 0
                                            pos += 1
                                        else
                                            break
                                        end
                                    else
                                        break
                                    end
                                else
                                    break
                                end
                            else
                                break
                            end
                        end
                        if a1 == 0 then
                            break
                        end
                        if a3 ~= 0 then
                            break
                        end
                        mem64[stack + frame.int_acc] = a0
                    else
                        // Decimal integer
                        a0 = 0          // acc
                        a1 = 0          // digits
                        a3 = 1          // last_us (reject leading '_')
                        while pos <u len do
                            cb = mem8[src + pos]
                            if cb == 95 then
                                if a3 ~= 0 then
                                    a3 = 1
                                    break
                                end
                                a3 = 1
                                pos += 1
                            elseif cb >=u 48 then
                                if cb <=u 57 then
                                    cb -= 48
                                    tmp = a0
                                    a0 <<= 3
                                    tmp <<= 1
                                    a0 += tmp
                                    a0 += cb
                                    a1 += 1
                                    a3 = 0
                                    pos += 1
                                else
                                    break
                                end
                            else
                                break
                            end
                        end
                        if a1 == 0 then
                            break
                        end
                        if a3 ~= 0 then
                            break
                        end
                        tmp = mem64[stack + frame.flags_loc]
                        tmp &= 1
                        if tmp ~= 0 then
                            a0 = -a0
                        end
                        mem64[stack + frame.int_acc] = a0
                    end

                    a0 = src
                    a1 = len
                    a2 = pos
                    a3 = ln
                    invoke _toml_consume_eol
                    if r0 <s 0 then
                        break
                    end
                    pos = r0
                    ln = r1
                    tmp = TOML_KV_INT
                    mem64[stack + frame.res_kind] = tmp
                    break
                until tmp == tmp

                mem64[p + TomlParser.pos]  = pos
                mem64[p + TomlParser.line] = ln

                cb = mem64[stack + frame.res_kind]
                mem64[ev + TomlEvent.kind] = cb
                if cb >s 0 then
                    tmp = mem64[stack + frame.k_start]
                    tmp += src
                    mem64[ev + TomlEvent.key_ptr] = tmp
                    tmp = mem64[stack + frame.k_len]
                    mem64[ev + TomlEvent.key_len] = tmp
                    if cb == TOML_KV_STR then
                        tmp = mem64[stack + frame.v_start]
                        tmp += src
                        mem64[ev + TomlEvent.val_ptr] = tmp
                        tmp = mem64[stack + frame.v_len]
                        mem64[ev + TomlEvent.val_len] = tmp
                    else
                        tmp = mem64[stack + frame.int_acc]
                        mem64[ev + TomlEvent.int_val] = tmp
                    end
                end
                r0 = cb
            end
            ret
        end
end
