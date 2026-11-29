// examples/gpu/amd_phase1.asm — Phase 1 Live AMD RDNA2 Silicon PM4 Proof (Native x86-64 Linux)
// Zero libc, zero libdrm, zero Mesa:
//   1. Opens discrete AMD RDNA2 GPU (/dev/dri/renderD*) via amdgpu_rt.asm
//   2. Allocates 64 KiB host-visible GPU slab (GTT + VM_ALWAYS_VALID) via DRM_IOCTL_AMDGPU_GEM_*
//   3. Sub-allocates IB command buffer + output buffer via std/gpu/mem.asm GpuArena
//   4. Emits raw GFX10+ PM4 packets on the COMPUTE ring:
//        - PKT3_WRITE_DATA (32-bit magic 0x4b594f47 "KYOG" -> out[0])
//        - PKT3_WRITE_DATA (64-bit magic 0x1122334455667788 -> out[8..15])
//        - PKT3_RELEASE_MEM (BOTTOM_OF_PIPE_TS + GL2_WB, EOP_DATA_SEL_VALUE_32 0xc0ffee01 -> out[16])
//        - PKT3_RELEASE_MEM (BOTTOM_OF_PIPE_TS + GL2_WB, EOP_DATA_SEL_TIMESTAMP -> out[24..31])
//        - Pad IB to 8-dword boundary
//   5. Submits via DRM_IOCTL_AMDGPU_CS (AMDGPU_HW_IP_COMPUTE) and waits via DRM_IOCTL_AMDGPU_WAIT_CS
//   6. Verifies all GPU-written values + nonzero hardware timestamp directly from mapped GPU memory!
//
// Build & run:
//   ./kyogre as --arch x86 -I . examples/gpu/amd_phase1.asm -o /tmp/amd_phase1 && chmod +x /tmp/amd_phase1 && /tmp/amd_phase1

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/abi/drm.asm" as drm
import "std/mem.asm" as mem
import "std/fmt.asm" as fmt
import "std/os/linux.asm" as linux
import "std/gpu/types.asm" as gt
import "std/gpu/mem.asm" as gmem
import "std/gpu/amd/pm4_regs.asm" as apm4r
import "std/gpu/amd/gfx10_regs.asm" as ag10r
import "std/gpu/amd/pm4.asm" as apm4
import "std/gpu/drm/amdgpu_rt.asm" as amdgpu

MAGIC32 = 0x4b594f47
FENCE32 = 0xc0ffee01

ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC, elf.EM_X86_64
    dword elf.EV_CURRENT
    qword _start, phdr - ehdr, 0
    dword 0
    word elf.Elf64Ehdr.SIZE, elf.Elf64Phdr.SIZE, 1, 0, 0, 0
assert $ - ehdr == elf.Elf64Ehdr.SIZE

phdr:
    dword elf.PT_LOAD, elf.PF_R | elf.PF_W | elf.PF_X
    qword 0, ehdr, ehdr, file_end - ehdr, file_end - ehdr, 0x1000
assert $ - phdr == elf.Elf64Phdr.SIZE

contract print_cstr
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 16
    stack_net 0
end

contract print_hex
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end

contract print_u64
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end

contract _start
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    noreturn
end

align 16
print_cstr:
    frame save align 16
        mov rdx, rsi
        mov rsi, rdi
        mov edi, sys.STDOUT
        call linux.write_all
    end
    ret

print_hex:
    frame save locals(buf: u8[32]), align 16
        mov rdx, rdi
        lea rdi, [rsp + frame.buf]
        mov esi, 32
        call fmt.u64_hex
        test rdx, rdx
        jz .done
        mov rdx, rax
        lea rsi, [rsp + frame.buf]
        mov edi, sys.STDOUT
        call linux.write_all
    .done:
    end
    ret

print_u64:
    frame save locals(buf: u8[32]), align 16
        mov rdx, rdi
        lea rdi, [rsp + frame.buf]
        mov esi, 32
        call fmt.u64_dec
        test rdx, rdx
        jz .done
        mov rdx, rax
        lea rsi, [rsp + frame.buf]
        mov edi, sys.STDOUT
        call linux.write_all
    .done:
    end
    ret

