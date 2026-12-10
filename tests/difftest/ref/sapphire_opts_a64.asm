// Reference native AArch64 parse_arch_arg, finalize_abi_opt, finalize_gpu_opt (from pre-WP20c src/sapphire.asm)
import "tests/difftest/fixtures/sys_env.asm" as sapphire

ARCH_X86     = 0
ARCH_AARCH64 = 1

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

ST_ARCH          = 0
ST_ARCH_EXPLICIT = 8
ST_ABI           = 16
ST_ABI_NAME      = 24
ST_GPU           = 32
ST_GPU_NAME      = 40

include "tests/difftest/fixtures/sys_strcaseeq.asm" as sys

align 4
parse_arch_arg:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    adr x1, str_x86
    bl sys.strcaseeq
    cbnz x0, .pa_x86
    mov x0, x19
    adr x1, str_x86_64
    bl sys.strcaseeq
    cbnz x0, .pa_x86
    mov x0, x19
    adr x1, str_x86d64
    bl sys.strcaseeq
    cbnz x0, .pa_x86
    mov x0, x19
    adr x1, str_amd64
    bl sys.strcaseeq
    cbnz x0, .pa_x86
    mov x0, x19
    adr x1, str_aarch64
    bl sys.strcaseeq
    cbnz x0, .pa_a64
    mov x0, x19
    adr x1, str_arm64
    bl sys.strcaseeq
    cbnz x0, .pa_a64
    mov x0, -1
    b .pa_ret
.pa_x86:
    mov x0, ARCH_X86
    b .pa_ret
.pa_a64:
    mov x0, ARCH_AARCH64
.pa_ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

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
finalize_abi_opt:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    ldr x0, [x28, ST_ABI_NAME]
    cbz x0, .fao_ok
    ldr x19, [x28, ST_ARCH]
    ldr x20, [x28, ST_ARCH_EXPLICIT]
    bl lookup_abi_tag
    cmp x0, 0
    b.lt .fao_bad
    cbz x0, .fao_none
    cmp x0, 6
    b.le .fao_have_id
    cmp x0, 10
    b.eq .fao_fam_sysv
    cmp x0, 11
    b.eq .fao_fam_win64
    cmp x0, 12
    b.ne .fao_bad
    cmp x19, ARCH_AARCH64
    mov x1, ABI_DARWIN_A64
    mov x2, ABI_DARWIN_X64
    csel x0, x1, x2, eq
    b .fao_have_id
.fao_fam_sysv:
    cmp x19, ARCH_AARCH64
    mov x1, ABI_AAPCS64
    mov x2, ABI_SYSV_X64
    csel x0, x1, x2, eq
    b .fao_have_id
.fao_fam_win64:
    cmp x19, ARCH_AARCH64
    mov x1, ABI_WIN64_A64
    mov x2, ABI_WIN64_X64
    csel x0, x1, x2, eq
.fao_have_id:
    adr x3, abi_canon_tbl
    sub x4, x0, 1
    lsl x4, x4, 4
    add x3, x3, x4
    ldp x1, x2, [x3]
    cbz x20, .fao_apply
    cmp x19, x2
    b.ne .fao_bad
.fao_apply:
    str x2, [x28, ST_ARCH]
    str x0, [x28, ST_ABI]
    str x1, [x28, ST_ABI_NAME]
    b .fao_ok
.fao_none:
    str xzr, [x28, ST_ABI]
    str xzr, [x28, ST_ABI_NAME]
.fao_ok:
    mov x0, 1
    b .fao_ret
.fao_bad:
    mov x0, 0
.fao_ret:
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

align 4
finalize_gpu_opt:
    stp x29, x30, [sp, -16]!
    ldr x0, [x28, ST_GPU_NAME]
    cbz x0, .fgo_ok
    bl lookup_gpu_tag
    cmp x0, 0
    b.lt .fgo_bad
    cbz x0, .fgo_none
    cmp x0, 5
    b.gt .fgo_bad
    adr x1, gpu_canon_tbl
    sub x2, x0, 1
    ldr x1, [x1, x2, lsl 3]
    str x0, [x28, ST_GPU]
    str x1, [x28, ST_GPU_NAME]
    b .fgo_ok
.fgo_none:
    str xzr, [x28, ST_GPU]
    str xzr, [x28, ST_GPU_NAME]
.fgo_ok:
    mov x0, 1
    b .fgo_ret
.fgo_bad:
    mov x0, 0
.fgo_ret:
    ldp x29, x30, [sp], 16
    ret

align 4
w_finalize_abi_opt:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x3
    str x1, [x28, ST_ARCH]
    str x2, [x28, ST_ARCH_EXPLICIT]
    str xzr, [x28, ST_ABI]
    ldrb w9, [x0]
    cbz w9, .wfa_null
    str x0, [x28, ST_ABI_NAME]
    b .wfa_go
.wfa_null:
    str xzr, [x28, ST_ABI_NAME]
.wfa_go:
    bl finalize_abi_opt
    lsl x0, x0, 16
    ldr x9, [x28, ST_ARCH]
    orr x0, x0, x9, lsl 8
    ldr x9, [x28, ST_ABI]
    orr x0, x0, x9
    ldr x9, [x28, ST_ABI_NAME]
    cbz x9, .wfa_empty
.wfa_cp:
    ldrb w10, [x9], 1
    strb w10, [x19], 1
    cbnz w10, .wfa_cp
    b .wfa_ret
.wfa_empty:
    strb wzr, [x19]
.wfa_ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
w_finalize_gpu_opt:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x1
    str xzr, [x28, ST_GPU]
    ldrb w9, [x0]
    cbz w9, .wfg_null
    str x0, [x28, ST_GPU_NAME]
    b .wfg_go
.wfg_null:
    str xzr, [x28, ST_GPU_NAME]
.wfg_go:
    bl finalize_gpu_opt
    lsl x0, x0, 8
    ldr x9, [x28, ST_GPU]
    orr x0, x0, x9
    ldr x9, [x28, ST_GPU_NAME]
    cbz x9, .wfg_empty
.wfg_cp:
    ldrb w10, [x9], 1
    strb w10, [x19], 1
    cbnz w10, .wfg_cp
    b .wfg_ret
.wfg_empty:
    strb wzr, [x19]
.wfg_ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

str_x86:         byte "x86", 0
str_x86_64:      byte "x86_64", 0
str_x86d64:      byte "x86-64", 0
str_amd64:       byte "amd64", 0
str_aarch64:     byte "aarch64", 0
str_arm64:       byte "arm64", 0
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
abi_canon_tbl:
    qword str_abi_sysv_x64, ARCH_X86
    qword str_abi_win64_x64, ARCH_X86
    qword str_abi_aapcs64, ARCH_AARCH64
    qword str_abi_win64_a64, ARCH_AARCH64
    qword str_abi_darwin_a64, ARCH_AARCH64
    qword str_abi_darwin_x64, ARCH_X86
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
gpu_canon_tbl:
    qword str_gpu_a7xx, str_gpu_rdna2, str_gpu_rdna3, str_gpu_spv, str_gpu_ir
