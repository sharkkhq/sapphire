// AArch64 reference harness for WP15 (preserves original native AArch64 x86_x87 + x86_dis)
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp15_env.asm" as sapphire
include once "src/sys.asm" as sys
include once "tests/difftest/fixtures/wp15_mock_x86_enc.asm" as x86_enc
include once "tests/difftest/fixtures/wp15_mock_x86_simd_ref.asm" as x86_simd
include once "tests/difftest/ref/x86_x87_a64.asm" as x86_x87
include once "tests/difftest/ref/x86_dis_a64.asm" as x86_dis

emit_fixed_x87  = x86_x87.emit_fixed_x87
try_encode      = x86_x87.try_encode
out_st          = x86_x87.out_st
disasm_x87      = x86_x87.disasm_x87

gp_name          = x86_dis.gp_name
dec_u8           = x86_dis.dec_u8
dec_u16          = x86_dis.dec_u16
dec_u32          = x86_dis.dec_u32
dec_u64          = x86_dis.dec_u64
dec_osize        = x86_dis.dec_osize
dec_asize        = x86_dis.dec_asize
decode_modrm_str = x86_dis.decode_modrm_str
disasm_one       = x86_dis.disasm_one
disasm_buffer    = x86_dis.disasm_buffer

align 4
// Reference adapter: emit_mem_x87(EmitMemX87Args*) -> original 8-arg emit_mem_x87(x0..x7)
emit_mem_x87:
    mov x8, x0
    ldr x0, [x8, 0]
    ldr x1, [x8, 8]
    ldr x2, [x8, 16]
    ldr x3, [x8, 24]
    ldr x4, [x8, 32]
    ldr x5, [x8, 40]
    ldr x6, [x8, 48]
    ldr x7, [x8, 56]
    b x86_x87.emit_mem_x87

align 4
gp_name_wrap:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x3
    bl x86_dis.gp_name
    mov x1, 0
.cp:
    ldrb w2, [x0, x1]
    strb w2, [x19, x1]
    cbz w2, .done
    add x1, x1, 1
    b .cp
.done:
    mov x0, x1
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
modrm_wrap:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x4
    bl x86_dis.decode_modrm_str
    str x0, [x20, 0]
    str x1, [x20, 8]
    ldr x3, [x19, x86_dis.DC_POS]
    str x3, [x20, 16]
    cbz x0, .mdone
    add x4, x20, 24
    mov x5, 0
.mcp:
    ldrb w6, [x2, x5]
    strb w6, [x4, x5]
    cbz w6, .mdone
    add x5, x5, 1
    b .mcp
.mdone:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
