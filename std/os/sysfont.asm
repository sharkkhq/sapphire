// std/os/sysfont.asm — Layer 2: Portable Dual-Arch Linux System Font Discovery
// Dependencies: Layer 0 (std/abi/linux.asm), Layer 1 (std/str.asm, std/cli_posix.asm),
//               Layer 2 (std/os/linux_fs.asm, std/os/linux_proc.asm)
// Regions: text (0 bytes emitted on import; zero writable globals; strict W^X)

import "../abi/linux.asm" as sys
import "../str.asm" as str
import "../cli_posix.asm" as cli
import "linux_fs.asm" as lfs
import "linux_proc.asm" as proc

if_arch x86
    bits 64
end

// ---- Public Routine Contracts ----

// hydro: function sysfont_resolve(query_cstr: *const u8, envp: **const u8, out_reg_path: *u8, out_bold_path: *u8, cap: usize): u64
contract sysfont_resolve
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 6656
    stack_net 0
end

// hydro: function sysfont_fc_match_exe(exe_path: *const u8, query_cstr: *const u8, envp: **const u8, out_path: *u8, cap: usize): u64
contract sysfont_fc_match_exe
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 1280
    stack_net 0
end

// hydro: function sysfont_parse_kdeglobals(buf: *const u8, len: usize, key_cstr: *const u8, out_family: *u8, cap: usize): u64
contract sysfont_parse_kdeglobals
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 192
    stack_net 0
end

// hydro: function sysfont_parse_fontconfig(buf: *const u8, len: usize, alias_cstr: *const u8, out_family: *u8, cap: usize): u64
contract sysfont_parse_fontconfig
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 256
    stack_net 0
end

// hydro: function sysfont_scan_confd(conf_d_path: *const u8, alias_cstr: *const u8, out_family: *u8, cap: usize): u64
contract sysfont_scan_confd
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 3584
    stack_net 0
end

// hydro: function sysfont_scan_dir(dir_path: *const u8, family_cstr: *const u8, out_reg_path: *u8, out_bold_path: *u8, cap: usize): u64
contract sysfont_scan_dir
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 4096
    stack_net 0
end

// ---- Internal Helper Contracts ----

contract _sysfont_is_reg_file
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 256
    stack_net 0
end

contract _sysfont_is_ttf_or_ttc
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 64
    stack_net 0
end

contract _sysfont_span_eq_cstr
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 0
    stack_net 0
end

contract _sysfont_span_eq_cstr_ci
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 0
    stack_net 0
end

contract _sysfont_conf_cmp
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 64
    stack_net 0
end

contract _sysfont_score_face
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_max 96
    stack_net 0
end

contract _sysfont_scan_roots
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 4800
    stack_net 0
end

contract _sysfont_try_fc_file
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 5120
    stack_net 0
end

region text

align 4

// ---- Internal Helpers ----

// _sysfont_is_reg_file(arg0=path) -> ret0=1 if readable regular file (S_IFREG), else 0
_sysfont_is_reg_file:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let fd @ abi.s0, ok @ abi.s1
        frame save abi.s0, abi.s1, locals(st: sys.LinuxStat), align 16
            ok = 0
            if a0 ~= 0 then
                a1 = a0
                a0 = sys.AT_FDCWD
                movi @a2, sys.O_RDONLY | sys.O_NONBLOCK | sys.O_CLOEXEC
                if_arch x86
                    xor r10d, r10d
                    sys_trap sys.SYS_OPENAT
                elseif_arch aarch64
                    mov @a3, 0
                    sys_trap sys.SYS_OPENAT
                end
                if res >=s 0 then
                    fd = res
                    a0 = fd
                    addr_stack @a1, frame.st
                    if_arch x86
                        sys_trap sys.SYS_FSTAT
                    elseif_arch aarch64
                        sys_trap sys.SYS_FSTAT
                    end
                    if res >=s 0 then
                        a0 = mem32[stack + frame.st + sys.LinuxStat.st_mode]
                        movi @a1, sys.S_IFMT
                        a0 &= a1
                        movi @a1, sys.S_IFREG
                        if a0 == a1 then
                            ok = 1
                        end
                    end
                    a0 = fd
                    if_arch x86
                        sys_trap sys.SYS_CLOSE
                    elseif_arch aarch64
                        sys_trap sys.SYS_CLOSE
                    end
                end
            end
            res = ok
        end
        ret
    end

// _sysfont_is_ttf_or_ttc(arg0=path) -> ret0=1 if ends with .ttf or .ttc (case-insensitive)
_sysfont_is_ttf_or_ttc:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
        let p @ abi.s0
        frame save abi.lr, abi.s0, align 16
            p = a0
            addr.near @a1, _sf_ext_ttf
            invoke str.ends_with_ci
            if res == 0 then
                a0 = p
                addr.near @a1, _sf_ext_ttc
                invoke str.ends_with_ci
            end
        end
        ret
    end

// _sysfont_span_eq_cstr(arg0=ptr, arg1=len, arg2=cstr) -> ret0=1 if exact match, else 0
_sysfont_span_eq_cstr:
    do
        let ptr @ abi.arg0, slen @ abi.arg1, target @ abi.arg2
        let i @ abi.arg3, c1 @ abi.arg4, c2 @ abi.arg5, res @ abi.ret0
        i = 0
        while i <u slen do
            c1 = mem8[ptr + i]
            c2 = mem8[target + i]
            if c2 == 0 then
                res = 0
                ret
            end
            if c1 ~= c2 then
                res = 0
                ret
            end
            i += 1
        end
        c2 = mem8[target + slen]
        if c2 == 0 then
            res = 1
        else
            res = 0
        end
        ret
    end

// _sysfont_span_eq_cstr_ci(arg0=ptr, arg1=len, arg2=cstr) -> ret0=1 if ASCII case-insensitive match
_sysfont_span_eq_cstr_ci:
    do
        let ptr @ abi.arg0, slen @ abi.arg1, target @ abi.arg2
        let i @ abi.arg3, c1 @ abi.arg4, c2 @ abi.arg5
        let t0 @ abi.t0, res @ abi.ret0
        i = 0
        while i <u slen do
            c1 = mem8[ptr + i]
            c2 = mem8[target + i]
            if c2 == 0 then
                res = 0
                ret
            end
            t0 = c1
            t0 -= 65
            if t0 <=u 25 then
                c1 += 32
            end
            t0 = c2
            t0 -= 65
            if t0 <=u 25 then
                c2 += 32
            end
            if c1 ~= c2 then
                res = 0
                ret
            end
            i += 1
        end
        c2 = mem8[target + slen]
        if c2 == 0 then
            res = 1
        else
            res = 0
        end
        ret
    end

// _sysfont_conf_cmp(arg0=a, arg1=b) -> ret0=<0 if a<b, 0 if a==b, >0 if a>b
// Orders numeric-prefixed filenames by numeric prefix first, then bytewise str.cmp tie-breaker.
_sysfont_conf_cmp:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0, res @ abi.ret0
        let pa @ abi.s0, pb @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            pa = a0
            pb = a1

            // Parse optional leading unsigned decimal integer from a -> (a2=has_a, a3=val_a)
            a2 = 0
            a3 = 0
            a4 = 0
            while a4 <u 18 do
                a5 = mem8[pa + a4]
                t0 = a5
                t0 -= '0'
                if t0 >u 9 then
                    break
                end
                a2 = 1
                a5 = a3
                a5 <<= 3
                a3 += a3
                a3 += a5
                a3 += t0
                a4 += 1
            end

            // Parse optional leading unsigned decimal integer from b -> (a4=has_b, a5=val_b)
            a4 = 0
            a5 = 0
            a0 = 0
            while a0 <u 18 do
                a1 = mem8[pb + a0]
                t0 = a1
                t0 -= '0'
                if t0 >u 9 then
                    break
                end
                a4 = 1
                a1 = a5
                a1 <<= 3
                a5 += a5
                a5 += a1
                a5 += t0
                a0 += 1
            end

            if a2 ~= a4 then
                if a2 ~= 0 then
                    res = -1
                else
                    res = 1
                end
            elseif a2 ~= 0 then
                if a3 <u a5 then
                    res = -1
                elseif a3 >u a5 then
                    res = 1
                else
                    a0 = pa
                    a1 = pb
                    invoke str.cmp
                end
            else
                a0 = pa
                a1 = pb
                invoke str.cmp
            end
        end
        ret
    end

