// x86 / x86-64 (16-, 32-, 64-bit) Disassembler
// Portable assembly (aapcs64 + sysv_x64).

// Decoder state (48 bytes on stack)
DC_CODE  = 0
DC_LEN   = 8
DC_POS   = 16
DC_PC    = 24
DC_BITS  = 32
DC_PFX   = 40                   // bit0=lock, bits1..2=rep, bit3=66, bit4=67, bit5=has_rex, bits8..15=rex, bits16..23=seg+1
DC_SIZE  = 48

// ============================================================================
// Portable Contracts (all self-contained routines; disasm_one/disasm_buffer
// deferred to WP17 until x86_simd.disasm_simd_op is contracted)
// ============================================================================

contract gp_name
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg3, flags
    stack_max 0
    stack_net 0
end
contract dec_u8
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 0
    stack_net 0
end
contract dec_u16
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 0
    stack_net 0
end
contract dec_u32
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 0
    stack_net 0
end
contract dec_u64
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 0
    stack_net 0
end
contract dec_osize
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end
contract dec_asize
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end
contract out_disp_s
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, flags
    stack_max 112
    stack_net 0
end
contract decode_modrm_str
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 304
    stack_net 0
end
contract fmt_pfx
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, flags
    stack_max 96
    stack_net 0
end
contract dec_imm_n
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 0
    stack_net 0
end
contract emit_moffs_mem
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end
contract disasm_evex
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 464
    stack_net 0
end
contract disasm_1byte_lo
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 480
    stack_net 0
end
contract disasm_1byte_hi
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 544
    stack_net 0
end

align 4
// gp_name(sz_bytes, idx, has_rex) -> cstr
gp_name:
    do portable
        let sz @ abi.arg0, idx @ abi.arg1, has_rex @ abi.arg2, tbl @ abi.arg3
        let res @ abi.ret0
        idx &= 15
        if sz == 1 then
            if has_rex ~= 0 then
                addr.near @tbl, t_gp8_r
                res = mem64[tbl + idx * 8]
                ret
            end
            idx &= 7
            addr.near @tbl, t_gp8_nr
            res = mem64[tbl + idx * 8]
            ret
        end
        if sz == 2 then
            addr.near @tbl, t_gp16
            res = mem64[tbl + idx * 8]
            ret
        end
        if sz == 4 then
            addr.near @tbl, t_gp32
            res = mem64[tbl + idx * 8]
            ret
        end
        addr.near @tbl, t_gp64
        res = mem64[tbl + idx * 8]
        ret
    end

// dec_u8(Dec*) -> (byte, ok)
dec_u8:
    do portable
        let dc @ abi.arg0, pos @ abi.arg3, len @ abi.arg4, code @ abi.arg5
        let val @ abi.ret0, ok @ abi.ret1
        assert_distinct val, ok
        assert_distinct pos, ok
        assert_distinct code, ok
        pos = mem64[dc + DC_POS]
        len = mem64[dc + DC_LEN]
        if pos >=s len then
            val = 0
            ok = 0
            ret
        end
        code = mem64[dc + DC_CODE]
        len = pos
        len += 1
        mem64[dc + DC_POS] = len
        val = mem8[code + pos]
        ok = 1
        ret
    end

// dec_u16(Dec*) -> (u16, ok)
dec_u16:
    do portable
        let dc @ abi.arg0, pos @ abi.arg3, endp @ abi.arg4, code @ abi.arg5
        let val @ abi.ret0, ok @ abi.ret1
        assert_distinct val, ok
        assert_distinct pos, ok
        assert_distinct code, ok
        pos = mem64[dc + DC_POS]
        endp = pos
        endp += 2
        code = mem64[dc + DC_LEN]
        if endp >s code then
            val = 0
            ok = 0
            ret
        end
        code = mem64[dc + DC_CODE]
        mem64[dc + DC_POS] = endp
        val = mem16[code + pos]
        ok = 1
        ret
    end

// dec_u32(Dec*) -> (u32, ok)
dec_u32:
    do portable
        let dc @ abi.arg0, pos @ abi.arg3, endp @ abi.arg4, code @ abi.arg5
        let val @ abi.ret0, ok @ abi.ret1
        assert_distinct val, ok
        assert_distinct pos, ok
        assert_distinct code, ok
        pos = mem64[dc + DC_POS]
        endp = pos
        endp += 4
        code = mem64[dc + DC_LEN]
        if endp >s code then
            val = 0
            ok = 0
            ret
        end
        code = mem64[dc + DC_CODE]
        mem64[dc + DC_POS] = endp
        val = mem32[code + pos]
        ok = 1
        ret
    end

// dec_u64(Dec*) -> (u64, ok)
dec_u64:
    do portable
        let dc @ abi.arg0, pos @ abi.arg3, endp @ abi.arg4, code @ abi.arg5
        let val @ abi.ret0, ok @ abi.ret1
        assert_distinct val, ok
        assert_distinct pos, ok
        assert_distinct code, ok
        pos = mem64[dc + DC_POS]
        endp = pos
        endp += 8
        code = mem64[dc + DC_LEN]
        if endp >s code then
            val = 0
            ok = 0
            ret
        end
        code = mem64[dc + DC_CODE]
        mem64[dc + DC_POS] = endp
        val = mem64[code + pos]
        ok = 1
        ret
    end

// dec_osize(Dec*, default64) -> bytes (2, 4, 8)
dec_osize:
    do portable
        let dc @ abi.arg0, def64 @ abi.arg1, mbits @ abi.arg2, pfx @ abi.arg3, tmp @ abi.arg4
        let res @ abi.ret0
        mbits = mem64[dc + DC_BITS]
        pfx = mem64[dc + DC_PFX]
        if mbits == 64 then
            tmp = pfx
            tmp &= 0x800                // REX.W (bit 11)
            if tmp ~= 0 then
                res = 8
                ret
            end
            pfx &= 8                    // 0x66 prefix
            if pfx ~= 0 then
                res = 2
                ret
            end
            res = 4
            if def64 ~= 0 then
                res = 8
            end
            ret
        end
        if mbits == 32 then
            res = 4
            pfx &= 8
            if pfx ~= 0 then
                res = 2
            end
            ret
        end
        res = 2
        pfx &= 8
        if pfx ~= 0 then
            res = 4
        end
        ret
    end

// dec_asize(Dec*) -> 16|32|64
dec_asize:
    do portable
        let dc @ abi.arg0, mbits @ abi.arg2, pfx @ abi.arg3
        let res @ abi.ret0
        mbits = mem64[dc + DC_BITS]
        pfx = mem64[dc + DC_PFX]
        pfx &= 16                       // 0x67 prefix
        if pfx == 0 then
            res = mbits
            ret
        end
        if mbits == 32 then
            res = 16
            ret
        end
        res = 32
        ret
    end

// out_disp_s(signed_disp) -> appends " + 0xN" or " - 0xN" if non-zero
out_disp_s:
    do portable
        let a0 @ abi.arg0, s_d @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_d = a0
            if s_d ~= 0 then
                if s_d <s 0 then
                    addr.near @a0, t_s_minus
                    invoke sys.out_cstr
                    a0 = s_d
                    a0 = -a0
                    invoke sys.out_hex
                else
                    addr.near @a0, t_s_plus
                    invoke sys.out_cstr
                    a0 = s_d
                    invoke sys.out_hex
                end
            end
        end
        ret
    end

// decode_modrm_str(Dec*, rm_sz, show_sz, trail_imm) -> (ok, reg_idx, cstr_ptr) in (ret0, arg1, arg2)
decode_modrm_str:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_dc @ abi.s0, s_rmsz @ abi.s1, s_show @ abi.s2, s_trail @ abi.s3, s_tmp @ abi.s4
        assert_distinct r0, a1
        assert_distinct r0, a2
        assert_distinct a1, a2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_obuf: u64, f_olen: u64, f_ocap: u64, f_reg: u64, f_mod: u64, f_rm: u64, f_asz: u64, f_scale: u64, f_idx: u64, f_hbase: u64, f_nplus: u64, f_disp: u64), align 16
            s_dc = a0
            s_rmsz = a1
            s_show = a2
            s_trail = a3

            // Save ST_OUT_BUF / ST_OUT_LEN / ST_OUT_CAP, redirect to ST_TMP_BUF
            t0 = mem64[state + kyogre.ST_OUT_BUF]
            mem64[stack + frame.f_obuf] = t0
            t0 = mem64[state + kyogre.ST_OUT_LEN]
            mem64[stack + frame.f_olen] = t0
            t0 = mem64[state + kyogre.ST_OUT_CAP]
            mem64[stack + frame.f_ocap] = t0
            t0 = mem64[state + kyogre.ST_TMP_BUF]
            mem64[state + kyogre.ST_OUT_BUF] = t0
            t0 = 0
            mem64[state + kyogre.ST_OUT_LEN] = t0
            t0 = 2048
            mem64[state + kyogre.ST_OUT_CAP] = t0

            a0 = s_dc
            invoke dec_u8
            if r1 == 0 then
                goto .fail
            end
            s_tmp = r0                  // modrm
            t0 = s_tmp
            t0 >>= 6
            t0 &= 3                     // mod
            mem64[stack + frame.f_mod] = t0
            t1 = s_tmp
            t1 >>= 3
            t1 &= 7                     // reg
            a4 = s_tmp
            a4 &= 7                     // rm
            a5 = mem64[s_dc + DC_PFX]
            a3 = a5
            a3 >>= 8                    // rex
            a0 = a3
            a0 &= 4
            if a0 ~= 0 then
                t1 |= 8
            end
            mem64[stack + frame.f_reg] = t1
            a0 = a3
            a0 &= 1
            if a0 ~= 0 then
                a4 |= 8
            end
            mem64[stack + frame.f_rm] = a4

            if t0 ~= 3 then
                goto .is_mem
            end

            // Register operand (mod == 3)
            t1 = s_show
            t1 &= 4
            if t1 ~= 0 then
                // MMX reg mm0..mm7 (ignore REX.B)
                a4 &= 7
                mem64[stack + frame.f_rm] = a4
                addr.near @a0, t_s_mm
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_rm]
                invoke sys.out_dec
                goto .ok
            end
            t1 = s_show
            t1 &= 2
            if t1 ~= 0 then
                a0 = 'x'
                if s_rmsz == 32 then
                    a0 = 'y'
                end
                invoke sys.out_push_byte
                addr.near @a0, t_s_mm
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_rm]
                invoke sys.out_dec
                goto .ok
            end
            // GP register
            a0 = s_rmsz
            a1 = a4
            a2 = a5
            a2 >>= 5
            a2 &= 1                     // has_rex
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            goto .ok

        .is_mem:
            t1 = s_show
            t1 &= 1
            if t1 ~= 0 then
                if s_rmsz == 1 then
                    addr.near @a0, t_sz_b
                elseif s_rmsz == 2 then
                    addr.near @a0, t_sz_w
                elseif s_rmsz == 4 then
                    addr.near @a0, t_sz_d
                elseif s_rmsz == 16 then
                    addr.near @a0, t_sz_o
                elseif s_rmsz == 32 then
                    addr.near @a0, t_sz_y
                elseif s_rmsz == 10 then
                    addr.near @a0, t_sz_t
                else
                    addr.near @a0, t_sz_q
                end
                invoke sys.out_cstr
            end

            a0 = '['
            invoke sys.out_push_byte
            t0 = mem64[s_dc + DC_PFX]
            t0 >>= 16
            t0 &= 255
            if t0 ~= 0 then
                t0 -= 1
                addr.near @t1, t_sreg_names
                a0 = mem64[t1 + t0 * 8]
                invoke sys.out_cstr
                a0 = ':'
                invoke sys.out_push_byte
            end

            a0 = s_dc
            invoke dec_asize
            mem64[stack + frame.f_asz] = r0
            t0 = mem64[stack + frame.f_mod]
            t1 = mem64[stack + frame.f_rm]

            if r0 == 16 then
                // 16-bit mem
                t1 &= 7
                if t0 == 0 then
                    if t1 == 6 then
                        a0 = s_dc
                        invoke dec_u16
                        if r1 == 0 then
                            goto .fail
                        end
                        if_abi sysv_x64
                            mov @a0, @r0
                        end
                        invoke sys.out_hex
                        goto .m_close
                    end
                end
                addr.near @a4, t_rm16_names
                a0 = mem64[a4 + t1 * 8]
                invoke sys.out_cstr
                t0 = mem64[stack + frame.f_mod]
                if t0 == 1 then
                    goto .m_disp8
                end
                if t0 == 2 then
                    a0 = s_dc
                    invoke dec_u16
                    if r1 == 0 then
                        goto .fail
                    end
                    a0 = sext16(r0)
                    invoke out_disp_s
                end
                goto .m_close
            end

            // 32-bit or 64-bit mem
            a4 = t1
            a4 &= 7                     // rm low3
            if t0 == 0 then
                if a4 == 5 then
                    // mod=0, rm=5: RIP-rel in 64-bit, disp32 in 32-bit
                    a0 = s_dc
                    invoke dec_u32
                    if r1 == 0 then
                        goto .fail
                    end
                    t0 = sext32(r0)
                    mem64[stack + frame.f_disp] = t0
                    t1 = mem64[s_dc + DC_BITS]
                    if t1 == 64 then
                        addr.near @a0, t_s_rel_sp
                        invoke sys.out_cstr
                        a0 = mem64[s_dc + DC_PC]
                        t0 = mem64[s_dc + DC_POS]
                        a0 += t0
                        a0 += s_trail
                        t0 = mem64[stack + frame.f_disp]
                        a0 += t0
                        invoke sys.out_hex
                    else
                        a0:32 = t0:32
                        invoke sys.out_hex
                    end
                    goto .m_close
                end
            end

            if a4 == 4 then
                goto .m_sib
            end

            // Direct base register
            a0 = mem64[stack + frame.f_asz]
            a0 >>= 3                    // 4 or 8
            a1 = t1
            a2 = 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            t0 = mem64[stack + frame.f_mod]
            if t0 == 1 then
                goto .m_disp8
            end
            if t0 == 2 then
                goto .m_disp32
            end
            goto .m_close

        .m_sib:
            a0 = s_dc
            invoke dec_u8
            if r1 == 0 then
                goto .fail
            end
            s_tmp = r0                  // sib
            t0 = mem64[s_dc + DC_PFX]
            t0 >>= 8                    // rex
            a3 = s_tmp
            a3 >>= 6
            a3 &= 3                     // ss
            a4 = 1
            if a3 == 1 then
                a4 = 2
            elseif a3 == 2 then
                a4 = 4
            elseif a3 == 3 then
                a4 = 8
            end
            mem64[stack + frame.f_scale] = a4

            a4 = s_tmp
            a4 >>= 3
            a4 &= 7                     // idx
            t1 = t0
            t1 &= 2
            if t1 ~= 0 then
                a4 |= 8
            end
            mem64[stack + frame.f_idx] = a4

            a5 = s_tmp
            a5 &= 7                     // base
            t1 = t0
            t1 &= 1
            if t1 ~= 0 then
                a5 |= 8
            end
            s_tmp = a5                  // base

            // has_base = !(mod==0 && (base&7)==5)
            t0 = 1
            t1 = mem64[stack + frame.f_mod]
            if t1 == 0 then
                a4 = s_tmp
                a4 &= 7
                if a4 == 5 then
                    t0 = 0
                end
            end
            mem64[stack + frame.f_hbase] = t0
            t1 = 0
            mem64[stack + frame.f_nplus] = t1

            if t0 ~= 0 then
                a0 = mem64[stack + frame.f_asz]
                a0 >>= 3
                a1 = s_tmp
                a2 = 1
                invoke gp_name
                if_abi sysv_x64
                    mov @a0, @r0
                end
                invoke sys.out_cstr
                t1 = 1
                mem64[stack + frame.f_nplus] = t1
            end

            t0 = mem64[stack + frame.f_idx]
            if t0 ~= 4 then             // index==4 means none
                t1 = mem64[stack + frame.f_nplus]
                if t1 ~= 0 then
                    addr.near @a0, t_s_plus
                    invoke sys.out_cstr
                end
                a0 = mem64[stack + frame.f_asz]
                a0 >>= 3
                a1 = mem64[stack + frame.f_idx]
                a2 = 1
                invoke gp_name
                if_abi sysv_x64
                    mov @a0, @r0
                end
                invoke sys.out_cstr
                t0 = mem64[stack + frame.f_scale]
                if t0 >s 1 then
                    a0 = '*'
                    invoke sys.out_push_byte
                    a0 = mem64[stack + frame.f_scale]
                    invoke sys.out_dec
                end
                t1 = 1
                mem64[stack + frame.f_nplus] = t1
            end

            t0 = mem64[stack + frame.f_hbase]
            if t0 == 0 then
                a0 = s_dc
                invoke dec_u32
                if r1 == 0 then
                    goto .fail
                end
                t1 = mem64[stack + frame.f_nplus]
                if t1 ~= 0 then
                    a0 = sext32(r0)
                    invoke out_disp_s
                else
                    if_abi sysv_x64
                        mov @a0, @r0
                    end
                    invoke sys.out_hex
                end
                goto .m_close
            end
            t0 = mem64[stack + frame.f_mod]
            if t0 == 1 then
                goto .m_disp8
            end
            if t0 == 2 then
                goto .m_disp32
            end
            goto .m_close

        .m_disp8:
            a0 = s_dc
            invoke dec_u8
            if r1 == 0 then
                goto .fail
            end
            a0 = sext8(r0)
            t0 = mem64[s_dc + DC_PFX]
            t0 &= 0x2000000             // bit 25: EVEX 512-bit disp8*64
            if t0 ~= 0 then
                a0 <<= 6
            end
            invoke out_disp_s
            goto .m_close

        .m_disp32:
            a0 = s_dc
            invoke dec_u32
            if r1 == 0 then
                goto .fail
            end
            a0 = sext32(r0)
            invoke out_disp_s

        .m_close:
            a0 = ']'
            invoke sys.out_push_byte
        .ok:
            a0 = 0
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.f_obuf]
            mem64[state + kyogre.ST_OUT_BUF] = t0
            t0 = mem64[stack + frame.f_olen]
            mem64[state + kyogre.ST_OUT_LEN] = t0
            t0 = mem64[stack + frame.f_ocap]
            mem64[state + kyogre.ST_OUT_CAP] = t0
            r0 = 1
            a1 = mem64[stack + frame.f_reg]
            a2 = mem64[state + kyogre.ST_TMP_BUF]
            goto .ret

        .fail:
            t0 = mem64[stack + frame.f_obuf]
            mem64[state + kyogre.ST_OUT_BUF] = t0
            t0 = mem64[stack + frame.f_olen]
            mem64[state + kyogre.ST_OUT_LEN] = t0
            t0 = mem64[stack + frame.f_ocap]
            mem64[state + kyogre.ST_OUT_CAP] = t0
            r0 = 0
            a1 = 0
            a2 = 0
        .ret:
        end
        ret
    end

// fmt_pfx(pfx) -> emits lock/rep/repne prefix strings
fmt_pfx:
    do portable
        let a0 @ abi.arg0, t0 @ abi.t0, s_p @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_p = a0
            t0 = s_p
            t0 &= 1
            if t0 ~= 0 then
                addr.near @a0, t_s_lock_sp
                invoke sys.out_cstr
            end
            t0 = s_p
            t0 >>= 1
            t0 &= 3
            if t0 == 1 then
                addr.near @a0, t_s_rep_sp
                invoke sys.out_cstr
            elseif t0 == 2 then
                addr.near @a0, t_s_repne_sp
                invoke sys.out_cstr
            end
        end
        ret
    end

// dec_imm_n(Dec*, bytes [1,2,4,8]) -> (u64, ok)
dec_imm_n:
    do portable
        let sz @ abi.arg1
        if sz == 1 then
            tail_invoke dec_u8
        end
        if sz == 2 then
            tail_invoke dec_u16
        end
        if sz == 4 then
            tail_invoke dec_u32
        end
        tail_invoke dec_u64
    end

// emit_moffs_mem(pfx, addr) -> emits [seg:0xADDR]
emit_moffs_mem:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
        let s_p @ abi.s0, s_addr @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_p = a0
            s_addr = a1
            a0 = '['
            invoke sys.out_push_byte
            t0 = s_p
            t0 >>= 16
            t0 &= 255
            if t0 ~= 0 then
                t0 -= 1
                addr.near @t1, t_sreg_names
                a0 = mem64[t1 + t0 * 8]
                invoke sys.out_cstr
                a0 = ':'
                invoke sys.out_push_byte
            end
            a0 = s_addr
            invoke sys.out_hex
            a0 = ']'
            invoke sys.out_push_byte
        end
        ret
    end

disasm_evex:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_dc @ abi.s0, s_op @ abi.s1, s_osz @ abi.s2, s_pfx @ abi.s3, s_v26 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_v23: u64, f_v25: u64, f_v27: u64, f_x6: u64, f_x7: u64, f_x8: u64, f_x9: u64, f_x10: u64, f_x11: u64, f_x12: u64, f_stk0: u64, f_stk1: u64), align 16
            s_dc = a0
            s_v26 = a1
            mem64[stack + frame.f_v27] = a2
            s_pfx = mem64[s_dc + DC_PFX]
            a0 = s_dc
            invoke dec_u8
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_op = a0
            t0 = mem64[stack + frame.f_v27]
            a4 = t0
            a4 &= 3
            t0 = mem64[stack + frame.f_v27]
            a5 = t0
            a5 >>= 7
            a5 &= 1
            s_osz = 0
            if s_op == 111 then
                goto .ev_dq
            end
            if s_op ~= 127 then
                goto .ev_fp
            end
            s_osz = 1
        .ev_dq:
            if a4 == 2 then
                goto .ev_dqu
            end
            if a4 ~= 1 then
                goto .sec_unk
            end
            addr.near @t0, t_s_vmovdqa32
            mem64[stack + frame.f_v23] = t0
            addr.near @t0, t_s_vmovdqa64
            mem64[stack + frame.f_x6] = t0
            if a5 ~= 0 then
                t0 = mem64[stack + frame.f_x6]
                mem64[stack + frame.f_v23] = t0
            end
            goto .ev_modrm
        .ev_dqu:
            addr.near @t0, t_s_vmovdqu32
            mem64[stack + frame.f_v23] = t0
            addr.near @t0, t_s_vmovdqu64
            mem64[stack + frame.f_x6] = t0
            if a5 ~= 0 then
                t0 = mem64[stack + frame.f_x6]
                mem64[stack + frame.f_v23] = t0
            end
            goto .ev_modrm
        .ev_fp:
            if a4 ~= 0 then
                goto .sec_unk
            end
            if a5 ~= 0 then
                goto .sec_unk
            end
            if s_op == 16 then
                goto .ev_ups
            end
            if s_op == 17 then
                goto .ev_ups_s
            end
            if s_op == 40 then
                goto .ev_aps
            end
            if s_op ~= 41 then
                goto .sec_unk
            end
            s_osz = 1
        .ev_aps:
            addr.near @t0, t_s_vmovaps
            mem64[stack + frame.f_v23] = t0
            goto .ev_modrm
        .ev_ups_s:
            s_osz = 1
        .ev_ups:
            addr.near @t0, t_s_vmovups
            mem64[stack + frame.f_v23] = t0
        .ev_modrm:
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            if a4 >=s a5 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_CODE]
            t0 = mem8[t0 + a4]
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            t0:32 >>= 3
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            t0:32 &= 7
            mem64[stack + frame.f_x7] = t0
            t0 = s_v26
            t0 &= 128
            if t0 ~= 0 then
                goto .ev_r_np
            end
            t0 = mem64[stack + frame.f_x7]
            t0:32 |= 8
            mem64[stack + frame.f_x7] = t0
        .ev_r_np:
            t0 = s_v26
            t0 &= 16
            if t0 ~= 0 then
                goto .ev_r_done
            end
            t0 = mem64[stack + frame.f_x7]
            t0:32 |= 16
            mem64[stack + frame.f_x7] = t0
        .ev_r_done:
            t0 = mem64[stack + frame.f_x6]
            t0:32 &= 192
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            if t0:32 ~= 192 then
                goto .ev_mem
            end
            a4 += 1
            mem64[s_dc + DC_POS] = a4
            t0 = mem64[stack + frame.f_x6]
            t0:32 &= 7
            mem64[stack + frame.f_x8] = t0
            t0 = s_v26
            t0 &= 32
            if t0 ~= 0 then
                goto .ev_rm_nx
            end
            t0 = mem64[stack + frame.f_x8]
            t0:32 |= 8
            mem64[stack + frame.f_x8] = t0
        .ev_rm_nx:
            t0 = s_v26
            t0 &= 64
            if t0 ~= 0 then
                goto .ev_rm_done
            end
            t0 = mem64[stack + frame.f_x8]
            t0:32 |= 16
            mem64[stack + frame.f_x8] = t0
        .ev_rm_done:
            t0 = mem64[stack + frame.f_x7]
            mem64[stack + frame.f_stk0] = t0
            t0 = mem64[stack + frame.f_x8]
            mem64[stack + frame.f_stk1] = t0
            t0 = mem64[stack + frame.f_v23]
            a0 = t0
            invoke sys.out_cstr
            t0 = mem64[stack + frame.f_stk0]
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            mem64[stack + frame.f_stk0] = t0
            addr.near @a0, t_s_zmm
            invoke sys.out_cstr
            t0 = mem64[stack + frame.f_x7]
            a0 = t0
            invoke sys.out_dec
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            addr.near @a0, t_s_zmm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_dec
            goto .sec_ok
        .ev_mem:
            t0 = mem64[stack + frame.f_x7]
            mem64[stack + frame.f_stk0] = t0
            a0 = s_dc
            a1 = 0
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            t0 = mem64[stack + frame.f_stk0]
            mem64[stack + frame.f_x7] = t0
            if a0 == 0 then
                goto .sec_unk
            end
            t0 = mem64[stack + frame.f_x7]
            mem64[stack + frame.f_stk0] = t0
            mem64[stack + frame.f_stk1] = a2
            t0 = mem64[stack + frame.f_v23]
            a0 = t0
            invoke sys.out_cstr
            t0 = mem64[stack + frame.f_stk0]
            mem64[stack + frame.f_x7] = t0
            a2 = mem64[stack + frame.f_stk1]
            if s_osz ~= 0 then
                goto .ev_m_st
            end
            mem64[stack + frame.f_stk0] = a2
            addr.near @a0, t_s_zmm
            invoke sys.out_cstr
            t0 = mem64[stack + frame.f_x7]
            a0 = t0
            invoke sys.out_dec
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .ev_m_st:
            t0 = mem64[stack + frame.f_x7]
            mem64[stack + frame.f_stk0] = t0
            a0 = a2
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            addr.near @a0, t_s_zmm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_dec
            goto .sec_ok
        .sec_unk:
            r0 = 0
            goto .sec_ret
        .sec_ok:
            r0 = 1
        .sec_ret:
        end
        ret
    end

disasm_vex:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_dc @ abi.s0, s_op @ abi.s1, s_osz @ abi.s2, s_pfx @ abi.s3, s_v26 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_v23: u64, f_v25: u64, f_v27: u64, f_x6: u64, f_x7: u64, f_x8: u64, f_x9: u64, f_x10: u64, f_x11: u64, f_x12: u64, f_stk0: u64, f_stk1: u64, f_stk2: u64, f_stk3: u64), align 16
            s_dc = a0
            s_op = a1
            s_pfx = mem64[s_dc + DC_PFX]
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 16 then
                goto .sec_unk
            end
            a4 = s_pfx
            a4 >>= 28
            a4 &= 31
            if a4 ~= 1 then
                goto .vex_bmi
            end
            t0 = s_pfx
            movi @t1, 0x1000000000
            t0 &= t1
            if t0 ~= 0 then
                goto .vex_simd
            end
            a4 = s_pfx
            a4 >>= 40
            a4 &= 15
            if a4 ~= 0 then
                goto .vex_simd
            end
            if s_op <s 144 then
                goto .vex_simd
            end
            if s_op >s 147 then
                goto .vex_simd
            end
            s_v26 = s_pfx
            s_v26 >>= 37
            s_v26 &= 1
            a5 = s_pfx
            a5 >>= 34
            a5 &= 3
            if s_op >=s 146 then
                goto .vk_gp
            end
            if a5 ~= 0 then
                goto .vex_simd
            end
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            if a4 >=s a5 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_CODE]
            t0 = mem8[t0 + a4]
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            t0:32 &= 192
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0:32 == 192 then
                goto .vk_kk
            end
            a1 = 2
            a4 = 8
            if s_v26 ~= 0 then
                a1 = a4
            end
            a0 = s_dc
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            a1 &= 7
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            addr.near @a0, t_s_kmovw
            addr.near @a4, t_s_kmovq
            if s_v26 ~= 0 then
                a0 = a4
            end
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            if s_op == 145 then
                goto .vk_mk
            end
            mem64[stack + frame.f_stk0] = a2
            mem64[stack + frame.f_stk2] = a1
            a0 = 107
            invoke sys.out_push_byte
            a0 = mem64[stack + frame.f_stk2]
            invoke sys.out_dec
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .vk_mk:
            mem64[stack + frame.f_stk0] = a1
            a0 = a2
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = 107
            invoke sys.out_push_byte
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_dec
            goto .sec_ok
        .vk_kk:
            if s_op ~= 144 then
                goto .sec_unk
            end
            a4 += 1
            mem64[s_dc + DC_POS] = a4
            t0 = mem64[stack + frame.f_x6]
            t0 >>= 3
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            t0 &= 7
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x6]
            t0 &= 7
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x7]
            mem64[stack + frame.f_stk0] = t0
            t0 = mem64[stack + frame.f_x8]
            mem64[stack + frame.f_stk1] = t0
            addr.near @a0, t_s_kmovw
            addr.near @a4, t_s_kmovq
            if s_v26 ~= 0 then
                a0 = a4
            end
            invoke sys.out_cstr
            t0 = mem64[stack + frame.f_stk0]
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            mem64[stack + frame.f_stk0] = t0
            t0 = mem64[stack + frame.f_x7]
            mem64[stack + frame.f_stk2] = t0
            a0 = 107
            invoke sys.out_push_byte
            a0 = mem64[stack + frame.f_stk2]
            invoke sys.out_dec
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = 107
            invoke sys.out_push_byte
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_dec
            goto .sec_ok
        .vk_gp:
            t0 = 0
            mem64[stack + frame.f_x6] = t0
            t0 = 3
            mem64[stack + frame.f_x7] = t0
            if s_v26 ~= 0 then
                t0 = mem64[stack + frame.f_x7]
                mem64[stack + frame.f_x6] = t0
            end
            t1 = mem64[stack + frame.f_x6]
            if a5 ~= t1 then
                goto .vex_simd
            end
            a0 = s_dc
            invoke dec_u8
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            a4 = a0
            a4 &= 192
            if a4 ~= 192 then
                goto .sec_unk
            end
            t0 = a0
            t0 >>= 3
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            t0 &= 7
            mem64[stack + frame.f_x7] = t0
            t0 = a0
            t0 &= 7
            mem64[stack + frame.f_x8] = t0
            t0 = s_pfx
            t0 >>= 8
            mem64[stack + frame.f_x9] = t0
            if s_op == 146 then
                goto .vk_kr
            end
            t0 = mem64[stack + frame.f_x9]
            t0 &= 4
            if t0 == 0 then
                goto .vk_rk_nr
            end
            t0 = mem64[stack + frame.f_x7]
            t0 |= 8
            mem64[stack + frame.f_x7] = t0
        .vk_rk_nr:
            t0 = mem64[stack + frame.f_x7]
            mem64[stack + frame.f_stk0] = t0
            t0 = mem64[stack + frame.f_x8]
            mem64[stack + frame.f_stk1] = t0
            addr.near @a0, t_s_kmovw
            addr.near @a4, t_s_kmovq
            if s_v26 ~= 0 then
                a0 = a4
            end
            invoke sys.out_cstr
            t0 = mem64[stack + frame.f_stk0]
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            mem64[stack + frame.f_stk0] = t0
            a0 = 4
            a4 = 8
            if s_v26 ~= 0 then
                a0 = a4
            end
            t0 = mem64[stack + frame.f_x7]
            a1 = t0
            a2 = 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = 107
            invoke sys.out_push_byte
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_dec
            goto .sec_ok
        .vk_kr:
            t0 = mem64[stack + frame.f_x9]
            t0 &= 1
            if t0 == 0 then
                goto .vk_kr_nb
            end
            t0 = mem64[stack + frame.f_x8]
            t0 |= 8
            mem64[stack + frame.f_x8] = t0
        .vk_kr_nb:
            t0 = mem64[stack + frame.f_x7]
            mem64[stack + frame.f_stk0] = t0
            t0 = mem64[stack + frame.f_x8]
            mem64[stack + frame.f_stk1] = t0
            addr.near @a0, t_s_kmovw
            addr.near @a4, t_s_kmovq
            if s_v26 ~= 0 then
                a0 = a4
            end
            invoke sys.out_cstr
            t0 = mem64[stack + frame.f_stk0]
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            mem64[stack + frame.f_stk0] = t0
            t0 = mem64[stack + frame.f_x7]
            mem64[stack + frame.f_stk2] = t0
            a0 = 107
            invoke sys.out_push_byte
            a0 = mem64[stack + frame.f_stk2]
            invoke sys.out_dec
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = 4
            a4 = 8
            if s_v26 ~= 0 then
                a0 = a4
            end
            a1 = mem64[stack + frame.f_stk0]
            a2 = 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            goto .sec_ok
        .vex_bmi:
            t0 = s_pfx
            t0 >>= 36
            t0 &= 1
            if t0 ~= 0 then
                goto .vex_simd
            end
            a4 = s_pfx
            a4 >>= 28
            a4 &= 31
            a5 = s_pfx
            a5 >>= 34
            a5 &= 3
            s_v26 = 4
            t0 = s_pfx
            t0 >>= 37
            t0 &= 1
            if t0 == 0 then
                goto .vbmi_sz
            end
            t0 = mem64[s_dc + DC_BITS]
            if t0 ~= 64 then
                goto .vex_simd
            end
            s_v26 = 8
        .vbmi_sz:
            if a4 == 3 then
                goto .vbmi_map3
            end
            if a4 ~= 2 then
                goto .vex_simd
            end
            if s_op == 242 then
                goto .vbmi_f2
            end
            if s_op == 243 then
                goto .vbmi_f3
            end
            if s_op == 245 then
                goto .vbmi_f5
            end
            if s_op == 246 then
                goto .vbmi_f6
            end
            if s_op ~= 247 then
                goto .vex_simd
            end
            addr.near @t0, t_s_bextr_sp
            mem64[stack + frame.f_x6] = t0
            if a5 == 0 then
                goto .vbmi_r_rm_v
            end
            addr.near @t0, t_s_shlx_sp
            mem64[stack + frame.f_x6] = t0
            if a5 == 1 then
                goto .vbmi_r_rm_v
            end
            addr.near @t0, t_s_sarx_sp
            mem64[stack + frame.f_x6] = t0
            if a5 == 2 then
                goto .vbmi_r_rm_v
            end
            addr.near @t0, t_s_shrx_sp
            mem64[stack + frame.f_x6] = t0
            goto .vbmi_r_rm_v
        .vbmi_f2:
            if a5 ~= 0 then
                goto .vex_simd
            end
            addr.near @t0, t_s_andn_sp
            mem64[stack + frame.f_x6] = t0
            goto .vbmi_r_v_rm
        .vbmi_f6:
            if a5 ~= 3 then
                goto .vex_simd
            end
            addr.near @t0, t_s_mulx_sp
            mem64[stack + frame.f_x6] = t0
            goto .vbmi_r_v_rm
        .vbmi_f5:
            addr.near @t0, t_s_bzhi_sp
            mem64[stack + frame.f_x6] = t0
            if a5 == 0 then
                goto .vbmi_r_rm_v
            end
            addr.near @t0, t_s_pext_sp
            mem64[stack + frame.f_x6] = t0
            if a5 == 2 then
                goto .vbmi_r_v_rm
            end
            addr.near @t0, t_s_pdep_sp
            mem64[stack + frame.f_x6] = t0
            if a5 == 3 then
                goto .vbmi_r_v_rm
            end
            goto .vex_simd
        .vbmi_f3:
            if a5 ~= 0 then
                goto .vex_simd
            end
            a0 = s_dc
            a1 = s_v26
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            a1 &= 7
            addr.near @t0, t_s_blsr_sp
            mem64[stack + frame.f_x6] = t0
            if a1 == 1 then
                goto .vbmi_f3_em
            end
            addr.near @t0, t_s_blsmsk_sp
            mem64[stack + frame.f_x6] = t0
            if a1 == 2 then
                goto .vbmi_f3_em
            end
            addr.near @t0, t_s_blsi_sp
            mem64[stack + frame.f_x6] = t0
            if a1 ~= 3 then
                goto .sec_unk
            end
        .vbmi_f3_em:
            mem64[stack + frame.f_stk0] = a2
            t0 = mem64[stack + frame.f_x6]
            a0 = t0
            invoke sys.out_cstr
            a0 = s_v26
            a1 = s_pfx
            a1 >>= 40
            a1 &= 15
            a2 = 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .vbmi_r_v_rm:
            t0 = mem64[stack + frame.f_x6]
            mem64[stack + frame.f_stk0] = t0
            a0 = s_dc
            a1 = s_v26
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            t0 = mem64[stack + frame.f_stk0]
            mem64[stack + frame.f_x6] = t0
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            t0 = mem64[stack + frame.f_x6]
            a0 = t0
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a2
            a0 = s_v26
            a2 = 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = s_v26
            a1 = s_pfx
            a1 >>= 40
            a1 &= 15
            a2 = 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .vbmi_r_rm_v:
            t0 = mem64[stack + frame.f_x6]
            mem64[stack + frame.f_stk0] = t0
            a0 = s_dc
            a1 = s_v26
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            t0 = mem64[stack + frame.f_stk0]
            mem64[stack + frame.f_x6] = t0
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            t0 = mem64[stack + frame.f_x6]
            a0 = t0
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a2
            a0 = s_v26
            a2 = 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = s_v26
            a1 = s_pfx
            a1 >>= 40
            a1 &= 15
            a2 = 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            goto .sec_ok
        .vbmi_map3:
            if s_op ~= 240 then
                goto .vex_simd
            end
            if a5 ~= 3 then
                goto .vex_simd
            end
            a0 = s_dc
            a1 = s_v26
            a2 = 1
            a3 = 1
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            a0 = s_dc
            invoke dec_u8
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            a4 = mem64[stack + frame.f_stk0]
            a5 = mem64[stack + frame.f_stk1]
            if a1 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a0
            mem64[stack + frame.f_stk1] = a5
            mem64[stack + frame.f_stk2] = a4
            addr.near @a0, t_s_rorx_sp
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk2]
            a0 = s_v26
            a2 = 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            t0 = mem64[stack + frame.f_stk0]
            mem64[stack + frame.f_v27] = t0
            a0 = mem64[stack + frame.f_stk1]
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_hex
            goto .sec_ok
        .vex_simd:
            a0 = s_dc
            a1 = s_pfx
            a1 >>= 28
            a1 &= 31
            a2 = s_pfx
            a2 >>= 34
            a2 &= 3
            a3 = s_op
            a4 = 1
            invoke x86_simd.disasm_simd_op
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 ~= 0 then
                goto .sec_ok
            end
            goto .sec_unk
        .sec_unk:
            r0 = 0
            goto .sec_ret
        .sec_ok:
            r0 = 1
        .sec_ret:
        end
        ret
    end

disasm_0f:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_dc @ abi.s0, s_op @ abi.s1, s_osz @ abi.s2, s_pfx @ abi.s3, s_v26 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_v23: u64, f_v25: u64, f_v27: u64, f_x6: u64, f_x7: u64, f_x8: u64, f_x9: u64, f_x10: u64, f_x11: u64, f_x12: u64, f_stk0: u64, f_stk1: u64, f_stk2: u64, f_stk3: u64), align 16
            s_dc = a0
            s_osz = a1
            mem64[stack + frame.f_v23] = a2
            s_pfx = mem64[s_dc + DC_PFX]
            a0 = s_dc
            invoke dec_u8
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_op = a0
            if s_op ~= 0 then
                goto .e_01
            end
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            if a4 >=s a5 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_CODE]
            t0 = mem8[t0 + a4]
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            t0:32 >>= 3
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            t0:32 &= 7
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0:32 >u 5 then
                goto .sec_unk
            end
            a1 = 2
            a2 = 1
            t0 = mem64[stack + frame.f_x7]
            if t0:32 >=s 2 then
                goto .e00_dec
            end
            t0 = mem64[stack + frame.f_x6]
            t0:32 &= 192
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            if t0:32 ~= 192 then
                goto .e00_dec
            end
            a1 = s_osz
            a2 = 0
        .e00_dec:
            a0 = s_dc
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            a1 &= 7
            mem64[stack + frame.f_stk0] = a2
            addr.near @a4, t_0f00_names
            a0 = mem64[a4 + a1 * 8]
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .e_01:
            if s_op ~= 1 then
                goto .e_02
            end
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            if a4 >=s a5 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_CODE]
            t0 = mem8[t0 + a4]
            mem64[stack + frame.f_x6] = t0
            t0 = s_pfx
            t0 >>= 1
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            t0 &= 3
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0 ~= 1 then
                goto .e01_nof3
            end
            t0 = mem64[stack + frame.f_x6]
            t0:32 &= 192
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            if t0:32 == 192 then
                goto .e01_f3_fix
            end
            t0 = mem64[stack + frame.f_x6]
            t0:32 >>= 3
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            t0:32 &= 7
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0:32 ~= 5 then
                goto .sec_unk
            end
            a0 = s_dc
            a1 = 8
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a2
            addr.near @a0, t_s_rstorssp_sp
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .e01_f3_fix:
            addr.near @a0, t_s_setssbsy
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 232 then
                goto .e01_fix
            end
            addr.near @a0, t_s_saveprevssp
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 234 then
                goto .e01_fix
            end
            addr.near @a0, t_s_mcommit
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 250 then
                goto .e01_fix
            end
            t0 = mem64[s_dc + DC_BITS]
            if t0 ~= 64 then
                goto .sec_unk
            end
            addr.near @a0, t_s_uiret
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 236 then
                goto .e01_fix
            end
            addr.near @a0, t_s_testui
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 237 then
                goto .e01_fix
            end
            addr.near @a0, t_s_clui
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 238 then
                goto .e01_fix
            end
            addr.near @a0, t_s_stui
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 239 then
                goto .e01_fix
            end
            goto .sec_unk
        .e01_nof3:
            t0 = mem64[stack + frame.f_x7]
            if t0 ~= 0 then
                goto .sec_unk
            end
            addr.near @t0, t_0f01_fix_tbl
            mem64[stack + frame.f_x8] = t0
        .e01_fl:
            t0 = mem64[stack + frame.f_x8]
            t0 = mem64[t0]
            mem64[stack + frame.f_x9] = t0
            t0 = mem64[stack + frame.f_x9]
            if t0 == 0 then
                goto .e01_nfix
            end
            t0 = mem64[stack + frame.f_x6]
            t1 = mem64[stack + frame.f_x9]
            if t0:32 == t1:32 then
                goto .e01_fhit
            end
            t0 = mem64[stack + frame.f_x8]
            t0 += 16
            mem64[stack + frame.f_x8] = t0
            goto .e01_fl
        .e01_fhit:
            t0 = mem64[stack + frame.f_x8]
            a0 = mem64[t0 + 8]
            goto .e01_fix
        .e01_nfix:
            t0 = mem64[stack + frame.f_x6]
            t0:32 >>= 3
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            t0:32 &= 7
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0:32 == 4 then
                goto .e01_smsw
            end
            t0 = mem64[stack + frame.f_x7]
            if t0:32 == 6 then
                goto .e01_lmsw
            end
            t0 = mem64[stack + frame.f_x6]
            t0:32 &= 192
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            if t0:32 == 192 then
                goto .sec_unk
            end
            t0 = mem64[stack + frame.f_x7]
            if t0:32 <=s 3 then
                goto .e01_mem
            end
            t0 = mem64[stack + frame.f_x7]
            if t0:32 ~= 7 then
                goto .sec_unk
            end
        .e01_mem:
            a0 = s_dc
            a1 = 0
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            a1 &= 7
            mem64[stack + frame.f_stk0] = a2
            addr.near @a4, t_0f01_names
            a0 = mem64[a4 + a1 * 8]
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .e01_smsw:
            t0 = mem64[stack + frame.f_x6]
            t0:32 &= 192
            mem64[stack + frame.f_x8] = t0
            a1 = 2
            t0 = mem64[stack + frame.f_x8]
            if t0:32 == 192 then
                a1 = s_osz
            end
            a0 = s_dc
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a2
            addr.near @a0, t_s_smsw_sp
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .e01_lmsw:
            a0 = s_dc
            a1 = 2
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a2
            addr.near @a0, t_s_lmsw_sp
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .e01_mon:
            addr.near @a0, t_s_monitor
            goto .e01_fix
        .e01_mw:
            addr.near @a0, t_s_mwait
            goto .e01_fix
        .e01_clac:
            addr.near @a0, t_s_clac
            goto .e01_fix
        .e01_stac:
            addr.near @a0, t_s_stac
            goto .e01_fix
        .e01_xgetbv:
            addr.near @a0, t_s_xgetbv
            goto .e01_fix
        .e01_xsetbv:
            addr.near @a0, t_s_xsetbv
            goto .e01_fix
        .e01_swapgs:
            addr.near @a0, t_s_swapgs
            goto .e01_fix
        .e01_rdtscp:
            addr.near @a0, t_s_rdtscp
        .e01_fix:
            a4 += 1
            mem64[s_dc + DC_POS] = a4
            invoke sys.out_cstr
            goto .sec_ok
        .e_02:
            if s_op == 2 then
                goto .e_lar_lsl
            end
            if s_op ~= 3 then
                goto .e0
            end
        .e_lar_lsl:
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            if a4 >=s a5 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_CODE]
            t0 = mem8[t0 + a4]
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            t0:32 &= 192
            mem64[stack + frame.f_x6] = t0
            a1 = 2
            a2 = 1
            t0 = mem64[stack + frame.f_x6]
            if t0:32 ~= 192 then
                goto .ell_dec
            end
            a1 = s_osz
            a2 = 0
        .ell_dec:
            a0 = s_dc
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            s_v26 = a1
            mem64[stack + frame.f_v27] = a2
            addr.near @a0, t_s_lar_sp
            addr.near @a1, t_s_lsl_sp
            if s_op == 3 then
                a0 = a1
            end
            invoke sys.out_cstr
            a0 = s_osz
            a1 = s_v26
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_cstr
            goto .sec_ok
        .e0:
            if s_op ~= 5 then
                goto .e_06
            end
            addr.near @a0, t_s_syscall
            invoke sys.out_cstr
            goto .sec_ok
        .e_06:
            if s_op ~= 6 then
                goto .e_07
            end
            addr.near @a0, t_s_clts
            invoke sys.out_cstr
            goto .sec_ok
        .e_07:
            if s_op ~= 7 then
                goto .e_08
            end
            addr.near @a0, t_s_sysret
            addr.near @a1, t_s_sysretq
            t0 = s_pfx
            t0 &= 0x800
            if t0 ~= 0 then
                a0 = a1
            end
            invoke sys.out_cstr
            goto .sec_ok
        .e_08:
            if s_op ~= 8 then
                goto .e_09
            end
            addr.near @a0, t_s_invd
            invoke sys.out_cstr
            goto .sec_ok
        .e_09:
            if s_op ~= 9 then
                goto .e1
            end
            a4 = s_pfx
            a4 >>= 1
            a4 &= 3
            if a4 == 1 then
                goto .e_wbnoinvd
            end
            t0 = s_pfx
            t0 &= 14
            if t0 ~= 0 then
                goto .sec_unk
            end
            addr.near @a0, t_s_wbinvd
            invoke sys.out_cstr
            goto .sec_ok
        .e_wbnoinvd:
            addr.near @a0, t_s_wbnoinvd
            invoke sys.out_cstr
            goto .sec_ok
        .e1:
            if s_op ~= 11 then
                goto .e_crdr
            end
            addr.near @a0, t_s_ud2
            invoke sys.out_cstr
            goto .sec_ok
        .e_crdr:
            if s_op <s 32 then
                goto .e_30
            end
            if s_op >s 35 then
                goto .e_30
            end
            a0 = s_dc
            invoke dec_u8
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            a4 = a0
            a4 &= 192
            if a4 ~= 192 then
                goto .sec_unk
            end
            s_v26 = a0
            s_v26 >>= 3
            s_v26 &= 7
            t0 = a0
            t0 &= 7
            mem64[stack + frame.f_v27] = t0
            a4 = s_pfx
            a4 >>= 8
            t0 = a4
            t0 &= 1
            if t0 == 0 then
                goto .ecd_nb
            end
            t0 = mem64[stack + frame.f_v27]
            t0 |= 8
            mem64[stack + frame.f_v27] = t0
        .ecd_nb:
            t0 = s_op
            t0 &= 1
            if t0 ~= 0 then
                goto .ecd_dr
            end
            t0 = a4
            t0 &= 4
            if t0 == 0 then
                goto .ecd_cr_chk
            end
            s_v26 |= 8
        .ecd_cr_chk:
            if s_v26 == 0 then
                goto .ecd_ok
            end
            if s_v26 == 2 then
                goto .ecd_ok
            end
            if s_v26 == 3 then
                goto .ecd_ok
            end
            if s_v26 == 4 then
                goto .ecd_ok
            end
            if s_v26 ~= 8 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_BITS]
            if t0 ~= 64 then
                goto .sec_unk
            end
            goto .ecd_ok
        .ecd_dr:
            t0 = a4
            t0 &= 4
            if t0 ~= 0 then
                goto .sec_unk
            end
            if s_v26 <=s 3 then
                goto .ecd_ok
            end
            if s_v26 == 6 then
                goto .ecd_ok
            end
            if s_v26 ~= 7 then
                goto .sec_unk
            end
        .ecd_ok:
            addr.near @a0, t_s_mov_sp
            invoke sys.out_cstr
            a4 = 4
            a5 = 8
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 64 then
                a4 = a5
            end
            t0 = s_op
            t0 &= 2
            if t0 ~= 0 then
                goto .ecd_to_cd
            end
            a0 = a4
            t0 = mem64[stack + frame.f_v27]
            a1 = t0
            a2 = 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = 99
            a1 = 100
            t0 = s_op
            t0 &= 1
            if t0 ~= 0 then
                a0:32 = a1:32
            end
            invoke sys.out_push_byte
            a0 = 114
            invoke sys.out_push_byte
            a0 = s_v26
            invoke sys.out_dec
            goto .sec_ok
        .ecd_to_cd:
            mem64[stack + frame.f_stk0] = a4
            a0 = 99
            a1 = 100
            t0 = s_op
            t0 &= 1
            if t0 ~= 0 then
                a0:32 = a1:32
            end
            invoke sys.out_push_byte
            a0 = 114
            invoke sys.out_push_byte
            a0 = s_v26
            invoke sys.out_dec
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            t0 = mem64[stack + frame.f_v27]
            a1 = t0
            a2 = 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            goto .sec_ok
        .e_30:
            if s_op ~= 48 then
                goto .e2
            end
            addr.near @a0, t_s_wrmsr
            invoke sys.out_cstr
            goto .sec_ok
        .e2:
            if s_op ~= 49 then
                goto .e_32
            end
            addr.near @a0, t_s_rdtsc
            invoke sys.out_cstr
            goto .sec_ok
        .e_32:
            if s_op ~= 50 then
                goto .e_33
            end
            addr.near @a0, t_s_rdmsr
            invoke sys.out_cstr
            goto .sec_ok
        .e_33:
            if s_op ~= 51 then
                goto .e_34
            end
            addr.near @a0, t_s_rdpmc
            invoke sys.out_cstr
            goto .sec_ok
        .e_34:
            if s_op ~= 52 then
                goto .e_35
            end
            addr.near @a0, t_s_sysenter
            invoke sys.out_cstr
            goto .sec_ok
        .e_35:
            if s_op ~= 53 then
                goto .e_38_crc
            end
            addr.near @a0, t_s_sysexit
            addr.near @a1, t_s_sysexitq
            t0 = s_pfx
            t0 &= 0x800
            if t0 ~= 0 then
                a0 = a1
            end
            invoke sys.out_cstr
            goto .sec_ok
        .e_38_crc:
            if s_op ~= 30 then
                goto .e_1f_chk
            end
            a4 = s_pfx
            a4 >>= 1
            a4 &= 3
            if a4 ~= 1 then
                goto .e_1f_chk
            end
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            if a4 >=s a5 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_CODE]
            t0 = mem8[t0 + a4]
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 250 then
                goto .e_eb64
            end
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 251 then
                goto .e_eb32
            end
            t0 = mem64[stack + frame.f_x6]
            t0:32 &= 248
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0:32 ~= 200 then
                goto .sec_unk
            end
            a1 = 4
            a5 = 8
            t0 = s_pfx
            t0 &= 0x800
            if t0 ~= 0 then
                a1 = a5
            end
            a0 = s_dc
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a2
            addr.near @a0, t_s_rdsspd_sp
            addr.near @a4, t_s_rdsspq_sp
            t0 = s_pfx
            t0 &= 0x800
            if t0 ~= 0 then
                a0 = a4
            end
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .e_eb32:
            a4 += 1
            mem64[s_dc + DC_POS] = a4
            addr.near @a0, t_s_endbr32
            invoke sys.out_cstr
            goto .sec_ok
        .e_eb64:
            a4 += 1
            mem64[s_dc + DC_POS] = a4
            addr.near @a0, t_s_endbr64
            invoke sys.out_cstr
            goto .sec_ok
        .e_1f_chk:
            if s_op == 55 then
                goto .e_getsec
            end
            if s_op == 170 then
                goto .e_rsm
            end
            if s_op == 120 then
                goto .e_vmrw
            end
            if s_op == 121 then
                goto .e_vmrw
            end
            if s_op == 58 then
                goto .e_3a_hreset
            end
            goto .e_1f_real
        .e_getsec:
            addr.near @a0, t_s_getsec
            invoke sys.out_cstr
            goto .sec_ok
        .e_rsm:
            addr.near @a0, t_s_rsm
            invoke sys.out_cstr
            goto .sec_ok
        .e_vmrw:
            t0 = s_pfx
            t0 &= 14
            if t0 ~= 0 then
                goto .e_simd
            end
            s_v26 = 4
            a4 = 8
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 64 then
                s_v26 = a4
            end
            a0 = s_dc
            a1 = s_v26
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            if s_op == 121 then
                goto .e_vmw_out
            end
            addr.near @a0, t_s_vmread_sp
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a1
            a0 = a2
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a0 = s_v26
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            goto .sec_ok
        .e_vmw_out:
            addr.near @a0, t_s_vmwrite_sp
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a2
            a0 = s_v26
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .e_3a_hreset:
            a4 = s_pfx
            a4 >>= 1
            a4 &= 3
            if a4 ~= 1 then
                goto .e_simd
            end
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            t0 = a4
            t0 += 2
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            if t0 >=s a5 then
                goto .e_simd
            end
            t0 = mem64[s_dc + DC_CODE]
            t0 = mem8[t0 + a4]
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0:32 ~= 240 then
                goto .e_simd
            end
            t0 = a4
            t0 += 1
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[s_dc + DC_CODE]
            t1 = mem64[stack + frame.f_x7]
            t0 = mem8[t0 + t1]
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0:32 ~= 192 then
                goto .e_simd
            end
            a4 += 2
            mem64[s_dc + DC_POS] = a4
            a0 = s_dc
            invoke dec_u8
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_v26 = a0
            addr.near @a0, t_s_hreset_sp
            invoke sys.out_cstr
            a0 = s_v26
            invoke sys.out_hex
            goto .sec_ok
        .e_1f_real:
            if s_op ~= 31 then
                goto .e_38_chk
            end
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            if a4 >=s a5 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_CODE]
            t0 = mem8[t0 + a4]
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            t0:32 >>= 3
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            t0:32 &= 7
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0:32 ~= 0 then
                goto .sec_unk
            end
            a0 = s_dc
            a1 = s_osz
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a2
            addr.near @a0, t_s_nop_sp
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .e_38_chk:
            if s_op ~= 56 then
                goto .e3
            end
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            if a4 >=s a5 then
                goto .e3
            end
            t0 = mem64[s_dc + DC_CODE]
            t0 = mem8[t0 + a4]
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 128 then
                goto .e38_invpcid
            end
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 129 then
                goto .e38_invpcid
            end
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 130 then
                goto .e38_invpcid
            end
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 245 then
                goto .e38_wruss
            end
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 246 then
                goto .e38_adx
            end
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 248 then
                goto .e38_dir64
            end
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 249 then
                goto .e38_movdiri
            end
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 240 then
                goto .e38_f01
            end
            t0 = mem64[stack + frame.f_x6]
            if t0:32 ~= 241 then
                goto .e3
            end
            goto .e38_f01
        .e38_invpcid:
            t0 = s_pfx
            t0 &= 8
            if t0 == 0 then
                goto .e3
            end
            t0 = a4
            t0 += 1
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            if t0 >=s a5 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_CODE]
            t1 = mem64[stack + frame.f_x8]
            t0 = mem8[t0 + t1]
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            t0:32 &= 192
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            if t0:32 == 192 then
                goto .sec_unk
            end
            a4 += 1
            mem64[s_dc + DC_POS] = a4
            t0 = mem64[stack + frame.f_x6]
            mem64[stack + frame.f_v27] = t0
            a0 = s_dc
            a1 = 16
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            addr.near @a0, t_s_invept_sp
            t0 = mem64[stack + frame.f_v27]
            if t0 == 128 then
                goto .e38_ip_nm
            end
            addr.near @a0, t_s_invvpid_sp
            t0 = mem64[stack + frame.f_v27]
            if t0 == 129 then
                goto .e38_ip_nm
            end
            addr.near @a0, t_s_invpcid_sp
        .e38_ip_nm:
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a2
            a0 = 4
            a4 = 8
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 64 then
                a0 = a4
            end
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .e38_wruss:
            t0 = s_pfx
            t0 &= 8
            if t0 == 0 then
                goto .e3
            end
            t0 = s_pfx
            t0 &= 6
            if t0 ~= 0 then
                goto .e3
            end
            addr.near @t0, t_s_wrussd_sp
            mem64[stack + frame.f_v27] = t0
            addr.near @t0, t_s_wrussq_sp
            mem64[stack + frame.f_x8] = t0
            t0 = s_pfx
            t0 &= 0x800
            if t0 ~= 0 then
                t0 = mem64[stack + frame.f_x8]
                mem64[stack + frame.f_v27] = t0
            end
            goto .e38_st_m_r
        .e38_movdiri:
            t0 = s_pfx
            t0 &= 14
            if t0 ~= 0 then
                goto .e3
            end
            addr.near @t0, t_s_movdiri_sp
            mem64[stack + frame.f_v27] = t0
        .e38_st_m_r:
            t0 = a4
            t0 += 1
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            if t0 >=s a5 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_CODE]
            t1 = mem64[stack + frame.f_x8]
            t0 = mem8[t0 + t1]
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            t0:32 &= 192
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            if t0:32 == 192 then
                goto .sec_unk
            end
            a4 += 1
            mem64[s_dc + DC_POS] = a4
            s_v26 = 4
            a5 = 8
            t0 = s_pfx
            t0 &= 0x800
            if t0 ~= 0 then
                s_v26 = a5
            end
            a0 = s_dc
            a1 = s_v26
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a1
            a0 = a2
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a0 = s_v26
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            goto .sec_ok
        .e38_dir64:
            t0 = a4
            t0 += 1
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            if t0 >=s a5 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_CODE]
            t1 = mem64[stack + frame.f_x8]
            t0 = mem8[t0 + t1]
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            t0:32 &= 192
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            if t0:32 == 192 then
                goto .sec_unk
            end
            t0 = s_pfx
            t0 >>= 1
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            t0 &= 3
            mem64[stack + frame.f_x7] = t0
            addr.near @t0, t_s_enqcmds_sp
            mem64[stack + frame.f_v27] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0 == 1 then
                goto .e38_d64_go
            end
            addr.near @t0, t_s_enqcmd_sp
            mem64[stack + frame.f_v27] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0 == 2 then
                goto .e38_d64_go
            end
            t0 = s_pfx
            t0 &= 8
            if t0 == 0 then
                goto .e3
            end
            addr.near @t0, t_s_movdir64b_sp
            mem64[stack + frame.f_v27] = t0
        .e38_d64_go:
            a4 += 1
            mem64[s_dc + DC_POS] = a4
            a0 = s_dc
            a1 = 0
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_cstr
            a0 = s_dc
            invoke dec_asize
            if_abi sysv_x64
                mov @a0, @r0
            end
            a0 >>= 3
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a2
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .e38_adx:
            t0 = s_pfx
            t0 >>= 1
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            t0 &= 3
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0 == 1 then
                goto .e38_adox
            end
            t0 = mem64[stack + frame.f_x7]
            if t0 ~= 0 then
                goto .e3
            end
            t0 = s_pfx
            t0 &= 8
            if t0 == 0 then
                goto .e38_wrss
            end
            addr.near @t0, t_s_adcx_sp
            mem64[stack + frame.f_v27] = t0
            goto .e38_adx_go
        .e38_wrss:
            addr.near @t0, t_s_wrssd_sp
            mem64[stack + frame.f_v27] = t0
            addr.near @t0, t_s_wrssq_sp
            mem64[stack + frame.f_x8] = t0
            t0 = s_pfx
            t0 &= 0x800
            if t0 ~= 0 then
                t0 = mem64[stack + frame.f_x8]
                mem64[stack + frame.f_v27] = t0
            end
            goto .e38_st_m_r
        .e38_adox:
            addr.near @t0, t_s_adox_sp
            mem64[stack + frame.f_v27] = t0
        .e38_adx_go:
            a4 += 1
            mem64[s_dc + DC_POS] = a4
            s_v26 = 4
            a5 = 8
            t0 = s_pfx
            t0 &= 0x800
            if t0 ~= 0 then
                s_v26 = a5
            end
            a0 = s_dc
            a1 = s_v26
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a2
            a0 = s_v26
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .e38_f01:
            t0 = s_pfx
            t0 >>= 1
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            t0 &= 3
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0 == 2 then
                goto .do_crc32
            end
            t0 = mem64[stack + frame.f_x7]
            if t0 ~= 0 then
                goto .e3
            end
            t0 = a4
            t0 += 1
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            if t0 >=s a5 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_CODE]
            t1 = mem64[stack + frame.f_x8]
            t0 = mem8[t0 + t1]
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            t0:32 &= 192
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            if t0:32 == 192 then
                goto .sec_unk
            end
            a4 += 1
            mem64[s_dc + DC_POS] = a4
            t0 = mem64[stack + frame.f_x6]
            mem64[stack + frame.f_v27] = t0
            a0 = s_dc
            a1 = s_osz
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            addr.near @a0, t_s_movbe_sp
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            t0 = mem64[stack + frame.f_v27]
            if t0 == 241 then
                goto .mbe_d_st
            end
            mem64[stack + frame.f_stk0] = a2
            a0 = s_osz
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .mbe_d_st:
            mem64[stack + frame.f_stk0] = a1
            a0 = a2
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a0 = s_osz
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            goto .sec_ok
        .do_crc32:
            a4 += 1
            mem64[s_dc + DC_POS] = a4
            t0 = mem64[stack + frame.f_x6]
            mem64[stack + frame.f_v27] = t0
            a1 = 1
            t0 = mem64[stack + frame.f_v27]
            if t0 == 240 then
            else
                a1 = s_osz
            end
            a0 = s_dc
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            addr.near @a0, t_s_crc32_sp
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a2
            a0 = 4
            a4 = 8
            t0 = s_pfx
            t0 &= 0x800
            if t0 ~= 0 then
                a0 = a4
            end
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .e3:
            if s_op ~= 162 then
                goto .e3_ae
            end
            addr.near @a0, t_s_cpuid
            invoke sys.out_cstr
            goto .sec_ok
        .e3_ae:
            if s_op ~= 174 then
                goto .e4
            end
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            if a4 >=s a5 then
                goto .e4
            end
            t0 = mem64[s_dc + DC_CODE]
            t0 = mem8[t0 + a4]
            mem64[stack + frame.f_x6] = t0
            t0 = s_pfx
            t0 >>= 1
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            t0 &= 3
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0 ~= 1 then
                goto .e3_ae_fence
            end
            t0 = mem64[s_dc + DC_BITS]
            if t0 ~= 64 then
                goto .e3_ae_fence
            end
            t0 = mem64[stack + frame.f_x6]
            t0:32 &= 192
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0:32 ~= 192 then
                goto .e3_ae_fence
            end
            t0 = mem64[stack + frame.f_x6]
            t0:32 >>= 3
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            t0:32 &= 7
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0:32 >u 3 then
                goto .e3_ae_fence
            end
            a4 += 1
            mem64[s_dc + DC_POS] = a4
            t0 = mem64[stack + frame.f_x6]
            s_v26 = t0
            s_v26 &= 7
            t0 = s_pfx
            t0 >>= 8
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            t0 &= 1
            if t0 == 0 then
                goto .efg_nb
            end
            s_v26 |= 8
        .efg_nb:
            addr.near @t0, t_fsgs_names
            mem64[stack + frame.f_x9] = t0
            t0 = mem64[stack + frame.f_x9]
            t1 = mem64[stack + frame.f_x7]
            a0 = mem64[t0 + t1 * 8]
            invoke sys.out_cstr
            a0 = 4
            a1 = 8
            t0 = s_pfx
            t0 &= 0x800
            if t0 ~= 0 then
                a0 = a1
            end
            a1 = s_v26
            a2 = 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            goto .sec_ok
        .e3_ae_fence:
            t0 = s_pfx
            t0 &= 14
            if t0 ~= 0 then
                goto .eae_pfx_chk
            end
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 232 then
                goto .e3_lf
            end
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 240 then
                goto .e3_mf
            end
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 248 then
                goto .e3_sf
            end
        .eae_pfx_chk:
            t0 = mem64[stack + frame.f_x6]
            t0:32 >>= 3
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            t0:32 &= 7
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x6]
            t0:32 &= 192
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            if t0:32 == 192 then
                goto .eae_mod3
            end
            t0 = s_pfx
            t0 >>= 1
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            t0 &= 3
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            if t0 ~= 1 then
                goto .eae_m_nf3
            end
            t0 = mem64[stack + frame.f_x7]
            if t0:32 ~= 6 then
                goto .e4
            end
            addr.near @t0, t_s_clrssbsy_sp
            mem64[stack + frame.f_v27] = t0
            goto .eae_clf_go
        .eae_m_nf3:
            t0 = s_pfx
            t0 &= 6
            if t0 ~= 0 then
                goto .e4
            end
            t0 = s_pfx
            t0 &= 8
            if t0 == 0 then
                goto .eae_no66
            end
            addr.near @t0, t_s_clwb_sp
            mem64[stack + frame.f_v27] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0:32 == 6 then
                goto .eae_clf_go
            end
            addr.near @t0, t_s_clfo_sp
            mem64[stack + frame.f_v27] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0:32 ~= 7 then
                goto .e4
            end
            goto .eae_clf_go
        .eae_mod3:
            t0 = s_pfx
            t0 >>= 1
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            t0 &= 3
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            if t0 == 1 then
                goto .eae_m3_f3
            end
            t0 = mem64[stack + frame.f_x8]
            if t0 == 2 then
                goto .eae_m3_f2
            end
            t0 = s_pfx
            t0 &= 8
            if t0 == 0 then
                goto .e4
            end
            t0 = mem64[stack + frame.f_x7]
            if t0:32 ~= 6 then
                goto .e4
            end
            addr.near @t0, t_s_tpause_sp
            mem64[stack + frame.f_v27] = t0
            a1 = 4
            goto .eae_m3_go
        .eae_m3_f2:
            t0 = mem64[stack + frame.f_x7]
            if t0:32 ~= 6 then
                goto .e4
            end
            addr.near @t0, t_s_umwait_sp
            mem64[stack + frame.f_v27] = t0
            a1 = 4
            goto .eae_m3_go
        .eae_m3_f3:
            t0 = mem64[stack + frame.f_x7]
            if t0:32 == 5 then
                goto .eae_incssp
            end
            t0 = mem64[stack + frame.f_x7]
            if t0:32 ~= 6 then
                goto .e4
            end
            addr.near @t0, t_s_umonitor_sp
            mem64[stack + frame.f_v27] = t0
            a0 = s_dc
            invoke dec_asize
            if_abi sysv_x64
                mov @a0, @r0
            end
            a1 = a0
            a1 >>= 3
            goto .eae_m3_go
        .eae_incssp:
            addr.near @t0, t_s_incsspd_sp
            mem64[stack + frame.f_v27] = t0
            addr.near @t0, t_s_incsspq_sp
            mem64[stack + frame.f_x8] = t0
            a1 = 4
            t0 = 8
            mem64[stack + frame.f_x9] = t0
            t0 = s_pfx
            t0 &= 0x800
            if t0 ~= 0 then
                t0 = mem64[stack + frame.f_x8]
                mem64[stack + frame.f_v27] = t0
            end
            t0 = s_pfx
            t0 &= 0x800
            if t0 ~= 0 then
                t0 = mem64[stack + frame.f_x9]
                a1 = t0
            end
        .eae_m3_go:
            a0 = s_dc
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a2
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .eae_no66:
            t0 = mem64[stack + frame.f_x7]
            if t0:32 ~= 7 then
                goto .eae_xs
            end
            addr.near @t0, t_s_clf_sp
            mem64[stack + frame.f_v27] = t0
        .eae_clf_go:
            a0 = s_dc
            a1 = 0
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a2
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .eae_xs:
            t0 = mem64[stack + frame.f_x7]
            if t0:32 == 0 then
                goto .eae_mem
            end
            t0 = mem64[stack + frame.f_x7]
            if t0:32 == 1 then
                goto .eae_mem
            end
            t0 = mem64[stack + frame.f_x7]
            if t0:32 == 4 then
                goto .eae_mem
            end
            t0 = mem64[stack + frame.f_x7]
            if t0:32 == 5 then
                goto .eae_mem
            end
            t0 = mem64[stack + frame.f_x7]
            if t0:32 ~= 6 then
                goto .e4
            end
        .eae_mem:
            a0 = s_dc
            a1 = 0
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            a1 &= 7
            mem64[stack + frame.f_stk0] = a2
            addr.near @a4, t_0fae_names
            addr.near @a5, t_0fae64_names
            t0 = s_pfx
            t0 &= 0x800
            if t0 ~= 0 then
                a4 = a5
            end
            a0 = mem64[a4 + a1 * 8]
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .e3_sf:
            a4 += 1
            mem64[s_dc + DC_POS] = a4
            addr.near @a0, t_s_sfence
            invoke sys.out_cstr
            goto .sec_ok
        .e3_lf:
            a4 += 1
            mem64[s_dc + DC_POS] = a4
            addr.near @a0, t_s_lfence
            invoke sys.out_cstr
            goto .sec_ok
        .e3_mf:
            a4 += 1
            mem64[s_dc + DC_POS] = a4
            addr.near @a0, t_s_mfence
            invoke sys.out_cstr
            goto .sec_ok
        .e4:
            a4 = s_op
            a4 &= 240
            if a4 ~= 64 then
                goto .e_jcc
            end
            a0 = s_dc
            a1 = s_osz
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            s_v26 = a1
            mem64[stack + frame.f_v27] = a2
            addr.near @a0, t_s_cmov
            invoke sys.out_cstr
            a4 = s_op
            a4 &= 15
            addr.near @a5, t_cc_names
            a0 = mem64[a5 + a4 * 8]
            invoke sys.out_cstr
            a0 = 32
            invoke sys.out_push_byte
            a0 = s_osz
            a1 = s_v26
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_cstr
            goto .sec_ok
        .e_jcc:
            if a4 ~= 128 then
                goto .e_setcc
            end
            t0 = mem64[s_dc + DC_BITS]
            if t0 ~= 64 then
                goto .ej_1632
            end
            t0 = s_pfx
            t0 &= 8
            if t0 ~= 0 then
                goto .sec_unk
            end
            goto .ej32
        .ej_1632:
            if s_osz == 2 then
                goto .ej16
            end
        .ej32:
            a0 = s_dc
            invoke dec_u32
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_v26 = sext32(a0)
            goto .ej_em
        .ej16:
            a0 = s_dc
            invoke dec_u16
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_v26 = sext16(a0)
        .ej_em:
            a0 = 106
            invoke sys.out_push_byte
            a4 = s_op
            a4 &= 15
            addr.near @a5, t_cc_names
            a0 = mem64[a5 + a4 * 8]
            invoke sys.out_cstr
            addr.near @a0, t_s_near_sp
            invoke sys.out_cstr
            a4 = mem64[s_dc + DC_PC]
            a5 = mem64[s_dc + DC_POS]
            a0 = a4
            a0 += a5
            a0 += s_v26
            t0 = mem64[s_dc + DC_BITS]
            if t0 ~= 16 then
                goto .ej_h
            end
            a0 &= 0xffff
        .ej_h:
            invoke sys.out_hex
            goto .sec_ok
        .e_setcc:
            if a4 ~= 144 then
                goto .e_mzx
            end
            a0 = s_dc
            a1 = 1
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_v27] = a2
            addr.near @a0, t_s_set
            invoke sys.out_cstr
            a4 = s_op
            a4 &= 15
            addr.near @a5, t_cc_names
            a0 = mem64[a5 + a4 * 8]
            invoke sys.out_cstr
            a0 = 32
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_cstr
            goto .sec_ok
        .e_mzx:
            if s_op == 163 then
                goto .e_btr_reg
            end
            if s_op == 171 then
                goto .e_btr_reg
            end
            if s_op == 179 then
                goto .e_btr_reg
            end
            if s_op ~= 187 then
                goto .e_af
            end
        .e_btr_reg:
            a0 = s_dc
            a1 = s_osz
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            a0 = s_pfx
            invoke fmt_pfx
            a4 = s_op
            a4 -= 163
            a4 >>= 3
            addr.near @a5, t_bt_names
            a0 = mem64[a5 + a4 * 8]
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a1
            a0 = a2
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a0 = s_osz
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            goto .sec_ok
        .e_af:
            if s_op == 160 then
                goto .e_push_fs
            end
            if s_op == 161 then
                goto .e_pop_fs
            end
            if s_op == 168 then
                goto .e_push_gs
            end
            if s_op == 169 then
                goto .e_pop_gs
            end
            if s_op == 164 then
                goto .e_shd
            end
            if s_op == 165 then
                goto .e_shd
            end
            if s_op == 172 then
                goto .e_shd
            end
            if s_op == 173 then
                goto .e_shd
            end
            if s_op == 176 then
                goto .e_cx_xadd
            end
            if s_op == 177 then
                goto .e_cx_xadd
            end
            if s_op == 192 then
                goto .e_cx_xadd
            end
            if s_op == 193 then
                goto .e_cx_xadd
            end
            if s_op == 178 then
                goto .e_lss
            end
            if s_op == 180 then
                goto .e_lfs
            end
            if s_op == 181 then
                goto .e_lgs
            end
            if s_op == 185 then
                goto .e_ud1
            end
            if s_op == 255 then
                goto .e_ud0
            end
            goto .e_af_real
        .e_lss:
            addr.near @t0, t_s_lss_sp
            mem64[stack + frame.f_v27] = t0
            goto .e_r_m_2op
        .e_lfs:
            addr.near @t0, t_s_lfs_sp
            mem64[stack + frame.f_v27] = t0
            goto .e_r_m_2op
        .e_lgs:
            addr.near @t0, t_s_lgs_sp
            mem64[stack + frame.f_v27] = t0
        .e_r_m_2op:
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            if a4 >=s a5 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_CODE]
            t0 = mem8[t0 + a4]
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            t0:32 &= 192
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 192 then
                goto .sec_unk
            end
            goto .e_r_rm_2op
        .e_ud1:
            addr.near @t0, t_s_ud1_sp
            mem64[stack + frame.f_v27] = t0
            goto .e_r_rm_2op
        .e_ud0:
            addr.near @t0, t_s_ud0_sp
            mem64[stack + frame.f_v27] = t0
        .e_r_rm_2op:
            a0 = s_dc
            a1 = s_osz
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a2
            a0 = s_osz
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .e_push_fs:
            addr.near @a0, t_s_push_fs
            invoke sys.out_cstr
            goto .sec_ok
        .e_pop_fs:
            addr.near @a0, t_s_pop_fs
            invoke sys.out_cstr
            goto .sec_ok
        .e_push_gs:
            addr.near @a0, t_s_push_gs
            invoke sys.out_cstr
            goto .sec_ok
        .e_pop_gs:
            addr.near @a0, t_s_pop_gs
            invoke sys.out_cstr
            goto .sec_ok
        .e_shd:
            a0 = s_dc
            a1 = s_osz
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            addr.near @a0, t_s_shld_sp
            addr.near @a4, t_s_shrd_sp
            if s_op >=s 172 then
                a0 = a4
            end
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a1
            a0 = a2
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a0 = s_osz
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            t0 = s_op
            t0 &= 1
            if t0 ~= 0 then
                goto .e_shd_cl
            end
            a0 = s_dc
            invoke dec_u8
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            invoke sys.out_hex
            goto .sec_ok
        .e_shd_cl:
            addr.near @a0, t_r_cl
            invoke sys.out_cstr
            goto .sec_ok
        .e_cx_xadd:
            s_v26 = 1
            t0 = s_op
            t0 &= 1
            if t0 ~= 0 then
                s_v26 = s_osz
            end
            a0 = s_dc
            a1 = s_v26
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            a0 = s_pfx
            invoke fmt_pfx
            addr.near @a0, t_s_cmpxchg_sp
            addr.near @a4, t_s_xadd_sp
            if s_op >=s 192 then
                a0 = a4
            end
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a1
            a0 = a2
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a0 = s_v26
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            goto .sec_ok
        .e_af_real:
            if s_op ~= 175 then
                goto .e_b8
            end
            a0 = s_dc
            a1 = s_osz
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            s_v26 = a1
            mem64[stack + frame.f_v27] = a2
            addr.near @a0, t_s_imul_sp
            invoke sys.out_cstr
            a0 = s_osz
            a1 = s_v26
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_cstr
            goto .sec_ok
        .e_b8:
            if s_op ~= 184 then
                goto .e_ba
            end
            a4 = s_pfx
            a4 >>= 1
            a4 &= 3
            if a4 ~= 1 then
                goto .e_ba
            end
            a0 = s_dc
            a1 = s_osz
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            s_v26 = a1
            mem64[stack + frame.f_v27] = a2
            addr.near @a0, t_s_popcnt_sp
            invoke sys.out_cstr
            a0 = s_osz
            a1 = s_v26
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_cstr
            goto .sec_ok
        .e_ba:
            if s_op ~= 186 then
                goto .e_mzx_chk
            end
            a0 = s_dc
            a1 = s_osz
            a2 = 1
            a3 = 1
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            a1 &= 7
            if a1 <s 4 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            a0 = s_dc
            invoke dec_u8
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            a4 = mem64[stack + frame.f_stk0]
            a5 = mem64[stack + frame.f_stk1]
            if a1 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a0
            mem64[stack + frame.f_stk1] = a5
            mem64[stack + frame.f_stk2] = a4
            a0 = s_pfx
            invoke fmt_pfx
            a4 = mem64[stack + frame.f_stk2]
            a4 -= 4
            addr.near @t0, t_bt_names
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            a0 = mem64[t0 + a4 * 8]
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            a5 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a0
            a0 = a5
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_hex
            goto .sec_ok
        .e_mzx_chk:
            if s_op == 182 then
                goto .emzx
            end
            if s_op == 183 then
                goto .emzx
            end
            if s_op == 190 then
                goto .emzx
            end
            if s_op ~= 191 then
                goto .e_bsf
            end
        .emzx:
            a4 = s_op
            a4 &= 1
            a1 = a4
            a1 += 1
            a0 = s_dc
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            s_v26 = a1
            mem64[stack + frame.f_v27] = a2
            addr.near @a0, t_s_movzx_sp
            addr.near @a1, t_s_movsx_sp
            if s_op >=s 190 then
                a0 = a1
            end
            invoke sys.out_cstr
            a0 = s_osz
            a1 = s_v26
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_cstr
            goto .sec_ok
        .e_bsf:
            if s_op == 188 then
                goto .ebsf
            end
            if s_op ~= 189 then
                goto .e_bswap
            end
        .ebsf:
            a4 = s_pfx
            a4 >>= 1
            a4 &= 3
            if a4 == 2 then
                goto .sec_unk
            end
            a0 = s_dc
            a1 = s_osz
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            s_v26 = a1
            mem64[stack + frame.f_v27] = a2
            a4 = s_pfx
            a4 >>= 1
            a4 &= 3
            if a4 == 1 then
                goto .ecnt
            end
            addr.near @a0, t_s_bsf_sp
            addr.near @a1, t_s_bsr_sp
            if s_op == 189 then
                a0 = a1
            end
            goto .ebsf_go
        .ecnt:
            addr.near @a0, t_s_tzcnt_sp
            addr.near @a1, t_s_lzcnt_sp
            if s_op == 189 then
                a0 = a1
            end
        .ebsf_go:
            invoke sys.out_cstr
            a0 = s_osz
            a1 = s_v26
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_cstr
            goto .sec_ok
        .e_bswap:
            if s_op ~= 199 then
                goto .e_bswap_chk
            end
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            if a4 >=s a5 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_CODE]
            t0 = mem8[t0 + a4]
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            t0:32 &= 192
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0:32 == 192 then
                goto .e_c7_reg
            end
            t0 = mem64[stack + frame.f_x6]
            t0:32 >>= 3
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            t0:32 &= 7
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0:32 == 6 then
                goto .e_c7_vm6
            end
            t0 = mem64[stack + frame.f_x7]
            if t0:32 == 7 then
                goto .e_c7_vm7
            end
            t0 = s_pfx
            t0 &= 14
            if t0 ~= 0 then
                goto .e_simd
            end
            t0 = mem64[stack + frame.f_x7]
            if t0:32 == 1 then
                goto .e_c7_cx8
            end
            t0 = mem64[stack + frame.f_x7]
            if t0:32 <s 3 then
                goto .e_simd
            end
            t0 = mem64[stack + frame.f_x7]
            if t0:32 >s 5 then
                goto .e_simd
            end
            goto .e_c7_xsave
        .e_c7_vm6:
            t0 = s_pfx
            t0 >>= 1
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            t0 &= 3
            mem64[stack + frame.f_x8] = t0
            addr.near @t0, t_s_vmxon_sp
            mem64[stack + frame.f_v27] = t0
            t0 = mem64[stack + frame.f_x8]
            if t0 == 1 then
                goto .e_c7_vm_go
            end
            t0 = mem64[stack + frame.f_x8]
            if t0 ~= 0 then
                goto .e_simd
            end
            addr.near @t0, t_s_vmclear_sp
            mem64[stack + frame.f_v27] = t0
            t0 = s_pfx
            t0 &= 8
            if t0 ~= 0 then
                goto .e_c7_vm_go
            end
            addr.near @t0, t_s_vmptrld_sp
            mem64[stack + frame.f_v27] = t0
            goto .e_c7_vm_go
        .e_c7_vm7:
            t0 = s_pfx
            t0 &= 14
            if t0 ~= 0 then
                goto .e_simd
            end
            addr.near @t0, t_s_vmptrst_sp
            mem64[stack + frame.f_v27] = t0
        .e_c7_vm_go:
            a0 = s_dc
            a1 = 8
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a2
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .e_c7_xsave:
            a0 = s_dc
            a1 = 0
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            a1 &= 7
            mem64[stack + frame.f_stk0] = a2
            addr.near @a4, t_0fc7_names
            addr.near @a5, t_0fc764_names
            t0 = s_pfx
            t0 &= 0x800
            if t0 ~= 0 then
                a4 = a5
            end
            a0 = mem64[a4 + a1 * 8]
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .e_c7_cx8:
            a0 = s_dc
            a1 = 8
            a4 = 16
            t0 = s_pfx
            t0 &= 0x800
            if t0 ~= 0 then
                a1 = a4
            end
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a2
            a0 = s_pfx
            invoke fmt_pfx
            addr.near @a0, t_s_cx8b_sp
            addr.near @a4, t_s_cx16b_sp
            t0 = s_pfx
            t0 &= 0x800
            if t0 ~= 0 then
                a0 = a4
            end
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .e_c7_reg:
            t0 = mem64[stack + frame.f_x6]
            t0:32 >>= 3
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            t0:32 &= 7
            mem64[stack + frame.f_x7] = t0
            t0 = s_pfx
            t0 >>= 1
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            t0 &= 3
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            if t0 ~= 1 then
                goto .e_c7_rr
            end
            t0 = mem64[stack + frame.f_x7]
            if t0:32 == 6 then
                goto .e_c7_senduipi
            end
            t0 = mem64[stack + frame.f_x7]
            if t0:32 ~= 7 then
                goto .e_simd
            end
            a0 = s_dc
            a1 = 4
            a4 = 8
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 64 then
                a1 = a4
            end
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a2
            addr.near @a0, t_s_rdpid_sp
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .e_c7_senduipi:
            t0 = mem64[s_dc + DC_BITS]
            if t0 ~= 64 then
                goto .sec_unk
            end
            a0 = s_dc
            a1 = 8
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a2
            addr.near @a0, t_s_senduipi_sp
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .e_c7_rr:
            t0 = s_pfx
            t0 &= 6
            if t0 ~= 0 then
                goto .e_simd
            end
            t0 = mem64[stack + frame.f_x7]
            if t0:32 <s 6 then
                goto .e_simd
            end
            a0 = s_dc
            a1 = s_osz
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            a1 &= 7
            mem64[stack + frame.f_stk0] = a2
            addr.near @a0, t_s_rdrand_sp
            addr.near @a4, t_s_rdseed_sp
            if a1 == 7 then
                a0 = a4
            end
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .e_bswap_chk:
            if s_op <s 200 then
                goto .e_simd
            end
            if s_op >s 207 then
                goto .e_simd
            end
            addr.near @a0, t_s_bswap_sp
            invoke sys.out_cstr
            a4 = s_pfx
            a4 >>= 8
            a0 = s_osz
            a1 = s_op
            a1 &= 7
            t0 = a4
            t0 &= 1
            if t0 == 0 then
                goto .eb_nb
            end
            a1 |= 8
        .eb_nb:
            a2 = 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            goto .sec_ok
        .e_simd:
            s_v26 = 0
            t0 = s_pfx
            t0 &= 8
            if t0 == 0 then
                goto .es_p1
            end
            s_v26 = 1
        .es_p1:
            t0 = s_pfx
            t0 &= 2
            if t0 == 0 then
                goto .es_p2
            end
            s_v26 = 2
        .es_p2:
            t0 = s_pfx
            t0 &= 4
            if t0 == 0 then
                goto .es_m
            end
            s_v26 = 3
        .es_m:
            if s_op == 56 then
                goto .es_m23
            end
            if s_op == 58 then
                goto .es_m23
            end
            a0 = s_dc
            a1 = 1
            a2 = s_v26
            a3 = s_op
            a4 = 0
            invoke x86_simd.disasm_simd_op
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 ~= 0 then
                goto .sec_ok
            end
            goto .sec_unk
        .es_m23:
            a0 = s_dc
            invoke dec_u8
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            a3 = a0
            a1 = 2
            a4 = 3
            if s_op == 58 then
                a1 = a4
            end
            a0 = s_dc
            a2 = s_v26
            a4 = 0
            invoke x86_simd.disasm_simd_op
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 ~= 0 then
                goto .sec_ok
            end
            goto .sec_unk
        .sec_unk:
            r0 = 0
            goto .sec_ret
        .sec_ok:
            r0 = 1
        .sec_ret:
        end
        ret
    end

disasm_1byte_lo:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_dc @ abi.s0, s_op @ abi.s1, s_osz @ abi.s2, s_pfx @ abi.s3, s_v26 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_v23: u64, f_v25: u64, f_v27: u64, f_x6: u64, f_x7: u64, f_x8: u64, f_x9: u64, f_x10: u64, f_x11: u64, f_x12: u64, f_stk0: u64, f_stk1: u64, f_stk2: u64, f_stk3: u64), align 16
            s_dc = a0
            s_op = a1
            s_osz = a2
            mem64[stack + frame.f_v23] = a3
            s_pfx = mem64[s_dc + DC_PFX]
            if s_op >=s 64 then
                goto .not_alu1
            end
            a4 = s_op
            a4 &= 7
            if a4 >s 5 then
                goto .not_alu1
            end
            s_v26 = s_op
            s_v26 >>= 3
            s_v26 &= 7
            t0 = s_op
            t0 &= 7
            mem64[stack + frame.f_v27] = t0
            t0 = mem64[stack + frame.f_v27]
            if t0 >=s 4 then
                goto .alu_acc
            end
            a1 = 1
            t0 = mem64[stack + frame.f_v27]
            t0 &= 1
            if t0 ~= 0 then
                a1 = s_osz
            end
            mem64[stack + frame.f_stk0] = a1
            a0 = s_dc
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            a4 = mem64[stack + frame.f_stk0]
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            mem64[stack + frame.f_stk2] = a4
            a0 = s_pfx
            invoke fmt_pfx
            addr.near @a5, t_alu_names
            a0 = mem64[a5 + s_v26 * 8]
            invoke sys.out_cstr
            s_v26 = mem64[stack + frame.f_stk2]
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            t0 = mem64[stack + frame.f_v27]
            if t0 >=s 2 then
                goto .al_r_rm
            end
            a0 = a2
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            a0 = s_v26
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            goto .sec_ok
        .al_r_rm:
            a0 = s_v26
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            a0 = a2
            invoke sys.out_cstr
            goto .sec_ok
        .alu_acc:
            t0 = mem64[stack + frame.f_v27]
            if t0 >=s 6 then
                goto .not_alu1
            end
            a4 = 1
            t0 = mem64[stack + frame.f_v27]
            if t0 == 5 then
                a4 = s_osz
            end
            a5 = 4
            if a4 == 8 then
            else
                a5 = a4
            end
            a0 = s_dc
            a1 = a5
            mem64[stack + frame.f_stk0] = a4
            invoke dec_imm_n
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            a4 = mem64[stack + frame.f_stk0]
            if a1 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_v27] = a0
            addr.near @a5, t_alu_names
            a0 = mem64[a5 + s_v26 * 8]
            s_v26 = a4
            invoke sys.out_cstr
            a0 = s_v26
            a1 = 0
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            if s_v26 ~= 8 then
                goto .aa_u
            end
            t0 = mem64[stack + frame.f_v27]
            a0 = sext32(t0)
            invoke sys.out_shex
            goto .sec_ok
        .aa_u:
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_hex
            goto .sec_ok
        .not_alu1:
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 64 then
                goto .not_40
            end
            if s_op <s 64 then
                goto .not_40
            end
            if s_op >s 79 then
                goto .not_40
            end
            t0 = s_pfx
            t0 &= 1
            if t0 ~= 0 then
                goto .sec_unk
            end
            addr.near @a0, t_s_inc_sp
            addr.near @a1, t_s_dec_sp
            if s_op >=s 72 then
                a0 = a1
            end
            invoke sys.out_cstr
            a0 = s_osz
            a1 = s_op
            a1 &= 7
            a2 = 0
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            goto .sec_ok
        .not_40:
            if s_op <s 80 then
                goto .not_50
            end
            if s_op >s 95 then
                goto .not_50
            end
            t0 = s_pfx
            t0 &= 1
            if t0 ~= 0 then
                goto .sec_unk
            end
            addr.near @a0, t_s_push_sp
            addr.near @a1, t_s_pop_sp
            if s_op >=s 88 then
                a0 = a1
            end
            invoke sys.out_cstr
            a4 = s_pfx
            a4 >>= 8
            a1 = s_op
            a1 &= 7
            t0 = a4
            t0 &= 1
            if t0 == 0 then
                goto .p5_nb
            end
            a1 |= 8
        .p5_nb:
            t0 = mem64[stack + frame.f_v23]
            a0 = t0
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            goto .sec_ok
        .not_50:
            if s_op == 96 then
                goto .do_pusha
            end
            if s_op == 97 then
                goto .do_popa
            end
            if s_op == 98 then
                goto .do_bound
            end
            if s_op ~= 99 then
                goto .not_63
            end
            t0 = mem64[s_dc + DC_BITS]
            if t0 ~= 64 then
                goto .do_arpl
            end
            a0 = s_dc
            a1 = 4
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            s_v26 = a1
            mem64[stack + frame.f_v27] = a2
            addr.near @a0, t_s_movsxd_sp
            invoke sys.out_cstr
            a0 = s_osz
            a1 = s_v26
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_cstr
            goto .sec_ok
        .do_pusha:
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 64 then
                goto .sec_unk
            end
            addr.near @a0, t_s_pusha
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 16 then
                goto .dpa_16
            end
            addr.near @a4, t_s_pushaw
            if s_osz == 2 then
                a0 = a4
            end
            goto .dpa_em
        .dpa_16:
            addr.near @a4, t_s_pushad
            if s_osz == 4 then
                a0 = a4
            end
        .dpa_em:
            invoke sys.out_cstr
            goto .sec_ok
        .do_popa:
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 64 then
                goto .sec_unk
            end
            addr.near @a0, t_s_popa
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 16 then
                goto .dpo_16
            end
            addr.near @a4, t_s_popaw
            if s_osz == 2 then
                a0 = a4
            end
            goto .dpa_em
        .dpo_16:
            addr.near @a4, t_s_popad
            if s_osz == 4 then
                a0 = a4
            end
            goto .dpa_em
        .do_bound:
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 64 then
                goto .sec_unk
            end
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            if a4 >=s a5 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_CODE]
            t0 = mem8[t0 + a4]
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            t0:32 &= 192
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 192 then
                goto .sec_unk
            end
            a0 = s_dc
            a1 = s_osz
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            addr.near @a0, t_s_bound_sp
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a2
            a0 = s_osz
            a2 = 0
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .do_arpl:
            a0 = s_dc
            a1 = 2
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            addr.near @a0, t_s_arpl_sp
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a1
            a0 = a2
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a0 = 2
            a2 = 0
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            goto .sec_ok
        .not_63:
            if s_op == 105 then
                goto .do_69
            end
            if s_op ~= 107 then
                goto .not_69
            end
        .do_69:
            s_v26 = 1
            if s_op == 107 then
                goto .im_w
            end
            s_v26 = 4
            if s_osz == 8 then
            else
                s_v26 = s_osz
            end
        .im_w:
            a0 = s_dc
            a1 = s_osz
            a2 = 0
            a3 = s_v26
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_v27] = a1
            mem64[stack + frame.f_stk0] = a2
            a0 = s_dc
            a1 = s_v26
            invoke dec_imm_n
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            a4 = mem64[stack + frame.f_stk0]
            if a1 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a0
            mem64[stack + frame.f_stk2] = a4
            addr.near @a0, t_s_imul_sp
            invoke sys.out_cstr
            a0 = s_osz
            t0 = mem64[stack + frame.f_v27]
            a1 = t0
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk2]
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            if s_v26 ~= 1 then
                goto .im_s4
            end
            a0 = sext8(a0)
            goto .im_sh
        .im_s4:
            a0 = sext32(a0)
        .im_sh:
            invoke sys.out_shex
            goto .sec_ok
        .not_69:
            if s_op <s 108 then
                goto .not_6c
            end
            if s_op >s 111 then
                goto .not_6c
            end
            a0 = s_pfx
            invoke fmt_pfx
            if s_op ~= 108 then
                goto .n6c
            end
            addr.near @a0, t_s_insb
            invoke sys.out_cstr
            goto .sec_ok
        .n6c:
            if s_op ~= 109 then
                goto .n6d
            end
            addr.near @a0, t_s_insw
            addr.near @a1, t_s_insd
            if s_osz == 2 then
            else
                a0 = a1
            end
            invoke sys.out_cstr
            goto .sec_ok
        .n6d:
            if s_op ~= 110 then
                goto .n6e
            end
            addr.near @a0, t_s_outsb
            invoke sys.out_cstr
            goto .sec_ok
        .n6e:
            addr.near @a0, t_s_outsw
            addr.near @a1, t_s_outsd
            if s_osz == 2 then
            else
                a0 = a1
            end
            invoke sys.out_cstr
            goto .sec_ok
        .not_6c:
            a4 = s_op
            a4 &= 240
            if a4 ~= 112 then
                goto .not_70
            end
            a0 = s_dc
            invoke dec_u8
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_v26 = sext8(a0)
            a0 = 106
            invoke sys.out_push_byte
            a4 = s_op
            a4 &= 15
            addr.near @a5, t_cc_names
            a0 = mem64[a5 + a4 * 8]
            invoke sys.out_cstr
            addr.near @a0, t_s_short_sp
            invoke sys.out_cstr
            a4 = mem64[s_dc + DC_PC]
            a5 = mem64[s_dc + DC_POS]
            a0 = a4
            a0 += a5
            a0 += s_v26
            t0 = mem64[s_dc + DC_BITS]
            if t0 ~= 16 then
                goto .j7_h
            end
            a0 &= 0xffff
        .j7_h:
            invoke sys.out_hex
            goto .sec_ok
        .not_70:
            if s_op == 128 then
                goto .do_80
            end
            if s_op == 129 then
                goto .do_80
            end
            if s_op == 130 then
                goto .do_82
            end
            if s_op ~= 131 then
                goto .not_80
            end
            goto .do_80
        .do_82:
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 64 then
                goto .sec_unk
            end
        .do_80:
            s_v26 = 1
            if s_op == 128 then
                goto .d80_b
            end
            if s_op == 130 then
                goto .d80_b
            end
            s_v26 = s_osz
        .d80_b:
            t0 = 1
            mem64[stack + frame.f_v27] = t0
            if s_op ~= 129 then
                goto .d80_m
            end
            t0 = 4
            mem64[stack + frame.f_v27] = t0
            if s_v26 == 8 then
                t0 = mem64[stack + frame.f_v27]
                mem64[stack + frame.f_v27] = t0
            else
                mem64[stack + frame.f_v27] = s_v26
            end
        .d80_m:
            a0 = s_dc
            a1 = s_v26
            a2 = 1
            t0 = mem64[stack + frame.f_v27]
            a3 = t0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            a0 = s_dc
            t0 = mem64[stack + frame.f_v27]
            a1 = t0
            invoke dec_imm_n
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            a4 = mem64[stack + frame.f_stk0]
            a5 = mem64[stack + frame.f_stk1]
            if a1 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a0
            mem64[stack + frame.f_stk1] = a5
            mem64[stack + frame.f_stk2] = a4
            a0 = s_pfx
            invoke fmt_pfx
            a4 = mem64[stack + frame.f_stk2]
            a4 &= 7
            addr.near @t0, t_alu_names
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            a0 = mem64[t0 + a4 * 8]
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            a5 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a0
            a0 = a5
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            if s_op ~= 131 then
                goto .d80_u
            end
            a0 = sext8(a0)
            invoke sys.out_shex
            goto .sec_ok
        .d80_u:
            if s_v26 ~= 8 then
                goto .d80_h
            end
            a0 = sext32(a0)
            invoke sys.out_shex
            goto .sec_ok
        .d80_h:
            invoke sys.out_hex
            goto .sec_ok
        .not_80:
            if s_op == 132 then
                goto .do_84
            end
            if s_op == 133 then
                goto .do_84
            end
            if s_op <s 136 then
                goto .not_88
            end
            if s_op <=s 139 then
                goto .do_88
            end
            if s_op == 140 then
                goto .do_8c
            end
            if s_op == 141 then
                goto .do_8d
            end
            if s_op == 142 then
                goto .do_8e
            end
            goto .not_88
        .do_84:
            s_v26 = 1
            t0 = s_op
            t0 &= 1
            if t0 ~= 0 then
                s_v26 = s_osz
            end
            a0 = s_dc
            a1 = s_v26
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            addr.near @a0, t_s_test_sp
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a1
            a0 = a2
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a0 = s_v26
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            goto .sec_ok
        .do_88:
            s_v26 = 1
            t0 = s_op
            t0 &= 1
            if t0 ~= 0 then
                s_v26 = s_osz
            end
            a0 = s_dc
            a1 = s_v26
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            addr.near @a0, t_s_mov_sp
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            if s_op >=s 138 then
                goto .m8a
            end
            a0 = a2
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            a0 = s_v26
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            goto .sec_ok
        .m8a:
            a0 = s_v26
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            a0 = a2
            invoke sys.out_cstr
            goto .sec_ok
        .do_8c:
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            if a4 >=s a5 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_CODE]
            t0 = mem8[t0 + a4]
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            t0:32 &= 192
            mem64[stack + frame.f_x6] = t0
            a1 = 2
            a2 = 1
            t0 = mem64[stack + frame.f_x6]
            if t0:32 ~= 192 then
                goto .d8c_dec
            end
            a1 = s_osz
            a2 = 0
        .d8c_dec:
            a0 = s_dc
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            a1 &= 7
            if a1 >=s 6 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            addr.near @a0, t_s_mov_sp
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a1
            a0 = a2
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            addr.near @a3, t_sreg_names
            a0 = mem64[a3 + a1 * 8]
            invoke sys.out_cstr
            goto .sec_ok
        .do_8e:
            a1 = 2
            t0 = s_pfx
            t0 &= 0x800
            if t0 == 0 then
                goto .d8e_sz
            end
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            if a4 >=s a5 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_CODE]
            t0 = mem8[t0 + a4]
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            t0:32 &= 192
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            if t0:32 ~= 192 then
                goto .d8e_sz
            end
            a1 = 8
        .d8e_sz:
            a0 = s_dc
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            a1 &= 7
            if a1 >=s 6 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            addr.near @a0, t_s_mov_sp
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a2
            addr.near @a3, t_sreg_names
            a0 = mem64[a3 + a1 * 8]
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .do_8d:
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            if a4 >=s a5 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_CODE]
            t0 = mem8[t0 + a4]
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            t0:32 &= 192
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 192 then
                goto .sec_unk
            end
            a0 = s_dc
            a1 = s_osz
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            addr.near @a0, t_s_lea_sp
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a2
            a0 = s_osz
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .not_88:
            if s_op >s 31 then
                goto .chk_68_6a
            end
            a4 = s_op
            a4 &= 7
            if a4 <s 6 then
                goto .chk_68_6a
            end
            t0 = s_pfx
            t0 &= 1
            if t0 ~= 0 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 64 then
                goto .sec_unk
            end
            if s_op == 15 then
                goto .sec_unk
            end
            a5 = s_op
            a5 >>= 3
            addr.near @a0, t_s_push_sp
            addr.near @t0, t_s_pop_sp
            mem64[stack + frame.f_x6] = t0
            t0 = s_op
            t0 &= 1
            if t0 ~= 0 then
                t0 = mem64[stack + frame.f_x6]
                a0 = t0
            end
            mem64[stack + frame.f_stk0] = a5
            invoke sys.out_cstr
            a5 = mem64[stack + frame.f_stk0]
            addr.near @t0, t_sreg_names
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            a0 = mem64[t0 + a5 * 8]
            invoke sys.out_cstr
            goto .sec_ok
        .chk_68_6a:
            if s_op == 39 then
                goto .do_daa
            end
            if s_op == 47 then
                goto .do_das
            end
            if s_op == 55 then
                goto .do_aaa
            end
            if s_op == 63 then
                goto .do_aas
            end
            if s_op == 106 then
                goto .do_6a
            end
            if s_op ~= 104 then
                goto .chk_86_8f
            end
            goto .do_68_go
        .do_daa:
            addr.near @a0, t_s_daa
            goto .do_leg16_z
        .do_das:
            addr.near @a0, t_s_das
            goto .do_leg16_z
        .do_aaa:
            addr.near @a0, t_s_aaa
            goto .do_leg16_z
        .do_aas:
            addr.near @a0, t_s_aas
        .do_leg16_z:
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 64 then
                goto .sec_unk
            end
            invoke sys.out_cstr
            goto .sec_ok
        .do_68_go:
            a1 = 4
            a4 = 2
            if s_osz == 2 then
                a1 = a4
            end
            a0 = s_dc
            invoke dec_imm_n
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_v26 = a0
            addr.near @a0, t_s_push_sp
            invoke sys.out_cstr
            a0 = s_v26
            invoke sys.out_hex
            goto .sec_ok
        .do_6a:
            a0 = s_dc
            invoke dec_u8
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_v26 = sext8(a0)
            addr.near @a0, t_s_push_sp
            invoke sys.out_cstr
            a0 = s_v26
            invoke sys.out_shex
            goto .sec_ok
        .chk_86_8f:
            if s_op == 134 then
                goto .do_86
            end
            if s_op ~= 135 then
                goto .chk_8f
            end
        .do_86:
            s_v26 = 1
            if s_op == 135 then
                s_v26 = s_osz
            end
            a0 = s_dc
            a1 = s_v26
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            a0 = s_pfx
            invoke fmt_pfx
            addr.near @a0, t_s_xchg_sp
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a1
            a0 = a2
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a0 = s_v26
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            goto .sec_ok
        .chk_8f:
            if s_op ~= 143 then
                goto .chk_90_97
            end
            a0 = s_dc
            t0 = mem64[stack + frame.f_v23]
            a1 = t0
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            a1 &= 7
            if a1 ~= 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a2
            addr.near @a0, t_s_pop_sp
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .chk_90_97:
            r0 = 2
            goto .sec_ret
        .sec_unk:
            r0 = 0
            goto .sec_ret
        .sec_ok:
            r0 = 1
        .sec_ret:
        end
        ret
    end

