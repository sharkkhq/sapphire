// tools/defogger/contract/engine.asm — Layer 1: Pure-Logic Runtime Contract Validation Engine
// Zero OS calls, caller-owned state. Consumes DFGR v1 and native x86 decoder.
// Dependencies: contract/types.asm, provenance/sidecar.asm, arch/x86/{types,decode}.asm,
//               target/linux/abi/ptrace_x64.asm, api/types.asm, std/mem.hydro
// Regions: text, rodata

import "defogger/contract/types.asm" as ct
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/arch/x86/types.asm" as t
import "defogger/arch/x86/tables.asm" as tbl
import "defogger/arch/x86/decode.asm" as x86dec
import "defogger/arch/a64/types.asm" as a64t
import "defogger/arch/a64/tables.asm" as a64tbl
import "defogger/arch/a64/decode.asm" as a64dec
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/api/types.asm" as kapi
import "std/mem.hydro" as mem

if_arch x86
    bits 64
end

// ---- Parameter Structs (caller stack-allocated) ----
struct EntryParams
    sym_id:        u32   // +0
    contract_idx:  u32   // +4
    contract_ptr:  u64   // +8
    entry_va:      u64   // +16
    ret_addr:      u64   // +24
    rflags:        u64   // +32
    gp_ptr:        u64   // +40  pointer to 16 * u64 (rax..r15)
    xstate_buf:    u64   // +48  raw XSAVE buffer or 0
    xstate_len:    u64   // +56
    xstate_layout: u64   // +64  XstateLayout* or 0
    xmm_raw_ptr:   u64   // +72  optional 256B XMM0..15 snapshot (for offline KTR)
end
assert EntryParams.SIZE == 80

struct ExitParams
    exit_pc:           u64   // +0
    rflags:            u64   // +8
    gp_ptr:            u64   // +16  pointer to 16 * u64 (rax..r15)
    xstate_buf:        u64   // +24  raw XSAVE buffer or 0
    xstate_len:        u64   // +32
    xstate_layout:     u64   // +40  XstateLayout* or 0
    xmm_raw_ptr:       u64   // +48  optional 256B XMM0..15 snapshot (for offline KTR)
    poison_used_bytes: u64   // +56  live stack poison lower-bound bytes
    poison_valid:      u32   // +64  1 if poison scan was performed
    pad0:              u32   // +68
end
assert ExitParams.SIZE == 72

if_arch x86_64
    contract init
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract expand_cpu_tier
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract expand_cpu_tier_arch
        inputs    rdi, rsi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract x86_feat_to_tier
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract a64_feat_to_tier
        inputs    rdi
        outputs   rax
        clobbers  rdx, flags
        stack_max 0
        stack_net 0
    end
    contract user_regs_to_gp
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract unpack_xstate
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
    contract add_finding
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract act_ptr
        inputs    rdi, rsi
        outputs   rax
        clobbers  rdx, flags
        stack_max 0
        stack_net 0
    end
    contract on_entry
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract check_code_tier
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 640
        stack_net 0
    end
    contract on_step
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 640
        stack_net 0
    end
    contract on_exit
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 2432
        stack_net 0
    end
    contract on_unwind
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 192
        stack_net 0
    end
    contract finalize
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 192
        stack_net 0
    end
    contract find_matching_act
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, r8, r9, flags
        stack_max 16
        stack_net 0
    end
    contract _ct_check_single_exit
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
end

region text, align=16
if_arch x86_64

// init(rdi=eng, rsi=dfg_view, rdx=acts_buf, rcx=max_acts, r8=finds_buf, r9=max_finds)
init:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    mov r15, r8
    push r9

    mov rdi, rbx
    mov esi, ct.ContractEngine.SIZE
    call mem.zero

    pop r9
    mov qword [rbx + ct.ContractEngine.dfg_view], r12
    mov qword [rbx + ct.ContractEngine.acts_buf], r13
    mov dword [rbx + ct.ContractEngine.max_acts], r14d
    mov dword [rbx + ct.ContractEngine.next_act_id], 1
    mov qword [rbx + ct.ContractEngine.finds_buf], r15
    mov dword [rbx + ct.ContractEngine.max_finds], r9d
    mov dword [rbx + ct.ContractEngine.cur_tid], 0
    xor eax, eax
    test r12, r12
    jz .ci_arch
    movzx eax, byte [r12 + sidecar.DefoggerView.arch]
.ci_arch:
    mov dword [rbx + ct.ContractEngine.arch], eax

    // Zero acts_buf
    mov rax, r14
    imul rax, ct.ContractActivation.SIZE
    mov rdi, r13
    mov rsi, rax
    call mem.zero

    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// expand_cpu_tier(rdi=req_tier) -> rax=allowed_tier
// Matches src/advise.asm expand_cpu_features + x86-64 architectural SSE2 baseline.
expand_cpu_tier:
    mov rax, rdi
    or rax, ct.CPU_FEAT_SSE2
    test rax, ct.CPU_FEAT_AVX2 | ct.CPU_FEAT_FMA3
    jz .chk_avx
    or rax, ct.CPU_FEAT_AVX | ct.CPU_FEAT_SSE41 | ct.CPU_FEAT_SSE2
.chk_avx:
    test rax, ct.CPU_FEAT_AVX
    jz .chk_sse41
    or rax, ct.CPU_FEAT_SSE41 | ct.CPU_FEAT_SSE2
.chk_sse41:
    test rax, ct.CPU_FEAT_SSE41
    jz .done
    or rax, ct.CPU_FEAT_SSE2
.done:
    ret

// expand_cpu_tier_arch(rdi=req_tier, rsi=arch) -> rax=allowed_tier
expand_cpu_tier_arch:
    cmp esi, ct.ARCH_AARCH64
    jne expand_cpu_tier
    mov rax, rdi
    or rax, ct.CPU_FEAT_ASIMD           // ARMv8.0-A FP/ASIMD architectural baseline
    test rax, ct.CPU_FEAT_SME
    jz .a64_chk_sve2
    or rax, ct.CPU_FEAT_SVE2 | ct.CPU_FEAT_SVE | ct.CPU_FEAT_ASIMD
.a64_chk_sve2:
    test rax, ct.CPU_FEAT_SVE2
    jz .a64_done
    or rax, ct.CPU_FEAT_SVE | ct.CPU_FEAT_ASIMD
.a64_done:
    ret

// a64_feat_to_tier(rdi=a64_feat_u64) -> rax=CPU_FEAT_* bitmask
a64_feat_to_tier:
    xor eax, eax
    test rdi, rdi
    jz .af_done
    test rdi, a64t.FEAT_FP | a64t.FEAT_ASIMD
    jz .af_sve
    or eax, ct.CPU_FEAT_ASIMD
.af_sve:
    test rdi, a64t.FEAT_SVE
    jz .af_sve2
    or eax, ct.CPU_FEAT_SVE
.af_sve2:
    test rdi, a64t.FEAT_SVE2
    jz .af_sme
    or eax, ct.CPU_FEAT_SVE2 | ct.CPU_FEAT_SVE
.af_sme:
    mov rdx, a64t.FEAT_SME | a64t.FEAT_SME2
    test rdi, rdx
    jz .af_ext
    or eax, ct.CPU_FEAT_SME
.af_ext:
    mov rdx, a64t.FEAT_FP | a64t.FEAT_ASIMD | a64t.FEAT_SVE | a64t.FEAT_SVE2 | a64t.FEAT_SME | a64t.FEAT_SME2
    not rdx
    test rdi, rdx
    jz .af_done
    or eax, ct.CPU_FEAT_A64_EXT
.af_done:
    ret

// x86_feat_to_tier(rdi=x86_feat_u32) -> rax=CPU_FEAT_* bitmask
x86_feat_to_tier:
    xor eax, eax
    test edi, t.FEAT_SSE | t.FEAT_SSE2
    jz .f_sse41
    or eax, ct.CPU_FEAT_SSE2
.f_sse41:
    test edi, t.FEAT_SSE3 | t.FEAT_SSSE3 | t.FEAT_SSE41 | t.FEAT_SSE42
    jz .f_avx
    or eax, ct.CPU_FEAT_SSE41
.f_avx:
    test edi, t.FEAT_AVX
    jz .f_avx2
    or eax, ct.CPU_FEAT_AVX
.f_avx2:
    test edi, t.FEAT_AVX2
    jz .f_fma3
    or eax, ct.CPU_FEAT_AVX2
.f_fma3:
    test edi, t.FEAT_FMA3
    jz .f_sha
    or eax, ct.CPU_FEAT_FMA3 | ct.CPU_FEAT_AVX
.f_sha:
    test edi, t.FEAT_SHA
    jz .f_avx512
    or eax, ct.CPU_FEAT_SHANI
.f_avx512:
    test edi, t.FEAT_AVX512F | t.FEAT_AVX512BW | t.FEAT_AVX512DQ | t.FEAT_AVX512VL
    jz .f_done
    or eax, 0x80                // AVX-512 tier (exceeds AVX2)
.f_done:
    ret

// user_regs_to_gp(rdi=dst_128B, rsi=UserRegsX64*)
// Maps Linux UserRegsX64 -> x86 canonical GP order 0=rax..15=r15
user_regs_to_gp:
    mov rax, qword [rsi + pt.UserRegsX64.rax]
    mov qword [rdi + 0*8], rax
    mov rax, qword [rsi + pt.UserRegsX64.rcx]
    mov qword [rdi + 1*8], rax
    mov rax, qword [rsi + pt.UserRegsX64.rdx]
    mov qword [rdi + 2*8], rax
    mov rax, qword [rsi + pt.UserRegsX64.rbx]
    mov qword [rdi + 3*8], rax
    mov rax, qword [rsi + pt.UserRegsX64.rsp]
    mov qword [rdi + 4*8], rax
    mov rax, qword [rsi + pt.UserRegsX64.rbp]
    mov qword [rdi + 5*8], rax
    mov rax, qword [rsi + pt.UserRegsX64.rsi]
    mov qword [rdi + 6*8], rax
    mov rax, qword [rsi + pt.UserRegsX64.rdi]
    mov qword [rdi + 7*8], rax
    mov rax, qword [rsi + pt.UserRegsX64.r8]
    mov qword [rdi + 8*8], rax
    mov rax, qword [rsi + pt.UserRegsX64.r9]
    mov qword [rdi + 9*8], rax
    mov rax, qword [rsi + pt.UserRegsX64.r10]
    mov qword [rdi + 10*8], rax
    mov rax, qword [rsi + pt.UserRegsX64.r11]
    mov qword [rdi + 11*8], rax
    mov rax, qword [rsi + pt.UserRegsX64.r12]
    mov qword [rdi + 12*8], rax
    mov rax, qword [rsi + pt.UserRegsX64.r13]
    mov qword [rdi + 13*8], rax
    mov rax, qword [rsi + pt.UserRegsX64.r14]
    mov qword [rdi + 14*8], rax
    mov rax, qword [rsi + pt.UserRegsX64.r15]
    mov qword [rdi + 15*8], rax
    ret

// unpack_xstate(rdi=dst_2048B, rsi=xstate_buf, rdx=xstate_len, rcx=XstateLayout*) -> rax=CT_EVID_XSTATE_*
// Respects XSTATE_BV: if component bit is 0, architectural value is 0 (zero-initialized).
unpack_xstate:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                // dst
    mov r12, rsi                // xstate_buf
    mov r13, rdx                // xstate_len
    mov r14, rcx                // layout
    xor r15d, r15d              // evid_flags

    // Zero dst (2048B)
    mov rdi, rbx
    mov esi, ct.VEC_SNAP_SIZE
    call mem.zero

    test r12, r12
    jz .ux_done
    cmp r13, 528
    jb .ux_done

    mov rax, qword [r12 + pt.XSAVE_XSTATE_BV_OFF]
    push rax                    // [rsp] = xstate_bv

    // XMM0..15 (legacy area +160, 256 bytes)
    or r15d, ct.EVID_XSTATE_XMM
    bt qword [rsp], 1           // XSTATE_BV bit 1 = SSE
    jnc .ux_ymm
    lea rdi, [rbx + ct.VEC_XMM_OFF]
    lea rsi, [r12 + pt.XSAVE_XMM_OFF]
    mov edx, 256
    call mem.copy

.ux_ymm:
    test r14, r14
    jz .ux_pop
    mov eax, dword [r14 + kapi.XstateLayout.ymm_off]
    test eax, eax
    jz .ux_zmm
    lea rcx, [rax + 256]
    cmp rcx, r13
    ja .ux_zmm
    or r15d, ct.EVID_XSTATE_YMM
    bt qword [rsp], 2           // XSTATE_BV bit 2 = YMM_Hi128
    jnc .ux_zmm
    lea rdi, [rbx + ct.VEC_YMM_HI_OFF]
    lea rsi, [r12 + rax]
    mov edx, 256
    call mem.copy

.ux_zmm:
    mov eax, dword [r14 + kapi.XstateLayout.zmm_hi256_off]
    test eax, eax
    jz .ux_zmm16
    lea rcx, [rax + 512]
    cmp rcx, r13
    ja .ux_zmm16
    or r15d, ct.EVID_XSTATE_ZMM
    bt qword [rsp], 6           // XSTATE_BV bit 6 = ZMM_Hi256
    jnc .ux_zmm16
    lea rdi, [rbx + ct.VEC_ZMM_HI_OFF]
    lea rsi, [r12 + rax]
    mov edx, 512
    call mem.copy

.ux_zmm16:
    mov eax, dword [r14 + kapi.XstateLayout.hi16_zmm_off]
    test eax, eax
    jz .ux_pop
    lea rcx, [rax + 1024]
    cmp rcx, r13
    ja .ux_pop
    or r15d, ct.EVID_XSTATE_ZMM
    bt qword [rsp], 7           // XSTATE_BV bit 7 = Hi16_ZMM
    jnc .ux_pop
    lea rdi, [rbx + ct.VEC_ZMM16_OFF]
    lea rsi, [r12 + rax]
    mov edx, 1024
    call mem.copy

.ux_pop:
    pop rax
.ux_done:
    mov eax, r15d
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// act_ptr(rdi=eng, rsi=slot_idx) -> rax=ContractActivation*
act_ptr:
    mov rax, rsi
    imul rax, ct.ContractActivation.SIZE
    add rax, qword [rdi + ct.ContractEngine.acts_buf]
    ret

// add_finding(rdi=eng, rsi=ContractFinding*) -> rax=1_added_0_dropped
add_finding:
    mov eax, dword [rdi + ct.ContractEngine.finds_cnt]
    cmp eax, dword [rdi + ct.ContractEngine.max_finds]
    jae .af_drop
    push rbx
    mov rbx, rdi
    mov edx, eax
    inc eax
    mov dword [rbx + ct.ContractEngine.finds_cnt], eax
    imul rdx, ct.ContractFinding.SIZE
    add rdx, qword [rbx + ct.ContractEngine.finds_buf]
    mov rdi, rdx
    mov edx, ct.ContractFinding.SIZE
    call mem.copy
    mov eax, 1
    pop rbx
    ret
.af_drop:
    inc qword [rdi + ct.ContractEngine.stats + ct.ContractStats.findings_dropped]
    xor eax, eax
    ret

// on_entry(rdi=eng, rsi=EntryParams*) -> rax=act_slot_or_-1
on_entry:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 112                // [rsp..rsp+95] temp ContractFinding

    mov rbx, rdi                // eng
    mov r12, rsi                // EntryParams*

    // Find first free activation slot in acts_buf[0..max_acts-1] (supports interleaved per-thread stacks)
    xor r13d, r13d
    mov ecx, dword [rbx + ct.ContractEngine.max_acts]
.en_find_free:
    cmp r13d, ecx
    jae .en_ovf
    mov rax, r13
    imul rax, ct.ContractActivation.SIZE
    add rax, qword [rbx + ct.ContractEngine.acts_buf]
    cmp dword [rax + ct.ContractActivation.active], 0
    je .en_has_slot
    inc r13d
    jmp .en_find_free

.en_ovf:
    // Overflow -> record INCONCLUSIVE (CT_INC_RECURSION_OVERFLOW)
    mov rdi, rsp
    mov esi, ct.ContractFinding.SIZE
    call mem.zero
    mov eax, dword [r12 + EntryParams.sym_id]
    mov dword [rsp + ct.ContractFinding.sym_id], eax
    mov eax, dword [r12 + EntryParams.contract_idx]
    mov dword [rsp + ct.ContractFinding.contract_idx], eax
    mov dword [rsp + ct.ContractFinding.status], ct.STATUS_INCONCLUSIVE
    mov dword [rsp + ct.ContractFinding.inc_reason], ct.INC_RECURSION_OVERFLOW
    mov rax, qword [r12 + EntryParams.entry_va]
    mov qword [rsp + ct.ContractFinding.pc], rax
    mov qword [rsp + ct.ContractFinding.entry_va], rax
    mov rax, qword [r12 + EntryParams.contract_ptr]
    mov qword [rsp + ct.ContractFinding.contract_ptr], rax
    mov rdi, rbx
    mov rsi, rsp
    call add_finding
    inc qword [rbx + ct.ContractEngine.stats + ct.ContractStats.inconclusive]
    mov rax, -1
    jmp .en_ret

.en_has_slot:
    // r14 = &acts_buf[r13]
    mov rdi, rbx
    mov esi, r13d
    call act_ptr
    mov r14, rax

    // Zero activation record
    mov rdi, r14
    mov esi, ct.ContractActivation.SIZE
    call mem.zero

    // Assign ID & metadata
    mov eax, dword [rbx + ct.ContractEngine.next_act_id]
    mov dword [r14 + ct.ContractActivation.id], eax
    inc eax
    mov dword [rbx + ct.ContractEngine.next_act_id], eax
    mov dword [r14 + ct.ContractActivation.active], 1

    mov eax, dword [r12 + EntryParams.contract_idx]
    mov dword [r14 + ct.ContractActivation.contract_idx], eax
    mov eax, dword [r12 + EntryParams.sym_id]
    mov dword [r14 + ct.ContractActivation.sym_id], eax
    mov rax, qword [r12 + EntryParams.contract_ptr]
    mov qword [r14 + ct.ContractActivation.contract_ptr], rax
    mov ecx, dword [rax + sidecar.CT_FLAGS]
    bt ecx, 3                   // CT_F_NORETURN
    setc cl
    movzx ecx, cl
    mov dword [r14 + ct.ContractActivation.is_noreturn], ecx

    mov rax, qword [r12 + EntryParams.entry_va]
    mov qword [r14 + ct.ContractActivation.entry_va], rax
    mov rax, qword [r12 + EntryParams.ret_addr]
    mov qword [r14 + ct.ContractActivation.ret_addr], rax
    mov rax, qword [r12 + EntryParams.rflags]
    mov qword [r14 + ct.ContractActivation.entry_rflags], rax
    mov eax, dword [rbx + ct.ContractEngine.mode_exact]
    mov dword [r14 + ct.ContractActivation.mode_exact], eax
    mov eax, dword [rbx + ct.ContractEngine.cur_tid]
    mov dword [r14 + ct.ContractActivation.tid], eax

    // Copy GP registers (256B = x0..x30+sp on AArch64, 128B = rax..r15 on x86-64)
    lea rdi, [r14 + ct.ContractActivation.entry_gp]
    mov rsi, qword [r12 + EntryParams.gp_ptr]
    mov edx, 128
    cmp dword [rbx + ct.ContractEngine.arch], ct.ARCH_AARCH64
    jne .en_cp_gp
    mov edx, 256
.en_cp_gp:
    call mem.copy

    // Set entry_rsp and min_rsp (entry_gp[31] = SP on AArch64, entry_gp[4] = RSP on x86-64)
    cmp dword [rbx + ct.ContractEngine.arch], ct.ARCH_AARCH64
    je .en_sp_a64
    mov rax, qword [r14 + ct.ContractActivation.entry_gp + 4*8]
    jmp .en_sp_st
.en_sp_a64:
    mov rax, qword [r14 + ct.ContractActivation.entry_gp + 31*8]
.en_sp_st:
    mov qword [r14 + ct.ContractActivation.entry_rsp], rax
    mov qword [r14 + ct.ContractActivation.min_rsp], rax

    // Count recursion depth & find most recent active activation on SAME thread (tid) for tail-call pairing
    xor r15d, r15d              // rec_depth = 0
    xor ecx, ecx                // i = 0
    mov r8d, dword [r14 + ct.ContractActivation.contract_idx]
    mov r9d, dword [r14 + ct.ContractActivation.tid]
    xor r10d, r10d              // best_prev_id = 0
    xor r11d, r11d              // best_prev_ptr = 0
.en_rec_lp:
    cmp ecx, dword [rbx + ct.ContractEngine.max_acts]
    jae .en_rec_done
    cmp ecx, r13d               // skip self
    je .en_rec_nx
    mov rax, rcx
    imul rax, ct.ContractActivation.SIZE
    add rax, qword [rbx + ct.ContractEngine.acts_buf]
    cmp dword [rax + ct.ContractActivation.active], 0
    je .en_rec_nx
    cmp dword [rax + ct.ContractActivation.tid], r9d
    jne .en_rec_nx
    // Same thread: track most recent activation (highest id)
    mov edx, dword [rax + ct.ContractActivation.id]
    cmp edx, r10d
    jbe .en_rec_chk_idx
    mov r10d, edx
    mov r11, rax
.en_rec_chk_idx:
    cmp dword [rax + ct.ContractActivation.contract_idx], r8d
    jne .en_rec_nx
    inc r15d
.en_rec_nx:
    inc ecx
    jmp .en_rec_lp
.en_rec_done:
    mov dword [r14 + ct.ContractActivation.rec_depth], r15d
    cmp r15, qword [rbx + ct.ContractEngine.stats + ct.ContractStats.max_recursion]
    jbe .en_tail_chk
    mov qword [rbx + ct.ContractEngine.stats + ct.ContractStats.max_recursion], r15

.en_tail_chk:
    test r11, r11
    jz .en_vec
    // Tail call if prev.ret_addr == ret_addr AND prev.entry_rsp == entry_rsp AND prev.entry_va != entry_va
    mov rcx, qword [r14 + ct.ContractActivation.ret_addr]
    cmp qword [r11 + ct.ContractActivation.ret_addr], rcx
    jne .en_vec
    mov rcx, qword [r14 + ct.ContractActivation.entry_rsp]
    cmp qword [r11 + ct.ContractActivation.entry_rsp], rcx
    jne .en_vec
    mov rcx, qword [r14 + ct.ContractActivation.entry_va]
    cmp qword [r11 + ct.ContractActivation.entry_va], rcx
    je .en_vec
    mov ecx, dword [r11 + ct.ContractActivation.id]
    mov dword [r14 + ct.ContractActivation.tail_parent_id], ecx
    inc qword [rbx + ct.ContractEngine.stats + ct.ContractStats.tail_calls]

.en_vec:
    // On AArch64, xmm_raw_ptr optionally points to A64FpSveSnap
    cmp dword [rbx + ct.ContractEngine.arch], ct.ARCH_AARCH64
    je .en_vec_a64

    // Unpack XSTATE if provided, else copy xmm_raw_ptr if provided
    mov rsi, qword [r12 + EntryParams.xstate_buf]
    test rsi, rsi
    jz .en_xmm_raw
    lea rdi, [r14 + ct.ContractActivation.entry_vec]
    mov rdx, qword [r12 + EntryParams.xstate_len]
    mov rcx, qword [r12 + EntryParams.xstate_layout]
    call unpack_xstate
    mov dword [r14 + ct.ContractActivation.vec_evid_flags], eax
    test eax, eax
    jz .en_finish
    mov dword [r14 + ct.ContractActivation.has_xstate], 1
    jmp .en_finish

.en_vec_a64:
    mov rsi, qword [r12 + EntryParams.xmm_raw_ptr]
    test rsi, rsi
    jz .en_finish
    mov eax, dword [rsi + ct.A64FpSveSnap.fpcr]
    mov dword [r14 + ct.ContractActivation.entry_fpcr], eax
    mov eax, dword [rsi + ct.A64FpSveSnap.fpsr]
    mov dword [r14 + ct.ContractActivation.entry_fpsr], eax
    mov eax, dword [rsi + ct.A64FpSveSnap.sve_vl]
    mov dword [r14 + ct.ContractActivation.entry_sve_vl], eax
    mov eax, dword [rsi + ct.A64FpSveSnap.evid]
    mov dword [r14 + ct.ContractActivation.vec_evid_flags], eax
    test eax, ct.EVID_A64_FP_FLAGS
    jz .en_a64_chk_vec
    mov dword [r14 + ct.ContractActivation.has_fp_flags], 1
.en_a64_chk_vec:
    test eax, ct.EVID_A64_SIMD | ct.EVID_A64_SVE
    jz .en_finish
    lea rdi, [r14 + ct.ContractActivation.entry_vec]
    add rsi, ct.A64FpSveSnap.vec
    mov edx, ct.VEC_SNAP_SIZE
    call mem.copy
    mov dword [r14 + ct.ContractActivation.has_xstate], 1
    jmp .en_finish

.en_xmm_raw:
    mov rsi, qword [r12 + EntryParams.xmm_raw_ptr]
    test rsi, rsi
    jz .en_finish
    lea rdi, [r14 + ct.ContractActivation.entry_vec + ct.VEC_XMM_OFF]
    mov edx, 256
    call mem.copy
    mov dword [r14 + ct.ContractActivation.has_xstate], 1
    mov dword [r14 + ct.ContractActivation.vec_evid_flags], ct.EVID_XSTATE_XMM

.en_finish:
    inc dword [rbx + ct.ContractEngine.active_cnt]
    inc qword [rbx + ct.ContractEngine.stats + ct.ContractStats.total_activations]
    mov eax, r13d               // return slot index

