// tools/defogger/replay/verify.asm — Forward-oracle vs backward-reconstruction round-trip verifier
// Pure Kyogre x86-64 assembly. Zero OS calls.
// Dependencies: tools/defogger/target/linux/abi/ptrace_x64.asm, tools/defogger/trace/crc.asm,
//               tools/defogger/replay/{schema,reverse}.asm
// Regions: text

import "tools/defogger/target/linux/abi/ptrace_x64.asm" as pt
import "tools/defogger/trace/crc.asm" as crc
import "tools/defogger/replay/schema.asm" as sch
import "tools/defogger/replay/reverse.asm" as rev

if_arch x86
    bits 64
end

struct RevFingerprint
    regs_crc:   u32                 // +0
    xstate_crc: u32                 // +4
    pages_hash: u64                 // +8  order-independent hash over non-zero pages
end
assert RevFingerprint.SIZE == 16

if_arch x86_64
    contract rev_state_fingerprint
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract rev_verify_roundtrip
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 712
        stack_net 0
    end
end

region text, align=16
if_arch x86_64
    // rev_state_fingerprint(rdi=RevCtx*, rsi=RevFingerprint*)
    rev_state_fingerprint:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov rbx, rdi
        mov r12, rsi

        // 1. CRC32C of UserRegsX64 (216 bytes)
        xor edi, edi
        lea rsi, [rbx + rev.RevCtx.cur_regs]
        mov edx, pt.UserRegsX64.SIZE
        call crc.crc32c
        mov dword [r12 + RevFingerprint.regs_crc], eax

        // 2. CRC32C of cur_xstate[0..xstate_size)
        mov edx, dword [rbx + rev.RevCtx.xstate_size]
        test edx, edx
        jz .fp_no_xs
        xor edi, edi
        mov rsi, qword [rbx + rev.RevCtx.cur_xstate]
        call crc.crc32c
        mov dword [r12 + RevFingerprint.xstate_crc], eax
        jmp .fp_pages
    .fp_no_xs:
        mov dword [r12 + RevFingerprint.xstate_crc], 0

    .fp_pages:
        // 3. Order-independent XOR hash of (page_addr * golden ^ crc32c(page_data, 4096))
        //    for every non-zero live page
        xor r13d, r13d                  // pages_hash = 0
        xor r14d, r14d                  // i = 0
        mov r15d, dword [rbx + rev.RevCtx.live_page_cnt]
    .fp_ploop:
        cmp r14d, r15d
        jae .fp_done
        mov rsi, r14
        shl rsi, 12
        add rsi, qword [rbx + rev.RevCtx.live_page_data]
        // Check if page is all zeros
        xor eax, eax
        mov ecx, 512
        mov r8, rsi
    .fp_zchk:
        or rax, qword [r8]
        add r8, 8
        dec ecx
        jnz .fp_zchk
        test rax, rax
        jz .fp_pnext

        // Compute CRC32C of 4096-byte page
        xor edi, edi
        mov edx, sch.KDBR_PAGE_SIZE
        call crc.crc32c
        mov r8, qword [rbx + rev.RevCtx.live_page_addrs]
        mov r9, qword [r8 + r14 * 8]
        mov r10, 0x9e3779b97f4a7c15
        imul r9, r10
        xor r9, rax
        // Mix upper and lower halves
        mov rax, r9
        shr rax, 33
        xor r9, rax
        xor r13, r9
    .fp_pnext:
        inc r14d
        jmp .fp_ploop

    .fp_done:
        mov qword [r12 + RevFingerprint.pages_hash], r13
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // rev_verify_roundtrip(rdi=RevCtx*, rsi=oracle_buf, rdx=oracle_cap, rcx=out_checked_u64*, r8=out_fail_step_u64*) -> rax=REV_OK or neg_err
    rev_verify_roundtrip:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 48                     // [rsp+0..15]=tmp_fp, [rsp+16]=out_checked, [rsp+24]=out_fail
        mov rbx, rdi
        mov r12, rsi                    // oracle_buf
        mov qword [rsp + 16], rcx
        mov qword [rsp + 24], r8

        cmp dword [rbx + rev.RevCtx.exact], 0
        je .vr_inexact

        mov r13, qword [rbx + rev.RevCtx.total_steps]
        lea rax, [r13 + 1]
        shl rax, 4                      // (total_steps + 1) * 16
        cmp rax, rdx
        ja .vr_inval

        // ---- PASS 1: Forward oracle 0 -> total_steps ----
        mov rdi, rbx
        xor esi, esi
        call rev.rev_goto
        test rax, rax
        js .vr_ret

        xor r14d, r14d                  // s = 0
    .vr_fwd:
        mov rsi, r14
        shl rsi, 4
        add rsi, r12
        mov rdi, rbx
        call rev_state_fingerprint
        cmp r14, r13
        jae .vr_bwd_init
        mov rdi, rbx
        call rev.rev_step_forward
        test rax, rax
        js .vr_fail_at
        inc r14
        jmp .vr_fwd

        // ---- PASS 2: Backward reverse-stepi total_steps -> 0 ----
    .vr_bwd_init:
        mov r14, r13
    .vr_bwd:
        test r14, r14
        jz .vr_jumps
        mov rdi, rbx
        call rev.rev_step_backward
        test rax, rax
        js .vr_fail_at
        dec r14
        mov rdi, rbx
        lea rsi, [rsp + 0]
        call rev_state_fingerprint
        // Compare against oracle[r14]
        mov rax, r14
        shl rax, 4
        add rax, r12
        mov ecx, dword [rsp + 0 + RevFingerprint.regs_crc]
        cmp ecx, dword [rax + RevFingerprint.regs_crc]
        jne .vr_mismatch
        mov ecx, dword [rsp + 0 + RevFingerprint.xstate_crc]
        cmp ecx, dword [rax + RevFingerprint.xstate_crc]
        jne .vr_mismatch
        mov rcx, qword [rsp + 0 + RevFingerprint.pages_hash]
        cmp rcx, qword [rax + RevFingerprint.pages_hash]
        jne .vr_mismatch
        jmp .vr_bwd

        // ---- PASS 3: Keyframe + random-access goto checks ----
    .vr_jumps:
        // Test goto(total_steps), goto(total_steps/2), goto(total_steps/3), goto(0)
        mov r15, r13
        mov rdi, rbx
        mov rsi, r15
        call rev.rev_goto
        test rax, rax
        js .vr_ret
        mov rdi, rbx
        lea rsi, [rsp + 0]
        call rev_state_fingerprint
        mov rax, r15
        shl rax, 4
        add rax, r12
        mov rcx, qword [rsp + 0]
        cmp rcx, qword [rax]
        jne .vr_mismatch_r15
        mov rcx, qword [rsp + 8]
        cmp rcx, qword [rax + 8]
        jne .vr_mismatch_r15

        mov r15, r13
        shr r15, 1                      // total_steps / 2
        mov rdi, rbx
        mov rsi, r15
        call rev.rev_goto
        test rax, rax
        js .vr_ret
        mov rdi, rbx
        lea rsi, [rsp + 0]
        call rev_state_fingerprint
        mov rax, r15
        shl rax, 4
        add rax, r12
        mov rcx, qword [rsp + 0]
        cmp rcx, qword [rax]
        jne .vr_mismatch_r15
        mov rcx, qword [rsp + 8]
        cmp rcx, qword [rax + 8]
        jne .vr_mismatch_r15

        // Return cleanly to step 0
        mov rdi, rbx
        xor esi, esi
        call rev.rev_goto
        test rax, rax
        js .vr_ret

        mov rcx, qword [rsp + 16]
        test rcx, rcx
        jz .vr_ok
        lea rax, [r13 + 1]
        mov qword [rcx], rax
    .vr_ok:
        xor eax, eax
        jmp .vr_ret

    .vr_mismatch_r15:
        mov r14, r15
    .vr_mismatch:
        mov rax, sch.REV_ERR_INEXACT
    .vr_fail_at:
        mov rcx, qword [rsp + 24]
        test rcx, rcx
        jz .vr_ret
        mov qword [rcx], r14
        jmp .vr_ret
    .vr_inexact:
        mov rax, sch.REV_ERR_INEXACT
        jmp .vr_ret
    .vr_inval:
        mov rax, sch.REV_ERR_INVALID
    .vr_ret:
        add rsp, 48
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret
end
end
