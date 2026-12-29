// Shared WP14 reference AArch64 test harness (exposes pre-WP14 native AArch64 src/shader.asm)
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp14_env.asm" as sapphire
include once "src/sys.asm" as sys
include once "src/lexer.asm" as lexer
import "src/ieee.hydro" as ieee
include once "src/ieee.hydro" as ieee
emit ieee.text
include once "tests/difftest/fixtures/wp14_core.asm" as core
include once "tests/difftest/fixtures/wp14_debug_info.asm" as debug_info
include once "tests/difftest/fixtures/wp14_core_decl.asm" as core_decl
include once "src/expr.asm" as expr
import "std/gpu/shader_ir.hydro" as shir
include once "std/gpu/shader_ir.hydro" as shir
import "std/gpu/adreno/ir3.hydro" as gpu_ir3
include once "std/gpu/adreno/ir3.hydro" as gpu_ir3
import "std/gpu/spirv.hydro" as gpu_spv
include once "std/gpu/spirv.hydro" as gpu_spv
import "std/gpu/amd/rdna.hydro" as gpu_rdna
include once "std/gpu/amd/rdna.hydro" as gpu_rdna
emit gpu_ir3.text
emit gpu_spv.text
emit gpu_rdna.text
include once "tests/difftest/ref/shader_a64.asm" as shdr

parse_raw_vreg = shdr.parse_raw_vreg
is_sh_reserved = shdr.is_sh_reserved
find_alias     = shdr.find_alias
resolve_vreg   = shdr.resolve_vreg
find_decl      = shdr.find_decl

f_test: byte "test_shader.asm", 0
s_al_px: byte "px", 0
s_sh_name: byte "s0", 0

align 4
w_sh_ptr:
    stp x29, x30, [sp, -16]!
    bl shdr.sh_ptr
    ldr x1, [x28, sapphire.ST_SHADERS]
    sub x0, x0, x1
    ldp x29, x30, [sp], 16
    ret

align 4
w_at_eol:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x19
    bl lexer.lex_source
    mov x2, x20
    bl shdr.at_eol
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
w_sh_skip_line:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    str x1, [sp, 24]
    mov x19, x0
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x19
    bl lexer.lex_source
    add x2, sp, 24
    bl shdr.sh_skip_line
    ldr x0, [sp, 24]
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
w_sh_expr_uses_binding:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    // [sp, 32]=pos, [sp, 40..63]=ShAlias
    mov x19, x0
    mov x20, x1
    str xzr, [sp, 32]
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x19
    bl lexer.lex_source
    add x2, sp, 32
    adr x3, f_test
    bl expr.parse
    cbz x20, .no_al
    adr x4, s_al_px
    str x4, [sp, 40 + shdr.SA_NAME]
    mov x4, shdr.SH_ALIAS_VREG
    str x4, [sp, 40 + shdr.SA_KIND]
    mov x4, 3
    str x4, [sp, 40 + shdr.SA_INDEX]
    add x1, sp, 40
    mov x2, 1
    b .do_chk
.no_al:
    mov x1, 0
    mov x2, 0
.do_chk:
    bl shdr.sh_expr_uses_binding
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

align 4
w_sh_eval_const:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    // [sp, 40]=pos, [sp, 48..71]=ShAlias
    mov x19, x0
    mov x20, x1
    mov x21, x2
    str xzr, [sp, 40]
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x19
    bl lexer.lex_source
    add x2, sp, 40
    adr x3, f_test
    mov x4, 0
    mov x5, 0
    cbz x20, .ec_no_al
    adr x8, s_al_px
    str x8, [sp, 48 + shdr.SA_NAME]
    mov x8, shdr.SH_ALIAS_VREG
    str x8, [sp, 48 + shdr.SA_KIND]
    mov x8, 3
    str x8, [sp, 48 + shdr.SA_INDEX]
    add x6, sp, 48
    mov x7, 1
    b .ec_call
.ec_no_al:
    mov x6, 0
    mov x7, 0
.ec_call:
    bl shdr.sh_eval_const
    str x0, [x21, 0]
    str x1, [x21, 8]
    str x2, [x21, 16]
    mov x0, x2
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

align 4
// Ref sh_push_op expects [x1,-8]=ops_buf, [x1,0]=op_len, [x1,56]=op_cap, [x1,128]=op_lines, [x1,136]=cur_line
w_sh_push_op:
    stp x29, x30, [sp, -256]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    // x1 = sp + 80 => [sp,72]=ops_buf, [sp,80]=op_len, [sp,136]=op_cap, [sp,208]=op_lines, [sp,216]=cur_line
    mov x19, x0                 // cnt
    mov x20, x1                 // icap
    mov x21, x2                 // opb
    mov x22, x3                 // imm
    mov x23, x4                 // outp
    lsl x0, x20, 3
    bl sys.alloc
    str x0, [sp, 72]
    str xzr, [sp, 80]
    str x20, [sp, 136]
    lsl x0, x20, 2
    bl sys.alloc
    str x0, [sp, 208]
    mov x24, 0
.wpo_lp:
    cmp x24, x19
    b.ge .wpo_done
    add x7, x24, 10
    str x7, [sp, 216]
    ldr x0, [sp, 72]
    add x1, sp, 80
    mov w2, w21
    and w3, w24, 15
    mov w4, 1
    mov w5, 2
    add w6, w22, w24
    bl shdr.sh_push_op
    add x24, x24, 1
    b .wpo_lp
.wpo_done:
    ldr x0, [sp, 80]
    str x0, [x23, 0]
    ldr x1, [sp, 136]
    str x1, [x23, 8]
    ldr x2, [sp, 72]
    ldr x3, [x2, 0]
    str x3, [x23, 16]
    sub x4, x0, 1
    ldr x3, [x2, x4, lsl 3]
    str x3, [x23, 24]
    ldr x2, [sp, 208]
    ldr w3, [x2, x4, lsl 2]
    str x3, [x23, 32]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 256
    ret

align 4
// Ref sh_push_alias expects [x0,0]=aliases_buf, [x0,8]=alias_len, [x0,96]=alias_cap
w_sh_push_alias:
    stp x29, x30, [sp, -192]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    // x0 = sp + 64 => [sp,64]=buf, [sp,72]=len, [sp,160]=cap
    mov x19, x0                 // cnt
    mov x20, x1                 // icap
    mov x21, x2                 // kind
    mov x22, x3                 // outp
    mov x4, shdr.SA_SIZE
    mul x0, x20, x4
    bl sys.alloc
    str x0, [sp, 64]
    str xzr, [sp, 72]
    str x20, [sp, 160]
    mov x23, 0
.wpa_lp:
    cmp x23, x19
    b.ge .wpa_done
    add x0, sp, 64
    adr x1, s_al_px
    mov x2, x21
    mov x3, x23
    bl shdr.sh_push_alias
    add x23, x23, 1
    b .wpa_lp
.wpa_done:
    ldr x0, [sp, 72]
    str x0, [x22, 0]
    ldr x1, [sp, 160]
    str x1, [x22, 8]
    ldr x2, [sp, 64]
    sub x3, x0, 1
    mov x4, shdr.SA_SIZE
    madd x2, x3, x4, x2
    ldr x5, [x2, shdr.SA_KIND]
    str x5, [x22, 16]
    ldr x5, [x2, shdr.SA_INDEX]
    str x5, [x22, 24]
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 192
    ret

