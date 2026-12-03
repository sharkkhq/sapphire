// tests/defogger/fixtures/ui/sample_prog.asm — Small x86-64 fixture with contracts for defogger-tui provenance/contract tests
bits 64
org 0x401000

contract add_pair
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, flags
    stack_max 16
    stack_net 0
end

add_pair:
    push rbp
    mov rbp, rsp
    mov rax, rdi
    add rax, rsi
    mov rcx, rax
    pop rbp
    ret

contract scale_sum
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, flags
    stack_max 32
    stack_net 0
end

scale_sum:
    push rbp
    mov rbp, rsp
    call add_pair
    shl rax, 1
    pop rbp
    ret
