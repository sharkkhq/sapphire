// std/compress/deflate.asm — Layer 1: Freestanding RFC 1951 DEFLATE & RFC 1950 zlib Codec
// Dependencies: none (genuinely freestanding, caller-owned 8 KiB scratch, zero global state)
// Regions: rodata, text

if_arch x86
    bits 64
end

DEFLATE_SCRATCH_BYTES = 8192        // Caller-owned scratch (8-byte aligned)
DEFLATE_HASH_BITS     = 11
DEFLATE_HASH_SIZE     = 1 << DEFLATE_HASH_BITS

// Streaming inflate status codes & window constants
DEFLATE_STREAM_DONE     = 0
DEFLATE_STREAM_NEED_IN  = 1
DEFLATE_STREAM_NEED_OUT = 2
DEFLATE_STREAM_ERR      = -1
DEFLATE_WINDOW_BYTES    = 32768
DEFLATE_WINDOW_MASK     = 32767

// Internal streaming inflate states
_DS_ST_ZLIB_HDR     = 0
_DS_ST_BLOCK_HDR    = 1
_DS_ST_STORED_HDR   = 2
_DS_ST_STORED_DATA  = 3
_DS_ST_DYN_HDR      = 4
_DS_ST_DYN_CL_LENS  = 5
_DS_ST_DYN_LENS_SYM = 6
_DS_ST_DYN_LENS_RLE = 7
_DS_ST_LIT_SYM      = 8
_DS_ST_LIT_EMIT     = 9
_DS_ST_LEN_EXTRA    = 10
_DS_ST_DIST_SYM     = 11
_DS_ST_DIST_EXTRA   = 12
_DS_ST_MATCH_COPY   = 13
_DS_ST_ZLIB_TRAILER = 14
_DS_ST_DONE         = 15
_DS_ST_ERR          = 16

struct DeflateStream, layout=c
    win:           u64              // +0    caller-owned 32 KiB circular window
    total_in:      u64              // +8    total input bytes consumed
    total_out:     u64              // +16   total output bytes produced
    bitbuf:        u64              // +24   bit reservoir
    bitcnt:        u32              // +32   valid bits in bitbuf (0..15)
    state:         u32              // +36   internal state machine state
    win_pos:       u32              // +40   next write index in 32 KiB window
    win_filled:    u32              // +44   valid bytes in window (saturates at 32768)
    stored_len:    u32              // +48   remaining bytes in stored block
    hdr_acc:       u32              // +52   multi-byte header/trailer accumulator
    hdr_bytes:     u32              // +56   bytes accumulated in hdr_acc
    mode:          u32              // +60   0 = raw DEFLATE, 1 = zlib
    adler32:       u32              // +64   running Adler-32 checksum (zlib mode)
    window_limit:  u32              // +68   32768 for raw, 1 << (CINFO + 8) for zlib
    bfinal:        u8               // +72   1 if current block is final
    pending_lit:   u8               // +73   buffered literal awaiting output space
    rle_sym:       u8               // +74   active RLE symbol (16/17/18)
    extra_bits:    u8               // +75   extra bit count for len/dist
    hlit:          u16              // +76   number of lit/len code lengths (257..286)
    hdist:         u16              // +78   number of dist code lengths (1..32)
    hclen:         u16              // +80   number of CL code lengths (4..19)
    cl_idx:        u16              // +82   cursor in CL / lit+dist length decode
    match_len:     u16              // +84   remaining bytes in active LZ77 match
    match_dist:    u16              // +86   distance of active LZ77 match
    hd_code:       u16              // +88   in-progress Huffman code accumulator
    hd_first:      u16              // +90   in-progress Huffman first code
    hd_index:      u16              // +92   in-progress Huffman symbol index
    hd_len:        u16              // +94   in-progress Huffman bit length (0 = idle)
    has_dist_tree: u8               // +96   1 if dist_huff is non-empty
    _pad:          u8[7]            // +97   padding to 8-byte align tables
    lengths:       u8[320]          // +104  temporary code lengths array
    cl_huff:       u16[36]          // +424  count[16] + sym[19] (8-byte aligned)
    lit_huff:      u16[304]         // +496  count[16] + sym[288] (8-byte aligned)
    dist_huff:     u16[48]          // +1104 count[16] + sym[32] (8-byte aligned)
end
assert DeflateStream.SIZE == 1200
assert DeflateStream.ALIGN == 8
assert DeflateStream.win == 0
assert DeflateStream.total_in == 8
assert DeflateStream.total_out == 16
assert DeflateStream.bitbuf == 24
assert DeflateStream.bitcnt == 32
assert DeflateStream.state == 36
assert DeflateStream.mode == 60
assert DeflateStream.adler32 == 64
assert DeflateStream.window_limit == 68
assert DeflateStream.has_dist_tree == 96
assert DeflateStream.lengths == 104
assert DeflateStream.cl_huff == 424
assert DeflateStream.lit_huff == 496
assert DeflateStream.dist_huff == 1104

// Inflate scratch layout (within caller-provided 8192-byte scratch)
struct InflateState, layout=c
    src_ptr:   u64          // 0
    src_end:   u64          // 8
    dst_base:  u64          // 16
    dst_ptr:   u64          // 24
    dst_end:   u64          // 32
    bitbuf:    u64          // 40
    bitcnt:    u64          // 48
    _pad0:     u64          // 56
    lengths:   u8[320]      // 64
    offs:      u16[16]      // 384
    cl_huff:   u8[96]       // 416 (count[16] 32B + sym[19] 38B + pad to 512)
    lit_huff:  u8[640]      // 512 (count[16] 32B + sym[288] 576B + pad to 1152)
    dist_huff: u8[96]       // 1152 (count[16] 32B + sym[32] 64B)
end
assert InflateState.src_ptr == 0
assert InflateState.src_end == 8
assert InflateState.dst_base == 16
assert InflateState.dst_ptr == 24
assert InflateState.dst_end == 32
assert InflateState.bitbuf == 40
assert InflateState.bitcnt == 48
assert InflateState.lengths == 64
assert InflateState.offs == 384
assert InflateState.cl_huff == 416
assert InflateState.lit_huff == 512
assert InflateState.dist_huff == 1152
assert InflateState.SIZE == 1248

// Compressor bit-writer state layout (40 bytes on stack)
CS_DST_PTR  = 0
CS_DST_END  = 8
CS_BITBUF   = 16
CS_BITCNT   = 24
CS_BITMASK  = 32

// ---- Public Contracts ----

// hydro: function adler32_update(adler: u32, src: *const u8, len: usize): u32
contract adler32_update
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function crc32_ieee_update(crc: u32, src: *const u8, len: usize): u32
contract crc32_ieee_update
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, scratch: *u8): (usize, bool)
contract decompress
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

// hydro: function zlib_decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, scratch: *u8): (usize, bool)
contract zlib_decompress
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end

// hydro: function compress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, scratch: *u8): (usize, bool)
contract compress
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 160
    stack_net 0
end

// hydro: function zlib_compress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, scratch: *u8): (usize, bool)
contract zlib_compress
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 224
    stack_net 0
end

// hydro: function stream_init(st: *DeflateStream, win32k: *u8): bool
contract stream_init
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function zlib_stream_init(st: *DeflateStream, win32k: *u8): bool
contract zlib_stream_init
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function stream_step(st: *DeflateStream, src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, out_consumed: *usize): (usize, i64)
contract stream_step
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

// ---- Internal Helper Contracts ----

contract _ds_init
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract _ds_read_bits
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

contract _ds_huff_decode
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

contract _ds_huff_validate
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _read_bits
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _huff_build
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

contract _huff_decode
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

contract _write_bits
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _write_bits_rev
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// ---- Read-Only Tables ----
region rodata, align=16
_crc32_nibble_tbl:
    dword 0x00000000, 0x1db71064, 0x3b6e20c8, 0x26d930ac
    dword 0x76dc4190, 0x6b6b51f4, 0x4db26158, 0x5005713c
    dword 0xedb88320, 0xf00f9344, 0xd6d6a3e8, 0xcb61b38c
    dword 0x9b64c2b0, 0x86d3d2d4, 0xa00ae278, 0xbdbdf21c

_len_base:
    word 3, 4, 5, 6, 7, 8, 9, 10
    word 11, 13, 15, 17, 19, 23, 27, 31
    word 35, 43, 51, 59, 67, 83, 99, 115
    word 131, 163, 195, 227, 258

_len_extra:
    byte 0, 0, 0, 0, 0, 0, 0, 0
    byte 1, 1, 1, 1, 2, 2, 2, 2
    byte 3, 3, 3, 3, 4, 4, 4, 4
    byte 5, 5, 5, 5, 0

align 2
_dist_base:
    word 1, 2, 3, 4, 5, 7, 9, 13
    word 17, 25, 33, 49, 65, 97, 129, 193
    word 257, 385, 513, 769, 1025, 1537, 2049, 3073
    word 4097, 6145, 8193, 12289, 16385, 24577

_dist_extra:
    byte 0, 0, 0, 0, 1, 1, 2, 2
    byte 3, 3, 4, 4, 5, 5, 6, 6
    byte 7, 7, 8, 8, 9, 9, 10, 10
    byte 11, 11, 12, 12, 13, 13

_cl_order:
    byte 16, 17, 18, 0, 8, 7, 9, 6
    byte 10, 5, 11, 4, 12, 3, 13, 2
    byte 14, 1, 15
end

// ---- Code ----
region text, align=16

// adler32_update(adler: u32, src: *const u8, len: usize) -> u32
adler32_update:
    do
        let adler @ abi.arg0, src @ abi.arg1, len @ abi.arg2
        let sum1 @ abi.arg3, sum2 @ abi.arg4
        let mod_val @ abi.t0, ch_val @ abi.t1
        let res @ abi.ret0

        sum1:32 = adler:32
        sum1:32 &= 0xffff
        sum2:32 = adler:32
        sum2:32 >>= 16
        sum2:32 &= 0xffff
        mod_val = 65521

        if sum1 >=u mod_val then
            sum1 -= mod_val
        end
        if sum2 >=u mod_val then
            sum2 -= mod_val
        end

        while len ~= 0 do
            ch_val = mem8[src]
            sum1 += ch_val
            if sum1 >=u mod_val then
                sum1 -= mod_val
            end
            sum2 += sum1
            if sum2 >=u mod_val then
                sum2 -= mod_val
            end
            src += 1
            len -= 1
        end

        res:32 = sum2:32
        res:32 <<= 16
        res:32 |= sum1:32
        ret
    end

// crc32_ieee_update(crc: u32, src: *const u8, len: usize) -> u32
crc32_ieee_update:
    do
        let crc @ abi.arg0, src @ abi.arg1, len @ abi.arg2
        let tbl @ abi.arg3
        let idx @ abi.t0, tmp @ abi.t1
        let res @ abi.ret0

        addr.near @tbl, _crc32_nibble_tbl
        crc:32 = ~crc:32

        while len ~= 0 do
            tmp = mem8[src]
            crc:32 ~= tmp:32
            // Low nibble
            idx:32 = crc:32
            idx:32 &= 15
            crc:32 >>= 4
            tmp = mem32[tbl + idx * 4]
            crc:32 ~= tmp:32
            // High nibble
            idx:32 = crc:32
            idx:32 &= 15
            crc:32 >>= 4
            tmp = mem32[tbl + idx * 4]
            crc:32 ~= tmp:32

            src += 1
            len -= 1
        end

        crc:32 = ~crc:32
        res:32 := crc:32
        ret
    end

// _read_bits(state: *u8, nbits: usize) -> (val: u64, ok: u64)
_read_bits:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let val @ abi.arg2, mask @ abi.arg3, st @ abi.arg4, n @ abi.arg5
        let bb @ abi.t0, bc @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1

        st = a0
        n = a1
        val = 0
        mask = 1
        bb = mem64[st + InflateState.bitbuf]
        bc = mem64[st + InflateState.bitcnt]

        while n ~= 0 do
            if bc == 0 then
                a0 = mem64[st + InflateState.src_ptr]
                a1 = mem64[st + InflateState.src_end]
                if a0 >=u a1 then
                    r0 = 0
                    r1 = 0
                    ret
                end
                bb = mem8[a0]
                a0 += 1
                mem64[st + InflateState.src_ptr] = a0
                bc = 8
            end
            a0 = bb
            a0 &= 1
            if a0 ~= 0 then
                val |= mask
            end
            bb >>= 1
            bc -= 1
            mask <<= 1
            n -= 1
        end

        mem64[st + InflateState.bitbuf] = bb
        mem64[st + InflateState.bitcnt] = bc
        r0 = val
        r1 = 1
        ret
    end

// _huff_build(huff: *u8, lengths: *const u8, num_syms: usize, offs: *u8) -> ok (u64)
_huff_build:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let s_huff @ abi.s0, s_lens @ abi.s1, s_nsym @ abi.s2, s_offs @ abi.s3

        frame save abi.s0, abi.s1, abi.s2, abi.s3
            s_huff = a0
            s_lens = a1
            s_nsym = a2
            s_offs = a3

            // Zero count[0..15] (16 * u16 = 32 bytes)
            t0 = 0
            mem64[s_huff + 0] = t0
            mem64[s_huff + 8] = t0
            mem64[s_huff + 16] = t0
            mem64[s_huff + 24] = t0

            // Count occurrences of each bit length
            a4 = 0
            while a4 <u s_nsym do
                a5 = mem8[s_lens + a4]
                if a5 >u 15 then
                    r0 = 0
                    goto .hb_done
                end
                t0 = mem16[s_huff + a5 * 2]
                t0 += 1
                mem16[s_huff + a5 * 2] = t0:32
                a4 += 1
            end

            // Check for over-subscribed code
            a4 = 1                      // left = 1
            a5 = 1                      // len = 1..15
            while a5 <=u 15 do
                a4 <<= 1
                t0 = mem16[s_huff + a5 * 2]
                if t0 >u a4 then
                    r0 = 0
                    goto .hb_done
                end
                a4 -= t0
                a5 += 1
            end

            // Compute offsets into symbol table for each length
            t0 = 0
            mem16[s_offs + 2] = t0:32   // offs[1] = 0
            a5 = 1
            while a5 <u 15 do
                t0 = mem16[s_offs + a5 * 2]
                t1 = mem16[s_huff + a5 * 2]
                t0 += t1
                a5 += 1
                mem16[s_offs + a5 * 2] = t0:32
            end

            // Populate sorted symbol array at huff + 32
            a3 = s_huff
            a3 += 32                    // sym_base = huff + 32
            a4 = 0                      // sym = 0..num_syms-1
            while a4 <u s_nsym do
                a5 = mem8[s_lens + a4]
                if a5 ~= 0 then
                    t0 = mem16[s_offs + a5 * 2]
                    mem16[a3 + t0 * 2] = a4:32
                    t0 += 1
                    mem16[s_offs + a5 * 2] = t0:32
                end
                a4 += 1
            end

            r0 = 1
        .hb_done:
        end
        ret
    end

// _huff_decode(state: *u8, huff: *const u8) -> (sym: u64, ok: u64)
_huff_decode:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_st @ abi.s0, s_huff @ abi.s1, s_bb @ abi.s2, s_bc @ abi.s3

        frame save abi.s0, abi.s1, abi.s2, abi.s3
            s_st = a0
            s_huff = a1
            s_bb = mem64[s_st + InflateState.bitbuf]
            s_bc = mem64[s_st + InflateState.bitcnt]

            a2 = 0                      // code
            a3 = 0                      // first
            a4 = 0                      // index
            a5 = 1                      // len = 1..15

            while a5 <=u 15 do
                if s_bc == 0 then
                    t0 = mem64[s_st + InflateState.src_ptr]
                    t1 = mem64[s_st + InflateState.src_end]
                    if t0 >=u t1 then
                        r0 = 0
                        r1 = 0
                        goto .hd_done
                    end
                    s_bb = mem8[t0]
                    t0 += 1
                    mem64[s_st + InflateState.src_ptr] = t0
                    s_bc = 8
                end
                t0 = s_bb
                t0 &= 1
                s_bb >>= 1
                s_bc -= 1
                a2 |= t0

                t0 = mem16[s_huff + a5 * 2] // cnt = count[len]
                // Check if code - first < cnt (unsigned: code >= first && code - first < cnt)
                t1 = a2
                t1 -= a3
                if t1 <u t0 then
                    // Found! sym = huff.sym[index + (code - first)]
                    a4 += t1
                    t0 = s_huff
                    t0 += 32
                    t1 = mem16[t0 + a4 * 2]
                    mem64[s_st + InflateState.bitbuf] = s_bb
                    mem64[s_st + InflateState.bitcnt] = s_bc
                    r0 = t1
                    r1 = 1
                    goto .hd_done
                end

                a4 += t0                // index += cnt
                a3 += t0                // first += cnt
                a3 <<= 1
                a2 <<= 1
                a5 += 1
            end

            r0 = 0
            r1 = 0
        .hd_done:
        end
        ret
    end

// decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, scratch: *u8) -> (usize, bool)
decompress:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_st @ abi.s0, s_bfinal @ abi.s1, s_v0 @ abi.s2, s_v1 @ abi.s3, s_v2 @ abi.s4, s_v3 @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(hlit: u64, hdist: u64), align 16
            // Validate pointers
            if a0 == 0 then
                goto .inf_err
            end
            if a4 == 0 then
                goto .inf_err
            end
            if a3 ~= 0 then
                if a2 == 0 then
                    goto .inf_err
                end
            end

            // Check src_end / dst_end wraparound
            t0 = a0
            t0 += a1
            if t0 <u a0 then
                goto .inf_err
            end
            t1 = a2
            t1 += a3
            if t1 <u a2 then
                goto .inf_err
            end

            s_st = a4
            mem64[s_st + InflateState.src_ptr] = a0
            mem64[s_st + InflateState.src_end] = t0
            mem64[s_st + InflateState.dst_base] = a2
            mem64[s_st + InflateState.dst_ptr] = a2
            mem64[s_st + InflateState.dst_end] = t1
            t0 = 0
            mem64[s_st + InflateState.bitbuf] = t0
            mem64[s_st + InflateState.bitcnt] = t0

        .inf_block_loop:
            // Read BFINAL (1 bit)
            a0 = s_st
            a1 = 1
            invoke _read_bits
            if r1 == 0 then
                goto .inf_err
            end
            s_bfinal = r0

            // Read BTYPE (2 bits)
            a0 = s_st
            a1 = 2
            invoke _read_bits
            if r1 == 0 then
                goto .inf_err
            end

            match r0
            when 0 goto .inf_btype0
            when 1 goto .inf_btype1
            when 2 goto .inf_btype2
            else
                // BTYPE == 3 is invalid
                goto .inf_err
            end

        // ---- BTYPE = 0: Uncompressed stored block ----
        .inf_btype0:
            // Discard remaining bits in current byte
            t0 = 0
            mem64[s_st + InflateState.bitbuf] = t0
            mem64[s_st + InflateState.bitcnt] = t0

            a0 = mem64[s_st + InflateState.src_ptr]
            a1 = mem64[s_st + InflateState.src_end]
            t0 = a1
            t0 -= a0
            if t0 <u 4 then
                goto .inf_err
            end
            a2 = mem16[a0]              // LEN
            a3 = mem16[a0 + 2]          // NLEN
            a0 += 4
            t0 = a2
            t0 ~= a3
            t1 = 0xffff
            if t0 ~= t1 then
                goto .inf_err
            end

            // Check src and dst bounds for LEN bytes
            t0 = a1
            t0 -= a0
            if a2 >u t0 then
                goto .inf_err
            end
            a4 = mem64[s_st + InflateState.dst_ptr]
            a5 = mem64[s_st + InflateState.dst_end]
            t0 = a5
            t0 -= a4
            if a2 >u t0 then
                goto .inf_err
            end

            while a2 ~= 0 do
                t0 = mem8[a0]
                mem8[a4] = t0:32
                a0 += 1
                a4 += 1
                a2 -= 1
            end
            mem64[s_st + InflateState.src_ptr] = a0
            mem64[s_st + InflateState.dst_ptr] = a4
            goto .inf_block_done

        // ---- BTYPE = 1: Fixed Huffman ----
        .inf_btype1:
            a0 = s_st
            a0 += InflateState.lengths
            a1 = 0
            t0 = 8
            while a1 <u 144 do
                mem8[a0 + a1] = t0:32
                a1 += 1
            end
            t0 = 9
            while a1 <u 256 do
                mem8[a0 + a1] = t0:32
                a1 += 1
            end
            t0 = 7
            while a1 <u 280 do
                mem8[a0 + a1] = t0:32
                a1 += 1
            end
            t0 = 8
            while a1 <u 288 do
                mem8[a0 + a1] = t0:32
                a1 += 1
            end

            a0 = s_st
            a0 += InflateState.lit_huff
            a1 = s_st
            a1 += InflateState.lengths
            a2 = 288
            a3 = s_st
            a3 += InflateState.offs
            invoke _huff_build
            if r0 == 0 then
                goto .inf_err
            end

            // Distance lengths: 32 entries of 5
            a0 = s_st
            a0 += InflateState.lengths
            a1 = 0
            t0 = 5
            while a1 <u 32 do
                mem8[a0 + a1] = t0:32
                a1 += 1
            end

            a0 = s_st
            a0 += InflateState.dist_huff
            a1 = s_st
            a1 += InflateState.lengths
            a2 = 32
            a3 = s_st
            a3 += InflateState.offs
            invoke _huff_build
            if r0 == 0 then
                goto .inf_err
            end
            goto .inf_huff_loop

        // ---- BTYPE = 2: Dynamic Huffman ----
        .inf_btype2:
            a0 = s_st
            a1 = 5
            invoke _read_bits
            if r1 == 0 then
                goto .inf_err
            end
            r0 += 257
            if r0 >u 286 then
                goto .inf_err
            end
            mem64[stack + frame.hlit] = r0

            a0 = s_st
            a1 = 5
            invoke _read_bits
            if r1 == 0 then
                goto .inf_err
            end
            r0 += 1
            if r0 >u 32 then
                goto .inf_err
            end
            mem64[stack + frame.hdist] = r0

            a0 = s_st
            a1 = 4
            invoke _read_bits
            if r1 == 0 then
                goto .inf_err
            end
            r0 += 4
            s_v0 = r0                   // hclen (4..19)

            // Zero lengths[0..18]
            a0 = s_st
            a0 += InflateState.lengths
            t0 = 0
            a1 = 0
            while a1 <u 19 do
                mem8[a0 + a1] = t0:32
                a1 += 1
            end

            // Read hclen 3-bit code lengths in RFC 1951 cl_order
            s_v1 = 0                    // i = 0..hclen-1
            while s_v1 <u s_v0 do
                a0 = s_st
                a1 = 3
                invoke _read_bits
                if r1 == 0 then
                    goto .inf_err
                end
                addr.near @a2, _cl_order
                t0 = mem8[a2 + s_v1]
                a3 = s_st
                a3 += InflateState.lengths
                mem8[a3 + t0] = r0:32
                s_v1 += 1
            end

            // Build code-length Huffman tree
            a0 = s_st
            a0 += InflateState.cl_huff
            a1 = s_st
            a1 += InflateState.lengths
            a2 = 19
            a3 = s_st
            a3 += InflateState.offs
            invoke _huff_build
            if r0 == 0 then
                goto .inf_err
            end

            // Decode hlit + hdist code lengths
            s_v0 = mem64[stack + frame.hlit]
            t0 = mem64[stack + frame.hdist]
            s_v0 += t0                  // total = hlit + hdist
            s_v1 = 0                    // idx = 0

            while s_v1 <u s_v0 do
                a0 = s_st
                a1 = s_st
                a1 += InflateState.cl_huff
                invoke _huff_decode
                if r1 == 0 then
                    goto .inf_err
                end
                s_v2 = r0               // cl sym
                if s_v2 <u 16 then
                    a0 = s_st
                    a0 += InflateState.lengths
                    mem8[a0 + s_v1] = s_v2:32
                    s_v1 += 1
                else
                    match s_v2
                    when 16 then
                        if s_v1 == 0 then
                            goto .inf_err
                        end
                        a0 = s_st
                        a0 += InflateState.lengths
                        t0 = s_v1
                        t0 -= 1
                        s_v3 = mem8[a0 + t0] // prev len
                        a0 = s_st
                        a1 = 2
                        invoke _read_bits
                        if r1 == 0 then
                            goto .inf_err
                        end
                        r0 += 3
                    when 17 then
                        s_v3 = 0        // repeat 0
                        a0 = s_st
                        a1 = 3
                        invoke _read_bits
                        if r1 == 0 then
                            goto .inf_err
                        end
                        r0 += 3
                    else
                        // sym == 18
                        s_v3 = 0        // repeat 0
                        a0 = s_st
                        a1 = 7
                        invoke _read_bits
                        if r1 == 0 then
                            goto .inf_err
                        end
                        r0 += 11
                    end
                    // Repeat s_v3 r0 times
                    t0 = s_v1
                    t0 += r0
                    if t0 >u s_v0 then
                        goto .inf_err
                    end
                    a2 = s_st
                    a2 += InflateState.lengths
                    while r0 ~= 0 do
                        mem8[a2 + s_v1] = s_v3:32
                        s_v1 += 1
                        r0 -= 1
                    end
                end
            end

            // EOB symbol 256 must have non-zero code length
            a0 = s_st
            a0 += InflateState.lengths
            t0 = mem8[a0 + 256]
            if t0 == 0 then
                goto .inf_err
            end

            // Build lit/len Huffman tree
            a0 = s_st
            a0 += InflateState.lit_huff
            a1 = s_st
            a1 += InflateState.lengths
            a2 = mem64[stack + frame.hlit]
            a3 = s_st
            a3 += InflateState.offs
            invoke _huff_build
            if r0 == 0 then
                goto .inf_err
            end

            // Build dist Huffman tree
            a0 = s_st
            a0 += InflateState.dist_huff
            a1 = s_st
            a1 += InflateState.lengths
            t0 = mem64[stack + frame.hlit]
            a1 += t0
            a2 = mem64[stack + frame.hdist]
            a3 = s_st
            a3 += InflateState.offs
            invoke _huff_build
            if r0 == 0 then
                goto .inf_err
            end

        // ---- Huffman Symbol Decode Loop (shared by BTYPE=1 and BTYPE=2) ----
        .inf_huff_loop:
            a0 = s_st
            a1 = s_st
            a1 += InflateState.lit_huff
            invoke _huff_decode
            if r1 == 0 then
                goto .inf_err
            end

            if r0 <u 256 then
                a2 = mem64[s_st + InflateState.dst_ptr]
                a3 = mem64[s_st + InflateState.dst_end]
                if a2 >=u a3 then
                    goto .inf_err
                end
                mem8[a2] = r0:32
                a2 += 1
                mem64[s_st + InflateState.dst_ptr] = a2
                goto .inf_huff_loop
            end

            if r0 == 256 then
                goto .inf_block_done
            end

            if r0 >u 285 then
                goto .inf_err
            end

            // Decode match length
            r0 -= 257
            s_v0 = r0                   // lidx (0..28)
            addr.near @a2, _len_base
            s_v1 = mem16[a2 + s_v0 * 2] // mlen base
            addr.near @a2, _len_extra
            a1 = mem8[a2 + s_v0]        // extra bits
            if a1 ~= 0 then
                a0 = s_st
                invoke _read_bits
                if r1 == 0 then
                    goto .inf_err
                end
                s_v1 += r0              // mlen
            end

            // Decode distance symbol
            a0 = s_st
            a1 = s_st
            a1 += InflateState.dist_huff
            invoke _huff_decode
            if r1 == 0 then
                goto .inf_err
            end
            if r0 >u 29 then
                goto .inf_err
            end
            s_v0 = r0                   // didx (0..29)
            addr.near @a2, _dist_base
            s_v2 = mem16[a2 + s_v0 * 2] // dist base
            addr.near @a2, _dist_extra
            a1 = mem8[a2 + s_v0]        // extra bits
            if a1 ~= 0 then
                a0 = s_st
                invoke _read_bits
                if r1 == 0 then
                    goto .inf_err
                end
                s_v2 += r0              // dist
            end

            // Bounds check distance and output space
            a0 = mem64[s_st + InflateState.dst_ptr]
            a1 = mem64[s_st + InflateState.dst_base]
            t0 = a0
            t0 -= a1                    // written so far
            if s_v2 == 0 then
                goto .inf_err
            end
            if s_v2 >u t0 then
                goto .inf_err
            end
            a2 = mem64[s_st + InflateState.dst_end]
            t0 = a2
            t0 -= a0                    // remaining space
            if s_v1 >u t0 then
                goto .inf_err
            end

            // Overlapping-safe byte-by-byte LZ77 match copy
            a3 = a0
            a3 -= s_v2                  // src_m = dst_ptr - dist
            while s_v1 ~= 0 do
                t0 = mem8[a3]
                mem8[a0] = t0:32
                a3 += 1
                a0 += 1
                s_v1 -= 1
            end
            mem64[s_st + InflateState.dst_ptr] = a0
            goto .inf_huff_loop

        .inf_block_done:
            if s_bfinal == 0 then
                goto .inf_block_loop
            end

            // Success! Return (dst_ptr - dst_base, 1)
            t0 = mem64[s_st + InflateState.dst_ptr]
            t1 = mem64[s_st + InflateState.dst_base]
            t0 -= t1
            r0 = t0
            r1 = 1
            goto .inf_done

        .inf_err:
            r0 = 0
            r1 = 0
        .inf_done:
        end
        ret
    end

// zlib_decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, scratch: *u8) -> (usize, bool)
zlib_decompress:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_src @ abi.s0, s_slen @ abi.s1, s_dst @ abi.s2, s_scr @ abi.s3, s_outlen @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            if a0 == 0 then
                goto .zd_err
            end
            if a4 == 0 then
                goto .zd_err
            end
            if a1 <u 6 then
                goto .zd_err
            end

            s_src = a0
            s_slen = a1
            s_dst = a2
            s_scr = a4

            // Parse CMF and FLG
            t0 = mem8[s_src]            // cmf
            t1 = mem8[s_src + 1]        // flg

            // Check CM == 8 and CINFO <= 7
            a5 = t0
            a5 &= 15
            if a5 ~= 8 then
                goto .zd_err
            end
            a5 = t0
            a5 >>= 4
            if a5 >u 7 then
                goto .zd_err
            end

            // Reject FDICT (bit 5 of FLG)
            a5 = t1
            a5 &= 0x20
            if a5 ~= 0 then
                goto .zd_err
            end

            // Check (CMF * 256 + FLG) % 31 == 0
            a5 = t0
            a5 <<= 8
            a5 |= t1
            while a5 >=u 3968 do
                a5 -= 3968
            end
            while a5 >=u 496 do
                a5 -= 496
            end
            while a5 >=u 31 do
                a5 -= 31
            end
            if a5 ~= 0 then
                goto .zd_err
            end

            // Run decompress on [src + 2 .. src + src_len - 4)
            a0 = s_src
            a0 += 2
            a1 = s_slen
            a1 -= 6
            a2 = s_dst
            a4 = s_scr
            invoke decompress
            if r1 == 0 then
                goto .zd_err
            end
            s_outlen = r0

            // Read big-endian 4-byte Adler-32 at consumed src_ptr (stored in scratch + InflateState.src_ptr)
            a0 = mem64[s_scr + InflateState.src_ptr]
            t0 = mem8[a0]
            t0:32 <<= 24
            t1 = mem8[a0 + 1]
            t1:32 <<= 16
            t0:32 |= t1:32
            t1 = mem8[a0 + 2]
            t1:32 <<= 8
            t0:32 |= t1:32
            t1 = mem8[a0 + 3]
            t0:32 |= t1:32
            s_src = t0                  // expected Adler-32

            // Compute actual Adler-32 of decompressed output
            a0 = 1
            a1 = s_dst
            a2 = s_outlen
            invoke adler32_update
            if r0:32 ~= s_src:32 then
                goto .zd_err
            end

            r0 = s_outlen
            r1 = 1
            goto .zd_done

        .zd_err:
            r0 = 0
            r1 = 0
        .zd_done:
        end
        ret
    end

// _write_bits(state: *u8, val: u64, nbits: usize) -> ok (u64)
_write_bits:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let st @ abi.arg3, val @ abi.arg4, n @ abi.arg5
        let bb @ abi.t0, bm @ abi.t1
        let r0 @ abi.ret0

        st = a0
        val = a1
        n = a2
        bb = mem64[st + CS_BITBUF]
        a2 = mem64[st + CS_BITCNT]
        bm = mem64[st + CS_BITMASK]

        while n ~= 0 do
            a0 = val
            a0 &= 1
            if a0 ~= 0 then
                bb |= bm
            end
            val >>= 1
            bm <<= 1
            a2 += 1
            if a2 == 8 then
                a0 = mem64[st + CS_DST_PTR]
                a1 = mem64[st + CS_DST_END]
                if a0 >=u a1 then
                    r0 = 0
                    ret
                end
                mem8[a0] = bb:32
                a0 += 1
                mem64[st + CS_DST_PTR] = a0
                bb = 0
                a2 = 0
                bm = 1
            end
            n -= 1
        end

        mem64[st + CS_BITBUF] = bb
        mem64[st + CS_BITCNT] = a2
        mem64[st + CS_BITMASK] = bm
        r0 = 1
        ret
    end

// _write_bits_rev(state: *u8, code: u64, nbits: usize) -> ok (u64)
_write_bits_rev:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rev @ abi.arg3, cnt @ abi.arg4
        let t0 @ abi.t0

        rev = 0
        cnt = a2
        while cnt ~= 0 do
            rev <<= 1
            t0 = a1
            t0 &= 1
            rev |= t0
            a1 >>= 1
            cnt -= 1
        end
        a1 = rev
        tail_invoke _write_bits
    end

// compress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, scratch: *u8) -> (usize, bool)
compress:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_src @ abi.s0, s_slen @ abi.s1, s_ip @ abi.s2, s_scr @ abi.s3, s_mlen @ abi.s4, s_dist @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(cs_dst_ptr: u64, cs_dst_end: u64, cs_bitbuf: u64, cs_bitcnt: u64, cs_bitmask: u64, dst_base: u64, hash_mul: u64), align 16
            // Validate pointers
            if a2 == 0 then
                goto .dc_err
            end
            if a4 == 0 then
                goto .dc_err
            end
            if a1 ~= 0 then
                if a0 == 0 then
                    goto .dc_err
                end
            end
            // Reject src_len >= 4 GiB (u32 hash table positions)
            t0 = a1
            t0 >>= 32
            if t0 ~= 0 then
                goto .dc_err
            end
            // Check dst wraparound
            t0 = a2
            t0 += a3
            if t0 <u a2 then
                goto .dc_err
            end

            s_src = a0
            s_slen = a1
            s_scr = a4
            mem64[stack + frame.dst_base] = a2
            mem64[stack + frame.cs_dst_ptr] = a2
            mem64[stack + frame.cs_dst_end] = t0
            t0 = 0
            mem64[stack + frame.cs_bitbuf] = t0
            mem64[stack + frame.cs_bitcnt] = t0
            t1 = 1
            mem64[stack + frame.cs_bitmask] = t1

            // Zero 8 KiB hash table (1024 qwords)
            a0 = s_scr
            a1 = 1024
            while a1 ~= 0 do
                mem64[a0] = t0
                a0 += 8
                a1 -= 1
            end

            // Build Knuth hash multiplier 0x9e3779b1
            a5 = 0x9e37
            a5:32 <<= 16
            t0 = 0x79b1
            a5:32 |= t0:32
            mem64[stack + frame.hash_mul] = a5

            // Emit block header: BFINAL=1, BTYPE=1 -> 3 bits = 0b011 = 3
            addr_stack @a0, frame.cs_dst_ptr
            a1 = 3
            a2 = 3
            invoke _write_bits
            if r0 == 0 then
                goto .dc_err
            end

            s_ip = 0
        .dc_loop:
            if s_ip >=u s_slen then
                goto .dc_eob
            end

            // Check if at least 3 bytes remain for LZ77 match
            t0 = s_slen
            t0 -= s_ip
            if t0 <u 3 then
                goto .dc_emit_lit
            end

            // Hash 3 bytes at src[ip..ip+2]
            a4 = s_src
            a4 += s_ip
            a0 = mem8[a4]
            t0 = mem8[a4 + 1]
            t0 <<= 8
            a0 |= t0
            t0 = mem8[a4 + 2]
            t0 <<= 16
            a0 |= t0
            a1 = mem64[stack + frame.hash_mul]
            a0:32 *= a1:32
            a0:32 >>= 21                // 11-bit index (0..2047)

            a2 = mem32[s_scr + a0 * 4]  // ref_plus1
            t0 = s_ip
            t0 += 1
            mem32[s_scr + a0 * 4] = t0:32

            if a2 == 0 then
                goto .dc_emit_lit
            end
            a2 -= 1                     // ref
            s_dist = s_ip
            s_dist -= a2                // dist = ip - ref
            t0 = 32768
            if s_dist == 0 then
                goto .dc_emit_lit
            end
            if s_dist >u t0 then
                goto .dc_emit_lit
            end

            // Verify 3-byte match (a4 = s_src + s_ip, a5 = s_src + ref)
            a5 = s_src
            a5 += a2
            t0 = mem8[a5]
            t1 = mem8[a4]
            if t0 ~= t1 then
                goto .dc_emit_lit
            end
            t0 = mem8[a5 + 1]
            t1 = mem8[a4 + 1]
            if t0 ~= t1 then
                goto .dc_emit_lit
            end
            t0 = mem8[a5 + 2]
            t1 = mem8[a4 + 2]
            if t0 ~= t1 then
                goto .dc_emit_lit
            end

            // Extend match up to min(258, src_len - ip)
            s_mlen = 3
            a3 = s_slen
            a3 -= s_ip
            if a3 >u 258 then
                a3 = 258
            end
            while s_mlen <u a3 do
                a4 = a2
                a4 += s_mlen
                a5 = s_ip
                a5 += s_mlen
                t0 = mem8[s_src + a4]
                t1 = mem8[s_src + a5]
                if t0 ~= t1 then
                    goto .dc_emit_match
                end
                s_mlen += 1
            end

        .dc_emit_match:
            // Find length index lidx in _len_base[0..28]
            addr.near @a4, _len_base
            a3 = 0
            while a3 <u 28 do
                t0 = a3
                t0 += 1
                t1 = mem16[a4 + t0 * 2]
                if s_mlen <u t1 then
                    goto .dc_len_found
                end
                a3 += 1
            end
        .dc_len_found:
            // a3 = lidx (0..28), sym = 257 + a3
            a5 = a3                     // save lidx in a5? No, invoke clobbers a5! Save in s_ip temporarily? No, we need s_ip!
            // Compute extra_val and extra_bits before emitting, or recompute?
            // Emit length Huffman code first:
            //   lidx 0..22 (sym 257..279): 7 bits, code = 1 + lidx
            //   lidx 23..28 (sym 280..285): 8 bits, code = 0xC0 + (lidx - 23)
            // Compute extra_val = s_mlen - _len_base[lidx] -> save lidx in s_mlen? We need s_mlen to advance s_ip!
            // Advance s_ip right now! We don't need s_ip again until next iteration!
            s_ip += s_mlen
            t0 = mem16[a4 + a3 * 2]
            s_mlen -= t0                // s_mlen now holds extra_val!
            // Save lidx in a stack slot? We have hash_mul? No, don't clobber hash_mul.
            // Wait: encode sym + extra_bits right here!
            // Wait: if we emit sym first, we only need lidx for extra_bits!
            // Pack (extra_bits << 16) | extra_val into s_mlen!
            addr.near @a4, _len_extra
            t0 = mem8[a4 + a3]          // extra_bits (0..5)
            t0 <<= 16
            s_mlen |= t0

            if a3 <u 23 then
                a1 = a3
                a1 += 1                 // code = sym - 256 = lidx + 1
                a2 = 7
            else
                a1 = a3
                a1 -= 23
                a1 += 0xc0
                a2 = 8
            end
            addr_stack @a0, frame.cs_dst_ptr
            invoke _write_bits_rev
            if r0 == 0 then
                goto .dc_err
            end

            // Emit length extra bits
            a2 = s_mlen
            a2 >>= 16
            if a2 ~= 0 then
                a1 = s_mlen
                a1 &= 0xffff
                addr_stack @a0, frame.cs_dst_ptr
                invoke _write_bits
                if r0 == 0 then
                    goto .dc_err
                end
            end

            // Find distance index didx in _dist_base[0..29]
            addr.near @a4, _dist_base
            a3 = 0
            while a3 <u 29 do
                t0 = a3
                t0 += 1
                t1 = mem16[a4 + t0 * 2]
                if s_dist <u t1 then
                    goto .dc_dist_found
                end
                a3 += 1
            end
        .dc_dist_found:
            t0 = mem16[a4 + a3 * 2]
            s_dist -= t0                // extra_val
            addr.near @a4, _dist_extra
            t0 = mem8[a4 + a3]          // extra_bits (0..13)
            t0 <<= 16
            s_dist |= t0

            // Emit 5-bit fixed distance code (MSB-first)
            addr_stack @a0, frame.cs_dst_ptr
            a1 = a3
            a2 = 5
            invoke _write_bits_rev
            if r0 == 0 then
                goto .dc_err
            end

            // Emit distance extra bits
            a2 = s_dist
            a2 >>= 16
            if a2 ~= 0 then
                a1 = s_dist
                a1 &= 0xffff
                addr_stack @a0, frame.cs_dst_ptr
                invoke _write_bits
                if r0 == 0 then
                    goto .dc_err
                end
            end
            goto .dc_loop

        .dc_emit_lit:
            a1 = mem8[s_src + s_ip]
            s_ip += 1
            if a1 <u 144 then
                a1 += 0x30
                a2 = 8
            else
                a1 -= 144
                a1 += 0x190
                a2 = 9
            end
            addr_stack @a0, frame.cs_dst_ptr
            invoke _write_bits_rev
            if r0 == 0 then
                goto .dc_err
            end
            goto .dc_loop

        .dc_eob:
            // Emit end-of-block symbol 256 (7 bits of 0)
            addr_stack @a0, frame.cs_dst_ptr
            a1 = 0
            a2 = 7
            invoke _write_bits
            if r0 == 0 then
                goto .dc_err
            end

            // Flush partial byte if bitcnt != 0
            t0 = mem64[stack + frame.cs_bitcnt]
            if t0 ~= 0 then
                a0 = mem64[stack + frame.cs_dst_ptr]
                a1 = mem64[stack + frame.cs_dst_end]
                if a0 >=u a1 then
                    goto .dc_err
                end
                t1 = mem64[stack + frame.cs_bitbuf]
                mem8[a0] = t1:32
                a0 += 1
                mem64[stack + frame.cs_dst_ptr] = a0
            end

            t0 = mem64[stack + frame.cs_dst_ptr]
            t1 = mem64[stack + frame.dst_base]
            t0 -= t1
            r0 = t0
            r1 = 1
            goto .dc_done

        .dc_err:
            r0 = 0
            r1 = 0
        .dc_done:
        end
        ret
    end

// zlib_compress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, scratch: *u8) -> (usize, bool)
zlib_compress:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_src @ abi.s0, s_slen @ abi.s1, s_dst @ abi.s2, s_clen @ abi.s3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            if a2 == 0 then
                goto .zc_err
            end
            if a4 == 0 then
                goto .zc_err
            end
            if a3 <u 6 then
                goto .zc_err
            end
            if a1 ~= 0 then
                if a0 == 0 then
                    goto .zc_err
                end
            end

            s_src = a0
            s_slen = a1
            s_dst = a2

            // Emit 2-byte zlib header: CMF=0x78, FLG=0x01
            t0 = 0x78
            mem8[s_dst] = t0:32
            t0 = 0x01
            mem8[s_dst + 1] = t0:32

            // Compress payload into dst + 2, cap = dst_cap - 6
            a2 += 2
            a3 -= 6
            invoke compress
            if r1 == 0 then
                goto .zc_err
            end
            s_clen = r0

            // Compute Adler-32 of original input
            a0 = 1
            a1 = s_src
            a2 = s_slen
            invoke adler32_update

            // Write big-endian 4-byte Adler-32 at dst + 2 + s_clen
            a1 = s_dst
            a1 += 2
            a1 += s_clen
            t0:32 = r0:32
            t0:32 >>= 24
            mem8[a1] = t0:32
            t0:32 = r0:32
            t0:32 >>= 16
            mem8[a1 + 1] = t0:32
            t0:32 = r0:32
            t0:32 >>= 8
            mem8[a1 + 2] = t0:32
            mem8[a1 + 3] = r0:32

            r0 = s_clen
            r0 += 6
            r1 = 1
            goto .zc_done

        .zc_err:
            r0 = 0
            r1 = 0
        .zc_done:
        end
        ret
    end

// ---- Streaming Chunked Inflate ----

// _ds_init(st: *DeflateStream, win32k: *u8, mode: u64) -> bool
_ds_init:
    do
        let st @ abi.arg0, win @ abi.arg1, mode @ abi.arg2, idx @ abi.arg3
        let t0 @ abi.t0, r0 @ abi.ret0

        if st == 0 then
            r0 = 0
            ret
        end
        if win == 0 then
            r0 = 0
            ret
        end

        // Zero header fields (bytes 0..103 = 13 qwords) so dirty storage is safe
        t0 = 0
        idx = 0
        while idx <u 104 do
            mem64[st + idx] = t0
            idx += 8
        end

        mem64[st + DeflateStream.win] = win
        t0 = DEFLATE_WINDOW_BYTES
        mem32[st + DeflateStream.window_limit] = t0:32
        t0 = 1
        mem32[st + DeflateStream.adler32] = t0:32
        mem32[st + DeflateStream.mode] = mode:32
        if mode == 0 then
            t0 = _DS_ST_BLOCK_HDR
        else
            t0 = _DS_ST_ZLIB_HDR
        end
        mem32[st + DeflateStream.state] = t0:32

        r0 = 1
        ret
    end

// stream_init(st: *DeflateStream, win32k: *u8) -> bool
stream_init:
    do
        let a2 @ abi.arg2
        a2 = 0
        tail_invoke _ds_init
    end

// zlib_stream_init(st: *DeflateStream, win32k: *u8) -> bool
zlib_stream_init:
    do
        let a2 @ abi.arg2
        a2 = 1
        tail_invoke _ds_init
    end

// _ds_read_bits(st: *DeflateStream, src_cur: *const u8, src_end: *const u8, nbits: usize) -> (new_src_cur, val_or_neg1)
_ds_read_bits:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, end_p @ abi.arg2, n @ abi.arg3
        let bb @ abi.arg4, bc @ abi.arg5
        let t0 @ abi.t0
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_st @ abi.s0, s_src @ abi.s1

        frame save abi.s0, abi.s1
            s_st = a0
            s_src = a1
            bb = mem64[s_st + DeflateStream.bitbuf]
            bc = mem32[s_st + DeflateStream.bitcnt]

            while bc <u n do
                if s_src >=u end_p then
                    mem64[s_st + DeflateStream.bitbuf] = bb
                    mem32[s_st + DeflateStream.bitcnt] = bc:32
                    r0 = s_src
                    r1 = -1
                    goto .drb_done
                end
                a0 = mem8[s_src]
                s_src += 1
                t0 = bc
                while t0 ~= 0 do
                    a0 <<= 1
                    t0 -= 1
                end
                bb |= a0
                bc += 8
            end

            a0 = 0                      // val
            a1 = 1                      // mask
            while n ~= 0 do
                t0 = bb
                t0 &= 1
                if t0 ~= 0 then
                    a0 |= a1
                end
                bb >>= 1
                bc -= 1
                a1 <<= 1
                n -= 1
            end

            mem64[s_st + DeflateStream.bitbuf] = bb
            mem32[s_st + DeflateStream.bitcnt] = bc:32
            t0 = a0
            r0 = s_src
            r1 = t0
        .drb_done:
        end
        ret
    end

// _ds_huff_decode(st: *DeflateStream, huff: *const u16, src_cur: *const u8, src_end: *const u8) -> (new_src_cur, sym_or_neg)
// Returns: ret1 >= 0 -> symbol, ret1 == -1 -> NEED_IN, ret1 == -2 -> ERR
_ds_huff_decode:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, code @ abi.arg2, first @ abi.arg3
        let index @ abi.arg4, len @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_st @ abi.s0, s_huff @ abi.s1, s_src @ abi.s2, s_end @ abi.s3, s_bb @ abi.s4, s_bc @ abi.s5

        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5
            s_st = a0
            s_huff = a1
            s_src = code
            s_end = first
            s_bb = mem64[s_st + DeflateStream.bitbuf]
            s_bc = mem32[s_st + DeflateStream.bitcnt]

            len = mem16[s_st + DeflateStream.hd_len]
            if len == 0 then
                code = 0
                first = 0
                index = 0
                len = 1
            else
                code = mem16[s_st + DeflateStream.hd_code]
                first = mem16[s_st + DeflateStream.hd_first]
                index = mem16[s_st + DeflateStream.hd_index]
            end

            while len <=u 15 do
                if s_bc == 0 then
                    if s_src >=u s_end then
                        mem64[s_st + DeflateStream.bitbuf] = s_bb
                        mem32[s_st + DeflateStream.bitcnt] = s_bc:32
                        mem16[s_st + DeflateStream.hd_code] = code:32
                        mem16[s_st + DeflateStream.hd_first] = first:32
                        mem16[s_st + DeflateStream.hd_index] = index:32
                        mem16[s_st + DeflateStream.hd_len] = len:32
                        r0 = s_src
                        r1 = -1
                        goto .dhd_done
                    end
                    s_bb = mem8[s_src]
                    s_src += 1
                    s_bc = 8
                end
                t0 = s_bb
                t0 &= 1
                s_bb >>= 1
                s_bc -= 1
                code |= t0

                t0 = mem16[s_huff + len * 2]
                t1 = code
                t1 -= first
                if t1 <u t0 then
                    index += t1
                    t0 = s_huff
                    t0 += 32
                    t1 = mem16[t0 + index * 2]
                    mem64[s_st + DeflateStream.bitbuf] = s_bb
                    mem32[s_st + DeflateStream.bitcnt] = s_bc:32
                    t0 = 0
                    mem16[s_st + DeflateStream.hd_len] = t0:32
                    r0 = s_src
                    r1 = t1
                    goto .dhd_done
                end

                index += t0
                first += t0
                first <<= 1
                code <<= 1
                len += 1
            end

            t0 = 0
            mem16[s_st + DeflateStream.hd_len] = t0:32
            r0 = s_src
            r1 = -2
        .dhd_done:
        end
        ret
    end

// _ds_huff_validate(huff: *const u16, allow_mode: usize) -> u64
// allow_mode: 0 = CL (complete & non-empty), 1 = lit (complete or single 1-bit), 2 = dist (complete, single 1-bit, or empty)
// Returns: 0 = invalid, 1 = valid non-empty, 2 = valid empty (only when allow_mode == 2)
_ds_huff_validate:
    do
        let huff @ abi.arg0, mode @ abi.arg1
        let left @ abi.arg2, total @ abi.arg3, len @ abi.arg4
        let cnt @ abi.t0
        let r0 @ abi.ret0

        left = 1
        total = 0
        len = 1
        while len <=u 15 do
            left <<= 1
            cnt = mem16[huff + len * 2]
            total += cnt
            left -= cnt
            len += 1
        end

        if left == 0 then
            r0 = 1
            ret
        end
        if mode == 0 then
            r0 = 0
            ret
        end
        if total == 0 then
            if mode == 2 then
                r0 = 2
                ret
            end
            r0 = 0
            ret
        end
        if total == 1 then
            cnt = mem16[huff + 2]       // count[1]
            if cnt == 1 then
                r0 = 1
                ret
            end
        end
        r0 = 0
        ret
    end

