// tools/defogger/core/abi.asm — Pure calling-convention / ABI profile helpers (no OS calls)
// Dependencies: tools/defogger/api/types.asm
// Regions: rodata, text (0 bytes emitted on import)

import "defogger/api/types.asm" as kapi

if_arch x86
    bits 64
end

if_arch x86_64
    contract _eq_ci
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rax, rcx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract from_name
        inputs    rdi, rsi
        outputs   rax
        clobbers  rax, rcx, rdx, r8, r9, flags
        stack_max 16
        stack_net 0
    end
    contract name
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract is_32
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract default_for
        inputs    rdi, rsi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract convention
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
end

region rodata, align=8
s_n_sysv:      byte "sysv", 0
s_n_win64:     byte "win64", 0
s_n_cdecl:     byte "cdecl", 0
s_n_stdcall:   byte "stdcall", 0
s_n_thiscall:  byte "thiscall", 0
s_n_fastcall:  byte "fastcall", 0
s_c_sysv:      byte "args=rdi,rsi,rdx,rcx,r8,r9 stack=[rsp+8..] return=rax caller-cleanup", 0
s_c_win64:     byte "args=rcx,rdx,r8,r9 stack=[rsp+40..] return=rax caller-cleanup", 0
s_c_cdecl:     byte "stack=[esp+4..] return=eax caller-cleanup", 0
s_c_stdcall:   byte "stack=[esp+4..] return=eax callee-cleanup (ret N)", 0
s_c_thiscall:  byte "this=ecx stack=[esp+4..] return=eax (or edx:eax)", 0
s_c_fastcall:  byte "arg0=ecx arg1=edx stack=[esp+4..] return=eax callee-cleanup", 0
align 8
tbl_abi_names:
    qword s_n_sysv, s_n_win64, s_n_cdecl, s_n_stdcall, s_n_thiscall, s_n_fastcall
tbl_abi_conv:
    qword s_c_sysv, s_c_win64, s_c_cdecl, s_c_stdcall, s_c_thiscall, s_c_fastcall
end

region text
if_arch x86_64
    // _eq_ci(ptr=rdi, len=rsi, cstr=rdx) -> rax=1/0
    // ASCII case-insensitive span equality against NUL-terminated cstr.
    _eq_ci:
        xor ecx, ecx
    .lp:
        cmp rcx, rsi
        jae .chk_end
        movzx eax, byte [rdx + rcx]
        test al, al
        jz .no
        movzx r8d, byte [rdi + rcx]
        // lowercase both if 'A'..'Z'
        cmp al, 'A'
        jb .a_low
        cmp al, 'Z'
        ja .a_low
        add al, 32
    .a_low:
        cmp r8b, 'A'
        jb .b_low
        cmp r8b, 'Z'
        ja .b_low
        add r8b, 32
    .b_low:
        cmp al, r8b
        jne .no
        inc rcx
        jmp .lp
    .chk_end:
        cmp byte [rdx + rcx], 0
        jne .no
        mov eax, 1
        ret
    .no:
        xor eax, eax
        ret

    // from_name(ptr=rdi, len=rsi) -> rax=mode or -1
    from_name:
        xor r9d, r9d
    .lp:
        cmp r9d, 6
        jae .bad
        lea rax, [tbl_abi_names]
        mov rdx, qword [rax + r9 * 8]
        call _eq_ci
        test eax, eax
        jnz .hit
        inc r9d
        jmp .lp
    .hit:
        mov eax, r9d
        ret
    .bad:
        mov rax, -1
        ret

    // name(mode=rdi) -> rax=cstr or 0
    name:
        cmp rdi, 6
        jae .none
        lea rax, [tbl_abi_names]
        mov rax, qword [rax + rdi * 8]
        ret
    .none:
        xor eax, eax
        ret

    // is_32(mode=rdi) -> rax=1 if x86-32 ABI profile (cdecl/stdcall/thiscall/fastcall)
    is_32:
        xor eax, eax
        cmp rdi, kapi.ABI_CDECL
        jb .no
        cmp rdi, kapi.ABI_FASTCALL
        ja .no
        mov eax, 1
    .no:
        ret

    // default_for(compat32=rdi, pe_kind=rsi) -> rax=mode
    // pe_kind: 0=unknown/ELF, 1=PE32, 2=PE32+
    default_for:
        test rdi, rdi
        jnz .thiscall
        cmp rsi, 2
        je .win64
        cmp rsi, 1
        je .thiscall
        mov eax, kapi.ABI_SYSV
        ret
    .thiscall:
        mov eax, kapi.ABI_THISCALL
        ret
    .win64:
        mov eax, kapi.ABI_WIN64
        ret

    // convention(mode=rdi) -> rax=cstr or 0
    convention:
        cmp rdi, 6
        jae .none
        lea rax, [tbl_abi_conv]
        mov rax, qword [rax + rdi * 8]
        ret
    .none:
        xor eax, eax
        ret
end
end
