// tools/defogger/commands/abi.asm — abi profile and args decoding commands
// Regions: rodata, text

import "std/mem.hydro" as mem
import "defogger/api/types.asm" as kapi
import "defogger/platform/linux/io.asm" as io
import "defogger/core/cli_parse.asm" as clip
import "defogger/core/abi.asm" as abi
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/target/linux/ptrace.asm" as ptc
import "defogger/target/linux/memory.asm" as tmem
import "defogger/commands/state.asm" as st
import "defogger/commands/common.asm" as cmn

if_arch x86
    bits 64
end

if_arch x86_64
    contract _print_val
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 72
        stack_net 0
    end
    contract _print_reg_line
        inputs    rdi, rsi, rdx, rcx
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 176
        stack_net 0
    end
    contract _print_this_line
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 104
        stack_net 0
    end
    contract _print_stack_line
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 208
        stack_net 0
    end
    contract cmd_abi
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract cmd_args
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 592
        stack_net 0
    end
end

region rodata, align=8
if_arch x86_64
    s_abi_pfx:    byte "abi: ", 0
    s_conv_pfx:   byte "convention: ", 0
    s_err_abi:    byte "error: unknown abi (use sysv|win64|cdecl|stdcall|thiscall|fastcall)\n", 0
    s_err_regs:   byte "error: failed to read registers\n", 0
    s_arg_pfx:    byte "arg", 0
    s_eq_sp:      byte " = ", 0
    s_sp_lb:      byte " [", 0
    s_rb_nl:      byte "]\n", 0
    s_lb:         byte "[", 0
    s_plus_b:     byte "+", 0
    s_rb_eq:      byte "] = ", 0
    s_arg_par:    byte " (arg", 0
    s_rp_nl:      byte ")\n", 0
    s_unread:     byte "<unreadable>\n", 0
    s_this_eq:    byte "this = ", 0
    s_this_reg:   byte " [ecx]\n", 0
    s_esp_reg:    byte "esp", 0
    s_rsp_reg:    byte "rsp", 0
    s_rname_rcx:  byte "rcx", 0
    s_rname_rdx:  byte "rdx", 0
    s_rname_r8:   byte "r8", 0
    s_rname_r9:   byte "r9", 0
    s_rname_rdi:  byte "rdi", 0
    s_rname_rsi:  byte "rsi", 0
    s_rname_rsp:  byte "rsp", 0
    s_rname_rbp:  byte "rbp", 0
    s_rname_ecx:  byte "ecx", 0
    s_rname_edx:  byte "edx", 0
    align 8
    tbl_sysv_offs:
        word pt.UserRegsX64.rdi, pt.UserRegsX64.rsi, pt.UserRegsX64.rdx
        word pt.UserRegsX64.rcx, pt.UserRegsX64.r8, pt.UserRegsX64.r9
    tbl_sysv_names:
        qword s_rname_rdi, s_rname_rsi, s_rname_rdx, s_rname_rcx, s_rname_r8, s_rname_r9
    tbl_win64_offs:
        word pt.UserRegsX64.rcx, pt.UserRegsX64.rdx, pt.UserRegsX64.r8, pt.UserRegsX64.r9
    tbl_win64_names:
        qword s_rname_rcx, s_rname_rdx, s_rname_r8, s_rname_r9
    tbl_fast_offs:
        word pt.UserRegsX64.rcx, pt.UserRegsX64.rdx
    tbl_fast_names:
        qword s_rname_ecx, s_rname_edx
end
end