// _sysfont_score_face(arg0=basename) -> (ret0=reg_score, ret1=bold_score)
// Scores Regular (never picks Bold; prefers upright Regular/Book/Medium over neutral over Light/Thin/Condensed over Italic/Oblique)
// and Bold (requires "bold", "-bd", or "bd."; prefers upright Bold over SemiBold/ExtraBold/Italic/Oblique).
_sysfont_score_face:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let res @ abi.ret0, res1 @ abi.ret1
        let base @ abi.s0, flags_s @ abi.s1, reg_s @ abi.s2, bold_s @ abi.s3
        // flags_s bits: 1=bold, 2=italic, 4=regular, 8=light, 16=semibold_ext
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            base = a0
            flags_s = 0

            // Bold detection: "bold", "-bd", "bd."
            a0 = base
            addr.near @a1, _sf_tok_bold
            invoke str.contains_ci
            if res == 0 then
                a0 = base
                addr.near @a1, _sf_tok_dash_bd
                invoke str.contains_ci
            end
            if res == 0 then
                a0 = base
                addr.near @a1, _sf_tok_bd_dot
                invoke str.contains_ci
            end
            if res ~= 0 then
                flags_s |= 1
            end

            // Italic / Oblique detection
            a0 = base
            addr.near @a1, _sf_tok_italic
            invoke str.contains_ci
            if res == 0 then
                a0 = base
                addr.near @a1, _sf_tok_oblique
                invoke str.contains_ci
            end
            if res ~= 0 then
                flags_s |= 2
            end

            // Regular / Book / Medium detection
            a0 = base
            addr.near @a1, _sf_tok_regular
            invoke str.contains_ci
            if res == 0 then
                a0 = base
                addr.near @a1, _sf_tok_book
                invoke str.contains_ci
            end
            if res == 0 then
                a0 = base
                addr.near @a1, _sf_tok_medium
                invoke str.contains_ci
            end
            if res ~= 0 then
                flags_s |= 4
            end

            // Light / Thin / Condensed detection
            a0 = base
            addr.near @a1, _sf_tok_light
            invoke str.contains_ci
            if res == 0 then
                a0 = base
                addr.near @a1, _sf_tok_thin
                invoke str.contains_ci
            end
            if res == 0 then
                a0 = base
                addr.near @a1, _sf_tok_condensed
                invoke str.contains_ci
            end
            if res ~= 0 then
                flags_s |= 8
            end

            // SemiBold / ExtraBold / DemiBold / UltraBold detection
            a0 = base
            addr.near @a1, _sf_tok_semibold
            invoke str.contains_ci
            if res == 0 then
                a0 = base
                addr.near @a1, _sf_tok_extrabold
                invoke str.contains_ci
            end
            if res == 0 then
                a0 = base
                addr.near @a1, _sf_tok_demibold
                invoke str.contains_ci
            end
            if res == 0 then
                a0 = base
                addr.near @a1, _sf_tok_ultrabold
                invoke str.contains_ci
            end
            if res ~= 0 then
                flags_s |= 16
            end

            // Compute reg_score (0 if bold)
            reg_s = 0
            a0 = flags_s
            a0 &= 1
            if a0 == 0 then
                a0 = flags_s
                a0 &= 2
                if a0 ~= 0 then
                    // Italic / Oblique
                    reg_s = 20
                    a1 = flags_s
                    a1 &= 8
                    if a1 ~= 0 then
                        reg_s = 10
                    end
                else
                    // Upright non-bold
                    a1 = flags_s
                    a1 &= 8
                    if a1 ~= 0 then
                        reg_s = 40
                    else
                        a1 = flags_s
                        a1 &= 4
                        if a1 ~= 0 then
                            reg_s = 80
                        else
                            reg_s = 60
                        end
                    end
                end
            end

            // Compute bold_score (requires bold flag)
            bold_s = 0
            a0 = flags_s
            a0 &= 1
            if a0 ~= 0 then
                bold_s = 80
                a1 = flags_s
                a1 &= 16
                if a1 ~= 0 then
                    bold_s -= 25
                end
                a1 = flags_s
                a1 &= 2
                if a1 ~= 0 then
                    bold_s -= 40
                end
                a1 = flags_s
                a1 &= 8
                if a1 ~= 0 then
                    bold_s -= 10
                end
                if bold_s <s 1 then
                    bold_s = 1
                end
            end

            res = reg_s
            res1 = bold_s
        end
        ret
    end

// _sysfont_scan_roots(arg0=envp, arg1=family_cstr, arg2=out_reg_path, arg3=out_bold_path, arg4=cap) -> ret0=1 if found, else 0
// Scans $XDG_DATA_HOME/fonts, $HOME/.local/share/fonts, $HOME/.fonts, /usr/local/share/fonts, /usr/share/fonts.
// Copies Regular into out_bold_path when Bold was requested and missing.
_sysfont_scan_roots:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0
        let envp @ abi.s0, fam @ abi.s1, out_reg @ abi.s2, out_bold @ abi.s3, cap @ abi.s4, idx @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(dir_buf: u8[512], found_v: u64), align 16
            envp = a0
            fam = a1
            out_reg = a2
            out_bold = a3
            cap = a4
            a0 = 0
            mem64[stack + frame.found_v] = a0
            idx = 0
            while idx <u 5 do
                a0 = 0
                if idx == 0 then
                    // $XDG_DATA_HOME/fonts
                    a0 = envp
                    addr.near @a1, _sf_env_xdg_data
                    invoke cli.env_get
                    if res ~= 0 then
                        a1 = mem8[res]
                        if a1 ~= 0 then
                            a1 = res
                            addr_stack @a0, frame.dir_buf
                            addr.near @a2, _sf_sub_fonts
                            movi @a3, 512
                            invoke str.path_join
                            if res ~= 0 then
                                addr_stack @a0, frame.dir_buf
                            else
                                a0 = 0
                            end
                        else
                            a0 = 0
                        end
                    else
                        a0 = 0
                    end
                elseif idx == 1 then
                    // $HOME/.local/share/fonts
                    a0 = envp
                    addr.near @a1, _sf_env_home
                    invoke cli.env_get
                    if res ~= 0 then
                        a1 = mem8[res]
                        if a1 ~= 0 then
                            a1 = res
                            addr_stack @a0, frame.dir_buf
                            addr.near @a2, _sf_sub_local_fonts
                            movi @a3, 512
                            invoke str.path_join
                            if res ~= 0 then
                                addr_stack @a0, frame.dir_buf
                            else
                                a0 = 0
                            end
                        else
                            a0 = 0
                        end
                    else
                        a0 = 0
                    end
                elseif idx == 2 then
                    // $HOME/.fonts
                    a0 = envp
                    addr.near @a1, _sf_env_home
                    invoke cli.env_get
                    if res ~= 0 then
                        a1 = mem8[res]
                        if a1 ~= 0 then
                            a1 = res
                            addr_stack @a0, frame.dir_buf
                            addr.near @a2, _sf_sub_dot_fonts
                            movi @a3, 512
                            invoke str.path_join
                            if res ~= 0 then
                                addr_stack @a0, frame.dir_buf
                            else
                                a0 = 0
                            end
                        else
                            a0 = 0
                        end
                    else
                        a0 = 0
                    end
                elseif idx == 3 then
                    addr.near @a0, _sf_root_usr_local
                else
                    addr.near @a0, _sf_root_usr_share
                end

                if a0 ~= 0 then
                    if out_bold ~= 0 then
                        a1 = 0
                        mem8[out_bold] = a1
                    end
                    a1 = fam
                    a2 = out_reg
                    a3 = out_bold
                    a4 = cap
                    invoke sysfont_scan_dir
                    if res == 1 then
                        if out_bold ~= 0 then
                            a0 = mem8[out_bold]
                            if a0 == 0 then
                                a0 = out_bold
                                a1 = out_reg
                                a2 = cap
                                invoke str.copy_z
                            end
                        end
                        a0 = 1
                        mem64[stack + frame.found_v] = a0
                        break
                    end
                end
                idx += 1
            end
            res = mem64[stack + frame.found_v]
            if res == 0 then
                if out_bold ~= 0 then
                    a0 = 0
                    mem8[out_bold] = a0
                end
            end
        end
        ret
    end

