// tests/defogger/fixtures/diff/gen_gpu_diff.asm — Offline Golden RDNA2 vs RDNA3 PM4 Stream Generator
// Usage: gen_gpu_diff <r2_clean|r3_clean|r2_diff|r3_diff> > stream.bin
// 100% offline: emits raw AMD PM4 Type-3/Type-2 dwords to stdout.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=8)

_start:
    mov r12, qword [rsp]
    lea r13, [rsp + 8]
    cmp r12, 2
    jb .exit_err
    mov r14, qword [r13 + 8]
    movzx eax, byte [r14]
    cmp eax, '1'
    je .emit_r2_clean
    cmp eax, '2'
    je .emit_r3_clean
    cmp eax, '3'
    je .emit_r2_diff
    cmp eax, '4'
    je .emit_r3_diff
    jmp .exit_err

.emit_r2_clean:
    lea rsi, [pm4_r2_clean]
    mov edx, pm4_r2_clean_end - pm4_r2_clean
    jmp .write_out

.emit_r3_clean:
    lea rsi, [pm4_r3_clean]
    mov edx, pm4_r3_clean_end - pm4_r3_clean
    jmp .write_out

.emit_r2_diff:
    lea rsi, [pm4_r2_diff]
    mov edx, pm4_r2_diff_end - pm4_r2_diff
    jmp .write_out

.emit_r3_diff:
    lea rsi, [pm4_r3_diff]
    mov edx, pm4_r3_diff_end - pm4_r3_diff

.write_out:
    mov edi, sys.STDOUT
    call linux.write_all
    xor edi, edi
    call linux.exit

.exit_err:
    mov edi, 1
    call linux.exit

emit linux.text

// AMD PM4 Type-3 header: (3 << 30) | ((payload_dwords - 1) << 16) | (opcode << 8)
//   PKT3_SET_SH_REG      = 0x76 (payload: reg_off_dwords, val...)
//   PKT3_DISPATCH_DIRECT = 0x15 (payload: dim_x, dim_y, dim_z, dispatch_initiator)
//   PKT3_NOP             = 0x10
//   COMPUTE_PGM_RSRC1    = SH dword offset 0x0212 (byte 0x0848): VGPRS[5:0], SGPRS[9:6]
//   COMPUTE_NUM_THREAD_X = SH dword offset 0x0207 (byte 0x081C)

align 4
pm4_r2_clean:
    // SET_SH_REG COMPUTE_NUM_THREAD_X = 64
    dword 0xC0017600, 0x00000207, 64
    // SET_SH_REG COMPUTE_PGM_RSRC1 = VGPRS=3, SGPRS=2 (0x00000083)
    dword 0xC0017600, 0x00000212, 0x00000083
    // DISPATCH_DIRECT (4, 1, 1, 0x1)
    dword 0xC0031500, 4, 1, 1, 1
pm4_r2_clean_end:

align 4
pm4_r3_clean:
    // Extra header-only NOP + Type-2 filler (must be skipped by semantic aligner!)
    dword 0xFFFF1000
    dword 0x80000000
    // Same semantic packets:
    dword 0xC0017600, 0x00000207, 64
    dword 0xC0017600, 0x00000212, 0x00000083
    dword 0xC0031500, 4, 1, 1, 1
pm4_r3_clean_end:

align 4
pm4_r2_diff:
    dword 0xC0017600, 0x00000207, 64
    // COMPUTE_PGM_RSRC1: VGPRS=3, SGPRS=2
    dword 0xC0017600, 0x00000212, 0x00000083
    // DISPATCH_DIRECT (4, 1, 1, 0x1)
    dword 0xC0031500, 4, 1, 1, 1
pm4_r2_diff_end:

align 4
pm4_r3_diff:
    dword 0xC0017600, 0x00000207, 64
    // COMPUTE_PGM_RSRC1: VGPRS=7 (differs!), SGPRS=2
    dword 0xC0017600, 0x00000212, 0x00000087
    // DISPATCH_DIRECT (8, 1, 1, 0x1) — dim_x differs!
    dword 0xC0031500, 8, 1, 1, 1
pm4_r3_diff_end:

align 4096
text_end:
rw_start:
