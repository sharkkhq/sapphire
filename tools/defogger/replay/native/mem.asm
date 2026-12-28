// tools/defogger/replay/native/mem.asm — Tracee register & memory access helpers for native rr
// Dependencies: tools/defogger/target/linux/abi/ptrace_x64.asm, tools/defogger/platform/linux/sys.asm,
//               tools/defogger/target/linux/memory.asm, tools/defogger/trace/crc.asm, std/abi/linux.asm,
//               std/fmt.hydro, sys.asm
// Regions: rodata, text

import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/fmt.hydro" as sfmt
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/platform/linux/sys.asm" as psys
import "defogger/target/linux/memory.asm" as tmem
import "defogger/trace/crc.asm" as crc
import "defogger/replay/native/abi.asm" as abi
import "defogger/replay/native/sys.asm" as rsys

if_arch x86
    bits 64
end

if_arch x86_64
    contract get_regs
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r10, r11, flags
        stack_max 32
        stack_net 0
    end
    contract set_regs
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r10, r11, flags
        stack_max 32
        stack_net 0
    end
    contract get_siginfo
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r10, r11, flags
        stack_max 8
        stack_net 0
    end
    contract read_tracee_mem
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract write_tracee_mem
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 136
        stack_net 0
    end
    contract hash_proc_maps
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 176
        stack_net 0
    end
    contract hash_xstate
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 2816
        stack_net 0
    end
    contract inject_arch_set_cpuid
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract patch_vdso_clock_gettime
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
end

region rodata, align=8
s_proc_pfx:       byte "/proc/", 0
s_maps_sfx:       byte "/maps", 0
s_vdso_cg1:       byte "__vdso_clock_gettime", 0
s_vdso_cg2:       byte "clock_gettime", 0
s_vdso_gtod1:     byte "__vdso_gettimeofday", 0
s_vdso_gtod2:     byte "gettimeofday", 0
s_vdso_time1:     byte "__vdso_time", 0
s_vdso_time2:     byte "time", 0
s_vdso_getcpu1:   byte "__vdso_getcpu", 0
s_vdso_getcpu2:   byte "getcpu", 0
end

region text, align=16
if_arch x86_64
    // get_regs(tid=rdi, out_regs=rsi) -> rax=0 or -errno
    get_regs:
        sub rsp, 24
        mov qword [rsp + 0], rsi
        mov qword [rsp + 8], pt.UserRegsX64.SIZE
        mov rsi, rdi
        mov edi, pt.PTRACE_GETREGSET
        mov edx, pt.NT_PRSTATUS
        mov rcx, rsp
        call psys.ptrace
        add rsp, 24
        ret

    // set_regs(tid=rdi, in_regs=rsi) -> rax=0 or -errno
    set_regs:
        sub rsp, 24
        mov qword [rsp + 0], rsi
        mov qword [rsp + 8], pt.UserRegsX64.SIZE
        mov rsi, rdi
        mov edi, pt.PTRACE_SETREGSET
        mov edx, pt.NT_PRSTATUS
        mov rcx, rsp
        call psys.ptrace
        add rsp, 24
        ret

    // get_siginfo(tid=rdi, out_siginfo_128=rsi) -> rax=0 or -errno
    get_siginfo:
        mov rcx, rsi
        mov rsi, rdi
        mov edi, pt.PTRACE_GETSIGINFO
        xor edx, edx
        call psys.ptrace
        ret

    // read_tracee_mem(tid=rdi, remote_addr=rsi, local_buf=rdx, len=rcx) -> rax=bytes_read or -errno
    read_tracee_mem:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov rbx, rdi                    // tid
        mov r12, rsi                    // remote_addr
        mov r13, rdx                    // local_buf
        mov r14, rcx                    // remaining
        xor r15d, r15d                  // total_read
    .rm_loop:
        test r14, r14
        jz .rm_done
        mov rdi, rbx
        mov rsi, r12
        mov rdx, r13
        mov rcx, r14
        call tmem.read_mem
        test rax, rax
        js .rm_err
        jz .rm_done
        add r15, rax
        add r12, rax
        add r13, rax
        sub r14, rax
        jmp .rm_loop
    .rm_done:
        mov rax, r15
        jmp .rm_ret
    .rm_err:
        test r15, r15
        jz .rm_ret
        mov rax, r15
    .rm_ret:
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // write_tracee_mem(tid=rdi, remote_addr=rsi, local_buf=rdx, len=rcx) -> rax=bytes_written or -errno
    write_tracee_mem:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 40                     // 32B iovecs + 8B align
        mov rbx, rdi                    // tid
        mov r12, rsi                    // remote_addr
        mov r13, rdx                    // local_buf
        mov r14, rcx                    // remaining
        xor r15d, r15d                  // total_written
    .wm_loop:
        test r14, r14
        jz .wm_done
        mov qword [rsp + 0], r13
        mov qword [rsp + 8], r14
        mov qword [rsp + 16], r12
        mov qword [rsp + 24], r14
        mov rdi, rbx
        mov rsi, rsp
        mov edx, 1
        lea rcx, [rsp + 16]
        mov r8d, 1
        xor r9d, r9d
        call rsys.process_vm_writev
        test rax, rax
        js .wm_fallback
        jz .wm_done
        add r15, rax
        add r12, rax
        add r13, rax
        sub r14, rax
        jmp .wm_loop
    .wm_fallback:
        // Fallback byte-by-byte via PTRACE_POKEDATA/POKETEXT (handles RO pages if needed)
        test r14, r14
        jz .wm_done
    .wm_fb_loop:
        mov rdi, rbx
        mov rsi, r12
        movzx edx, byte [r13]
        call tmem.poke_byte
        test rdx, rdx
        jz .wm_fb_err
        inc r15
        inc r12
        inc r13
        dec r14
        jnz .wm_fb_loop
        jmp .wm_done
    .wm_fb_err:
        mov rax, -sys.EFAULT
        jmp .wm_ret
    .wm_done:
        mov rax, r15
    .wm_ret:
        add rsp, 40
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // hash_proc_maps(tid=rdi, scratch=rsi, scratch_cap=rdx) -> rax=crc32c (0 on error)
    hash_proc_maps:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 72                     // 64B path buffer + 8B align
        mov rbx, rdi                    // tid
        mov r12, rsi                    // scratch
        mov r13, rdx                    // scratch_cap

        // Build "/proc/<tid>/maps"
        mov byte [rsp + 0], '/'
        mov byte [rsp + 1], 'p'
        mov byte [rsp + 2], 'r'
        mov byte [rsp + 3], 'o'
        mov byte [rsp + 4], 'c'
        mov byte [rsp + 5], '/'
        lea rdi, [rsp + 6]
        mov esi, 32
        mov rdx, rbx
        call sfmt.u64_dec
        lea rdi, [rsp + 6 + rax]
        mov byte [rdi + 0], '/'
        mov byte [rdi + 1], 'm'
        mov byte [rdi + 2], 'a'
        mov byte [rdi + 3], 'p'
        mov byte [rdi + 4], 's'
        mov byte [rdi + 5], 0

        mov rdi, sys.AT_FDCWD
        mov rsi, rsp
        xor edx, edx                    // O_RDONLY = 0
        xor ecx, ecx
        call linux.openat
        test rax, rax
        js .hm_fail
        mov rbx, rax                    // fd
        xor r14d, r14d                  // running crc32c
    .hm_read:
        mov rdi, rbx
        mov rsi, r12
        mov rdx, r13
        call linux.read
        test rax, rax
        jle .hm_close
        mov edi, r14d
        mov rsi, r12
        mov rdx, rax
        call crc.crc32c
        mov r14d, eax
        jmp .hm_read
    .hm_close:
        mov rdi, rbx
        call linux.close
        mov eax, r14d
        jmp .hm_ret
    .hm_fail:
        xor eax, eax
    .hm_ret:
        add rsp, 72
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // hash_xstate(tid=rdi, out_mxcsr_ptr=rsi) -> rax=crc32c over MXCSR + XMM0..15 + YMM/ZMM/opmask
    hash_xstate:
        push rbx
        push r12
        push r13
        sub rsp, 2720                   // [rsp+0..15]=iovec, [rsp+16..2703]=xstate_buf(2688B)
        mov rbx, rdi                    // tid
        mov r12, rsi                    // out_mxcsr_ptr

        // Zero 2688B xstate buffer (336 qwords)
        xor eax, eax
        mov ecx, 336
        lea rdi, [rsp + 16]
    .hx_z:
        mov qword [rdi], rax
        add rdi, 8
        dec ecx
        jnz .hx_z

        lea rax, [rsp + 16]
        mov qword [rsp + 0], rax
        mov qword [rsp + 8], 2688
        mov edi, pt.PTRACE_GETREGSET
        mov rsi, rbx
        mov edx, pt.NT_X86_XSTATE
        mov rcx, rsp
        call psys.ptrace
        test rax, rax
        js .hx_fail

        mov r13, qword [rsp + 8]        // actual xstate_len returned by kernel
        cmp r13, 416
        jb .hx_fail

        // Store MXCSR at offset +24
        mov eax, dword [rsp + 16 + 24]
        test r12, r12
        jz .hx_crc
        mov dword [r12], eax
    .hx_crc:
        // 1. CRC32C of MXCSR (4B at +24)
        xor edi, edi
        lea rsi, [rsp + 16 + 24]
        mov edx, 4
        call crc.crc32c
        // 2. CRC32C of XMM0..15 (256B at +160)
        mov edi, eax
        lea rsi, [rsp + 16 + 160]
        mov edx, 256
        call crc.crc32c
        // 3. CRC32C of extended vector state (YMM_Hi, AVX-512 opmask/ZMM) at +576..xstate_len
        cmp r13, 576
        jbe .hx_ret
        mov edi, eax
        lea rsi, [rsp + 16 + 576]
        lea rdx, [r13 - 576]
        call crc.crc32c
        jmp .hx_ret
    .hx_fail:
        test r12, r12
        jz .hx_zero
        mov dword [r12], 0
    .hx_zero:
        xor eax, eax
    .hx_ret:
        add rsp, 2720
        pop r13
        pop r12
        pop rbx
        ret

    // inject_arch_set_cpuid(tid=rdi) -> rax=arch_prctl_ret (0 on success, <0 on error)
    // Injects arch_prctl(ARCH_SET_CPUID, 0) at the post-execve stop (before first user insn)
    // because Linux flush_thread() clears TIF_NOCPUID across execve().
    inject_arch_set_cpuid:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 472                    // [rsp+0..215]=orig_regs, [rsp+216..431]=inj_regs, [rsp+432]=wstatus, [rsp+440]=orig_b0, [rsp+448]=orig_b1, [rsp+456]=rc
        mov rbx, rdi                    // tid

        // Save orig_regs
        mov rdi, rbx
        mov rsi, rsp
        call get_regs
        test rax, rax
        js .ic_ret

        // Copy orig_regs -> inj_regs (27 qwords)
        xor ecx, ecx
    .ic_cp:
        mov rax, qword [rsp + rcx * 8]
        mov qword [rsp + 216 + rcx * 8], rax
        inc ecx
        cmp ecx, 27
        jb .ic_cp

        mov r12, qword [rsp + pt.UserRegsX64.rip]   // rip

        // Poke 0F 05 (syscall) at rip, saving original 2 bytes
        mov rdi, rbx
        mov rsi, r12
        mov edx, 0x0f
        call tmem.poke_byte
        test rdx, rdx
        jz .ic_err
        mov qword [rsp + 440], rax

        mov rdi, rbx
        lea rsi, [r12 + 1]
        mov edx, 0x05
        call tmem.poke_byte
        test rdx, rdx
        jz .ic_rest_b0
        mov qword [rsp + 448], rax

        // Set inj_regs: rax = SYS_ARCH_PRCTL(158), rdi = ARCH_SET_CPUID(0x1012), rsi = 0
        mov qword [rsp + 216 + pt.UserRegsX64.rax], abi.SYS_ARCH_PRCTL
        mov qword [rsp + 216 + pt.UserRegsX64.rdi], abi.ARCH_SET_CPUID
        mov qword [rsp + 216 + pt.UserRegsX64.rsi], 0
        mov rdi, rbx
        lea rsi, [rsp + 216]
        call set_regs
        test rax, rax
        js .ic_rest_both

        // Step syscall entry
        mov edi, abi.PTRACE_SYSCALL
        mov rsi, rbx
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        mov rdi, rbx
        lea rsi, [rsp + 432]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4

        // Step syscall exit
        mov edi, abi.PTRACE_SYSCALL
        mov rsi, rbx
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        mov rdi, rbx
        lea rsi, [rsp + 432]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4

        // Read syscall result from rax
        mov rdi, rbx
        lea rsi, [rsp + 216]
        call get_regs
        mov rax, qword [rsp + 216 + pt.UserRegsX64.rax]
        mov qword [rsp + 456], rax

        // Restore original 2 bytes and original regs
        mov rdi, rbx
        mov rsi, r12
        mov rdx, qword [rsp + 440]
        call tmem.poke_byte
        mov rdi, rbx
        lea rsi, [r12 + 1]
        mov rdx, qword [rsp + 448]
        call tmem.poke_byte
        mov rdi, rbx
        mov rsi, rsp
        call set_regs

        mov rax, qword [rsp + 456]
        jmp .ic_ret

    .ic_rest_both:
        mov rdi, rbx
        lea rsi, [r12 + 1]
        mov rdx, qword [rsp + 448]
        call tmem.poke_byte
    .ic_rest_b0:
        mov rdi, rbx
        mov rsi, r12
        mov rdx, qword [rsp + 440]
        call tmem.poke_byte
    .ic_err:
        mov rax, -1
    .ic_ret:
        add rsp, 472
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // Internal helper: cstr_eq(rdi, rsi) -> eax=1 if equal else 0
    contract _vdso_streq
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    _vdso_streq:
        xor ecx, ecx
    .vs_lp:
        movzx eax, byte [rdi + rcx]
        movzx edx, byte [rsi + rcx]
        cmp eax, edx
        jne .vs_ne
        test eax, eax
        jz .vs_eq
        inc rcx
        jmp .vs_lp
    .vs_eq:
        mov eax, 1
        ret
    .vs_ne:
        xor eax, eax
        ret

    // patch_vdso_clock_gettime(tid=rdi, rsp_val=rsi, scratch_buf=rdx, scratch_cap=rcx) -> rax=num_patched
    // Locates AT_SYSINFO_EHDR on tracee's initial stack, parses vDSO PT_DYNAMIC symbol table,
    // and patches __vdso_clock_gettime / clock_gettime / gettimeofday / time / getcpu with
    // `mov eax, SYS_NR; syscall; ret` (8 bytes) via PTRACE_POKETEXT (private COW page for tracee).
    patch_vdso_clock_gettime:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 64                     // [rsp+0]=vdso_base, [rsp+8]=strtab_off, [rsp+16]=symtab_off, [rsp+24]=patched, [rsp+32]=stub(8B), [rsp+40]=vdso_len
        mov rbx, rdi                    // tid
        mov r12, rdx                    // scratch_buf
        mov qword [rsp + 24], 0         // patched = 0
        cmp rcx, 8192
        jb .pv_done

        // 1. Read 4096 bytes of initial stack at rsp_val to locate AT_SYSINFO_EHDR (33)
        mov rdi, rbx
        // rsi = rsp_val
        mov rdx, r12
        mov ecx, 4096
        call read_tracee_mem
        cmp rax, 64
        jb .pv_done

        // Walk stack: [0]=argc, argv[0..argc], envp[...NULL], auxv[{type,val}...]
        mov r8, qword [r12]             // argc
        lea r9, [r8 + 2]                // skip argc + argv[0..argc-1] + NULL
        shl r9, 3                       // byte offset of envp[0]
    .pv_skip_env:
        cmp r9, rax
        jae .pv_done
        mov rcx, qword [r12 + r9]
        add r9, 8
        test rcx, rcx
        jnz .pv_skip_env

        // Now r9 points to auxv[]
        mov qword [rsp + 0], 0          // vdso_base = 0
    .pv_auxv:
        lea rcx, [r9 + 16]
        cmp rcx, rax
        ja .pv_chk_vdso
        mov rdx, qword [r12 + r9]       // a_type
        mov r8,  qword [r12 + r9 + 8]   // a_val
        add r9, 16
        test rdx, rdx                   // AT_NULL
        jz .pv_chk_vdso
        cmp rdx, abi.AT_SYSINFO_EHDR
        jne .pv_auxv
        mov qword [rsp + 0], r8

    .pv_chk_vdso:
        mov r13, qword [rsp + 0]        // r13 = vdso_base
        test r13, r13
        jz .pv_done

        // 2. Read up to 8192 bytes of vDSO ELF64 image
        mov rdi, rbx
        mov rsi, r13
        mov rdx, r12
        mov ecx, 8192
        call read_tracee_mem
        cmp rax, 128
        jb .pv_done
        mov qword [rsp + 40], rax       // vdso_len

        // Verify ELF magic
        cmp dword [r12], 0x464c457f
        jne .pv_done

        // Walk program headers to find PT_DYNAMIC (p_type == 2)
        mov r8, qword [r12 + 32]        // e_phoff
        movzx r9d, word [r12 + 54]      // e_phentsize
        movzx r10d, word [r12 + 56]     // e_phnum
        xor r11d, r11d
        xor r14d, r14d                  // dyn_off = 0
    .pv_ph:
        cmp r11d, r10d
        jae .pv_chk_dyn
        mov rax, r11
        imul rax, r9
        add rax, r8
        lea rcx, [rax + 56]
        cmp rcx, qword [rsp + 40]
        ja .pv_chk_dyn
        cmp dword [r12 + rax], 2        // PT_DYNAMIC
        je .pv_got_dyn
        inc r11d
        jmp .pv_ph
    .pv_got_dyn:
        mov r14, qword [r12 + rax + 8]  // p_offset (for vDSO p_offset == p_vaddr relative to base)

    .pv_chk_dyn:
        test r14, r14
        jz .pv_done
        mov qword [rsp + 8], 0          // strtab_off
        mov qword [rsp + 16], 0         // symtab_off
    .pv_dyn_lp:
        lea rax, [r14 + 16]
        cmp rax, qword [rsp + 40]
        ja .pv_chk_syms
        mov rcx, qword [r12 + r14]      // d_tag
        mov rdx, qword [r12 + r14 + 8]  // d_val
        add r14, 16
        test rcx, rcx                   // DT_NULL
        jz .pv_chk_syms
        cmp rcx, 5                      // DT_STRTAB
        je .pv_set_str
        cmp rcx, 6                      // DT_SYMTAB
        je .pv_set_sym
        jmp .pv_dyn_lp
    .pv_set_str:
        cmp rdx, r13
        jb .pv_str_ok
        sub rdx, r13
    .pv_str_ok:
        mov qword [rsp + 8], rdx
        jmp .pv_dyn_lp
    .pv_set_sym:
        cmp rdx, r13
        jb .pv_sym_ok
        sub rdx, r13
    .pv_sym_ok:
        mov qword [rsp + 16], rdx
        jmp .pv_dyn_lp

    .pv_chk_syms:
        mov r14, qword [rsp + 16]       // symtab_off
        mov r15, qword [rsp + 8]        // strtab_off
        test r14, r14
        jz .pv_done
        test r15, r15
        jz .pv_done

        // Walk up to 64 Elf64_Sym entries (24B each)
        xor ebp, ebp
    .pv_sym_lp:
        cmp ebp, 64
        jae .pv_done
        lea rax, [r14 + 24]
        cmp rax, qword [rsp + 40]
        ja .pv_done
        cmp r14, r15                    // symtab precedes strtab in Linux vDSO
        jae .pv_done

        mov r8, qword [r12 + r14 + 8]   // st_value
        test r8, r8
        jz .pv_sym_next
        cmp r8, qword [rsp + 40]
        jae .pv_sym_next

        mov eax, dword [r12 + r14 + 0]  // st_name
        add rax, r15
        cmp rax, qword [rsp + 40]
        jae .pv_sym_next
        lea r9, [r12 + rax]             // symbol name cstr

        // Check __vdso_clock_gettime / clock_gettime -> SYS_CLOCK_GETTIME (228)
        mov rdi, r9
        lea rsi, [rel s_vdso_cg1]
        call _vdso_streq
        test eax, eax
        jnz .pv_patch_cg
        mov rdi, r9
        lea rsi, [rel s_vdso_cg2]
        call _vdso_streq
        test eax, eax
        jnz .pv_patch_cg

        // Check __vdso_gettimeofday / gettimeofday -> SYS_GETTIMEOFDAY (96)
        mov rdi, r9
        lea rsi, [rel s_vdso_gtod1]
        call _vdso_streq
        test eax, eax
        jnz .pv_patch_gtod
        mov rdi, r9
        lea rsi, [rel s_vdso_gtod2]
        call _vdso_streq
        test eax, eax
        jnz .pv_patch_gtod

        // Check __vdso_time / time -> SYS_TIME (201)
        mov rdi, r9
        lea rsi, [rel s_vdso_time1]
        call _vdso_streq
        test eax, eax
        jnz .pv_patch_time
        mov rdi, r9
        lea rsi, [rel s_vdso_time2]
        call _vdso_streq
        test eax, eax
        jnz .pv_patch_time

        // Check __vdso_getcpu / getcpu -> SYS_GETCPU (309)
        mov rdi, r9
        lea rsi, [rel s_vdso_getcpu1]
        call _vdso_streq
        test eax, eax
        jnz .pv_patch_getcpu
        mov rdi, r9
        lea rsi, [rel s_vdso_getcpu2]
        call _vdso_streq
        test eax, eax
        jnz .pv_patch_getcpu
        jmp .pv_sym_next

    .pv_patch_cg:
        mov eax, abi.SYS_CLOCK_GETTIME
        jmp .pv_do_patch
    .pv_patch_gtod:
        mov eax, 96
        jmp .pv_do_patch
    .pv_patch_time:
        mov eax, 201
        jmp .pv_do_patch
    .pv_patch_getcpu:
        mov eax, 309
    .pv_do_patch:
        // Build 8-byte stub: B8 <nr:u32> 0F 05 C3 (mov eax, nr; syscall; ret)
        mov byte  [rsp + 32], 0xb8
        mov dword [rsp + 33], eax
        mov byte  [rsp + 37], 0x0f
        mov byte  [rsp + 38], 0x05
        mov byte  [rsp + 39], 0xc3
        // Write stub at vdso_base + st_value via write_tracee_mem (POKETEXT COW fallback)
        mov rdi, rbx
        lea rsi, [r13 + r8]
        lea rdx, [rsp + 32]
        mov ecx, 8
        call write_tracee_mem
        cmp rax, 8
        jne .pv_sym_next
        inc qword [rsp + 24]

    .pv_sym_next:
        add r14, 24
        inc ebp
        jmp .pv_sym_lp

    .pv_done:
        mov rax, qword [rsp + 24]
        add rsp, 64
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret
end
end