// _sysfont_try_fc_file(arg0=file_path, arg1=alias_cstr, arg2=envp, arg3=out_reg, arg4=out_bold, arg5=cap) -> ret0=1 if resolved
_sysfont_try_fc_file:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0, res1 @ abi.ret1
        let alias_p @ abi.s0, envp @ abi.s1, out_reg @ abi.s2, out_bold @ abi.s3, cap @ abi.s4, ok @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(fam: u8[128], m_addr: u64, m_len: u64), align 16
            alias_p = a1
            envp = a2
            out_reg = a3
            out_bold = a4
            cap = a5
            ok = 0
            movi @a1, 262144
            invoke lfs.mmap_file_ro
            if res >s 0 then
                if res1 >u 0 then
                    mem64[stack + frame.m_addr] = res
                    mem64[stack + frame.m_len] = res1
                    a0 := res
                    a1 := res1
                    a2 = alias_p
                    addr_stack @a3, frame.fam
                    a4 = 128
                    invoke sysfont_parse_fontconfig
                    ok = res
                    a0 = mem64[stack + frame.m_addr]
                    a1 = mem64[stack + frame.m_len]
                    if_arch x86
                        sys_trap sys.SYS_MUNMAP
                    elseif_arch aarch64
                        sys_trap sys.SYS_MUNMAP
                    end
                    if ok == 1 then
                        a0 = envp
                        addr_stack @a1, frame.fam
                        a2 = out_reg
                        a3 = out_bold
                        a4 = cap
                        invoke _sysfont_scan_roots
                        ok = res
                    end
                end
            end
            res = ok
        end
        ret
    end

// ---- Public Functions ----

// sysfont_fc_match_exe(arg0=exe_path, arg1=query_cstr, arg2=envp, arg3=out_path, arg4=cap) -> ret0=1 on success, 0 on failure
sysfont_fc_match_exe:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0
        let exe_p @ abi.s0, query_p @ abi.s1, envp_p @ abi.s2, out_p @ abi.s3, cap_v @ abi.s4, n @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(buf: u8[512], argv: u64[6], empty_env: u64, wstat: u64, found_v: u64), align 16
            exe_p = a0
            query_p = a1
            envp_p = a2
            out_p = a3
            cap_v = a4
            a0 = 0
            mem64[stack + frame.found_v] = a0

            if exe_p ~= 0 then
                if query_p ~= 0 then
                    if out_p ~= 0 then
                        if cap_v ~= 0 then
                            a0 = exe_p
                            invoke _sysfont_is_reg_file
                            if res == 1 then
                                // Build argv = [exe_path, "-f", "%{file}\n", "--", query_cstr, NULL]
                                mem64[stack + frame.argv] = exe_p
                                addr.near @a0, _sf_arg_f
                                mem64[stack + frame.argv + 8] = a0
                                addr.near @a0, _sf_arg_fmt
                                mem64[stack + frame.argv + 16] = a0
                                addr.near @a0, _sf_arg_dd
                                mem64[stack + frame.argv + 24] = a0
                                mem64[stack + frame.argv + 32] = query_p
                                a0 = 0
                                mem64[stack + frame.argv + 40] = a0
                                mem64[stack + frame.empty_env] = a0
                                a0 = 1
                                mem64[stack + frame.wstat] = a0

                                a0 = exe_p
                                addr_stack @a1, frame.argv
                                if envp_p ~= 0 then
                                    a2 = envp_p
                                else
                                    addr_stack @a2, frame.empty_env
                                end
                                addr_stack @a3, frame.buf
                                movi @a4, 512
                                addr_stack @a5, frame.wstat
                                invoke proc.spawn_capture
                                n = res

                                res = 0
                                a0 = mem32[stack + frame.wstat]
                                if a0:32 == 0 then
                                    if n >s 0 then
                                        movi @a1, 512
                                        if n <u a1 then
                                            // Strip trailing \r / \n
                                            addr_stack @a0, frame.buf
                                            while n >u 0 do
                                                a1 = n
                                                a1 -= 1
                                                a2 = mem8[a0 + a1]
                                                if a2 == 10 then
                                                    n = a1
                                                elseif a2 == 13 then
                                                    n = a1
                                                else
                                                    break
                                                end
                                            end
                                            if n >u 0 then
                                                // Reject embedded NUL, \n, \r
                                                a1 = 0
                                                a3 = 1
                                                while a1 <u n do
                                                    a2 = mem8[a0 + a1]
                                                    if a2 == 0 then
                                                        a3 = 0
                                                        break
                                                    elseif a2 == 10 then
                                                        a3 = 0
                                                        break
                                                    elseif a2 == 13 then
                                                        a3 = 0
                                                        break
                                                    end
                                                    a1 += 1
                                                end
                                                // Require absolute path (buf[0] == '/') and n + 1 <= cap
                                                if a3 == 1 then
                                                    a2 = mem8[a0]
                                                    if a2 == '/' then
                                                        a1 = n
                                                        a1 += 1
                                                        if a1 <=u cap_v then
                                                            a2 = 0
                                                            mem8[a0 + n] = a2
                                                            // Check .ttf / .ttc suffix
                                                            invoke _sysfont_is_ttf_or_ttc
                                                            if res == 1 then
                                                                // Validate readable regular file (rejects directories named *.ttf)
                                                                addr_stack @a0, frame.buf
                                                                invoke _sysfont_is_reg_file
                                                                if res == 1 then
                                                                    addr_stack @a0, frame.buf
                                                                    a1 = 0
                                                                    while a1 <u n do
                                                                        a2 = mem8[a0 + a1]
                                                                        mem8[out_p + a1] = a2
                                                                        a1 += 1
                                                                    end
                                                                    a2 = 0
                                                                    mem8[out_p + n] = a2
                                                                    a0 = 1
                                                                    mem64[stack + frame.found_v] = a0
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            res = mem64[stack + frame.found_v]
        end
        ret
    end

// sysfont_parse_kdeglobals(arg0=buf, arg1=len, arg2=key_cstr, arg3=out_family, arg4=cap) -> ret0=1 on match, 0 else
sysfont_parse_kdeglobals:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0
        let buf @ abi.s0, blen @ abi.s1, key @ abi.s2, pos @ abi.s3, in_gen @ abi.s4, line_end @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(out_p: u64, cap_v: u64, next_pos: u64, val_start: u64, found_v: u64), align 16
            buf = a0
            blen = a1
            key = a2
            mem64[stack + frame.out_p] = a3
            mem64[stack + frame.cap_v] = a4
            a0 = 0
            mem64[stack + frame.found_v] = a0

            if buf ~= 0 then
                if blen ~= 0 then
                    if key ~= 0 then
                        if a3 ~= 0 then
                            if a4 ~= 0 then
                                a0 = mem8[key]
                                if a0 ~= 0 then
                                    pos = 0
                                    in_gen = 0
                                    while pos <u blen do
                                        // Find end of line
                                        line_end = pos
                                        while line_end <u blen do
                                            a0 = mem8[buf + line_end]
                                            if a0 == 10 then
                                                break
                                            end
                                            line_end += 1
                                        end
                                        a0 = line_end
                                        if a0 <u blen then
                                            a0 += 1
                                        end
                                        mem64[stack + frame.next_pos] = a0

                                        // Strip trailing \r
                                        if line_end >u pos then
                                            a0 = line_end
                                            a0 -= 1
                                            a1 = mem8[buf + a0]
                                            if a1 == 13 then
                                                line_end = a0
                                            end
                                        end

                                        // Trim leading spaces/tabs
                                        while pos <u line_end do
                                            a0 = mem8[buf + pos]
                                            if a0 == ' ' then
                                                pos += 1
                                            elseif a0 == 9 then
                                                pos += 1
                                            else
                                                break
                                            end
                                        end

                                        if pos <u line_end then
                                            a0 = mem8[buf + pos]
                                            if a0 == '[' then
                                                // Section header: find ']'
                                                pos += 1
                                                a1 = pos
                                                while a1 <u line_end do
                                                    a2 = mem8[buf + a1]
                                                    if a2 == ']' then
                                                        break
                                                    end
                                                    a1 += 1
                                                end
                                                if a1 <u line_end then
                                                    // Trim spaces inside [...]
                                                    while pos <u a1 do
                                                        a2 = mem8[buf + pos]
                                                        if a2 == ' ' then
                                                            pos += 1
                                                        elseif a2 == 9 then
                                                            pos += 1
                                                        else
                                                            break
                                                        end
                                                    end
                                                    while a1 >u pos do
                                                        a2 = a1
                                                        a2 -= 1
                                                        a3 = mem8[buf + a2]
                                                        if a3 == ' ' then
                                                            a1 = a2
                                                        elseif a3 == 9 then
                                                            a1 = a2
                                                        else
                                                            break
                                                        end
                                                    end
                                                    a0 = buf
                                                    a0 += pos
                                                    a1 -= pos
                                                    addr.near @a2, _sf_sec_general
                                                    invoke _sysfont_span_eq_cstr
                                                    in_gen = res
                                                    res = 0
                                                else
                                                    in_gen = 0
                                                end
                                            elseif a0 == '#' then
                                                // comment
                                            elseif a0 == ';' then
                                                // comment
                                            elseif in_gen == 1 then
                                                // Match key_cstr at line start
                                                a1 = 0
                                                a4 = 1
                                                repeat
                                                    a2 = mem8[key + a1]
                                                    if a2 == 0 then
                                                        break
                                                    end
                                                    a3 = pos
                                                    a3 += a1
                                                    if a3 >=u line_end then
                                                        a4 = 0
                                                        break
                                                    end
                                                    a0 = mem8[buf + a3]
                                                    if a0 ~= a2 then
                                                        a4 = 0
                                                        break
                                                    end
                                                    a1 += 1
                                                until a1 <s 0

                                                if a4 == 1 then
                                                    pos += a1
                                                    // Skip optional spaces/tabs before '='
                                                    while pos <u line_end do
                                                        a0 = mem8[buf + pos]
                                                        if a0 == ' ' then
                                                            pos += 1
                                                        elseif a0 == 9 then
                                                            pos += 1
                                                        else
                                                            break
                                                        end
                                                    end
                                                    if pos <u line_end then
                                                        a0 = mem8[buf + pos]
                                                        if a0 == '=' then
                                                            pos += 1
                                                            // Skip optional spaces/tabs after '='
                                                            while pos <u line_end do
                                                                a0 = mem8[buf + pos]
                                                                if a0 == ' ' then
                                                                    pos += 1
                                                                elseif a0 == 9 then
                                                                    pos += 1
                                                                else
                                                                    break
                                                                end
                                                            end
                                                            mem64[stack + frame.val_start] = pos
                                                            // Scan to first ',' or line_end
                                                            a1 = pos
                                                            while a1 <u line_end do
                                                                a0 = mem8[buf + a1]
                                                                if a0 == ',' then
                                                                    break
                                                                end
                                                                a1 += 1
                                                            end
                                                            // Trim trailing spaces/tabs
                                                            while a1 >u pos do
                                                                a2 = a1
                                                                a2 -= 1
                                                                a0 = mem8[buf + a2]
                                                                if a0 == ' ' then
                                                                    a1 = a2
                                                                elseif a0 == 9 then
                                                                    a1 = a2
                                                                else
                                                                    break
                                                                end
                                                            end
                                                            a1 -= pos
                                                            if a1 >u 0 then
                                                                a2 = a1
                                                                a2 += 1
                                                                a3 = mem64[stack + frame.cap_v]
                                                                if a2 >u a3 then
                                                                    res = 0
                                                                    break
                                                                end
                                                                a3 = mem64[stack + frame.out_p]
                                                                a4 = mem64[stack + frame.val_start]
                                                                a0 = 0
                                                                while a0 <u a1 do
                                                                    a2 = a4
                                                                    a2 += a0
                                                                    a2 = mem8[buf + a2]
                                                                    mem8[a3 + a0] = a2
                                                                    a0 += 1
                                                                end
                                                                a2 = 0
                                                                mem8[a3 + a1] = a2
                                                                a0 = 1
                                                                mem64[stack + frame.found_v] = a0
                                                                break
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                        pos = mem64[stack + frame.next_pos]
                                    end
                                end
                            end
                        end
                    end
                end
            end
            res = mem64[stack + frame.found_v]
        end
        ret
    end

// sysfont_parse_fontconfig(arg0=buf, arg1=len, arg2=alias_cstr, arg3=out_family, arg4=cap) -> ret0=1 on match, 0 else
sysfont_parse_fontconfig:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0
        let buf @ abi.s0, blen @ abi.s1, alias_p @ abi.s2, pos @ abi.s3, state @ abi.s4, tstart @ abi.s5
        // state bits: 1=in_alias, 2=matched_alias, 4=in_prefer
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(out_p: u64, cap_v: u64, is_close: u64, is_self: u64, name_start: u64, name_len: u64, found_v: u64), align 16
            buf = a0
            blen = a1
            alias_p = a2
            mem64[stack + frame.out_p] = a3
            mem64[stack + frame.cap_v] = a4
            a0 = 0
            mem64[stack + frame.found_v] = a0

            if buf ~= 0 then
                if blen ~= 0 then
                    if alias_p ~= 0 then
                        if a3 ~= 0 then
                            if a4 ~= 0 then
                                a0 = mem8[alias_p]
                                if a0 ~= 0 then
                                    pos = 0
                                    state = 0
                                    while pos <u blen do
                                        // Find next '<'
                                        while pos <u blen do
                                            a0 = mem8[buf + pos]
                                            if a0 == '<' then
                                                break
                                            end
                                            pos += 1
                                        end
                                        if pos >=u blen then
                                            break
                                        end

                                        // Check for XML comment "<!-- ... -->"
                                        a0 = pos
                                        a0 += 4
                                        a4 = 0
                                        if a0 <=u blen then
                                            a2 = buf
                                            a2 += pos
                                            a1 = mem8[a2 + 1]
                                            if a1 == '!' then
                                                a1 = mem8[a2 + 2]
                                                if a1 == '-' then
                                                    a1 = mem8[a2 + 3]
                                                    if a1 == '-' then
                                                        a4 = 1
                                                    end
                                                end
                                            end
                                        end
                                        if a4 == 1 then
                                            pos += 4
                                            while pos <u blen do
                                                a0 = pos
                                                a0 += 3
                                                if a0 >u blen then
                                                    pos = blen
                                                    break
                                                end
                                                a2 = buf
                                                a2 += pos
                                                a1 = mem8[a2]
                                                if a1 == '-' then
                                                    a1 = mem8[a2 + 1]
                                                    if a1 == '-' then
                                                        a1 = mem8[a2 + 2]
                                                        if a1 == '>' then
                                                            pos += 3
                                                            break
                                                        end
                                                    end
                                                end
                                                pos += 1
                                            end
                                        else
                                            pos += 1
                                            if pos >=u blen then
                                                break
                                            end
                                            a0 = mem8[buf + pos]
                                            // Skip processing instructions <?...?> or <!DOCTYPE ...>
                                            if a0 == '?' then
                                                while pos <u blen do
                                                    a1 = mem8[buf + pos]
                                                    pos += 1
                                                    if a1 == '>' then
                                                        break
                                                    end
                                                end
                                            elseif a0 == '!' then
                                                while pos <u blen do
                                                    a1 = mem8[buf + pos]
                                                    pos += 1
                                                    if a1 == '>' then
                                                        break
                                                    end
                                                end
                                            else
                                                a1 = 0
                                                if a0 == '/' then
                                                    a1 = 1
                                                    pos += 1
                                                end
                                                mem64[stack + frame.is_close] = a1

                                                // Skip whitespace before tag name
                                                while pos <u blen do
                                                    a0 = mem8[buf + pos]
                                                    if a0 == ' ' then
                                                        pos += 1
                                                    elseif a0 == 9 then
                                                        pos += 1
                                                    elseif a0 == 10 then
                                                        pos += 1
                                                    elseif a0 == 13 then
                                                        pos += 1
                                                    else
                                                        break
                                                    end
                                                end

                                                // Capture tag name
                                                mem64[stack + frame.name_start] = pos
                                                tstart = pos
                                                while pos <u blen do
                                                    a0 = mem8[buf + pos]
                                                    if a0 == ' ' then
                                                        break
                                                    elseif a0 == 9 then
                                                        break
                                                    elseif a0 == 10 then
                                                        break
                                                    elseif a0 == 13 then
                                                        break
                                                    elseif a0 == '>' then
                                                        break
                                                    elseif a0 == '/' then
                                                        break
                                                    end
                                                    pos += 1
                                                end
                                                a0 = pos
                                                a0 -= tstart
                                                mem64[stack + frame.name_len] = a0

                                                // Scan to '>' respecting quotes; detect self-closing '/>'
                                                a1 = 0
                                                mem64[stack + frame.is_self] = a1
                                                while pos <u blen do
                                                    a0 = mem8[buf + pos]
                                                    if a0 == '>' then
                                                        pos += 1
                                                        break
                                                    elseif a0 == 34 then
                                                        // Double-quoted attr
                                                        pos += 1
                                                        while pos <u blen do
                                                            a2 = mem8[buf + pos]
                                                            pos += 1
                                                            if a2 == 34 then
                                                                break
                                                            end
                                                        end
                                                    elseif a0 == 39 then
                                                        // Single-quoted attr
                                                        pos += 1
                                                        while pos <u blen do
                                                            a2 = mem8[buf + pos]
                                                            pos += 1
                                                            if a2 == 39 then
                                                                break
                                                            end
                                                        end
                                                    else
                                                        if a0 == '/' then
                                                            a2 = pos
                                                            a2 += 1
                                                            if a2 <u blen then
                                                                a3 = mem8[buf + a2]
                                                                if a3 == '>' then
                                                                    a1 = 1
                                                                    mem64[stack + frame.is_self] = a1
                                                                end
                                                            end
                                                        end
                                                        pos += 1
                                                    end
                                                end

                                                a1 = mem64[stack + frame.is_self]
                                                if a1 == 0 then
                                                    // Check tag == "alias"
                                                    a0 = mem64[stack + frame.name_start]
                                                    a0 += buf
                                                    a1 = mem64[stack + frame.name_len]
                                                    addr.near @a2, _sf_tag_alias
                                                    invoke _sysfont_span_eq_cstr
                                                    if res == 1 then
                                                        res = 0
                                                        a0 = mem64[stack + frame.is_close]
                                                        if a0 == 0 then
                                                            state = 1
                                                        else
                                                            state = 0
                                                        end
                                                    else
                                                        // Check tag == "prefer" (when in_alias)
                                                        a3 = state
                                                        a3 &= 1
                                                        if a3 ~= 0 then
                                                            a0 = mem64[stack + frame.name_start]
                                                            a0 += buf
                                                            a1 = mem64[stack + frame.name_len]
                                                            addr.near @a2, _sf_tag_prefer
                                                            invoke _sysfont_span_eq_cstr
                                                            if res == 1 then
                                                                res = 0
                                                                a0 = mem64[stack + frame.is_close]
                                                                if a0 == 0 then
                                                                    state |= 4
                                                                else
                                                                    a1 = -5
                                                                    state &= a1
                                                                end
                                                            else
                                                                // Check opening <family ...>
                                                                a0 = mem64[stack + frame.is_close]
                                                                if a0 == 0 then
                                                                    a0 = mem64[stack + frame.name_start]
                                                                    a0 += buf
                                                                    a1 = mem64[stack + frame.name_len]
                                                                    addr.near @a2, _sf_tag_family
                                                                    invoke _sysfont_span_eq_cstr
                                                                    if res == 1 then
                                                                        res = 0
                                                                        tstart = pos
                                                                        while pos <u blen do
                                                                            a0 = mem8[buf + pos]
                                                                            if a0 == '<' then
                                                                                break
                                                                            end
                                                                            pos += 1
                                                                        end
                                                                        a1 = pos
                                                                        // Trim leading whitespace
                                                                        while tstart <u a1 do
                                                                            a0 = mem8[buf + tstart]
                                                                            if a0 == ' ' then
                                                                                tstart += 1
                                                                            elseif a0 == 9 then
                                                                                tstart += 1
                                                                            elseif a0 == 10 then
                                                                                tstart += 1
                                                                            elseif a0 == 13 then
                                                                                tstart += 1
                                                                            else
                                                                                break
                                                                            end
                                                                        end
                                                                        // Trim trailing whitespace
                                                                        while a1 >u tstart do
                                                                            a2 = a1
                                                                            a2 -= 1
                                                                            a0 = mem8[buf + a2]
                                                                            if a0 == ' ' then
                                                                                a1 = a2
                                                                            elseif a0 == 9 then
                                                                                a1 = a2
                                                                            elseif a0 == 10 then
                                                                                a1 = a2
                                                                            elseif a0 == 13 then
                                                                                a1 = a2
                                                                            else
                                                                                break
                                                                            end
                                                                        end
                                                                        a1 -= tstart
                                                                        if a1 >u 0 then
                                                                            a3 = state
                                                                            a3 &= 4
                                                                            if a3 == 0 then
                                                                                // Outside <prefer>: match alias_cstr
                                                                                a0 = buf
                                                                                a0 += tstart
                                                                                a2 = alias_p
                                                                                invoke _sysfont_span_eq_cstr_ci
                                                                                if res == 1 then
                                                                                    state |= 2
                                                                                end
                                                                                res = 0
                                                                            else
                                                                                // Inside <prefer>: if matched_alias, extract first != alias_cstr
                                                                                a3 = state
                                                                                a3 &= 2
                                                                                if a3 ~= 0 then
                                                                                    mem64[stack + frame.name_len] = a1
                                                                                    a0 = buf
                                                                                    a0 += tstart
                                                                                    a2 = alias_p
                                                                                    invoke _sysfont_span_eq_cstr_ci
                                                                                    if res == 0 then
                                                                                        a1 = mem64[stack + frame.name_len]
                                                                                        a2 = a1
                                                                                        a2 += 1
                                                                                        a3 = mem64[stack + frame.cap_v]
                                                                                        if a2 >u a3 then
                                                                                            res = 0
                                                                                            break
                                                                                        end
                                                                                        a3 = mem64[stack + frame.out_p]
                                                                                        a0 = 0
                                                                                        while a0 <u a1 do
                                                                                            a2 = tstart
                                                                                            a2 += a0
                                                                                            a2 = mem8[buf + a2]
                                                                                            mem8[a3 + a0] = a2
                                                                                            a0 += 1
                                                                                        end
                                                                                        a2 = 0
                                                                                        mem8[a3 + a1] = a2
                                                                                        a0 = 1
                                                                                        mem64[stack + frame.found_v] = a0
                                                                                        break
                                                                                    end
                                                                                    res = 0
                                                                                end
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            res = mem64[stack + frame.found_v]
        end
        ret
    end

