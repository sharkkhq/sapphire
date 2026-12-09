// Contracted portable stub for a64_enc dependencies used by src/a64_dis.asm
// (decode_bitmask, a64_sys_tbl, a64_sysop_tbl)

contract decode_bitmask
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

align 4
// decode_bitmask(arg0=N, arg1=immr, arg2=imms, arg3=reg_bits) -> ret0=ok(1/0), ret1=val
// Portable implementation matching src/a64_enc.asm:decode_bitmask
decode_bitmask:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let tmp @ abi.arg4, tmp2 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let immr @ abi.s0, imms @ abi.s1, rbits @ abi.s2, esize @ abi.s3, elem @ abi.s4
        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            if a3 == 32 then
                if a0 ~= 0 then
                    r0 = 0
                    r1 = 0
                    goto .ret
                end
            end
            immr = a1
            imms = a2
            rbits = a3
            t0 = a0
            t0 &= 1
            t0 <<= 6
            t1 = imms
            t1 = ~t1
            t1 &= 0x3f
            t0 |= t1                    // combined = (N<<6) | (~imms & 0x3f)
            // Find highest set bit in combined[6:0]
            tmp = 6
            while tmp >=s 0 do
                if_arch aarch64
                    lsr @tmp2, @t0, @tmp
                elseif_arch x86
                    mov @a3, @tmp
                    mov @tmp2, @t0
                    shr @tmp2, cl
                end
                tmp2 &= 1
                if tmp2 ~= 0 then
                    goto .got_len
                end
                tmp -= 1
            end
            r0 = 0
            r1 = 0
            goto .ret
        .got_len:
            if tmp <s 1 then
                r0 = 0
                r1 = 0
                goto .ret
            end
            esize = 1
            if_arch aarch64
                lsl @esize, @esize, @tmp
            elseif_arch x86
                mov @a3, @tmp
                shl @esize, cl
            end
            if esize >s rbits then
                r0 = 0
                r1 = 0
                goto .ret
            end
            t0 = esize
            t0 -= 1                     // levels = esize - 1
            t1 = imms
            t1 &= t0                    // s
            if t1 == t0 then
                r0 = 0
                r1 = 0
                goto .ret
            end
            // welem = (1 << (s+1)) - 1 (note s+1 <= esize <= 64, and s < esize-1 so s+1 <= 63)
            t1 += 1
            elem = 1
            if_arch aarch64
                lsl @elem, @elem, @t1
            elseif_arch x86
                mov @a3, @t1
                shl @elem, cl
            end
            elem -= 1
            // Rotate right within esize bits by r = immr & levels
            tmp = immr
            tmp &= t0                   // r
            if tmp ~= 0 then
                // elem = ((elem >> r) | (elem << (esize - r))) & ((1<<esize)-1)
                tmp2 = esize
                tmp2 -= tmp             // esize - r
                if_arch aarch64
                    lsr @a0, @elem, @tmp
                    lsl @a1, @elem, @tmp2
                elseif_arch x86
                    mov @a3, @tmp
                    mov @a0, @elem
                    shr @a0, cl
                    mov @a3, @tmp2
                    mov @a1, @elem
                    shl @a1, cl
                end
                elem = a0
                elem |= a1
                if esize <s 64 then
                    a0 = 1
                    if_arch aarch64
                        lsl @a0, @a0, @esize
                    elseif_arch x86
                        mov @a3, @esize
                        shl @a0, cl
                    end
                    a0 -= 1
                    elem &= a0
                end
            end
            // Replicate esize-bit elem across rbits
            t0 = 0                      // res
            tmp = 0                     // sh
            while tmp <s rbits do
                if_arch aarch64
                    lsl @tmp2, @elem, @tmp
                elseif_arch x86
                    mov @a3, @tmp
                    mov @tmp2, @elem
                    shl @tmp2, cl
                end
                t0 |= tmp2
                tmp += esize
            end
            r1 = t0
            r0 = 1
        .ret:
        end
        ret
    end

align 8
sr_nzcv:   byte "nzcv", 0
sr_daif:   byte "daif", 0
sr_spsel:  byte "spsel", 0
sr_tpidr0: byte "tpidr_el0", 0
sr_fpcr:   byte "fpcr", 0
align 8
a64_sys_tbl:
    qword sr_nzcv - a64_sys_tbl,   0x5a10
    qword sr_daif - a64_sys_tbl,   0x5a11
    qword sr_spsel - a64_sys_tbl,  0x4210
    qword sr_fpcr - a64_sys_tbl,   0x5a20
    qword sr_tpidr0 - a64_sys_tbl, 0x5e82
    qword 0, 0

k_ic:       byte "ic", 0
k_dc:       byte "dc", 0
k_tlbi:     byte "tlbi", 0
so_iallu:   byte "iallu", 0
so_cvac:    byte "cvac", 0
so_vmalle1: byte "vmalle1", 0
align 8
a64_sysop_tbl:
    qword k_ic - a64_sysop_tbl,   so_iallu - a64_sysop_tbl,   0xd508751f, 0
    qword k_dc - a64_sysop_tbl,   so_cvac - a64_sysop_tbl,    0xd50b7a20, 1
    qword k_tlbi - a64_sysop_tbl, so_vmalle1 - a64_sysop_tbl, 0xd508871f, 0
    qword 0, 0, 0, 0
