// tests/kdb/fixtures/contracts/a64_contracts.asm — AArch64 live contract validation fixture (via RSP/qemu-aarch64)
// Without args: runs clean contracts (a64_clean, recursive a64_rec, tail call a64_tail_outer -> a64_tail_inner).
// With arg: 'g' = x19 GP clobber, 'f' = NZCV flags clobber, 'n' = stack_net mismatch, 'm' = stack_max exceeded.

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
    mov x0, 0
    bl linux.exit

.do_g:
    mov x0, 1
    bl a64_viol_gp
    mov x0, 0
    bl linux.exit

.do_f:
    // Set Z=0, N=0, C=0, V=0 then call a64_viol_flags with x0=0 so adds sets Z=1!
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

emit linux.text

align 4096
text_end:
rw_start:
