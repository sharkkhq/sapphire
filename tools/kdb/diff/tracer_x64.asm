// tools/kdb/diff/tracer_x64.asm — Layer 2: x86-64 ptrace Single-Step KTR v1 Tracer
// Spawns a child via tools/kdb/target/linux/ptrace.asm, single-steps until exit or max_steps,
// and writes KTR_CHUNK_REG_IMAGE chunks containing KtrRegSnapX64 snapshots (416 bytes each).
// Compatible with BOTH `kdbcheck offline` and `kdbdiff trace`.
// Zero hidden globals: caller supplies TracerX64Work*.
// Dependencies: contract/types.asm, diff/ktr_mini.asm, target/linux/*, api/types.asm, core/effects.asm
// Regions: text

import "../contract/types.asm" as ct
import "ktr_mini.asm" as kmini
import "../trace/format.asm" as kfmt
import "../api/types.asm" as kapi
import "../core/effects.asm" as eff
import "../target/linux/abi/ptrace_x64.asm" as pt
import "../target/linux/ptrace.asm" as ptc
import "../target/linux/breakpoints.asm" as bpt
import "../target/linux/memory.asm" as tmem
import "../target/linux/xstate.asm" as xs
import "std/mem.asm" as mem

if_arch x86
    bits 64
end

TR_X64_BATCH = 64               // snapshots per KTR chunk (64 * 416 = 26624B)

struct TracerX64Work
    ctx:     u8[kapi.TargetCtx.SIZE]
    bps:     u8[kapi.MAX_BREAKPOINTS * kapi.BpEntry.SIZE]
    threads: u8[kapi.MAX_THREADS * kapi.ThreadEntry.SIZE]
    ledger:  u8[kapi.EffectLedger.SIZE]
    effects: u8[kapi.MAX_EFFECTS * kapi.EffectEntry.SIZE]
    envp:    u64
    writer:  u8[kmini.KtrMiniWriter.SIZE]
    xs_buf:  u8[4096]
    batch:   u8[TR_X64_BATCH * ct.KtrRegSnapX64.SIZE]
end

if_arch x86_64
    contract trace_record_x64
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 2432
        stack_net 0
    end
end

region text, align=16
if_arch x86_64

// trace_record_x64(rdi=TracerX64Work*, rsi=out_ktr_path, rdx=bin_path, rcx=child_argv, r8=max_steps) -> rax=steps_or_-1
trace_record_x64:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 288
    // [rsp+0..215]  UserRegsX64
    // [rsp+224]     ret_addr_tmp
    // [rsp+232]     bin_path
    // [rsp+240]     child_argv
    // [rsp+248]     max_steps
    // [rsp+256]     steps_recorded
    // [rsp+264]     batch_cnt

    mov rbx, rdi                // work*
    mov r12, rsi                // out_ktr_path
    mov qword [rsp + 232], rdx
    mov qword [rsp + 240], rcx
    test r8, r8
    jnz .tx_ms_ok
    mov r8d, 50000
.tx_ms_ok:
    mov qword [rsp + 248], r8
    mov qword [rsp + 256], 0
    mov qword [rsp + 264], 0

    // Zero work
    mov rdi, rbx
    mov esi, TracerX64Work.SIZE
    call mem.zero

    // Create KTR output file (source_id = 1 for x86-64)
    lea rdi, [rbx + TracerX64Work.writer]
    mov rsi, r12
    mov edx, 1
    call kmini.ktr_mini_create
    test rax, rax
    js .tx_err

    // Init TargetCtx
    lea rax, [rbx + TracerX64Work.envp]
    mov qword [rbx + TracerX64Work.ctx + kapi.TargetCtx.envp], rax
    lea rdi, [rbx + TracerX64Work.ledger]
    lea rsi, [rbx + TracerX64Work.effects]
    mov edx, kapi.MAX_EFFECTS
    call eff.init
    lea rax, [rbx + TracerX64Work.ledger]
    mov qword [rbx + TracerX64Work.ctx + kapi.TargetCtx.ledger], rax
    lea rax, [rbx + TracerX64Work.threads]
    mov qword [rbx + TracerX64Work.ctx + kapi.TargetCtx.threads], rax
    lea rdi, [rbx + TracerX64Work.ctx]
    lea rsi, [rbx + TracerX64Work.bps]
    call bpt.init

    // Launch child
    lea rdi, [rbx + TracerX64Work.ctx]
    mov rsi, qword [rsp + 232]
    mov rdx, qword [rsp + 240]
    call ptc.launch
    test rax, rax
    js .tx_close_err

    // ---- Single-Step Loop ----
