// tools/hydro/interop.asm — Zero-drift Kyogre .asm import path resolution & `// hydro: function` scanner
// Pure portable Kyogre assembly (do portable, frame, contract; never uses abi.s5).

INTEROP_SCOPE_CLOSED = 0xfff

// ---- Contracts ----

contract is_ident_start
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

contract is_ident_cont
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

contract skip_ws
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract copy_bytes
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract try_open_import
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_net 0
end

contract lookup_mod_member
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract parse_sig_type
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_net 0
end

contract parse_hydro_line
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract is_tight_clobber_tok
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_net 0
end

contract scan_contract_clobbers
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract load_import
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

// ---- String Constants ----

s_hydro_pfx:      byte "hydro:", 0
s_function_kw:    byte "function", 0
s_const_kw:       byte "const", 0
s_dotdot:         byte "../", 0
s_contract_kw:    byte "contract", 0
s_end_kw:         byte "end", 0
s_clobbers_kw:    byte "clobbers", 0
s_outputs_kw:     byte "outputs", 0
s_none_tok:       byte "none", 0
s_flags_tok:      byte "flags", 0
s_abi_arg_pfx:    byte "abi.arg", 0
s_abi_ret_pfx:    byte "abi.ret", 0
s_abi_t_pfx:      byte "abi.t", 0
s_x10_tok:        byte "x10", 0
s_rax_tok:        byte "rax", 0
s_rcx_tok:        byte "rcx", 0
s_rdx_tok:        byte "rdx", 0
s_rsi_tok:        byte "rsi", 0
s_rdi_tok:        byte "rdi", 0
s_r8_tok:         byte "r8", 0
s_r9_tok:         byte "r9", 0
s_r10_tok:        byte "r10", 0
s_r11_tok:        byte "r11", 0

m_import_open:    byte "cannot open imported .asm file", 0
m_dup_import_sym: byte "duplicate imported function in module", 0
m_bad_sig:        byte "malformed '// hydro: function' signature", 0
m_sig_too_many:   byte "imported function exceeds maximum of 6 parameters", 0
m_sig_unk_type:   byte "unknown type in '// hydro: function' signature", 0

align 4

// ---- Character & Buffer Helpers ----

// is_ident_start(cbyte: arg0) -> bool: ret0
is_ident_start:
    do
        let cbyte @ abi.arg0, r0 @ abi.ret0
        if cbyte >=u 'a' then
            if cbyte <=u 'z' then
                r0 = 1
                ret
            end
        end
        if cbyte >=u 'A' then
            if cbyte <=u 'Z' then
                r0 = 1
                ret
            end
        end
        if cbyte == '_' then
            r0 = 1
            ret
        end
        r0 = 0
        ret
    end

// is_ident_cont(cbyte: arg0) -> bool: ret0
is_ident_cont:
    do
        let cbyte @ abi.arg0, r0 @ abi.ret0
        if cbyte >=u 'a' then
            if cbyte <=u 'z' then
                r0 = 1
                ret
            end
        end
        if cbyte >=u 'A' then
            if cbyte <=u 'Z' then
                r0 = 1
                ret
            end
        end
        if cbyte >=u '0' then
            if cbyte <=u '9' then
                r0 = 1
                ret
            end
        end
        if cbyte == '_' then
            r0 = 1
            ret
        end
        r0 = 0
        ret
    end

// skip_ws(p: arg0, end_p: arg1) -> new_p: ret0
skip_ws:
    do
        let p @ abi.arg0, endp @ abi.arg1, r0 @ abi.ret0, cbyte @ abi.t0
        while p <u endp do
            cbyte = mem8[p]
            if cbyte == ' ' then
                p += 1
            elseif cbyte == 9 then
                p += 1
            else
                break
            end
        end
        r0 := p
        ret
    end

// copy_bytes(dst: arg0, src: arg1, len: arg2) -> end_dst: ret0
copy_bytes:
    do
        let dst @ abi.arg0, src @ abi.arg1, len @ abi.arg2, r0 @ abi.ret0, cbyte @ abi.t0
        while len ~= 0 do
            cbyte = mem8[src]
            mem8[dst] = cbyte
            dst += 1
            src += 1
            len -= 1
        end
        r0 := dst
        ret
    end

// ---- Deterministic Path Resolution ----

// try_open_import(path_ptr: arg0, path_len: arg1) -> (buf: ret0, len: ret1)
// Order:
//   1. Literal / CWD-relative path
//   2. Relative to input .hydro directory, then walking up parent directories of src_path
//   3. ../<path>, ../../<path>, ../../../<path> relative to CWD
try_open_import:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ptr @ abi.s0, s_len @ abi.s1, s_buf @ abi.s2, s_src @ abi.s3, s_idx @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pbuf: u8[512]), align 16
            s_ptr := a0
            s_len := a1
            addr_stack @s_buf, frame.pbuf

            if s_len == 0 then
                r0 = 0
                r1 = 0
                goto .ret
            end
            if s_len >=u 500 then
                r0 = 0
                r1 = 0
                goto .ret
            end

            // 1. Literal / CWD path
            a0 := s_buf
            a1 := s_ptr
            a2 := s_len
            invoke copy_bytes
            t0 = 0
            mem8[r0] = t0
            a0 := s_buf
            invoke sys.read_file
            if r0 ~= 0 then
                goto .ret
            end

            // 2. Relative to src_path dir and its ancestor dirs
            s_src = mem64[state + defs.State.src_path]
            if s_src ~= 0 then
                a0 := s_src
                invoke sys.strlen
                s_idx := r0
            .dir_loop:
                if s_idx == 0 then
                    goto .try_up
                end
                s_idx -= 1
                t0 = mem8[s_src + s_idx]
                if t0 == '/' then
                    t1 := s_idx
                    t1 += 1
                    t1 += s_len
                    if t1 <u 511 then
                        a0 := s_buf
                        a1 := s_src
                        a2 := s_idx
                        a2 += 1
                        invoke copy_bytes
                        a0 := r0
                        a1 := s_ptr
                        a2 := s_len
                        invoke copy_bytes
                        t0 = 0
                        mem8[r0] = t0
                        a0 := s_buf
                        invoke sys.read_file
                        if r0 ~= 0 then
                            goto .ret
                        end
                    end
                end
                goto .dir_loop
            end

            // 3. Try ../, ../../, ../../../ from CWD
        .try_up:
            s_idx = 1
        .up_loop:
            if s_idx >u 3 then
                r0 = 0
                r1 = 0
                goto .ret
            end
            t0 := s_idx
            t0 <<= 1
            t0 += s_idx
            t0 += s_len
            if t0 <u 511 then
                s_src := s_buf
                t1 := s_idx
                while t1 ~= 0 do
                    a0 := s_src
                    addr.near @a1, s_dotdot
                    a2 = 3
                    invoke copy_bytes
                    s_src := r0
                    t1 -= 1
                end
                a0 := s_src
                a1 := s_ptr
                a2 := s_len
                invoke copy_bytes
                t0 = 0
                mem8[r0] = t0
                a0 := s_buf
                invoke sys.read_file
                if r0 ~= 0 then
                    goto .ret
                end
            end
            s_idx += 1
            goto .up_loop

        .ret:
        end
        ret
    end

// ---- Module Member Lookup ----

// lookup_mod_member(mod_sym_id: arg0, name_ptr: arg1, name_len: arg2) -> sym_id: ret0
lookup_mod_member:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let s_ptr @ abi.s0, s_len @ abi.s1, s_cur @ abi.s2, s_sp @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_ptr := a1
            s_len := a2
            invoke sema.sym_ptr
            s_cur = mem64[r0 + defs.Sym.val]
        .loop:
            if s_cur == 0 then
                r0 = 0
                goto .ret
            end
            a0 := s_cur
            invoke sema.sym_ptr
            s_sp := r0
            a0 := s_ptr
            a1 := s_len
            a2 = mem64[s_sp + defs.Sym.name_ptr]
            a3 = mem64[s_sp + defs.Sym.name_len]
            invoke sys.streq_slice
            if r0 ~= 0 then
                r0 := s_cur
                goto .ret
            end
            s_cur:32 = mem32[s_sp + defs.Sym.next_field]
            goto .loop
        .ret:
        end
        ret
    end

// ---- Signature Type Parser ----

