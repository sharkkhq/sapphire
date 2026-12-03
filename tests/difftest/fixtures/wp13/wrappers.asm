// WP13 difftest wrappers for buffer/stateful ext.asm routines

// w_buf_app(dst, cap, s1, s2) -> bytes_written
w_buf_app:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0
        let dst @ abi.s0, endp @ abi.s1, str2 @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            dst = a0
            endp = a0
            endp += a1
            str2 = a3
            a1 = endp
            invoke ext.ext_buf_app
            a0 := r0
            a1 = endp
            a2 = str2
            invoke ext.ext_buf_app
            r0 -= dst
        end
        ret
    end

// w_fmt_phys_reg(dst, arch, rnum) -> strlen(result)
w_fmt_phys_reg:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0, r0 @ abi.ret0
        let dst @ abi.s0, res @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(buf: u64), align 16
            dst = a0
            mem64[state + kyogre.ST_ARCH] = a1
            a0 = a2
            addr_stack @a1, frame.buf
            invoke ext.ext_fmt_phys_reg
            res = r0
            a0 = dst
            a1 = dst
            a1 += 15
            a2 = res
            invoke ext.ext_buf_app
            r0 -= dst
        end
        ret
    end

// w_phys_reg_name(dst, arch, rnum, is_32) -> strlen(result)
w_phys_reg_name:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0
        let dst @ abi.s0, res @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            dst = a0
            mem64[state + kyogre.ST_ARCH] = a1
            a0 = a2
            a1 = a3
            invoke ext.ext_phys_reg_name
            res = r0
            a0 = dst
            a1 = dst
            a1 += 15
            a2 = res
            invoke ext.ext_buf_app
            r0 -= dst
        end
        ret
    end

// w_scopes_loops(out_u64x6) -> 0
// Exercises ext_push_scope, ext_pop_scope, ext_push_loop, ext_pop_loop and records state snapshots.
w_scopes_loops:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0, r0 @ abi.ret0
        let out @ abi.s0, ctx @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(ec: u8[144], marks: u64[8], loops: u64[16]), align 16
            out = a0
            addr_stack @ctx, frame.ec
            t0 = 0
            mem64[ctx + ext.EC_ALIAS_LEN] = t0
            mem64[ctx + ext.EC_MARK_LEN] = t0
            mem64[ctx + ext.EC_LOOP_LEN] = t0
            addr_stack @t0, frame.marks
            mem64[ctx + ext.EC_MARKS] = t0
            addr_stack @t0, frame.loops
            mem64[ctx + ext.EC_LOOPS] = t0

            t0 = 3
            mem64[ctx + ext.EC_ALIAS_LEN] = t0
            a0 = ctx
            invoke ext.ext_push_scope
            t0 = 7
            mem64[ctx + ext.EC_ALIAS_LEN] = t0
            a0 = ctx
            invoke ext.ext_push_scope
            t0 = 11
            mem64[ctx + ext.EC_ALIAS_LEN] = t0
            t0 = mem64[ctx + ext.EC_MARK_LEN]
            mem64[out] = t0
            a0 = ctx
            invoke ext.ext_pop_scope
            t0 = mem64[ctx + ext.EC_ALIAS_LEN]
            mem64[out + 8] = t0
            a0 = ctx
            invoke ext.ext_pop_scope
            t0 = mem64[ctx + ext.EC_ALIAS_LEN]
            mem64[out + 16] = t0
            // Extra pop on empty mark stack is a safe no-op
            a0 = ctx
            invoke ext.ext_pop_scope
            t0 = mem64[ctx + ext.EC_MARK_LEN]
            mem64[out + 24] = t0

            a0 = ctx
            a1 = 101
            a2 = 202
            invoke ext.ext_push_loop
            a0 = ctx
            a1 = 303
            a2 = 404
            invoke ext.ext_push_loop
            t0 = mem64[ctx + ext.EC_LOOP_LEN]
            mem64[out + 32] = t0
            a0 = ctx
            invoke ext.ext_pop_loop
            t0 = mem64[ctx + ext.EC_LOOP_LEN]
            mem64[out + 40] = t0
            r0 = 0
        end
        ret
    end
