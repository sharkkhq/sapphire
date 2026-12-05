// std/gex.asm — Layer 1: Freestanding Integer-Only (no_simd) GEX1 Validator & Parser
// Normative specification: sharkkhq/groudon docs/spec/11-gex-executable-format.md (§5.1)
// Dependencies: Layer 0 (std/abi/gex.asm), Layer 1 (std/hash/crc32c.asm).
// Zero heap allocations, zero hidden mutable globals, 0 bytes emitted on import, <= 1 KiB stack,
// 100% --no-simd + --contracts PROVEN on both sysv_x64 and aapcs64.
// Callers emitting gex.text must also emit crc.rodata and crc.text.

import "abi/gex.asm" as gex
import "hash/crc32c.asm" as crc

if_arch x86
    bits 64
end

// ---- Validation Policy Flags (GexPolicy.flags) ----
GEX_VAL_F_CHECK_ISA0    = 1 << 0    // also run gex_validate_isa0 against host_isa_mask
GEX_VAL_F_CHECK_REL0    = 1 << 1    // also run gex_validate_rel0 if REL0 is present
GEX_VAL_F_CHECK_TLS0    = 1 << 2    // also run gex_validate_tls0 if TLS0 is present
GEX_VAL_F_ALL           = GEX_VAL_F_CHECK_ISA0 | GEX_VAL_F_CHECK_REL0 | GEX_VAL_F_CHECK_TLS0

// ---- Caller-Owned Validation Policy (16 bytes; fits <= 4 GP args cleanly) ----
struct GexPolicy, layout=c
    expected_arch:   u8         // +0  0 = any valid arch (X64|ARM64), else GEX_ARCH_*
    expected_kind:   u8         // +1  0 = any valid kind (KERNEL|USER|LIB), else GEX_KIND_*
    host_page_shift: u8         // +2  minimum acceptable granule: 12, 14, or 16 (0 = 12)
    _pad0:           u8         // +3
    flags:           u32        // +4  GEX_VAL_F_*
    host_isa_mask:   u64        // +8  host CPU feature bitmask (for GEX_VAL_F_CHECK_ISA0)
end
assert GexPolicy.SIZE == 16

// ---- Caller-Owned Validated Image Summary (128 bytes) ----
struct GexInfo, layout=c
    image_base:      u64        // +0
    entry_rva:       u64        // +8
    image_span:      u64        // +16
    file_bytes:      u64        // +24
    page_size:       u64        // +32  1 << page_shift
    seg_payload_end: u64        // +40  page-aligned end of last file-backed segment
    meta_end:        u32        // +48  64 + seg_count*32 + ext_count*16
    flags:           u32        // +52  GexHeader.flags
    stack_bytes:     u32        // +56  resolved stack size (0 for KERNEL/LIB)
    arch:            u8         // +60
    kind:            u8         // +61
    page_shift:      u8         // +62
    seg_count:       u8         // +63
    ext_count:       u8         // +64
    entry_seg_idx:   u8         // +65  0..7 or 0xFF (for LIB with entry_rva==0)
    _pad0:           u16        // +66
    isa0_off:        u32        // +68  0 if absent
    isa0_size:       u32        // +72
    rel0_off:        u32        // +76
    rel0_size:       u32        // +80
    tls0_off:        u32        // +84
    tls0_size:       u32        // +88
    sig0_off:        u32        // +92
    sig0_size:       u32        // +96
    dbg0_off:        u32        // +100
    dbg0_size:       u32        // +104
    unw0_off:        u32        // +108
    unw0_size:       u32        // +112
    cap0_off:        u32        // +116
    cap0_size:       u32        // +120
    sym0_off:        u32        // +124 (sym0_size queried via gex_find_ext if needed)
end
assert GexInfo.SIZE == 128

if_abi none
else

// ============================================================================
// Machine-Checkable Contracts (all <= 4 GP args, <= 1 KiB stack, --no-simd)
// ============================================================================

contract gex_header_crc32c
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end

contract gex_get_seg
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg1, flags
    stack_max 0
    stack_net 0
end

contract gex_find_ext
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract gex_validate_isa0
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract gex_validate_tls0
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 80
    stack_net 0
end

contract gex_validate_rel0
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end

contract gex_validate
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 800
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=4

// gex_header_crc32c(arg0=buf, arg1=meta_end) -> ret0=u32 Castagnoli CRC32C with [0x3C..0x40)=0
gex_header_crc32c:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let buf_s @ abi.s0, end_s @ abi.s1

        if a0 == 0 then
            r0 = 0
            ret
        end
        if a1 <u gex.GexHeader.SIZE then
            r0 = 0
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, locals(z4: u32), align 16
            buf_s = a0
            end_s = a1
            t0:32 = 0
            mem32[stack + frame.z4] = t0:32

            // 1. CRC bytes [0 .. 0x3C)
            a0:32 = 0
            a1 = buf_s
            a2 = gex.GexHeader.header_crc32c
            invoke crc.crc32c_update

            // 2. CRC 4 zero bytes for [0x3C .. 0x40)
            a0:32 := r0:32
            addr_stack @a1, frame.z4
            a2 = 4
            invoke crc.crc32c_update

            // 3. CRC trailing segment & extension tables [0x40 .. meta_end)
            if end_s >u gex.GexHeader.SIZE then
                a0:32 := r0:32
                a1 = buf_s
                a1 += gex.GexHeader.SIZE
                a2 = end_s
                a2 -= gex.GexHeader.SIZE
                invoke crc.crc32c_update
            end
        end
        ret
    end

// gex_get_seg(arg0=validated_buf, arg1=idx) -> ret0=GexSegment*
// Unchecked accessor for already-validated GEX1 header buffer with idx < seg_count.
gex_get_seg:
    do
        let buf @ abi.arg0, idx @ abi.arg1, res @ abi.ret0
        res := buf
        idx <<= 5                               // * GexSegment.SIZE (32)
        res += gex.GexHeader.SIZE
        res += idx
        ret
    end

// gex_find_ext(arg0=buf, arg1=buf_len, arg2=tag:u32) -> (ret0=GexExt*_or_0, ret1=1_found/0_not)
gex_find_ext:
    do
        let buf @ abi.arg0, blen @ abi.arg1, tag @ abi.arg2, cnt @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1

        if buf == 0 then
            goto .fe_none
        end
        if blen <u gex.GexHeader.SIZE then
            goto .fe_none
        end
        t0:32 = mem32[buf + gex.GexHeader.magic]
        movi @t1:32, gex.GEX_MAGIC
        if t0:32 ~= t1:32 then
            goto .fe_none
        end
        t0:32 = mem8[buf + gex.GexHeader.seg_count]
        cnt:32 = mem8[buf + gex.GexHeader.ext_count]
        if t0:32 >u gex.GEX_MAX_SEGS then
            goto .fe_none
        end
        if cnt:32 >u gex.GEX_MAX_EXTS then
            goto .fe_none
        end
        // meta_end = 64 + seg_count*32 + ext_count*16
        t0 <<= 5
        t0 += gex.GexHeader.SIZE
        t1 = cnt
        t1 <<= 4
        t1 += t0
        if t1 >u blen then
            goto .fe_none
        end
        // t0 = byte offset of ext[0]
        t0 += buf
        t1 = 0
        while t1 <u cnt do
            blen:32 = mem32[t0 + gex.GexExt.tag]
            if blen:32 == tag:32 then
                r0 = t0
                r1 = 1
                ret
            end
            t0 += gex.GexExt.SIZE
            t1 += 1
        end
    .fe_none:
        r0 = 0
        r1 = 0
        ret
    end

// gex_validate_isa0(arg0=buf, arg1=len, arg2=const GexInfo*, arg3=host_isa_mask) -> GEX_OK / GEX_ERR_INVAL / GEX_ERR_UNSUPPORTED
gex_validate_isa0:
    do
        let buf @ abi.arg0, blen @ abi.arg1, info @ abi.arg2, host_m @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

        if buf == 0 then
            movi @r0, gex.GEX_ERR_INVAL
            ret
        end
        if info == 0 then
            movi @r0, gex.GEX_ERR_INVAL
            ret
        end
        t0:32 = mem32[info + GexInfo.isa0_off]
        if t0:32 == 0 then
            r0 = gex.GEX_OK
            ret
        end
        t1:32 = mem32[info + GexInfo.isa0_size]
        if t1:32 ~= gex.GexIsaDesc.SIZE then
            movi @r0, gex.GEX_ERR_INVAL
            ret
        end
        t1 += t0
        if t1 >u blen then
            movi @r0, gex.GEX_ERR_INVAL
            ret
        end
        t0 += buf
        t1 = mem64[t0 + gex.GexIsaDesc.required_mask]
        host_m = ~host_m
        t1 &= host_m
        if t1 ~= 0 then
            movi @r0, gex.GEX_ERR_UNSUPPORTED
            ret
        end
        r0 = gex.GEX_OK
        ret
    end

