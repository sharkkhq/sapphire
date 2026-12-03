// tests/defogger/fixtures/packets/gen_amd_stream.asm
// Offline AMD PM4 golden command stream generator (native x86-64 Kyogre ELF).
// Calls Kyogre's own std/gpu/amd/pm4.asm emitters into a memory buffer and writes raw bytes to stdout.
// Zero GPU/DRM/device access.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux
import "std/gpu/amd/pm4_regs.asm" as apm4r
import "std/gpu/amd/gfx10_regs.asm" as ag10r
import "std/gpu/amd/gfx10_3d_regs.asm" as g10_3d
import "std/gpu/amd/pm4.asm" as pm4

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

_start:
    and rsp, -16
    lea rdi, [stream]
    lea rsi, [cmd_buf]
    mov edx, 256
    call pm4.amd_pm4_init

    // 1. CONTEXT_CONTROL
    lea rdi, [stream]
    call pm4.amd_pm4_emit_context_control

    // 2. ACQUIRE_MEM (invalidate GLI/GLV/GL1/GL2 + GL2 WB)
    lea rdi, [stream]
    mov esi, apm4r.GCR_GLI_INV_ALL | apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_INV | apm4r.GCR_GL2_WB
    mov edx, apm4r.PM4_SHADER_TYPE_COMPUTE
    call pm4.amd_pm4_emit_acquire_mem

    // 3. SET_SH_REG: COMPUTE_PGM_LO, COMPUTE_PGM_RSRC1, COMPUTE_NUM_THREAD_X
    lea rdi, [stream]
    mov esi, ag10r.COMPUTE_PGM_LO
    mov edx, 0x00100000
    mov ecx, apm4r.PM4_SHADER_TYPE_COMPUTE
    call pm4.amd_pm4_emit_set_sh_reg1

    lea rdi, [stream]
    mov esi, ag10r.COMPUTE_PGM_RSRC1
    mov edx, 0x400c0044                     // MEM_ORDERED=1, FLOAT_MODE=0xc0, SGPRS=1, VGPRS=4
    mov ecx, apm4r.PM4_SHADER_TYPE_COMPUTE
    call pm4.amd_pm4_emit_set_sh_reg1

    lea rdi, [stream]
    mov esi, ag10r.COMPUTE_NUM_THREAD_X
    mov edx, 64
    mov ecx, apm4r.PM4_SHADER_TYPE_COMPUTE
    call pm4.amd_pm4_emit_set_sh_reg1

    // 4. DISPATCH_DIRECT (64 x 1 x 1, initiator=0x8005 = COMPUTE_SHADER_EN | FORCE_START_AT_000 | CS_W32_EN)
    lea rdi, [stream]
    mov esi, 64
    mov edx, 1
    mov ecx, 1
    mov r8d, 0x8005
    call pm4.amd_pm4_emit_dispatch_direct

    // 5. EVENT_WRITE (CS_PARTIAL_FLUSH, PARTIAL_FLUSH)
    lea rdi, [stream]
    mov esi, ag10r.CS_PARTIAL_FLUSH
    mov edx, apm4r.EVENT_INDEX_PARTIAL_FLUSH
    mov ecx, apm4r.PM4_SHADER_TYPE_COMPUTE
    call pm4.amd_pm4_emit_event_write

    // 6. SET_CONTEXT_REG: CB_COLOR0_BASE + CB_COLOR_CONTROL (MODE=CB_NORMAL, ROP3=ROP3_COPY)
    lea rdi, [stream]
    mov esi, g10_3d.CB_COLOR0_BASE
    mov edx, 0x00200000
    call pm4.amd_pm4_emit_set_context_reg1

    lea rdi, [stream]
    mov esi, g10_3d.CB_COLOR_CONTROL
    mov edx, (g10_3d.CB_NORMAL << g10_3d.CB_COLOR_CONTROL_MODE_SHIFT) | (g10_3d.ROP3_COPY << g10_3d.CB_COLOR_CONTROL_ROP3_SHIFT)
    call pm4.amd_pm4_emit_set_context_reg1

    // 7. DRAW_INDEX_AUTO (3 vertices, 1 instance)
    lea rdi, [stream]
    mov esi, 3
    mov edx, 1
    call pm4.amd_pm4_emit_draw_auto

    // 8. WRITE_DATA32 (to GPU VA 0x10002000 = 0xdeadbeef)
    lea rdi, [stream]
    mov rsi, 0x0000000010002000
    mov edx, 0xdeadbeef
    mov ecx, apm4r.PM4_SHADER_TYPE_COMPUTE
    call pm4.amd_pm4_emit_write_data32

    // 9. RELEASE_MEM (BOTTOM_OF_PIPE_TS, TIMESTAMP, GL2_WB)
    lea rdi, [stream]
    mov esi, ag10r.BOTTOM_OF_PIPE_TS
    mov edx, apm4r.EOP_DATA_SEL_TIMESTAMP | apm4r.EOP_INT_SEL_NONE | apm4r.EOP_DST_SEL_MEM
    mov rcx, 0x0000000010003000
    xor r8d, r8d
    mov r9d, apm4r.RELEASE_MEM_GL2_WB | apm4r.RELEASE_MEM_GLM_WB
    call pm4.amd_pm4_emit_release_mem

    // 10. Header-only special NOP (1 dword: 0xffff1000) + 3-dword NOP (header + 2 payload dwords)
    lea rdi, [stream]
    mov esi, 1
    call pm4.amd_pm4_emit_nop

    lea rdi, [stream]
    mov esi, 3
    call pm4.amd_pm4_emit_nop

    // Write raw bytes to stdout
    lea rdi, [stream]
    call pm4.amd_pm4_len_bytes
    mov rdx, rax
    mov edi, 1
    lea rsi, [cmd_buf]
    call linux.write_all

    xor edi, edi
    call linux.exit

emit pm4.text
emit linux.text

align 4096
text_end:

rw_start:
    qword 0
file_end:
stream:
    fill 24, 0
cmd_buf:
    fill 1024, 0
mem_end:
