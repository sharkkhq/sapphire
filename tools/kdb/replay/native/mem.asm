// tools/kdb/replay/native/mem.asm — Tracee register & memory access helpers for native rr
// Dependencies: tools/kdb/target/linux/abi/ptrace_x64.asm, tools/kdb/platform/linux/sys.asm,
//               tools/kdb/target/linux/memory.asm, tools/kdb/trace/crc.asm, std/abi/linux.asm,
//               std/fmt.asm, sys.asm
// Regions: rodata, text

import "std/abi/linux.asm" as sys
import "std/fmt.asm" as sfmt
import "../../target/linux/abi/ptrace_x64.asm" as pt
import "../../platform/linux/sys.asm" as psys
import "../../target/linux/memory.asm" as tmem
import "../../trace/crc.asm" as crc
import "sys.asm" as rsys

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
        stack_max 160
        stack_net 0
    end
end

region rodata, align=8
s_proc_pfx:     byte "/proc/", 0
s_maps_sfx:     byte "/maps", 0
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
        mov rdi, rbx
        lea rsi, [rsp + 6]
        mov edx, 32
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
        call rsys.sys_openat
        test rax, rax
        js .hm_fail
        mov rbx, rax                    // fd
        xor r14d, r14d                  // running crc32c
    .hm_read:
        mov rdi, rbx
        mov rsi, r12
        mov rdx, r13
        call rsys.sys_read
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
        call rsys.sys_close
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
end
end