.en_ret:
    add rsp, 112
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// check_code_tier(rdi=eng, rsi=act_slot, rdx=code_buf, rcx=code_len, r8=base_va) -> rax=viol_cnt
// Decodes code_buf[0..code_len) and validates every instruction's CPU feature against contract req_cpu_tier.
check_code_tier:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 336                // [rsp+0..31] DecodeCtx, [rsp+32..287] Insn(256B), [rsp+288] allowed_tier, [rsp+296] viol_cnt, [rsp+304] arch

    mov rbx, rdi                // eng
    mov r12, rdx                // code_buf
    mov r13, rcx                // code_len
    mov r14, r8                 // base_va
    mov eax, dword [rbx + ct.ContractEngine.arch]
    mov dword [rsp + 304], eax

    call act_ptr             // rdi=eng, rsi=act_slot
    mov r15, rax                // ContractActivation*

    mov rax, qword [r15 + ct.ContractActivation.contract_ptr]
    mov rdi, qword [rax + sidecar.CT_REQ_TIER]
    mov esi, dword [rsp + 304]
    call expand_cpu_tier_arch
    mov qword [rsp + 288], rax  // allowed_tier
    mov qword [rsp + 296], 0    // viol_cnt

    xor ebx, ebx                // offset = 0
    cmp dword [rsp + 304], ct.ARCH_AARCH64
    je .cct_a64_lp

.cct_lp:
    cmp rbx, r13
    jae .cct_done
    // Setup X86DecodeCtx at [rsp+0]
    lea rax, [r12 + rbx]
    mov qword [rsp + t.X86DecodeCtx.bytes], rax
    mov rax, r13
    sub rax, rbx
    mov qword [rsp + t.X86DecodeCtx.avail], rax
    lea rax, [r14 + rbx]
    mov qword [rsp + t.X86DecodeCtx.address], rax
    mov byte  [rsp + t.X86DecodeCtx.mode], 64
    mov byte  [rsp + t.X86DecodeCtx.flags], 0
    mov word  [rsp + t.X86DecodeCtx.pad0], 0
    mov dword [rsp + t.X86DecodeCtx.pad1], 0

    mov rdi, rsp
    lea rsi, [rsp + 32]
    call x86dec.x86_decode
    test eax, eax               // t.X86_OK == 0
    jnz .cct_skip1

    movzx ecx, byte [rsp + 32 + t.X86Insn.length]
    test ecx, ecx
    jz .cct_skip1

    // Check feature vs allowed_tier
    mov edi, dword [rsp + 32 + t.X86Insn.feature]
    push rcx
    call x86_feat_to_tier
    pop rcx
    mov rdx, qword [rsp + 288]  // allowed_tier
    not rdx
    and rax, rdx
    jz .cct_adv

    // CPU tier violation!
    inc qword [rsp + 296]
    cmp dword [r15 + ct.ContractActivation.tier_viol_count], 0
    jne .cct_inc_tv
    lea rdx, [r14 + rbx]
    mov qword [r15 + ct.ContractActivation.first_tier_viol_pc], rdx
    mov dword [r15 + ct.ContractActivation.first_tier_viol_feat], eax
.cct_inc_tv:
    inc dword [r15 + ct.ContractActivation.tier_viol_count]

.cct_adv:
    add rbx, rcx
    jmp .cct_lp
.cct_skip1:
    inc rbx
    jmp .cct_lp

.cct_a64_lp:
    lea rax, [rbx + 4]
    cmp rax, r13
    ja .cct_done
    // Setup A64DecodeCtx at [rsp+0]
    lea rax, [r12 + rbx]
    mov qword [rsp + a64t.A64DecodeCtx.bytes], rax
    mov rax, r13
    sub rax, rbx
    mov qword [rsp + a64t.A64DecodeCtx.avail], rax
    lea rax, [r14 + rbx]
    mov qword [rsp + a64t.A64DecodeCtx.address], rax
    mov qword [rsp + a64t.A64DecodeCtx.features], 0

    mov rdi, rsp
    lea rsi, [rsp + 32]
    call a64dec.a64_decode
    test eax, eax               // a64t.A64_OK == 0
    jnz .cct_a64_nx

    mov rdi, qword [rsp + 32 + a64t.A64Insn.feature]
    call a64_feat_to_tier
    mov rdx, qword [rsp + 288]  // allowed_tier
    not rdx
    and rax, rdx
    jz .cct_a64_nx

    // AArch64 CPU tier violation!
    inc qword [rsp + 296]
    cmp dword [r15 + ct.ContractActivation.tier_viol_count], 0
    jne .cct_a64_tv
    lea rdx, [r14 + rbx]
    mov qword [r15 + ct.ContractActivation.first_tier_viol_pc], rdx
    mov dword [r15 + ct.ContractActivation.first_tier_viol_feat], eax
.cct_a64_tv:
    inc dword [r15 + ct.ContractActivation.tier_viol_count]

.cct_a64_nx:
    add rbx, 4
    jmp .cct_a64_lp

.cct_done:
    mov rax, qword [rsp + 296]
    add rsp, 336
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// on_step(rdi=eng, rsi=pc, rdx=rsp_val, rcx=insn_bytes, r8=insn_len)
// Updates exact min_rsp for all active activations; decodes instruction on top activation
// to check CPU tier and track defined output registers (GP + VEC).
on_step:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 320                // [rsp+0..31] DecodeCtx, [rsp+32..287] Insn(256B)

    mov rbx, rdi                // eng
    mov r12, rsi                // pc
    mov r13, rdx                // rsp_val
    mov r14, rcx                // insn_bytes
    mov r15, r8                 // insn_len

    mov ecx, dword [rbx + ct.ContractEngine.active_cnt]
    test ecx, ecx
    jz .os_done

    // Update min_rsp across all active activations (scan max_acts slots, track highest-id top)
    xor eax, eax
    xor r8d, r8d                // best_id = 0
    xor r9d, r9d                // best_act* = 0
    mov r10d, dword [rbx + ct.ContractEngine.max_acts]
    mov r11d, dword [rbx + ct.ContractEngine.cur_tid]
.os_min_lp:
    cmp eax, r10d
    jae .os_top
    mov rdx, rax
    imul rdx, ct.ContractActivation.SIZE
    add rdx, qword [rbx + ct.ContractEngine.acts_buf]
    cmp dword [rdx + ct.ContractActivation.active], 0
    je .os_min_nx
    cmp dword [rdx + ct.ContractActivation.tid], r11d
    jne .os_min_nx
    cmp r13, qword [rdx + ct.ContractActivation.min_rsp]
    jae .os_chk_top
    mov qword [rdx + ct.ContractActivation.min_rsp], r13
.os_chk_top:
    cmp dword [rdx + ct.ContractActivation.id], r8d
    jbe .os_min_nx
    mov r8d, dword [rdx + ct.ContractActivation.id]
    mov r9, rdx
.os_min_nx:
    inc eax
    jmp .os_min_lp

.os_top:
    test r9, r9
    jz .os_done
    mov r13, r9                 // top ContractActivation*
    inc qword [r13 + ct.ContractActivation.insn_count]

    // Decode instruction if bytes provided
    test r14, r14
    jz .os_done
    test r15, r15
    jz .os_done

    cmp dword [rbx + ct.ContractEngine.arch], ct.ARCH_AARCH64
    je .os_a64

    mov qword [rsp + t.X86DecodeCtx.bytes], r14
    mov qword [rsp + t.X86DecodeCtx.avail], r15
    mov qword [rsp + t.X86DecodeCtx.address], r12
    mov byte  [rsp + t.X86DecodeCtx.mode], 64
    mov byte  [rsp + t.X86DecodeCtx.flags], 0
    mov word  [rsp + t.X86DecodeCtx.pad0], 0
    mov dword [rsp + t.X86DecodeCtx.pad1], 0

    mov rdi, rsp
    lea rsi, [rsp + 32]
    call x86dec.x86_decode
    cmp eax, t.X86_OK
    jne .os_done

    // 1. Check CPU tier against top activation's contract
    mov rax, qword [r13 + ct.ContractActivation.contract_ptr]
    mov rdi, qword [rax + sidecar.CT_REQ_TIER]
    call expand_cpu_tier
    mov rdx, rax                // allowed_tier
    mov edi, dword [rsp + 32 + t.X86Insn.feature]
    push rdx
    call x86_feat_to_tier
    pop rdx
    not rdx
    and rax, rdx
    jz .os_defs

    cmp dword [r13 + ct.ContractActivation.tier_viol_count], 0
    jne .os_tv_inc
    mov qword [r13 + ct.ContractActivation.first_tier_viol_pc], r12
    mov dword [r13 + ct.ContractActivation.first_tier_viol_feat], eax
.os_tv_inc:
    inc dword [r13 + ct.ContractActivation.tier_viol_count]

.os_defs:
    // 2. Track written GP / VEC registers for output definedness
    movzx eax, word [rsp + 32 + t.X86Insn.mnemonic]
    cmp eax, tbl.MN_VZEROUPPER
    je .os_vzeroupper
    cmp eax, tbl.MN_VZEROALL
    je .os_vzeroall
    // In Intel operand order, operand 0 is destination for non-CF, non-CMP/TEST/PUSH instructions.
    movzx ecx, byte [rsp + 32 + t.X86Insn.op_count]
    test ecx, ecx
    jz .os_done
    cmp byte [rsp + 32 + t.X86Insn.cf_class], t.CF_NONE
    jne .os_done
    // Exclude non-writing 1-byte opcodes: cmp (38..3D), test (84..85, A8..A9), push (50..57)
    cmp byte [rsp + 32 + t.X86Insn.opcode_map], t.MAP_1B
    jne .os_op0_wr
    movzx eax, byte [rsp + 32 + t.X86Insn.opcode]
    cmp eax, 0x38
    jb .os_chk_push
    cmp eax, 0x3D
    jbe .os_done
.os_chk_push:
    cmp eax, 0x50
    jb .os_chk_test
    cmp eax, 0x57
    jbe .os_done
.os_chk_test:
    cmp eax, 0x84
    je .os_done
    cmp eax, 0x85
    je .os_done
    cmp eax, 0xA8
    je .os_done
    cmp eax, 0xA9
    je .os_done

.os_op0_wr:
    lea rsi, [rsp + 32 + t.X86Insn.operands]
    cmp byte [rsi + t.X86Operand.kind], t.OP_REG
    jne .os_done
    movzx edi, byte [rsi + t.X86Operand.reg_class]
    movzx edx, byte [rsi + t.X86Operand.reg_id]
    cmp edi, t.RC_GP
    je .os_def_gp
    cmp edi, t.RC_XMM
    je .os_def_vec
    cmp edi, t.RC_YMM
    je .os_def_vec
    cmp edi, t.RC_ZMM
    je .os_def_vec
    jmp .os_done
.os_def_gp:
    cmp edx, 16
    jae .os_done
    bts qword [r13 + ct.ContractActivation.def_gp_mask], rdx
    jmp .os_done
.os_vzeroupper:
    mov rax, 0x0000FFFF00000000
    jmp .os_vzero_def
.os_vzeroall:
    mov rax, 0x0000FFFF0000FFFF
.os_vzero_def:
    or qword [r13 + ct.ContractActivation.def_vec_mask], rax
    jmp .os_done

.os_def_vec:
    cmp edx, 32
    jae .os_done
    bts qword [r13 + ct.ContractActivation.def_vec_mask], rdx
    cmp edx, 16
    jae .os_done
    cmp edi, t.RC_YMM
    je .os_def_upper
    cmp edi, t.RC_ZMM
    je .os_def_upper
    test dword [rsp + 32 + t.X86Insn.prefixes], t.PFX_VEX2 | t.PFX_VEX3 | t.PFX_EVEX
    jz .os_done
.os_def_upper:
    lea rax, [rdx + 32]
    bts qword [r13 + ct.ContractActivation.def_vec_mask], rax
    jmp .os_done

.os_a64:
    cmp r15, 4
    jb .os_done
    mov qword [rsp + a64t.A64DecodeCtx.bytes], r14
    mov qword [rsp + a64t.A64DecodeCtx.avail], r15
    mov qword [rsp + a64t.A64DecodeCtx.address], r12
    mov qword [rsp + a64t.A64DecodeCtx.features], 0

    mov rdi, rsp
    lea rsi, [rsp + 32]
    call a64dec.a64_decode
    cmp eax, a64t.A64_OK
    jne .os_done

    // 1. Check AArch64 CPU tier against top activation's contract
    mov rax, qword [r13 + ct.ContractActivation.contract_ptr]
    mov rdi, qword [rax + sidecar.CT_REQ_TIER]
    mov esi, ct.ARCH_AARCH64
    call expand_cpu_tier_arch
    mov rdx, rax                // allowed_tier
    mov rdi, qword [rsp + 32 + a64t.A64Insn.feature]
    push rdx
    call a64_feat_to_tier
    pop rdx
    not rdx
    and rax, rdx
    jz .os_a64_defs

    cmp dword [r13 + ct.ContractActivation.tier_viol_count], 0
    jne .os_a64_tv_inc
    mov qword [r13 + ct.ContractActivation.first_tier_viol_pc], r12
    mov dword [r13 + ct.ContractActivation.first_tier_viol_feat], eax
