// tools/defogger/target/kfd/break_cmd.asm — `gbreak` GPU Breakpoint, Step, Continue & Watchpoint CLI
// Pure Kyogre x86-64 assembly, additive registration (zero conflict with target/kfd/commands.asm).
//
// Commands:
//   gbreak set <gpu_va> [trap_id]
//   gbreak del <bp_id>
//   gbreak list
//   gbreak cond <bp_id> <any|all> <sN|vN> <eq|ne|lt|le|gt|ge> <imm>
//   gbreak wait [timeout_ms]
//   gbreak step [wave_id]
//   gbreak cont [wave_id]
//   gbreak watch <gpu_id> <addr> <mask> <read|write|atomic|all>
//   gbreak unwatch <gpu_id> <watch_id>
//   gbreak status [wave_id]

import "std/str.asm" as str
import "defogger/platform/linux/sys.asm" as psys
import "defogger/platform/linux/io.asm" as io
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/arch/gpu/rdna/types.asm" as rt
import "defogger/arch/gpu/rdna/decode.asm" as rd
import "defogger/arch/gpu/rdna/format.asm" as rf
import "defogger/target/kfd/abi.asm" as kabi
import "defogger/target/kfd/client.asm" as kfd
import "defogger/target/kfd/trap.asm" as ktrap
import "defogger/target/kfd/break.asm" as kbrk

if_arch x86
    bits 64
end

KFD_GBREAK_REG_COUNT = 1

if_arch x86_64
    contract kfd_gbreak_fill_cmd_descs
        inputs    rdi, rsi
        outputs   rax
        clobbers  rdx, flags
        stack_max 0
        stack_net 0
    end

    contract kfd_gbreak_cmd_dispatch
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 9408
        stack_net 0
    end
end

region rodata, align=8
s_gb_name:      byte "gbreak", 0
s_gb_args:      byte "set|del|list|cond|wait|step|cont|watch|unwatch|status", 0
s_gb_help:      byte "GPU shader breakpoints, single-step, watchpoints & exception stop reporting (GFX10.3)", 0

s_sub_set:      byte "set", 0
s_sub_del:      byte "del", 0
s_sub_list:     byte "list", 0
s_sub_cond:     byte "cond", 0
s_sub_wait:     byte "wait", 0
s_sub_wait_ev:  byte "wait-ev", 0
s_sub_step:     byte "step", 0
s_sub_cont:     byte "cont", 0
s_sub_watch:    byte "watch", 0
s_sub_unwatch:  byte "unwatch", 0
s_sub_status:   byte "status", 0
s_sub_release:  byte "release", 0
s_sub_pause:    byte "pause", 0

s_sc_any:       byte "any", 0
s_sc_all:       byte "all", 0
s_op_eq:        byte "eq", 0
s_op_ne:        byte "ne", 0
s_op_lt:        byte "lt", 0
s_op_le:        byte "le", 0
s_op_gt:        byte "gt", 0
s_op_ge:        byte "ge", 0
s_wm_read:      byte "read", 0
s_wm_write:     byte "write", 0
s_wm_atomic:    byte "atomic", 0
s_wm_all:       byte "all", 0

s_usage:        byte "usage: gbreak <set <va> [id]|del <id>|list|cond <id> <any|all> <sN|vN> <op> <imm>|wait [ms]|step [wid]|cont [wid]|watch <gid> <addr> <mask> <mode>|unwatch <gid> <wid>|status [wid]>", 10, 0
s_not_att:      byte "gbreak: not attached (run 'gpu attach [pid]')", 10, 0
s_bad_arg:      byte "gbreak: invalid argument", 10, 0
s_err_no:       byte "gbreak: failed errno=", 0
s_hazard:       byte "gbreak: REFUSED by kernel-hazard guard (gfx1032 SUSPEND_QUEUES oops on Linux 7.2.x)", 10, 0
s_no_wave:      byte "gbreak: invalid or absent wave", 10, 0
s_timeout:      byte "gbreak: wait timeout (no debug event)", 10, 0

s_bp_set_ok:    byte "gbreak: set id=", 0
s_bp_va:        byte " va=", 0
s_bp_orig:      byte " orig=", 0
s_bp_patch:     byte " patch=", 0
s_bp_del_ok:    byte "gbreak: deleted id=", 0
s_bp_cond_ok:   byte "gbreak: condition set id=", 0
s_bp_list_hdr:  byte "gpu_breakpoints=", 0
s_bp_row:       byte "  bp ", 0
s_bp_armed:     byte " armed=", 0
s_bp_hits:      byte " hits=", 0

s_watch_ok:     byte "gbreak: watch set id=", 0
s_watch_gpu:    byte " gpu_id=", 0
s_unwatch_ok:   byte "gbreak: watch cleared id=", 0

s_evt_hdr:      byte "gbreak: event mask=", 0
s_evt_qid:      byte " queue_id=", 0
s_stop_hdr:     byte "gbreak: wave ", 0
s_stop_pc:      byte " pc=", 0
s_stop_reason:  byte " reason=", 0
s_stop_trap:    byte " trap_id=", 0
s_stop_exec:    byte " exec=", 0
s_stop_trapsts: byte " trapsts=", 0
s_stop_mode:    byte " mode=", 0
s_stop_insn:    byte " insn=", 0
s_step_ok:      byte "gbreak: stepped wave ", 0
s_cont_ok:      byte "gbreak: resumed wave ", 0
s_rel_ok:       byte "gbreak: released cpu pid=", 0
s_pause_ok:     byte "gbreak: paused cpu pid=", 0

s_r_bp:         byte "BREAKPOINT", 0
s_r_step:       byte "SINGLE_STEP", 0
s_r_watch:      byte "WATCHPOINT", 0
s_r_mem:        byte "MEM_VIOL", 0
s_r_ill:        byte "ILLEGAL_INST", 0
s_r_math:       byte "MATH_ERR", 0
s_r_abort:      byte "ABORT", 0
s_r_user:       byte "USER_TRAP", 0
s_r_halt:       byte "HALTED", 0
s_r_none:       byte "NONE", 0
s_bar:          byte "|", 0
end

region text, align=16
if_arch x86_64

    // kfd_gbreak_fill_cmd_descs(out_descs=rdi, handler=rsi) -> rax = KFD_GBREAK_REG_COUNT
    kfd_gbreak_fill_cmd_descs:
        lea rdx, [rel s_gb_name]
        mov qword [rdi + 0], rdx
        mov qword [rdi + 8], 0
        lea rdx, [rel s_gb_args]
        mov qword [rdi + 16], rdx
        lea rdx, [rel s_gb_help]
        mov qword [rdi + 24], rdx
        mov qword [rdi + 32], rsi
        mov qword [rdi + 40], 0
        mov qword [rdi + 48], 0
        mov eax, KFD_GBREAK_REG_COUNT
        ret

    // Helper: parse unsigned dec/hex u64 from cstr in rdi -> (rax=val, rdx=ok)
    contract gb_parse_u64
        inputs    rdi
        outputs   rax, rdx
        clobbers  rcx, rsi, flags
        stack_max 0
        stack_net 0
    end
    gb_parse_u64:
        xor eax, eax
        xor edx, edx
        test rdi, rdi
        jz .done
        movzx ecx, byte [rdi]
        test cl, cl
        jz .done
        cmp cl, '0'
        jne .dec
        movzx esi, byte [rdi + 1]
        cmp sil, 'x'
        je .hex
        cmp sil, 'X'
        je .hex
    .dec:
        mov rsi, rdi
    .dec_lp:
        movzx ecx, byte [rsi]
        test cl, cl
        jz .ok
        cmp cl, '0'
        jb .fail
        cmp cl, '9'
        ja .fail
        sub cl, '0'
        imul rax, rax, 10
        add rax, rcx
        inc rsi
        jmp .dec_lp
    .hex:
        lea rsi, [rdi + 2]
        movzx ecx, byte [rsi]
        test cl, cl
        jz .fail
    .hex_lp:
        movzx ecx, byte [rsi]
        test cl, cl
        jz .ok
        shl rax, 4
        cmp cl, '0'
        jb .fail
        cmp cl, '9'
        jbe .h_dig
        cmp cl, 'a'
        jb .h_up
        cmp cl, 'f'
        ja .fail
        sub cl, 'a' - 10
        jmp .h_add
    .h_up:
        cmp cl, 'A'
        jb .fail
        cmp cl, 'F'
        ja .fail
        sub cl, 'A' - 10
        jmp .h_add
    .h_dig:
        sub cl, '0'
    .h_add:
        add rax, rcx
        inc rsi
        jmp .hex_lp
    .ok:
        mov edx, 1
        ret
    .fail:
        xor eax, eax
        xor edx, edx
    .done:
        ret

    // Helper: print classified stop reason bitmask in edi
    contract gb_print_reason
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 56
        stack_net 0
    end
    gb_print_reason:
        frame save rbx, r12, align 16
            mov ebx, edi
            xor r12d, r12d              // printed_any
            test ebx, ebx
            jnz .chk_bp
            lea rdi, [rel s_r_none]
            call io.write_cstr
            jmp .done
        .chk_bp:
            test ebx, ktrap.KFD_STOP_BREAKPOINT
            jz .chk_st
            lea rdi, [rel s_r_bp]
            call io.write_cstr
            mov r12d, 1
        .chk_st:
            test ebx, ktrap.KFD_STOP_SINGLE_STEP
            jz .chk_wa
            test r12d, r12d
            jz .st_no_bar
            lea rdi, [rel s_bar]
            call io.write_cstr
        .st_no_bar:
            lea rdi, [rel s_r_step]
            call io.write_cstr
            mov r12d, 1
        .chk_wa:
            test ebx, ktrap.KFD_STOP_WATCHPOINT
            jz .chk_mv
            test r12d, r12d
            jz .wa_no_bar
            lea rdi, [rel s_bar]
            call io.write_cstr
        .wa_no_bar:
            lea rdi, [rel s_r_watch]
            call io.write_cstr
            mov r12d, 1
        .chk_mv:
            test ebx, ktrap.KFD_STOP_MEM_VIOL
            jz .chk_il
            test r12d, r12d
            jz .mv_no_bar
            lea rdi, [rel s_bar]
            call io.write_cstr
        .mv_no_bar:
            lea rdi, [rel s_r_mem]
            call io.write_cstr
            mov r12d, 1
        .chk_il:
            test ebx, ktrap.KFD_STOP_ILLEGAL_INST
            jz .chk_ma
            test r12d, r12d
            jz .il_no_bar
            lea rdi, [rel s_bar]
            call io.write_cstr
        .il_no_bar:
            lea rdi, [rel s_r_ill]
            call io.write_cstr
            mov r12d, 1
        .chk_ma:
            test ebx, ktrap.KFD_STOP_MATH_ERR
            jz .chk_ab
            test r12d, r12d
            jz .ma_no_bar
            lea rdi, [rel s_bar]
            call io.write_cstr
        .ma_no_bar:
            lea rdi, [rel s_r_math]
            call io.write_cstr
            mov r12d, 1
        .chk_ab:
            test ebx, ktrap.KFD_STOP_ABORT
            jz .chk_ut
            test r12d, r12d
            jz .ab_no_bar
            lea rdi, [rel s_bar]
            call io.write_cstr
        .ab_no_bar:
            lea rdi, [rel s_r_abort]
            call io.write_cstr
            mov r12d, 1
        .chk_ut:
            test ebx, ktrap.KFD_STOP_USER_TRAP
            jz .chk_hl
            test r12d, r12d
            jz .ut_no_bar
            lea rdi, [rel s_bar]
            call io.write_cstr
        .ut_no_bar:
            lea rdi, [rel s_r_user]
            call io.write_cstr
            mov r12d, 1
        .chk_hl:
            test ebx, ktrap.KFD_STOP_HALTED
            jz .done
            test r12d, r12d
            jz .hl_no_bar
            lea rdi, [rel s_bar]
            call io.write_cstr
        .hl_no_bar:
            lea rdi, [rel s_r_halt]
            call io.write_cstr
        .done:
        end
        ret

    // Helper: print wave stop summary + disassembled instruction at effective_pc
    // gb_print_wave_stop(sess=rdi, wave_idx=esi, info=rdx)
    contract gb_print_wave_stop
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 656
        stack_net 0
    end
    gb_print_wave_stop:
        frame save rbx, r12, r13, r14, locals(ibuf: u8[8], dctx: rt.RdnaDecodeCtx, insn: rt.RdnaInsn, txt: u8[128]), align 16
            mov rbx, rdi                // sess
            mov r12d, esi               // wave_idx
            mov r13, rdx                // KfdWaveStopInfo*
            mov rax, r12
            shl rax, 7
            lea r14, [rbx + kfd.KfdSession.waves + rax]

            lea rdi, [rel s_stop_hdr]
            call io.write_cstr
            mov edi, r12d
            call io.write_dec64
            lea rdi, [rel s_stop_pc]
            call io.write_cstr
            mov rdi, qword [r13 + ktrap.KfdWaveStopInfo.effective_pc]
            call io.write_hex64
            lea rdi, [rel s_stop_reason]
            call io.write_cstr
            mov edi, dword [r13 + ktrap.KfdWaveStopInfo.reason]
            call gb_print_reason
            lea rdi, [rel s_stop_trap]
            call io.write_cstr
            mov edi, dword [r13 + ktrap.KfdWaveStopInfo.trap_id]
            call io.write_dec64
            lea rdi, [rel s_stop_exec]
            call io.write_cstr
            mov rdi, qword [r14 + kabi.KfdWaveInfo.exec_mask]
            call io.write_hex64
            lea rdi, [rel s_stop_trapsts]
            call io.write_cstr
            mov edi, dword [r13 + ktrap.KfdWaveStopInfo.trapsts]
            call io.write_hex32
            lea rdi, [rel s_stop_mode]
            call io.write_cstr
            mov edi, dword [r13 + ktrap.KfdWaveStopInfo.mode]
            call io.write_hex32

            // Decode instruction at effective_pc (best-effort)
            mov edi, dword [rbx + kfd.KfdSession.pid]
            mov rsi, qword [r13 + ktrap.KfdWaveStopInfo.effective_pc]
            lea rdx, [rsp + frame.ibuf]
            mov ecx, 8
            call kfd.kfd_read_tracee_mem
            cmp rax, 4
            jb .nl

            lea rcx, [rsp + frame.ibuf]
            mov qword [rsp + frame.dctx + rt.RdnaDecodeCtx.bytes], rcx
            mov qword [rsp + frame.dctx + rt.RdnaDecodeCtx.avail], rax
            mov rcx, qword [r13 + ktrap.KfdWaveStopInfo.effective_pc]
            mov qword [rsp + frame.dctx + rt.RdnaDecodeCtx.address], rcx
            mov dword [rsp + frame.dctx + rt.RdnaDecodeCtx.arch], rt.RDNA_ARCH_GFX1032
            xor ecx, ecx
            cmp dword [r14 + kabi.KfdWaveInfo.lane_count], 64
            jne .dec_w32
            mov ecx, rt.RDNA_FLAG_WAVE64
        .dec_w32:
            mov dword [rsp + frame.dctx + rt.RdnaDecodeCtx.flags], ecx

            lea rdi, [rsp + frame.dctx]
            lea rsi, [rsp + frame.insn]
            call rd.rdna_decode
            test rax, rax
            jnz .nl

            lea rdi, [rsp + frame.insn]
            xor esi, esi
            lea rdx, [rsp + frame.txt]
            mov ecx, 128
            call rf.rdna_format
            test rax, rax
            jz .nl
            cmp rax, 127
            jbe .z_ok
            mov eax, 127
        .z_ok:
            mov byte [rsp + frame.txt + rax], 0
            lea rdi, [rel s_stop_insn]
            call io.write_cstr
            lea rdi, [rsp + frame.txt]
            call io.write_cstr
        .nl:
            call io.write_nl
        end
        ret

    // Helper: read ttmp6 for wave_idx and classify into out_info
    // gb_classify_idx(sess=rdi, wave_idx=esi, out_info=rdx) -> rax = 0 or -errno
    contract gb_classify_idx
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 184
        stack_net 0
    end
    gb_classify_idx:
        frame save rbx, r12, r13, locals(ttmp6: u32), align 16
            mov rbx, rdi
            mov r12d, esi
            mov r13, rdx
            cmp r12d, dword [rbx + kfd.KfdSession.wave_count]
            jae .bad
            mov rax, r12
            shl rax, 7
            lea rax, [rbx + kfd.KfdSession.waves + rax]
            mov dword [rsp + frame.ttmp6], 0
            mov rsi, qword [rax + kabi.KfdWaveInfo.hwregs_va]
            test rsi, rsi
            jz .do_cls
            add rsi, ktrap.CWSR_HWREG_TTMP6_OFF
            push rax
            mov edi, dword [rbx + kfd.KfdSession.pid]
            lea rdx, [rsp + 8 + frame.ttmp6]
            mov ecx, 4
            call kfd.kfd_read_tracee_mem
            pop rax
        .do_cls:
            mov rdi, rax
            mov esi, dword [rsp + frame.ttmp6]
            mov rdx, r13
            call ktrap.kfd_trap_classify_wave
            xor eax, eax
            jmp .done
        .bad:
            mov rax, -22
        .done:
        end
        ret

    // kfd_gbreak_cmd_dispatch(sess=rdi, bp_tbl=rsi, ledger=rdx, argc=rcx, argv=r8, _unused=r9) -> rax = 0
    kfd_gbreak_cmd_dispatch:
        frame save rbx, r12, r13, r14, r15, locals(bp_tbl: u64, ledger: u64, argc: u64, argv: u64, out_id: u32, ev_mask: u64, ev_gpu: u32, ev_qid: u32, stop_info: ktrap.KfdWaveStopInfo, bp_ptr: u64, wid: u32, tmp_va: u64, tmp_u32: u32, w_gid: u32, w_mask: u32, w_mode: u32, c_scope: u32, c_rkind: u32, c_rnum: u32, c_op: u32), align 16
            mov rbx, rdi                // sess
            mov [rsp + frame.bp_tbl], rsi
            mov [rsp + frame.ledger], rdx
            mov [rsp + frame.argc], rcx
            mov [rsp + frame.argv], r8

            cmp rcx, 2
            jb .usage
            mov r12, qword [r8 + 8]     // subcommand

            // list does not require attached
            mov rdi, r12
            lea rsi, [rel s_sub_list]
            call str.eq
            test rax, rax
            jnz .cmd_list

            cmp dword [rbx + kfd.KfdSession.attached], 0
            je .err_not_att

            mov rdi, r12
            lea rsi, [rel s_sub_set]
            call str.eq
            test rax, rax
            jnz .cmd_set

            mov rdi, r12
            lea rsi, [rel s_sub_del]
            call str.eq
            test rax, rax
            jnz .cmd_del

            mov rdi, r12
            lea rsi, [rel s_sub_cond]
            call str.eq
            test rax, rax
            jnz .cmd_cond

            mov rdi, r12
            lea rsi, [rel s_sub_wait]
            call str.eq
            test rax, rax
            jnz .cmd_wait

            mov rdi, r12
            lea rsi, [rel s_sub_wait_ev]
            call str.eq
            test rax, rax
            jnz .cmd_wait_ev

            mov rdi, r12
            lea rsi, [rel s_sub_step]
            call str.eq
            test rax, rax
            jnz .cmd_step

            mov rdi, r12
            lea rsi, [rel s_sub_cont]
            call str.eq
            test rax, rax
            jnz .cmd_cont

            mov rdi, r12
            lea rsi, [rel s_sub_watch]
            call str.eq
            test rax, rax
            jnz .cmd_watch

            mov rdi, r12
            lea rsi, [rel s_sub_unwatch]
            call str.eq
            test rax, rax
            jnz .cmd_unwatch

            mov rdi, r12
            lea rsi, [rel s_sub_status]
            call str.eq
            test rax, rax
            jnz .cmd_status

            mov rdi, r12
            lea rsi, [rel s_sub_release]
            call str.eq
            test rax, rax
            jnz .cmd_release

            mov rdi, r12
            lea rsi, [rel s_sub_pause]
            call str.eq
            test rax, rax
            jnz .cmd_pause

            jmp .usage

        // ---- gbreak set <gpu_va> [trap_id] ----
        .cmd_set:
            cmp qword [rsp + frame.argc], 3
            jb .err_bad_arg
            mov rax, [rsp + frame.argv]
            mov rdi, qword [rax + 16]
            call gb_parse_u64
            test edx, edx
            jz .err_bad_arg
            mov [rsp + frame.tmp_va], rax

            mov r14d, 1                 // default trap_id = 1
            cmp qword [rsp + frame.argc], 4
            jb .do_set
            mov rax, [rsp + frame.argv]
            mov rdi, qword [rax + 24]
            call gb_parse_u64
            test edx, edx
            jz .err_bad_arg
            mov r14d, eax
        .do_set:
            mov rdi, [rsp + frame.bp_tbl]
            mov esi, dword [rbx + kfd.KfdSession.pid]
            mov rdx, [rsp + frame.tmp_va]
            mov ecx, r14d
            mov r8, [rsp + frame.ledger]
            lea r9, [rsp + frame.out_id]
            call kbrk.kfd_bp_set
            test rax, rax
            js .err_errno

            mov rdi, [rsp + frame.bp_tbl]
            mov esi, dword [rsp + frame.out_id]
            call kbrk.kfd_bp_find_id
            mov r15, rax

            lea rdi, [rel s_bp_set_ok]
            call io.write_cstr
            mov edi, dword [rsp + frame.out_id]
            call io.write_dec64
            lea rdi, [rel s_bp_va]
            call io.write_cstr
            mov rdi, qword [r15 + kbrk.KfdGpuBp.gpu_va]
            call io.write_hex64
            lea rdi, [rel s_bp_orig]
            call io.write_cstr
            mov edi, dword [r15 + kbrk.KfdGpuBp.orig_dw]
            call io.write_hex32
            lea rdi, [rel s_bp_patch]
            call io.write_cstr
            mov edi, dword [r15 + kbrk.KfdGpuBp.patch_dw]
            call io.write_hex32
            call io.write_nl
            jmp .ok

        // ---- gbreak del <bp_id> ----
        .cmd_del:
            cmp qword [rsp + frame.argc], 3
            jb .err_bad_arg
            mov rax, [rsp + frame.argv]
            mov rdi, qword [rax + 16]
            call gb_parse_u64
            test edx, edx
            jz .err_bad_arg
            mov r14d, eax

            mov rdi, [rsp + frame.bp_tbl]
            mov esi, dword [rbx + kfd.KfdSession.pid]
            mov edx, r14d
            mov rcx, [rsp + frame.ledger]
            call kbrk.kfd_bp_del
            test rax, rax
            js .err_errno

            lea rdi, [rel s_bp_del_ok]
            call io.write_cstr
            mov edi, r14d
            call io.write_dec64
            call io.write_nl
            jmp .ok

        // ---- gbreak list ----
        .cmd_list:
            mov r13, [rsp + frame.bp_tbl]
            lea rdi, [rel s_bp_list_hdr]
            call io.write_cstr
            mov edi, dword [r13 + kbrk.KfdGpuBpTable.count]
            call io.write_dec64
            call io.write_nl

            xor r14d, r14d
        .list_lp:
            cmp r14d, kbrk.KFD_MAX_GPU_BPS
            jae .ok
            mov rax, r14
            shl rax, 6
            lea r15, [r13 + kbrk.KfdGpuBpTable.slots + rax]
            cmp dword [r15 + kbrk.KfdGpuBp.active], 0
            je .list_next

            lea rdi, [rel s_bp_row]
            call io.write_cstr
            mov edi, dword [r15 + kbrk.KfdGpuBp.id]
            call io.write_dec64
            lea rdi, [rel s_bp_va]
            call io.write_cstr
            mov rdi, qword [r15 + kbrk.KfdGpuBp.gpu_va]
            call io.write_hex64
            lea rdi, [rel s_bp_armed]
            call io.write_cstr
            mov edi, dword [r15 + kbrk.KfdGpuBp.armed]
            call io.write_dec64
            lea rdi, [rel s_bp_hits]
            call io.write_cstr
            mov edi, dword [r15 + kbrk.KfdGpuBp.hit_count]
            call io.write_dec64
            call io.write_nl
        .list_next:
            inc r14d
            jmp .list_lp

        // ---- gbreak cond <bp_id> <any|all> <sN|vN> <eq|ne|lt|le|gt|ge> <imm> ----
        .cmd_cond:
            cmp qword [rsp + frame.argc], 7
            jb .err_bad_arg
            mov r13, [rsp + frame.argv]
            mov rdi, qword [r13 + 16]
            call gb_parse_u64
            test edx, edx
            jz .err_bad_arg
            mov dword [rsp + frame.out_id], eax

            mov rdi, [rsp + frame.bp_tbl]
            mov esi, eax
            call kbrk.kfd_bp_find_id
            test rax, rax
            jz .err_bad_arg
            mov [rsp + frame.bp_ptr], rax

            mov rdi, qword [r13 + 24]
            lea rsi, [rel s_sc_any]
            call str.eq
            test rax, rax
            jz .chk_all
            mov dword [rsp + frame.c_scope], kbrk.KFD_COND_ANY_LANE
            jmp .parse_reg
        .chk_all:
            mov rdi, qword [r13 + 24]
            lea rsi, [rel s_sc_all]
            call str.eq
            test rax, rax
            jz .err_bad_arg
            mov dword [rsp + frame.c_scope], kbrk.KFD_COND_ALL_LANES

        .parse_reg:
            mov rax, qword [r13 + 32]
            movzx ecx, byte [rax]
            cmp cl, 's'
            je .is_sgpr
            cmp cl, 'v'
            jne .err_bad_arg
            mov dword [rsp + frame.c_rkind], kbrk.KFD_COND_REG_VGPR
            jmp .parse_rnum
        .is_sgpr:
            mov dword [rsp + frame.c_rkind], kbrk.KFD_COND_REG_SGPR
        .parse_rnum:
            lea rdi, [rax + 1]
            call gb_parse_u64
            test edx, edx
            jz .err_bad_arg
            mov dword [rsp + frame.c_rnum], eax

            mov r14, qword [r13 + 40]
            mov rdi, r14
            lea rsi, [rel s_op_eq]
            call str.eq
            test rax, rax
            jnz .op_is_eq
            mov rdi, r14
            lea rsi, [rel s_op_ne]
            call str.eq
            test rax, rax
            jnz .op_is_ne
            mov rdi, r14
            lea rsi, [rel s_op_lt]
            call str.eq
            test rax, rax
            jnz .op_is_lt
            mov rdi, r14
            lea rsi, [rel s_op_le]
            call str.eq
            test rax, rax
            jnz .op_is_le
            mov rdi, r14
            lea rsi, [rel s_op_gt]
            call str.eq
            test rax, rax
            jnz .op_is_gt
            mov rdi, r14
            lea rsi, [rel s_op_ge]
            call str.eq
            test rax, rax
            jz .err_bad_arg
            mov dword [rsp + frame.c_op], kbrk.KFD_COND_OP_GE
            jmp .parse_imm
        .op_is_eq:
            mov dword [rsp + frame.c_op], kbrk.KFD_COND_OP_EQ
            jmp .parse_imm
        .op_is_ne:
            mov dword [rsp + frame.c_op], kbrk.KFD_COND_OP_NE
            jmp .parse_imm
        .op_is_lt:
            mov dword [rsp + frame.c_op], kbrk.KFD_COND_OP_LT
            jmp .parse_imm
        .op_is_le:
            mov dword [rsp + frame.c_op], kbrk.KFD_COND_OP_LE
            jmp .parse_imm
        .op_is_gt:
            mov dword [rsp + frame.c_op], kbrk.KFD_COND_OP_GT

        .parse_imm:
            mov rdi, qword [r13 + 48]
            call gb_parse_u64
            test edx, edx
            jz .err_bad_arg

            mov rdi, [rsp + frame.bp_ptr]
            mov esi, dword [rsp + frame.c_scope]
            mov edx, dword [rsp + frame.c_rkind]
            mov ecx, dword [rsp + frame.c_rnum]
            mov r8d, dword [rsp + frame.c_op]
            mov r9d, eax
            call kbrk.kfd_bp_set_cond

            lea rdi, [rel s_bp_cond_ok]
            call io.write_cstr
            mov edi, dword [rsp + frame.out_id]
            call io.write_dec64
            call io.write_nl
            jmp .ok

        // ---- gbreak wait-ev [timeout_ms] (event-only wait, safe while tracee CPU is running) ----
        .cmd_wait_ev:
            mov r14d, 5000
            cmp qword [rsp + frame.argc], 3
            jb .do_wait_ev
            mov rax, [rsp + frame.argv]
            mov rdi, qword [rax + 16]
            call gb_parse_u64
            test edx, edx
            jz .err_bad_arg
            mov r14d, eax
        .do_wait_ev:
            mov rdi, rbx
            call ktrap.kfd_trap_enable_all_exceptions
            mov rdi, rbx
            mov esi, r14d
            lea rdx, [rsp + frame.ev_mask]
            lea rcx, [rsp + frame.ev_gpu]
            lea r8, [rsp + frame.ev_qid]
            call ktrap.kfd_trap_wait_event
            test rax, rax
            js .err_errno
            jz .wait_to

            lea rdi, [rel s_evt_hdr]
            call io.write_cstr
            mov rdi, qword [rsp + frame.ev_mask]
            call io.write_hex64
            lea rdi, [rel s_watch_gpu]
            call io.write_cstr
            mov edi, dword [rsp + frame.ev_gpu]
            call io.write_dec64
            lea rdi, [rel s_evt_qid]
            call io.write_cstr
            mov edi, dword [rsp + frame.ev_qid]
            call io.write_dec64
            call io.write_nl
            jmp .ok

        // ---- gbreak wait [timeout_ms] ----
        .cmd_wait:
            mov r14d, 5000
            cmp qword [rsp + frame.argc], 3
            jb .do_wait
            mov rax, [rsp + frame.argv]
            mov rdi, qword [rax + 16]
            call gb_parse_u64
            test edx, edx
            jz .err_bad_arg
            mov r14d, eax
        .do_wait:
            mov rdi, rbx
            mov esi, r14d
            lea rdx, [rsp + frame.ev_mask]
            lea rcx, [rsp + frame.ev_gpu]
            lea r8, [rsp + frame.ev_qid]
            call ktrap.kfd_trap_wait_event
            test rax, rax
            js .err_errno
            jz .wait_to

            lea rdi, [rel s_evt_hdr]
            call io.write_cstr
            mov rdi, qword [rsp + frame.ev_mask]
            call io.write_hex64
            lea rdi, [rel s_watch_gpu]
            call io.write_cstr
            mov edi, dword [rsp + frame.ev_gpu]
            call io.write_dec64
            lea rdi, [rel s_evt_qid]
            call io.write_cstr
            mov edi, dword [rsp + frame.ev_qid]
            call io.write_dec64
            call io.write_nl

            mov rdi, rbx
            call kfd.kfd_refresh_queues
            test rax, rax
            js .ok
            mov rdi, rbx
            mov esi, kabi.KFD_IOC_DBG_TRAP_SUSPEND_QUEUES
            call ktrap.kfd_trap_check_hazard
            test rax, rax
            js .err_hazard

            mov rdi, rbx
            mov esi, kfd.KFD_ALL_QUEUES
            xor edx, edx
            call kfd.kfd_suspend_queues
            test rax, rax
            js .err_errno

            mov rdi, rbx
            call kfd.kfd_read_waves
            test rax, rax
            js .ok

            xor r15d, r15d
        .w_cls_lp:
            cmp r15d, dword [rbx + kfd.KfdSession.wave_count]
            jae .ok
            mov rdi, rbx
            mov esi, r15d
            lea rdx, [rsp + frame.stop_info]
            call gb_classify_idx
            test rax, rax
            js .w_cls_next
            mov rdi, rbx
            mov esi, r15d
            lea rdx, [rsp + frame.stop_info]
            call gb_print_wave_stop
        .w_cls_next:
            inc r15d
            jmp .w_cls_lp

        .wait_to:
            lea rdi, [rel s_timeout]
            call io.write_cstr
            jmp .ok

        // ---- gbreak step [wave_id] ----
        .cmd_step:
            mov dword [rsp + frame.wid], 0
            cmp qword [rsp + frame.argc], 3
            jb .do_step
            mov rax, [rsp + frame.argv]
            mov rdi, qword [rax + 16]
            call gb_parse_u64
            test edx, edx
            jz .err_bad_arg
            mov dword [rsp + frame.wid], eax
        .do_step:
            mov r14d, dword [rsp + frame.wid]
            cmp r14d, dword [rbx + kfd.KfdSession.wave_count]
            jae .err_no_wave

            mov rdi, rbx
            mov esi, r14d
            lea rdx, [rsp + frame.stop_info]
            call gb_classify_idx
            test rax, rax
            js .err_no_wave

            mov rdi, [rsp + frame.bp_tbl]
            mov rsi, qword [rsp + frame.stop_info + ktrap.KfdWaveStopInfo.effective_pc]
            call kbrk.kfd_bp_find_va
            mov [rsp + frame.bp_ptr], rax
            test rax, rax
            jz .step_set_state
            mov rdi, rax
            mov esi, dword [rbx + kfd.KfdSession.pid]
            mov rdx, [rsp + frame.ledger]
            call kbrk.kfd_bp_disarm_one
            test rax, rax
            js .err_errno

        .step_set_state:
            mov rax, r14
            shl rax, 7
            lea rsi, [rbx + kfd.KfdSession.waves + rax]
            mov edi, dword [rbx + kfd.KfdSession.pid]
            mov edx, ktrap.KFD_WAVE_STATE_SINGLE_STEP
            mov rcx, qword [rsp + frame.stop_info + ktrap.KfdWaveStopInfo.effective_pc]
            xor r8d, r8d
            cmp rcx, qword [rsi + kabi.KfdWaveInfo.pc]
            je .step_no_pc
            mov r8d, 1
        .step_no_pc:
            mov r9, [rsp + frame.ledger]
            call ktrap.kfd_trap_set_wave_state
            test rax, rax
            js .err_errno

            mov rdi, rbx
            mov esi, kfd.KFD_ALL_QUEUES
            call kfd.kfd_resume_queues
            test rax, rax
            js .err_errno

            mov rdi, rbx
            mov esi, 3000
            lea rdx, [rsp + frame.ev_mask]
            lea rcx, [rsp + frame.ev_gpu]
            lea r8, [rsp + frame.ev_qid]
            call ktrap.kfd_trap_wait_event
            test rax, rax
            js .err_errno

            mov rdi, rbx
            mov esi, kabi.KFD_IOC_DBG_TRAP_SUSPEND_QUEUES
            call ktrap.kfd_trap_check_hazard
            test rax, rax
            js .err_hazard

            mov rdi, rbx
            mov esi, kfd.KFD_ALL_QUEUES
            xor edx, edx
            call kfd.kfd_suspend_queues
            test rax, rax
            js .err_errno

            mov rdi, [rsp + frame.bp_ptr]
            test rdi, rdi
            jz .step_reload
            mov esi, dword [rbx + kfd.KfdSession.pid]
            mov rdx, [rsp + frame.ledger]
            call kbrk.kfd_bp_rearm_one

        .step_reload:
            mov rdi, rbx
            call kfd.kfd_read_waves

            lea rdi, [rel s_step_ok]
            call io.write_cstr
            mov edi, r14d
            call io.write_dec64
            call io.write_nl

            cmp r14d, dword [rbx + kfd.KfdSession.wave_count]
            jae .ok
            mov rdi, rbx
            mov esi, r14d
            lea rdx, [rsp + frame.stop_info]
            call gb_classify_idx
            test rax, rax
            js .ok
            mov rdi, rbx
            mov esi, r14d
            lea rdx, [rsp + frame.stop_info]
            call gb_print_wave_stop
            jmp .ok

        // ---- gbreak cont [wave_id] ----
        .cmd_cont:
            mov dword [rsp + frame.wid], 0
            cmp qword [rsp + frame.argc], 3
            jb .do_cont
            mov rax, [rsp + frame.argv]
            mov rdi, qword [rax + 16]
            call gb_parse_u64
            test edx, edx
            jz .err_bad_arg
            mov dword [rsp + frame.wid], eax
        .do_cont:
            mov r14d, dword [rsp + frame.wid]
            cmp r14d, dword [rbx + kfd.KfdSession.wave_count]
            jae .cont_resume_only

            mov rdi, rbx
            mov esi, r14d
            lea rdx, [rsp + frame.stop_info]
            call gb_classify_idx
            test rax, rax
            js .cont_resume_only

            mov rax, r14
            shl rax, 7
            lea rsi, [rbx + kfd.KfdSession.waves + rax]
            mov edi, dword [rbx + kfd.KfdSession.pid]
            mov edx, ktrap.KFD_WAVE_STATE_RUN
            mov rax, [rsp + frame.bp_tbl]
            cmp dword [rax + kbrk.KfdGpuBpTable.watch_count], 0
            je .cont_nw
            or edx, ktrap.KFD_WAVE_STATE_FLAG_WATCH_EN
        .cont_nw:
            mov rcx, qword [rsp + frame.stop_info + ktrap.KfdWaveStopInfo.effective_pc]
            xor r8d, r8d
            cmp rcx, qword [rsi + kabi.KfdWaveInfo.pc]
            je .cont_no_pc
            mov r8d, 1
        .cont_no_pc:
            mov r9, [rsp + frame.ledger]
            call ktrap.kfd_trap_set_wave_state
            test rax, rax
            js .err_errno

        .cont_resume_only:
            mov rdi, rbx
            mov esi, kfd.KFD_ALL_QUEUES
            call kfd.kfd_resume_queues
            test rax, rax
            js .err_errno

            lea rdi, [rel s_cont_ok]
            call io.write_cstr
            mov edi, r14d
            call io.write_dec64
            call io.write_nl
            jmp .ok

        // ---- gbreak watch <gpu_id> <addr> <mask> <read|write|atomic|all> ----
        .cmd_watch:
            cmp qword [rsp + frame.argc], 6
            jb .err_bad_arg
            mov r13, [rsp + frame.argv]
            mov rdi, qword [r13 + 16]
            call gb_parse_u64
            test edx, edx
            jz .err_bad_arg
            mov dword [rsp + frame.w_gid], eax

            mov rdi, qword [r13 + 24]
            call gb_parse_u64
            test edx, edx
            jz .err_bad_arg
            mov [rsp + frame.tmp_va], rax

            mov rdi, qword [r13 + 32]
            call gb_parse_u64
            test edx, edx
            jz .err_bad_arg
            mov dword [rsp + frame.w_mask], eax

            mov r14, qword [r13 + 40]
            mov rdi, r14
            lea rsi, [rel s_wm_read]
            call str.eq
            test rax, rax
            jnz .wm_r
            mov rdi, r14
            lea rsi, [rel s_wm_write]
            call str.eq
            test rax, rax
            jnz .wm_w
            mov rdi, r14
            lea rsi, [rel s_wm_atomic]
            call str.eq
            test rax, rax
            jnz .wm_at
            mov rdi, r14
            lea rsi, [rel s_wm_all]
            call str.eq
            test rax, rax
            jz .err_bad_arg
            mov dword [rsp + frame.w_mode], ktrap.KFD_WATCH_MODE_ALL
            jmp .do_watch
        .wm_r:
            mov dword [rsp + frame.w_mode], ktrap.KFD_WATCH_MODE_READ
            jmp .do_watch
        .wm_w:
            mov dword [rsp + frame.w_mode], ktrap.KFD_WATCH_MODE_NONREAD
            jmp .do_watch
        .wm_at:
            mov dword [rsp + frame.w_mode], ktrap.KFD_WATCH_MODE_ATOMIC
        .do_watch:
            mov rdi, rbx
            mov esi, dword [rsp + frame.w_gid]
            mov rdx, [rsp + frame.tmp_va]
            mov ecx, dword [rsp + frame.w_mask]
            mov r8d, dword [rsp + frame.w_mode]
            lea r9, [rsp + frame.out_id]
            call ktrap.kfd_trap_set_watch
            test rax, rax
            js .err_errno
            mov rax, [rsp + frame.bp_tbl]
            inc dword [rax + kbrk.KfdGpuBpTable.watch_count]

            lea rdi, [rel s_watch_ok]
            call io.write_cstr
            mov edi, dword [rsp + frame.out_id]
            call io.write_dec64
            lea rdi, [rel s_watch_gpu]
            call io.write_cstr
            mov edi, dword [rsp + frame.w_gid]
            call io.write_dec64
            call io.write_nl
            jmp .ok

        // ---- gbreak unwatch <gpu_id> <watch_id> ----
        .cmd_unwatch:
            cmp qword [rsp + frame.argc], 4
            jb .err_bad_arg
            mov r13, [rsp + frame.argv]
            mov rdi, qword [r13 + 16]
            call gb_parse_u64
            test edx, edx
            jz .err_bad_arg
            mov dword [rsp + frame.w_gid], eax
            mov rdi, qword [r13 + 24]
            call gb_parse_u64
            test edx, edx
            jz .err_bad_arg
            mov dword [rsp + frame.out_id], eax

            mov rdi, rbx
            mov esi, dword [rsp + frame.w_gid]
            mov edx, dword [rsp + frame.out_id]
            call ktrap.kfd_trap_clear_watch
            test rax, rax
            js .err_errno
            mov rax, [rsp + frame.bp_tbl]
            cmp dword [rax + kbrk.KfdGpuBpTable.watch_count], 0
            je .unw_pr
            dec dword [rax + kbrk.KfdGpuBpTable.watch_count]
        .unw_pr:

            lea rdi, [rel s_unwatch_ok]
            call io.write_cstr
            mov edi, dword [rsp + frame.out_id]
            call io.write_dec64
            call io.write_nl
            jmp .ok

        // ---- gbreak status [wave_id] ----
        .cmd_status:
            mov dword [rsp + frame.wid], 0
            cmp qword [rsp + frame.argc], 3
            jb .do_status
            mov rax, [rsp + frame.argv]
            mov rdi, qword [rax + 16]
            call gb_parse_u64
            test edx, edx
            jz .err_bad_arg
            mov dword [rsp + frame.wid], eax
        .do_status:
            mov r14d, dword [rsp + frame.wid]
            mov rdi, rbx
            mov esi, r14d
            lea rdx, [rsp + frame.stop_info]
            call gb_classify_idx
            test rax, rax
            js .err_no_wave
            mov rdi, rbx
            mov esi, r14d
            lea rdx, [rsp + frame.stop_info]
            call gb_print_wave_stop
            jmp .ok

        // ---- gbreak release (async PTRACE_CONT so tracee CPU can ring GPU doorbell) ----
        .cmd_release:
            mov edi, pt.PTRACE_CONT
            mov esi, dword [rbx + kfd.KfdSession.pid]
            xor edx, edx
            xor ecx, ecx
            call psys.ptrace
            test rax, rax
            js .err_errno
            lea rdi, [rel s_rel_ok]
            call io.write_cstr
            mov edi, dword [rbx + kfd.KfdSession.pid]
            call io.write_dec64
            call io.write_nl
            jmp .ok

        // ---- gbreak pause (SIGSTOP + wait4 so tracee CPU is stopped for PEEKDATA/POKEDATA) ----
        .cmd_pause:
            mov edi, dword [rbx + kfd.KfdSession.pid]
            mov esi, 19                 // SIGSTOP
            call psys.kill
            test rax, rax
            js .err_errno
            mov edi, dword [rbx + kfd.KfdSession.pid]
            lea rsi, [rsp + frame.tmp_u32]
            xor edx, edx
            xor ecx, ecx
            call psys.wait4
            test rax, rax
            js .err_errno
            lea rdi, [rel s_pause_ok]
            call io.write_cstr
            mov edi, dword [rbx + kfd.KfdSession.pid]
            call io.write_dec64
            call io.write_nl
            jmp .ok

        .usage:
            lea rdi, [rel s_usage]
            call io.write_cstr
            jmp .ok
        .err_not_att:
            lea rdi, [rel s_not_att]
            call io.write_cstr
            jmp .ok
        .err_bad_arg:
            lea rdi, [rel s_bad_arg]
            call io.write_cstr
            jmp .ok
        .err_no_wave:
            lea rdi, [rel s_no_wave]
            call io.write_cstr
            jmp .ok
        .err_hazard:
            lea rdi, [rel s_hazard]
            call io.write_cstr
            jmp .ok
        .err_errno:
            neg rax
            mov r14, rax
            lea rdi, [rel s_err_no]
            call io.write_cstr
            mov rdi, r14
            call io.write_dec64
            call io.write_nl
        .ok:
            xor eax, eax
        end
        ret

end
end
