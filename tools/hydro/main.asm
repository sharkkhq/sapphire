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

contract out_hex_bytes
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end

contract parse_manifest_key
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_net 0
end

contract run_version
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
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

            // 3. <exe_dir>/../share/sapphire/std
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
.s_suf_share_std: byte "/../share/sapphire/std", 0

align 4
// out_hex_bytes(ptr: arg0, len: arg1)
out_hex_bytes:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
        let s_p @ abi.s0, s_n @ abi.s1, s_i @ abi.s2, s_tbl @ abi.s3, s_b @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_p := a0
            s_n := a1
            s_i = 0
            addr.near @s_tbl, .hex_digits
            while s_i <u s_n do
                s_b = mem8[s_p + s_i]
                t0 := s_b
                t0 >>= 4
                t0 &= 15
                a0 = mem8[s_tbl + t0]
                invoke sys.out_ch
                t1 := s_b
                t1 &= 15
                a0 = mem8[s_tbl + t1]
                invoke sys.out_ch
                s_i += 1
            end
        end
        ret
    end
.hex_digits: byte "0123456789abcdef"

align 4
// parse_manifest_key(buf: arg0, len: arg1, key_cstr: arg2) -> (val_ptr: ret0, val_len: ret1)
parse_manifest_key:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
        let s_cur @ abi.s0, s_end @ abi.s1, s_key @ abi.s2, s_klen @ abi.s3, s_vs @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_cur := a0
            s_end := a0
            s_end += a1
            s_key := a2
            a0 := s_key
            invoke sys.strlen
            s_klen := r0

        .line:
            if s_cur >=u s_end then
                r0 = 0
                r1 = 0
                goto .ret
            end
            while s_cur <u s_end do
                t0 = mem8[s_cur]
                if t0 ~= ' ' then
                    if t0 ~= 9 then
                        break
                    end
                end
                s_cur += 1
            end
            t0 := s_end
            t0 -= s_cur
            if t0 >=u s_klen then
                t1 = 0
                while t1 <u s_klen do
                    a0 = mem8[s_cur + t1]
                    a1 = mem8[s_key + t1]
                    if a0 ~= a1 then
                        break
                    end
                    t1 += 1
                end
                if t1 == s_klen then
                    s_vs := s_cur
                    s_vs += s_klen
                    while s_vs <u s_end do
                        t0 = mem8[s_vs]
                        if t0 ~= ' ' then
                            if t0 ~= 9 then
                                break
                            end
                        end
                        s_vs += 1
                    end
                    if s_vs <u s_end then
                        t0 = mem8[s_vs]
                        if t0 == '=' then
                            s_vs += 1
                            while s_vs <u s_end do
                                t0 = mem8[s_vs]
                                if t0 ~= ' ' then
                                    if t0 ~= 9 then
                                        break
                                    end
                                end
                                s_vs += 1
                            end
                            if s_vs <u s_end then
                                t0 = mem8[s_vs]
                                if t0 == '"' then
                                    s_vs += 1
                                    a0 := s_vs
                                    while a0 <u s_end do
                                        t0 = mem8[a0]
                                        if t0 == '"' then
                                            r1 := a0
                                            r1 -= s_vs
                                            r0 := s_vs
                                            goto .ret
                                        end
                                        if t0 == 10 then
                                            break
                                        end
                                        a0 += 1
                                    end
                                end
                            end
                        end
                    end
                end
            end
            while s_cur <u s_end do
                t0 = mem8[s_cur]
                s_cur += 1
                if t0 == 10 then
                    break
                end
            end
            goto .line
        .ret:
        end
        ret
    end

align 4
// run_version(is_toml: arg0) -> exit_code: ret0
run_version:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let s_toml @ abi.s0, s_has_h @ abi.s1, s_mbuf @ abi.s2, s_mlen @ abi.s3, s_tmp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ebuf: u8[512], pbuf: u8[1024], dig: u8[32], sv_p: u64, sv_l: u64, sm_p: u64, sm_l: u64), align 16
            s_toml := a0
            s_has_h = 0
            s_mbuf = 0
            s_mlen = 0
            t0 = 0
            mem64[stack + frame.sv_p] = t0
            mem64[stack + frame.sv_l] = t0
            mem64[stack + frame.sm_p] = t0
            mem64[stack + frame.sm_l] = t0

            invoke discover_std

            // Compute self-binary BLAKE3-256
            addr_stack @a0, frame.ebuf
            a1 = 512
            invoke sys.readlink_exe
            if r0 ~= 0 then
                addr_stack @a0, frame.ebuf
                invoke sys.read_file
                if r0 ~= 0 then
                    a0 := r0
                    a1 := r1
                    addr_stack @a2, frame.dig
                    a3 = 32
                    invoke blake3.hash
                    s_has_h = 1
                end
            end

            // Optional <std_dir>/manifest.toml
            s_tmp = mem64[state + defs.State.std_dir]
            if s_tmp ~= 0 then
                a0 := s_tmp
                invoke sys.strlen
                if r0 <u 1000 then
                    s_mlen := r0
                    addr_stack @a0, frame.pbuf
                    a1 := s_tmp
                    a2 := s_mlen
                    invoke interop.copy_bytes
                    a0 := r0
                    addr.near @a1, .s_man_suf
                    a2 = 14
                    invoke interop.copy_bytes
                    t0 = 0
                    mem8[r0] = t0
                    addr_stack @a0, frame.pbuf
                    invoke sys.read_file
                    if r0 ~= 0 then
                        s_mbuf := r0
                        s_mlen := r1
                        a0 := s_mbuf
                        a1 := s_mlen
                        addr.near @a2, .s_k_sver
                        invoke parse_manifest_key
                        mem64[stack + frame.sv_p] = r0
                        mem64[stack + frame.sv_l] = r1
                        a0 := s_mbuf
                        a1 := s_mlen
                        addr.near @a2, .s_k_smerk
                        invoke parse_manifest_key
                        mem64[stack + frame.sm_p] = r0
                        mem64[stack + frame.sm_l] = r1
                    end
                end
            end

            t0 = 0
            mem64[state + defs.State.out_len] = t0

            if s_toml ~= 0 then
                addr.near @a0, .s_vt1
                invoke sys.out_cstr
                a0 = defs.HYDRO_VER_MAJOR
                invoke sys.out_u64
                a0 = '.'
                invoke sys.out_ch
                a0 = defs.HYDRO_VER_MINOR
                invoke sys.out_u64
                a0 = '.'
                invoke sys.out_ch
                a0 = defs.HYDRO_VER_PATCH
                invoke sys.out_u64
                addr.near @a0, .s_vt2
                invoke sys.out_cstr
                if s_has_h ~= 0 then
                    addr_stack @a0, frame.dig
                    a1 = 32
                    invoke out_hex_bytes
                else
                    addr.near @a0, .s_unk
                    invoke sys.out_cstr
                end
                addr.near @a0, .s_vt3
                invoke sys.out_cstr
                a0 = mem64[stack + frame.sv_p]
                if a0 ~= 0 then
                    addr.near @a0, .s_vt_sv
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.sv_p]
                    a1 = mem64[stack + frame.sv_l]
                    invoke sys.out_bytes
                    addr.near @a0, .s_qnl
                    invoke sys.out_cstr
                end
                a0 = mem64[stack + frame.sm_p]
                if a0 ~= 0 then
                    addr.near @a0, .s_vt_sm
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.sm_p]
                    a1 = mem64[stack + frame.sm_l]
                    invoke sys.out_bytes
                    addr.near @a0, .s_qnl
                    invoke sys.out_cstr
                end
            else
                addr.near @a0, .s_vh1
                invoke sys.out_cstr
                a0 = defs.HYDRO_VER_MAJOR
                invoke sys.out_u64
                a0 = '.'
                invoke sys.out_ch
                a0 = defs.HYDRO_VER_MINOR
                invoke sys.out_u64
                a0 = '.'
                invoke sys.out_ch
                a0 = defs.HYDRO_VER_PATCH
                invoke sys.out_u64
                addr.near @a0, .s_vh2
                invoke sys.out_cstr
                if s_has_h ~= 0 then
                    addr_stack @a0, frame.dig
                    a1 = 32
                    invoke out_hex_bytes
                else
                    addr.near @a0, .s_unk
                    invoke sys.out_cstr
                end
                addr.near @a0, .s_vh3
                invoke sys.out_cstr
                a0 = mem64[stack + frame.sv_p]
                if a0 ~= 0 then
                    addr.near @a0, .s_vh_std
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.sv_p]
                    a1 = mem64[stack + frame.sv_l]
                    invoke sys.out_bytes
                    a0 = mem64[stack + frame.sm_p]
                    if a0 ~= 0 then
                        addr.near @a0, .s_vh_mk
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.sm_p]
                        a1 = mem64[stack + frame.sm_l]
                        invoke sys.out_bytes
                        a0 = ')'
                        invoke sys.out_ch
                    end
                    invoke sys.out_nl
                end
            end

            a0 = 1
            a1 = mem64[state + defs.State.out_buf]
            a2 = mem64[state + defs.State.out_len]
            invoke sys.write_fd
            r0 = 0
        end
        ret
    end
.s_man_suf: byte "/manifest.toml", 0
.s_k_sver:  byte "stdlib_version", 0
.s_k_smerk: byte "stdlib_merkle", 0
.s_unk:     byte "unknown", 0
.s_qnl:     byte "\"\n", 0
.s_vt1:     byte "hydro_version = \"", 0
.s_vt2:     byte "\"\ncommit = \"dev\"\nbinary_blake3 = \"", 0
.s_vt3:     byte "\"\ntargets = [\"portable\", \"aapcs64\", \"sysv_x64\", \"darwin_a64\", \"darwin_x64\", \"win64_x64\", \"win64_a64\"]\n", 0
.s_vt_sv:   byte "stdlib_version = \"", 0
.s_vt_sm:   byte "stdlib_merkle = \"", 0
.s_vh1:     byte "hydro ", 0
.s_vh2:     byte " (dev)\nbinary_blake3: ", 0
.s_vh3:     byte "\ntargets: portable, aapcs64, sysv_x64, darwin_a64, darwin_x64, win64_x64, win64_a64\n", 0
.s_vh_std:  byte "stdlib: ", 0
.s_vh_mk:   byte " (merkle ", 0

// ---- CLI Entry ----

align 4
// host_main(arg0=argc, arg1=argv) -> ret0=exit_code
host_main:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_argc @ abi.s0, s_argv @ abi.s1, idx @ abi.s2, cur_arg @ abi.s3, root @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_p: u64, out_p: u64, abi_mode: u64, cmd_mode: u64, ver_toml: u64, reproducible: u64), align 16
            s_argc = a0
            s_argv = a1

            // Initialize local CLI state
            a0 = 0
            mem64[stack + frame.src_p] = a0
            mem64[stack + frame.out_p] = a0
            mem64[stack + frame.abi_mode] = a0
            mem64[stack + frame.cmd_mode] = a0
            mem64[stack + frame.ver_toml] = a0
            mem64[stack + frame.reproducible] = a0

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
                            a0 = cur_arg
                            addr.near @a1, .s_cmd_version
                            invoke cstr_eq
                            if r0 == 0 then
                                a0 = cur_arg
                                addr.near @a1, .s_flag_version
                                invoke cstr_eq
                            end
                            if r0 == 0 then
                                a0 = cur_arg
                                addr.near @a1, .s_flag_V
                                invoke cstr_eq
                            end
                            if r0 ~= 0 then
                                a0 = defs.CMD_VERSION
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
                        if a0 ~= defs.CMD_CHECK then
                            a0 = 2
                            addr.near @a1, .s_err_target_cmd
                            invoke sys.write_cstr
                            r0 = 1
                            goto .done
                        end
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
                        if a0 ~= defs.CMD_CHECK then
                            a0 = 2
                            addr.near @a1, .s_err_target_cmd
                            invoke sys.write_cstr
                            r0 = 1
                            goto .done
                        end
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
                                a0 = cur_arg
                                addr.near @a1, .s_abi_darwin_a64
                                invoke cstr_eq
                                if r0 ~= 0 then
                                    a0 = defs.ABI_DARWIN_A64
                                    mem64[stack + frame.abi_mode] = a0
                                else
                                    a0 = cur_arg
                                    addr.near @a1, .s_abi_win64_x64
                                    invoke cstr_eq
                                    if r0 ~= 0 then
                                        a0 = defs.ABI_WIN64_X64
                                        mem64[stack + frame.abi_mode] = a0
                                    else
                                        a0 = cur_arg
                                        addr.near @a1, .s_abi_win64_a64
                                        invoke cstr_eq
                                        if r0 ~= 0 then
                                            a0 = defs.ABI_WIN64_A64
                                            mem64[stack + frame.abi_mode] = a0
                                        else
                                            a0 = cur_arg
                                            addr.near @a1, .s_abi_darwin_x64
                                            invoke cstr_eq
                                            if r0 ~= 0 then
                                                a0 = defs.ABI_DARWIN_X64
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
                                end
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

                // --toml (valid for version)
                a0 = cur_arg
                addr.near @a1, .s_flag_toml
                invoke cstr_eq
                if r0 ~= 0 then
                    a0 = mem64[stack + frame.cmd_mode]
                    if a0 ~= defs.CMD_VERSION then
                        a0 = 2
                        addr.near @a1, .s_err_opt
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    a0 = 1
                    mem64[stack + frame.ver_toml] = a0
                    idx += 1
                    continue
                end

                // --reproducible (deterministic canonical @hydro-tool BLAKE3 across hosts)
                a0 = cur_arg
                addr.near @a1, .s_flag_repro
                invoke cstr_eq
                if r0 ~= 0 then
                    a0 = mem64[stack + frame.cmd_mode]
                    if a0 ~= defs.CMD_COMPILE then
                        a0 = 2
                        addr.near @a1, .s_err_opt
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    a0 = 1
                    mem64[stack + frame.reproducible] = a0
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

                // Positional input file (disallowed for version)
                a0 = mem64[stack + frame.cmd_mode]
                if a0 == defs.CMD_VERSION then
                    a0 = 2
                    addr.near @a1, .s_err_extra
                    invoke sys.write_cstr
                    r0 = 1
                    goto .done
                end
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

            // Dispatch 0-input version subcommand
            a0 = mem64[stack + frame.cmd_mode]
            if a0 == defs.CMD_VERSION then
                a0 = mem64[stack + frame.ver_toml]
                invoke run_version
                goto .done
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
            a1 = mem64[stack + frame.reproducible]
            mem64[state + defs.State.reproducible] = a1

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
            invoke lexer.tokenize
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
            invoke parser.module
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
            invoke sema.check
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

            // Stage 4: Code Generation (Sapphire portable assembly)
            a0 = root
            invoke codegen.module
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
.s_flag_toml:      byte "--toml", 0
.s_flag_repro:     byte "--reproducible", 0
.s_flag_version:   byte "--version", 0
.s_flag_V:         byte "-V", 0
.s_cmd_compile:    byte "compile", 0
.s_cmd_lex:        byte "lex", 0
.s_cmd_parse:      byte "parse", 0
.s_cmd_check:      byte "check", 0
.s_cmd_version:    byte "version", 0
.s_abi_aapcs64:    byte "aapcs64", 0
.s_abi_sysv_x64:   byte "sysv_x64", 0
.s_abi_portable:   byte "portable", 0
.s_abi_darwin_a64: byte "darwin_a64", 0
.s_abi_win64_x64:  byte "win64_x64", 0
.s_abi_win64_a64:  byte "win64_a64", 0
.s_abi_darwin_x64: byte "darwin_x64", 0
.s_ok:             byte "ok\n", 0
.s_err_cmd:        byte "hydro: unknown command\n", 0
.s_err_opt:        byte "hydro: unknown option\n", 0
.s_err_o_arg:      byte "hydro: missing argument for -o/--output\n", 0
.s_err_o_check:    byte "hydro: -o/--output is not valid for check\n", 0
.s_err_target_arg: byte "hydro: missing argument for -t/--target\n", 0
.s_err_target_cmd: byte "hydro: -t/--target is only valid for compile and check\n", 0
.s_err_target_val: byte "hydro: unknown -t/--target value (expected portable, aapcs64, sysv_x64, darwin_a64, darwin_x64, win64_x64, or win64_a64)\n", 0
.s_err_I_arg:      byte "hydro: missing argument for -I/--include\n", 0
.s_err_I_max:      byte "hydro: too many -I/--include directories\n", 0
.s_err_S_arg:      byte "hydro: missing argument for -S/--std\n", 0
.s_err_extra:      byte "hydro: unexpected extra argument\n", 0
.s_err_no_input:   byte "hydro: missing input file\n", 0
.s_err_read:       byte "hydro: failed to read input file\n", 0
.s_usage:
    byte "Usage:\n"
    byte "  hydro compile <in.hydro> [-o, --output <out.asm>] [-t, --target portable|aapcs64|sysv_x64|darwin_a64|darwin_x64|win64_x64|win64_a64] [-I, --include <dir>] [-S, --std <dir>]\n"
    byte "  hydro lex     <in.hydro> [-o, --output <out>]\n"
    byte "  hydro parse   <in.hydro> [-o, --output <out>]\n"
    byte "  hydro check   <in.hydro> [-t, --target portable|aapcs64|sysv_x64|darwin_a64|darwin_x64|win64_x64|win64_a64] [-I, --include <dir>] [-S, --std <dir>]\n"
    byte "  hydro version [--toml] [-S, --std <dir>]\n"
    byte "  hydro -h, --help\n", 0
