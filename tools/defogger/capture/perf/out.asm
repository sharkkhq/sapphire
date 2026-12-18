// tools/defogger/capture/perf/out.asm — Stdout formatting & file-read wrappers over platform/linux/io.asm
// Dependencies: tools/defogger/platform/linux/io.asm
// Regions: rodata, text

import "defogger/platform/linux/io.asm" as io

if_arch x86
    bits 64
end

if_arch x86_64
    contract out_str
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract out_cstr
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 40
        stack_net 0
    end
    contract out_nl
        inputs    none
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract out_dec64
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
    contract out_hex64
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract out_read_file
        inputs    rdi, rsi, rdx
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 56
        stack_net 0
    end
end

region rodata, align=8
end

region text, align=16
if_arch x86_64
    // out_str(rdi=ptr, rsi=len)
    out_str:
        jmp io.write_str

    // out_cstr(rdi=cstr)
    out_cstr:
        jmp io.write_cstr

    // out_nl()
    out_nl:
        jmp io.write_nl

    // out_dec64(rdi=u64)
    out_dec64:
        jmp io.write_dec64

    // out_hex64(rdi=u64) -> prints "0x" + 16 lowercase hex digits
    out_hex64:
        jmp io.write_hex64

    // out_read_file(rdi=path_cstr, rsi=buf, rdx=cap) -> rax=0 or -1, rdx=bytes_read
    out_read_file:
        call io.read_file
        test rdx, rdx
        jz .rf_err
        mov rdx, rax
        xor eax, eax
        ret
    .rf_err:
        mov rax, -1
        xor edx, edx
        ret
end
end
