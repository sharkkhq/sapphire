// tools/defogger/replay/native/iouring.asm — Deterministic io_uring SQ/CQ ring recorder & replayer
// Dependencies: abi.asm, mem.asm
// Regions: text

import "defogger/replay/native/abi.asm" as abi
import "defogger/replay/native/mem.asm" as rmem

if_arch x86
    bits 64
end

if_arch x86_64
    contract iouring_find
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract iouring_register_setup
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract iouring_on_mmap
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, r9, flags
        stack_max 0
        stack_net 0
    end
    contract iouring_on_close
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract iouring_enter_pre
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 248
        stack_net 0
    end
    contract iouring_enter_post
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 200
        stack_net 0
    end
    contract iouring_replay_patches
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 200
        stack_net 0
    end
end

region text, align=16
if_arch x86_64
    // iouring_find(rings_base=rdi, ring_fd=rsi) -> rax=RrIoUring* or 0
    iouring_find:
        xor ecx, ecx
    .iuf_lp:
        cmp ecx, abi.IORING_MAX_RINGS
        jae .iuf_none
        imul rdx, rcx, abi.RrIoUring.SIZE
        lea rax, [rdi + rdx]
        cmp dword [rax + abi.RrIoUring.active], 0
        je .iuf_next
        cmp dword [rax + abi.RrIoUring.ring_fd], esi
        je .iuf_ret
    .iuf_next:
        inc ecx
        jmp .iuf_lp
    .iuf_none:
        xor eax, eax
    .iuf_ret:
        ret

    // iouring_register_setup(rings_base=rdi, ring_fd=rsi, owner_tidx=rdx, params_local=rcx) -> rax=0 or -1
    iouring_register_setup:
        xor r8d, r8d
    .iur_lp:
        cmp r8d, abi.IORING_MAX_RINGS
        jae .iur_fail
        imul r9, r8, abi.RrIoUring.SIZE
        lea rax, [rdi + r9]
        cmp dword [rax + abi.RrIoUring.active], 0
        je .iur_init
        inc r8d
        jmp .iur_lp
    .iur_init:
        // Zero entire RrIoUring (1152B = 144 qwords)
        xor r9d, r9d
    .iur_z:
        mov qword [rax + r9], 0
        add r9, 8
        cmp r9, abi.RrIoUring.SIZE
        jb .iur_z

        mov dword [rax + abi.RrIoUring.active], 1
        mov dword [rax + abi.RrIoUring.ring_fd], esi
        mov dword [rax + abi.RrIoUring.owner_tidx], edx

        mov r8d, dword [rcx + 0]        // sq_entries
        mov dword [rax + abi.RrIoUring.sq_entries], r8d
        dec r8d
        mov dword [rax + abi.RrIoUring.sq_mask], r8d

        mov r8d, dword [rcx + 4]        // cq_entries
        mov dword [rax + abi.RrIoUring.cq_entries], r8d
        dec r8d
        mov dword [rax + abi.RrIoUring.cq_mask], r8d

        // sq_off starts at params + 40: head(+0), tail(+4), array(+24)
        mov r8d, dword [rcx + 40]
        mov dword [rax + abi.RrIoUring.sq_off_head], r8d
        mov r8d, dword [rcx + 44]
        mov dword [rax + abi.RrIoUring.sq_off_tail], r8d
        mov r8d, dword [rcx + 64]
        mov dword [rax + abi.RrIoUring.sq_off_array], r8d

        // cq_off starts at params + 80: head(+0), tail(+4), cqes(+20)
        mov r8d, dword [rcx + 80]
        mov dword [rax + abi.RrIoUring.cq_off_head], r8d
        mov r8d, dword [rcx + 84]
        mov dword [rax + abi.RrIoUring.cq_off_tail], r8d
        mov r8d, dword [rcx + 100]
        mov dword [rax + abi.RrIoUring.cq_off_cqes], r8d

        xor eax, eax
        ret
    .iur_fail:
        mov rax, -1
        ret

    // iouring_on_mmap(rings_base=rdi, ring_fd=rsi, off=rdx, mapped_addr=rcx, mapped_len=r8) -> rax=0
    iouring_on_mmap:
        xor r9d, r9d
    .ium_lp:
        cmp r9d, abi.IORING_MAX_RINGS
        jae .ium_done
        imul rax, r9, abi.RrIoUring.SIZE
        add rax, rdi
        cmp dword [rax + abi.RrIoUring.active], 0
        je .ium_next
        cmp dword [rax + abi.RrIoUring.ring_fd], esi
        je .ium_found
    .ium_next:
        inc r9d
        jmp .ium_lp
    .ium_found:
        test rdx, rdx                   // IORING_OFF_SQ_RING == 0
        jz .ium_sq
        cmp rdx, abi.IORING_OFF_CQ_RING
        je .ium_cq
        cmp rdx, abi.IORING_OFF_SQES
        je .ium_sqes
        jmp .ium_done
    .ium_sq:
        mov qword [rax + abi.RrIoUring.sq_ring_addr], rcx
        mov qword [rax + abi.RrIoUring.sq_ring_len], r8
        // Support IORING_FEAT_SINGLE_MMAP: default cq_ring_addr to sq_ring_addr until explicit CQ mmap
        cmp qword [rax + abi.RrIoUring.cq_ring_addr], 0
        jne .ium_done
        mov qword [rax + abi.RrIoUring.cq_ring_addr], rcx
        mov qword [rax + abi.RrIoUring.cq_ring_len], r8
        jmp .ium_done
    .ium_cq:
        mov qword [rax + abi.RrIoUring.cq_ring_addr], rcx
        mov qword [rax + abi.RrIoUring.cq_ring_len], r8
        jmp .ium_done
    .ium_sqes:
        mov qword [rax + abi.RrIoUring.sqes_addr], rcx
        mov qword [rax + abi.RrIoUring.sqes_len], r8
    .ium_done:
        xor eax, eax
        ret

    // iouring_on_close(rings_base=rdi, ring_fd=rsi)
    iouring_on_close:
        xor ecx, ecx
    .iuc_lp:
        cmp ecx, abi.IORING_MAX_RINGS
        jae .iuc_done
        imul rdx, rcx, abi.RrIoUring.SIZE
        lea rax, [rdi + rdx]
        cmp dword [rax + abi.RrIoUring.active], 0
        je .iuc_next
        cmp dword [rax + abi.RrIoUring.ring_fd], esi
        jne .iuc_next
        mov dword [rax + abi.RrIoUring.active], 0
        ret
    .iuc_next:
        inc ecx
        jmp .iuc_lp
    .iuc_done:
        ret

    // iouring_enter_pre(ring=rdi, tid=rsi, to_submit=rdx) -> rax=0 or -1
    // Snapshots sq_head/cq_tail before io_uring_enter and records pending IORING_OP_READ SQEs.
    iouring_enter_pre:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 104                    // [rsp+0..64)=sqe, [rsp+64]=sq_head, [rsp+68]=sq_tail, [rsp+72]=cq_tail, [rsp+76]=sqe_idx, [rsp+80]=cnt
        mov rbx, rdi                    // RrIoUring*
        mov r12, rsi                    // tid
        mov r13, rdx                    // to_submit

        cmp qword [rbx + abi.RrIoUring.sq_ring_addr], 0
        je .iep_ok
        cmp qword [rbx + abi.RrIoUring.cq_ring_addr], 0
        je .iep_ok

        // Read sq_head
        mov rdi, r12
        mov rsi, qword [rbx + abi.RrIoUring.sq_ring_addr]
        mov eax, dword [rbx + abi.RrIoUring.sq_off_head]
        add rsi, rax
        lea rdx, [rsp + 64]
        mov ecx, 4
        call rmem.read_tracee_mem
        cmp rax, 4
        jne .iep_err
        mov eax, dword [rsp + 64]
        mov dword [rbx + abi.RrIoUring.entry_sq_head], eax

        // Read sq_tail
        mov rdi, r12
        mov rsi, qword [rbx + abi.RrIoUring.sq_ring_addr]
        mov eax, dword [rbx + abi.RrIoUring.sq_off_tail]
        add rsi, rax
        lea rdx, [rsp + 68]
        mov ecx, 4
        call rmem.read_tracee_mem
        cmp rax, 4
        jne .iep_err

        // Read cq_tail
        mov rdi, r12
        mov rsi, qword [rbx + abi.RrIoUring.cq_ring_addr]
        mov eax, dword [rbx + abi.RrIoUring.cq_off_tail]
        add rsi, rax
        lea rdx, [rsp + 72]
        mov ecx, 4
        call rmem.read_tracee_mem
        cmp rax, 4
        jne .iep_err
        mov eax, dword [rsp + 72]
        mov dword [rbx + abi.RrIoUring.entry_cq_tail], eax

        // Scan submitted SQEs if sqes_addr != 0
        cmp qword [rbx + abi.RrIoUring.sqes_addr], 0
        je .iep_ok
        mov r14d, dword [rsp + 64]      // h = sq_head
        mov r15d, dword [rsp + 68]      // tail = sq_tail
        mov qword [rsp + 80], 0         // submitted_scanned = 0
    .iep_scan:
        cmp r14d, r15d
        je .iep_ok
        mov rax, qword [rsp + 80]
        cmp rax, r13
        jae .iep_ok

        // Read sq_array[h & sq_mask]
        mov eax, r14d
        and eax, dword [rbx + abi.RrIoUring.sq_mask]
        shl rax, 2
        mov rsi, qword [rbx + abi.RrIoUring.sq_ring_addr]
        mov edx, dword [rbx + abi.RrIoUring.sq_off_array]
        add rsi, rdx
        add rsi, rax
        mov rdi, r12
        lea rdx, [rsp + 76]
        mov ecx, 4
        call rmem.read_tracee_mem
        cmp rax, 4
        jne .iep_err

        // Read 64-byte SQE at sqes_addr + sqe_idx * 64
        mov eax, dword [rsp + 76]
        and eax, dword [rbx + abi.RrIoUring.sq_mask]
        shl rax, 6
        mov rsi, qword [rbx + abi.RrIoUring.sqes_addr]
        add rsi, rax
        mov rdi, r12
        mov rdx, rsp
        mov ecx, 64
        call rmem.read_tracee_mem
        cmp rax, 64
        jne .iep_err

        // Check opcode: track IORING_OP_READ (22) buffer address for completion capture
        movzx eax, byte [rsp + 0]
        cmp eax, abi.IORING_OP_READ
        jne .iep_next_sqe

        // Find free pending slot
        xor ecx, ecx
    .iep_find_p:
        cmp ecx, abi.IORING_MAX_PENDING
        jae .iep_next_sqe
        mov rdx, rcx
        shl rdx, 5                      // * 32
        lea r8, [rbx + abi.RrIoUring.pending + rdx]
        cmp dword [r8 + abi.RrIoUringPending.active], 0
        je .iep_store_p
        inc ecx
        jmp .iep_find_p
    .iep_store_p:
        mov dword [r8 + abi.RrIoUringPending.active], 1
        mov dword [r8 + abi.RrIoUringPending.opcode], abi.IORING_OP_READ
        mov rax, qword [rsp + 32]       // sqe.user_data
        mov qword [r8 + abi.RrIoUringPending.user_data], rax
        mov rax, qword [rsp + 16]       // sqe.addr
        mov qword [r8 + abi.RrIoUringPending.buf_addr], rax
        mov eax, dword [rsp + 24]       // sqe.len
        mov qword [r8 + abi.RrIoUringPending.buf_len], rax

    .iep_next_sqe:
        inc r14d
        inc qword [rsp + 80]
        jmp .iep_scan

    .iep_ok:
        xor eax, eax
        jmp .iep_ret
    .iep_err:
        mov rax, -1
    .iep_ret:
        add rsp, 104
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // iouring_enter_post(ring=rdi, tid=rsi, out_buf=rdx, out_cap=rcx) -> rax=packed_bytes or -1
    // Packs (u64 num_patches, {u64 remote_addr, u64 len, u8 data[len]}...) for SQ head, CQEs, READ bufs, CQ tail.
    iouring_enter_post:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 56                     // [rsp+0..16)=cqe, [rsp+16]=sq_head_after, [rsp+20]=cq_tail_after, [rsp+24]=out_cap, [rsp+32]=num_patches, [rsp+40]=t_cur
        mov rbx, rdi                    // RrIoUring*
        mov r12, rsi                    // tid
        mov r13, rdx                    // out_buf
        mov qword [rsp + 24], rcx       // out_cap
        mov qword [rsp + 32], 0         // num_patches = 0
        mov r14d, 8                     // out_off = 8 (reserve 8B for num_patches)

        cmp qword [rbx + abi.RrIoUring.sq_ring_addr], 0
        je .iepo_empty
        cmp qword [rbx + abi.RrIoUring.cq_ring_addr], 0
        je .iepo_empty

        // 1. Read sq_head_after and append 4-byte patch
        mov rdi, r12
        mov rsi, qword [rbx + abi.RrIoUring.sq_ring_addr]
        mov eax, dword [rbx + abi.RrIoUring.sq_off_head]
        add rsi, rax
        mov r15, rsi                    // remote sq_head addr
        lea rdx, [rsp + 16]
        mov ecx, 4
        call rmem.read_tracee_mem
        cmp rax, 4
        jne .iepo_err

        lea rax, [r14 + 20]
        cmp rax, qword [rsp + 24]
        ja .iepo_err
        mov qword [r13 + r14 + 0], r15
        mov qword [r13 + r14 + 8], 4
        mov eax, dword [rsp + 16]
        mov dword [r13 + r14 + 16], eax
        add r14, 20
        inc qword [rsp + 32]

        // 2. Read cq_tail_after
        mov rdi, r12
        mov rsi, qword [rbx + abi.RrIoUring.cq_ring_addr]
        mov eax, dword [rbx + abi.RrIoUring.cq_off_tail]
        add rsi, rax
        lea rdx, [rsp + 20]
        mov ecx, 4
        call rmem.read_tracee_mem
        cmp rax, 4
        jne .iepo_err

        // 3. Emit each newly produced CQE in exact completion order (entry_cq_tail .. cq_tail_after)
        mov eax, dword [rbx + abi.RrIoUring.entry_cq_tail]
        mov dword [rsp + 40], eax       // t_cur
    .iepo_cqe_lp:
        mov eax, dword [rsp + 40]
        cmp eax, dword [rsp + 20]
        je .iepo_cq_tail

        and eax, dword [rbx + abi.RrIoUring.cq_mask]
        shl rax, 4                      // * 16 (sizeof io_uring_cqe)
        mov rsi, qword [rbx + abi.RrIoUring.cq_ring_addr]
        mov edx, dword [rbx + abi.RrIoUring.cq_off_cqes]
        add rsi, rdx
        add rsi, rax
        mov r15, rsi                    // remote CQE addr
        mov rdi, r12
        mov rdx, rsp                    // local cqe[16]
        mov ecx, 16
        call rmem.read_tracee_mem
        cmp rax, 16
        jne .iepo_err

        // Append 16-byte CQE patch
        lea rax, [r14 + 32]
        cmp rax, qword [rsp + 24]
        ja .iepo_err
        mov qword [r13 + r14 + 0], r15
        mov qword [r13 + r14 + 8], 16
        mov rax, qword [rsp + 0]
        mov qword [r13 + r14 + 16], rax
        mov rax, qword [rsp + 8]
        mov qword [r13 + r14 + 24], rax
        add r14, 32
        inc qword [rsp + 32]

        // Check if this CQE completes a pending IORING_OP_READ
        mov r8, qword [rsp + 0]         // cqe.user_data
        xor ecx, ecx
    .iepo_find_p:
        cmp ecx, abi.IORING_MAX_PENDING
        jae .iepo_next_cqe
        mov rdx, rcx
        shl rdx, 5
        lea r9, [rbx + abi.RrIoUring.pending + rdx]
        cmp dword [r9 + abi.RrIoUringPending.active], 0
        je .iepo_fp_n
        cmp qword [r9 + abi.RrIoUringPending.user_data], r8
        jne .iepo_fp_n
        // Found matching pending READ!
        mov dword [r9 + abi.RrIoUringPending.active], 0
        movsxd r15, dword [rsp + 8]     // cqe.res (bytes read)
        test r15, r15
        jle .iepo_next_cqe
        mov rax, qword [r9 + abi.RrIoUringPending.buf_addr]
        lea rdx, [r14 + 16]
        add rdx, r15
        cmp rdx, qword [rsp + 24]
        ja .iepo_err
        mov qword [r13 + r14 + 0], rax  // remote buf_addr
        mov qword [r13 + r14 + 8], r15  // byte_len = cqe.res
        mov rdi, r12
        mov rsi, rax
        lea rdx, [r13 + r14 + 16]
        mov rcx, r15
        call rmem.read_tracee_mem
        cmp rax, r15
        jne .iepo_err
        add r14, 16
        add r14, r15
        inc qword [rsp + 32]
        jmp .iepo_next_cqe
    .iepo_fp_n:
        inc ecx
        jmp .iepo_find_p

    .iepo_next_cqe:
        inc dword [rsp + 40]
        jmp .iepo_cqe_lp

    .iepo_cq_tail:
        // 4. Append 4-byte cq_tail_after patch
        mov rsi, qword [rbx + abi.RrIoUring.cq_ring_addr]
        mov eax, dword [rbx + abi.RrIoUring.cq_off_tail]
        add rsi, rax
        lea rax, [r14 + 20]
        cmp rax, qword [rsp + 24]
        ja .iepo_err
        mov qword [r13 + r14 + 0], rsi
        mov qword [r13 + r14 + 8], 4
        mov eax, dword [rsp + 20]
        mov dword [r13 + r14 + 16], eax
        add r14, 20
        inc qword [rsp + 32]

        mov rax, qword [rsp + 32]
        mov qword [r13 + 0], rax        // store num_patches
        mov rax, r14                    // return total packed bytes
        jmp .iepo_ret

    .iepo_empty:
        mov qword [r13 + 0], 0
        mov eax, 8
        jmp .iepo_ret
    .iepo_err:
        mov rax, -1
    .iepo_ret:
        add rsp, 56
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // iouring_replay_patches(tid=rdi, payload_buf=rsi, payload_len=rdx) -> rax=0 or -1
    iouring_replay_patches:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov rbx, rdi                    // tid
        mov r12, rsi                    // payload_buf
        mov r13, rdx                    // payload_len
        cmp r13, 8
        jb .iurp_err
        mov r14, qword [r12 + 0]        // num_patches
        mov r15d, 8                     // off = 8
    .iurp_lp:
        test r14, r14
        jz .iurp_ok
        lea rax, [r15 + 16]
        cmp rax, r13
        ja .iurp_err
        mov rsi, qword [r12 + r15 + 0]  // remote_addr
        mov rcx, qword [r12 + r15 + 8]  // byte_len
        add r15, 16
        lea rax, [r15 + rcx]
        cmp rax, r13
        ja .iurp_err
        push rcx
        mov rdi, rbx
        lea rdx, [r12 + r15]
        call rmem.write_tracee_mem
        pop rcx
        cmp rax, rcx
        jne .iurp_err
        add r15, rcx
        dec r14
        jmp .iurp_lp
    .iurp_ok:
        xor eax, eax
        jmp .iurp_ret
    .iurp_err:
        mov rax, -1
    .iurp_ret:
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
end
end
