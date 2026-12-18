// tools/defogger/core/compat32.asm — Pure 32-bit compat (i386) user_regs_struct32 unpack/repack helpers
// Dependencies: tools/defogger/target/linux/abi/ptrace_x64.asm
// Regions: text (0 bytes emitted on import)

import "defogger/target/linux/abi/ptrace_x64.asm" as pt

if_arch x86
    bits 64
end

// Linux i386 struct user_regs_struct32 layout (68 bytes):
//   ebx+0, ecx+4, edx+8, esi+12, edi+16, ebp+20, eax+24,
//   ds+28, es+32, fs+36, gs+40, orig_eax+44, eip+48, cs+52,
//   eflags+56, esp+60, ss+64
USER_REGS32_SIZE = 68
UR32_EBX      = 0
UR32_ECX      = 4
UR32_EDX      = 8
UR32_ESI      = 12
UR32_EDI      = 16
UR32_EBP      = 20
UR32_EAX      = 24
UR32_DS       = 28
UR32_ES       = 32
UR32_FS       = 36
UR32_GS       = 40
UR32_ORIG_EAX = 44
UR32_EIP      = 48
UR32_CS       = 52
UR32_EFLAGS   = 56
UR32_ESP      = 60
UR32_SS       = 64

COMPAT32_CS   = 0x23

if_arch x86_64
    contract unpack32
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, flags
        stack_max 0
        stack_net 0
    end
    contract pack32
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract normalize64
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, flags
        stack_max 0
        stack_net 0
    end
    contract is_cs32
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract is_compat_regs
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
end