.tx_lp:
    cmp dword [rbx + TracerX64Work.ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .tx_flush_end
    mov rax, qword [rsp + 256]
    cmp rax, qword [rsp + 248]
    jae .tx_kill_end

    // Read GP regs
    mov edi, dword [rbx + TracerX64Work.ctx + kapi.TargetCtx.pid]
    mov rsi, rsp
    call ptc.get_regs
    test rax, rax
    js .tx_flush_end

    // Compute batch slot pointer r13 = &work.batch[batch_cnt]
    mov rax, qword [rsp + 264]
    imul rax, ct.KtrRegSnapX64.SIZE
    lea r13, [rbx + TracerX64Work.batch]
    add r13, rax

    // Zero snapshot
    mov rdi, r13
    mov esi, ct.KtrRegSnapX64.SIZE
    call mem.zero

    mov dword [r13 + ct.KtrRegSnapX64.magic], ct.KTR_REG_X64_MAGIC
    mov rax, qword [rsp + pt.UserRegsX64.rip]
    mov qword [r13 + ct.KtrRegSnapX64.rip], rax
    mov rax, qword [rsp + pt.UserRegsX64.eflags]
    mov qword [r13 + ct.KtrRegSnapX64.rflags], rax

    // Copy GP in canonical x86 index 0..15 order
    mov rax, qword [rsp + pt.UserRegsX64.rax]
    mov qword [r13 + ct.KtrRegSnapX64.gp + 0*8], rax
    mov rax, qword [rsp + pt.UserRegsX64.rcx]
    mov qword [r13 + ct.KtrRegSnapX64.gp + 1*8], rax
    mov rax, qword [rsp + pt.UserRegsX64.rdx]
    mov qword [r13 + ct.KtrRegSnapX64.gp + 2*8], rax
    mov rax, qword [rsp + pt.UserRegsX64.rbx]
    mov qword [r13 + ct.KtrRegSnapX64.gp + 3*8], rax
    mov rax, qword [rsp + pt.UserRegsX64.rsp]
    mov qword [r13 + ct.KtrRegSnapX64.gp + 4*8], rax
    mov rax, qword [rsp + pt.UserRegsX64.rbp]
    mov qword [r13 + ct.KtrRegSnapX64.gp + 5*8], rax
    mov rax, qword [rsp + pt.UserRegsX64.rsi]
    mov qword [r13 + ct.KtrRegSnapX64.gp + 6*8], rax
    mov rax, qword [rsp + pt.UserRegsX64.rdi]
    mov qword [r13 + ct.KtrRegSnapX64.gp + 7*8], rax
    mov rax, qword [rsp + pt.UserRegsX64.r8]
    mov qword [r13 + ct.KtrRegSnapX64.gp + 8*8], rax
    mov rax, qword [rsp + pt.UserRegsX64.r9]
    mov qword [r13 + ct.KtrRegSnapX64.gp + 9*8], rax
    mov rax, qword [rsp + pt.UserRegsX64.r10]
    mov qword [r13 + ct.KtrRegSnapX64.gp + 10*8], rax
    mov rax, qword [rsp + pt.UserRegsX64.r11]
    mov qword [r13 + ct.KtrRegSnapX64.gp + 11*8], rax
    mov rax, qword [rsp + pt.UserRegsX64.r12]
    mov qword [r13 + ct.KtrRegSnapX64.gp + 12*8], rax
    mov rax, qword [rsp + pt.UserRegsX64.r13]
    mov qword [r13 + ct.KtrRegSnapX64.gp + 13*8], rax
    mov rax, qword [rsp + pt.UserRegsX64.r14]
    mov qword [r13 + ct.KtrRegSnapX64.gp + 14*8], rax
    mov rax, qword [rsp + pt.UserRegsX64.r15]
    mov qword [r13 + ct.KtrRegSnapX64.gp + 15*8], rax

    // Read top-of-stack [rsp] as ret_addr
    mov qword [rsp + 224], 0
    mov edi, dword [rbx + TracerX64Work.ctx + kapi.TargetCtx.pid]
    mov rsi, qword [rsp + pt.UserRegsX64.rsp]
    lea rdx, [rsp + 224]
    mov ecx, 8
    call tmem.read_mem
    cmp rax, 8
    jne .tx_xs
    mov rax, qword [rsp + 224]
    mov qword [r13 + ct.KtrRegSnapX64.ret_addr], rax

.tx_xs:
    // Fetch XSTATE for XMM0..15 (respecting XSTATE_BV bit 1)
    mov edi, dword [rbx + TracerX64Work.ctx + kapi.TargetCtx.pid]
    lea rsi, [rbx + TracerX64Work.xs_buf]
    mov edx, 4096
    call xs.fetch_xstate
    cmp rax, 528
    jb .tx_adv_batch
    mov dword [r13 + ct.KtrRegSnapX64.flags], 1
    mov rax, qword [rbx + TracerX64Work.xs_buf + pt.XSAVE_XSTATE_BV_OFF]
    bt rax, 1
    jnc .tx_adv_batch
    lea rdi, [r13 + ct.KtrRegSnapX64.xmm]
    lea rsi, [rbx + TracerX64Work.xs_buf + pt.XSAVE_XMM_OFF]
    mov edx, 256
    call mem.copy

.tx_adv_batch:
    inc qword [rsp + 256]
    inc qword [rsp + 264]
    cmp qword [rsp + 264], TR_X64_BATCH
    jb .tx_step

    // Flush batch chunk
    lea rdi, [rbx + TracerX64Work.writer]
    mov esi, kfmt.KTR_CHUNK_REG_IMAGE
    lea rdx, [rbx + TracerX64Work.batch]
    mov ecx, TR_X64_BATCH * ct.KtrRegSnapX64.SIZE
    mov r8d, TR_X64_BATCH
    call kmini.ktr_mini_write_chunk
    test rax, rax
    js .tx_kill_err
    mov qword [rsp + 264], 0

.tx_step:
    lea rdi, [rbx + TracerX64Work.ctx]
    call ptc.step_one
    jmp .tx_lp

.tx_kill_end:
    lea rdi, [rbx + TracerX64Work.ctx]
    call ptc.kill_target

.tx_flush_end:
    mov r8, qword [rsp + 264]
    test r8, r8
    jz .tx_ok
    mov rcx, r8
    imul rcx, ct.KtrRegSnapX64.SIZE
    lea rdi, [rbx + TracerX64Work.writer]
    mov esi, kfmt.KTR_CHUNK_REG_IMAGE
    lea rdx, [rbx + TracerX64Work.batch]
    call kmini.ktr_mini_write_chunk
    test rax, rax
    js .tx_close_err

.tx_ok:
    lea rdi, [rbx + TracerX64Work.writer]
    call kmini.ktr_mini_close
    mov rax, qword [rsp + 256]
    jmp .tx_ret

.tx_kill_err:
    lea rdi, [rbx + TracerX64Work.ctx]
    call ptc.kill_target
.tx_close_err:
    lea rdi, [rbx + TracerX64Work.writer]
    call kmini.ktr_mini_close
.tx_err:
    mov rax, -1
.tx_ret:
    add rsp, 288
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

end
end
