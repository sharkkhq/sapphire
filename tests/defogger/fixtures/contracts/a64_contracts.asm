// tests/defogger/fixtures/contracts/a64_contracts.asm — AArch64 live (RSP) + offline (KTR) contract validation fixture
// Without args: runs clean contracts (a64_clean, recursive a64_rec, tail call a64_tail_outer -> a64_tail_inner,
//   a64_v20_allowed with declared clobbers v20, a64_d8_saved proving AAPCS64 d8..d15 low-64-bit rule, a64_fpcr_saved).
// With arg:
//   'g' = x19 GP clobber, 'f' = NZCV flags clobber, 'n' = stack_net mismatch, 'm' = stack_max exceeded,
//   'v' = v8/d8 clobber, 'w' = undeclared v20 clobber, 'c' = FPCR change,
//   's' = SVE instruction in non-SVE (requires=asimd) tier region, 'p' = SVE p4 predicate clobber,
//   'u' = output-undefined (x1 never written, verified via offline KTR dataflow).

org 0x400000

import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux

contract a64_clean
    inputs    x0, x1
    outputs   x0
    clobbers  none
    stack_max 0
    stack_net 0
end

contract a64_rec
    inputs    x0
    outputs   x0
    clobbers  x1, flags
    stack_max 64
    stack_net 0
end

contract a64_tail_outer
    inputs    x0
    outputs   x0
    clobbers  none
    stack_max 0
    stack_net 0
end

contract a64_tail_inner
    inputs    x0
    outputs   x0
    clobbers  none
    stack_max 0
    stack_net 0
end

contract a64_v20_allowed
    inputs    x0
    outputs   x0
    clobbers  v20
    stack_max 0
    stack_net 0
end

contract a64_d8_saved
    inputs    x0
    outputs   x0
    clobbers  none
    stack_max 16
    stack_net 0
end

contract a64_fpcr_saved
    inputs    x0
    outputs   x0
    clobbers  x1, x2
    stack_max 0
    stack_net 0
end

contract a64_viol_gp
    inputs    x0
    outputs   x0
    clobbers  none
    stack_max 0
    stack_net 0
end

contract a64_viol_flags
    inputs    x0
    outputs   x0
    clobbers  none
    stack_max 0
    stack_net 0
end

contract a64_viol_snet
    inputs    x0
    outputs   x0
    clobbers  none
    stack_max 16
    stack_net 0
end

contract a64_viol_smax
    inputs    x0
    outputs   x0
    clobbers  none
    stack_max 16
    stack_net 0
end

contract a64_viol_v8
    inputs    x0
    outputs   x0
    clobbers  none
    stack_max 0
    stack_net 0
end

contract a64_viol_v20
    inputs    x0
    outputs   x0
    clobbers  none
    stack_max 0
    stack_net 0
end

contract a64_viol_fpcr
    inputs    x0
    outputs   x0
    clobbers  x1
    stack_max 0
    stack_net 0
end

contract a64_viol_fpsr
    inputs    x0
    outputs   x0
    clobbers  x1
    stack_max 0
    stack_net 0
end

contract a64_viol_sve_tier
    inputs    x0
    outputs   x0
    clobbers  none
    stack_max 0
    stack_net 0
end

contract a64_viol_sve_p4
    inputs    x0
    outputs   x0
    clobbers  none
    stack_max 0
    stack_net 0
end

contract a64_viol_sve_z20
    inputs    x0
    outputs   x0
    clobbers  v0
    stack_max 0
    stack_net 0
end

contract a64_viol_out_undef
    inputs    x0
    outputs   x0, x1
    clobbers  none
    stack_max 0
    stack_net 0
end

region a64_asimd_only, requires=asimd, align=4
a64_viol_sve_tier:
    add x0, x0, 1
    dword 0x04A0E3E0            // DELIBERATE VIOLATION: cntw x0 (FEAT_SVE) inside requires=asimd region!
    ret
end

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=8)

a64_clean:
    add x0, x0, x1
    ret

a64_rec:
    cmp x0, 0
    b.eq .r_base
    stp x29, x30, [sp, -16]!
    sub x0, x0, 1
    bl a64_rec
    add x0, x0, 1
    ldp x29, x30, [sp], 16
    ret
.r_base:
    mov x0, 0
    ret

a64_tail_outer:
    add x0, x0, 10
    b a64_tail_inner

a64_tail_inner:
    add x0, x0, 5
    ret

a64_v20_allowed:
    fmov d20, x0                // ALLOWED: v20 declared in clobbers!
    add x0, x0, 1
    ret

a64_d8_saved:
    str d8, [sp, -16]!          // AAPCS64 callee-save low 64 bits of v8 (d8)
    fmov d8, x0                 // clobber d8 locally (also zeroes v8[127:64])
    add x0, x0, 2
    ldr d8, [sp], 16            // restores d8[63:0], leaves v8[127:64] == 0 (legal per AAPCS64!)
    ret

a64_fpcr_saved:
    mrs x1, fpcr
    orr x2, x1, 0x00400000      // toggle RMode bit 22
    msr fpcr, x2
    msr fpcr, x1                // restore FPCR cleanly
    ret

a64_viol_gp:
    add x19, x19, 1             // DELIBERATE VIOLATION: x19 not in outputs/clobbers!
    ret

a64_viol_flags:
    adds x0, x0, 0              // DELIBERATE VIOLATION: modifies NZCV without clobbers flags!
    ret

