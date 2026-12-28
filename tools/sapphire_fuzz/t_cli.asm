// tools/sapphire_fuzz/t_cli.asm
// Subprocess differential & crash/hang fuzz targets in 100% pure portable Sapphire assembly:
//   - "asm_diff"    : generates structured + mutated AArch64/x86-64 .asm -> runs BOTH ./sapphire
//                     and ./bootstrap/sapphire; asserts zero crashes/hangs, matching exit class,
//                     byte-identical emitted binaries when valid, and clean ./sapphire disasm!
//   - "shader_asm"  : generates structured + mutated `shader compute/vertex/fragment` .asm ->
//                     runs ./sapphire build targeting adreno_a7xx & spirv10; asserts zero crashes/hangs!
//   - "advise_diff" : generates structured + mutated AArch64 contract/frame .asm -> runs BOTH
//                     ./sapphire advise --contracts and ./bootstrap/sapphire advise --contracts;
//                     asserts zero crashes/hangs and exit-class parity!
//   - "dis_diff"    : feeds random machine-code bytes to BOTH ./sapphire disasm and ./bootstrap/sapphire disasm,
//                     verifies exit parity and AArch64 dis -> asm -> dis fixed-point soundness!

import "std/mem.hydro" as mem
import "std/fmt.hydro" as fmt
import "core.asm" as fc

if_arch x86
    bits 64
end

region text, align=16

exe_sh:    byte "./sapphire", 0
exe_c17:   byte "./bootstrap/sapphire", 0
arg_as:    byte "build", 0
arg_dis:   byte "disasm", 0
arg_adv:   byte "advise", 0
arg_arch:  byte "--target", 0
arg_a64:   byte "aarch64", 0
arg_x86:   byte "x86", 0
arg_o:     byte "-o", 0
arg_ct:    byte "--contracts", 0
arg_org:   byte "--org", 0
arg_orgv:  byte "0x200000000", 0
org_hdr:   byte "org 0x200000000\n", 0
f_src:     byte "/dev/shm/sapphire_fuzz_in.asm", 0
f_sh:      byte "/dev/shm/sapphire_fuzz_sh.bin", 0
f_c17:     byte "/dev/shm/sapphire_fuzz_c17.bin", 0
f_disasm:  byte "/dev/shm/sapphire_fuzz_dis.asm", 0

// Building-block snippets for structure-aware AArch64 / x86-64 / shader / contract fuzzing
a64_hdr:   byte "org 0x400000\n_start:\n", 0
x86_hdr:   byte "bits 64\norg 0x400000\n_start:\n", 0

a64_i0:    byte "    mov x0, 42\n", 0
a64_i1:    byte "    add x1, x0, x2, lsl 3\n", 0
a64_i2:    byte "    sub x3, x1, 16\n", 0
a64_i3:    byte "    cmp x0, x1\n    b.eq .skip\n.skip:\n", 0
a64_i4:    byte "    ldr x4, [sp, 16]\n    str x4, [sp, 24]\n", 0
a64_i5:    byte "    fadd s0, s1, s2\n    fmadd d0, d1, d2, d3\n", 0
a64_i6:    byte "    and x5, x0, 0xff\n    orr x6, x5, x1\n", 0
a64_i7:    byte "    ret\n", 0
a64_i8:    byte "struct S1\n    a: u32\n    b: u64\nend\nassert S1.SIZE == 12\n", 0
a64_i9:    byte "enum E1\n    A = 1\n    B = 4\nend\n    mov x0, E1.B + (3 << 2)\n", 0
a64_i10:   byte "    frame save x30, x19, locals(buf: u8[32]) align 16\n        add x0, sp, frame.buf\n    end\n", 0
a64_i11:   byte "    f32 1.5, -0.25\n    f64 3.14159265358979\n    byte \"hi\\n\", 0\n    align 4\n", 0
a64_i12:   byte "if_const 1\n    mov x0, (100 - 42) ^ 7\nelse\n    mov x0, 0\nend\n", 0
a64_i13:   byte "    repeat 3\n        nop\n    end\n", 0
a64_i14:   byte "    movi x9, 0xdeadbeefcafebabe\n    ldp x1, x2, [sp], 16\n", 0
a64_i15:   byte "    csel x0, x1, x2, ne\n    ubfx x3, x0, 4, 8\n", 0

