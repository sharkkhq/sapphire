// tools/defogger/diff/gpu_bufdiff.asm — Layer 1: Typed GPU Output Buffer Differential & Provenance Attribution
// Zero OS calls, zero global mutable state, 0 bytes emitted on import.
// Supports element-typed comparisons (u8, u32, i32, f32 with explicit IEEE-754 ULP tolerance, u64),
// writing-dispatch identification from KHD-tracked COMPUTE_USER_DATA_0..7 buffer VAs,
// and shader source-line resolution via .defogger SHADERS / SHADER_RANGES provenance tables.

if_arch x86
    bits 64
end

import "defogger/replay/gpu/schema.asm" as rsch
import "defogger/provenance/sidecar.asm" as sidecar

if_arch x86_64
    contract gpu_f32_ulp_dist
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract gpu_buf_diff
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract gpu_diff_find_writer_dispatch
        inputs    rdi, rsi, rdx, rcx
        outputs   rax, rdx
        clobbers  rcx, r8, r9, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract gpu_diff_resolve_dfg_shader
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
end

region text, align=16
if_arch x86_64

// gpu_f32_ulp_dist(edi=u32 bits_a, esi=u32 bits_b) -> rax=ulp_dist (u64) or -1 if either is NaN
gpu_f32_ulp_dist:
    // Check NaN: (bits & 0x7fffffff) > 0x7f800000
    mov eax, edi
    and eax, 0x7fffffff
    cmp eax, 0x7f800000
    ja .ulp_nan
    mov edx, esi
    and edx, 0x7fffffff
    cmp edx, 0x7f800000
    ja .ulp_nan

    // Convert sign-magnitude IEEE-754 f32 to monotonically ordered u32:
    //   if sign == 0: ord = bits + 0x80000000
    //   if sign == 1: ord = 0x80000000 - (bits & 0x7fffffff)
    // Guarantees +0.0 (0x00000000) and -0.0 (0x80000000) both map to 0x80000000 (0 ULP).
    test edi, 0x80000000
    jnz .ulp_a_neg
    lea ecx, [edi + 0x80000000]
    jmp .ulp_b
.ulp_a_neg:
    mov ecx, 0x80000000
    sub ecx, eax                // eax = bits_a & 0x7fffffff
.ulp_b:
    test esi, 0x80000000
    jnz .ulp_b_neg
    lea eax, [esi + 0x80000000]
    jmp .ulp_sub
.ulp_b_neg:
    mov eax, 0x80000000
    sub eax, edx                // edx = bits_b & 0x7fffffff
.ulp_sub:
    // Absolute difference in unsigned 32-bit space (zero-extended to 64-bit)
    mov eax, eax
    mov ecx, ecx
    cmp rax, rcx
    jae .ulp_ge
    sub rcx, rax
    mov rax, rcx
    ret
.ulp_ge:
    sub rax, rcx
    ret
.ulp_nan:
    mov rax, -1
    ret

// gpu_buf_diff(rdi=buf_a, rsi=buf_b, rdx=byte_len, ecx=elem_type, r8d=ulp_tol, r9=GpuBufDiffResult* out) -> rax=diff_count
gpu_buf_diff:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                // cur_a
    mov r14, rdi                // buf_a base (for byte_off / elem_idx on diff)
    mov r12, rsi                // cur_b
    mov r15d, r8d               // ulp_tol (zero-extended in r15)

    // Zero GpuBufDiffResult (80 bytes = 10 qwords)
    xor eax, eax
    mov r10d, rsch.GpuBufDiffResult.SIZE >> 3
.bd_z:
    mov qword [r9 + r10*8 - 8], rax
    dec r10d
    jnz .bd_z

    mov dword [r9 + rsch.GpuBufDiffResult.elem_type], ecx
    mov dword [r9 + rsch.GpuBufDiffResult.ulp_tol], r15d

    // Dispatch once by elem_type outside the inner loop
    test ecx, ecx
    jz .bd_disp_u8
    cmp ecx, rsch.BUF_ELEM_U64
    je .bd_disp_u64
    cmp ecx, rsch.BUF_ELEM_F32
    je .bd_disp_f32

    // ---- u32 / i32 exact 32-bit comparison ----
    mov rax, rdx
    shr rax, 2
    mov qword [r9 + rsch.GpuBufDiffResult.total_elems], rax
    lea r13, [rbx + rax*4]      // end_a
.bd_u32_lp:
    cmp rbx, r13
    jae .bd_done
    mov eax, dword [rbx]
    mov edx, dword [r12]
    cmp eax, edx
    jne .bd_u32_diff
.bd_u32_nx:
    add rbx, 4
    add r12, 4
    jmp .bd_u32_lp
