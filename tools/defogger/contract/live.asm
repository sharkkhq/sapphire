// tools/defogger/contract/live.asm — Layer 2: Live Linux ptrace Runtime Contract Runner
// Consumes tools/defogger/target/linux/{ptrace,breakpoints,memory,xstate}.asm read-only.
// Zero hidden globals: all state lives in caller-owned LiveWork (passed via opts.work_buf).
// Low overhead: installs software breakpoints ONLY at contracted entries + active return sites.
// Dependencies: contract/{types,engine}.asm, provenance/sidecar.asm, target/linux/*, platform/linux/*
// Regions: text

import "defogger/contract/types.asm" as ct
import "defogger/contract/engine.asm" as eng
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/api/types.asm" as kapi
import "defogger/core/effects.asm" as eff
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/target/linux/ptrace.asm" as ptc
import "defogger/target/linux/breakpoints.asm" as bpt
import "defogger/target/linux/memory.asm" as tmem
import "defogger/target/linux/xstate.asm" as xs
import "defogger/platform/linux/sys.asm" as psys
import "defogger/platform/linux/io.asm" as io
import "std/mem.asm" as mem

if_arch x86
    bits 64
end

struct EntryBpRec
    va:           u64   // +0
    sym_size:     u64   // +8
    contract_ptr: u64   // +16
    sym_id:       u32   // +24
    contract_idx: u32   // +28
    bp_id:        u32   // +32
    pad0:         u32   // +36
end
assert EntryBpRec.SIZE == 40

struct RetBpRec
    va:             u64 // +0
    refcnt:         u32 // +8
    bp_id:          u32 // +12
    is_entry_alias: u32 // +16
    pad0:           u32 // +20
end
assert RetBpRec.SIZE == 24

// Caller-owned live workspace (zero hidden globals)
struct LiveWork
    ctx:     u8[kapi.TargetCtx.SIZE]
    bps:     u8[kapi.MAX_BREAKPOINTS * kapi.BpEntry.SIZE]
    threads: u8[kapi.MAX_THREADS * kapi.ThreadEntry.SIZE]
    ledger:  u8[kapi.EffectLedger.SIZE]
    effects: u8[kapi.MAX_EFFECTS * kapi.EffectEntry.SIZE]
    envp:    u64
    entry_n: u32
    pad0:    u32
    entries: u8[ct.CT_MAX_ENTRIES * EntryBpRec.SIZE]
    retbps:  u8[ct.CT_MAX_RET_BPS * RetBpRec.SIZE]
    xs_lay:  u8[kapi.XstateLayout.SIZE]
    xs_buf:  u8[4096]
    code:    u8[4096]
    psn_buf: u8[4096]
end

if_arch x86_64
    contract ct_live_paint_poison
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 208
        stack_net 0
    end
    contract ct_live_scan_poison
        inputs    rdi, rsi, rdx, rcx
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract ct_live_add_ret_bp
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 144
        stack_net 0
    end
    contract ct_live_del_ret_bp
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 160
        stack_net 0
    end
    contract ct_live_run
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6144
        stack_net 0
    end
end

region text, align=16
if_arch x86_64

// ct_live_paint_poison(rdi=pid, rsi=entry_rsp, rdx=len_bytes) -> rax=painted_bytes
// Fast path: single process_vm_writev(311) using up to 8 iovecs over 512B ct_poison_slab.
// Top-down guard-page invariant: accept fast path ONLY when rax == total_bytes;
// otherwise fall back to downward PTRACE_POKEDATA from aligned_rsp - 8.
ct_live_paint_poison:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 152                // [0..127]=local_iov[8], [128..143]=remote_iov[1], [144..151]=align
    mov ebx, edi                // pid
    mov r12, rsi
    and r12, -8                 // aligned_rsp
    mov r13, rdx
    and r13, -8                 // total_bytes
    test r13, r13
    jz .pp_zero
    cmp r13, 4096
    jbe .pp_go
    mov r13d, 4096
.pp_go:
    // Build up to 8 local iovec entries pointing at 512B ct_poison_slab
    lea r8, [ct_poison_slab]
    mov rcx, r13                // remaining
    xor edx, edx                // liovcnt = 0
