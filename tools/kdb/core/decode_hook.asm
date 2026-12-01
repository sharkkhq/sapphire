// tools/kdb/core/decode_hook.asm — Pure disassembly hook wired to native x86 decoder (no OS calls)
// Dependencies: tools/kdb/arch/x86/{types,tables,decode,format}.asm
// Regions: text

import "tools/kdb/arch/x86/types.asm" as t
import "tools/kdb/arch/x86/decode.asm" as x86d
import "tools/kdb/arch/x86/format.asm" as x86f

if_arch x86
    bits 64
end

if_arch x86_64
    contract decode_structured
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 192
        stack_net 0
    end
    contract format_insn
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 112
        stack_net 0
    end
    contract decode_insn
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract format_raw_bytes
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rsi, r8..r11, flags
        stack_max 0
        stack_net 0
    end
end

region text
if_arch x86_64
    // decode_structured(bytes=rdi, len=rsi, pc=rdx, insn_out=rcx) -> rax=X86_OK or X86_ERR_*
    decode_structured:
        sub rsp, 40             // X86DecodeCtx (32B) + align
        mov qword [rsp + t.X86DecodeCtx.bytes], rdi
        mov qword [rsp + t.X86DecodeCtx.avail], rsi
        mov qword [rsp + t.X86DecodeCtx.address], rdx
        mov byte [rsp + t.X86DecodeCtx.mode], 64
        mov byte [rsp + t.X86DecodeCtx.flags], 0
        mov word [rsp + 26], 0
        mov dword [rsp + 28], 0
        mov rdi, rsp
        mov rsi, rcx
        call x86d.x86_decode
        add rsp, 40
        ret

    // format_insn(insn=rdi, out_buf=rsi, out_cap=rdx) -> rax=formatted_len
    format_insn:
        mov rcx, rdx
        mov rdx, rsi
        mov esi, t.X86_SYNTAX_INTEL
        call x86f.x86_format
        ret

    // decode_insn(bytes=rdi, len=rsi, pc=rdx, out_buf=rcx, out_cap=r8)
    //   -> (rax=formatted_len, rdx=insn_len_or_0_if_unknown)
    decode_insn:
        push rbx
        push r12
        sub rsp, 208            // [rsp+0..191]=X86Insn(192B), [rsp+192..207]=scratch
        mov rbx, rcx            // out_buf
        mov r12, r8             // out_cap
        mov rcx, rsp
        call decode_structured
        mov rdi, rsp
        mov rsi, rbx
        mov rdx, r12
        call format_insn
        xor edx, edx
        cmp byte [rsp + t.X86Insn.status], t.X86_OK
        jne .done
        movzx edx, byte [rsp + t.X86Insn.length]
    .done:
        add rsp, 208
        pop r12
        pop rbx
        ret

    // format_raw_bytes(bytes=rdi, len=rsi, out_buf=rdx, out_cap=rcx) -> rax=formatted_len
    format_raw_bytes:
        cmp rsi, 16
        jbe .len_ok
        mov esi, 16
    .len_ok:
        xor eax, eax            // out_pos = 0
        xor r9d, r9d            // byte index = 0
    .lp:
        cmp r9, rsi
        jae .done
        lea r10, [rax + 3]
        cmp r10, rcx
        ja .done
        test r9, r9
        jz .no_sp
        mov byte [rdx + rax], ' '
        inc rax
    .no_sp:
        movzx r10d, byte [rdi + r9]
        mov r11d, r10d
        shr r11d, 4
        cmp r11d, 10
        jb .hi_d
        add r11d, 'a' - 10
        jmp .hi_st
    .hi_d:
        add r11d, '0'
    .hi_st:
        mov byte [rdx + rax], r11b
        inc rax
        and r10d, 0xf
        cmp r10d, 10
        jb .lo_d
        add r10d, 'a' - 10
        jmp .lo_st
    .lo_d:
        add r10d, '0'
    .lo_st:
        mov byte [rdx + rax], r10b
        inc rax
        inc r9
        jmp .lp
    .done:
        ret
end
end
