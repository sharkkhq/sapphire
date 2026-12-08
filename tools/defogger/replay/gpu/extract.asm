// tools/defogger/replay/gpu/extract.asm — Layer 1: KHD-Guided PM4 State Tracker & Single-Dispatch Extractor
// Zero OS calls, zero global mutable state, 0 bytes emitted on import.
// Walks an AMD PM4 IB stream using KHD opcode metadata (KHD_OPF_REG_WRITE, KHD_OPF_DISPATCH),
// tracks latest SH/CONTEXT/UCONFIG register state, extracts GpuDispatchInfo (shader VA,
// grid dims, COMPUTE_USER_DATA_0..15 buffer VAs), and synthesizes a self-contained,
// 8-dword-aligned standalone IB for any single dispatch N.

if_arch x86
    bits 64
end

import "std/gpu/amd/pm4_regs.asm" as apm4r
import "std/gpu/amd/gfx10_regs.asm" as ag10r
import "defogger/desc/schema.asm" as khd
import "defogger/desc/lookup.asm" as klook
import "defogger/replay/gpu/schema.asm" as rsch

// Dword offsets from SI_SH_REG_OFFSET (0xb000) for compute shader identity & user data
SH_DW_COMPUTE_PGM_LO      = (ag10r.COMPUTE_PGM_LO - apm4r.SI_SH_REG_OFFSET) >> 2
SH_DW_COMPUTE_PGM_HI      = (ag10r.COMPUTE_PGM_HI - apm4r.SI_SH_REG_OFFSET) >> 2
SH_DW_COMPUTE_USER_DATA_0 = (ag10r.COMPUTE_USER_DATA_0 - apm4r.SI_SH_REG_OFFSET) >> 2

// GCR_CNTL flags for RDNA2 compute preamble/postamble ACQUIRE_MEM
GCR_PRE_INV  = apm4r.GCR_GLI_INV_ALL | apm4r.GCR_GLK_INV | apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_INV
GCR_POST_WB  = apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_WB | apm4r.GCR_GL2_INV

// Config struct for gpurep_extract_dispatch (32 bytes)
struct GpuExtractCfg
    target_idx: u32                 // +0  0-based dispatch index to extract
    _pad0:      u32                 // +4
    out_ib_buf: u64                 // +8  output buffer for standalone IB
    out_ib_cap: u64                 // +16 capacity in bytes
    out_info:   u64                 // +24 optional GpuDispatchInfo* (nullable)
end
assert GpuExtractCfg.SIZE == 32

if_arch x86_64
    contract _reg_state_set
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract _fill_dispatch_info
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   none
        clobbers  rax, rcx, r10, r11, flags
        stack_max 16
        stack_net 0
    end
    contract gpurep_scan_dispatches
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4480
        stack_net 0
    end
    contract gpurep_extract_dispatch
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4480
        stack_net 0
    end
end

region text, align=16
if_arch x86_64

// _reg_state_set(rdi=GpuRegStateEntry* tbl, rsi=u32* cnt_ptr, edx=space_id, ecx=reg_dw_off, r8d=val, r9d=opcode) -> rax=1 ok / 0 full
_reg_state_set:
    mov r10d, dword [rsi]
    xor r11d, r11d
.rss_lp:
    cmp r11d, r10d
    jae .rss_add
    imul rax, r11, rsch.GpuRegStateEntry.SIZE
    cmp dword [rdi + rax + rsch.GpuRegStateEntry.space_id], edx
    jne .rss_nx
    cmp dword [rdi + rax + rsch.GpuRegStateEntry.reg_dw_off], ecx
    jne .rss_nx
    mov dword [rdi + rax + rsch.GpuRegStateEntry.val], r8d
    mov dword [rdi + rax + rsch.GpuRegStateEntry.pkt_opcode], r9d
    mov eax, 1
    ret
.rss_nx:
    inc r11d
    jmp .rss_lp
.rss_add:
    cmp r10d, rsch.GREP_MAX_TRACK_REGS
    jae .rss_full
    imul rax, r10, rsch.GpuRegStateEntry.SIZE
    mov dword [rdi + rax + rsch.GpuRegStateEntry.space_id], edx
    mov dword [rdi + rax + rsch.GpuRegStateEntry.reg_dw_off], ecx
    mov dword [rdi + rax + rsch.GpuRegStateEntry.val], r8d
    mov dword [rdi + rax + rsch.GpuRegStateEntry.pkt_opcode], r9d
    inc dword [rsi]
    mov eax, 1
    ret
.rss_full:
    xor eax, eax
    ret

// _fill_dispatch_info(rdi=GpuDispatchInfo* out, rsi=GpuRegStateEntry* tbl, edx=reg_cnt, ecx=disp_idx, r8=pkt_ptr, r9d=pkt_byte_off)
_fill_dispatch_info:
    push rbx
    // Zero 112-byte GpuDispatchInfo
    xor eax, eax
    mov r10d, rsch.GpuDispatchInfo.SIZE >> 3
.fdi_z:
    mov qword [rdi + r10*8 - 8], rax
    dec r10d
    jnz .fdi_z

    mov dword [rdi + rsch.GpuDispatchInfo.dispatch_idx], ecx
    mov dword [rdi + rsch.GpuDispatchInfo.pkt_byte_off], r9d
    mov dword [rdi + rsch.GpuDispatchInfo.tracked_regs], edx

    // Decode DISPATCH_DIRECT / DISPATCH_INDIRECT header + grid dims
    mov eax, dword [r8]
    mov ebx, eax
    shr ebx, 8
    and ebx, 0xff
    mov dword [rdi + rsch.GpuDispatchInfo.pkt_opcode], ebx
    cmp ebx, apm4r.PKT3_DISPATCH_DIRECT
    jne .fdi_scan_regs
    mov eax, dword [r8 + 4]
    mov dword [rdi + rsch.GpuDispatchInfo.grid_x], eax
    mov eax, dword [r8 + 8]
    mov dword [rdi + rsch.GpuDispatchInfo.grid_y], eax
    mov eax, dword [r8 + 12]
    mov dword [rdi + rsch.GpuDispatchInfo.grid_z], eax
    mov eax, dword [r8 + 16]
    mov dword [rdi + rsch.GpuDispatchInfo.initiator], eax

.fdi_scan_regs:
    // Extract shader_gpu_va from COMPUTE_PGM_LO/HI and user_data[0..15]
    xor r10d, r10d                  // pgm_lo
    xor r11d, r11d                  // pgm_hi
    xor ebx, ebx                    // i
.fdi_rlp:
    cmp ebx, edx
    jae .fdi_set_va
    imul rax, rbx, rsch.GpuRegStateEntry.SIZE
    cmp dword [rsi + rax + rsch.GpuRegStateEntry.space_id], khd.KHD_SPACE_AMD_SH
    jne .fdi_rnx
    mov ecx, dword [rsi + rax + rsch.GpuRegStateEntry.reg_dw_off]
    cmp ecx, SH_DW_COMPUTE_PGM_LO
    je .fdi_pgm_lo
    cmp ecx, SH_DW_COMPUTE_PGM_HI
    je .fdi_pgm_hi
    sub ecx, SH_DW_COMPUTE_USER_DATA_0
    cmp ecx, 16
    jae .fdi_rnx
    mov eax, dword [rsi + rax + rsch.GpuRegStateEntry.val]
    mov dword [rdi + rsch.GpuDispatchInfo.user_data + rcx*4], eax
    jmp .fdi_rnx
.fdi_pgm_lo:
    mov r10d, dword [rsi + rax + rsch.GpuRegStateEntry.val]
    jmp .fdi_rnx
.fdi_pgm_hi:
    mov r11d, dword [rsi + rax + rsch.GpuRegStateEntry.val]
.fdi_rnx:
    inc ebx
    jmp .fdi_rlp

.fdi_set_va:
    // shader_gpu_va = ((u64)(pgm_hi & 0xff) << 40) | ((u64)pgm_lo << 8)
    and r11, 0xff
    shl r11, 40
    shl r10, 8
    or r10, r11
    mov qword [rdi + rsch.GpuDispatchInfo.shader_gpu_va], r10
    pop rbx
    ret

// gpurep_scan_dispatches(rdi=khd_base, rsi=gen_mask, rdx=ib_ptr, rcx=ib_bytes, r8=GpuDispatchInfo* out_arr, r9=max_out) -> rax=dispatch_count
gpurep_scan_dispatches:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 4208               // [rsp+0..111]=locals, [rsp+112..4207]=GpuRegStateEntry[256] (4096B)
    mov qword [rsp + 0], rdi    // khd_base
    mov qword [rsp + 8], rsi    // gen_mask
    mov qword [rsp + 16], rdx   // ib_ptr
    mov qword [rsp + 24], rcx   // ib_bytes
    mov qword [rsp + 32], r8    // out_arr
    mov qword [rsp + 40], r9    // max_out
    mov dword [rsp + 48], 0     // reg_cnt
    mov dword [rsp + 52], 0     // disp_cnt
    mov qword [rsp + 56], 0     // byte_off