// sysfont_scan_confd(arg0=conf_d_path, arg1=alias_cstr, arg2=out_family, arg3=cap) -> ret0=1 on match, 0 else
// Heapless min-selection scan over conf_d_path/*.conf ordered by numeric prefix first, then str.cmp.
sysfont_scan_confd:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0, res1 @ abi.ret1
        let dir_p @ abi.s0, count @ abi.s1, has_prev @ abi.s2, has_best @ abi.s3, dirfd @ abi.s4, nread @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(prev_name: u8[256], best_name: u8[256], full_path: u8[512], dent_buf: u8[2048], alias_p: u64, out_p: u64, cap_v: u64, off: u64, reclen: u64, m_addr: u64, m_len: u64, found_v: u64), align 16
            dir_p = a0
            mem64[stack + frame.alias_p] = a1
            mem64[stack + frame.out_p] = a2
            mem64[stack + frame.cap_v] = a3
            a0 = 0
            mem64[stack + frame.found_v] = a0

            if dir_p ~= 0 then
                if a1 ~= 0 then
                    if a2 ~= 0 then
                        if a3 ~= 0 then
                            count = 0
                            has_prev = 0
                            while count <u 128 do
                                // Open conf_d_path directory
                                a0 = sys.AT_FDCWD
                                a1 = dir_p
                                movi @a2, sys.O_RDONLY | sys.O_DIRECTORY | sys.O_CLOEXEC
                                if_arch x86
                                    xor r10d, r10d
                                    sys_trap sys.SYS_OPENAT
                                elseif_arch aarch64
                                    mov @a3, 0
                                    sys_trap sys.SYS_OPENAT
                                end
                                if res <s 0 then
                                    res = 0
                                    break
                                end
                                dirfd = res
                                has_best = 0

                                // Scan all dirents to find minimum *.conf strictly > prev_name
                                repeat
                                    a0 = dirfd
                                    addr_stack @a1, frame.dent_buf
                                    movi @a2, 2048
                                    invoke lfs.getdents64
                                    if res <=s 0 then
                                        break
                                    end
                                    nread = res
                                    a0 = 0
                                    mem64[stack + frame.off] = a0
                                    while a0 <u nread do
                                        addr_stack @a1, frame.dent_buf
                                        a1 += a0
                                        a2 = mem16[a1 + lfs.LinuxDirent64.d_reclen]
                                        if a2 == 0 then
                                            break
                                        end
                                        mem64[stack + frame.reclen] = a2
                                        // name = a1 + LinuxDirent64.SIZE
                                        a0 = a1
                                        a0 += lfs.LinuxDirent64.SIZE
                                        addr.near @a1, _sf_ext_conf
                                        invoke str.ends_with_ci
                                        if res == 1 then
                                            a0 = mem64[stack + frame.off]
                                            addr_stack @a1, frame.dent_buf
                                            a0 += a1
                                            a0 += lfs.LinuxDirent64.SIZE
                                            invoke str.len
                                            if res <u 256 then
                                                a4 = 1
                                                if has_prev == 1 then
                                                    a0 = mem64[stack + frame.off]
                                                    addr_stack @a1, frame.dent_buf
                                                    a0 += a1
                                                    a0 += lfs.LinuxDirent64.SIZE
                                                    addr_stack @a1, frame.prev_name
                                                    invoke _sysfont_conf_cmp
                                                    if res <=s 0 then
                                                        a4 = 0
                                                    end
                                                end
                                                if a4 == 1 then
                                                    if has_best == 1 then
                                                        a0 = mem64[stack + frame.off]
                                                        addr_stack @a1, frame.dent_buf
                                                        a0 += a1
                                                        a0 += lfs.LinuxDirent64.SIZE
                                                        addr_stack @a1, frame.best_name
                                                        invoke _sysfont_conf_cmp
                                                        if res >=s 0 then
                                                            a4 = 0
                                                        end
                                                    end
                                                end
                                                if a4 == 1 then
                                                    addr_stack @a0, frame.best_name
                                                    a1 = mem64[stack + frame.off]
                                                    addr_stack @a2, frame.dent_buf
                                                    a1 += a2
                                                    a1 += lfs.LinuxDirent64.SIZE
                                                    a2 = 256
                                                    invoke str.copy_z
                                                    has_best = 1
                                                end
                                            end
                                        end
                                        a0 = mem64[stack + frame.off]
                                        a2 = mem64[stack + frame.reclen]
                                        a0 += a2
                                        mem64[stack + frame.off] = a0
                                    end
                                until nread <=s 0

                                // Close dirfd
                                a0 = dirfd
                                if_arch x86
                                    sys_trap sys.SYS_CLOSE
                                elseif_arch aarch64
                                    sys_trap sys.SYS_CLOSE
                                end

                                if has_best == 0 then
                                    res = 0
                                    break
                                end

                                // prev_name = best_name
                                addr_stack @a0, frame.prev_name
                                addr_stack @a1, frame.best_name
                                a2 = 256
                                invoke str.copy_z
                                has_prev = 1
                                count += 1

                                // Build full_path and parse
                                addr_stack @a0, frame.full_path
                                a1 = dir_p
                                addr_stack @a2, frame.best_name
                                movi @a3, 512
                                invoke str.path_join
                                if res ~= 0 then
                                    addr_stack @a0, frame.full_path
                                    movi @a1, 262144
                                    invoke lfs.mmap_file_ro
                                    if res >s 0 then
                                        if res1 >u 0 then
                                            mem64[stack + frame.m_addr] = res
                                            mem64[stack + frame.m_len] = res1
                                            a0 := res
                                            a1 := res1
                                            a2 = mem64[stack + frame.alias_p]
                                            a3 = mem64[stack + frame.out_p]
                                            a4 = mem64[stack + frame.cap_v]
                                            invoke sysfont_parse_fontconfig
                                            nread = res
                                            a0 = mem64[stack + frame.m_addr]
                                            a1 = mem64[stack + frame.m_len]
                                            if_arch x86
                                                sys_trap sys.SYS_MUNMAP
                                            elseif_arch aarch64
                                                sys_trap sys.SYS_MUNMAP
                                            end
                                            if nread == 1 then
                                                a0 = 1
                                                mem64[stack + frame.found_v] = a0
                                                break
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            res = mem64[stack + frame.found_v]
        end
        ret
    end