.bd_u32_diff:
    cmp qword [r9 + rsch.GpuBufDiffResult.diff_count], 0
    jne .bd_u32_inc
    mov r11, rbx
    sub r11, r14                // byte_off
    mov r10, r11
    shr r10, 2                  // elem_idx = byte_off / 4
    mov qword [r9 + rsch.GpuBufDiffResult.first_diff_idx], r10
    mov qword [r9 + rsch.GpuBufDiffResult.first_diff_byte], r11
    mov qword [r9 + rsch.GpuBufDiffResult.first_val_a], rax
    mov qword [r9 + rsch.GpuBufDiffResult.first_val_b], rdx
    mov qword [r9 + rsch.GpuBufDiffResult.first_ulp_dist], 0
.bd_u32_inc:
    inc qword [r9 + rsch.GpuBufDiffResult.diff_count]
    jmp .bd_u32_nx

    // ---- u8 exact 8-bit comparison ----
.bd_disp_u8:
    mov qword [r9 + rsch.GpuBufDiffResult.total_elems], rdx
    lea r13, [rbx + rdx]        // end_a
.bd_u8_lp:
    cmp rbx, r13
    jae .bd_done
    movzx eax, byte [rbx]
    movzx edx, byte [r12]
    cmp eax, edx
    jne .bd_u8_diff
.bd_u8_nx:
    inc rbx
    inc r12
    jmp .bd_u8_lp
.bd_u8_diff:
    cmp qword [r9 + rsch.GpuBufDiffResult.diff_count], 0
    jne .bd_u8_inc
    mov r11, rbx
    sub r11, r14                // byte_off == elem_idx
    mov qword [r9 + rsch.GpuBufDiffResult.first_diff_idx], r11
    mov qword [r9 + rsch.GpuBufDiffResult.first_diff_byte], r11
    mov qword [r9 + rsch.GpuBufDiffResult.first_val_a], rax
    mov qword [r9 + rsch.GpuBufDiffResult.first_val_b], rdx
    mov qword [r9 + rsch.GpuBufDiffResult.first_ulp_dist], 0
.bd_u8_inc:
    inc qword [r9 + rsch.GpuBufDiffResult.diff_count]
    jmp .bd_u8_nx

    // ---- u64 exact 64-bit comparison ----
.bd_disp_u64:
    mov rax, rdx
    shr rax, 3
    mov qword [r9 + rsch.GpuBufDiffResult.total_elems], rax
    lea r13, [rbx + rax*8]      // end_a
.bd_u64_lp:
    cmp rbx, r13
    jae .bd_done
    mov rax, qword [rbx]
    mov rdx, qword [r12]
    cmp rax, rdx
    jne .bd_u64_diff
.bd_u64_nx:
    add rbx, 8
    add r12, 8
    jmp .bd_u64_lp
.bd_u64_diff:
    cmp qword [r9 + rsch.GpuBufDiffResult.diff_count], 0
    jne .bd_u64_inc
    mov r11, rbx
    sub r11, r14                // byte_off
    mov r10, r11
    shr r10, 3                  // elem_idx = byte_off / 8
    mov qword [r9 + rsch.GpuBufDiffResult.first_diff_idx], r10
    mov qword [r9 + rsch.GpuBufDiffResult.first_diff_byte], r11
    mov qword [r9 + rsch.GpuBufDiffResult.first_val_a], rax
    mov qword [r9 + rsch.GpuBufDiffResult.first_val_b], rdx
    mov qword [r9 + rsch.GpuBufDiffResult.first_ulp_dist], 0
.bd_u64_inc:
    inc qword [r9 + rsch.GpuBufDiffResult.diff_count]
    jmp .bd_u64_nx

    // ---- f32 IEEE-754 ULP comparison with bit-identical non-NaN fast path ----
.bd_disp_f32:
    mov rax, rdx
    shr rax, 2
    mov qword [r9 + rsch.GpuBufDiffResult.total_elems], rax
    lea r13, [rbx + rax*4]      // end_a
.bd_f32_lp:
    cmp rbx, r13
    jae .bd_done
    mov edi, dword [rbx]
    mov esi, dword [r12]
    cmp edi, esi
    jne .bd_f32_slow
    mov eax, edi
    and eax, 0x7fffffff
    cmp eax, 0x7f800000
    ja .bd_f32_nan
.bd_f32_nx:
    add rbx, 4
    add r12, 4
    jmp .bd_f32_lp

.bd_f32_slow:
    call gpu_f32_ulp_dist       // preserves rdi, rsi, r9, rbx, r12..r15
    cmp rax, -1
    je .bd_f32_nan
    // Track max_ulp_dist
    cmp rax, qword [r9 + rsch.GpuBufDiffResult.max_ulp_dist]
    jbe .bd_f32_chk
    mov qword [r9 + rsch.GpuBufDiffResult.max_ulp_dist], rax
.bd_f32_chk:
    cmp rax, r15                // r15 = zero-extended ulp_tol
    jbe .bd_f32_nx              // within explicit ULP tolerance!
    mov rcx, rax                // ulp_dist
    mov eax, edi                // bits_a
    mov edx, esi                // bits_b
    jmp .bd_f32_diff

