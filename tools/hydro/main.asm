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
    do portable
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
    do portable
        let s @ abi.arg0, p @ abi.arg1, ca @ abi.arg2, cb @ abi.arg3
        let res @ abi.ret0
        repeat
            cb = mem8[p]
            if cb:32 == 0 then
                if_arch x86
                    mov rax, rdi
                end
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
    do portable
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

// ---- CLI Entry ----

align 4
// host_main(arg0=argc, arg1=argv) -> ret0=exit_code
host_main:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, r1 @ abi.ret1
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

            // Read input source file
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
.s_err_extra:      byte "hydro: unexpected extra argument\n", 0
.s_err_no_input:   byte "hydro: missing input file\n", 0
.s_err_read:       byte "hydro: failed to read input file\n", 0
.s_usage:
    byte "Usage:\n"
    byte "  hydro compile <in.hydro> [-o, --output <out.asm>] [-t, --target portable|aapcs64|sysv_x64]\n"
    byte "  hydro lex     <in.hydro> [-o, --output <out>]\n"
    byte "  hydro parse   <in.hydro> [-o, --output <out>]\n"
    byte "  hydro check   <in.hydro>\n"
    byte "  hydro -h, --help\n", 0
