// Reference native AArch64 lookup_abi_tag and lookup_gpu_tag (from main:src/sapphire.asm)
import "tests/difftest/fixtures/sys_env.asm" as sapphire

ABI_NONE       = 0
ABI_SYSV_X64   = 1
ABI_WIN64_X64  = 2
ABI_AAPCS64    = 3
ABI_WIN64_A64  = 4
ABI_DARWIN_A64 = 5
ABI_DARWIN_X64 = 6

GPU_NONE        = 0
GPU_ADRENO_A7XX = 1
GPU_AMD_RDNA2   = 2
GPU_AMD_RDNA3   = 3
GPU_SPIRV10     = 4
GPU_SHADER_IR   = 5

include "tests/difftest/fixtures/sys_strcaseeq.asm" as sys

align 4
lookup_abi_tag:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    adr x20, abi_name_tbl
.lat_lp:
    ldr x1, [x20, 0]
    cbz x1, .lat_none
    mov x0, x19
    bl sys.strcaseeq
    cbnz x0, .lat_hit
    add x20, x20, 16
    b .lat_lp
.lat_hit:
    ldr x0, [x20, 8]
    b .lat_ret
.lat_none:
    mov x0, -1
.lat_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
lookup_gpu_tag:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    adr x20, gpu_name_tbl
.lgt_lp:
    ldr x1, [x20, 0]
    cbz x1, .lgt_none
    mov x0, x19
    bl sys.strcaseeq
    cbnz x0, .lgt_hit
    add x20, x20, 16
    b .lgt_lp
.lgt_hit:
    ldr x0, [x20, 8]
    b .lgt_ret
.lgt_none:
    mov x0, -1
.lgt_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

str_gpu_a7xx:    byte "adreno_a7xx", 0
str_gpu_adreno:  byte "adreno", 0
str_gpu_a7:      byte "a7xx", 0
str_gpu_rdna2:   byte "amd_rdna2", 0
str_gpu_r2:      byte "rdna2", 0
str_gpu_g1030:   byte "gfx1030", 0
str_gpu_rdna3:   byte "amd_rdna3", 0
str_gpu_r3:      byte "rdna3", 0
str_gpu_g1100:   byte "gfx1100", 0
str_gpu_spv:     byte "spirv10", 0
str_gpu_spirv:   byte "spirv", 0
str_gpu_vk:      byte "vulkan", 0
str_gpu_ir:      byte "shader_ir", 0
str_gpu_amd:     byte "amd", 0
str_gpu_rdna:    byte "rdna", 0
str_abi_none:          byte "none", 0
str_abi_sysv:          byte "sysv", 0
str_abi_linux:         byte "linux", 0
str_abi_win64:         byte "win64", 0
str_abi_windows:       byte "windows", 0
str_abi_darwin:        byte "darwin", 0
str_abi_macos:         byte "macos", 0
str_abi_sysv_x64:      byte "sysv_x64", 0
str_abi_linux_x86_64:  byte "linux_x86_64", 0
str_abi_sysv_amd64:    byte "sysv_amd64", 0
str_abi_win64_x64:     byte "win64_x64", 0
str_abi_windows_x86_64: byte "windows_x86_64", 0
str_abi_darwin_x64:    byte "darwin_x64", 0
str_abi_macos_x86_64:  byte "macos_x86_64", 0
str_abi_aapcs64:       byte "aapcs64", 0
str_abi_linux_a64:     byte "linux_aarch64", 0
str_abi_sysv_a64:      byte "sysv_aarch64", 0
str_abi_win64_a64:     byte "win64_a64", 0
str_abi_windows_a64:   byte "windows_aarch64", 0
str_abi_win_arm64:     byte "win_arm64", 0
str_abi_darwin_a64:    byte "darwin_a64", 0
str_abi_macos_a64:     byte "macos_aarch64", 0
str_abi_lp64:          byte "lp64", 0
str_abi_llp64:         byte "llp64", 0
align 8
abi_name_tbl:
    qword str_abi_none, 0
    qword str_abi_sysv_x64, ABI_SYSV_X64
    qword str_abi_linux_x86_64, ABI_SYSV_X64
    qword str_abi_sysv_amd64, ABI_SYSV_X64
    qword str_abi_win64_x64, ABI_WIN64_X64
    qword str_abi_windows_x86_64, ABI_WIN64_X64
    qword str_abi_aapcs64, ABI_AAPCS64
    qword str_abi_linux_a64, ABI_AAPCS64
    qword str_abi_sysv_a64, ABI_AAPCS64
    qword str_abi_win64_a64, ABI_WIN64_A64
    qword str_abi_windows_a64, ABI_WIN64_A64
    qword str_abi_win_arm64, ABI_WIN64_A64
    qword str_abi_darwin_a64, ABI_DARWIN_A64
    qword str_abi_macos_a64, ABI_DARWIN_A64
    qword str_abi_darwin_x64, ABI_DARWIN_X64
    qword str_abi_macos_x86_64, ABI_DARWIN_X64
    qword str_abi_sysv, 10
    qword str_abi_linux, 10
    qword str_abi_win64, 11
    qword str_abi_windows, 11
    qword str_abi_darwin, 12
    qword str_abi_macos, 12
    qword str_abi_lp64, 13
    qword str_abi_llp64, 14
    qword 0, 0
gpu_name_tbl:
    qword str_abi_none, 0
    qword str_gpu_a7xx, GPU_ADRENO_A7XX
    qword str_gpu_adreno, GPU_ADRENO_A7XX
    qword str_gpu_a7, GPU_ADRENO_A7XX
    qword str_gpu_rdna2, GPU_AMD_RDNA2
    qword str_gpu_r2, GPU_AMD_RDNA2
    qword str_gpu_g1030, GPU_AMD_RDNA2
    qword str_gpu_rdna3, GPU_AMD_RDNA3
    qword str_gpu_r3, GPU_AMD_RDNA3
    qword str_gpu_g1100, GPU_AMD_RDNA3
    qword str_gpu_spv, GPU_SPIRV10
    qword str_gpu_spirv, GPU_SPIRV10
    qword str_gpu_vk, GPU_SPIRV10
    qword str_gpu_ir, GPU_SHADER_IR
    qword str_gpu_amd, 10
    qword str_gpu_rdna, 10
    qword 0, 0
