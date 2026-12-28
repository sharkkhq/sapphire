// tools/defogger/diff/align.asm — Layer 1: Pure-Logic Cross-Architecture Differential Engine
// Extracts provenance anchors (contract boundaries, source lines, syscalls) from x86-64 and
// AArch64 KTR v1 traces + DFGR v1 sidecars, normalizes ABI registers & ASLR addresses,
// aligns with bounded window (O(N*W)), and detects first divergence + transient reconvergence.
// Zero OS calls, caller-owned buffers.
// Dependencies: diff/types.asm, contract/types.asm, provenance/sidecar.asm, trace/{format,crc}.asm, std/mem.hydro
// Regions: text

import "defogger/diff/types.asm" as dt
import "defogger/contract/types.asm" as ct
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/trace/format.asm" as kfmt
import "defogger/trace/crc.asm" as kcrc
import "std/mem.hydro" as mem

if_arch x86
    bits 64
end

DIFF_CALL_STACK_MAX = 32

struct DiffCallFrame
    ret_addr:     u64   // +0
    contract_ptr: u64   // +8
    sym_hash:     u64   // +16
    sym_name_ptr: u64   // +24
    entry_line:   u32   // +32
    pad0:         u32   // +36
    out_gp_mask:  u64   // +40
end
assert DiffCallFrame.SIZE == 48

if_arch x86_64
    contract diff_fnv1a
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract diff_basename_hash
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rdi, r8, flags
        stack_max 16
        stack_net 0
    end
    contract diff_norm_addr
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  r8, flags
        stack_max 0
        stack_net 0
    end
    contract diff_norm_syscall
        inputs    rdi, rsi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract diff_extract_anchors
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 2048
        stack_net 0
    end
    contract _anchors_match_key
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract diff_compare
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
end

region text, align=16
if_arch x86_64

// diff_fnv1a(rdi=cstr) -> rax=u64 hash
diff_fnv1a:
    mov rax, 0xcbf29ce484222325
    test rdi, rdi
    jz .fnv_done
    xor ecx, ecx
    mov rdx, 0x100000001b3
.fnv_lp:
    movzx r8d, byte [rdi + rcx]
    test r8d, r8d
    jz .fnv_done
    xor rax, r8
    imul rax, rdx
    inc rcx
    jmp .fnv_lp
.fnv_done:
    ret

// diff_basename_hash(rdi=path_cstr) -> rax=u64 hash of basename
diff_basename_hash:
    test rdi, rdi
    jz .bh_zero
    mov rax, rdi                // best = start
    xor ecx, ecx
.bh_scan:
    movzx edx, byte [rdi + rcx]
    test edx, edx
    jz .bh_hash
    cmp edx, '/'
    jne .bh_nx
    lea rax, [rdi + rcx + 1]
.bh_nx:
    inc rcx
    jmp .bh_scan
.bh_hash:
    mov rdi, rax
    call diff_fnv1a
    ret
.bh_zero:
    xor eax, eax
    ret

// diff_norm_addr(rdi=val, rsi=base_sp, rdx=img_org, rcx=img_size) -> rax=normalized_val
diff_norm_addr:
    mov rax, rdi
    // Stack-relative normalization (ASLR-independent)
    test rsi, rsi
    jz .na_img
    cmp rdi, rsi
    ja .na_img
    mov r8, rsi
    sub r8, rdi
    cmp r8, 0x100000
    jae .na_img
    mov rax, dt.NORM_SP_TAG
    or rax, r8
    ret
.na_img:
    test rcx, rcx
    jz .na_done
    cmp rdi, rdx
    jb .na_done
    lea r8, [rdx + rcx]
    cmp rdi, r8
    jae .na_done
    mov rax, rdi
    sub rax, rdx
    mov r8, dt.NORM_IMG_TAG
    or rax, r8
.na_done:
    ret

// diff_norm_syscall(rdi=arch, rsi=raw_sysno) -> rax=NORM_SYS_*
diff_norm_syscall:
    test edi, edi
    jnz .ns_a64
    // x86-64 Linux syscall numbers
    cmp rsi, 0
    je .ns_read
    cmp rsi, 1
    je .ns_write
    cmp rsi, 60
    je .ns_exit
    cmp rsi, 231
    je .ns_exitg
    xor eax, eax
    ret
.ns_a64:
    // AArch64 Linux syscall numbers
    cmp rsi, 63
    je .ns_read
    cmp rsi, 64
    je .ns_write
    cmp rsi, 93
    je .ns_exit
    cmp rsi, 94
    je .ns_exitg
    xor eax, eax
    ret
.ns_read:
    mov eax, dt.NORM_SYS_READ
    ret
.ns_write:
    mov eax, dt.NORM_SYS_WRITE
    ret
.ns_exit:
    mov eax, dt.NORM_SYS_EXIT
    ret
.ns_exitg:
    mov eax, dt.NORM_SYS_EXIT_GROUP
    ret