.sd_lp:
    mov r12, qword [rsp + 56]
    lea rax, [r12 + 4]
    cmp rax, qword [rsp + 24]
    ja .sd_done

    mov rsi, qword [rsp + 16]
    mov r13d, dword [rsi + r12] // hdr
    mov eax, r13d
    shr eax, 30
    cmp eax, 3
    jne .sd_skip4
    cmp r13d, apm4r.PM4_PKT3_NOP_PAD
    je .sd_skip4

    mov r14d, r13d
    shr r14d, 16
    and r14d, 0x3fff
    inc r14d                    // payload_dwords
    mov r15d, r13d
    shr r15d, 8
    and r15d, 0xff              // opcode

    lea rcx, [r14 * 4 + 4]
    add rcx, r12
    cmp rcx, qword [rsp + 24]
    ja .sd_done
    mov qword [rsp + 56], rcx

    // KHD lookup for opcode flags
    mov rdi, qword [rsp + 0]
    mov esi, khd.KHD_FAM_AMD_TYPE3
    mov edx, r15d
    mov rcx, qword [rsp + 8]
    call klook.khd_find_opcode
    test rax, rax
    jz .sd_lp
    mov rbx, rax
    mov eax, dword [rbx + khd.KhdPktOpcode.flags]

    // Track register writes
    test eax, khd.KHD_OPF_REG_WRITE
    jnz .sd_reg_wr

    // Dispatch packet?
    test eax, khd.KHD_OPF_DISPATCH
    jz .sd_lp

    mov ecx, dword [rsp + 52]   // disp_idx
    inc dword [rsp + 52]
    cmp rcx, qword [rsp + 40]
    jae .sd_lp
    cmp qword [rsp + 32], 0
    je .sd_lp

    imul rdi, rcx, rsch.GpuDispatchInfo.SIZE
    add rdi, qword [rsp + 32]
    lea rsi, [rsp + 112]
    mov edx, dword [rsp + 48]
    mov r8, qword [rsp + 16]
    add r8, r12
    mov r9d, r12d
    call _fill_dispatch_info
    jmp .sd_lp

.sd_reg_wr:
    cmp r14d, 2
    jb .sd_lp
    mov rsi, qword [rsp + 16]
    lea rsi, [rsi + r12 + 4]    // payload ptr
    mov eax, dword [rsi]
    and eax, 0xffff             // base_dw_off
    mov dword [rsp + 64], eax
    movzx eax, word [rbx + khd.KhdPktOpcode.reg_space_id]
    mov dword [rsp + 68], eax
    mov qword [rsp + 72], rsi
    mov dword [rsp + 80], 1     // word_i = 1..payload_dwords-1
.sd_rw_lp:
    mov eax, dword [rsp + 80]
    cmp eax, r14d
    jae .sd_lp
    mov rsi, qword [rsp + 72]
    mov r8d, dword [rsi + rax*4]
    lea ecx, [eax - 1]
    add ecx, dword [rsp + 64]
    lea rdi, [rsp + 112]
    lea rsi, [rsp + 48]
    mov edx, dword [rsp + 68]
    mov r9d, r15d
    call _reg_state_set
    inc dword [rsp + 80]
    jmp .sd_rw_lp

.sd_skip4:
    add qword [rsp + 56], 4
    jmp .sd_lp

.sd_done:
    mov eax, dword [rsp + 52]
    add rsp, 4208
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// gpurep_extract_dispatch(rdi=khd_base, rsi=gen_mask, rdx=ib_ptr, rcx=ib_bytes, r8=GpuExtractCfg*) -> rax=out_ib_bytes or GREP_ERR_*
// Extracts target_idx dispatch + all KHD-tracked register state into a standalone 8-dword-padded IB.
gpurep_extract_dispatch:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 4208               // [rsp+0..111]=locals, [rsp+112..4207]=GpuRegStateEntry[256]
    mov qword [rsp + 0], rdi    // khd_base
    mov qword [rsp + 8], rsi    // gen_mask
    mov qword [rsp + 16], rdx   // ib_ptr
    mov qword [rsp + 24], rcx   // ib_bytes
    mov qword [rsp + 32], r8    // GpuExtractCfg*
    mov dword [rsp + 48], 0     // reg_cnt
    mov dword [rsp + 52], 0     // disp_cnt
    mov qword [rsp + 56], 0     // byte_off

