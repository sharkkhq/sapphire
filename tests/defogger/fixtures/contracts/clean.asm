// tests/defogger/fixtures/contracts/clean.asm — Clean runtime contract fixture
// Exercises: normal leaf, recursion (depth 4), tail call, and noreturn exit.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux

contract add_clean
    inputs    rdi, rsi
    outputs   rax
    clobbers  none
    stack_max 16
    stack_net 0
end

contract rec_sum
    inputs    rdi
    outputs   rax
    clobbers  rdi, flags
    stack_max 128
    stack_net 0
end

contract tail_callee
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract tail_caller
    inputs    rdi
    outputs   rax
    clobbers  rdi, flags
    stack_max 0
    stack_net 0
end

contract noreturn_exit
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, r11, flags
    stack_max 8
    stack_net 0
    noreturn
end

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=8)

// Clean leaf: preserves all non-output GP, SIMD, and flags (uses lea)
add_clean:
    push rbx
    mov rbx, rdi
    lea rax, [rbx + rsi]
    pop rbx
    ret

// Recursive sum(n) = n + sum(n-1)
rec_sum:
    push rbx
    test rdi, rdi
    jz .rs_zero
    mov rbx, rdi
    dec rdi
    call rec_sum
    add rax, rbx
    pop rbx
    ret
.rs_zero:
    xor eax, eax
    pop rbx
    ret

// Tail callee: returns rdi * 2
tail_callee:
    lea rax, [rdi + rdi]
    ret

// Tail caller: increments rdi and tail-jumps to tail_callee
tail_caller:
    inc rdi
    jmp tail_callee

// Noreturn exit
noreturn_exit:
    call linux.exit

_start:
    mov edi, 10
    mov esi, 32
    call add_clean

    mov edi, 4
    call rec_sum

    mov edi, 7
    call tail_caller

    xor edi, edi
    call noreturn_exit

emit linux.text

align 4096
text_end:
rw_start:
