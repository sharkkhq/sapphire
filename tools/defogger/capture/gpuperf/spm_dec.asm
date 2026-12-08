// tools/defogger/capture/gpuperf/spm_dec.asm — Layer 1: Freestanding AMD GFX10.3 SPM Ring Decoder
// Zero OS calls. Decodes RLC SPM ring buffer written by hardware:
//   - Bytes [0..31]: header; u32[0] = total bytes written by RLC (ptr_granularity=1 on GFX10.3)
//   - Bytes [32..32+bytes_written): array of samples, each sample_size bytes (multiple of 32B)
//     - Sample offset +0..+7: 64-bit GPU timestamp (when global segment starts with 4x 0xf0f0)
//     - Sample offset +8..+23: up to 8x 16-bit counter samples (c0..c7)
// Citation: Mesa 26.x src/amd/common/ac_spm.c (ac_spm_get_num_samples / ac_spm_get_derived_trace)

import "defogger/capture/gpuperf/abi.asm" as gpabi

if_arch x86
    bits 64
end

if_arch x86_64
    contract spm_decode_ring
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
end

region text, align=16
if_arch x86_64

// spm_decode_ring(rdi=ring_ptr, rsi=ring_cap_bytes, edx=sample_size_bytes,
//                 rcx=SpmSampleRec* out_samples, r8d=out_cap, r9=SpmDecodeResult* out_res) -> rax=num_samples
spm_decode_ring:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi                    // ring_ptr
    mov r12, rcx                    // out_samples
    mov r13d, r8d                   // out_cap
    mov r14, r9                     // out_res

    // Zero SpmDecodeResult (64 bytes)
    xor eax, eax
    mov qword [r14 + 0], rax
    mov qword [r14 + 8], rax
    mov qword [r14 + 16], rax
    mov qword [r14 + 24], rax
    mov qword [r14 + 32], rax
    mov qword [r14 + 40], rax
    mov qword [r14 + 48], rax
    mov qword [r14 + 56], rax

    // Validate ring_cap >= 32 and sample_size >= 32 and (sample_size & 31) == 0
    cmp rsi, 32
    jb .sd_done
    cmp edx, 32
    jb .sd_done
    test edx, 31
    jnz .sd_done

    mov dword [r14 + gpabi.SpmDecodeResult.sample_size], edx
    mov eax, dword [rbx]            // bytes_written = ring[0]
    mov dword [r14 + gpabi.SpmDecodeResult.bytes_written], eax

    // Clamp to ring_cap - 32
    lea rcx, [rsi - 32]
    mov r8d, eax
    cmp r8, rcx
    jbe .sd_no_ovf
    mov dword [r14 + gpabi.SpmDecodeResult.overflowed], 1
    mov r8, rcx
.sd_no_ovf:
    // Check alignment to sample_size (Mesa ac_spm_get_num_samples overflow check)
    mov rax, r8
    mov r9d, edx                    // sample_size
    xor edx, edx
    div r9
    test rdx, rdx
    jz .sd_aligned
    mov dword [r14 + gpabi.SpmDecodeResult.overflowed], 1
.sd_aligned:
    // rax = total samples available
    mov dword [r14 + gpabi.SpmDecodeResult.num_samples], eax
    mov r10d, eax                   // total_samples
    xor r11d, r11d                  // idx = 0
    lea rbx, [rbx + 32]             // skip 32-byte header

.sd_loop:
    cmp r11d, r10d
    jae .sd_done_loop
    mov rax, qword [rbx]            // 64-bit GPU timestamp
    test r11d, r11d
    jnz .sd_not_first
    mov qword [r14 + gpabi.SpmDecodeResult.first_ts], rax
.sd_not_first:
    mov qword [r14 + gpabi.SpmDecodeResult.last_ts], rax

    // Accumulate c0..c3 sums into SpmDecodeResult
    movzx edx, word [rbx + 8]
    add qword [r14 + gpabi.SpmDecodeResult.sum_c0], rdx
    movzx edx, word [rbx + 10]
    add qword [r14 + gpabi.SpmDecodeResult.sum_c1], rdx
    movzx edx, word [rbx + 12]
    add qword [r14 + gpabi.SpmDecodeResult.sum_c2], rdx
    movzx edx, word [rbx + 14]
    add qword [r14 + gpabi.SpmDecodeResult.sum_c3], rdx

    // Store into out_samples if provided and idx < out_cap
    test r12, r12
    jz .sd_next
    cmp r11d, r13d
    jae .sd_next
    mov rcx, r11
    shl rcx, 5                      // * 32 (SpmSampleRec.SIZE)
    add rcx, r12
    mov qword [rcx + gpabi.SpmSampleRec.timestamp], rax
    mov rax, qword [rbx + 8]
    mov qword [rcx + gpabi.SpmSampleRec.c0], rax
    mov rax, qword [rbx + 16]
    mov qword [rcx + gpabi.SpmSampleRec.c4], rax
    mov dword [rcx + gpabi.SpmSampleRec.sample_idx], r11d
    mov eax, dword [r14 + gpabi.SpmDecodeResult.overflowed]
    mov dword [rcx + gpabi.SpmSampleRec.flags], eax

.sd_next:
    add rbx, r9
    inc r11d
    jmp .sd_loop

.sd_done_loop:
    mov eax, r10d
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

.sd_done:
    xor eax, eax
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
end
end
