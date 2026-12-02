// ActiveFrame constants + AArch64 buf_u64 for reference debug_info_a64.asm
import "tests/difftest/fixtures/wp8_frames_consts.asm" as fc

FR_ID        = fc.FR_ID
FR_NSAVED    = fc.FR_NSAVED
FR_NSAVED_D  = fc.FR_NSAVED_D
FR_LOCALS_SZ = fc.FR_LOCALS_SZ
FR_SAVE_BASE = fc.FR_SAVE_BASE
FR_SAVE_AREA = fc.FR_SAVE_AREA
FR_FRAME_SZ  = fc.FR_FRAME_SZ
FR_SAVED     = fc.FR_SAVED
FR_SAVED_D   = fc.FR_SAVED_D
FR_SIZE      = fc.FR_SIZE

align 4
buf_u64:
    stp x29, x30, [sp, -48]!
    add x2, sp, 44
    mov x3, x2
    mov x4, 10
.bu_lp:
    udiv x5, x1, x4
    msub x6, x5, x4, x1
    add w6, w6, '0'
    strb w6, [x2, -1]!
    mov x1, x5
    cbnz x1, .bu_lp
.bu_cp:
    cmp x2, x3
    b.ge .bu_end
    ldrb w6, [x2], 1
    strb w6, [x0], 1
    b .bu_cp
.bu_end:
    strb wzr, [x0]
    ldp x29, x30, [sp], 48
    ret
