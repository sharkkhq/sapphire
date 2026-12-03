// tests/defogger/fixtures/packets/gen_adreno_stream.asm
// Offline Adreno A7xx PM4 golden command stream generator (AArch64 Kyogre ELF, run under qemu-aarch64).
// Calls Kyogre's own std/gpu/adreno/pm4.asm emitters into a memory buffer and writes raw bytes to stdout.
// Zero GPU/device access.

org 0x400000

import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux
import "std/gpu/adreno/pm4_regs.asm" as pm4r
import "std/gpu/adreno/a7xx_cs_regs.asm" as cs
import "std/gpu/adreno/pm4.asm" as pm4

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

_start:
    adr x0, stream
    adr x1, cmd_buf
    mov x2, 256
    bl pm4.pm4_init

    // 1. CP_NOP (0 payload dwords)
    adr x0, stream
    mov w1, 0
    bl pm4.pm4_emit_nop

    // 2. PKT4: SP_CS_CNTL_0 = 0x80100181 (MERGEDREGS=1, THREADSIZE=1, FULLREGFOOTPRINT=3, THREADMODE=1)
    adr x0, stream
    mov w1, cs.SP_CS_CNTL_0_OFFSET
    mov w2, 0x0181
    movk w2, 0x8010, lsl 16
    bl pm4.pm4_emit_pkt4_reg1

    // 3. PKT4: SP_CS_NDRANGE_0 = 0x00401101 (KERNELDIM=1, LOCALSIZEX=64, LOCALSIZEY=1, LOCALSIZEZ=1)
    adr x0, stream
    mov w1, cs.SP_CS_NDRANGE_0_OFFSET
    mov w2, 0x1101
    movk w2, 0x0040, lsl 16
    bl pm4.pm4_emit_pkt4_reg1

    // 4. CP_EXEC_CS (grid 16 x 4 x 1)
    adr x0, stream
    mov w1, 16
    mov w2, 4
    mov w3, 1
    bl pm4.pm4_emit_exec_cs

    // 5. CP_MEM_WRITE (32-bit value 0xcafebabe -> 0x10004000)
    adr x0, stream
    mov x1, 0x4000
    movk x1, 0x1000, lsl 16
    mov w2, 0xbabe
    movk w2, 0xcafe, lsl 16
    bl pm4.pm4_emit_mem_write32

    // 6. CP_WAIT_MEM_WRITES, CP_WAIT_FOR_IDLE, CP_WAIT_FOR_ME
    adr x0, stream
    bl pm4.pm4_emit_wait_mem_writes
    adr x0, stream
    bl pm4.pm4_emit_wait_for_idle
    adr x0, stream
    bl pm4.pm4_emit_wait_for_me

    // 7. CP_EVENT_WRITE7 (CACHE_FLUSH_TS, addr=0x10005000, val=0x42)
    adr x0, stream
    mov w1, pm4r.CACHE_FLUSH_TS
    mov x2, 0x5000
    movk x2, 0x1000, lsl 16
    mov w3, 0x42
    bl pm4.pm4_emit_event_write7_ts32

    // 8. CP_REG_TO_MEM (reg=SP_CS_CNTL_0, cnt=1, addr=0x10006000)
    adr x0, stream
    mov w1, cs.SP_CS_CNTL_0_OFFSET
    mov w2, 1
    mov x3, 0x6000
    movk x3, 0x1000, lsl 16
    bl pm4.pm4_emit_reg_to_mem

    // 9. CP_SET_MARKER (RM6_COMPUTE = 4)
    adr x0, stream
    mov w1, 4
    bl pm4.pm4_emit_set_marker

    // 10. CP_INDIRECT_BUFFER (va=0x20000000, dwords=8)
    adr x0, stream
    mov x1, 0
    movk x1, 0x2000, lsl 16
    mov w2, 8
    bl pm4.pm4_emit_indirect_buffer

    // Write raw bytes to stdout
    adr x0, stream
    bl pm4.pm4_len_bytes
    mov x2, x0
    mov x0, 1
    adr x1, cmd_buf
    bl linux.write_all

    mov x0, 0
    bl linux.exit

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