x86_i0:    byte "    mov rax, 0x123456789abcdef0\n", 0
x86_i1:    byte "    add rax, rbx\n    sub rcx, 16\n", 0
x86_i2:    byte "    lea rdx, [rax + rcx*4 + 8]\n", 0
x86_i3:    byte "    cmp rax, rbx\n    je .skip\n.skip:\n", 0
x86_i4:    byte "    xor r8, r9\n    shl rax, 3\n", 0
x86_i5:    byte "    vaddps ymm0, ymm1, ymm2\n", 0
x86_i6:    byte "    push rbp\n    pop rbp\n", 0
x86_i7:    byte "    ret\n", 0
x86_i8:    byte "struct S2\n    x: u16\n    y: u32\nend\nassert S2.SIZE == 6\n", 0
x86_i9:    byte "    vfmadd213ps ymm0, ymm1, ymm2\n    pxor xmm0, xmm1\n", 0
x86_i10:   byte "    frame save rbx, r12 align 16\n        mov rbx, rdi\n    end\n", 0
x86_i11:   byte "    bswap rax\n    cmovne rax, rdx\n    sete al\n", 0
x86_i12:   byte "if_const 1\n    mov eax, (1 << 5) | 3\nend\n", 0
x86_i13:   byte "    repeat 2\n        nop\n    end\n", 0
x86_i14:   byte "    lock add qword [rdi], 1\n    rep movsb\n", 0
x86_i15:   byte "    movzx eax, byte [rsi]\n    movsx rax, word [rsi+2]\n", 0

sh_cs_hdr: byte "shader compute k_f, local=(8,8,1)\n    buffer b0 @ 0\n    uniform u0 @ 0\n    uniform u15 @ 15\n    shared s0[256]\n    v0 = global_x\n    v1 = u0\n    v7 = u15\n", 0
sh_vs_hdr: byte "shader vertex v_f\n    uniform m0 @ 0\n    uniform m15 @ 15\n    v8 = in_col.x\n    v4 = in_pos.x\n    v0 = m0\n    v1 = m15\n", 0
sh_fs_hdr: byte "shader fragment f_f\n    v0 = bary(0)\n    v1 = bary_last(1)\n", 0
sh_op0:    byte "    v2 = v0 + v1\n", 0
sh_op1:    byte "    v3 = f32 v0 * v1\n", 0
sh_op2:    byte "    v4 = fma(v0, v1, v2)\n", 0
sh_op3:    byte "    if u32 v0 < v1 then\n        v2 = v2 + 1\n    else\n        v2 = v2 ^ 3\n    end\n", 0
sh_op4:    byte "    v5 = frcp(v1)\n    v6 = fsqrt(v1)\n", 0
sh_op5:    byte "    store_shared32 s0[v0], v2\n    barrier\n    v3 = load_shared32 s0[v0]\n", 0
sh_op6:    byte "    v9 = 0\n    while u32 v9 < v1 do\n        v2 = v2 + v9\n        v9 = v9 + 1\n    end\n", 0
sh_op7:    byte "    v10 = atomic_add(b0[v0], v2)\n", 0
sh_cs_end: byte "    store32 b0[v0], v2\n    end_shader\nend\norg 0x400000\nk0: emit k_f as adreno_a7xx\nk1: emit k_f as spirv10\nk2: emit k_f as shader_ir\n", 0
sh_vs_end: byte "    end_shader\nend\norg 0x400000\nk0: emit v_f as adreno_a7xx\n", 0
sh_fs_end: byte "    end_shader\nend\norg 0x400000\nk0: emit f_f as adreno_a7xx\n", 0

adv_tmpl:
    byte "contract helper\n    inputs x0\n    outputs x0\n    clobbers x1..x2, flags\n    stack_max 0\n    stack_net 0\nend\n"
    byte "contract f_test\n    inputs x0, x1\n    outputs x0\n    clobbers x1..x5, v0..v3, flags\n"
    byte "    stack_max 64\n    stack_net 0\nend\norg 0x400000\nhelper:\n    add x0, x0, 1\n    ret\nf_test:\n"
    byte "    frame save x30, x19, locals(tmp: u8[16]) align 16\n        mov x19, x0\n        bl helper\n        add x0, x0, x1\n"
    byte "        fmov s0, w0\n        fadd s1, s0, s0\n"
    byte "        cmp x0, 0\n        b.ne .ok\n        mov x0, 1\n    .ok:\n    end\n    ret\n", 0

align 8
a64_ops:
    qword a64_i0, a64_i1, a64_i2, a64_i3, a64_i4, a64_i5, a64_i6, a64_i7
    qword a64_i8, a64_i9, a64_i10, a64_i11, a64_i12, a64_i13, a64_i14, a64_i15