region text, align=16
if_arch x86_64
    _print_val:
        test rsi, rsi
        jz .w64
        call io.write_hex32x
        ret
    .w64:
        call io.write_hex64
        ret

    // _print_reg_line(idx=rdi, val=rsi, regname=rdx, is32=rcx)
    _print_reg_line:
        frame save rbx, r12, r13, r14, align 16
            mov rbx, rdi
            mov r12, rsi
            mov r13, rdx
            mov r14, rcx
            lea rdi, [s_arg_pfx]
            call io.write_cstr
            mov rdi, rbx
            call io.write_dec64
            lea rdi, [s_eq_sp]
            call io.write_cstr
            mov rdi, r12
            mov rsi, r14
            call _print_val
            lea rdi, [s_sp_lb]
            call io.write_cstr
            mov rdi, r13
            call io.write_cstr
            lea rdi, [s_rb_nl]
            call io.write_cstr
        end
        ret

    // _print_this_line(val=rdi, is32=rsi)
    _print_this_line:
        frame save r12, r13, align 16
            mov r12, rdi
            mov r13, rsi
            lea rdi, [s_this_eq]
            call io.write_cstr
            mov rdi, r12
            mov rsi, r13
            call _print_val
            lea rdi, [s_this_reg]
            call io.write_cstr
        end
        ret

    // _print_stack_line(base=rdi, offset=rsi, arg_idx=rdx, pid=rcx, addr=r8, is32=r9)
    _print_stack_line:
        frame save rbx, r12, r13, r14, r15, locals(scratch: u8[32]), align 16
            mov rbx, rdi            // base cstr
            mov r12, rsi            // offset
            mov r13, rdx            // arg idx
            mov r14, rcx            // pid
            mov r15, r8             // addr
            mov qword [rsp + 16], r9
            mov rdi, r14
            mov rsi, r15
            mov rdx, rsp
            mov ecx, 8
            cmp qword [rsp + 16], 0
            je .rd_go
            mov ecx, 4
        .rd_go:
            mov qword [rsp + 24], rcx
            call tmem.read_mem
            mov r14, rax            // got
            lea rdi, [s_lb]
            call io.write_cstr
            mov rdi, rbx
            call io.write_cstr
            lea rdi, [s_plus_b]
            call io.write_cstr
            mov rdi, r12
            call io.write_dec64
            lea rdi, [s_rb_eq]
            call io.write_cstr
            cmp r14, qword [rsp + 24]
            jne .unread
            cmp qword [rsp + 16], 0
            jne .is32
            mov rdi, qword [rsp + 0]
            mov esi, 0
            call _print_val
            jmp .tail
        .is32:
            mov edi, dword [rsp + 0]
            mov esi, 1
            call _print_val
            jmp .tail
        .unread:
            lea rdi, [s_unread]
            call io.write_cstr
            jmp .out
        .tail:
            lea rdi, [s_arg_par]
            call io.write_cstr
            mov rdi, r13
            call io.write_dec64
            lea rdi, [s_rp_nl]
            call io.write_cstr
        .out:
        end
        ret

    cmd_abi:
        frame save rbx, r12, r13, align 16
            mov r12, rdi
            mov r13, rsi
            mov rdi, r12
            mov rsi, r13
            call clip.next_tok
            test rdx, rdx
            jz .show
            mov rdi, rax
            mov rsi, rdx
            call abi.from_name
            cmp rax, -1
            je .bad
            mov dword [st.g_abi_mode], eax
            mov dword [st.g_ctx + kapi.TargetCtx.abi_mode], eax
            mov dword [st.g_abi_explicit], 1
        .show:
            lea rdi, [s_abi_pfx]
            call io.write_cstr
            mov edi, dword [st.g_abi_mode]
            call abi.name
            test rax, rax
            jz .show_done
            mov rdi, rax
            call io.write_cstr
            call io.write_nl
            lea rdi, [s_conv_pfx]
            call io.write_cstr
            mov edi, dword [st.g_abi_mode]
            call abi.convention
            test rax, rax
            jz .show_done
            mov rdi, rax
            call io.write_cstr
            call io.write_nl
        .show_done:
            xor eax, eax
            jmp .out
        .bad:
            lea rdi, [s_err_abi]
            call io.write_cstr
            xor eax, eax
        .out:
        end
        ret

    cmd_args:
        frame save rbx, r12, r13, r14, r15, locals(scratch: u8[256]), align 16
            // [0..215]=UserRegsX64
            cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
            jne .notgt
            mov ebx, 4
            call clip.next_tok
            test rdx, rdx
            jz .n_ok
            mov rdi, rax
            mov rsi, rdx
            call clip.parse_u64
            test rdx, rdx
            jz .usage
            mov rbx, rax
            test rbx, rbx
            jnz .n_chk_hi
            mov ebx, 1
        .n_chk_hi:
            cmp rbx, 64
            jbe .n_ok
            mov ebx, 64
        .n_ok:
            mov r15d, dword [st.g_ctx + kapi.TargetCtx.pid]
            mov edi, r15d
            lea rsi, [rsp + 0]
            call ptc.get_regs
            test rax, rax
            js .err_regs
            mov r12d, dword [st.g_abi_mode]
            xor r14d, r14d
            cmp qword [rsp + pt.UserRegsX64.cs], 0x23
            je .is32_yes
            mov edi, r12d
            call abi.is_32
            test eax, eax
            jz .is32_done
        .is32_yes:
            mov r14d, 1
        .is32_done:
            lea rdi, [s_abi_pfx]
            call io.write_cstr
            mov edi, r12d
            call abi.name
            test rax, rax
            jz .hdr_conv
            mov rdi, rax
            call io.write_cstr
        .hdr_conv:
            call io.write_nl
            lea rdi, [s_conv_pfx]
            call io.write_cstr
            mov edi, r12d
            call abi.convention
            test rax, rax
            jz .dispatch
            mov rdi, rax
            call io.write_cstr
        .dispatch:
            call io.write_nl
            lea r13, [rsp + 0]      // regs ptr
            cmp r12d, kapi.ABI_WIN64
            je .m_win64
            cmp r12d, kapi.ABI_CDECL
            je .m_cdecl
            cmp r12d, kapi.ABI_STDCALL
            je .m_cdecl
            cmp r12d, kapi.ABI_THISCALL
            je .m_thiscall
            cmp r12d, kapi.ABI_FASTCALL
            je .m_fastcall

        .m_sysv:
            xor r12d, r12d
        .sysv_lp:
            cmp r12, rbx
            jae .done
            cmp r12, 6
            jae .sysv_stack
            lea rax, [tbl_sysv_offs]
            movzx eax, word [rax + r12 * 2]
            mov rsi, qword [r13 + rax]
            lea rdx, [tbl_sysv_names]
            mov rdx, qword [rdx + r12 * 8]
            mov rdi, r12
            mov rcx, r14
            call _print_reg_line
            inc r12
            jmp .sysv_lp
        .sysv_stack:
            lea rsi, [r12 - 6]
            shl rsi, 3
            add rsi, 8
            mov r8, qword [r13 + pt.UserRegsX64.rsp]
            add r8, rsi
            lea rdi, [s_rsp_reg]
            mov rdx, r12
            mov rcx, r15
            mov r9, r14
            call _print_stack_line
            inc r12
            jmp .sysv_lp

        .m_win64:
            xor r12d, r12d
        .win_lp:
            cmp r12, rbx
            jae .done
            cmp r12, 4
            jae .win_stack
            lea rax, [tbl_win64_offs]
            movzx eax, word [rax + r12 * 2]
            mov rsi, qword [r13 + rax]
            lea rdx, [tbl_win64_names]
            mov rdx, qword [rdx + r12 * 8]
            mov rdi, r12
            mov ecx, 0
            call _print_reg_line
            inc r12
            jmp .win_lp
        .win_stack:
            lea rsi, [r12 - 4]
            shl rsi, 3
            add rsi, 40
            mov r8, qword [r13 + pt.UserRegsX64.rsp]
            add r8, rsi
            lea rdi, [s_rsp_reg]
            mov rdx, r12
            mov rcx, r15
            xor r9d, r9d
            call _print_stack_line
            inc r12
            jmp .win_lp

        .m_cdecl:
            xor r12d, r12d
        .cdecl_lp:
            cmp r12, rbx
            jae .done
            mov rsi, r12
            shl rsi, 2
            add rsi, 4
            mov r8, qword [r13 + pt.UserRegsX64.rsp]
            add r8, rsi
            lea rdi, [s_esp_reg]
            mov rdx, r12
            mov rcx, r15
            mov r9, r14
            call _print_stack_line
            inc r12
            jmp .cdecl_lp

        .m_thiscall:
            // this = ecx
            mov rdi, qword [r13 + pt.UserRegsX64.rcx]
            mov rsi, r14
            call _print_this_line
            mov r12d, 1
        .this_lp:
            cmp r12, rbx
            jae .done
            lea rsi, [r12 - 1]
            shl rsi, 2
            add rsi, 4
            mov r8, qword [r13 + pt.UserRegsX64.rsp]
            add r8, rsi
            lea rdi, [s_esp_reg]
            mov rdx, r12
            mov rcx, r15
            mov r9, r14
            call _print_stack_line
            inc r12
            jmp .this_lp

        .m_fastcall:
            xor r12d, r12d
        .fast_lp:
            cmp r12, rbx
            jae .done
            cmp r12, 2
            jae .fast_stack
            lea rax, [tbl_fast_offs]
            movzx eax, word [rax + r12 * 2]
            mov rsi, qword [r13 + rax]
            lea rdx, [tbl_fast_names]
            mov rdx, qword [rdx + r12 * 8]
            mov rdi, r12
            mov ecx, 1
            call _print_reg_line
            inc r12
            jmp .fast_lp
        .fast_stack:
            lea rsi, [r12 - 2]
            shl rsi, 2
            add rsi, 4
            mov r8, qword [r13 + pt.UserRegsX64.rsp]
            add r8, rsi
            lea rdi, [s_esp_reg]
            mov rdx, r12
            mov rcx, r15
            mov r9d, 1
            call _print_stack_line
            inc r12
            jmp .fast_lp

        .done:
            xor eax, eax
            jmp .out
        .err_regs:
            lea rdi, [s_err_regs]
            call io.write_cstr
            xor eax, eax
            jmp .out
        .notgt:
            lea rdi, [cmn.s_err_notgt]
            call io.write_cstr
            xor eax, eax
            jmp .out
        .usage:
            lea rdi, [cmn.s_err_usage]
            call io.write_cstr
            xor eax, eax
        .out:
        end
        ret
end
end
