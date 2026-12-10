// tests/defogger/fixtures/bare/stubs/a64_w4_sve_image.asm — Wave 4 AArch64 full SVE + SME + SME2 test image
// Works at ANY vector length (128, 256, 512, 2048 bits):
//   Phase 1: Guest writes deterministic patterns into Z0..Z31, P0..P15, FFR at full VL (RDVL),
//            stops at brk #1, host reads/verifies/writes via chunked KDP bulk transfer,
//            guest stores Z0..Z31, P0..P15, FFR to 0x40510000 and stops at brk #2 for host verification.
//   Phase 2: If FEAT_SME is present, guest executes SMSTART (SVCR.SM=1, SVCR.ZA=1), fills ZA (SVL*SVL)
//            and ZT0 (64B if SME2), stops at brk #3, host reads/verifies/writes ZA+ZT0 via chunked
//            KDP bulk transfer, guest stores ZA to 0x40550000 & ZT0 to 0x40570000 and stops at brk #4.
//
// Build: sapphire build --target aarch64 tests/defogger/fixtures/bare/stubs/a64_w4_sve_image.asm -o a64_w4_sve.bin --map a64_w4_sve.map

org 0x40200000

import "tools/defogger/target/kdp/codec.asm" as codec
import "tools/defogger/stub/board/pl011.asm" as pl011
import "tools/defogger/stub/common/kdp_server.asm" as srv
import "tools/defogger/stub/common/ksp1.asm" as ksp1
import "tools/defogger/stub/aarch64/stub.asm" as a64_stub

SVE_IN_BASE  = 0x40500000           // guest input staging for Z/P/FFR
SVE_OUT_BASE = 0x40510000           // guest output dump for Z/P/FFR
ZA_IN_BASE   = 0x40520000           // guest input staging for ZA (up to 64 KiB)
ZT0_IN_BASE  = 0x40540000           // guest input staging for ZT0 (64B)
ZA_OUT_BASE  = 0x40550000           // guest output dump for ZA (up to 64 KiB)
ZT0_OUT_BASE = 0x40570000           // guest output dump for ZT0 (64B)

image_header:
    b   stub_entry_a64
    dword 0
    qword 0
    qword 0x20000
    qword 0
    qword 0
    qword 0
    qword 0
    dword 0x644D5241
    dword 0

stub_entry_a64:
    adr  x0, payload_entry
    movz x1, #0x401C, lsl #16
    mov  x2, #0
    mov  x3, #0
    b    a64_stub.init_and_run_smp

// ---- Payload ----
align 16
payload_entry:
    // ---- Phase 1: Non-streaming SVE at full VL ----
    dword 0x04BF5022                // rdvl x2, #1 -> x2 = VL in bytes
    lsr  x3, x2, #3                 // x3 = PL = VL / 8

    // Fill SVE_IN_BASE with Z0..Z31: byte[r, b] = ((r*37 + b*13 + 0xA5) & 0xFF)
    movz x11, #0x4050, lsl #16
    mov  x4, #0                     // r = 0..31
.fill_z_r:
    mov  x5, #0                     // b = 0..VL-1
.fill_z_b:
    mov  x6, #37
    mul  x6, x4, x6
    mov  x7, #13
    madd x6, x5, x7, x6
    add  x6, x6, #0xA5
    strb w6, [x11], #1
    add  x5, x5, #1
    cmp  x5, x2
    b.lo .fill_z_b
    add  x4, x4, #1
    cmp  x4, #32
    b.lo .fill_z_r

    // Fill P0..P15: byte[p, b] = ((p*29 + b*7 + 0x5A) & 0xFF)
    mov  x4, #0                     // p = 0..15
.fill_p_r:
    mov  x5, #0                     // b = 0..PL-1
.fill_p_b:
    mov  x6, #29
    mul  x6, x4, x6
    mov  x7, #7
    madd x6, x5, x7, x6
    add  x6, x6, #0x5A
    strb w6, [x11], #1
    add  x5, x5, #1
    cmp  x5, x3
    b.lo .fill_p_b
    add  x4, x4, #1
    cmp  x4, #16
    b.lo .fill_p_r

    // Fill FFR: byte[b] = ((b*17 + 0xC3) & 0xFF)
    mov  x5, #0
.fill_ffr:
    mov  x6, #17
    mul  x6, x5, x6
    add  x6, x6, #0xC3
    strb w6, [x11], #1
    add  x5, x5, #1
    cmp  x5, x3
    b.lo .fill_ffr

    // Load FFR, P0..P15, Z0..Z31 from SVE_IN_BASE
    movz x11, #0x4050, lsl #16
    add  x11, x11, x2, lsl #5       // + 32*VL
    add  x11, x11, x2, lsl #1       // + 16*PL = 2*VL
    dword 0x85800160                // ldr p0, [x11]
    dword 0x25289000                // wrffr p0.b

    movz x11, #0x4050, lsl #16
    add  x11, x11, x2, lsl #5
    dword 0x85800160, 0x85800561, 0x85800962, 0x85800D63, 0x85801164, 0x85801565, 0x85801966, 0x85801D67
    dword 0x85810168, 0x85810569, 0x8581096A, 0x85810D6B, 0x8581116C, 0x8581156D, 0x8581196E, 0x85811D6F

    movz x11, #0x4050, lsl #16
    dword 0x85804160, 0x85804561, 0x85804962, 0x85804D63, 0x85805164, 0x85805565, 0x85805966, 0x85805D67
    dword 0x85814168, 0x85814569, 0x8581496A, 0x85814D6B, 0x8581516C, 0x8581556D, 0x8581596E, 0x85815D6F
    dword 0x85824170, 0x85824571, 0x85824972, 0x85824D73, 0x85825174, 0x85825575, 0x85825976, 0x85825D77
    dword 0x85834178, 0x85834579, 0x8583497A, 0x85834D7B, 0x8583517C, 0x8583557D, 0x8583597E, 0x85835D7F

sve_stop_1:
    brk  #1                         // Host reads SVE, verifies pattern, writes NEW pattern, advances PC+4

    // Store Z0..Z31, P0..P15, FFR to SVE_OUT_BASE (0x40510000)
    dword 0x04BF5022                // rdvl x2, #1
    movz x11, #0x4051, lsl #16
    dword 0xE5804160, 0xE5804561, 0xE5804962, 0xE5804D63, 0xE5805164, 0xE5805565, 0xE5805966, 0xE5805D67
    dword 0xE5814168, 0xE5814569, 0xE581496A, 0xE5814D6B, 0xE581516C, 0xE581556D, 0xE581596E, 0xE5815D6F
    dword 0xE5824170, 0xE5824571, 0xE5824972, 0xE5824D73, 0xE5825174, 0xE5825575, 0xE5825976, 0xE5825D77
    dword 0xE5834178, 0xE5834579, 0xE583497A, 0xE5834D7B, 0xE583517C, 0xE583557D, 0xE583597E, 0xE5835D7F
    add  x11, x11, x2, lsl #5
    dword 0xE5800160, 0xE5800561, 0xE5800962, 0xE5800D63, 0xE5801164, 0xE5801565, 0xE5801966, 0xE5801D67
    dword 0xE5810168, 0xE5810569, 0xE581096A, 0xE5810D6B, 0xE581116C, 0xE581156D, 0xE581196E, 0xE5811D6F
    add  x11, x11, x2, lsl #1
    dword 0x2519F000                // rdffr p0.b
    dword 0xE5800160                // str p0, [x11]

sve_stop_2:
    brk  #2                         // Host verifies SVE_OUT_BASE matches host's written Z/P/FFR!

    // ---- Phase 2: SME + SME2 (if implemented) ----
    mrs  x10, S3_0_C0_C4_1          // ID_AA64PFR1_EL1
    ubfx x10, x10, #24, #4          // SME field
    cbz  x10, done_halt

    dword 0xD503477F                // smstart (SVCR.SM=1, SVCR.ZA=1)
    dword 0x04BF5822                // rdsvl x2, #1 -> x2 = SVL in bytes

    // Fill ZA_IN_BASE (0x40520000): byte[row, col] = ((row*31 + col*11 + 0x3C) & 0xFF)
    movz x11, #0x4052, lsl #16
    mov  x4, #0                     // row
.fill_za_r:
    mov  x5, #0                     // col
.fill_za_c:
    mov  x6, #31
    mul  x6, x4, x6
    mov  x7, #11
    madd x6, x5, x7, x6
    add  x6, x6, #0x3C
    strb w6, [x11], #1
    add  x5, x5, #1
    cmp  x5, x2
    b.lo .fill_za_c
    add  x4, x4, #1
    cmp  x4, x2
    b.lo .fill_za_r

    // Load ZA rows 0..SVL-1
    movz x11, #0x4052, lsl #16
    mov  w12, #0
.ld_za:
    dword 0xE1000160                // ldr za[w12, #0], [x11]
    add  x11, x11, x2
    add  w12, w12, #1
    cmp  w12, w2
    b.lo .ld_za

    // If SME2 (ID_AA64SMFR0_EL1.SMEver >= 1), fill & load ZT0 (64 bytes)
    mrs  x13, S3_0_C0_C4_5          // ID_AA64SMFR0_EL1
    ubfx x13, x13, #56, #4
    cbz  x13, sme_stop_1
    movz x11, #0x4054, lsl #16
    mov  x5, #0
.fill_zt0:
    mov  x6, #19
    mul  x6, x5, x6
    add  x6, x6, #0x71
    strb w6, [x11, x5]
    add  x5, x5, #1
    cmp  x5, #64
    b.lo .fill_zt0
    dword 0xE11F8160                // ldr zt0, [x11]

sme_stop_1:
    brk  #3                         // Host reads SME/ZA/ZT0, verifies, writes NEW ZA/ZT0, advances PC+4

    // Store ZA to ZA_OUT_BASE (0x40550000)
    dword 0x04BF5822                // rdsvl x2, #1
    movz x11, #0x4055, lsl #16
    mov  w12, #0
.st_za:
    dword 0xE1200160                // str za[w12, #0], [x11]
    add  x11, x11, x2
    add  w12, w12, #1
    cmp  w12, w2
    b.lo .st_za

    // Store ZT0 to ZT0_OUT_BASE (0x40570000) if SME2
    mrs  x13, S3_0_C0_C4_5
    ubfx x13, x13, #56, #4
    cbz  x13, sme_stop_2
    movz x11, #0x4057, lsl #16
    dword 0xE13F8160                // str zt0, [x11]

sme_stop_2:
    brk  #4                         // Host verifies ZA_OUT_BASE & ZT0_OUT_BASE!

done_halt:
    wfe
    b    done_halt

// ---- Stub Code Emission ----
stub_code_start:
emit codec.text
emit pl011.text
emit srv.text
emit ksp1.rodata
emit ksp1.text
emit a64_stub.text
stub_code_end:
