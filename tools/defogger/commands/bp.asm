// tools/defogger/commands/bp.asm — Breakpoint, hardware breakpoint, watchpoint, delete, and condition commands
// Regions: rodata, text

import "defogger/api/types.asm" as kapi
import "defogger/platform/linux/io.asm" as io
import "defogger/core/cli_parse.asm" as clip
import "defogger/target/linux/breakpoints.asm" as bpt
import "defogger/target/common/dispatch.asm" as disp
import "defogger/target/common/kscript_bridge.asm" as ksb
import "defogger/commands/state.asm" as st
import "defogger/commands/common.asm" as cmn
import "defogger/commands/native.asm" as nat

if_arch x86
    bits 64
end

if_arch x86_64
    contract cmd_break
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6400
        stack_net 0
    end
    contract cmd_hbreak
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1920
        stack_net 0
    end
    contract cmd_watch_impl
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6400
        stack_net 0
    end
    contract cmd_watch
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6464
        stack_net 0
    end
    contract cmd_rwatch
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6464
        stack_net 0
    end
    contract cmd_awatch
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6464
        stack_net 0
    end
    contract cmd_delete
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1920
        stack_net 0
    end
    contract cmd_cond
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 2704
        stack_net 0
    end
end

region rodata, align=8
s_cond_ok:     byte "condition set on breakpoint ", 0
s_cond_jit:    byte " (kscript, native jit)\n", 0
s_cond_ksp:    byte " (kscript, ksp1)\n", 0
s_len_eq:      byte " (len ", 0
s_err_watch_slots: byte "error: failed to set watchpoint\n", 0
end

region text, align=16
cmd_break:
    push rbx
    push r12
    push r13
    sub rsp, 16
    mov r12, rdi
    mov r13, rsi
    call cmn.is_native_target
    test eax, eax
    jz .remote
    mov edi, nat.NCMD_BREAK
    mov rsi, r12
    mov rdx, r13
    xor ecx, ecx
    xor r8d, r8d
    call nat.exec_native_cmd
    jmp .ok
.remote:
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .usage
    mov rdi, rax
    mov rsi, rdx
    call cmn.resolve_addr
    test rdx, rdx
    jz .bad_sym
    mov rbx, rax
    lea rdi, [st.g_target]
    mov esi, kapi.BP_SW
    mov rdx, rbx
    mov rcx, rsp
    call disp.tgt_break_set
    test rax, rax
    js .bp_err
    lea rdi, [cmn.s_bp_set]
    call io.write_cstr
    mov edi, dword [rsp]
    call io.write_dec64
    lea rdi, [cmn.s_at]
    call io.write_cstr
    mov rdi, rbx
    call io.write_hex64
    call io.write_nl
    jmp .ok
.bp_err:
    lea rdi, [cmn.s_err_bp]
    call io.write_cstr
    jmp .ok
.bad_sym:
    lea rdi, [cmn.s_err_sym]
    call io.write_cstr
    jmp .ok
.usage:
    lea rdi, [cmn.s_err_usage]
    call io.write_cstr
.ok:
    xor eax, eax
    add rsp, 16
    pop r13
    pop r12
    pop rbx
    ret

cmd_hbreak:
    push rbx
    sub rsp, 16
    call clip.next_tok
    test rdx, rdx
    jz .usage
    mov rdi, rax
    mov rsi, rdx
    call cmn.resolve_addr
    test rdx, rdx
    jz .bad_sym
    mov rbx, rax
    lea rdi, [st.g_target]
    mov esi, kapi.BP_HW_EXEC
    mov rdx, rbx
    mov rcx, rsp
    call disp.tgt_break_set
    test rax, rax
    js .hbp_err
    lea rdi, [cmn.s_hbp_set]
    call io.write_cstr
    mov edi, dword [rsp]
    call io.write_dec64
    lea rdi, [cmn.s_at]
    call io.write_cstr
    mov rdi, rbx
    call io.write_hex64
    call io.write_nl
    jmp .ok
.hbp_err:
    lea rdi, [cmn.s_err_hbp]
    call io.write_cstr
    jmp .ok
.bad_sym:
    lea rdi, [cmn.s_err_sym]
    call io.write_cstr
    jmp .ok
.usage:
    lea rdi, [cmn.s_err_usage]
    call io.write_cstr
.ok:
    xor eax, eax
    add rsp, 16
    pop rbx
    ret

cmd_watch_impl:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 16
    mov r12, rdi                    // args_ptr
    mov r13, rsi                    // args_end
    mov r14d, edx                   // kapi.BP_HW_WATCH/RWATCH/AWATCH
    call cmn.is_native_target
    test eax, eax
    jz .remote
    mov edi, nat.NCMD_WATCH
    cmp r14d, kapi.BP_HW_WATCH
    je .nat_go
    mov edi, nat.NCMD_RWATCH
    cmp r14d, kapi.BP_HW_RWATCH
    je .nat_go
    mov edi, nat.NCMD_AWATCH
