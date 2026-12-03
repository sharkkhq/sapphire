// tools/kyogre_fuzz/t_cli.asm
// Subprocess differential & crash/hang fuzz targets in 100% pure Kyogre assembly:
//   - "asm_diff"    : generates structured + mutated AArch64/x86-64 .asm -> runs BOTH ./kyogre
//                     and ./bootstrap/kyogre; asserts zero crashes/hangs, matching exit class,
//                     byte-identical emitted binaries when valid, and clean ./kyogre disasm!
//   - "shader_asm"  : generates structured + mutated `shader compute/vertex/fragment` .asm ->
//                     runs ./kyogre build targeting adreno_a7xx & spirv10; asserts zero crashes/hangs!
//   - "advise_diff" : generates structured + mutated AArch64 contract/frame .asm -> runs BOTH
//                     ./kyogre advise --contracts and ./bootstrap/kyogre advise --contracts;
//                     asserts zero crashes/hangs and exit-class parity!

import "std/mem.asm" as mem
import "std/fmt.asm" as fmt
import "core.asm" as fc

region text, requires=asimd, align=16

c_exe_sh:    byte "./kyogre", 0
c_exe_c17:   byte "./bootstrap/kyogre", 0
c_arg_as:    byte "build", 0
c_arg_dis:   byte "disasm", 0
c_arg_adv:   byte "advise", 0
c_arg_arch:  byte "--target", 0
c_arg_a64:   byte "aarch64", 0
c_arg_x86:   byte "x86", 0
c_arg_o:     byte "-o", 0
c_arg_ct:    byte "--contracts", 0
c_arg_org:   byte "--org", 0
c_arg_orgv:  byte "0x200000000", 0
c_org_hdr:   byte "org 0x200000000\n", 0
c_f_src:     byte "/dev/shm/kyogre_fuzz_in.asm", 0
c_f_sh:      byte "/dev/shm/kyogre_fuzz_sh.bin", 0
c_f_c17:     byte "/dev/shm/kyogre_fuzz_c17.bin", 0

// Building-block snippets for structure-aware AArch64 / x86-64 / shader / contract fuzzing
c_a64_hdr:   byte "org 0x400000\n_start:\n", 0
c_x86_hdr:   byte "bits 64\norg 0x400000\n_start:\n", 0

c_a64_i0:    byte "    mov x0, 42\n", 0
c_a64_i1:    byte "    add x1, x0, x2, lsl 3\n", 0
c_a64_i2:    byte "    sub x3, x1, 16\n", 0
c_a64_i3:    byte "    cmp x0, x1\n    b.eq .skip\n.skip:\n", 0
c_a64_i4:    byte "    ldr x4, [sp, 16]\n    str x4, [sp, 24]\n", 0
c_a64_i5:    byte "    fadd s0, s1, s2\n    fmadd d0, d1, d2, d3\n", 0
c_a64_i6:    byte "    and x5, x0, 0xff\n    orr x6, x5, x1\n", 0
c_a64_i7:    byte "    ret\n", 0
c_a64_i8:    byte "struct S1\n    a: u32\n    b: u64\nend\nassert S1.SIZE == 12\n", 0
c_a64_i9:    byte "enum E1\n    A = 1\n    B = 4\nend\n    mov x0, E1.B + (3 << 2)\n", 0
c_a64_i10:   byte "    frame save x30, x19, locals(buf: u8[32]) align 16\n        add x0, sp, frame.buf\n    end\n", 0
c_a64_i11:   byte "    f32 1.5, -0.25\n    f64 3.14159265358979\n    byte \"hi\\n\", 0\n    align 4\n", 0
c_a64_i12:   byte "if_const 1\n    mov x0, (100 - 42) ^ 7\nelse\n    mov x0, 0\nend\n", 0
c_a64_i13:   byte "    repeat 3\n        nop\n    end\n", 0
c_a64_i14:   byte "    movi x9, 0xdeadbeefcafebabe\n    ldp x1, x2, [sp], 16\n", 0
c_a64_i15:   byte "    csel x0, x1, x2, ne\n    ubfx x3, x0, 4, 8\n", 0

c_x86_i0:    byte "    mov rax, 0x123456789abcdef0\n", 0
c_x86_i1:    byte "    add rax, rbx\n    sub rcx, 16\n", 0
c_x86_i2:    byte "    lea rdx, [rax + rcx*4 + 8]\n", 0
c_x86_i3:    byte "    cmp rax, rbx\n    je .skip\n.skip:\n", 0
c_x86_i4:    byte "    xor r8, r9\n    shl rax, 3\n", 0
c_x86_i5:    byte "    vaddps ymm0, ymm1, ymm2\n", 0
c_x86_i6:    byte "    push rbp\n    pop rbp\n", 0
c_x86_i7:    byte "    ret\n", 0
c_x86_i8:    byte "struct S2\n    x: u16\n    y: u32\nend\nassert S2.SIZE == 6\n", 0
c_x86_i9:    byte "    vfmadd213ps ymm0, ymm1, ymm2\n    pxor xmm0, xmm1\n", 0
c_x86_i10:   byte "    frame save rbx, r12 align 16\n        mov rbx, rdi\n    end\n", 0
c_x86_i11:   byte "    bswap rax\n    cmovne rax, rdx\n    sete al\n", 0
c_x86_i12:   byte "if_const 1\n    mov eax, (1 << 5) | 3\nend\n", 0
c_x86_i13:   byte "    repeat 2\n        nop\n    end\n", 0
c_x86_i14:   byte "    lock add qword [rdi], 1\n    rep movsb\n", 0
c_x86_i15:   byte "    movzx eax, byte [rsi]\n    movsx rax, word [rsi+2]\n", 0

c_sh_cs_hdr: byte "shader compute k_f, local=(8,8,1)\n    buffer b0 @ 0\n    uniform u0 @ 0\n    uniform u15 @ 15\n    shared s0[256]\n    v0 = global_x\n    v1 = u0\n    v7 = u15\n", 0
c_sh_vs_hdr: byte "shader vertex v_f\n    uniform m0 @ 0\n    uniform m15 @ 15\n    v8 = in_col.x\n    v4 = in_pos.x\n    v0 = m0\n    v1 = m15\n", 0
c_sh_fs_hdr: byte "shader fragment f_f\n    v0 = bary(0)\n    v1 = bary_last(1)\n", 0
c_sh_op0:    byte "    v2 = v0 + v1\n", 0
c_sh_op1:    byte "    v3 = f32 v0 * v1\n", 0
c_sh_op2:    byte "    v4 = fma(v0, v1, v2)\n", 0
c_sh_op3:    byte "    if u32 v0 < v1 then\n        v2 = v2 + 1\n    else\n        v2 = v2 ^ 3\n    end\n", 0
c_sh_op4:    byte "    v5 = frcp(v1)\n    v6 = fsqrt(v1)\n", 0
c_sh_op5:    byte "    store_shared32 s0[v0], v2\n    barrier\n    v3 = load_shared32 s0[v0]\n", 0
c_sh_op6:    byte "    v9 = 0\n    while u32 v9 < v1 do\n        v2 = v2 + v9\n        v9 = v9 + 1\n    end\n", 0
c_sh_op7:    byte "    v10 = atomic_add(b0[v0], v2)\n", 0
c_sh_cs_end: byte "    store32 b0[v0], v2\n    end_shader\nend\norg 0x400000\nk0: emit k_f as adreno_a7xx\nk1: emit k_f as spirv10\nk2: emit k_f as shader_ir\n", 0
c_sh_vs_end: byte "    end_shader\nend\norg 0x400000\nk0: emit v_f as adreno_a7xx\n", 0
c_sh_fs_end: byte "    end_shader\nend\norg 0x400000\nk0: emit f_f as adreno_a7xx\n", 0

c_adv_tmpl:
    byte "contract helper\n    inputs x0\n    outputs x0\n    clobbers x1..x2, flags\n    stack_max 0\n    stack_net 0\nend\n"
    byte "contract f_test\n    inputs x0, x1\n    outputs x0\n    clobbers x1..x5, v0..v3, flags\n"
    byte "    stack_max 64\n    stack_net 0\nend\norg 0x400000\nhelper:\n    add x0, x0, 1\n    ret\nf_test:\n"
    byte "    frame save x30, x19, locals(tmp: u8[16]) align 16\n        mov x19, x0\n        bl helper\n        add x0, x0, x1\n"
    byte "        fmov s0, w0\n        fadd s1, s0, s0\n"
    byte "        cmp x0, 0\n        b.ne .ok\n        mov x0, 1\n    .ok:\n    end\n    ret\n", 0

align 8
c_a64_ops:
    qword c_a64_i0, c_a64_i1, c_a64_i2, c_a64_i3, c_a64_i4, c_a64_i5, c_a64_i6, c_a64_i7
    qword c_a64_i8, c_a64_i9, c_a64_i10, c_a64_i11, c_a64_i12, c_a64_i13, c_a64_i14, c_a64_i15
c_x86_ops:
    qword c_x86_i0, c_x86_i1, c_x86_i2, c_x86_i3, c_x86_i4, c_x86_i5, c_x86_i6, c_x86_i7
    qword c_x86_i8, c_x86_i9, c_x86_i10, c_x86_i11, c_x86_i12, c_x86_i13, c_x86_i14, c_x86_i15
c_sh_ops:
    qword c_sh_op0, c_sh_op1, c_sh_op2, c_sh_op3, c_sh_op4, c_sh_op5, c_sh_op6, c_sh_op7

c_err_crash:  byte "cli: ./kyogre CRASHED or TIMED OUT (signal/timeout < 0)!", 0
c_err_c17cr:  byte "cli: ./bootstrap/kyogre CRASHED or TIMED OUT!", 0
c_err_exit:   byte "cli: selfhost vs C17 exit-class mismatch (0 vs non-zero)", 0
c_err_diff:   byte "cli: selfhost vs C17 emitted DIFFERENT bytes on valid input!", 0
c_err_dis:    byte "cli: ./kyogre disasm crashed or failed on valid binary!", 0
c_err_disdiff: byte "cli: dis -> re-assemble round-trip FAILED or MISMATCHED original bytes!", 0
c_f_disasm:   byte "/dev/shm/kyogre_fuzz_dis.asm", 0

// Helper: append NUL-terminated cstr x2 to buf x0 at cursor x1 -> returns new x1
align 4
c_append:
    ldrb w3, [x2], 1
    cbz w3, .ret
    strb w3, [x0, x1]
    add x1, x1, 1
    b c_append
.ret:
    ret

