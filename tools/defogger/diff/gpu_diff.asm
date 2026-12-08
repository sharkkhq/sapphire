// tools/defogger/diff/gpu_diff.asm — Layer 1: RDNA2 vs RDNA3 PM4 Packet-Stream Semantic Differential
// Decodes two AMD PM4 binary command streams via KHD v1 (KHD_GEN_AMD_GFX103 vs KHD_GEN_AMD_GFX11),
// skips NOP/filler packets, aligns packets by semantic intent (register name / opcode semantics),
// and reports field-level bitfield/payload differences.
// Dependencies: diff/{types,align}.asm, desc/{schema,lookup}.asm, platform/linux/io.asm
// Regions: text, rodata

import "defogger/diff/types.asm" as dt
import "defogger/diff/align.asm" as aln
import "defogger/desc/schema.asm" as khd
import "defogger/desc/lookup.asm" as klook
import "defogger/platform/linux/io.asm" as io

if_arch x86
    bits 64
end

if_arch x86_64
    contract gpu_parse_stream
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract gpu_diff_streams
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
end

region rodata, align=8
if_arch x86_64
    s_gpu_hdr:     byte "gpu diff (RDNA2 gfx10.3 vs RDNA3 gfx11): ", 0
    s_gpu_pkts:    byte "semantic packets rdna2=", 0
    s_gpu_pkts2:   byte " rdna3=", 0
    s_gpu_ok:      byte "[GPU_MATCH] streams semantically identical\n", 0
    s_gpu_fdiff:   byte "[GPU_FIELD_DIFF] pkt#", 0
    s_gpu_op:      byte " op=", 0
    s_gpu_reg:     byte " reg=", 0
    s_gpu_fld:     byte " field=", 0
    s_gpu_r2:      byte " rdna2=", 0
    s_gpu_r3:      byte " rdna3=", 0
    s_gpu_sdiff:   byte "[GPU_SEM_DIFF] pkt#", 0
    s_gpu_wdiff:   byte " word[", 0
    s_gpu_rb:      byte "]", 0
    s_gpu_sum:     byte "gpu diff summary: aligned=", 0
    s_gpu_diffs:   byte " diffs=", 0
    s_gpu_unk:     byte "<undescribed>", 0
end
end

region text, align=16
if_arch x86_64

// gpu_parse_stream(rdi=khd_base, rsi=gen_mask, rdx=stream_ptr, rcx=stream_bytes, r8=pkts_out, r9=max_pkts) -> rax=pkt_count
// Parses AMD PM4 Type-3/Type-2 packets, skips NOPs, expands SET_*_REG multi-register writes
// into individual semantic GpuDiffPacket entries keyed by KHD register name hash!
gpu_parse_stream:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 80
    // [rsp+0]  khd_base
    // [rsp+8]  gen_mask
    // [rsp+16] stream_ptr
    // [rsp+24] stream_bytes
    // [rsp+32] pkts_out
    // [rsp+40] max_pkts
    // [rsp+48] out_cnt
    // [rsp+56] orig_pkt_idx
    // [rsp+64] byte_off

    mov qword [rsp + 0], rdi
    mov qword [rsp + 8], rsi
    mov qword [rsp + 16], rdx
    mov qword [rsp + 24], rcx
    mov qword [rsp + 32], r8
    mov qword [rsp + 40], r9
    mov qword [rsp + 48], 0
    mov qword [rsp + 56], 0
    mov qword [rsp + 64], 0

