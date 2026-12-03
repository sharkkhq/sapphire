// tests/defogger/fixtures/contracts/violations.asm — Deliberate contract violations fixture
// Selects violation via argv[1]:
//   "gp"    -> clobbers rbx (not in outputs/clobbers)
//   "xmm"   -> clobbers xmm6 (not in outputs/clobbers)
//   "flags" -> clobbers flags (contract omits clobbers flags)
//   "snet"  -> stack_net mismatch (leaves rsp +8 off on return)
//   "smax"  -> exceeds declared stack_max 16 by touching 96 bytes
//   "tier"  -> uses AVX2 vpaddd in requires=sse2 region

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux

contract viol_gp
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract viol_xmm
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract viol_flags
    inputs    rdi
    outputs   rax
    clobbers  none
    stack_max 0
    stack_net 0
end

contract viol_snet
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract viol_smax
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 16
    stack_net 0
end

contract viol_tier
    inputs    none
    outputs   none
    clobbers  xmm0, flags
    stack_max 0
    stack_net 0
end

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=8)

// 1. GP clobber: modifies rbx without declaring it
viol_gp:
    mov rbx, 0x1337
    mov rax, rdi
    ret

// 2. XMM clobber: modifies xmm6 without declaring it
viol_xmm:
    mov eax, 0x12345678
    movd xmm6, eax
    mov rax, rdi
    ret

// 3. Flags clobber: sets ZF=1 without declaring clobbers flags
viol_flags:
    mov rax, rdi
    cmp rdi, rdi                // sets ZF=1 (differs from entry flags) without modifying rdi
    ret

// 4. stack_net mismatch: returns with ret 8 (actual stack_net = +8, expected = 0)
viol_snet:
    mov rax, rdi
    ret 8

// 5. stack_max exceeded: declares stack_max 16, touches 96 bytes below entry_rsp
viol_smax:
    sub rsp, 96
    mov rax, 0x1122334455667788
    mov qword [rsp], rax
    mov rax, qword [rsp]
    add rsp, 96
    ret

region text_sse, requires=sse2
// 6. CPU tier violation: executes AVX2 vpaddd inside requires=sse2 region
viol_tier:
    // vpaddd ymm0, ymm0, ymm1 (C5 FD FE C1) — AVX2 256-bit integer add
    byte 0xC5, 0xFD, 0xFE, 0xC1
    ret
end

emit text_sse

_start:
    mov r12, qword [rsp]        // argc
    lea r13, [rsp + 8]          // argv
    cmp r12, 2
    jb .done
    mov r14, qword [r13 + 8]    // argv[1]
    movzx eax, byte [r14]

    cmp eax, 'g'
    je .do_gp
    cmp eax, 'x'
    je .do_xmm
    cmp eax, 'f'
    je .do_flags
    cmp eax, 'n'
    je .do_snet
    cmp eax, 'm'
    je .do_smax
    cmp eax, 't'
    je .do_tier
    jmp .done

.do_gp:
    mov rbx, 0xCAFE
    mov edi, 42
    call viol_gp
    jmp .done

.do_xmm:
    pxor xmm6, xmm6
    mov edi, 42
    call viol_xmm
    jmp .done

.do_flags:
    // Ensure ZF=0 at entry so viol_flags's sub sets ZF=1
    mov eax, 1
    test eax, eax
    mov edi, 42
    call viol_flags
    jmp .done

.do_snet:
    xor eax, eax
    push rax                    // extra arg popped by ret 8 so caller doesn't crash
    mov edi, 42
    call viol_snet
    jmp .done

.do_smax:
    mov edi, 42
    call viol_smax
    jmp .done

.do_tier:
    call viol_tier
    jmp .done

.done:
    xor edi, edi
    call linux.exit

emit linux.text

align 4096
text_end:
rw_start:
