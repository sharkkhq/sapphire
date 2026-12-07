// std/os/config_dir.asm — Layer 2: Cross-Platform User Config Directory Resolver & Creator
// Targets: `sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`, `win64_a64`.
// Zero hidden mutable globals; 0 bytes emitted on import; all public functions take <= 4 GP args.
//
// Caller emits:
//   - Linux / macOS: `emit cfg.text`
//   - Windows: `emit cfg.text` (plus `wproc.*` and `wfs.*` regions for PE imports)
//
// Unified Public API (all 4 GP arguments):
//   config_dir_resolve(app_name: *const u8, envp_or_null: **const u8, dst_buf: *u8, cap: usize) -> usize
//     Lookup ONLY (does not touch filesystem). Returns path length (excluding NUL) in (0, cap),
//     or 0 on invalid app_name, missing env var, or buffer too small (never returns truncated path).
//   config_dir_ensure(app_name: *const u8, envp_or_null: **const u8, dst_buf: *u8, cap: usize) -> usize
//     Resolves path AND ensures parent + app directories exist (mkdir -p with 0700 on POSIX,
//     CreateDirectoryA / fs_is_dir on Windows). Returns path length (excluding NUL) or 0 on failure.
//
// Platform Resolution Rules:
//   - Linux (sysv_x64, aapcs64):
//       1. $XDG_CONFIG_HOME/<app_name> if XDG_CONFIG_HOME is set, non-empty, AND absolute (starts with '/').
//       2. Fallback: $HOME/.config/<app_name> (requires non-empty HOME).
//   - macOS (darwin_a64):
//       $HOME/Library/Application Support/<app_name> (requires non-empty HOME).
//   - Windows (win64_x64, win64_a64):
//       %APPDATA%\<app_name> (ignores envp_or_null; reads APPDATA via win32_proc.env_get).
//
// app_name Validation (all platforms):
//   Must be a single safe path component: non-empty, no '/', no '\', not ".", not "..".

if_arch x86
    bits 64
end

if_abi win64
    import "../abi/win32.asm" as w32
    import "win32_proc.asm" as wproc
    import "win32_fs.asm" as wfs
elseif_abi darwin_a64
    import "../abi/darwin.asm" as dar
    _CFG_DAR_EEXIST = 17
elseif_abi none
else
    import "../abi/linux.asm" as sys
end

if_abi none
else

// ============================================================================
// Machine-Checkable Contracts
// ============================================================================

if_abi win64
    contract config_dir_resolve
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
        outputs   abi.ret0
        clobbers  abi.volatile, abi.lr, flags
        stack_max 128
        stack_net 0
    end
    contract config_dir_ensure
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
        outputs   abi.ret0
        clobbers  abi.volatile, abi.lr, flags
        stack_max 192
        stack_net 0
    end
elseif_abi darwin_a64
    contract config_dir_resolve
        inputs    x0, x1, x2, x3
        outputs   x0
        clobbers  x1, x2, x3, x9, x10, x11, x12, x13, x14, x15, x16, flags
        stack_max 64
        stack_net 0
    end
    contract config_dir_ensure
        inputs    x0, x1, x2, x3
        outputs   x0
        clobbers  x1, x2, x3, x9, x10, x11, x12, x13, x14, x15, x16, x30, flags
        stack_max 288
        stack_net 0
    end
else
    // Linux (sysv_x64 & aapcs64)
    contract config_dir_resolve
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 128
        stack_net 0
    end
    contract config_dir_ensure
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, abi.lr, abi.syscall_clobbers, flags
        stack_max 448
        stack_net 0
    end
end

// ============================================================================
// Implementation Region
// ============================================================================

region text, align=16

if_abi win64

if_arch aarch64