.nat_go:
    mov rsi, r12
    mov rdx, r13
    xor ecx, ecx
    xor r8d, r8d
    call nat.exec_native_cmd
    jmp .ok
.remote:
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .usage
    mov r12, rcx
    mov rdi, rax
    mov rsi, rdx
    call cmn.resolve_addr
    test rdx, rdx
    jz .bad_sym
    mov rbx, rax                    // addr
    // Optional len (default 8)
    mov qword [rsp + 8], 8
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .set_wp
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .usage
    mov qword [rsp + 8], rax
.set_wp:
    lea rdi, [st.g_target]
    mov esi, r14d
    mov rdx, rbx
    mov rcx, qword [rsp + 8]
    mov r8, rsp
    call disp.tgt_watch_set
    test rax, rax
    js .wp_err
    lea rdi, [cmn.s_watch_set]
    call io.write_cstr
    mov edi, dword [rsp]
    call io.write_dec64
    lea rdi, [cmn.s_at]
    call io.write_cstr
    mov rdi, rbx
    call io.write_hex64
    lea rdi, [s_len_eq]
    call io.write_cstr
    mov rdi, qword [rsp + 8]
    call io.write_dec64
    lea rdi, [cmn.s_rparen_nl]
    call io.write_cstr
    jmp .ok
.wp_err:
    lea rdi, [s_err_watch_slots]
    call io.write_cstr
    jmp .ok
.bad_sym:
    lea rdi, [cmn.s_err_sym]
    call io.write_cstr
    jmp .ok
.usage:
    lea rdi, [cmn.s_err_usage]
    call io.write_cstr
.ok:
    xor eax, eax
    add rsp, 16
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

cmd_watch:
    mov edx, kapi.BP_HW_WATCH
    call cmd_watch_impl
    ret

cmd_rwatch:
    mov edx, kapi.BP_HW_RWATCH
    call cmd_watch_impl
    ret

cmd_awatch:
    mov edx, kapi.BP_HW_AWATCH
    call cmd_watch_impl
    ret

cmd_delete:
    push rbx
    call clip.next_tok
    test rdx, rdx
    jz .usage
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .usage
    mov rbx, rax
    lea rdi, [st.g_target]
    mov rsi, rbx
    call disp.tgt_break_clear
    test rax, rax
    js .not_found
    lea rdi, [st.g_ks_host]
    mov esi, ebx
    call ksb.ks_host_clear_bp_cond
    lea rdi, [cmn.s_bp_del]
    call io.write_cstr
    mov rdi, rbx
    call io.write_dec64
    call io.write_nl
    jmp .ok
.not_found:
    lea rdi, [cmn.s_err_del]
    call io.write_cstr
    jmp .ok
.usage:
    lea rdi, [cmn.s_err_usage]
    call io.write_cstr
.ok:
    xor eax, eax
    pop rbx
    ret

cmd_cond:
    push rbx
    push r12
    push r13
    push r14
    mov r12, rdi                    // args_ptr
    mov r13, rsi                    // args_end

    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .usage
    mov r12, rcx                    // after bp_id
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .usage
    mov rbx, rax                    // bp_id

    // Skip leading spaces before kscript expression
.sk:
    cmp r12, r13
    jae .usage
    cmp byte [r12], ' '
    je .sk_i
    cmp byte [r12], 9
    je .sk_i
    jmp .have_expr
.sk_i:
    inc r12
    jmp .sk
.have_expr:
    mov r14, r13
    sub r14, r12                    // expr_len
    test r14, r14
    jz .usage

    call cmn.is_native_target
    mov r8d, eax                    // is_native
    test r8d, r8d
    jz .compile_cond
    // Verify native breakpoint exists
    lea rdi, [st.g_ctx]
    mov rsi, rbx
    call bpt.find_by_id
    test rax, rax
    jz .not_found
    mov byte [rax + kapi.BpEntry.cond_kind], kapi.COND_KSCRIPT
    mov r8d, 1

.compile_cond:
    push r8
    lea rdi, [st.g_ks_host]
    mov esi, ebx
    mov rdx, r12
    mov rcx, r14
    call ksb.ks_host_set_bp_cond
    pop r14                         // is_native in callee-saved r14
    test rax, rax
    js .comp_err
    lea rdi, [s_cond_ok]
    call io.write_cstr
    mov rdi, rbx
    call io.write_dec64
    test r14d, r14d
    jz .c_ksp
    lea rdi, [s_cond_jit]
    call io.write_cstr
    jmp .ok
.c_ksp:
    lea rdi, [s_cond_ksp]
    call io.write_cstr
    jmp .ok
.comp_err:
    lea rdi, [cmn.s_ks_err]
    call io.write_cstr
    neg rax
    mov rdi, rax
    call io.write_dec64
    call io.write_nl
    jmp .ok
.not_found:
    lea rdi, [cmn.s_err_del]
    call io.write_cstr
    jmp .ok
.usage:
    lea rdi, [cmn.s_err_usage]
    call io.write_cstr
.ok:
    xor eax, eax
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

end
