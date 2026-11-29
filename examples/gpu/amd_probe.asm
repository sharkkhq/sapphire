// examples/gpu/amd_probe.asm — Freestanding Native x86-64 Linux AMDGPU DRM Silicon Probe
// Zero libc, zero libdrm: opens /dev/dri/renderD* directly via Linux syscalls + DRM ioctls,
// prefers the discrete AMD RDNA GPU, and prints hardware telemetry + live GPU timestamp.
//
// Build & run:
//   ./kyogre as --arch x86 -I . examples/gpu/amd_probe.asm -o /tmp/amd_probe && chmod +x /tmp/amd_probe && /tmp/amd_probe

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/abi/drm.asm" as drm
import "std/mem.asm" as mem
import "std/fmt.asm" as fmt
import "std/os/linux.asm" as linux
import "std/gpu/types.asm" as gt
import "std/gpu/drm/amdgpu_rt.asm" as amdgpu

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

// Helper contracts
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
// print_cstr(rdi=ptr, rsi=len)
print_cstr:
    frame save align 16
        mov rdx, rsi
        mov rsi, rdi
        mov edi, sys.STDOUT
        call linux.write_all
    end
    ret

// print_u64(rdi=val)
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

// print_hex(rdi=val)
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
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_open_auto
    test rax, rax
    jnz .fail_open

    lea rdi, [rel g_dev]
    lea rsi, [rel g_ts]
    call amdgpu.amdgpu_query_timestamp
    test rax, rax
    jnz .fail_ts

    // Print: AMDGPU_PROBE: dev=0x... family=... gfx=... cu=... wave=... vram_mib=... rings_c=... ts=...
    lea rdi, [rel s_hdr]
    mov esi, s_hdr_end - s_hdr
    call print_cstr
    mov edi, [rel g_dev + amdgpu.AmdgpuDevice.device_id]
    call print_hex

    lea rdi, [rel s_fam]
    mov esi, s_fam_end - s_fam
    call print_cstr
    mov edi, [rel g_dev + amdgpu.AmdgpuDevice.family]
    call print_u64

    lea rdi, [rel s_gfx]
    mov esi, s_gfx_end - s_gfx
    call print_cstr
    mov edi, [rel g_dev + amdgpu.AmdgpuDevice.gfx_major]
    call print_u64
    lea rdi, [rel s_dot]
    mov esi, 1
    call print_cstr
    mov edi, [rel g_dev + amdgpu.AmdgpuDevice.gfx_minor]
    call print_u64

    lea rdi, [rel s_cu]
    mov esi, s_cu_end - s_cu
    call print_cstr
    mov edi, [rel g_dev + amdgpu.AmdgpuDevice.cu_count]
    call print_u64

    lea rdi, [rel s_wave]
    mov esi, s_wave_end - s_wave
    call print_cstr
    mov edi, [rel g_dev + amdgpu.AmdgpuDevice.wave_size]
    call print_u64

    lea rdi, [rel s_vram]
    mov esi, s_vram_end - s_vram
    call print_cstr
    mov rdi, [rel g_dev + amdgpu.AmdgpuDevice.vram_bytes]
    shr rdi, 20
    call print_u64

    lea rdi, [rel s_rc]
    mov esi, s_rc_end - s_rc
    call print_cstr
    mov edi, [rel g_dev + amdgpu.AmdgpuDevice.compute_rings]
    call print_hex

    lea rdi, [rel s_ts]
    mov esi, s_ts_end - s_ts
    call print_cstr
    mov rdi, [rel g_ts]
    call print_u64

    lea rdi, [rel s_nl]
    mov esi, 1
    call print_cstr

    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_close
    xor edi, edi
    call linux.exit

.fail_ts:
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_close
    mov edi, 2
    call linux.exit

.fail_open:
    mov edi, 1
    call linux.exit

emit mem.text
emit fmt.text
emit linux.text
emit amdgpu.text

s_hdr:      byte "AMDGPU_PROBE: dev=0x"
s_hdr_end:
s_fam:      byte " family="
s_fam_end:
s_gfx:      byte " gfx="
s_gfx_end:
s_dot:      byte "."
s_cu:       byte " cu="
s_cu_end:
s_wave:     byte " wave="
s_wave_end:
s_vram:     byte " vram_mib="
s_vram_end:
s_rc:       byte " compute_rings=0x"
s_rc_end:
s_ts:       byte " ts="
s_ts_end:
s_nl:       byte 10

align 16
g_dev:      fill amdgpu.AmdgpuDevice.SIZE, 0
g_ts:       qword 0
file_end:
