// std/crypto/random_darwin.asm — Layer 2: macOS ARM64 CSPRNG (XNU SYS_GETENTROPY = 500)
// Dependencies: Layer 0 (std/abi/darwin.asm)
// Emits 0 bytes on import. Zero hidden mutable globals.
// Matches std/crypto/random_linux.asm symbol surface (random_fill, random_u64).
// Automatically chunks requests > 256 bytes to honor XNU getentropy(2)'s 256-byte limit.

import "../abi/darwin.asm" as dar

if_abi darwin_a64

// hydro: function random_fill(dst: *u8, len: usize): isize
contract random_fill
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  x1, x2, x9, x16, flags
    stack_max 32
    stack_net 0
end

// hydro: function random_u64(): (u64, bool)
contract random_u64
    inputs    none
    outputs   abi.ret0, abi.ret1
    clobbers  x2, x9, x16, flags
    stack_max 64
    stack_net 0
end

region text, align=16

// random_fill(x0=dst, x1=len) -> x0=0 on success, -errno on failure
align 4
random_fill:
    frame save x19, x20, align 16
        mov x19, x0                     // cur dst
        mov x20, x1                     // rem bytes
    .rf_lp:
        cbz x20, .rf_ok
        mov x2, 256
        cmp x20, x2
        csel x1, x20, x2, lo            // chunk = min(rem, 256)
        mov x9, x1                      // save chunk size
        mov x0, x19
        mov x16, dar.SYS_GETENTROPY
        svc 0x80
        b.cs .rf_err
        add x19, x19, x9
        sub x20, x20, x9
        b .rf_lp
    .rf_ok:
        mov x0, 0
        b .rf_done
    .rf_err:
        neg x0, x0                      // normalize Darwin positive errno -> -errno
    .rf_done:
    end
    ret

// random_u64() -> (x0=val, x1=1) on success, (x0=0, x1=0) on failure
align 4
random_u64:
    frame save x29, x30, locals(buf: u64), align 16
        add x0, sp, frame.buf
        mov x1, 8
        bl random_fill
        cbnz x0, .ru_fail
        ldr x0, [sp, frame.buf]
        mov x1, 1
        b .ru_done
    .ru_fail:
        mov x0, 0
        mov x1, 0
    .ru_done:
    end
    ret

end

end