align 4
w_parse_decl:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    // [sp, 48]=pos
    mov x19, x0
    mov x20, x1
    str xzr, [sp, 48]
    mov x0, 4 * shdr.SD_SIZE
    bl sys.alloc
    str x0, [x28, sapphire.ST_SHADERS]
    str xzr, [x28, sapphire.ST_SHADER_LEN]
    mov x0, 4
    str x0, [x28, sapphire.ST_SHADER_CAP]
    mov x0, x19
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x19
    bl lexer.lex_source
    mov x2, x0
    mov x3, x1
    mov x0, 0
    mov x1, 0
    add x4, sp, 48
    adr x5, f_test
    bl shdr.parse_decl
    ldr x0, [x28, sapphire.ST_ERR_COUNT]
    str x0, [x20, 0]
    ldr x1, [x28, sapphire.ST_SHADER_LEN]
    str x1, [x20, 8]
    cmp x1, 0
    b.le .wpd_ret
    mov x0, 0
    bl shdr.sh_ptr
    mov x21, x0
    ldr x3, [x21, shdr.SD_LOCAL_X]
    str x3, [x20, 16]
    ldr x3, [x21, shdr.SD_LOCAL_Y]
    str x3, [x20, 24]
    ldr x3, [x21, shdr.SD_LOCAL_Z]
    str x3, [x20, 32]
    ldr w3, [x21, shdr.SD_NUM_BUFS]
    str x3, [x20, 40]
    ldr w3, [x21, shdr.SD_STAGE]
    str x3, [x20, 48]
    ldr x22, [x21, shdr.SD_OP_LEN]
    str x22, [x20, 56]
    ldr x3, [x21, shdr.SD_ALIAS_LEN]
    str x3, [x20, 64]
    ldr x4, [x21, shdr.SD_OPS]
    add x5, x20, 72
    mov x6, 0
.wpd_oplp:
    cmp x6, 8
    b.ge .wpd_ret
    mov x3, 0
    cmp x6, x22
    b.ge .wpd_opst
    ldr x3, [x4, x6, lsl 3]
.wpd_opst:
    str x3, [x5, x6, lsl 3]
    add x6, x6, 1
    b .wpd_oplp
.wpd_ret:
    ldr x0, [x28, sapphire.ST_ERR_COUNT]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

align 4
w_lower_target:
    stp x29, x30, [sp, -192]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    // [sp,64]=pos, [sp,72]=with_p, [sp,80]=sink, [sp,88..183]=smeta(96B)
    mov x19, x0
    mov x20, x1
    str x2, [sp, 72]
    mov x21, x3
    str xzr, [sp, 64]
    str xzr, [sp, 80]
    mov x0, 4 * shdr.SD_SIZE
    bl sys.alloc
    str x0, [x28, sapphire.ST_SHADERS]
    str xzr, [x28, sapphire.ST_SHADER_LEN]
    mov x0, 4
    str x0, [x28, sapphire.ST_SHADER_CAP]
    mov x0, x19
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x19
    bl lexer.lex_source
    mov x2, x0
    mov x3, x1
    mov x0, 0
    mov x1, 0
    add x4, sp, 64
    adr x5, f_test
    bl shdr.parse_decl
    ldr x4, [sp, 72]
    cbz x4, .wlt_go
    mov x0, shir.ShaderProvSink.SIZE
    bl sys.alloc
    mov x22, x0
    str x22, [sp, 80]
    mov x5, 256
    str x5, [x22, shir.ShaderProvSink.rec_cap]
    str xzr, [x22, shir.ShaderProvSink.rec_cnt]
    mov x0, 256 * 16
    bl sys.alloc
    str x0, [x22, shir.ShaderProvSink.recs]
    mov x5, 256
    str x5, [x22, shir.ShaderProvSink.reg_cap]
    str xzr, [x22, shir.ShaderProvSink.reg_cnt]
    mov x0, 256 * 16
    bl sys.alloc
    str x0, [x22, shir.ShaderProvSink.regs]
.wlt_go:
    mov x0, 0
    bl shdr.sh_ptr
    mov x1, x20
    add x2, sp, 88
    ldr x3, [sp, 80]
    bl shdr.lower_target
    mov x22, x0
    mov x23, x1
    str x2, [x21, 0]
    str x23, [x21, 8]
    ldr x4, [sp, 80]
    mov x5, 0
    cbz x4, .wlt_rc
    ldr x5, [x4, shir.ShaderProvSink.rec_cnt]