// parse_sig_type(p: arg0, end_p: arg1, line: arg2, allow_opaque: arg3) -> (tid: ret0, new_p: ret1)
parse_sig_type:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0
        let s_p @ abi.s0, s_end @ abi.s1, s_line @ abi.s2, s_const @ abi.s3, s_start @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(allow_op: u64), align 16
            s_end := a1
            s_line := a2
            mem64[stack + frame.allow_op] = a3
            invoke skip_ws
            s_p := r0
            if s_p >=u s_end then
                r0 = 0
                r1 := s_p
                goto .ret
            end

            t0 = mem8[s_p]
            if t0 == '*' then
                s_p += 1
                a0 := s_p
                a1 := s_end
                invoke skip_ws
                s_p := r0
                s_const = 0

                // Optional `const` keyword after '*'
                t0 := s_p
                t0 += 5
                if t0 <=u s_end then
                    a0 := s_p
                    a1 = 5
                    addr.near @a2, s_const_kw
                    invoke sys.streq_cstr
                    if r0 ~= 0 then
                        t0 := s_p
                        t0 += 5
                        if t0 == s_end then
                            s_const = 1
                            s_p := t0
                        else
                            a0 = mem8[t0]
                            invoke is_ident_cont
                            if r0 == 0 then
                                s_const = 1
                                s_p += 5
                            end
                        end
                    end
                end

                a0 := s_p
                a1 := s_end
                a2 := s_line
                a3 = 1
                invoke parse_sig_type
                s_p := r1
                if r0 == 0 then
                    r0 = 0
                    r1 := s_p
                    goto .ret
                end
                a0 := r0
                a1 := s_const
                a2 := s_line
                invoke sema.intern_ptr_type
                r1 := s_p
                goto .ret
            end

            // Named type (primitive or declared struct)
            a0 := t0
            invoke is_ident_start
            if r0 == 0 then
                a0 := s_line
                addr.near @a1, m_sig_unk_type
                invoke sys.diag_err
                r0 = 0
                r1 := s_p
                goto .ret
            end
            s_start := s_p
            s_p += 1
            while s_p <u s_end do
                a0 = mem8[s_p]
                invoke is_ident_cont
                if r0 == 0 then
                    break
                end
                s_p += 1
            end

            s_const := s_p
            s_const -= s_start
            a0 := s_start
            a1 := s_const
            invoke sema.resolve_prim_name
            if r0 ~= 0 then
                r1 := s_p
                goto .ret
            end

            a0 := s_start
            a1 := s_const
            invoke sema.lookup_sym
            if r0 ~= 0 then
                a0 := r0
                invoke sema.sym_ptr
                t0:32 = mem32[r0 + defs.Sym.kind]
                if t0 == defs.SYMK_STRUCT then
                    r0:32 = mem32[r0 + defs.Sym.type_id]
                    r1 := s_p
                    goto .ret
                end
            end

            t0 = mem64[stack + frame.allow_op]
            if t0 ~= 0 then
                // Opaque foreign .asm struct pointer target -> map pointee to u8 (*u8 / *const u8)
                r0 = defs.TY_ID_U8
                r1 := s_p
                goto .ret
            end

            a0 := s_line
            addr.near @a1, m_sig_unk_type
            invoke sys.diag_err
            r0 = 0
            r1 := s_p
        .ret:
        end
        ret
    end

// ---- Annotation Line Scanner ----

// parse_hydro_line(p: arg0, end_p: arg1, mod_sym_id: arg2, import_line: arg3)
// Matches: [ws] "//" [ws] "hydro:" [ws] "function" ws <name> "(" [params] ")" [":" (T | "(" T1 "," T2 ")")]
parse_hydro_line:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_p @ abi.s0, s_end @ abi.s1, s_mod @ abi.s2, s_line @ abi.s3, s_tmp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fn_ptr: u64, fn_len: u64, phead: u64, ptail: u64, pidx: u64, pn_ptr: u64, pn_len: u64, ptid: u64, ret1: u64, ret2: u64, fn_nid: u64), align 16
            s_end := a1
            s_mod := a2
            s_line := a3
            invoke skip_ws
            s_p := r0

            // Must start with "//"
            t0 := s_p
            t0 += 2
            if t0 >u s_end then
                goto .ret
            end
            t0 = mem8[s_p]
            if t0 ~= '/' then
                goto .ret
            end
            t0 = mem8[s_p + 1]
            if t0 ~= '/' then
                goto .ret
            end
            s_p += 2

            // Skip ws and match "hydro:"
            a0 := s_p
            a1 := s_end
            invoke skip_ws
            s_p := r0
            t0 := s_p
            t0 += 6
            if t0 >u s_end then
                goto .ret
            end
            a0 := s_p
            a1 = 6
            addr.near @a2, s_hydro_pfx
            invoke sys.streq_cstr
            if r0 == 0 then
                goto .ret
            end
            s_p += 6

            // Skip ws and match "function" followed by ws
            a0 := s_p
            a1 := s_end
            invoke skip_ws
            s_p := r0
            t0 := s_p
            t0 += 9
            if t0 >u s_end then
                goto .ret
            end
            a0 := s_p
            a1 = 8
            addr.near @a2, s_function_kw
            invoke sys.streq_cstr
            if r0 == 0 then
                goto .ret
            end
            t0 = mem8[s_p + 8]
            if t0 ~= ' ' then
                if t0 ~= 9 then
                    goto .ret
                end
            end
            s_p += 9

            // Parse function name
            a0 := s_p
            a1 := s_end
            invoke skip_ws
            s_p := r0
            if s_p >=u s_end then
                goto .bad_sig
            end
            a0 = mem8[s_p]
            invoke is_ident_start
            if r0 == 0 then
                goto .bad_sig
            end
            s_tmp := s_p
            s_p += 1
            while s_p <u s_end do
                a0 = mem8[s_p]
                invoke is_ident_cont
                if r0 == 0 then
                    break
                end
                s_p += 1
            end
            mem64[stack + frame.fn_ptr] = s_tmp
            t0 := s_p
            t0 -= s_tmp
            mem64[stack + frame.fn_len] = t0

            // Reject duplicate symbol in this module
            a0 := s_mod
            a1 := s_tmp
            a2 := t0
            invoke lookup_mod_member
            if r0 ~= 0 then
                a0 := s_line
                addr.near @a1, m_dup_import_sym
                invoke sys.diag_err
                goto .ret
            end

            // Expect '('
            a0 := s_p
            a1 := s_end
            invoke skip_ws
            s_p := r0
            if s_p >=u s_end then
                goto .bad_sig
            end
            t0 = mem8[s_p]
            if t0 ~= '(' then
                goto .bad_sig
            end
            s_p += 1

            t0 = 0
            mem64[stack + frame.phead] = t0
            mem64[stack + frame.ptail] = t0
            mem64[stack + frame.pidx] = t0

            // Parse 0..6 params
        .prm_loop:
            a0 := s_p
            a1 := s_end
            invoke skip_ws
            s_p := r0
            if s_p >=u s_end then
                goto .bad_sig
            end
            t0 = mem8[s_p]
            if t0 == ')' then
                s_p += 1
                goto .prm_done
            end

            // Param name
            a0 := t0
            invoke is_ident_start
            if r0 == 0 then
                goto .bad_sig
            end
            s_tmp := s_p
            s_p += 1
            while s_p <u s_end do
                a0 = mem8[s_p]
                invoke is_ident_cont
                if r0 == 0 then
                    break
                end
                s_p += 1
            end
            mem64[stack + frame.pn_ptr] = s_tmp
            t0 := s_p
            t0 -= s_tmp
            mem64[stack + frame.pn_len] = t0

            // Expect ':'
            a0 := s_p
            a1 := s_end
            invoke skip_ws
            s_p := r0
            if s_p >=u s_end then
                goto .bad_sig
            end
            t0 = mem8[s_p]
            if t0 ~= ':' then
                goto .bad_sig
            end
            s_p += 1

            // Param type
            a0 := s_p
            a1 := s_end
            a2 := s_line
            a3 = 0
            invoke parse_sig_type
            s_p := r1
            if r0 == 0 then
                goto .ret
            end
            mem64[stack + frame.ptid] = r0

            // Allocate synthetic NK_PARAM node
            a0 = defs.NK_PARAM
            a1 := s_line
            invoke parser.alloc_node
            s_tmp := r0
            if s_tmp ~= 0 then
                a0 := s_tmp
                invoke parser.node_ptr
                t0 = mem64[stack + frame.ptid]
                mem32[r0 + defs.AstNode.type_id] = t0:32
                t0 = mem64[stack + frame.pn_ptr]
                mem64[r0 + defs.AstNode.ptr] = t0
                t0 = mem64[stack + frame.pn_len]
                mem64[r0 + defs.AstNode.len] = t0
                t0 = mem64[stack + frame.pidx]
                mem64[r0 + defs.AstNode.val] = t0
                t0 += 1
                mem64[stack + frame.pidx] = t0

                t1 = mem64[stack + frame.phead]
                if t1 == 0 then
                    mem64[stack + frame.phead] = s_tmp
                    mem64[stack + frame.ptail] = s_tmp
                else
                    a0 = mem64[stack + frame.ptail]
                    invoke parser.node_ptr
                    mem32[r0 + defs.AstNode.next] = s_tmp:32
                    mem64[stack + frame.ptail] = s_tmp
                end
            end

            // Optional ',' or ')'
            a0 := s_p
            a1 := s_end
            invoke skip_ws
            s_p := r0
            if s_p >=u s_end then
                goto .bad_sig
            end
            t0 = mem8[s_p]
            if t0 == ',' then
                s_p += 1
                goto .prm_loop
            end
            if t0 == ')' then
                s_p += 1
                goto .prm_done
            end
            goto .bad_sig

        .prm_done:
            t0 = mem64[stack + frame.pidx]
            if t0 >u 6 then
                a0 := s_line
                addr.near @a1, m_sig_too_many
                invoke sys.diag_err
                goto .ret
            end

            // Optional return type: `: T` or `: (T1, T2)`
            t0 = defs.TY_ID_VOID
            mem64[stack + frame.ret1] = t0
            mem64[stack + frame.ret2] = t0

            a0 := s_p
            a1 := s_end
            invoke skip_ws
            s_p := r0
            if s_p <u s_end then
                t0 = mem8[s_p]
                if t0 == ':' then
                    s_p += 1
                    a0 := s_p
                    a1 := s_end
                    invoke skip_ws
                    s_p := r0
                    if s_p >=u s_end then
                        goto .bad_sig
                    end
                    t0 = mem8[s_p]
                    if t0 == '(' then
                        s_p += 1
                        a0 := s_p
                        a1 := s_end
                        a2 := s_line
                        a3 = 0
                        invoke parse_sig_type
                        s_p := r1
                        if r0 == 0 then
                            goto .ret
                        end
                        mem64[stack + frame.ret1] = r0
                        a0 := s_p
                        a1 := s_end
                        invoke skip_ws
                        s_p := r0
                        if s_p <u s_end then
                            t0 = mem8[s_p]
                            if t0 == ',' then
                                s_p += 1
                                a0 := s_p
                                a1 := s_end
                                a2 := s_line
                                a3 = 0
                                invoke parse_sig_type
                                s_p := r1
                                if r0 == 0 then
                                    goto .ret
                                end
                                mem64[stack + frame.ret2] = r0
                            end
                        end
                        a0 := s_p
                        a1 := s_end
                        invoke skip_ws
                        s_p := r0
                        if s_p >=u s_end then
                            goto .bad_sig
                        end
                        t0 = mem8[s_p]
                        if t0 ~= ')' then
                            goto .bad_sig
                        end
                    else
                        a0 := s_p
                        a1 := s_end
                        a2 := s_line
                        a3 = 0
                        invoke parse_sig_type
                        s_p := r1
                        if r0 == 0 then
                            goto .ret
                        end
                        mem64[stack + frame.ret1] = r0
                    end
                end
            end

            // Allocate synthetic NK_FUNC_DECL node
            a0 = defs.NK_FUNC_DECL
            a1 := s_line
            invoke parser.alloc_node
            mem64[stack + frame.fn_nid] = r0
            if r0 ~= 0 then
                a0 := r0
                invoke parser.node_ptr
                t0 = mem64[stack + frame.phead]
                mem32[r0 + defs.AstNode.a] = t0:32
                t0 = mem64[stack + frame.ret1]
                mem32[r0 + defs.AstNode.type_id] = t0:32
                t0 = defs.NFLG_EXTERN_ASM
                t1 = mem64[stack + frame.ret2]
                if t1 ~= defs.TY_ID_VOID then
                    t0 |= defs.NFLG_HAS_RET2
                end
                mem32[r0 + defs.AstNode.flags] = t0:32
                t0 = mem64[stack + frame.fn_ptr]
                mem64[r0 + defs.AstNode.ptr] = t0
                t0 = mem64[stack + frame.fn_len]
                mem64[r0 + defs.AstNode.len] = t0
            end

            // Allocate SYMK_IMPORT_FUNC and prepend to module's member list
            a0 = defs.SYMK_IMPORT_FUNC
            a1 = INTEROP_SCOPE_CLOSED
            a2 = mem64[stack + frame.fn_ptr]
            a3 = mem64[stack + frame.fn_len]
            a4 := s_line
            invoke sema.alloc_sym
            s_tmp := r0
            if s_tmp ~= 0 then
                a0 := s_tmp
                invoke sema.sym_ptr
                t0 = mem64[stack + frame.ret1]
                mem32[r0 + defs.Sym.type_id] = t0:32
                t0 = mem64[stack + frame.ret2]
                mem32[r0 + defs.Sym.ret2_type_id] = t0:32
                t0 = defs.SFLG_EXTERN_ASM
                t0 |= defs.SFLG_WIDE_CLOBBERS
                mem32[r0 + defs.Sym.flags] = t0:32
                mem32[r0 + defs.Sym.slot] = s_mod:32
                t0 = mem64[stack + frame.fn_nid]
                mem32[r0 + defs.Sym.node_id] = t0:32
                t0 = mem64[stack + frame.pidx]
                mem64[r0 + defs.Sym.val] = t0
                t0 = 0
                mem64[r0 + defs.Sym.aux] = t0

                // Prepend to mod_sym.val linked list
                s_p := r0
                a0 := s_mod
                invoke sema.sym_ptr
                t0 = mem64[r0 + defs.Sym.val]
                mem32[s_p + defs.Sym.next_field] = t0:32
                mem64[r0 + defs.Sym.val] = s_tmp
            end
            goto .ret

        .bad_sig:
            a0 := s_line
            addr.near @a1, m_bad_sig
            invoke sys.diag_err
        .ret:
        end
        ret
    end

// ---- Imported .asm Contract Clobber Tightness Scanner (Issue #48) ----

// is_tight_clobber_tok(ptr: arg0, len: arg1) -> bool: ret0
// Returns 1 iff token is within the tight portable GP clobber set:
//   none, flags, abi.arg0..5, abi.ret0..1, abi.t0..1,
//   x0..x5, x9, x10 (aapcs64), rax, rcx, rdx, rsi, rdi, r8..r11 (sysv_x64).
is_tight_clobber_tok:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, t0 @ abi.t0
        let s_ptr @ abi.s0, s_len @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_ptr := a0
            s_len := a1

            // x0..x5, x9 (2-char aapcs64 tight GP regs)
            if s_len == 2 then
                t0 = mem8[s_ptr]
                if t0 == 'x' then
                    t0 = mem8[s_ptr + 1]
                    if t0 >=u '0' then
                        if t0 <=u '5' then
                            r0 = 1
                            goto .ret
                        end
                    end
                    if t0 == '9' then
                        r0 = 1
                        goto .ret
                    end
                end
            end

            // abi.arg0..5 and abi.ret0..1 (8-char portable aliases)
            if s_len == 8 then
                a0 := s_ptr
                a1 = 7
                addr.near @a2, s_abi_arg_pfx
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    t0 = mem8[s_ptr + 7]
                    if t0 >=u '0' then
                        if t0 <=u '5' then
                            r0 = 1
                            goto .ret
                        end
                    end
                end
                a0 := s_ptr
                a1 = 7
                addr.near @a2, s_abi_ret_pfx
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    t0 = mem8[s_ptr + 7]
                    if t0 == '0' then
                        r0 = 1
                        goto .ret
                    end
                    if t0 == '1' then
                        r0 = 1
                        goto .ret
                    end
                end
            end

            // abi.t0..1 (6-char portable aliases)
            if s_len == 6 then
                a0 := s_ptr
                a1 = 5
                addr.near @a2, s_abi_t_pfx
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    t0 = mem8[s_ptr + 5]
                    if t0 == '0' then
                        r0 = 1
                        goto .ret
                    end
                    if t0 == '1' then
                        r0 = 1
                        goto .ret
                    end
                end
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_none_tok
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_flags_tok
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_x10_tok
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_rax_tok
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_rcx_tok
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_rdx_tok
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_rsi_tok
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_rdi_tok
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_r8_tok
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_r9_tok
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_r10_tok
            invoke sys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_r11_tok
            invoke sys.streq_cstr
        .ret:
        end
        ret
    end

// scan_contract_clobbers(buf: arg0, end: arg1, mod_sym: arg2)
scan_contract_clobbers:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_cur @ abi.s0, s_end @ abi.s1, s_mod @ abi.s2, s_p @ abi.s3, s_lend @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cur_sym: u64, wstart: u64, wlen: u64, tstart: u64), align 16
            s_cur := a0
            s_end := a1
            s_mod := a2
            t0 = 0
            mem64[stack + frame.cur_sym] = t0

        .line_loop:
            if s_cur >=u s_end then
                goto .finalize
            end
            s_p := s_cur
            while s_cur <u s_end do
                t0 = mem8[s_cur]
                if t0 == 10 then
                    break
                end
                s_cur += 1
            end
            s_lend := s_cur
            if s_cur <u s_end then
                s_cur += 1
            end
            if s_lend >u s_p then
                t0 = mem8[s_lend - 1]
                if t0 == 13 then
                    s_lend -= 1
                end
            end

            // Strip trailing '//' comment from [s_p, s_lend)
            t0 := s_p
            while t0 <u s_lend do
                t1 = mem8[t0]
                if t1 == '/' then
                    t1 := t0
                    t1 += 1
                    if t1 <u s_lend then
                        t1 = mem8[t1]
                        if t1 == '/' then
                            s_lend := t0
                            break
                        end
                    end
                end
                t0 += 1
            end

            // Skip leading whitespace
            a0 := s_p
            a1 := s_lend
            invoke skip_ws
            s_p := r0
            if s_p >=u s_lend then
                goto .line_loop
            end

            // Read first word
            mem64[stack + frame.wstart] = s_p
            while s_p <u s_lend do
                t0 = mem8[s_p]
                if t0 == ' ' then
                    break
                end
                if t0 == 9 then
                    break
                end
                s_p += 1
            end
            t0 := s_p
            t1 = mem64[stack + frame.wstart]
            t0 -= t1
            mem64[stack + frame.wlen] = t0

            t0 = mem64[stack + frame.cur_sym]
            if t0 == 0 then
                // Outside a tracked contract: check for `contract <name>`
                a0 = mem64[stack + frame.wstart]
                a1 = mem64[stack + frame.wlen]
                addr.near @a2, s_contract_kw
                invoke sys.streq_cstr
                if r0 == 0 then
                    goto .line_loop
                end
                a0 := s_p
                a1 := s_lend
                invoke skip_ws
                s_p := r0
                if s_p >=u s_lend then
                    goto .line_loop
                end
                mem64[stack + frame.wstart] = s_p
                while s_p <u s_lend do
                    a0 = mem8[s_p]
                    invoke is_ident_cont
                    if r0 == 0 then
                        break
                    end
                    s_p += 1
                end
                a1 = mem64[stack + frame.wstart]
                a2 := s_p
                a2 -= a1
                if a2 == 0 then
                    goto .line_loop
                end
                a0 := s_mod
                invoke lookup_mod_member
                if r0 ~= 0 then
                    mem64[stack + frame.cur_sym] = r0
                    a0 := r0
                    invoke sema.sym_ptr
                    t0 = mem64[r0 + defs.Sym.aux]
                    t0 |= 1
                    mem64[r0 + defs.Sym.aux] = t0
                end
                goto .line_loop
            end

            // Inside a tracked contract: check for `end`, `clobbers`, or `outputs`
            a0 = mem64[stack + frame.wstart]
            a1 = mem64[stack + frame.wlen]
            addr.near @a2, s_end_kw
            invoke sys.streq_cstr
            if r0 ~= 0 then
                t0 = 0
                mem64[stack + frame.cur_sym] = t0
                goto .line_loop
            end

            a0 = mem64[stack + frame.wstart]
            a1 = mem64[stack + frame.wlen]
            addr.near @a2, s_clobbers_kw
            invoke sys.streq_cstr
            if r0 == 0 then
                a0 = mem64[stack + frame.wstart]
                a1 = mem64[stack + frame.wlen]
                addr.near @a2, s_outputs_kw
                invoke sys.streq_cstr
                if r0 == 0 then
                    goto .line_loop
                end
            end

            // Parse comma-separated register/alias tokens on the rest of the line
        .tok_loop:
            a0 := s_p
            a1 := s_lend
            invoke skip_ws
            s_p := r0
            if s_p >=u s_lend then
                goto .line_loop
            end
            mem64[stack + frame.tstart] = s_p
            while s_p <u s_lend do
                t0 = mem8[s_p]
                if t0 == ',' then
                    break
                end
                if t0 == ' ' then
                    break
                end
                if t0 == 9 then
                    break
                end
                s_p += 1
            end
            a0 = mem64[stack + frame.tstart]
            a1 := s_p
            a1 -= a0
            if a1 >u 0 then
                invoke is_tight_clobber_tok
                if r0 == 0 then
                    a0 = mem64[stack + frame.cur_sym]
                    invoke sema.sym_ptr
                    t0 = mem64[r0 + defs.Sym.aux]
                    t0 |= 2
                    mem64[r0 + defs.Sym.aux] = t0
                end
            end
            a0 := s_p
            a1 := s_lend
            invoke skip_ws
            s_p := r0
            if s_p <u s_lend then
                t0 = mem8[s_p]
                if t0 == ',' then
                    s_p += 1
                end
            end
            goto .tok_loop

        .finalize:
            // Clear SFLG_WIDE_CLOBBERS on any imported func whose contracts were all tight
            a0 := s_mod
            invoke sema.sym_ptr
            s_p = mem64[r0 + defs.Sym.val]
            while s_p ~= 0 do
                a0 := s_p
                invoke sema.sym_ptr
                t0 = mem64[r0 + defs.Sym.aux]
                if t0 == 1 then
                    t1:32 = mem32[r0 + defs.Sym.flags]
                    t1 &= ~defs.SFLG_WIDE_CLOBBERS
                    mem32[r0 + defs.Sym.flags] = t1:32
                end
                t0 = 0
                mem64[r0 + defs.Sym.aux] = t0
                s_p:32 = mem32[r0 + defs.Sym.next_field]
            end
        end
        ret
    end

// ---- Exported Entry Point ----

// load_import(import_node_id: arg0, mod_sym_id: arg1)
load_import:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0
        let s_mod @ abi.s0, s_line @ abi.s1, s_cur @ abi.s2, s_end @ abi.s3, s_lstart @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf_start: u64), align 16
            s_mod := a1
            invoke parser.node_ptr
            s_line:32 = mem32[r0 + defs.AstNode.line]
            a1 = mem64[r0 + defs.AstNode.len]
            a0 = mem64[r0 + defs.AstNode.ptr]
            invoke try_open_import
            if r0 == 0 then
                a0 := s_line
                addr.near @a1, m_import_open
                invoke sys.diag_err
                goto .ret
            end

            mem64[stack + frame.buf_start] = r0
            s_cur := r0
            s_end := r0
            s_end += r1

        .line_loop:
            if s_cur >=u s_end then
                goto .scan_contracts
            end
            s_lstart := s_cur
            while s_cur <u s_end do
                t0 = mem8[s_cur]
                if t0 == 10 then
                    break
                end
                s_cur += 1
            end
            a1 := s_cur
            // Strip trailing '\r' if CRLF
            if a1 >u s_lstart then
                t0 = mem8[a1 - 1]
                if t0 == 13 then
                    a1 -= 1
                end
            end
            a0 := s_lstart
            a2 := s_mod
            a3 := s_line
            invoke parse_hydro_line

            if s_cur <u s_end then
                s_cur += 1
            end
            goto .line_loop

        .scan_contracts:
            a0 = mem64[stack + frame.buf_start]
            a1 := s_end
            a2 := s_mod
            invoke scan_contract_clobbers

        .ret:
        end
        ret
    end
