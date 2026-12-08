// tools/defogger/target/kfd/trap.asm — GFX10.3 Trap Classification, Wave State Control & Watchpoints
// Pure Kyogre x86-64 assembly, zero libc, zero heap allocation, contract-verified.
//
// Sources:
//   - Linux 7.2.15 include/uapi/linux/kfd_ioctl.h (SET_NODE_ADDRESS_WATCH, WAVE_LAUNCH_OVERRIDE)
//   - Linux 7.2.15 drivers/gpu/drm/amd/amdkfd/cwsr_trap_handler_gfx10.asm
//   - ROCm/rocm-systems projects/rocdbgapi/src/architecture.cpp (amdgcn_architecture_t::wave_set_state)

import "std/abi/linux.asm" as sys
import "std/mem.asm" as mem
import "defogger/api/types.asm" as kapi
import "defogger/core/effects.asm" as eff
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/platform/linux/sys.asm" as psys
import "defogger/target/kfd/abi.asm" as kabi
import "defogger/target/kfd/sys.asm" as ksys
import "defogger/target/kfd/client.asm" as kfd

if_arch x86
    bits 64
end

// ---- GFX10.3 HWREG / TTMP6 Bit Masks ----
SQ_WAVE_STATUS_HALT_MASK        = 1 << 13
SQ_WAVE_STATUS_SKIP_EXP_MASK    = 1 << 18
SQ_WAVE_MODE_DEBUG_EN_MASK      = 1 << 11
SQ_WAVE_MODE_EXCP_EN_WATCH_MASK = 1 << 19
SQ_WAVE_MODE_EXCP_EN_SHIFT      = 12

SQ_WAVE_TRAPSTS_MATH_MASK       = 0x7F
SQ_WAVE_TRAPSTS_ADDR_WATCH0     = 1 << 7
SQ_WAVE_TRAPSTS_MEM_VIOL        = 1 << 8
SQ_WAVE_TRAPSTS_SAVECTX         = 1 << 10
SQ_WAVE_TRAPSTS_ILLEGAL_INST    = 1 << 11
SQ_WAVE_TRAPSTS_ADDR_WATCH1     = 1 << 12
SQ_WAVE_TRAPSTS_ADDR_WATCH2     = 1 << 13
SQ_WAVE_TRAPSTS_ADDR_WATCH3     = 1 << 14
SQ_WAVE_TRAPSTS_ADDR_WATCH_ALL  = SQ_WAVE_TRAPSTS_ADDR_WATCH0 | SQ_WAVE_TRAPSTS_ADDR_WATCH1 | SQ_WAVE_TRAPSTS_ADDR_WATCH2 | SQ_WAVE_TRAPSTS_ADDR_WATCH3
SQ_WAVE_TRAPSTS_XNACK_ERROR     = 1 << 28
SQ_WAVE_TRAPSTS_CLEAR_ON_RESUME = SQ_WAVE_TRAPSTS_MATH_MASK | SQ_WAVE_TRAPSTS_ADDR_WATCH_ALL | SQ_WAVE_TRAPSTS_MEM_VIOL | SQ_WAVE_TRAPSTS_ILLEGAL_INST | SQ_WAVE_TRAPSTS_XNACK_ERROR

TTMP6_SAVED_TRAP_ID_SHIFT       = 25
TTMP6_SAVED_TRAP_ID_MASK        = 0x0F << 25
TTMP6_SAVED_HALT_MASK           = 1 << 29
TTMP6_WAVE_STOPPED_MASK         = 1 << 30
CWSR_HWREG_TTMP6_OFF            = kabi.CWSR_TTMP_BASE + 24  // 0x58

// ---- Wave Launch Override Masks (kfd_ioctl.h) ----
KFD_DBG_TRAP_MASK_DBG_ADDRESS_WATCH    = 128
KFD_DBG_TRAP_MASK_DBG_MEMORY_VIOLATION = 256