.gp_lp:
    mov r12, qword [rsp + 64]   // byte_off
    lea rax, [r12 + 4]
    cmp rax, qword [rsp + 24]
    ja .gp_done

    mov rsi, qword [rsp + 16]
    mov r13d, dword [rsi + r12] // hdr dword
    mov eax, r13d
    shr eax, 30

    // Type-2 filler: header-only, skip
    cmp eax, 2
    je .gp_skip4

    // Type-3 packet
    cmp eax, 3
    jne .gp_skip4

    // Special AMD header-only NOP (0xffff1000)
    cmp r13d, 0xffff1000
    je .gp_skip4

    // count = ((hdr >> 16) & 0x3FFF) + 1 payload dwords
    mov r14d, r13d
    shr r14d, 16
    and r14d, 0x3FFF
    inc r14d                    // payload_dwords
    mov r15d, r13d
    shr r15d, 8
    and r15d, 0xFF              // opcode

    // Advance byte_off = r12 + 4 + r14 * 4
    lea rcx, [r14 * 4 + 4]
    add rcx, r12
    cmp rcx, qword [rsp + 24]
    ja .gp_done
    mov qword [rsp + 64], rcx
    inc qword [rsp + 56]

    // Look up opcode in KHD
    mov rdi, qword [rsp + 0]
    mov esi, khd.KHD_FAM_AMD_TYPE3
    mov edx, r15d
    mov rcx, qword [rsp + 8]
    call klook.khd_find_opcode
    mov rbx, rax                // KhdPktOpcode* (or 0)

    // Skip NOP opcodes (KHD_OPF_NOP)
    test rbx, rbx
    jz .gp_emit_generic
    mov eax, dword [rbx + khd.KhdPktOpcode.flags]
    test eax, khd.KHD_OPF_NOP
    jnz .gp_lp

    // If KHD_OPF_REG_WRITE and payload_dwords >= 2, expand each written register!
    test eax, khd.KHD_OPF_REG_WRITE
    jz .gp_emit_generic
    cmp r14d, 2
    jb .gp_emit_generic

    // Look up space base_addr for reg_space_id (e.g. SH=0xb000, CONTEXT=0x28000, UCONFIG=0x30000)
    mov rdi, qword [rsp + 0]
    movzx esi, word [rbx + khd.KhdPktOpcode.reg_space_id]
    call klook.khd_find_space
    xor r8d, r8d
    test rax, rax
    jz .gp_sp_zero
    mov r8, qword [rax + khd.KhdSpace.base_addr]
.gp_sp_zero:
    // payload[0] = reg_off (in dwords from space base -> byte offset = base_addr + dword_off * 4)
    mov rsi, qword [rsp + 16]
    lea rsi, [rsi + r12 + 4]    // payload_ptr
    mov eax, dword [rsi]
    and eax, 0xFFFF             // mask off index bits if SET_*_REG_INDEX
    shl eax, 2                  // byte_reg_off
    add rax, r8                 // full space offset = base_addr + byte_reg_off
    push rsi                    // [rsp+16] payload_ptr
    push rax                    // [rsp+8]  base_reg_off
    mov eax, 1
    push rax                    // [rsp+0]  word_i = 1..payload_dwords-1

.gp_reg_lp:
    mov rax, qword [rsp + 0]
    cmp rax, r14
    jae .gp_reg_done

    mov rcx, qword [rsp + 48 + 24] // out_cnt
    cmp rcx, qword [rsp + 40 + 24] // max_pkts
    jae .gp_reg_done

    imul rdx, rcx, dt.GpuDiffPacket.SIZE
    add rdx, qword [rsp + 32 + 24]
    inc qword [rsp + 48 + 24]

    // reg_off = base_reg_off + (word_i - 1) * 4
    mov r8, qword [rsp + 0]
    dec r8
    shl r8, 2
    add r8, qword [rsp + 8]     // reg_byte_off

    mov eax, dword [rsp + 56 + 24]
    mov dword [rdx + dt.GpuDiffPacket.pkt_idx], eax
    mov dword [rdx + dt.GpuDiffPacket.byte_off], r12d
    mov dword [rdx + dt.GpuDiffPacket.sem_kind], dt.GPU_SEM_REG_WRITE
    mov dword [rdx + dt.GpuDiffPacket.opcode], r15d
    movzx eax, word [rbx + khd.KhdPktOpcode.reg_space_id]
    mov dword [rdx + dt.GpuDiffPacket.reg_space], eax
    mov dword [rdx + dt.GpuDiffPacket.reg_off], r8d
    mov qword [rdx + dt.GpuDiffPacket.op_ptr], rbx
    mov rsi, qword [rsp + 16]
    mov qword [rdx + dt.GpuDiffPacket.payload_ptr], rsi
    mov dword [rdx + dt.GpuDiffPacket.payload_dwords], r14d
    mov r9, qword [rsp + 0]
    mov eax, dword [rsi + r9 * 4]
    mov dword [rdx + dt.GpuDiffPacket.reg_val_dword], eax

    // Look up KhdReg by (space, reg_off, gen_mask)
    push rdx
    mov rdi, qword [rsp + 0 + 32]
    movzx esi, word [rbx + khd.KhdPktOpcode.reg_space_id]
    mov rdx, r8
    mov rcx, qword [rsp + 8 + 32]
    call klook.khd_find_reg
    pop rdx
    mov qword [rdx + dt.GpuDiffPacket.reg_ptr], rax

    // Semantic identity hash = hash(reg.name) if described, else (space<<32 | reg_off)
    test rax, rax
    jz .gp_reg_rawhash
    push rdx
    mov rdi, qword [rsp + 0 + 32]
    mov esi, dword [rax + khd.KhdReg.name_off]
    call klook.khd_str
    mov rdi, rax
    call aln.diff_fnv1a
    pop rdx
    mov qword [rdx + dt.GpuDiffPacket.name_hash], rax
    jmp .gp_reg_nx
.gp_reg_rawhash:
    mov eax, dword [rdx + dt.GpuDiffPacket.reg_space]
    shl rax, 32
    mov ecx, dword [rdx + dt.GpuDiffPacket.reg_off]
    or rax, rcx
    mov qword [rdx + dt.GpuDiffPacket.name_hash], rax

.gp_reg_nx:
    inc qword [rsp + 0]
    jmp .gp_reg_lp

.gp_reg_done:
    add rsp, 24
    jmp .gp_lp

.gp_emit_generic:
    mov rcx, qword [rsp + 48]
    cmp rcx, qword [rsp + 40]
    jae .gp_lp
    imul rdx, rcx, dt.GpuDiffPacket.SIZE
    add rdx, qword [rsp + 32]
    inc qword [rsp + 48]

    mov eax, dword [rsp + 56]
    mov dword [rdx + dt.GpuDiffPacket.pkt_idx], eax
    mov dword [rdx + dt.GpuDiffPacket.byte_off], r12d
    mov dword [rdx + dt.GpuDiffPacket.opcode], r15d
    mov dword [rdx + dt.GpuDiffPacket.reg_space], 0
    mov dword [rdx + dt.GpuDiffPacket.reg_off], 0
    mov qword [rdx + dt.GpuDiffPacket.op_ptr], rbx
    mov qword [rdx + dt.GpuDiffPacket.reg_ptr], 0
    mov rsi, qword [rsp + 16]
    lea rsi, [rsi + r12 + 4]
    mov qword [rdx + dt.GpuDiffPacket.payload_ptr], rsi
    mov dword [rdx + dt.GpuDiffPacket.payload_dwords], r14d
    mov dword [rdx + dt.GpuDiffPacket.reg_val_dword], 0

    // Classify semantic kind from KhdPktOpcode.flags
    mov eax, dt.GPU_SEM_OTHER
    test rbx, rbx
    jz .gp_set_sem
    mov ecx, dword [rbx + khd.KhdPktOpcode.flags]
    test ecx, khd.KHD_OPF_DISPATCH
    jz .gp_c_draw
    mov eax, dt.GPU_SEM_DISPATCH
    jmp .gp_set_sem
.gp_c_draw:
    test ecx, khd.KHD_OPF_DRAW
    jz .gp_c_bar
    mov eax, dt.GPU_SEM_DRAW
    jmp .gp_set_sem
.gp_c_bar:
    test ecx, khd.KHD_OPF_BARRIER
    jz .gp_c_ib
    mov eax, dt.GPU_SEM_BARRIER
    jmp .gp_set_sem
.gp_c_ib:
    test ecx, khd.KHD_OPF_NESTED_IB
    jz .gp_set_sem
    mov eax, dt.GPU_SEM_IB