// diff_extract_anchors(rdi=DefoggerView*, rsi=ktr_buf, rdx=ktr_len, rcx=anchors_out, r8=max_anchors, r9=load_bias) -> rax=count_or_-1
// Parses KTR_CHUNK_REG_IMAGE chunks (both KX64 and KA64), emits CONTRACT_ENTRY, CONTRACT_EXIT,
// and SOURCE_LINE provenance anchors with ABI-normalized and ASLR-normalized values.
diff_extract_anchors:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 1792
    // Stack layout:
    //   [rsp+0..1535]  DiffCallFrame[32] (32 * 48 = 1536B)
    //   [rsp+1536]     ktr_buf
    //   [rsp+1544]     ktr_len
    //   [rsp+1552]     anchors_out
    //   [rsp+1560]     max_anchors
    //   [rsp+1568]     load_bias
    //   [rsp+1576]     out_cnt
    //   [rsp+1584]     cur_off
    //   [rsp+1592]     payload_end
    //   [rsp+1600]     call_depth
    //   [rsp+1608]     base_sp (captured on first step)
    //   [rsp+1616]     last_line
    //   [rsp+1624]     last_file_hash
    //   [rsp+1632]     seq
    //   [rsp+1640]     arch (0=x64, 1=a64)
    //   [rsp+1648]     img_org
    //   [rsp+1656]     img_size
    //   [rsp+1664]     snap_ptr
    //   [rsp+1672]     cur_pc
    //   [rsp+1680]     cur_sp
    //   [rsp+1688]     cur_line
    //   [rsp+1696]     cur_file_hash

    mov rbx, rdi                // DefoggerView*
    mov qword [rsp + 1536], rsi
    mov qword [rsp + 1544], rdx
    mov qword [rsp + 1552], rcx
    mov qword [rsp + 1560], r8
    mov qword [rsp + 1568], r9
    mov qword [rsp + 1576], 0   // out_cnt = 0
    mov qword [rsp + 1600], 0   // call_depth = 0
    mov qword [rsp + 1608], 0   // base_sp = 0
    mov qword [rsp + 1616], 0   // last_line = 0
    mov qword [rsp + 1624], 0   // last_file_hash = 0
    mov qword [rsp + 1632], 0   // seq = 0

    movzx eax, byte [rbx + sidecar.DefoggerView.arch]
    mov qword [rsp + 1640], rax
    mov rax, qword [rbx + sidecar.DefoggerView.image_org]
    mov qword [rsp + 1648], rax
    mov rax, qword [rbx + sidecar.DefoggerView.image_size]
    mov qword [rsp + 1656], rax

    // Validate KTR header
    cmp rdx, kfmt.KtrFileHeader.SIZE
    jb .ea_err
    cmp dword [rsi + kfmt.KtrFileHeader.magic], kfmt.KTR_FILE_MAGIC
    jne .ea_err
    mov qword [rsp + 1584], kfmt.KtrFileHeader.SIZE

.ea_chunk_lp:
    mov rax, qword [rsp + 1584]
    lea rcx, [rax + kfmt.KtrChunkHeader.SIZE + kfmt.KtrChunkTrailer.SIZE]
    cmp rcx, qword [rsp + 1544]
    ja .ea_done

    mov r12, qword [rsp + 1536]
    add r12, rax                // KtrChunkHeader*
    cmp dword [r12 + kfmt.KtrChunkHeader.magic], kfmt.KTR_CHUNK_MAGIC
    jne .ea_done

    mov r13, qword [r12 + kfmt.KtrChunkHeader.stored_bytes]
    lea r14, [r13 + 7]
    and r14, -8
    lea rcx, [r14 + kfmt.KtrChunkHeader.SIZE + kfmt.KtrChunkTrailer.SIZE]
    mov rdx, qword [rsp + 1584]
    add rdx, rcx
    cmp rdx, qword [rsp + 1544]
    ja .ea_done
    mov qword [rsp + 1584], rdx

    movzx eax, word [r12 + kfmt.KtrChunkHeader.kind]
    cmp eax, kfmt.KTR_CHUNK_REG_IMAGE
    jne .ea_chunk_lp

    lea r14, [r12 + kfmt.KtrChunkHeader.SIZE]
    lea rax, [r14 + r13]
    mov qword [rsp + 1592], rax // payload_end
    mov qword [rsp + 1664], r14 // snap_ptr

.ea_snap_lp:
    mov r14, qword [rsp + 1664]
    cmp r14, qword [rsp + 1592]
    jae .ea_chunk_lp

    // Determine snap type by magic
    mov eax, dword [r14]
    cmp eax, ct.KTR_REG_X64_MAGIC
    je .ea_x64_snap
    cmp eax, dt.KTR_REG_A64_MAGIC
    je .ea_a64_snap
    jmp .ea_chunk_lp

.ea_x64_snap:
    lea rax, [r14 + ct.KtrRegSnapX64.SIZE]
    cmp rax, qword [rsp + 1592]
    ja .ea_chunk_lp
    mov qword [rsp + 1664], rax
    mov rax, qword [r14 + ct.KtrRegSnapX64.rip]
    mov qword [rsp + 1672], rax
    mov rax, qword [r14 + ct.KtrRegSnapX64.gp + 4*8]
    mov qword [rsp + 1680], rax
    mov qword [rsp + 1640], dt.DIFF_ARCH_X86_64
    jmp .ea_proc_step

