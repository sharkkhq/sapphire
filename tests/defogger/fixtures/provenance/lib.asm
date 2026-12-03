// tests/defogger/fixtures/provenance/lib.asm — imported library for Defogger provenance tests
bits 64

contract add_scaled
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract unused_fn
    inputs    rdi
    outputs   rax
    clobbers  none
    stack_max 0
    stack_net 0
end

region text
add_scaled:
do native
    let a @ rdi, b @ rsi, acc @ rax, tmp @ rcx
    acc = a
    tmp = b
    if tmp ~= 0 then
        acc += tmp
        acc += tmp
    else
        acc += 1
    end
end
    ret

unused_fn:
    mov rax, rdi
    add rax, 123
    ret
end

region emit_const(val=42)
const_slot:
    qword val
end