.gp_set_sem:
    mov dword [rdx + dt.GpuDiffPacket.sem_kind], eax

    // Semantic hash = hash(opcode.name) if described, else opcode
    test rbx, rbx
    jz .gp_gen_rawhash
    push rdx
    mov rdi, qword [rsp + 8]
    mov esi, dword [rbx + khd.KhdPktOpcode.name_off]
    call klook.khd_str
    mov rdi, rax
    call aln.diff_fnv1a
    pop rdx
    mov qword [rdx + dt.GpuDiffPacket.name_hash], rax
    jmp .gp_lp
.gp_gen_rawhash:
    mov qword [rdx + dt.GpuDiffPacket.name_hash], r15
    jmp .gp_lp

.gp_skip4:
    add qword [rsp + 64], 4
    jmp .gp_lp

.gp_done:
    mov rax, qword [rsp + 48]
    add rsp, 80
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// gpu_diff_streams(rdi=khd_base, rsi=pkts_r2, rdx=cnt_r2, rcx=pkts_r3, r8=cnt_r3, r9=0) -> rax=diff_count
// Aligns RDNA2 vs RDNA3 semantic packets and prints field-level bitfield/payload differences.
gpu_diff_streams:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 96
    // [rsp+0]  khd_base
    // [rsp+8]  pkts_r2
    // [rsp+16] cnt_r2
    // [rsp+24] pkts_r3
    // [rsp+32] cnt_r3
    // [rsp+40] i
    // [rsp+48] j
    // [rsp+56] aligned_cnt
    // [rsp+64] diff_cnt
    // [rsp+72] field_i

    mov qword [rsp + 0], rdi
    mov qword [rsp + 8], rsi
    mov qword [rsp + 16], rdx
    mov qword [rsp + 24], rcx
    mov qword [rsp + 32], r8
    mov qword [rsp + 40], 0
    mov qword [rsp + 48], 0
    mov qword [rsp + 56], 0
    mov qword [rsp + 64], 0

    // Header
    lea rdi, [s_gpu_hdr]
    call io.write_cstr
    lea rdi, [s_gpu_pkts]
    call io.write_cstr
    mov rdi, qword [rsp + 16]
    call io.write_dec64
    lea rdi, [s_gpu_pkts2]
    call io.write_cstr
    mov rdi, qword [rsp + 32]
    call io.write_dec64
    call io.write_nl

.gd_lp:
    mov r12, qword [rsp + 40]   // i
    mov r13, qword [rsp + 48]   // j
    cmp r12, qword [rsp + 16]
    jae .gd_done
    cmp r13, qword [rsp + 32]
    jae .gd_done

    imul r14, r12, dt.GpuDiffPacket.SIZE
    add r14, qword [rsp + 8]    // p2
    imul r15, r13, dt.GpuDiffPacket.SIZE
    add r15, qword [rsp + 24]   // p3

    // Check semantic match: same sem_kind AND same name_hash
    mov eax, dword [r14 + dt.GpuDiffPacket.sem_kind]
    cmp eax, dword [r15 + dt.GpuDiffPacket.sem_kind]
    jne .gd_sem_mismatch
    mov rcx, qword [r14 + dt.GpuDiffPacket.name_hash]
    cmp rcx, qword [r15 + dt.GpuDiffPacket.name_hash]
    jne .gd_sem_mismatch

    // Aligned!
    inc qword [rsp + 56]
    cmp eax, dt.GPU_SEM_REG_WRITE
    je .gd_cmp_reg

    // Generic packet: compare payload dwords (and report KHD packet fields if described)
    mov ecx, dword [r14 + dt.GpuDiffPacket.payload_dwords]
    cmp ecx, dword [r15 + dt.GpuDiffPacket.payload_dwords]
    jbe .gd_pw_min
    mov ecx, dword [r15 + dt.GpuDiffPacket.payload_dwords]
.gd_pw_min:
    xor ebx, ebx                // w = 0..min_words-1