// ---- Address Watch Modes (kfd_ioctl.h) ----
KFD_WATCH_MODE_READ    = 0
KFD_WATCH_MODE_NONREAD = 1
KFD_WATCH_MODE_ATOMIC  = 2
KFD_WATCH_MODE_ALL     = 3

// ---- Wave Control States ----
KFD_WAVE_STATE_STOP          = 0
KFD_WAVE_STATE_RUN           = 1
KFD_WAVE_STATE_SINGLE_STEP   = 2
KFD_WAVE_STATE_MASK          = 0xFF
KFD_WAVE_STATE_FLAG_WATCH_EN = 0x100    // OR MODE.EXCP_EN.ADDR_WATCH (bit 19) on resume

// ---- Stop Reason Bitmask (KfdWaveStopInfo.reason) ----
KFD_STOP_NONE          = 0
KFD_STOP_BREAKPOINT    = 1 << 0
KFD_STOP_SINGLE_STEP   = 1 << 1
KFD_STOP_WATCHPOINT    = 1 << 2
KFD_STOP_MEM_VIOL      = 1 << 3
KFD_STOP_ILLEGAL_INST  = 1 << 4
KFD_STOP_MATH_ERR      = 1 << 5
KFD_STOP_ABORT         = 1 << 6
KFD_STOP_USER_TRAP     = 1 << 7
KFD_STOP_HALTED        = 1 << 8

// ---- Effect Ledger Kinds for GPU Debugging ----
EFF_KIND_GPU_PATCH     = 10     // s_trap insert / restore in GPU-visible shader BO
EFF_KIND_GPU_HWREG     = 11     // CWSR HWREG/TTMP6/PC mutation for step/continue
EFF_KIND_GPU_WATCH     = 12     // hardware address watchpoint set / clear

// ---- Kernel Hazard Constants (Linux 7.2.x gfx1032 SUSPEND_QUEUES oops) ----
GFX1032_KFD_TARGET     = 100301
GFX1032_PCI_DEVICE_ID  = 0x73DF

// ---- Classified Wave Stop Info (40 bytes) ----
struct KfdWaveStopInfo
    reason:       u32           // +0  KFD_STOP_* bitmask
    trap_id:      u32           // +4  ttmp6[28:25]
    effective_pc: u64           // +8  adjusted PC (pc-4 on s_trap 1 breakpoint)
    status:       u32           // +16
    trapsts:      u32           // +20
    mode:         u32           // +24
    ttmp6:        u32           // +28
    watch_mask:   u32           // +32 bits 0..3 for addr_watch0..3
    _pad:         u32           // +36
end
assert KfdWaveStopInfo.SIZE == 40

if_arch x86_64
    contract kfd_trap_check_hazard
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 272
        stack_net 0
    end

    contract kfd_write_tracee_mem
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 144
        stack_net 0
    end

    contract kfd_trap_classify_wave
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8, r9, r10, flags
        stack_max 0
        stack_net 0
    end

    contract kfd_trap_set_wave_state
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 352
        stack_net 0
    end

    contract kfd_trap_set_watch
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 160
        stack_net 0
    end

    contract kfd_trap_clear_watch
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end

    contract kfd_trap_wait_event
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 176
        stack_net 0
    end

    contract kfd_trap_enable_all_exceptions
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
end