.os_a64_tv_inc:
    inc dword [r13 + ct.ContractActivation.tier_viol_count]

.os_a64_defs:
    // 2. Track written AArch64 GP (x0..x30) and VEC (b/h/s/d/q/v/z 0..31) outputs
    movzx eax, byte [rsp + 32 + a64t.A64Insn.cf_class]
    cmp eax, a64t.CF_BL
    je .os_a64_bl
    cmp eax, a64t.CF_BLR
    je .os_a64_bl
    test eax, eax
    jnz .os_done
    jmp .os_a64_noncf
.os_a64_bl:
    bts qword [r13 + ct.ContractActivation.def_gp_mask], 30
    jmp .os_done

.os_a64_noncf:
    movzx ecx, byte [rsp + 32 + a64t.A64Insn.op_count]
    test ecx, ecx
    jz .os_done
    // Stores do not define their register operand(s)
    test byte [rsp + 32 + a64t.A64Insn.mem_rw], a64t.ACC_WRITE
    jnz .os_done
    // Exclude compare/test mnemonics (no destination register written)
    movzx eax, word [rsp + 32 + a64t.A64Insn.mnemonic]
    cmp eax, a64tbl.MN_CMP
    je .os_done
    cmp eax, a64tbl.MN_CMN
    je .os_done
    cmp eax, a64tbl.MN_TST
    je .os_done
    cmp eax, a64tbl.MN_CCMN
    je .os_done
    cmp eax, a64tbl.MN_CCMP
    je .os_done
    cmp eax, a64tbl.MN_FCMP
    je .os_done
    cmp eax, a64tbl.MN_FCMPE
    je .os_done
    cmp eax, a64tbl.MN_FCCMP
    je .os_done
    cmp eax, a64tbl.MN_FCCMPE
    je .os_done

    // Check operand 0 (and operand 1 if pair load: mem_rw&ACC_READ && mem_attr&MA_PAIR)
    mov r8d, 1                  // def_op_cnt = 1
    test byte [rsp + 32 + a64t.A64Insn.mem_rw], a64t.ACC_READ
    jz .os_a64_op_lp_init
    test byte [rsp + 32 + a64t.A64Insn.mem_attr], a64t.MA_PAIR
    jz .os_a64_op_lp_init
    cmp ecx, 2
    jb .os_a64_op_lp_init
    mov r8d, 2
.os_a64_op_lp_init:
    xor r9d, r9d
.os_a64_op_lp:
    cmp r9d, r8d
    jae .os_done
    mov rax, r9
    imul rax, a64t.A64Operand.SIZE
    lea rsi, [rsp + 32 + a64t.A64Insn.operands + rax]
    movzx eax, byte [rsi + a64t.A64Operand.kind]
    cmp eax, a64t.OP_VLIST
    je .os_a64_vlist
    cmp eax, a64t.OP_REG
    jne .os_a64_op_nx
    movzx edi, byte [rsi + a64t.A64Operand.reg_class]
    movzx edx, byte [rsi + a64t.A64Operand.reg_id]
    cmp edi, a64t.RC_X
    je .os_a64_gp
    cmp edi, a64t.RC_W
    je .os_a64_gp
    cmp edi, a64t.RC_XSP
    je .os_a64_gp
    cmp edi, a64t.RC_WSP
    je .os_a64_gp
    cmp edi, a64t.RC_B
    jb .os_a64_op_nx
    cmp edi, a64t.RC_Z
    ja .os_a64_op_nx
    cmp edx, 32
    jae .os_a64_op_nx
    bts qword [r13 + ct.ContractActivation.def_vec_mask], rdx
    jmp .os_a64_op_nx
.os_a64_gp:
    cmp edx, 31                 // exclude XZR/WZR/SP (31)
    jae .os_a64_op_nx
    bts qword [r13 + ct.ContractActivation.def_gp_mask], rdx
    jmp .os_a64_op_nx
.os_a64_vlist:
    movzx edx, byte [rsi + a64t.A64Operand.reg_id]
    movzx ecx, byte [rsi + a64t.A64Operand.lane]
    test ecx, ecx
    jz .os_a64_op_nx
    cmp ecx, 4
    jbe .os_a64_vl_lp
    mov ecx, 4
.os_a64_vl_lp:
    and edx, 31
    bts qword [r13 + ct.ContractActivation.def_vec_mask], rdx
    inc edx
    dec ecx
    jnz .os_a64_vl_lp
.os_a64_op_nx:
    inc r9d
    jmp .os_a64_op_lp

.os_done:
    add rsp, 320
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// _ct_check_single_exit(rdi=eng, rsi=ContractActivation*, rdx=ExitParams*, rcx=exit_vec_2048B_or_0) -> rax=viol_cnt
_ct_check_single_exit:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 160                // [rsp+0..95] ContractFinding, [rsp+96] viol_cnt, [rsp+104] exit_vec, [rsp+112] evid_flags, [rsp+120] contract_ptr

    mov rbx, rdi                // eng
    mov r12, rsi                // act
    mov r13, rdx                // ExitParams*
    mov qword [rsp + 104], rcx  // exit_vec_2048B
    mov qword [rsp + 96], 0     // viol_cnt = 0

    mov r14, qword [r12 + ct.ContractActivation.contract_ptr]
    mov qword [rsp + 120], r14

    // Compute base evidence flags
    mov eax, ct.EVID_ENTRY_EXIT
    cmp dword [r12 + ct.ContractActivation.mode_exact], 0
    je .cse_ev_live
    mov eax, ct.EVID_EXACT_TRACE | ct.EVID_DATAFLOW_OUT | ct.EVID_DECODED_TIER
    jmp .cse_ev_vec
.cse_ev_live:
    or eax, ct.EVID_DECODED_TIER
    cmp dword [r13 + ExitParams.poison_valid], 0
    je .cse_ev_vec
    or eax, ct.EVID_POISON_LB
.cse_ev_vec:
    or eax, dword [r12 + ct.ContractActivation.vec_evid_flags]
    mov dword [rsp + 112], eax

    // 1. Check NORETURN violation
    cmp dword [r12 + ct.ContractActivation.is_noreturn], 0
    je .cse_gp
    inc qword [rsp + 96]
    mov rdi, rsp
    mov esi, ct.ContractFinding.SIZE
    call mem.zero
    mov eax, dword [r12 + ct.ContractActivation.id]
    mov dword [rsp + ct.ContractFinding.act_id], eax
    mov eax, dword [r12 + ct.ContractActivation.sym_id]
    mov dword [rsp + ct.ContractFinding.sym_id], eax
    mov eax, dword [r12 + ct.ContractActivation.contract_idx]
    mov dword [rsp + ct.ContractFinding.contract_idx], eax
    mov dword [rsp + ct.ContractFinding.status], ct.STATUS_VIOLATION
    mov dword [rsp + ct.ContractFinding.viol_kind], ct.VIOL_NORETURN_RETURNED
    mov eax, dword [rsp + 112]
    mov dword [rsp + ct.ContractFinding.evid_flags], eax
    mov rax, qword [r13 + ExitParams.exit_pc]
    mov qword [rsp + ct.ContractFinding.pc], rax
    mov qword [rsp + ct.ContractFinding.contract_ptr], r14
    mov rax, qword [r12 + ct.ContractActivation.entry_va]
    mov qword [rsp + ct.ContractFinding.entry_va], rax
    mov rdi, rbx
    mov rsi, rsp
    call add_finding

.cse_gp:
    // 2. Check GP preservation (x86-64: 0..15 excl out|clob|RSP(4); AArch64: 0..30 excl out|clob)
    mov r15, qword [r14 + sidecar.CT_OUT_GP]
    or r15, qword [r14 + sidecar.CT_CLOB_GP]
    cmp dword [rbx + ct.ContractEngine.arch], ct.ARCH_AARCH64
    je .cse_gp_a64
    bts r15, 4                  // RSP checked via stack_net on x86-64
    mov qword [rsp + 136], 16   // gp_limit = 16
    jmp .cse_gp_init
.cse_gp_a64:
    mov qword [rsp + 136], 31   // gp_limit = 31 (x0..x30; SP is index 31 checked via stack_net)
.cse_gp_init:
    mov qword [rsp + 128], 0    // reg_idx = 0
.cse_gp_lp:
    mov rcx, qword [rsp + 128]
    cmp rcx, qword [rsp + 136]
    jae .cse_vec
    bt r15, rcx
    jc .cse_gp_nx
    mov r8, qword [r12 + ct.ContractActivation.entry_gp + rcx * 8]
    mov rax, qword [r13 + ExitParams.gp_ptr]
    mov r9, qword [rax + rcx * 8]
    cmp r8, r9
    je .cse_gp_nx
    // GP clobber violation!
    inc qword [rsp + 96]
    push r8
    push r9
    mov rdi, rsp
    add rdi, 16
    mov esi, ct.ContractFinding.SIZE
    call mem.zero
    pop r9
    pop r8
    mov rcx, qword [rsp + 128]
    mov eax, dword [r12 + ct.ContractActivation.id]
    mov dword [rsp + ct.ContractFinding.act_id], eax
    mov eax, dword [r12 + ct.ContractActivation.sym_id]
    mov dword [rsp + ct.ContractFinding.sym_id], eax
    mov eax, dword [r12 + ct.ContractActivation.contract_idx]
    mov dword [rsp + ct.ContractFinding.contract_idx], eax
    mov dword [rsp + ct.ContractFinding.status], ct.STATUS_VIOLATION
    mov dword [rsp + ct.ContractFinding.viol_kind], ct.VIOL_GP_CLOBBER
    mov eax, dword [rsp + 112]
    mov dword [rsp + ct.ContractFinding.evid_flags], eax
    mov dword [rsp + ct.ContractFinding.reg_id], ecx
    mov rax, qword [r13 + ExitParams.exit_pc]
    mov qword [rsp + ct.ContractFinding.pc], rax
    mov qword [rsp + ct.ContractFinding.expected], r8
    mov qword [rsp + ct.ContractFinding.actual], r9
    mov qword [rsp + ct.ContractFinding.contract_ptr], r14
    mov rax, qword [r12 + ct.ContractActivation.entry_va]
    mov qword [rsp + ct.ContractFinding.entry_va], rax
    mov rdi, rbx
    mov rsi, rsp
    call add_finding
.cse_gp_nx:
    inc qword [rsp + 128]
    jmp .cse_gp_lp

.cse_vec:
    // 3. Check SIMD preservation (x86-64 XMM/YMM/ZMM or AArch64 v0..v31 / d8..d15 / SVE Z+P)
    cmp dword [r12 + ct.ContractActivation.has_xstate], 0
    je .cse_flags
    mov rax, qword [rsp + 104]  // exit_vec_2048B
    test rax, rax
    jz .cse_flags

    mov r15, qword [r14 + sidecar.CT_OUT_VEC]
    or r15, qword [r14 + sidecar.CT_CLOB_VEC]
    cmp dword [rbx + ct.ContractEngine.arch], ct.ARCH_AARCH64
    je .cse_vec_a64
    mov qword [rsp + 128], 0    // vec_idx = 0..15
.cse_vec_lp:
    mov rcx, qword [rsp + 128]
    cmp rcx, 16
    jae .cse_vec16
    bt r15, rcx
    jc .cse_chk_ymm

    // Check XMM (16 bytes at +0 + rcx*16)
    mov rdx, rcx
    shl rdx, 4
    mov rsi, qword [rsp + 104]
    mov r8, qword [r12 + ct.ContractActivation.entry_vec + ct.VEC_XMM_OFF + rdx]
    mov r9, qword [rsi + ct.VEC_XMM_OFF + rdx]
    mov r10, qword [r12 + ct.ContractActivation.entry_vec + ct.VEC_XMM_OFF + rdx + 8]
    mov r11, qword [rsi + ct.VEC_XMM_OFF + rdx + 8]
    cmp r8, r9
    jne .cse_xmm_viol
    cmp r10, r11
    jne .cse_xmm_viol
    jmp .cse_chk_ymm

.cse_xmm_viol:
    mov qword [rsp + 136], r8
    mov qword [rsp + 144], r9
    mov qword [rsp + 152], r10
    push r11
    inc qword [rsp + 96 + 8]
    lea rdi, [rsp + 8]
    mov esi, ct.ContractFinding.SIZE
    call mem.zero
    pop r11
    mov rcx, qword [rsp + 128]
    mov eax, dword [r12 + ct.ContractActivation.id]
    mov dword [rsp + ct.ContractFinding.act_id], eax
    mov eax, dword [r12 + ct.ContractActivation.sym_id]
    mov dword [rsp + ct.ContractFinding.sym_id], eax
    mov eax, dword [r12 + ct.ContractActivation.contract_idx]
    mov dword [rsp + ct.ContractFinding.contract_idx], eax
    mov dword [rsp + ct.ContractFinding.status], ct.STATUS_VIOLATION
    mov dword [rsp + ct.ContractFinding.viol_kind], ct.VIOL_VEC_CLOBBER
    mov eax, dword [rsp + 112]
    mov dword [rsp + ct.ContractFinding.evid_flags], eax
    mov dword [rsp + ct.ContractFinding.reg_id], ecx
    mov dword [rsp + ct.ContractFinding.vec_width], ct.VEC_W_XMM
    mov rax, qword [r13 + ExitParams.exit_pc]
    mov qword [rsp + ct.ContractFinding.pc], rax
    mov rax, qword [rsp + 136]
    mov qword [rsp + ct.ContractFinding.expected], rax
    mov rax, qword [rsp + 144]
    mov qword [rsp + ct.ContractFinding.actual], rax
    mov rax, qword [rsp + 152]
    mov qword [rsp + ct.ContractFinding.expected_hi], rax
    mov qword [rsp + ct.ContractFinding.actual_hi], r11
    mov qword [rsp + ct.ContractFinding.contract_ptr], r14
    mov rax, qword [r12 + ct.ContractActivation.entry_va]
    mov qword [rsp + ct.ContractFinding.entry_va], rax
    mov rdi, rbx
    mov rsi, rsp
    call add_finding
    jmp .cse_chk_ymm

.cse_chk_ymm:
    mov rcx, qword [rsp + 128]
    lea rdx, [rcx + 32]
    bt r15, rdx
    jc .cse_vec_nx
    test dword [rsp + 112], ct.EVID_XSTATE_YMM
    jz .cse_chk_zmm
    mov rdx, rcx
    shl rdx, 4
    mov rsi, qword [rsp + 104]
    mov r8, qword [r12 + ct.ContractActivation.entry_vec + ct.VEC_YMM_HI_OFF + rdx]
    mov r9, qword [rsi + ct.VEC_YMM_HI_OFF + rdx]
    mov r10, qword [r12 + ct.ContractActivation.entry_vec + ct.VEC_YMM_HI_OFF + rdx + 8]
    mov r11, qword [rsi + ct.VEC_YMM_HI_OFF + rdx + 8]
    cmp r8, r9
    jne .cse_ymm_viol
    cmp r10, r11
    jne .cse_ymm_viol
    jmp .cse_chk_zmm

.cse_ymm_viol:
    mov qword [rsp + 136], r8
    mov qword [rsp + 144], r9
    mov qword [rsp + 152], r10
    push r11
    inc qword [rsp + 96 + 8]
    lea rdi, [rsp + 8]
    mov esi, ct.ContractFinding.SIZE
    call mem.zero
    pop r11
    mov rcx, qword [rsp + 128]
    mov eax, dword [r12 + ct.ContractActivation.id]
    mov dword [rsp + ct.ContractFinding.act_id], eax
    mov eax, dword [r12 + ct.ContractActivation.sym_id]
    mov dword [rsp + ct.ContractFinding.sym_id], eax
    mov eax, dword [r12 + ct.ContractActivation.contract_idx]
    mov dword [rsp + ct.ContractFinding.contract_idx], eax
    mov dword [rsp + ct.ContractFinding.status], ct.STATUS_VIOLATION
    mov dword [rsp + ct.ContractFinding.viol_kind], ct.VIOL_VEC_CLOBBER
    mov eax, dword [rsp + 112]
    mov dword [rsp + ct.ContractFinding.evid_flags], eax
    mov dword [rsp + ct.ContractFinding.reg_id], ecx
    mov dword [rsp + ct.ContractFinding.vec_width], ct.VEC_W_YMM
    mov rax, qword [r13 + ExitParams.exit_pc]
    mov qword [rsp + ct.ContractFinding.pc], rax
    mov rax, qword [rsp + 136]
    mov qword [rsp + ct.ContractFinding.expected], rax
    mov rax, qword [rsp + 144]
    mov qword [rsp + ct.ContractFinding.actual], rax
    mov rax, qword [rsp + 152]
    mov qword [rsp + ct.ContractFinding.expected_hi], rax
    mov qword [rsp + ct.ContractFinding.actual_hi], r11
    mov qword [rsp + ct.ContractFinding.contract_ptr], r14
    mov rax, qword [r12 + ct.ContractActivation.entry_va]
    mov qword [rsp + ct.ContractFinding.entry_va], rax
    mov rdi, rbx
    mov rsi, rsp
    call add_finding
    jmp .cse_chk_zmm

.cse_chk_zmm:
    test dword [rsp + 112], ct.EVID_XSTATE_ZMM
    jz .cse_vec_nx
    mov rcx, qword [rsp + 128]
    mov rdx, rcx
    shl rdx, 5                  // * 32 bytes
    mov rsi, qword [rsp + 104]
    xor eax, eax
.cse_zmm_qw:
    cmp eax, 32
    jae .cse_vec_nx
    lea r10, [rdx + rax]
    mov r8, qword [r12 + ct.ContractActivation.entry_vec + ct.VEC_ZMM_HI_OFF + r10]
    mov r9, qword [rsi + ct.VEC_ZMM_HI_OFF + r10]
    cmp r8, r9
    jne .cse_zmm_viol
    add eax, 8
    jmp .cse_zmm_qw
.cse_zmm_viol:
    mov qword [rsp + 136], r8
    mov qword [rsp + 144], r9
    inc qword [rsp + 96]
    mov rdi, rsp
    mov esi, ct.ContractFinding.SIZE
    call mem.zero
    mov rcx, qword [rsp + 128]
    mov eax, dword [r12 + ct.ContractActivation.id]
    mov dword [rsp + ct.ContractFinding.act_id], eax
    mov eax, dword [r12 + ct.ContractActivation.sym_id]
    mov dword [rsp + ct.ContractFinding.sym_id], eax
    mov eax, dword [r12 + ct.ContractActivation.contract_idx]
    mov dword [rsp + ct.ContractFinding.contract_idx], eax
    mov dword [rsp + ct.ContractFinding.status], ct.STATUS_VIOLATION
    mov dword [rsp + ct.ContractFinding.viol_kind], ct.VIOL_VEC_CLOBBER
    mov eax, dword [rsp + 112]
    mov dword [rsp + ct.ContractFinding.evid_flags], eax
    mov dword [rsp + ct.ContractFinding.reg_id], ecx
    mov dword [rsp + ct.ContractFinding.vec_width], ct.VEC_W_ZMM
    mov rax, qword [r13 + ExitParams.exit_pc]
    mov qword [rsp + ct.ContractFinding.pc], rax
    mov rax, qword [rsp + 136]
    mov qword [rsp + ct.ContractFinding.expected], rax
    mov rax, qword [rsp + 144]
    mov qword [rsp + ct.ContractFinding.actual], rax
    mov qword [rsp + ct.ContractFinding.contract_ptr], r14
    mov rax, qword [r12 + ct.ContractActivation.entry_va]
    mov qword [rsp + ct.ContractFinding.entry_va], rax
    mov rdi, rbx
    mov rsi, rsp
    call add_finding

.cse_vec_nx:
    inc qword [rsp + 128]
    jmp .cse_vec_lp

.cse_vec16:
    // Check ZMM16..31 if ZMM evidence captured
    test dword [rsp + 112], ct.EVID_XSTATE_ZMM
    jz .cse_flags
    mov qword [rsp + 128], 16
.cse_v16_lp:
    mov rcx, qword [rsp + 128]
    cmp rcx, 32
    jae .cse_flags
    bt r15, rcx
    jc .cse_v16_nx
    lea rdx, [rcx - 16]
    shl rdx, 6                  // * 64 bytes
    mov rsi, qword [rsp + 104]
    xor eax, eax
.cse_v16_qw:
    cmp eax, 64
    jae .cse_v16_nx
    lea r10, [rdx + rax]
    mov r8, qword [r12 + ct.ContractActivation.entry_vec + ct.VEC_ZMM16_OFF + r10]
    mov r9, qword [rsi + ct.VEC_ZMM16_OFF + r10]
    cmp r8, r9
    jne .cse_v16_viol
    add eax, 8
    jmp .cse_v16_qw
.cse_v16_viol:
    mov qword [rsp + 136], r8
    mov qword [rsp + 144], r9
    inc qword [rsp + 96]
    mov rdi, rsp
    mov esi, ct.ContractFinding.SIZE
    call mem.zero
    mov rcx, qword [rsp + 128]
    mov eax, dword [r12 + ct.ContractActivation.id]
    mov dword [rsp + ct.ContractFinding.act_id], eax
    mov eax, dword [r12 + ct.ContractActivation.sym_id]
    mov dword [rsp + ct.ContractFinding.sym_id], eax
    mov eax, dword [r12 + ct.ContractActivation.contract_idx]
    mov dword [rsp + ct.ContractFinding.contract_idx], eax
    mov dword [rsp + ct.ContractFinding.status], ct.STATUS_VIOLATION
    mov dword [rsp + ct.ContractFinding.viol_kind], ct.VIOL_VEC_CLOBBER
    mov eax, dword [rsp + 112]
    mov dword [rsp + ct.ContractFinding.evid_flags], eax
    mov dword [rsp + ct.ContractFinding.reg_id], ecx
    mov dword [rsp + ct.ContractFinding.vec_width], ct.VEC_W_ZMM
    mov rax, qword [r13 + ExitParams.exit_pc]
    mov qword [rsp + ct.ContractFinding.pc], rax
    mov rax, qword [rsp + 136]
    mov qword [rsp + ct.ContractFinding.expected], rax
    mov rax, qword [rsp + 144]
    mov qword [rsp + ct.ContractFinding.actual], rax
    mov qword [rsp + ct.ContractFinding.contract_ptr], r14
    mov rax, qword [r12 + ct.ContractActivation.entry_va]
    mov qword [rsp + ct.ContractFinding.entry_va], rax
    mov rdi, rbx
    mov rsi, rsp
    call add_finding
.cse_v16_nx:
    inc qword [rsp + 128]
    jmp .cse_v16_lp

.cse_vec_a64:
    // AArch64 SIMD/FP v0..v31 + SVE z0..z31 upper lanes + p0..p15
    // r15 = CT_OUT_VEC | CT_CLOB_VEC
    mov qword [rsp + 128], 0    // vec_idx = 0..31
.cse_a64v_lp:
    mov rcx, qword [rsp + 128]
    cmp rcx, 32
    jae .cse_a64p_start
    bt r15, rcx
    jc .cse_a64v_nx             // declared in outputs or clobbers -> allowed

    mov rdx, rcx
    shl rdx, 4                  // * 16 bytes
    mov rsi, qword [rsp + 104]  // exit_vec
    mov r8, qword [r12 + ct.ContractActivation.entry_vec + ct.A64_V_OFF + rdx]
    mov r9, qword [rsi + ct.A64_V_OFF + rdx]

    // AAPCS64 d8..d15 (indices 8..15): callee-saved low 64 bits only!
    cmp rcx, 8
    jb .cse_a64v_full128
    cmp rcx, 15
    ja .cse_a64v_full128
    cmp r8, r9
    je .cse_a64v_nx
    mov qword [rsp + 136], r8
    mov qword [rsp + 144], r9
    mov qword [rsp + 152], ct.VEC_W_A64_D
    jmp .cse_a64v_emit

.cse_a64v_full128:
    mov r10, qword [r12 + ct.ContractActivation.entry_vec + ct.A64_V_OFF + rdx + 8]
    mov r11, qword [rsi + ct.A64_V_OFF + rdx + 8]
    cmp r8, r9
    jne .cse_a64v_128_viol
    cmp r10, r11
    jne .cse_a64v_128_viol

    // Check SVE Z upper lanes [16..vl-1] when SVE present and vl > 16
    test dword [rsp + 112], ct.EVID_A64_SVE
    jz .cse_a64v_nx
    cmp dword [r12 + ct.ContractActivation.entry_sve_vl], 16
    jbe .cse_a64v_nx
    mov r8, qword [r12 + ct.ContractActivation.entry_vec + ct.A64_Z_HASH_OFF + rcx * 8]
    mov r9, qword [rsi + ct.A64_Z_HASH_OFF + rcx * 8]
    cmp r8, r9
    je .cse_a64v_nx
    mov r8, qword [r12 + ct.ContractActivation.entry_vec + ct.A64_Z_HI64_OFF + rcx * 8]
    mov r9, qword [rsi + ct.A64_Z_HI64_OFF + rcx * 8]
    mov qword [rsp + 136], r8
    mov qword [rsp + 144], r9
    mov qword [rsp + 152], ct.VEC_W_SVE_Z
    jmp .cse_a64v_emit

.cse_a64v_128_viol:
    mov qword [rsp + 136], r8
    mov qword [rsp + 144], r9
    mov qword [rsp + 152], ct.VEC_W_A64_V

.cse_a64v_emit:
    inc qword [rsp + 96]
    mov rdi, rsp
    mov esi, ct.ContractFinding.SIZE
    call mem.zero
    mov rcx, qword [rsp + 128]
    mov eax, dword [r12 + ct.ContractActivation.id]
    mov dword [rsp + ct.ContractFinding.act_id], eax
    mov eax, dword [r12 + ct.ContractActivation.sym_id]
    mov dword [rsp + ct.ContractFinding.sym_id], eax
    mov eax, dword [r12 + ct.ContractActivation.contract_idx]
    mov dword [rsp + ct.ContractFinding.contract_idx], eax
    mov dword [rsp + ct.ContractFinding.status], ct.STATUS_VIOLATION
    mov dword [rsp + ct.ContractFinding.viol_kind], ct.VIOL_VEC_CLOBBER
    mov eax, dword [rsp + 112]
    mov dword [rsp + ct.ContractFinding.evid_flags], eax
    mov dword [rsp + ct.ContractFinding.reg_id], ecx
    mov eax, dword [rsp + 152]
    mov dword [rsp + ct.ContractFinding.vec_width], eax
    mov rax, qword [r13 + ExitParams.exit_pc]
    mov qword [rsp + ct.ContractFinding.pc], rax
    mov rax, qword [rsp + 136]
    mov qword [rsp + ct.ContractFinding.expected], rax
    mov rax, qword [rsp + 144]
    mov qword [rsp + ct.ContractFinding.actual], rax
    mov qword [rsp + ct.ContractFinding.contract_ptr], r14
    mov rax, qword [r12 + ct.ContractActivation.entry_va]
    mov qword [rsp + ct.ContractFinding.entry_va], rax
    mov rdi, rbx
    mov rsi, rsp
    call add_finding

.cse_a64v_nx:
    inc qword [rsp + 128]
    jmp .cse_a64v_lp

.cse_a64p_start:
    // Check SVE predicate registers P0..P15 when SVE state captured
    test dword [rsp + 112], ct.EVID_A64_SVE
    jz .cse_flags
    mov eax, dword [r12 + ct.ContractActivation.entry_sve_vl]
    shr eax, 3                  // pl_bytes = vl / 8
    cmp eax, 2
    jae .cse_a64p_pl_hi
    mov eax, 2
.cse_a64p_pl_hi:
    cmp eax, 32
    jbe .cse_a64p_pl_ok
    mov eax, 32
.cse_a64p_pl_ok:
    mov qword [rsp + 152], rax  // pl_bytes
    mov qword [rsp + 128], 0    // p_idx = 0..15
.cse_a64p_lp:
    mov rcx, qword [rsp + 128]
    cmp rcx, 16
    jae .cse_flags
    // P4..P15 are callee-saved in SVE PCS; P0..P3 checked only if contract declares no vector clobbers/outputs
    cmp rcx, 4
    jae .cse_a64p_chk_bit
    test r15, r15
    jnz .cse_a64p_nx
.cse_a64p_chk_bit:
    lea rdx, [rcx + 32]
    bt r15, rdx
    jc .cse_a64p_nx

    mov rdx, rcx
    shl rdx, 5                  // * 32 bytes
    mov rsi, qword [rsp + 104]
    mov r10, qword [rsp + 152]  // pl_bytes
    xor eax, eax
.cse_a64p_cmp:
    cmp rax, r10
    jae .cse_a64p_nx
    lea r11, [rdx + rax]
    mov r8b, byte [r12 + ct.ContractActivation.entry_vec + ct.A64_P_OFF + r11]
    mov r9b, byte [rsi + ct.A64_P_OFF + r11]
    cmp r8b, r9b
    jne .cse_a64p_viol
    inc rax
    jmp .cse_a64p_cmp

.cse_a64p_viol:
    mov r8, qword [r12 + ct.ContractActivation.entry_vec + ct.A64_P_OFF + rdx]
    mov r9, qword [rsi + ct.A64_P_OFF + rdx]
    mov qword [rsp + 136], r8
    mov qword [rsp + 144], r9
    inc qword [rsp + 96]
    mov rdi, rsp
    mov esi, ct.ContractFinding.SIZE
    call mem.zero
    mov rcx, qword [rsp + 128]
    mov eax, dword [r12 + ct.ContractActivation.id]
    mov dword [rsp + ct.ContractFinding.act_id], eax
    mov eax, dword [r12 + ct.ContractActivation.sym_id]
    mov dword [rsp + ct.ContractFinding.sym_id], eax
    mov eax, dword [r12 + ct.ContractActivation.contract_idx]
    mov dword [rsp + ct.ContractFinding.contract_idx], eax
    mov dword [rsp + ct.ContractFinding.status], ct.STATUS_VIOLATION
    mov dword [rsp + ct.ContractFinding.viol_kind], ct.VIOL_VEC_CLOBBER
    mov eax, dword [rsp + 112]
    mov dword [rsp + ct.ContractFinding.evid_flags], eax
    mov dword [rsp + ct.ContractFinding.reg_id], ecx
    mov dword [rsp + ct.ContractFinding.vec_width], ct.VEC_W_SVE_P
    mov rax, qword [r13 + ExitParams.exit_pc]
    mov qword [rsp + ct.ContractFinding.pc], rax
    mov rax, qword [rsp + 136]
    mov qword [rsp + ct.ContractFinding.expected], rax
    mov rax, qword [rsp + 144]
    mov qword [rsp + ct.ContractFinding.actual], rax
    mov qword [rsp + ct.ContractFinding.contract_ptr], r14
    mov rax, qword [r12 + ct.ContractActivation.entry_va]
    mov qword [rsp + ct.ContractFinding.entry_va], rax
    mov rdi, rbx
    mov rsi, rsp
    call add_finding

.cse_a64p_nx:
    inc qword [rsp + 128]
    jmp .cse_a64p_lp

.cse_flags:
    // 4. Check flags contract (if !(CT_FLAGS & CT_F_CLOB_FLAGS))
    mov eax, dword [r14 + sidecar.CT_FLAGS]
    test eax, ct.F_CLOB_FLAGS
    jnz .cse_fp_flags
    mov ecx, ct.RFLAGS_CONTRACT_MASK
    cmp dword [rbx + ct.ContractEngine.arch], ct.ARCH_AARCH64
    jne .cse_fl_cmp
    mov ecx, ct.A64_NZCV_MASK
.cse_fl_cmp:
    mov r8, qword [r12 + ct.ContractActivation.entry_rflags]
    mov r9, qword [r13 + ExitParams.rflags]
    mov rax, r8
    xor rax, r9
    and rax, rcx
    jz .cse_fp_flags

    // Flags clobber violation!
    inc qword [rsp + 96]
    mov qword [rsp + 136], r8
    mov qword [rsp + 144], r9
    mov qword [rsp + 152], rcx  // save flags mask
    mov rdi, rsp
    mov esi, ct.ContractFinding.SIZE
    call mem.zero
    mov eax, dword [r12 + ct.ContractActivation.id]
    mov dword [rsp + ct.ContractFinding.act_id], eax
    mov eax, dword [r12 + ct.ContractActivation.sym_id]
    mov dword [rsp + ct.ContractFinding.sym_id], eax
    mov eax, dword [r12 + ct.ContractActivation.contract_idx]
    mov dword [rsp + ct.ContractFinding.contract_idx], eax
    mov dword [rsp + ct.ContractFinding.status], ct.STATUS_VIOLATION
    mov dword [rsp + ct.ContractFinding.viol_kind], ct.VIOL_FLAGS_CLOBBER
    mov eax, dword [rsp + 112]
    mov dword [rsp + ct.ContractFinding.evid_flags], eax
    mov rax, qword [r13 + ExitParams.exit_pc]
    mov qword [rsp + ct.ContractFinding.pc], rax
    mov rcx, qword [rsp + 152]
    mov rax, qword [rsp + 136]
    and rax, rcx
    mov qword [rsp + ct.ContractFinding.expected], rax
    mov rax, qword [rsp + 144]
    and rax, rcx
    mov qword [rsp + ct.ContractFinding.actual], rax
    mov qword [rsp + ct.ContractFinding.contract_ptr], r14
    mov rax, qword [r12 + ct.ContractActivation.entry_va]
    mov qword [rsp + ct.ContractFinding.entry_va], rax
    mov rdi, rbx
    mov rsi, rsp
    call add_finding

.cse_fp_flags:
    // 4b. AArch64 FPCR (always callee-saved per AAPCS64) and FPSR (governed by CT_F_CLOB_FLAGS)
    cmp dword [rbx + ct.ContractEngine.arch], ct.ARCH_AARCH64
    jne .cse_snet
    cmp dword [r12 + ct.ContractActivation.has_fp_flags], 0
    je .cse_snet
    mov rsi, qword [r13 + ExitParams.xmm_raw_ptr]
    test rsi, rsi
    jz .cse_snet
    test dword [rsi + ct.A64FpSveSnap.evid], ct.EVID_A64_FP_FLAGS
    jz .cse_snet

    // Check FPCR (callee-saved control register)
    mov r8d, dword [r12 + ct.ContractActivation.entry_fpcr]
    mov r9d, dword [rsi + ct.A64FpSveSnap.fpcr]
    cmp r8d, r9d
    je .cse_chk_fpsr
    inc qword [rsp + 96]
    mov qword [rsp + 136], r8
    mov qword [rsp + 144], r9
    mov rdi, rsp
    mov esi, ct.ContractFinding.SIZE
    call mem.zero
    mov eax, dword [r12 + ct.ContractActivation.id]
    mov dword [rsp + ct.ContractFinding.act_id], eax
    mov eax, dword [r12 + ct.ContractActivation.sym_id]
    mov dword [rsp + ct.ContractFinding.sym_id], eax
    mov eax, dword [r12 + ct.ContractActivation.contract_idx]
    mov dword [rsp + ct.ContractFinding.contract_idx], eax
    mov dword [rsp + ct.ContractFinding.status], ct.STATUS_VIOLATION
    mov dword [rsp + ct.ContractFinding.viol_kind], ct.VIOL_FPCR_CLOBBER
    mov eax, dword [rsp + 112]
    mov dword [rsp + ct.ContractFinding.evid_flags], eax
    mov rax, qword [r13 + ExitParams.exit_pc]
    mov qword [rsp + ct.ContractFinding.pc], rax
    mov rax, qword [rsp + 136]
    mov qword [rsp + ct.ContractFinding.expected], rax
    mov rax, qword [rsp + 144]
    mov qword [rsp + ct.ContractFinding.actual], rax
    mov qword [rsp + ct.ContractFinding.contract_ptr], r14
    mov rax, qword [r12 + ct.ContractActivation.entry_va]
    mov qword [rsp + ct.ContractFinding.entry_va], rax
    mov rdi, rbx
    mov rsi, rsp
    call add_finding

.cse_chk_fpsr:
    test dword [r14 + sidecar.CT_FLAGS], ct.F_CLOB_FLAGS
    jnz .cse_snet
    mov rsi, qword [r13 + ExitParams.xmm_raw_ptr]
    mov r8d, dword [r12 + ct.ContractActivation.entry_fpsr]
    mov r9d, dword [rsi + ct.A64FpSveSnap.fpsr]
    mov eax, r8d
    xor eax, r9d
    and eax, ct.A64_FPSR_MASK
    jz .cse_snet
    inc qword [rsp + 96]
    and r8d, ct.A64_FPSR_MASK
    and r9d, ct.A64_FPSR_MASK
    mov qword [rsp + 136], r8
    mov qword [rsp + 144], r9
    mov rdi, rsp
    mov esi, ct.ContractFinding.SIZE
    call mem.zero
    mov eax, dword [r12 + ct.ContractActivation.id]
    mov dword [rsp + ct.ContractFinding.act_id], eax
    mov eax, dword [r12 + ct.ContractActivation.sym_id]
    mov dword [rsp + ct.ContractFinding.sym_id], eax
    mov eax, dword [r12 + ct.ContractActivation.contract_idx]
    mov dword [rsp + ct.ContractFinding.contract_idx], eax
    mov dword [rsp + ct.ContractFinding.status], ct.STATUS_VIOLATION
    mov dword [rsp + ct.ContractFinding.viol_kind], ct.VIOL_FPSR_CLOBBER
    mov eax, dword [rsp + 112]
    mov dword [rsp + ct.ContractFinding.evid_flags], eax
    mov rax, qword [r13 + ExitParams.exit_pc]
    mov qword [rsp + ct.ContractFinding.pc], rax
    mov rax, qword [rsp + 136]
    mov qword [rsp + ct.ContractFinding.expected], rax
    mov rax, qword [rsp + 144]
    mov qword [rsp + ct.ContractFinding.actual], rax
    mov qword [rsp + ct.ContractFinding.contract_ptr], r14
    mov rax, qword [r12 + ct.ContractActivation.entry_va]
    mov qword [rsp + ct.ContractFinding.entry_va], rax
    mov rdi, rbx
    mov rsi, rsp
    call add_finding

.cse_snet:
    // 5. Check stack_net (if CT_FLAGS & CT_F_HAS_STACK_NET)
    mov eax, dword [r14 + sidecar.CT_FLAGS]
    test eax, ct.F_HAS_STACK_NET
    jz .cse_smax
    mov rax, qword [r13 + ExitParams.gp_ptr]
    cmp dword [rbx + ct.ContractEngine.arch], ct.ARCH_AARCH64
    je .cse_snet_a64
    mov r8, qword [rax + 4*8]   // exit_rsp (x86-64)
    mov r9, qword [r12 + ct.ContractActivation.entry_rsp]
    add r9, 8
    sub r8, r9                  // actual_stack_net = exit_rsp - (entry_rsp + 8)
    jmp .cse_snet_cmp
