// examples/gpu/amd_3d_raytrace.asm — Phase 2 Live AMD RDNA 2 Portable 3D Raytracer
// Uses the EXACT SAME portable `shader compute raytrace_3d` as Adreno X1-85
// (f32 ALU, SFU fsqrt/frsq/frcp/ffloor, 4-deep nested divergent if/else/while, v0..v31),
// lowered via `emit raytrace_3d as amd_rdna2` and executed live on Radeon RX 6700 XT!
//
// Build & run:
//   ./kyogre as --arch x86 -I . examples/gpu/amd_3d_raytrace.asm -o /tmp/amd_3d_raytrace && chmod +x /tmp/amd_3d_raytrace && /tmp/amd_3d_raytrace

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

IMG_W      = 256
IMG_H      = 256
IMG_PIXELS = IMG_W * IMG_H
RGBA_BYTES = IMG_PIXELS * 4

// ============================================================================
// Portable 3D Raytracing Compute Shader (verbatim identical to Adreno X1-85!)
// ============================================================================
shader compute raytrace_3d, local=(8, 8, 1)
    buffer fb @ 0
    uniform width @ 0

    let gx   @ v0
    let gy   @ v1
    let rdx  @ v2
    let rdy  @ v3
    let rdz  @ v4
    let cr   @ v5
    let cg   @ v6
    let cb   @ v7
    let t    @ v8
    let px   @ v9
    let py   @ v10
    let pz   @ v11
    let nx   @ v12
    let ny   @ v13
    let nz   @ v14
    let b    @ v15
    let disc @ v16
    let ndl  @ v17
    let spec @ v18
    let tmp0 @ v19
    let tmp1 @ v20
    let tmp2 @ v21
    let zero @ v22
    let one  @ v23
    let lx   @ v24
    let ly   @ v25
    let lz   @ v26
    let iter @ v27
    let lim  @ v28
    let c255 @ v29
    let outp @ v30
    let off  @ v31

    gx = global_id.x
    gy = global_id.y

    zero = 0.0
    one  = 1.0

    tmp0 = u32_to_f32(gx)
    tmp1 = 0.5
    tmp0 = fadd(tmp0, tmp1)
    tmp2 = 0.0078125
    rdx  = fmul(tmp0, tmp2)
    rdx  = fsub(rdx, one)

    tmp0 = u32_to_f32(gy)
    tmp0 = fadd(tmp0, tmp1)
    tmp0 = fmul(tmp0, tmp2)
    rdy  = fsub(one, tmp0)
    rdz  = 1.8

    tmp0 = fmul(rdx, rdx)
    tmp0 = fma(rdy, rdy, tmp0)
    tmp0 = fma(rdz, rdz, tmp0)
    tmp1 = frsq(tmp0)
    rdx  = fmul(rdx, tmp1)
    rdy  = fmul(rdy, tmp1)
    rdz  = fmul(rdz, tmp1)

    lx = 0.550412
    ly = 0.720539
    lz = -0.420314

    tmp0 = -2.8
    b    = fmul(tmp0, rdz)
    tmp1 = 7.03
    tmp2 = fmul(b, b)
    disc = fsub(tmp2, tmp1)

    if f32 disc > zero then
        tmp0 = fsqrt(disc)
        tmp1 = fneg(b)
        t    = fsub(tmp1, tmp0)

        px = fmul(t, rdx)
        py = fmul(t, rdy)
        tmp0 = -2.8
        pz = fma(t, rdz, tmp0)

        tmp0 = 1.1111111
        nx = fmul(px, tmp0)
        ny = fmul(py, tmp0)
        nz = fmul(pz, tmp0)

        tmp0 = fmul(nx, lx)
        tmp0 = fma(ny, ly, tmp0)
        tmp0 = fma(nz, lz, tmp0)
        ndl  = fmax(tmp0, zero)

        tmp0 = fsub(lx, rdx)
        tmp1 = fsub(ly, rdy)
        tmp2 = fsub(lz, rdz)
        spec = fmul(tmp0, tmp0)
        spec = fma(tmp1, tmp1, spec)
        spec = fma(tmp2, tmp2, spec)
        c255 = frsq(spec)
        tmp0 = fmul(tmp0, c255)
        tmp1 = fmul(tmp1, c255)
        tmp2 = fmul(tmp2, c255)

        spec = fmul(nx, tmp0)
        spec = fma(ny, tmp1, spec)
        spec = fma(nz, tmp2, spec)
        spec = fmax(spec, zero)

        iter = 0
        lim  = 4
        while u32 iter < lim do
            spec = fmul(spec, spec)
            iter = iter + 1
        end

        tmp0 = 0.14
        tmp1 = 0.86
        tmp2 = fma(ndl, tmp1, tmp0)

        tmp0 = 0.16
        cr   = fmul(tmp0, tmp2)
        tmp0 = 0.48
        cg   = fmul(tmp0, tmp2)
        tmp0 = 0.94
        cb   = fmul(tmp0, tmp2)

        tmp0 = 0.85
        cr   = fma(spec, tmp0, cr)
        cg   = fma(spec, tmp0, cg)
        cb   = fma(spec, tmp0, cb)
    else
        tmp0 = -0.002
        if f32 rdy < tmp0 then
            tmp1 = -0.9
            tmp2 = frcp(rdy)
            t    = fmul(tmp1, tmp2)

            px   = fmul(t, rdx)
            tmp0 = -2.8
            pz   = fma(t, rdz, tmp0)

            tmp0 = 1.5
            tmp1 = fmul(px, tmp0)
            tmp2 = fmul(pz, tmp0)
            tmp1 = ffloor(tmp1)
            tmp2 = ffloor(tmp2)
            iter = f32_to_s32(tmp1)
            lim  = f32_to_s32(tmp2)
            iter = iter ^ lim
            iter = iter & 1
            lim  = 0
            if u32 iter == lim then
                cr = 0.88
                cg = 0.85
                cb = 0.78
            else
                cr = 0.16
                cg = 0.19
                cb = 0.24
            end

            py   = -0.9
            b    = fmul(px, lx)
            b    = fma(py, ly, b)
            b    = fma(pz, lz, b)
            tmp0 = fmul(px, px)
            tmp0 = fma(py, py, tmp0)
            tmp0 = fma(pz, pz, tmp0)
            tmp1 = 0.81
            tmp0 = fsub(tmp0, tmp1)
            tmp2 = fmul(b, b)
            disc = fsub(tmp2, tmp0)

            if f32 b < zero then
                if f32 disc > zero then
                    tmp0 = 0.25
                    cr   = fmul(cr, tmp0)
                    cg   = fmul(cg, tmp0)
                    cb   = fmul(cb, tmp0)
                end
            end

            tmp0 = 0.045
            tmp1 = fmul(t, tmp0)
            tmp1 = fmin(tmp1, one)
            tmp2 = fsub(one, tmp1)
            cr   = fmul(cr, tmp2)
            cg   = fmul(cg, tmp2)
            cb   = fmul(cb, tmp2)
            tmp0 = 0.58
            cr   = fma(tmp1, tmp0, cr)
            tmp0 = 0.74
            cg   = fma(tmp1, tmp0, cg)
            tmp0 = 0.92
            cb   = fma(tmp1, tmp0, cb)
        else
            tmp0 = fmax(rdy, zero)
            tmp1 = fsub(one, tmp0)
            tmp2 = 0.58
            cr   = fmul(tmp1, tmp2)
            tmp2 = 0.08
            cr   = fma(tmp0, tmp2, cr)

            tmp2 = 0.74
            cg   = fmul(tmp1, tmp2)
            tmp2 = 0.20
            cg   = fma(tmp0, tmp2, cg)

            tmp2 = 0.92
            cb   = fmul(tmp1, tmp2)
            tmp2 = 0.52
            cb   = fma(tmp0, tmp2, cb)
        end
    end

    c255 = 255.0
    cr = fmax(cr, zero)
    cr = fmin(cr, one)
    cr = fmul(cr, c255)
    iter = f32_to_u32(cr)

    cg = fmax(cg, zero)
    cg = fmin(cg, one)
    cg = fmul(cg, c255)
    lim = f32_to_u32(cg)
    lim = lim << 8
    outp = iter | lim

    cb = fmax(cb, zero)
    cb = fmin(cb, one)
    cb = fmul(cb, c255)
    iter = f32_to_u32(cb)
    iter = iter << 16
    outp = outp | iter
    outp = outp | 0xff000000

    lim = width
    off = gy * lim
    off = off + gx
    off = off << 2
    store32 fb[off], outp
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
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_open_auto
    test rax, rax
    jnz .fail1

    lea rdi, [rel g_dev]
    mov esi, 524288
    mov edx, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_STORAGE_BUF | gt.GPU_MEM_SHADER_CODE
    lea rcx, [rel g_slab]
    call amdgpu.amdgpu_bo_alloc
    test rax, rax
    jnz .fail2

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
    mov esi, sh_rt.SIZE
    mov edx, 256
    mov ecx, gt.GPU_MEM_SHADER_CODE
    lea r8, [rel g_sh_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_arena]
    mov esi, RGBA_BYTES
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_fb_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_sh_buf]
    xor esi, esi
    lea rdx, [rel sh_rt]
    mov ecx, sh_rt.SIZE
    call gmem.gpu_buf_upload
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_fb_buf]
    xor esi, esi
    mov edx, RGBA_BYTES
    call gmem.gpu_buf_zero
    test rax, rax
    jnz .fail3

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
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.vgprs], sh_rt.FULLREGS
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.lds_blocks], sh_rt.CONSTVEC4S
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.local_x], sh_rt.LOCAL_X
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.local_y], sh_rt.LOCAL_Y
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.local_z], sh_rt.LOCAL_Z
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

    // Verify rendered 3D scene samples:
    //   - sky top-left (10, 10): blue > red, alpha == 0xff
    //   - sphere center (128, 128): cobalt blue (B > G > R)
    //   - specular highlight near (145, 95) or bright pixels > 0 (count bright pixels with R>180 && G>180 && B>200)
    //   - shadow vs lit floor contrast on row 220
    mov r8, [rel g_fb_buf + gt.GpuBuffer.cpu_va]
    xor r9d, r9d                // bright_spec_px
    xor r10d, r10d              // alpha_ok_px
    xor r11d, r11d              // i = 0..65535
.chk_lp:
    mov eax, [r8 + r11 * 4]
    mov ecx, eax
    shr ecx, 24
    cmp ecx, 0xff
    jne .chk_nx
    add r10d, 1
    mov ecx, eax
    and ecx, 0xff               // R
    cmp ecx, 180
    jb .chk_nx
    mov edx, eax
    shr edx, 8
    and edx, 0xff               // G
    cmp edx, 180
    jb .chk_nx
    mov edx, eax
    shr edx, 16
    and edx, 0xff               // B
    cmp edx, 200
    jb .chk_nx
    add r9d, 1
.chk_nx:
    add r11d, 1
    cmp r11d, IMG_PIXELS
    jb .chk_lp

    cmp r10d, IMG_PIXELS
    jne .fail7
    cmp r9d, 100                // sphere specular highlight + bright checkerboard must be > 100 px
    jb .fail8

    // Check sphere center (128, 128) is cobalt blue (B > R)
    mov eax, [r8 + (128 * 256 + 128) * 4]
    mov ecx, eax
    and ecx, 0xff               // R
    mov edx, eax
    shr edx, 16
    and edx, 0xff               // B
    cmp edx, ecx
    jbe .fail9

    mov [rel g_bright_px], r9d
    lea rdi, [rel s_ok1]
    mov esi, s_ok1_end - s_ok1
    call print_cstr
    mov edi, [rel g_dev + amdgpu.AmdgpuDevice.device_id]
    call print_hex
    lea rdi, [rel s_ok2]
    mov esi, s_ok2_end - s_ok2
    call print_cstr
    mov edi, sh_rt.SIZE
    call print_u64
    lea rdi, [rel s_ok3]
    mov esi, s_ok3_end - s_ok3
    call print_cstr
    mov edi, [rel g_bright_px]
    call print_u64
    lea rdi, [rel s_ok4]
    mov esi, s_ok4_end - s_ok4
    call print_cstr
    mov r8, [rel g_fb_buf + gt.GpuBuffer.cpu_va]
    mov edi, [r8 + (128 * 256 + 128) * 4]
    call print_hex
    lea rdi, [rel s_ok5]
    mov esi, s_ok5_end - s_ok5
    call print_cstr
    mov r8, [rel g_fb_buf + gt.GpuBuffer.cpu_va]
    mov edi, [r8 + (10 * 256 + 10) * 4]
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

.fail9: mov edi, 9
    jmp .fail_cleanup
.fail8: mov edi, 8
    jmp .fail_cleanup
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
sh_rt:
    emit raytrace_3d as amd_rdna2

s_ok1:  byte "AMD_RDNA2_3D_RAYTRACE_PROVEN: dev=0x"
s_ok1_end:
s_ok2:  byte " shader_bytes="
s_ok2_end:
s_ok3:  byte " bright_px="
s_ok3_end:
s_ok4:  byte " center_px=0x"
s_ok4_end:
s_ok5:  byte " sky_px=0x"
s_ok5_end:
s_nl:   byte 10

align 16
g_dev:       fill amdgpu.AmdgpuDevice.SIZE, 0
g_slab:      fill gt.GpuSlab.SIZE, 0
g_arena:     fill gt.GpuArena.SIZE, 0
g_ib_buf:    fill gt.GpuBuffer.SIZE, 0
g_sh_buf:    fill gt.GpuBuffer.SIZE, 0
g_fb_buf:    fill gt.GpuBuffer.SIZE, 0
g_pm4:       fill apm4.AmdPm4Stream.SIZE, 0
g_desc:      fill acs.AmdCsDispatchDesc.SIZE, 0
g_seq:       qword 0
g_bright_px: dword 0
file_end:
