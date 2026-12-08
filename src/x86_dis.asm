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

// Zero-operand table entry kinds (4 qwords: meta = op | (kind << 8), p0, p1, p2; end: -1)
ZOP_FIX       = 0               // emit p0
ZOP_NOT64     = 1               // fail if bits==64; emit p0
ZOP_PFX       = 2               // fmt_pfx; emit p0
ZOP_PFX_W_D   = 3               // fmt_pfx; emit osz==2 ? p0 : p1
ZOP_OSZ_WDQ   = 4               // emit osz==2 ? p0 : (osz==4 ? p1 : p2)
ZOP_PFX_WDQ   = 5               // fmt_pfx; emit osz==2 ? p0 : (osz==4 ? p1 : p2)
ZOP_B16_OSZ   = 6               // bits==16 ? (osz==4 ? p2 : p0) : (osz==2 ? p1 : p0)
ZOP_B16_NOT64 = 7               // fail if bits==64; same as ZOP_B16_OSZ
ZOP_REXW      = 8               // emit (pfx & 0x800) ? p1 : p0
ZOP_IRET      = 9               // (pfx & 0x800) ? iretq : ZOP_B16_OSZ

// emit_modrm_2op flags (arg2: bits 0..7 = rm_sz, bits 8..15 = reg_sz, bits 16+ = flags)
M2F_DIR_RM_R  = 0x10000         // emit rm, reg (default: reg, rm)
M2F_SHOW_SZ   = 0x20000         // pass show_sz=1 to decode_modrm_str
M2F_PFX       = 0x40000         // call fmt_pfx(pfx) before mnemonic
M2F_MEM_ONLY  = 0x80000         // require mod != 3
M2F_MOD3_OSZ  = 0x100000        // if mod==3 use (rm_sz=reg_sz, show_sz=0) else (rm_sz=2, show_sz=1)

// ModRM 2-op table flags (2 qwords: meta = op | (rm_mode<<8) | (reg_mode<<10) | flags, mnem_ptr; end: -1)
// size modes: 0=osz, 1=1(byte), 2=2(word), 3=4(dword)
M2T_RM_1      = 0x100
M2T_RM_2      = 0x200
M2T_RM_4      = 0x300
M2T_REG_1     = 0x400
M2T_REG_2     = 0x800
M2T_REG_4     = 0xc00
M2T_NOT64     = 0x200000        // fail if bits == 64

// ============================================================================
// Portable Contracts (19/19 routines contracted and PROVEN)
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
    clobbers  abi.volatile_gp, flags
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
    clobbers  abi.volatile_gp, flags
    stack_max 128
    stack_net 0
end
contract emit_gp_reg
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.volatile_gp, flags
    stack_max 128
    stack_net 0
end
contract emit_rel_target
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.volatile_gp, flags
    stack_max 128
    stack_net 0
end
contract emit_modrm_1op
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 368
    stack_net 0
end
contract emit_modrm_2op
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 368
    stack_net 0
end
contract disasm_zop_tbl
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 192
    stack_net 0
end
contract disasm_m2_tbl
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 368
    stack_net 0
end
contract disasm_evex
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 464
    stack_net 0
end
contract disasm_1byte_lo
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 480
    stack_net 0
end
contract disasm_1byte_hi
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 544
    stack_net 0
end
contract disasm_vex
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 768
    stack_net 0
end
contract disasm_0f
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 832
    stack_net 0
end
contract disasm_one
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 1024
    stack_net 0
end
contract disasm_buffer
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.volatile_gp, flags
    stack_max 1152
    stack_net 0
end

align 4
// gp_name(sz_bytes, idx, has_rex) -> cstr
gp_name:
    do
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
    do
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
    do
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
    do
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
    do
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
    do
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
    do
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
    do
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
    do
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
            a0 := r0
            invoke sys.out_cstr
            goto .ok

        .is_mem:
            t1 = s_show
            t1 &= 1
            if t1 ~= 0 then
                match s_rmsz
                when 1 then
                    addr.near @a0, t_sz_b
                when 2 then
                    addr.near @a0, t_sz_w
                when 4 then
                    addr.near @a0, t_sz_d
                when 16 then
                    addr.near @a0, t_sz_o
                when 32 then
                    addr.near @a0, t_sz_y
                when 10 then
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
                        a0 := r0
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
            a0 := r0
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
            match a3
            when 1 then
                a4 = 2
            when 2 then
                a4 = 4
            when 3 then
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
                a0 := r0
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
                a0 := r0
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
                    a0 := r0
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
    do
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
    do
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
    do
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

// emit_gp_reg(sz, idx, pfx) -> emits GP register name
emit_gp_reg:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        frame save abi.lr, align 16
            a2 >>= 5
            a2 &= 1
            invoke gp_name
            a0 := r0
            invoke sys.out_cstr
        end
        ret
    end

// emit_rel_target(dc, rel_val) -> emits (dc.pc + dc.pos + rel_val) [& 0xffff in 16-bit]
emit_rel_target:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
        t0 = mem64[a0 + DC_PC]
        t1 = mem64[a0 + DC_POS]
        t0 += t1
        t0 += a1
        t1 = mem64[a0 + DC_BITS]
        if t1 == 16 then
            t0 &= 0xffff
        end
        a0 = t0
        tail_invoke sys.out_hex
    end

// emit_modrm_1op(dc, mnem_ptr, rm_sz, flags) -> ok (0/1); flags: bit0=show_sz, bit1=fmt_pfx
emit_modrm_1op:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0
        let s_dc @ abi.s0, s_mnem @ abi.s1, s_flg @ abi.s2, s_rm @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_dc = a0
            s_mnem = a1
            a1 = a2
            s_flg = a3
            a2 = a3
            a2 &= 1
            a3 = 0
            invoke decode_modrm_str
            if r0 == 0 then
                goto .ret
            end
            s_rm = a2
            t0 = s_flg
            t0 &= 2
            if t0 ~= 0 then
                a0 = mem64[s_dc + DC_PFX]
                invoke fmt_pfx
            end
            a0 = s_mnem
            invoke sys.out_cstr
            a0 = s_rm
            invoke sys.out_cstr
            r0 = 1
        .ret:
        end
        ret
    end

// emit_modrm_2op(dc, mnem_ptr, cfg) -> ok (0/1)
// cfg: bits 0..7 = rm_sz, bits 8..15 = reg_sz, bits 16..20 = M2F_* flags
emit_modrm_2op:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_dc @ abi.s0, s_mnem @ abi.s1, s_cfg @ abi.s2, s_reg @ abi.s3, s_rm @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_dc = a0
            s_mnem = a1
            s_cfg = a2
            a1 = a2
            a1 &= 255
            a2 >>= 17
            a2 &= 1
            t0 = s_cfg
            t0 &= 0x180000          // M2F_MEM_ONLY | M2F_MOD3_OSZ
            if t0 ~= 0 then
                a4 = mem64[s_dc + DC_POS]
                a5 = mem64[s_dc + DC_LEN]
                if a4 >=s a5 then
                    r0 = 0
                    goto .ret
                end
                t0 = mem64[s_dc + DC_CODE]
                t0 = mem8[t0 + a4]
                t0 &= 192
                t1 = s_cfg
                t1 &= M2F_MEM_ONLY
                if t1 ~= 0 then
                    if t0 == 192 then
                        r0 = 0
                        goto .ret
                    end
                end
                t1 = s_cfg
                t1 &= M2F_MOD3_OSZ
                if t1 ~= 0 then
                    if t0 == 192 then
                        a1 = s_cfg
                        a1 >>= 8
                        a1 &= 255
                        a2 = 0
                    else
                        a1 = 2
                        a2 = 1
                    end
                end
            end
            a0 = s_dc
            a3 = 0
            invoke decode_modrm_str
            if r0 == 0 then
                goto .ret
            end
            s_reg = a1
            s_rm = a2
            t0 = s_cfg
            t0 &= M2F_PFX
            if t0 ~= 0 then
                a0 = mem64[s_dc + DC_PFX]
                invoke fmt_pfx
            end
            a0 = s_mnem
            invoke sys.out_cstr
            t0 = s_cfg
            t0 &= M2F_DIR_RM_R
            if t0 ~= 0 then
                a0 = s_rm
                invoke sys.out_cstr
                addr.near @a0, t_s_cm
                invoke sys.out_cstr
                a0 = s_cfg
                a0 >>= 8
                a0 &= 255
                a1 = s_reg
                a2 = mem64[s_dc + DC_PFX]
                invoke emit_gp_reg
            else
                a0 = s_cfg
                a0 >>= 8
                a0 &= 255
                a1 = s_reg
                a2 = mem64[s_dc + DC_PFX]
                invoke emit_gp_reg
                addr.near @a0, t_s_cm
                invoke sys.out_cstr
                a0 = s_rm
                invoke sys.out_cstr
            end
            r0 = 1
        .ret:
        end
        ret
    end

// disasm_zop_tbl(dc, op, osz, tbl_ptr) -> 0=unk, 1=ok, 2=not_in_table
disasm_zop_tbl:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_dc @ abi.s0, s_osz @ abi.s1, s_ent @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_dc = a0
            s_osz = a2
            s_ent = a3
        .lp:
            t0 = mem64[s_ent]
            if t0 <s 0 then
                r0 = 2
                goto .ret
            end
            t1 = t0
            t1 &= 255
            if t1 == a1 then
                goto .hit
            end
            s_ent += 32
            goto .lp
        .hit:
            t0 >>= 8
            match t0
            when ZOP_FIX then
                a0 = mem64[s_ent + 8]
                goto .emit
            when ZOP_NOT64 then
                t1 = mem64[s_dc + DC_BITS]
                if t1 == 64 then
                    r0 = 0
                    goto .ret
                end
                a0 = mem64[s_ent + 8]
                goto .emit
            when ZOP_PFX then
                a0 = mem64[s_dc + DC_PFX]
                invoke fmt_pfx
                a0 = mem64[s_ent + 8]
                goto .emit
            when ZOP_PFX_W_D then
                a0 = mem64[s_dc + DC_PFX]
                invoke fmt_pfx
                a0 = mem64[s_ent + 8]
                if s_osz ~= 2 then
                    a0 = mem64[s_ent + 16]
                end
                goto .emit
            when ZOP_PFX_WDQ then
                a0 = mem64[s_dc + DC_PFX]
                invoke fmt_pfx
                goto .wdq
            when ZOP_OSZ_WDQ goto .wdq
            when ZOP_B16_NOT64 then
                t1 = mem64[s_dc + DC_BITS]
                if t1 == 64 then
                    r0 = 0
                    goto .ret
                end
                goto .b16
            when ZOP_B16_OSZ goto .b16
            when ZOP_REXW then
                a0 = mem64[s_ent + 8]
                t1 = mem64[s_dc + DC_PFX]
                t1 &= 0x800
                if t1 ~= 0 then
                    a0 = mem64[s_ent + 16]
                end
                goto .emit
            when ZOP_IRET then
                t1 = mem64[s_dc + DC_PFX]
                t1 &= 0x800
                if t1 ~= 0 then
                    addr.near @a0, t_s_iretq
                    goto .emit
                end
                goto .b16
            end
        .wdq:
            a0 = mem64[s_ent + 8]
            if s_osz == 2 then
                goto .emit
            end
            a0 = mem64[s_ent + 16]
            if s_osz == 4 then
                goto .emit
            end
            a0 = mem64[s_ent + 24]
            goto .emit
        .b16:
            a0 = mem64[s_ent + 8]
            t1 = mem64[s_dc + DC_BITS]
            if t1 == 16 then
                if s_osz == 4 then
                    a0 = mem64[s_ent + 24]
                end
            else
                if s_osz == 2 then
                    a0 = mem64[s_ent + 16]
                end
            end
        .emit:
            invoke sys.out_cstr
            r0 = 1
        .ret:
        end
        ret
    end

// disasm_m2_tbl(dc, op, osz, tbl_ptr) -> 0=unk, 1=ok, 2=not_in_table
disasm_m2_tbl:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        .lp:
            t0 = mem64[a3]
            if t0 <s 0 then
                r0 = 2
                ret
            end
            t1 = t0
            t1 &= 255
            if t1 == a1 then
                goto .hit
            end
            a3 += 16
            goto .lp
        .hit:
            t1 = t0
            t1 &= M2T_NOT64
            if t1 ~= 0 then
                t1 = mem64[a0 + DC_BITS]
                if t1 == 64 then
                    r0 = 0
                    ret
                end
            end
            // Decode rm_sz (bits 8..9) and reg_sz (bits 10..11): 0=osz, 1=1, 2=2, 3=4
            a4 = t0
            a4 >>= 8
            a4 &= 3
            if a4 == 0 then
                a4 = a2
            else
                if a4 == 3 then
                    a4 = 4
                end
            end
            a5 = t0
            a5 >>= 10
            a5 &= 3
            if a5 == 0 then
                a5 = a2
            else
                if a5 == 3 then
                    a5 = 4
                end
            end
            a5 <<= 8
            a4 |= a5
            t0 &= 0x1f0000
            a2 = t0
            a2 |= a4
            a1 = mem64[a3 + 8]
            tail_invoke emit_modrm_2op
    end

disasm_evex:
    do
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
            a0 := r0
            a1 := r1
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
            match s_op
            when 16 goto .ev_ups
            when 17 goto .ev_ups_s
            when 40 goto .ev_aps
            when 41 then
                s_osz = 1
            else
                goto .sec_unk
            end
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
            t0:32 >>= 3
            mem64[stack + frame.f_x7] = t0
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
            a0 := r0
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
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_dc @ abi.s0, s_op @ abi.s1, s_sz @ abi.s2, s_pfx @ abi.s3, s_tmp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_a: u64, f_b: u64), align 16
            s_dc = a0
            s_op = a1
            s_pfx = mem64[s_dc + DC_PFX]
            t0 = mem64[s_dc + DC_BITS]
            if t0 == 16 then
                goto .unk
            end
            // VEX.L == 1 is always SIMD
            t0 = s_pfx
            t0 >>= 36
            t0 &= 1
            if t0 ~= 0 then
                goto .vex_simd
            end
            a4 = s_pfx
            a4 >>= 28
            a4 &= 31                    // map
            a5 = s_pfx
            a5 >>= 34
            a5 &= 3                     // pp

            // Map 1: kmovw / kmovq (0x90..0x93, vvvv==0)
            if a4 == 1 then
                t0 = s_pfx
                t0 >>= 40
                t0 &= 15
                if t0 ~= 0 then
                    goto .vex_simd
                end
                if s_op <s 0x90 then
                    goto .vex_simd
                end
                if s_op >s 0x93 then
                    goto .vex_simd
                end
                s_sz = s_pfx
                s_sz >>= 37
                s_sz &= 1               // W
                addr.near @a0, t_s_kmovw
                if s_sz ~= 0 then
                    addr.near @a0, t_s_kmovq
                end
                mem64[stack + frame.f_b] = a0
                if s_op <=s 0x91 then
                    if a5 ~= 0 then
                        goto .vex_simd
                    end
                    a4 = mem64[s_dc + DC_POS]
                    a5 = mem64[s_dc + DC_LEN]
                    if a4 >=s a5 then
                        goto .unk
                    end
                    t0 = mem64[s_dc + DC_CODE]
                    t0 = mem8[t0 + a4]
                    t1 = t0
                    t1 &= 192
                    if t1 == 192 then
                        if s_op ~= 0x90 then
                            goto .unk
                        end
                        a4 += 1
                        mem64[s_dc + DC_POS] = a4
                        s_tmp = t0
                        s_tmp >>= 3
                        s_tmp &= 7
                        t0 &= 7
                        mem64[stack + frame.f_a] = t0
                        a0 = mem64[stack + frame.f_b]
                        invoke sys.out_cstr
                        a0 = 107
                        invoke sys.out_push_byte
                        a0 = s_tmp
                        invoke sys.out_dec
                        addr.near @a0, t_s_cm
                        invoke sys.out_cstr
                        a0 = 107
                        invoke sys.out_push_byte
                        a0 = mem64[stack + frame.f_a]
                        invoke sys.out_dec
                        goto .ok
                    end
                    a1 = 2
                    if s_sz ~= 0 then
                        a1 = 8
                    end
                    a0 = s_dc
                    a2 = 1
                    a3 = 0
                    invoke decode_modrm_str
                    if r0 == 0 then
                        goto .unk
                    end
                    a1 &= 7
                    s_tmp = a1
                    mem64[stack + frame.f_a] = a2
                    a0 = mem64[stack + frame.f_b]
                    invoke sys.out_cstr
                    if s_op == 0x90 then
                        a0 = 107
                        invoke sys.out_push_byte
                        a0 = s_tmp
                        invoke sys.out_dec
                        addr.near @a0, t_s_cm
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.f_a]
                        invoke sys.out_cstr
                    else
                        a0 = mem64[stack + frame.f_a]
                        invoke sys.out_cstr
                        addr.near @a0, t_s_cm
                        invoke sys.out_cstr
                        a0 = 107
                        invoke sys.out_push_byte
                        a0 = s_tmp
                        invoke sys.out_dec
                    end
                    goto .ok
                end
                // 0x92 (kmov k, r) / 0x93 (kmov r, k)
                t0 = 0
                if s_sz ~= 0 then
                    t0 = 3
                end
                if a5 ~= t0 then
                    goto .vex_simd
                end
                a0 = s_dc
                invoke dec_u8
                if r1 == 0 then
                    goto .unk
                end
                t0 = r0
                t1 = t0
                t1 &= 192
                if t1 ~= 192 then
                    goto .unk
                end
                s_tmp = t0
                s_tmp >>= 3
                s_tmp &= 7              // reg
                a4 = t0
                a4 &= 7                 // rm
                a5 = s_pfx
                a5 >>= 8
                if s_op == 0x93 then
                    t0 = a5
                    t0 &= 4
                    if t0 ~= 0 then
                        s_tmp |= 8
                    end
                    mem64[stack + frame.f_a] = a4
                    a0 = mem64[stack + frame.f_b]
                    invoke sys.out_cstr
                    a0 = 4
                    if s_sz ~= 0 then
                        a0 = 8
                    end
                    a1 = s_tmp
                    a2 = 0x20
                    invoke emit_gp_reg
                    addr.near @a0, t_s_cm
                    invoke sys.out_cstr
                    a0 = 107
                    invoke sys.out_push_byte
                    a0 = mem64[stack + frame.f_a]
                    invoke sys.out_dec
                else
                    t0 = a5
                    t0 &= 1
                    if t0 ~= 0 then
                        a4 |= 8
                    end
                    mem64[stack + frame.f_a] = a4
                    a0 = mem64[stack + frame.f_b]
                    invoke sys.out_cstr
                    a0 = 107
                    invoke sys.out_push_byte
                    a0 = s_tmp
                    invoke sys.out_dec
                    addr.near @a0, t_s_cm
                    invoke sys.out_cstr
                    a0 = 4
                    if s_sz ~= 0 then
                        a0 = 8
                    end
                    a1 = mem64[stack + frame.f_a]
                    a2 = 0x20
                    invoke emit_gp_reg
                end
                goto .ok
            end

            // BMI1 / BMI2 (map 2 & map 3)
            s_sz = 4
            t0 = s_pfx
            t0 >>= 37
            t0 &= 1
            if t0 ~= 0 then
                t0 = mem64[s_dc + DC_BITS]
                if t0 ~= 64 then
                    goto .vex_simd
                end
                s_sz = 8
            end
            if a4 == 3 then
                if s_op ~= 0xf0 then
                    goto .vex_simd
                end
                if a5 ~= 3 then
                    goto .vex_simd
                end
                a0 = s_dc
                a1 = s_sz
                a2 = 1
                a3 = 1
                invoke decode_modrm_str
                if r0 == 0 then
                    goto .unk
                end
                s_tmp = a1
                mem64[stack + frame.f_a] = a2
                a0 = s_dc
                invoke dec_u8
                if r1 == 0 then
                    goto .unk
                end
                mem64[stack + frame.f_b] = r0
                addr.near @a0, t_s_rorx_sp
                invoke sys.out_cstr
                a0 = s_sz
                a1 = s_tmp
                a2 = 0x20
                invoke emit_gp_reg
                addr.near @a0, t_s_cm
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_a]
                invoke sys.out_cstr
                addr.near @a0, t_s_cm
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_b]
                invoke sys.out_hex
                goto .ok
            end
            if a4 ~= 2 then
                goto .vex_simd
            end
            // 0xF3 /1..3: blsr, blsmsk, blsi
            if s_op == 0xf3 then
                if a5 ~= 0 then
                    goto .vex_simd
                end
                a0 = s_dc
                a1 = s_sz
                a2 = 1
                a3 = 0
                invoke decode_modrm_str
                if r0 == 0 then
                    goto .unk
                end
                a1 &= 7
                mem64[stack + frame.f_a] = a2
                match a1
                when 1 then
                    addr.near @a0, t_s_blsr_sp
                when 2 then
                    addr.near @a0, t_s_blsmsk_sp
                when 3 then
                    addr.near @a0, t_s_blsi_sp
                else
                    goto .unk
                end
                invoke sys.out_cstr
                a0 = s_sz
                a1 = s_pfx
                a1 >>= 40
                a1 &= 15
                a2 = 0x20
                invoke emit_gp_reg
                addr.near @a0, t_s_cm
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_a]
                invoke sys.out_cstr
                goto .ok
            end
            // Table-driven BMI1/BMI2 3-operand instructions
            t0 = a5
            t0 <<= 8
            t0 |= s_op
            addr.near @a4, t_vex_bmi_tbl
        .vbmi_lp:
            t1 = mem64[a4]
            if t1 == 0 then
                goto .vex_simd
            end
            a3 = t1
            a3 &= 0x3ff
            if a3 == t0 then
                goto .vbmi_hit
            end
            a4 += 16
            goto .vbmi_lp
        .vbmi_hit:
            s_tmp = t1                  // bit 10 = order (0: r,v,rm; 1: r,rm,v)
            t0 = mem64[a4 + 8]
            mem64[stack + frame.f_b] = t0
            a0 = s_dc
            a1 = s_sz
            a2 = 1
            a3 = 0
            invoke decode_modrm_str
            if r0 == 0 then
                goto .unk
            end
            mem64[stack + frame.f_a] = a2
            a4 = a1
            a0 = mem64[stack + frame.f_b]
            mem64[stack + frame.f_b] = a4
            invoke sys.out_cstr
            a0 = s_sz
            a1 = mem64[stack + frame.f_b]
            a2 = 0x20
            invoke emit_gp_reg
            addr.near @a0, t_s_cm
            invoke sys.out_cstr
            t0 = s_tmp
            t0 &= 0x400
            if t0 == 0 then
                a0 = s_sz
                a1 = s_pfx
                a1 >>= 40
                a1 &= 15
                a2 = 0x20
                invoke emit_gp_reg
                addr.near @a0, t_s_cm
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_a]
                invoke sys.out_cstr
            else
                a0 = mem64[stack + frame.f_a]
                invoke sys.out_cstr
                addr.near @a0, t_s_cm
                invoke sys.out_cstr
                a0 = s_sz
                a1 = s_pfx
                a1 >>= 40
                a1 &= 15
                a2 = 0x20
                invoke emit_gp_reg
            end
            goto .ok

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
            if r0 ~= 0 then
                goto .ok
            end
        .unk:
            r0 = 0
            goto .ret
        .ok:
            r0 = 1
        .ret:
        end
        ret
    end

disasm_0f:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_dc @ abi.s0, s_op @ abi.s1, s_osz @ abi.s2, s_pfx @ abi.s3, s_tmp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_a: u64, f_b: u64), align 16
            s_dc = a0
            s_osz = a1
            s_pfx = mem64[s_dc + DC_PFX]
            a0 = s_dc
            invoke dec_u8
            if r1 == 0 then
                goto .unk
            end
            s_op = r0

            // Table-driven 0F zero-operand & ModRM 2-operand opcodes
            a0 = s_dc
            a1 = s_op
            a2 = s_osz
            addr.near @a3, t_zop_0f
            invoke disasm_zop_tbl
            if r0 ~= 2 then
                goto .ret
            end
            a0 = s_dc
            a1 = s_op
            a2 = s_osz
            addr.near @a3, t_m2_0f
            invoke disasm_m2_tbl
            if r0 ~= 2 then
                goto .ret
            end

            // 0x40..0x4F: cmovcc r, rm
            t0 = s_op
            t0 &= 240
            if t0 == 0x40 then
                a0 = s_dc
                a1 = s_osz
                a2 = 0
                a3 = 0
                invoke decode_modrm_str
                if r0 == 0 then
                    goto .unk
                end
                s_tmp = a1
                mem64[stack + frame.f_a] = a2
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
                a1 = s_tmp
                a2 = s_pfx
                invoke emit_gp_reg
                addr.near @a0, t_s_cm
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_a]
                invoke sys.out_cstr
                goto .ok
            end

            // 0x80..0x8F: jcc near rel16/32
            if t0 == 0x80 then
                t1 = mem64[s_dc + DC_BITS]
                if t1 == 64 then
                    t1 = s_pfx
                    t1 &= 8
                    if t1 ~= 0 then
                        goto .unk
                    end
                    goto .ej32
                end
                if s_osz == 2 then
                    a0 = s_dc
                    invoke dec_u16
                    if r1 == 0 then
                        goto .unk
                    end
                    s_tmp = sext16(r0)
                    goto .ej_em
                end
            .ej32:
                a0 = s_dc
                invoke dec_u32
                if r1 == 0 then
                    goto .unk
                end
                s_tmp = sext32(r0)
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
                a0 = s_dc
                a1 = s_tmp
                invoke emit_rel_target
                goto .ok
            end

            // 0x90..0x9F: setcc rm8
            if t0 == 0x90 then
                a0 = s_dc
                a1 = 1
                a2 = 1
                a3 = 0
                invoke decode_modrm_str
                if r0 == 0 then
                    goto .unk
                end
                s_tmp = a2
                addr.near @a0, t_s_set
                invoke sys.out_cstr
                a4 = s_op
                a4 &= 15
                addr.near @a5, t_cc_names
                a0 = mem64[a5 + a4 * 8]
                invoke sys.out_cstr
                a0 = 32
                invoke sys.out_push_byte
                a0 = s_tmp
                invoke sys.out_cstr
                goto .ok
            end

            // 0xC8..0xCF: bswap r
            if s_op >=s 0xc8 then
                if s_op <=s 0xcf then
                    addr.near @a0, t_s_bswap_sp
                    invoke sys.out_cstr
                    a1 = s_op
                    a1 &= 7
                    t0 = s_pfx
                    t0 &= 0x100
                    if t0 ~= 0 then
                        a1 |= 8
                    end
                    a0 = s_osz
                    a2 = 0x20
                    invoke emit_gp_reg
                    goto .ok
                end
            end

            match s_op
            when 0x00 then
                a4 = mem64[s_dc + DC_POS]
                a5 = mem64[s_dc + DC_LEN]
                if a4 >=s a5 then
                    goto .unk
                end
                t0 = mem64[s_dc + DC_CODE]
                t0 = mem8[t0 + a4]
                t1 = t0
                t1 >>= 3
                t1 &= 7
                if t1 >u 5 then
                    goto .unk
                end
                a2 = 2
                a3 = 1
                if t1 <s 2 then
                    t0 &= 192
                    if t0 == 192 then
                        a2 = s_osz
                        a3 = 0
                    end
                end
                addr.near @a4, t_0f00_names
                a1 = mem64[a4 + t1 * 8]
                a0 = s_dc
                invoke emit_modrm_1op
                goto .ret
            when 0x01 then
                a4 = mem64[s_dc + DC_POS]
                a5 = mem64[s_dc + DC_LEN]
                if a4 >=s a5 then
                    goto .unk
                end
                t0 = mem64[s_dc + DC_CODE]
                t0 = mem8[t0 + a4]
                t1 = s_pfx
                t1 >>= 1
                t1 &= 3
                if t1 == 1 then
                    a3 = t0
                    a3 &= 192
                    if a3 == 192 then
                        addr.near @a5, t_0f01_f3_tbl
                    .e01_f3l:
                        a1 = mem64[a5]
                        if a1 == 0 then
                            goto .unk
                        end
                        a2 = a1
                        a2 &= 255
                        if a2 == t0 then
                            a1 &= 256
                            if a1 ~= 0 then
                                t1 = mem64[s_dc + DC_BITS]
                                if t1 ~= 64 then
                                    goto .unk
                                end
                            end
                            a4 += 1
                            mem64[s_dc + DC_POS] = a4
                            a0 = mem64[a5 + 8]
                            invoke sys.out_cstr
                            goto .ok
                        end
                        a5 += 16
                        goto .e01_f3l
                    end
                    t0 >>= 3
                    t0 &= 7
                    if t0 ~= 5 then
                        goto .unk
                    end
                    a0 = s_dc
                    addr.near @a1, t_s_rstorssp_sp
                    a2 = 8
                    a3 = 1
                    invoke emit_modrm_1op
                    goto .ret
                end
                if t1 ~= 0 then
                    goto .unk
                end
                addr.near @a5, t_0f01_fix_tbl
            .e01_fl:
                a1 = mem64[a5]
                if a1 == 0 then
                    goto .e01_nfix
                end
                if a1 == t0 then
                    a4 += 1
                    mem64[s_dc + DC_POS] = a4
                    a0 = mem64[a5 + 8]
                    invoke sys.out_cstr
                    goto .ok
                end
                a5 += 16
                goto .e01_fl
            .e01_nfix:
                t1 = t0
                t1 >>= 3
                t1 &= 7
                if t1 == 4 then
                    a2 = 2
                    t0 &= 192
                    if t0 == 192 then
                        a2 = s_osz
                    end
                    a0 = s_dc
                    addr.near @a1, t_s_smsw_sp
                    a3 = 1
                    invoke emit_modrm_1op
                    goto .ret
                end
                if t1 == 6 then
                    a0 = s_dc
                    addr.near @a1, t_s_lmsw_sp
                    a2 = 2
                    a3 = 1
                    invoke emit_modrm_1op
                    goto .ret
                end
                t0 &= 192
                if t0 == 192 then
                    goto .unk
                end
                if t1 >s 3 then
                    if t1 ~= 7 then
                        goto .unk
                    end
                end
                addr.near @a4, t_0f01_names
                a1 = mem64[a4 + t1 * 8]
                a0 = s_dc
                a2 = 0
                a3 = 0
                invoke emit_modrm_1op
                goto .ret
            when 0x09 then
                a4 = s_pfx
                a4 >>= 1
                a4 &= 3
                if a4 == 1 then
                    addr.near @a0, t_s_wbnoinvd
                    invoke sys.out_cstr
                    goto .ok
                end
                t0 = s_pfx
                t0 &= 14
                if t0 ~= 0 then
                    goto .unk
                end
                addr.near @a0, t_s_wbinvd
                invoke sys.out_cstr
                goto .ok
            when 0x1e then
                a4 = s_pfx
                a4 >>= 1
                a4 &= 3
                if a4 ~= 1 then
                    goto .e_simd
                end
                a4 = mem64[s_dc + DC_POS]
                a5 = mem64[s_dc + DC_LEN]
                if a4 >=s a5 then
                    goto .unk
                end
                t0 = mem64[s_dc + DC_CODE]
                t0 = mem8[t0 + a4]
                if t0 == 250 then
                    a4 += 1
                    mem64[s_dc + DC_POS] = a4
                    addr.near @a0, t_s_endbr64
                    invoke sys.out_cstr
                    goto .ok
                end
                if t0 == 251 then
                    a4 += 1
                    mem64[s_dc + DC_POS] = a4
                    addr.near @a0, t_s_endbr32
                    invoke sys.out_cstr
                    goto .ok
                end
                t0 &= 248
                if t0 ~= 200 then
                    goto .unk
                end
                a2 = 4
                addr.near @a1, t_s_rdsspd_sp
                t0 = s_pfx
                t0 &= 0x800
                if t0 ~= 0 then
                    a2 = 8
                    addr.near @a1, t_s_rdsspq_sp
                end
                a0 = s_dc
                a3 = 0
                invoke emit_modrm_1op
                goto .ret
            when 0x1f then
                a4 = mem64[s_dc + DC_POS]
                a5 = mem64[s_dc + DC_LEN]
                if a4 >=s a5 then
                    goto .unk
                end
                t0 = mem64[s_dc + DC_CODE]
                t0 = mem8[t0 + a4]
                t0 >>= 3
                t0 &= 7
                if t0 ~= 0 then
                    goto .unk
                end
                a0 = s_dc
                addr.near @a1, t_s_nop_sp
                a2 = s_osz
                a3 = 1
                invoke emit_modrm_1op
                goto .ret
            when 0x20, 0x21, 0x22, 0x23 then
                a0 = s_dc
                invoke dec_u8
                if r1 == 0 then
                    goto .unk
                end
                t0 = r0
                t1 = t0
                t1 &= 192
                if t1 ~= 192 then
                    goto .unk
                end
                s_tmp = t0
                s_tmp >>= 3
                s_tmp &= 7
                a5 = t0
                a5 &= 7
                a4 = s_pfx
                a4 >>= 8
                t1 = a4
                t1 &= 1
                if t1 ~= 0 then
                    a5 |= 8
                end
                mem64[stack + frame.f_a] = a5
                t1 = s_op
                t1 &= 1
                if t1 == 0 then
                    t1 = a4
                    t1 &= 4
                    if t1 ~= 0 then
                        s_tmp |= 8
                    end
                    if s_tmp ~= 0 then
                        if s_tmp ~= 2 then
                            if s_tmp ~= 3 then
                                if s_tmp ~= 4 then
                                    if s_tmp ~= 8 then
                                        goto .unk
                                    end
                                    t1 = mem64[s_dc + DC_BITS]
                                    if t1 ~= 64 then
                                        goto .unk
                                    end
                                end
                            end
                        end
                    end
                else
                    t1 = a4
                    t1 &= 4
                    if t1 ~= 0 then
                        goto .unk
                    end
                    if s_tmp >s 3 then
                        if s_tmp ~= 6 then
                            if s_tmp ~= 7 then
                                goto .unk
                            end
                        end
                    end
                end
                addr.near @a0, t_s_mov_sp
                invoke sys.out_cstr
                a4 = 4
                t0 = mem64[s_dc + DC_BITS]
                if t0 == 64 then
                    a4 = 8
                end
                mem64[stack + frame.f_b] = a4
                t0 = s_op
                t0 &= 2
                if t0 == 0 then
                    a0 = a4
                    a1 = mem64[stack + frame.f_a]
                    a2 = 0x20
                    invoke emit_gp_reg
                    addr.near @a0, t_s_cm
                    invoke sys.out_cstr
                    a0 = 99
                    t0 = s_op
                    t0 &= 1
                    if t0 ~= 0 then
                        a0 = 100
                    end
                    invoke sys.out_push_byte
                    a0 = 114
                    invoke sys.out_push_byte
                    a0 = s_tmp
                    invoke sys.out_dec
                else
                    a0 = 99
                    t0 = s_op
                    t0 &= 1
                    if t0 ~= 0 then
                        a0 = 100
                    end
                    invoke sys.out_push_byte
                    a0 = 114
                    invoke sys.out_push_byte
                    a0 = s_tmp
                    invoke sys.out_dec
                    addr.near @a0, t_s_cm
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.f_b]
                    a1 = mem64[stack + frame.f_a]
                    a2 = 0x20
                    invoke emit_gp_reg
                end
                goto .ok
            when 0x38 then
                a4 = mem64[s_dc + DC_POS]
                a5 = mem64[s_dc + DC_LEN]
                if a4 >=s a5 then
                    goto .e_simd
                end
                t0 = mem64[s_dc + DC_CODE]
                t0 = mem8[t0 + a4]
                match t0
                when 0x80, 0x81, 0x82 then
                    t1 = s_pfx
                    t1 &= 8
                    if t1 == 0 then
                        goto .e_simd
                    end
                    a4 += 1
                    mem64[s_dc + DC_POS] = a4
                    addr.near @a1, t_s_invept_sp
                    if t0 == 0x81 then
                        addr.near @a1, t_s_invvpid_sp
                    else
                        if t0 == 0x82 then
                            addr.near @a1, t_s_invpcid_sp
                        end
                    end
                    a2 = 4
                    t1 = mem64[s_dc + DC_BITS]
                    if t1 == 64 then
                        a2 = 8
                    end
                    a2 <<= 8
                    a2 |= 16
                    a2 |= M2F_SHOW_SZ
                    a2 |= M2F_MEM_ONLY
                    a0 = s_dc
                    invoke emit_modrm_2op
                    goto .ret
                when 0xf5 then
                    t1 = s_pfx
                    t1 &= 8
                    if t1 == 0 then
                        goto .e_simd
                    end
                    t1 = s_pfx
                    t1 &= 6
                    if t1 ~= 0 then
                        goto .e_simd
                    end
                    addr.near @a1, t_s_wrussd_sp
                    t1 = s_pfx
                    t1 &= 0x800
                    if t1 ~= 0 then
                        addr.near @a1, t_s_wrussq_sp
                    end
                    goto .e38_st_m_r
                when 0xf9 then
                    t1 = s_pfx
                    t1 &= 14
                    if t1 ~= 0 then
                        goto .e_simd
                    end
                    addr.near @a1, t_s_movdiri_sp
                .e38_st_m_r:
                    a4 += 1
                    mem64[s_dc + DC_POS] = a4
                    a2 = 4
                    t1 = s_pfx
                    t1 &= 0x800
                    if t1 ~= 0 then
                        a2 = 8
                    end
                    t1 = a2
                    a2 <<= 8
                    a2 |= t1
                    a2 |= M2F_DIR_RM_R
                    a2 |= M2F_SHOW_SZ
                    a2 |= M2F_MEM_ONLY
                    a0 = s_dc
                    invoke emit_modrm_2op
                    goto .ret
                when 0xf8 then
                    t1 = a4
                    t1 += 1
                    if t1 >=s a5 then
                        goto .unk
                    end
                    a0 = mem64[s_dc + DC_CODE]
                    t1 = mem8[a0 + t1]
                    t1 &= 192
                    if t1 == 192 then
                        goto .unk
                    end
                    t1 = s_pfx
                    t1 >>= 1
                    t1 &= 3
                    if t1 == 1 then
                        addr.near @a1, t_s_enqcmds_sp
                    else
                        if t1 == 2 then
                            addr.near @a1, t_s_enqcmd_sp
                        else
                            t1 = s_pfx
                            t1 &= 8
                            if t1 == 0 then
                                goto .e_simd
                            end
                            addr.near @a1, t_s_movdir64b_sp
                        end
                    end
                    a4 += 1
                    mem64[s_dc + DC_POS] = a4
                    s_tmp = a1
                    a0 = s_dc
                    invoke dec_asize
                    a2 = r0
                    a2 >>= 3
                    a2 <<= 8
                    a0 = s_dc
                    a1 = s_tmp
                    invoke emit_modrm_2op
                    goto .ret
                when 0xf6 then
                    t1 = s_pfx
                    t1 >>= 1
                    t1 &= 3
                    if t1 == 1 then
                        addr.near @a1, t_s_adox_sp
                    else
                        if t1 ~= 0 then
                            goto .e_simd
                        end
                        t1 = s_pfx
                        t1 &= 8
                        if t1 == 0 then
                            addr.near @a1, t_s_wrssd_sp
                            t1 = s_pfx
                            t1 &= 0x800
                            if t1 ~= 0 then
                                addr.near @a1, t_s_wrssq_sp
                            end
                            goto .e38_st_m_r
                        end
                        addr.near @a1, t_s_adcx_sp
                    end
                    a4 += 1
                    mem64[s_dc + DC_POS] = a4
                    a2 = 4
                    t1 = s_pfx
                    t1 &= 0x800
                    if t1 ~= 0 then
                        a2 = 8
                    end
                    t1 = a2
                    a2 <<= 8
                    a2 |= t1
                    a2 |= M2F_SHOW_SZ
                    a0 = s_dc
                    invoke emit_modrm_2op
                    goto .ret
                when 0xf0, 0xf1 then
                    t1 = s_pfx
                    t1 >>= 1
                    t1 &= 3
                    if t1 == 2 then
                        a4 += 1
                        mem64[s_dc + DC_POS] = a4
                        a2 = 4
                        t1 = s_pfx
                        t1 &= 0x800
                        if t1 ~= 0 then
                            a2 = 8
                        end
                        a2 <<= 8
                        if t0 == 0xf0 then
                            a2 |= 1
                        else
                            a2 |= s_osz
                        end
                        a2 |= M2F_SHOW_SZ
                        a0 = s_dc
                        addr.near @a1, t_s_crc32_sp
                        invoke emit_modrm_2op
                        goto .ret
                    end
                    if t1 ~= 0 then
                        goto .e_simd
                    end
                    a4 += 1
                    mem64[s_dc + DC_POS] = a4
                    a2 = s_osz
                    a2 <<= 8
                    a2 |= s_osz
                    a2 |= M2F_MEM_ONLY
                    if t0 == 0xf1 then
                        a2 |= M2F_DIR_RM_R
                    end
                    a0 = s_dc
                    addr.near @a1, t_s_movbe_sp
                    invoke emit_modrm_2op
                    goto .ret
                end
                goto .e_simd
            when 0x3a then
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
                if t0 >=s a5 then
                    goto .e_simd
                end
                a3 = mem64[s_dc + DC_CODE]
                t0 = mem8[a3 + a4]
                if t0 ~= 240 then
                    goto .e_simd
                end
                t1 = a4
                t1 += 1
                t0 = mem8[a3 + t1]
                if t0 ~= 192 then
                    goto .e_simd
                end
                a4 += 2
                mem64[s_dc + DC_POS] = a4
                a0 = s_dc
                invoke dec_u8
                if r1 == 0 then
                    goto .unk
                end
                s_tmp = r0
                addr.near @a0, t_s_hreset_sp
                invoke sys.out_cstr
                a0 = s_tmp
                invoke sys.out_hex
                goto .ok
            when 0x78, 0x79 then
                t0 = s_pfx
                t0 &= 14
                if t0 ~= 0 then
                    goto .e_simd
                end
                a2 = 4
                t0 = mem64[s_dc + DC_BITS]
                if t0 == 64 then
                    a2 = 8
                end
                t0 = a2
                a2 <<= 8
                a2 |= t0
                a2 |= M2F_SHOW_SZ
                if s_op == 0x78 then
                    a2 |= M2F_DIR_RM_R
                    addr.near @a1, t_s_vmread_sp
                else
                    addr.near @a1, t_s_vmwrite_sp
                end
                a0 = s_dc
                invoke emit_modrm_2op
                goto .ret
            when 0xa3, 0xab, 0xb3, 0xbb then
                a4 = s_op
                a4 -= 163
                a4 >>= 3
                addr.near @a5, t_bt_names
                a1 = mem64[a5 + a4 * 8]
                a2 = s_osz
                a2 <<= 8
                a2 |= s_osz
                a2 |= M2F_DIR_RM_R
                a2 |= M2F_PFX
                a0 = s_dc
                invoke emit_modrm_2op
                goto .ret
            when 0xa4, 0xa5, 0xac, 0xad then
                a0 = s_dc
                a1 = s_osz
                a2 = 0
                a3 = 0
                invoke decode_modrm_str
                if r0 == 0 then
                    goto .unk
                end
                s_tmp = a1
                mem64[stack + frame.f_a] = a2
                addr.near @a0, t_s_shld_sp
                if s_op >=s 0xac then
                    addr.near @a0, t_s_shrd_sp
                end
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_a]
                invoke sys.out_cstr
                addr.near @a0, t_s_cm
                invoke sys.out_cstr
                a0 = s_osz
                a1 = s_tmp
                a2 = s_pfx
                invoke emit_gp_reg
                addr.near @a0, t_s_cm
                invoke sys.out_cstr
                t0 = s_op
                t0 &= 1
                if t0 ~= 0 then
                    addr.near @a0, t_r_cl
                    invoke sys.out_cstr
                    goto .ok
                end
                a0 = s_dc
                invoke dec_u8
                if r1 == 0 then
                    goto .unk
                end
                a0 := r0
                invoke sys.out_hex
                goto .ok
            when 0xae then
                a4 = mem64[s_dc + DC_POS]
                a5 = mem64[s_dc + DC_LEN]
                if a4 >=s a5 then
                    goto .e_simd
                end
                t0 = mem64[s_dc + DC_CODE]
                t0 = mem8[t0 + a4]
                a3 = s_pfx
                a3 >>= 1
                a3 &= 3                 // rep: 0=none, 1=F3, 2=F2
                t1 = t0
                t1 >>= 3
                t1 &= 7                 // reg
                a2 = t0
                a2 &= 192               // mod
                if a2 == 192 then
                    // F3 + 64-bit + reg 0..3: rdfsbase/rdgsbase/wrfsbase/wrgsbase
                    if a3 == 1 then
                        if t1 <=u 3 then
                            a1 = mem64[s_dc + DC_BITS]
                            if a1 == 64 then
                                a4 += 1
                                mem64[s_dc + DC_POS] = a4
                                s_tmp = t0
                                s_tmp &= 7
                                a1 = s_pfx
                                a1 &= 0x100
                                if a1 ~= 0 then
                                    s_tmp |= 8
                                end
                                addr.near @a4, t_fsgs_names
                                a0 = mem64[a4 + t1 * 8]
                                invoke sys.out_cstr
                                a0 = 4
                                a1 = s_pfx
                                a1 &= 0x800
                                if a1 ~= 0 then
                                    a0 = 8
                                end
                                a1 = s_tmp
                                a2 = 0x20
                                invoke emit_gp_reg
                                goto .ok
                            end
                        end
                    end
                    // lfence / mfence / sfence (no 66/F2/F3)
                    a1 = s_pfx
                    a1 &= 14
                    if a1 == 0 then
                        if t0 == 232 then
                            a4 += 1
                            mem64[s_dc + DC_POS] = a4
                            addr.near @a0, t_s_lfence
                            invoke sys.out_cstr
                            goto .ok
                        end
                        if t0 == 240 then
                            a4 += 1
                            mem64[s_dc + DC_POS] = a4
                            addr.near @a0, t_s_mfence
                            invoke sys.out_cstr
                            goto .ok
                        end
                        if t0 == 248 then
                            a4 += 1
                            mem64[s_dc + DC_POS] = a4
                            addr.near @a0, t_s_sfence
                            invoke sys.out_cstr
                            goto .ok
                        end
                    end
                    // F3 /5: incsspd/incsspq; F3 /6: umonitor; F2 /6: umwait; 66 /6: tpause
                    if a3 == 1 then
                        if t1 == 5 then
                            addr.near @a1, t_s_incsspd_sp
                            a2 = 4
                            t0 = s_pfx
                            t0 &= 0x800
                            if t0 ~= 0 then
                                addr.near @a1, t_s_incsspq_sp
                                a2 = 8
                            end
                            a0 = s_dc
                            a3 = 0
                            invoke emit_modrm_1op
                            goto .ret
                        end
                        if t1 == 6 then
                            a0 = s_dc
                            invoke dec_asize
                            a2 = r0
                            a2 >>= 3
                            a0 = s_dc
                            addr.near @a1, t_s_umonitor_sp
                            a3 = 0
                            invoke emit_modrm_1op
                            goto .ret
                        end
                        goto .e_simd
                    end
                    if t1 ~= 6 then
                        goto .e_simd
                    end
                    if a3 == 2 then
                        addr.near @a1, t_s_umwait_sp
                    else
                        t0 = s_pfx
                        t0 &= 8
                        if t0 == 0 then
                            goto .e_simd
                        end
                        addr.near @a1, t_s_tpause_sp
                    end
                    a0 = s_dc
                    a2 = 4
                    a3 = 0
                    invoke emit_modrm_1op
                    goto .ret
                end
                // Memory forms of 0F AE
                if a3 == 1 then
                    if t1 ~= 6 then
                        goto .e_simd
                    end
                    addr.near @a1, t_s_clrssbsy_sp
                else
                    if a3 ~= 0 then
                        goto .e_simd
                    end
                    t0 = s_pfx
                    t0 &= 8
                    if t0 ~= 0 then
                        if t1 == 6 then
                            addr.near @a1, t_s_clwb_sp
                        else
                            if t1 ~= 7 then
                                goto .e_simd
                            end
                            addr.near @a1, t_s_clfo_sp
                        end
                    else
                        if t1 == 7 then
                            addr.near @a1, t_s_clf_sp
                        else
                            addr.near @a4, t_0fae_names
                            t0 = s_pfx
                            t0 &= 0x800
                            if t0 ~= 0 then
                                addr.near @a4, t_0fae64_names
                            end
                            a1 = mem64[a4 + t1 * 8]
                            if a1 == 0 then
                                goto .e_simd
                            end
                        end
                    end
                end
                a0 = s_dc
                a2 = 0
                a3 = 0
                invoke emit_modrm_1op
                goto .ret
            when 0xb8 then
                a4 = s_pfx
                a4 >>= 1
                a4 &= 3
                if a4 ~= 1 then
                    goto .e_simd
                end
                a2 = s_osz
                a2 <<= 8
                a2 |= s_osz
                a0 = s_dc
                addr.near @a1, t_s_popcnt_sp
                invoke emit_modrm_2op
                goto .ret
            when 0xba then
                a0 = s_dc
                a1 = s_osz
                a2 = 1
                a3 = 1
                invoke decode_modrm_str
                if r0 == 0 then
                    goto .unk
                end
                a1 &= 7
                if a1 <s 4 then
                    goto .unk
                end
                s_tmp = a1
                mem64[stack + frame.f_a] = a2
                a0 = s_dc
                invoke dec_u8
                if r1 == 0 then
                    goto .unk
                end
                mem64[stack + frame.f_b] = r0
                a0 = s_pfx
                invoke fmt_pfx
                s_tmp -= 4
                addr.near @a5, t_bt_names
                a0 = mem64[a5 + s_tmp * 8]
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_a]
                invoke sys.out_cstr
                addr.near @a0, t_s_cm
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_b]
                invoke sys.out_hex
                goto .ok
            when 0xbc, 0xbd then
                a4 = s_pfx
                a4 >>= 1
                a4 &= 3
                if a4 == 2 then
                    goto .unk
                end
                if a4 == 1 then
                    addr.near @a1, t_s_tzcnt_sp
                    if s_op == 0xbd then
                        addr.near @a1, t_s_lzcnt_sp
                    end
                else
                    addr.near @a1, t_s_bsf_sp
                    if s_op == 0xbd then
                        addr.near @a1, t_s_bsr_sp
                    end
                end
                a2 = s_osz
                a2 <<= 8
                a2 |= s_osz
                a0 = s_dc
                invoke emit_modrm_2op
                goto .ret
            when 0xc7 then
                a4 = mem64[s_dc + DC_POS]
                a5 = mem64[s_dc + DC_LEN]
                if a4 >=s a5 then
                    goto .unk
                end
                t0 = mem64[s_dc + DC_CODE]
                t0 = mem8[t0 + a4]
                t1 = t0
                t1 >>= 3
                t1 &= 7
                a3 = s_pfx
                a3 >>= 1
                a3 &= 3
                t0 &= 192
                if t0 == 192 then
                    if a3 == 1 then
                        if t1 == 6 then
                            t0 = mem64[s_dc + DC_BITS]
                            if t0 ~= 64 then
                                goto .unk
                            end
                            a0 = s_dc
                            addr.near @a1, t_s_senduipi_sp
                            a2 = 8
                            a3 = 0
                            invoke emit_modrm_1op
                            goto .ret
                        end
                        if t1 ~= 7 then
                            goto .e_simd
                        end
                        a2 = 4
                        t0 = mem64[s_dc + DC_BITS]
                        if t0 == 64 then
                            a2 = 8
                        end
                        a0 = s_dc
                        addr.near @a1, t_s_rdpid_sp
                        a3 = 0
                        invoke emit_modrm_1op
                        goto .ret
                    end
                    if a3 ~= 0 then
                        goto .e_simd
                    end
                    if t1 <s 6 then
                        goto .e_simd
                    end
                    addr.near @a1, t_s_rdrand_sp
                    if t1 == 7 then
                        addr.near @a1, t_s_rdseed_sp
                    end
                    a0 = s_dc
                    a2 = s_osz
                    a3 = 0
                    invoke emit_modrm_1op
                    goto .ret
                end
                // Memory forms of 0F C7
                if t1 == 6 then
                    if a3 == 1 then
                        addr.near @a1, t_s_vmxon_sp
                    else
                        if a3 ~= 0 then
                            goto .e_simd
                        end
                        addr.near @a1, t_s_vmptrld_sp
                        t0 = s_pfx
                        t0 &= 8
                        if t0 ~= 0 then
                            addr.near @a1, t_s_vmclear_sp
                        end
                    end
                    a0 = s_dc
                    a2 = 8
                    a3 = 1
                    invoke emit_modrm_1op
                    goto .ret
                end
                if t1 == 7 then
                    t0 = s_pfx
                    t0 &= 14
                    if t0 ~= 0 then
                        goto .e_simd
                    end
                    a0 = s_dc
                    addr.near @a1, t_s_vmptrst_sp
                    a2 = 8
                    a3 = 1
                    invoke emit_modrm_1op
                    goto .ret
                end
                t0 = s_pfx
                t0 &= 14
                if t0 ~= 0 then
                    goto .e_simd
                end
                if t1 == 1 then
                    a2 = 8
                    addr.near @a1, t_s_cx8b_sp
                    t0 = s_pfx
                    t0 &= 0x800
                    if t0 ~= 0 then
                        a2 = 16
                        addr.near @a1, t_s_cx16b_sp
                    end
                    a0 = s_dc
                    a3 = 3              // show_sz | fmt_pfx
                    invoke emit_modrm_1op
                    goto .ret
                end
                addr.near @a4, t_0fc7_names
                t0 = s_pfx
                t0 &= 0x800
                if t0 ~= 0 then
                    addr.near @a4, t_0fc764_names
                end
                a1 = mem64[a4 + t1 * 8]
                if a1 == 0 then
                    goto .e_simd
                end
                a0 = s_dc
                a2 = 0
                a3 = 0
                invoke emit_modrm_1op
                goto .ret
            end

        .e_simd:
            s_tmp = 0
            t0 = s_pfx
            t0 &= 8
            if t0 ~= 0 then
                s_tmp = 1
            end
            t0 = s_pfx
            t0 &= 2
            if t0 ~= 0 then
                s_tmp = 2
            end
            t0 = s_pfx
            t0 &= 4
            if t0 ~= 0 then
                s_tmp = 3
            end
            if s_op == 0x38 then
                goto .es_m23
            end
            if s_op == 0x3a then
                goto .es_m23
            end
            a0 = s_dc
            a1 = 1
            a2 = s_tmp
            a3 = s_op
            a4 = 0
            invoke x86_simd.disasm_simd_op
            if r0 ~= 0 then
                goto .ok
            end
            goto .unk
        .es_m23:
            a0 = s_dc
            invoke dec_u8
            if r1 == 0 then
                goto .unk
            end
            a3 = r0
            a1 = 2
            if s_op == 0x3a then
                a1 = 3
            end
            a0 = s_dc
            a2 = s_tmp
            a4 = 0
            invoke x86_simd.disasm_simd_op
            if r0 ~= 0 then
                goto .ok
            end
        .unk:
            r0 = 0
            goto .ret
        .ok:
            r0 = 1
        .ret:
        end
        ret
    end

disasm_1byte_lo:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_dc @ abi.s0, s_op @ abi.s1, s_osz @ abi.s2, s_pfx @ abi.s3, s_tmp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_osz64: u64, f_a: u64, f_b: u64), align 16
            s_dc = a0
            s_op = a1
            s_osz = a2
            mem64[stack + frame.f_osz64] = a3
            s_pfx = mem64[s_dc + DC_PFX]

            // Table-driven zero-operand & ModRM 2-operand opcodes
            addr.near @a3, t_zop_1byte_lo
            invoke disasm_zop_tbl
            if r0 ~= 2 then
                goto .ret
            end
            a0 = s_dc
            a1 = s_op
            a2 = s_osz
            addr.near @a3, t_m2_1byte_lo
            invoke disasm_m2_tbl
            if r0 ~= 2 then
                goto .ret
            end

            // 0x00..0x3F: ALU (add/or/adc/sbb/and/sub/xor/cmp)
            if s_op <s 64 then
                t0 = s_op
                t0 &= 7
                if t0 <=s 5 then
                    s_tmp = s_op
                    s_tmp >>= 3
                    s_tmp &= 7
                    if t0 <s 4 then
                        a4 = 1
                        t1 = s_op
                        t1 &= 1
                        if t1 ~= 0 then
                            a4 = s_osz
                        end
                        a2 = a4
                        a2 <<= 8
                        a2 |= a4
                        a2 |= M2F_PFX
                        if t0 <s 2 then
                            a2 |= M2F_DIR_RM_R
                        end
                        addr.near @a5, t_alu_names
                        a1 = mem64[a5 + s_tmp * 8]
                        a0 = s_dc
                        invoke emit_modrm_2op
                        goto .ret
                    end
                    // ALU acc, imm8/imm16/imm32
                    a4 = 1
                    if t0 == 5 then
                        a4 = s_osz
                    end
                    a1 = 4
                    if a4 ~= 8 then
                        a1 = a4
                    end
                    mem64[stack + frame.f_a] = a4
                    a0 = s_dc
                    invoke dec_imm_n
                    if r1 == 0 then
                        goto .unk
                    end
                    mem64[stack + frame.f_b] = r0
                    addr.near @a5, t_alu_names
                    a0 = mem64[a5 + s_tmp * 8]
                    invoke sys.out_cstr
                    s_tmp = mem64[stack + frame.f_a]
                    a0 = s_tmp
                    a1 = 0
                    a2 = s_pfx
                    invoke emit_gp_reg
                    addr.near @a0, t_s_cm
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.f_b]
                    if s_tmp == 8 then
                        a0 = sext32(a0)
                        invoke sys.out_shex
                    else
                        invoke sys.out_hex
                    end
                    goto .ok
                end
                // 0x06/07/0E/16/17/1E/1F: push/pop sreg (not 64-bit, no lock)
                if s_op <=s 31 then
                    t0 = s_pfx
                    t0 &= 1
                    if t0 ~= 0 then
                        goto .unk
                    end
                    t0 = mem64[s_dc + DC_BITS]
                    if t0 == 64 then
                        goto .unk
                    end
                    if s_op == 15 then
                        goto .unk
                    end
                    s_tmp = s_op
                    s_tmp >>= 3
                    addr.near @a0, t_s_push_sp
                    t0 = s_op
                    t0 &= 1
                    if t0 ~= 0 then
                        addr.near @a0, t_s_pop_sp
                    end
                    invoke sys.out_cstr
                    addr.near @a4, t_sreg_names
                    a0 = mem64[a4 + s_tmp * 8]
                    invoke sys.out_cstr
                    goto .ok
                end
                goto .pass
            end

            // 0x40..0x4F: inc/dec r (not 64-bit)
            if s_op <=s 79 then
                t0 = mem64[s_dc + DC_BITS]
                if t0 == 64 then
                    goto .pass
                end
                t0 = s_pfx
                t0 &= 1
                if t0 ~= 0 then
                    goto .unk
                end
                addr.near @a0, t_s_inc_sp
                if s_op >=s 72 then
                    addr.near @a0, t_s_dec_sp
                end
                invoke sys.out_cstr
                a0 = s_osz
                a1 = s_op
                a1 &= 7
                a2 = 0
                invoke emit_gp_reg
                goto .ok
            end

            // 0x50..0x5F: push/pop r
            if s_op <=s 95 then
                t0 = s_pfx
                t0 &= 1
                if t0 ~= 0 then
                    goto .unk
                end
                addr.near @a0, t_s_push_sp
                if s_op >=s 88 then
                    addr.near @a0, t_s_pop_sp
                end
                invoke sys.out_cstr
                a1 = s_op
                a1 &= 7
                t0 = s_pfx
                t0 &= 0x100
                if t0 ~= 0 then
                    a1 |= 8
                end
                a0 = mem64[stack + frame.f_osz64]
                a2 = s_pfx
                invoke emit_gp_reg
                goto .ok
            end

            // 0x70..0x7F: jcc short rel8
            t0 = s_op
            t0 &= 240
            if t0 == 112 then
                a0 = s_dc
                invoke dec_u8
                if r1 == 0 then
                    goto .unk
                end
                s_tmp = sext8(r0)
                a0 = 106
                invoke sys.out_push_byte
                a4 = s_op
                a4 &= 15
                addr.near @a5, t_cc_names
                a0 = mem64[a5 + a4 * 8]
                invoke sys.out_cstr
                addr.near @a0, t_s_short_sp
                invoke sys.out_cstr
                a0 = s_dc
                a1 = s_tmp
                invoke emit_rel_target
                goto .ok
            end

            match s_op
            when 0x63 then
                // movsxd (64-bit) / arpl (16/32-bit)
                t0 = mem64[s_dc + DC_BITS]
                if t0 == 64 then
                    a2 = s_osz
                    a2 <<= 8
                    a2 |= 4
                    a2 |= M2F_SHOW_SZ
                    a0 = s_dc
                    addr.near @a1, t_s_movsxd_sp
                else
                    a0 = s_dc
                    addr.near @a1, t_s_arpl_sp
                    movi @a2, 0x10202   // rm=2, reg=2, M2F_DIR_RM_R
                end
                invoke emit_modrm_2op
                goto .ret
            when 0x68 then
                a1 = 4
                if s_osz == 2 then
                    a1 = 2
                end
                a0 = s_dc
                invoke dec_imm_n
                if r1 == 0 then
                    goto .unk
                end
                s_tmp = r0
                addr.near @a0, t_s_push_sp
                invoke sys.out_cstr
                a0 = s_tmp
                invoke sys.out_hex
                goto .ok
            when 0x6a then
                a0 = s_dc
                invoke dec_u8
                if r1 == 0 then
                    goto .unk
                end
                s_tmp = sext8(r0)
                addr.near @a0, t_s_push_sp
                invoke sys.out_cstr
                a0 = s_tmp
                invoke sys.out_shex
                goto .ok
            when 0x69, 0x6b then
                s_tmp = 1
                if s_op == 0x69 then
                    s_tmp = 4
                    if s_osz ~= 8 then
                        s_tmp = s_osz
                    end
                end
                a0 = s_dc
                a1 = s_osz
                a2 = 0
                a3 = s_tmp
                invoke decode_modrm_str
                if r0 == 0 then
                    goto .unk
                end
                mem64[stack + frame.f_a] = a1
                mem64[stack + frame.f_b] = a2
                a0 = s_dc
                a1 = s_tmp
                invoke dec_imm_n
                if r1 == 0 then
                    goto .unk
                end
                mem64[stack + frame.f_osz64] = r0
                addr.near @a0, t_s_imul_sp
                invoke sys.out_cstr
                a0 = s_osz
                a1 = mem64[stack + frame.f_a]
                a2 = s_pfx
                invoke emit_gp_reg
                addr.near @a0, t_s_cm
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_b]
                invoke sys.out_cstr
                addr.near @a0, t_s_cm
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_osz64]
                if s_tmp == 1 then
                    a0 = sext8(a0)
                else
                    a0 = sext32(a0)
                end
                invoke sys.out_shex
                goto .ok
            when 0x80, 0x81, 0x82, 0x83 then
                if s_op == 0x82 then
                    t0 = mem64[s_dc + DC_BITS]
                    if t0 == 64 then
                        goto .unk
                    end
                end
                s_tmp = 1
                if s_op == 0x81 then
                    s_tmp = s_osz
                else
                    if s_op == 0x83 then
                        s_tmp = s_osz
                    end
                end
                a3 = 1
                if s_op == 0x81 then
                    a3 = 4
                    if s_tmp ~= 8 then
                        a3 = s_tmp
                    end
                end
                mem64[stack + frame.f_osz64] = a3
                a0 = s_dc
                a1 = s_tmp
                a2 = 1
                invoke decode_modrm_str
                if r0 == 0 then
                    goto .unk
                end
                mem64[stack + frame.f_a] = a1
                mem64[stack + frame.f_b] = a2
                a0 = s_dc
                a1 = mem64[stack + frame.f_osz64]
                invoke dec_imm_n
                if r1 == 0 then
                    goto .unk
                end
                mem64[stack + frame.f_osz64] = r0
                a0 = s_pfx
                invoke fmt_pfx
                a4 = mem64[stack + frame.f_a]
                a4 &= 7
                addr.near @a5, t_alu_names
                a0 = mem64[a5 + a4 * 8]
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_b]
                invoke sys.out_cstr
                addr.near @a0, t_s_cm
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_osz64]
                if s_op == 0x83 then
                    a0 = sext8(a0)
                    invoke sys.out_shex
                else
                    if s_tmp == 8 then
                        a0 = sext32(a0)
                        invoke sys.out_shex
                    else
                        invoke sys.out_hex
                    end
                end
                goto .ok
            when 0x8c then
                a4 = mem64[s_dc + DC_POS]
                a5 = mem64[s_dc + DC_LEN]
                if a4 >=s a5 then
                    goto .unk
                end
                t0 = mem64[s_dc + DC_CODE]
                t0 = mem8[t0 + a4]
                t0 &= 192
                a1 = 2
                a2 = 1
                if t0 == 192 then
                    a1 = s_osz
                    a2 = 0
                end
                a0 = s_dc
                a3 = 0
                invoke decode_modrm_str
                if r0 == 0 then
                    goto .unk
                end
                a1 &= 7
                if a1 >=s 6 then
                    goto .unk
                end
                s_tmp = a1
                mem64[stack + frame.f_a] = a2
                addr.near @a0, t_s_mov_sp
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_a]
                invoke sys.out_cstr
                addr.near @a0, t_s_cm
                invoke sys.out_cstr
                addr.near @a4, t_sreg_names
                a0 = mem64[a4 + s_tmp * 8]
                invoke sys.out_cstr
                goto .ok
            when 0x8e then
                a1 = 2
                t0 = s_pfx
                t0 &= 0x800
                if t0 ~= 0 then
                    a4 = mem64[s_dc + DC_POS]
                    a5 = mem64[s_dc + DC_LEN]
                    if a4 >=s a5 then
                        goto .unk
                    end
                    t0 = mem64[s_dc + DC_CODE]
                    t0 = mem8[t0 + a4]
                    t0 &= 192
                    if t0 == 192 then
                        a1 = 8
                    end
                end
                a0 = s_dc
                a2 = 1
                a3 = 0
                invoke decode_modrm_str
                if r0 == 0 then
                    goto .unk
                end
                a1 &= 7
                if a1 >=s 6 then
                    goto .unk
                end
                s_tmp = a1
                mem64[stack + frame.f_a] = a2
                addr.near @a0, t_s_mov_sp
                invoke sys.out_cstr
                addr.near @a4, t_sreg_names
                a0 = mem64[a4 + s_tmp * 8]
                invoke sys.out_cstr
                addr.near @a0, t_s_cm
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_a]
                invoke sys.out_cstr
                goto .ok
            when 0x8f then
                a0 = s_dc
                a1 = mem64[stack + frame.f_osz64]
                a2 = 1
                a3 = 0
                invoke decode_modrm_str
                if r0 == 0 then
                    goto .unk
                end
                a1 &= 7
                if a1 ~= 0 then
                    goto .unk
                end
                s_tmp = a2
                addr.near @a0, t_s_pop_sp
                invoke sys.out_cstr
                a0 = s_tmp
                invoke sys.out_cstr
                goto .ok
            end
        .pass:
            r0 = 2
            goto .ret
        .unk:
            r0 = 0
            goto .ret
        .ok:
            r0 = 1
        .ret:
        end
        ret
    end

disasm_1byte_hi:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_dc @ abi.s0, s_op @ abi.s1, s_osz @ abi.s2, s_pfx @ abi.s3, s_tmp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_osz64: u64, f_a: u64, f_b: u64), align 16
            s_dc = a0
            s_op = a1
            s_osz = a2
            mem64[stack + frame.f_osz64] = a3
            s_pfx = mem64[s_dc + DC_PFX]

            // Table-driven zero-operand opcodes
            addr.near @a3, t_zop_1byte_hi
            invoke disasm_zop_tbl
            if r0 ~= 2 then
                goto .ret
            end

            // 0x90..0x97: nop/pause or xchg ax, r
            if s_op >=s 0x90 then
                if s_op <=s 0x97 then
                    if s_op == 0x90 then
                        t0 = s_pfx
                        t0 &= 0x100
                        if t0 == 0 then
                            a4 = s_pfx
                            a4 >>= 1
                            a4 &= 3
                            addr.near @a0, t_s_nop
                            if a4 == 1 then
                                addr.near @a0, t_s_pause
                            end
                            invoke sys.out_cstr
                            goto .ok
                        end
                    end
                    addr.near @a0, t_s_xchg_sp
                    invoke sys.out_cstr
                    a0 = s_osz
                    a1 = 0
                    a2 = 0
                    invoke emit_gp_reg
                    addr.near @a0, t_s_cm
                    invoke sys.out_cstr
                    a1 = s_op
                    a1 &= 7
                    t0 = s_pfx
                    t0 &= 0x100
                    if t0 ~= 0 then
                        a1 |= 8
                    end
                    a0 = s_osz
                    a2 = 0x20
                    invoke emit_gp_reg
                    goto .ok
                end
            end

            // 0xB0..0xBF: mov r, imm
            if s_op >=s 0xb0 then
                if s_op <=s 0xbf then
                    t0 = s_pfx
                    t0 &= 1
                    if t0 ~= 0 then
                        goto .unk
                    end
                    s_tmp = 1
                    if s_op >=s 0xb8 then
                        s_tmp = s_osz
                    end
                    a0 = s_dc
                    a1 = s_tmp
                    invoke dec_imm_n
                    if r1 == 0 then
                        goto .unk
                    end
                    mem64[stack + frame.f_a] = r0
                    addr.near @a0, t_s_mov_sp
                    invoke sys.out_cstr
                    a1 = s_op
                    a1 &= 7
                    t0 = s_pfx
                    t0 &= 0x100
                    if t0 ~= 0 then
                        a1 |= 8
                    end
                    a0 = s_tmp
                    a2 = s_pfx
                    invoke emit_gp_reg
                    addr.near @a0, t_s_cm
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.f_a]
                    invoke sys.out_hex
                    goto .ok
                end
            end

            // 0xD8..0xDF (and 0x9B): x87
            if s_op >=s 0xd8 then
                if s_op <=s 0xdf then
                    goto .do_x87
                end
            end

            match s_op
            when 0x9b goto .do_x87
            when 0x9a, 0xea then
                t0 = mem64[s_dc + DC_BITS]
                if t0 == 64 then
                    goto .unk
                end
                a0 = s_dc
                a1 = s_osz
                invoke dec_imm_n
                if r1 == 0 then
                    goto .unk
                end
                s_tmp = r0
                a0 = s_dc
                invoke dec_u16
                if r1 == 0 then
                    goto .unk
                end
                mem64[stack + frame.f_a] = r0
                addr.near @a0, t_s_jmp_sp
                if s_op == 0x9a then
                    addr.near @a0, t_s_call_sp
                end
                invoke sys.out_cstr
                a4 = mem64[s_dc + DC_BITS]
                a4 >>= 3
                if s_osz ~= a4 then
                    addr.near @a0, t_sz_w
                    if s_osz == 4 then
                        addr.near @a0, t_sz_d
                    end
                    invoke sys.out_cstr
                end
                a0 = mem64[stack + frame.f_a]
                invoke sys.out_hex
                a0 = 58
                invoke sys.out_push_byte
                a0 = s_tmp
                invoke sys.out_hex
                goto .ok
            when 0xa0, 0xa1, 0xa2, 0xa3 then
                a0 = s_dc
                invoke dec_asize
                a1 = r0
                a1 >>= 3
                a0 = s_dc
                invoke dec_imm_n
                if r1 == 0 then
                    goto .unk
                end
                mem64[stack + frame.f_a] = r0
                s_tmp = 1
                t0 = s_op
                t0 &= 1
                if t0 ~= 0 then
                    s_tmp = s_osz
                end
                addr.near @a0, t_s_mov_sp
                t0 = mem64[s_dc + DC_BITS]
                if t0 == 64 then
                    addr.near @a0, t_s_movabs_sp
                end
                invoke sys.out_cstr
                t0 = s_op
                t0 &= 2
                if t0 == 0 then
                    a0 = s_tmp
                    a1 = 0
                    a2 = 0
                    invoke emit_gp_reg
                    addr.near @a0, t_s_cm
                    invoke sys.out_cstr
                    a0 = s_pfx
                    a1 = mem64[stack + frame.f_a]
                    invoke emit_moffs_mem
                else
                    a0 = s_pfx
                    a1 = mem64[stack + frame.f_a]
                    invoke emit_moffs_mem
                    addr.near @a0, t_s_cm
                    invoke sys.out_cstr
                    a0 = s_tmp
                    a1 = 0
                    a2 = 0
                    invoke emit_gp_reg
                end
                goto .ok
            when 0xa8, 0xa9 then
                s_tmp = 1
                if s_op == 0xa9 then
                    s_tmp = s_osz
                end
                a1 = 4
                if s_tmp ~= 8 then
                    a1 = s_tmp
                end
                a0 = s_dc
                invoke dec_imm_n
                if r1 == 0 then
                    goto .unk
                end
                mem64[stack + frame.f_a] = r0
                addr.near @a0, t_s_test_sp
                invoke sys.out_cstr
                a0 = s_tmp
                a1 = 0
                a2 = 0
                invoke emit_gp_reg
                addr.near @a0, t_s_cm
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_a]
                invoke sys.out_hex
                goto .ok
            when 0xc0, 0xc1, 0xd0, 0xd1, 0xd2, 0xd3 then
                t0 = s_pfx
                t0 &= 1
                if t0 ~= 0 then
                    goto .unk
                end
                s_tmp = 1
                t0 = s_op
                t0 &= 1
                if t0 ~= 0 then
                    s_tmp = s_osz
                end
                a3 = 0
                if s_op <=s 0xc1 then
                    a3 = 1
                end
                a0 = s_dc
                a1 = s_tmp
                a2 = 1
                invoke decode_modrm_str
                if r0 == 0 then
                    goto .unk
                end
                a1 &= 7
                if a1 == 6 then
                    goto .unk
                end
                mem64[stack + frame.f_a] = a2
                addr.near @a4, t_sh_names
                a0 = mem64[a4 + a1 * 8]
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_a]
                invoke sys.out_cstr
                addr.near @a0, t_s_cm
                invoke sys.out_cstr
                if s_op <=s 0xc1 then
                    a0 = s_dc
                    invoke dec_u8
                    if r1 == 0 then
                        goto .unk
                    end
                    a0 := r0
                    invoke sys.out_hex
                else
                    if s_op <=s 0xd1 then
                        a0 = 49
                        invoke sys.out_push_byte
                    else
                        addr.near @a0, t_s_cl
                        invoke sys.out_cstr
                    end
                end
                goto .ok
            when 0xc2, 0xca then
                a0 = s_dc
                invoke dec_u16
                if r1 == 0 then
                    goto .unk
                end
                s_tmp = r0
                if s_op == 0xc2 then
                    addr.near @a0, t_s_ret_sp
                else
                    addr.near @a0, t_s_retf_sp
                    t0 = s_pfx
                    t0 &= 0x800
                    if t0 ~= 0 then
                        addr.near @a0, t_s_retfq_sp
                    end
                end
                invoke sys.out_cstr
                a0 = s_tmp
                invoke sys.out_hex
                goto .ok
            when 0xc4, 0xc5 then
                t0 = mem64[s_dc + DC_BITS]
                if t0 == 64 then
                    goto .unk
                end
                addr.near @a1, t_s_les_sp
                if s_op == 0xc5 then
                    addr.near @a1, t_s_lds_sp
                end
                a2 = s_osz
                a2 <<= 8
                a2 |= s_osz
                a2 |= M2F_MEM_ONLY
                a0 = s_dc
                invoke emit_modrm_2op
                goto .ret
            when 0xc6, 0xc7 then
                a4 = mem64[s_dc + DC_POS]
                a5 = mem64[s_dc + DC_LEN]
                if a4 >=s a5 then
                    goto .unk
                end
                t0 = mem64[s_dc + DC_CODE]
                t0 = mem8[t0 + a4]
                if t0 == 248 then
                    a4 += 1
                    mem64[s_dc + DC_POS] = a4
                    if s_op == 0xc6 then
                        a0 = s_dc
                        invoke dec_u8
                        if r1 == 0 then
                            goto .unk
                        end
                        s_tmp = r0
                        addr.near @a0, t_s_xabort_sp
                        invoke sys.out_cstr
                        a0 = s_tmp
                        invoke sys.out_hex
                        goto .ok
                    end
                    a0 = s_dc
                    if s_osz == 2 then
                        invoke dec_u16
                        if r1 == 0 then
                            goto .unk
                        end
                        s_tmp = sext16(r0)
                    else
                        invoke dec_u32
                        if r1 == 0 then
                            goto .unk
                        end
                        s_tmp = sext32(r0)
                    end
                    addr.near @a0, t_s_xbegin_sp
                    invoke sys.out_cstr
                    a0 = mem64[s_dc + DC_PC]
                    t0 = mem64[s_dc + DC_POS]
                    a0 += t0
                    a0 += s_tmp
                    if s_osz == 2 then
                        a0 &= 0xffff
                    end
                    invoke sys.out_hex
                    goto .ok
                end
                s_tmp = 1
                if s_op == 0xc7 then
                    s_tmp = s_osz
                end
                a3 = 4
                if s_tmp ~= 8 then
                    a3 = s_tmp
                end
                mem64[stack + frame.f_b] = a3
                a0 = s_dc
                a1 = s_tmp
                a2 = 1
                invoke decode_modrm_str
                if r0 == 0 then
                    goto .unk
                end
                a1 &= 7
                if a1 ~= 0 then
                    goto .unk
                end
                mem64[stack + frame.f_a] = a2
                a0 = s_dc
                a1 = mem64[stack + frame.f_b]
                invoke dec_imm_n
                if r1 == 0 then
                    goto .unk
                end
                mem64[stack + frame.f_b] = r0
                addr.near @a0, t_s_mov_sp
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_a]
                invoke sys.out_cstr
                addr.near @a0, t_s_cm
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_b]
                if s_tmp == 8 then
                    a0 = sext32(a0)
                    invoke sys.out_shex
                else
                    invoke sys.out_hex
                end
                goto .ok
            when 0xc8 then
                a0 = s_dc
                invoke dec_u16
                if r1 == 0 then
                    goto .unk
                end
                s_tmp = r0
                a0 = s_dc
                invoke dec_u8
                if r1 == 0 then
                    goto .unk
                end
                mem64[stack + frame.f_a] = r0
                addr.near @a0, t_s_enter_sp
                invoke sys.out_cstr
                a0 = s_tmp
                invoke sys.out_hex
                addr.near @a0, t_s_cm
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_a]
                invoke sys.out_hex
                goto .ok
            when 0xcd then
                a0 = s_dc
                invoke dec_u8
                if r1 == 0 then
                    goto .unk
                end
                s_tmp = r0
                addr.near @a0, t_s_int_sp
                invoke sys.out_cstr
                a0 = s_tmp
                invoke sys.out_hex
                goto .ok
            when 0xd4, 0xd5 then
                t0 = mem64[s_dc + DC_BITS]
                if t0 == 64 then
                    goto .unk
                end
                a0 = s_dc
                invoke dec_u8
                if r1 == 0 then
                    goto .unk
                end
                s_tmp = r0
                addr.near @a0, t_s_aam
                if s_op == 0xd5 then
                    addr.near @a0, t_s_aad
                end
                invoke sys.out_cstr
                if s_tmp ~= 10 then
                    a0 = 32
                    invoke sys.out_push_byte
                    a0 = s_tmp
                    invoke sys.out_hex
                end
                goto .ok
            when 0xe0, 0xe1, 0xe2, 0xe3 then
                a0 = s_dc
                invoke dec_u8
                if r1 == 0 then
                    goto .unk
                end
                s_tmp = sext8(r0)
                if s_op == 0xe3 then
                    a0 = s_dc
                    invoke dec_asize
                    t0 = r0
                    addr.near @a0, t_s_jcxz_sp
                    if t0 == 32 then
                        addr.near @a0, t_s_jecxz_sp
                    else
                        if t0 ~= 16 then
                            addr.near @a0, t_s_jrcxz_sp
                        end
                    end
                else
                    addr.near @a0, t_s_loopne_sp
                    if s_op == 0xe1 then
                        addr.near @a0, t_s_loope_sp
                    else
                        if s_op == 0xe2 then
                            addr.near @a0, t_s_loop_sp
                        end
                    end
                end
                invoke sys.out_cstr
                a0 = s_dc
                a1 = s_tmp
                invoke emit_rel_target
                goto .ok
            when 0xe4, 0xe5, 0xe6, 0xe7, 0xec, 0xed, 0xee, 0xef then
                a4 = 1
                t0 = s_op
                t0 &= 1
                if t0 ~= 0 then
                    a4 = s_osz
                    if a4 == 8 then
                        a4 = 4
                    end
                end
                mem64[stack + frame.f_a] = a4
                if s_op <=s 0xe7 then
                    a0 = s_dc
                    invoke dec_u8
                    if r1 == 0 then
                        goto .unk
                    end
                    s_tmp = r0
                    if s_op <=s 0xe5 then
                        addr.near @a0, t_s_in_sp
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.f_a]
                        a1 = 0
                        a2 = 0
                        invoke emit_gp_reg
                        addr.near @a0, t_s_cm
                        invoke sys.out_cstr
                        a0 = s_tmp
                        invoke sys.out_hex
                    else
                        addr.near @a0, t_s_out_sp
                        invoke sys.out_cstr
                        a0 = s_tmp
                        invoke sys.out_hex
                        addr.near @a0, t_s_cm
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.f_a]
                        a1 = 0
                        a2 = 0
                        invoke emit_gp_reg
                    end
                else
                    if s_op <=s 0xed then
                        addr.near @a0, t_s_in_sp
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.f_a]
                        a1 = 0
                        a2 = 0
                        invoke emit_gp_reg
                        addr.near @a0, t_s_cm_dx
                        invoke sys.out_cstr
                    else
                        addr.near @a0, t_s_out_dx
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.f_a]
                        a1 = 0
                        a2 = 0
                        invoke emit_gp_reg
                    end
                end
                goto .ok
            when 0xe8, 0xe9 then
                t0 = mem64[s_dc + DC_BITS]
                if t0 == 64 then
                    t0 = s_pfx
                    t0 &= 8
                    if t0 ~= 0 then
                        goto .unk
                    end
                    goto .e8_32
                end
                if s_osz == 2 then
                    a0 = s_dc
                    invoke dec_u16
                    if r1 == 0 then
                        goto .unk
                    end
                    s_tmp = sext16(r0)
                    goto .e8_em
                end
            .e8_32:
                a0 = s_dc
                invoke dec_u32
                if r1 == 0 then
                    goto .unk
                end
                s_tmp = sext32(r0)
            .e8_em:
                addr.near @a0, t_s_call_sp
                if s_op == 0xe9 then
                    addr.near @a0, t_s_jmpn_sp
                end
                invoke sys.out_cstr
                a0 = s_dc
                a1 = s_tmp
                invoke emit_rel_target
                goto .ok
            when 0xeb then
                a0 = s_dc
                invoke dec_u8
                if r1 == 0 then
                    goto .unk
                end
                s_tmp = sext8(r0)
                addr.near @a0, t_s_jmps_sp
                invoke sys.out_cstr
                a0 = s_dc
                a1 = s_tmp
                invoke emit_rel_target
                goto .ok
            when 0xf6, 0xf7 then
                s_tmp = 1
                if s_op == 0xf7 then
                    s_tmp = s_osz
                end
                a4 = mem64[s_dc + DC_POS]
                a5 = mem64[s_dc + DC_LEN]
                if a4 >=s a5 then
                    goto .unk
                end
                t0 = mem64[s_dc + DC_CODE]
                t0 = mem8[t0 + a4]
                t0 >>= 3
                t0 &= 7
                a3 = 0
                if t0 <=s 1 then
                    a3 = 4
                    if s_tmp ~= 8 then
                        a3 = s_tmp
                    end
                end
                mem64[stack + frame.f_b] = a3
                a0 = s_dc
                a1 = s_tmp
                a2 = 1
                invoke decode_modrm_str
                if r0 == 0 then
                    goto .unk
                end
                a1 &= 7
                mem64[stack + frame.f_a] = a2
                if a1 <=s 1 then
                    a0 = s_dc
                    a1 = mem64[stack + frame.f_b]
                    invoke dec_imm_n
                    if r1 == 0 then
                        goto .unk
                    end
                    s_tmp = r0
                    addr.near @a0, t_s_test_sp
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.f_a]
                    invoke sys.out_cstr
                    addr.near @a0, t_s_cm
                    invoke sys.out_cstr
                    a0 = s_tmp
                    invoke sys.out_hex
                    goto .ok
                end
                s_tmp = a1
                if s_tmp <=s 3 then
                    a0 = s_pfx
                    invoke fmt_pfx
                else
                    t0 = s_pfx
                    t0 &= 1
                    if t0 ~= 0 then
                        goto .unk
                    end
                end
                addr.near @a4, t_g3_names
                a0 = mem64[a4 + s_tmp * 8]
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_a]
                invoke sys.out_cstr
                goto .ok
            when 0xfe then
                a0 = s_dc
                a1 = 1
                a2 = 1
                a3 = 0
                invoke decode_modrm_str
                if r0 == 0 then
                    goto .unk
                end
                a1 &= 7
                if a1 >u 1 then
                    goto .unk
                end
                s_tmp = a1
                mem64[stack + frame.f_a] = a2
                a0 = s_pfx
                invoke fmt_pfx
                addr.near @a0, t_s_inc_sp
                if s_tmp == 1 then
                    addr.near @a0, t_s_dec_sp
                end
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_a]
                invoke sys.out_cstr
                goto .ok
            when 0xff then
                a4 = mem64[s_dc + DC_POS]
                a5 = mem64[s_dc + DC_LEN]
                if a4 >=s a5 then
                    goto .unk
                end
                t0 = mem64[s_dc + DC_CODE]
                t0 = mem8[t0 + a4]
                t1 = t0
                t1 >>= 3
                t1 &= 7
                if t1 == 3 then
                    goto .ff_far
                end
                if t1 == 5 then
                    goto .ff_far
                end
                a1 = mem64[stack + frame.f_osz64]
                if t1 <=u 1 then
                    a1 = s_osz
                end
                a0 = s_dc
                a2 = 1
                a3 = 0
                invoke decode_modrm_str
                if r0 == 0 then
                    goto .unk
                end
                a1 &= 7
                s_tmp = a1
                mem64[stack + frame.f_a] = a2
                if s_tmp <=u 1 then
                    a0 = s_pfx
                    invoke fmt_pfx
                end
                match s_tmp
                when 0 then
                    addr.near @a0, t_s_inc_sp
                when 1 then
                    addr.near @a0, t_s_dec_sp
                when 2 then
                    addr.near @a0, t_s_call_sp
                when 4 then
                    addr.near @a0, t_s_jmp_sp
                when 6 then
                    addr.near @a0, t_s_push_sp
                else
                    goto .unk
                end
                invoke sys.out_cstr
                a0 = mem64[stack + frame.f_a]
                invoke sys.out_cstr
                goto .ok
            .ff_far:
                t0 &= 192
                if t0 == 192 then
                    goto .unk
                end
                a0 = s_dc
                a1 = 0
                a2 = 0
                a3 = 0
                invoke decode_modrm_str
                if r0 == 0 then
                    goto .unk
                end
                a1 &= 7
                mem64[stack + frame.f_a] = a2
                addr.near @a0, t_s_call_far
                if a1 == 5 then
                    addr.near @a0, t_s_jmp_far
                end
                invoke sys.out_cstr
                if s_osz == 8 then
                    addr.near @a0, t_sz_q
                    invoke sys.out_cstr
                else
                    t0 = mem64[s_dc + DC_BITS]
                    if t0 == 16 then
                        if s_osz == 4 then
                            addr.near @a0, t_sz_f
                            invoke sys.out_cstr
                        end
                    else
                        if s_osz == 2 then
                            addr.near @a0, t_sz_d
                            invoke sys.out_cstr
                        end
                    end
                end
                a0 = mem64[stack + frame.f_a]
                invoke sys.out_cstr
                goto .ok
            end
            goto .unk

        .do_x87:
            a0 = s_dc
            a1 = s_op
            invoke x86_x87.disasm_x87
            if r0 ~= 0 then
                goto .ok
            end
        .unk:
            r0 = 0
            goto .ret
        .ok:
            r0 = 1
        .ret:
        end
        ret
    end

// ---- Disassemble One Instruction ----
// disasm_one(code, len, pc, bits) -> consumed_bytes (appends to ST_OUT_BUF)
disasm_one:
    do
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
            match t0
            when 0xf0 then
                t1 |= 1
            when 0xf3 then
                t1 &= -7
                t1 |= 2
            when 0xf2 then
                t1 &= -7
                t1 |= 4
            when 0x66 then
                t1 |= 8
            when 0x67 then
                t1 |= 16
            when 0x26 then
                a0 = 1
                goto .p_seg
            when 0x2e then
                a0 = 2
                goto .p_seg
            when 0x36 then
                a0 = 3
                goto .p_seg
            when 0x3e then
                a0 = 4
                goto .p_seg
            when 0x64 then
                a0 = 5
                goto .p_seg
            when 0x65 then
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
    do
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
                    movi @t0, 0xffffffff
                    if a0 >u t0 then
                        a1 = 16
                    end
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

// ---- Table-driven 1-byte & 0F opcode descriptors ----
align 8
t_zop_1byte_lo:
    qword 0x27 | (ZOP_NOT64     << 8), t_s_daa,    0,          0
    qword 0x2f | (ZOP_NOT64     << 8), t_s_das,    0,          0
    qword 0x37 | (ZOP_NOT64     << 8), t_s_aaa,    0,          0
    qword 0x3f | (ZOP_NOT64     << 8), t_s_aas,    0,          0
    qword 0x60 | (ZOP_B16_NOT64 << 8), t_s_pusha,  t_s_pushaw, t_s_pushad
    qword 0x61 | (ZOP_B16_NOT64 << 8), t_s_popa,   t_s_popaw,  t_s_popad
    qword 0x6c | (ZOP_PFX       << 8), t_s_insb,   0,          0
    qword 0x6d | (ZOP_PFX_W_D   << 8), t_s_insw,   t_s_insd,   0
    qword 0x6e | (ZOP_PFX       << 8), t_s_outsb,  0,          0
    qword 0x6f | (ZOP_PFX_W_D   << 8), t_s_outsw,  t_s_outsd,  0
    qword -1, 0, 0, 0

t_zop_1byte_hi:
    qword 0x98 | (ZOP_OSZ_WDQ   << 8), t_s_cbw,    t_s_cwde,   t_s_cdqe
    qword 0x99 | (ZOP_OSZ_WDQ   << 8), t_s_cwd,    t_s_cdq,    t_s_cqo
    qword 0x9c | (ZOP_B16_OSZ   << 8), t_s_pushf,  t_s_pushfw, t_s_pushfd
    qword 0x9d | (ZOP_B16_OSZ   << 8), t_s_popf,   t_s_popfw,  t_s_popfd
    qword 0x9e | (ZOP_FIX       << 8), t_s_sahf,   0,          0
    qword 0x9f | (ZOP_FIX       << 8), t_s_lahf,   0,          0
    qword 0xa4 | (ZOP_PFX       << 8), t_s_movsb,  0,          0
    qword 0xa5 | (ZOP_PFX_WDQ   << 8), t_s_movsw,  t_s_movsd,  t_s_movsq
    qword 0xa6 | (ZOP_PFX       << 8), t_s_cmpsb,  0,          0
    qword 0xa7 | (ZOP_PFX_WDQ   << 8), t_s_cmpsw,  t_s_cmpsd,  t_s_cmpsq
    qword 0xaa | (ZOP_PFX       << 8), t_s_stosb,  0,          0
    qword 0xab | (ZOP_PFX_WDQ   << 8), t_s_stosw,  t_s_stosd,  t_s_stosq
    qword 0xac | (ZOP_PFX       << 8), t_s_lodsb,  0,          0
    qword 0xad | (ZOP_PFX_WDQ   << 8), t_s_lodsw,  t_s_lodsd,  t_s_lodsq
    qword 0xae | (ZOP_PFX       << 8), t_s_scasb,  0,          0
    qword 0xaf | (ZOP_PFX_WDQ   << 8), t_s_scasw,  t_s_scasd,  t_s_scasq
    qword 0xc3 | (ZOP_FIX       << 8), t_s_ret,    0,          0
    qword 0xc9 | (ZOP_FIX       << 8), t_s_leave,  0,          0
    qword 0xcb | (ZOP_REXW      << 8), t_s_retf,   t_s_retfq,  0
    qword 0xcc | (ZOP_FIX       << 8), t_s_int3,   0,          0
    qword 0xce | (ZOP_NOT64     << 8), t_s_into,   0,          0
    qword 0xcf | (ZOP_IRET      << 8), t_s_iret,   t_s_iretw,  t_s_iretd
    qword 0xd6 | (ZOP_NOT64     << 8), t_s_salc,   0,          0
    qword 0xd7 | (ZOP_FIX       << 8), t_s_xlatb,  0,          0
    qword 0xf1 | (ZOP_FIX       << 8), t_s_icebp,  0,          0
    qword 0xf4 | (ZOP_FIX       << 8), t_s_hlt,    0,          0
    qword 0xf5 | (ZOP_FIX       << 8), t_s_cmc,    0,          0
    qword 0xf8 | (ZOP_FIX       << 8), t_s_clc,    0,          0
    qword 0xf9 | (ZOP_FIX       << 8), t_s_stc,    0,          0
    qword 0xfa | (ZOP_FIX       << 8), t_s_cli,    0,          0
    qword 0xfb | (ZOP_FIX       << 8), t_s_sti,    0,          0
    qword 0xfc | (ZOP_FIX       << 8), t_s_cld,    0,          0
    qword 0xfd | (ZOP_FIX       << 8), t_s_std,    0,          0
    qword -1, 0, 0, 0

t_m2_1byte_lo:
    qword 0x62 | M2F_MEM_ONLY | M2T_NOT64,                          t_s_bound_sp
    qword 0x84 | M2T_RM_1 | M2T_REG_1 | M2F_DIR_RM_R,               t_s_test_sp
    qword 0x85 | M2F_DIR_RM_R,                                      t_s_test_sp
    qword 0x86 | M2T_RM_1 | M2T_REG_1 | M2F_DIR_RM_R | M2F_PFX,     t_s_xchg_sp
    qword 0x87 | M2F_DIR_RM_R | M2F_PFX,                            t_s_xchg_sp
    qword 0x88 | M2T_RM_1 | M2T_REG_1 | M2F_DIR_RM_R,               t_s_mov_sp
    qword 0x89 | M2F_DIR_RM_R,                                      t_s_mov_sp
    qword 0x8a | M2T_RM_1 | M2T_REG_1,                              t_s_mov_sp
    qword 0x8b,                                                     t_s_mov_sp
    qword 0x8d | M2F_MEM_ONLY,                                      t_s_lea_sp
    qword -1, 0

t_zop_0f:
    qword 0x05 | (ZOP_FIX       << 8), t_s_syscall,  0,            0
    qword 0x06 | (ZOP_FIX       << 8), t_s_clts,     0,            0
    qword 0x07 | (ZOP_REXW      << 8), t_s_sysret,   t_s_sysretq,  0
    qword 0x08 | (ZOP_FIX       << 8), t_s_invd,     0,            0
    qword 0x0b | (ZOP_FIX       << 8), t_s_ud2,      0,            0
    qword 0x30 | (ZOP_FIX       << 8), t_s_wrmsr,    0,            0
    qword 0x31 | (ZOP_FIX       << 8), t_s_rdtsc,    0,            0
    qword 0x32 | (ZOP_FIX       << 8), t_s_rdmsr,    0,            0
    qword 0x33 | (ZOP_FIX       << 8), t_s_rdpmc,    0,            0
    qword 0x34 | (ZOP_FIX       << 8), t_s_sysenter, 0,            0
    qword 0x35 | (ZOP_REXW      << 8), t_s_sysexit,  t_s_sysexitq, 0
    qword 0x37 | (ZOP_FIX       << 8), t_s_getsec,   0,            0
    qword 0xa0 | (ZOP_FIX       << 8), t_s_push_fs,  0,            0
    qword 0xa1 | (ZOP_FIX       << 8), t_s_pop_fs,   0,            0
    qword 0xa2 | (ZOP_FIX       << 8), t_s_cpuid,    0,            0
    qword 0xa8 | (ZOP_FIX       << 8), t_s_push_gs,  0,            0
    qword 0xa9 | (ZOP_FIX       << 8), t_s_pop_gs,   0,            0
    qword 0xaa | (ZOP_FIX       << 8), t_s_rsm,      0,            0
    qword -1, 0, 0, 0

t_m2_0f:
    qword 0x02 | M2F_MOD3_OSZ,                                      t_s_lar_sp
    qword 0x03 | M2F_MOD3_OSZ,                                      t_s_lsl_sp
    qword 0xaf,                                                     t_s_imul_sp
    qword 0xb0 | M2T_RM_1 | M2T_REG_1 | M2F_DIR_RM_R | M2F_PFX,     t_s_cmpxchg_sp
    qword 0xb1 | M2F_DIR_RM_R | M2F_PFX,                            t_s_cmpxchg_sp
    qword 0xb2 | M2F_MEM_ONLY,                                      t_s_lss_sp
    qword 0xb4 | M2F_MEM_ONLY,                                      t_s_lfs_sp
    qword 0xb5 | M2F_MEM_ONLY,                                      t_s_lgs_sp
    qword 0xb6 | M2T_RM_1 | M2F_SHOW_SZ,                            t_s_movzx_sp
    qword 0xb7 | M2T_RM_2 | M2F_SHOW_SZ,                            t_s_movzx_sp
    qword 0xb9,                                                     t_s_ud1_sp
    qword 0xbe | M2T_RM_1 | M2F_SHOW_SZ,                            t_s_movsx_sp
    qword 0xbf | M2T_RM_2 | M2F_SHOW_SZ,                            t_s_movsx_sp
    qword 0xc0 | M2T_RM_1 | M2T_REG_1 | M2F_DIR_RM_R | M2F_PFX,     t_s_xadd_sp
    qword 0xc1 | M2F_DIR_RM_R | M2F_PFX,                            t_s_xadd_sp
    qword 0xff,                                                     t_s_ud0_sp
    qword -1, 0

t_0f01_f3_tbl:
    qword 0xe8,  t_s_setssbsy,  0xea,  t_s_saveprevssp, 0xfa,  t_s_mcommit
    qword 0x1ec, t_s_uiret,     0x1ed, t_s_testui,      0x1ee, t_s_clui,     0x1ef, t_s_stui
    qword 0, 0

// VEX BMI1/BMI2 3-operand table: (op | (pp << 8) | (order << 10), mnem_ptr); order 0=(r,v,rm), 1=(r,rm,v)
t_vex_bmi_tbl:
    qword 0xf2 | (0 << 8) | (0 << 10), t_s_andn_sp
    qword 0xf6 | (3 << 8) | (0 << 10), t_s_mulx_sp
    qword 0xf5 | (0 << 8) | (1 << 10), t_s_bzhi_sp
    qword 0xf5 | (2 << 8) | (0 << 10), t_s_pext_sp
    qword 0xf5 | (3 << 8) | (0 << 10), t_s_pdep_sp
    qword 0xf7 | (0 << 8) | (1 << 10), t_s_bextr_sp
    qword 0xf7 | (1 << 8) | (1 << 10), t_s_shlx_sp
    qword 0xf7 | (2 << 8) | (1 << 10), t_s_sarx_sp
    qword 0xf7 | (3 << 8) | (1 << 10), t_s_shrx_sp
    qword 0, 0