.bd_f32_nan:
    mov dword [r9 + rsch.GpuBufDiffResult.has_nan], 1
    mov eax, edi
    mov edx, esi
    mov rcx, -1

.bd_f32_diff:
    cmp qword [r9 + rsch.GpuBufDiffResult.diff_count], 0
    jne .bd_f32_inc
    mov r11, rbx
    sub r11, r14                // byte_off
    mov r10, r11
    shr r10, 2                  // elem_idx = byte_off / 4
    mov qword [r9 + rsch.GpuBufDiffResult.first_diff_idx], r10
    mov qword [r9 + rsch.GpuBufDiffResult.first_diff_byte], r11
    mov qword [r9 + rsch.GpuBufDiffResult.first_val_a], rax
    mov qword [r9 + rsch.GpuBufDiffResult.first_val_b], rdx
    mov qword [r9 + rsch.GpuBufDiffResult.first_ulp_dist], rcx
.bd_f32_inc:
    inc qword [r9 + rsch.GpuBufDiffResult.diff_count]
    jmp .bd_f32_nx

.bd_done:
    mov rax, qword [r9 + rsch.GpuBufDiffResult.diff_count]
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// gpu_diff_find_writer_dispatch(rdi=GpuDispatchInfo* arr, esi=disp_cnt, rdx=bo_gpu_va, rcx=bo_size) -> rax=dispatch_idx or -1, rdx=buf_slot(0..3)
// Identifies which compute dispatch bound a buffer pointer inside [bo_gpu_va, bo_gpu_va + bo_size)
// via COMPUTE_USER_DATA_0..7 (4 x 64-bit buffer VAs).
gpu_diff_find_writer_dispatch:
    lea r8, [rdx + rcx]         // bo_end
    xor r9d, r9d                // i = 0
.fw_lp:
    cmp r9d, esi
    jae .fw_none
    imul r10, r9, rsch.GpuDispatchInfo.SIZE
    add r10, rdi
    // Check buffer slots 0..3: user_data[slot*2] (lo) | (user_data[slot*2+1] << 32)
    xor r11d, r11d              // slot = 0..3
.fw_slot:
    cmp r11d, 4
    jae .fw_nx
    mov eax, dword [r10 + rsch.GpuDispatchInfo.user_data + r11*8]
    mov ecx, dword [r10 + rsch.GpuDispatchInfo.user_data + r11*8 + 4]
    shl rcx, 32
    or rax, rcx                 // buf_va
    test rax, rax
    jz .fw_slot_nx
    cmp rax, rdx
    jb .fw_slot_nx
    cmp rax, r8
    jae .fw_slot_nx
    // Match! Return dispatch_idx in rax, slot in rdx
    mov eax, dword [r10 + rsch.GpuDispatchInfo.dispatch_idx]
    mov rdx, r11
    ret
.fw_slot_nx:
    inc r11d
    jmp .fw_slot
.fw_nx:
    inc r9d
    jmp .fw_lp
.fw_none:
    mov rax, -1
    xor edx, edx
    ret

// gpu_diff_resolve_dfg_shader(rdi=DefoggerView*, esi=shader_idx, rdx=u64* out_name_cstr, rcx=u64* out_file_cstr) -> rax=emit_line (or 0 if unavailable)
// Resolves shader name, source file path, and source line from .defogger SHADERS table.
gpu_diff_resolve_dfg_shader:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi                // DefoggerView*
    mov r12, rdx                // out_name_cstr
    mov r13, rcx                // out_file_cstr
    test r12, r12
    jz .rk_z2
    mov qword [r12], 0
.rk_z2:
    test r13, r13
    jz .rk_go
    mov qword [r13], 0
.rk_go:
    test rbx, rbx
    jz .rk_none
    mov rdi, rbx
    call sidecar.shader_get
    test rax, rax
    jz .rk_none
    mov r14, rax                // Shader*

    // Resolve shader name string
    test r12, r12
    jz .rk_file
    mov rdi, rbx
    mov esi, dword [r14 + sidecar.SH_NAME_STR]
    call sidecar.get_string
    mov qword [r12], rax

.rk_file:
    // Resolve emit file path string
    test r13, r13
    jz .rk_line
    mov rdi, rbx
    mov esi, dword [r14 + sidecar.SH_EMIT_FILE]
    call sidecar.file_get
    test rax, rax
    jz .rk_line
    mov esi, dword [rax + 0]    // File.path_str at +0
    mov rdi, rbx
    call sidecar.get_string
    mov qword [r13], rax

.rk_line:
    mov eax, dword [r14 + sidecar.SH_EMIT_LINE]
    jmp .rk_ret
.rk_none:
    xor eax, eax
.rk_ret:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

end
end