.ed_lp:
    mov r12, qword [rsp + 56]
    lea rax, [r12 + 4]
    cmp rax, qword [rsp + 24]
    ja .ed_not_found

    mov rsi, qword [rsp + 16]
    mov r13d, dword [rsi + r12]
    mov eax, r13d
    shr eax, 30
    cmp eax, 3
    jne .ed_skip4
    cmp r13d, apm4r.PM4_PKT3_NOP_PAD
    je .ed_skip4

    mov r14d, r13d
    shr r14d, 16
    and r14d, 0x3fff
    inc r14d                    // payload_dwords
    mov r15d, r13d
    shr r15d, 8
    and r15d, 0xff              // opcode

    lea rcx, [r14 * 4 + 4]
    add rcx, r12
    cmp rcx, qword [rsp + 24]
    ja .ed_not_found
    mov qword [rsp + 56], rcx

    mov rdi, qword [rsp + 0]
    mov esi, khd.KHD_FAM_AMD_TYPE3
    mov edx, r15d
    mov rcx, qword [rsp + 8]
    call klook.khd_find_opcode
    test rax, rax
    jz .ed_lp
    mov rbx, rax
    mov eax, dword [rbx + khd.KhdPktOpcode.flags]

    test eax, khd.KHD_OPF_REG_WRITE
    jnz .ed_reg_wr

    test eax, khd.KHD_OPF_DISPATCH
    jz .ed_lp

    mov ecx, dword [rsp + 52]
    inc dword [rsp + 52]
    mov r8, qword [rsp + 32]
    cmp ecx, dword [r8 + GpuExtractCfg.target_idx]
    jne .ed_lp

    // ---- Found target dispatch at byte_off=r12, payload_dwords=r14 ----
    // Fill optional out_info
    mov rdi, qword [r8 + GpuExtractCfg.out_info]
    test rdi, rdi
    jz .ed_synth
    push rcx
    lea rsi, [rsp + 112 + 8]
    mov edx, dword [rsp + 48 + 8]
    mov r8, qword [rsp + 16 + 8]
    add r8, r12
    mov r9d, r12d
    call _fill_dispatch_info
    pop rcx

.ed_synth:
    // Synthesize standalone IB in out_ib_buf:
    //   1. Preamble ACQUIRE_MEM (8 dwords = 32 bytes)
    //   2. One 3-dword SET_*_REG packet per tracked register (3*4 = 12 bytes each)
    //   3. Exact target DISPATCH packet ((1 + r14) * 4 bytes)
    //   4. Postamble EVENT_WRITE(CS_PARTIAL_FLUSH) (2 dw) + ACQUIRE_MEM(WB+INV) (8 dw)
    //   5. Pad to 8-dword (32-byte) boundary with PM4_PKT3_NOP_PAD
    mov r8, qword [rsp + 32]
    mov r9, qword [r8 + GpuExtractCfg.out_ib_buf]
    mov r10, qword [r8 + GpuExtractCfg.out_ib_cap]
    xor r11d, r11d              // cur_dw = 0

    // Check minimum capacity for preamble (8 dw)
    cmp r10, 64
    jb .ed_pool_err

    // 1. Preamble ACQUIRE_MEM (compute shader_type=1)
    mov dword [r9 + 0], (3 << apm4r.PM4_TYPE3_SHIFT) | (6 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_ACQUIRE_MEM << apm4r.PM4_OPCODE_SHIFT) | (apm4r.PM4_SHADER_TYPE_COMPUTE << apm4r.PM4_SHADER_TYPE_SHIFT)
    mov dword [r9 + 4], 0
    mov dword [r9 + 8], 0xffffffff
    mov dword [r9 + 12], 0xff
    mov dword [r9 + 16], 0
    mov dword [r9 + 20], 0
    mov dword [r9 + 24], 0xa
    mov dword [r9 + 28], GCR_PRE_INV
    mov r11d, 8

    // 2. Emit each tracked register as a 3-dword SET_*_REG packet
    xor ebx, ebx
    mov ecx, dword [rsp + 48]   // reg_cnt
.ed_emit_reg:
    cmp ebx, ecx
    jae .ed_emit_disp
    lea rax, [r11 + 3]
    shl rax, 2
    cmp rax, r10
    ja .ed_pool_err
    imul rdx, rbx, rsch.GpuRegStateEntry.SIZE
    lea rsi, [rsp + 112 + rdx]
    mov eax, dword [rsi + rsch.GpuRegStateEntry.pkt_opcode]
    shl eax, apm4r.PM4_OPCODE_SHIFT
    or eax, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT)
    cmp dword [rsi + rsch.GpuRegStateEntry.space_id], khd.KHD_SPACE_AMD_SH
    jne .ed_er_hdr
    or eax, (apm4r.PM4_SHADER_TYPE_COMPUTE << apm4r.PM4_SHADER_TYPE_SHIFT)