// gex_validate_tls0(arg0=buf, arg1=len, arg2=const GexInfo*, arg3=GexTlsDesc*_or_0) -> GEX_OK / GEX_ERR_INVAL
gex_validate_tls0:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let buf_s @ abi.s0, info_s @ abi.s1, desc_s @ abi.s2, rva_s @ abi.s3, fsz_s @ abi.s4

        if a0 == 0 then
            movi @r0, gex.GEX_ERR_INVAL
            ret
        end
        if a2 == 0 then
            movi @r0, gex.GEX_ERR_INVAL
            ret
        end
        t0:32 = mem32[a2 + GexInfo.tls0_off]
        if t0:32 == 0 then
            r0 = gex.GEX_OK
            ret
        end
        t1:32 = mem32[a2 + GexInfo.tls0_size]
        if t1:32 ~= gex.GexTlsDesc.SIZE then
            movi @r0, gex.GEX_ERR_INVAL
            ret
        end
        t1 += t0
        if t1 >u a1 then
            movi @r0, gex.GEX_ERR_INVAL
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            buf_s = a0
            info_s = a2
            desc_s = a0
            desc_s += t0

            // Check _pad[7] == 0
            a0 = desc_s
            a0 += 17
            t0 = 0
            while t0 <u 7 do
                t1 = mem8[a0 + t0]
                if t1 ~= 0 then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .vt_done
                end
                t0 += 1
            end

            // Check align_shift <= 12, 1 <= mem_size <= GEX_MAX_TLS_BYTES, file_size <= mem_size
            t0 = mem8[desc_s + gex.GexTlsDesc.align_shift]
            if t0 >u 12 then
                movi @r0, gex.GEX_ERR_INVAL
                goto .vt_done
            end
            fsz_s:32 = mem32[desc_s + gex.GexTlsDesc.file_size]
            t0:32 = mem32[desc_s + gex.GexTlsDesc.mem_size]
            if t0:32 == 0 then
                movi @r0, gex.GEX_ERR_INVAL
                goto .vt_done
            end
            movi @t1:32, gex.GEX_MAX_TLS_BYTES
            if t0:32 >u t1:32 then
                movi @r0, gex.GEX_ERR_INVAL
                goto .vt_done
            end
            if fsz_s:32 >u t0:32 then
                movi @r0, gex.GEX_ERR_INVAL
                goto .vt_done
            end

            rva_s = mem64[desc_s + gex.GexTlsDesc.template_rva]
            if fsz_s == 0 then
                if rva_s ~= 0 then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .vt_done
                end
            else
                // template [rva_s, rva_s + fsz_s) must lie strictly inside a SEG_RO or SEG_RO_REL file slice
                a0 = rva_s
                a0 += fsz_s
                if a0 <u rva_s then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .vt_done
                end
                a1 = mem8[info_s + GexInfo.seg_count]
                a2 = 0
                t0 = 0                          // found
                while a2 <u a1 do
                    t1 = a2
                    t1 <<= 5
                    t1 += buf_s
                    t1 += gex.GexHeader.SIZE
                    a4 = mem8[t1 + gex.GexSegment.kind]
                    if a4 == gex.SEG_RO then
                        goto .vt_chk_rng
                    elseif a4 == gex.SEG_RO_REL then
                    .vt_chk_rng:
                        a4 = mem64[t1 + gex.GexSegment.vaddr_rva]
                        if rva_s >=u a4 then
                            t1:32 = mem32[t1 + gex.GexSegment.file_size]
                            a4 += t1
                            if a0 <=u a4 then
                                t0 = 1
                                break
                            end
                        end
                    end
                    a2 += 1
                end
                if t0 == 0 then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .vt_done
                end
            end

            if a3 ~= 0 then
                t0 = mem64[desc_s + 0]
                mem64[a3 + 0] = t0
                t0 = mem64[desc_s + 8]
                mem64[a3 + 8] = t0
                t0 = mem64[desc_s + 16]
                mem64[a3 + 16] = t0
            end
            r0 = gex.GEX_OK
        .vt_done:
        end
        ret
    end

// gex_validate_rel0(arg0=buf, arg1=len, arg2=const GexInfo*) -> GEX_OK / GEX_ERR_INVAL
// Validates REL0: size % 8 == 0, 1..65536 u64 RVAs, strictly ascending, 8B-aligned, each [rva, rva+8)
// strictly inside a SEG_RO_REL or SEG_RW file-backed range (rejects SEG_RX, SEG_RO, .bss, unmapped).
gex_validate_rel0:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let buf_s @ abi.s0, rel_s @ abi.s1, cnt_s @ abi.s2, idx_s @ abi.s3, seg_i @ abi.s4

        if a0 == 0 then
            movi @r0, gex.GEX_ERR_INVAL
            ret
        end
        if a2 == 0 then
            movi @r0, gex.GEX_ERR_INVAL
            ret
        end
        t0:32 = mem32[a2 + GexInfo.rel0_off]
        if t0:32 == 0 then
            r0 = gex.GEX_OK
            ret
        end
        t1:32 = mem32[a2 + GexInfo.rel0_size]
        if t1:32 == 0 then
            movi @r0, gex.GEX_ERR_INVAL
            ret
        end
        a3 = t1
        a3 &= 7
        if a3 ~= 0 then
            movi @r0, gex.GEX_ERR_INVAL
            ret
        end
        movi @a3, gex.GEX_CAP_REL0
        if t1 >u a3 then
            movi @r0, gex.GEX_ERR_INVAL
            ret
        end
        a3 = t0
        a3 += t1
        if a3 >u a1 then
            movi @r0, gex.GEX_ERR_INVAL
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(prev_rva: u64, scnt: u64), align 16
            buf_s = a0
            rel_s = a0
            rel_s += t0
            cnt_s = t1
            cnt_s >>= 3                         // count = size / 8 (1..65536)
            t0 = mem8[a2 + GexInfo.seg_count]
            mem64[stack + frame.scnt] = t0
            idx_s = 0
            seg_i = 0

            while idx_s <u cnt_s do
                a4 = mem64[rel_s + idx_s * 8]   // rva
                t0 = a4
                t0 &= 7
                if t0 ~= 0 then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .vr_done
                end
                if idx_s ~= 0 then
                    t0 = mem64[stack + frame.prev_rva]
                    if a4 <=u t0 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .vr_done
                    end
                end
                mem64[stack + frame.prev_rva] = a4
                a5 = a4
                a5 += 8
                if a5 <u a4 then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .vr_done
                end

                // Advance monotone segment cursor until seg.vaddr_rva + seg.file_size > rva
                t0 = 0                          // matched flag
                while seg_i <u 16 do
                    t1 = mem64[stack + frame.scnt]
                    if seg_i >=u t1 then
                        break
                    end
                    a0 = seg_i
                    a0 <<= 5
                    a0 += buf_s
                    a0 += gex.GexHeader.SIZE
                    a1 = mem64[a0 + gex.GexSegment.vaddr_rva]
                    a2:32 = mem32[a0 + gex.GexSegment.file_size]
                    a3 = a1
                    a3 += a2                    // seg file-backed VA end
                    if a4 >=u a3 then
                        seg_i += 1
                        continue
                    end
                    // rva < seg_file_end: must be >= seg.vaddr_rva, a5 <= seg_file_end, and kind RO_REL or RW!
                    if a4 <u a1 then
                        break
                    end
                    if a5 >u a3 then
                        break
                    end
                    a1 = mem8[a0 + gex.GexSegment.kind]
                    if a1 == gex.SEG_RO_REL then
                        t0 = 1
                    elseif a1 == gex.SEG_RW then
                        t0 = 1
                    end
                    break
                end
                if t0 == 0 then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .vr_done
                end
                idx_s += 1
            end
            r0 = gex.GEX_OK
        .vr_done:
        end
        ret
    end

// gex_validate(arg0=buf, arg1=buf_len, arg2=const GexPolicy*_or_0, arg3=GexInfo*_or_0) -> GEX_OK / GEX_ERR_*
// Full §5.1 validation using a one-time 448B stack snapshot (P0-1 TOCTOU-safe), 0 heap, 0 SIMD.
gex_validate:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let buf_s @ abi.s0, len_s @ abi.s1, pol_s @ abi.s2, info_s @ abi.s3, snap_s @ abi.s4

        if a0 == 0 then
            movi @r0, gex.GEX_ERR_INVAL
            ret
        end
        if a1 <u gex.GexHeader.SIZE then
            movi @r0, gex.GEX_ERR_INVAL
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(snap: u8[gex.GEX_MAX_HDR_BYTES], info_loc: GexInfo, prev_va: u64, prev_fo: u64, prev_tag: u64, ext_base: u64, scnt: u64, ecnt: u64, idx: u64, entry_ok: u64, pg: u64), align 16
            buf_s = a0
            len_s = a1
            pol_s = a2
            if a3 ~= 0 then
                info_s = a3
            else
                addr_stack @info_s, frame.info_loc
            end
            addr_stack @snap_s, frame.snap

            // Zero GexInfo (128 bytes)
            t0 = 0
            t1 = 0
            while t0 <u GexInfo.SIZE do
                mem64[info_s + t0] = t1
                t0 += 8
            end
            t0 = 0xff
            mem8[info_s + GexInfo.entry_seg_idx] = t0

            // 1. P0-1 one-time stack snapshot of min(len_s, 448) bytes
            a4 = len_s
            movi @t0, gex.GEX_MAX_HDR_BYTES
            if a4 >u t0 then
                a4 = t0
            end
            t0 = 0
            while t0 <u a4 do
                t1 = mem8[buf_s + t0]
                mem8[snap_s + t0] = t1
                t0 += 1
            end

            // 2. Header checks
            t0:32 = mem32[snap_s + gex.GexHeader.magic]
            movi @t1:32, gex.GEX_MAGIC
            if t0:32 ~= t1:32 then
                movi @r0, gex.GEX_ERR_INVAL
                goto .gv_done
            end

            // arch (1=X64, 2=ARM64; RV64=3 unsupported) + abi_version major == 1
            a4 = mem8[snap_s + gex.GexHeader.arch]
            if a4 ~= gex.GEX_ARCH_X64 then
                if a4 ~= gex.GEX_ARCH_ARM64 then
                    movi @r0, gex.GEX_ERR_UNSUPPORTED
                    goto .gv_done
                end
            end
            if pol_s ~= 0 then
                t0 = mem8[pol_s + GexPolicy.expected_arch]
                if t0 ~= 0 then
                    if a4 ~= t0 then
                        movi @r0, gex.GEX_ERR_UNSUPPORTED
                        goto .gv_done
                    end
                end
            end
            mem8[info_s + GexInfo.arch] = a4

            t0:32 = mem32[snap_s + gex.GexHeader.abi_version]
            t0:32 >>= 16
            if t0:32 ~= 1 then
                movi @r0, gex.GEX_ERR_UNSUPPORTED
                goto .gv_done
            end

            // kind (1=KERNEL, 2=USER, 3=LIB)
            a4 = mem8[snap_s + gex.GexHeader.kind]
            if a4 <u gex.GEX_KIND_KERNEL then
                movi @r0, gex.GEX_ERR_INVAL
                goto .gv_done
            end
            if a4 >u gex.GEX_KIND_LIB then
                movi @r0, gex.GEX_ERR_INVAL
                goto .gv_done
            end
            if pol_s ~= 0 then
                t0 = mem8[pol_s + GexPolicy.expected_kind]
                if t0 ~= 0 then
                    if a4 ~= t0 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                end
            end
            mem8[info_s + GexInfo.kind] = a4

            // page_shift in {12, 14, 16} and >= host_page_shift
            a4 = mem8[snap_s + gex.GexHeader.page_shift]
            if a4 == 12 then
                movi @t1, 4096
            elseif a4 == 14 then
                movi @t1, 16384
            elseif a4 == 16 then
                movi @t1, 65536
            else
                movi @r0, gex.GEX_ERR_INVAL
                goto .gv_done
            end
            mem64[stack + frame.pg] = t1
            if pol_s ~= 0 then
                t0 = mem8[pol_s + GexPolicy.host_page_shift]
                if t0 ~= 0 then
                    if a4 <u t0 then
                        movi @r0, gex.GEX_ERR_UNSUPPORTED
                        goto .gv_done
                    end
                end
            end
            mem8[info_s + GexInfo.page_shift] = a4
            t1 = mem64[stack + frame.pg]
            mem64[info_s + GexInfo.page_size] = t1

            // seg_count in 1..8, ext_count in 0..8
            a4 = mem8[snap_s + gex.GexHeader.seg_count]
            if a4 == 0 then
                movi @r0, gex.GEX_ERR_INVAL
                goto .gv_done
            end
            if a4 >u gex.GEX_MAX_SEGS then
                movi @r0, gex.GEX_ERR_INVAL
                goto .gv_done
            end
            mem64[stack + frame.scnt] = a4
            mem8[info_s + GexInfo.seg_count] = a4

            a5 = mem8[snap_s + gex.GexHeader.ext_count]
            if a5 >u gex.GEX_MAX_EXTS then
                movi @r0, gex.GEX_ERR_INVAL
                goto .gv_done
            end
            mem64[stack + frame.ecnt] = a5
            mem8[info_s + GexInfo.ext_count] = a5

            // _pad0[3] == 0 and reserved0 == 0
            t0 = mem8[snap_s + 9]
            t1 = mem8[snap_s + 10]
            t0 |= t1
            t1 = mem8[snap_s + 11]
            t0 |= t1
            t1:32 = mem32[snap_s + gex.GexHeader.reserved0]
            t0 |= t1
            if t0 ~= 0 then
                movi @r0, gex.GEX_ERR_INVAL
                goto .gv_done
            end

            // flags: exact FIXED XOR PIC, no unknown bits
            t0:32 = mem32[snap_s + gex.GexHeader.flags]
            if t0:32 ~= gex.GEX_F_FIXED then
                if t0:32 ~= gex.GEX_F_PIC then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .gv_done
                end
            end
            mem32[info_s + GexInfo.flags] = t0:32

            // file_bytes == len_s and >= page_size
            t0 = mem64[snap_s + gex.GexHeader.file_bytes]
            if t0 ~= len_s then
                movi @r0, gex.GEX_ERR_INVAL
                goto .gv_done
            end
            t1 = mem64[stack + frame.pg]
            if t0 <u t1 then
                movi @r0, gex.GEX_ERR_INVAL
                goto .gv_done
            end
            mem64[info_s + GexInfo.file_bytes] = t0

            // image_base page-aligned; image_span > 0 and page-aligned
            a4 = t1
            a4 -= 1                             // page_mask
            t0 = mem64[snap_s + gex.GexHeader.image_base]
            t1 = t0
            t1 &= a4
            if t1 ~= 0 then
                movi @r0, gex.GEX_ERR_INVAL
                goto .gv_done
            end
            mem64[info_s + GexInfo.image_base] = t0

            t0 = mem64[snap_s + gex.GexHeader.image_span]
            if t0 == 0 then
                movi @r0, gex.GEX_ERR_INVAL
                goto .gv_done
            end
            t1 = t0
            t1 &= a4
            if t1 ~= 0 then
                movi @r0, gex.GEX_ERR_INVAL
                goto .gv_done
            end
            mem64[info_s + GexInfo.image_span] = t0

            t0 = mem64[snap_s + gex.GexHeader.entry_rva]
            mem64[info_s + GexInfo.entry_rva] = t0

            // stack_bytes check
            t0:32 = mem32[snap_s + gex.GexHeader.stack_bytes]
            t1 = mem8[info_s + GexInfo.kind]
            if t1 == gex.GEX_KIND_USER then
                if t0:32 ~= 0 then
                    a5 = t0
                    a5 &= a4
                    if a5 ~= 0 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                    movi @a5:32, gex.GEX_MAX_STACK_BYTES
                    if t0:32 >u a5:32 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                else
                    movi @t0:32, gex.GEX_DEFAULT_STACK_BYTES
                end
            else
                if t0:32 ~= 0 then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .gv_done
                end
            end
            mem32[info_s + GexInfo.stack_bytes] = t0:32

            // Compute meta_end = 64 + scnt*32 + ecnt*16 and verify header_crc32c!
            a4 = mem64[stack + frame.scnt]
            a4 <<= 5
            a4 += gex.GexHeader.SIZE
            mem64[stack + frame.ext_base] = a4  // offset of ext[0] inside snap_s
            a5 = mem64[stack + frame.ecnt]
            a5 <<= 4
            a5 += a4                            // meta_end (<= 448)
            mem32[info_s + GexInfo.meta_end] = a5:32

            t0:32 = mem32[snap_s + gex.GexHeader.header_crc32c]
            mem64[stack + frame.prev_tag] = t0  // save expected CRC32C
            t1:32 = 0
            mem32[snap_s + gex.GexHeader.header_crc32c] = t1:32
            a0 = snap_s
            a1 = a5
            invoke crc.crc32c_hash
            t0 = mem64[stack + frame.prev_tag]
            if r0:32 ~= t0:32 then
                movi @r0, gex.GEX_ERR_INVAL
                goto .gv_done
            end

            // Verify zero page-0 padding [meta_end .. page_size)
            a4:32 = mem32[info_s + GexInfo.meta_end]
            a5 = mem64[stack + frame.pg]
            while a4 <u a5 do
                t0 = mem8[buf_s + a4]
                if t0 ~= 0 then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .gv_done
                end
                a4 += 1
            end

            // 3. Segment validation pass (O(seg_count), seg_count <= 8)
            t0 = 0
            mem64[stack + frame.prev_va] = t0
            mem64[stack + frame.prev_fo] = a5   // file-backed segments must start >= page_size
            mem64[stack + frame.entry_ok] = t0
            mem64[stack + frame.idx] = t0
            // For GEX_KIND_LIB with entry_rva == 0, no RX entry required
            t0 = mem8[info_s + GexInfo.kind]
            if t0 == gex.GEX_KIND_LIB then
                t1 = mem64[info_s + GexInfo.entry_rva]
                if t1 == 0 then
                    t0 = 1
                    mem64[stack + frame.entry_ok] = t0
                end
            end

            while t0 <u 100 do
                a4 = mem64[stack + frame.idx]
                a5 = mem64[stack + frame.scnt]
                if a4 >=u a5 then
                    break
                end
                a0 = a4
                a0 <<= 5
                a0 += snap_s
                a0 += gex.GexHeader.SIZE        // GexSegment*

                // kind in 1..4, unknown flags == 0, _pad == 0
                a1 = mem8[a0 + gex.GexSegment.kind]
                if a1 <u gex.SEG_RX then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .gv_done
                end
                if a1 >u gex.SEG_RW then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .gv_done
                end
                t0 = mem8[a0 + gex.GexSegment.flags]
                t1 = t0
                t1 &= ~gex.SEG_F_KNOWN_MASK
                if t1 ~= 0 then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .gv_done
                end
                t1 = mem16[a0 + gex.GexSegment._pad]
                if t1 ~= 0 then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .gv_done
                end

                // Check vaddr_rva, mem_size (>0), file_off page-aligned
                a5 = mem64[stack + frame.pg]
                a5 -= 1
                a2 = mem64[a0 + gex.GexSegment.vaddr_rva]
                a3 = mem64[a0 + gex.GexSegment.mem_size]
                if a3 == 0 then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .gv_done
                end
                t1 = a2
                t1 |= a3
                t1 &= a5
                if t1 ~= 0 then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .gv_done
                end
                // VA gap (honor SEG_F_GUARD_LOW on current seg; use a4 as scratch, keeping a0=GexSegment* intact!)
                t1 = mem64[stack + frame.prev_va]
                a4 = t0
                a4 &= gex.SEG_F_GUARD_LOW
                if a4 ~= 0 then
                    a4 = mem64[stack + frame.pg]
                    t1 += a4
                    if t1 <u a4 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                end
                if a2 <u t1 then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .gv_done
                end
                // vaddr_rva + mem_size <= image_span (overflow-safe)
                t1 = a2
                t1 += a3
                if t1 <u a2 then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .gv_done
                end
                a4 = mem64[info_s + GexInfo.image_span]
                if t1 >u a4 then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .gv_done
                end
                // Record prev_va (+ guard page if SEG_F_GUARD_HIGH)
                a4 = t0
                a4 &= gex.SEG_F_GUARD_HIGH
                if a4 ~= 0 then
                    a4 = mem64[stack + frame.pg]
                    t1 += a4
                    if t1 <u a4 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                end
                mem64[stack + frame.prev_va] = t1

                // File range checks per segment kind (a0=GexSegment* still live, reload a4=idx)
                a4 = mem64[stack + frame.idx]
                t0 = mem64[a0 + gex.GexSegment.file_off]
                t1:32 = mem32[a0 + gex.GexSegment.file_size]
                a0 = t0
                a0 &= a5
                if a0 ~= 0 then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .gv_done
                end
                if a1 ~= gex.SEG_RW then
                    // SEG_RX / SEG_RO / SEG_RO_REL: file_size == mem_size, file_off >= page_size
                    if t1 ~= a3 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                else
                    // SEG_RW: 0 <= file_size <= mem_size
                    if t1 >u a3 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                end
                if t1 == 0 then
                    if t0 ~= 0 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                else
                    a0 = mem64[stack + frame.prev_fo]
                    if t0 <u a0 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                    // align_up(file_off + file_size, page_size) <= len_s
                    a0 = t0
                    a0 += t1
                    if a0 <u t0 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                    a0 += a5
                    if a0 <u a5 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                    a5 = ~a5
                    a0 &= a5
                    if a0 >u len_s then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                    mem64[stack + frame.prev_fo] = a0
                end

                // Check entry_rva inside SEG_RX file-backed range
                if a1 == gex.SEG_RX then
                    a0 = mem64[info_s + GexInfo.entry_rva]
                    if a0 >=u a2 then
                        t0 = a2
                        t0 += t1
                        if a0 <u t0 then
                            t0 = 1
                            mem64[stack + frame.entry_ok] = t0
                            mem8[info_s + GexInfo.entry_seg_idx] = a4
                        end
                    end
                end

                a4 += 1
                mem64[stack + frame.idx] = a4
                t0 = 0
            end

            t0 = mem64[stack + frame.entry_ok]
            if t0 == 0 then
                movi @r0, gex.GEX_ERR_INVAL
                goto .gv_done
            end
            t0 = mem64[stack + frame.prev_fo]
            mem64[info_s + GexInfo.seg_payload_end] = t0

            // 4. Extension validation pass (O(ext_count), <= 8 entries + pairwise non-overlap)
            t0 = 0
            mem64[stack + frame.idx] = t0
            mem64[stack + frame.prev_tag] = t0
            while t0 <u 100 do
                a4 = mem64[stack + frame.idx]
                a5 = mem64[stack + frame.ecnt]
                if a4 >=u a5 then
                    break
                end
                a0 = a4
                a0 <<= 4
                t0 = mem64[stack + frame.ext_base]
                a0 += t0
                a0 += snap_s                    // GexExt*

                a1:32 = mem32[a0 + gex.GexExt.tag]
                if a4 ~= 0 then
                    t0 = mem64[stack + frame.prev_tag]
                    if a1 <=u t0 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                end
                mem64[stack + frame.prev_tag] = a1

                a2:32 = mem32[a0 + gex.GexExt.flags]
                t0 = a2
                t0 &= ~gex.EXT_F_KNOWN_MASK
                if t0 ~= 0 then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .gv_done
                end
                a3:32 = mem32[a0 + gex.GexExt.file_off]
                a5:32 = mem32[a0 + gex.GexExt.size]
                if a5 == 0 then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .gv_done
                end
                t0 = a3
                t0 &= 7
                if t0 ~= 0 then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .gv_done
                end
                t1 = a3
                t1 += a5                        // ext_end
                if t1 >u len_s then
                    movi @r0, gex.GEX_ERR_INVAL
                    goto .gv_done
                end

                // Placement check: EXT_F_MAPPED inside one SEG_RO slice, else unmapped tail [seg_payload_end, file_bytes]
                t0 = a2
                t0 &= gex.EXT_F_MAPPED
                if t0 ~= 0 then
                    t0 = 0                      // si
                    a5 = mem64[stack + frame.scnt]
                    while t0 <u a5 do
                        a0 = t0
                        a0 <<= 5
                        a0 += snap_s
                        a0 += gex.GexHeader.SIZE
                        a2 = mem8[a0 + gex.GexSegment.kind]
                        if a2 == gex.SEG_RO then
                            a2 = mem64[a0 + gex.GexSegment.file_off]
                            if a3 >=u a2 then
                                a0:32 = mem32[a0 + gex.GexSegment.file_size]
                                a2 += a0
                                if t1 <=u a2 then
                                    break
                                end
                            end
                        end
                        t0 += 1
                    end
                    if t0 >=u a5 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                else
                    t0 = mem64[info_s + GexInfo.seg_payload_end]
                    if a3 <u t0 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                    // Pairwise non-overlap against all earlier unmapped extensions [0 .. a4)
                    t0 = 0
                    while t0 <u a4 do
                        a0 = t0
                        a0 <<= 4
                        a5 = mem64[stack + frame.ext_base]
                        a0 += a5
                        a0 += snap_s
                        a5:32 = mem32[a0 + gex.GexExt.flags]
                        a5 &= gex.EXT_F_MAPPED
                        if a5 == 0 then
                            a2:32 = mem32[a0 + gex.GexExt.file_off]
                            a5:32 = mem32[a0 + gex.GexExt.size]
                            a5 += a2            // other_end
                            // overlap iff (a3 < other_end) && (a2 < t1)
                            if a3 <u a5 then
                                if a2 <u t1 then
                                    movi @r0, gex.GEX_ERR_INVAL
                                    goto .gv_done
                                end
                            end
                        end
                        t0 += 1
                    end
                end

                // Reload ext flags & size and enforce standard registry caps & record into GexInfo
                a0 = a4
                a0 <<= 4
                t0 = mem64[stack + frame.ext_base]
                a0 += t0
                a0 += snap_s
                a2:32 = mem32[a0 + gex.GexExt.flags]
                a5:32 = mem32[a0 + gex.GexExt.size]

                movi @t0:32, gex.GEX_EXT_ISA0
                if a1:32 == t0:32 then
                    if a5 ~= gex.GEX_CAP_ISA0 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                    t1 = a2
                    t1 &= gex.EXT_F_MAPPED
                    if t1 ~= 0 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                    mem32[info_s + GexInfo.isa0_off] = a3:32
                    mem32[info_s + GexInfo.isa0_size] = a5:32
                    goto .gv_ext_nx
                end
                movi @t0:32, gex.GEX_EXT_REL0
                if a1:32 == t0:32 then
                    movi @t1, gex.GEX_CAP_REL0
                    if a5 >u t1 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                    t1 = a2
                    t1 &= gex.EXT_F_MAPPED
                    if t1 ~= 0 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                    mem32[info_s + GexInfo.rel0_off] = a3:32
                    mem32[info_s + GexInfo.rel0_size] = a5:32
                    goto .gv_ext_nx
                end
                movi @t0:32, gex.GEX_EXT_TLS0
                if a1:32 == t0:32 then
                    if a5 ~= gex.GEX_CAP_TLS0 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                    t1 = a2
                    t1 &= gex.EXT_F_MAPPED
                    if t1 ~= 0 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                    mem32[info_s + GexInfo.tls0_off] = a3:32
                    mem32[info_s + GexInfo.tls0_size] = a5:32
                    goto .gv_ext_nx
                end
                movi @t0:32, gex.GEX_EXT_SIG0
                if a1:32 == t0:32 then
                    movi @t1, gex.GEX_CAP_SIG0
                    if a5 >u t1 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                    mem32[info_s + GexInfo.sig0_off] = a3:32
                    mem32[info_s + GexInfo.sig0_size] = a5:32
                    goto .gv_ext_nx
                end
                movi @t0:32, gex.GEX_EXT_DBG0
                if a1:32 == t0:32 then
                    movi @t1, gex.GEX_CAP_DBG0
                    if a5 >u t1 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                    mem32[info_s + GexInfo.dbg0_off] = a3:32
                    mem32[info_s + GexInfo.dbg0_size] = a5:32
                    goto .gv_ext_nx
                end
                movi @t0:32, gex.GEX_EXT_CAP0
                if a1:32 == t0:32 then
                    movi @t1, gex.GEX_CAP_CAP0
                    if a5 >u t1 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                    mem32[info_s + GexInfo.cap0_off] = a3:32
                    mem32[info_s + GexInfo.cap0_size] = a5:32
                    goto .gv_ext_nx
                end
                movi @t0:32, gex.GEX_EXT_SYM0
                if a1:32 == t0:32 then
                    movi @t1, gex.GEX_CAP_SYM0
                    if a5 >u t1 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                    mem32[info_s + GexInfo.sym0_off] = a3:32
                    goto .gv_ext_nx
                end
                movi @t0:32, gex.GEX_EXT_UNW0
                if a1:32 == t0:32 then
                    movi @t1, gex.GEX_CAP_UNW0
                    if a5 >u t1 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                    t1 = a2
                    t1 &= gex.EXT_F_MAPPED
                    if t1 == 0 then
                        movi @r0, gex.GEX_ERR_INVAL
                        goto .gv_done
                    end
                    mem32[info_s + GexInfo.unw0_off] = a3:32
                    mem32[info_s + GexInfo.unw0_size] = a5:32
                    goto .gv_ext_nx
                end

                // Unknown extension tag: ERR_UNSUPPORTED if EXT_F_REQUIRED, else skip safely!
                t1 = a2
                t1 &= gex.EXT_F_REQUIRED
                if t1 ~= 0 then
                    movi @r0, gex.GEX_ERR_UNSUPPORTED
                    goto .gv_done
                end

            .gv_ext_nx:
                a4 += 1
                mem64[stack + frame.idx] = a4
                t0 = 0
            end

            // 5. Optional policy payload checks (ISA0, REL0, TLS0)
            if pol_s ~= 0 then
                t0:32 = mem32[pol_s + GexPolicy.flags]
                t1 = t0
                t1 &= GEX_VAL_F_CHECK_ISA0
                if t1 ~= 0 then
                    a0 = buf_s
                    a1 = len_s
                    a2 = info_s
                    a3 = mem64[pol_s + GexPolicy.host_isa_mask]
                    invoke gex_validate_isa0
                    if r0 ~= 0 then
                        goto .gv_done
                    end
                end
                t0:32 = mem32[pol_s + GexPolicy.flags]
                t1 = t0
                t1 &= GEX_VAL_F_CHECK_REL0
                if t1 ~= 0 then
                    a0 = buf_s
                    a1 = len_s
                    a2 = info_s
                    invoke gex_validate_rel0
                    if r0 ~= 0 then
                        goto .gv_done
                    end
                end
                t0:32 = mem32[pol_s + GexPolicy.flags]
                t1 = t0
                t1 &= GEX_VAL_F_CHECK_TLS0
                if t1 ~= 0 then
                    a0 = buf_s
                    a1 = len_s
                    a2 = info_s
                    a3 = 0
                    invoke gex_validate_tls0
                    if r0 ~= 0 then
                        goto .gv_done
                    end
                end
            end

            r0 = gex.GEX_OK
        .gv_done:
        end
        ret
    end

end
end
