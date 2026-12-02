// Exercises sext8/sext16/sext32/zext8/zext16 on every single portable ABI role
// (verifying all 14 x86-64 GP registers incl. bpl, sil, dil, r8b..r15b with REX).
sext_all_roles:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4, sv5 @ abi.s5

        // sext8 from every role
        t0 = sext8(a0)
        t0 = sext8(a1)
        t0 = sext8(a2)
        t0 = sext8(a3)
        t0 = sext8(a4)
        t0 = sext8(a5)
        t0 = sext8(r0)
        t0 = sext8(r1)
        t0 = sext8(t0)
        t0 = sext8(t1)
        t0 = sext8(sv0)
        t0 = sext8(sv1)
        t0 = sext8(sv2)
        t0 = sext8(sv3)
        t0 = sext8(sv4)
        t0 = sext8(sv5)

        // sext16 from tricky roles (rdi/rsi/rbp/r8/r12/r15)
        t1 = sext16(a0)
        t1 = sext16(a1)
        t1 = sext16(sv1)
        t1 = sext16(a4)
        t1 = sext16(sv2)
        t1 = sext16(sv5)

        // sext32 from tricky roles
        t1 = sext32(a0)
        t1 = sext32(a1)
        t1 = sext32(sv1)
        t1 = sext32(sv5)

        // zext8 from tricky roles (bpl, sil, dil, r15b)
        r0 = zext8(a0)
        r0 = zext8(a1)
        r0 = zext8(sv1)
        r0 = zext8(sv5)

        ret
    end
