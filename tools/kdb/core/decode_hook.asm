// tools/kdb/core/decode_hook.asm — Pure disassembly hook interface (no OS calls)
// M0 implementation formats raw hex bytes and reports insn_len=0 (unknown).
// Lane B's native x86 decoder plugs in here without changing callers.
// Dependencies: none
// Regions: text

if_arch x86
    bits 64
end

if_arch x86_64
    contract decode_insn
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 0
        stack_net 0
    end
end

region text
if_arch x86_64
    // decode_insn(bytes=rdi, len=rsi, pc=rdx, out_buf=rcx, out_cap=r8)
    //   -> (rax=formatted_len, rdx=insn_len_or_0_if_unknown)
    decode_insn:
        // Clamp len to 16 bytes max
        cmp rsi, 16
        jbe .len_ok
        mov esi, 16
    .len_ok:
        xor eax, eax            // out_pos = 0
        xor r9d, r9d            // byte index = 0
    .lp:
        cmp r9, rsi
        jae .done
        // Need 2 chars (+1 space if r9 > 0)
        mov r10, rax
        add r10, 3
        cmp r10, r8
        ja .done
        test r9, r9
        jz .no_sp
        mov byte [rcx + rax], ' '
        inc rax
    .no_sp:
        movzx r10d, byte [rdi + r9]
        // High nibble
        mov r11d, r10d
        shr r11d, 4
        cmp r11d, 10
        jb .hi_d
        add r11d, 'a' - 10
        jmp .hi_st
    .hi_d:
        add r11d, '0'
    .hi_st:
        mov byte [rcx + rax], r11b
        inc rax
        // Low nibble
        and r10d, 0xf
        cmp r10d, 10
        jb .lo_d
        add r10d, 'a' - 10
        jmp .lo_st
    .lo_d:
        add r10d, '0'
    .lo_st:
        mov byte [rcx + rax], r10b
        inc rax
        inc r9
        jmp .lp
    .done:
        // Unknown instruction length in M0 raw-bytes hook (never guess)
        xor edx, edx
        ret
end
end
