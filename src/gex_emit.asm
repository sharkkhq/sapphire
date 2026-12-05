// src/gex_emit.asm — First-class GEX1 Executable Backend (--emit gex) & GEX1 Disassembler
// Normative specification: sharkkhq/groudon docs/spec/11-gex-executable-format.md
// Preserves whole-program --contracts, --no-simd, --prune, --map, and --defogger compatibility.

// ---- GEX1 Wire Constants (mirrors std/abi/gex.asm) ----
GEX_MAGIC         = 0x31584547
GEX_ABI_V1        = 0x00010000
GEX_PAGE_SHIFT    = 12
GEX_PAGE_SIZE     = 4096
GEX_MAX_SEGS      = 8
GEX_MAX_EXTS      = 8
GEX_HDR_SIZE      = 64
GEX_SEG_SIZE      = 32
GEX_EXT_SIZE      = 16
GEX_DBG_HDR_SIZE  = 40

GEX_ARCH_X64      = 1
GEX_ARCH_ARM64    = 2
GEX_KIND_KERNEL   = 1
GEX_KIND_USER     = 2
GEX_F_FIXED       = 1
GEX_F_PIC         = 2

GEX_SEG_RX        = 1
GEX_SEG_RO        = 2
GEX_SEG_RO_REL    = 3
GEX_SEG_RW        = 4

// Raw u32 LE ascending extension tag order: ISA0 < DBG0 < REL0
GEX_TAG_ISA0      = 0x30415349
GEX_TAG_DBG0      = 0x30474244
GEX_TAG_REL0      = 0x304C4552

GEX_REL0_MAX      = 65536

// Internal per-build GEX context (stored in arena, pointed to by ST_GEX_CTX)
GC_SEG_CNT        = 0               // u64: 1..4 active segments
GC_SEG_KIND       = 8               // u64[4]: SEG_* for each active segment
GC_SEG_S0         = 40              // u64[4]: start stmt index in ST_STMTS
GC_SEG_S1         = 72              // u64[4]: end stmt index (exclusive) in ST_STMTS
GC_RW_BSS_STMT    = 104             // i64: stmt index where NOBITS begins inside SEG_RW (-1 if none)
GC_ISA_REQS       = 112             // u64: union of RG_REQS across surviving emitted regions
GC_REL0_BUF       = 120             // u64*: array of u64 PIC fixup slot RVAs
GC_REL0_LEN       = 128             // u64: count of recorded REL0 fixups
GC_REL0_CAP       = 136             // u64: capacity of REL0 buffer
GC_IS_PIC         = 144             // u64: 1 if GEX_F_PIC, 0 if GEX_F_FIXED
GC_CTX_SIZE       = 160

// ---- Contracts ----
contract gex_crc32c_buf
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract gex_classify_reg
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 256
    stack_net 0
end

contract prepare_gex_stmts
    inputs    state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end

contract record_pic_reloc
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end

contract finalize_gex_image
    inputs    state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end

contract disasm_gex
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

align 4
// gex_crc32c_buf(a0=ptr, a1=len) -> r0=u32 reflected Castagnoli CRC32C (0x82F63B78)
gex_crc32c_buf:
    do
        let ptr @ abi.arg0, n @ abi.arg1, idx @ abi.arg2, bit @ abi.arg3
        let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        movi @res:32, 0xffffffff
        idx = 0
        while idx <u n do
            t0:32 = mem8[ptr + idx]
            res:32 ~= t0:32
            bit = 0
            while bit <u 8 do
                t0:32 = res:32
                t0:32 &= 1
                res:32 >>= 1
                if t0:32 ~= 0 then
                    movi @t1:32, 0x82f63b78
                    res:32 ~= t1:32
                end
                bit += 1
            end
            idx += 1
        end
        movi @t0:32, 0xffffffff
        res:32 ~= t0:32
        ret
    end

align 4
// gex_classify_reg(a0=RegRec*) -> r0 = GEX_SEG_* (1..4), or 0 on W^X / unclassified error
gex_classify_reg:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let reg @ abi.s0, attrs @ abi.s1, nm @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            reg = a0
            attrs = mem64[reg + kyogre.RG_ATTRS]
            nm = mem64[reg + kyogre.RG_NAME]

            // Strict W^X: reject WRITE | EXEC, EXEC | NOBITS, EXEC | RELRO
            t0 = attrs
            t0 &= kyogre.REG_ATTR_EXEC
            if t0 ~= 0 then
                movi @a0, kyogre.REG_ATTR_WRITE | kyogre.REG_ATTR_NOBITS | kyogre.REG_ATTR_RELRO
                t1 = attrs
                t1 &= a0
                if t1 ~= 0 then
                    a0 = 0
                    a1 = 0
                    addr.near @a2, .m_gex_wx
                    invoke sys.diag_err
                    r0 = 0
                    goto .gcr_ret
                end
                r0 = GEX_SEG_RX
                goto .gcr_ret
            end

            t0 = attrs
            t0 &= kyogre.REG_ATTR_RELRO
            if t0 ~= 0 then
                movi @a0, kyogre.REG_ATTR_WRITE | kyogre.REG_ATTR_NOBITS
                t1 = attrs
                t1 &= a0
                if t1 ~= 0 then
                    a0 = 0
                    a1 = 0
                    addr.near @a2, .m_gex_wx
                    invoke sys.diag_err
                    r0 = 0
                    goto .gcr_ret
                end
                r0 = GEX_SEG_RO_REL
                goto .gcr_ret
            end

            movi @a0, kyogre.REG_ATTR_WRITE | kyogre.REG_ATTR_NOBITS
            t0 = attrs
            t0 &= a0
            if t0 ~= 0 then
                r0 = GEX_SEG_RW
                goto .gcr_ret
            end

            t0 = attrs
            t0 &= kyogre.REG_ATTR_ALLOC
            if t0 ~= 0 then
                r0 = GEX_SEG_RO
                goto .gcr_ret
            end

            // Name-based defaults when explicit attributes omitted
            t0 = mem8[nm]
            if t0 == '.' then
                nm += 1
            end
            a0 = nm
            addr.near @a1, .kn_text
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = GEX_SEG_RX
                goto .gcr_ret
            end
            a0 = nm
            addr.near @a1, .kn_rodata
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = GEX_SEG_RO
                goto .gcr_ret
            end
            a0 = nm
            addr.near @a1, .kn_relro
            invoke sys.strcaseeq
            if r0 == 0 then
                a0 = nm
                addr.near @a1, .kn_ro_rel
                invoke sys.strcaseeq
            end
            if r0 ~= 0 then
                r0 = GEX_SEG_RO_REL
                goto .gcr_ret
            end
            a0 = nm
            addr.near @a1, .kn_data
            invoke sys.strcaseeq
            if r0 == 0 then
                a0 = nm
                addr.near @a1, .kn_bss
                invoke sys.strcaseeq
            end
            if r0 ~= 0 then
                r0 = GEX_SEG_RW
                goto .gcr_ret
            end

            a0 = 0
            a1 = 0
            addr.near @a2, .m_gex_uncls
            invoke sys.diag_err
            r0 = 0
        .gcr_ret:
        end
        ret
    end
.m_gex_wx:    byte "GEX1 strict W^X violation: region has conflicting write/exec/relro/nobits attributes", 0
.m_gex_uncls: byte "unclassified region in --emit gex (add exec, alloc, relro, write, or nobits attribute)", 0
.kn_text:     byte "text", 0
.kn_rodata:   byte "rodata", 0
.kn_relro:    byte "relro", 0
.kn_ro_rel:   byte "ro_rel", 0
.kn_data:     byte "data", 0
.kn_bss:      byte "bss", 0

align 4
// prepare_gex_stmts() -> r0=1 ok / 0 fail
prepare_gex_stmts:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let gctx @ abi.s0, ri @ abi.s1, rlen @ abi.s2, pass_k @ abi.s3, reg @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(reg_kinds: u64, rw_pass: u64, si: u64, slen: u64, any_in_seg: u64, s_idx: u64), align 16
            a0 = GC_CTX_SIZE
            invoke sys.alloc
            gctx = r0
            mem64[state + kyogre.ST_GEX_CTX] = gctx
            t0 = 0
            t1 = 0
            while t0 <u GC_CTX_SIZE do
                mem64[gctx + t0] = t1
                t0 += 8
            end
            t0 = -1
            mem64[gctx + GC_RW_BSS_STMT] = t0

            // Validate image_base alignment if `org` was specified
            t0 = mem64[state + kyogre.ST_HAS_ORG]
            if t0 ~= 0 then
                t1 = mem64[state + kyogre.ST_ORG]
                movi @a0, GEX_PAGE_SIZE - 1
                t1 &= a0
                if t1 ~= 0 then
                    a0 = 0
                    a1 = 0
                    addr.near @a2, .m_gex_org_al
                    invoke sys.diag_err
                    r0 = 0
                    goto .pg_ret
                end
                t0 = 0
                mem64[gctx + GC_IS_PIC] = t0
            else
                t0 = 0
                mem64[state + kyogre.ST_ORG] = t0
                t0 = 1
                mem64[gctx + GC_IS_PIC] = t0
            end

            invoke core_emit.apply_exports
            if r0 == 0 then
                goto .pg_ret
            end

            // Mark non-imported regions for emission & classify every emitted region
            rlen = mem64[state + kyogre.ST_REG_LEN]
            if rlen == 0 then
                a0 = 0
                a1 = 0
                addr.near @a2, .m_gex_noreg
                invoke sys.diag_err
                r0 = 0
                goto .pg_ret
            end
            a0 = rlen
            a0 <<= 3
            invoke sys.alloc
            mem64[stack + frame.reg_kinds] = r0
            ri = 0
            while ri <s rlen do
                a0 = ri
                invoke core.reg_ptr
                reg = r0
                t0 = mem64[reg + kyogre.RG_PARAM_LEN]
                if t0 == 0 then
                    t0 = mem64[reg + kyogre.RG_FROM_IMP]
                    if t0 == 0 then
                        t0 = 1
                        mem64[reg + kyogre.RG_EMITTED] = t0
                    end
                end
                t1 = 0
                t0 = mem64[reg + kyogre.RG_EMITTED]
                if t0 ~= 0 then
                    a0 = reg
                    invoke gex_classify_reg
                    if r0 == 0 then
                        goto .pg_ret
                    end
                    t1 = r0
                end
                a0 = mem64[stack + frame.reg_kinds]
                mem64[a0 + ri * 8] = t1
                ri += 1
            end

            // Run --prune GC across emitted regions BEFORE flattening
            t0 = mem64[state + kyogre.ST_GC_ENABLED]
            if t0 ~= 0 then
                invoke core_gc.run_gc
            end

            // Clear flat ST_STMTS and ensure ST_ACT_REG = -1 so core.add_stmt appends to ST_STMTS
            t0 = -1
            mem64[state + kyogre.ST_ACT_REG] = t0
            t0 = 0
            mem64[state + kyogre.ST_STMT_LEN] = t0
            mem64[stack + frame.s_idx] = t0

            pass_k = GEX_SEG_RX
            while pass_k <=s GEX_SEG_RW do
                t0 = 0
                mem64[stack + frame.any_in_seg] = t0
                mem64[stack + frame.rw_pass] = t0

            .pg_subpass:
                ri = 0
                while ri <s rlen do
                    a0 = mem64[stack + frame.reg_kinds]
                    t0 = mem64[a0 + ri * 8]
                    if t0 == pass_k then
                        a0 = ri
                        invoke core.reg_ptr
                        reg = r0
                        t0 = mem64[reg + kyogre.RG_STMT_LEN]
                        if t0 >s 0 then
                            t1 = mem64[reg + kyogre.RG_ATTRS]
                            t1 &= kyogre.REG_ATTR_NOBITS
                            a1 = mem64[stack + frame.rw_pass]
                            a0 = 1
                            if pass_k == GEX_SEG_RW then
                                if a1 == 0 then
                                    if t1 ~= 0 then
                                        a0 = 0
                                    end
                                else
                                    if t1 == 0 then
                                        a0 = 0
                                    end
                                end
                            end
                            if a0 ~= 0 then
                                t0 = mem64[stack + frame.any_in_seg]
                                if t0 == 0 then
                                    t1 = mem64[stack + frame.s_idx]
                                    if t1 ~= 0 then
                                        a0 = kyogre.STMT_ALIGN
                                        a1 = 0
                                        a2 = 0
                                        a3 = 0
                                        a4 = -1
                                        a5 = 64
                                        invoke core.add_stmt
                                        movi @t0, GEX_PAGE_SIZE
                                        mem64[r0 + kyogre.SN_ARG1] = t0
                                        t0 = 0
                                        mem64[r0 + kyogre.SN_ARG2] = t0
                                        t0 = -1
                                        mem64[r0 + kyogre.SN_SRC_REG] = t0
                                    end
                                    t1 = mem64[stack + frame.s_idx]
                                    a2 = mem64[state + kyogre.ST_STMT_LEN]
                                    a3 = gctx
                                    a3 += GC_SEG_KIND
                                    mem64[a3 + t1 * 8] = pass_k
                                    a3 = gctx
                                    a3 += GC_SEG_S0
                                    mem64[a3 + t1 * 8] = a2
                                    t0 = 1
                                    mem64[stack + frame.any_in_seg] = t0
                                end

                                if pass_k == GEX_SEG_RW then
                                    a1 = mem64[stack + frame.rw_pass]
                                    if a1 ~= 0 then
                                        t0 = mem64[gctx + GC_RW_BSS_STMT]
                                        if t0 <s 0 then
                                            t0 = mem64[state + kyogre.ST_STMT_LEN]
                                            mem64[gctx + GC_RW_BSS_STMT] = t0
                                        end
                                    end
                                end

                                t0 = mem64[reg + kyogre.RG_REQS]
                                t1 = mem64[gctx + GC_ISA_REQS]
                                t1 |= t0
                                mem64[gctx + GC_ISA_REQS] = t1

                                t0 = mem64[reg + kyogre.RG_ALIGN]
                                if t0 >s 1 then
                                    a0 = kyogre.STMT_ALIGN
                                    a1 = 0
                                    a2 = 0
                                    a3 = 0
                                    a4 = -1
                                    a5 = 64
                                    invoke core.add_stmt
                                    t1 = mem64[reg + kyogre.RG_ALIGN]
                                    mem64[r0 + kyogre.SN_ARG1] = t1
                                    t1 = 0
                                    mem64[r0 + kyogre.SN_ARG2] = t1
                                    mem64[r0 + kyogre.SN_SRC_REG] = ri
                                end

                                t0 = mem64[reg + kyogre.RG_STMT_LEN]
                                mem64[stack + frame.slen] = t0
                                t0 = 0
                                mem64[stack + frame.si] = t0
                                while t0 >=s 0 do
                                    t1 = mem64[stack + frame.slen]
                                    if t0 >=s t1 then
                                        break
                                    end
                                    a0 = 0
                                    a1 = 0
                                    a2 = 0
                                    a3 = 0
                                    a4 = -1
                                    a5 = 64
                                    invoke core.add_stmt
                                    a0 = mem64[stack + frame.si]
                                    a1 = kyogre.SN_SIZE
                                    a0 *= a1
                                    a1 = mem64[reg + kyogre.RG_STMTS]
                                    a0 += a1
                                    t1 = 0
                                    while t1 <u kyogre.SN_SIZE do
                                        a2 = mem64[a0 + t1]
                                        mem64[r0 + t1] = a2
                                        t1 += 8
                                    end
                                    t1 = mem64[r0 + kyogre.SN_SRC_REG]
                                    if t1 <s 0 then
                                        mem64[r0 + kyogre.SN_SRC_REG] = ri
                                    end
                                    t0 = mem64[stack + frame.si]
                                    t0 += 1
                                    mem64[stack + frame.si] = t0
                                end
                            end
                        end
                    end
                    ri += 1
                end

                if pass_k == GEX_SEG_RW then
                    t0 = mem64[stack + frame.rw_pass]
                    if t0 == 0 then
                        t0 = 1
                        mem64[stack + frame.rw_pass] = t0
                        goto .pg_subpass
                    end
                end

                t0 = mem64[stack + frame.any_in_seg]
                if t0 ~= 0 then
                    t1 = mem64[stack + frame.s_idx]
                    a2 = mem64[state + kyogre.ST_STMT_LEN]
                    a3 = gctx
                    a3 += GC_SEG_S1
                    mem64[a3 + t1 * 8] = a2
                    t1 += 1
                    mem64[stack + frame.s_idx] = t1
                    mem64[gctx + GC_SEG_CNT] = t1
                end
                pass_k += 1
            end

            t0 = mem64[gctx + GC_SEG_CNT]
            if t0 == 0 then
                a0 = 0
                a1 = 0
                addr.near @a2, .m_gex_noreg
                invoke sys.diag_err
                r0 = 0
                goto .pg_ret
            end
            r0 = 1
        .pg_ret:
        end
        ret
    end
.m_gex_org_al: byte "GEX1 'org' image_base must be 4096-byte page-aligned", 0
.m_gex_noreg:  byte "GEX1 requires at least one non-empty region to emit", 0

align 4
// record_pic_reloc(a0=cur_rva, a1=width, a2=stmt_idx, a3=Stmt*)
record_pic_reloc:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let gctx @ abi.s0, rva @ abi.s1, w @ abi.s2, sidx @ abi.s3, st @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            gctx = mem64[state + kyogre.ST_GEX_CTX]
            if gctx == 0 then
                goto .rpr_ret
            end
            t0 = mem64[gctx + GC_IS_PIC]
            if t0 == 0 then
                goto .rpr_ret
            end
            rva = a0
            w = a1
            sidx = a2
            st = a3

            // Find owning GEX segment of sidx
            t0 = mem64[gctx + GC_SEG_CNT]
            a0 = 0
            a1 = 0
            while a0 <u t0 do
                t1 = gctx
                t1 += GC_SEG_S0
                a2 = mem64[t1 + a0 * 8]
                t1 = gctx
                t1 += GC_SEG_S1
                a3 = mem64[t1 + a0 * 8]
                if sidx >=u a2 then
                    if sidx <u a3 then
                        t1 = gctx
                        t1 += GC_SEG_KIND
                        a1 = mem64[t1 + a0 * 8]
                        break
                    end
                end
                a0 += 1
            end

            if a1 ~= GEX_SEG_RO_REL then
                if a1 ~= GEX_SEG_RW then
                    a0 = mem64[st + kyogre.SN_FILE]
                    a1 = mem64[st + kyogre.SN_LINE]
                    addr.near @a2, .m_rel0_seg
                    invoke sys.diag_err
                    goto .rpr_ret
                end
            end
            if w ~= 8 then
                a0 = mem64[st + kyogre.SN_FILE]
                a1 = mem64[st + kyogre.SN_LINE]
                addr.near @a2, .m_rel0_w
                invoke sys.diag_err
                goto .rpr_ret
            end
            t0 = rva
            t0 &= 7
            if t0 ~= 0 then
                a0 = mem64[st + kyogre.SN_FILE]
                a1 = mem64[st + kyogre.SN_LINE]
                addr.near @a2, .m_rel0_al
                invoke sys.diag_err
                goto .rpr_ret
            end

            t0 = mem64[gctx + GC_REL0_LEN]
            movi @t1, GEX_REL0_MAX
            if t0 >=u t1 then
                a0 = mem64[st + kyogre.SN_FILE]
                a1 = mem64[st + kyogre.SN_LINE]
                addr.near @a2, .m_rel0_cap
                invoke sys.diag_err
                goto .rpr_ret
            end
            t1 = mem64[gctx + GC_REL0_CAP]
            if t0 >=u t1 then
                a1 = t1
                if a1 == 0 then
                    a1 = 256
                else
                    a1 <<= 1
                end
                mem64[gctx + GC_REL0_CAP] = a1
                a0 = a1
                a0 <<= 3
                invoke sys.alloc
                a2 = mem64[gctx + GC_REL0_BUF]
                a3 = mem64[gctx + GC_REL0_LEN]
                t0 = 0
                while t0 <u a3 do
                    t1 = mem64[a2 + t0 * 8]
                    mem64[r0 + t0 * 8] = t1
                    t0 += 1
                end
                mem64[gctx + GC_REL0_BUF] = r0
            end
            a0 = mem64[gctx + GC_REL0_BUF]
            t0 = mem64[gctx + GC_REL0_LEN]
            mem64[a0 + t0 * 8] = rva
            t0 += 1
            mem64[gctx + GC_REL0_LEN] = t0
        .rpr_ret:
        end
        ret
    end
.m_rel0_seg: byte "GEX1 PIC relocation (REL0) is forbidden in SEG_RX or SEG_RO (use relro or write region)", 0
.m_rel0_w:   byte "GEX1 PIC relocation (REL0) requires an 8-byte 'qword' slot", 0
.m_rel0_al:  byte "GEX1 PIC relocation (REL0) slot must be 8-byte aligned", 0
.m_rel0_cap: byte "GEX1 exceeded maximum 65536 REL0 relocations", 0

align 4
// finalize_gex_image()
finalize_gex_image:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let gctx @ abi.s0, old_buf @ abi.s1, old_len @ abi.s2, new_buf @ abi.s3, cur_fo @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(seg_va: u64[4], seg_msz: u64[4], seg_fo: u64[4], seg_fsz: u64[4], seg_cnt: u64, img_base: u64, img_span: u64, entry_rva: u64, isa_mask: u64, ext_cnt: u64, ext_tags: u64[4], ext_fo: u64[4], ext_sz: u64[4], dbg_id: u8[32], seg_end_fo: u64, total_va: u64, dbg_name: u64, dbg_nlen: u64, idx: u64), align 16
            gctx = mem64[state + kyogre.ST_GEX_CTX]
            if gctx == 0 then
                goto .fg_ret
            end
            old_buf = mem64[state + kyogre.ST_OUT_BUF]
            old_len = mem64[state + kyogre.ST_OUT_LEN]
            t0 = mem64[state + kyogre.ST_ORG]
            mem64[stack + frame.img_base] = t0
            t0 = mem64[gctx + GC_SEG_CNT]
            mem64[stack + frame.seg_cnt] = t0
            mem64[stack + frame.total_va] = old_len

            // Scan statements for max virtual end (covers trailing NOBITS reserves)
            t0 = mem64[state + kyogre.ST_STMT_LEN]
            a1 = 0
            while a1 <s t0 do
                mem64[stack + frame.idx] = a1
                a0 = a1
                invoke core.stmt_ptr
                t1 = mem64[r0 + kyogre.SN_OFFSET]
                a2 = mem64[r0 + kyogre.SN_SIZE_B]
                t1 += a2
                a3 = mem64[stack + frame.total_va]
                if t1 >u a3 then
                    mem64[stack + frame.total_va] = t1
                end
                a1 = mem64[stack + frame.idx]
                a1 += 1
                t0 = mem64[state + kyogre.ST_STMT_LEN]
            end
            t0 = mem64[stack + frame.total_va]
            movi @t1, GEX_PAGE_SIZE - 1
            t0 += t1
            t1 = ~t1
            t0 &= t1
            if t0 == 0 then
                movi @t0, GEX_PAGE_SIZE
            end
            mem64[stack + frame.img_span] = t0
            mem64[stack + frame.total_va] = t0

            // 1. Compute per-segment vaddr_rva, mem_size, file_size, file_off
            movi @cur_fo, GEX_PAGE_SIZE
            a1 = 0
            while a1 <u 8 do
                t0 = mem64[stack + frame.seg_cnt]
                if a1 >=u t0 then
                    break
                end
                mem64[stack + frame.idx] = a1
                a2 = gctx
                a2 += GC_SEG_S0
                a0 = mem64[a2 + a1 * 8]
                invoke core.stmt_ptr
                a2 = mem64[r0 + kyogre.SN_OFFSET]
                a1 = mem64[stack + frame.idx]
                addr_stack @a0, frame.seg_va
                mem64[a0 + a1 * 8] = a2

                a3 = a1
                a3 += 1
                t0 = mem64[stack + frame.seg_cnt]
                if a3 <u t0 then
                    a0 = gctx
                    a0 += GC_SEG_S0
                    a0 = mem64[a0 + a3 * 8]
                    invoke core.stmt_ptr
                    a3 = mem64[r0 + kyogre.SN_OFFSET]
                    a1 = mem64[stack + frame.idx]
                    addr_stack @a0, frame.seg_va
                    a2 = mem64[a0 + a1 * 8]
                else
                    a3 = mem64[stack + frame.img_span]
                end
                t0 = a3
                t0 -= a2
                if t0 == 0 then
                    movi @t0, GEX_PAGE_SIZE
                end
                addr_stack @a0, frame.seg_msz
                mem64[a0 + a1 * 8] = t0

                a0 = gctx
                a0 += GC_SEG_KIND
                t1 = mem64[a0 + a1 * 8]
                if t1 ~= GEX_SEG_RW then
                    addr_stack @a0, frame.seg_fsz
                    mem64[a0 + a1 * 8] = t0
                    addr_stack @a0, frame.seg_fo
                    mem64[a0 + a1 * 8] = cur_fo
                    cur_fo += t0
                else
                    a0 = mem64[gctx + GC_RW_BSS_STMT]
                    if a0 >=s 0 then
                        invoke core.stmt_ptr
                        a3 = mem64[r0 + kyogre.SN_OFFSET]
                        a1 = mem64[stack + frame.idx]
                        addr_stack @a0, frame.seg_va
                        a2 = mem64[a0 + a1 * 8]
                        addr_stack @a0, frame.seg_msz
                        t0 = mem64[a0 + a1 * 8]
                    else
                        a3 = old_len
                    end
                    if a3 <=u a2 then
                        t1 = 0
                    else
                        t1 = a3
                        t1 -= a2
                    end
                    if t1 >u t0 then
                        t1 = t0
                    end
                    addr_stack @a0, frame.seg_fsz
                    mem64[a0 + a1 * 8] = t1
                    addr_stack @a0, frame.seg_fo
                    if t1 == 0 then
                        mem64[a0 + a1 * 8] = t1
                    else
                        mem64[a0 + a1 * 8] = cur_fo
                        movi @a2, GEX_PAGE_SIZE - 1
                        t1 += a2
                        a2 = ~a2
                        t1 &= a2
                        cur_fo += t1
                    end
                end
                a1 += 1
            end
            mem64[stack + frame.seg_end_fo] = cur_fo

            // 2. Resolve entry point (_start) inside SEG_RX
            a0 = 0
            addr.near @a1, .kn_start
            invoke core.find_ordinary_sym
            if r0 <s 0 then
                a0 = 0
                a1 = 0
                addr.near @a2, .m_gex_noent
                invoke sys.diag_err
                goto .fg_ret
            end
            a0 := r0
            invoke core.sym_ptr
            t0 = mem64[r0 + kyogre.SM_ADDR_DEF]
            if t0 == 0 then
                a0 = 0
                a1 = 0
                addr.near @a2, .m_gex_noent
                invoke sys.diag_err
                goto .fg_ret
            end
            a2 = mem64[r0 + kyogre.SM_ADDR]
            t1 = mem64[stack + frame.img_base]
            a2 -= t1
            mem64[stack + frame.entry_rva] = a2

            a1 = 0
            t0 = 0
            while a1 <u 8 do
                a0 = mem64[stack + frame.seg_cnt]
                if a1 >=u a0 then
                    break
                end
                a0 = gctx
                a0 += GC_SEG_KIND
                t1 = mem64[a0 + a1 * 8]
                if t1 == GEX_SEG_RX then
                    addr_stack @a0, frame.seg_va
                    a0 = mem64[a0 + a1 * 8]
                    addr_stack @a3, frame.seg_fsz
                    a3 = mem64[a3 + a1 * 8]
                    a3 += a0
                    if a2 >=u a0 then
                        if a2 <u a3 then
                            t0 = 1
                            break
                        end
                    end
                end
                a1 += 1
            end
            if t0 == 0 then
                a0 = 0
                a1 = 0
                addr.near @a2, .m_gex_ent_rx
                invoke sys.diag_err
                goto .fg_ret
            end

            // 3. Translate surviving RG_REQS into GEX ISA0 required_mask
            t0 = mem64[gctx + GC_ISA_REQS]
            a2 = 0
            t1 = mem64[state + kyogre.ST_ARCH]
            if t1 == kyogre.ARCH_AARCH64 then
                a0 = t0
                a0 &= kyogre.CPU_FEAT_ASIMD
                if a0 ~= 0 then
                    a2 |= 1
                end
            else
                a0 = t0
                a0 &= kyogre.CPU_FEAT_SSE2
                if a0 ~= 0 then
                    a2 |= 1
                end
                a0 = t0
                a0 &= kyogre.CPU_FEAT_SSE41
                if a0 ~= 0 then
                    a2 |= 4
                end
                a0 = t0
                a0 &= kyogre.CPU_FEAT_AVX
                if a0 ~= 0 then
                    a2 |= 16
                end
                a0 = t0
                a0 &= kyogre.CPU_FEAT_AVX2
                if a0 ~= 0 then
                    a2 |= 32
                end
                a0 = t0
                a0 &= kyogre.CPU_FEAT_FMA3
                if a0 ~= 0 then
                    a2 |= 64
                end
                a0 = t0
                a0 &= kyogre.CPU_FEAT_SHANI
                if a0 ~= 0 then
                    a2 |= 1024
                end
            end
            mem64[stack + frame.isa_mask] = a2

            // Optional DBG0 sidecar basename
            t0 = 0
            mem64[stack + frame.dbg_name] = t0
            mem64[stack + frame.dbg_nlen] = t0
            a0 = mem64[state + kyogre.ST_DEFOGGER_PATH]
            if a0 ~= 0 then
                a1 = a0
                a2 = a0
                movi @a3, 4096
                while t0 <u a3 do
                    t1 = mem8[a2]
                    if t1 == 0 then
                        break
                    end
                    if t1 == '/' then
                        a1 = a2
                        a1 += 1
                    end
                    a2 += 1
                    t0 += 1
                end
                a2 -= a1
                if a2 >u 256 then
                    a2 = 256
                end
                mem64[stack + frame.dbg_name] = a1
                mem64[stack + frame.dbg_nlen] = a2
            end

            // 4. Plan extension table in ascending raw u32 LE order: ISA0 < DBG0 < REL0
            a1 = 0
            a2 = mem64[stack + frame.isa_mask]
            if a2 ~= 0 then
                movi @t0, GEX_TAG_ISA0
                addr_stack @a0, frame.ext_tags
                mem64[a0 + a1 * 8] = t0
                addr_stack @a0, frame.ext_fo
                mem64[a0 + a1 * 8] = cur_fo
                t0 = 16
                addr_stack @a0, frame.ext_sz
                mem64[a0 + a1 * 8] = t0
                cur_fo += 16
                a1 += 1
            end

            movi @t0, GEX_TAG_DBG0
            addr_stack @a0, frame.ext_tags
            mem64[a0 + a1 * 8] = t0
            addr_stack @a0, frame.ext_fo
            mem64[a0 + a1 * 8] = cur_fo
            t0 = GEX_DBG_HDR_SIZE
            t1 = mem64[stack + frame.dbg_nlen]
            t0 += t1
            addr_stack @a0, frame.ext_sz
            mem64[a0 + a1 * 8] = t0
            t0 += 7
            t0 &= ~7
            cur_fo += t0
            a1 += 1

            t0 = mem64[gctx + GC_REL0_LEN]
            if t0 ~= 0 then
                movi @t1, GEX_TAG_REL0
                addr_stack @a0, frame.ext_tags
                mem64[a0 + a1 * 8] = t1
                addr_stack @a0, frame.ext_fo
                mem64[a0 + a1 * 8] = cur_fo
                t0 <<= 3
                addr_stack @a0, frame.ext_sz
                mem64[a0 + a1 * 8] = t0
                cur_fo += t0
                a1 += 1
            end
            mem64[stack + frame.ext_cnt] = a1

            // 5. Allocate exact final GEX1 output buffer (zero-initialized)
            a0 = cur_fo
            invoke sys.alloc
            new_buf = r0
            t0 = 0
            t1 = 0
            while t0 <u cur_fo do
                mem8[new_buf + t0] = t1
                t0 += 1
            end

            // Copy file-backed segment payloads from old_buf -> new_buf
            a1 = 0
            while a1 <u 8 do
                t0 = mem64[stack + frame.seg_cnt]
                if a1 >=u t0 then
                    break
                end
                addr_stack @a0, frame.seg_fsz
                a2 = mem64[a0 + a1 * 8]
                if a2 ~= 0 then
                    addr_stack @a0, frame.seg_va
                    a0 = mem64[a0 + a1 * 8]
                    addr_stack @a3, frame.seg_fo
                    a3 = mem64[a3 + a1 * 8]
                    t0 = 0
                    if a0 <u old_len then
                        t0 = old_len
                        t0 -= a0
                        if t0 >u a2 then
                            t0 = a2
                        end
                    end
                    a0 += old_buf
                    a3 += new_buf
                    t1 = 0
                    while t1 <u t0 do
                        r0 = mem8[a0 + t1]
                        mem8[a3 + t1] = r0
                        t1 += 1
                    end
                end
                a1 += 1
            end

            // Compute deterministic DBG0 build_id = SHA-256(segment payloads [4096 .. seg_end_fo))
            a0 = new_buf
            movi @t0, GEX_PAGE_SIZE
            a0 += t0
            a1 = mem64[stack + frame.seg_end_fo]
            a1 -= t0
            addr_stack @a2, frame.dbg_id
            invoke debug_info.sha256_compute

            // Write extension payloads into new_buf
            a1 = 0
            while a1 <u 8 do
                t0 = mem64[stack + frame.ext_cnt]
                if a1 >=u t0 then
                    break
                end
                addr_stack @a0, frame.ext_tags
                a2 = mem64[a0 + a1 * 8]
                addr_stack @a0, frame.ext_fo
                a3 = mem64[a0 + a1 * 8]
                a3 += new_buf
                movi @t0, GEX_TAG_ISA0
                if a2 == t0 then
                    t1 = mem64[stack + frame.isa_mask]
                    mem64[a3 + 0] = t1
                    t1 = 0
                    mem64[a3 + 8] = t1
                else
                    movi @t0, GEX_TAG_DBG0
                    if a2 == t0 then
                        addr_stack @a0, frame.dbg_id
                        t0 = 0
                        while t0 <u 32 do
                            t1 = mem8[a0 + t0]
                            mem8[a3 + t0] = t1
                            t0 += 1
                        end
                        t0 = mem64[stack + frame.dbg_nlen]
                        mem16[a3 + 32] = t0
                        t1 = 0
                        if t0 ~= 0 then
                            t1 = 1
                        end
                        mem16[a3 + 34] = t1
                        t1 = 0
                        mem32[a3 + 36] = t1:32
                        if t0 ~= 0 then
                            a0 = mem64[stack + frame.dbg_name]
                            a3 += 40
                            t1 = 0
                            while t1 <u t0 do
                                r0 = mem8[a0 + t1]
                                mem8[a3 + t1] = r0
                                t1 += 1
                            end
                        end
                    else
                        a0 = mem64[gctx + GC_REL0_BUF]
                        t0 = mem64[gctx + GC_REL0_LEN]
                        t1 = 0
                        while t1 <u t0 do
                            r0 = mem64[a0 + t1 * 8]
                            mem64[a3 + t1 * 8] = r0
                            t1 += 1
                        end
                    end
                end
                a1 += 1
            end

            // 6. Populate GexHeader (64B) at new_buf + 0
            movi @t0:32, GEX_MAGIC
            mem32[new_buf + 0] = t0:32
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_AARCH64 then
                t1 = GEX_ARCH_ARM64
            else
                t1 = GEX_ARCH_X64
            end
            mem8[new_buf + 4] = t1
            t0 = mem64[gctx + GC_IS_PIC]
            if t0 ~= 0 then
                t1 = GEX_KIND_USER
                a0:32 = GEX_F_PIC
            else
                t1 = GEX_KIND_KERNEL
                a0:32 = GEX_F_FIXED
            end
            mem8[new_buf + 5] = t1
            t0 = GEX_PAGE_SHIFT
            mem8[new_buf + 6] = t0
            t0 = mem64[stack + frame.seg_cnt]
            mem8[new_buf + 7] = t0
            t0 = mem64[stack + frame.ext_cnt]
            mem8[new_buf + 8] = t0
            mem32[new_buf + 12] = a0:32
            movi @t0:32, GEX_ABI_V1
            mem32[new_buf + 16] = t0:32
            t0 = mem64[stack + frame.img_base]
            mem64[new_buf + 24] = t0
            t0 = mem64[stack + frame.entry_rva]
            mem64[new_buf + 32] = t0
            t0 = mem64[stack + frame.img_span]
            mem64[new_buf + 40] = t0
            mem64[new_buf + 48] = cur_fo

            // Populate GexSegment[seg_cnt] at new_buf + 64
            a1 = 0
            a3 = new_buf
            a3 += GEX_HDR_SIZE
            while a1 <u 8 do
                t0 = mem64[stack + frame.seg_cnt]
                if a1 >=u t0 then
                    break
                end
                addr_stack @a0, frame.seg_va
                t0 = mem64[a0 + a1 * 8]
                mem64[a3 + 0] = t0
                addr_stack @a0, frame.seg_msz
                t0 = mem64[a0 + a1 * 8]
                mem64[a3 + 8] = t0
                addr_stack @a0, frame.seg_fo
                t0 = mem64[a0 + a1 * 8]
                mem64[a3 + 16] = t0
                addr_stack @a0, frame.seg_fsz
                t0 = mem64[a0 + a1 * 8]
                mem32[a3 + 24] = t0:32
                a0 = gctx
                a0 += GC_SEG_KIND
                t0 = mem64[a0 + a1 * 8]
                mem8[a3 + 28] = t0
                a3 += GEX_SEG_SIZE
                a1 += 1
            end

            // Populate GexExt[ext_cnt] right after segments
            a1 = 0
            while a1 <u 8 do
                t0 = mem64[stack + frame.ext_cnt]
                if a1 >=u t0 then
                    break
                end
                addr_stack @a0, frame.ext_tags
                t0 = mem64[a0 + a1 * 8]
                mem32[a3 + 0] = t0:32
                t0:32 = 0
                mem32[a3 + 4] = t0:32
                addr_stack @a0, frame.ext_fo
                t0 = mem64[a0 + a1 * 8]
                mem32[a3 + 8] = t0:32
                addr_stack @a0, frame.ext_sz
                t0 = mem64[a0 + a1 * 8]
                mem32[a3 + 12] = t0:32
                a3 += GEX_EXT_SIZE
                a1 += 1
            end

            // Compute header_crc32c over [0 .. meta_end) with [0x3C..0x40) == 0
            a1 = a3
            a1 -= new_buf
            a0 = new_buf
            invoke gex_crc32c_buf
            mem32[new_buf + 60] = r0:32

            // Install finalized GEX1 buffer into ST_OUT_BUF / ST_OUT_LEN
            mem64[state + kyogre.ST_OUT_BUF] = new_buf
            mem64[state + kyogre.ST_OUT_LEN] = cur_fo
            mem64[state + kyogre.ST_OUT_CAP] = cur_fo
        .fg_ret:
        end
        ret
    end
.kn_start:     byte "_start", 0
.m_gex_noent:  byte "GEX1 executable requires a defined '_start' entry label", 0
.m_gex_ent_rx: byte "GEX1 '_start' entry label must reside inside a SEG_RX executable segment", 0

align 4
// disasm_gex(a0=buf, a1=len) -> r0=1 ok / 0 malformed GEX1
disasm_gex:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let buf @ abi.s0, blen @ abi.s1, scnt @ abi.s2, segi @ abi.s3, garch @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(img_base: u64, dis_src: u64, exp_crc: u64), align 16
            buf = a0
            blen = a1
            if blen <u GEX_HDR_SIZE then
                goto .dg_bad
            end
            t0:32 = mem32[buf + 0]
            movi @t1:32, GEX_MAGIC
            if t0:32 ~= t1:32 then
                goto .dg_bad
            end
            garch = mem8[buf + 4]
            if garch ~= GEX_ARCH_X64 then
                if garch ~= GEX_ARCH_ARM64 then
                    goto .dg_bad
                end
            end
            scnt = mem8[buf + 7]
            if scnt == 0 then
                goto .dg_bad
            end
            if scnt >u GEX_MAX_SEGS then
                goto .dg_bad
            end
            t0 = mem8[buf + 8]
            if t0 >u GEX_MAX_EXTS then
                goto .dg_bad
            end
            t1 = mem64[buf + 48]
            if t1 ~= blen then
                goto .dg_bad
            end
            a1 = scnt
            a1 <<= 5
            a1 += GEX_HDR_SIZE
            t0 <<= 4
            a1 += t0
            if a1 >u blen then
                goto .dg_bad
            end
            // Verify header_crc32c
            a2:32 = mem32[buf + 60]
            mem64[stack + frame.exp_crc] = a2
            t0:32 = 0
            mem32[buf + 60] = t0:32
            a0 = buf
            invoke gex_crc32c_buf
            a2 = mem64[stack + frame.exp_crc]
            mem32[buf + 60] = a2:32
            if r0:32 ~= a2:32 then
                goto .dg_bad
            end

            t0 = mem64[buf + 24]
            mem64[stack + frame.img_base] = t0
            t0 = mem64[state + kyogre.ST_DIS_SRC]
            mem64[stack + frame.dis_src] = t0

            if garch == GEX_ARCH_ARM64 then
                t0 = kyogre.ARCH_AARCH64
                mem64[state + kyogre.ST_ARCH] = t0
            else
                t0 = kyogre.ARCH_X86
                mem64[state + kyogre.ST_ARCH] = t0
                t0 = 64
                mem64[state + kyogre.ST_DIS_BITS] = t0
            end

            t0 = mem64[stack + frame.dis_src]
            if t0 == 0 then
                addr.near @a0, .dg_hdr_p
                invoke sys.out_cstr
                if garch == GEX_ARCH_ARM64 then
                    addr.near @a0, .dg_a64
                else
                    addr.near @a0, .dg_x64
                end
                invoke sys.out_cstr
                addr.near @a0, .dg_base
                invoke sys.out_cstr
                a0 = mem64[stack + frame.img_base]
                invoke sys.out_hex
                addr.near @a0, .dg_ent
                invoke sys.out_cstr
                a0 = mem64[stack + frame.img_base]
                t1 = mem64[buf + 32]
                a0 += t1
                invoke sys.out_hex
                a0 = 10
                invoke sys.out_push_byte
            end

            segi = 0
            while segi <u scnt do
                a2 = segi
                a2 <<= 5
                a2 += buf
                a2 += GEX_HDR_SIZE
                t0 = mem8[a2 + 28]
                if t0 == GEX_SEG_RX then
                    t0 = mem64[a2 + 16]
                    a1:32 = mem32[a2 + 24]
                    t1 = t0
                    t1 += a1
                    if t1 >u blen then
                        goto .dg_bad
                    end
                    a0 = mem64[stack + frame.img_base]
                    t1 = mem64[a2 + 0]
                    a0 += t1
                    mem64[state + kyogre.ST_ORG] = a0
                    a0 = buf
                    a0 += t0
                    if garch == GEX_ARCH_ARM64 then
                        invoke a64_dis.disasm_buffer
                    else
                        invoke x86_dis.disasm_buffer
                    end
                end
                segi += 1
            end
            r0 = 1
            goto .dg_ret
        .dg_bad:
            r0 = 0
        .dg_ret:
        end
        ret
    end
.dg_hdr_p: byte "; GEX1 (", 0
.dg_x64:   byte "x86_64", 0
.dg_a64:   byte "aarch64", 0
.dg_base:  byte ") base=", 0
.dg_ent:   byte " entry=", 0