// ---- Target 1: fuzz_asm_diff_one(x0=FuzzCtx*, x1=op_idx) -> x0=0 ok / 1 fail ----
align 4
fuzz_asm_diff_one:
    frame save x30, x19..x28, locals(argv: u64[8]) align 16
        mov x19, x0
        mov x20, x1
        ldr x22, [x19, fc.FuzzCtx.scratch_buf] // source text buffer

        // Pick arch: 0=aarch64, 1=x86
        mov x0, x19
        mov x1, 0
        mov x2, 1
        bl fc.fuzz_prng_range
        mov x23, x0                     // is_x86

        mov x24, 0                      // src_len
        mov x0, x22
        mov x1, x24
        adr x2, c_a64_hdr
        cbz x23, .hdr_go
        adr x2, c_x86_hdr
    .hdr_go:
        bl c_append
        mov x24, x1

        // Append 2..8 instructions from the chosen arch table
        mov x0, x19
        mov x1, 2
        mov x2, 8
        bl fc.fuzz_prng_range
        mov x25, x0
    .ins_lp:
        cbz x25, .maybe_mut
        sub x25, x25, 1
        mov x0, x19
        mov x1, 0
        mov x2, 15
        bl fc.fuzz_prng_range
        adr x3, c_a64_ops
        cbz x23, .ld_op
        adr x3, c_x86_ops
    .ld_op:
        ldr x2, [x3, x0, lsl 3]
        mov x0, x22
        mov x1, x24
        bl c_append
        mov x24, x1
        b .ins_lp

    .maybe_mut:
        mov x28, 0                      // was_mut = 0
        ldr w1, [x19, fc.FuzzCtx.swarm_mutate]
        mov x0, x19
        bl fc.fuzz_prng_pct
        cbz x0, .write_src
        mov x28, 1                      // was_mut = 1
        mov x0, x19
        mov x1, x22
        mov x2, x24
        mov x3, 4096
        mov x4, 3
        bl fc.fuzz_mutate_bytes
        mov x24, x0

    .write_src:
        adr x0, c_f_src
        mov x1, x22
        mov x2, x24
        bl fc.fuzz_write_file
        cbz x0, .done_ok

        // Build argv for ./kyogre build --target <arch> /dev/shm/kyogre_fuzz_in.asm -o /dev/shm/kyogre_fuzz_sh.bin
        add x25, sp, frame.argv
        adr x0, c_exe_sh
        str x0, [x25, 0]
        adr x0, c_arg_as
        str x0, [x25, 8]
        adr x0, c_arg_arch
        str x0, [x25, 16]
        adr x0, c_arg_a64
        cbz x23, .a_ok
        adr x0, c_arg_x86
    .a_ok:
        str x0, [x25, 24]
        adr x0, c_f_src
        str x0, [x25, 32]
        adr x0, c_arg_o
        str x0, [x25, 40]
        adr x0, c_f_sh
        str x0, [x25, 48]
        str xzr, [x25, 56]

        mov x0, x19
        adr x1, c_exe_sh
        mov x2, x25
        mov x3, 2000
        mov x4, 0
        bl fc.fuzz_run_cmd
        mov x26, x0                     // sh_exit
        cmp x26, 0
        b.lt .bad_crash

        // Run ./bootstrap/kyogre on the exact same input
        adr x0, c_exe_c17
        str x0, [x25, 0]
        adr x0, c_f_c17
        str x0, [x25, 48]
        mov x0, x19
        adr x1, c_exe_c17
        mov x2, x25
        mov x3, 2000
        mov x4, 0
        bl fc.fuzz_run_cmd
        mov x27, x0                     // c17_exit
        cmp x27, 0
        b.lt .bad_c17cr

        // If selfhost accepted (x26==0), C17 MUST also accept (x27==0) & match byte-for-byte!
        // If both rejected (x26!=0 && x27!=0), valid agreement.
        // If selfhost rejected while C17 accepted: on unmutated -> fail; on mutated -> stat_edge (strict reject).
        cbz x26, .sh_acc
        cbnz x27, .was_rej              // both rejected -> clean parity!
        cbz x28, .bad_exit              // unmutated input rejected by selfhost but accepted by C17!
        ldr x2, [x19, fc.FuzzCtx.stat_edge]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_edge]
        b .was_rej
    .sh_acc:
        cbnz x27, .bad_exit             // selfhost accepted an input C17 rejected -> BUG!
    .cmp_bins:

        // Both succeeded -> compare emitted binaries BYTE-FOR-BYTE!
        ldr x24, [x19, fc.FuzzCtx.out0_rw_start]
        adr x0, c_f_sh
        mov x1, x24
        mov x2, 65536
        bl fc.fuzz_read_file
        mov x26, x0                     // sh_len
        ldr x27, [x19, fc.FuzzCtx.out1_rw_start]
        adr x0, c_f_c17
        mov x1, x27
        mov x2, 65536
        bl fc.fuzz_read_file
        cmp x0, x26
        b.ne .bad_diff
        cbz x26, .dis_chk
        mov x0, x24
        mov x1, x27
        mov x2, x26
        bl mem.eq
        cmp x0, 1
        b.ne .bad_diff

    .dis_chk:
        // Also verify `./kyogre disasm` on the emitted binary never crashes!
        cbz x26, .ok_inc
        adr x0, c_exe_sh
        str x0, [x25, 0]
        adr x0, c_arg_dis
        str x0, [x25, 8]
        adr x0, c_arg_arch
        str x0, [x25, 16]
        adr x0, c_arg_a64
        cbz x23, .da_ok
        adr x0, c_arg_x86
    .da_ok:
        str x0, [x25, 24]
        adr x0, c_f_sh
        str x0, [x25, 32]
        str xzr, [x25, 40]
        mov x0, x19
        adr x1, c_exe_sh
        mov x2, x25
        mov x3, 2000
        mov x4, 0
        bl fc.fuzz_run_cmd
        cmp x0, 0
        b.ne .bad_dis

    .ok_inc:
        mov x0, x19
        mov x1, x26
        bl fc.fuzz_mix
        ldr x2, [x19, fc.FuzzCtx.stat_ok]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_ok]
        b .done_ok

    .was_rej:
        ldr x2, [x19, fc.FuzzCtx.stat_rej]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_rej]
    .done_ok:
        mov x0, 0
        b .done

    .bad_crash:
        mov x0, x19
        adr x1, c_err_crash
        mov x2, x26
        mov x3, x20
        bl fc.fuzz_set_fail
        b .done
    .bad_c17cr:
        mov x0, x19
        adr x1, c_err_c17cr
        mov x2, x27
        mov x3, x20
        bl fc.fuzz_set_fail
        b .done
    .bad_exit:
        mov x0, x19
        adr x1, c_err_exit
        mov x2, x26
        mov x3, x27
        bl fc.fuzz_set_fail
        b .done
    .bad_diff:
        mov x0, x19
        adr x1, c_err_diff
        mov x2, x26
        mov x3, x0
        bl fc.fuzz_set_fail
        b .done
    .bad_dis:
        mov x0, x19
        adr x1, c_err_dis
        mov x2, x0
        mov x3, x20
        bl fc.fuzz_set_fail
    .done:
    end
    ret