// config_dir_resolve(x0=app_name, x1=envp_ignored, x2=dst_buf, x3=cap) -> x0=len or 0
align 4
config_dir_resolve:
    frame save x29, x30, x19, x20, x21, x22 align 16
        mov x19, x0                     // app_name
        mov x20, x2                     // dst_buf
        mov x21, x3                     // cap

        cbz x20, .cdr_fail_nobuf
        cbz x21, .cdr_fail_nobuf
        strb wzr, [x20]
        cmp x21, 1
        b.ls .cdr_fail
        cbz x19, .cdr_fail

        // Validate app_name: non-empty, no '/', no '\', not ".", not ".."
        mov x22, 0                      // app_len
    .cdr_val_lp:
        ldrb w9, [x19, x22]
        cbz w9, .cdr_val_done
        cmp w9, '/'
        b.eq .cdr_fail
        cmp w9, '\\'
        b.eq .cdr_fail
        add x22, x22, 1
        b .cdr_val_lp
    .cdr_val_done:
        cbz x22, .cdr_fail
        cmp x22, 1
        b.ne .cdr_chk_dotdot
        ldrb w9, [x19, 0]
        cmp w9, '.'
        b.eq .cdr_fail
        b .cdr_get_env
    .cdr_chk_dotdot:
        cmp x22, 2
        b.ne .cdr_get_env
        ldrb w9, [x19, 0]
        cmp w9, '.'
        b.ne .cdr_get_env
        ldrb w9, [x19, 1]
        cmp w9, '.'
        b.eq .cdr_fail

    .cdr_get_env:
        // Clamp cap to u32 max for Win32 GetEnvironmentVariableA
        movi x9, 0xFFFFFFFF
        cmp x21, x9
        csel x2, x21, x9, lo
        addr x0, _cfg_s_appdata
        mov x1, x20
        bl wproc.env_get
        // w0 = len (0 if missing, >= cap if too small)
        cbz w0, .cdr_fail
        mov w9, w0                      // zero-extend into x9 = base_len
        cmp x9, x21
        b.hs .cdr_fail

        // Strip trailing '\' or '/' from APPDATA
    .cdr_strip_lp:
        cbz x9, .cdr_fail
        sub x10, x9, 1
        ldrb w11, [x20, x10]
        cmp w11, '\\'
        b.eq .cdr_strip_dec
        cmp w11, '/'
        b.ne .cdr_strip_done
    .cdr_strip_dec:
        mov x9, x10
        b .cdr_strip_lp
    .cdr_strip_done:
        cbz x9, .cdr_fail

        // total = base_len + 1 + app_len; need total + 1 <= cap
        add x10, x9, 1
        add x10, x10, x22               // total
        add x11, x10, 1
        cmp x11, x21
        b.hi .cdr_fail

        mov w11, '\\'
        strb w11, [x20, x9]
        add x9, x9, 1
        mov x11, 0
    .cdr_cp_app:
        cmp x11, x22
        b.hs .cdr_cp_done
        ldrb w12, [x19, x11]
        strb w12, [x20, x9]
        add x9, x9, 1
        add x11, x11, 1
        b .cdr_cp_app
    .cdr_cp_done:
        strb wzr, [x20, x10]
        mov x0, x10
        b .cdr_ret

    .cdr_fail:
        strb wzr, [x20]
    .cdr_fail_nobuf:
        mov x0, 0
    .cdr_ret:
    end
    ret

// config_dir_ensure(x0=app_name, x1=envp_ignored, x2=dst_buf, x3=cap) -> x0=len or 0
align 4
config_dir_ensure:
    frame save x29, x30, x19, x20 align 16
        mov x19, x2                     // dst_buf
        bl config_dir_resolve
        cbz x0, .cde_ret
        mov x20, x0                     // total_len

        mov x0, x19
        bl wfs.fs_mkdir
        cbnz x0, .cde_ok

        mov x0, x19
        bl wfs.fs_is_dir
        cbnz x0, .cde_ok

        strb wzr, [x19]
        mov x0, 0
        b .cde_ret
    .cde_ok:
        mov x0, x20
    .cde_ret:
    end
    ret

elseif_arch x86_64

// config_dir_resolve(rcx=app_name, rdx=envp_ignored, r8=dst_buf, r9=cap) -> rax=len or 0
align 16
config_dir_resolve:
    frame save rbx, r12, r13, r14, outargs 32 align 16
        mov rbx, rcx                    // app_name
        mov r12, r8                     // dst_buf
        mov r13, r9                     // cap

        test r12, r12
        jz .cdr_fail_nobuf
        test r13, r13
        jz .cdr_fail_nobuf
        mov byte [r12], 0
        cmp r13, 1
        jbe .cdr_fail
        test rbx, rbx
        jz .cdr_fail

        // Validate app_name: non-empty, no '/', no '\', not ".", not ".."
        xor r14d, r14d                  // app_len
    .cdr_val_lp:
        mov al, [rbx + r14]
        test al, al
        jz .cdr_val_done
        cmp al, '/'
        je .cdr_fail
        cmp al, '\\'
        je .cdr_fail
        add r14, 1
        jmp .cdr_val_lp
    .cdr_val_done:
        test r14, r14
        jz .cdr_fail
        cmp r14, 1
        jne .cdr_chk_dotdot
        cmp byte [rbx], '.'
        je .cdr_fail
        jmp .cdr_get_env
    .cdr_chk_dotdot:
        cmp r14, 2
        jne .cdr_get_env
        cmp byte [rbx], '.'
        jne .cdr_get_env
        cmp byte [rbx + 1], '.'
        je .cdr_fail

    .cdr_get_env:
        mov eax, 0xFFFFFFFF
        cmp r13, rax
        mov r8, r13
        cmova r8, rax
        lea rcx, [rel _cfg_s_appdata]
        mov rdx, r12
        call wproc.env_get
        mov eax, eax                    // zero-extend base_len
        test rax, rax
        jz .cdr_fail
        cmp rax, r13
        jae .cdr_fail

        // Strip trailing '\' or '/'
    .cdr_strip_lp:
        test rax, rax
        jz .cdr_fail
        mov cl, [r12 + rax - 1]
        cmp cl, '\\'
        je .cdr_strip_dec
        cmp cl, '/'
        jne .cdr_strip_done
    .cdr_strip_dec:
        sub rax, 1
        jmp .cdr_strip_lp
    .cdr_strip_done:
        test rax, rax
        jz .cdr_fail

        // total = base_len + 1 + app_len; need total + 1 <= cap
        lea rcx, [rax + r14 + 1]        // total
        lea rdx, [rcx + 1]
        cmp rdx, r13
        ja .cdr_fail

        mov byte [r12 + rax], '\\'
        add rax, 1
        xor edx, edx
    .cdr_cp_app:
        cmp rdx, r14
        jae .cdr_cp_done
        mov r8b, [rbx + rdx]
        mov [r12 + rax], r8b
        add rax, 1
        add rdx, 1
        jmp .cdr_cp_app
    .cdr_cp_done:
        mov byte [r12 + rcx], 0
        mov rax, rcx
        jmp .cdr_ret

    .cdr_fail:
        mov byte [r12], 0
    .cdr_fail_nobuf:
        xor eax, eax
    .cdr_ret:
    end
    ret

// config_dir_ensure(rcx=app_name, rdx=envp_ignored, r8=dst_buf, r9=cap) -> rax=len or 0
align 16
config_dir_ensure:
    frame save rbx, r12, outargs 32 align 16
        mov rbx, r8                     // dst_buf
        call config_dir_resolve
        test rax, rax
        jz .cde_ret
        mov r12, rax                    // total_len

        mov rcx, rbx
        call wfs.fs_mkdir
        test rax, rax
        jnz .cde_ok

        mov rcx, rbx
        call wfs.fs_is_dir
        test rax, rax
        jnz .cde_ok

        mov byte [rbx], 0
        xor eax, eax
        jmp .cde_ret
    .cde_ok:
        mov rax, r12
    .cde_ret:
    end
    ret

end

align 4
_cfg_s_appdata:
    byte "APPDATA", 0
align 4

elseif_abi darwin_a64

