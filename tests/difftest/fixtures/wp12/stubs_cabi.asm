// Minimal core_abi mock for WP12 difftest
PIN_NAME = 0

align 4
// abi_resolve_role(a0=role) -> (r0=kind, a1=rnum, a2=0, a3=0)
// Supports lr (x30 on a64, 4=no-op on x64), s0 (x19 / rbx=3), s5 (x24 / r15=15), fs0 (kind=2, 8)
abi_resolve_role:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0
        let s_nm @ abi.s0
        assert_distinct r0, a1, a2, a3
        frame save abi.lr, abi.s0, align 16
            s_nm = a0
            addr.near @a1, _ca_lr
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[state + kyogre.ST_ARCH]
                if t0 == kyogre.ARCH_AARCH64 then
                    r0 = 1
                    a1 = 30
                else
                    r0 = 4
                    a1 = 0
                end
                a2 = 0
                a3 = 0
                goto .arr_ret
            end
            a0 = s_nm
            addr.near @a1, _ca_s0
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[state + kyogre.ST_ARCH]
                if t0 == kyogre.ARCH_AARCH64 then
                    a1 = 19
                else
                    a1 = 3
                end
                r0 = 1
                a2 = 0
                a3 = 0
                goto .arr_ret
            end
            a0 = s_nm
            addr.near @a1, _ca_s5
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[state + kyogre.ST_ARCH]
                if t0 == kyogre.ARCH_AARCH64 then
                    a1 = 24
                else
                    a1 = 15
                end
                r0 = 1
                a2 = 0
                a3 = 0
                goto .arr_ret
            end
            a0 = s_nm
            addr.near @a1, _ca_fs0
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 2
                a1 = 8
                a2 = 0
                a3 = 0
                goto .arr_ret
            end
            r0 = 0
            a1 = 0
            a2 = 0
            a3 = 0
        .arr_ret:
        end
        ret
    end

// Mock pin: "state" pinned to r15 (15) on x86-64 (ST_ABI == 1), unmapped on a64 if ST_ABI==0
pin_find:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        frame save abi.lr, align 16
            addr.near @a1, _ca_state
            invoke sys.streq
            if r0 ~= 0 then
                addr.near @r0, _ca_pin_rec
            else
                r0 = 0
            end
        end
        ret
    end

pin_find_by_reg:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        if a0 == 1 then
            if a1 == 15 then
                addr.near @r0, _ca_pin_rec
                ret
            end
        end
        r0 = 0
        ret
    end

pin_active_reg:
    do portable
        let r0 @ abi.ret0, t0 @ abi.t0
        t0 = mem64[state + kyogre.ST_ABI]
        if t0 == 1 then
            r0 = 15
            ret
        end
        r0 = -1
        ret
    end

err_pin_reserved:
err_pin_reserved_for:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        frame save abi.lr, align 16
            addr.near @a2, _ca_m_pres
            invoke sys.diag_err
        end
        ret
    end

err_pin_unmapped:
err_pin_unmapped_for:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        frame save abi.lr, align 16
            addr.near @a2, _ca_m_punm
            invoke sys.diag_err
        end
        ret
    end

abi_resolve_role_for:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, s_saved @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_saved = mem64[state + kyogre.ST_ABI]
            mem64[state + kyogre.ST_ABI] = a0
            a0 = a1
            invoke abi_resolve_role
            mem64[state + kyogre.ST_ABI] = s_saved
        end
        ret
    end

_ca_lr:     byte "lr", 0
_ca_s0:     byte "s0", 0
_ca_s5:     byte "s5", 0
_ca_fs0:    byte "fs0", 0
_ca_state:  byte "state", 0
_ca_m_pres: byte "pin reserved", 0
_ca_m_punm: byte "pin unmapped", 0
align 8
_ca_pin_rec: qword _ca_state