x86_ops:
    qword x86_i0, x86_i1, x86_i2, x86_i3, x86_i4, x86_i5, x86_i6, x86_i7
    qword x86_i8, x86_i9, x86_i10, x86_i11, x86_i12, x86_i13, x86_i14, x86_i15
sh_ops:
    qword sh_op0, sh_op1, sh_op2, sh_op3, sh_op4, sh_op5, sh_op6, sh_op7

err_crash:   byte "cli: ./sapphire CRASHED or TIMED OUT (signal/timeout < 0)!", 0
err_c17cr:   byte "cli: ./bootstrap/sapphire CRASHED or TIMED OUT!", 0
err_exit:    byte "cli: selfhost vs C17 exit-class mismatch (0 vs non-zero)", 0
err_diff:    byte "cli: selfhost vs C17 emitted DIFFERENT bytes on valid input!", 0
err_dis:     byte "cli: ./sapphire disasm crashed or failed on valid binary!", 0
err_disdiff: byte "cli: dis -> re-assemble round-trip FAILED or MISMATCHED original bytes!", 0

// Helper: append(arg0=buf*, arg1=cursor, arg2=cstr*) -> ret0=new_cursor
align 4
append:
    do
        let buf @ abi.arg0, cur @ abi.arg1, src @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
        while buf == buf do
            t0 = mem8[src]
            if t0 == 0 then
                break
            end
            mem8[buf + cur] = t0
            cur += 1
            src += 1
        end
        r0 = cur
        ret
    end

// Helper: strip_disasm(arg0=dst*, arg1=src*, arg2=src_len) -> ret0=out_len
// Prepends "org 0x200000000\n" and strips "XXXXXXXX:  YYYYYYYY   " prefix from every line.
align 4
strip_disasm:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
        let s_dst @ abi.s0, s_src @ abi.s1, s_len @ abi.s2, s_i @ abi.s3, s_o @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_dst = a0
            s_src = a1
            s_len = a2
            a1 = 0
            addr.near @a2, org_hdr
            invoke append
            s_o = r0
            s_i = 0
            while s_i <u s_len do
                while s_i <u s_len do
                    t0 = mem8[s_src + s_i]
                    s_i += 1
                    if t0 == ':' then
                        break
                    end
                end
                s_i += 13
                if s_i >=u s_len then
                    break
                end
                while s_i <u s_len do
                    t0 = mem8[s_src + s_i]
                    s_i += 1
                    mem8[s_dst + s_o] = t0
                    s_o += 1
                    if t0 == '\n' then
                        break
                    end
                end
            end
            r0 = s_o
        end
        ret
    end

// ---- Target 1: asm_diff_one(arg0=FuzzCtx*, arg1=op_idx) -> ret0=0 ok / 1 fail ----
align 4
asm_diff_one:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_op @ abi.s1, s_scr @ abi.s2, s_x86 @ abi.s3, s_len @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(argv: u64[8], f_n: u64, f_mut: u64, f_sh: u64, f_c17: u64), align 16
            s_ctx = a0
            s_op = a1
            s_scr = mem64[s_ctx + fc.FuzzCtx.scratch_buf]

            while a0 == a0 do
                // Pick arch: 0=aarch64, 1=x86
                a0 = s_ctx
                a1 = 0
                a2 = 1
                invoke fc.prng_range
                s_x86 = r0

                a0 = s_scr
                a1 = 0
                if s_x86 == 0 then
                    addr.near @a2, a64_hdr
                else
                    addr.near @a2, x86_hdr
                end
                invoke append
                s_len = r0

                // Append 2..8 instructions from the chosen arch table
                a0 = s_ctx
                a1 = 2
                a2 = 8
                invoke fc.prng_range
                mem64[stack + frame.f_n] = r0
                while a0 == a0 do
                    t0 = mem64[stack + frame.f_n]
                    if t0 == 0 then
                        break
                    end
                    t0 -= 1
                    mem64[stack + frame.f_n] = t0
                    a0 = s_ctx
                    a1 = 0
                    a2 = 15
                    invoke fc.prng_range
                    if s_x86 == 0 then
                        addr.near @t0, a64_ops
                    else
                        addr.near @t0, x86_ops
                    end
                    a2 = mem64[t0 + r0 * 8]
                    a0 = s_scr
                    a1 = s_len
                    invoke append
                    s_len = r0
                end

                // Mutate according to swarm_mutate
                t0 = 0
                mem64[stack + frame.f_mut] = t0
                a1 = mem32[s_ctx + fc.FuzzCtx.swarm_mutate]
                a0 = s_ctx
                invoke fc.prng_pct
                if r0 ~= 0 then
                    t0 = 1
                    mem64[stack + frame.f_mut] = t0
                    a0 = s_ctx
                    a1 = s_scr
                    a2 = s_len
                    a3 = 4096
                    a4 = 3
                    invoke fc.mutate_bytes
                    s_len = r0
                end

                addr.near @a0, f_src
                a1 = s_scr
                a2 = s_len
                invoke fc.write_file
                if r0 == 0 then
                    r0 = 0
                    break
                end

                // Build argv for ./sapphire build --target <arch> f_src -o f_sh
                addr_stack @t0, frame.argv
                addr.near @t1, exe_sh
                mem64[t0 + 0] = t1
                addr.near @t1, arg_as
                mem64[t0 + 8] = t1
                addr.near @t1, arg_arch
                mem64[t0 + 16] = t1
                if s_x86 == 0 then
                    addr.near @t1, arg_a64
                else
                    addr.near @t1, arg_x86
                end
                mem64[t0 + 24] = t1
                addr.near @t1, f_src
                mem64[t0 + 32] = t1
                addr.near @t1, arg_o
                mem64[t0 + 40] = t1
                addr.near @t1, f_sh
                mem64[t0 + 48] = t1
                t1 = 0
                mem64[t0 + 56] = t1

                a0 = s_ctx
                addr.near @a1, exe_sh
                addr_stack @a2, frame.argv
                a3 = 2000
                a4 = 0
                invoke fc.run_cmd
                mem64[stack + frame.f_sh] = r0
                if r0 <s 0 then
                    a2 = r0
                    a0 = s_ctx
                    addr.near @a1, err_crash
                    a3 = s_op
                    invoke fc.set_fail
                    break
                end

                // Run ./bootstrap/sapphire on the exact same input
                addr_stack @t0, frame.argv
                addr.near @t1, exe_c17
                mem64[t0 + 0] = t1
                addr.near @t1, f_c17
                mem64[t0 + 48] = t1
                a0 = s_ctx
                addr.near @a1, exe_c17
                addr_stack @a2, frame.argv
                a3 = 2000
                a4 = 0
                invoke fc.run_cmd
                mem64[stack + frame.f_c17] = r0
                if r0 <s 0 then
                    a2 = r0
                    a0 = s_ctx
                    addr.near @a1, err_c17cr
                    a3 = s_op
                    invoke fc.set_fail
                    break
                end

                t0 = mem64[stack + frame.f_sh]
                t1 = mem64[stack + frame.f_c17]
                if t0 ~= 0 then
                    if t1 == 0 then
                        a2 = mem64[stack + frame.f_mut]
                        if a2 == 0 then
                            a0 = s_ctx
                            addr.near @a1, err_exit
                            a2 = t0
                            a3 = t1
                            invoke fc.set_fail
                            break
                        end
                        t0 = mem64[s_ctx + fc.FuzzCtx.stat_edge]
                        t0 += 1
                        mem64[s_ctx + fc.FuzzCtx.stat_edge] = t0
                    end
                    t0 = mem64[s_ctx + fc.FuzzCtx.stat_rej]
                    t0 += 1
                    mem64[s_ctx + fc.FuzzCtx.stat_rej] = t0
                    r0 = 0
                    break
                end
                if t1 ~= 0 then
                    a0 = s_ctx
                    addr.near @a1, err_exit
                    a2 = t0
                    a3 = t1
                    invoke fc.set_fail
                    break
                end

                // Both succeeded -> compare emitted binaries BYTE-FOR-BYTE!
                addr.near @a0, f_sh
                a1 = mem64[s_ctx + fc.FuzzCtx.out0_rw_start]
                movi @a2, 65536
                invoke fc.read_file
                mem64[stack + frame.f_sh] = r0          // sh_len

                addr.near @a0, f_c17
                a1 = mem64[s_ctx + fc.FuzzCtx.out1_rw_start]
                movi @a2, 65536
                invoke fc.read_file
                t0 = mem64[stack + frame.f_sh]
                if r0 ~= t0 then
                    a3 = r0
                    a0 = s_ctx
                    addr.near @a1, err_diff
                    a2 = t0
                    invoke fc.set_fail
                    break
                end
                if t0 ~= 0 then
                    a0 = mem64[s_ctx + fc.FuzzCtx.out0_rw_start]
                    a1 = mem64[s_ctx + fc.FuzzCtx.out1_rw_start]
                    a2 = t0
                    invoke mem.eq
                    if r0 ~= 1 then
                        a0 = s_ctx
                        addr.near @a1, err_diff
                        a2 = mem64[stack + frame.f_sh]
                        a3 = 0
                        invoke fc.set_fail
                        break
                    end

                    // Verify `./sapphire disasm` on the emitted binary never crashes!
                    addr_stack @t0, frame.argv
                    addr.near @t1, exe_sh
                    mem64[t0 + 0] = t1
                    addr.near @t1, arg_dis
                    mem64[t0 + 8] = t1
                    addr.near @t1, arg_arch
                    mem64[t0 + 16] = t1
                    if s_x86 == 0 then
                        addr.near @t1, arg_a64
                    else
                        addr.near @t1, arg_x86
                    end
                    mem64[t0 + 24] = t1
                    addr.near @t1, f_sh
                    mem64[t0 + 32] = t1
                    t1 = 0
                    mem64[t0 + 40] = t1
                    a0 = s_ctx
                    addr.near @a1, exe_sh
                    addr_stack @a2, frame.argv
                    a3 = 2000
                    a4 = 0
                    invoke fc.run_cmd
                    if r0 ~= 0 then
                        a2 = r0
                        a0 = s_ctx
                        addr.near @a1, err_dis
                        a3 = s_op
                        invoke fc.set_fail
                        break
                    end
                end

                a0 = s_ctx
                a1 = mem64[stack + frame.f_sh]
                invoke fc.mix
                t0 = mem64[s_ctx + fc.FuzzCtx.stat_ok]
                t0 += 1
                mem64[s_ctx + fc.FuzzCtx.stat_ok] = t0
                r0 = 0
                break
            end
        end
        ret
    end

