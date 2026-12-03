// tests/defogger/fixtures/provenance/main.asm — multi-module provenance fixture
bits 64
org 0x400000

import "lib.asm" as lib

entry:
frame save rbx, locals(tmp: u64), align 16
    mov rbx, rdi
    mov qword [rsp + frame.tmp], rbx
do native
    let n @ rcx
    n = 3
    while n ~= 0 do
        if n == 1 then
            add rbx, 10
        else
            add rbx, 1
        end
        n -= 1
    end
end
    jmp far_target
    fill 140, 0x90
far_target:
    mov rdi, rbx
    mov rsi, 5
    call lib.add_scaled
end
    ret

emit lib.text
emit lib.emit_const(val=99)

align 16, 0x90
banner: byte "DFGR", 0

region ram, address=0x80000000
scratch: reserve u8[32]
end