region text
if_arch x86_64
    // unpack32(src68=rdi, dst_userregs=rsi)
    // Zeroes dst (216B), then maps user_regs_struct32 fields into canonical
    // UserRegsX64 slots (r8..r15 stay zero, all values zero-extended to u64).
    unpack32:
        xor eax, eax
        xor ecx, ecx
    .zero_lp:
        mov qword [rsi + rcx], rax
        add rcx, 8
        cmp rcx, pt.UserRegsX64.SIZE
        jb .zero_lp

        mov eax, dword [rdi + UR32_EBX]
        mov qword [rsi + pt.UserRegsX64.rbx], rax
        mov eax, dword [rdi + UR32_ECX]
        mov qword [rsi + pt.UserRegsX64.rcx], rax
        mov eax, dword [rdi + UR32_EDX]
        mov qword [rsi + pt.UserRegsX64.rdx], rax
        mov eax, dword [rdi + UR32_ESI]
        mov qword [rsi + pt.UserRegsX64.rsi], rax
        mov eax, dword [rdi + UR32_EDI]
        mov qword [rsi + pt.UserRegsX64.rdi], rax
        mov eax, dword [rdi + UR32_EBP]
        mov qword [rsi + pt.UserRegsX64.rbp], rax
        mov eax, dword [rdi + UR32_EAX]
        mov qword [rsi + pt.UserRegsX64.rax], rax

        mov eax, dword [rdi + UR32_DS]
        mov qword [rsi + pt.UserRegsX64.ds], rax
        mov eax, dword [rdi + UR32_ES]
        mov qword [rsi + pt.UserRegsX64.es], rax
        mov eax, dword [rdi + UR32_FS]
        mov qword [rsi + pt.UserRegsX64.fs], rax
        mov eax, dword [rdi + UR32_GS]
        mov qword [rsi + pt.UserRegsX64.gs], rax
        mov eax, dword [rdi + UR32_ORIG_EAX]
        mov qword [rsi + pt.UserRegsX64.orig_rax], rax
        mov eax, dword [rdi + UR32_EIP]
        mov qword [rsi + pt.UserRegsX64.rip], rax
        mov eax, dword [rdi + UR32_CS]
        mov qword [rsi + pt.UserRegsX64.cs], rax
        mov eax, dword [rdi + UR32_EFLAGS]
        mov qword [rsi + pt.UserRegsX64.eflags], rax
        mov eax, dword [rdi + UR32_ESP]
        mov qword [rsi + pt.UserRegsX64.rsp], rax
        mov eax, dword [rdi + UR32_SS]
        mov qword [rsi + pt.UserRegsX64.ss], rax
        ret

    // pack32(src_userregs=rdi, dst68=rsi)
    // Repacks canonical UserRegsX64 slots into the 68-byte i386 layout.
    pack32:
        mov eax, dword [rdi + pt.UserRegsX64.rbx]
        mov dword [rsi + UR32_EBX], eax
        mov eax, dword [rdi + pt.UserRegsX64.rcx]
        mov dword [rsi + UR32_ECX], eax
        mov eax, dword [rdi + pt.UserRegsX64.rdx]
        mov dword [rsi + UR32_EDX], eax
        mov eax, dword [rdi + pt.UserRegsX64.rsi]
        mov dword [rsi + UR32_ESI], eax
        mov eax, dword [rdi + pt.UserRegsX64.rdi]
        mov dword [rsi + UR32_EDI], eax
        mov eax, dword [rdi + pt.UserRegsX64.rbp]
        mov dword [rsi + UR32_EBP], eax
        mov eax, dword [rdi + pt.UserRegsX64.rax]
        mov dword [rsi + UR32_EAX], eax

        mov eax, dword [rdi + pt.UserRegsX64.ds]
        mov dword [rsi + UR32_DS], eax
        mov eax, dword [rdi + pt.UserRegsX64.es]
        mov dword [rsi + UR32_ES], eax
        mov eax, dword [rdi + pt.UserRegsX64.fs]
        mov dword [rsi + UR32_FS], eax
        mov eax, dword [rdi + pt.UserRegsX64.gs]
        mov dword [rsi + UR32_GS], eax
        mov eax, dword [rdi + pt.UserRegsX64.orig_rax]
        mov dword [rsi + UR32_ORIG_EAX], eax
        mov eax, dword [rdi + pt.UserRegsX64.rip]
        mov dword [rsi + UR32_EIP], eax
        mov eax, dword [rdi + pt.UserRegsX64.cs]
        mov dword [rsi + UR32_CS], eax
        mov eax, dword [rdi + pt.UserRegsX64.eflags]
        mov dword [rsi + UR32_EFLAGS], eax
        mov eax, dword [rdi + pt.UserRegsX64.rsp]
        mov dword [rsi + UR32_ESP], eax
        mov eax, dword [rdi + pt.UserRegsX64.ss]
        mov dword [rsi + UR32_SS], eax
        ret

    // normalize64(src_qword_read=rdi, dst_userregs=rsi)
    // Fallback for kernels that return a 216-byte PRSTATUS read for a compat
    // task identified by cs==0x23: copy, mask GP state to 32-bit, zero r8..r15.
    normalize64:
        xor ecx, ecx
    .cp_lp:
        mov rax, qword [rdi + rcx]
        mov qword [rsi + rcx], rax
        add rcx, 8
        cmp rcx, pt.UserRegsX64.SIZE
        jb .cp_lp

        xor eax, eax
        mov qword [rsi + pt.UserRegsX64.r15], rax
        mov qword [rsi + pt.UserRegsX64.r14], rax
        mov qword [rsi + pt.UserRegsX64.r13], rax
        mov qword [rsi + pt.UserRegsX64.r12], rax
        mov qword [rsi + pt.UserRegsX64.r11], rax
        mov qword [rsi + pt.UserRegsX64.r10], rax
        mov qword [rsi + pt.UserRegsX64.r9], rax
        mov qword [rsi + pt.UserRegsX64.r8], rax

        mov eax, dword [rsi + pt.UserRegsX64.rax]
        mov qword [rsi + pt.UserRegsX64.rax], rax
        mov eax, dword [rsi + pt.UserRegsX64.rbx]
        mov qword [rsi + pt.UserRegsX64.rbx], rax
        mov eax, dword [rsi + pt.UserRegsX64.rcx]
        mov qword [rsi + pt.UserRegsX64.rcx], rax
        mov eax, dword [rsi + pt.UserRegsX64.rdx]
        mov qword [rsi + pt.UserRegsX64.rdx], rax
        mov eax, dword [rsi + pt.UserRegsX64.rsi]
        mov qword [rsi + pt.UserRegsX64.rsi], rax
        mov eax, dword [rsi + pt.UserRegsX64.rdi]
        mov qword [rsi + pt.UserRegsX64.rdi], rax
        mov eax, dword [rsi + pt.UserRegsX64.rbp]
        mov qword [rsi + pt.UserRegsX64.rbp], rax
        mov eax, dword [rsi + pt.UserRegsX64.rsp]
        mov qword [rsi + pt.UserRegsX64.rsp], rax
        mov eax, dword [rsi + pt.UserRegsX64.rip]
        mov qword [rsi + pt.UserRegsX64.rip], rax
        mov eax, dword [rsi + pt.UserRegsX64.orig_rax]
        mov qword [rsi + pt.UserRegsX64.orig_rax], rax
        mov eax, dword [rsi + pt.UserRegsX64.eflags]
        mov qword [rsi + pt.UserRegsX64.eflags], rax
        ret

    // is_cs32(cs=rdi) -> rax=1 if i386 compat code segment (0x23)
    is_cs32:
        xor eax, eax
        cmp rdi, COMPAT32_CS
        sete al
        ret

    // is_compat_regs(regs=rdi) -> rax=1 if canonical regs represent a 32-bit compat thread
    is_compat_regs:
        xor eax, eax
        cmp qword [rdi + pt.UserRegsX64.cs], COMPAT32_CS
        sete al
        ret
end
end