a64_viol_snet:
    add sp, sp, 16              // DELIBERATE VIOLATION: stack_net mismatch (actual=16 vs expected=0)!
    ret

a64_viol_smax:
    sub sp, sp, 96              // DELIBERATE VIOLATION: writes 96B below sp (declared stack_max=16)!
    str x0, [sp]
    add sp, sp, 96
    ret

a64_viol_v8:
    fmov d8, x0                 // DELIBERATE VIOLATION: modifies callee-saved d8/v8 without declaring!
    ret

a64_viol_v20:
    fmov d20, x0                // DELIBERATE VIOLATION: modifies v20 without declaring in clobbers!
    ret

a64_viol_fpcr:
    mrs x1, fpcr
    orr x1, x1, 0x00400000      // DELIBERATE VIOLATION: changes FPCR RMode without restoring!
    msr fpcr, x1
    ret

a64_viol_fpsr:
    mrs x1, fpsr
    orr x1, x1, 1               // DELIBERATE VIOLATION: sets FPSR.IOC without clobbers flags!
    msr fpsr, x1
    ret

a64_viol_sve_p4:
    dword 0x2598E3E4            // DELIBERATE VIOLATION: ptrue p4.s, all (clobbers callee-saved SVE p4)!
    ret

a64_viol_sve_z20:
    dword 0x2518E120            // ptrue p0.b, vl16
    dword 0x2518E3E1            // ptrue p1.b, all
    dword 0x25014600            // not p0.b, p1/z, p0.b (active only on bytes [16..VL-1])
    dword 0x059040F4            // DELIBERATE VIOLATION: mov z20.s, p0/m, #7 (clobbers upper lanes z20[VL-1:128]!)
    dword 0x252C9000            // setffr (exercises DELTA_A64_FFR capture)
    ret

a64_viol_out_undef:
    add x0, x0, 1               // DELIBERATE VIOLATION: outputs declares x0, x1 but x1 is never written!
    ret

emit a64_asimd_only

_start:
    // Save argc/argv from initial sp
    ldr x10, [sp]               // argc
    mov x11, 0                  // mode char = 0 (clean)
    cmp x10, 2
    b.lo .run_clean
    ldr x12, [sp, 16]           // argv[1]
    ldrb w11, [x12]

.run_clean:
    // Clear NZCV cleanly before testing flags
    cmp x11, 0
    b.ne .dispatch_viol

    mov x0, 10
    mov x1, 20
    bl a64_clean

    mov x0, 3
    bl a64_rec

    mov x0, 7
    bl a64_tail_outer

    mov x0, 0x1234
    bl a64_v20_allowed

    // Pre-populate v8 with non-zero low 64 bits AND non-zero high 64 bits to verify d8 low-64 rule
    movz x2, 0x5678
    fmov d8, x2
    movz x3, 0x9ABC
    ins v8.d[1], x3
    mov x0, 42
    bl a64_d8_saved

    mov x0, 1
    bl a64_fpcr_saved

    mov x0, 0
    bl linux.exit

.dispatch_viol:
    cmp x11, 'g'
    b.eq .do_g
    cmp x11, 'f'
    b.eq .do_f
    cmp x11, 'n'
    b.eq .do_n
    cmp x11, 'm'
    b.eq .do_m
    cmp x11, 'v'
    b.eq .do_v
    cmp x11, 'w'
    b.eq .do_w
    cmp x11, 'c'
    b.eq .do_c
    cmp x11, 'r'
    b.eq .do_r
    cmp x11, 's'
    b.eq .do_s
    cmp x11, 'p'
    b.eq .do_p
    cmp x11, 'z'
    b.eq .do_z
    cmp x11, 'u'
    b.eq .do_u
    mov x0, 0
    bl linux.exit

.do_g:
    mov x0, 1
    bl a64_viol_gp
    mov x0, 0
    bl linux.exit

.do_f:
    mov x0, 1
    subs xzr, x0, 0             // clears Z, sets C=1
    mov x0, 0
    bl a64_viol_flags
    mov x0, 0
    bl linux.exit

.do_n:
    sub sp, sp, 16
    mov x0, 1
    bl a64_viol_snet
    mov x0, 0
    bl linux.exit

.do_m:
    mov x0, 1
    bl a64_viol_smax
    mov x0, 0
    bl linux.exit

.do_v:
    movz x0, 0xBEEF
    bl a64_viol_v8
    mov x0, 0
    bl linux.exit

.do_w:
    movz x0, 0xCAFE
    bl a64_viol_v20
    mov x0, 0
    bl linux.exit

.do_c:
    mov x0, 1
    bl a64_viol_fpcr
    mov x0, 0
    bl linux.exit

.do_r:
    mov x0, 1
    bl a64_viol_fpsr
    mov x0, 0
    bl linux.exit

.do_s:
    mov x0, 1
    bl a64_viol_sve_tier
    mov x0, 0
    bl linux.exit

.do_p:
    mov x0, 1
    bl a64_viol_sve_p4
    mov x0, 0
    bl linux.exit

.do_z:
    mov x0, 1
    bl a64_viol_sve_z20
    mov x0, 0
    bl linux.exit

.do_u:
    mov x0, 1
    bl a64_viol_out_undef
    mov x0, 0
    bl linux.exit

emit linux.text

align 4096
text_end:
rw_start:
