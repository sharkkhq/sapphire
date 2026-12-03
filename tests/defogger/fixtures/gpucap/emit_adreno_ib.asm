// tests/defogger/fixtures/gpucap/emit_adreno_ib.asm — Offline Adreno A7xx PM4 IB emitter fixture
// Built with: ./kyogre build --target aarch64 tests/defogger/fixtures/gpucap/emit_adreno_ib.asm -o emit_adreno_ib
// Run under qemu-aarch64 to emit real Kyogre std/gpu/adreno/pm4.asm primary + nested IBs to stdout:
//   [u32 primary_len_bytes][u32 nested_len_bytes][primary_ib_bytes...][nested_ib_bytes...]

org 0x400000

import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux
import "std/gpu/adreno/pm4_regs.asm" as pm4r
import "std/gpu/adreno/pm4.asm" as pm4

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

_start:
    // 1. Emit nested IB into g_nested_buf (destined for GPU VA 0x20040000)
    adr x19, g_nested_stream
    adr x1, g_nested_buf
    mov x0, x19
    mov x2, 64
    bl pm4.pm4_init

    // CP_MEM_WRITE 32-bit 0x12345678 -> 0x20001020
    mov x0, x19
    movi x1, 0x20001020
    movi w2, 0x12345678
    bl pm4.pm4_emit_mem_write32

    // CP_NOP (1 payload dword)
    mov x0, x19
    mov w1, 1
    bl pm4.pm4_emit_nop

    // Save nested IB dword count in x21, byte length in w22
    ldr x21, [x19, pm4.Pm4Stream.dwords]
    lsl w22, w21, 2

    // 2. Emit primary IB into g_primary_buf (destined for GPU VA 0x20000000)
    adr x20, g_primary_stream
    adr x1, g_primary_buf
    mov x0, x20
    mov x2, 128
    bl pm4.pm4_init

    // Type-4 register write: HLSQ_CS_NDRANGE_0 (0xa9c0) = 0x00000040
    mov x0, x20
    movi w1, 0xa9c0
    movi w2, 0x00000040
    bl pm4.pm4_emit_pkt4_reg1

    // CP_MEM_WRITE 32-bit magic 0x4b594f47 ("KYOG") -> 0x20001000
    mov x0, x20
    movi x1, 0x20001000
    movi w2, 0x4b594f47
    bl pm4.pm4_emit_mem_write32

    // CP_MEM_WRITE 64-bit magic 0x1122334455667788 -> 0x20001008
    mov x0, x20
    movi x1, 0x20001008
    movz x2, 0x7788
    movk x2, 0x5566, lsl 16
    movk x2, 0x3344, lsl 32
    movk x2, 0x1122, lsl 48
    bl pm4.pm4_emit_mem_write64

    // CP_EVENT_WRITE7(CACHE_FLUSH_TS) 32-bit marker 0xc0ffee01 -> 0x20001010
    mov x0, x20
    mov w1, pm4r.CACHE_FLUSH_TS
    movi x2, 0x20001010
    movi w3, 0xc0ffee01
    bl pm4.pm4_emit_event_write7_ts32

    // CP_EVENT_WRITE7(CACHE_FLUSH_TS, EV_WRITE_ALWAYSON) 64-bit EOP timestamp -> 0x20001018
    mov x0, x20
    mov w1, pm4r.CACHE_FLUSH_TS
    movi x2, 0x20001018
    bl pm4.pm4_emit_event_write7_alwayson

    // CP_INDIRECT_BUFFER -> nested IB at GPU VA 0x20040000, size = x21 dwords
    mov x0, x20
    movi x1, 0x20040000
    mov w2, w21
    bl pm4.pm4_emit_indirect_buffer

    // CP_WAIT_FOR_IDLE + CP_NOP(2)
    mov x0, x20
    bl pm4.pm4_emit_wait_for_idle

    mov x0, x20
    mov w1, 2
    bl pm4.pm4_emit_nop

    // Save primary byte length in w23
    ldr x23, [x20, pm4.Pm4Stream.dwords]
    lsl w23, w23, 2

    // Write 8-byte header [u32 primary_len_bytes][u32 nested_len_bytes] to stdout (fd=1)
    adr x24, g_hdr
    str w23, [x24, 0]
    str w22, [x24, 4]
    mov x0, 1
    mov x1, x24
    mov x2, 8
    bl linux.write_all

    // Write primary IB bytes
    mov x0, 1
    adr x1, g_primary_buf
    mov w2, w23
    bl linux.write_all

    // Write nested IB bytes
    mov x0, 1
    adr x1, g_nested_buf
    mov w2, w22
    bl linux.write_all

    mov x0, 0
    bl linux.exit

emit linux.text
emit pm4.text
align 4096
text_end:

rw_start:
    qword 0
file_end:

region bss, address=file_end
    g_hdr:            reserve u32[2], align=8
    g_primary_stream: reserve pm4.Pm4Stream, align=8
    g_nested_stream:  reserve pm4.Pm4Stream, align=8
    g_primary_buf:    reserve u32[128], align=16
    g_nested_buf:     reserve u32[64], align=16
    bss_end:          reserve u8[1], align=1
end
