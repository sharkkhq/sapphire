// tools/sapphire_fuzz/t_image.asm
// Fuzz target "image" — tests std/gfx/image.asm (dual-arch sysv_x64 & aapcs64):
// QOI lossless round-trip across all opcodes RUN/INDEX/DIFF/LUMA/RGB/RGBA, adversarial QOI
// decoder mutations, TGA 24/32-bit uncompressed & RLE round-trip & adversarial mutations
// against PROT_NONE guard pages and ABI canaries.

import "std/mem.asm" as mem
import "std/gfx/image.asm" as img
import "core.asm" as fc

if_arch x86
    bits 64
end

region text, align=16

err_enc:  byte "image: encode_qoi failed on valid random RGBA8 buffer", 0
err_dec:  byte "image: decode_qoi failed on freshly encoded QOI stream", 0
err_eq:   byte "image: QOI encode -> decode round-trip pixel mismatch", 0
err_dim:  byte "image: QOI decoded ImageInfo dimensions mismatch", 0
err_tga:  byte "image: valid synthesized TGA 24/32 RLE/raw failed decode_tga", 0
err_tpx:  byte "image: valid TGA decoded pixel mismatch", 0
err_cap:  byte "image: decoder reported w*h*4 exceeding dst_cap", 0

// run_one(arg0=FuzzCtx*, arg1=op_idx) -> ret0=0 ok / 1 fail
align 4
run_one:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_op @ abi.s1, s_fr @ abi.s2, s_src @ abi.s3, s_qlen @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(info: img.ImageInfo, f_w: u64, f_h: u64, f_npix: u64, f_rbytes: u64, f_mode: u64, f_qsrc: u64, f_dec: u64, f_tbuf: u64, f_tlen: u64), align 16
            s_ctx = a0
            s_op = a1
            s_fr = mem64[s_ctx + fc.FuzzCtx.frame_base]

            while a0 == a0 do
                // ---- 1. QOI lossless round-trip on random (w in 1..40, h in 1..40) ----
                a0 = s_ctx
                a1 = 1
                a2 = 40
                invoke fc.prng_range
                mem64[stack + frame.f_w] = r0
                a0 = s_ctx
                a1 = 1
                a2 = 40
                invoke fc.prng_range
                mem64[stack + frame.f_h] = r0
                t0 = mem64[stack + frame.f_w]
                t0 *= r0
                mem64[stack + frame.f_npix] = t0
                t0 <<= 2
                mem64[stack + frame.f_rbytes] = t0

                // Place raw RGBA8 tightly against PROT_NONE guard page in in0
                a0 = s_ctx
                a0 += fc.FuzzCtx.in0_base
                a1 = t0
                a2 = 4
                invoke fc.guard_place_aligned
                s_src = r0

                // Fill RGBA8 using 4 patterns chosen by PRNG
                a0 = s_ctx
                a1 = 0
                a2 = 3
                invoke fc.prng_range
                mem64[stack + frame.f_mode] = r0
                s_qlen = 0                      // loop idx i
                movi @t0, 0xff2266aa            // prev pixel
                mem64[stack + frame.f_dec] = t0
                while a0 == a0 do
                    t1 = mem64[stack + frame.f_npix]
                    if s_qlen >=u t1 then
                        break
                    end
                    a0 = s_ctx
                    invoke fc.prng_u64
                    t0 = mem64[stack + frame.f_dec]
                    a1 = mem64[stack + frame.f_mode]
                    if a1 == 0 then
                        t1 = r0
                        t1 &= 3
                        if t1 == 0 then
                            a2 = r0
                            a2 &= 3
                            a2 -= 1
                            t0 += a2
                        end
                    else
                        if a1 == 1 then
                            a2 = r0
                            a2 &= 7
                            movi @t1, 0x20351907
                            t0 = a2
                            t0 *= t1
                            movi @t1, 0xff000000
                            t0 |= t1
                        else
                            t0 = r0
                            if a1 == 2 then
                                movi @t1, 0xff000000
                                t0 |= t1
                            end
                        end
                    end
                    mem64[stack + frame.f_dec] = t0
                    mem32[s_src + s_qlen * 4] = t0:32
                    s_qlen += 1
                end

                // Worst-case QOI size = 14 + npix*5 + 8
                t0 = mem64[stack + frame.f_npix]
                t1 = t0
                t1 <<= 2
                t0 += t1
                t0 += 22
                s_qlen = t0                     // qoi_cap
                a0 = s_ctx
                a0 += fc.FuzzCtx.out0_base
                a1 = s_qlen
                a2 = 1
                invoke fc.guard_place_aligned
                mem64[stack + frame.f_qsrc] = r0

                mem64[s_fr + fc.AbiFrame.in_x0] = s_src
                t0 = mem64[stack + frame.f_w]
                mem64[s_fr + fc.AbiFrame.in_x1] = t0
                t0 = mem64[stack + frame.f_h]
                mem64[s_fr + fc.AbiFrame.in_x2] = t0
                mem64[s_fr + fc.AbiFrame.in_x3] = r0
                mem64[s_fr + fc.AbiFrame.in_x4] = s_qlen
                a0 = s_ctx
                addr.near @a1, img.encode_qoi
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                s_qlen = mem64[s_fr + fc.AbiFrame.out_x0]
                if s_qlen == 0 then
                    a0 = s_ctx
                    addr.near @a1, err_enc
                    a2 = mem64[stack + frame.f_w]
                    a3 = mem64[stack + frame.f_h]
                    invoke fc.set_fail
                    break
                end

                // Move exact qoi_len bytes tightly against guard page in aux, decode into guarded out1
                a0 = s_ctx
                a0 += fc.FuzzCtx.aux_base
                a1 = mem64[stack + frame.f_qsrc]
                a2 = s_qlen
                invoke fc.guard_place_bytes
                mem64[stack + frame.f_qsrc] = r0

                a0 = s_ctx
                a0 += fc.FuzzCtx.out1_base
                a1 = mem64[stack + frame.f_rbytes]
                a2 = 4
                invoke fc.guard_place_aligned
                mem64[stack + frame.f_dec] = r0

                t0 = mem64[stack + frame.f_qsrc]
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = s_qlen
                mem64[s_fr + fc.AbiFrame.in_x2] = r0
                t0 = mem64[stack + frame.f_rbytes]
                mem64[s_fr + fc.AbiFrame.in_x3] = t0
                addr_stack @t0, frame.info
                mem64[s_fr + fc.AbiFrame.in_x4] = t0
                a0 = s_ctx
                addr.near @a1, img.decode_qoi
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_dec
                    a2 = mem64[stack + frame.f_w]
                    a3 = mem64[stack + frame.f_h]
                    invoke fc.set_fail
                    break
                end

                t0 = mem32[stack + frame.info + img.ImageInfo.width]
                t1 = mem64[stack + frame.f_w]
                if t0 ~= t1 then
                    a0 = s_ctx
                    addr.near @a1, err_dim
                    a2 = t0
                    a3 = t1
                    invoke fc.set_fail
                    break
                end
                t0 = mem32[stack + frame.info + img.ImageInfo.height]
                t1 = mem64[stack + frame.f_h]
                if t0 ~= t1 then
                    a0 = s_ctx
                    addr.near @a1, err_dim
                    a2 = t0
                    a3 = t1
                    invoke fc.set_fail
                    break
                end

                a0 = s_src
                a1 = mem64[stack + frame.f_dec]
                a2 = mem64[stack + frame.f_rbytes]
                invoke mem.eq
                if r0 == 0 then
                    a0 = s_ctx
                    addr.near @a1, err_eq
                    a2 = mem64[stack + frame.f_w]
                    a3 = mem64[stack + frame.f_h]
                    invoke fc.set_fail
                    break
                end
                a0 = s_ctx
                a1 = s_qlen
                invoke fc.mix
                t0 = mem64[s_ctx + fc.FuzzCtx.stat_ok]
                t0 += 1
                mem64[s_ctx + fc.FuzzCtx.stat_ok] = t0

                // ---- 2. Adversarial QOI decode: mutate or truncate guarded QOI stream! ----
                a0 = s_ctx
                a1 = 0
                a2 = 2
                invoke fc.prng_range
                if r0 == 0 then
                    a0 = s_ctx
                    a1 = 1
                    a2 = s_qlen
                    invoke fc.prng_range
                    s_qlen -= r0
                else
                    a0 = s_ctx
                    a1 = 1
                    a2 = 4
                    invoke fc.prng_range
                    mem64[stack + frame.f_mode] = r0
                    while a0 == a0 do
                        t0 = mem64[stack + frame.f_mode]
                        if t0 == 0 then
                            break
                        end
                        t0 -= 1
                        mem64[stack + frame.f_mode] = t0
                        a0 = s_ctx
                        a1 = 0
                        a2 = s_qlen
                        a2 -= 1
                        invoke fc.prng_range
                        mem64[stack + frame.f_dec] = r0
                        a0 = s_ctx
                        invoke fc.prng_u64
                        t0 = mem64[stack + frame.f_qsrc]
                        t1 = mem64[stack + frame.f_dec]
                        mem8[t0 + t1] = r0
                    end
                end

                a0 = s_ctx
                a0 += fc.FuzzCtx.in1_base
                a1 = mem64[stack + frame.f_qsrc]
                a2 = s_qlen
                invoke fc.guard_place_bytes
                mem64[stack + frame.f_qsrc] = r0

                a0 = s_ctx
                a1 = 16
                a2 = 4096
                invoke fc.prng_range
                mem64[stack + frame.f_rbytes] = r0
                a1 = r0
                a0 = s_ctx
                a0 += fc.FuzzCtx.out1_base
                a2 = 4
                invoke fc.guard_place_aligned
                t0 = mem64[stack + frame.f_qsrc]
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = s_qlen
                mem64[s_fr + fc.AbiFrame.in_x2] = r0
                t0 = mem64[stack + frame.f_rbytes]
                mem64[s_fr + fc.AbiFrame.in_x3] = t0
                addr_stack @t0, frame.info
                mem64[s_fr + fc.AbiFrame.in_x4] = t0
                a0 = s_ctx
                addr.near @a1, img.decode_qoi
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 == 0 then
                    t0 = mem64[s_ctx + fc.FuzzCtx.stat_rej]
                    t0 += 1
                    mem64[s_ctx + fc.FuzzCtx.stat_rej] = t0
                else
                    t0 = mem32[stack + frame.info + img.ImageInfo.width]
                    t1 = mem32[stack + frame.info + img.ImageInfo.height]
                    t0 *= t1
                    t0 <<= 2
                    t1 = mem64[stack + frame.f_rbytes]
                    if t0 >u t1 then
                        a0 = s_ctx
                        addr.near @a1, err_cap
                        a2 = t0
                        a3 = t1
                        invoke fc.set_fail
                        break
                    end
                end

                // ---- 3. Synthesized valid TGA (24/32-bit, raw/RLE) + adversarial mutation ----
                a0 = s_ctx
                a1 = 0
                a2 = 3
                invoke fc.prng_range
                mem64[stack + frame.f_mode] = r0        // bit0=32bpp, bit1=RLE

                a0 = s_ctx
                a0 += fc.FuzzCtx.out0_base
                a1 = 64
                a2 = 1
                invoke fc.guard_place_aligned
                mem64[stack + frame.f_tbuf] = r0
                a0 := r0
                a1 = 64
                invoke mem.zero

                s_src = mem64[stack + frame.f_tbuf]
                t0 = mem64[stack + frame.f_mode]
                t1 = t0
                t1 &= 2
                a1 = 2
                if t1 ~= 0 then
                    a1 = 10
                end
                mem8[s_src + 2] = a1
                a1 = 4
                mem16[s_src + 12] = a1
                a1 = 2
                mem16[s_src + 14] = a1
                t1 = t0
                t1 &= 1
                a1 = 24
                if t1 ~= 0 then
                    a1 = 32
                end
                mem8[s_src + 16] = a1
                a1 = 0x20
                mem8[s_src + 17] = a1

                t1 = t0
                t1 &= 2
                if t1 == 0 then
                    a2 = 18
                    a3 = 0
                    while a3 <u 8 do
                        a1 = 0x33
                        mem8[s_src + a2] = a1
                        a2 += 1
                        a1 = 0x77
                        mem8[s_src + a2] = a1
                        a2 += 1
                        a1 = 0xcc
                        mem8[s_src + a2] = a1
                        a2 += 1
                        t1 = t0
                        t1 &= 1
                        if t1 ~= 0 then
                            a1 = 0xee
                            mem8[s_src + a2] = a1
                            a2 += 1
                        end
                        a3 += 1
                    end
                    mem64[stack + frame.f_tlen] = a2
                else
                    a1 = 0x87
                    mem8[s_src + 18] = a1
                    a1 = 0x33
                    mem8[s_src + 19] = a1
                    a1 = 0x77
                    mem8[s_src + 20] = a1
                    a1 = 0xcc
                    mem8[s_src + 21] = a1
                    a2 = 22
                    t1 = t0
                    t1 &= 1
                    if t1 ~= 0 then
                        a1 = 0xee
                        mem8[s_src + 22] = a1
                        a2 = 23
                    end
                    mem64[stack + frame.f_tlen] = a2
                end

                a0 = s_ctx
                a0 += fc.FuzzCtx.in0_base
                a1 = s_src
                a2 = mem64[stack + frame.f_tlen]
                invoke fc.guard_place_bytes
                mem64[stack + frame.f_qsrc] = r0

                a0 = s_ctx
                a0 += fc.FuzzCtx.out1_base
                a1 = 32
                a2 = 4
                invoke fc.guard_place_aligned
                mem64[stack + frame.f_dec] = r0

                t0 = mem64[stack + frame.f_qsrc]
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                t0 = mem64[stack + frame.f_tlen]
                mem64[s_fr + fc.AbiFrame.in_x1] = t0
                mem64[s_fr + fc.AbiFrame.in_x2] = r0
                t0 = 32
                mem64[s_fr + fc.AbiFrame.in_x3] = t0
                addr_stack @t0, frame.info
                mem64[s_fr + fc.AbiFrame.in_x4] = t0
                a0 = s_ctx
                addr.near @a1, img.decode_tga
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_tga
                    a2 = mem64[stack + frame.f_mode]
                    a3 = 0
                    invoke fc.set_fail
                    break
                end

                t0 = mem64[stack + frame.f_mode]
                t0 &= 1
                movi @t1, 0xff3377cc
                if t0 ~= 0 then
                    movi @t1, 0xee3377cc
                end
                a2 = mem64[stack + frame.f_dec]
                t0 = mem32[a2 + 0]
                if t0 ~= t1 then
                    a0 = s_ctx
                    addr.near @a1, err_tpx
                    a2 = t0
                    a3 = t1
                    invoke fc.set_fail
                    break
                end
                t0 = mem32[a2 + 28]
                if t0 ~= t1 then
                    a0 = s_ctx
                    addr.near @a1, err_tpx
                    a2 = t0
                    a3 = t1
                    invoke fc.set_fail
                    break
                end

                // Adversarial random bytes into decode_tga
                a0 = s_ctx
                a1 = 0
                a2 = 96
                invoke fc.prng_range
                s_qlen = r0
                a0 = s_ctx
                a0 += fc.FuzzCtx.in1_base
                a1 = s_qlen
                a2 = 1
                invoke fc.guard_place_aligned
                s_src = r0
                a0 = s_ctx
                a1 = s_src
                a2 = s_qlen
                invoke fc.prng_fill_bytes

                a0 = s_ctx
                a0 += fc.FuzzCtx.out1_base
                a1 = 256
                a2 = 4
                invoke fc.guard_place_aligned
                mem64[s_fr + fc.AbiFrame.in_x0] = s_src
                mem64[s_fr + fc.AbiFrame.in_x1] = s_qlen
                mem64[s_fr + fc.AbiFrame.in_x2] = r0
                t0 = 256
                mem64[s_fr + fc.AbiFrame.in_x3] = t0
                addr_stack @t0, frame.info
                mem64[s_fr + fc.AbiFrame.in_x4] = t0
                a0 = s_ctx
                addr.near @a1, img.decode_tga
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 == 0 then
                    t0 = mem64[s_ctx + fc.FuzzCtx.stat_edge]
                    t0 += 1
                    mem64[s_ctx + fc.FuzzCtx.stat_edge] = t0
                end
                r0 = 0
                break
            end
        end
        ret
    end

end