// sysfont_scan_dir(arg0=dir_path, arg1=family_cstr, arg2=out_reg_path, arg3=out_bold_path, arg4=cap) -> ret0=1 if Regular found, else 0
sysfont_scan_dir:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0, res1 @ abi.ret1
        let fam @ abi.s0, out_reg @ abi.s1, out_bold @ abi.s2, cap_v @ abi.s3, best_reg @ abi.s4, best_bold @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(scratch: u8[3584], walker: lfs.DirWalker, ent: lfs.DirWalkEntry, fam_mono: u64, cur_path: u64, cur_base: u64), align 16
            fam = a1
            out_reg = a2
            out_bold = a3
            cap_v = a4
            best_reg = 0
            best_bold = 0

            if a0 ~= 0 then
                if fam ~= 0 then
                    if out_reg ~= 0 then
                        if cap_v ~= 0 then
                            a1 = mem8[fam]
                            if a1 ~= 0 then
                                // Init DirWalker (max_depth = 6)
                                a1 = a0
                                addr_stack @a0, frame.walker
                                addr_stack @a2, frame.scratch
                                movi @a3, 3584
                                a4 = 6
                                invoke lfs.dir_walk_init
                                if res == 0 then
                                    // Check if family_cstr mentions "mono"
                                    a0 = fam
                                    addr.near @a1, _sf_tok_mono
                                    invoke str.contains_ci
                                    mem64[stack + frame.fam_mono] = res

                                    repeat
                                        addr_stack @a0, frame.walker
                                        addr_stack @a1, frame.ent
                                        invoke lfs.dir_walk_next
                                        if res <=s 0 then
                                            break
                                        end

                                        // Skip known directories
                                        a0 = mem8[stack + frame.ent + lfs.DirWalkEntry.d_type]
                                        if a0 ~= sys.DT_DIR then
                                            a1 = mem64[stack + frame.ent + lfs.DirWalkEntry.path_ptr]
                                            a2 = mem32[stack + frame.ent + lfs.DirWalkEntry.path_len]
                                            a2 += 1
                                            if a2 <=u cap_v then
                                                mem64[stack + frame.cur_path] = a1
                                                a0 = a1
                                                invoke _sysfont_is_ttf_or_ttc
                                                if res == 1 then
                                                    // Extract basename (after last '/')
                                                    a0 = mem64[stack + frame.cur_path]
                                                    a1 = a0
                                                    a2 = mem8[a0]
                                                    while a2 ~= 0 do
                                                        if a2 == '/' then
                                                            a1 = a0
                                                            a1 += 1
                                                        end
                                                        a0 += 1
                                                        a2 = mem8[a0]
                                                    end
                                                    mem64[stack + frame.cur_base] = a1

                                                    // Match family_cstr against basename
                                                    a0 = a1
                                                    a1 = fam
                                                    invoke str.contains_ci_norm
                                                    if res == 1 then
                                                        // Prevent "Noto Sans" from matching "NotoSansMono"
                                                        a0 = mem64[stack + frame.fam_mono]
                                                        if a0 == 0 then
                                                            a0 = mem64[stack + frame.cur_base]
                                                            addr.near @a1, _sf_tok_mono
                                                            invoke str.contains_ci
                                                            if res == 1 then
                                                                a3 = 0
                                                            else
                                                                a3 = 1
                                                            end
                                                        else
                                                            a3 = 1
                                                        end
                                                        if a3 == 1 then
                                                            // Validate readable regular file (accepts symlinked .ttf, rejects .ttf dirs)
                                                            a0 = mem64[stack + frame.cur_path]
                                                            invoke _sysfont_is_reg_file
                                                            if res == 1 then
                                                                a0 = mem64[stack + frame.cur_base]
                                                                invoke _sysfont_score_face
                                                                if res >u best_reg then
                                                                    best_reg = res
                                                                    a0 = out_reg
                                                                    a1 = mem64[stack + frame.cur_path]
                                                                    a2 = cap_v
                                                                    invoke str.copy_z
                                                                elseif out_bold ~= 0 then
                                                                    if res1 >u best_bold then
                                                                        best_bold = res1
                                                                        a0 = out_bold
                                                                        a1 = mem64[stack + frame.cur_path]
                                                                        a2 = cap_v
                                                                        invoke str.copy_z
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    until best_reg <s 0

                                    addr_stack @a0, frame.walker
                                    invoke lfs.dir_walk_close
                                end
                            end
                        end
                    end
                end
            end
            if best_reg ~= 0 then
                res = 1
            else
                res = 0
            end
        end
        ret
    end