region text, align=16
if_arch x86_64

    // kfd_trap_check_hazard(sess=rdi, dbg_op=rsi) -> rax = 0 (safe) or -EPERM (hazard blocked)
    // Delegates to official tools/defogger/target/kfd/hazard.asm via kfd_check_suspend_hazard.
    kfd_trap_check_hazard:
        cmp esi, kabi.KFD_IOC_DBG_TRAP_SUSPEND_QUEUES
        jne .safe
        frame align 16
            mov esi, kfd.KFD_ALL_QUEUES
            call kfd.kfd_check_suspend_hazard
            test rax, rax
            jz .hz_safe
            mov rax, -sys.EPERM
            jmp .hz_done
        .hz_safe:
            xor eax, eax
        .hz_done:
        end
        ret
    .safe:
        xor eax, eax
        ret

    // kfd_write_tracee_mem(pid=rdi, dst_va=rsi, src_buf=rdx, len=rcx) -> rax = bytes written or -errno
    // Uses PTRACE_PEEKDATA + PTRACE_POKEDATA on 8-byte aligned words (works on GEM/KFD mappings).
    kfd_write_tracee_mem:
        frame save rbx, r12, r13, r14, r15, locals(word_buf: u64, written: u64), align 16
            mov r12d, edi               // pid
            mov r13, rsi                // dst_va
            mov r14, rdx                // src_buf
            mov r15, rcx                // len
            mov qword [rsp + frame.written], 0

            test r15, r15
            jz .done

        .lp:
            mov rax, qword [rsp + frame.written]
            cmp rax, r15
            jae .done

            lea rbx, [r13 + rax]        // cur_va
            mov rcx, rbx
            and rbx, -8                 // aligned_va
            and rcx, 7                  // off in word (0..7)
            mov r8d, 8
            sub r8, rcx                 // avail in word
            mov r9, r15
            sub r9, rax                 // remaining
            cmp r8, r9
            jbe .chunk_ok
            mov r8, r9
        .chunk_ok:
            // If partial word (off != 0 || chunk < 8), PEEKDATA first
            mov qword [rsp + frame.word_buf], 0
            test rcx, rcx
            jnz .do_peek
            cmp r8, 8
            je .do_copy
        .do_peek:
            push rcx
            push r8
            mov edi, pt.PTRACE_PEEKDATA
            mov esi, r12d
            mov rdx, rbx
            lea rcx, [rsp + 16 + frame.word_buf]
            call psys.ptrace
            pop r8
            pop rcx
            test rax, rax
            js .fail

        .do_copy:
            // Copy r8 bytes from src_buf[written..] into word_buf[rcx..]
            mov rax, qword [rsp + frame.written]
            xor r10d, r10d
        .cp_b:
            cmp r10, r8
            jae .do_poke
            mov r11b, byte [r14 + rax]
            mov byte [rsp + frame.word_buf + rcx], r11b
            inc rax
            inc rcx
            inc r10
            jmp .cp_b

        .do_poke:
            push r8
            mov edi, pt.PTRACE_POKEDATA
            mov esi, r12d
            mov rdx, rbx
            mov rcx, qword [rsp + 8 + frame.word_buf]
            call psys.ptrace
            pop r8
            test rax, rax
            js .fail

            add qword [rsp + frame.written], r8
            jmp .lp

        .done:
            mov rax, qword [rsp + frame.written]
        .fail:
            // rax already holds -errno
        .ret:
        end
        ret

    // kfd_trap_classify_wave(wave=rdi, ttmp6=esi, out_info=rdx) -> rax = stop_reason bitmask
    // Pure freestanding classifier (100% offline testable).
    kfd_trap_classify_wave:
        xor eax, eax
        mov dword [rdx + KfdWaveStopInfo.reason], 0
        mov dword [rdx + KfdWaveStopInfo.trap_id], 0
        mov qword [rdx + KfdWaveStopInfo.effective_pc], 0
        mov dword [rdx + KfdWaveStopInfo.watch_mask], 0
        mov dword [rdx + KfdWaveStopInfo._pad], 0

        mov r8d, dword [rdi + kabi.KfdWaveInfo.status]
        mov dword [rdx + KfdWaveStopInfo.status], r8d
        mov r9d, dword [rdi + kabi.KfdWaveInfo.trapsts]
        mov dword [rdx + KfdWaveStopInfo.trapsts], r9d
        mov ecx, dword [rdi + kabi.KfdWaveInfo.mode]
        mov dword [rdx + KfdWaveStopInfo.mode], ecx
        mov dword [rdx + KfdWaveStopInfo.ttmp6], esi

        mov r10, qword [rdi + kabi.KfdWaveInfo.pc]
        mov qword [rdx + KfdWaveStopInfo.effective_pc], r10

        // Extract saved trap_id = ttmp6[28:25]
        mov ecx, esi
        shr ecx, TTMP6_SAVED_TRAP_ID_SHIFT
        and ecx, 0x0F
        mov dword [rdx + KfdWaveStopInfo.trap_id], ecx

        // 1. Software trap IDs
        cmp ecx, 1
        jne .chk_abort
        or eax, KFD_STOP_BREAKPOINT
        // 2nd-level trap handler advanced PC by +4 for s_trap 1; rewind effective_pc by 4
        cmp r10, 4
        jb .chk_abort
        sub r10, 4
        mov qword [rdx + KfdWaveStopInfo.effective_pc], r10
        jmp .chk_mem
    .chk_abort:
        cmp ecx, 2
        jne .chk_user_trap
        or eax, KFD_STOP_ABORT
        jmp .chk_mem
    .chk_user_trap:
        cmp ecx, 3
        jb .chk_mem
        or eax, KFD_STOP_USER_TRAP

    .chk_mem:
        // 2. Memory violation (TRAPSTS.MEM_VIOL or XNACK_ERROR)
        test r9d, SQ_WAVE_TRAPSTS_MEM_VIOL | SQ_WAVE_TRAPSTS_XNACK_ERROR
        jz .chk_ill
        or eax, KFD_STOP_MEM_VIOL

    .chk_ill:
        // 3. Illegal instruction
        test r9d, SQ_WAVE_TRAPSTS_ILLEGAL_INST
        jz .chk_watch
        or eax, KFD_STOP_ILLEGAL_INST

    .chk_watch:
        // 4. Address watchpoints (ADDR_WATCH0=b7, ADDR_WATCH1..3=b12..14)
        xor ecx, ecx
        test r9d, SQ_WAVE_TRAPSTS_ADDR_WATCH0
        jz .w1
        or ecx, 1
    .w1:
        test r9d, SQ_WAVE_TRAPSTS_ADDR_WATCH1
        jz .w2
        or ecx, 2
    .w2:
        test r9d, SQ_WAVE_TRAPSTS_ADDR_WATCH2
        jz .w3
        or ecx, 4
    .w3:
        test r9d, SQ_WAVE_TRAPSTS_ADDR_WATCH3
        jz .w_done
        or ecx, 8
    .w_done:
        mov dword [rdx + KfdWaveStopInfo.watch_mask], ecx
        test ecx, ecx
        jz .chk_math
        or eax, KFD_STOP_WATCHPOINT

    .chk_math:
        // 5. Maskable math exceptions: (TRAPSTS[6:0] << 12) & MODE
        mov ecx, r9d
        and ecx, SQ_WAVE_TRAPSTS_MATH_MASK
        shl ecx, SQ_WAVE_MODE_EXCP_EN_SHIFT
        and ecx, dword [rdi + kabi.KfdWaveInfo.mode]
        jz .chk_step
        or eax, KFD_STOP_MATH_ERR

    .chk_step:
        // 6. Single-step: MODE.DEBUG_EN=1 and (ttmp6.wave_stopped=1 or status.halt=1)
        test dword [rdi + kabi.KfdWaveInfo.mode], SQ_WAVE_MODE_DEBUG_EN_MASK
        jz .chk_halted
        test esi, TTMP6_WAVE_STOPPED_MASK
        jnz .is_step
        test r8d, SQ_WAVE_STATUS_HALT_MASK
        jz .chk_halted
    .is_step:
        or eax, KFD_STOP_SINGLE_STEP

    .chk_halted:
        // 7. Generic halted state if no more specific reason
        test eax, eax
        jnz .store
        test esi, TTMP6_WAVE_STOPPED_MASK
        jnz .is_halt
        test r8d, SQ_WAVE_STATUS_HALT_MASK
        jz .store
    .is_halt:
        or eax, KFD_STOP_HALTED

    .store:
        mov dword [rdx + KfdWaveStopInfo.reason], eax
        ret

    // kfd_trap_set_wave_state(pid=rdi, wave=rsi, state=rdx, new_pc=rcx, set_pc=r8, ledger=r9) -> rax = 0 or -errno
    // Mutates CWSR HWREG block (STATUS, TRAPSTS, MODE, TTMP6, and optionally PC_LO/PC_HI).
    kfd_trap_set_wave_state:
        frame save rbx, r12, r13, r14, r15, locals(hw: u8[128], orig_status: u32, orig_mode: u32, set_pc_f: u32, new_pc_v: u64, ledger_p: u64), align 16
            mov r12d, edi               // pid
            mov r13, rsi                // wave*
            mov r14d, edx               // state (STOP/RUN/SINGLE_STEP)
            mov [rsp + frame.new_pc_v], rcx
            mov dword [rsp + frame.set_pc_f], r8d
            mov [rsp + frame.ledger_p], r9

            mov rbx, qword [r13 + kabi.KfdWaveInfo.hwregs_va]
            test rbx, rbx
            jz .bad_arg

            // Read 128-byte HWREG+TTMP block from tracee CWSR save area
            mov edi, r12d
            mov rsi, rbx
            lea rdx, [rsp + frame.hw]
            mov ecx, kabi.CWSR_GFX10_HWREG_BYTES
            call kfd.kfd_read_tracee_mem
            cmp rax, kabi.CWSR_GFX10_HWREG_BYTES
            jne .read_fail

            mov eax, dword [rsp + frame.hw + kabi.CWSR_HWREG_STATUS]
            mov dword [rsp + frame.orig_status], eax
            mov ecx, dword [rsp + frame.hw + kabi.CWSR_HWREG_MODE]
            mov dword [rsp + frame.orig_mode], ecx
            mov r15d, dword [rsp + frame.hw + CWSR_HWREG_TTMP6_OFF]

            mov edx, r14d
            and edx, KFD_WAVE_STATE_MASK
            test edx, edx
            jz .do_stop
            cmp edx, KFD_WAVE_STATE_RUN
            je .do_run
            cmp edx, KFD_WAVE_STATE_SINGLE_STEP
            je .do_step
            jmp .bad_arg

        .do_stop:
            and r15d, ~(TTMP6_WAVE_STOPPED_MASK | TTMP6_SAVED_HALT_MASK)
            test eax, SQ_WAVE_STATUS_HALT_MASK
            jz .stop_noh
            or r15d, TTMP6_SAVED_HALT_MASK
        .stop_noh:
            or r15d, TTMP6_WAVE_STOPPED_MASK
            or eax, SQ_WAVE_STATUS_HALT_MASK | SQ_WAVE_STATUS_SKIP_EXP_MASK
            jmp .apply_pc

        .do_run:
            and eax, ~(SQ_WAVE_STATUS_HALT_MASK | SQ_WAVE_STATUS_SKIP_EXP_MASK)
            test r15d, TTMP6_SAVED_HALT_MASK
            jz .run_noh
            or eax, SQ_WAVE_STATUS_HALT_MASK
        .run_noh:
            and r15d, ~(TTMP6_WAVE_STOPPED_MASK | TTMP6_SAVED_HALT_MASK | TTMP6_SAVED_TRAP_ID_MASK)
            and ecx, ~SQ_WAVE_MODE_DEBUG_EN_MASK
            test r14d, KFD_WAVE_STATE_FLAG_WATCH_EN
            jz .run_nowatch
            or ecx, SQ_WAVE_MODE_EXCP_EN_WATCH_MASK
        .run_nowatch:
            and dword [rsp + frame.hw + kabi.CWSR_HWREG_TRAPSTS], ~SQ_WAVE_TRAPSTS_CLEAR_ON_RESUME
            jmp .apply_pc

        .do_step:
            and eax, ~(SQ_WAVE_STATUS_HALT_MASK | SQ_WAVE_STATUS_SKIP_EXP_MASK)
            test r15d, TTMP6_SAVED_HALT_MASK
            jz .step_noh
            or eax, SQ_WAVE_STATUS_HALT_MASK
        .step_noh:
            and r15d, ~(TTMP6_WAVE_STOPPED_MASK | TTMP6_SAVED_HALT_MASK | TTMP6_SAVED_TRAP_ID_MASK)
            or ecx, SQ_WAVE_MODE_DEBUG_EN_MASK
            test r14d, KFD_WAVE_STATE_FLAG_WATCH_EN
            jz .step_nowatch
            or ecx, SQ_WAVE_MODE_EXCP_EN_WATCH_MASK
        .step_nowatch:
            and dword [rsp + frame.hw + kabi.CWSR_HWREG_TRAPSTS], ~SQ_WAVE_TRAPSTS_CLEAR_ON_RESUME

        .apply_pc:
            mov dword [rsp + frame.hw + kabi.CWSR_HWREG_STATUS], eax
            mov dword [rsp + frame.hw + kabi.CWSR_HWREG_MODE], ecx
            mov dword [rsp + frame.hw + CWSR_HWREG_TTMP6_OFF], r15d

            cmp dword [rsp + frame.set_pc_f], 0
            je .write_back
            mov rdx, qword [rsp + frame.new_pc_v]
            mov dword [rsp + frame.hw + kabi.CWSR_HWREG_PC_LO], edx
            shr rdx, 32
            and edx, 0xFFFF
            // Preserve upper bits of PC_HI (e.g. bit 31 FIRST_WAVE_MASK)
            mov esi, dword [rsp + frame.hw + kabi.CWSR_HWREG_PC_HI]
            and esi, 0xFFFF0000
            or esi, edx
            mov dword [rsp + frame.hw + kabi.CWSR_HWREG_PC_HI], esi

        .write_back:
            // Write STATUS..MODE (16 bytes at +0x14), PC_LO..PC_HI (8 bytes at +0x04), and TTMP6 (4 bytes at +0x58)
            mov edi, r12d
            lea rsi, [rbx + kabi.CWSR_HWREG_STATUS]
            lea rdx, [rsp + frame.hw + kabi.CWSR_HWREG_STATUS]
            mov ecx, 16
            call kfd_write_tracee_mem
            test rax, rax
            js .ret

            mov edi, r12d
            lea rsi, [rbx + CWSR_HWREG_TTMP6_OFF]
            lea rdx, [rsp + frame.hw + CWSR_HWREG_TTMP6_OFF]
            mov ecx, 4
            call kfd_write_tracee_mem
            test rax, rax
            js .ret

            cmp dword [rsp + frame.set_pc_f], 0
            je .update_cache
            mov edi, r12d
            lea rsi, [rbx + kabi.CWSR_HWREG_PC_LO]
            lea rdx, [rsp + frame.hw + kabi.CWSR_HWREG_PC_LO]
            mov ecx, 8
            call kfd_write_tracee_mem
            test rax, rax
            js .ret
            mov rax, qword [rsp + frame.new_pc_v]
            mov qword [r13 + kabi.KfdWaveInfo.pc], rax

        .update_cache:
            mov eax, dword [rsp + frame.hw + kabi.CWSR_HWREG_STATUS]
            mov dword [r13 + kabi.KfdWaveInfo.status], eax
            mov eax, dword [rsp + frame.hw + kabi.CWSR_HWREG_TRAPSTS]
            mov dword [r13 + kabi.KfdWaveInfo.trapsts], eax
            mov eax, dword [rsp + frame.hw + kabi.CWSR_HWREG_MODE]
            mov dword [r13 + kabi.KfdWaveInfo.mode], eax

            // Record effect ledger entry if ledger != NULL
            mov rdi, qword [rsp + frame.ledger_p]
            test rdi, rdi
            jz .ok
            mov esi, EFF_KIND_GPU_HWREG
            mov rdx, rbx
            mov ecx, dword [rsp + frame.orig_mode]
            shl rcx, 32
            mov eax, dword [rsp + frame.orig_status]
            or rcx, rax
            mov r8d, dword [rsp + frame.hw + kabi.CWSR_HWREG_MODE]
            shl r8, 32
            mov eax, dword [rsp + frame.hw + kabi.CWSR_HWREG_STATUS]
            or r8, rax
            call eff.record
        .ok:
            xor eax, eax
            jmp .ret
        .read_fail:
            mov rax, -sys.EIO
            jmp .ret
        .bad_arg:
            mov rax, -sys.EINVAL
        .ret:
        end
        ret

    // kfd_trap_set_watch(sess=rdi, gpu_id=esi, addr=rdx, mask=ecx, mode=r8d, out_id=r9) -> rax = 0 or -errno
    // Installs hardware address watchpoint via DBG_TRAP SET_NODE_ADDRESS_WATCH and enables
    // MODE.EXCP_EN.ADDR_WATCH via SET_WAVE_LAUNCH_OVERRIDE(OR, DBG_ADDRESS_WATCH).
    kfd_trap_set_watch:
        frame save rbx, r12, r13, locals(trap: kabi.KfdDbgTrapArgs), align 16
            mov rbx, rdi
            mov r12, r9
            cmp dword [rbx + kfd.KfdSession.attached], 0
            je .not_att

            // Pack struct kfd_ioctl_dbg_trap_set_node_address_watch_args into trap union:
            //   u0    (+8)  = address (u64)
            //   u1.lo (+16) = mode (u32), u1.hi (+20) = mask (u32)
            //   u2_lo (+24) = gpu_id (u32), u2_hi (+28) = id (OUT u32)
            mov eax, dword [rbx + kfd.KfdSession.pid]
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.pid], eax
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.op], kabi.KFD_IOC_DBG_TRAP_SET_NODE_ADDRESS_WATCH
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u0], rdx
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1], r8d
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1 + 4], ecx
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_lo], esi
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_hi], 0

            mov rdi, qword [rbx + kfd.KfdSession.ops]
            mov esi, dword [rbx + kfd.KfdSession.kfd_fd]
            mov edx, kabi.AMDKFD_IOC_DBG_TRAP
            lea rcx, [rsp + frame.trap]
            call ksys.kfd_vtable_ioctl
            test rax, rax
            js .err

            mov r13d, dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_hi]
            test r12, r12
            jz .set_ovr
            mov dword [r12], r13d

        .set_ovr:
            // Enable MODE.EXCP_EN.ADDR_WATCH for launched waves
            mov rdi, rbx
            xor esi, esi
            mov edx, KFD_DBG_TRAP_MASK_DBG_ADDRESS_WATCH
            mov ecx, KFD_DBG_TRAP_MASK_DBG_ADDRESS_WATCH
            xor r8d, r8d
            xor r9d, r9d
            call kfd.kfd_set_wave_launch_override
            test rax, rax
            js .err
            xor eax, eax
            jmp .done

        .not_att:
            mov rax, -sys.EINVAL
        .err:
            mov dword [rbx + kfd.KfdSession.last_errno], eax
        .done:
        end
        ret

    // kfd_trap_clear_watch(sess=rdi, gpu_id=esi, watch_id=edx) -> rax = 0 or -errno
    kfd_trap_clear_watch:
        frame save rbx, locals(trap: kabi.KfdDbgTrapArgs), align 16
            mov rbx, rdi
            cmp dword [rbx + kfd.KfdSession.attached], 0
            je .not_att

            mov eax, dword [rbx + kfd.KfdSession.pid]
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.pid], eax
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.op], kabi.KFD_IOC_DBG_TRAP_CLEAR_NODE_ADDRESS_WATCH
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u0], esi
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u0 + 4], edx
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1], 0
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_lo], 0

            mov rdi, qword [rbx + kfd.KfdSession.ops]
            mov esi, dword [rbx + kfd.KfdSession.kfd_fd]
            mov edx, kabi.AMDKFD_IOC_DBG_TRAP
            lea rcx, [rsp + frame.trap]
            call ksys.kfd_vtable_ioctl
            test rax, rax
            js .err
            xor eax, eax
            jmp .done
        .not_att:
            mov rax, -sys.EINVAL
        .err:
            mov dword [rbx + kfd.KfdSession.last_errno], eax
        .done:
        end
        ret

    // kfd_trap_wait_event(sess=rdi, timeout_ms=esi, out_mask=rdx, out_gpu_id=rcx, out_qid=r8) -> rax = 1 (got event), 0 (timeout), <0 (-errno)
    // Polls notification pipe with bounded timeout, drains pipe bytes, and calls QUERY_DEBUG_EVENT.
    kfd_trap_wait_event:
        frame save rbx, r12, r13, r14, r15, locals(t0: u64, deadline: u64, rem_ms: i32), align 16
            mov rbx, rdi
            mov r12d, esi
            mov r13, rdx
            mov r14, rcx
            mov r15, r8

            cmp dword [rbx + kfd.KfdSession.attached], 0
            je .not_att

            // First try nonblocking QUERY_DEBUG_EVENT in case an event is already queued
            mov rdi, rbx
            mov rsi, -1
            mov rdx, r13
            mov rcx, r14
            mov r8, r15
            call kfd.kfd_query_debug_event
            test rax, rax
            jz .got_evt
            cmp rax, -sys.EAGAIN
            jne .done

            // Compute deadline = now + timeout_ms * 1_000_000
            call ksys.kfd_clock_monotonic_ns
            mov [rsp + frame.t0], rax
            movsxd rcx, r12d
            imul rcx, rcx, 1000000
            add rax, rcx
            mov [rsp + frame.deadline], rax

        .poll_lp:
            call ksys.kfd_clock_monotonic_ns
            mov rcx, [rsp + frame.deadline]
            sub rcx, rax
            jle .timeout
            // rem_ms = max(1, rcx / 1_000_000)
            mov rax, rcx
            xor edx, edx
            mov r9d, 1000000
            div r9
            test rax, rax
            jnz .rem_ok
            mov eax, 1
        .rem_ok:
            cmp eax, 200
            jbe .rem_cap
            mov eax, 200
        .rem_cap:
            mov rdi, rbx
            mov esi, eax
            call kfd.kfd_poll_notify
            test rax, rax
            js .done

            mov rdi, rbx
            mov rsi, -1
            mov rdx, r13
            mov rcx, r14
            mov r8, r15
            call kfd.kfd_query_debug_event
            test rax, rax
            jz .got_evt
            cmp rax, -sys.EAGAIN
            je .poll_lp
            jmp .done

        .got_evt:
            mov eax, 1
            jmp .done
        .timeout:
            xor eax, eax
            jmp .done
        .not_att:
            mov rax, -sys.EINVAL
        .done:
        end
        ret

    // kfd_trap_enable_all_exceptions(sess=rdi) -> rax = 0 or -errno
    // Subscribes to full debug exception mask including APERTURE_VIOL, DEVICE_MEM_VIOL, MATH_ERROR.
    kfd_trap_enable_all_exceptions:
        frame save rbx, locals(trap: kabi.KfdDbgTrapArgs), align 16
            mov rbx, rdi
            cmp dword [rbx + kfd.KfdSession.attached], 0
            je .not_att

            mov eax, dword [rbx + kfd.KfdSession.pid]
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.pid], eax
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.op], kabi.KFD_IOC_DBG_TRAP_SET_EXCEPTIONS_ENABLED
            mov rax, kabi.KFD_EC_MASK_DEFAULT | kabi.KFD_EC_MASK_WAVE_MATH_ERROR | kabi.KFD_EC_MASK_WAVE_APERTURE_VIOL | kabi.KFD_EC_MASK_DEVICE_MEM_VIOL
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u0], rax
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1], 0
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_lo], 0

            mov rdi, qword [rbx + kfd.KfdSession.ops]
            mov esi, dword [rbx + kfd.KfdSession.kfd_fd]
            mov edx, kabi.AMDKFD_IOC_DBG_TRAP
            lea rcx, [rsp + frame.trap]
            call ksys.kfd_vtable_ioctl
            test rax, rax
            js .err
            xor eax, eax
            jmp .done
        .not_att:
            mov rax, -sys.EINVAL
        .err:
            mov dword [rbx + kfd.KfdSession.last_errno], eax
        .done:
        end
        ret

end
end