_start:
    // 1. Open discrete AMD RDNA GPU
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_open_auto
    test rax, rax
    jnz .fail1

    // 2. Allocate 64 KiB host-visible GPU slab
    lea rdi, [rel g_dev]
    mov esi, 65536
    mov edx, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_CMD_BUFFER
    lea rcx, [rel g_slab]
    call amdgpu.amdgpu_bo_alloc
    test rax, rax
    jnz .fail2

    // 3. Sub-allocate IB (4 KiB, 256B aligned) + output buffer (4 KiB, 256B aligned)
    lea rdi, [rel g_arena]
    lea rsi, [rel g_slab]
    call gmem.gpu_arena_init
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_arena]
    mov esi, 4096
    mov edx, 256
    mov ecx, gt.GPU_MEM_CMD_BUFFER
    lea r8, [rel g_ib_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_arena]
    mov esi, 4096
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_out_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    // Zero output buffer before GPU runs
    lea rdi, [rel g_out_buf]
    xor esi, esi
    mov edx, 256
    call gmem.gpu_buf_zero
    test rax, rax
    jnz .fail3

    // 4. Emit PM4 packets into IB
    lea rdi, [rel g_pm4]
    mov rsi, [rel g_ib_buf + gt.GpuBuffer.cpu_va]
    mov edx, 1024
    call apm4.amd_pm4_init
    test rax, rax
    jz .fail4

    // 4a. PKT3_WRITE_DATA 32-bit -> out_va + 0
    lea rdi, [rel g_pm4]
    mov rsi, [rel g_out_buf + gt.GpuBuffer.gpu_va]
    mov edx, MAGIC32
    mov ecx, apm4r.PM4_SHADER_TYPE_COMPUTE
    call apm4.amd_pm4_emit_write_data32
    test rax, rax
    jz .fail4

    // 4b. PKT3_WRITE_DATA 64-bit -> out_va + 8
    lea rdi, [rel g_pm4]
    mov rsi, [rel g_out_buf + gt.GpuBuffer.gpu_va]
    add rsi, 8
    mov rdx, 0x1122334455667788
    mov ecx, apm4r.PM4_SHADER_TYPE_COMPUTE
    call apm4.amd_pm4_emit_write_data64
    test rax, rax
    jz .fail4

    // 4c. PKT3_RELEASE_MEM (BOTTOM_OF_PIPE_TS, 32-bit fence + GL2_WB) -> out_va + 16
    lea rdi, [rel g_pm4]
    mov esi, ag10r.BOTTOM_OF_PIPE_TS
    mov edx, apm4r.EOP_DATA_SEL_VALUE_32 | apm4r.EOP_DST_SEL_MEM
    mov rcx, [rel g_out_buf + gt.GpuBuffer.gpu_va]
    add rcx, 16
    mov r8d, FENCE32
    mov r9d, apm4r.RELEASE_MEM_GL2_WB
    call apm4.amd_pm4_emit_release_mem
    test rax, rax
    jz .fail4

    // 4d. PKT3_RELEASE_MEM (BOTTOM_OF_PIPE_TS, 64-bit GPU timestamp + GL2_WB) -> out_va + 24
    lea rdi, [rel g_pm4]
    mov esi, ag10r.BOTTOM_OF_PIPE_TS
    mov edx, apm4r.EOP_DATA_SEL_TIMESTAMP | apm4r.EOP_DST_SEL_MEM
    mov rcx, [rel g_out_buf + gt.GpuBuffer.gpu_va]
    add rcx, 24
    xor r8d, r8d
    mov r9d, apm4r.RELEASE_MEM_GL2_WB
    call apm4.amd_pm4_emit_release_mem
    test rax, rax
    jz .fail4

    // 4e. Align IB to 8 dwords (32 bytes)
    lea rdi, [rel g_pm4]
    mov esi, 8
    call apm4.amd_pm4_emit_pad_align
    test rax, rax
    jz .fail4

    // 5. Submit IB to AMDGPU COMPUTE ring 0 and wait
    lea rdi, [rel g_pm4]
    call apm4.amd_pm4_len_bytes
    mov r8d, eax
    lea rdi, [rel g_dev]
    mov esi, drm.AMDGPU_HW_IP_COMPUTE
    xor edx, edx
    mov rcx, [rel g_ib_buf + gt.GpuBuffer.gpu_va]
    lea r9, [rel g_seq]
    call amdgpu.amdgpu_submit_ib
    test rax, rax
    jnz .fail5

    lea rdi, [rel g_dev]
    mov esi, drm.AMDGPU_HW_IP_COMPUTE
    xor edx, edx
    mov rcx, [rel g_seq]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs
    test rax, rax
    jnz .fail6

    // 6. Read back GPU-written values from out_buf
    lea rdi, [rel g_out_buf]
    xor esi, esi
    lea rdx, [rel g_readback]
    mov ecx, 32
    call gmem.gpu_buf_download
    test rax, rax
    jnz .fail7

    mov eax, [rel g_readback + 0]
    cmp eax, MAGIC32
    jne .fail8
    mov rax, [rel g_readback + 8]
    mov rcx, 0x1122334455667788
    cmp rax, rcx
    jne .fail9
    mov eax, [rel g_readback + 16]
    cmp eax, FENCE32
    jne .fail10
    mov rax, [rel g_readback + 24]
    test rax, rax
    jz .fail11

    // Success banner
    lea rdi, [rel s_ok1]
    mov esi, s_ok1_end - s_ok1
    call print_cstr
    mov edi, [rel g_dev + amdgpu.AmdgpuDevice.device_id]
    call print_hex
    lea rdi, [rel s_ok2]
    mov esi, s_ok2_end - s_ok2
    call print_cstr
    mov edi, [rel g_readback + 0]
    call print_hex
    lea rdi, [rel s_ok3]
    mov esi, s_ok3_end - s_ok3
    call print_cstr
    mov rdi, [rel g_readback + 8]
    call print_hex
    lea rdi, [rel s_ok4]
    mov esi, s_ok4_end - s_ok4
    call print_cstr
    mov edi, [rel g_readback + 16]
    call print_hex
    lea rdi, [rel s_ok5]
    mov esi, s_ok5_end - s_ok5
    call print_cstr
    mov rdi, [rel g_readback + 24]
    call print_u64
    lea rdi, [rel s_nl]
    mov esi, 1
    call print_cstr

    lea rdi, [rel g_dev]
    lea rsi, [rel g_slab]
    call amdgpu.amdgpu_bo_free
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_close
    xor edi, edi
    call linux.exit