.cse_snet_a64:
    mov r8, qword [rax + 31*8]  // exit_sp (AArch64; bl does not push onto stack)
    mov r9, qword [r12 + ct.ContractActivation.entry_rsp]
    sub r8, r9                  // actual_stack_net = exit_sp - entry_sp
.cse_snet_cmp:
    mov r9, qword [r14 + sidecar.CT_STACK_NET]
    cmp r8, r9
    je .cse_smax

    inc qword [rsp + 96]
    mov qword [rsp + 136], r9   // expected
    mov qword [rsp + 144], r8   // actual
    mov rdi, rsp
    mov esi, ct.ContractFinding.SIZE
    call mem.zero
    mov eax, dword [r12 + ct.ContractActivation.id]
    mov dword [rsp + ct.ContractFinding.act_id], eax
    mov eax, dword [r12 + ct.ContractActivation.sym_id]
    mov dword [rsp + ct.ContractFinding.sym_id], eax
    mov eax, dword [r12 + ct.ContractActivation.contract_idx]
    mov dword [rsp + ct.ContractFinding.contract_idx], eax
    mov dword [rsp + ct.ContractFinding.status], ct.STATUS_VIOLATION
    mov dword [rsp + ct.ContractFinding.viol_kind], ct.VIOL_STACK_NET
    mov eax, dword [rsp + 112]
    mov dword [rsp + ct.ContractFinding.evid_flags], eax
    mov rax, qword [r13 + ExitParams.exit_pc]
    mov qword [rsp + ct.ContractFinding.pc], rax
    mov rax, qword [rsp + 136]
    mov qword [rsp + ct.ContractFinding.expected], rax
    mov rax, qword [rsp + 144]
    mov qword [rsp + ct.ContractFinding.actual], rax
    mov qword [rsp + ct.ContractFinding.contract_ptr], r14
    mov rax, qword [r12 + ct.ContractActivation.entry_va]
    mov qword [rsp + ct.ContractFinding.entry_va], rax
    mov rdi, rbx
    mov rsi, rsp
    call add_finding

.cse_smax:
    // 6. Check stack_max (if CT_FLAGS & CT_F_HAS_STACK_MAX)
    mov eax, dword [r14 + sidecar.CT_FLAGS]
    test eax, ct.F_HAS_STACK_MAX
    jz .cse_tier
    mov r9, qword [r14 + sidecar.CT_STACK_MAX]
    cmp dword [r12 + ct.ContractActivation.mode_exact], 0
    je .cse_smax_live
    // Exact trace mode: peak = entry_rsp - min_rsp
    mov r8, qword [r12 + ct.ContractActivation.entry_rsp]
    sub r8, qword [r12 + ct.ContractActivation.min_rsp]
    jmp .cse_smax_cmp
.cse_smax_live:
    // Live mode: lower bound from poison scan (if performed)
    cmp dword [r13 + ExitParams.poison_valid], 0
    je .cse_tier
    mov r8, qword [r13 + ExitParams.poison_used_bytes]
.cse_smax_cmp:
    cmp r8, r9
    jle .cse_tier

    // stack_max exceeded!
    inc qword [rsp + 96]
    mov qword [rsp + 136], r9   // declared stack_max
    mov qword [rsp + 144], r8   // observed peak (exact or lower-bound)
    mov rdi, rsp
    mov esi, ct.ContractFinding.SIZE
    call mem.zero
    mov eax, dword [r12 + ct.ContractActivation.id]
    mov dword [rsp + ct.ContractFinding.act_id], eax
    mov eax, dword [r12 + ct.ContractActivation.sym_id]
    mov dword [rsp + ct.ContractFinding.sym_id], eax
    mov eax, dword [r12 + ct.ContractActivation.contract_idx]
    mov dword [rsp + ct.ContractFinding.contract_idx], eax
    mov dword [rsp + ct.ContractFinding.status], ct.STATUS_VIOLATION
    mov dword [rsp + ct.ContractFinding.viol_kind], ct.VIOL_STACK_MAX
    mov eax, dword [rsp + 112]
    mov dword [rsp + ct.ContractFinding.evid_flags], eax
    mov rax, qword [r13 + ExitParams.exit_pc]
    mov qword [rsp + ct.ContractFinding.pc], rax
    mov rax, qword [rsp + 136]
    mov qword [rsp + ct.ContractFinding.expected], rax
    mov rax, qword [rsp + 144]
    mov qword [rsp + ct.ContractFinding.actual], rax
    mov qword [rsp + ct.ContractFinding.contract_ptr], r14
    mov rax, qword [r12 + ct.ContractActivation.entry_va]
    mov qword [rsp + ct.ContractFinding.entry_va], rax
    mov rdi, rbx
    mov rsi, rsp
    call add_finding

.cse_tier:
    // 7. Check CPU tier violations collected during activation
    cmp dword [r12 + ct.ContractActivation.tier_viol_count], 0
    je .cse_out_def

    inc qword [rsp + 96]
    mov rdi, rsp
    mov esi, ct.ContractFinding.SIZE
    call mem.zero
    mov eax, dword [r12 + ct.ContractActivation.id]
    mov dword [rsp + ct.ContractFinding.act_id], eax
    mov eax, dword [r12 + ct.ContractActivation.sym_id]
    mov dword [rsp + ct.ContractFinding.sym_id], eax
    mov eax, dword [r12 + ct.ContractActivation.contract_idx]
    mov dword [rsp + ct.ContractFinding.contract_idx], eax
    mov dword [rsp + ct.ContractFinding.status], ct.STATUS_VIOLATION
    mov dword [rsp + ct.ContractFinding.viol_kind], ct.VIOL_CPU_TIER
    mov eax, dword [rsp + 112]
    mov dword [rsp + ct.ContractFinding.evid_flags], eax
    mov rax, qword [r12 + ct.ContractActivation.first_tier_viol_pc]
    mov qword [rsp + ct.ContractFinding.pc], rax
    mov rax, qword [r14 + sidecar.CT_REQ_TIER]
    mov qword [rsp + ct.ContractFinding.expected], rax
    mov eax, dword [r12 + ct.ContractActivation.first_tier_viol_feat]
    mov qword [rsp + ct.ContractFinding.actual], rax
    mov qword [rsp + ct.ContractFinding.contract_ptr], r14
    mov rax, qword [r12 + ct.ContractActivation.entry_va]
    mov qword [rsp + ct.ContractFinding.entry_va], rax
    mov rdi, rbx
    mov rsi, rsp
    call add_finding

.cse_out_def:
    // 8. Check output definedness (exact trace mode only — live snapshots cannot prove definedness)
    cmp dword [r12 + ct.ContractActivation.mode_exact], 0
    je .cse_summary
    mov r8, qword [r14 + sidecar.CT_OUT_GP]
    mov r9, qword [r12 + ct.ContractActivation.def_gp_mask]
    or r9, qword [r14 + sidecar.CT_IN_GP]
    not r9
    and r8, r9
    jz .cse_out_def_vec

    // First undefined output GP register
    bsf rcx, r8
    inc qword [rsp + 96]
    push rcx
    mov rdi, rsp
    add rdi, 8
    mov esi, ct.ContractFinding.SIZE
    call mem.zero
    pop rcx
    mov eax, dword [r12 + ct.ContractActivation.id]
    mov dword [rsp + ct.ContractFinding.act_id], eax
    mov eax, dword [r12 + ct.ContractActivation.sym_id]
    mov dword [rsp + ct.ContractFinding.sym_id], eax
    mov eax, dword [r12 + ct.ContractActivation.contract_idx]
    mov dword [rsp + ct.ContractFinding.contract_idx], eax
    mov dword [rsp + ct.ContractFinding.status], ct.STATUS_VIOLATION
    mov dword [rsp + ct.ContractFinding.viol_kind], ct.VIOL_OUTPUT_UNDEF
    mov eax, dword [rsp + 112]
    mov dword [rsp + ct.ContractFinding.evid_flags], eax
    mov dword [rsp + ct.ContractFinding.reg_id], ecx
    mov rax, qword [r13 + ExitParams.exit_pc]
    mov qword [rsp + ct.ContractFinding.pc], rax
    mov qword [rsp + ct.ContractFinding.contract_ptr], r14
    mov rax, qword [r12 + ct.ContractActivation.entry_va]
    mov qword [rsp + ct.ContractFinding.entry_va], rax
    mov rdi, rbx
    mov rsi, rsp
    call add_finding

.cse_out_def_vec:
    mov r8, qword [r14 + sidecar.CT_OUT_VEC]
    mov r9, qword [r12 + ct.ContractActivation.def_vec_mask]
    or r9, qword [r14 + sidecar.CT_IN_VEC]
    not r9
    and r8, r9
    jz .cse_summary

    bsf rcx, r8
    inc qword [rsp + 96]
    push rcx
    mov rdi, rsp
    add rdi, 8
    mov esi, ct.ContractFinding.SIZE
    call mem.zero
    pop rcx
    mov eax, ct.VEC_W_XMM
    cmp dword [rbx + ct.ContractEngine.arch], ct.ARCH_AARCH64
    je .cse_odv_a64
    cmp ecx, 32
    jb .cse_odv_w
    cmp ecx, 48
    jae .cse_odv_w
    sub ecx, 32
    mov eax, ct.VEC_W_YMM
    jmp .cse_odv_w
.cse_odv_a64:
    mov eax, ct.VEC_W_A64_V
.cse_odv_w:
    mov dword [rsp + ct.ContractFinding.vec_width], eax
    mov eax, dword [r12 + ct.ContractActivation.id]
    mov dword [rsp + ct.ContractFinding.act_id], eax
    mov eax, dword [r12 + ct.ContractActivation.sym_id]
    mov dword [rsp + ct.ContractFinding.sym_id], eax
    mov eax, dword [r12 + ct.ContractActivation.contract_idx]
    mov dword [rsp + ct.ContractFinding.contract_idx], eax
    mov dword [rsp + ct.ContractFinding.status], ct.STATUS_VIOLATION
    mov dword [rsp + ct.ContractFinding.viol_kind], ct.VIOL_OUTPUT_UNDEF
    mov eax, dword [rsp + 112]
    mov dword [rsp + ct.ContractFinding.evid_flags], eax
    mov dword [rsp + ct.ContractFinding.reg_id], ecx
    mov rax, qword [r13 + ExitParams.exit_pc]
    mov qword [rsp + ct.ContractFinding.pc], rax
    mov qword [rsp + ct.ContractFinding.contract_ptr], r14
    mov rax, qword [r12 + ct.ContractActivation.entry_va]
    mov qword [rsp + ct.ContractFinding.entry_va], rax
    mov rdi, rbx
    mov rsi, rsp
    call add_finding

.cse_summary:
    cmp qword [rsp + 96], 0
    jne .cse_had_viol
    // Record OBSERVED_OK finding (with evidence flags, stack_net & stack_max peak info)
    mov rdi, rsp
    mov esi, ct.ContractFinding.SIZE
    call mem.zero
    mov eax, dword [r12 + ct.ContractActivation.id]
    mov dword [rsp + ct.ContractFinding.act_id], eax
    mov eax, dword [r12 + ct.ContractActivation.sym_id]
    mov dword [rsp + ct.ContractFinding.sym_id], eax
    mov eax, dword [r12 + ct.ContractActivation.contract_idx]
    mov dword [rsp + ct.ContractFinding.contract_idx], eax
    mov dword [rsp + ct.ContractFinding.status], ct.STATUS_OBSERVED_OK
    mov eax, dword [rsp + 112]
    mov dword [rsp + ct.ContractFinding.evid_flags], eax
    mov rax, qword [r13 + ExitParams.exit_pc]
    mov qword [rsp + ct.ContractFinding.pc], rax
    // Store observed stack peak in actual (exact or poison lower-bound)
    cmp dword [r12 + ct.ContractActivation.mode_exact], 0
    je .cse_ok_lb
    mov rax, qword [r12 + ct.ContractActivation.entry_rsp]
    sub rax, qword [r12 + ct.ContractActivation.min_rsp]
    mov qword [rsp + ct.ContractFinding.actual], rax
    jmp .cse_ok_emit
.cse_ok_lb:
    mov rax, qword [r13 + ExitParams.poison_used_bytes]
    mov qword [rsp + ct.ContractFinding.actual], rax
.cse_ok_emit:
    mov rax, qword [r14 + sidecar.CT_STACK_MAX]
    mov qword [rsp + ct.ContractFinding.expected], rax
    mov qword [rsp + ct.ContractFinding.contract_ptr], r14
    mov rax, qword [r12 + ct.ContractActivation.entry_va]
    mov qword [rsp + ct.ContractFinding.entry_va], rax
    mov rdi, rbx
    mov rsi, rsp
    call add_finding
    inc qword [rbx + ct.ContractEngine.stats + ct.ContractStats.completed_ok]
    jmp .cse_ret