.pp_iov_lp:
    test rcx, rcx
    jz .pp_iov_done
    mov rax, rcx
    cmp rax, 512
    jbe .pp_iov_chunk
    mov eax, 512
.pp_iov_chunk:
    mov r9, rdx
    shl r9, 4
    mov qword [rsp + r9], r8
    mov qword [rsp + r9 + 8], rax
    inc rdx
    sub rcx, rax
    jmp .pp_iov_lp
.pp_iov_done:
    // Remote iovec: { base = aligned_rsp - total_bytes, len = total_bytes }
    mov rax, r12
    sub rax, r13
    mov qword [rsp + 128], rax
    mov qword [rsp + 136], r13

    // Linux x86-64 process_vm_writev(pid, local_iov, liovcnt, remote_iov, 1, 0)
    mov edi, ebx
    mov rsi, rsp
    // rdx = liovcnt
    lea r10, [rsp + 128]
    mov r8d, 1
    xor r9d, r9d
    mov eax, 311
    syscall
    cmp rax, r13
    je .pp_fast_ok

    // Fallback: downward PTRACE_POKEDATA preserves guard-page partial-paint semantics
    xor r14d, r14d
.pp_lp:
    cmp r14, r13
    jae .pp_done
    sub r12, 8
    mov edi, pt.PTRACE_POKEDATA
    mov esi, ebx
    mov rdx, r12
    mov rcx, ct.CT_POISON_PATTERN
    call psys.ptrace
    test rax, rax
    js .pp_done
    add r14, 8
    jmp .pp_lp
.pp_fast_ok:
    mov r14, r13
    jmp .pp_done
.pp_zero:
    xor r14d, r14d
.pp_done:
    mov rax, r14
    add rsp, 152
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ct_live_scan_poison(rdi=pid, rsi=poison_base, rdx=poison_len, rcx=scratch_4096) -> (rax=used_bytes, rdx=valid)
ct_live_scan_poison:
    push rbx
    push r12
    push r13
    mov rbx, rdx
    mov r12, rcx
    test rbx, rbx
    jz .sp_fail
    cmp rbx, 4096
    jbe .sp_rd
    mov ebx, 4096
.sp_rd:
    mov rdx, r12
    mov rcx, rbx
    call tmem.read_mem
    cmp rax, rbx
    jne .sp_fail

    xor r13d, r13d
    mov rcx, ct.CT_POISON_PATTERN
.sp_lp:
    cmp r13, rbx
    jae .sp_zero
    cmp qword [r12 + r13], rcx
    jne .sp_found
    add r13, 8
    jmp .sp_lp
.sp_found:
    mov rax, rbx
    sub rax, r13
    mov edx, 1
    jmp .sp_ret
.sp_zero:
    xor eax, eax
    mov edx, 1
    jmp .sp_ret
.sp_fail:
    xor eax, eax
    xor edx, edx
.sp_ret:
    pop r13
    pop r12
    pop rbx
    ret

// ct_live_add_ret_bp(rdi=LiveWork*, rsi=ret_va) -> rax=0_ok_or_-1
ct_live_add_ret_bp:
    push rbx
    push r12
    push r13
    mov rbx, rdi                // LiveWork*
    mov r12, rsi                // ret_va

    xor r13d, r13d
.arb_find:
    cmp r13d, ct.CT_MAX_RET_BPS
    jae .arb_new
    imul rax, r13, RetBpRec.SIZE
    lea rcx, [rbx + LiveWork.retbps]
    add rax, rcx
    cmp dword [rax + RetBpRec.refcnt], 0
    je .arb_fnx
    cmp qword [rax + RetBpRec.va], r12
    jne .arb_fnx
    inc dword [rax + RetBpRec.refcnt]
    xor eax, eax
    jmp .arb_ret
.arb_fnx:
    inc r13d
    jmp .arb_find

.arb_new:
    xor r13d, r13d
.arb_free:
    cmp r13d, ct.CT_MAX_RET_BPS
    jae .arb_err
    imul rax, r13, RetBpRec.SIZE
    lea rcx, [rbx + LiveWork.retbps]
    add rax, rcx
    cmp dword [rax + RetBpRec.refcnt], 0
    je .arb_alloc
    inc r13d
    jmp .arb_free

.arb_alloc:
    mov r13, rax
    lea rdi, [rbx + LiveWork.ctx]
    mov rsi, r12
    call bpt.find_sw_by_addr
    test rax, rax
    jz .arb_ins
    mov qword [r13 + RetBpRec.va], r12
    mov dword [r13 + RetBpRec.refcnt], 1
    mov dword [r13 + RetBpRec.bp_id], 0
    mov dword [r13 + RetBpRec.is_entry_alias], 1
    xor eax, eax
    jmp .arb_ret

.arb_ins:
    lea rdi, [rbx + LiveWork.ctx]
    mov rsi, r12
    call bpt.add_sw
    test rdx, rdx
    jz .arb_err
    mov qword [r13 + RetBpRec.va], r12
    mov dword [r13 + RetBpRec.refcnt], 1
    mov dword [r13 + RetBpRec.bp_id], eax
    mov dword [r13 + RetBpRec.is_entry_alias], 0
    xor eax, eax
    jmp .arb_ret

.arb_err:
    mov rax, -1
.arb_ret:
    pop r13
    pop r12
    pop rbx
    ret

// ct_live_del_ret_bp(rdi=LiveWork*, rsi=ret_va)
ct_live_del_ret_bp:
    push rbx
    push r12
    push r13
    mov rbx, rdi                // LiveWork*
    mov r12, rsi                // ret_va
    xor r13d, r13d
.drb_lp:
    cmp r13d, ct.CT_MAX_RET_BPS
    jae .drb_done
    imul rax, r13, RetBpRec.SIZE
    lea rcx, [rbx + LiveWork.retbps]
    add rax, rcx
    cmp dword [rax + RetBpRec.refcnt], 0
    je .drb_nx
    cmp qword [rax + RetBpRec.va], r12
    jne .drb_nx
    dec dword [rax + RetBpRec.refcnt]
    jnz .drb_done
    cmp dword [rax + RetBpRec.is_entry_alias], 0
    jne .drb_done
    mov esi, dword [rax + RetBpRec.bp_id]
    lea rdi, [rbx + LiveWork.ctx]
    call bpt.delete_bp
    jmp .drb_done
.drb_nx:
    inc r13d
    jmp .drb_lp
.drb_done:
    pop r13
    pop r12
    pop rbx
    ret

// ct_live_run(rdi=ContractEngine*, rsi=DefoggerView*, rdx=bin_path, rcx=child_argv, r8=ContractOpts*) -> rax=0_ok_or_-1
// opts.work_buf must point to a caller-owned LiveWork struct.
ct_live_run:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 656
    // Stack layout:
    //   [rsp+0..215]   UserRegsX64 (216B)
    //   [rsp+224..351] gp_regs (128B)
    //   [rsp+352..431] EntryParams (80B)
    //   [rsp+432..503] ExitParams (72B)
    //   [rsp+512]      ret_addr_tmp (8B)
    //   [rsp+520]      opts*
    //   [rsp+528]      bin_path
    //   [rsp+536]      child_argv
    //   [rsp+544]      load_bias
    //   [rsp+552]      xs_len
    //   [rsp+560]      work* (LiveWork*)

    mov rbx, rdi                // ContractEngine*
    mov r12, rsi                // DefoggerView*
    mov qword [rsp + 528], rdx  // bin_path
    mov qword [rsp + 536], rcx  // child_argv
    mov qword [rsp + 520], r8   // opts*

    mov rax, qword [r8 + ct.ContractOpts.work_buf]
    test rax, rax
    jz .lr_err
    mov qword [rsp + 560], rax  // work*

    // Zero LiveWork
    mov rdi, rax
    mov esi, LiveWork.SIZE
    call mem.zero

    mov r15, qword [rsp + 560]  // work*

    // Discover host XSAVE layout
    lea rdi, [r15 + LiveWork.xs_lay]
    call xs.discover_layout

    // Init effects, breakpoints, threads, empty envp on TargetCtx
    mov qword [r15 + LiveWork.envp], 0
    lea rax, [r15 + LiveWork.envp]
    mov qword [r15 + LiveWork.ctx + kapi.TargetCtx.envp], rax
    lea rdi, [r15 + LiveWork.ledger]
    lea rsi, [r15 + LiveWork.effects]
    mov edx, kapi.MAX_EFFECTS
    call eff.init
    lea rax, [r15 + LiveWork.ledger]
    mov qword [r15 + LiveWork.ctx + kapi.TargetCtx.ledger], rax
    lea rax, [r15 + LiveWork.threads]
    mov qword [r15 + LiveWork.ctx + kapi.TargetCtx.threads], rax
    lea rdi, [r15 + LiveWork.ctx]
    lea rsi, [r15 + LiveWork.bps]
    call bpt.init

    // Launch child
    lea rdi, [r15 + LiveWork.ctx]
    mov rsi, qword [rsp + 528]
    mov rdx, qword [rsp + 536]
    call ptc.launch
    test rax, rax
    js .lr_err

    // Compute load bias
    mov edi, dword [r15 + LiveWork.ctx + kapi.TargetCtx.pid]
    mov rsi, qword [r12 + sidecar.DefoggerView.image_org]
    call io.compute_load_bias
    mov qword [rsp + 544], rax
    mov qword [rbx + ct.ContractEngine.load_bias], rax

    // Configure engine options
    mov rax, qword [rsp + 520]
    mov rcx, qword [rax + ct.ContractOpts.poison_bytes]
    mov qword [rbx + ct.ContractEngine.poison_bytes], rcx
    mov dword [rbx + ct.ContractEngine.mode_exact], 0

    // Install entry breakpoints for all contracted symbols (or filtered sym_id)
    mov r13, qword [r12 + sidecar.DefoggerView.contracts_cnt]
    xor r14d, r14d              // ct_idx = 0
.lr_bp_lp:
    cmp r14, r13
    jae .lr_loop
    mov r8, qword [rsp + 560]
    cmp dword [r8 + LiveWork.entry_n], ct.CT_MAX_ENTRIES
    jae .lr_loop

    imul r15, r14, sidecar.DFG_CONTRACT_SZ
    add r15, qword [r12 + sidecar.DefoggerView.contracts_ptr]
    mov eax, dword [r15 + sidecar.CT_SYM_ID]
    cmp eax, sidecar.DFG_NONE
    je .lr_bp_nx
    cmp rax, qword [r12 + sidecar.DefoggerView.syms_cnt]
    jae .lr_bp_nx

    mov rcx, qword [rsp + 520]
    mov edx, dword [rcx + ct.ContractOpts.filter_sym]
    cmp edx, sidecar.DFG_NONE
    je .lr_bp_ok
    cmp eax, edx
    jne .lr_bp_nx

.lr_bp_ok:
    imul rcx, rax, sidecar.DFG_SYM_SZ
    add rcx, qword [r12 + sidecar.DefoggerView.syms_ptr]
    mov rsi, qword [rcx + sidecar.SYM_ADDR]
    add rsi, qword [rsp + 544]  // entry_va
    mov r8, qword [rcx + sidecar.SYM_SIZE]
    push rax                    // sym_id
    push rsi                    // entry_va
    push r8                     // sym_size

    mov r9, qword [rsp + 560 + 24]
    lea rdi, [r9 + LiveWork.ctx]
    call bpt.find_sw_by_addr
    test rax, rax
    jnz .lr_bp_pop

    mov r9, qword [rsp + 560 + 24]
    lea rdi, [r9 + LiveWork.ctx]
    mov rsi, qword [rsp + 8]    // entry_va
    call bpt.add_sw
    test rdx, rdx
    jz .lr_bp_pop

    mov r9, qword [rsp + 560 + 24]
    mov ecx, dword [r9 + LiveWork.entry_n]
    inc dword [r9 + LiveWork.entry_n]
    imul rcx, EntryBpRec.SIZE
    lea rdx, [r9 + LiveWork.entries]
    add rcx, rdx
    pop r8                      // sym_size
    pop rsi                     // entry_va
    pop r9                      // sym_id
    mov qword [rcx + EntryBpRec.va], rsi
    mov qword [rcx + EntryBpRec.sym_size], r8
    mov qword [rcx + EntryBpRec.contract_ptr], r15
    mov dword [rcx + EntryBpRec.sym_id], r9d
    mov dword [rcx + EntryBpRec.contract_idx], r14d
    mov dword [rcx + EntryBpRec.bp_id], eax
    jmp .lr_bp_nx

.lr_bp_pop:
    add rsp, 24
.lr_bp_nx:
    inc r14
    jmp .lr_bp_lp

    // ---- Main Live Event Loop ----
.lr_loop:
    mov r15, qword [rsp + 560]  // work*
    lea rdi, [r15 + LiveWork.ctx]
    call ptc.cont
    mov eax, dword [r15 + LiveWork.ctx + kapi.TargetCtx.state]
    cmp eax, kapi.TARGET_EXITED
    jne .lr_chk_stopped
    cmp dword [r15 + LiveWork.ctx + kapi.TargetCtx.stop_reason], kapi.STOP_KILLED
    je .lr_signaled
    jmp .lr_exited
.lr_chk_stopped:
    cmp eax, kapi.TARGET_STOPPED
    jne .lr_signaled

    mov eax, dword [r15 + LiveWork.ctx + kapi.TargetCtx.stop_reason]
    cmp eax, kapi.STOP_SW_BP
    je .lr_sw_bp
    // Suppress queued SIGSTOP left over from all-stop tgkill on a racing thread
    cmp eax, kapi.STOP_SIGNAL
    jne .lr_sig_stop
    cmp dword [r15 + LiveWork.ctx + kapi.TargetCtx.stop_sig], pt.SIGSTOP
    jne .lr_sig_stop
    mov dword [r15 + LiveWork.ctx + kapi.TargetCtx.pending_sig], 0
    jmp .lr_loop
.lr_sw_bp:

    // Bind per-thread activation stack to the stopping thread's TID (TargetCtx.pid)
    mov edi, dword [r15 + LiveWork.ctx + kapi.TargetCtx.pid]
    mov dword [rbx + ct.ContractEngine.cur_tid], edi

    // Fetch GP + XSTATE for stopping thread
    mov rsi, rsp
    call ptc.get_regs
    test rax, rax
    js .lr_sig_stop

    lea rdi, [rsp + 224]
    mov rsi, rsp
    call eng.ct_user_regs_to_gp

    mov edi, dword [rbx + ct.ContractEngine.cur_tid]
    lea rsi, [r15 + LiveWork.xs_buf]
    mov edx, 4096
    call xs.fetch_xstate
    test rax, rax
    jns .lr_xs_ok
    xor eax, eax
.lr_xs_ok:
    mov qword [rsp + 552], rax

    mov r13, qword [rsp + pt.UserRegsX64.rip]
    mov r14, qword [rsp + pt.UserRegsX64.rsp]

    // 1. Check return address match first (even when stack_net != 0!)
.lr_chk_ret:
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r14
    call eng.ct_find_matching_act
    test rax, rax
    js .lr_chk_unwind
    mov r15, rax                // matching act_slot

    mov rdi, rbx
    mov rsi, r15
    call eng.ct_act_ptr
    push rax                    // save act*

    lea rdi, [rsp + 432 + 8]
    mov esi, eng.ExitParams.SIZE
    call mem.zero
    mov qword [rsp + 432 + 8 + eng.ExitParams.exit_pc], r13
    mov rax, qword [rsp + 8 + pt.UserRegsX64.eflags]
    mov qword [rsp + 432 + 8 + eng.ExitParams.rflags], rax
    lea rax, [rsp + 224 + 8]
    mov qword [rsp + 432 + 8 + eng.ExitParams.gp_ptr], rax
    cmp qword [rsp + 552 + 8], 0
    je .lr_ret_psn
    mov rcx, qword [rsp + 560 + 8]
    lea rax, [rcx + LiveWork.xs_buf]
    mov qword [rsp + 432 + 8 + eng.ExitParams.xstate_buf], rax
    mov rax, qword [rsp + 552 + 8]
    mov qword [rsp + 432 + 8 + eng.ExitParams.xstate_len], rax
    lea rax, [rcx + LiveWork.xs_lay]
    mov qword [rsp + 432 + 8 + eng.ExitParams.xstate_layout], rax

.lr_ret_psn:
    pop rax                     // act*
    push rax
    cmp dword [rax + ct.ContractActivation.poison_active], 0
    je .lr_do_exit
    mov r8, qword [rsp + 560 + 8]
    mov edi, dword [rbx + ct.ContractEngine.cur_tid]
    mov rsi, qword [rax + ct.ContractActivation.poison_base]
    mov rdx, qword [rax + ct.ContractActivation.poison_len]
    lea rcx, [r8 + LiveWork.psn_buf]
    call ct_live_scan_poison
    mov qword [rsp + 432 + 8 + eng.ExitParams.poison_used_bytes], rax
    mov dword [rsp + 432 + 8 + eng.ExitParams.poison_valid], edx

.lr_do_exit:
    pop rax                     // discard act*
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [rsp + 432]
    call eng.ct_on_exit

    mov rdi, qword [rsp + 560]
    mov rsi, r13
    call ct_live_del_ret_bp
    jmp .lr_chk_ret

    // 2. Check stack unwind / longjmp skipping active frames
.lr_chk_unwind:
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r13
    call eng.ct_on_unwind

    // 3. Check contracted symbol entry
.lr_chk_entry:
    mov r8, qword [rsp + 560]
    xor r15d, r15d
.lr_ent_lp:
    cmp r15d, dword [r8 + LiveWork.entry_n]
    jae .lr_loop
    imul rax, r15, EntryBpRec.SIZE
    lea rcx, [r8 + LiveWork.entries]
    add rax, rcx
    cmp qword [rax + EntryBpRec.va], r13
    je .lr_ent_hit
    inc r15d
    jmp .lr_ent_lp

.lr_ent_hit:
    mov r15, rax                // EntryBpRec*
    mov edi, dword [rbx + ct.ContractEngine.cur_tid]
    mov rsi, r14
    lea rdx, [rsp + 512]
    mov ecx, 8
    call tmem.read_mem
    cmp rax, 8
    jne .lr_loop

    lea rdi, [rsp + 352]
    mov esi, eng.EntryParams.SIZE
    call mem.zero
    mov eax, dword [r15 + EntryBpRec.sym_id]
    mov dword [rsp + 352 + eng.EntryParams.sym_id], eax
    mov eax, dword [r15 + EntryBpRec.contract_idx]
    mov dword [rsp + 352 + eng.EntryParams.contract_idx], eax
    mov rax, qword [r15 + EntryBpRec.contract_ptr]
    mov qword [rsp + 352 + eng.EntryParams.contract_ptr], rax
    mov qword [rsp + 352 + eng.EntryParams.entry_va], r13
    mov rax, qword [rsp + 512]
    mov qword [rsp + 352 + eng.EntryParams.ret_addr], rax
    mov rax, qword [rsp + pt.UserRegsX64.eflags]
    mov qword [rsp + 352 + eng.EntryParams.rflags], rax
    lea rax, [rsp + 224]
    mov qword [rsp + 352 + eng.EntryParams.gp_ptr], rax
    cmp qword [rsp + 552], 0
    je .lr_call_en
    mov r8, qword [rsp + 560]
    lea rax, [r8 + LiveWork.xs_buf]
    mov qword [rsp + 352 + eng.EntryParams.xstate_buf], rax
    mov rax, qword [rsp + 552]
    mov qword [rsp + 352 + eng.EntryParams.xstate_len], rax
    lea rax, [r8 + LiveWork.xs_lay]
    mov qword [rsp + 352 + eng.EntryParams.xstate_layout], rax

.lr_call_en:
    mov rdi, rbx
    lea rsi, [rsp + 352]
    call eng.ct_on_entry
    test rax, rax
    js .lr_loop
    push rax                    // [rsp] = act_slot

    // Check CPU tier on symbol's machine code bytes (restoring INT3 byte at offset 0)
    mov rcx, qword [r15 + EntryBpRec.sym_size]
    test rcx, rcx
    jz .lr_en_psn
    cmp rcx, 4096
    jbe .lr_rd_code
    mov ecx, 4096
.lr_rd_code:
    push rcx
    mov r8, qword [rsp + 560 + 16]
    mov edi, dword [r8 + LiveWork.ctx + kapi.TargetCtx.pid]
    mov rsi, r13
    lea rdx, [r8 + LiveWork.code]
    call tmem.read_mem
    pop rcx
    cmp rax, 1
    jb .lr_en_psn
    push rax                    // actual read len
    mov r8, qword [rsp + 560 + 16]
    lea rdi, [r8 + LiveWork.ctx]
    mov rsi, r13
    call bpt.find_sw_by_addr
    test rax, rax
    jz .lr_do_tier
    mov r8, qword [rsp + 560 + 16]
    mov cl, byte [rax + kapi.BpEntry.orig_byte]
    mov byte [r8 + LiveWork.code], cl
.lr_do_tier:
    pop rcx                     // code_len
    mov rsi, qword [rsp]        // act_slot
    mov r8, qword [rsp + 560 + 8]
    mov rdi, rbx
    lea rdx, [r8 + LiveWork.code]
    mov r8, r13                 // base_va
    call eng.ct_check_code_tier

.lr_en_psn:
    mov rcx, qword [rbx + ct.ContractEngine.poison_bytes]
    test rcx, rcx
    jz .lr_en_retbp
    mov rax, qword [r15 + EntryBpRec.contract_ptr]
    test dword [rax + sidecar.CT_FLAGS], ct.CT_F_HAS_STACK_MAX
    jz .lr_en_retbp

    mov edi, dword [rbx + ct.ContractEngine.cur_tid]
    mov rsi, r14
    mov rdx, rcx
    call ct_live_paint_poison
    test rax, rax
    jz .lr_en_retbp
    push rax                    // painted_bytes
    mov rdi, rbx
    mov rsi, qword [rsp + 8]    // act_slot
    call eng.ct_act_ptr
    pop rdx                     // painted_bytes
    mov rcx, r14
    and rcx, -8
    sub rcx, rdx
    mov qword [rax + ct.ContractActivation.poison_base], rcx
    mov qword [rax + ct.ContractActivation.poison_len], rdx
    mov dword [rax + ct.ContractActivation.poison_active], 1

.lr_en_retbp:
    pop rax                     // discard act_slot
    mov rdi, qword [rsp + 560]
    mov rsi, qword [rsp + 512]  // ret_addr
    call ct_live_add_ret_bp
    jmp .lr_loop

.lr_sig_stop:
    mov r15, qword [rsp + 560]
    mov rdi, rbx
    xor esi, esi
    mov rdx, qword [r15 + LiveWork.ctx + kapi.TargetCtx.last_rip]
    call eng.ct_finalize
    lea rdi, [r15 + LiveWork.ctx]
    call ptc.kill_target
    xor eax, eax
    jmp .lr_done

.lr_signaled:
    mov r15, qword [rsp + 560]
    mov rdi, rbx
    xor esi, esi
    mov rdx, qword [r15 + LiveWork.ctx + kapi.TargetCtx.last_rip]
    call eng.ct_finalize
    xor eax, eax
    jmp .lr_done

.lr_exited:
    mov r15, qword [rsp + 560]
    mov rdi, rbx
    mov esi, 1
    mov rdx, qword [r15 + LiveWork.ctx + kapi.TargetCtx.last_rip]
    call eng.ct_finalize
    xor eax, eax
    jmp .lr_done

.lr_err:
    mov rax, -1
.lr_done:
    add rsp, 656
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// 512-byte constant poison pattern slab (64 * CT_POISON_PATTERN) in RX segment
// (kept in text region because consumers emit live.text without live.rodata)
align 16
ct_poison_slab:
    qword ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN
    qword ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN
    qword ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN
    qword ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN
    qword ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN
    qword ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN
    qword ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN
    qword ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN, ct.CT_POISON_PATTERN

end
end