// config_dir_resolve(x0=app_name, x1=envp, x2=dst_buf, x3=cap) -> x0=len or 0
// Resolves "$HOME/Library/Application Support/<app_name>" on macOS ARM64.
align 4
config_dir_resolve:
    cbz x2, .dar_cdr_early0
    cbz x3, .dar_cdr_early0
    strb wzr, [x2]
    cmp x3, 1
    b.ls .dar_cdr_early0
    cbz x0, .dar_cdr_early0
    cbz x1, .dar_cdr_early0

    frame save x19, x20, x21, x22, x23, x24, align 16
        mov x19, x0                     // app_name
        mov x20, x1                     // envp
        mov x21, x2                     // dst_buf
        mov x22, x3                     // cap

        // Validate app_name
        mov x23, 0                      // app_len
    .dar_val_lp:
        ldrb w9, [x19, x23]
        cbz w9, .dar_val_done
        cmp w9, '/'
        b.eq .dar_fail
        cmp w9, '\\'
        b.eq .dar_fail
        add x23, x23, 1
        b .dar_val_lp
    .dar_val_done:
        cbz x23, .dar_fail
        cmp x23, 1
        b.ne .dar_chk_dd
        ldrb w9, [x19, 0]
        cmp w9, '.'
        b.eq .dar_fail
        b .dar_find_home
    .dar_chk_dd:
        cmp x23, 2
        b.ne .dar_find_home
        ldrb w9, [x19, 0]
        cmp w9, '.'
        b.ne .dar_find_home
        ldrb w9, [x19, 1]
        cmp w9, '.'
        b.eq .dar_fail

    .dar_find_home:
        mov x24, 0                      // home_ptr
    .dar_env_lp:
        ldr x9, [x20], 8
        cbz x9, .dar_env_done
        ldrb w10, [x9, 0]
        cmp w10, 'H'
        b.ne .dar_env_lp
        ldrb w10, [x9, 1]
        cmp w10, 'O'
        b.ne .dar_env_lp
        ldrb w10, [x9, 2]
        cmp w10, 'M'
        b.ne .dar_env_lp
        ldrb w10, [x9, 3]
        cmp w10, 'E'
        b.ne .dar_env_lp
        ldrb w10, [x9, 4]
        cmp w10, '='
        b.ne .dar_env_lp
        add x24, x9, 5
    .dar_env_done:
        cbz x24, .dar_fail
        ldrb w9, [x24]
        cbz w9, .dar_fail

        // Compute home_len and strip trailing '/' while > 1
        mov x9, 0
    .dar_hlen_lp:
        ldrb w10, [x24, x9]
        cbz w10, .dar_hlen_done
        add x9, x9, 1
        b .dar_hlen_lp
    .dar_hlen_done:
    .dar_hstrip:
        cmp x9, 1
        b.ls .dar_hstrip_done
        sub x10, x9, 1
        ldrb w11, [x24, x10]
        cmp w11, '/'
        b.ne .dar_hstrip_done
        mov x9, x10
        b .dar_hstrip
    .dar_hstrip_done:

        // need_slash = 0 if home == "/" else 1
        mov x11, 1
        cmp x9, 1
        b.ne .dar_calc_tot
        ldrb w10, [x24, 0]
        cmp w10, '/'
        b.ne .dar_calc_tot
        mov x11, 0
    .dar_calc_tot:
        // "Library/Application Support/" = 28 bytes
        add x12, x9, x11
        add x12, x12, 28
        add x12, x12, x23               // total_len
        add x13, x12, 1
        cmp x13, x22
        b.hi .dar_fail

        // Copy home
        mov x10, 0
    .dar_cp_h:
        cmp x10, x9
        b.hs .dar_cp_h_done
        ldrb w14, [x24, x10]
        strb w14, [x21, x10]
        add x10, x10, 1
        b .dar_cp_h
    .dar_cp_h_done:
        cbz x11, .dar_cp_mid_init
        mov w14, '/'
        strb w14, [x21, x10]
        add x10, x10, 1
    .dar_cp_mid_init:
        addr x13, _cfg_dar_mid
        mov x14, 0
    .dar_cp_mid:
        cmp x14, 28
        b.hs .dar_cp_app_init
        ldrb w15, [x13, x14]
        strb w15, [x21, x10]
        add x10, x10, 1
        add x14, x14, 1
        b .dar_cp_mid
    .dar_cp_app_init:
        mov x14, 0
    .dar_cp_app:
        cmp x14, x23
        b.hs .dar_cp_app_done
        ldrb w15, [x19, x14]
        strb w15, [x21, x10]
        add x10, x10, 1
        add x14, x14, 1
        b .dar_cp_app
    .dar_cp_app_done:
        strb wzr, [x21, x12]
        mov x0, x12
        b .dar_done

    .dar_fail:
        strb wzr, [x21]
        mov x0, 0
    .dar_done:
    end
    ret

