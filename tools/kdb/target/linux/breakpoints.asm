// tools/kdb/target/linux/breakpoints.asm — Software INT3 and Hardware DR0-DR3 breakpoints
// Dependencies: tools/kdb/api/types.asm, tools/kdb/core/effects.asm,
//               tools/kdb/target/linux/abi/ptrace_x64.asm, tools/kdb/platform/linux/sys.asm,
//               tools/kdb/target/linux/memory.asm, std/mem.asm
// Regions: text

import "../../api/types.asm" as kapi
import "../../core/effects.asm" as eff
import "abi/ptrace_x64.asm" as pt
import "../../platform/linux/sys.asm" as psys
import "memory.asm" as tmem
import "std/mem.asm" as mem

if_arch x86
    bits 64
end

if_arch x86_64
    contract init
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8, flags
        stack_max 24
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
        stack_max 80
        stack_net 0
    end
    contract delete_bp
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract restore_all
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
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
        mov rdi, rsi
        mov esi, kapi.MAX_BREAKPOINTS * kapi.BpEntry.SIZE
        call mem.zero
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
    find_hw_by_slot:
        mov r8, qword [rdi + kapi.TargetCtx.bp_table]
        xor ecx, ecx
    .lp:
        cmp ecx, kapi.MAX_BREAKPOINTS
        jae .none
        imul rdx, rcx, kapi.BpEntry.SIZE
        lea rax, [r8 + rdx]
        cmp dword [rax + kapi.BpEntry.kind], kapi.BP_HW_EXEC
        jne .next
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
        add dword [rbx + kapi.TargetCtx.next_bp_id], 1
        mov dword [r14 + kapi.BpEntry.id], eax
        mov dword [r14 + kapi.BpEntry.kind], kapi.BP_SW
        mov qword [r14 + kapi.BpEntry.addr], r12
        mov byte [r14 + kapi.BpEntry.orig_byte], r13b
        mov byte [r14 + kapi.BpEntry.hw_slot], 0
        mov byte [r14 + kapi.BpEntry.enabled], 1
        mov dword [r14 + kapi.BpEntry.hits], 0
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

    // add_hw(ctx=rdi, addr=rsi) -> (rax=bp_id, rdx=ok)
    // Allocates a free DR0-DR3 slot and programs DRn + DR7 via PTRACE_POKEUSER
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
        jae .fail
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
        // Write addr to DRn: PTRACE_POKEUSER(pid, USER_DR0_OFF + 8*slot, addr)
        mov edi, pt.PTRACE_POKEUSER
        mov esi, dword [rbx + kapi.TargetCtx.pid]
        lea rdx, [r15 * 8 + pt.USER_DR0_OFF]
        mov rcx, r12
        call psys.ptrace
        test rax, rax
        js .fail

        // Compute new DR7: keep baseline 0x400, set L_n = bit (2*slot), clear RW/LEN bits (16+4*slot..19+4*slot)
        mov r13, qword [rbx + kapi.TargetCtx.dr7_shadow]
        mov r8, r13             // old_dr7
        or r13, pt.DR7_BASELINE
        // Clear 4 bits at 16 + 4*slot (execute=00, len1=00)
        mov ecx, r15d
        shl ecx, 2
        add ecx, 16
        mov r9d, 0xf
        shl r9, cl
        not r9
        and r13, r9
        // Set L_n bit at 2*slot
        mov ecx, r15d
        shl ecx, 1
        mov r9d, 1
        shl r9, cl
        or r13, r9

        // Write DR7: PTRACE_POKEUSER(pid, USER_DR7_OFF, new_dr7)
        mov edi, pt.PTRACE_POKEUSER
        mov esi, dword [rbx + kapi.TargetCtx.pid]
        mov edx, pt.USER_DR7_OFF
        mov rcx, r13
        call psys.ptrace
        test rax, rax
        js .fail

        mov r8, qword [rbx + kapi.TargetCtx.dr7_shadow]
        mov qword [rbx + kapi.TargetCtx.dr7_shadow], r13

        // Record effect in ledger
        mov rdi, qword [rbx + kapi.TargetCtx.ledger]
        mov esi, kapi.EFFECT_HW_BP_SET
        mov rdx, r12
        mov rcx, r8
        mov r8, r13
        call eff.record

        // Populate BpEntry
        mov eax, dword [rbx + kapi.TargetCtx.next_bp_id]
        add dword [rbx + kapi.TargetCtx.next_bp_id], 1
        mov dword [r14 + kapi.BpEntry.id], eax
        mov dword [r14 + kapi.BpEntry.kind], kapi.BP_HW_EXEC
        mov qword [r14 + kapi.BpEntry.addr], r12
        mov byte [r14 + kapi.BpEntry.orig_byte], 0
        mov byte [r14 + kapi.BpEntry.hw_slot], r15b
        mov byte [r14 + kapi.BpEntry.enabled], 1
        mov dword [r14 + kapi.BpEntry.hits], 0
        mov edx, 1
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
        cmp eax, kapi.BP_HW_EXEC
        je .del_hw
        jmp .fail

    .del_sw:
        // Restore original byte in target
        mov edi, dword [rbx + kapi.TargetCtx.pid]
        mov rsi, qword [r12 + kapi.BpEntry.addr]
        movzx edx, byte [r12 + kapi.BpEntry.orig_byte]
        call tmem.poke_byte
        test rdx, rdx
        jz .fail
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

    .del_hw:
        movzx r13d, byte [r12 + kapi.BpEntry.hw_slot]
        // Clear L_n bit in dr7_shadow
        mov r8, qword [rbx + kapi.TargetCtx.dr7_shadow]
        mov r9, r8
        mov ecx, r13d
        shl ecx, 1
        mov r10d, 1
        shl r10, cl
        not r10
        and r9, r10
        mov qword [rbx + kapi.TargetCtx.dr7_shadow], r9
        // Write DR7
        mov edi, pt.PTRACE_POKEUSER
        mov esi, dword [rbx + kapi.TargetCtx.pid]
        mov edx, pt.USER_DR7_OFF
        mov rcx, r9
        call psys.ptrace
        // Zero DRn
        mov edi, pt.PTRACE_POKEUSER
        mov esi, dword [rbx + kapi.TargetCtx.pid]
        lea rdx, [r13 * 8 + pt.USER_DR0_OFF]
        xor ecx, ecx
        call psys.ptrace
        // Record in effect ledger
        mov rdi, qword [rbx + kapi.TargetCtx.ledger]
        mov esi, kapi.EFFECT_HW_BP_CLEAR
        mov rdx, qword [r12 + kapi.BpEntry.addr]
        mov rcx, r8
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

    // restore_all(ctx=rdi) -> restores all active SW/HW breakpoints
    restore_all:
        push rbx
        push r12
        push r13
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
    .next:
        inc r12d
        jmp .lp
    .done:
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
        mov byte [rbx + kapi.BpEntry.enabled], 0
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
        mov byte [rbx + kapi.BpEntry.enabled], 1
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
end
end