.gd_pw_lp:
    cmp ebx, ecx
    jae .gd_adv
    mov r8, qword [r14 + dt.GpuDiffPacket.payload_ptr]
    mov r9, qword [r15 + dt.GpuDiffPacket.payload_ptr]
    mov eax, dword [r8 + rbx * 4]
    mov edx, dword [r9 + rbx * 4]
    cmp eax, edx
    je .gd_pw_nx

    // Field/word difference!
    inc qword [rsp + 64]
    push rcx
    push rax
    push rdx
    lea rdi, [s_gpu_fdiff]
    call io.write_cstr
    mov edi, dword [r14 + dt.GpuDiffPacket.pkt_idx]
    call io.write_dec64
    lea rdi, [s_gpu_op]
    call io.write_cstr
    mov rax, qword [r14 + dt.GpuDiffPacket.op_ptr]
    test rax, rax
    jz .gd_pw_unk
    mov rdi, qword [rsp + 0 + 24]
    mov esi, dword [rax + khd.KhdPktOpcode.name_off]
    call klook.khd_str
    mov rdi, rax
    call io.write_cstr
    jmp .gd_pw_idx
.gd_pw_unk:
    lea rdi, [s_gpu_unk]
    call io.write_cstr
.gd_pw_idx:
    lea rdi, [s_gpu_wdiff]
    call io.write_cstr
    mov edi, ebx
    call io.write_dec64
    lea rdi, [s_gpu_rb]
    call io.write_cstr
    lea rdi, [s_gpu_r2]
    call io.write_cstr
    mov rdi, qword [rsp + 8]    // r2 val
    call io.write_hex32
    lea rdi, [s_gpu_r3]
    call io.write_cstr
    mov rdi, qword [rsp + 0]    // r3 val
    call io.write_hex32
    call io.write_nl
    pop rdx
    pop rax
    pop rcx

.gd_pw_nx:
    inc ebx
    jmp .gd_pw_lp

.gd_cmp_reg:
    // Compare register dword values
    mov eax, dword [r14 + dt.GpuDiffPacket.reg_val_dword]
    mov edx, dword [r15 + dt.GpuDiffPacket.reg_val_dword]
    cmp eax, edx
    je .gd_adv

    // If KhdReg has bitfields, report each differing bitfield!
    mov rbx, qword [r14 + dt.GpuDiffPacket.reg_ptr]
    test rbx, rbx
    jz .gd_reg_raw_diff
    mov ecx, dword [rbx + khd.KhdReg.field_count]
    test ecx, ecx
    jz .gd_reg_raw_diff

    mov qword [rsp + 72], 0     // field_i = 0
    xor r12d, r12d              // reported_any = 0
.gd_fld_lp:
    mov rcx, qword [rsp + 72]
    cmp ecx, dword [rbx + khd.KhdReg.field_count]
    jae .gd_fld_end

    imul rax, rcx, khd.KhdField.SIZE
    mov edx, dword [rbx + khd.KhdReg.field_off]
    add rax, rdx
    add rax, qword [rsp + 0]    // KhdField*

    // Extract field value from r14 (rdna2) and r15 (rdna3)
    movzx ecx, byte [rax + khd.KhdField.lsb]
    movzx r8d, byte [rax + khd.KhdField.width]
    mov r9d, dword [r14 + dt.GpuDiffPacket.reg_val_dword]
    shr r9d, cl
    mov r10d, dword [r15 + dt.GpuDiffPacket.reg_val_dword]
    shr r10d, cl
    // Mask to width bits
    cmp r8d, 32
    jae .gd_fld_cmp
    mov r11d, 1
    mov ecx, r8d
    shl r11d, cl
    dec r11d
    and r9d, r11d
    and r10d, r11d
.gd_fld_cmp:
    cmp r9d, r10d
    je .gd_fld_nx

    // Differing bitfield!
    inc qword [rsp + 64]
    mov r12d, 1
    push rax                    // KhdField*
    push r9                     // val_r2
    push r10                    // val_r3
    lea rdi, [s_gpu_fdiff]
    call io.write_cstr
    mov edi, dword [r14 + dt.GpuDiffPacket.pkt_idx]
    call io.write_dec64
    lea rdi, [s_gpu_reg]
    call io.write_cstr
    mov rdi, qword [rsp + 0 + 24]
    mov esi, dword [rbx + khd.KhdReg.name_off]
    call klook.khd_str
    mov rdi, rax
    call io.write_cstr
    lea rdi, [s_gpu_fld]
    call io.write_cstr
    mov rax, qword [rsp + 16]   // KhdField*
    mov rdi, qword [rsp + 0 + 24]
    mov esi, dword [rax + khd.KhdField.name_off]
    call klook.khd_str
    mov rdi, rax
    call io.write_cstr
    lea rdi, [s_gpu_r2]
    call io.write_cstr
    mov rdi, qword [rsp + 8]
    call io.write_hex32
    lea rdi, [s_gpu_r3]
    call io.write_cstr
    mov rdi, qword [rsp + 0]
    call io.write_hex32
    call io.write_nl
    pop r10
    pop r9
    pop rax

.gd_fld_nx:
    inc qword [rsp + 72]
    jmp .gd_fld_lp

.gd_fld_end:
    test r12d, r12d
    jnz .gd_adv

.gd_reg_raw_diff:
    inc qword [rsp + 64]
    lea rdi, [s_gpu_fdiff]
    call io.write_cstr
    mov edi, dword [r14 + dt.GpuDiffPacket.pkt_idx]
    call io.write_dec64
    lea rdi, [s_gpu_reg]
    call io.write_cstr
    mov rbx, qword [r14 + dt.GpuDiffPacket.reg_ptr]
    test rbx, rbx
    jz .gd_rr_unk
    mov rdi, qword [rsp + 0]
    mov esi, dword [rbx + khd.KhdReg.name_off]
    call klook.khd_str
    mov rdi, rax
    call io.write_cstr
    jmp .gd_rr_vals
.gd_rr_unk:
    lea rdi, [s_gpu_unk]
    call io.write_cstr
.gd_rr_vals:
    lea rdi, [s_gpu_r2]
    call io.write_cstr
    mov edi, dword [r14 + dt.GpuDiffPacket.reg_val_dword]
    call io.write_hex32
    lea rdi, [s_gpu_r3]
    call io.write_cstr
    mov edi, dword [r15 + dt.GpuDiffPacket.reg_val_dword]
    call io.write_hex32
    call io.write_nl
    jmp .gd_adv

.gd_sem_mismatch:
    inc qword [rsp + 64]
    lea rdi, [s_gpu_sdiff]
    call io.write_cstr
    mov edi, dword [r14 + dt.GpuDiffPacket.pkt_idx]
    call io.write_dec64
    lea rdi, [s_gpu_r2]
    call io.write_cstr
    mov rax, qword [r14 + dt.GpuDiffPacket.op_ptr]
    test rax, rax
    jz .gd_sm_u2
    mov rdi, qword [rsp + 0]
    mov esi, dword [rax + khd.KhdPktOpcode.name_off]
    call klook.khd_str
    mov rdi, rax
    call io.write_cstr
    jmp .gd_sm_3
.gd_sm_u2:
    lea rdi, [s_gpu_unk]
    call io.write_cstr
.gd_sm_3:
    lea rdi, [s_gpu_r3]
    call io.write_cstr
    mov rax, qword [r15 + dt.GpuDiffPacket.op_ptr]
    test rax, rax
    jz .gd_sm_u3
    mov rdi, qword [rsp + 0]
    mov esi, dword [rax + khd.KhdPktOpcode.name_off]
    call klook.khd_str
    mov rdi, rax
    call io.write_cstr
    jmp .gd_sm_nl
.gd_sm_u3:
    lea rdi, [s_gpu_unk]
    call io.write_cstr
.gd_sm_nl:
    call io.write_nl

.gd_adv:
    inc qword [rsp + 40]
    inc qword [rsp + 48]
    jmp .gd_lp

.gd_done:
    cmp qword [rsp + 64], 0
    jne .gd_sum
    lea rdi, [s_gpu_ok]
    call io.write_cstr
.gd_sum:
    lea rdi, [s_gpu_sum]
    call io.write_cstr
    mov rdi, qword [rsp + 56]
    call io.write_dec64
    lea rdi, [s_gpu_diffs]
    call io.write_cstr
    mov rdi, qword [rsp + 64]
    call io.write_dec64
    call io.write_nl

    mov rax, qword [rsp + 64]
    add rsp, 96
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

end
end