.dar_cdr_early0:
    mov x0, 0
    ret

// config_dir_ensure(x0=app_name, x1=envp, x2=dst_buf, x3=cap) -> x0=len or 0
align 4
config_dir_ensure:
    frame save x29, x30, x19, x20, x21, x22, locals(st: u8[dar.STAT64_SIZE]), align 16
        mov x19, x2                     // dst_buf
        bl config_dir_resolve
        cbz x0, .dar_cde_ret
        mov x20, x0                     // total_len

        // mkdir -p walk from index 1..total_len
        mov x21, 1
    .dar_mk_lp:
        cmp x21, x20
        b.hi .dar_mk_ok
        ldrb w22, [x19, x21]
        cmp x21, x20
        b.eq .dar_mk_do
        cmp w22, '/'
        b.ne .dar_mk_nx
    .dar_mk_do:
        strb wzr, [x19, x21]
        mov x0, x19
        mov x1, 0x1c0                   // 0700
        mov x16, dar.SYS_MKDIR
        svc 0x80
        strb w22, [x19, x21]
        b.cc .dar_mk_nx
        cmp x0, _CFG_DAR_EEXIST
        b.ne .dar_mk_fail
        cmp x21, x20
        b.ne .dar_mk_nx
        // Verify final existing path is a directory
        mov x0, x19
        add x1, sp, frame.st
        mov x16, dar.SYS_STAT64
        svc 0x80
        b.cs .dar_mk_fail
        ldrh w9, [sp, frame.st + dar.STAT64_OFF_MODE]
        and w9, w9, dar.S_IFMT
        cmp w9, dar.S_IFDIR
        b.ne .dar_mk_fail
    .dar_mk_nx:
        add x21, x21, 1
        b .dar_mk_lp

    .dar_mk_ok:
        mov x0, x20
        b .dar_cde_ret
    .dar_mk_fail:
        strb wzr, [x19]
        mov x0, 0
    .dar_cde_ret:
    end
    ret

align 4
_cfg_dar_mid:
    byte "Library/Application Support/"
align 4

else

// ---- Linux (sysv_x64 & aapcs64) Portable Implementation ----

// config_dir_resolve(arg0=app_name, arg1=envp, arg2=dst_buf, arg3=cap) -> ret0=len or 0
// 1. $XDG_CONFIG_HOME/<app_name> if XDG_CONFIG_HOME is set, non-empty, AND starts with '/'.
// 2. Fallback: $HOME/.config/<app_name> (requires non-empty HOME).
config_dir_resolve:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let app_s @ abi.s0, envp_s @ abi.s1, dst_s @ abi.s2, cap_s @ abi.s3, app_len @ abi.s4, base_p @ abi.s5

        if a2 ~= 0 then
            if a3 >=u 1 then
                t0 = 0
                mem8[a2] = t0
            end
        end

        if a0 == 0 then
            res = 0
            ret
        end
        if a1 == 0 then
            res = 0
            ret
        end
        if a2 == 0 then
            res = 0
            ret
        end
        if a3 <=u 1 then
            res = 0
            ret
        end

        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(out_len: u64, use_dotcfg: u64), align 16
            app_s = a0
            envp_s = a1
            dst_s = a2
            cap_s = a3
            t0 = 0
            mem64[stack + frame.out_len] = t0
            mem64[stack + frame.use_dotcfg] = t0

            // Validate app_name: non-empty, no '/', no '\', not ".", not ".."
            app_len = 0
            a4 = 1                      // valid = 1
            t0 = mem8[app_s]
            while t0 ~= 0 do
                if t0:32 == '/' then
                    a4 = 0
                    break
                end
                if t0:32 == '\\' then
                    a4 = 0
                    break
                end
                app_len += 1
                t0 = mem8[app_s + app_len]
            end
            if app_len == 0 then
                a4 = 0
            elseif app_len == 1 then
                t0 = mem8[app_s]
                if t0:32 == '.' then
                    a4 = 0
                end
            elseif app_len == 2 then
                t0 = mem8[app_s]
                if t0:32 == '.' then
                    t1 = mem8[app_s + 1]
                    if t1:32 == '.' then
                        a4 = 0
                    end
                end
            end

            if a4 ~= 0 then
                // Scan envp for "XDG_CONFIG_HOME=" and "HOME=" in a single pass
                base_p = 0              // XDG_CONFIG_HOME value (if absolute)
                a5 = 0                  // HOME value (if non-empty)
                a0 = envp_s
                a1 = mem64[a0]
                while a1 ~= 0 do
                    // Check "XDG_CONFIG_HOME=" (16 bytes)
                    addr.near @a2, _cfg_key_xdg
                    a3 = 0
                    t0 = 1
                    while a3 <u 16 do
                        t1 = mem8[a1 + a3]
                        a4 = mem8[a2 + a3]
                        if t1:32 ~= a4:32 then
                            t0 = 0
                            break
                        end
                        a3 += 1
                    end
                    if t0 ~= 0 then
                        // Only accept XDG_CONFIG_HOME if non-empty AND absolute (starts with '/')
                        t1 = mem8[a1 + 16]
                        if t1:32 == '/' then
                            base_p = a1
                            base_p += 16
                            break
                        end
                    else
                        // Check "HOME=" (5 bytes)
                        t1 = mem8[a1]
                        if t1:32 == 'H' then
                            t1 = mem8[a1 + 1]
                            if t1:32 == 'O' then
                                t1 = mem8[a1 + 2]
                                if t1:32 == 'M' then
                                    t1 = mem8[a1 + 3]
                                    if t1:32 == 'E' then
                                        t1 = mem8[a1 + 4]
                                        if t1:32 == '=' then
                                            t1 = mem8[a1 + 5]
                                            if t1 ~= 0 then
                                                a5 = a1
                                                a5 += 5
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                    a0 += 8
                    a1 = mem64[a0]
                end

                if base_p == 0 then
                    if a5 ~= 0 then
                        base_p = a5
                        t0 = 1
                        mem64[stack + frame.use_dotcfg] = t0
                    end
                end

                if base_p ~= 0 then
                    // Compute base_len and strip trailing '/' while > 1
                    a2 = 0
                    t0 = mem8[base_p]
                    while t0 ~= 0 do
                        a2 += 1
                        t0 = mem8[base_p + a2]
                    end
                    while a2 >u 1 do
                        a3 = a2
                        a3 -= 1
                        t0 = mem8[base_p + a3]
                        if t0:32 ~= '/' then
                            break
                        end
                        a2 = a3
                    end

                    // need_slash = 0 if base == "/" else 1
                    a3 = 1
                    if a2 == 1 then
                        t0 = mem8[base_p]
                        if t0:32 == '/' then
                            a3 = 0
                        end
                    end

                    // Compute total_len
                    a4 = a2
                    a4 += a3
                    t0 = mem64[stack + frame.use_dotcfg]
                    if t0 ~= 0 then
                        a4 += 8         // ".config/"
                    end
                    a4 += app_len

                    a5 = a4
                    a5 += 1
                    if a5 <=u cap_s then
                        // Copy base_p[0..a2]
                        a0 = 0
                        while a0 <u a2 do
                            t0 = mem8[base_p + a0]
                            mem8[dst_s + a0] = t0
                            a0 += 1
                        end
                        if a3 ~= 0 then
                            t0 = '/'
                            mem8[dst_s + a0] = t0
                            a0 += 1
                        end
                        t0 = mem64[stack + frame.use_dotcfg]
                        if t0 ~= 0 then
                            addr.near @a1, _cfg_dot_config
                            a2 = 0
                            while a2 <u 8 do
                                t1 = mem8[a1 + a2]
                                mem8[dst_s + a0] = t1
                                a0 += 1
                                a2 += 1
                            end
                        end
                        a2 = 0
                        while a2 <u app_len do
                            t1 = mem8[app_s + a2]
                            mem8[dst_s + a0] = t1
                            a0 += 1
                            a2 += 1
                        end
                        t1 = 0
                        mem8[dst_s + a4] = t1
                        mem64[stack + frame.out_len] = a4
                    end
                end
            end

            t0 = mem64[stack + frame.out_len]
            if t0 == 0 then
                t1 = 0
                mem8[dst_s] = t1
            end
            res = t0
        end
        ret
    end

// config_dir_ensure(arg0=app_name, arg1=envp, arg2=dst_buf, arg3=cap) -> ret0=len or 0
// Resolves config directory and creates parent + app directories (mkdir -p, mode 0700).
config_dir_ensure:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let dst_s @ abi.s0, tot_s @ abi.s1, idx_s @ abi.s2, saved_ch @ abi.s3, ok_s @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stx: u8[256]), align 16
            dst_s = a2
            invoke config_dir_resolve
            tot_s = res
            if tot_s ~= 0 then
                ok_s = 1
                idx_s = 1
                while idx_s <=u tot_s do
                    saved_ch = mem8[dst_s + idx_s]
                    t0 = 0
                    if idx_s == tot_s then
                        t0 = 1
                    elseif saved_ch:32 == '/' then
                        t0 = 1
                    end
                    if t0 ~= 0 then
                        t1 = 0
                        mem8[dst_s + idx_s] = t1

                        movi @a0, sys.AT_FDCWD
                        a1 = dst_s
                        movi @a2, 0x1c0 // 0700
                        if_arch x86
                            sys_trap sys.SYS_MKDIRAT
                        elseif_arch aarch64
                            sys_trap sys.SYS_MKDIRAT
                        end

                        mem8[dst_s + idx_s] = saved_ch

                        if res <s 0 then
                            movi @t0, -sys.EEXIST
                            if res ~= t0 then
                                ok_s = 0
                                break
                            end
                            // On final component, verify existing entry is a directory
                            if idx_s == tot_s then
                                movi @a0, sys.AT_FDCWD
                                a1 = dst_s
                                a2 = 0
                                addr_stack @a4, frame.stx
                                if_arch x86
                                    mov r10d, 1
                                    sys_trap sys.SYS_STATX
                                elseif_arch aarch64
                                    mov @a3, 1
                                    sys_trap sys.SYS_STATX
                                end
                                if res ~= 0 then
                                    ok_s = 0
                                    break
                                end
                                a0 = mem16[stack + frame.stx + 28]
                                movi @a1, sys.S_IFMT
                                a0 &= a1
                                movi @a1, sys.S_IFDIR
                                if a0 ~= a1 then
                                    ok_s = 0
                                    break
                                end
                            end
                        end
                    end
                    idx_s += 1
                end

                if ok_s == 0 then
                    t0 = 0
                    mem8[dst_s] = t0
                    tot_s = 0
                end
            end
            res = tot_s
        end
        ret
    end

align 4
_cfg_key_xdg:
    byte "XDG_CONFIG_HOME="
_cfg_dot_config:
    byte ".config/"
align 4

end

end // region text

end // if_abi none
