// tools/defogger/target/linux/breakpoints.asm — Software INT3 and Hardware DR0-DR3 breakpoints
// Dependencies: tools/defogger/api/types.asm, tools/defogger/core/effects.asm,
//               tools/defogger/target/linux/abi/ptrace_x64.asm, tools/defogger/platform/linux/sys.asm,
//               tools/defogger/target/linux/memory.asm, std/mem.hydro
// Regions: text

import "std/os/linux.asm" as linux
import "defogger/api/types.asm" as kapi
import "defogger/core/effects.asm" as eff
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/platform/linux/sys.asm" as psys
import "defogger/target/linux/memory.asm" as tmem
import "std/mem.hydro" as mem

if_arch x86
    bits 64
end

if_arch x86_64
    contract init
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 24
        stack_net 0
    end
    contract sync_drs_to_tid
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract sync_drs_all
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
    contract open_perf_for_tid
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract sync_perf_to_tid
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 320
        stack_net 0
    end
    contract close_perf_for_tid
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract close_perf_for_bp
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract add_sw
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract add_hw
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 144
        stack_net 0
    end
    contract add_watch
        inputs    rdi, rsi, rdx, rcx
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 480
        stack_net 0
    end
    contract restore_byte
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract delete_bp
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
    contract restore_all
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 168
        stack_net 0
    end
    contract invalidate_all
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 112
        stack_net 0
    end
    contract find_sw_by_addr
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract find_hw_by_slot
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract find_by_id
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract temp_disable_sw
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract temp_reenable_sw
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract temp_disable_hw
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract temp_reenable_hw
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract set_bp_enabled
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 352
        stack_net 0
    end
    contract count_hw_used
        inputs    rdi
        outputs   rax
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract _watch_read_value
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 112
        stack_net 0
    end
end

region text
if_arch x86_64
    // init(ctx=rdi, bp_buf=rsi)
    init:
        push rbx
        mov rbx, rdi
        mov qword [rbx + kapi.TargetCtx.bp_table], rsi
        mov dword [rbx + kapi.TargetCtx.next_bp_id], 1
        mov qword [rbx + kapi.TargetCtx.dr7_shadow], pt.DR7_BASELINE
        mov qword [rbx + kapi.TargetCtx.dr_addrs + 0], 0
        mov qword [rbx + kapi.TargetCtx.dr_addrs + 8], 0
        mov qword [rbx + kapi.TargetCtx.dr_addrs + 16], 0
        mov qword [rbx + kapi.TargetCtx.dr_addrs + 24], 0
        mov rdi, rsi
        mov esi, kapi.MAX_BREAKPOINTS * kapi.BpEntry.SIZE
        call mem.zero
        pop rbx
        ret

        // sync_drs_to_tid(ctx=rdi, tid=rsi) -> rax=0 or neg errno
        // Only pokes DRn for slots with nonzero address so unused ptrace_bps[] slots remain free for perf_event_open!
    sync_drs_to_tid:
        push rbx
        push r12
        push r13
        mov rbx, rdi            // ctx
        mov r12, rsi            // tid
        xor r13d, r13d
    .sd_lp:
        cmp r13d, 4
        jae .sd_dr7
        mov rcx, qword [rbx + kapi.TargetCtx.dr_addrs + r13 * 8]
        test rcx, rcx
        jz .sd_nx
        mov edi, pt.PTRACE_POKEUSER
        mov esi, r12d
        lea rdx, [r13 * 8 + pt.USER_DR0_OFF]
        call psys.ptrace
        test rax, rax
        js .sd_out
    .sd_nx:
        inc r13d
        jmp .sd_lp
    .sd_dr7:
        mov edi, pt.PTRACE_POKEUSER
        mov esi, r12d
        mov edx, pt.USER_DR7_OFF
        mov rcx, qword [rbx + kapi.TargetCtx.dr7_shadow]
        call psys.ptrace
    .sd_out:
        pop r13
        pop r12
        pop rbx
        ret

        // sync_drs_all(ctx=rdi) -> rax=0 or neg errno
    sync_drs_all:
        push rbx
        push r12
        push r13
        mov rbx, rdi
        mov r12, qword [rbx + kapi.TargetCtx.threads]
        test r12, r12
        jz .sda_single
        xor r13d, r13d
    .sda_lp:
        cmp r13d, dword [rbx + kapi.TargetCtx.thread_slots]
        jae .sda_ok
        imul rax, r13, kapi.ThreadEntry.SIZE
        cmp dword [r12 + rax + kapi.ThreadEntry.state], kapi.THREAD_FREE
        je .sda_nx
        cmp dword [r12 + rax + kapi.ThreadEntry.state], kapi.THREAD_NEW
        jae .sda_nx
        mov esi, dword [r12 + rax + kapi.ThreadEntry.tid]
        mov rdi, rbx
        call sync_drs_to_tid
        test rax, rax
        js .sda_out
    .sda_nx:
        inc r13d
        jmp .sda_lp
    .sda_single:
        mov rdi, rbx
        mov esi, dword [rbx + kapi.TargetCtx.pid]
        call sync_drs_to_tid
        jmp .sda_out
    .sda_ok:
        xor eax, eax
    .sda_out:
        pop r13
        pop r12
        pop rbx
        ret

        // open_perf_for_tid(ctx=rdi, bp_entry=rsi, tid=rdx) -> rax=(fd >= 0 or neg errno)
        // Opens a perf_event_open range watchpoint fd for (bp_entry, tid) and tracks it in ctx.range_fds.
    open_perf_for_tid:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 144            // [rsp+0..127]=perf_event_attr
        mov rbx, rdi            // ctx
        mov r12, rsi            // bp_entry
        mov r13d, edx           // tid
        mov r14, qword [rbx + kapi.TargetCtx.range_fds]
        test r14, r14
        jz .op_no_tbl

        // Check if (bp_id, tid) already tracked
        mov r8d, dword [r12 + kapi.BpEntry.id]
        xor ecx, ecx
        xor r9d, r9d            // free slot ptr (0 = none)
    .op_scan:
        cmp ecx, kapi.MAX_RANGE_FDS
        jae .op_scan_done
        imul rax, rcx, kapi.RangeFdEntry.SIZE
        lea r10, [r14 + rax]
        mov eax, dword [r10 + kapi.RangeFdEntry.bp_id]
        test eax, eax
        jnz .op_chk_dup
        test r9, r9
        jnz .op_nx
        mov r9, r10
        jmp .op_nx
    .op_chk_dup:
        cmp eax, r8d
        jne .op_nx
        cmp dword [r10 + kapi.RangeFdEntry.tid], r13d
        jne .op_nx
        movsxd rax, dword [r10 + kapi.RangeFdEntry.fd]
        jmp .op_out
    .op_nx:
        inc ecx
        jmp .op_scan
    .op_scan_done:
        test r9, r9
        jz .op_enospc
        mov qword [rsp + 128], r9   // save free RangeFdEntry*

        // Build 128-byte perf_event_attr
        mov rdi, rsp
        mov esi, 128
        call mem.zero
        mov dword [rsp + 0], pt.PERF_TYPE_BREAKPOINT
        mov dword [rsp + 4], 128
        mov qword [rsp + 16], 1
        mov rax, (1 << 5) | (1 << 6) | (1 << 36) | (1 << 37)
        mov qword [rsp + 40], rax
        mov dword [rsp + 48], 1
        mov eax, pt.HW_BREAKPOINT_W
        cmp byte [r12 + kapi.BpEntry.orig_byte], kapi.BP_HW_WATCH
        je .op_bpt_ok
        mov eax, pt.HW_BREAKPOINT_RW
    .op_bpt_ok:
        mov dword [rsp + 52], eax
        mov rax, qword [r12 + kapi.BpEntry.addr]
        mov qword [rsp + 56], rax
        mov rax, qword [r12 + kapi.BpEntry.watch_len]
        mov qword [rsp + 64], rax
        mov eax, dword [r12 + kapi.BpEntry.id]
        mov qword [rsp + 120], rax

        mov rdi, rsp
        mov esi, r13d
        mov edx, -1
        mov ecx, -1
        mov r8d, pt.PERF_FLAG_FD_CLOEXEC
        call psys.perf_event_open
        test rax, rax
        js .op_out

        mov r9, qword [rsp + 128]
        mov ecx, dword [r12 + kapi.BpEntry.id]
        mov dword [r9 + kapi.RangeFdEntry.bp_id], ecx
        mov dword [r9 + kapi.RangeFdEntry.tid], r13d
        mov dword [r9 + kapi.RangeFdEntry.fd], eax
        jmp .op_out
    .op_enospc:
    .op_no_tbl:
        mov rax, -28
    .op_out:
        add rsp, 144
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

        // sync_perf_to_tid(ctx=rdi, tid=rsi) -> rax=(0 or neg errno)
    sync_perf_to_tid:
        push rbx
        push r12
        push r13
        mov rbx, rdi
        mov r12d, esi
        xor r13d, r13d
    .sp_lp:
        cmp r13d, kapi.MAX_BREAKPOINTS
        jae .sp_ok
        mov rax, qword [rbx + kapi.TargetCtx.bp_table]
        imul rdx, r13, kapi.BpEntry.SIZE
        lea rsi, [rax + rdx]
        cmp dword [rsi + kapi.BpEntry.kind], kapi.BP_PERF_RANGE
        jne .sp_nx
        mov rdi, rbx
        mov edx, r12d
        call open_perf_for_tid
        test rax, rax
        js .sp_out
    .sp_nx:
        inc r13d
        jmp .sp_lp
    .sp_ok:
        xor eax, eax
    .sp_out:
        pop r13
        pop r12
        pop rbx
        ret

        // close_perf_for_tid(ctx=rdi, tid=rsi)
    close_perf_for_tid:
        push rbx
        push r12
        push r13
        mov rbx, qword [rdi + kapi.TargetCtx.range_fds]
        test rbx, rbx
        jz .cpt_out
        mov r12d, esi
        xor r13d, r13d
    .cpt_lp:
        cmp r13d, kapi.MAX_RANGE_FDS
        jae .cpt_out
        imul rax, r13, kapi.RangeFdEntry.SIZE
        cmp dword [rbx + rax + kapi.RangeFdEntry.bp_id], 0
        je .cpt_nx
        cmp dword [rbx + rax + kapi.RangeFdEntry.tid], r12d
        jne .cpt_nx
        mov edi, dword [rbx + rax + kapi.RangeFdEntry.fd]
        mov dword [rbx + rax + kapi.RangeFdEntry.bp_id], 0
        mov dword [rbx + rax + kapi.RangeFdEntry.tid], 0
        mov dword [rbx + rax + kapi.RangeFdEntry.fd], -1
        test edi, edi
        js .cpt_nx
        call linux.close
    .cpt_nx:
        inc r13d
        jmp .cpt_lp
    .cpt_out:
        pop r13
        pop r12
        pop rbx
        ret

        // close_perf_for_bp(ctx=rdi, bp_id=rsi)
    close_perf_for_bp:
        push rbx
        push r12
        push r13
        mov rbx, qword [rdi + kapi.TargetCtx.range_fds]
        test rbx, rbx
        jz .cpb_out
        mov r12d, esi
        xor r13d, r13d
    .cpb_lp:
        cmp r13d, kapi.MAX_RANGE_FDS
        jae .cpb_out
        imul rax, r13, kapi.RangeFdEntry.SIZE
        cmp dword [rbx + rax + kapi.RangeFdEntry.bp_id], r12d
        jne .cpb_nx
        mov edi, dword [rbx + rax + kapi.RangeFdEntry.fd]
        mov dword [rbx + rax + kapi.RangeFdEntry.bp_id], 0
        mov dword [rbx + rax + kapi.RangeFdEntry.tid], 0
        mov dword [rbx + rax + kapi.RangeFdEntry.fd], -1
        test edi, edi
        js .cpb_nx
        call linux.close
    .cpb_nx:
        inc r13d
        jmp .cpb_lp
    .cpb_out:
        pop r13
        pop r12
        pop rbx
        ret

        // find_sw_by_addr(ctx=rdi, addr=rsi) -> rax=entry_ptr_or_0
    find_sw_by_addr:
        mov r8, qword [rdi + kapi.TargetCtx.bp_table]
        xor ecx, ecx
    .lp:
        cmp ecx, kapi.MAX_BREAKPOINTS
        jae .none
        imul rdx, rcx, kapi.BpEntry.SIZE
        lea rax, [r8 + rdx]
        cmp dword [rax + kapi.BpEntry.kind], kapi.BP_SW
        jne .next
        cmp qword [rax + kapi.BpEntry.addr], rsi
        je .found
    .next:
        inc ecx
        jmp .lp
    .none:
        xor eax, eax
    .found:
        ret

        // find_hw_by_slot(ctx=rdi, slot=rsi) -> rax=entry_ptr_or_0
        // Matches any DR0-3 breakpoint or watchpoint (BP_HW_EXEC..BP_HW_AWATCH)
    find_hw_by_slot:
        mov r8, qword [rdi + kapi.TargetCtx.bp_table]
        xor ecx, ecx
    .lp:
        cmp ecx, kapi.MAX_BREAKPOINTS
        jae .none
        imul rdx, rcx, kapi.BpEntry.SIZE
        lea rax, [r8 + rdx]
        mov edx, dword [rax + kapi.BpEntry.kind]
        cmp edx, kapi.BP_HW_EXEC
        jb .next
        cmp edx, kapi.BP_HW_AWATCH
        ja .next
        movzx edx, byte [rax + kapi.BpEntry.hw_slot]
        cmp edx, esi
        je .found
    .next:
        inc ecx
        jmp .lp
    .none:
        xor eax, eax
    .found:
        ret

        // find_by_id(ctx=rdi, bp_id=rsi) -> rax=entry_ptr_or_0
    find_by_id:
        test esi, esi
        jz .none
        mov r8, qword [rdi + kapi.TargetCtx.bp_table]
        xor ecx, ecx
    .lp:
        cmp ecx, kapi.MAX_BREAKPOINTS
        jae .none
        imul rdx, rcx, kapi.BpEntry.SIZE
        lea rax, [r8 + rdx]
        cmp dword [rax + kapi.BpEntry.kind], kapi.BP_FREE
        je .next
        cmp dword [rax + kapi.BpEntry.id], esi
        je .found
    .next:
        inc ecx
        jmp .lp
    .none:
        xor eax, eax
    .found:
        ret

        // add_sw(ctx=rdi, addr=rsi) -> (rax=bp_id, rdx=ok)
    add_sw:
        push rbx
        push r12
        push r13
        push r14
        mov rbx, rdi            // ctx
        mov r12, rsi            // addr

        // Reject duplicate SW breakpoint at same address
        call find_sw_by_addr
        test rax, rax
        jnz .fail

        // Find free slot in bp_table
        mov r13, qword [rbx + kapi.TargetCtx.bp_table]
        xor ecx, ecx
    .slot_lp:
        cmp ecx, kapi.MAX_BREAKPOINTS
        jae .fail
        imul rdx, rcx, kapi.BpEntry.SIZE
        lea r14, [r13 + rdx]
        cmp dword [r14 + kapi.BpEntry.kind], kapi.BP_FREE
        je .slot_ok
        inc ecx
        jmp .slot_lp
    .slot_ok:
        // Patch 0xCC into target text
        mov edi, dword [rbx + kapi.TargetCtx.pid]
        mov rsi, r12
        mov edx, 0xcc
        call tmem.poke_byte
        test rdx, rdx
        jz .fail
        // rax = orig_byte
        mov r13, rax

        // Record effect in ledger
        mov rdi, qword [rbx + kapi.TargetCtx.ledger]
        mov esi, kapi.EFFECT_SW_BP_SET
        mov rdx, r12
        mov rcx, r13
        mov r8d, 0xcc
        call eff.record

        // Populate BpEntry
        mov eax, dword [rbx + kapi.TargetCtx.next_bp_id]
        inc dword [rbx + kapi.TargetCtx.next_bp_id]
        mov dword [r14 + kapi.BpEntry.id], eax
        mov dword [r14 + kapi.BpEntry.kind], kapi.BP_SW
        mov qword [r14 + kapi.BpEntry.addr], r12
        mov byte [r14 + kapi.BpEntry.orig_byte], r13b
        mov byte [r14 + kapi.BpEntry.hw_slot], 0
        mov byte [r14 + kapi.BpEntry.enabled], 1
        mov byte [r14 + kapi.BpEntry.cond_kind], kapi.COND_NONE
        mov dword [r14 + kapi.BpEntry.hits], 0
        mov qword [r14 + kapi.BpEntry.watch_len], 0
        mov dword [r14 + kapi.BpEntry.perf_fd], -1
        mov qword [r14 + kapi.BpEntry.cond_imm], 0
        mov byte [r14 + kapi.BpEntry.one_shot], 0
        mov byte [r14 + kapi.BpEntry.owner_type], kapi.OWNER_BREAK
        mov byte [r14 + kapi.BpEntry.is_tracepoint], 0
        mov byte [r14 + kapi.BpEntry.log_fmt], 0
        mov dword [r14 + kapi.BpEntry.stop_after_n], 0
        mov word [r14 + kapi.BpEntry.action_len], 0
        mov qword [r14 + kapi.BpEntry.watch_prev], 0
        mov byte [r14 + kapi.BpEntry.action_buf], 0
        mov byte [r14 + kapi.BpEntry.out_path], 0
        mov edx, 1
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
    .fail:
        xor eax, eax
        xor edx, edx
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

        // add_hw(ctx=rdi, addr=rsi) -> (rax=bp_id, rdx=1 ok / 2 no slots / 0 error)
        // Allocates a free DR0-DR3 slot and programs DRn + DR7 across all live threads
    add_hw:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov rbx, rdi            // ctx
        mov r12, rsi            // addr

        // Find a free hardware DR slot 0..3
        xor r15d, r15d
    .dr_lp:
        cmp r15d, kapi.MAX_HW_SLOTS
        jae .fail_slots
        mov rdi, rbx
        mov rsi, r15
        call find_hw_by_slot
        test rax, rax
        jz .dr_found
        inc r15d
        jmp .dr_lp
    .dr_found:
        // Find free BpEntry slot
        mov r13, qword [rbx + kapi.TargetCtx.bp_table]
        xor ecx, ecx
    .bp_lp:
        cmp ecx, kapi.MAX_BREAKPOINTS
        jae .fail
        imul rdx, rcx, kapi.BpEntry.SIZE
        lea r14, [r13 + rdx]
        cmp dword [r14 + kapi.BpEntry.kind], kapi.BP_FREE
        je .bp_ok
        inc ecx
        jmp .bp_lp
    .bp_ok:
        // Save addr in shadow dr_addrs[slot]
        mov qword [rbx + kapi.TargetCtx.dr_addrs + r15 * 8], r12

        // Compute new DR7: keep baseline 0x400, set L_n = bit (2*slot), clear RW/LEN bits (16+4*slot..19+4*slot)
        mov r13, qword [rbx + kapi.TargetCtx.dr7_shadow]
        push r13                // save old_dr7
        or r13, pt.DR7_BASELINE
        mov ecx, r15d
        shl ecx, 2
        add ecx, 16
        mov r9d, 0xf
        shl r9, cl
        not r9
        and r13, r9
        mov ecx, r15d
        shl ecx, 1
        mov r9d, 1
        shl r9, cl
        or r13, r9
        mov qword [rbx + kapi.TargetCtx.dr7_shadow], r13

        mov rdi, rbx
        call sync_drs_all
        pop rcx                 // old_dr7
        test rax, rax
        jns .hw_ok
        // Rollback shadow on failure
        mov qword [rbx + kapi.TargetCtx.dr7_shadow], rcx
        mov qword [rbx + kapi.TargetCtx.dr_addrs + r15 * 8], 0
        jmp .fail
    .hw_ok:
        // Record effect in ledger
        mov rdi, qword [rbx + kapi.TargetCtx.ledger]
        mov esi, kapi.EFFECT_HW_BP_SET
        mov rdx, r12
        mov r8, r13
        call eff.record

        // Populate BpEntry
        mov eax, dword [rbx + kapi.TargetCtx.next_bp_id]
        inc dword [rbx + kapi.TargetCtx.next_bp_id]
        mov dword [r14 + kapi.BpEntry.id], eax
        mov dword [r14 + kapi.BpEntry.kind], kapi.BP_HW_EXEC
        mov qword [r14 + kapi.BpEntry.addr], r12
        mov byte [r14 + kapi.BpEntry.orig_byte], 0
        mov byte [r14 + kapi.BpEntry.hw_slot], r15b
        mov byte [r14 + kapi.BpEntry.enabled], 1
        mov byte [r14 + kapi.BpEntry.cond_kind], kapi.COND_NONE
        mov dword [r14 + kapi.BpEntry.hits], 0
        mov qword [r14 + kapi.BpEntry.watch_len], 1
        mov dword [r14 + kapi.BpEntry.perf_fd], -1
        mov qword [r14 + kapi.BpEntry.cond_imm], 0
        mov byte [r14 + kapi.BpEntry.one_shot], 0
        mov byte [r14 + kapi.BpEntry.owner_type], kapi.OWNER_HBREAK
        mov byte [r14 + kapi.BpEntry.is_tracepoint], 0
        mov byte [r14 + kapi.BpEntry.log_fmt], 0
        mov dword [r14 + kapi.BpEntry.stop_after_n], 0
        mov word [r14 + kapi.BpEntry.action_len], 0
        mov qword [r14 + kapi.BpEntry.watch_prev], 0
        mov byte [r14 + kapi.BpEntry.action_buf], 0
        mov byte [r14 + kapi.BpEntry.out_path], 0
        mov edx, 1
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
    .fail_slots:
        xor eax, eax
        mov edx, 2
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
    .fail:
        xor eax, eax
        xor edx, edx
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

        // add_watch(ctx=rdi, kind=rsi, addr=rdx, len=rcx) -> (rax=bp_id, rdx=err_code)
        // err_code: 0=OK, 1=bad_len, 2=unaligned, 3=no_slots, 4=no_bpext, 5=syscall_err
    add_watch:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 160            // [rsp+0..127]=perf_event_attr, [rsp+128]=kind, [rsp+136]=len, [rsp+144]=shadow_val
        mov rbx, rdi            // ctx
        mov qword [rsp + 128], rsi // kind (BP_HW_WATCH/RWATCH/AWATCH)
        mov r12, rdx            // addr
        mov qword [rsp + 136], rcx // len

        // Validate len != 0 and power of 2
        test rcx, rcx
        jz .aw_err_len
        lea rax, [rcx - 1]
        test rcx, rax
        jnz .aw_err_len

        // Enforce natural alignment: (addr & (len - 1)) == 0
        test r12, rax
        jnz .aw_err_align

        // Find free BpEntry slot
        mov r13, qword [rbx + kapi.TargetCtx.bp_table]
        xor eax, eax
    .aw_bp_lp:
        cmp eax, kapi.MAX_BREAKPOINTS
        jae .aw_err_slots
        imul rdx, rax, kapi.BpEntry.SIZE
        lea r14, [r13 + rdx]
        cmp dword [r14 + kapi.BpEntry.kind], kapi.BP_FREE
        je .aw_bp_ok
        inc eax
        jmp .aw_bp_lp
    .aw_bp_ok:
        // Branch: len <= 8 -> DR0-3; len > 8 -> AMD bpext perf_event_open range watchpoint
        cmp rcx, 8
        ja .aw_perf_range

        // Allocate free DR0-3 slot
        xor r15d, r15d
    .aw_dr_lp:
        cmp r15d, kapi.MAX_HW_SLOTS
        jae .aw_err_slots
        mov rdi, rbx
        mov rsi, r15
        call find_hw_by_slot
        test rax, rax
        jz .aw_dr_ok
        inc r15d
        jmp .aw_dr_lp
    .aw_dr_ok:
        // Encode RW (01=write, 11=rw) and LEN (00=1, 01=2, 11=4, 10=8)
        mov rax, qword [rsp + 128]
        mov r8d, 1              // RW = 0b01 (write)
        cmp eax, kapi.BP_HW_WATCH
        je .aw_rw_ok
        mov r8d, 3              // RW = 0b11 (read/write for awatch & rwatch)
    .aw_rw_ok:
        mov rcx, qword [rsp + 136]
        xor r9d, r9d            // LEN = 0b00 (1 byte)
        cmp rcx, 1
        je .aw_len_ok
        mov r9d, 1              // LEN = 0b01 (2 bytes)
        cmp rcx, 2
        je .aw_len_ok
        mov r9d, 3              // LEN = 0b11 (4 bytes)
        cmp rcx, 4
        je .aw_len_ok
        mov r9d, 2              // LEN = 0b10 (8 bytes)
    .aw_len_ok:
        shl r9d, 2
        or r8d, r9d             // 4-bit (LEN<<2)|RW

        // Update dr_addrs[slot] and dr7_shadow
        mov qword [rbx + kapi.TargetCtx.dr_addrs + r15 * 8], r12
        mov r13, qword [rbx + kapi.TargetCtx.dr7_shadow]
        mov qword [rsp + 144], r13 // save old_dr7
        or r13, pt.DR7_BASELINE
        mov ecx, r15d
        shl ecx, 2
        add ecx, 16
        mov r9d, 0xf
        shl r9, cl
        not r9
        and r13, r9
        mov r9d, r8d
        shl r9, cl
        or r13, r9
        // Set L_n bit at 2*slot
        mov ecx, r15d
        shl ecx, 1
        mov r9d, 1
        shl r9, cl
        or r13, r9
        mov qword [rbx + kapi.TargetCtx.dr7_shadow], r13

        mov rdi, rbx
        call sync_drs_all
        test rax, rax
        jns .aw_dr_synced
        mov rcx, qword [rsp + 144]
        mov qword [rbx + kapi.TargetCtx.dr7_shadow], rcx
        mov qword [rbx + kapi.TargetCtx.dr_addrs + r15 * 8], 0
        jmp .aw_err_sys

    .aw_dr_synced:
        // Record effect in ledger
        mov rdi, qword [rbx + kapi.TargetCtx.ledger]
        mov esi, kapi.EFFECT_WATCH_SET
        mov rdx, r12
        mov rcx, qword [rsp + 144]
        mov r8, r13
        call eff.record

    .aw_dr_pop:
        mov eax, dword [rbx + kapi.TargetCtx.next_bp_id]
        inc dword [rbx + kapi.TargetCtx.next_bp_id]
        mov dword [r14 + kapi.BpEntry.id], eax
        mov ecx, dword [rsp + 128]
        mov dword [r14 + kapi.BpEntry.kind], ecx
        mov qword [r14 + kapi.BpEntry.addr], r12
        mov byte [r14 + kapi.BpEntry.orig_byte], 0
        mov byte [r14 + kapi.BpEntry.hw_slot], r15b
        mov byte [r14 + kapi.BpEntry.enabled], 1
        mov byte [r14 + kapi.BpEntry.cond_kind], kapi.COND_NONE
        mov dword [r14 + kapi.BpEntry.hits], 0
        mov rcx, qword [rsp + 136]
        mov qword [r14 + kapi.BpEntry.watch_len], rcx
        mov dword [r14 + kapi.BpEntry.perf_fd], -1
        mov qword [r14 + kapi.BpEntry.cond_imm], 0
        mov byte [r14 + kapi.BpEntry.one_shot], 0
        mov byte [r14 + kapi.BpEntry.owner_type], kapi.OWNER_WATCH
        mov byte [r14 + kapi.BpEntry.is_tracepoint], 0
        mov byte [r14 + kapi.BpEntry.log_fmt], 0
        mov dword [r14 + kapi.BpEntry.stop_after_n], 0
        mov word [r14 + kapi.BpEntry.action_len], 0
        mov qword [r14 + kapi.BpEntry.watch_prev], 0
        mov byte [r14 + kapi.BpEntry.action_buf], 0
        mov byte [r14 + kapi.BpEntry.out_path], 0
        mov rdi, rbx
        mov rsi, r14
        call _watch_read_value
        mov qword [r14 + kapi.BpEntry.watch_prev], rax
        mov eax, dword [r14 + kapi.BpEntry.id]
        xor edx, edx            // err_code = 0 (OK)
        jmp .aw_out

    .aw_perf_range:
        // AMD Zen bpext range watchpoint via perf_event_open(sigtrap=1) across all live threads
        cmp dword [rbx + kapi.TargetCtx.amd_bpext], 0
        je .aw_err_bpext

        // Populate BpEntry first so open_perf_for_tid can read its fields
        mov eax, dword [rbx + kapi.TargetCtx.next_bp_id]
        mov dword [r14 + kapi.BpEntry.id], eax
        mov dword [r14 + kapi.BpEntry.kind], kapi.BP_PERF_RANGE
        mov qword [r14 + kapi.BpEntry.addr], r12
        mov cl, byte [rsp + 128]        // store original BP_HW_WATCH/RWATCH/AWATCH kind in orig_byte
        mov byte [r14 + kapi.BpEntry.orig_byte], cl
        mov byte [r14 + kapi.BpEntry.hw_slot], 0xff
        mov byte [r14 + kapi.BpEntry.enabled], 1
        mov byte [r14 + kapi.BpEntry.cond_kind], kapi.COND_NONE
        mov dword [r14 + kapi.BpEntry.hits], 0
        mov rcx, qword [rsp + 136]
        mov qword [r14 + kapi.BpEntry.watch_len], rcx
        mov dword [r14 + kapi.BpEntry.perf_fd], -1
        mov qword [r14 + kapi.BpEntry.cond_imm], 0
        mov byte [r14 + kapi.BpEntry.one_shot], 0
        mov byte [r14 + kapi.BpEntry.owner_type], kapi.OWNER_WATCH
        mov byte [r14 + kapi.BpEntry.is_tracepoint], 0
        mov byte [r14 + kapi.BpEntry.log_fmt], 0
        mov dword [r14 + kapi.BpEntry.stop_after_n], 0
        mov word [r14 + kapi.BpEntry.action_len], 0
        mov qword [r14 + kapi.BpEntry.watch_prev], 0
        mov byte [r14 + kapi.BpEntry.action_buf], 0
        mov byte [r14 + kapi.BpEntry.out_path], 0
        mov rdi, rbx
        mov rsi, r14
        call _watch_read_value
        mov qword [r14 + kapi.BpEntry.watch_prev], rax

        // Open perf fd on all live threads (or ctx.pid if no threads table)
        mov r13, qword [rbx + kapi.TargetCtx.threads]
        test r13, r13
        jz .aw_perf_single
        xor r15d, r15d
        mov dword [rsp + 144], 0        // opened count
    .aw_perf_tlp:
        cmp r15d, dword [rbx + kapi.TargetCtx.thread_slots]
        jae .aw_perf_tdone
        imul rax, r15, kapi.ThreadEntry.SIZE
        cmp dword [r13 + rax + kapi.ThreadEntry.state], kapi.THREAD_FREE
        je .aw_perf_tnx
        cmp dword [r13 + rax + kapi.ThreadEntry.state], kapi.THREAD_NEW
        jae .aw_perf_tnx
        mov edx, dword [r13 + rax + kapi.ThreadEntry.tid]
        mov rdi, rbx
        mov rsi, r14
        call open_perf_for_tid
        test rax, rax
        js .aw_perf_rollback
        mov dword [r14 + kapi.BpEntry.perf_fd], eax
        inc dword [rsp + 144]
    .aw_perf_tnx:
        inc r15d
        jmp .aw_perf_tlp
    .aw_perf_tdone:
        cmp dword [rsp + 144], 0
        ja .aw_perf_ok
    .aw_perf_single:
        mov rdi, rbx
        mov rsi, r14
        mov edx, dword [rbx + kapi.TargetCtx.pid]
        call open_perf_for_tid
        test rax, rax
        js .aw_perf_rollback
        mov dword [r14 + kapi.BpEntry.perf_fd], eax
    .aw_perf_ok:
        inc dword [rbx + kapi.TargetCtx.next_bp_id]
        // Record effect in ledger
        mov rdi, qword [rbx + kapi.TargetCtx.ledger]
        mov esi, kapi.EFFECT_WATCH_SET
        mov rdx, r12
        xor ecx, ecx
        mov r8, qword [rsp + 136]
        call eff.record
        mov eax, dword [r14 + kapi.BpEntry.id]
        xor edx, edx
        jmp .aw_out

    .aw_perf_rollback:
        mov r15, rax                    // preserve neg errno
        mov rdi, rbx
        mov esi, dword [r14 + kapi.BpEntry.id]
        call close_perf_for_bp
        mov dword [r14 + kapi.BpEntry.kind], kapi.BP_FREE
        mov dword [r14 + kapi.BpEntry.id], 0
        mov rax, r15

    .aw_perf_fail:
        cmp rax, -28            // -ENOSPC -> no free HW slots
        je .aw_err_slots
        jmp .aw_err_sys
    .aw_err_len:
        xor eax, eax
        mov edx, 1
        jmp .aw_out
    .aw_err_align:
        xor eax, eax
        mov edx, 2
        jmp .aw_out
    .aw_err_slots:
        xor eax, eax
        mov edx, 3
        jmp .aw_out
    .aw_err_bpext:
        xor eax, eax
        mov edx, 4
        jmp .aw_out
    .aw_err_sys:
        xor eax, eax
        mov edx, 5
    .aw_out:
        add rsp, 160
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // restore_byte(tid, entry): 1 restored, 0 no longer owned, -1 I/O failure.
    // Check the actual image, including inherited copies in fork children.
    restore_byte:
        push rbx
        push r12
        mov rbx, rsi
        mov r12d, edi
        xor eax, eax
        cmp byte [rbx + kapi.BpEntry.enabled], 0
        je .out
        mov rsi, qword [rbx + kapi.BpEntry.addr]
        call tmem.peek_byte
        test rdx, rdx
        jz .fail
        cmp al, 0xcc
        jne .changed
        mov edi, r12d
        mov rsi, qword [rbx + kapi.BpEntry.addr]
        movzx edx, byte [rbx + kapi.BpEntry.orig_byte]
        call tmem.poke_byte
        test rdx, rdx
        jz .fail
        mov eax, 1
        jmp .out
    .fail:
        mov rax, -1
        jmp .out
    .changed:
        xor eax, eax
    .out:
        pop r12
        pop rbx
        ret

        // delete_bp(ctx=rdi, bp_id=rsi) -> rax=ok(1/0)
    delete_bp:
        push rbx
        push r12
        push r13
        mov rbx, rdi            // ctx
        call find_by_id
        test rax, rax
        jz .fail
        mov r12, rax            // entry
        mov eax, dword [r12 + kapi.BpEntry.kind]
        cmp eax, kapi.BP_SW
        je .del_sw
        cmp eax, kapi.BP_PERF_RANGE
        je .del_perf
        cmp eax, kapi.BP_HW_EXEC
        jb .fail
        cmp eax, kapi.BP_HW_AWATCH
        jbe .del_hw
        jmp .fail

    .del_sw:
        mov edi, dword [rbx + kapi.TargetCtx.pid]
        mov rsi, r12
        call restore_byte
        test rax, rax
        js .fail
        jz .clear_entry
        // Record restore in effect ledger
        mov rdi, qword [rbx + kapi.TargetCtx.ledger]
        mov esi, kapi.EFFECT_SW_BP_RESTORE
        mov rdx, qword [r12 + kapi.BpEntry.addr]
        mov ecx, 0xcc
        movzx r8d, byte [r12 + kapi.BpEntry.orig_byte]
        call eff.record
        // If we were stopped at this SW BP, clear stopped_sw_bp
        mov eax, dword [r12 + kapi.BpEntry.id]
        cmp dword [rbx + kapi.TargetCtx.stopped_sw_bp], eax
        jne .clear_entry
        mov dword [rbx + kapi.TargetCtx.stopped_sw_bp], 0
        jmp .clear_entry

    .del_perf:
        mov rdi, rbx
        mov esi, dword [r12 + kapi.BpEntry.id]
        call close_perf_for_bp
        mov dword [r12 + kapi.BpEntry.perf_fd], -1
    .del_perf_eff:
        mov rdi, qword [rbx + kapi.TargetCtx.ledger]
        mov esi, kapi.EFFECT_WATCH_CLEAR
        mov rdx, qword [r12 + kapi.BpEntry.addr]
        mov rcx, qword [r12 + kapi.BpEntry.watch_len]
        xor r8d, r8d
        call eff.record
        mov eax, dword [r12 + kapi.BpEntry.id]
        cmp dword [rbx + kapi.TargetCtx.stopped_hw_bp], eax
        jne .clear_entry
        mov dword [rbx + kapi.TargetCtx.stopped_hw_bp], 0
        jmp .clear_entry

    .del_hw:
        movzx r13d, byte [r12 + kapi.BpEntry.hw_slot]
        // Disabled breakpoints release their slot and store 0xff.
        cmp r13d, kapi.MAX_HW_SLOTS
        jae .clear_entry
        // Clear L_n bit in dr7_shadow and zero dr_addrs[slot]
        mov r8, qword [rbx + kapi.TargetCtx.dr7_shadow]
        push r8                 // old_dr7
        mov r9, r8
        mov ecx, r13d
        shl ecx, 1
        mov r10d, 1
        shl r10, cl
        not r10
        and r9, r10
        mov qword [rbx + kapi.TargetCtx.dr7_shadow], r9
        mov qword [rbx + kapi.TargetCtx.dr_addrs + r13 * 8], 0
        // Sync across all live threads
        mov rdi, rbx
        call sync_drs_all
        pop rcx                 // old_dr7
        test rax, rax
        js .fail
        // Record in effect ledger
        mov esi, kapi.EFFECT_HW_BP_CLEAR
        cmp dword [r12 + kapi.BpEntry.kind], kapi.BP_HW_EXEC
        je .del_hw_eff
        mov esi, kapi.EFFECT_WATCH_CLEAR
    .del_hw_eff:
        mov rdi, qword [rbx + kapi.TargetCtx.ledger]
        mov rdx, qword [r12 + kapi.BpEntry.addr]
        mov r8, qword [rbx + kapi.TargetCtx.dr7_shadow]
        call eff.record
        // Clear stopped_hw_bp if matching
        mov eax, dword [r12 + kapi.BpEntry.id]
        cmp dword [rbx + kapi.TargetCtx.stopped_hw_bp], eax
        jne .clear_entry
        mov dword [rbx + kapi.TargetCtx.stopped_hw_bp], 0

    .clear_entry:
        mov dword [r12 + kapi.BpEntry.kind], kapi.BP_FREE
        mov dword [r12 + kapi.BpEntry.id], 0
        mov eax, 1
        pop r13
        pop r12
        pop rbx
        ret
    .fail:
        xor eax, eax
        pop r13
        pop r12
        pop rbx
        ret

        // invalidate_all(ctx=rdi) -> clears all BP entries after exec WITHOUT patching new image
    invalidate_all:
        push rbx
        push r12
        push r13
        mov rbx, rdi
        xor r12d, r12d
    .inv_lp:
        cmp r12d, kapi.MAX_BREAKPOINTS
        jae .inv_drs
        mov r13, qword [rbx + kapi.TargetCtx.bp_table]
        imul rdx, r12, kapi.BpEntry.SIZE
        add r13, rdx
        cmp dword [r13 + kapi.BpEntry.kind], kapi.BP_PERF_RANGE
        jne .inv_clr
        mov rdi, rbx
        mov esi, dword [r13 + kapi.BpEntry.id]
        call close_perf_for_bp
    .inv_clr:
        mov dword [r13 + kapi.BpEntry.kind], kapi.BP_FREE
        mov dword [r13 + kapi.BpEntry.id], 0
        mov dword [r13 + kapi.BpEntry.perf_fd], -1
        inc r12d
        jmp .inv_lp
    .inv_drs:
        mov qword [rbx + kapi.TargetCtx.dr7_shadow], pt.DR7_BASELINE
        mov qword [rbx + kapi.TargetCtx.dr_addrs + 0], 0
        mov qword [rbx + kapi.TargetCtx.dr_addrs + 8], 0
        mov qword [rbx + kapi.TargetCtx.dr_addrs + 16], 0
        mov qword [rbx + kapi.TargetCtx.dr_addrs + 24], 0
        mov dword [rbx + kapi.TargetCtx.stopped_sw_bp], 0
        mov dword [rbx + kapi.TargetCtx.stopped_hw_bp], 0
        pop r13
        pop r12
        pop rbx
        ret

        // Attempt every owned breakpoint, even if a mapping disappeared.
    restore_all:
        push rbx
        push r12
        push r13
        push r14
        mov r14d, 1
        mov rbx, rdi
        xor r12d, r12d
    .lp:
        cmp r12d, kapi.MAX_BREAKPOINTS
        jae .done
        mov r13, qword [rbx + kapi.TargetCtx.bp_table]
        imul rdx, r12, kapi.BpEntry.SIZE
        add r13, rdx
        cmp dword [r13 + kapi.BpEntry.kind], kapi.BP_FREE
        je .next
        mov rdi, rbx
        mov esi, dword [r13 + kapi.BpEntry.id]
        call delete_bp
        and r14d, eax
    .next:
        inc r12d
        jmp .lp
    .done:
        mov eax, r14d
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

        // temp_disable_sw(ctx=rdi, entry=rsi) -> rax=ok
    temp_disable_sw:
        push rbx
        mov rbx, rsi
        mov edi, dword [rdi + kapi.TargetCtx.pid]
        mov rsi, qword [rbx + kapi.BpEntry.addr]
        movzx edx, byte [rbx + kapi.BpEntry.orig_byte]
        call tmem.poke_byte
        test rdx, rdx
        jz .unchanged
        mov byte [rbx + kapi.BpEntry.enabled], 0
    .unchanged:
        mov rax, rdx
        pop rbx
        ret

        // temp_reenable_sw(ctx=rdi, entry=rsi) -> rax=ok
    temp_reenable_sw:
        push rbx
        mov rbx, rsi
        mov edi, dword [rdi + kapi.TargetCtx.pid]
        mov rsi, qword [rbx + kapi.BpEntry.addr]
        mov edx, 0xcc
        call tmem.poke_byte
        test rdx, rdx
        jz .unchanged
        mov byte [rbx + kapi.BpEntry.enabled], 1
    .unchanged:
        mov rax, rdx
        pop rbx
        ret

        // temp_disable_hw(ctx=rdi, entry=rsi) -> rax=ok
    temp_disable_hw:
        push rbx
        mov rbx, rdi
        movzx ecx, byte [rsi + kapi.BpEntry.hw_slot]
        shl ecx, 1
        mov r8d, 1
        shl r8, cl
        not r8
        mov rcx, qword [rbx + kapi.TargetCtx.dr7_shadow]
        and rcx, r8
        mov edi, pt.PTRACE_POKEUSER
        mov esi, dword [rbx + kapi.TargetCtx.pid]
        mov edx, pt.USER_DR7_OFF
        call psys.ptrace
        mov eax, 1
        pop rbx
        ret

        // temp_reenable_hw(ctx=rdi, entry=rsi) -> rax=ok
    temp_reenable_hw:
        push rbx
        mov rbx, rdi
        mov rcx, qword [rbx + kapi.TargetCtx.dr7_shadow]
        mov edi, pt.PTRACE_POKEUSER
        mov esi, dword [rbx + kapi.TargetCtx.pid]
        mov edx, pt.USER_DR7_OFF
        call psys.ptrace
        mov eax, 1
        pop rbx
        ret

        // _watch_read_value(ctx=rdi, entry=rsi) -> rax=current watched scalar
    _watch_read_value:
        push rbx
        push r12
        push r13
        sub rsp, 32
        mov rbx, rdi
        mov r12, rsi
        mov r13, qword [r12 + kapi.BpEntry.watch_len]
        cmp dword [r12 + kapi.BpEntry.kind], kapi.BP_PERF_RANGE
        jne .len_ok
        mov r13d, 8
    .len_ok:
        test r13, r13
        jnz .len_nz
        mov r13d, 1
    .len_nz:
        cmp r13, 8
        jbe .len_cap
        mov r13d, 8
    .len_cap:
        mov edi, dword [rbx + kapi.TargetCtx.pid]
        mov rsi, qword [r12 + kapi.BpEntry.addr]
        mov rdx, rsp
        mov rcx, r13
        call tmem.read_mem
        cmp rax, r13
        jb .zero
        xor eax, eax
        xor r8d, r8d
    .lp:
        cmp r8, r13
        jae .out
        movzx r9d, byte [rsp + r8]
        mov ecx, r8d
        shl ecx, 3
        shl r9, cl
        or rax, r9
        inc r8
        jmp .lp
    .zero:
        xor eax, eax
    .out:
        add rsp, 32
        pop r13
        pop r12
        pop rbx
        ret

        // count_hw_used(ctx=rdi) -> rax=number of DR0-DR3 slots active
    count_hw_used:
        xor eax, eax
        xor ecx, ecx
    .lp:
        cmp ecx, kapi.MAX_HW_SLOTS
        jae .done
        cmp qword [rdi + kapi.TargetCtx.dr_addrs + rcx * 8], 0
        je .nx
        inc eax
    .nx:
        inc ecx
        jmp .lp
    .done:
        ret

        // set_bp_enabled(ctx=rdi, bp_id=rsi, enable=rdx) -> rax (1 ok, 0 not found, -1 io, -2 no slot)
    set_bp_enabled:
        frame save rbx, r12, r13, r14, r15, locals(tmp: u8[48]), align 16
            mov rbx, rdi
            mov r12, rsi
            mov r13d, edx
            call find_by_id
            test rax, rax
            jz .not_found
            cmp byte [rax + kapi.BpEntry.owner_type], kapi.OWNER_ALLOCATION
            je .not_found
            mov r14, rax
            movzx eax, byte [r14 + kapi.BpEntry.enabled]
            test r13d, r13d
            jz .disable
            // enable
            test eax, eax
            jnz .ok1
            mov eax, dword [r14 + kapi.BpEntry.kind]
            cmp eax, kapi.BP_SW
            je .en_sw
            cmp eax, kapi.BP_PERF_RANGE
            je .en_perf
            cmp eax, kapi.BP_HW_EXEC
            jb .err_io
            cmp eax, kapi.BP_HW_AWATCH
            ja .err_io
            // direct DR slot
            xor r15d, r15d
        .en_slot_lp:
            cmp r15d, kapi.MAX_HW_SLOTS
            jae .err_slots
            mov rdi, rbx
            mov rsi, r15
            call find_hw_by_slot
            test rax, rax
            jz .en_slot_ok
            inc r15d
            jmp .en_slot_lp
        .en_slot_ok:
            mov rax, qword [r14 + kapi.BpEntry.addr]
            mov qword [rbx + kapi.TargetCtx.dr_addrs + r15 * 8], rax
            mov r8, qword [rbx + kapi.TargetCtx.dr7_shadow]
            mov qword [rsp + 0], r8
            mov r9, r8
            mov r10d, pt.DR7_BASELINE
            or r9, r10
            mov ecx, r15d
            shl ecx, 2
            add ecx, 16
            mov r10d, 0xf
            shl r10, cl
            not r10
            and r9, r10
            xor r11d, r11d
            mov eax, dword [r14 + kapi.BpEntry.kind]
            cmp eax, kapi.BP_HW_WATCH
            jne .en_chk_exec
            mov r11d, 1
            jmp .en_len_calc
        .en_chk_exec:
            cmp eax, kapi.BP_HW_EXEC
            je .en_len_done
            mov r11d, 3
        .en_len_calc:
            mov rax, qword [r14 + kapi.BpEntry.watch_len]
            xor edx, edx
            cmp rax, 1
            je .en_l_ok
            mov edx, 1
            cmp rax, 2
            je .en_l_ok
            mov edx, 3
            cmp rax, 4
            je .en_l_ok
            mov edx, 2
        .en_l_ok:
            shl edx, 2
            or r11d, edx
        .en_len_done:
            mov r10, r11
            shl r10, cl
            or r9, r10
            mov ecx, r15d
            shl ecx, 1
            mov r10d, 1
            shl r10, cl
            or r9, r10
            mov qword [rbx + kapi.TargetCtx.dr7_shadow], r9
            mov qword [rsp + 8], r15
            mov rdi, rbx
            call sync_drs_all
            test rax, rax
            js .en_rollback
            mov r15, qword [rsp + 8]
            mov byte [r14 + kapi.BpEntry.hw_slot], r15b
            mov byte [r14 + kapi.BpEntry.enabled], 1
            jmp .ok1
        .en_rollback:
            mov rcx, qword [rsp + 0]
            mov qword [rbx + kapi.TargetCtx.dr7_shadow], rcx
            mov r15, qword [rsp + 8]
            mov qword [rbx + kapi.TargetCtx.dr_addrs + r15 * 8], 0
            jmp .err_io
        .en_sw:
            mov edi, dword [rbx + kapi.TargetCtx.pid]
            mov rsi, qword [r14 + kapi.BpEntry.addr]
            mov edx, 0xcc
            call tmem.poke_byte
            test rdx, rdx
            jz .err_io
            mov byte [r14 + kapi.BpEntry.enabled], 1
            jmp .ok1
        .en_perf:
            mov r15, qword [rbx + kapi.TargetCtx.threads]
            test r15, r15
            jz .en_perf_single
            mov qword [rsp + 16], 0
        .en_perf_lp:
            mov rax, qword [rsp + 16]
            cmp eax, dword [rbx + kapi.TargetCtx.thread_slots]
            jae .en_perf_ok
            imul rcx, rax, kapi.ThreadEntry.SIZE
            cmp dword [r15 + rcx + kapi.ThreadEntry.state], kapi.THREAD_FREE
            je .en_perf_nx
            cmp dword [r15 + rcx + kapi.ThreadEntry.state], kapi.THREAD_NEW
            jae .en_perf_nx
            mov edx, dword [r15 + rcx + kapi.ThreadEntry.tid]
            mov rdi, rbx
            mov rsi, r14
            call open_perf_for_tid
            test rax, rax
            js .en_perf_fail
        .en_perf_nx:
            inc qword [rsp + 16]
            jmp .en_perf_lp
        .en_perf_single:
            mov rdi, rbx
            mov rsi, r14
            mov edx, dword [rbx + kapi.TargetCtx.pid]
            call open_perf_for_tid
            test rax, rax
            js .en_perf_fail
        .en_perf_ok:
            mov byte [r14 + kapi.BpEntry.enabled], 1
            jmp .ok1
        .en_perf_fail:
            mov rdi, rbx
            mov esi, dword [r14 + kapi.BpEntry.id]
            call close_perf_for_bp
            mov byte [r14 + kapi.BpEntry.enabled], 0
            jmp .err_io

        .disable:
            test eax, eax
            jz .ok1
            mov eax, dword [r14 + kapi.BpEntry.kind]
            cmp eax, kapi.BP_SW
            je .dis_sw
            cmp eax, kapi.BP_PERF_RANGE
            je .dis_perf
            cmp eax, kapi.BP_HW_EXEC
            jb .err_io
            cmp eax, kapi.BP_HW_AWATCH
            ja .err_io
            movzx r15d, byte [r14 + kapi.BpEntry.hw_slot]
            cmp r15d, kapi.MAX_HW_SLOTS
            jb .dis_slot_ok
            mov byte [r14 + kapi.BpEntry.enabled], 0
            mov byte [r14 + kapi.BpEntry.hw_slot], 0xff
            jmp .ok1
        .dis_slot_ok:
            mov r8, qword [rbx + kapi.TargetCtx.dr7_shadow]
            mov qword [rsp + 0], r8
            mov r9, r8
            mov ecx, r15d
            shl ecx, 1
            mov r10d, 1
            shl r10, cl
            not r10
            and r9, r10
            mov ecx, r15d
            shl ecx, 2
            add ecx, 16
            mov r10d, 0xf
            shl r10, cl
            not r10
            and r9, r10
            mov qword [rbx + kapi.TargetCtx.dr7_shadow], r9
            mov qword [rbx + kapi.TargetCtx.dr_addrs + r15 * 8], 0
            mov qword [rsp + 8], r15
            mov rdi, rbx
            call sync_drs_all
            test rax, rax
            js .dis_rollback
            mov r15, qword [rsp + 8]
            mov byte [r14 + kapi.BpEntry.enabled], 0
            mov byte [r14 + kapi.BpEntry.hw_slot], 0xff
            jmp .ok1
        .dis_rollback:
            mov rcx, qword [rsp + 0]
            mov qword [rbx + kapi.TargetCtx.dr7_shadow], rcx
            mov r15, qword [rsp + 8]
            mov rax, qword [r14 + kapi.BpEntry.addr]
            mov qword [rbx + kapi.TargetCtx.dr_addrs + r15 * 8], rax
            jmp .err_io
        .dis_sw:
            mov edi, dword [rbx + kapi.TargetCtx.pid]
            mov rsi, qword [r14 + kapi.BpEntry.addr]
            movzx edx, byte [r14 + kapi.BpEntry.orig_byte]
            call tmem.poke_byte
            test rdx, rdx
            jz .err_io
            mov byte [r14 + kapi.BpEntry.enabled], 0
            jmp .ok1
        .dis_perf:
            mov rdi, rbx
            mov esi, dword [r14 + kapi.BpEntry.id]
            call close_perf_for_bp
            mov byte [r14 + kapi.BpEntry.enabled], 0
        .ok1:
            mov eax, 1
            jmp .out
        .not_found:
            xor eax, eax
            jmp .out
        .err_slots:
            mov rax, -2
            jmp .out
        .err_io:
            mov rax, -1
        .out:
        end
        ret
end
end
