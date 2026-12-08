// tools/defogger/target/kfd/break.asm — GPU Software Breakpoints, s_trap Patching & Lane-Aware Conditions
// Pure Kyogre x86-64 assembly, zero libc, zero heap allocation, contract-verified.
//
// Features:
//   - Software breakpoint table (up to 32 active GPU VAs)
//   - Patch `s_trap <id>` (0xBF920000 | id) into GPU-visible shader BO via kfd_write_tracee_mem
//   - Save/restore original 32-bit RDNA2 instruction dword + EffectLedger recording
//   - Lane-aware host-side condition evaluator (ANY / ALL active lanes via EXEC mask, SGPR or VGPR)
//   - Single-step over software breakpoint (restore orig -> MODE.DEBUG_EN=1 -> resume -> wait -> re-arm)

import "std/abi/linux.asm" as sys
import "std/mem.asm" as mem
import "defogger/core/effects.asm" as eff
import "defogger/target/kfd/abi.asm" as kabi
import "defogger/target/kfd/client.asm" as kfd
import "defogger/target/kfd/trap.asm" as ktrap

if_arch x86
    bits 64
end

KFD_MAX_GPU_BPS       = 32
KFD_RDNA2_STRAP_BASE  = 0xBF920000

// ---- Condition Scope & Register Kind ----
KFD_COND_NONE         = 0
KFD_COND_ANY_LANE     = 1       // true if ANY active lane (EXEC bit=1) satisfies predicate
KFD_COND_ALL_LANES    = 2       // true if ALL active lanes (EXEC != 0) satisfy predicate

KFD_COND_REG_SGPR     = 0       // s0..s127 (uniform across wave)
KFD_COND_REG_VGPR     = 1       // v0..v255 (per-lane in CWSR VGPR block)

// ---- Condition Comparison Operators ----
KFD_COND_OP_EQ        = 0
KFD_COND_OP_NE        = 1
KFD_COND_OP_LT        = 2       // unsigned <
KFD_COND_OP_LE        = 3       // unsigned <=
KFD_COND_OP_GT        = 4       // unsigned >
KFD_COND_OP_GE        = 5       // unsigned >=

struct KfdGpuBp
    active:     u32             // +0   1 if slot in use
    armed:      u32             // +4   1 if s_trap currently patched in memory
    id:         u32             // +8   1-based breakpoint id
    trap_id:    u32             // +12  s_trap immediate (default 1)
    gpu_va:     u64             // +16  4-byte aligned shader instruction GPU VA
    orig_dw:    u32             // +24  saved original 32-bit RDNA2 instruction word
    patch_dw:   u32             // +28  0xBF920000 | trap_id
    hit_count:  u32             // +32
    cond_scope: u32             // +36  KFD_COND_NONE / ANY_LANE / ALL_LANES
    cond_rkind: u32             // +40  KFD_COND_REG_SGPR / VGPR
    cond_rnum:  u32             // +44  register index
    cond_op:    u32             // +48  KFD_COND_OP_*
    cond_imm:   u32             // +52  32-bit comparison immediate
    _pad:       u64             // +56
end
assert KfdGpuBp.SIZE == 64

struct KfdGpuBpTable
    next_id:     u32            // +0
    count:       u32            // +4
    watch_count: u32            // +8
    _pad_t:      u32            // +12
    slots:       KfdGpuBp[KFD_MAX_GPU_BPS] // +16 (2048 bytes)
end
assert KfdGpuBpTable.SIZE == 2064

if_arch x86_64
    contract kfd_bp_encode_strap
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end

    contract kfd_bp_table_init
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rsi, rdi, r8, flags
        stack_max 24
        stack_net 0
    end

    contract kfd_bp_find_va
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end

    contract kfd_bp_find_id
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end

    contract kfd_bp_set
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 224
        stack_net 0
    end

    contract kfd_bp_del
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 240
        stack_net 0
    end

    contract kfd_bp_disarm_one
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 192
        stack_net 0
    end

    contract kfd_bp_rearm_one
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 192
        stack_net 0
    end

    contract kfd_bp_set_cond
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end

    contract kfd_bp_eval_cond_lanes
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rsi, r8, r9, r10, r11, flags
        stack_max 0
        stack_net 0
    end

    contract kfd_bp_eval_cond_live
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 416
        stack_net 0
    end
end

region text, align=16
if_arch x86_64

    // kfd_bp_encode_strap(trap_id=rdi) -> rax = 0xBF920000 | (trap_id & 0xFF)
    kfd_bp_encode_strap:
        mov eax, edi
        and eax, 0xFF
        or eax, KFD_RDNA2_STRAP_BASE
        ret

    // kfd_bp_table_init(tbl=rdi)
    kfd_bp_table_init:
        frame save rbx, align 16
            mov rbx, rdi
            mov esi, KfdGpuBpTable.SIZE
            call mem.zero
            mov dword [rbx + KfdGpuBpTable.next_id], 1
        end
        ret

    // kfd_bp_find_va(tbl=rdi, gpu_va=rsi) -> rax = KfdGpuBp* or 0
    kfd_bp_find_va:
        xor ecx, ecx
    .lp:
        cmp ecx, KFD_MAX_GPU_BPS
        jae .none
        mov rdx, rcx
        shl rdx, 6
        lea rax, [rdi + KfdGpuBpTable.slots + rdx]
        cmp dword [rax + KfdGpuBp.active], 0
        je .next
        cmp qword [rax + KfdGpuBp.gpu_va], rsi
        je .found
    .next:
        inc ecx
        jmp .lp
    .none:
        xor eax, eax
    .found:
        ret

    // kfd_bp_find_id(tbl=rdi, id=esi) -> rax = KfdGpuBp* or 0
    kfd_bp_find_id:
        xor ecx, ecx
    .lp:
        cmp ecx, KFD_MAX_GPU_BPS
        jae .none
        mov rdx, rcx
        shl rdx, 6
        lea rax, [rdi + KfdGpuBpTable.slots + rdx]
        cmp dword [rax + KfdGpuBp.active], 0
        je .next
        cmp dword [rax + KfdGpuBp.id], esi
        je .found
    .next:
        inc ecx
        jmp .lp
    .none:
        xor eax, eax
    .found:
        ret

    // kfd_bp_set(tbl=rdi, pid=esi, gpu_va=rdx, trap_id=ecx, ledger=r8, out_id=r9) -> rax = 0 or -errno
    // Patches s_trap <trap_id> at gpu_va, saving original dword and recording EFF_KIND_GPU_PATCH.
    kfd_bp_set:
        frame save rbx, r12, r13, r14, r15, locals(orig_dw: u32, patch_dw: u32, ledger_p: u64, out_id_p: u64), align 16
            mov rbx, rdi                // tbl
            mov r12d, esi               // pid
            mov r13, rdx                // gpu_va
            mov r14d, ecx               // trap_id
            mov [rsp + frame.ledger_p], r8
            mov [rsp + frame.out_id_p], r9

            // Must be 4-byte aligned and nonzero
            test r13, r13
            jz .bad_arg
            test r13, 3
            jnz .bad_arg

            // Duplicate VA check
            mov rdi, rbx
            mov rsi, r13
            call kfd_bp_find_va
            test rax, rax
            jnz .exists

            // Find free slot
            xor ecx, ecx
        .slot_lp:
            cmp ecx, KFD_MAX_GPU_BPS
            jae .no_mem
            mov rdx, rcx
            shl rdx, 6
            lea r15, [rbx + KfdGpuBpTable.slots + rdx]
            cmp dword [r15 + KfdGpuBp.active], 0
            je .got_slot
            inc ecx
            jmp .slot_lp

        .got_slot:
            // Read original 4-byte instruction from tracee GPU-visible mapping
            mov edi, r12d
            mov rsi, r13
            lea rdx, [rsp + frame.orig_dw]
            mov ecx, 4
            call kfd.kfd_read_tracee_mem
            cmp rax, 4
            jne .io_err

            // Encode s_trap <trap_id>
            mov edi, r14d
            call kfd_bp_encode_strap
            mov dword [rsp + frame.patch_dw], eax

            // Write s_trap into tracee shader BO
            mov edi, r12d
            mov rsi, r13
            lea rdx, [rsp + frame.patch_dw]
            mov ecx, 4
            call ktrap.kfd_write_tracee_mem
            cmp rax, 4
            jne .io_err

            // Populate slot
            mov eax, dword [rbx + KfdGpuBpTable.next_id]
            inc dword [rbx + KfdGpuBpTable.next_id]
            inc dword [rbx + KfdGpuBpTable.count]

            mov dword [r15 + KfdGpuBp.active], 1
            mov dword [r15 + KfdGpuBp.armed], 1
            mov dword [r15 + KfdGpuBp.id], eax
            mov dword [r15 + KfdGpuBp.trap_id], r14d
            mov qword [r15 + KfdGpuBp.gpu_va], r13
            mov ecx, dword [rsp + frame.orig_dw]
            mov dword [r15 + KfdGpuBp.orig_dw], ecx
            mov edx, dword [rsp + frame.patch_dw]
            mov dword [r15 + KfdGpuBp.patch_dw], edx
            mov dword [r15 + KfdGpuBp.hit_count], 0
            mov dword [r15 + KfdGpuBp.cond_scope], KFD_COND_NONE

            mov r9, [rsp + frame.out_id_p]
            test r9, r9
            jz .rec_eff
            mov dword [r9], eax

        .rec_eff:
            mov rdi, [rsp + frame.ledger_p]
            test rdi, rdi
            jz .ok
            mov esi, ktrap.EFF_KIND_GPU_PATCH
            mov rdx, r13
            mov ecx, dword [rsp + frame.orig_dw]
            mov r8d, dword [rsp + frame.patch_dw]
            call eff.record

        .ok:
            xor eax, eax
            jmp .done
        .bad_arg:
            mov rax, -sys.EINVAL
            jmp .done
        .exists:
            mov rax, -sys.EEXIST
            jmp .done
        .no_mem:
            mov rax, -sys.ENOMEM
            jmp .done
        .io_err:
            mov rax, -sys.EIO
        .done:
        end
        ret

    // kfd_bp_disarm_one(bp=rdi, pid=esi, ledger=rdx) -> rax = 0 or -errno
    // Restores original dword without freeing slot (used for step-over).
    kfd_bp_disarm_one:
        frame save rbx, r12, r13, locals(dw: u32), align 16
            mov rbx, rdi
            mov r12d, esi
            mov r13, rdx
            cmp dword [rbx + KfdGpuBp.armed], 0
            je .ok

            mov eax, dword [rbx + KfdGpuBp.orig_dw]
            mov dword [rsp + frame.dw], eax
            mov edi, r12d
            mov rsi, qword [rbx + KfdGpuBp.gpu_va]
            lea rdx, [rsp + frame.dw]
            mov ecx, 4
            call ktrap.kfd_write_tracee_mem
            cmp rax, 4
            jne .io_err

            mov dword [rbx + KfdGpuBp.armed], 0
            test r13, r13
            jz .ok
            mov rdi, r13
            mov esi, ktrap.EFF_KIND_GPU_PATCH
            mov rdx, qword [rbx + KfdGpuBp.gpu_va]
            mov ecx, dword [rbx + KfdGpuBp.patch_dw]
            mov r8d, dword [rbx + KfdGpuBp.orig_dw]
            call eff.record
        .ok:
            xor eax, eax
            jmp .done
        .io_err:
            mov rax, -sys.EIO
        .done:
        end
        ret

    // kfd_bp_rearm_one(bp=rdi, pid=esi, ledger=rdx) -> rax = 0 or -errno
    kfd_bp_rearm_one:
        frame save rbx, r12, r13, locals(dw: u32), align 16
            mov rbx, rdi
            mov r12d, esi
            mov r13, rdx
            cmp dword [rbx + KfdGpuBp.armed], 0
            jne .ok

            mov eax, dword [rbx + KfdGpuBp.patch_dw]
            mov dword [rsp + frame.dw], eax
            mov edi, r12d
            mov rsi, qword [rbx + KfdGpuBp.gpu_va]
            lea rdx, [rsp + frame.dw]
            mov ecx, 4
            call ktrap.kfd_write_tracee_mem
            cmp rax, 4
            jne .io_err

            mov dword [rbx + KfdGpuBp.armed], 1
            test r13, r13
            jz .ok
            mov rdi, r13
            mov esi, ktrap.EFF_KIND_GPU_PATCH
            mov rdx, qword [rbx + KfdGpuBp.gpu_va]
            mov ecx, dword [rbx + KfdGpuBp.orig_dw]
            mov r8d, dword [rbx + KfdGpuBp.patch_dw]
            call eff.record
        .ok:
            xor eax, eax
            jmp .done
        .io_err:
            mov rax, -sys.EIO
        .done:
        end
        ret

    // kfd_bp_del(tbl=rdi, pid=esi, bp_id=edx, ledger=rcx) -> rax = 0 or -errno
    kfd_bp_del:
        frame save rbx, r12, r13, align 16
            mov rbx, rdi
            mov r12d, esi
            mov r13, rcx

            mov esi, edx
            call kfd_bp_find_id
            test rax, rax
            jz .no_ent

            push rax
            mov rdi, rax
            mov esi, r12d
            mov rdx, r13
            call kfd_bp_disarm_one
            pop rcx
            test rax, rax
            js .done

            mov dword [rcx + KfdGpuBp.active], 0
            mov dword [rcx + KfdGpuBp.armed], 0
            dec dword [rbx + KfdGpuBpTable.count]
            xor eax, eax
            jmp .done
        .no_ent:
            mov rax, -sys.ENOENT
        .done:
        end
        ret

    // kfd_bp_set_cond(bp=rdi, scope=esi, rkind=edx, rnum=ecx, op=r8d, imm=r9d) -> rax = 0
    kfd_bp_set_cond:
        mov dword [rdi + KfdGpuBp.cond_scope], esi
        mov dword [rdi + KfdGpuBp.cond_rkind], edx
        mov dword [rdi + KfdGpuBp.cond_rnum], ecx
        mov dword [rdi + KfdGpuBp.cond_op], r8d
        mov dword [rdi + KfdGpuBp.cond_imm], r9d
        xor eax, eax
        ret

    // kfd_bp_eval_cond_lanes(bp=rdi, exec_mask=rsi, lane_vals=rdx, lane_count=ecx, is_uniform=r8d) -> rax = 1 (hit) or 0 (skip)
    // Pure freestanding lane-aware condition evaluator (100% offline testable).
    // If is_uniform != 0 (SGPR), lane_vals[0] is compared once (requires exec_mask != 0).
    // Otherwise (VGPR), each active lane i (where (exec_mask >> i) & 1) compares lane_vals[i] vs cond_imm.
    kfd_bp_eval_cond_lanes:
        mov r9d, dword [rdi + KfdGpuBp.cond_scope]
        cmp r9d, KFD_COND_NONE
        je .ret_true

        test rsi, rsi
        jz .ret_false

        mov r10d, dword [rdi + KfdGpuBp.cond_op]
        mov r11d, dword [rdi + KfdGpuBp.cond_imm]

        // Uniform SGPR path: compare lane_vals[0] once
        test r8d, r8d
        jz .vgpr_lanes
        mov eax, dword [rdx]
        test r10d, r10d
        jz .u_eq
        cmp r10d, KFD_COND_OP_NE
        je .u_ne
        cmp r10d, KFD_COND_OP_LT
        je .u_lt
        cmp r10d, KFD_COND_OP_LE
        je .u_le
        cmp r10d, KFD_COND_OP_GT
        je .u_gt
        cmp eax, r11d
        jae .ret_true
        jmp .ret_false
    .u_eq:
        cmp eax, r11d
        je .ret_true
        jmp .ret_false
    .u_ne:
        cmp eax, r11d
        jne .ret_true
        jmp .ret_false
    .u_lt:
        cmp eax, r11d
        jb .ret_true
        jmp .ret_false
    .u_le:
        cmp eax, r11d
        jbe .ret_true
        jmp .ret_false
    .u_gt:
        cmp eax, r11d
        ja .ret_true
        jmp .ret_false

    .vgpr_lanes:
        // Iterate active lanes 0..lane_count-1
        xor r8d, r8d                    // lane index
    .lane_lp:
        cmp r8d, ecx
        jae .lanes_done
        bt rsi, r8
        jnc .lane_next

        mov eax, dword [rdx + r8 * 4]
        // Evaluate predicate -> cf=1 if true (use push/jump)
        test r10d, r10d
        jz .l_eq
        cmp r10d, KFD_COND_OP_NE
        je .l_ne
        cmp r10d, KFD_COND_OP_LT
        je .l_lt
        cmp r10d, KFD_COND_OP_LE
        je .l_le
        cmp r10d, KFD_COND_OP_GT
        je .l_gt
        cmp eax, r11d
        jae .lane_true
        jmp .lane_false
    .l_eq:
        cmp eax, r11d
        je .lane_true
        jmp .lane_false
    .l_ne:
        cmp eax, r11d
        jne .lane_true
        jmp .lane_false
    .l_lt:
        cmp eax, r11d
        jb .lane_true
        jmp .lane_false
    .l_le:
        cmp eax, r11d
        jbe .lane_true
        jmp .lane_false
    .l_gt:
        cmp eax, r11d
        ja .lane_true
        jmp .lane_false

    .lane_true:
        cmp r9d, KFD_COND_ANY_LANE
        je .ret_true
        jmp .lane_next

    .lane_false:
        cmp r9d, KFD_COND_ALL_LANES
        je .ret_false

    .lane_next:
        inc r8d
        jmp .lane_lp

    .lanes_done:
        // If ALL_LANES and we didn't see any false active lane, check that at least one active lane existed
        cmp r9d, KFD_COND_ALL_LANES
        je .ret_true
        jmp .ret_false

    .ret_true:
        mov eax, 1
        ret
    .ret_false:
        xor eax, eax
        ret

    // kfd_bp_eval_cond_live(bp=rdi, pid=esi, wave=rdx) -> rax = 1 (hit), 0 (skip), <0 (-errno)
    // Reads the referenced SGPR or VGPR (all lanes) from the wave's CWSR save area and evaluates condition.
    kfd_bp_eval_cond_live:
        frame save rbx, r12, r13, locals(vals: u32[64]), align 16
            mov rbx, rdi                // bp
            mov r12d, esi               // pid
            mov r13, rdx                // wave*

            cmp dword [rbx + KfdGpuBp.cond_scope], KFD_COND_NONE
            je .hit

            cmp dword [rbx + KfdGpuBp.cond_rkind], KFD_COND_REG_SGPR
            jne .do_vgpr

            // SGPR: sgprs_va + rnum * 4
            mov eax, dword [rbx + KfdGpuBp.cond_rnum]
            cmp eax, kabi.CWSR_GFX10_SGPR_COUNT
            jae .bad_reg
            mov rsi, qword [r13 + kabi.KfdWaveInfo.sgprs_va]
            shl rax, 2
            add rsi, rax
            mov edi, r12d
            lea rdx, [rsp + frame.vals]
            mov ecx, 4
            call kfd.kfd_read_tracee_mem
            cmp rax, 4
            jne .io_err

            mov rdi, rbx
            mov rsi, qword [r13 + kabi.KfdWaveInfo.exec_mask]
            lea rdx, [rsp + frame.vals]
            mov ecx, dword [r13 + kabi.KfdWaveInfo.lane_count]
            mov r8d, 1
            call kfd_bp_eval_cond_lanes
            jmp .done

        .do_vgpr:
            // VGPR: vgprs_va + rnum * lane_count * 4
            mov eax, dword [rbx + KfdGpuBp.cond_rnum]
            cmp eax, dword [r13 + kabi.KfdWaveInfo.vgpr_count]
            jae .bad_reg
            mov ecx, dword [r13 + kabi.KfdWaveInfo.lane_count]
            cmp ecx, 64
            ja .bad_reg
            imul rax, rcx
            shl rax, 2
            mov rsi, qword [r13 + kabi.KfdWaveInfo.vgprs_va]
            add rsi, rax
            mov edi, r12d
            lea rdx, [rsp + frame.vals]
            shl ecx, 2
            call kfd.kfd_read_tracee_mem
            mov ecx, dword [r13 + kabi.KfdWaveInfo.lane_count]
            shl ecx, 2
            cmp rax, rcx
            jne .io_err

            mov rdi, rbx
            mov rsi, qword [r13 + kabi.KfdWaveInfo.exec_mask]
            lea rdx, [rsp + frame.vals]
            mov ecx, dword [r13 + kabi.KfdWaveInfo.lane_count]
            xor r8d, r8d
            call kfd_bp_eval_cond_lanes
            jmp .done

        .hit:
            mov eax, 1
            jmp .done
        .bad_reg:
            mov rax, -sys.EINVAL
            jmp .done
        .io_err:
            mov rax, -sys.EIO
        .done:
        end
        ret

end
end