// stream_step(st: *DeflateStream, src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, out_consumed: *usize) -> (usize, i64)
stream_step:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_st @ abi.s0, s_src @ abi.s1, s_src_end @ abi.s2, s_dst @ abi.s3, s_dst_end @ abi.s4, s_win @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(src_base: u64, dst_base: u64, out_cons: u64, dst_hashed: u64, ret_status: u64, offs: u16[16]), align 16
            // 1. Reject NULL st
            if a0 == 0 then
                if a5 ~= 0 then
                    t0 = 0
                    mem64[a5] = t0
                end
                r0 = 0
                r1 = DEFLATE_STREAM_ERR
                goto .ds_raw_ret
            end

            s_st = a0
            mem64[stack + frame.out_cons] = a5

            // 2. Check sticky terminal states FIRST
            t0 = mem32[s_st + DeflateStream.state]
            match t0
            when _DS_ST_DONE then
                if a5 ~= 0 then
                    t1 = 0
                    mem64[a5] = t1
                end
                r0 = 0
                r1 = DEFLATE_STREAM_DONE
                goto .ds_raw_ret
            when _DS_ST_ERR then
                if a5 ~= 0 then
                    t1 = 0
                    mem64[a5] = t1
                end
                r0 = 0
                r1 = DEFLATE_STREAM_ERR
                goto .ds_raw_ret
            end

            // 3. Validate src/dst/win pointers and range wraparound
            if a2 ~= 0 then
                if a1 == 0 then
                    goto .ds_arg_err
                end
            end
            if a4 ~= 0 then
                if a3 == 0 then
                    goto .ds_arg_err
                end
            end
            s_win = mem64[s_st + DeflateStream.win]
            if s_win == 0 then
                goto .ds_arg_err
            end
            t0 = a1
            t0 += a2
            if t0 <u a1 then
                goto .ds_arg_err
            end
            t1 = a3
            t1 += a4
            if t1 <u a3 then
                goto .ds_arg_err
            end

            s_src = a1
            s_src_end = t0
            s_dst = a3
            s_dst_end = t1
            mem64[stack + frame.src_base] = a1
            mem64[stack + frame.dst_base] = a3
            t0 = 0
            mem64[stack + frame.dst_hashed] = t0

        // ---- Main State Machine Dispatch ----
        .ds_dispatch:
            t0 = mem32[s_st + DeflateStream.state]
            match t0
            when _DS_ST_LIT_SYM goto .ds_st_lit_sym
            when _DS_ST_MATCH_COPY goto .ds_st_match_copy
            when _DS_ST_LIT_EMIT goto .ds_st_lit_emit
            when _DS_ST_LEN_EXTRA goto .ds_st_len_extra
            when _DS_ST_DIST_SYM goto .ds_st_dist_sym
            when _DS_ST_DIST_EXTRA goto .ds_st_dist_extra
            when _DS_ST_BLOCK_HDR goto .ds_st_block_hdr
            when _DS_ST_STORED_HDR goto .ds_st_stored_hdr
            when _DS_ST_STORED_DATA goto .ds_st_stored_data
            when _DS_ST_DYN_HDR goto .ds_st_dyn_hdr
            when _DS_ST_DYN_CL_LENS goto .ds_st_dyn_cl_lens
            when _DS_ST_DYN_LENS_SYM goto .ds_st_dyn_lens_sym
            when _DS_ST_DYN_LENS_RLE goto .ds_st_dyn_lens_rle
            when _DS_ST_ZLIB_HDR goto .ds_st_zlib_hdr
            when _DS_ST_ZLIB_TRAILER goto .ds_st_zlib_trailer
            else
                goto .ds_err
            end

        // ---- _DS_ST_ZLIB_HDR: 2-byte RFC 1950 header ----
        .ds_st_zlib_hdr:
            a0 = mem32[s_st + DeflateStream.hdr_bytes]
            a1 = mem32[s_st + DeflateStream.hdr_acc]
            while a0 <u 2 do
                if s_src >=u s_src_end then
                    mem32[s_st + DeflateStream.hdr_bytes] = a0:32
                    mem32[s_st + DeflateStream.hdr_acc] = a1:32
                    goto .ds_need_in
                end
                t0 = mem8[s_src]
                s_src += 1
                if a0 == 0 then
                    a1 = t0
                else
                    t0 <<= 8
                    a1 |= t0
                end
                a0 += 1
            end
            // a1 = (FLG << 8) | CMF
            a2 = a1
            a2 &= 0xff                  // cmf
            a3 = a1
            a3 >>= 8
            a3 &= 0xff                  // flg
            // Check CM == 8
            t0 = a2
            t0 &= 15
            if t0 ~= 8 then
                goto .ds_err
            end
            // Check CINFO <= 7
            a4 = a2
            a4 >>= 4
            if a4 >u 7 then
                goto .ds_err
            end
            // Reject FDICT (bit 5 of FLG)
            t0 = a3
            t0 &= 0x20
            if t0 ~= 0 then
                goto .ds_err
            end
            // Check (CMF * 256 + FLG) % 31 == 0
            a5 = a2
            a5 <<= 8
            a5 |= a3
            while a5 >=u 3968 do
                a5 -= 3968
            end
            while a5 >=u 496 do
                a5 -= 496
            end
            while a5 >=u 31 do
                a5 -= 31
            end
            if a5 ~= 0 then
                goto .ds_err
            end
            // window_limit = 1 << (CINFO + 8)
            t0 = 256
            while a4 ~= 0 do
                t0 <<= 1
                a4 -= 1
            end
            mem32[s_st + DeflateStream.window_limit] = t0:32
            t0 = 0
            mem32[s_st + DeflateStream.hdr_bytes] = t0:32
            mem32[s_st + DeflateStream.hdr_acc] = t0:32
            t0 = _DS_ST_BLOCK_HDR
            mem32[s_st + DeflateStream.state] = t0:32
            goto .ds_dispatch

        // ---- _DS_ST_BLOCK_HDR: 3-bit BFINAL + BTYPE ----
        .ds_st_block_hdr:
            a0 = s_st
            a1 = s_src
            a2 = s_src_end
            a3 = 3
            invoke _ds_read_bits
            s_src = r0
            if r1 <s 0 then
                goto .ds_need_in
            end
            t0 = r1
            t0 &= 1
            mem8[s_st + DeflateStream.bfinal] = t0:32
            t1 = r1
            t1 >>= 1
            match t1
            when 0 then
                // BTYPE=0: discard remaining padding bits (<= 7)
                t0 = 0
                mem64[s_st + DeflateStream.bitbuf] = t0
                mem32[s_st + DeflateStream.bitcnt] = t0:32
                mem32[s_st + DeflateStream.hdr_acc] = t0:32
                mem32[s_st + DeflateStream.hdr_bytes] = t0:32
                t0 = _DS_ST_STORED_HDR
                mem32[s_st + DeflateStream.state] = t0:32
                goto .ds_st_stored_hdr
            when 1 then
                // BTYPE=1: Fixed Huffman tables
                a0 = s_st
                a0 += DeflateStream.lengths
                a1 = 0
                t0 = 8
                while a1 <u 144 do
                    mem8[a0 + a1] = t0:32
                    a1 += 1
                end
                t0 = 9
                while a1 <u 256 do
                    mem8[a0 + a1] = t0:32
                    a1 += 1
                end
                t0 = 7
                while a1 <u 280 do
                    mem8[a0 + a1] = t0:32
                    a1 += 1
                end
                t0 = 8
                while a1 <u 288 do
                    mem8[a0 + a1] = t0:32
                    a1 += 1
                end
                a0 = s_st
                a0 += DeflateStream.lit_huff
                a1 = s_st
                a1 += DeflateStream.lengths
                a2 = 288
                addr_stack @a3, frame.offs
                invoke _huff_build
                if r0 == 0 then
                    goto .ds_err
                end

                a0 = s_st
                a0 += DeflateStream.lengths
                a1 = 0
                t0 = 5
                while a1 <u 32 do
                    mem8[a0 + a1] = t0:32
                    a1 += 1
                end
                a0 = s_st
                a0 += DeflateStream.dist_huff
                a1 = s_st
                a1 += DeflateStream.lengths
                a2 = 32
                addr_stack @a3, frame.offs
                invoke _huff_build
                if r0 == 0 then
                    goto .ds_err
                end

                t0 = 1
                mem8[s_st + DeflateStream.has_dist_tree] = t0:32
                t0 = 0
                mem16[s_st + DeflateStream.hd_len] = t0:32
                t0 = _DS_ST_LIT_SYM
                mem32[s_st + DeflateStream.state] = t0:32
                goto .ds_st_lit_sym
            when 2 then
                t0 = _DS_ST_DYN_HDR
                mem32[s_st + DeflateStream.state] = t0:32
                goto .ds_st_dyn_hdr
            else
                // BTYPE=3 is invalid
                goto .ds_err
            end

        // ---- _DS_ST_STORED_HDR: 4-byte LE LEN + NLEN ----
        .ds_st_stored_hdr:
            a0 = mem32[s_st + DeflateStream.hdr_bytes]
            a1 = mem32[s_st + DeflateStream.hdr_acc]
            while a0 <u 4 do
                if s_src >=u s_src_end then
                    mem32[s_st + DeflateStream.hdr_bytes] = a0:32
                    mem32[s_st + DeflateStream.hdr_acc] = a1:32
                    goto .ds_need_in
                end
                t0 = mem8[s_src]
                s_src += 1
                t1 = a0
                while t1 ~= 0 do
                    t0 <<= 8
                    t1 -= 1
                end
                a1 |= t0
                a0 += 1
            end
            a2 = a1
            a2 &= 0xffff                // LEN
            a3 = a1
            a3 >>= 16
            a3 &= 0xffff                // NLEN
            t0 = a2
            t0 ~= a3
            t1 = 0xffff
            if t0 ~= t1 then
                goto .ds_err
            end
            mem32[s_st + DeflateStream.stored_len] = a2:32
            t0 = 0
            mem32[s_st + DeflateStream.hdr_bytes] = t0:32
            mem32[s_st + DeflateStream.hdr_acc] = t0:32
            if a2 == 0 then
                goto .ds_block_done
            end
            t0 = _DS_ST_STORED_DATA
            mem32[s_st + DeflateStream.state] = t0:32
            goto .ds_st_stored_data

        // ---- _DS_ST_STORED_DATA: stream stored_len raw bytes ----
        .ds_st_stored_data:
            a0 = mem32[s_st + DeflateStream.stored_len]
            a1 = mem32[s_st + DeflateStream.win_pos]
            a2 = mem32[s_st + DeflateStream.win_filled]
            a3 = DEFLATE_WINDOW_BYTES
            while a0 ~= 0 do
                if s_src >=u s_src_end then
                    mem32[s_st + DeflateStream.stored_len] = a0:32
                    mem32[s_st + DeflateStream.win_pos] = a1:32
                    mem32[s_st + DeflateStream.win_filled] = a2:32
                    goto .ds_need_in
                end
                if s_dst >=u s_dst_end then
                    mem32[s_st + DeflateStream.stored_len] = a0:32
                    mem32[s_st + DeflateStream.win_pos] = a1:32
                    mem32[s_st + DeflateStream.win_filled] = a2:32
                    goto .ds_need_out
                end
                t0 = mem8[s_src]
                s_src += 1
                mem8[s_dst] = t0:32
                s_dst += 1
                mem8[s_win + a1] = t0:32
                a1 += 1
                a1 &= DEFLATE_WINDOW_MASK
                if a2 <u a3 then
                    a2 += 1
                end
                a0 -= 1
            end
            mem32[s_st + DeflateStream.stored_len] = a0:32
            mem32[s_st + DeflateStream.win_pos] = a1:32
            mem32[s_st + DeflateStream.win_filled] = a2:32
            goto .ds_block_done

        // ---- _DS_ST_DYN_HDR: 14-bit HLIT(5) + HDIST(5) + HCLEN(4) ----
        .ds_st_dyn_hdr:
            a0 = s_st
            a1 = s_src
            a2 = s_src_end
            a3 = 14
            invoke _ds_read_bits
            s_src = r0
            if r1 <s 0 then
                goto .ds_need_in
            end
            t0 = r1
            t0 &= 31
            t0 += 257
            if t0 >u 286 then
                goto .ds_err
            end
            mem16[s_st + DeflateStream.hlit] = t0:32

            t0 = r1
            t0 >>= 5
            t0 &= 31
            t0 += 1
            if t0 >u 32 then
                goto .ds_err
            end
            mem16[s_st + DeflateStream.hdist] = t0:32

            t0 = r1
            t0 >>= 10
            t0 &= 15
            t0 += 4
            mem16[s_st + DeflateStream.hclen] = t0:32

            t0 = 0
            mem16[s_st + DeflateStream.cl_idx] = t0:32
            // Zero lengths[0..23] (covers 0..18)
            a0 = s_st
            a0 += DeflateStream.lengths
            mem64[a0 + 0] = t0
            mem64[a0 + 8] = t0
            mem64[a0 + 16] = t0

            t0 = _DS_ST_DYN_CL_LENS
            mem32[s_st + DeflateStream.state] = t0:32
            goto .ds_st_dyn_cl_lens

        // ---- _DS_ST_DYN_CL_LENS: hclen * 3-bit CL lengths + build CL tree ----
        .ds_st_dyn_cl_lens:
        .ds_cl_loop:
            t0 = mem16[s_st + DeflateStream.cl_idx]
            t1 = mem16[s_st + DeflateStream.hclen]
            if t0 >=u t1 then
                goto .ds_cl_build
            end
            a0 = s_st
            a1 = s_src
            a2 = s_src_end
            a3 = 3
            invoke _ds_read_bits
            s_src = r0
            if r1 <s 0 then
                goto .ds_need_in
            end
            t0 = mem16[s_st + DeflateStream.cl_idx]
            addr.near @a4, _cl_order
            t1 = mem8[a4 + t0]
            a3 = s_st
            a3 += DeflateStream.lengths
            mem8[a3 + t1] = r1:32
            t0 += 1
            mem16[s_st + DeflateStream.cl_idx] = t0:32
            goto .ds_cl_loop

        .ds_cl_build:
            a0 = s_st
            a0 += DeflateStream.cl_huff
            a1 = s_st
            a1 += DeflateStream.lengths
            a2 = 19
            addr_stack @a3, frame.offs
            invoke _huff_build
            if r0 == 0 then
                goto .ds_err
            end
            a0 = s_st
            a0 += DeflateStream.cl_huff
            a1 = 0                      // CL tree must be complete & non-empty
            invoke _ds_huff_validate
            if r0 == 0 then
                goto .ds_err
            end
            t0 = 0
            mem16[s_st + DeflateStream.cl_idx] = t0:32
            mem16[s_st + DeflateStream.hd_len] = t0:32
            t0 = _DS_ST_DYN_LENS_SYM
            mem32[s_st + DeflateStream.state] = t0:32
            goto .ds_st_dyn_lens_sym

        // ---- _DS_ST_DYN_LENS_SYM: decode hlit + hdist code lengths ----
        .ds_st_dyn_lens_sym:
        .ds_dl_loop:
            t0 = mem16[s_st + DeflateStream.cl_idx]
            t1 = mem16[s_st + DeflateStream.hlit]
            a2 = mem16[s_st + DeflateStream.hdist]
            t1 += a2
            if t0 >=u t1 then
                goto .ds_dl_build_trees
            end
            a0 = s_st
            a1 = s_st
            a1 += DeflateStream.cl_huff
            a2 = s_src
            a3 = s_src_end
            invoke _ds_huff_decode
            s_src = r0
            if r1 <s 0 then
                t0 = -1
                if r1 == t0 then
                    goto .ds_need_in
                end
                goto .ds_err
            end
            if r1 <u 16 then
                t0 = mem16[s_st + DeflateStream.cl_idx]
                a4 = s_st
                a4 += DeflateStream.lengths
                mem8[a4 + t0] = r1:32
                t0 += 1
                mem16[s_st + DeflateStream.cl_idx] = t0:32
                goto .ds_dl_loop
            end
            if r1 == 16 then
                t0 = mem16[s_st + DeflateStream.cl_idx]
                if t0 == 0 then
                    goto .ds_err
                end
            end
            mem8[s_st + DeflateStream.rle_sym] = r1:32
            t0 = _DS_ST_DYN_LENS_RLE
            mem32[s_st + DeflateStream.state] = t0:32
            goto .ds_st_dyn_lens_rle

        .ds_dl_build_trees:
            // EOB symbol 256 must have non-zero code length
            a0 = s_st
            a0 += DeflateStream.lengths
            t0 = mem8[a0 + 256]
            if t0 == 0 then
                goto .ds_err
            end

            // Build & validate lit/len Huffman tree
            a0 = s_st
            a0 += DeflateStream.lit_huff
            a1 = s_st
            a1 += DeflateStream.lengths
            a2 = mem16[s_st + DeflateStream.hlit]
            addr_stack @a3, frame.offs
            invoke _huff_build
            if r0 == 0 then
                goto .ds_err
            end
            a0 = s_st
            a0 += DeflateStream.lit_huff
            a1 = 1                      // complete or single-symbol 1-bit
            invoke _ds_huff_validate
            if r0 == 0 then
                goto .ds_err
            end

            // Build & validate dist Huffman tree
            a0 = s_st
            a0 += DeflateStream.dist_huff
            a1 = s_st
            a1 += DeflateStream.lengths
            t0 = mem16[s_st + DeflateStream.hlit]
            a1 += t0
            a2 = mem16[s_st + DeflateStream.hdist]
            addr_stack @a3, frame.offs
            invoke _huff_build
            if r0 == 0 then
                goto .ds_err
            end
            a0 = s_st
            a0 += DeflateStream.dist_huff
            a1 = 2                      // complete, single-symbol 1-bit, or empty
            invoke _ds_huff_validate
            if r0 == 0 then
                goto .ds_err
            end
            if r0 == 2 then
                t0 = 0
                mem8[s_st + DeflateStream.has_dist_tree] = t0:32
            else
                t0 = 1
                mem8[s_st + DeflateStream.has_dist_tree] = t0:32
            end

            t0 = 0
            mem16[s_st + DeflateStream.hd_len] = t0:32
            t0 = _DS_ST_LIT_SYM
            mem32[s_st + DeflateStream.state] = t0:32
            goto .ds_st_lit_sym

        // ---- _DS_ST_DYN_LENS_RLE: read extra bits for RLE 16/17/18 ----
        .ds_st_dyn_lens_rle:
            t0 = mem8[s_st + DeflateStream.rle_sym]
            match t0
            when 16 then
                a3 = 2
            when 17 then
                a3 = 3
            else
                a3 = 7
            end
            a0 = s_st
            a1 = s_src
            a2 = s_src_end
            invoke _ds_read_bits
            s_src = r0
            if r1 <s 0 then
                goto .ds_need_in
            end
            a4 = r1
            t0 = mem8[s_st + DeflateStream.rle_sym]
            a2 = s_st
            a2 += DeflateStream.lengths
            a3 = mem16[s_st + DeflateStream.cl_idx]
            match t0
            when 16 then
                a4 += 3
                t1 = a3
                t1 -= 1
                a5 = mem8[a2 + t1]      // prev length
            when 17 then
                a5 = 0                  // repeat 0
                a4 += 3
            else
                a5 = 0                  // repeat 0
                a4 += 11
            end
            // Bounds check idx + rep <= hlit + hdist
            t0 = mem16[s_st + DeflateStream.hlit]
            t1 = mem16[s_st + DeflateStream.hdist]
            t0 += t1
            t1 = a3
            t1 += a4
            if t1 >u t0 then
                goto .ds_err
            end
            while a4 ~= 0 do
                mem8[a2 + a3] = a5:32
                a3 += 1
                a4 -= 1
            end
            mem16[s_st + DeflateStream.cl_idx] = a3:32
            t0 = _DS_ST_DYN_LENS_SYM
            mem32[s_st + DeflateStream.state] = t0:32
            goto .ds_st_dyn_lens_sym

        // ---- _DS_ST_LIT_SYM: decode next literal / EOB / match length ----
        .ds_st_lit_sym:
            a0 = s_st
            a1 = s_st
            a1 += DeflateStream.lit_huff
            a2 = s_src
            a3 = s_src_end
            invoke _ds_huff_decode
            s_src = r0
            if r1 <s 0 then
                t0 = -1
                if r1 == t0 then
                    goto .ds_need_in
                end
                goto .ds_err
            end
            if r1 <u 256 then
                if s_dst >=u s_dst_end then
                    mem8[s_st + DeflateStream.pending_lit] = r1:32
                    t0 = _DS_ST_LIT_EMIT
                    mem32[s_st + DeflateStream.state] = t0:32
                    goto .ds_need_out
                end
                mem8[s_dst] = r1:32
                s_dst += 1
                t0 = mem32[s_st + DeflateStream.win_pos]
                mem8[s_win + t0] = r1:32
                t0 += 1
                t0 &= DEFLATE_WINDOW_MASK
                mem32[s_st + DeflateStream.win_pos] = t0:32
                t0 = mem32[s_st + DeflateStream.win_filled]
                t1 = DEFLATE_WINDOW_BYTES
                if t0 <u t1 then
                    t0 += 1
                    mem32[s_st + DeflateStream.win_filled] = t0:32
                end
                goto .ds_st_lit_sym
            end
            if r1 == 256 then
                goto .ds_block_done
            end
            if r1 >u 285 then
                goto .ds_err
            end

            // Match length symbol (257..285): require non-empty dist tree
            t0 = mem8[s_st + DeflateStream.has_dist_tree]
            if t0 == 0 then
                goto .ds_err
            end
            r1 -= 257
            addr.near @a3, _len_base
            t0 = mem16[a3 + r1 * 2]
            mem16[s_st + DeflateStream.match_len] = t0:32
            addr.near @a3, _len_extra
            t1 = mem8[a3 + r1]
            if t1 ~= 0 then
                mem8[s_st + DeflateStream.extra_bits] = t1:32
                t0 = _DS_ST_LEN_EXTRA
                mem32[s_st + DeflateStream.state] = t0:32
                goto .ds_st_len_extra
            end
            t0 = _DS_ST_DIST_SYM
            mem32[s_st + DeflateStream.state] = t0:32
            goto .ds_st_dist_sym

        // ---- _DS_ST_LIT_EMIT: emit buffered literal when dst has space ----
        .ds_st_lit_emit:
            if s_dst >=u s_dst_end then
                goto .ds_need_out
            end
            a0 = mem8[s_st + DeflateStream.pending_lit]
            mem8[s_dst] = a0:32
            s_dst += 1
            t0 = mem32[s_st + DeflateStream.win_pos]
            mem8[s_win + t0] = a0:32
            t0 += 1
            t0 &= DEFLATE_WINDOW_MASK
            mem32[s_st + DeflateStream.win_pos] = t0:32
            t0 = mem32[s_st + DeflateStream.win_filled]
            t1 = DEFLATE_WINDOW_BYTES
            if t0 <u t1 then
                t0 += 1
                mem32[s_st + DeflateStream.win_filled] = t0:32
            end
            t0 = _DS_ST_LIT_SYM
            mem32[s_st + DeflateStream.state] = t0:32
            goto .ds_st_lit_sym

        // ---- _DS_ST_LEN_EXTRA: read extra bits for match length ----
        .ds_st_len_extra:
            a0 = s_st
            a1 = s_src
            a2 = s_src_end
            a3 = mem8[s_st + DeflateStream.extra_bits]
            invoke _ds_read_bits
            s_src = r0
            if r1 <s 0 then
                goto .ds_need_in
            end
            t0 = mem16[s_st + DeflateStream.match_len]
            t0 += r1
            mem16[s_st + DeflateStream.match_len] = t0:32
            t0 = _DS_ST_DIST_SYM
            mem32[s_st + DeflateStream.state] = t0:32
            goto .ds_st_dist_sym

        // ---- _DS_ST_DIST_SYM: decode distance Huffman symbol ----
        .ds_st_dist_sym:
            a0 = s_st
            a1 = s_st
            a1 += DeflateStream.dist_huff
            a2 = s_src
            a3 = s_src_end
            invoke _ds_huff_decode
            s_src = r0
            if r1 <s 0 then
                t0 = -1
                if r1 == t0 then
                    goto .ds_need_in
                end
                goto .ds_err
            end
            if r1 >u 29 then
                goto .ds_err
            end
            addr.near @a3, _dist_base
            t0 = mem16[a3 + r1 * 2]
            mem16[s_st + DeflateStream.match_dist] = t0:32
            addr.near @a3, _dist_extra
            t1 = mem8[a3 + r1]
            if t1 ~= 0 then
                mem8[s_st + DeflateStream.extra_bits] = t1:32
                t0 = _DS_ST_DIST_EXTRA
                mem32[s_st + DeflateStream.state] = t0:32
                goto .ds_st_dist_extra
            end
            // Validate distance <= min(win_filled, window_limit)
            a4 = mem32[s_st + DeflateStream.win_filled]
            a5 = mem32[s_st + DeflateStream.window_limit]
            if a5 <u a4 then
                a4 = a5
            end
            if t0 == 0 then
                goto .ds_err
            end
            if t0 >u a4 then
                goto .ds_err
            end
            t0 = _DS_ST_MATCH_COPY
            mem32[s_st + DeflateStream.state] = t0:32
            goto .ds_st_match_copy

        // ---- _DS_ST_DIST_EXTRA: read extra bits for match distance & validate ----
        .ds_st_dist_extra:
            a0 = s_st
            a1 = s_src
            a2 = s_src_end
            a3 = mem8[s_st + DeflateStream.extra_bits]
            invoke _ds_read_bits
            s_src = r0
            if r1 <s 0 then
                goto .ds_need_in
            end
            t0 = mem16[s_st + DeflateStream.match_dist]
            t0 += r1
            mem16[s_st + DeflateStream.match_dist] = t0:32
            // Validate 1 <= match_dist <= min(win_filled, window_limit)
            a4 = mem32[s_st + DeflateStream.win_filled]
            a5 = mem32[s_st + DeflateStream.window_limit]
            if a5 <u a4 then
                a4 = a5
            end
            if t0 == 0 then
                goto .ds_err
            end
            if t0 >u a4 then
                goto .ds_err
            end
            t0 = _DS_ST_MATCH_COPY
            mem32[s_st + DeflateStream.state] = t0:32
            goto .ds_st_match_copy

        // ---- _DS_ST_MATCH_COPY: emit match_len bytes from circular 32 KiB window ----
        .ds_st_match_copy:
            a0 = mem16[s_st + DeflateStream.match_len]
            a1 = mem16[s_st + DeflateStream.match_dist]
            a2 = mem32[s_st + DeflateStream.win_pos]
            a3 = mem32[s_st + DeflateStream.win_filled]
            a4 = DEFLATE_WINDOW_BYTES
            while a0 ~= 0 do
                if s_dst >=u s_dst_end then
                    mem16[s_st + DeflateStream.match_len] = a0:32
                    mem32[s_st + DeflateStream.win_pos] = a2:32
                    mem32[s_st + DeflateStream.win_filled] = a3:32
                    goto .ds_need_out
                end
                // Read before write so dist==1 (RLE) and dist==32768 both work
                t0 = a2
                t0 -= a1
                t0 &= DEFLATE_WINDOW_MASK
                t1 = mem8[s_win + t0]
                mem8[s_dst] = t1:32
                s_dst += 1
                mem8[s_win + a2] = t1:32
                a2 += 1
                a2 &= DEFLATE_WINDOW_MASK
                if a3 <u a4 then
                    a3 += 1
                end
                a0 -= 1
            end
            mem16[s_st + DeflateStream.match_len] = a0:32
            mem32[s_st + DeflateStream.win_pos] = a2:32
            mem32[s_st + DeflateStream.win_filled] = a3:32
            t0 = _DS_ST_LIT_SYM
            mem32[s_st + DeflateStream.state] = t0:32
            goto .ds_st_lit_sym

        // ---- Block Completion (after stored block or EOB sym 256) ----
        .ds_block_done:
            t0 = mem8[s_st + DeflateStream.bfinal]
            if t0 == 0 then
                // Non-final block: preserve bitbuf/bitcnt!
                t0 = _DS_ST_BLOCK_HDR
                mem32[s_st + DeflateStream.state] = t0:32
                goto .ds_st_block_hdr
            end
            // Final block: discard remaining <8 padding bits
            t0 = 0
            mem64[s_st + DeflateStream.bitbuf] = t0
            mem32[s_st + DeflateStream.bitcnt] = t0:32
            t1 = mem32[s_st + DeflateStream.mode]
            if t1 == 0 then
                t0 = _DS_ST_DONE
                mem32[s_st + DeflateStream.state] = t0:32
                t0 = DEFLATE_STREAM_DONE
                mem64[stack + frame.ret_status] = t0
                goto .ds_epilogue
            end
            // Zlib mode: read 4-byte BE Adler-32 trailer
            mem32[s_st + DeflateStream.hdr_acc] = t0:32
            mem32[s_st + DeflateStream.hdr_bytes] = t0:32
            t0 = _DS_ST_ZLIB_TRAILER
            mem32[s_st + DeflateStream.state] = t0:32
            goto .ds_st_zlib_trailer

        // ---- _DS_ST_ZLIB_TRAILER: 4-byte BE Adler-32 checksum ----
        .ds_st_zlib_trailer:
            a0 = mem32[s_st + DeflateStream.hdr_bytes]
            a1 = mem32[s_st + DeflateStream.hdr_acc]
            while a0 <u 4 do
                if s_src >=u s_src_end then
                    mem32[s_st + DeflateStream.hdr_bytes] = a0:32
                    mem32[s_st + DeflateStream.hdr_acc] = a1:32
                    goto .ds_need_in
                end
                t0 = mem8[s_src]
                s_src += 1
                a1:32 <<= 8
                a1:32 |= t0:32
                a0 += 1
            end
            mem32[s_st + DeflateStream.hdr_bytes] = a0:32
            mem32[s_st + DeflateStream.hdr_acc] = a1:32

            // Flush any unhashed bytes in dst[0..out_pos) into adler32 BEFORE comparing
            t0 = mem64[stack + frame.dst_base]
            t1 = s_dst
            t1 -= t0                    // out_pos
            a2 = mem64[stack + frame.dst_hashed]
            if t1 >u a2 then
                a0 = mem32[s_st + DeflateStream.adler32]
                a1 = t0
                a1 += a2
                a3 = t1
                a3 -= a2
                a2 = a3
                mem64[stack + frame.dst_hashed] = t1
                invoke adler32_update
                mem32[s_st + DeflateStream.adler32] = r0:32
            end

            t0 = mem32[s_st + DeflateStream.adler32]
            t1 = mem32[s_st + DeflateStream.hdr_acc]
            if t0:32 ~= t1:32 then
                goto .ds_err
            end
            t0 = _DS_ST_DONE
            mem32[s_st + DeflateStream.state] = t0:32
            t0 = DEFLATE_STREAM_DONE
            mem64[stack + frame.ret_status] = t0
            goto .ds_epilogue

        // ---- Return Paths ----
        .ds_arg_err:
            t0 = _DS_ST_ERR
            mem32[s_st + DeflateStream.state] = t0:32
            a5 = mem64[stack + frame.out_cons]
            if a5 ~= 0 then
                t0 = 0
                mem64[a5] = t0
            end
            r0 = 0
            r1 = DEFLATE_STREAM_ERR
            goto .ds_raw_ret

        .ds_need_in:
            t0 = DEFLATE_STREAM_NEED_IN
            mem64[stack + frame.ret_status] = t0
            goto .ds_epilogue

        .ds_need_out:
            t0 = DEFLATE_STREAM_NEED_OUT
            mem64[stack + frame.ret_status] = t0
            goto .ds_epilogue

        .ds_err:
            t0 = _DS_ST_ERR
            mem32[s_st + DeflateStream.state] = t0:32
            t0 = DEFLATE_STREAM_ERR
            mem64[stack + frame.ret_status] = t0

        .ds_epilogue:
            // Compute in_pos and out_pos, update totals and *out_consumed
            t0 = mem64[stack + frame.src_base]
            a2 = s_src
            a2 -= t0                    // in_pos
            t1 = mem64[s_st + DeflateStream.total_in]
            t1 += a2
            mem64[s_st + DeflateStream.total_in] = t1

            a5 = mem64[stack + frame.out_cons]
            if a5 ~= 0 then
                mem64[a5] = a2
            end

            t0 = mem64[stack + frame.dst_base]
            a3 = s_dst
            a3 -= t0                    // out_pos
            t1 = mem64[s_st + DeflateStream.total_out]
            t1 += a3
            mem64[s_st + DeflateStream.total_out] = t1

            // Update adler32 over any unhashed bytes in dst[0..out_pos) in zlib mode
            t1 = mem32[s_st + DeflateStream.mode]
            if t1 ~= 0 then
                a4 = mem64[stack + frame.dst_hashed]
                if a3 >u a4 then
                    a0 = mem32[s_st + DeflateStream.adler32]
                    a1 = t0
                    a1 += a4
                    a2 = a3
                    a2 -= a4
                    invoke adler32_update
                    mem32[s_st + DeflateStream.adler32] = r0:32
                end
            end

            t0 = mem64[stack + frame.dst_base]
            t1 = s_dst
            t1 -= t0                    // out_pos
            a0 = mem64[stack + frame.ret_status]
            t0 = a0
            r0 = t1
            r1 = t0

        .ds_raw_ret:
        end
        ret
    end

end