.wlt_rc:
    str x5, [x21, 16]
    add x6, sp, 88
    add x7, x21, 24
    mov x8, 0
.wlt_mlp:
    cmp x8, 12
    b.ge .wlt_cp
    ldr x9, [x6, x8, lsl 3]
    str x9, [x7, x8, lsl 3]
    add x8, x8, 1
    b .wlt_mlp
.wlt_cp:
    cbz x22, .wlt_ret
    add x7, x21, 120
    mov x8, 0
.wlt_blp:
    cmp x8, 128
    b.ge .wlt_ret
    cmp x8, x23
    b.ge .wlt_ret
    ldrb w9, [x22, x8]
    strb w9, [x7, x8]
    add x8, x8, 1
    b .wlt_blp
.wlt_ret:
    ldr x0, [x21, 0]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 192
    ret

align 4
w_emit_as:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    // [sp,48]=pos
    mov x19, x0
    mov x20, x1
    mov x21, x4
    cbz x2, .wea_nk
    adr x5, f_test
    str x5, [x28, sapphire.ST_DEFOGGER_PATH]
.wea_nk:
    str x3, [x28, sapphire.ST_GPU_NAME]
    mov x0, 4 * shdr.SD_SIZE
    bl sys.alloc
    str x0, [x28, sapphire.ST_SHADERS]
    str xzr, [x28, sapphire.ST_SHADER_LEN]
    mov x0, 4
    str x0, [x28, sapphire.ST_SHADER_CAP]
    mov x0, 4 * sapphire.SN_SIZE
    bl sys.alloc
    str x0, [x28, sapphire.ST_STMT_ARR]
    add x0, x21, 48
    str x0, [x28, sapphire.ST_CONST_OUT]

    str xzr, [sp, 48]
    mov x0, x19
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x19
    bl lexer.lex_source
    mov x2, x0
    mov x3, x1
    mov x0, 0
    mov x1, 0
    add x4, sp, 48
    adr x5, f_test
    bl shdr.parse_decl

    str xzr, [sp, 48]
    mov x0, x20
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x20
    bl lexer.lex_source
    mov x5, x0
    mov x6, x1
    adr x10, f_test
    mov x11, 42
    mov x12, -1
    mov x13, -1
    stp x10, x11, [sp, -32]!
    stp x12, x13, [sp, 16]
    mov x0, 0
    mov x1, 0
    mov x2, 64
    mov x3, 0
    adr x4, s_sh_name
    add x7, sp, 48 + 32
    bl shdr.emit_as
    add sp, sp, 32

    ldr x0, [x28, sapphire.ST_ERR_COUNT]
    str x0, [x21, 0]
    ldr x1, [x28, sapphire.ST_STMT_LEN]
    str x1, [x21, 8]
    ldr x2, [x28, sapphire.ST_ORG_BLOCKED]
    str x2, [x21, 16]
    ldr x2, [x28, sapphire.ST_PROV_CALLS]
    str x2, [x21, 24]
    ldr x2, [x28, sapphire.ST_PROV_LAST_TGT]
    str x2, [x21, 32]
    ldr x2, [x28, sapphire.ST_CONST_CALLS]
    str x2, [x21, 40]
    cmp x1, 0
    b.le .wea_ret
    ldr x2, [x28, sapphire.ST_STMT_ARR]
    ldr x3, [x2, sapphire.SN_ARG2]
    ldr x4, [x3, sapphire.DI_PTR]
    ldr x5, [x3, sapphire.DI_LEN]
    str x5, [x21, 144]
    add x6, x21, 152
    mov x7, 0
.wea_blp:
    cmp x7, 64
    b.ge .wea_ret
    cmp x7, x5
    b.ge .wea_ret
    ldrb w8, [x4, x7]
    strb w8, [x6, x7]
    add x7, x7, 1
    b .wea_blp
.wea_ret:
    ldr x0, [x28, sapphire.ST_ERR_COUNT]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret
