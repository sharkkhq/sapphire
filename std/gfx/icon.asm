// std/gfx/icon.asm — Layer 1: Freestanding Dual-Arch Coverage-Mask Icon Atlas & Mask Helpers
// Dependencies: none (100% freestanding, zero OS, zero heap, 0 bytes emitted on import)
// Portable dual-arch (`aapcs64`, `sysv_x64`), PIC-safe table-relative offsets.
// Regions: text (0 bytes emitted on import)
//
// Atlas format (emitted by tools/svg2kyogre.py):
//   - Descriptor table of `count` packed IconDesc (8 bytes each, align 4):
//       { cov_off: u32, width: u16, height: u16 }
//     where `cov_off` is the unsigned byte offset from the table base to the tightly-packed
//     top-down u8[width * height] 8-bit coverage mask (0..255, stride == width).
//   - Zero absolute pointers -> zero ELF relocations, 100% PIC-safe.

if_arch x86
    bits 64
end

// ---- Canonical Icon Descriptor (8 bytes, align 4) ----

struct IconDesc, layout=c
    cov_off: u32            // +0  byte offset from IconDesc table base to u8[width * height] mask
    width:   u16            // +4  mask width in pixels (1..65535; odd sizes supported)
    height:  u16            // +6  mask height in pixels (1..65535)
end

assert IconDesc.SIZE    == 8
assert IconDesc.ALIGN   == 4
assert IconDesc.cov_off == 0
assert IconDesc.width   == 4
assert IconDesc.height  == 6

// ---- Routine Contracts ----

// hydro: function icon_get(table: *const IconDesc, count: u32, id: u32): (*const u8, u32)
// Returns (cov_ptr, (height << 16) | width), or (0, 0) if table == 0, id >= count, or empty slot.
contract icon_get
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0, abi.ret1
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function mask_dilate_bold(dst: *u8, src: *const u8, w: u32, h: u32, src_stride: u32, dst_stride: u32): i64
// Horizontal 1-pixel rightward emboldening: dst[y, x] = max(src[y, x], src[y, x-1]) (with left=0 at x=0).
// Scans right-to-left per row, so safe for both disjoint buffers AND exact in-place (dst == src, strides equal).
// Returns 0 on success (including empty w == 0 or h == 0), or -1 on invalid args.
contract mask_dilate_bold
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

// ============================================================================
// Region: text (Layer 1 freestanding)
// ============================================================================

region text, align=16

// icon_get(arg0=table, arg1=count:u32, arg2=id:u32) -> (ret0=cov_ptr, ret1=(h<<16)|w)
// Trusted-atlas lookup: zero-extends u32 count/id, validates bounds and non-empty dims/offset.
icon_get:
    do
        let table @ abi.arg0, count @ abi.arg1, id @ abi.arg2
        let entry @ abi.t0, off @ abi.t1
        let r_ptr @ abi.ret0, r_dims @ abi.ret1
        assert_distinct table, entry
        assert_distinct table, off
        assert_distinct entry, off
        assert_distinct table, r_dims
        assert_distinct entry, r_dims
        assert_distinct off, r_dims

        if table == 0 then
            r_ptr = 0
            r_dims = 0
            ret
        end

        // Zero-extend u32 id and count without clobbering inputs
        entry:32 := id:32
        off:32   := count:32
        if entry >=u off then
            r_ptr = 0
            r_dims = 0
            ret
        end

        // entry = table + zext(id) * 8
        entry <<= 3
        entry += table

        // Load cov_off and validate non-zero
        off:32 = mem32[entry + IconDesc.cov_off]
        if off == 0 then
            r_ptr = 0
            r_dims = 0
            ret
        end

        // count (arg1) and id (arg2) are now dead -> safe to write r_dims (aliases arg1 on A64, arg2 on x64!)
        // Validate both width != 0 and height != 0
        r_dims = mem16[entry + IconDesc.width]
        if r_dims == 0 then
            r_ptr = 0
            r_dims = 0
            ret
        end
        entry = mem16[entry + IconDesc.height]
        if entry == 0 then
            r_ptr = 0
            r_dims = 0
            ret
        end
        entry <<= 16
        r_dims |= entry

        // Compute cov_ptr = table + zext(cov_off)
        r_ptr := table
        r_ptr += off
        ret
    end

// mask_dilate_bold(arg0=dst, arg1=src, arg2=w, arg3=h, arg4=src_stride, arg5=dst_stride) -> ret0=0 ok / -1 err
mask_dilate_bold:
    do
        let dst @ abi.arg0, src @ abi.arg1, w @ abi.arg2, h @ abi.arg3, sstr @ abi.arg4, dstr @ abi.arg5
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let x @ abi.s0, prev @ abi.s1, cur @ abi.s2

        // Zero-extend 32-bit unsigned dimensions & strides
        w:32    := w:32
        h:32    := h:32
        sstr:32 := sstr:32
        dstr:32 := dstr:32

        // Empty mask is a valid no-op without dereferencing pointers
        if w == 0 then
            res = 0
            ret
        end
        if h == 0 then
            res = 0
            ret
        end

        // Validate non-NULL pointers and strides >= w
        if dst == 0 then
            res = -1
            ret
        end
        if src == 0 then
            res = -1
            ret
        end
        if sstr <u w then
            res = -1
            ret
        end
        if dstr <u w then
            res = -1
            ret
        end

        frame save abi.s0, abi.s1, abi.s2
            while h ~= 0 do
                // Scan right-to-left: x = w - 1 .. 1 (in-place safe, never smears!)
                x = w
                x -= 1
                while x ~= 0 do
                    cur = mem8[src + x]
                    prev = x
                    prev -= 1
                    t0 = mem8[src + prev]
                    if t0 >u cur then
                        cur = t0
                    end
                    mem8[dst + x] = cur
                    x = prev
                end
                // Column 0: left = 0 -> dst[0] = src[0]
                cur = mem8[src]
                mem8[dst] = cur

                src += sstr
                dst += dstr
                h -= 1
            end
            res = 0
        end
        ret
    end

end
