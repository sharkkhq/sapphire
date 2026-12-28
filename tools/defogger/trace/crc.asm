// tools/defogger/trace/crc.asm — Layer 1: CRC32C (Castagnoli 0x82F63B78), SW (via std/hash/crc32c) + SSE4.2 HW
// Dependencies: std/hash/crc32c.hydro (genuinely freestanding, zero OS calls)
// Regions: rodata, bss, text

import "std/hash/crc32c.hydro" as std_crc

if_arch x86
    bits 64
end

if_arch x86_64
    contract crc32c_has_hw
        inputs    none
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 8
        stack_net 0
    end
    contract crc32c_sw
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract crc32c_hw
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, flags
        stack_max 0
        stack_net 0
    end
    contract crc32c
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r10, r11, flags
        stack_max 40
        stack_net 0
    end
end

region rodata, align=16
emit std_crc.rodata
end

region bss, nobits, align=8
crc32c_hw_state:
    reserve u32
end

region text, align=16
emit std_crc.text

if_arch x86_64
    // crc32c_has_hw() -> rax = 1 if SSE4.2 (CPUID.1:ECX[20]) is supported, else 0
    // Cached in crc32c_hw_state (0 = unknown, 1 = SW, 2 = HW).
    crc32c_has_hw:
        mov eax, dword [rel crc32c_hw_state]
        test eax, eax
        jnz .cached
        push rbx
        mov eax, 1
        xor ecx, ecx
        cpuid
        mov eax, ecx
        shr eax, 20
        and eax, 1
        pop rbx
        lea ecx, [rax + 1]
        mov dword [rel crc32c_hw_state], ecx
        ret
    .cached:
        dec eax
        ret

    // crc32c_sw(edi=init_crc, rsi=ptr, rdx=len) -> eax=crc32c
    crc32c_sw:
        jmp std_crc.update

    // crc32c_hw(edi=init_crc, rsi=ptr, rdx=len) -> eax=crc32c
    // Caller must verify crc32c_has_hw() == 1 before calling directly.
    crc32c_hw:
        mov eax, edi
        not eax
        mov rcx, rdx
        shr rcx, 3
        jz .hw_tail
    .hw_q8:
        crc32 rax, qword [rsi]
        add rsi, 8
        dec rcx
        jnz .hw_q8
    .hw_tail:
        and edx, 7
        jz .hw_done
    .hw_b1:
        crc32 eax, byte [rsi]
        inc rsi
        dec edx
        jnz .hw_b1
    .hw_done:
        not eax
        ret

    // crc32c(edi=init_crc, rsi=ptr, rdx=len) -> eax=crc32c (CPUID-gated HW or SW)
    crc32c:
        mov eax, dword [rel crc32c_hw_state]
        cmp eax, 2
        je crc32c_hw
        cmp eax, 1
        je crc32c_sw
        push rdi
        push rsi
        push rdx
        call crc32c_has_hw
        test eax, eax
        pop rdx
        pop rsi
        pop rdi
        jnz crc32c_hw
        jmp crc32c_sw
end
end
