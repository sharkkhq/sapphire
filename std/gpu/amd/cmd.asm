// std/gpu/amd/cmd.asm — Layer 1: OS-Independent AMD RDNA 2 Command Encoder & Pipeline Builder (x86-64)
// Dependencies: Layer 0 (types.asm, pm4_regs.asm, gfx10_regs.asm), Layer 1 (mem.asm, pm4.asm, compute.asm).
// Zero OS/kernel dependencies; 0 bytes emitted on import. All routines contract-verified.
// Exact API parity with std/gpu/adreno/cmd.asm.

if_arch x86_64
bits 64

import "../types.asm" as gt
import "../mem.asm" as gmem
import "pm4_regs.asm" as apm4r
import "gfx10_regs.asm" as ag10r
import "pm4.asm" as apm4
import "compute.asm" as acs

// ============================================================================
// Machine-Checkable Contracts (x86-64 SysV AMD64)
// ============================================================================

contract amd_pipeline_init
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract amd_pipeline_create
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 144
    stack_net 0
end

contract amd_cmd_begin
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, flags
    stack_max 0
    stack_net 0
end

contract amd_cmd_dispatch
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 288
    stack_net 0
end

contract amd_cmd_barrier
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r10, flags
    stack_max 96
    stack_net 0
end

contract amd_cmd_write32
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r10, flags
    stack_max 80
    stack_net 0
end

contract amd_cmd_write64
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r10, flags
    stack_max 80
    stack_net 0
end

contract amd_cmd_timestamp
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end

contract amd_cmd_marker32
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end

contract amd_cmd_end
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, flags
    stack_max 96
    stack_net 0
end

// ============================================================================
// Implementation
//   region core    : amd_cmd_begin (shared by compute & 3D)
//   region compute : compute pipeline, dispatch, barrier, write32/64, timestamp, end
// ============================================================================

region core, align=16

// amd_cmd_begin(rdi=GpuCmdBuf* cb, rsi=GpuBuffer* ib_buf) -> rax=GPU_OK/-err
amd_cmd_begin:
    test rdi, rdi
    jz .bad
    test rsi, rsi
    jz .bad
    mov rax, [rsi + gt.GpuBuffer.gpu_va]
    mov rcx, [rsi + gt.GpuBuffer.cpu_va]
    mov rdx, [rsi + gt.GpuBuffer.size]
    test rax, rax
    jz .bad
    test rcx, rcx
    jz .bad
    test rax, 3
    jnz .bad
    test rcx, 3
    jnz .bad
    cmp rdx, 64
    jb .bad
    and rdx, -4
    mov [rdi + gt.GpuCmdBuf.ib_gpu_va], rax
    mov [rdi + gt.GpuCmdBuf.ib_cpu_va], rcx
    mov [rdi + gt.GpuCmdBuf.ib_cap_bytes], rdx
    mov qword [rdi + gt.GpuCmdBuf.cursor_bytes], 0
    mov dword [rdi + gt.GpuCmdBuf.dispatch_count], 0
    mov dword [rdi + gt.GpuCmdBuf.flags], 0
    mov dword [rdi + gt.GpuCmdBuf.err], 0
    xor eax, eax
    ret
.bad:
    mov rax, gt.GPU_ERR_INVALID
    ret

end

region compute, align=16

// amd_pipeline_init(rdi=GpuPipeline* out, rsi=GpuShaderDesc* desc, rdx=GpuBuffer* code_buf) -> rax=GPU_OK/-err
amd_pipeline_init:
    frame save rbx, r12, r13, align 16
        test rdi, rdi
        jz .bad
        test rsi, rsi
        jz .bad
        test rdx, rdx
        jz .bad
        mov rbx, rdi                // out
        mov r12, rsi                // desc
        mov r13, rdx                // code_buf

        // Validate RDNA 2 256B-aligned code size & VGPR/workgroup bounds
        mov rax, [r12 + gt.GpuShaderDesc.code_ptr]
        mov rcx, [r12 + gt.GpuShaderDesc.code_bytes]
        test rax, rax
        jz .bad
        test rcx, rcx
        jz .bad
        test rcx, 255
        jnz .bad
        cmp rcx, [r13 + gt.GpuBuffer.size]
        ja .bad
        test qword [r13 + gt.GpuBuffer.gpu_va], 255
        jnz .bad
        mov eax, [r12 + gt.GpuShaderDesc.full_regs]
        test eax, eax
        jz .bad
        cmp eax, 256
        ja .bad
        mov eax, [r12 + gt.GpuShaderDesc.local_x]
        test eax, eax
        jz .bad
        mov eax, [r12 + gt.GpuShaderDesc.local_y]
        test eax, eax
        jz .bad
        mov eax, [r12 + gt.GpuShaderDesc.local_z]
        test eax, eax
        jz .bad

        // Upload shader code into code_buf[0..code_bytes)
        mov rdi, r13
        xor esi, esi
        mov rdx, [r12 + gt.GpuShaderDesc.code_ptr]
        mov rcx, [r12 + gt.GpuShaderDesc.code_bytes]
        call gmem.gpu_buf_upload
        test rax, rax
        jnz .done

        // Copy code_buf (40B) into out.code_buf
        mov rax, [r13 + 0]
        mov [rbx + 0], rax
        mov rax, [r13 + 8]
        mov [rbx + 8], rax
        mov rax, [r13 + 16]
        mov [rbx + 16], rax
        mov rax, [r13 + 24]
        mov [rbx + 24], rax
        mov rax, [r13 + 32]
        mov [rbx + 32], rax

        // Copy metadata fields (desc[8..56) -> out[40..88), 48B)
        mov rax, [r12 + 8]
        mov [rbx + 40], rax
        mov rax, [r12 + 16]
        mov [rbx + 48], rax
        mov rax, [r12 + 24]
        mov [rbx + 56], rax
        mov rax, [r12 + 32]
        mov [rbx + 64], rax
        mov rax, [r12 + 40]
        mov [rbx + 72], rax
        mov rax, [r12 + 48]
        mov [rbx + 80], rax

        xor eax, eax
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// amd_pipeline_create(rdi=GpuPipeline* out, rsi=GpuShaderDesc* desc, rdx=GpuArena* arena) -> rax=GPU_OK/-err
amd_pipeline_create:
    frame save rbx, r12, locals(cbuf: gt.GpuBuffer), align 16
        test rdi, rdi
        jz .bad
        test rsi, rsi
        jz .bad
        test rdx, rdx
        jz .bad
        mov rbx, rdi
        mov r12, rsi

        mov rsi, [r12 + gt.GpuShaderDesc.code_bytes]
        test rsi, rsi
        jz .bad
        test rsi, 255
        jnz .bad

        mov rdi, rdx
        mov edx, 256
        mov ecx, gt.GPU_MEM_SHADER_CODE
        lea r8, [rsp + frame.cbuf]
        call gmem.gpu_arena_alloc
        test rax, rax
        jnz .done

        mov rdi, rbx
        mov rsi, r12
        lea rdx, [rsp + frame.cbuf]
        call amd_pipeline_init
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// amd_cmd_dispatch(rdi=GpuCmdBuf* cb, rsi=GpuDispatch* disp) -> rax=GPU_OK/-err
amd_cmd_dispatch:
    frame save rbx, r12, r13, locals(s: apm4.AmdPm4Stream, d: acs.AmdCsDispatchDesc), align 16
        test rdi, rdi
        jz .bad
        test rsi, rsi
        jz .bad
        mov rbx, rdi
        mov r12, rsi
        mov eax, [rbx + gt.GpuCmdBuf.err]
        test eax, eax
        jnz .sticky

        mov r13, [r12 + gt.GpuDispatch.pipeline_ptr]
        test r13, r13
        jz .bad
        cmp dword [r12 + gt.GpuDispatch.num_uniforms], gt.GPU_MAX_UNIFORMS
        ja .bad

        // Open PM4 stream view over cb's IB buffer
        mov rax, [rbx + gt.GpuCmdBuf.ib_cpu_va]
        mov [rsp + frame.s + apm4.AmdPm4Stream.base], rax
        mov rax, [rbx + gt.GpuCmdBuf.cursor_bytes]
        shr rax, 2
        mov [rsp + frame.s + apm4.AmdPm4Stream.dwords], rax
        mov rax, [rbx + gt.GpuCmdBuf.ib_cap_bytes]
        shr rax, 2
        mov [rsp + frame.s + apm4.AmdPm4Stream.cap], rax

        // Populate AmdCsDispatchDesc from GpuPipeline (r13) + GpuDispatch (r12)
        mov rax, [r13 + gt.GpuPipeline.code_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.d + acs.AmdCsDispatchDesc.shader_gpu_va], rax
        mov eax, [r13 + gt.GpuPipeline.full_regs]
        mov [rsp + frame.d + acs.AmdCsDispatchDesc.vgprs], eax
        mov eax, [r13 + gt.GpuPipeline.const_vec4s]
        mov [rsp + frame.d + acs.AmdCsDispatchDesc.lds_blocks], eax
        mov eax, [r13 + gt.GpuPipeline.local_x]
        mov [rsp + frame.d + acs.AmdCsDispatchDesc.local_x], eax
        mov eax, [r13 + gt.GpuPipeline.local_y]
        mov [rsp + frame.d + acs.AmdCsDispatchDesc.local_y], eax
        mov eax, [r13 + gt.GpuPipeline.local_z]
        mov [rsp + frame.d + acs.AmdCsDispatchDesc.local_z], eax
        mov eax, [r12 + gt.GpuDispatch.grid_x]
        mov [rsp + frame.d + acs.AmdCsDispatchDesc.grid_x], eax
        mov eax, [r12 + gt.GpuDispatch.grid_y]
        mov [rsp + frame.d + acs.AmdCsDispatchDesc.grid_y], eax
        mov eax, [r12 + gt.GpuDispatch.grid_z]
        mov [rsp + frame.d + acs.AmdCsDispatchDesc.grid_z], eax

        // Copy 4x buf_va (32B) + 8x uniforms (32B)
        mov rax, [r12 + gt.GpuDispatch.buf_va + 0]
        mov [rsp + frame.d + acs.AmdCsDispatchDesc.buf_va + 0], rax
        mov rax, [r12 + gt.GpuDispatch.buf_va + 8]
        mov [rsp + frame.d + acs.AmdCsDispatchDesc.buf_va + 8], rax
        mov rax, [r12 + gt.GpuDispatch.buf_va + 16]
        mov [rsp + frame.d + acs.AmdCsDispatchDesc.buf_va + 16], rax
        mov rax, [r12 + gt.GpuDispatch.buf_va + 24]
        mov [rsp + frame.d + acs.AmdCsDispatchDesc.buf_va + 24], rax

        mov rax, [r12 + gt.GpuDispatch.uniforms + 0]
        mov [rsp + frame.d + acs.AmdCsDispatchDesc.uniforms + 0], rax
        mov rax, [r12 + gt.GpuDispatch.uniforms + 8]
        mov [rsp + frame.d + acs.AmdCsDispatchDesc.uniforms + 8], rax
        mov rax, [r12 + gt.GpuDispatch.uniforms + 16]
        mov [rsp + frame.d + acs.AmdCsDispatchDesc.uniforms + 16], rax
        mov rax, [r12 + gt.GpuDispatch.uniforms + 24]
        mov [rsp + frame.d + acs.AmdCsDispatchDesc.uniforms + 24], rax

        lea rdi, [rsp + frame.s]
        lea rsi, [rsp + frame.d]
        call acs.amd_cs_emit_dispatch
        test rax, rax
        jz .ovf

        // Optional trailing compute barrier unless GPU_DISPATCH_NO_FLUSH is set
        test dword [r12 + gt.GpuDispatch.flags], gt.GPU_DISPATCH_NO_FLUSH
        jnz .commit
        lea rdi, [rsp + frame.s]
        call acs.amd_cs_emit_barrier
        test rax, rax
        jz .ovf

    .commit:
        mov rax, [rsp + frame.s + apm4.AmdPm4Stream.dwords]
        shl rax, 2
        mov [rbx + gt.GpuCmdBuf.cursor_bytes], rax
        add dword [rbx + gt.GpuCmdBuf.dispatch_count], 1
        xor eax, eax
        jmp .done
    .ovf:
        mov dword [rbx + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
        mov rax, gt.GPU_ERR_OVERFLOW
        jmp .done
    .sticky:
        movsxd rax, eax
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// amd_cmd_barrier(rdi=GpuCmdBuf* cb, esi=scope_flags) -> rax=GPU_OK/-err
amd_cmd_barrier:
    frame save rbx, locals(s: apm4.AmdPm4Stream), align 16
        test rdi, rdi
        jz .bad
        mov rbx, rdi
        mov eax, [rbx + gt.GpuCmdBuf.err]
        test eax, eax
        jnz .sticky
        test esi, esi
        jz .ok

        mov rax, [rbx + gt.GpuCmdBuf.ib_cpu_va]
        mov [rsp + frame.s + apm4.AmdPm4Stream.base], rax
        mov rax, [rbx + gt.GpuCmdBuf.cursor_bytes]
        shr rax, 2
        mov [rsp + frame.s + apm4.AmdPm4Stream.dwords], rax
        mov rax, [rbx + gt.GpuCmdBuf.ib_cap_bytes]
        shr rax, 2
        mov [rsp + frame.s + apm4.AmdPm4Stream.cap], rax

        lea rdi, [rsp + frame.s]
        call acs.amd_cs_emit_barrier
        test rax, rax
        jz .ovf

        mov rax, [rsp + frame.s + apm4.AmdPm4Stream.dwords]
        shl rax, 2
        mov [rbx + gt.GpuCmdBuf.cursor_bytes], rax
    .ok:
        xor eax, eax
        jmp .done
    .ovf:
        mov dword [rbx + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
        mov rax, gt.GPU_ERR_OVERFLOW
        jmp .done
    .sticky:
        movsxd rax, eax
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// amd_cmd_write32(rdi=GpuCmdBuf* cb, rsi=gpu_va, edx=val32) -> rax=GPU_OK/-err
amd_cmd_write32:
    frame save rbx, locals(s: apm4.AmdPm4Stream), align 16
        test rdi, rdi
        jz .bad
        mov rbx, rdi
        mov eax, [rbx + gt.GpuCmdBuf.err]
        test eax, eax
        jnz .sticky

        mov rax, [rbx + gt.GpuCmdBuf.ib_cpu_va]
        mov [rsp + frame.s + apm4.AmdPm4Stream.base], rax
        mov rax, [rbx + gt.GpuCmdBuf.cursor_bytes]
        shr rax, 2
        mov [rsp + frame.s + apm4.AmdPm4Stream.dwords], rax
        mov rax, [rbx + gt.GpuCmdBuf.ib_cap_bytes]
        shr rax, 2
        mov [rsp + frame.s + apm4.AmdPm4Stream.cap], rax

        lea rdi, [rsp + frame.s]
        mov ecx, apm4r.PM4_SHADER_TYPE_COMPUTE
        call apm4.amd_pm4_emit_write_data32
        test rax, rax
        jz .ovf

        mov rax, [rsp + frame.s + apm4.AmdPm4Stream.dwords]
        shl rax, 2
        mov [rbx + gt.GpuCmdBuf.cursor_bytes], rax
        xor eax, eax
        jmp .done
    .ovf:
        mov dword [rbx + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
        mov rax, gt.GPU_ERR_OVERFLOW
        jmp .done
    .sticky:
        movsxd rax, eax
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// amd_cmd_write64(rdi=GpuCmdBuf* cb, rsi=gpu_va, rdx=val64) -> rax=GPU_OK/-err
amd_cmd_write64:
    frame save rbx, locals(s: apm4.AmdPm4Stream), align 16
        test rdi, rdi
        jz .bad
        mov rbx, rdi
        mov eax, [rbx + gt.GpuCmdBuf.err]
        test eax, eax
        jnz .sticky

        mov rax, [rbx + gt.GpuCmdBuf.ib_cpu_va]
        mov [rsp + frame.s + apm4.AmdPm4Stream.base], rax
        mov rax, [rbx + gt.GpuCmdBuf.cursor_bytes]
        shr rax, 2
        mov [rsp + frame.s + apm4.AmdPm4Stream.dwords], rax
        mov rax, [rbx + gt.GpuCmdBuf.ib_cap_bytes]
        shr rax, 2
        mov [rsp + frame.s + apm4.AmdPm4Stream.cap], rax

        lea rdi, [rsp + frame.s]
        mov ecx, apm4r.PM4_SHADER_TYPE_COMPUTE
        call apm4.amd_pm4_emit_write_data64
        test rax, rax
        jz .ovf

        mov rax, [rsp + frame.s + apm4.AmdPm4Stream.dwords]
        shl rax, 2
        mov [rbx + gt.GpuCmdBuf.cursor_bytes], rax
        xor eax, eax
        jmp .done
    .ovf:
        mov dword [rbx + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
        mov rax, gt.GPU_ERR_OVERFLOW
        jmp .done
    .sticky:
        movsxd rax, eax
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// amd_cmd_timestamp(rdi=GpuCmdBuf* cb, rsi=gpu_va_8b_aligned) -> rax=GPU_OK/-err
amd_cmd_timestamp:
    frame save rbx, locals(s: apm4.AmdPm4Stream), align 16
        test rdi, rdi
        jz .bad
        mov rbx, rdi
        mov eax, [rbx + gt.GpuCmdBuf.err]
        test eax, eax
        jnz .sticky

        mov rax, [rbx + gt.GpuCmdBuf.ib_cpu_va]
        mov [rsp + frame.s + apm4.AmdPm4Stream.base], rax
        mov rax, [rbx + gt.GpuCmdBuf.cursor_bytes]
        shr rax, 2
        mov [rsp + frame.s + apm4.AmdPm4Stream.dwords], rax
        mov rax, [rbx + gt.GpuCmdBuf.ib_cap_bytes]
        shr rax, 2
        mov [rsp + frame.s + apm4.AmdPm4Stream.cap], rax

        mov rcx, rsi                // gpu_va
        lea rdi, [rsp + frame.s]
        mov esi, ag10r.BOTTOM_OF_PIPE_TS
        mov edx, apm4r.EOP_DATA_SEL_TIMESTAMP | apm4r.EOP_DST_SEL_MEM
        xor r8d, r8d
        mov r9d, apm4r.RELEASE_MEM_GL2_WB
        call apm4.amd_pm4_emit_release_mem
        test rax, rax
        jz .ovf

        mov rax, [rsp + frame.s + apm4.AmdPm4Stream.dwords]
        shl rax, 2
        mov [rbx + gt.GpuCmdBuf.cursor_bytes], rax
        xor eax, eax
        jmp .done
    .ovf:
        mov dword [rbx + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
        mov rax, gt.GPU_ERR_OVERFLOW
        jmp .done
    .sticky:
        movsxd rax, eax
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// amd_cmd_marker32(rdi=GpuCmdBuf* cb, rsi=gpu_va_8b_aligned, edx=val32) -> rax=GPU_OK/-err
amd_cmd_marker32:
    frame save rbx, locals(s: apm4.AmdPm4Stream), align 16
        test rdi, rdi
        jz .bad
        mov rbx, rdi
        mov eax, [rbx + gt.GpuCmdBuf.err]
        test eax, eax
        jnz .sticky

        mov rax, [rbx + gt.GpuCmdBuf.ib_cpu_va]
        mov [rsp + frame.s + apm4.AmdPm4Stream.base], rax
        mov rax, [rbx + gt.GpuCmdBuf.cursor_bytes]
        shr rax, 2
        mov [rsp + frame.s + apm4.AmdPm4Stream.dwords], rax
        mov rax, [rbx + gt.GpuCmdBuf.ib_cap_bytes]
        shr rax, 2
        mov [rsp + frame.s + apm4.AmdPm4Stream.cap], rax

        mov rcx, rsi                // gpu_va
        mov r8d, edx                // val32 (zero-extended into r8)
        lea rdi, [rsp + frame.s]
        mov esi, ag10r.BOTTOM_OF_PIPE_TS
        mov edx, apm4r.EOP_DATA_SEL_VALUE_32 | apm4r.EOP_DST_SEL_MEM
        mov r9d, apm4r.RELEASE_MEM_GL2_WB
        call apm4.amd_pm4_emit_release_mem
        test rax, rax
        jz .ovf

        mov rax, [rsp + frame.s + apm4.AmdPm4Stream.dwords]
        shl rax, 2
        mov [rbx + gt.GpuCmdBuf.cursor_bytes], rax
        xor eax, eax
        jmp .done
    .ovf:
        mov dword [rbx + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
        mov rax, gt.GPU_ERR_OVERFLOW
        jmp .done
    .sticky:
        movsxd rax, eax
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// amd_cmd_end(rdi=GpuCmdBuf* cb) -> rax=GPU_OK/-err
// Pads recorded PM4 IB to 8-dword alignment and returns sticky error if any.
amd_cmd_end:
    frame save rbx, locals(s: apm4.AmdPm4Stream), align 16
        test rdi, rdi
        jz .bad
        mov rbx, rdi
        mov eax, [rbx + gt.GpuCmdBuf.err]
        test eax, eax
        jnz .sticky

        mov rax, [rbx + gt.GpuCmdBuf.ib_cpu_va]
        mov [rsp + frame.s + apm4.AmdPm4Stream.base], rax
        mov rax, [rbx + gt.GpuCmdBuf.cursor_bytes]
        shr rax, 2
        mov [rsp + frame.s + apm4.AmdPm4Stream.dwords], rax
        mov rax, [rbx + gt.GpuCmdBuf.ib_cap_bytes]
        shr rax, 2
        mov [rsp + frame.s + apm4.AmdPm4Stream.cap], rax

        lea rdi, [rsp + frame.s]
        mov esi, 8
        call apm4.amd_pm4_emit_pad_align
        test rax, rax
        jz .ovf

        mov rax, [rsp + frame.s + apm4.AmdPm4Stream.dwords]
        shl rax, 2
        mov [rbx + gt.GpuCmdBuf.cursor_bytes], rax
        sfence
        xor eax, eax
        jmp .done
    .ovf:
        mov dword [rbx + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
        mov rax, gt.GPU_ERR_OVERFLOW
        jmp .done
    .sticky:
        movsxd rax, eax
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

end
end
