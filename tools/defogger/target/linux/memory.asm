// tools/defogger/target/linux/memory.asm — Target memory reads (process_vm_readv) and PEEK/POKETEXT byte patching
// Dependencies: std/abi/linux.asm, tools/defogger/target/linux/abi/ptrace_x64.asm, tools/defogger/platform/linux/sys.asm
// Regions: text

import "std/abi/linux.asm" as sys
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/platform/linux/sys.asm" as psys

if_arch x86
    bits 64
end

if_arch x86_64
    contract read_mem
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract peek_byte
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract poke_byte
        inputs    rdi, rsi, rdx
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
end

region text
if_arch x86_64
    // read_mem(pid=rdi, remote_addr=rsi, local_buf=rdx, len=rcx) -> rax=bytes_read_or_neg_errno
    // Uses process_vm_readv; partial reads across unmapped page boundaries return 0 < rax < len.
    read_mem:
        sub rsp, 32
        // [rsp+0..15]  = local iovec {local_buf, len}
        // [rsp+16..31] = remote iovec {remote_addr, len}
        mov qword [rsp + 0], rdx
        mov qword [rsp + 8], rcx
        mov qword [rsp + 16], rsi
        mov qword [rsp + 24], rcx
        // process_vm_readv(pid=rdi, liov=rsp, liovcnt=1, riov=rsp+16, riovcnt=1, flags=0)
        mov rsi, rsp
        mov edx, 1
        lea rcx, [rsp + 16]
        mov r8d, 1
        xor r9d, r9d
        call psys.process_vm_readv
        add rsp, 32
        ret

    // peek_byte(pid=rdi, addr=rsi) -> (rax=byte_val, rdx=ok)
    // Raw Linux ptrace(PTRACE_PEEKTEXT, pid, aligned_addr, &word) writes word to *data!
    peek_byte:
        sub rsp, 16
        mov r8, rsi
        and r8, 7               // byte offset within 8-byte word
        mov rdx, rsi
        and rdx, -8             // 8-byte aligned address
        mov rsi, rdi            // pid
        mov edi, pt.PTRACE_PEEKTEXT
        mov rcx, rsp            // &word
        mov qword [rsp], 0
        call psys.ptrace
        test rax, rax
        js .fail
        mov rax, qword [rsp]
        mov ecx, r8d
        shl ecx, 3              // bit shift = (addr & 7) * 8
        shr rax, cl
        and eax, 0xff
        mov edx, 1
        add rsp, 16
        ret
    .fail:
        xor eax, eax
        xor edx, edx
        add rsp, 16
        ret

    // poke_byte(pid=rdi, addr=rsi, new_byte=rdx) -> (rax=old_byte, rdx=ok)
    // Read-modify-write 8-byte aligned word via PEEKTEXT + POKETEXT
    poke_byte:
        push rbx
        push r12
        push r13
        sub rsp, 16
        mov rbx, rdi            // pid
        mov r12, rsi            // addr
        mov r13, rdx            // new_byte (low 8 bits)
        and r13d, 0xff

        // Align address to 8 bytes
        mov rdx, r12
        and rdx, -8
        mov qword [rsp], 0
        mov edi, pt.PTRACE_PEEKTEXT
        mov rsi, rbx
        mov rcx, rsp
        call psys.ptrace
        test rax, rax
        js .fail

        // Extract old byte and patch new byte
        mov r8, qword [rsp]     // word
        mov rcx, r12
        and ecx, 7
        shl ecx, 3              // shift = (addr & 7) * 8
        mov r9, r8
        shr r9, cl
        and r9d, 0xff           // r9 = old_byte
        mov r10d, 0xff
        shl r10, cl
        not r10
        and r8, r10             // clear target byte
        mov r11, r13
        shl r11, cl
        or r8, r11              // insert new_byte

        // Write patched word via POKETEXT
        mov edi, pt.PTRACE_POKETEXT
        mov rsi, rbx
        mov rdx, r12
        and rdx, -8
        mov rcx, r8
        call psys.ptrace
        test rax, rax
        js .fail

        mov rax, r9
        mov edx, 1
        add rsp, 16
        pop r13
        pop r12
        pop rbx
        ret
    .fail:
        xor eax, eax
        xor edx, edx
        add rsp, 16
        pop r13
        pop r12
        pop rbx
        ret
end
end