.cse_had_viol:
    mov rax, qword [rsp + 96]
    add qword [rbx + ct.ContractEngine.stats + ct.ContractStats.violations], rax

.cse_ret:
    mov rax, qword [rsp + 96]
    add rsp, 160
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// on_exit(rdi=eng, rsi=act_slot, rdx=ExitParams*) -> rax=total_viol_count
// Validates the activation at act_slot, closes it, and if it was a tail call, also closes its tail parent.
on_exit:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 2064               // [rsp+0..2047] exit_vec_2048B, [rsp+2048] total_viol

    mov rbx, rdi                // eng
    mov r12, rsi                // act_slot
    mov r13, rdx                // ExitParams*
    mov qword [rsp + 2048], 0

    // Unpack exit XSTATE / XMM / A64FpSveSnap once
    xor r14d, r14d              // exit_vec_ptr = 0
    cmp dword [rbx + ct.ContractEngine.arch], ct.ARCH_AARCH64
    je .oe_a64_vec
    mov rsi, qword [r13 + ExitParams.xstate_buf]
    test rsi, rsi
    jz .oe_xmm_raw
    mov rdi, rsp
    mov rdx, qword [r13 + ExitParams.xstate_len]
    mov rcx, qword [r13 + ExitParams.xstate_layout]
    call unpack_xstate
    test eax, eax
    jz .oe_loop
    mov r14, rsp
    jmp .oe_loop

.oe_a64_vec:
    mov rsi, qword [r13 + ExitParams.xmm_raw_ptr]
    test rsi, rsi
    jz .oe_loop
    test dword [rsi + ct.A64FpSveSnap.evid], ct.EVID_A64_SIMD | ct.EVID_A64_SVE
    jz .oe_loop
    lea r14, [rsi + ct.A64FpSveSnap.vec]
    jmp .oe_loop

.oe_xmm_raw:
    mov rsi, qword [r13 + ExitParams.xmm_raw_ptr]
    test rsi, rsi
    jz .oe_loop
    mov rdi, rsp
    mov esi, ct.VEC_SNAP_SIZE
    call mem.zero
    lea rdi, [rsp + ct.VEC_XMM_OFF]
    mov rsi, qword [r13 + ExitParams.xmm_raw_ptr]
    mov edx, 256
    call mem.copy
    mov r14, rsp

.oe_loop:
    mov rdi, rbx
    mov rsi, r12
    call act_ptr
    mov r15, rax                // act*
    cmp dword [r15 + ct.ContractActivation.active], 0
    je .oe_done

    mov rdi, rbx
    mov rsi, r15
    mov rdx, r13
    mov rcx, r14
    call _ct_check_single_exit
    add qword [rsp + 2048], rax

    // Check tail_parent_id before deactivating; propagate defined outputs to caller/tail-parent on SAME thread
    mov r8, qword [r15 + ct.ContractActivation.def_gp_mask]
    mov r9, qword [r15 + ct.ContractActivation.def_vec_mask]
    mov eax, dword [r15 + ct.ContractActivation.tail_parent_id]
    mov edx, dword [r15 + ct.ContractActivation.tid]
    mov dword [r15 + ct.ContractActivation.active], 0
    dec dword [rbx + ct.ContractEngine.active_cnt]

    // Propagate callee's defined GP/VEC registers to most recent active caller on same thread (highest id)
    xor ecx, ecx
    xor r10d, r10d              // best_id
    xor r11d, r11d              // best_ptr
.oe_prop_lp:
    cmp ecx, dword [rbx + ct.ContractEngine.max_acts]
    jae .oe_prop_done
    mov rsi, rcx
    imul rsi, ct.ContractActivation.SIZE
    add rsi, qword [rbx + ct.ContractEngine.acts_buf]
    cmp dword [rsi + ct.ContractActivation.active], 0
    je .oe_prop_nx
    cmp dword [rsi + ct.ContractActivation.tid], edx
    jne .oe_prop_nx
    cmp dword [rsi + ct.ContractActivation.id], r10d
    jbe .oe_prop_nx
    mov r10d, dword [rsi + ct.ContractActivation.id]
    mov r11, rsi
.oe_prop_nx:
    inc ecx
    jmp .oe_prop_lp
.oe_prop_done:
    test r11, r11
    jz .oe_chk_tp
    or qword [r11 + ct.ContractActivation.def_gp_mask], r8
    or qword [r11 + ct.ContractActivation.def_vec_mask], r9
.oe_chk_tp:
    test eax, eax
    jz .oe_done

    // Find slot with id == tail_parent_id across all max_acts slots and close it too
    mov ecx, dword [rbx + ct.ContractEngine.max_acts]
.oe_find_tp:
    test ecx, ecx
    jz .oe_done
    dec ecx
    mov rdx, rcx
    imul rdx, ct.ContractActivation.SIZE
    add rdx, qword [rbx + ct.ContractEngine.acts_buf]
    cmp dword [rdx + ct.ContractActivation.active], 0
    je .oe_find_tp
    cmp dword [rdx + ct.ContractActivation.id], eax
    jne .oe_find_tp
    mov r12, rcx
    jmp .oe_loop

.oe_done:
    mov rax, qword [rsp + 2048]
    add rsp, 2064
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// find_matching_act(rdi=eng, rsi=pc, rdx=rsp_val) -> rax=slot_or_-1
// Searches all active activations on eng.cur_tid for ret_addr == pc and entry_rsp <= rsp_val,
// returning the one with the highest act.id (true per-thread LIFO order for recursion!).
find_matching_act:
    push r10
    push r11
    xor ecx, ecx
    mov r9d, dword [rdi + ct.ContractEngine.cur_tid]
    xor r10d, r10d              // best_id = 0
    mov r11, -1                 // best_slot = -1
.fma_lp:
    cmp ecx, dword [rdi + ct.ContractEngine.max_acts]
    jae .fma_done
    mov r8, rcx
    imul r8, ct.ContractActivation.SIZE
    add r8, qword [rdi + ct.ContractEngine.acts_buf]
    cmp dword [r8 + ct.ContractActivation.active], 0
    je .fma_nx
    cmp dword [r8 + ct.ContractActivation.tid], r9d
    jne .fma_nx
    cmp qword [r8 + ct.ContractActivation.ret_addr], rsi
    jne .fma_nx
    cmp rdx, qword [r8 + ct.ContractActivation.entry_rsp]
    jb .fma_nx
    cmp dword [r8 + ct.ContractActivation.id], r10d
    jbe .fma_nx
    mov r10d, dword [r8 + ct.ContractActivation.id]
    mov r11, rcx
.fma_nx:
    inc ecx
    jmp .fma_lp
.fma_done:
    mov rax, r11
    pop r11
    pop r10
    ret

// on_unwind(rdi=eng, rsi=current_rsp, rdx=current_pc) -> rax=unwound_cnt
// Closes any active activation on eng.cur_tid whose stack frame was unwound past
// (current_rsp > entry_rsp + call_push) as explicit INCONCLUSIVE (CT_INC_UNWIND_LONGJMP).
on_unwind:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 112                // [rsp+0..95] ContractFinding, [rsp+96] scan_idx

    mov rbx, rdi                // eng
    mov r12, rsi                // current_rsp
    mov r13, rdx                // current_pc
    xor r14d, r14d              // unwound_cnt
    mov dword [rsp + 96], 0

.uw_lp:
    mov ecx, dword [rsp + 96]
    cmp ecx, dword [rbx + ct.ContractEngine.max_acts]
    jae .uw_done
    mov rdi, rbx
    mov esi, ecx
    call act_ptr
    mov r15, rax
    inc dword [rsp + 96]
    cmp dword [r15 + ct.ContractActivation.active], 0
    je .uw_lp
    mov eax, dword [rbx + ct.ContractEngine.cur_tid]
    cmp dword [r15 + ct.ContractActivation.tid], eax
    jne .uw_lp
    mov rax, qword [r15 + ct.ContractActivation.entry_rsp]
    cmp dword [rbx + ct.ContractEngine.arch], ct.ARCH_AARCH64
    je .uw_cmp_a64
    add rax, 8
    cmp r12, rax
    jb .uw_lp
    jmp .uw_emit
.uw_cmp_a64:
    cmp r12, rax
    jbe .uw_lp

.uw_emit:
    // Unwound past this activation!
    mov rdi, rsp
    mov esi, ct.ContractFinding.SIZE
    call mem.zero
    mov eax, dword [r15 + ct.ContractActivation.id]
    mov dword [rsp + ct.ContractFinding.act_id], eax
    mov eax, dword [r15 + ct.ContractActivation.sym_id]
    mov dword [rsp + ct.ContractFinding.sym_id], eax
    mov eax, dword [r15 + ct.ContractActivation.contract_idx]
    mov dword [rsp + ct.ContractFinding.contract_idx], eax
    mov dword [rsp + ct.ContractFinding.status], ct.STATUS_INCONCLUSIVE
    mov dword [rsp + ct.ContractFinding.inc_reason], ct.INC_UNWIND_LONGJMP
    mov qword [rsp + ct.ContractFinding.pc], r13
    mov rax, qword [r15 + ct.ContractActivation.entry_rsp]
    mov qword [rsp + ct.ContractFinding.expected], rax
    mov qword [rsp + ct.ContractFinding.actual], r12
    mov rax, qword [r15 + ct.ContractActivation.contract_ptr]
    mov qword [rsp + ct.ContractFinding.contract_ptr], rax
    mov rax, qword [r15 + ct.ContractActivation.entry_va]
    mov qword [rsp + ct.ContractFinding.entry_va], rax
    mov rdi, rbx
    mov rsi, rsp
    call add_finding

    mov dword [r15 + ct.ContractActivation.active], 0
    dec dword [rbx + ct.ContractEngine.active_cnt]
    inc qword [rbx + ct.ContractEngine.stats + ct.ContractStats.unwinds]
    inc qword [rbx + ct.ContractEngine.stats + ct.ContractStats.inconclusive]
    inc r14
    jmp .uw_lp

.uw_done:
    mov rax, r14
    add rsp, 112
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// finalize(rdi=eng, rsi=exited_normally, rdx=exit_pc)
// Closes any remaining open activations across all threads on process exit or trace end.
finalize:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 112

    mov rbx, rdi                // eng
    mov r12, rsi                // exited_normally
    mov r13, rdx                // exit_pc
    xor r15d, r15d              // slot_idx = 0

.fin_lp:
    cmp r15d, dword [rbx + ct.ContractEngine.max_acts]
    jae .fin_done
    mov rdi, rbx
    mov esi, r15d
    call act_ptr
    mov r14, rax
    inc r15d
    cmp dword [r14 + ct.ContractActivation.active], 0
    je .fin_lp

    mov rdi, rsp
    mov esi, ct.ContractFinding.SIZE
    call mem.zero
    mov eax, dword [r14 + ct.ContractActivation.id]
    mov dword [rsp + ct.ContractFinding.act_id], eax
    mov eax, dword [r14 + ct.ContractActivation.sym_id]
    mov dword [rsp + ct.ContractFinding.sym_id], eax
    mov eax, dword [r14 + ct.ContractActivation.contract_idx]
    mov dword [rsp + ct.ContractFinding.contract_idx], eax
    mov qword [rsp + ct.ContractFinding.pc], r13
    mov rax, qword [r14 + ct.ContractActivation.contract_ptr]
    mov qword [rsp + ct.ContractFinding.contract_ptr], rax
    mov rax, qword [r14 + ct.ContractActivation.entry_va]
    mov qword [rsp + ct.ContractFinding.entry_va], rax

    // If noreturn and exited normally, this is OBSERVED_OK!
    cmp dword [r14 + ct.ContractActivation.is_noreturn], 0
    je .fin_inc
    test r12, r12
    jz .fin_inc
    mov dword [rsp + ct.ContractFinding.status], ct.STATUS_OBSERVED_OK
    mov dword [rsp + ct.ContractFinding.evid_flags], ct.EVID_ENTRY_EXIT
    mov rdi, rbx
    mov rsi, rsp
    call add_finding
    inc qword [rbx + ct.ContractEngine.stats + ct.ContractStats.completed_ok]
    jmp .fin_deact

.fin_inc:
    mov dword [rsp + ct.ContractFinding.status], ct.STATUS_INCONCLUSIVE
    mov eax, ct.INC_UNWIND_LONGJMP
    test r12, r12
    jnz .fin_set_r
    mov eax, ct.INC_TARGET_SIGNAL
.fin_set_r:
    mov dword [rsp + ct.ContractFinding.inc_reason], eax
    mov rdi, rbx
    mov rsi, rsp
    call add_finding
    inc qword [rbx + ct.ContractEngine.stats + ct.ContractStats.inconclusive]

.fin_deact:
    mov dword [r14 + ct.ContractActivation.active], 0
.fin_pop:
    dec dword [rbx + ct.ContractEngine.active_cnt]
    jmp .fin_lp

.fin_done:
    add rsp, 112
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

end
end