.ed_er_hdr:
    mov dword [r9 + r11*4], eax
    mov eax, dword [rsi + rsch.GpuRegStateEntry.reg_dw_off]
    mov dword [r9 + r11*4 + 4], eax
    mov eax, dword [rsi + rsch.GpuRegStateEntry.val]
    mov dword [r9 + r11*4 + 8], eax
    add r11d, 3
    inc ebx
    jmp .ed_emit_reg

.ed_emit_disp:
    // 3. Copy exact DISPATCH packet (1 + r14 dwords)
    lea ecx, [r14d + 1]
    lea rax, [r11 + rcx + 18]   // include postamble(10) + max pad(7)
    shl rax, 2
    cmp rax, r10
    ja .ed_pool_err
    mov rsi, qword [rsp + 16]
    add rsi, r12
    xor ebx, ebx
.ed_cp_disp:
    cmp ebx, ecx
    jae .ed_emit_post
    mov eax, dword [rsi + rbx*4]
    mov dword [r9 + r11*4], eax
    inc r11d
    inc ebx
    jmp .ed_cp_disp

.ed_emit_post:
    // 4a. EVENT_WRITE(CS_PARTIAL_FLUSH, event_index=4, shader_type=COMPUTE)
    mov dword [r9 + r11*4], (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_EVENT_WRITE << apm4r.PM4_OPCODE_SHIFT) | (apm4r.PM4_SHADER_TYPE_COMPUTE << apm4r.PM4_SHADER_TYPE_SHIFT)
    mov dword [r9 + r11*4 + 4], ag10r.CS_PARTIAL_FLUSH | (4 << apm4r.EVENT_INDEX_SHIFT)
    add r11d, 2

    // 4b. ACQUIRE_MEM(GCR_POST_WB, shader_type=COMPUTE)
    mov dword [r9 + r11*4], (3 << apm4r.PM4_TYPE3_SHIFT) | (6 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_ACQUIRE_MEM << apm4r.PM4_OPCODE_SHIFT) | (apm4r.PM4_SHADER_TYPE_COMPUTE << apm4r.PM4_SHADER_TYPE_SHIFT)
    mov dword [r9 + r11*4 + 4], 0
    mov dword [r9 + r11*4 + 8], 0xffffffff
    mov dword [r9 + r11*4 + 12], 0xff
    mov dword [r9 + r11*4 + 16], 0
    mov dword [r9 + r11*4 + 20], 0
    mov dword [r9 + r11*4 + 24], 0xa
    mov dword [r9 + r11*4 + 28], GCR_POST_WB
    add r11d, 8

    // 5. Pad to 8-dword boundary with PM4_PKT3_NOP_PAD
.ed_pad_lp:
    test r11d, 7
    jz .ed_done_ok
    mov dword [r9 + r11*4], apm4r.PM4_PKT3_NOP_PAD
    inc r11d
    jmp .ed_pad_lp

.ed_done_ok:
    shl r11d, 2                 // total bytes
    mov r8, qword [rsp + 32]
    mov rdi, qword [r8 + GpuExtractCfg.out_info]
    test rdi, rdi
    jz .ed_ret_sz
    mov dword [rdi + rsch.GpuDispatchInfo.out_ib_bytes], r11d
.ed_ret_sz:
    mov eax, r11d
    jmp .ed_ret

.ed_reg_wr:
    cmp r14d, 2
    jb .ed_lp
    mov rsi, qword [rsp + 16]
    lea rsi, [rsi + r12 + 4]
    mov eax, dword [rsi]
    and eax, 0xffff
    mov dword [rsp + 64], eax
    movzx eax, word [rbx + khd.KhdPktOpcode.reg_space_id]
    mov dword [rsp + 68], eax
    mov qword [rsp + 72], rsi
    mov dword [rsp + 80], 1
.ed_rw_lp:
    mov eax, dword [rsp + 80]
    cmp eax, r14d
    jae .ed_lp
    mov rsi, qword [rsp + 72]
    mov r8d, dword [rsi + rax*4]
    lea ecx, [eax - 1]
    add ecx, dword [rsp + 64]
    lea rdi, [rsp + 112]
    lea rsi, [rsp + 48]
    mov edx, dword [rsp + 68]
    mov r9d, r15d
    call _reg_state_set
    inc dword [rsp + 80]
    jmp .ed_rw_lp

.ed_skip4:
    add qword [rsp + 56], 4
    jmp .ed_lp

.ed_not_found:
    mov rax, rsch.GREP_ERR_NO_DISPATCH
    jmp .ed_ret
.ed_pool_err:
    mov rax, rsch.GREP_ERR_POOL_FULL
.ed_ret:
    add rsp, 4208
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

end
end