// sysfont_resolve(arg0=query_cstr, arg1=envp, arg2=out_reg_path, arg3=out_bold_path, arg4=cap) -> ret0=1 on success, 0 on failure
sysfont_resolve:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0, res1 @ abi.ret1
        let query @ abi.s0, envp @ abi.s1, out_reg @ abi.s2, out_bold @ abi.s3, cap_v @ abi.s4, idx @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(cfg_base: u8[256], path_buf: u8[512], fam_buf: u8[128], bold_q: u8[256], qkind: u64, done: u64, m_addr: u64, m_len: u64), align 16
            query = a0
            envp = a1
            out_reg = a2
            out_bold = a3
            cap_v = a4
            a0 = 0
            mem64[stack + frame.done] = a0

            if out_reg == 0 then
                res = 0
            elseif cap_v == 0 then
                res = 0
            else
                // Zero output buffers at entry
                a0 = 0
                mem8[out_reg] = a0
                if out_bold ~= 0 then
                    mem8[out_bold] = a0
                end

                // Default NULL or empty query to "monospace"
                if query == 0 then
                    addr.near @query, _sf_q_mono
                else
                    a0 = mem8[query]
                    if a0 == 0 then
                        addr.near @query, _sf_q_mono
                    end
                end

                // ---- Tier 1: fc-match (unless SYSFONT_NO_FCMATCH == "1") ----
                a0 = envp
                addr.near @a1, _sf_env_no_fc
                invoke cli.env_get
                a1 = 0
                if res ~= 0 then
                    a0 := res
                    addr.near @a1, _sf_str_1
                    invoke str.eq
                    a1 = res
                end

                if a1 == 0 then
                    idx = 0
                    while idx <u 4 do
                        if idx == 0 then
                            addr.near @a0, _sf_fc_exe0
                        elseif idx == 1 then
                            addr.near @a0, _sf_fc_exe1
                        elseif idx == 2 then
                            addr.near @a0, _sf_fc_exe2
                        else
                            addr.near @a0, _sf_fc_exe3
                        end
                        a1 = query
                        a2 = envp
                        a3 = out_reg
                        a4 = cap_v
                        invoke sysfont_fc_match_exe
                        if res == 1 then
                            if out_bold ~= 0 then
                                // Build "<query>:bold"
                                a0 = query
                                invoke str.len
                                a1 = res
                                a2 = a1
                                a2 += 6
                                a3 = 0
                                if a2 <=u 256 then
                                    addr_stack @a0, frame.bold_q
                                    a2 = 0
                                    while a2 <u a1 do
                                        a4 = mem8[query + a2]
                                        mem8[a0 + a2] = a4
                                        a2 += 1
                                    end
                                    a4 = ':'
                                    mem8[a0 + a2] = a4
                                    a2 += 1
                                    a4 = 'b'
                                    mem8[a0 + a2] = a4
                                    a2 += 1
                                    a4 = 'o'
                                    mem8[a0 + a2] = a4
                                    a2 += 1
                                    a4 = 'l'
                                    mem8[a0 + a2] = a4
                                    a2 += 1
                                    a4 = 'd'
                                    mem8[a0 + a2] = a4
                                    a2 += 1
                                    a4 = 0
                                    mem8[a0 + a2] = a4

                                    if idx == 0 then
                                        addr.near @a0, _sf_fc_exe0
                                    elseif idx == 1 then
                                        addr.near @a0, _sf_fc_exe1
                                    elseif idx == 2 then
                                        addr.near @a0, _sf_fc_exe2
                                    else
                                        addr.near @a0, _sf_fc_exe3
                                    end
                                    addr_stack @a1, frame.bold_q
                                    a2 = envp
                                    a3 = out_bold
                                    a4 = cap_v
                                    invoke sysfont_fc_match_exe
                                    a3 = res
                                end
                                if a3 == 0 then
                                    a0 = out_bold
                                    a1 = out_reg
                                    a2 = cap_v
                                    invoke str.copy_z
                                end
                            end
                            a0 = 1
                            mem64[stack + frame.done] = a0
                            break
                        end
                        idx += 1
                    end
                end

                // ---- Tier 2: Pure-syscall config extraction ----
                a0 = mem64[stack + frame.done]
                if a0 == 0 then
                    // Classify query: 0=monospace, 1=sans-serif, 2=serif, 3=explicit
                    a0 = query
                    addr.near @a1, _sf_q_mono
                    invoke str.eq_ci
                    if res == 1 then
                        a0 = 0
                    else
                        a0 = query
                        addr.near @a1, _sf_q_sans
                        invoke str.eq_ci
                        if res == 1 then
                            a0 = 1
                        else
                            a0 = query
                            addr.near @a1, _sf_q_serif
                            invoke str.eq_ci
                            if res == 1 then
                                a0 = 2
                            else
                                a0 = 3
                            end
                        end
                    end
                    mem64[stack + frame.qkind] = a0

                    // Compute cfg_base: absolute nonempty XDG_CONFIG_HOME, else $HOME/.config
                    a0 = 0
                    mem8[stack + frame.cfg_base] = a0
                    a0 = envp
                    addr.near @a1, _sf_env_xdg_cfg
                    invoke cli.env_get
                    a2 = 0
                    if res ~= 0 then
                        a1 = mem8[res]
                        if a1 == '/' then
                            idx = res
                            a0 := res
                            invoke str.len
                            if res <u 256 then
                                addr_stack @a0, frame.cfg_base
                                a1 = idx
                                a2 = 256
                                invoke str.copy_z
                            end
                            a2 = 1
                        end
                    end
                    if a2 == 0 then
                        a0 = envp
                        addr.near @a1, _sf_env_home
                        invoke cli.env_get
                        if res ~= 0 then
                            a1 = mem8[res]
                            if a1 ~= 0 then
                                a1 = res
                                addr_stack @a0, frame.cfg_base
                                addr.near @a2, _sf_sub_dot_config
                                a3 = 256
                                invoke str.path_join
                            end
                        end
                    end

                    // 2a. KDE (<cfg_base>/kdeglobals) for monospace ("fixed") or sans-serif ("font")
                    a0 = mem8[stack + frame.cfg_base]
                    a1 = mem64[stack + frame.qkind]
                    if a0 ~= 0 then
                        if a1 <=u 1 then
                            addr_stack @a0, frame.path_buf
                            addr_stack @a1, frame.cfg_base
                            addr.near @a2, _sf_file_kdeglobals
                            movi @a3, 512
                            invoke str.path_join
                            if res ~= 0 then
                                addr_stack @a0, frame.path_buf
                                movi @a1, 262144
                                invoke lfs.mmap_file_ro
                                if res >s 0 then
                                    if res1 >u 0 then
                                        mem64[stack + frame.m_addr] = res
                                        mem64[stack + frame.m_len] = res1
                                        a0 := res
                                        a1 := res1
                                        a3 = mem64[stack + frame.qkind]
                                        if a3 == 0 then
                                            addr.near @a2, _sf_kde_fixed
                                        else
                                            addr.near @a2, _sf_kde_font
                                        end
                                        addr_stack @a3, frame.fam_buf
                                        a4 = 128
                                        invoke sysfont_parse_kdeglobals
                                        idx = res
                                        a0 = mem64[stack + frame.m_addr]
                                        a1 = mem64[stack + frame.m_len]
                                        if_arch x86
                                            sys_trap sys.SYS_MUNMAP
                                        elseif_arch aarch64
                                            sys_trap sys.SYS_MUNMAP
                                        end
                                        if idx == 1 then
                                            a0 = envp
                                            addr_stack @a1, frame.fam_buf
                                            a2 = out_reg
                                            a3 = out_bold
                                            a4 = cap_v
                                            invoke _sysfont_scan_roots
                                            if res == 1 then
                                                a0 = 1
                                                mem64[stack + frame.done] = a0
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end

                    // 2b. Fontconfig XML: <cfg_base>/fontconfig/fonts.conf
                    a0 = mem64[stack + frame.done]
                    if a0 == 0 then
                        a0 = mem8[stack + frame.cfg_base]
                        if a0 ~= 0 then
                            addr_stack @a0, frame.path_buf
                            addr_stack @a1, frame.cfg_base
                            addr.near @a2, _sf_sub_fc_fonts
                            movi @a3, 512
                            invoke str.path_join
                            if res ~= 0 then
                                addr_stack @a0, frame.path_buf
                                a1 = query
                                a2 = envp
                                a3 = out_reg
                                a4 = out_bold
                                a5 = cap_v
                                invoke _sysfont_try_fc_file
                                if res == 1 then
                                    a0 = 1
                                    mem64[stack + frame.done] = a0
                                end
                            end
                        end
                    end

                    // 2c. /etc/fonts/local.conf
                    a0 = mem64[stack + frame.done]
                    if a0 == 0 then
                        addr.near @a0, _sf_etc_local_conf
                        a1 = query
                        a2 = envp
                        a3 = out_reg
                        a4 = out_bold
                        a5 = cap_v
                        invoke _sysfont_try_fc_file
                        if res == 1 then
                            a0 = 1
                            mem64[stack + frame.done] = a0
                        end
                    end

                    // 2d. /etc/fonts/conf.d
                    a0 = mem64[stack + frame.done]
                    if a0 == 0 then
                        addr.near @a0, _sf_etc_conf_d
                        a1 = query
                        addr_stack @a2, frame.fam_buf
                        a3 = 128
                        invoke sysfont_scan_confd
                        if res == 1 then
                            a0 = envp
                            addr_stack @a1, frame.fam_buf
                            a2 = out_reg
                            a3 = out_bold
                            a4 = cap_v
                            invoke _sysfont_scan_roots
                            if res == 1 then
                                a0 = 1
                                mem64[stack + frame.done] = a0
                            end
                        end
                    end

                    // 2e. /etc/fonts/fonts.conf
                    a0 = mem64[stack + frame.done]
                    if a0 == 0 then
                        addr.near @a0, _sf_etc_fonts_conf
                        a1 = query
                        a2 = envp
                        a3 = out_reg
                        a4 = out_bold
                        a5 = cap_v
                        invoke _sysfont_try_fc_file
                        if res == 1 then
                            a0 = 1
                            mem64[stack + frame.done] = a0
                        end
                    end

                    // 2f. Explicit non-generic family scan
                    a0 = mem64[stack + frame.done]
                    if a0 == 0 then
                        a1 = mem64[stack + frame.qkind]
                        if a1 == 3 then
                            a0 = envp
                            a1 = query
                            a2 = out_reg
                            a3 = out_bold
                            a4 = cap_v
                            invoke _sysfont_scan_roots
                            if res == 1 then
                                a0 = 1
                                mem64[stack + frame.done] = a0
                            end
                        end
                    end
                end

                // ---- Tier 3: Priority fallback families ----
                a0 = mem64[stack + frame.done]
                if a0 == 0 then
                    a1 = mem64[stack + frame.qkind]
                    if a1 == 0 then
                        // monospace fallbacks (10)
                        idx = 0
                        while idx <u 10 do
                            if idx == 0 then
                                addr.near @a1, _sf_fb_m0
                            elseif idx == 1 then
                                addr.near @a1, _sf_fb_m1
                            elseif idx == 2 then
                                addr.near @a1, _sf_fb_m2
                            elseif idx == 3 then
                                addr.near @a1, _sf_fb_m3
                            elseif idx == 4 then
                                addr.near @a1, _sf_fb_m4
                            elseif idx == 5 then
                                addr.near @a1, _sf_fb_m5
                            elseif idx == 6 then
                                addr.near @a1, _sf_fb_m6
                            elseif idx == 7 then
                                addr.near @a1, _sf_fb_m7
                            elseif idx == 8 then
                                addr.near @a1, _sf_fb_m8
                            else
                                addr.near @a1, _sf_fb_m9
                            end
                            a0 = envp
                            a2 = out_reg
                            a3 = out_bold
                            a4 = cap_v
                            invoke _sysfont_scan_roots
                            if res == 1 then
                                a0 = 1
                                mem64[stack + frame.done] = a0
                                break
                            end
                            idx += 1
                        end
                    elseif a1 == 1 then
                        // sans-serif fallbacks (6)
                        idx = 0
                        while idx <u 6 do
                            if idx == 0 then
                                addr.near @a1, _sf_fb_s0
                            elseif idx == 1 then
                                addr.near @a1, _sf_fb_s1
                            elseif idx == 2 then
                                addr.near @a1, _sf_fb_s2
                            elseif idx == 3 then
                                addr.near @a1, _sf_fb_s3
                            elseif idx == 4 then
                                addr.near @a1, _sf_fb_s4
                            else
                                addr.near @a1, _sf_fb_s5
                            end
                            a0 = envp
                            a2 = out_reg
                            a3 = out_bold
                            a4 = cap_v
                            invoke _sysfont_scan_roots
                            if res == 1 then
                                a0 = 1
                                mem64[stack + frame.done] = a0
                                break
                            end
                            idx += 1
                        end
                    elseif a1 == 2 then
                        // serif fallbacks (4)
                        idx = 0
                        while idx <u 4 do
                            if idx == 0 then
                                addr.near @a1, _sf_fb_r0
                            elseif idx == 1 then
                                addr.near @a1, _sf_fb_r1
                            elseif idx == 2 then
                                addr.near @a1, _sf_fb_r2
                            else
                                addr.near @a1, _sf_fb_r3
                            end
                            a0 = envp
                            a2 = out_reg
                            a3 = out_bold
                            a4 = cap_v
                            invoke _sysfont_scan_roots
                            if res == 1 then
                                a0 = 1
                                mem64[stack + frame.done] = a0
                                break
                            end
                            idx += 1
                        end
                    end
                end

                res = mem64[stack + frame.done]
            end
        end
        ret
    end

// ---- Immutable String Literals (in text region, PC-relative via addr.near) ----
_sf_ext_ttf:         byte ".ttf", 0
_sf_ext_ttc:         byte ".ttc", 0
_sf_ext_conf:        byte ".conf", 0

_sf_arg_f:           byte "-f", 0
_sf_arg_fmt:         byte "%{file}", 10, 0
_sf_arg_dd:          byte "--", 0

_sf_sec_general:     byte "General", 0
_sf_kde_fixed:       byte "fixed", 0
_sf_kde_font:        byte "font", 0

_sf_tag_alias:       byte "alias", 0
_sf_tag_prefer:      byte "prefer", 0
_sf_tag_family:      byte "family", 0

_sf_tok_bold:        byte "bold", 0
_sf_tok_dash_bd:     byte "-bd", 0
_sf_tok_bd_dot:      byte "bd.", 0
_sf_tok_italic:      byte "italic", 0
_sf_tok_oblique:     byte "oblique", 0
_sf_tok_regular:     byte "regular", 0
_sf_tok_book:        byte "book", 0
_sf_tok_medium:      byte "medium", 0
_sf_tok_light:       byte "light", 0
_sf_tok_thin:        byte "thin", 0
_sf_tok_condensed:   byte "condensed", 0
_sf_tok_semibold:    byte "semibold", 0
_sf_tok_extrabold:   byte "extrabold", 0
_sf_tok_demibold:    byte "demibold", 0
_sf_tok_ultrabold:   byte "ultrabold", 0
_sf_tok_mono:        byte "mono", 0

_sf_env_no_fc:       byte "SYSFONT_NO_FCMATCH", 0
_sf_str_1:           byte "1", 0
_sf_env_xdg_cfg:     byte "XDG_CONFIG_HOME", 0
_sf_env_xdg_data:    byte "XDG_DATA_HOME", 0
_sf_env_home:        byte "HOME", 0

_sf_q_mono:          byte "monospace", 0
_sf_q_sans:          byte "sans-serif", 0
_sf_q_serif:         byte "serif", 0

_sf_fc_exe0:         byte "/usr/bin/fc-match", 0
_sf_fc_exe1:         byte "/bin/fc-match", 0
_sf_fc_exe2:         byte "/usr/local/bin/fc-match", 0
_sf_fc_exe3:         byte "/run/current-system/sw/bin/fc-match", 0

_sf_sub_fonts:       byte "fonts", 0
_sf_sub_local_fonts: byte ".local/share/fonts", 0
_sf_sub_dot_fonts:   byte ".fonts", 0
_sf_sub_dot_config:  byte ".config", 0
_sf_file_kdeglobals: byte "kdeglobals", 0
_sf_sub_fc_fonts:    byte "fontconfig/fonts.conf", 0

_sf_root_usr_local:  byte "/usr/local/share/fonts", 0
_sf_root_usr_share:  byte "/usr/share/fonts", 0
_sf_etc_local_conf:  byte "/etc/fonts/local.conf", 0
_sf_etc_conf_d:      byte "/etc/fonts/conf.d", 0
_sf_etc_fonts_conf:  byte "/etc/fonts/fonts.conf", 0

// Tier 3 monospace fallbacks
_sf_fb_m0:           byte "JetBrains Mono", 0
_sf_fb_m1:           byte "Fira Code", 0
_sf_fb_m2:           byte "Cascadia", 0
_sf_fb_m3:           byte "Hack", 0
_sf_fb_m4:           byte "DejaVu Sans Mono", 0
_sf_fb_m5:           byte "Liberation Mono", 0
_sf_fb_m6:           byte "Noto Sans Mono", 0
_sf_fb_m7:           byte "Ubuntu Mono", 0
_sf_fb_m8:           byte "Droid Sans Mono", 0
_sf_fb_m9:           byte "FreeMono", 0

// Tier 3 sans-serif fallbacks
_sf_fb_s0:           byte "Noto Sans", 0
_sf_fb_s1:           byte "DejaVu Sans", 0
_sf_fb_s2:           byte "Liberation Sans", 0
_sf_fb_s3:           byte "Ubuntu", 0
_sf_fb_s4:           byte "Cantarell", 0
_sf_fb_s5:           byte "FreeSans", 0

// Tier 3 serif fallbacks
_sf_fb_r0:           byte "Noto Serif", 0
_sf_fb_r1:           byte "DejaVu Serif", 0
_sf_fb_r2:           byte "Liberation Serif", 0
_sf_fb_r3:           byte "FreeSerif", 0

align 4
end