disasm_1byte_hi:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_dc @ abi.s0, s_op @ abi.s1, s_osz @ abi.s2, s_pfx @ abi.s3, s_v26 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_v23: u64, f_v25: u64, f_v27: u64, f_x6: u64, f_x7: u64, f_x8: u64, f_x9: u64, f_x10: u64, f_x11: u64, f_x12: u64, f_stk0: u64, f_stk1: u64), align 16
            s_dc = a0
            s_op = a1
            s_osz = a2
            mem64[stack + frame.f_v23] = a3
            s_pfx = mem64[s_dc + DC_PFX]
            if s_op <s 144 then
                goto .n90
            end
            if s_op >s 151 then
                goto .n90
            end
            if s_op ~= 144 then
                goto .do_xchg_90
            end
            t0 = s_pfx
            t0 &= 0x100
            if t0 ~= 0 then
                goto .do_xchg_90
            end
            a4 = s_pfx
            a4 >>= 1
            a4 &= 3
            addr.near @a0, t_s_nop
            addr.near @a1, t_s_pause
            if a4 == 1 then
                a0 = a1
            end
            invoke sys.out_cstr
            goto .sec_ok
        .do_xchg_90:
            addr.near @a0, t_s_xchg_sp
            invoke sys.out_cstr
            a0 = s_osz
            a1 = 0
            a2 = 0
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = s_osz
            a1 = s_op
            a1 &= 7
            t0 = s_pfx
            t0 &= 0x100
            if t0 == 0 then
                goto .x90_nb
            end
            a1 |= 8
        .x90_nb:
            a2 = 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            goto .sec_ok
        .n90:
            if s_op ~= 152 then
                goto .n98
            end
            addr.near @a0, t_s_cbw
            if s_osz == 2 then
                goto .out_cstr_ok
            end
            addr.near @a0, t_s_cwde
            if s_osz == 4 then
                goto .out_cstr_ok
            end
            addr.near @a0, t_s_cdqe
            goto .out_cstr_ok
        .n98:
            if s_op ~= 153 then
                goto .n99
            end
            addr.near @a0, t_s_cwd
            if s_osz == 2 then
                goto .out_cstr_ok
            end
            addr.near @a0, t_s_cdq
            if s_osz == 4 then
                goto .out_cstr_ok
            end
            addr.near @a0, t_s_cqo
            goto .out_cstr_ok
        .n99:
            if s_op ~= 156 then
                goto .n9c
            end
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 16 then
                goto .n9c_16
            end
            addr.near @a0, t_s_pushfw
            if s_osz == 2 then
                goto .out_cstr_ok
            end
            addr.near @a0, t_s_pushf
            goto .out_cstr_ok
        .n9c_16:
            addr.near @a0, t_s_pushfd
            if s_osz == 4 then
                goto .out_cstr_ok
            end
            addr.near @a0, t_s_pushf
            goto .out_cstr_ok
        .n9c:
            if s_op ~= 157 then
                goto .n9d
            end
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 16 then
                goto .n9d_16
            end
            addr.near @a0, t_s_popfw
            if s_osz == 2 then
                goto .out_cstr_ok
            end
            addr.near @a0, t_s_popf
            goto .out_cstr_ok
        .n9d_16:
            addr.near @a0, t_s_popfd
            if s_osz == 4 then
                goto .out_cstr_ok
            end
            addr.near @a0, t_s_popf
            goto .out_cstr_ok
        .n9d:
            if s_op ~= 158 then
                goto .n9e
            end
            addr.near @a0, t_s_sahf
            goto .out_cstr_ok
        .n9e:
            if s_op ~= 159 then
                goto .n9f
            end
            addr.near @a0, t_s_lahf
        .out_cstr_ok:
            invoke sys.out_cstr
            goto .sec_ok
        .n9f:
            if s_op ~= 154 then
                goto .n9a
            end
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 64 then
                goto .sec_unk
            end
            goto .do_far_ptr
        .n9a:
            if s_op <s 160 then
                goto .na4_chk
            end
            if s_op >s 163 then
                goto .na4_chk
            end
            a0 = s_dc
            invoke dec_asize
            if_abi sysv_x64
                mov @a0, @r0
            end
            a1 = a0
            a1 >>= 3
            a0 = s_dc
            invoke dec_imm_n
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_v25] = a0
            s_v26 = 1
            t0 = s_op
            t0 &= 1
            if t0 ~= 0 then
                s_v26 = s_osz
            end
            addr.near @a0, t_s_mov_sp
            addr.near @a4, t_s_movabs_sp
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 64 then
                a0 = a4
            end
            invoke sys.out_cstr
            t0 = s_op
            t0 &= 2
            if t0 ~= 0 then
                goto .moffs_st
            end
            a0 = s_v26
            a1 = 0
            a2 = 0
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = s_pfx
            a1 = mem64[stack + frame.f_v25]
            invoke emit_moffs_mem
            goto .sec_ok
        .moffs_st:
            a0 = s_pfx
            a1 = mem64[stack + frame.f_v25]
            invoke emit_moffs_mem
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = s_v26
            a1 = 0
            a2 = 0
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            goto .sec_ok
        .na4_chk:
            if s_op ~= 164 then
                goto .na4
            end
            a0 = s_pfx
            invoke fmt_pfx
            addr.near @a0, t_s_movsb
            invoke sys.out_cstr
            goto .sec_ok
        .na4:
            if s_op ~= 165 then
                goto .na5
            end
            a0 = s_pfx
            invoke fmt_pfx
            addr.near @a0, t_s_movsw
            if s_osz == 2 then
                goto .out_cstr_ok
            end
            addr.near @a0, t_s_movsd
            if s_osz == 4 then
                goto .out_cstr_ok
            end
            addr.near @a0, t_s_movsq
            goto .out_cstr_ok
        .na5:
            if s_op ~= 166 then
                goto .na6
            end
            a0 = s_pfx
            invoke fmt_pfx
            addr.near @a0, t_s_cmpsb
            goto .out_cstr_ok
        .na6:
            if s_op ~= 167 then
                goto .na7
            end
            a0 = s_pfx
            invoke fmt_pfx
            addr.near @a0, t_s_cmpsw
            if s_osz == 2 then
                goto .out_cstr_ok
            end
            addr.near @a0, t_s_cmpsd
            if s_osz == 4 then
                goto .out_cstr_ok
            end
            addr.near @a0, t_s_cmpsq
            goto .out_cstr_ok
        .na7:
            if s_op == 168 then
                goto .do_a8
            end
            if s_op ~= 169 then
                goto .na9
            end
        .do_a8:
            s_v26 = 1
            if s_op == 169 then
                s_v26 = s_osz
            end
            t0 = 4
            mem64[stack + frame.f_v27] = t0
            if s_v26 == 8 then
                t0 = mem64[stack + frame.f_v27]
                mem64[stack + frame.f_v27] = t0
            else
                mem64[stack + frame.f_v27] = s_v26
            end
            a0 = s_dc
            t0 = mem64[stack + frame.f_v27]
            a1 = t0
            invoke dec_imm_n
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_v25] = a0
            addr.near @a0, t_s_test_sp
            invoke sys.out_cstr
            a0 = s_v26
            a1 = 0
            a2 = 0
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            t0 = mem64[stack + frame.f_v25]
            a0 = t0
            invoke sys.out_hex
            goto .sec_ok
        .na9:
            if s_op ~= 170 then
                goto .naa
            end
            a0 = s_pfx
            invoke fmt_pfx
            addr.near @a0, t_s_stosb
            invoke sys.out_cstr
            goto .sec_ok
        .naa:
            if s_op ~= 171 then
                goto .nab
            end
            a0 = s_pfx
            invoke fmt_pfx
            addr.near @a0, t_s_stosw
            if s_osz == 2 then
                goto .out_cstr_ok
            end
            addr.near @a0, t_s_stosd
            if s_osz == 4 then
                goto .out_cstr_ok
            end
            addr.near @a0, t_s_stosq
            goto .out_cstr_ok
        .nab:
            if s_op ~= 172 then
                goto .nac
            end
            a0 = s_pfx
            invoke fmt_pfx
            addr.near @a0, t_s_lodsb
            invoke sys.out_cstr
            goto .sec_ok
        .nac:
            if s_op ~= 173 then
                goto .nad
            end
            a0 = s_pfx
            invoke fmt_pfx
            addr.near @a0, t_s_lodsw
            if s_osz == 2 then
                goto .out_cstr_ok
            end
            addr.near @a0, t_s_lodsd
            if s_osz == 4 then
                goto .out_cstr_ok
            end
            addr.near @a0, t_s_lodsq
            goto .out_cstr_ok
        .nad:
            if s_op ~= 174 then
                goto .nae
            end
            a0 = s_pfx
            invoke fmt_pfx
            addr.near @a0, t_s_scasb
            goto .out_cstr_ok
        .nae:
            if s_op ~= 175 then
                goto .naf
            end
            a0 = s_pfx
            invoke fmt_pfx
            addr.near @a0, t_s_scasw
            if s_osz == 2 then
                goto .out_cstr_ok
            end
            addr.near @a0, t_s_scasd
            if s_osz == 4 then
                goto .out_cstr_ok
            end
            addr.near @a0, t_s_scasq
            goto .out_cstr_ok
        .naf:
            if s_op ~= 194 then
                goto .nc2
            end
            a0 = s_dc
            invoke dec_u16
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_v26 = a0
            addr.near @a0, t_s_ret_sp
            invoke sys.out_cstr
            a0 = s_v26
            invoke sys.out_hex
            goto .sec_ok
        .nc2:
            if s_op ~= 195 then
                goto .nc3
            end
            addr.near @a0, t_s_ret
            invoke sys.out_cstr
            goto .sec_ok
        .nc3:
            if s_op == 196 then
                goto .do_les
            end
            if s_op == 197 then
                goto .do_lds
            end
            if s_op == 212 then
                goto .do_aam_d
            end
            if s_op == 213 then
                goto .do_aad_d
            end
            if s_op == 214 then
                goto .do_salc_d
            end
            if s_op == 215 then
                goto .do_xlat_d
            end
            goto .nc3_c8
        .do_les:
            addr.near @t0, t_s_les_sp
            mem64[stack + frame.f_v27] = t0
            goto .do_lseg16
        .do_lds:
            addr.near @t0, t_s_lds_sp
            mem64[stack + frame.f_v27] = t0
        .do_lseg16:
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 64 then
                goto .sec_unk
            end
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            if a4 >=s a5 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_CODE]
            t0 = mem8[t0 + a4]
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            t0:32 &= 192
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            if t0:32 == 192 then
                goto .sec_unk
            end
            a0 = s_dc
            a1 = s_osz
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a2
            a0 = s_osz
            a2 = 0
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .do_aam_d:
            addr.near @t0, t_s_aam
            mem64[stack + frame.f_v27] = t0
            goto .do_aamd_go
        .do_aad_d:
            addr.near @t0, t_s_aad
            mem64[stack + frame.f_v27] = t0
        .do_aamd_go:
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 64 then
                goto .sec_unk
            end
            a0 = s_dc
            invoke dec_u8
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_v26 = a0
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_cstr
            if s_v26 == 10 then
                goto .sec_ok
            end
            a0 = 32
            invoke sys.out_push_byte
            a0 = s_v26
            invoke sys.out_hex
            goto .sec_ok
        .do_salc_d:
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 64 then
                goto .sec_unk
            end
            addr.near @a0, t_s_salc
            invoke sys.out_cstr
            goto .sec_ok
        .do_xlat_d:
            addr.near @a0, t_s_xlatb
            invoke sys.out_cstr
            goto .sec_ok
        .nc3_c8:
            if s_op ~= 200 then
                goto .nc8
            end
            a0 = s_dc
            invoke dec_u16
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_v26 = a0
            a0 = s_dc
            invoke dec_u8
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_v27] = a0
            addr.near @a0, t_s_enter_sp
            invoke sys.out_cstr
            a0 = s_v26
            invoke sys.out_hex
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_hex
            goto .sec_ok
        .nc8:
            if s_op ~= 201 then
                goto .nc9
            end
            addr.near @a0, t_s_leave
            invoke sys.out_cstr
            goto .sec_ok
        .nc9:
            if s_op ~= 202 then
                goto .nca
            end
            a0 = s_dc
            invoke dec_u16
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_v26 = a0
            addr.near @a0, t_s_retf_sp
            addr.near @a1, t_s_retfq_sp
            t0 = s_pfx
            t0 &= 0x800
            if t0 ~= 0 then
                a0 = a1
            end
            invoke sys.out_cstr
            a0 = s_v26
            invoke sys.out_hex
            goto .sec_ok
        .nca:
            if s_op ~= 203 then
                goto .ncb
            end
            addr.near @a0, t_s_retf
            addr.near @a1, t_s_retfq
            t0 = s_pfx
            t0 &= 0x800
            if t0 ~= 0 then
                a0 = a1
            end
            invoke sys.out_cstr
            goto .sec_ok
        .ncb:
            if s_op ~= 204 then
                goto .ncc
            end
            addr.near @a0, t_s_int3
            invoke sys.out_cstr
            goto .sec_ok
        .ncc:
            if s_op ~= 206 then
                goto .nce
            end
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 64 then
                goto .sec_unk
            end
            addr.near @a0, t_s_into
            invoke sys.out_cstr
            goto .sec_ok
        .nce:
            if s_op ~= 207 then
                goto .ncf
            end
            t0 = s_pfx
            t0 &= 0x800
            if t0 ~= 0 then
                goto .ncf_q
            end
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 16 then
                goto .ncf_16
            end
            if s_osz ~= 2 then
                goto .ncf_def
            end
            addr.near @a0, t_s_iretw
            invoke sys.out_cstr
            goto .sec_ok
        .ncf_16:
            if s_osz ~= 4 then
                goto .ncf_def
            end
            addr.near @a0, t_s_iretd
            invoke sys.out_cstr
            goto .sec_ok
        .ncf_q:
            addr.near @a0, t_s_iretq
            invoke sys.out_cstr
            goto .sec_ok
        .ncf_def:
            addr.near @a0, t_s_iret
            invoke sys.out_cstr
            goto .sec_ok
        .ncf:
            if s_op ~= 241 then
                goto .nf1
            end
            addr.near @a0, t_s_icebp
            invoke sys.out_cstr
            goto .sec_ok
        .nf1:
            if s_op ~= 244 then
                goto .nf4
            end
            addr.near @a0, t_s_hlt
            invoke sys.out_cstr
            goto .sec_ok
        .nf4:
            if s_op ~= 245 then
                goto .nf5
            end
            addr.near @a0, t_s_cmc
            invoke sys.out_cstr
            goto .sec_ok
        .nf5:
            if s_op == 246 then
                goto .do_f6
            end
            if s_op ~= 247 then
                goto .nf7
            end
        .do_f6:
            s_v26 = 1
            if s_op == 247 then
                s_v26 = s_osz
            end
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            if a4 >=s a5 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_CODE]
            t0 = mem8[t0 + a4]
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            t0:32 >>= 3
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            t0:32 &= 7
            mem64[stack + frame.f_x7] = t0
            t0 = 0
            mem64[stack + frame.f_v27] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0:32 >s 1 then
                goto .f6_ni
            end
            t0 = 4
            mem64[stack + frame.f_v27] = t0
            if s_v26 == 8 then
                t0 = mem64[stack + frame.f_v27]
                mem64[stack + frame.f_v27] = t0
            else
                mem64[stack + frame.f_v27] = s_v26
            end
        .f6_ni:
            a0 = s_dc
            a1 = s_v26
            a2 = 1
            t0 = mem64[stack + frame.f_v27]
            a3 = t0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            a1 &= 7
            if a1 >s 1 then
                goto .f6_unary
            end
            mem64[stack + frame.f_stk0] = a2
            a0 = s_dc
            t0 = mem64[stack + frame.f_v27]
            a1 = t0
            invoke dec_imm_n
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            a4 = mem64[stack + frame.f_stk0]
            if a1 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_v25] = a0
            mem64[stack + frame.f_stk0] = a4
            addr.near @a0, t_s_test_sp
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            t0 = mem64[stack + frame.f_v25]
            a0 = t0
            invoke sys.out_hex
            goto .sec_ok
        .f6_unary:
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            if a1 <=s 3 then
                goto .f6_lk
            end
            t0 = s_pfx
            t0 &= 1
            if t0 ~= 0 then
                goto .f6_lk_bad
            end
            goto .f6_nl
        .f6_lk_bad:
            goto .sec_unk
        .f6_lk:
            a0 = s_pfx
            invoke fmt_pfx
        .f6_nl:
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a2
            addr.near @a4, t_g3_names
            a0 = mem64[a4 + a1 * 8]
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .nf7:
            if s_op ~= 248 then
                goto .nf8
            end
            addr.near @a0, t_s_clc
            invoke sys.out_cstr
            goto .sec_ok
        .nf8:
            if s_op ~= 249 then
                goto .nf9
            end
            addr.near @a0, t_s_stc
            invoke sys.out_cstr
            goto .sec_ok
        .nf9:
            if s_op ~= 250 then
                goto .nfa
            end
            addr.near @a0, t_s_cli
            invoke sys.out_cstr
            goto .sec_ok
        .nfa:
            if s_op ~= 251 then
                goto .nfb
            end
            addr.near @a0, t_s_sti
            invoke sys.out_cstr
            goto .sec_ok
        .nfb:
            if s_op ~= 252 then
                goto .nfc
            end
            addr.near @a0, t_s_cld
            invoke sys.out_cstr
            goto .sec_ok
        .nfc:
            if s_op ~= 253 then
                goto .nfd
            end
            addr.near @a0, t_s_std
            invoke sys.out_cstr
            goto .sec_ok
        .nfd:
            if s_op <s 176 then
                goto .not_b0
            end
            if s_op >s 191 then
                goto .not_b0
            end
            t0 = s_pfx
            t0 &= 1
            if t0 ~= 0 then
                goto .sec_unk
            end
            s_v26 = 1
            if s_op >=s 184 then
                s_v26 = s_osz
            end
            a0 = s_dc
            a1 = s_v26
            invoke dec_imm_n
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_v27] = a0
            addr.near @a0, t_s_mov_sp
            invoke sys.out_cstr
            a4 = s_pfx
            a4 >>= 8
            a1 = s_op
            a1 &= 7
            t0 = a4
            t0 &= 1
            if t0 == 0 then
                goto .mb_nb
            end
            a1 |= 8
        .mb_nb:
            a0 = s_v26
            a2 = s_pfx
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_hex
            goto .sec_ok
        .not_b0:
            if s_op == 192 then
                goto .do_sh
            end
            if s_op == 193 then
                goto .do_sh
            end
            if s_op <s 208 then
                goto .not_sh
            end
            if s_op >s 211 then
                goto .not_sh
            end
        .do_sh:
            t0 = s_pfx
            t0 &= 1
            if t0 ~= 0 then
                goto .sec_unk
            end
            s_v26 = 1
            t0 = s_op
            t0 &= 1
            if t0 ~= 0 then
                s_v26 = s_osz
            end
            a3 = 0
            a3 = 0
            if s_op <=s 193 then
                a3 = 1
            end
            a0 = s_dc
            a1 = s_v26
            a2 = 1
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            a1 &= 7
            if a1 == 6 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            addr.near @a4, t_sh_names
            a0 = mem64[a4 + a1 * 8]
            invoke sys.out_cstr
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            a0 = a2
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            if s_op <=s 193 then
                goto .dsh_ib
            end
            if s_op <=s 209 then
                goto .dsh_1
            end
            addr.near @a0, t_s_cl
            invoke sys.out_cstr
            goto .sec_ok
        .dsh_1:
            a0 = 49
            invoke sys.out_push_byte
            goto .sec_ok
        .dsh_ib:
            a0 = s_dc
            invoke dec_u8
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            invoke sys.out_hex
            goto .sec_ok
        .not_sh:
            if s_op == 155 then
                goto .do_x87
            end
            if s_op <s 216 then
                goto .not_x87
            end
            if s_op >s 223 then
                goto .not_x87
            end
        .do_x87:
            a0 = s_dc
            a1 = s_op
            invoke x86_x87.disasm_x87
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 ~= 0 then
                goto .sec_ok
            end
            goto .sec_unk
        .not_x87:
            if s_op == 198 then
                goto .do_c6
            end
            if s_op ~= 199 then
                goto .not_c6
            end
        .do_c6:
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            if a4 >=s a5 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_CODE]
            t0 = mem8[t0 + a4]
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            if t0:32 ~= 248 then
                goto .do_c6_mov
            end
            a4 += 1
            mem64[s_dc + DC_POS] = a4
            if s_op == 199 then
                goto .do_xbegin_d
            end
            a0 = s_dc
            invoke dec_u8
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_v26 = a0
            addr.near @a0, t_s_xabort_sp
            invoke sys.out_cstr
            a0 = s_v26
            invoke sys.out_hex
            goto .sec_ok
        .do_xbegin_d:
            if s_osz == 2 then
                goto .dxb_16
            end
            a0 = s_dc
            invoke dec_u32
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_v26 = sext32(a0)
            goto .dxb_out
        .dxb_16:
            a0 = s_dc
            invoke dec_u16
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_v26 = sext16(a0)
        .dxb_out:
            addr.near @a0, t_s_xbegin_sp
            invoke sys.out_cstr
            a4 = mem64[s_dc + DC_PC]
            a5 = mem64[s_dc + DC_POS]
            a0 = a4
            a0 += a5
            a0 += s_v26
            if s_osz ~= 2 then
                goto .dxb_h
            end
            a0 &= 0xffff
        .dxb_h:
            invoke sys.out_hex
            goto .sec_ok
        .do_c6_mov:
            s_v26 = 1
            if s_op == 199 then
                s_v26 = s_osz
            end
            t0 = 4
            mem64[stack + frame.f_v27] = t0
            if s_v26 == 8 then
                t0 = mem64[stack + frame.f_v27]
                mem64[stack + frame.f_v27] = t0
            else
                mem64[stack + frame.f_v27] = s_v26
            end
            a0 = s_dc
            a1 = s_v26
            a2 = 1
            t0 = mem64[stack + frame.f_v27]
            a3 = t0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            a1 &= 7
            if a1 ~= 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a2
            a0 = s_dc
            t0 = mem64[stack + frame.f_v27]
            a1 = t0
            invoke dec_imm_n
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            a4 = mem64[stack + frame.f_stk0]
            if a1 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a0
            mem64[stack + frame.f_stk1] = a4
            addr.near @a0, t_s_mov_sp
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            a4 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a0
            a0 = a4
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            if s_v26 ~= 8 then
                goto .dc6_u
            end
            a0 = sext32(a0)
            invoke sys.out_shex
            goto .sec_ok
        .dc6_u:
            invoke sys.out_hex
            goto .sec_ok
        .not_c6:
            if s_op ~= 205 then
                goto .not_cd
            end
            a0 = s_dc
            invoke dec_u8
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_v26 = a0
            addr.near @a0, t_s_int_sp
            invoke sys.out_cstr
            a0 = s_v26
            invoke sys.out_hex
            goto .sec_ok
        .not_cd:
            if s_op == 228 then
                goto .do_in_imm
            end
            if s_op == 229 then
                goto .do_in_imm
            end
            if s_op == 230 then
                goto .do_out_imm
            end
            if s_op == 231 then
                goto .do_out_imm
            end
            if s_op == 236 then
                goto .do_in_dx
            end
            if s_op == 237 then
                goto .do_in_dx
            end
            if s_op == 238 then
                goto .do_out_dx
            end
            if s_op ~= 239 then
                goto .not_inout
            end
        .do_out_dx:
            addr.near @a0, t_s_out_dx
            invoke sys.out_cstr
            goto .io_ax_name
        .do_in_dx:
            addr.near @a0, t_s_in_sp
            invoke sys.out_cstr
            a0 = 1
            if s_op ~= 237 then
                goto .ind_ax
            end
            a0 = s_osz
            if a0 ~= 8 then
                goto .ind_ax
            end
            a0 = 4
        .ind_ax:
            a1 = 0
            a2 = 0
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm_dx
            invoke sys.out_cstr
            goto .sec_ok
        .do_in_imm:
            a0 = s_dc
            invoke dec_u8
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_v26 = a0
            addr.near @a0, t_s_in_sp
            invoke sys.out_cstr
            a0 = 1
            if s_op ~= 229 then
                goto .ini_ax
            end
            a0 = s_osz
            if a0 ~= 8 then
                goto .ini_ax
            end
            a0 = 4
        .ini_ax:
            a1 = 0
            a2 = 0
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            a0 = s_v26
            invoke sys.out_hex
            goto .sec_ok
        .do_out_imm:
            a0 = s_dc
            invoke dec_u8
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_v26 = a0
            addr.near @a0, t_s_out_sp
            invoke sys.out_cstr
            a0 = s_v26
            invoke sys.out_hex
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
        .io_ax_name:
            a0 = 1
            t0 = s_op
            t0 &= 1
            if t0 == 0 then
                goto .io_ax_p
            end
            a0 = s_osz
            if a0 ~= 8 then
                goto .io_ax_p
            end
            a0 = 4
        .io_ax_p:
            a1 = 0
            a2 = 0
            invoke gp_name
            if_abi sysv_x64
                mov @a0, @r0
            end
            invoke sys.out_cstr
            goto .sec_ok
        .not_inout:
            if s_op <s 224 then
                goto .not_lp_dis
            end
            if s_op >s 227 then
                goto .not_lp_dis
            end
            a0 = s_dc
            invoke dec_u8
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_v26 = sext8(a0)
            if s_op == 227 then
                goto .dis_jcxz
            end
            addr.near @a0, t_s_loopne_sp
            if s_op == 224 then
                goto .dis_lp_out
            end
            addr.near @a0, t_s_loope_sp
            if s_op == 225 then
                goto .dis_lp_out
            end
            addr.near @a0, t_s_loop_sp
            goto .dis_lp_out
        .dis_jcxz:
            a0 = s_dc
            invoke dec_asize
            if_abi sysv_x64
                mov @a0, @r0
            end
            addr.near @a4, t_s_jcxz_sp
            if a0 == 16 then
                goto .dis_jcxz_s
            end
            addr.near @a4, t_s_jecxz_sp
            if a0 == 32 then
                goto .dis_jcxz_s
            end
            addr.near @a4, t_s_jrcxz_sp
        .dis_jcxz_s:
            a0 = a4
        .dis_lp_out:
            invoke sys.out_cstr
            a4 = mem64[s_dc + DC_PC]
            a5 = mem64[s_dc + DC_POS]
            a0 = a4
            a0 += a5
            a0 += s_v26
            t0 = mem64[s_dc + DC_BITS]
            if t0 ~= 16 then
                goto .dis_lp_h
            end
            a0 &= 0xffff
        .dis_lp_h:
            invoke sys.out_hex
            goto .sec_ok
        .not_lp_dis:
            if s_op ~= 234 then
                goto .chk_e8_e9
            end
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 64 then
                goto .sec_unk
            end
        .do_far_ptr:
            a0 = s_dc
            a1 = s_osz
            invoke dec_imm_n
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_v26 = a0
            a0 = s_dc
            invoke dec_u16
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            mem64[stack + frame.f_v27] = a0
            addr.near @a0, t_s_jmp_sp
            addr.near @a1, t_s_call_sp
            if s_op == 154 then
                a0 = a1
            end
            invoke sys.out_cstr
            t0 = mem64[s_dc + DC_BITS]
            a4 = t0
            a4 >>= 3
            if s_osz == a4 then
                goto .fp_no_sz
            end
            addr.near @a0, t_sz_w
            addr.near @a1, t_sz_d
            if s_osz == 4 then
                a0 = a1
            end
            invoke sys.out_cstr
        .fp_no_sz:
            t0 = mem64[stack + frame.f_v27]
            a0 = t0
            invoke sys.out_hex
            a0 = 58
            invoke sys.out_push_byte
            a0 = s_v26
            invoke sys.out_hex
            goto .sec_ok
        .chk_e8_e9:
            if s_op == 232 then
                goto .do_e8
            end
            if s_op == 233 then
                goto .do_e8
            end
            if s_op ~= 235 then
                goto .not_e8
            end
            a0 = s_dc
            invoke dec_u8
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_v26 = sext8(a0)
            addr.near @a0, t_s_jmps_sp
            invoke sys.out_cstr
            a4 = mem64[s_dc + DC_PC]
            a5 = mem64[s_dc + DC_POS]
            a0 = a4
            a0 += a5
            a0 += s_v26
            t0 = mem64[s_dc + DC_BITS]
            if t0 ~= 16 then
                goto .jeb_h
            end
            a0 &= 0xffff
        .jeb_h:
            invoke sys.out_hex
            goto .sec_ok
        .do_e8:
            t0 = mem64[s_dc + DC_BITS]
            if t0 ~= 64 then
                goto .de8_1632
            end
            t0 = s_pfx
            t0 &= 8
            if t0 ~= 0 then
                goto .sec_unk
            end
            goto .de8_32
        .de8_1632:
            if s_osz == 2 then
                goto .de8_16
            end
        .de8_32:
            a0 = s_dc
            invoke dec_u32
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_v26 = sext32(a0)
            goto .de8_em
        .de8_16:
            a0 = s_dc
            invoke dec_u16
            if_abi sysv_x64
                mov @a0, @r0
                mov @a1, @r1
            end
            if a1 == 0 then
                goto .sec_unk
            end
            s_v26 = sext16(a0)
        .de8_em:
            addr.near @a0, t_s_call_sp
            addr.near @a1, t_s_jmpn_sp
            if s_op == 233 then
                a0 = a1
            end
            invoke sys.out_cstr
            a4 = mem64[s_dc + DC_PC]
            a5 = mem64[s_dc + DC_POS]
            a0 = a4
            a0 += a5
            a0 += s_v26
            t0 = mem64[s_dc + DC_BITS]
            if t0 ~= 16 then
                goto .de8_h
            end
            a0 &= 0xffff
        .de8_h:
            invoke sys.out_hex
            goto .sec_ok
        .not_e8:
            if s_op ~= 254 then
                goto .not_fe
            end
            a0 = s_dc
            a1 = 1
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            a1 &= 7
            if a1 >u 1 then
                goto .sec_unk
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            a0 = s_pfx
            invoke fmt_pfx
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
            mem64[stack + frame.f_stk0] = a2
            addr.near @a0, t_s_inc_sp
            addr.near @a4, t_s_dec_sp
            if a1 == 1 then
                a0 = a4
            end
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .not_fe:
            if s_op ~= 255 then
                goto .sec_unk
            end
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            if a4 >=s a5 then
                goto .sec_unk
            end
            t0 = mem64[s_dc + DC_CODE]
            t0 = mem8[t0 + a4]
            mem64[stack + frame.f_x6] = t0
            t0 = mem64[stack + frame.f_x6]
            t0:32 >>= 3
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            t0:32 &= 7
            mem64[stack + frame.f_x7] = t0
            t0 = mem64[stack + frame.f_x7]
            if t0:32 == 3 then
                goto .ff_far
            end
            t0 = mem64[stack + frame.f_x7]
            if t0:32 == 5 then
                goto .ff_far
            end
            t0 = mem64[stack + frame.f_v23]
            a1 = t0
            t0 = mem64[stack + frame.f_x7]
            if t0:32 <=u 1 then
                a1 = s_osz
            end
            a0 = s_dc
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            a1 &= 7
            if a1 >u 1 then
                goto .ff_nlock
            end
            mem64[stack + frame.f_stk0] = a1
            mem64[stack + frame.f_stk1] = a2
            a0 = s_pfx
            invoke fmt_pfx
            a1 = mem64[stack + frame.f_stk0]
            a2 = mem64[stack + frame.f_stk1]
        .ff_nlock:
            addr.near @a0, t_s_inc_sp
            if a1 == 0 then
                goto .ff_em
            end
            addr.near @a0, t_s_dec_sp
            if a1 == 1 then
                goto .ff_em
            end
            addr.near @a0, t_s_call_sp
            if a1 == 2 then
                goto .ff_em
            end
            addr.near @a0, t_s_jmp_sp
            if a1 == 4 then
                goto .ff_em
            end
            addr.near @a0, t_s_push_sp
            if a1 ~= 6 then
                goto .sec_unk
            end
        .ff_em:
            mem64[stack + frame.f_stk0] = a2
            invoke sys.out_cstr
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .ff_far:
            t0 = mem64[stack + frame.f_x6]
            t0:32 &= 192
            mem64[stack + frame.f_x8] = t0
            t0 = mem64[stack + frame.f_x8]
            if t0:32 == 192 then
                goto .sec_unk
            end
            a0 = s_dc
            a1 = 0
            a2 = 0
            a3 = 0
            invoke decode_modrm_str
            if_abi sysv_x64
                mov @a0, @r0
            end
            if a0 == 0 then
                goto .sec_unk
            end
            a1 &= 7
            mem64[stack + frame.f_stk0] = a2
            addr.near @a0, t_s_call_far
            addr.near @a4, t_s_jmp_far
            if a1 == 5 then
                a0 = a4
            end
            invoke sys.out_cstr
            if s_osz ~= 8 then
                goto .fff_n8
            end
            addr.near @a0, t_sz_q
            invoke sys.out_cstr
            goto .fff_mem
        .fff_n8:
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 16 then
                goto .fff_16
            end
            if s_osz ~= 2 then
                goto .fff_mem
            end
            addr.near @a0, t_sz_d
            invoke sys.out_cstr
            goto .fff_mem
        .fff_16:
            if s_osz ~= 4 then
                goto .fff_mem
            end
            addr.near @a0, t_sz_f
            invoke sys.out_cstr
        .fff_mem:
            a0 = mem64[stack + frame.f_stk0]
            invoke sys.out_cstr
            goto .sec_ok
        .sec_unk:
            r0 = 0
            goto .sec_ret
        .sec_ok:
            r0 = 1
        .sec_ret:
        end
        ret
    end

// ---- Disassemble One Instruction ----
// disasm_one(code, len, pc, bits) -> consumed_bytes (appends to ST_OUT_BUF)
disasm_one:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_dc @ abi.s0, s_code @ abi.s1, s_bits @ abi.s2, s_op @ abi.s3, s_osz @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_dc: u8[48], f_rb: u64, f_osz64: u64, f_p0: u64, f_p1: u64, f_p2: u64), align 16
            addr_stack @s_dc, frame.f_dc
            mem64[s_dc + DC_CODE] = a0
            mem64[s_dc + DC_LEN] = a1
            t0 = 0
            mem64[s_dc + DC_POS] = t0
            mem64[s_dc + DC_PC] = a2
            mem64[s_dc + DC_BITS] = a3
            mem64[s_dc + DC_PFX] = t0
            s_code = a0
            s_bits = a3
            t0 = mem64[state + kyogre.ST_OUT_LEN]
            mem64[stack + frame.f_rb] = t0

            // Parse legacy prefixes
        .pfx_l:
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            if a4 >=s a5 then
                goto .unk
            end
            t0 = mem8[s_code + a4]
            t1 = mem64[s_dc + DC_PFX]
            if t0 == 0xf0 then
                t1 |= 1
            elseif t0 == 0xf3 then
                t1 &= -7
                t1 |= 2
            elseif t0 == 0xf2 then
                t1 &= -7
                t1 |= 4
            elseif t0 == 0x66 then
                t1 |= 8
            elseif t0 == 0x67 then
                t1 |= 16
            elseif t0 == 0x26 then
                a0 = 1
                goto .p_seg
            elseif t0 == 0x2e then
                a0 = 2
                goto .p_seg
            elseif t0 == 0x36 then
                a0 = 3
                goto .p_seg
            elseif t0 == 0x3e then
                a0 = 4
                goto .p_seg
            elseif t0 == 0x64 then
                a0 = 5
                goto .p_seg
            elseif t0 == 0x65 then
                a0 = 6
                goto .p_seg
            else
                goto .pfx_done
            end
            goto .p_eat
        .p_seg:
            movi @a1, 0xffffffffff00ffff
            t1 &= a1
            a0 <<= 16
            t1 |= a0
        .p_eat:
            mem64[s_dc + DC_PFX] = t1
            a4 += 1
            mem64[s_dc + DC_POS] = a4
            goto .pfx_l

        .pfx_done:
            // VEX prefix (C5 / C4) or EVEX (62) when no lock/rep/66 present
            t1 = mem64[s_dc + DC_PFX]
            t0 = t1
            t0 &= 0x0f
            if t0 ~= 0 then
                goto .chk_rex
            end
            a4 = mem64[s_dc + DC_POS]
            a5 = mem64[s_dc + DC_LEN]
            if a4 >=s a5 then
                goto .unk
            end
            t0 = mem8[s_code + a4]
            if t0 == 0xc5 then
                a0 = a4
                a0 += 1
                if a0 >=s a5 then
                    goto .chk_rex
                end
                a1 = mem8[s_code + a0]      // b1
                if s_bits ~= 64 then
                    a2 = a1
                    a2 &= 0xc0
                    if a2 ~= 0xc0 then
                        goto .chk_rex
                    end
                end
                a4 += 2
                mem64[s_dc + DC_POS] = a4
                t1 |= 0x1000000             // is_vex (1<<24)
                t1 |= 0x10000000            // map = 1 (1<<28)
                a2 = a1
                a2 &= 3                     // pp
                a2 <<= 34
                t1 |= a2
                a2 = a1
                a2 >>= 2
                a2 &= 1                     // L
                a2 <<= 36
                t1 |= a2
                a2:32 = a1:32
                a2:32 = ~a2:32
                a2:32 >>= 3
                a2 &= 15                    // vvvv
                a2 <<= 40
                t1 |= a2
                if s_bits == 64 then
                    t1 |= 0x20              // has_rex
                    a2 = a1
                    a2 &= 0x80
                    if a2 == 0 then
                        t1 |= 0x400         // REX.R (4<<8)
                    end
                end
                mem64[s_dc + DC_PFX] = t1
                goto .get_op
            end
            if t0 == 0x62 then
                goto .chk_evex
            end
            if t0 == 0xc4 then
                a0 = a4
                a0 += 2
                if a0 >=s a5 then
                    goto .chk_rex
                end
                a3 = a4
                a3 += 1
                a1 = mem8[s_code + a3]      // b1
                a2 = mem8[s_code + a0]      // b2
                if s_bits ~= 64 then
                    a3 = a1
                    a3 &= 0xc0
                    if a3 ~= 0xc0 then
                        goto .chk_rex
                    end
                end
                a4 += 3
                mem64[s_dc + DC_POS] = a4
                t1 |= 0x1000000             // is_vex
                a3 = a1
                a3 &= 31                    // map
                a3 <<= 28
                t1 |= a3
                a3 = a2
                a3 &= 3                     // pp
                a3 <<= 34
                t1 |= a3
                a3 = a2
                a3 >>= 2
                a3 &= 1                     // L
                a3 <<= 36
                t1 |= a3
                a0 = a2
                a0 >>= 7
                a0 &= 1                     // W
                a3 = a0
                a3 <<= 37
                t1 |= a3
                a3:32 = a2:32
                a3:32 = ~a3:32
                a3:32 >>= 3
                a3 &= 15                    // vvvv
                a3 <<= 40
                t1 |= a3
                if s_bits == 64 then
                    t1 |= 0x20              // has_rex
                    a3 = 0
                    t0 = a1
                    t0 &= 0x80
                    if t0 == 0 then
                        a3 |= 4             // R
                    end
                    t0 = a1
                    t0 &= 0x40
                    if t0 == 0 then
                        a3 |= 2             // X
                    end
                    t0 = a1
                    t0 &= 0x20
                    if t0 == 0 then
                        a3 |= 1             // B
                    end
                    if a0 ~= 0 then
                        a3 |= 8             // W
                    end
                    a3 <<= 8
                    t1 |= a3
                end
                mem64[s_dc + DC_PFX] = t1
                goto .get_op
            end
            goto .chk_rex

        .chk_evex:
            if s_bits ~= 64 then
                goto .chk_rex
            end
            a0 = a4
            a0 += 4
            if a0 >=s a5 then
                goto .unk
            end
            a0 = a4
            a0 += 1
            a1 = mem8[s_code + a0]          // P0
            a0 += 1
            a2 = mem8[s_code + a0]          // P1
            a0 += 1
            a3 = mem8[s_code + a0]          // P2
            // Verify fixed EVEX bits: (P0 & 0x0c)==0, (P1 & 0x04)==4
            t0 = a1
            t0 &= 0x0c
            if t0 ~= 0 then
                goto .unk
            end
            t0 = a2
            t0 &= 4
            if t0 == 0 then
                goto .unk
            end
            // Require mm==1, LL==2 (512-bit), unmasked (z=0, b=0, aaa=0)
            t0 = a1
            t0 &= 3
            if t0 ~= 1 then
                goto .unk
            end
            t0 = a3
            t0 >>= 5
            t0 &= 3
            if t0 ~= 2 then
                goto .unk
            end
            t0 = 0x97
            t0 &= a3
            if t0 ~= 0 then
                goto .unk
            end
            a4 += 4
            mem64[s_dc + DC_POS] = a4
            a0 = 0
            t0 = a1
            t0 &= 0x80
            if t0 == 0 then
                a0 |= 4
            end
            t0 = a1
            t0 &= 0x40
            if t0 == 0 then
                a0 |= 2
            end
            t0 = a1
            t0 &= 0x20
            if t0 == 0 then
                a0 |= 1
            end
            t0 = a2
            t0 &= 0x80
            if t0 ~= 0 then
                a0 |= 8
            end
            t1 |= 0x20
            t1 |= 0x2000000                 // evex_disp8_64 (1<<25)
            a0 <<= 8
            t1 |= a0
            mem64[s_dc + DC_PFX] = t1
            a0 = s_dc
            invoke disasm_evex
            if r0 ~= 0 then
                goto .ok
            end
            goto .unk

        .chk_rex:
            if s_bits == 64 then
                a4 = mem64[s_dc + DC_POS]
                a5 = mem64[s_dc + DC_LEN]
                if a4 >=s a5 then
                    goto .unk
                end
                t0 = mem8[s_code + a4]
                t1 = t0
                t1 &= 0xf0
                if t1 == 0x40 then
                    t1 = mem64[s_dc + DC_PFX]
                    t1 |= 0x20              // has_rex
                    t0 <<= 8
                    t1 |= t0
                    mem64[s_dc + DC_PFX] = t1
                    a4 += 1
                    mem64[s_dc + DC_POS] = a4
                end
            end

        .get_op:
            a0 = s_dc
            invoke dec_u8
            if r1 == 0 then
                goto .unk
            end
            s_op = r0
            a0 = s_dc
            a1 = 0
            invoke dec_osize
            s_osz = r0
            a0 = s_dc
            a1 = 1
            invoke dec_osize
            mem64[stack + frame.f_osz64] = r0

            // VEX instructions
            t0 = mem64[s_dc + DC_PFX]
            t0 &= 0x1000000                 // bit 24: is_vex
            if t0 ~= 0 then
                a0 = s_dc
                a1 = s_op
                invoke disasm_vex
                if r0 ~= 0 then
                    goto .ok
                end
                goto .unk
            end

            // Two-byte 0F
            if s_op == 0x0f then
                a0 = s_dc
                a1 = s_osz
                a2 = mem64[stack + frame.f_osz64]
                invoke disasm_0f
                if r0 ~= 0 then
                    goto .ok
                end
                goto .unk
            end

            // One-byte opcodes
            a0 = s_dc
            a1 = s_op
            a2 = s_osz
            a3 = mem64[stack + frame.f_osz64]
            invoke disasm_1byte_lo
            if r0 == 1 then
                goto .ok
            end
            if r0 == 0 then
                goto .unk
            end
            a0 = s_dc
            a1 = s_op
            a2 = s_osz
            a3 = mem64[stack + frame.f_osz64]
            invoke disasm_1byte_hi
            if r0 ~= 0 then
                goto .ok
            end

        .unk:
            t0 = mem64[stack + frame.f_rb]
            mem64[state + kyogre.ST_OUT_LEN] = t0
            addr.near @a0, t_s_byte_sp
            invoke sys.out_cstr
            a0 = mem8[s_code]
            invoke sys.out_hex
            r0 = 1
            goto .ret
        .ok:
            r0 = mem64[s_dc + DC_POS]
        .ret:
        end
        ret
    end

// ---- disasm_buffer(code, len) ----
disasm_buffer:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0
        let s_code @ abi.s0, s_len @ abi.s1, s_org @ abi.s2, s_src @ abi.s3, s_off @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_bits: u64), align 16
            s_code = a0
            s_len = a1
            s_org = mem64[state + kyogre.ST_ORG]
            s_src = mem64[state + kyogre.ST_DIS_SRC]
            t0 = mem64[state + kyogre.ST_DIS_BITS]
            mem64[stack + frame.f_bits] = t0

            if s_src ~= 0 then
                addr.near @a0, t_s_bits_sp
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_bits]
                invoke sys.out_dec
                a0 = 10
                invoke sys.out_push_byte
                if s_org ~= 0 then
                    addr.near @a0, t_s_org_sp
                    invoke sys.out_cstr
                    a0 = s_org
                    invoke sys.out_hex
                    a0 = 10
                    invoke sys.out_push_byte
                end
                a0 = 10
                invoke sys.out_push_byte
            end

            s_off = 0
            while s_off <s s_len do
                if s_src == 0 then
                    a0 = s_org
                    a0 += s_off
                    a1 = 8
                    invoke sys.out_hex_pad
                    addr.near @a0, t_s_col2
                    invoke sys.out_cstr
                else
                    a0 = 9
                    invoke sys.out_push_byte
                end
                a0 = s_code
                a0 += s_off
                a1 = s_len
                a1 -= s_off
                a2 = s_org
                a2 += s_off
                a3 = mem64[stack + frame.f_bits]
                invoke disasm_one
                s_off += r0
                a0 = 10
                invoke sys.out_push_byte
            end
        end
        ret
    end

// ---- Disassembler String Tables ----
t_s_bits_sp:   byte "bits ",0
t_s_org_sp:    byte "org ",0
t_s_col2:      byte ":  ",0
t_s_byte_sp:   byte "byte ",0
t_s_cm:        byte ", ",0
t_s_plus:      byte " + ",0
t_s_minus:     byte " - ",0
t_s_rel_sp:    byte "rel ",0
t_s_lock_sp:   byte "lock ",0
t_s_rep_sp:    byte "rep ",0
t_s_repne_sp:  byte "repne ",0
t_s_short_sp:  byte " short ",0
t_s_near_sp:   byte " near ",0
t_s_jmps_sp:   byte "jmp short ",0
t_s_jmpn_sp:   byte "jmp near ",0
t_s_jmp_sp:    byte "jmp ",0
t_s_call_sp:   byte "call ",0
t_s_mov_sp:    byte "mov ",0
t_s_lea_sp:    byte "lea ",0
t_s_test_sp:   byte "test ",0
t_s_imul_sp:   byte "imul ",0
t_s_movzx_sp:  byte "movzx ",0
t_s_movsx_sp:  byte "movsx ",0
t_s_movsxd_sp: byte "movsxd ",0
t_s_bsf_sp:    byte "bsf ",0
t_s_bsr_sp:    byte "bsr ",0
t_s_bswap_sp:  byte "bswap ",0
t_s_cmov:      byte "cmov",0
t_s_set:       byte "set",0
t_s_push_sp:   byte "push ",0
t_s_pop_sp:    byte "pop ",0
t_s_inc_sp:    byte "inc ",0
t_s_dec_sp:    byte "dec ",0
t_s_int_sp:    byte "int ",0
t_s_nop:       byte "nop",0
t_s_hlt:       byte "hlt",0
t_s_ret:       byte "ret",0
t_s_retf:      byte "retf",0
t_s_leave:     byte "leave",0
t_s_int3:      byte "int3",0
t_s_cli:       byte "cli",0
t_s_sti:       byte "sti",0
t_s_cld:       byte "cld",0
t_s_std:       byte "std",0
t_s_movsb:     byte "movsb",0
t_s_stosb:     byte "stosb",0
t_s_stosw:     byte "stosw",0
t_s_stosd:     byte "stosd",0
t_s_lodsb:     byte "lodsb",0
t_s_cpuid:     byte "cpuid",0
t_s_rdtsc:     byte "rdtsc",0
t_s_ud2:       byte "ud2",0
t_s_syscall:   byte "syscall",0
t_s_xgetbv:    byte "xgetbv",0
t_s_lfence:    byte "lfence",0
t_s_mfence:    byte "mfence",0
t_s_sfence:    byte "sfence",0
t_s_mm:        byte "mm",0
t_s_cl:        byte "cl",0
t_s_in_sp:     byte "in ",0
t_s_out_sp:    byte "out ",0
t_s_out_dx:    byte "out dx, ",0
t_s_cm_dx:     byte ", dx",0
t_s_insb:      byte "insb",0
t_s_insw:      byte "insw",0
t_s_insd:      byte "insd",0
t_s_outsb:     byte "outsb",0
t_s_outsw:     byte "outsw",0
t_s_outsd:     byte "outsd",0
t_s_pause:     byte "pause",0
t_s_into:      byte "into",0
t_s_iret:      byte "iret",0
t_s_iretw:     byte "iretw",0
t_s_iretd:     byte "iretd",0
t_s_iretq:     byte "iretq",0
t_s_icebp:     byte "icebp",0
t_s_wrmsr:     byte "wrmsr",0
t_s_rdmsr:     byte "rdmsr",0
t_s_rdpmc:     byte "rdpmc",0
t_s_rdtscp:    byte "rdtscp",0
t_s_wbinvd:    byte "wbinvd",0
t_s_invd:      byte "invd",0
t_s_clts:      byte "clts",0
t_s_swapgs:    byte "swapgs",0
t_s_sysret:    byte "sysret",0
t_s_sysretq:   byte "sysretq",0
t_s_sysenter:  byte "sysenter",0
t_s_sysexit:   byte "sysexit",0
t_s_sysexitq:  byte "sysexitq",0
t_s_xsetbv:    byte "xsetbv",0
t_s_lar_sp:    byte "lar ",0
t_s_lsl_sp:    byte "lsl ",0
t_0f00_0:      byte "sldt ",0
t_0f00_1:      byte "str ",0
t_0f00_2:      byte "lldt ",0
t_0f00_3:      byte "ltr ",0
t_0f00_4:      byte "verr ",0
t_0f00_5:      byte "verw ",0
t_0f01_0:      byte "sgdt ",0
t_0f01_1:      byte "sidt ",0
t_0f01_2:      byte "lgdt ",0
t_0f01_3:      byte "lidt ",0
t_0f01_7:      byte "invlpg ",0
t_fg_0:        byte "rdfsbase ",0
t_fg_1:        byte "rdgsbase ",0
t_fg_2:        byte "wrfsbase ",0
t_fg_3:        byte "wrgsbase ",0
t_s_retf_sp:   byte "retf ",0
t_s_retfq:     byte "retfq",0
t_s_retfq_sp:  byte "retfq ",0
t_s_jmp_far:   byte "jmp far ",0
t_s_call_far:  byte "call far ",0
t_ae_0:        byte "fxsave ",0
t_ae_1:        byte "fxrstor ",0
t_ae_4:        byte "xsave ",0
t_ae_5:        byte "xrstor ",0
t_ae_6:        byte "xsaveopt ",0
t_ae64_0:      byte "fxsave64 ",0
t_ae64_1:      byte "fxrstor64 ",0
t_ae64_4:      byte "xsave64 ",0
t_ae64_5:      byte "xrstor64 ",0
t_ae64_6:      byte "xsaveopt64 ",0
t_c7_3:        byte "xrstors ",0
t_c7_4:        byte "xsavec ",0
t_c7_5:        byte "xsaves ",0
t_c764_3:      byte "xrstors64 ",0
t_c764_4:      byte "xsavec64 ",0
t_c764_5:      byte "xsaves64 ",0
t_s_crc32_sp:  byte "crc32 ",0
t_s_popcnt_sp: byte "popcnt ",0
t_s_lzcnt_sp:  byte "lzcnt ",0
t_s_tzcnt_sp:  byte "tzcnt ",0
t_bt_0:        byte "bt ",0
t_bt_1:        byte "bts ",0
t_bt_2:        byte "btr ",0
t_bt_3:        byte "btc ",0
t_s_zmm:       byte "zmm",0
t_s_kmovw:     byte "kmovw ",0
t_s_kmovq:     byte "kmovq ",0
t_s_vmovdqu64: byte "vmovdqu64 ",0
t_s_vmovdqu32: byte "vmovdqu32 ",0
t_s_vmovdqa64: byte "vmovdqa64 ",0
t_s_vmovdqa32: byte "vmovdqa32 ",0
t_s_vmovups:   byte "vmovups ",0
t_s_vmovaps:   byte "vmovaps ",0
t_s_nop_sp:    byte "nop ",0
t_s_movbe_sp:  byte "movbe ",0
t_s_push_fs:   byte "push fs",0
t_s_pop_fs:    byte "pop fs",0
t_s_push_gs:   byte "push gs",0
t_s_pop_gs:    byte "pop gs",0
t_s_shld_sp:   byte "shld ",0
t_s_shrd_sp:   byte "shrd ",0
t_s_cmpxchg_sp: byte "cmpxchg ",0
t_s_xadd_sp:   byte "xadd ",0
t_s_cx8b_sp:   byte "cmpxchg8b ",0
t_s_cx16b_sp:  byte "cmpxchg16b ",0
t_s_rdrand_sp: byte "rdrand ",0
t_s_rdseed_sp: byte "rdseed ",0
t_s_xchg_sp:   byte "xchg ",0
t_s_cbw:       byte "cbw",0
t_s_cwde:      byte "cwde",0
t_s_cdqe:      byte "cdqe",0
t_s_cwd:       byte "cwd",0
t_s_cdq:       byte "cdq",0
t_s_cqo:       byte "cqo",0
t_s_pushf:     byte "pushf",0
t_s_popf:      byte "popf",0
t_s_pushfw:    byte "pushfw",0
t_s_popfw:     byte "popfw",0
t_s_pushfd:    byte "pushfd",0
t_s_popfd:     byte "popfd",0
t_s_sahf:      byte "sahf",0
t_s_lahf:      byte "lahf",0
t_s_movsw:     byte "movsw",0
t_s_movsd:     byte "movsd",0
t_s_movsq:     byte "movsq",0
t_s_cmpsb:     byte "cmpsb",0
t_s_cmpsw:     byte "cmpsw",0
t_s_cmpsd:     byte "cmpsd",0
t_s_cmpsq:     byte "cmpsq",0
t_s_stosq:     byte "stosq",0
t_s_lodsw:     byte "lodsw",0
t_s_lodsd:     byte "lodsd",0
t_s_lodsq:     byte "lodsq",0
t_s_scasb:     byte "scasb",0
t_s_scasw:     byte "scasw",0
t_s_scasd:     byte "scasd",0
t_s_scasq:     byte "scasq",0
t_s_ret_sp:    byte "ret ",0
t_s_enter_sp:  byte "enter ",0
t_s_cmc:       byte "cmc",0
t_s_clc:       byte "clc",0
t_s_stc:       byte "stc",0
t_s_not_sp:    byte "not ",0
t_s_neg_sp:    byte "neg ",0
t_s_mul_sp:    byte "mul ",0
t_s_div_sp:    byte "div ",0
t_s_idiv_sp:   byte "idiv ",0
t_s_loopne_sp: byte "loopne ",0
t_s_loope_sp:  byte "loope ",0
t_s_loop_sp:   byte "loop ",0
t_s_jcxz_sp:   byte "jcxz ",0
t_s_jecxz_sp:  byte "jecxz ",0
t_s_jrcxz_sp:  byte "jrcxz ",0
t_s_andn_sp:   byte "andn ",0
t_s_bextr_sp:  byte "bextr ",0
t_s_blsi_sp:   byte "blsi ",0
t_s_blsmsk_sp: byte "blsmsk ",0
t_s_blsr_sp:   byte "blsr ",0
t_s_bzhi_sp:   byte "bzhi ",0
t_s_mulx_sp:   byte "mulx ",0
t_s_pdep_sp:   byte "pdep ",0
t_s_pext_sp:   byte "pext ",0
t_s_rorx_sp:   byte "rorx ",0
t_s_sarx_sp:   byte "sarx ",0
t_s_shlx_sp:   byte "shlx ",0
t_s_shrx_sp:   byte "shrx ",0
t_s_adcx_sp:   byte "adcx ",0
t_s_adox_sp:   byte "adox ",0
t_s_invpcid_sp: byte "invpcid ",0
t_s_smsw_sp:   byte "smsw ",0
t_s_lmsw_sp:   byte "lmsw ",0
t_s_monitor:   byte "monitor",0
t_s_mwait:     byte "mwait",0
t_s_clac:      byte "clac",0
t_s_stac:      byte "stac",0
t_s_endbr64:   byte "endbr64",0
t_s_endbr32:   byte "endbr32",0
t_s_clf_sp:    byte "clflush ",0
t_s_clfo_sp:   byte "clflushopt ",0
t_s_clwb_sp:   byte "clwb ",0
t_s_lss_sp:    byte "lss ",0
t_s_lfs_sp:    byte "lfs ",0
t_s_lgs_sp:    byte "lgs ",0
t_s_ud1_sp:    byte "ud1 ",0
t_s_ud0_sp:    byte "ud0 ",0
t_s_rdpid_sp:  byte "rdpid ",0
t_s_pusha:     byte "pusha",0
t_s_popa:      byte "popa",0
t_s_pushaw:    byte "pushaw",0
t_s_popaw:     byte "popaw",0
t_s_pushad:    byte "pushad",0
t_s_popad:     byte "popad",0
t_s_bound_sp:  byte "bound ",0
t_s_arpl_sp:   byte "arpl ",0
t_s_daa:       byte "daa",0
t_s_das:       byte "das",0
t_s_aaa:       byte "aaa",0
t_s_aas:       byte "aas",0
t_s_movabs_sp: byte "movabs ",0
t_s_les_sp:    byte "les ",0
t_s_lds_sp:    byte "lds ",0
t_s_aam:       byte "aam",0
t_s_aad:       byte "aad",0
t_s_salc:      byte "salc",0
t_s_xlatb:     byte "xlatb",0
t_s_vmxon_sp:     byte "vmxon ",0
t_s_vmxoff:       byte "vmxoff",0
t_s_vmclear_sp:   byte "vmclear ",0
t_s_vmptrld_sp:   byte "vmptrld ",0
t_s_vmptrst_sp:   byte "vmptrst ",0
t_s_vmread_sp:    byte "vmread ",0
t_s_vmwrite_sp:   byte "vmwrite ",0
t_s_vmlaunch:     byte "vmlaunch",0
t_s_vmresume:     byte "vmresume",0
t_s_vmcall:       byte "vmcall",0
t_s_vmfunc:       byte "vmfunc",0
t_s_invept_sp:    byte "invept ",0
t_s_invvpid_sp:   byte "invvpid ",0
t_s_vmrun:        byte "vmrun",0
t_s_vmload:       byte "vmload",0
t_s_vmsave:       byte "vmsave",0
t_s_vmmcall:      byte "vmmcall",0
t_s_stgi:         byte "stgi",0
t_s_clgi:         byte "clgi",0
t_s_skinit:       byte "skinit",0
t_s_invlpga:      byte "invlpga",0
t_s_xbegin_sp:    byte "xbegin ",0
t_s_xend:         byte "xend",0
t_s_xabort_sp:    byte "xabort ",0
t_s_xtest:        byte "xtest",0
t_s_incsspd_sp:   byte "incsspd ",0
t_s_incsspq_sp:   byte "incsspq ",0
t_s_rdsspd_sp:    byte "rdsspd ",0
t_s_rdsspq_sp:    byte "rdsspq ",0
t_s_saveprevssp:  byte "saveprevssp",0
t_s_rstorssp_sp:  byte "rstorssp ",0
t_s_wrssd_sp:     byte "wrssd ",0
t_s_wrssq_sp:     byte "wrssq ",0
t_s_wrussd_sp:    byte "wrussd ",0
t_s_wrussq_sp:    byte "wrussq ",0
t_s_setssbsy:     byte "setssbsy",0
t_s_clrssbsy_sp:  byte "clrssbsy ",0
t_s_rdpkru:       byte "rdpkru",0
t_s_wrpkru:       byte "wrpkru",0
t_s_wbnoinvd:     byte "wbnoinvd",0
t_s_rsm:          byte "rsm",0
t_s_serialize:    byte "serialize",0
t_s_movdiri_sp:   byte "movdiri ",0
t_s_movdir64b_sp: byte "movdir64b ",0
t_s_enqcmd_sp:    byte "enqcmd ",0
t_s_enqcmds_sp:   byte "enqcmds ",0
t_s_umonitor_sp:  byte "umonitor ",0
t_s_umwait_sp:    byte "umwait ",0
t_s_tpause_sp:    byte "tpause ",0
t_s_getsec:       byte "getsec",0
t_s_invlpgb:      byte "invlpgb",0
t_s_tlbsync:      byte "tlbsync",0
t_s_rdpru:        byte "rdpru",0
t_s_mcommit:      byte "mcommit",0
t_s_clzero:       byte "clzero",0
t_s_monitorx:     byte "monitorx",0
t_s_mwaitx:       byte "mwaitx",0
t_s_hreset_sp:    byte "hreset ",0
t_s_uiret:        byte "uiret",0
t_s_testui:       byte "testui",0
t_s_clui:         byte "clui",0
t_s_stui:         byte "stui",0
t_s_senduipi_sp:  byte "senduipi ",0
align 8
t_0f01_fix_tbl:
    qword 0xc1, t_s_vmcall,   0xc2, t_s_vmlaunch, 0xc3, t_s_vmresume, 0xc4, t_s_vmxoff
    qword 0xc8, t_s_monitor,  0xc9, t_s_mwait,    0xca, t_s_clac,     0xcb, t_s_stac
    qword 0xd0, t_s_xgetbv,   0xd1, t_s_xsetbv,   0xd4, t_s_vmfunc,   0xd5, t_s_xend
    qword 0xd6, t_s_xtest,    0xd8, t_s_vmrun,    0xd9, t_s_vmmcall,  0xda, t_s_vmload
    qword 0xdb, t_s_vmsave,   0xdc, t_s_stgi,     0xdd, t_s_clgi,     0xde, t_s_skinit
    qword 0xdf, t_s_invlpga,  0xe8, t_s_serialize,0xee, t_s_rdpkru,   0xef, t_s_wrpkru
    qword 0xf8, t_s_swapgs,   0xf9, t_s_rdtscp,   0xfa, t_s_monitorx, 0xfb, t_s_mwaitx
    qword 0xfc, t_s_clzero,   0xfd, t_s_rdpru,    0xfe, t_s_invlpgb,  0xff, t_s_tlbsync
    qword 0, 0
t_g3_names:    qword 0,0,t_s_not_sp,t_s_neg_sp,t_s_mul_sp,t_s_imul_sp,t_s_div_sp,t_s_idiv_sp
t_bt_names:    qword t_bt_0,t_bt_1,t_bt_2,t_bt_3
t_0f00_names:  qword t_0f00_0,t_0f00_1,t_0f00_2,t_0f00_3,t_0f00_4,t_0f00_5
t_0f01_names:  qword t_0f01_0,t_0f01_1,t_0f01_2,t_0f01_3,0,0,0,t_0f01_7
t_fsgs_names:  qword t_fg_0,t_fg_1,t_fg_2,t_fg_3
t_0fae_names:  qword t_ae_0,t_ae_1,0,0,t_ae_4,t_ae_5,t_ae_6,0
t_0fae64_names: qword t_ae64_0,t_ae64_1,0,0,t_ae64_4,t_ae64_5,t_ae64_6,0
t_0fc7_names:  qword 0,0,0,t_c7_3,t_c7_4,t_c7_5,0,0
t_0fc764_names: qword 0,0,0,t_c764_3,t_c764_4,t_c764_5,0,0
t_sz_b:        byte "byte ",0
t_sz_w:        byte "word ",0
t_sz_d:        byte "dword ",0
t_sz_q:        byte "qword ",0
t_sz_f:        byte "fword ",0
t_sz_o:        byte "oword ",0
t_sz_y:        byte "yword ",0
t_sz_t:        byte "tword ",0

t_r_al: byte "al",0
t_r_cl: byte "cl",0
t_r_dl: byte "dl",0
t_r_bl: byte "bl",0
t_r_ah: byte "ah",0
t_r_ch: byte "ch",0
t_r_dh: byte "dh",0
t_r_bh: byte "bh",0
t_r_spl: byte "spl",0
t_r_bpl: byte "bpl",0
t_r_sil: byte "sil",0
t_r_dil: byte "dil",0
t_r_r8b: byte "r8b",0
t_r_r9b: byte "r9b",0
t_r_r10b: byte "r10b",0
t_r_r11b: byte "r11b",0
t_r_r12b: byte "r12b",0
t_r_r13b: byte "r13b",0
t_r_r14b: byte "r14b",0
t_r_r15b: byte "r15b",0
t_r_ax: byte "ax",0
t_r_cx: byte "cx",0
t_r_dx: byte "dx",0
t_r_bx: byte "bx",0
t_r_sp: byte "sp",0
t_r_bp: byte "bp",0
t_r_si: byte "si",0
t_r_di: byte "di",0
t_r_r8w: byte "r8w",0
t_r_r9w: byte "r9w",0
t_r_r10w: byte "r10w",0
t_r_r11w: byte "r11w",0
t_r_r12w: byte "r12w",0
t_r_r13w: byte "r13w",0
t_r_r14w: byte "r14w",0
t_r_r15w: byte "r15w",0
t_r_eax: byte "eax",0
t_r_ecx: byte "ecx",0
t_r_edx: byte "edx",0
t_r_ebx: byte "ebx",0
t_r_esp: byte "esp",0
t_r_ebp: byte "ebp",0
t_r_esi: byte "esi",0
t_r_edi: byte "edi",0
t_r_r8d: byte "r8d",0
t_r_r9d: byte "r9d",0
t_r_r10d: byte "r10d",0
t_r_r11d: byte "r11d",0
t_r_r12d: byte "r12d",0
t_r_r13d: byte "r13d",0
t_r_r14d: byte "r14d",0
t_r_r15d: byte "r15d",0
t_r_rax: byte "rax",0
t_r_rcx: byte "rcx",0
t_r_rdx: byte "rdx",0
t_r_rbx: byte "rbx",0
t_r_rsp: byte "rsp",0
t_r_rbp: byte "rbp",0
t_r_rsi: byte "rsi",0
t_r_rdi: byte "rdi",0
t_r_r8: byte "r8",0
t_r_r9: byte "r9",0
t_r_r10: byte "r10",0
t_r_r11: byte "r11",0
t_r_r12: byte "r12",0
t_r_r13: byte "r13",0
t_r_r14: byte "r14",0
t_r_r15: byte "r15",0
t_sr0: byte "es",0
t_sr1: byte "cs",0
t_sr2: byte "ss",0
t_sr3: byte "ds",0
t_sr4: byte "fs",0
t_sr5: byte "gs",0
t_rm0: byte "bx + si",0
t_rm1: byte "bx + di",0
t_rm2: byte "bp + si",0
t_rm3: byte "bp + di",0
t_rm4: byte "si",0
t_rm5: byte "di",0
t_rm6: byte "bp",0
t_rm7: byte "bx",0
t_c0: byte "o",0
t_c1: byte "no",0
t_c2: byte "b",0
t_c3: byte "ae",0
t_c4: byte "e",0
t_c5: byte "ne",0
t_c6: byte "be",0
t_c7: byte "a",0
t_c8: byte "s",0
t_c9: byte "ns",0
t_c10: byte "p",0
t_c11: byte "np",0
t_c12: byte "l",0
t_c13: byte "ge",0
t_c14: byte "le",0
t_c15: byte "g",0
t_al0: byte "add ",0
t_al1: byte "or ",0
t_al2: byte "adc ",0
t_al3: byte "sbb ",0
t_al4: byte "and ",0
t_al5: byte "sub ",0
t_al6: byte "xor ",0
t_al7: byte "cmp ",0
t_sh0: byte "rol ",0
t_sh1: byte "ror ",0
t_sh2: byte "rcl ",0
t_sh3: byte "rcr ",0
t_sh4: byte "shl ",0
t_sh5: byte "shr ",0
t_sh6: byte "sal ",0
t_sh7: byte "sar ",0

align 8
t_gp8_nr: qword t_r_al,t_r_cl,t_r_dl,t_r_bl,t_r_ah,t_r_ch,t_r_dh,t_r_bh
t_gp8_r:  qword t_r_al,t_r_cl,t_r_dl,t_r_bl,t_r_spl,t_r_bpl,t_r_sil,t_r_dil,t_r_r8b,t_r_r9b,t_r_r10b,t_r_r11b,t_r_r12b,t_r_r13b,t_r_r14b,t_r_r15b
t_gp16:   qword t_r_ax,t_r_cx,t_r_dx,t_r_bx,t_r_sp,t_r_bp,t_r_si,t_r_di,t_r_r8w,t_r_r9w,t_r_r10w,t_r_r11w,t_r_r12w,t_r_r13w,t_r_r14w,t_r_r15w
t_gp32:   qword t_r_eax,t_r_ecx,t_r_edx,t_r_ebx,t_r_esp,t_r_ebp,t_r_esi,t_r_edi,t_r_r8d,t_r_r9d,t_r_r10d,t_r_r11d,t_r_r12d,t_r_r13d,t_r_r14d,t_r_r15d
t_gp64:   qword t_r_rax,t_r_rcx,t_r_rdx,t_r_rbx,t_r_rsp,t_r_rbp,t_r_rsi,t_r_rdi,t_r_r8,t_r_r9,t_r_r10,t_r_r11,t_r_r12,t_r_r13,t_r_r14,t_r_r15
t_sreg_names: qword t_sr0,t_sr1,t_sr2,t_sr3,t_sr4,t_sr5
t_rm16_names: qword t_rm0,t_rm1,t_rm2,t_rm3,t_rm4,t_rm5,t_rm6,t_rm7
t_cc_names: qword t_c0,t_c1,t_c2,t_c3,t_c4,t_c5,t_c6,t_c7,t_c8,t_c9,t_c10,t_c11,t_c12,t_c13,t_c14,t_c15
t_alu_names: qword t_al0,t_al1,t_al2,t_al3,t_al4,t_al5,t_al6,t_al7
t_sh_names: qword t_sh0,t_sh1,t_sh2,t_sh3,t_sh4,t_sh5,t_sh6,t_sh7