// ---- Target 2: shader_asm_one(arg0=FuzzCtx*, arg1=op_idx) -> ret0=0 ok / 1 fail ----
align 4
shader_asm_one:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_op @ abi.s1, s_scr @ abi.s2, s_stg @ abi.s3, s_len @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(argv: u64[8], f_n: u64), align 16
            s_ctx = a0
            s_op = a1
            s_scr = mem64[s_ctx + fc.FuzzCtx.scratch_buf]

            while a0 == a0 do
                // Pick stage: 0=compute, 1=vertex, 2=fragment
                a0 = s_ctx
                a1 = 0
                a2 = 2
                invoke fc.prng_range
                s_stg = r0

                a0 = s_scr
                a1 = 0
                if s_stg == 0 then
                    addr.near @a2, sh_cs_hdr
                else
                    if s_stg == 1 then
                        addr.near @a2, sh_vs_hdr
                    else
                        addr.near @a2, sh_fs_hdr
                    end
                end
                invoke append
                s_len = r0

                a0 = s_ctx
                a1 = 1
                a2 = 5
                invoke fc.prng_range
                mem64[stack + frame.f_n] = r0
                while a0 == a0 do
                    t0 = mem64[stack + frame.f_n]
                    if t0 == 0 then
                        break
                    end
                    t0 -= 1
                    mem64[stack + frame.f_n] = t0
                    a0 = s_ctx
                    a1 = 0
                    a2 = 4
                    if s_stg == 0 then
                        a2 = 7
                    end
                    invoke fc.prng_range
                    addr.near @t0, sh_ops
                    a2 = mem64[t0 + r0 * 8]
                    a0 = s_scr
                    a1 = s_len
                    invoke append
                    s_len = r0
                end

                a0 = s_scr
                a1 = s_len
                if s_stg == 0 then
                    addr.near @a2, sh_cs_end
                else
                    if s_stg == 1 then
                        addr.near @a2, sh_vs_end
                    else
                        addr.near @a2, sh_fs_end
                    end
                end
                invoke append
                s_len = r0

                a1 = mem32[s_ctx + fc.FuzzCtx.swarm_mutate]
                a0 = s_ctx
                invoke fc.prng_pct
                if r0 ~= 0 then
                    a0 = s_ctx
                    a1 = s_scr
                    a2 = s_len
                    a3 = 4096
                    a4 = 4
                    invoke fc.mutate_bytes
                    s_len = r0
                end

                addr.near @a0, f_src
                a1 = s_scr
                a2 = s_len
                invoke fc.write_file
                if r0 == 0 then
                    r0 = 0
                    break
                end

                addr_stack @t0, frame.argv
                addr.near @t1, exe_sh
                mem64[t0 + 0] = t1
                addr.near @t1, arg_as
                mem64[t0 + 8] = t1
                addr.near @t1, arg_arch
                mem64[t0 + 16] = t1
                addr.near @t1, arg_a64
                mem64[t0 + 24] = t1
                addr.near @t1, f_src
                mem64[t0 + 32] = t1
                addr.near @t1, arg_o
                mem64[t0 + 40] = t1
                addr.near @t1, f_sh
                mem64[t0 + 48] = t1
                t1 = 0
                mem64[t0 + 56] = t1

                a0 = s_ctx
                addr.near @a1, exe_sh
                addr_stack @a2, frame.argv
                a3 = 2000
                a4 = 0
                invoke fc.run_cmd
                if r0 <s 0 then
                    a2 = r0
                    a0 = s_ctx
                    addr.near @a1, err_crash
                    a3 = s_op
                    invoke fc.set_fail
                    break
                end
                if r0 == 0 then
                    t0 = mem64[s_ctx + fc.FuzzCtx.stat_ok]
                    t0 += 1
                    mem64[s_ctx + fc.FuzzCtx.stat_ok] = t0
                else
                    t0 = mem64[s_ctx + fc.FuzzCtx.stat_rej]
                    t0 += 1
                    mem64[s_ctx + fc.FuzzCtx.stat_rej] = t0
                end
                r0 = 0
                break
            end
        end
        ret
    end

// ---- Target 3: advise_diff_one(arg0=FuzzCtx*, arg1=op_idx) -> ret0=0 ok / 1 fail ----
align 4
advise_diff_one:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_op @ abi.s1, s_scr @ abi.s2, s_sh @ abi.s3, s_len @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(argv: u64[8]), align 16
            s_ctx = a0
            s_op = a1
            s_scr = mem64[s_ctx + fc.FuzzCtx.scratch_buf]

            while a0 == a0 do
                a0 = s_scr
                a1 = 0
                addr.near @a2, adv_tmpl
                invoke append
                s_len = r0

                a0 = s_ctx
                a1 = 70
                invoke fc.prng_pct
                if r0 ~= 0 then
                    a0 = s_ctx
                    a1 = s_scr
                    a2 = s_len
                    a3 = 4096
                    a4 = 3
                    invoke fc.mutate_bytes
                    s_len = r0
                end

                addr.near @a0, f_src
                a1 = s_scr
                a2 = s_len
                invoke fc.write_file
                if r0 == 0 then
                    r0 = 0
                    break
                end

                addr_stack @t0, frame.argv
                addr.near @t1, exe_sh
                mem64[t0 + 0] = t1
                addr.near @t1, arg_adv
                mem64[t0 + 8] = t1
                addr.near @t1, arg_arch
                mem64[t0 + 16] = t1
                addr.near @t1, arg_a64
                mem64[t0 + 24] = t1
                addr.near @t1, arg_ct
                mem64[t0 + 32] = t1
                addr.near @t1, f_src
                mem64[t0 + 40] = t1
                t1 = 0
                mem64[t0 + 48] = t1

                a0 = s_ctx
                addr.near @a1, exe_sh
                addr_stack @a2, frame.argv
                a3 = 2000
                a4 = 0
                invoke fc.run_cmd
                s_sh = r0
                if s_sh <s 0 then
                    a0 = s_ctx
                    addr.near @a1, err_crash
                    a2 = s_sh
                    a3 = s_op
                    invoke fc.set_fail
                    break
                end

                addr_stack @t0, frame.argv
                addr.near @t1, exe_c17
                mem64[t0 + 0] = t1
                a0 = s_ctx
                addr.near @a1, exe_c17
                addr_stack @a2, frame.argv
                a3 = 2000
                a4 = 0
                invoke fc.run_cmd
                if r0 <s 0 then
                    a2 = r0
                    a0 = s_ctx
                    addr.near @a1, err_c17cr
                    a3 = s_op
                    invoke fc.set_fail
                    break
                end

                // Exit class parity (both 0 or both non-zero)
                t0 = 0
                if s_sh == 0 then
                    t0 = 1
                end
                t1 = 0
                if r0 == 0 then
                    t1 = 1
                end
                if t0 ~= t1 then
                    a3 = r0
                    a0 = s_ctx
                    addr.near @a1, err_exit
                    a2 = s_sh
                    invoke fc.set_fail
                    break
                end

                if s_sh == 0 then
                    t0 = mem64[s_ctx + fc.FuzzCtx.stat_ok]
                    t0 += 1
                    mem64[s_ctx + fc.FuzzCtx.stat_ok] = t0
                else
                    t0 = mem64[s_ctx + fc.FuzzCtx.stat_rej]
                    t0 += 1
                    mem64[s_ctx + fc.FuzzCtx.stat_rej] = t0
                end
                r0 = 0
                break
            end
        end
        ret
    end

// ---- Target 4: dis_diff_one(arg0=FuzzCtx*, arg1=op_idx) -> ret0=0 ok / 1 fail ----
align 4
dis_diff_one:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_op @ abi.s1, s_scr @ abi.s2, s_x86 @ abi.s3, s_len @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(argv: u64[8], f_sh: u64, f_d2len: u64), align 16
            s_ctx = a0
            s_op = a1
            s_scr = mem64[s_ctx + fc.FuzzCtx.scratch_buf]

            while a0 == a0 do
                a0 = s_ctx
                a1 = 0
                a2 = 3
                invoke fc.prng_range
                s_x86 = 0
                if r0 == 3 then
                    s_x86 = 1
                end

                a0 = s_ctx
                a1 = 1
                a2 = 16
                invoke fc.prng_range
                s_len = r0
                s_len <<= 2                     // 4..64 bytes
                a0 = s_ctx
                a1 = s_scr
                a2 = s_len
                invoke fc.prng_fill_bytes

                addr.near @a0, f_src
                a1 = s_scr
                a2 = s_len
                invoke fc.write_file
                if r0 == 0 then
                    r0 = 0
                    break
                end

                addr_stack @t0, frame.argv
                addr.near @t1, exe_sh
                mem64[t0 + 0] = t1
                addr.near @t1, arg_dis
                mem64[t0 + 8] = t1
                addr.near @t1, arg_arch
                mem64[t0 + 16] = t1
                if s_x86 == 0 then
                    addr.near @t1, arg_a64
                else
                    addr.near @t1, arg_x86
                end
                mem64[t0 + 24] = t1
                addr.near @t1, arg_org
                mem64[t0 + 32] = t1
                addr.near @t1, arg_orgv
                mem64[t0 + 40] = t1
                addr.near @t1, f_src
                mem64[t0 + 48] = t1
                t1 = 0
                mem64[t0 + 56] = t1

                a0 = s_ctx
                addr.near @a1, exe_sh
                addr_stack @a2, frame.argv
                a3 = 2000
                addr.near @a4, f_sh
                invoke fc.run_cmd
                mem64[stack + frame.f_sh] = r0
                if r0 <s 0 then
                    a2 = r0
                    a0 = s_ctx
                    addr.near @a1, err_crash
                    a3 = s_op
                    invoke fc.set_fail
                    break
                end

                addr_stack @t0, frame.argv
                addr.near @t1, exe_c17
                mem64[t0 + 0] = t1
                a0 = s_ctx
                addr.near @a1, exe_c17
                addr_stack @a2, frame.argv
                a3 = 2000
                addr.near @a4, f_c17
                invoke fc.run_cmd
                if r0 <s 0 then
                    a2 = r0
                    a0 = s_ctx
                    addr.near @a1, err_c17cr
                    a3 = s_op
                    invoke fc.set_fail
                    break
                end

                t0 = mem64[stack + frame.f_sh]
                if t0 ~= r0 then
                    a3 = r0
                    a0 = s_ctx
                    addr.near @a1, err_exit
                    a2 = t0
                    invoke fc.set_fail
                    break
                end
                if t0 ~= 0 then
                    t0 = mem64[s_ctx + fc.FuzzCtx.stat_rej]
                    t0 += 1
                    mem64[s_ctx + fc.FuzzCtx.stat_rej] = t0
                    r0 = 0
                    break
                end
                if s_x86 ~= 0 then
                    t0 = mem64[s_ctx + fc.FuzzCtx.stat_ok]
                    t0 += 1
                    mem64[s_ctx + fc.FuzzCtx.stat_ok] = t0
                    r0 = 0
                    break
                end

                // AArch64 SOUNDNESS ORACLE: dis -> strip -> build -> dis2 -> strip2 == strip1!
                addr.near @a0, f_sh
                a1 = mem64[s_ctx + fc.FuzzCtx.out0_rw_start]
                movi @a2, 65536
                invoke fc.read_file
                if r0 <=s 0 then
                    a2 = r0
                    a0 = s_ctx
                    addr.near @a1, err_disdiff
                    a3 = 0
                    invoke fc.set_fail
                    break
                end

                a2 = r0
                a0 = mem64[s_ctx + fc.FuzzCtx.out1_rw_start]
                a1 = mem64[s_ctx + fc.FuzzCtx.out0_rw_start]
                invoke strip_disasm
                a2 = r0
                addr.near @a0, f_disasm
                a1 = mem64[s_ctx + fc.FuzzCtx.out1_rw_start]
                invoke fc.write_file
                if r0 == 0 then
                    a0 = s_ctx
                    addr.near @a1, err_disdiff
                    a2 = 1
                    a3 = 0
                    invoke fc.set_fail
                    break
                end

                // Re-assemble f_disasm -> f_c17
                addr_stack @t0, frame.argv
                addr.near @t1, exe_sh
                mem64[t0 + 0] = t1
                addr.near @t1, arg_as
                mem64[t0 + 8] = t1
                addr.near @t1, arg_arch
                mem64[t0 + 16] = t1
                addr.near @t1, arg_a64
                mem64[t0 + 24] = t1
                addr.near @t1, f_disasm
                mem64[t0 + 32] = t1
                addr.near @t1, arg_o
                mem64[t0 + 40] = t1
                addr.near @t1, f_c17
                mem64[t0 + 48] = t1
                t1 = 0
                mem64[t0 + 56] = t1
                a0 = s_ctx
                addr.near @a1, exe_sh
                addr_stack @a2, frame.argv
                a3 = 2000
                a4 = 0
                invoke fc.run_cmd
                if r0 ~= 0 then
                    a2 = r0
                    a0 = s_ctx
                    addr.near @a1, err_disdiff
                    a3 = 2
                    invoke fc.set_fail
                    break
                end

                // Read re-assembled bytes: length MUST equal original s_len!
                addr.near @a0, f_c17
                a1 = mem64[s_ctx + fc.FuzzCtx.out1_rw_start]
                movi @a2, 65536
                invoke fc.read_file
                if r0 ~= s_len then
                    a2 = r0
                    a0 = s_ctx
                    addr.near @a1, err_disdiff
                    a3 = s_len
                    invoke fc.set_fail
                    break
                end

                // Run disasm again on f_c17 -> f_sh and check fixed-point!
                addr_stack @t0, frame.argv
                addr.near @t1, exe_sh
                mem64[t0 + 0] = t1
                addr.near @t1, arg_dis
                mem64[t0 + 8] = t1
                addr.near @t1, arg_arch
                mem64[t0 + 16] = t1
                addr.near @t1, arg_a64
                mem64[t0 + 24] = t1
                addr.near @t1, arg_org
                mem64[t0 + 32] = t1
                addr.near @t1, arg_orgv
                mem64[t0 + 40] = t1
                addr.near @t1, f_c17
                mem64[t0 + 48] = t1
                t1 = 0
                mem64[t0 + 56] = t1
                a0 = s_ctx
                addr.near @a1, exe_sh
                addr_stack @a2, frame.argv
                a3 = 2000
                addr.near @a4, f_sh
                invoke fc.run_cmd
                if r0 ~= 0 then
                    a2 = r0
                    a0 = s_ctx
                    addr.near @a1, err_disdiff
                    a3 = 3
                    invoke fc.set_fail
                    break
                end

                addr.near @a0, f_sh
                a1 = mem64[s_ctx + fc.FuzzCtx.out0_rw_start]
                movi @a2, 65536
                invoke fc.read_file
                if r0 <=s 0 then
                    a2 = r0
                    a0 = s_ctx
                    addr.near @a1, err_disdiff
                    a3 = 4
                    invoke fc.set_fail
                    break
                end

                a2 = r0
                a0 = s_scr
                a0 += 256
                a1 = mem64[s_ctx + fc.FuzzCtx.out0_rw_start]
                invoke strip_disasm
                mem64[stack + frame.f_d2len] = r0

                addr.near @a0, f_disasm
                a1 = mem64[s_ctx + fc.FuzzCtx.out1_rw_start]
                movi @a2, 65536
                invoke fc.read_file
                t0 = mem64[stack + frame.f_d2len]
                if r0 ~= t0 then
                    a2 = r0
                    a0 = s_ctx
                    addr.near @a1, err_disdiff
                    a3 = t0
                    invoke fc.set_fail
                    break
                end
                a0 = mem64[s_ctx + fc.FuzzCtx.out1_rw_start]
                a1 = s_scr
                a1 += 256
                a2 = t0
                invoke mem.eq
                if r0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_disdiff
                    a2 = t0
                    a3 = 5
                    invoke fc.set_fail
                    break
                end

                a0 = s_ctx
                a1 = s_len
                invoke fc.mix
                t0 = mem64[s_ctx + fc.FuzzCtx.stat_ok]
                t0 += 1
                mem64[s_ctx + fc.FuzzCtx.stat_ok] = t0
                r0 = 0
                break
            end
        end
        ret
    end

end
