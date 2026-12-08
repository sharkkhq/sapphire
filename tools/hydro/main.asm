// tools/hydro/main.asm — Hydro CLI driver and compiler pipeline orchestration
// Portable across AArch64 (--target aapcs64) and x86-64 (--target sysv_x64).

// ---- Function Contracts ----

contract cstr_eq
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract cstr_prefix
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract write_output
    inputs    state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 160
    stack_net 0
end

contract try_std_cand
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_net 0
end

contract discover_std
    inputs    state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end

contract host_main
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

// ---- Helpers ----

align 4
// cstr_eq(arg0=a, arg1=b) -> ret0=1 if equal, 0 otherwise
cstr_eq:
    do
        let a @ abi.arg0, b @ abi.arg1, ca @ abi.arg2, cb @ abi.arg3
        let res @ abi.ret0
        repeat
            ca = mem8[a]
            cb = mem8[b]
            if ca:32 == cb:32 then
                if ca:32 == 0 then
                    res = 1
                    ret
                end
            else
                break
            end
            a += 1
            b += 1
        until ca:32 == 0
        res = 0
        ret
    end

align 4
// cstr_prefix(arg0=s, arg1=prefix) -> ret0=ptr after prefix if matched, 0 otherwise
cstr_prefix:
    do
        let s @ abi.arg0, p @ abi.arg1, ca @ abi.arg2, cb @ abi.arg3
        let res @ abi.ret0
        repeat
            cb = mem8[p]
            if cb:32 == 0 then
                res := s
                ret
            end
            ca = mem8[s]
            if ca:32 ~= cb:32 then
                break
            end
            s += 1
            p += 1
        until cb:32 == 0
        res = 0
        ret
    end

// write_output() -> ret0=0 on success, 1 on write error
write_output:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
        frame save abi.lr, align 16
            a0 = mem64[state + defs.State.out_path]
            a1 = mem64[state + defs.State.out_buf]
            a2 = mem64[state + defs.State.out_len]
            if a0 ~= 0 then
                invoke sys.write_file
                if res == 0 then
                    a0 = 2
                    addr.near @a1, .s_err_write
                    invoke sys.write_cstr
                    res = 1
                else
                    res = 0
                end
            else
                a0 = 1
                invoke sys.write_fd
                res = 0
            end
        end
        ret
    end
.s_err_write: byte "hydro: failed to write output file\n", 0

align 4
// try_std_cand(arg0=dir_ptr, arg1=dir_len, arg2=suffix_cstr) -> ret0=1 if found (sets State.std_dir)
try_std_cand:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_dir @ abi.s0, s_dlen @ abi.s1, s_suf @ abi.s2, s_buf @ abi.s3, s_blen @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pbuf: u8[1024], slen: u64), align 16
            s_dir := a0
            s_dlen := a1
            s_suf := a2
            addr_stack @s_buf, frame.pbuf

            a0 := s_suf
            invoke sys.strlen
            mem64[stack + frame.slen] = r0

            // Check total length: dir_len + slen + 14 ("/abi/linux.asm") + 1 <= 1024
            s_blen := s_dlen
            s_blen += r0
            t0 := s_blen
            t0 += 16
            if t0 >u 1024 then
                r0 = 0
                goto .ret
            end

            // Copy dir_ptr[0..dir_len) + suffix
            a0 := s_buf
            a1 := s_dir
            a2 := s_dlen
            invoke interop.copy_bytes
            a0 := r0
            a1 := s_suf
            a2 = mem64[stack + frame.slen]
            invoke interop.copy_bytes
            a0 := r0
            addr.near @a1, .s_probe_linux
            a2 = 14
            invoke interop.copy_bytes
            t0 = 0
            mem8[r0] = t0

            a0 := s_buf
            invoke sys.file_exists
            if r0 == 0 then
                goto .ret
            end

            // Found! Persist base candidate path in arena
            a0 := s_blen
            a0 += 1
            invoke sys.alloc
            s_dir := r0
            a0 := s_dir
            a1 := s_buf
            a2 := s_blen
            invoke interop.copy_bytes
            t0 = 0
            mem8[r0] = t0
            mem64[state + defs.State.std_dir] = s_dir
            r0 = 1
        .ret:
        end
        ret
    end
.s_probe_linux: byte "/abi/linux.asm", 0

align 4
// discover_std() — auto-resolve std/ relative to hydro binary if State.std_dir == 0
discover_std:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_buf @ abi.s0, s_dlen @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(ebuf: u8[512]), align 16
            t0 = mem64[state + defs.State.std_dir]
            if t0 ~= 0 then
                goto .ret
            end
            addr_stack @s_buf, frame.ebuf
            a0 := s_buf
            a1 = 512
            invoke sys.readlink_exe
            if r0 == 0 then
                goto .ret
            end

            // Strip executable basename to obtain exe_dir
            s_dlen := r0
        .find_slash:
            if s_dlen == 0 then
                goto .ret
            end
            s_dlen -= 1
            t0 = mem8[s_buf + s_dlen]
            if t0 ~= '/' then
                goto .find_slash
            end

            // 1. <exe_dir>/std
            a0 := s_buf
            a1 := s_dlen
            addr.near @a2, .s_suf_std
            invoke try_std_cand
            if r0 ~= 0 then
                goto .ret
            end

            // 2. <exe_dir>/../std
            a0 := s_buf
            a1 := s_dlen
            addr.near @a2, .s_suf_up_std
            invoke try_std_cand
            if r0 ~= 0 then
                goto .ret
            end

            // 3. <exe_dir>/../share/kyogre/std
            a0 := s_buf
            a1 := s_dlen
            addr.near @a2, .s_suf_share_std
            invoke try_std_cand
        .ret:
        end
        ret
    end
.s_suf_std:       byte "/std", 0
.s_suf_up_std:    byte "/../std", 0
.s_suf_share_std: byte "/../share/kyogre/std", 0

// ---- CLI Entry ----

align 4
// host_main(arg0=argc, arg1=argv) -> ret0=exit_code
host_main:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_argc @ abi.s0, s_argv @ abi.s1, idx @ abi.s2, cur_arg @ abi.s3, root @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_p: u64, out_p: u64, abi_mode: u64, cmd_mode: u64), align 16
            s_argc = a0
            s_argv = a1

            // Initialize local CLI state
            a0 = 0
            mem64[stack + frame.src_p] = a0
            mem64[stack + frame.out_p] = a0
            mem64[stack + frame.abi_mode] = a0
            mem64[stack + frame.cmd_mode] = a0

            // Require at least 1 argument after program name
            if s_argc <s 2 then
                a0 = 2
                addr.near @a1, .s_usage
                invoke sys.write_cstr
                r0 = 1
                goto .done
            end

            // Parse subcommand or --help / -h
            cur_arg = mem64[s_argv + 8]
            a0 = cur_arg
            addr.near @a1, .s_flag_help
            invoke cstr_eq
            if r0 ~= 0 then
                a0 = 1
                addr.near @a1, .s_usage
                invoke sys.write_cstr
                r0 = 0
                goto .done
            end
            a0 = cur_arg
            addr.near @a1, .s_flag_h
            invoke cstr_eq
            if r0 ~= 0 then
                a0 = 1
                addr.near @a1, .s_usage
                invoke sys.write_cstr
                r0 = 0
                goto .done
            end

            a0 = cur_arg
            addr.near @a1, .s_cmd_compile
            invoke cstr_eq
            if r0 ~= 0 then
                a0 = defs.CMD_COMPILE
                mem64[stack + frame.cmd_mode] = a0
            else
                a0 = cur_arg
                addr.near @a1, .s_cmd_lex
                invoke cstr_eq
                if r0 ~= 0 then
                    a0 = defs.CMD_LEX
                    mem64[stack + frame.cmd_mode] = a0
                else
                    a0 = cur_arg
                    addr.near @a1, .s_cmd_parse
                    invoke cstr_eq
                    if r0 ~= 0 then
                        a0 = defs.CMD_PARSE
                        mem64[stack + frame.cmd_mode] = a0
                    else
                        a0 = cur_arg
                        addr.near @a1, .s_cmd_check
                        invoke cstr_eq
                        if r0 ~= 0 then
                            a0 = defs.CMD_CHECK
                            mem64[stack + frame.cmd_mode] = a0
                        else
                            a0 = 2
                            addr.near @a1, .s_err_cmd
                            invoke sys.write_cstr
                            a0 = 2
                            addr.near @a1, .s_usage
                            invoke sys.write_cstr
                            r0 = 1
                            goto .done
                        end
                    end
                end
            end

            // Parse remaining CLI arguments (argv[2..argc-1])
            idx = 2
            while idx <s s_argc do
                cur_arg = mem64[s_argv + idx * 8]

                // -h / --help anywhere
                a0 = cur_arg
                addr.near @a1, .s_flag_help
                invoke cstr_eq
                if r0 ~= 0 then
                    a0 = 1
                    addr.near @a1, .s_usage
                    invoke sys.write_cstr
                    r0 = 0
                    goto .done
                end
                a0 = cur_arg
                addr.near @a1, .s_flag_h
                invoke cstr_eq
                if r0 ~= 0 then
                    a0 = 1
                    addr.near @a1, .s_usage
                    invoke sys.write_cstr
                    r0 = 0
                    goto .done
                end

                // -o / --output / --output=<file>
                a0 = cur_arg
                addr.near @a1, .s_flag_o
                invoke cstr_eq
                if r0 == 0 then
                    a0 = cur_arg
                    addr.near @a1, .s_flag_output
                    invoke cstr_eq
                end
                if r0 ~= 0 then
                    a0 = mem64[stack + frame.cmd_mode]
                    if a0 == defs.CMD_CHECK then
                        a0 = 2
                        addr.near @a1, .s_err_o_check
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    idx += 1
                    if idx >=s s_argc then
                        a0 = 2
                        addr.near @a1, .s_err_o_arg
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    a0 = mem64[s_argv + idx * 8]
                    mem64[stack + frame.out_p] = a0
                    idx += 1
                    continue
                end
                a0 = cur_arg
                addr.near @a1, .s_flag_output_eq
                invoke cstr_prefix
                if r0 ~= 0 then
                    cur_arg = r0
                    a0 = mem64[stack + frame.cmd_mode]
                    if a0 == defs.CMD_CHECK then
                        a0 = 2
                        addr.near @a1, .s_err_o_check
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    mem64[stack + frame.out_p] = cur_arg
                    idx += 1
                    continue
                end

                // -t / --target / --target=<portable|aapcs64|sysv_x64>
                a0 = cur_arg
                addr.near @a1, .s_flag_t
                invoke cstr_eq
                if r0 == 0 then
                    a0 = cur_arg
                    addr.near @a1, .s_flag_target
                    invoke cstr_eq
                end
                if r0 ~= 0 then
                    a0 = mem64[stack + frame.cmd_mode]
                    if a0 ~= defs.CMD_COMPILE then
                        a0 = 2
                        addr.near @a1, .s_err_target_cmd
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    idx += 1
                    if idx >=s s_argc then
                        a0 = 2
                        addr.near @a1, .s_err_target_arg
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    cur_arg = mem64[s_argv + idx * 8]
                    r0 = 1
                else
                    a0 = cur_arg
                    addr.near @a1, .s_flag_target_eq
                    invoke cstr_prefix
                    if r0 ~= 0 then
                        cur_arg = r0
                    end
                end
                if r0 ~= 0 then
                    a0 = mem64[stack + frame.cmd_mode]
                    if a0 ~= defs.CMD_COMPILE then
                        a0 = 2
                        addr.near @a1, .s_err_target_cmd
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    a0 = cur_arg
                    addr.near @a1, .s_abi_aapcs64
                    invoke cstr_eq
                    if r0 ~= 0 then
                        a0 = defs.ABI_AAPCS64
                        mem64[stack + frame.abi_mode] = a0
                    else
                        a0 = cur_arg
                        addr.near @a1, .s_abi_sysv_x64
                        invoke cstr_eq
                        if r0 ~= 0 then
                            a0 = defs.ABI_SYSV_X64
                            mem64[stack + frame.abi_mode] = a0
                        else
                            a0 = cur_arg
                            addr.near @a1, .s_abi_portable
                            invoke cstr_eq
                            if r0 ~= 0 then
                                a0 = defs.ABI_PORTABLE
                                mem64[stack + frame.abi_mode] = a0
                            else
                                a0 = 2
                                addr.near @a1, .s_err_target_val
                                invoke sys.write_cstr
                                r0 = 1
                                goto .done
                            end
                        end
                    end
                    idx += 1
                    continue
                end

                // -I <dir>, -I<dir>, --include <dir>, --include=<dir>
                a0 = cur_arg
                addr.near @a1, .s_flag_I
                invoke cstr_eq
                if r0 == 0 then
                    a0 = cur_arg
                    addr.near @a1, .s_flag_include
                    invoke cstr_eq
                end
                if r0 ~= 0 then
                    idx += 1
                    if idx >=s s_argc then
                        a0 = 2
                        addr.near @a1, .s_err_I_arg
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    cur_arg = mem64[s_argv + idx * 8]
                    r0 = 1
                else
                    a0 = cur_arg
                    addr.near @a1, .s_flag_include_eq
                    invoke cstr_prefix
                    if r0 ~= 0 then
                        cur_arg = r0
                    else
                        a0 = cur_arg
                        addr.near @a1, .s_flag_I
                        invoke cstr_prefix
                        if r0 ~= 0 then
                            a1 = mem8[r0]
                            if a1:32 ~= 0 then
                                cur_arg = r0
                            else
                                r0 = 0
                            end
                        end
                    end
                end
                if r0 ~= 0 then
                    a0 = mem64[state + defs.State.inc_len]
                    a1 = mem64[state + defs.State.inc_cap]
                    if a0 >=u a1 then
                        // Geometrically grow State.inc_dirs (no arbitrary -I cap)
                        a2 := a1
                        if a2 == 0 then
                            a2 = defs.INC_INIT_CAP
                        else
                            a2 <<= 1
                        end
                        mem64[state + defs.State.inc_cap] = a2
                        a0 := a2
                        a0 <<= 3
                        invoke sys.alloc
                        a2 := r0
                        a3 = mem64[state + defs.State.inc_dirs]
                        a1 = mem64[state + defs.State.inc_len]
                        t0 = 0
                        while t0 <u a1 do
                            t1 := t0
                            t1 <<= 3
                            a0 = mem64[a3 + t1]
                            mem64[a2 + t1] = a0
                            t0 += 1
                        end
                        mem64[state + defs.State.inc_dirs] = a2
                    end
                    a0 = mem64[state + defs.State.inc_len]
                    a1 := a0
                    a1 <<= 3
                    a2 = mem64[state + defs.State.inc_dirs]
                    mem64[a2 + a1] = cur_arg
                    a0 += 1
                    mem64[state + defs.State.inc_len] = a0
                    idx += 1
                    continue
                end

                // -S <dir>, --std <dir>, --std=<dir>
                a0 = cur_arg
                addr.near @a1, .s_flag_S
                invoke cstr_eq
                if r0 == 0 then
                    a0 = cur_arg
                    addr.near @a1, .s_flag_std
                    invoke cstr_eq
                end
                if r0 ~= 0 then
                    idx += 1
                    if idx >=s s_argc then
                        a0 = 2
                        addr.near @a1, .s_err_S_arg
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    cur_arg = mem64[s_argv + idx * 8]
                    mem64[state + defs.State.std_dir] = cur_arg
                    idx += 1
                    continue
                end
                a0 = cur_arg
                addr.near @a1, .s_flag_std_eq
                invoke cstr_prefix
                if r0 ~= 0 then
                    mem64[state + defs.State.std_dir] = r0
                    idx += 1
                    continue
                end

                // Reject unknown options starting with '-'
                a0 = mem8[cur_arg]
                if a0:32 == 45 then
                    a0 = 2
                    addr.near @a1, .s_err_opt
                    invoke sys.write_cstr
                    r0 = 1
                    goto .done
                end

                // Positional input file
                a0 = mem64[stack + frame.src_p]
                if a0 ~= 0 then
                    a0 = 2
                    addr.near @a1, .s_err_extra
                    invoke sys.write_cstr
                    r0 = 1
                    goto .done
                end
                mem64[stack + frame.src_p] = cur_arg
                idx += 1
            end

            // Require input file
            a0 = mem64[stack + frame.src_p]
            if a0 == 0 then
                a0 = 2
                addr.near @a1, .s_err_no_input
                invoke sys.write_cstr
                r0 = 1
                goto .done
            end

            // Store CLI configuration into global State
            mem64[state + defs.State.src_path] = a0
            a1 = mem64[stack + frame.out_p]
            mem64[state + defs.State.out_path] = a1
            a1 = mem64[stack + frame.abi_mode]
            mem64[state + defs.State.target_abi] = a1
            a1 = mem64[stack + frame.cmd_mode]
            mem64[state + defs.State.cmd_mode] = a1

            // Auto-discover std/ relative to hydro binary if -S/--std was not provided
            invoke discover_std

            // Read input source file
            a0 = mem64[state + defs.State.src_path]
            invoke sys.read_file
            if r0 == 0 then
                a0 = 2
                addr.near @a1, .s_err_read
                invoke sys.write_cstr
                r0 = 1
                goto .done
            end
            mem64[state + defs.State.src_ptr] = r0
            mem64[state + defs.State.src_len] = r1

            // Stage 1: Lex
            invoke lexer.lex_all
            if r0 == 0 then
                r0 = 1
                goto .done
            end
            a0 = mem64[state + defs.State.err_cnt]
            if a0 ~= 0 then
                r0 = 1
                goto .done
            end

            a0 = mem64[state + defs.State.cmd_mode]
            if a0 == defs.CMD_LEX then
                invoke lexer.dump_tokens
                invoke write_output
                goto .done
            end

            // Stage 2: Parse
            invoke parser.parse_module
            root = r0
            if root == 0 then
                r0 = 1
                goto .done
            end
            a0 = mem64[state + defs.State.err_cnt]
            if a0 ~= 0 then
                r0 = 1
                goto .done
            end
            mem64[state + defs.State.root_node] = root

            a0 = mem64[state + defs.State.cmd_mode]
            if a0 == defs.CMD_PARSE then
                a0 = root
                a1 = 0
                invoke parser.dump_ast
                invoke write_output
                goto .done
            end

            // Stage 3: Semantic Analysis
            a0 = root
            invoke sema.check_module
            if r0 == 0 then
                r0 = 1
                goto .done
            end
            a0 = mem64[state + defs.State.err_cnt]
            if a0 ~= 0 then
                r0 = 1
                goto .done
            end

            a0 = mem64[state + defs.State.cmd_mode]
            if a0 == defs.CMD_CHECK then
                a0 = 1
                addr.near @a1, .s_ok
                invoke sys.write_cstr
                r0 = 0
                goto .done
            end

            // Stage 4: Code Generation (Kyogre portable assembly)
            a0 = root
            invoke codegen.emit_module
            if r0 == 0 then
                r0 = 1
                goto .done
            end
            a0 = mem64[state + defs.State.err_cnt]
            if a0 ~= 0 then
                r0 = 1
                goto .done
            end

            // Write emitted .asm to output file or stdout
            invoke write_output

.done:
        end
        ret
    end

.s_flag_help:      byte "--help", 0
.s_flag_h:         byte "-h", 0
.s_flag_o:         byte "-o", 0
.s_flag_output:    byte "--output", 0
.s_flag_output_eq: byte "--output=", 0
.s_flag_t:         byte "-t", 0
.s_flag_target:    byte "--target", 0
.s_flag_target_eq: byte "--target=", 0
.s_flag_I:         byte "-I", 0
.s_flag_include:   byte "--include", 0
.s_flag_include_eq: byte "--include=", 0
.s_flag_S:         byte "-S", 0
.s_flag_std:       byte "--std", 0
.s_flag_std_eq:    byte "--std=", 0
.s_cmd_compile:    byte "compile", 0
.s_cmd_lex:        byte "lex", 0
.s_cmd_parse:      byte "parse", 0
.s_cmd_check:      byte "check", 0
.s_abi_aapcs64:    byte "aapcs64", 0
.s_abi_sysv_x64:   byte "sysv_x64", 0
.s_abi_portable:   byte "portable", 0
.s_ok:             byte "ok\n", 0
.s_err_cmd:        byte "hydro: unknown command\n", 0
.s_err_opt:        byte "hydro: unknown option\n", 0
.s_err_o_arg:      byte "hydro: missing argument for -o/--output\n", 0
.s_err_o_check:    byte "hydro: -o/--output is not valid for check\n", 0
.s_err_target_arg: byte "hydro: missing argument for -t/--target\n", 0
.s_err_target_cmd: byte "hydro: -t/--target is only valid for compile\n", 0
.s_err_target_val: byte "hydro: unknown -t/--target value (expected portable, aapcs64, or sysv_x64)\n", 0
.s_err_I_arg:      byte "hydro: missing argument for -I/--include\n", 0
.s_err_I_max:      byte "hydro: too many -I/--include directories\n", 0
.s_err_S_arg:      byte "hydro: missing argument for -S/--std\n", 0
.s_err_extra:      byte "hydro: unexpected extra argument\n", 0
.s_err_no_input:   byte "hydro: missing input file\n", 0
.s_err_read:       byte "hydro: failed to read input file\n", 0
.s_usage:
    byte "Usage:\n"
    byte "  hydro compile <in.hydro> [-o, --output <out.asm>] [-t, --target portable|aapcs64|sysv_x64] [-I, --include <dir>] [-S, --std <dir>]\n"
    byte "  hydro lex     <in.hydro> [-o, --output <out>]\n"
    byte "  hydro parse   <in.hydro> [-o, --output <out>]\n"
    byte "  hydro check   <in.hydro> [-I, --include <dir>] [-S, --std <dir>]\n"
    byte "  hydro -h, --help\n", 0