.fail11: mov edi, 11
    jmp .fail_cleanup
.fail10: mov edi, 10
    jmp .fail_cleanup
.fail9:  mov edi, 9
    jmp .fail_cleanup
.fail8:  mov edi, 8
    jmp .fail_cleanup
.fail7:  mov edi, 7
    jmp .fail_cleanup
.fail6:  mov edi, 6
    jmp .fail_cleanup
.fail5:  mov edi, 5
    jmp .fail_cleanup
.fail4:  mov edi, 4
    jmp .fail_cleanup
.fail3:  mov edi, 3
    jmp .fail_cleanup
.fail2:  mov edi, 2
    jmp .fail_close
.fail1:  mov edi, 1
    call linux.exit

.fail_cleanup:
    push rdi
    lea rdi, [rel g_dev]
    lea rsi, [rel g_slab]
    call amdgpu.amdgpu_bo_free
    pop rdi
.fail_close:
    push rdi
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_close
    pop rdi
    call linux.exit

emit mem.text
emit fmt.text
emit linux.text
emit gmem.text
emit apm4.text
emit amdgpu.text

s_ok1:      byte "AMD_RDNA2_PHASE1_PM4_PROVEN: dev=0x"
s_ok1_end:
s_ok2:      byte " magic32=0x"
s_ok2_end:
s_ok3:      byte " magic64=0x"
s_ok3_end:
s_ok4:      byte " fence32=0x"
s_ok4_end:
s_ok5:      byte " gpu_ts="
s_ok5_end:
s_nl:       byte 10

align 16
g_dev:      fill amdgpu.AmdgpuDevice.SIZE, 0
g_slab:     fill gt.GpuSlab.SIZE, 0
g_arena:    fill gt.GpuArena.SIZE, 0
g_ib_buf:   fill gt.GpuBuffer.SIZE, 0
g_out_buf:  fill gt.GpuBuffer.SIZE, 0
g_pm4:      fill apm4.AmdPm4Stream.SIZE, 0
g_seq:      qword 0
g_readback: fill 32, 0
file_end:
