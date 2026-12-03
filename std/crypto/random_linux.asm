// std/crypto/random_linux.asm — Layer 2: Dual-Arch Linux CSPRNG (SYS_GETRANDOM)
// Dependencies: Layer 0 (std/abi/linux.asm)
// Emits 0 bytes on import. Zero hidden mutable globals.
// Supports both AArch64 (--target aapcs64) and x86-64 (--target sysv_x64).

import "../abi/linux.asm" as linux

if_arch x86
    bits 64
end

// hydro: function random_fill(dst: *u8, len: usize): isize
contract random_fill
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.syscall_clobbers, flags
    stack_max 32
    stack_net 0
end

// hydro: function random_u64(): (u64, bool)
contract random_u64
    inputs    none
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.syscall_clobbers, flags
    stack_max 64
    stack_net 0
end

region text, align=16

// random_fill(arg0=dst, arg1=len) -> ret0=0 on success, -errno (or -EIO) on failure
align 4
random_fill:
    do
        let dst @ abi.arg0, len @ abi.arg1
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, tmp @ abi.t0
        let buf @ abi.s0, rem @ abi.s1
        frame save abi.s0, abi.s1, align 16
            buf = dst
            rem = len
            rv = 0
            while rem ~= 0 do
                a0 = buf
                a1 = rem
                a2 = 0
                if_arch aarch64
                    mov x8, linux.SYS_GETRANDOM
                    svc 0
                elseif_arch x86
                    mov eax, linux.SYS_GETRANDOM
                    syscall
                end
                if rv >s 0 then
                    buf += rv
                    rem -= rv
                else
                    if rv == 0 then
                        rv = -linux.EIO
                        break
                    end
                    tmp = -linux.EINTR
                    if rv ~= tmp then
                        break
                    end
                end
            end
            if rem == 0 then
                rv = 0
            end
        end
        ret
    end

// random_u64() -> (ret0=val, ret1=1) on success, (ret0=0, ret1=0) on failure
align 4
random_u64:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r0 @ abi.ret0, r1 @ abi.ret1
        frame save abi.lr, locals(buf: u64), align 16
            addr_stack @a0, frame.buf
            a1 = 8
            invoke random_fill
            if r0 == 0 then
                r0 = mem64[stack + frame.buf]
                r1 = 1
            else
                r0 = 0
                r1 = 0
            end
        end
        ret
    end

end