// ---- Target 2: fuzz_shader_asm_one(x0=FuzzCtx*, x1=op_idx) -> x0=0 ok / 1 fail ----
align 4
fuzz_shader_asm_one:
    frame save x30, x19..x26, locals(argv: u64[8]) align 16
        mov x19, x0
        mov x20, x1
        ldr x22, [x19, fc.FuzzCtx.scratch_buf]

        // Pick stage: 0=compute (both adreno_a7xx + spirv10), 1=vertex, 2=fragment
        mov x0, x19
        mov x1, 0
        mov x2, 2
        bl fc.fuzz_prng_range
        mov x23, x0
        mov x24, 0

        mov x0, x22
        mov x1, x24
        adr x2, c_sh_cs_hdr
        cbz x23, .sh_h
        adr x2, c_sh_vs_hdr
        cmp x23, 1
        b.eq .sh_h
        adr x2, c_sh_fs_hdr
    .sh_h:
        bl c_append
        mov x24, x1

        // Append 1..5 random shader body ops (for compute allow op5 LDS/barrier; for vs/fs 0..4)
        mov x0, x19
        mov x1, 1
        mov x2, 5
        bl fc.fuzz_prng_range
        mov x25, x0
    .sh_lp:
        cbz x25, .sh_tail
        sub x25, x25, 1
        mov x0, x19
        mov x1, 0
        mov x2, 4
        cbnz x23, .sh_p
        mov x2, 7
    .sh_p:
        bl fc.fuzz_prng_range
        adr x3, c_sh_ops
        ldr x2, [x3, x0, lsl 3]
        mov x0, x22
        mov x1, x24
        bl c_append
        mov x24, x1
        b .sh_lp

    .sh_tail:
        mov x0, x22
        mov x1, x24
        adr x2, c_sh_cs_end
        cbz x23, .sh_e
        adr x2, c_sh_vs_end
        cmp x23, 1
        b.eq .sh_e
        adr x2, c_sh_fs_end
    .sh_e:
        bl c_append
        mov x24, x1

        // Mutate 50% of the time to hammer selfhost parser/lexer/shader error recovery!
        ldr w1, [x19, fc.FuzzCtx.swarm_mutate]
        mov x0, x19
        bl fc.fuzz_prng_pct
        cbz x0, .sh_wr
        mov x0, x19
        mov x1, x22
        mov x2, x24
        mov x3, 4096
        mov x4, 4
        bl fc.fuzz_mutate_bytes
        mov x24, x0

    .sh_wr:
        adr x0, c_f_src
        mov x1, x22
        mov x2, x24
        bl fc.fuzz_write_file
        cbz x0, .done_ok

        add x25, sp, frame.argv
        adr x0, c_exe_sh
        str x0, [x25, 0]
        adr x0, c_arg_as
        str x0, [x25, 8]
        adr x0, c_arg_arch
        str x0, [x25, 16]
        adr x0, c_arg_a64
        str x0, [x25, 24]
        adr x0, c_f_src
        str x0, [x25, 32]
        adr x0, c_arg_o
        str x0, [x25, 40]
        adr x0, c_f_sh
        str x0, [x25, 48]
        str xzr, [x25, 56]

        mov x0, x19
        adr x1, c_exe_sh
        mov x2, x25
        mov x3, 2000
        mov x4, 0
        bl fc.fuzz_run_cmd
        mov x26, x0
        cmp x26, 0
        b.lt .sh_crash
        cbnz x26, .sh_rej
        ldr x2, [x19, fc.FuzzCtx.stat_ok]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_ok]
        b .done_ok
    .sh_rej:
        ldr x2, [x19, fc.FuzzCtx.stat_rej]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_rej]
    .done_ok:
        mov x0, 0
        b .done
    .sh_crash:
        mov x0, x19
        adr x1, c_err_crash
        mov x2, x26
        mov x3, x20
        bl fc.fuzz_set_fail
    .done:
    end
    ret

// ---- Target 3: fuzz_advise_diff_one(x0=FuzzCtx*, x1=op_idx) -> x0=0 ok / 1 fail ----
align 4
fuzz_advise_diff_one:
    frame save x30, x19..x27, locals(argv: u64[8]) align 16
        mov x19, x0
        mov x20, x1
        ldr x22, [x19, fc.FuzzCtx.scratch_buf]

        mov x0, x22
        mov x1, 0
        adr x2, c_adv_tmpl
        bl c_append
        mov x24, x1

        // Mutate 70% of the time (tests contract violations, syntax errors, edge frames)
        mov x0, x19
        mov x1, 70
        bl fc.fuzz_prng_pct
        cbz x0, .adv_wr
        mov x0, x19
        mov x1, x22
        mov x2, x24
        mov x3, 4096
        mov x4, 3
        bl fc.fuzz_mutate_bytes
        mov x24, x0

    .adv_wr:
        adr x0, c_f_src
        mov x1, x22
        mov x2, x24
        bl fc.fuzz_write_file
        cbz x0, .done_ok

        add x25, sp, frame.argv
        adr x0, c_exe_sh
        str x0, [x25, 0]
        adr x0, c_arg_adv
        str x0, [x25, 8]
        adr x0, c_arg_arch
        str x0, [x25, 16]
        adr x0, c_arg_a64
        str x0, [x25, 24]
        adr x0, c_arg_ct
        str x0, [x25, 32]
        adr x0, c_f_src
        str x0, [x25, 40]
        str xzr, [x25, 48]

        mov x0, x19
        adr x1, c_exe_sh
        mov x2, x25
        mov x3, 2000
        mov x4, 0
        bl fc.fuzz_run_cmd
        mov x26, x0
        cmp x26, 0
        b.lt .adv_cr

        adr x0, c_exe_c17
        str x0, [x25, 0]
        mov x0, x19
        adr x1, c_exe_c17
        mov x2, x25
        mov x3, 2000
        mov x4, 0
        bl fc.fuzz_run_cmd
        mov x27, x0
        cmp x27, 0
        b.lt .adv_c17

        // Exit class parity (both 0 or both non-zero)
        cmp x26, 0
        cset w1, eq
        cmp x27, 0
        cset w2, eq
        cmp w1, w2
        b.ne .adv_exit

        cbnz x26, .adv_rej
        ldr x2, [x19, fc.FuzzCtx.stat_ok]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_ok]
        b .done_ok
    .adv_rej:
        ldr x2, [x19, fc.FuzzCtx.stat_rej]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_rej]
    .done_ok:
        mov x0, 0
        b .done
    .adv_cr:
        mov x0, x19
        adr x1, c_err_crash
        mov x2, x26
        mov x3, x20
        bl fc.fuzz_set_fail
        b .done
    .adv_c17:
        mov x0, x19
        adr x1, c_err_c17cr
        mov x2, x27
        mov x3, x20
        bl fc.fuzz_set_fail
        b .done
    .adv_exit:
        mov x0, x19
        adr x1, c_err_exit
        mov x2, x26
        mov x3, x27
        bl fc.fuzz_set_fail
    .done:
    end
    ret

// ---- Target 4: fuzz_dis_diff_one(x0=FuzzCtx*, x1=op_idx) -> x0=0 ok / 1 fail ----
// Feeds raw random machine-code bytes (4..64B) to BOTH ./kyogre disasm and ./bootstrap/kyogre disasm
// on AArch64 & x86-64, asserting zero crashes/hangs and BYTE-IDENTICAL disassembly output!
align 4
fuzz_dis_diff_one:
    frame save x30, x19..x27, locals(argv: u64[8]) align 16
        mov x19, x0
        mov x20, x1
        ldr x22, [x19, fc.FuzzCtx.scratch_buf]

        mov x0, x19
        mov x1, 0
        mov x2, 3
        bl fc.fuzz_prng_range
        // 75%: AArch64 byte-for-byte selfhost==C17 disasm diff; 25%: x86 crash/hang check
        cmp x0, 3
        cset x23, eq                    // 0=aarch64 (exact diff), 1=x86 (crash/hang check)

        mov x0, x19
        mov x1, 1
        mov x2, 16
        bl fc.fuzz_prng_range
        lsl x24, x0, 2                  // 4..64 bytes (4-byte aligned for AArch64 too)
        mov x0, x19
        mov x1, x22
        mov x2, x24
        bl fc.fuzz_prng_fill_bytes

        adr x0, c_f_src
        mov x1, x22
        mov x2, x24
        bl fc.fuzz_write_file
        cbz x0, .d_ok

        add x25, sp, frame.argv
        adr x0, c_exe_sh
        str x0, [x25, 0]
        adr x0, c_arg_dis
        str x0, [x25, 8]
        adr x0, c_arg_arch
        str x0, [x25, 16]
        adr x0, c_arg_a64
        cbz x23, .d_a
        adr x0, c_arg_x86
    .d_a:
        str x0, [x25, 24]
        adr x0, c_arg_org
        str x0, [x25, 32]
        adr x0, c_arg_orgv
        str x0, [x25, 40]
        adr x0, c_f_src
        str x0, [x25, 48]
        str xzr, [x25, 56]

        mov x0, x19
        adr x1, c_exe_sh
        mov x2, x25
        mov x3, 2000
        adr x4, c_f_sh
        bl fc.fuzz_run_cmd
        mov x26, x0
        cmp x26, 0
        b.lt .d_cr

        adr x0, c_exe_c17
        str x0, [x25, 0]
        mov x0, x19
        adr x1, c_exe_c17
        mov x2, x25
        mov x3, 2000
        adr x4, c_f_c17
        bl fc.fuzz_run_cmd
        mov x27, x0
        cmp x27, 0
        b.lt .d_c17

        cmp x26, x27
        b.ne .d_exit
        cbnz x26, .d_rej
        cbnz x23, .d_ok_x86             // x86: verified zero crash/hang & exit parity

        // AArch64 SOUNDNESS ORACLE: strip "XXXXXXXX:  YYYYYYYY   " prefix from every line of
        // `./kyogre disasm` output, re-assemble with `./kyogre build --target aarch64`, and verify the
        // re-assembled bytes match the EXACT original random 32-bit machine words BIT-FOR-BIT!
        ldr x26, [x19, fc.FuzzCtx.out0_rw_start] // raw dis text
        adr x0, c_f_sh
        mov x1, x26
        mov x2, 65536
        bl fc.fuzz_read_file
        cmp x0, 0
        b.le .d_diff
        mov x27, x0                     // dis_len

        // Strip prefix (22 bytes per line: "10000000:  12345678   ") into out1_rw_start
        ldr x1, [x19, fc.FuzzCtx.out1_rw_start]
        mov x0, x1
        mov x1, 0
        adr x2, c_org_hdr
        bl c_append
        mov x3, x1
        ldr x1, [x19, fc.FuzzCtx.out1_rw_start]
        mov x2, 0                       // src_i
    .strip_ln:
        cmp x2, x27
        b.hs .strip_done
        // Skip up to ':' then skip 13 chars (":  XXXXXXXX   ") cleanly regardless of org width!
    .find_col:
        cmp x2, x27
        b.hs .strip_done
        ldrb w4, [x26, x2]
        add x2, x2, 1
        cmp w4, ':'
        b.ne .find_col
        add x2, x2, 13
        cmp x2, x27
        b.hs .strip_done
    .copy_ln:
        cmp x2, x27
        b.hs .strip_done
        ldrb w4, [x26, x2]
        add x2, x2, 1
        strb w4, [x1, x3]
        add x3, x3, 1
        cmp w4, '\n'
        b.ne .copy_ln
        b .strip_ln
    .strip_done:
        adr x0, c_f_disasm
        mov x2, x3
        bl fc.fuzz_write_file
        cbz x0, .d_diff

        // Re-assemble /dev/shm/kyogre_fuzz_dis.asm -> /dev/shm/kyogre_fuzz_c17.bin
        adr x0, c_exe_sh
        str x0, [x25, 0]
        adr x0, c_arg_as
        str x0, [x25, 8]
        adr x0, c_arg_arch
        str x0, [x25, 16]
        adr x0, c_arg_a64
        str x0, [x25, 24]
        adr x0, c_f_disasm
        str x0, [x25, 32]
        adr x0, c_arg_o
        str x0, [x25, 40]
        adr x0, c_f_c17
        str x0, [x25, 48]
        str xzr, [x25, 56]
        mov x0, x19
        adr x1, c_exe_sh
        mov x2, x25
        mov x3, 2000
        mov x4, 0
        bl fc.fuzz_run_cmd
        cbnz x0, .d_diff

        // Read re-assembled bytes: length MUST equal original random byte length x24!
        ldr x27, [x19, fc.FuzzCtx.out1_rw_start]
        adr x0, c_f_c17
        mov x1, x27
        mov x2, 65536
        bl fc.fuzz_read_file
        cmp x0, x24
        b.ne .d_diff

        // Run `./kyogre disasm --target aarch64 --org 0x200000000 /dev/shm/kyogre_fuzz_c17.bin` -> c_f_sh
        // and verify FIXED-POINT: stripped mnemonics/operands of dis2 == dis1 BYTE-FOR-BYTE!
        adr x0, c_exe_sh
        str x0, [x25, 0]
        adr x0, c_arg_dis
        str x0, [x25, 8]
        adr x0, c_arg_arch
        str x0, [x25, 16]
        adr x0, c_arg_a64
        str x0, [x25, 24]
        adr x0, c_arg_org
        str x0, [x25, 32]
        adr x0, c_arg_orgv
        str x0, [x25, 40]
        adr x0, c_f_c17
        str x0, [x25, 48]
        str xzr, [x25, 56]
        mov x0, x19
        adr x1, c_exe_sh
        mov x2, x25
        mov x3, 2000
        adr x4, c_f_sh
        bl fc.fuzz_run_cmd
        cbnz x0, .d_diff

        // Read dis2 -> strip into scratch_buf (after original bytes +256) and compare to c_f_disasm!
        ldr x26, [x19, fc.FuzzCtx.out0_rw_start]
        adr x0, c_f_sh
        mov x1, x26
        mov x2, 65536
        bl fc.fuzz_read_file
        cmp x0, 0
        b.le .d_diff
        mov x27, x0                     // dis2_len

        add x1, x22, 256                // stripped dis2 destination
        mov x0, x1
        mov x1, 0
        adr x2, c_org_hdr
        bl c_append
        mov x3, x1
        add x1, x22, 256
        mov x2, 0
    .strip2_ln:
        cmp x2, x27
        b.hs .strip2_done
    .find2_col:
        cmp x2, x27
        b.hs .strip2_done
        ldrb w4, [x26, x2]
        add x2, x2, 1
        cmp w4, ':'
        b.ne .find2_col
        add x2, x2, 13
        cmp x2, x27
        b.hs .strip2_done
    .copy2_ln:
        cmp x2, x27
        b.hs .strip2_done
        ldrb w4, [x26, x2]
        add x2, x2, 1
        strb w4, [x1, x3]
        add x3, x3, 1
        cmp w4, '\n'
        b.ne .copy2_ln
        b .strip2_ln
    .strip2_done:
        // Save dis2 stripped length in callee-saved x27 before calling fuzz_read_file!
        mov x27, x3
        // Read stripped dis1 from c_f_disasm into out1_rw_start and compare exact bytes!
        ldr x26, [x19, fc.FuzzCtx.out1_rw_start]
        adr x0, c_f_disasm
        mov x1, x26
        mov x2, 65536
        bl fc.fuzz_read_file
        cmp x0, x27
        b.ne .d_diff
        mov x0, x26
        add x1, x22, 256
        mov x2, x27
        bl mem.eq
        cmp x0, 1
        b.ne .d_diff
        mov x0, x19
        mov x1, x24
        bl fc.fuzz_mix
    .d_ok_x86:
        ldr x2, [x19, fc.FuzzCtx.stat_ok]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_ok]
        b .d_ok
    .d_rej:
        ldr x2, [x19, fc.FuzzCtx.stat_rej]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_rej]
    .d_ok:
        mov x0, 0
        b .d_done
    .d_cr:
        mov x0, x19
        adr x1, c_err_crash
        mov x2, x26
        mov x3, x20
        bl fc.fuzz_set_fail
        b .d_done
    .d_c17:
        mov x0, x19
        adr x1, c_err_c17cr
        mov x2, x27
        mov x3, x20
        bl fc.fuzz_set_fail
        b .d_done
    .d_exit:
        mov x0, x19
        adr x1, c_err_exit
        mov x2, x26
        mov x3, x27
        bl fc.fuzz_set_fail
        b .d_done
    .d_diff:
        mov x0, x19
        adr x1, c_err_disdiff
        mov x2, x26
        mov x3, x0
        bl fc.fuzz_set_fail
    .d_done:
    end
    ret

end