.ea_a64_snap:
    lea rax, [r14 + dt.KtrRegSnapA64.SIZE]
    cmp rax, qword [rsp + 1592]
    ja .ea_chunk_lp
    mov qword [rsp + 1664], rax
    mov rax, qword [r14 + dt.KtrRegSnapA64.pc]
    mov qword [rsp + 1672], rax
    mov rax, qword [r14 + dt.KtrRegSnapA64.sp]
    mov qword [rsp + 1680], rax
    mov qword [rsp + 1640], dt.DIFF_ARCH_AARCH64

.ea_proc_step:
    inc qword [rsp + 1632]
    cmp qword [rsp + 1608], 0
    jne .ea_have_sp
    mov rax, qword [rsp + 1680]
    mov qword [rsp + 1608], rax
.ea_have_sp:

    // Resolve source (file_hash, line) for cur_pc
    mov qword [rsp + 1688], 0   // cur_line = 0
    mov qword [rsp + 1696], 0   // cur_file_hash = 0
    mov rdi, rbx
    xor esi, esi
    mov rdx, qword [rsp + 1672]
    sub rdx, qword [rsp + 1568]
    call sidecar.addr_to_range
    test rax, rax
    jz .ea_chk_exit
    mov ecx, dword [rax + sidecar.RNG_LINE]
    mov qword [rsp + 1688], rcx
    mov edx, dword [rax + sidecar.RNG_FILE_ID]
    cmp edx, sidecar.DFG_NONE
    je .ea_chk_exit
    cmp rdx, qword [rbx + sidecar.DefoggerView.files_cnt]
    jae .ea_chk_exit
    imul rax, rdx, sidecar.DFG_FILE_SZ
    add rax, qword [rbx + sidecar.DefoggerView.files_ptr]
    mov esi, dword [rax + 0]    // path_str
    mov rdi, rbx
    call sidecar.get_string
    test rax, rax
    jz .ea_chk_exit
    mov rdi, rax
    call diff_basename_hash
    mov qword [rsp + 1696], rax

    // 1. Check contract exit (top of call stack matches cur_pc)
.ea_chk_exit:
    mov rcx, qword [rsp + 1600]
    test rcx, rcx
    jz .ea_chk_entry
    dec rcx
    imul r15, rcx, DiffCallFrame.SIZE
    lea r15, [rsp + r15]        // top DiffCallFrame*
    mov rax, qword [rsp + 1672]
    cmp qword [r15 + DiffCallFrame.ret_addr], rax
    jne .ea_chk_entry

    // Pop call frame and emit ANCHOR_CONTRACT_EXIT
    mov qword [rsp + 1600], rcx
    mov rax, qword [rsp + 1576]
    cmp rax, qword [rsp + 1560]
    jae .ea_chk_exit

    imul r12, rax, dt.DiffAnchor.SIZE
    add r12, qword [rsp + 1552] // DiffAnchor*
    inc qword [rsp + 1576]

    mov rdi, r12
    mov esi, dt.DiffAnchor.SIZE
    call mem.zero

    mov dword [r12 + dt.DiffAnchor.kind], dt.ANCHOR_CONTRACT_EXIT
    mov eax, dword [rsp + 1640]
    mov dword [r12 + dt.DiffAnchor.arch], eax
    mov rax, qword [rsp + 1632]
    mov qword [r12 + dt.DiffAnchor.seq], rax
    mov rax, qword [rsp + 1672]
    mov qword [r12 + dt.DiffAnchor.pc], rax
    mov rax, qword [rsp + 1696]
    mov qword [r12 + dt.DiffAnchor.file_hash], rax
    mov rax, qword [r15 + DiffCallFrame.sym_hash]
    mov qword [r12 + dt.DiffAnchor.sym_hash], rax
    mov eax, dword [r15 + DiffCallFrame.entry_line]
    mov dword [r12 + dt.DiffAnchor.line], eax
    mov eax, dword [rsp + 1600]
    mov dword [r12 + dt.DiffAnchor.call_depth], eax
    mov rax, qword [r15 + DiffCallFrame.sym_name_ptr]
    mov qword [r12 + dt.DiffAnchor.sym_name_ptr], rax

    // Normalize ABI outputs based on arch & out_gp_mask
    mov r13, qword [r15 + DiffCallFrame.out_gp_mask]
    cmp qword [rsp + 1640], dt.DIFF_ARCH_X86_64
    jne .ea_exit_a64
    // x86-64: bit 0 (rax) -> vals[0], bit 2 (rdx) -> vals[1]
    bt r13, 0
    jnc .ea_ex_x64_1
    mov rdi, qword [r14 + ct.KtrRegSnapX64.gp + 0*8]
    mov rsi, qword [rsp + 1608]
    mov rdx, qword [rsp + 1648]
    mov rcx, qword [rsp + 1656]
    call diff_norm_addr
    mov qword [r12 + dt.DiffAnchor.vals + 0*8], rax
    mov dword [r12 + dt.DiffAnchor.val_count], 1
    or dword [r12 + dt.DiffAnchor.val_mask], 1
.ea_ex_x64_1:
    bt r13, 2
    jnc .ea_chk_exit
    mov rdi, qword [r14 + ct.KtrRegSnapX64.gp + 2*8]
    mov rsi, qword [rsp + 1608]
    mov rdx, qword [rsp + 1648]
    mov rcx, qword [rsp + 1656]
    call diff_norm_addr
    mov qword [r12 + dt.DiffAnchor.vals + 1*8], rax
    mov dword [r12 + dt.DiffAnchor.val_count], 2
    or dword [r12 + dt.DiffAnchor.val_mask], 2
    jmp .ea_chk_exit

.ea_exit_a64:
    // AArch64: bit 0 (x0) -> vals[0], bit 1 (x1) -> vals[1]
    bt r13, 0
    jnc .ea_ex_a64_1
    mov rdi, qword [r14 + dt.KtrRegSnapA64.x + 0*8]
    mov rsi, qword [rsp + 1608]
    mov rdx, qword [rsp + 1648]
    mov rcx, qword [rsp + 1656]
    call diff_norm_addr
    mov qword [r12 + dt.DiffAnchor.vals + 0*8], rax
    mov dword [r12 + dt.DiffAnchor.val_count], 1
    or dword [r12 + dt.DiffAnchor.val_mask], 1
.ea_ex_a64_1:
    bt r13, 1
    jnc .ea_chk_exit
    mov rdi, qword [r14 + dt.KtrRegSnapA64.x + 1*8]
    mov rsi, qword [rsp + 1608]
    mov rdx, qword [rsp + 1648]
    mov rcx, qword [rsp + 1656]
    call diff_norm_addr
    mov qword [r12 + dt.DiffAnchor.vals + 1*8], rax
    mov dword [r12 + dt.DiffAnchor.val_count], 2
    or dword [r12 + dt.DiffAnchor.val_mask], 2
    jmp .ea_chk_exit

    // 2. Check contract entry
.ea_chk_entry:
    mov rdi, rbx
    xor esi, esi
    mov rdx, qword [rsp + 1672]
    sub rdx, qword [rsp + 1568]
    call sidecar.find_sym_by_addr
    test rax, rax
    jz .ea_chk_line
    mov rcx, qword [rsp + 1672]
    sub rcx, qword [rsp + 1568]
    cmp qword [rax + sidecar.SYM_ADDR], rcx
    jne .ea_chk_line

    mov rdi, rbx
    mov rsi, rax
    call sidecar.contract_by_sym
    test rax, rax
    jz .ea_chk_line
    mov r15, rax                // Contract*

    // Resolve contract name & hash
    mov esi, dword [r15 + sidecar.CT_NAME_STR]
    mov rdi, rbx
    call sidecar.get_string
    mov r13, rax                // name_ptr
    mov rdi, rax
    call diff_fnv1a
    push rax                    // [rsp] = sym_hash

    // Push DiffCallFrame if room
    mov rcx, qword [rsp + 1600 + 8]
    cmp rcx, DIFF_CALL_STACK_MAX
    jae .ea_emit_entry
    imul r12, rcx, DiffCallFrame.SIZE
    lea r12, [rsp + 8 + r12]
    inc qword [rsp + 1600 + 8]

    // ret_addr: x86-64 -> snap.ret_addr, aarch64 -> snap.x[30] (LR)
    cmp qword [rsp + 1640 + 8], dt.DIFF_ARCH_X86_64
    jne .ea_ret_a64
    mov rax, qword [r14 + ct.KtrRegSnapX64.ret_addr]
    jmp .ea_ret_st
.ea_ret_a64:
    mov rax, qword [r14 + dt.KtrRegSnapA64.x + 30*8]
.ea_ret_st:
    mov qword [r12 + DiffCallFrame.ret_addr], rax
    mov qword [r12 + DiffCallFrame.contract_ptr], r15
    mov rax, qword [rsp]        // sym_hash
    mov qword [r12 + DiffCallFrame.sym_hash], rax
    mov qword [r12 + DiffCallFrame.sym_name_ptr], r13
    mov eax, dword [rsp + 1688 + 8]
    mov dword [r12 + DiffCallFrame.entry_line], eax
    mov rax, qword [r15 + sidecar.CT_OUT_GP]
    mov qword [r12 + DiffCallFrame.out_gp_mask], rax

.ea_emit_entry:
    pop r8                      // sym_hash
    mov rax, qword [rsp + 1576]
    cmp rax, qword [rsp + 1560]
    jae .ea_chk_line
    imul r12, rax, dt.DiffAnchor.SIZE
    add r12, qword [rsp + 1552]
    inc qword [rsp + 1576]

    push r8
    mov rdi, r12
    mov esi, dt.DiffAnchor.SIZE
    call mem.zero
    pop r8

    mov dword [r12 + dt.DiffAnchor.kind], dt.ANCHOR_CONTRACT_ENTRY
    mov eax, dword [rsp + 1640]
    mov dword [r12 + dt.DiffAnchor.arch], eax
    mov rax, qword [rsp + 1632]
    mov qword [r12 + dt.DiffAnchor.seq], rax
    mov rax, qword [rsp + 1672]
    mov qword [r12 + dt.DiffAnchor.pc], rax
    mov rax, qword [rsp + 1696]
    mov qword [r12 + dt.DiffAnchor.file_hash], rax
    mov qword [r12 + dt.DiffAnchor.sym_hash], r8
    mov eax, dword [rsp + 1688]
    mov dword [r12 + dt.DiffAnchor.line], eax
    mov eax, dword [rsp + 1600]
    mov dword [r12 + dt.DiffAnchor.call_depth], eax
    mov qword [r12 + dt.DiffAnchor.sym_name_ptr], r13

    // Normalize ABI input registers per contract in_gp_mask
    mov r13, qword [r15 + sidecar.CT_IN_GP]
    cmp qword [rsp + 1640], dt.DIFF_ARCH_X86_64
    jne .ea_in_a64
    // SysV x64: arg0=rdi(7), arg1=rsi(6), arg2=rdx(2), arg3=rcx(1)
    bt r13, 7
    jnc .ea_in_x1
    mov rdi, qword [r14 + ct.KtrRegSnapX64.gp + 7*8]
    mov rsi, qword [rsp + 1608]
    mov rdx, qword [rsp + 1648]
    mov rcx, qword [rsp + 1656]
    call diff_norm_addr
    mov qword [r12 + dt.DiffAnchor.vals + 0*8], rax
    mov dword [r12 + dt.DiffAnchor.val_count], 1
    or dword [r12 + dt.DiffAnchor.val_mask], 1
.ea_in_x1:
    bt r13, 6
    jnc .ea_in_x2
    mov rdi, qword [r14 + ct.KtrRegSnapX64.gp + 6*8]
    mov rsi, qword [rsp + 1608]
    mov rdx, qword [rsp + 1648]
    mov rcx, qword [rsp + 1656]
    call diff_norm_addr
    mov qword [r12 + dt.DiffAnchor.vals + 1*8], rax
    mov dword [r12 + dt.DiffAnchor.val_count], 2
    or dword [r12 + dt.DiffAnchor.val_mask], 2
.ea_in_x2:
    bt r13, 2
    jnc .ea_in_x3
    mov rdi, qword [r14 + ct.KtrRegSnapX64.gp + 2*8]
    mov rsi, qword [rsp + 1608]
    mov rdx, qword [rsp + 1648]
    mov rcx, qword [rsp + 1656]
    call diff_norm_addr
    mov qword [r12 + dt.DiffAnchor.vals + 2*8], rax
    mov dword [r12 + dt.DiffAnchor.val_count], 3
    or dword [r12 + dt.DiffAnchor.val_mask], 4
.ea_in_x3:
    bt r13, 1
    jnc .ea_chk_line
    mov rdi, qword [r14 + ct.KtrRegSnapX64.gp + 1*8]
    mov rsi, qword [rsp + 1608]
    mov rdx, qword [rsp + 1648]
    mov rcx, qword [rsp + 1656]
    call diff_norm_addr
    mov qword [r12 + dt.DiffAnchor.vals + 3*8], rax
    mov dword [r12 + dt.DiffAnchor.val_count], 4
    or dword [r12 + dt.DiffAnchor.val_mask], 8
    jmp .ea_chk_line

.ea_in_a64:
    // AAPCS64: arg0=x0(0), arg1=x1(1), arg2=x2(2), arg3=x3(3)
    bt r13, 0
    jnc .ea_in_a1
    mov rdi, qword [r14 + dt.KtrRegSnapA64.x + 0*8]
    mov rsi, qword [rsp + 1608]
    mov rdx, qword [rsp + 1648]
    mov rcx, qword [rsp + 1656]
    call diff_norm_addr
    mov qword [r12 + dt.DiffAnchor.vals + 0*8], rax
    mov dword [r12 + dt.DiffAnchor.val_count], 1
    or dword [r12 + dt.DiffAnchor.val_mask], 1
.ea_in_a1:
    bt r13, 1
    jnc .ea_in_a2
    mov rdi, qword [r14 + dt.KtrRegSnapA64.x + 1*8]
    mov rsi, qword [rsp + 1608]
    mov rdx, qword [rsp + 1648]
    mov rcx, qword [rsp + 1656]
    call diff_norm_addr
    mov qword [r12 + dt.DiffAnchor.vals + 1*8], rax
    mov dword [r12 + dt.DiffAnchor.val_count], 2
    or dword [r12 + dt.DiffAnchor.val_mask], 2
.ea_in_a2:
    bt r13, 2
    jnc .ea_in_a3
    mov rdi, qword [r14 + dt.KtrRegSnapA64.x + 2*8]
    mov rsi, qword [rsp + 1608]
    mov rdx, qword [rsp + 1648]
    mov rcx, qword [rsp + 1656]
    call diff_norm_addr
    mov qword [r12 + dt.DiffAnchor.vals + 2*8], rax
    mov dword [r12 + dt.DiffAnchor.val_count], 3
    or dword [r12 + dt.DiffAnchor.val_mask], 4
.ea_in_a3:
    bt r13, 3
    jnc .ea_chk_line
    mov rdi, qword [r14 + dt.KtrRegSnapA64.x + 3*8]
    mov rsi, qword [rsp + 1608]
    mov rdx, qword [rsp + 1648]
    mov rcx, qword [rsp + 1656]
    call diff_norm_addr
    mov qword [r12 + dt.DiffAnchor.vals + 3*8], rax
    mov dword [r12 + dt.DiffAnchor.val_count], 4
    or dword [r12 + dt.DiffAnchor.val_mask], 8

    // 3. Emit ANCHOR_SOURCE_LINE on source line change
.ea_chk_line:
    mov rax, qword [rsp + 1688]
    test rax, rax
    jz .ea_snap_lp
    cmp rax, qword [rsp + 1616]
    jne .ea_new_line
    mov rcx, qword [rsp + 1696]
    cmp rcx, qword [rsp + 1624]
    je .ea_snap_lp

.ea_new_line:
    mov qword [rsp + 1616], rax
    mov rcx, qword [rsp + 1696]
    mov qword [rsp + 1624], rcx

    mov rax, qword [rsp + 1576]
    cmp rax, qword [rsp + 1560]
    jae .ea_snap_lp
    imul r12, rax, dt.DiffAnchor.SIZE
    add r12, qword [rsp + 1552]
    inc qword [rsp + 1576]

    mov rdi, r12
    mov esi, dt.DiffAnchor.SIZE
    call mem.zero
    mov dword [r12 + dt.DiffAnchor.kind], dt.ANCHOR_SOURCE_LINE
    mov eax, dword [rsp + 1640]
    mov dword [r12 + dt.DiffAnchor.arch], eax
    mov rax, qword [rsp + 1632]
    mov qword [r12 + dt.DiffAnchor.seq], rax
    mov rax, qword [rsp + 1672]
    mov qword [r12 + dt.DiffAnchor.pc], rax
    mov rax, qword [rsp + 1696]
    mov qword [r12 + dt.DiffAnchor.file_hash], rax
    mov eax, dword [rsp + 1688]
    mov dword [r12 + dt.DiffAnchor.line], eax
    mov eax, dword [rsp + 1600]
    mov dword [r12 + dt.DiffAnchor.call_depth], eax
    jmp .ea_snap_lp

.ea_done:
    mov rax, qword [rsp + 1576]
    jmp .ea_ret
.ea_err:
    mov rax, -1
.ea_ret:
    add rsp, 1792
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// _anchors_match_key(rdi=DiffAnchor* a, rsi=DiffAnchor* b) -> rax=1_match_0_no
_anchors_match_key:
    mov eax, dword [rdi + dt.DiffAnchor.kind]
    cmp eax, dword [rsi + dt.DiffAnchor.kind]
    jne .amk_no
    cmp eax, dt.ANCHOR_CONTRACT_ENTRY
    je .amk_sym
    cmp eax, dt.ANCHOR_CONTRACT_EXIT
    je .amk_sym
    cmp eax, dt.ANCHOR_SYSCALL
    je .amk_sys
    // ANCHOR_SOURCE_LINE: match on (file_hash, line)
    mov rcx, qword [rdi + dt.DiffAnchor.file_hash]
    cmp rcx, qword [rsi + dt.DiffAnchor.file_hash]
    jne .amk_no
    mov ecx, dword [rdi + dt.DiffAnchor.line]
    cmp ecx, dword [rsi + dt.DiffAnchor.line]
    jne .amk_no
    mov eax, 1
    ret
.amk_sym:
    mov rcx, qword [rdi + dt.DiffAnchor.sym_hash]
    cmp rcx, qword [rsi + dt.DiffAnchor.sym_hash]
    jne .amk_no
    mov eax, 1
    ret
.amk_sys:
    mov rcx, qword [rdi + dt.DiffAnchor.vals + 0]
    cmp rcx, qword [rsi + dt.DiffAnchor.vals + 0]
    jne .amk_no
    mov eax, 1
    ret
.amk_no:
    xor eax, eax
    ret

// diff_compare(rdi=anchors_a, rsi=cnt_a, rdx=anchors_b, rcx=cnt_b, r8=events_out, r9=DiffResult*) -> rax=diverged
// Aligns two anchor sequences with bounded window DIFF_WINDOW, compares normalized values at
// aligned anchors, records first divergence + last-agreed anchor + transient reconvergence.
diff_compare:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 112
    // [rsp+0]  anchors_a
    // [rsp+8]  cnt_a
    // [rsp+16] anchors_b
    // [rsp+24] cnt_b
    // [rsp+32] events_out
    // [rsp+40] res* (DiffResult*)
    // [rsp+48] in_divergence (0/1)
    // [rsp+56] last_agreed_line
    // [rsp+64] last_agreed_kind
    // [rsp+72] last_agreed_pc_a
    // [rsp+80] last_agreed_pc_b
    // [rsp+88] idx_a
    // [rsp+96] idx_b

    mov qword [rsp + 0], rdi
    mov qword [rsp + 8], rsi
    mov qword [rsp + 16], rdx
    mov qword [rsp + 24], rcx
    mov qword [rsp + 32], r8
    mov qword [rsp + 40], r9
    mov qword [rsp + 48], 0
    mov qword [rsp + 56], 0
    mov qword [rsp + 64], 0
    mov qword [rsp + 72], 0
    mov qword [rsp + 80], 0
    mov qword [rsp + 88], 0
    mov qword [rsp + 96], 0

    mov rdi, r9
    mov esi, dt.DiffResult.SIZE
    call mem.zero

    mov r9, qword [rsp + 40]
    mov eax, dword [rsp + 8]
    mov dword [r9 + dt.DiffResult.anchors_a], eax
    mov eax, dword [rsp + 24]
    mov dword [r9 + dt.DiffResult.anchors_b], eax

.dc_lp:
    mov r12, qword [rsp + 88]   // i
    mov r13, qword [rsp + 96]   // j
    cmp r12, qword [rsp + 8]
    jae .dc_done
    cmp r13, qword [rsp + 24]
    jae .dc_done

    imul r14, r12, dt.DiffAnchor.SIZE
    add r14, qword [rsp + 0]    // a = &anchors_a[i]
    imul r15, r13, dt.DiffAnchor.SIZE
    add r15, qword [rsp + 16]   // b = &anchors_b[j]

    mov rdi, r14
    mov rsi, r15
    call _anchors_match_key
    test eax, eax
    jnz .dc_aligned

    // Bounded lookahead in B (1..DIFF_WINDOW)
    mov ebx, 1
.dc_look_b:
    cmp ebx, dt.DIFF_WINDOW
    ja .dc_look_a_init
    lea rax, [r13 + rbx]
    cmp rax, qword [rsp + 24]
    jae .dc_look_a_init
    imul rsi, rax, dt.DiffAnchor.SIZE
    add rsi, qword [rsp + 16]
    mov rdi, r14
    call _anchors_match_key
    test eax, eax
    jnz .dc_skip_b
    inc ebx
    jmp .dc_look_b

.dc_skip_b:
    mov r9, qword [rsp + 40]
    add dword [r9 + dt.DiffResult.unmatched_b], ebx
    add qword [rsp + 96], rbx
    jmp .dc_lp

.dc_look_a_init:
    mov ebx, 1
.dc_look_a:
    cmp ebx, dt.DIFF_WINDOW
    ja .dc_skip_both
    lea rax, [r12 + rbx]
    cmp rax, qword [rsp + 8]
    jae .dc_skip_both
    imul rdi, rax, dt.DiffAnchor.SIZE
    add rdi, qword [rsp + 0]
    mov rsi, r15
    call _anchors_match_key
    test eax, eax
    jnz .dc_skip_a
    inc ebx
    jmp .dc_look_a

.dc_skip_a:
    mov r9, qword [rsp + 40]
    add dword [r9 + dt.DiffResult.unmatched_a], ebx
    add qword [rsp + 88], rbx
    jmp .dc_lp

.dc_skip_both:
    mov r9, qword [rsp + 40]
    inc dword [r9 + dt.DiffResult.unmatched_a]
    inc dword [r9 + dt.DiffResult.unmatched_b]
    inc qword [rsp + 88]
    inc qword [rsp + 96]
    jmp .dc_lp

.dc_aligned:
    mov r9, qword [rsp + 40]
    inc dword [r9 + dt.DiffResult.aligned_cnt]

    // Compare normalized values on slots present in both (val_mask_a & val_mask_b)
    mov eax, dword [r14 + dt.DiffAnchor.val_mask]
    and eax, dword [r15 + dt.DiffAnchor.val_mask]
    mov ebx, eax                // common_mask
    xor ecx, ecx                // v = 0..3
.dc_val_lp:
    cmp ecx, 4
    jae .dc_val_ok
    bt ebx, ecx
    jnc .dc_val_nx
    mov r8, qword [r14 + dt.DiffAnchor.vals + rcx * 8]
    mov r10, qword [r15 + dt.DiffAnchor.vals + rcx * 8]
    cmp r8, r10
    jne .dc_val_diff
.dc_val_nx:
    inc ecx
    jmp .dc_val_lp

.dc_val_ok:
    inc dword [r9 + dt.DiffResult.agreed_cnt]
    // Check for reconvergence (was in divergence, and this value-bearing anchor agrees!)
    cmp qword [rsp + 48], 0
    je .dc_upd_agreed
    test ebx, ebx               // require at least one compared value to declare reconvergence
    jz .dc_upd_agreed
    mov qword [rsp + 48], 0
    mov dword [r9 + dt.DiffResult.reconverged], 1

    // Emit DIFF_EVT_RECONVERGED
    mov eax, dword [r9 + dt.DiffResult.events_cnt]
    cmp eax, dt.DIFF_MAX_EVENTS
    jae .dc_upd_agreed
    inc dword [r9 + dt.DiffResult.events_cnt]
    imul rax, dt.DiffEvent.SIZE
    add rax, qword [rsp + 32]
    mov dword [rax + dt.DiffEvent.kind], dt.DIFF_EVT_RECONVERGED
    mov edx, dword [r14 + dt.DiffAnchor.kind]
    mov dword [rax + dt.DiffEvent.anchor_kind], edx
    mov dword [rax + dt.DiffEvent.idx_a], r12d
    mov dword [rax + dt.DiffEvent.idx_b], r13d
    mov edx, dword [r14 + dt.DiffAnchor.line]
    mov dword [rax + dt.DiffEvent.line_a], edx
    mov edx, dword [r15 + dt.DiffAnchor.line]
    mov dword [rax + dt.DiffEvent.line_b], edx
    mov rdx, qword [r14 + dt.DiffAnchor.pc]
    mov qword [rax + dt.DiffEvent.pc_a], rdx
    mov rdx, qword [r15 + dt.DiffAnchor.pc]
    mov qword [rax + dt.DiffEvent.pc_b], rdx
    mov rdx, qword [r14 + dt.DiffAnchor.vals + 0]
    mov qword [rax + dt.DiffEvent.val_a], rdx
    mov rdx, qword [r15 + dt.DiffAnchor.vals + 0]
    mov qword [rax + dt.DiffEvent.val_b], rdx
    mov rdx, qword [r14 + dt.DiffAnchor.sym_name_ptr]
    mov qword [rax + dt.DiffEvent.sym_name_a], rdx
    mov rdx, qword [r15 + dt.DiffAnchor.sym_name_ptr]
    mov qword [rax + dt.DiffEvent.sym_name_b], rdx

.dc_upd_agreed:
    mov eax, dword [r14 + dt.DiffAnchor.line]
    mov qword [rsp + 56], rax
    mov eax, dword [r14 + dt.DiffAnchor.kind]
    mov qword [rsp + 64], rax
    mov rax, qword [r14 + dt.DiffAnchor.pc]
    mov qword [rsp + 72], rax
    mov rax, qword [r15 + dt.DiffAnchor.pc]
    mov qword [rsp + 80], rax
    jmp .dc_adv

.dc_val_diff:
    // Record first divergence!
    mov qword [rsp + 48], 1     // in_divergence = 1
    cmp dword [r9 + dt.DiffResult.diverged], 0
    jne .dc_adv
    mov dword [r9 + dt.DiffResult.diverged], 1

    mov eax, dword [r9 + dt.DiffResult.events_cnt]
    cmp eax, dt.DIFF_MAX_EVENTS
    jae .dc_adv
    inc dword [r9 + dt.DiffResult.events_cnt]
    imul rax, dt.DiffEvent.SIZE
    add rax, qword [rsp + 32]
    mov dword [rax + dt.DiffEvent.kind], dt.DIFF_EVT_FIRST_DIVERGENCE
    mov edx, dword [r14 + dt.DiffAnchor.kind]
    mov dword [rax + dt.DiffEvent.anchor_kind], edx
    mov dword [rax + dt.DiffEvent.idx_a], r12d
    mov dword [rax + dt.DiffEvent.idx_b], r13d
    mov edx, dword [r14 + dt.DiffAnchor.line]
    mov dword [rax + dt.DiffEvent.line_a], edx
    mov edx, dword [r15 + dt.DiffAnchor.line]
    mov dword [rax + dt.DiffEvent.line_b], edx
    mov rdx, qword [r14 + dt.DiffAnchor.pc]
    mov qword [rax + dt.DiffEvent.pc_a], rdx
    mov rdx, qword [r15 + dt.DiffAnchor.pc]
    mov qword [rax + dt.DiffEvent.pc_b], rdx
    mov dword [rax + dt.DiffEvent.val_idx], ecx
    mov qword [rax + dt.DiffEvent.val_a], r8
    mov qword [rax + dt.DiffEvent.val_b], r10
    mov edx, dword [rsp + 56]
    mov dword [rax + dt.DiffEvent.last_agreed_line], edx
    mov rdx, qword [rsp + 72]
    mov qword [rax + dt.DiffEvent.last_agreed_pc_a], rdx
    mov rdx, qword [rsp + 80]
    mov qword [rax + dt.DiffEvent.last_agreed_pc_b], rdx
    mov rdx, qword [r14 + dt.DiffAnchor.sym_name_ptr]
    mov qword [rax + dt.DiffEvent.sym_name_a], rdx
    mov rdx, qword [r15 + dt.DiffAnchor.sym_name_ptr]
    mov qword [rax + dt.DiffEvent.sym_name_b], rdx

.dc_adv:
    inc qword [rsp + 88]
    inc qword [rsp + 96]
    jmp .dc_lp

.dc_done:
    mov r9, qword [rsp + 40]
    mov eax, dword [r9 + dt.DiffResult.diverged]
    add rsp, 112
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

end
end
