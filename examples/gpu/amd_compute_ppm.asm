// examples/gpu/amd_compute_ppm.asm — Phase 2 Live AMD RDNA 2 65,536-Thread Compute Proof
// Compiles the EXACT SAME portable `shader compute` source as Adreno via `emit xor_rgba as amd_rdna2`
// and dispatches 32x32x1 workgroups of 8x8x1 Wave32 threads (65,536 threads total) on live RX 6700 XT!
// Verifies EVERY SINGLE ONE of the 65,536 RGBA pixels against the exact formula.
//
// Build & run:
//   ./kyogre as --arch x86 -I . examples/gpu/amd_compute_ppm.asm -o /tmp/amd_compute && chmod +x /tmp/amd_compute && /tmp/amd_compute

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
import "std/gpu/amd/compute.asm" as acs
import "std/gpu/drm/amdgpu_rt.asm" as amdgpu

IMG_W = 256
IMG_H = 256
IMG_PIXELS = IMG_W * IMG_H
IMG_BYTES  = IMG_PIXELS * 4

// ---- Portable GPU Compute Shader (0 bytes emitted until `emit ... as amd_rdna2`) ----
shader compute xor_rgba, local=(8, 8, 1)
    buffer  fb    @ 0
    uniform width @ 0

    let gx @ v0, gy @ v1, w @ v2, idx @ v3, off @ v4
    let b  @ v5, g8 @ v6, b16 @ v7, px @ v8

    gx  = global_id.x
    gy  = global_id.y
    w   = width
    idx = gy * w
    idx = idx + gx
    off = idx << 2

    b   = gx ^ gy
    g8  = gy << 8
    b16 = b << 16
    px  = gx | g8
    px  = px | b16
    px  = px | 0xff000000

    store32 fb[off], px
    end_shader
end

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

contract print_u64
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end

contract print_hex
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

_start:
    // 1. Open discrete AMD RDNA2 GPU
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_open_auto
    test rax, rax
    jnz .fail1

    // 2. Allocate 512 KiB host-visible GPU slab (IB + shader code + 256 KiB RGBA framebuffer)
    lea rdi, [rel g_dev]
    mov esi, 524288
    mov edx, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_STORAGE_BUF | gt.GPU_MEM_SHADER_CODE
    lea rcx, [rel g_slab]
    call amdgpu.amdgpu_bo_alloc
    test rax, rax
    jnz .fail2

    // 3. Sub-allocate IB (4 KiB), shader code (sh_xor.SIZE), framebuffer (256 KiB)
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
    mov esi, sh_xor.SIZE
    mov edx, 256
    mov ecx, gt.GPU_MEM_SHADER_CODE
    lea r8, [rel g_sh_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_arena]
    mov esi, IMG_BYTES
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_fb_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    // 4. Upload native RDNA2 Wave32 shader machine code and zero framebuffer
    lea rdi, [rel g_sh_buf]
    xor esi, esi
    lea rdx, [rel sh_xor]
    mov ecx, sh_xor.SIZE
    call gmem.gpu_buf_upload
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_fb_buf]
    xor esi, esi
    mov edx, IMG_BYTES
    call gmem.gpu_buf_zero
    test rax, rax
    jnz .fail3

    // 5. Build PM4 compute dispatch IB
    lea rdi, [rel g_pm4]
    mov rsi, [rel g_ib_buf + gt.GpuBuffer.cpu_va]
    mov edx, 1024
    call apm4.amd_pm4_init
    test rax, rax
    jz .fail4

    lea rdi, [rel g_desc]
    mov esi, acs.AmdCsDispatchDesc.SIZE
    call mem.zero
    mov rax, [rel g_sh_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_desc + acs.AmdCsDispatchDesc.shader_gpu_va], rax
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.vgprs], sh_xor.FULLREGS
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.lds_blocks], sh_xor.CONSTVEC4S
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.local_x], sh_xor.LOCAL_X
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.local_y], sh_xor.LOCAL_Y
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.local_z], sh_xor.LOCAL_Z
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.grid_x], IMG_W >> 3
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.grid_y], IMG_H >> 3
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.grid_z], 1
    mov rax, [rel g_fb_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_desc + acs.AmdCsDispatchDesc.buf_va], rax
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.uniforms], IMG_W

    lea rdi, [rel g_pm4]
    lea rsi, [rel g_desc]
    call acs.amd_cs_emit_dispatch
    test rax, rax
    jz .fail4

    lea rdi, [rel g_pm4]
    mov esi, 8
    call apm4.amd_pm4_emit_pad_align
    test rax, rax
    jz .fail4

    // 6. Submit to COMPUTE ring 0 and wait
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

    // 7. Verify ALL 65,536 GPU-computed pixels!
    mov r8, [rel g_fb_buf + gt.GpuBuffer.cpu_va]
    xor r9d, r9d                // y = 0..255
.vy:
    xor r10d, r10d              // x = 0..255
.vx:
    mov eax, r9d
    shl eax, 8
    or eax, r10d                // idx = y*256 + x
    mov ecx, [r8 + rax * 4]     // actual pixel
    mov edx, r10d
    xor edx, r9d                // b = x ^ y
    shl edx, 16
    mov esi, r9d
    shl esi, 8
    or edx, esi
    or edx, r10d
    or edx, 0xff000000          // expected pixel
    cmp ecx, edx
    jne .fail7
    add r10d, 1
    cmp r10d, IMG_W
    jb .vx
    add r9d, 1
    cmp r9d, IMG_H
    jb .vy

    // Print verification banner
    lea rdi, [rel s_ok1]
    mov esi, s_ok1_end - s_ok1
    call print_cstr
    mov edi, [rel g_dev + amdgpu.AmdgpuDevice.device_id]
    call print_hex
    lea rdi, [rel s_ok2]
    mov esi, s_ok2_end - s_ok2
    call print_cstr
    mov edi, IMG_PIXELS
    call print_u64
    lea rdi, [rel s_ok3]
    mov esi, s_ok3_end - s_ok3
    call print_cstr
    mov edi, sh_xor.SIZE
    call print_u64
    lea rdi, [rel s_ok4]
    mov esi, s_ok4_end - s_ok4
    call print_cstr
    mov r8, [rel g_fb_buf + gt.GpuBuffer.cpu_va]
    mov edi, [r8 + (100 * 256 + 42) * 4]
    call print_hex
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

.fail7: mov edi, 7
    jmp .fail_cleanup
.fail6: mov edi, 6
    jmp .fail_cleanup
.fail5: mov edi, 5
    jmp .fail_cleanup
.fail4: mov edi, 4
    jmp .fail_cleanup
.fail3: mov edi, 3
    jmp .fail_cleanup
.fail2: mov edi, 2
    jmp .fail_close
.fail1: mov edi, 1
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
emit acs.text
emit amdgpu.text

align 256
sh_xor:
    emit xor_rgba as amd_rdna2

s_ok1:  byte "AMD_RDNA2_COMPUTE_PROVEN: dev=0x"
s_ok1_end:
s_ok2:  byte " pixels_verified="
s_ok2_end:
s_ok3:  byte " shader_bytes="
s_ok3_end:
s_ok4:  byte " px_42_100=0x"
s_ok4_end:
s_nl:   byte 10

align 16
g_dev:   fill amdgpu.AmdgpuDevice.SIZE, 0
g_slab:  fill gt.GpuSlab.SIZE, 0
g_arena: fill gt.GpuArena.SIZE, 0
g_ib_buf: fill gt.GpuBuffer.SIZE, 0
g_sh_buf: fill gt.GpuBuffer.SIZE, 0
g_fb_buf: fill gt.GpuBuffer.SIZE, 0
g_pm4:   fill apm4.AmdPm4Stream.SIZE, 0
g_desc:  fill acs.AmdCsDispatchDesc.SIZE, 0
g_seq:   qword 0
file_end:
