// std/compress/zstd.asm — Layer 1: Freestanding Dual-Arch RFC 8878 Zstandard Codec
// Dependencies: none (100% freestanding, zero OS, zero heap, 0 bytes emitted on import)
// Portable dual-arch (`aapcs64`, `sysv_x64`), caller-owned scratch, zero writable globals.
// Regions: text (0 bytes emitted on import)
//
// Capabilities:
//   - Full dictionary-free bounded-window RFC 8878 decoder (`decompress`):
//     * Standard frames (0xFD2FB528), skippable frames (0x184D2A50..0x184D2A5F), concatenated frames
//     * Window_Descriptor (up to ZSTD_MAX_WINDOW_SZ = 8 MiB), Dictionary_ID check, FCS (0/1/2/4/8B)
//     * Raw, RLE, and Compressed blocks (<= min(window_size, 128 KiB))
//     * Raw, RLE, Compressed (1-stream & 4-stream Huffman), and Treeless literals
//     * Huffman weight decoding: FSE-compressed (interleaved 2-state) & direct 4-bit weights
//     * FSE Predefined, RLE, FSE-compressed (NCount), and Repeat sequence tables (LL, OF, ML)
//     * Exact repeat-offset state machine (incl. lit_len == 0 & raw_off == 3 -> rep1 - 1)
//     * XXH64(seed=0) low-32-bit Content_Checksum verification
//   - Metadata & sizing helpers: `content_size`, `compress_bound`

if_arch x86
    bits 64
end

// ---- Public Constants & Error Codes ----

ZSTD_MAGIC                 = 0xFD2FB528
ZSTD_SKIP_MAGIC_LO         = 0x184D2A50
ZSTD_SKIP_MAGIC_HI         = 0x184D2A5F

ZSTD_MAX_WINDOW_SZ         = 8388608        // 8 MiB advertised-window limit (covers libzstd levels 1..19 & RFC 9659)
ZSTD_MAX_BLOCK_SZ          = 131072         // 128 KiB RFC 8878 max block size

ZSTD_DECOMPRESS_SCRATCH_SZ = 147456         // 144 KiB caller-owned decoder scratch (8-byte aligned)
ZSTD_COMPRESS_SCRATCH_SZ   = 163840         // 160 KiB caller-owned encoder scratch (8-byte aligned)

ZSTD_OK                    = 0
ZSTD_SIZE_UNKNOWN          = 1              // returned by content_size when FCS absent
ZSTD_ERR_INVALID           = -1
ZSTD_ERR_CORRUPT           = -2
ZSTD_ERR_DST_TOO_SMALL     = -3
ZSTD_ERR_TRUNCATED         = -4
ZSTD_ERR_DICT              = -5
ZSTD_ERR_WINDOW            = -6
ZSTD_ERR_CHECKSUM          = -7

// ---- Decoder Scratch Layout (within ZSTD_DECOMPRESS_SCRATCH_SZ = 147456) ----
struct ZstdDecScratch, layout=c
    state:     u8[256]      // 0     ZstdDecState (144B) + pad to 256
    huff_tbl:  u16[2048]    // 256   4096B ({sym:u8, nb:u8})
    fse_ll:    u32[512]     // 4352  2048B ({sym:u8, nb:u8, base:u16})
    fse_ml:    u32[512]     // 6400  2048B
    fse_of:    u32[256]     // 8448  1024B
    fse_hw:    u32[64]      // 9472  256B
    huff_w:    u8[256]      // 9728  256B
    huff_rank: u16[16]      // 9984  32B
    fse_norm:  u16[64]      // 10016 128B (0xFFFF = -1)
    fse_next:  u16[64]      // 10144 128B
    _pad0:     u8[6112]     // 10272 pad to 16384
    lit_buf:   u8[131072]   // 16384 128 KiB
end
assert ZstdDecScratch.huff_tbl  == 256
assert ZstdDecScratch.fse_ll    == 4352
assert ZstdDecScratch.fse_ml    == 6400
assert ZstdDecScratch.fse_of    == 8448
assert ZstdDecScratch.fse_hw    == 9472
assert ZstdDecScratch.huff_w    == 9728
assert ZstdDecScratch.huff_rank == 9984
assert ZstdDecScratch.fse_norm  == 10016
assert ZstdDecScratch.fse_next  == 10144
assert ZstdDecScratch.lit_buf   == 16384
assert ZstdDecScratch.SIZE      == ZSTD_DECOMPRESS_SCRATCH_SZ

// ---- Encoder Scratch Layout (within ZSTD_COMPRESS_SCRATCH_SZ = 163840) ----
struct ZstdEncScratch, layout=c
    state:    u8[256]       // 0     ZstdEncState (40B) + pad to 256
    fse_ll:   u32[64]       // 256   256B predefined LL decoder table (log=6)
    fse_ml:   u32[64]       // 512   256B predefined ML decoder table (log=6)
    fse_of:   u32[32]       // 768   128B predefined OF decoder table (log=5)
    fse_next: u16[64]       // 896   128B temp for _zstd_fse_build
    _pad0:    u8[1024]      // 1024  pad to 2048
    hash:     u32[4096]     // 2048  16384B 4-byte match hash table
    lit_buf:  u8[65536]     // 18432 65536B block literals buffer
    seq_buf:  u64[8192]     // 83968 65536B block sequences buffer
end
assert ZstdEncScratch.fse_ll   == 256
assert ZstdEncScratch.fse_ml   == 512
assert ZstdEncScratch.fse_of   == 768
assert ZstdEncScratch.fse_next == 896
assert ZstdEncScratch.hash     == 2048
assert ZstdEncScratch.lit_buf  == 18432
assert ZstdEncScratch.seq_buf  == 83968
assert ZstdEncScratch.SIZE     == 149504

ZSTD_ENC_MAX_BLK           = 65535
ZSTD_ENC_MAX_SEQS          = 8192
ZSTD_ENC_HASH_SIZE         = 4096

// Encoder bitstream writer state (at offset 0 of encoder scratch, 40 bytes)
struct ZstdEncState, layout=c
    bw_cur:  u64                // +0  current output byte ptr
    bw_end:  u64                // +8  output budget limit
    bw_acc:  u64                // +16 LSB-first bit accumulator
    bw_bits: u64                // +24 number of valid bits in bw_acc (0..63)
    bw_err:  u64                // +32 1 if bw_cur exceeded bw_end
end

assert ZstdEncState.SIZE    == 40
assert ZstdEncState.bw_cur  == 0
assert ZstdEncState.bw_end  == 8
assert ZstdEncState.bw_acc  == 16
assert ZstdEncState.bw_bits == 24
assert ZstdEncState.bw_err  == 32

// ---- Decoder State Header (at offset 0 of decoder scratch, 144 bytes) ----

struct ZstdDecState, layout=c
    rep0:           u64         // +0   repeat offset 1 (init 1)
    rep1:           u64         // +8   repeat offset 2 (init 4)
    rep2:           u64         // +16  repeat offset 3 (init 8)
    window_size:    u64         // +24  frame window size
    block_max_size: u64         // +32  min(window_size, 131072)
    fcs:            u64         // +40  expected frame content size
    lit_ptr:        u64         // +48  current block literals pointer
    lit_len:        u64         // +56  current block regenerated literal count
    lit_pos:        u64         // +64  consumed literals cursor
    has_fcs:        u8          // +72
    has_csum:       u8          // +73
    has_huff:       u8          // +74
    huff_max_bits:  u8          // +75
    has_ll:         u8          // +76
    ll_log:         u8          // +77
    has_ml:         u8          // +78
    ml_log:         u8          // +79
    has_of:         u8          // +80
    of_log:         u8          // +81
    lit_is_rle:     u8          // +82
    lit_rle_byte:   u8          // +83
    _pad0:          u32         // +84
    frame_start:    u64         // +88  dst ptr where current frame started
    dst_base:       u64         // +96
    dst_cur:        u64         // +104
    dst_end:        u64         // +112
    rbit_base:      u64         // +120 active reverse bitstream base ptr
    rbit_rem:       u64         // +128 active reverse bitstream remaining useful bits
    out_log_tmp:    u64         // +136 scratch slot for FSE accuracy log return
end

assert ZstdDecState.SIZE        == 144
assert ZstdDecState.rep0        == 0
assert ZstdDecState.rep1        == 8
assert ZstdDecState.rep2        == 16
assert ZstdDecState.window_size == 24
assert ZstdDecState.lit_ptr     == 48
assert ZstdDecState.has_fcs     == 72
assert ZstdDecState.rbit_base   == 120
assert ZstdDecState.rbit_rem    == 128

// ---- Internal Leaf Helper Contracts ----

contract _zstd_shl
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract _zstd_shr
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract _zstd_highbit32
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

contract _zstd_xxh64
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end

contract _zstd_rbit_init
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

contract _zstd_rbit_read
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

contract _zstd_fse_build
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

contract _zstd_fse_read_ncount
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 160
    stack_net 0
end

contract _zstd_huff_read_tree
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 320
    stack_net 0
end

contract _zstd_huff_decode_1stream
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end

contract _zstd_decode_literals
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 480
    stack_net 0
end

contract _zstd_decode_sequences
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end

// ---- Public Routine Contracts ----

// hydro: function compress_bound(src_len: usize): usize
contract compress_bound
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function content_size(src: *const u8, src_len: usize): (u64, i64)
contract content_size
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, scratch: *u8): (usize, i64)
contract decompress
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 704
    stack_net 0
end

// Encoder internal helper contracts
contract _zstd_bw_put
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

contract _zstd_fse_enc_init
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _zstd_fse_enc_step
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 112
    stack_net 0
end

contract _zstd_ll_code
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _zstd_ml_code
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function compress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, scratch: *u8): (usize, i64)
contract compress
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 448
    stack_net 0
end

// ============================================================================
// Region: text (Layer 1 freestanding RFC 8878 Zstandard)
// ============================================================================

region text, align=16

// ---- Dual-Arch Variable Shift & Bit-Scan Leaf Helpers ----

_zstd_shl:
    do
        let val @ abi.arg0, cnt @ abi.arg1
        let res @ abi.ret0
        if_arch x86_64
            mov rax, rdi
            mov ecx, esi
            shl rax, cl
        elseif_arch aarch64
            lsl x0, x0, x1
        end
        ret
    end

_zstd_shr:
    do
        let val @ abi.arg0, cnt @ abi.arg1
        let res @ abi.ret0
        if_arch x86_64
            mov rax, rdi
            mov ecx, esi
            shr rax, cl
        elseif_arch aarch64
            lsr x0, x0, x1
        end
        ret
    end

// _zstd_highbit32(arg0=val:u32 > 0) -> ret0=0..31 (floor(log2(val)))
_zstd_highbit32:
    do
        let val @ abi.arg0
        let res @ abi.ret0
        let t0 @ abi.t0
        if_arch x86_64
            bsr eax, edi
        elseif_arch aarch64
            clz w0, w0
            mov w9, 31
            sub w0, w9, w0
        end
        ret
    end

// ---- XXH64(arg0=data, arg1=len, seed=0) -> ret0=u64 ----
// Exact XXH64 specification for RFC 8878 Content_Checksum (low 32 bits).
_zstd_xxh64:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let p_s @ abi.s0, end_s @ abi.s1, p1_s @ abi.s2, p2_s @ abi.s3, h_s @ abi.s4, len_s @ abi.s5

        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(v1: u64, v2: u64, v3: u64, v4: u64)
            p_s   = a0
            len_s = a1
            end_s = a0
            end_s += a1
            addr.near @a2, _zstd_xxh_primes
            p1_s = mem64[a2 + 0]            // P1
            p2_s = mem64[a2 + 8]            // P2

            if len_s >=u 32 then
                // v1 = P1 + P2, v2 = P2, v3 = 0, v4 = -P1
                a3 = p1_s
                a3 += p2_s                  // v1
                a4 = p2_s                   // v2
                a5 = 0                      // v3
                h_s = 0
                h_s -= p1_s                 // v4

                // Limit = end_s - 32
                t0 = end_s
                t0 -= 32
                mem64[stack + frame.v1] = t0 // reuse slot temporarily for limit
                while p_s <=u t0 do
                    // Lane 1
                    t1 = mem64[p_s + 0]
                    t1 *= p2_s
                    a3 += t1
                    t1 = a3
                    a3 <<= 31
                    t1 >>= 33
                    a3 |= t1
                    a3 *= p1_s
                    // Lane 2
                    t1 = mem64[p_s + 8]
                    t1 *= p2_s
                    a4 += t1
                    t1 = a4
                    a4 <<= 31
                    t1 >>= 33
                    a4 |= t1
                    a4 *= p1_s
                    // Lane 3
                    t1 = mem64[p_s + 16]
                    t1 *= p2_s
                    a5 += t1
                    t1 = a5
                    a5 <<= 31
                    t1 >>= 33
                    a5 |= t1
                    a5 *= p1_s
                    // Lane 4
                    t1 = mem64[p_s + 24]
                    t1 *= p2_s
                    h_s += t1
                    t1 = h_s
                    h_s <<= 31
                    t1 >>= 33
                    h_s |= t1
                    h_s *= p1_s

                    p_s += 32
                    t0 = mem64[stack + frame.v1]
                end

                mem64[stack + frame.v1] = a3
                mem64[stack + frame.v2] = a4
                mem64[stack + frame.v3] = a5
                mem64[stack + frame.v4] = h_s

                // h = rotl(v1, 1) + rotl(v2, 7) + rotl(v3, 12) + rotl(v4, 18)
                t0 = a3
                a3 <<= 1
                t0 >>= 63
                a3 |= t0

                t0 = a4
                a4 <<= 7
                t0 >>= 57
                a4 |= t0
                a3 += a4

                t0 = a5
                a5 <<= 12
                t0 >>= 52
                a5 |= t0
                a3 += a5

                t0 = h_s
                h_s <<= 18
                t0 >>= 46
                h_s |= t0
                h_s += a3

                // Merge round for each of v1..v4: h = (h ^ round(0, v)) * P1 + P4
                addr.near @a2, _zstd_xxh_primes
                a5 = mem64[a2 + 24]         // P4

                a4 = mem64[stack + frame.v1]
                a4 *= p2_s
                t0 = a4
                a4 <<= 31
                t0 >>= 33
                a4 |= t0
                a4 *= p1_s
                h_s ~= a4
                h_s *= p1_s
                h_s += a5

                a4 = mem64[stack + frame.v2]
                a4 *= p2_s
                t0 = a4
                a4 <<= 31
                t0 >>= 33
                a4 |= t0
                a4 *= p1_s
                h_s ~= a4
                h_s *= p1_s
                h_s += a5

                a4 = mem64[stack + frame.v3]
                a4 *= p2_s
                t0 = a4
                a4 <<= 31
                t0 >>= 33
                a4 |= t0
                a4 *= p1_s
                h_s ~= a4
                h_s *= p1_s
                h_s += a5

                a4 = mem64[stack + frame.v4]
                a4 *= p2_s
                t0 = a4
                a4 <<= 31
                t0 >>= 33
                a4 |= t0
                a4 *= p1_s
                h_s ~= a4
                h_s *= p1_s
                h_s += a5
            else
                // len < 32: h = P5
                h_s = mem64[a2 + 32]        // P5
            end

            // h += len
            h_s += len_s
            addr.near @a2, _zstd_xxh_primes
            a4 = mem64[a2 + 16]             // P3
            a5 = mem64[a2 + 24]             // P4

            // 8-byte tail chunks
            while p_s <u end_s do
                t0 = end_s
                t0 -= p_s
                if t0 <u 8 then
                    break
                end
                t1 = mem64[p_s]
                t1 *= p2_s
                t0 = t1
                t1 <<= 31
                t0 >>= 33
                t1 |= t0
                t1 *= p1_s
                h_s ~= t1
                t0 = h_s
                h_s <<= 27
                t0 >>= 37
                h_s |= t0
                h_s *= p1_s
                h_s += a5
                p_s += 8
            end

            // 4-byte tail chunk
            t0 = end_s
            t0 -= p_s
            if t0 >=u 4 then
                t1:32 = mem32[p_s]
                t1 *= p1_s
                h_s ~= t1
                t0 = h_s
                h_s <<= 23
                t0 >>= 41
                h_s |= t0
                h_s *= p2_s
                h_s += a4
                p_s += 4
            end

            // 1-byte tail chunks
            a3 = mem64[a2 + 32]             // P5
            while p_s <u end_s do
                t1 = mem8[p_s]
                t1 *= a3
                h_s ~= t1
                t0 = h_s
                h_s <<= 11
                t0 >>= 53
                h_s |= t0
                h_s *= p1_s
                p_s += 1
            end

            // Avalanche finalizer
            t0 = h_s
            t0 >>= 33
            h_s ~= t0
            h_s *= p2_s
            t0 = h_s
            t0 >>= 29
            h_s ~= t0
            h_s *= a4                       // P3
            t0 = h_s
            t0 >>= 32
            h_s ~= t0

            res = h_s
        end
        ret
    end

// ---- Reverse Bitstream Reader (100% Guard-Page Safe, Exact Bit Accounting) ----

// _zstd_rbit_init(arg0=scratch, arg1=src, arg2=src_len) -> ret0=0 ok / ZSTD_ERR_CORRUPT
_zstd_rbit_init:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let st_s @ abi.s0, len_s @ abi.s1

        if a2 == 0 then
            movi @res, ZSTD_ERR_CORRUPT
            ret
        end
        t0 = a2
        t0 -= 1
        t1 = mem8[a1 + t0]
        if t1 == 0 then
            movi @res, ZSTD_ERR_CORRUPT
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, align 16
            st_s  = a0
            len_s = a2
            mem64[st_s + ZstdDecState.rbit_base] = a1

            a0 = t1
            invoke _zstd_highbit32          // 0..7
            t0 = len_s
            t0 -= 1
            t0 <<= 3
            t0 += res
            mem64[st_s + ZstdDecState.rbit_rem] = t0
            res = ZSTD_OK
        end
        ret
    end

// _zstd_rbit_read(arg0=scratch, arg1=nbits:0..32) -> (ret0=val, ret1=1 ok / 0 underflow)
// Reads `nbits` from top of remaining reverse bitstream without ever touching bytes outside [base, base+len).
_zstd_rbit_read:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let nb_s @ abi.s0, bit_off @ abi.s1, acc_s @ abi.s2, base_s @ abi.s3, nbytes @ abi.s4

        if a1 == 0 then
            r0 = 0
            r1 = 1
            ret
        end
        t0 = mem64[a0 + ZstdDecState.rbit_rem]
        if a1 >u t0 then
            r0 = 0
            r1 = 0
            ret
        end
        t0 -= a1
        mem64[a0 + ZstdDecState.rbit_rem] = t0

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            nb_s = a1
            bit_off = t0
            bit_off &= 7
            t1 = t0
            t1 >>= 3                        // byte_idx
            base_s = mem64[a0 + ZstdDecState.rbit_base]
            base_s += t1

            // nbytes = (bit_off + nb + 7) >> 3  (1..5 bytes, all strictly inside stream!)
            nbytes = bit_off
            nbytes += nb_s
            nbytes += 7
            nbytes >>= 3

            // Assemble little-endian u64 from nbytes bytes
            acc_s = 0
            a4 = nbytes
            while a4 ~= 0 do
                a4 -= 1
                acc_s <<= 8
                t0 = mem8[base_s + a4]
                acc_s |= t0
            end

            // Shift right by bit_off and mask to nb_s bits
            a0 = acc_s
            a1 = bit_off
            invoke _zstd_shr
            acc_s = r0

            a0 = 1
            a1 = nb_s
            invoke _zstd_shl
            r0 -= 1
            r0 &= acc_s
            r1 = 1
        end
        ret
    end

// ---- FSE Table Builder (RFC 8878 §4.1.1) ----
// _zstd_fse_build(arg0=norm_u16*, arg1=max_sym, arg2=acc_log, arg3=table_u32*, arg4=next_u16*) -> ret0=0 ok / ZSTD_ERR_CORRUPT
// Each table entry u32 = sym:u8 | (nb_bits:u8 << 8) | (baseline:u16 << 16).
_zstd_fse_build:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let norm_s @ abi.s0, tbl_s @ abi.s1, nxt_s @ abi.s2, tsz_s @ abi.s3, hi_s @ abi.s4, sym_s @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(msym: u64, log_v: u64, mask: u64, step: u64, pos: u64), align 16
            norm_s = a0
            mem64[stack + frame.msym]  = a1
            mem64[stack + frame.log_v] = a2
            tbl_s  = a3
            nxt_s  = a4

            // table_size = 1 << acc_log
            a0 = 1
            a1 = a2
            invoke _zstd_shl
            tsz_s = res
            t0 = tsz_s
            t0 -= 1
            mem64[stack + frame.mask] = t0
            hi_s = tsz_s                    // exclusive high threshold

            // step = (table_size >> 1) + (table_size >> 3) + 3
            t0 = tsz_s
            t0 >>= 1
            t1 = tsz_s
            t1 >>= 3
            t0 += t1
            t0 += 3
            mem64[stack + frame.step] = t0

            // Pass 1: place -1 (0xFFFF) symbols at top of table (--hi_s) and init next[s]
            sym_s = 0
            a5 = mem64[stack + frame.msym]
            while sym_s <=u a5 do
                t0 = sym_s
                t0 <<= 1
                t1 = mem16[norm_s + t0]
                movi @a4, 0xFFFF
                if t1 == a4 then
                    if hi_s == 0 then
                        movi @res, ZSTD_ERR_CORRUPT
                        goto .fb_done
                    end
                    hi_s -= 1
                    t1 = hi_s
                    t1 <<= 2
                    mem8[tbl_s + t1] = sym_s
                    t1 = 1
                    mem16[nxt_s + t0] = t1
                else
                    mem16[nxt_s + t0] = t1
                end
                sym_s += 1
            end

            // Pass 2: spread positive-count symbols across [0..hi_s)
            t0 = 0
            mem64[stack + frame.pos] = t0
            sym_s = 0
            a5 = mem64[stack + frame.msym]
            while sym_s <=u a5 do
                t0 = sym_s
                t0 <<= 1
                a3 = mem16[norm_s + t0]
                movi @t1, 0xFFFF
                if a3 ~= t1 then
                    while a3 ~= 0 do
                        a2 = mem64[stack + frame.pos]
                        t0 = a2
                        t0 <<= 2
                        mem8[tbl_s + t0] = sym_s
                        t0 = mem64[stack + frame.step]
                        t1 = mem64[stack + frame.mask]
                        a2 += t0
                        a2 &= t1
                        while a2 >=u hi_s do
                            a2 += t0
                            a2 &= t1
                        end
                        mem64[stack + frame.pos] = a2
                        a3 -= 1
                    end
                end
                sym_s += 1
            end

            // Verify spread wrapped cleanly back to 0 (if hi_s > 0)
            if hi_s ~= 0 then
                t0 = mem64[stack + frame.pos]
                if t0 ~= 0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .fb_done
                end
            end

            // Pass 3: compute (nb_bits, baseline) for each state u = 0..tsz_s-1
            sym_s = 0
            while sym_s <u tsz_s do
                t0 = sym_s
                t0 <<= 2
                a3 = mem8[tbl_s + t0]       // s = table[u].sym
                mem64[stack + frame.pos] = a3 // preserve s across _zstd_shl (clobbers a3!)
                t1 = a3
                t1 <<= 1
                a4 = mem16[nxt_s + t1]      // ns = next[s]++
                a5 = a4
                a5 += 1
                mem16[nxt_s + t1] = a5

                // nb_bits = acc_log - highbit32(ns)
                a0 = a4
                invoke _zstd_highbit32
                a5 = mem64[stack + frame.log_v]
                a5 -= res                   // nb_bits

                // baseline = (ns << nb_bits) - table_size
                a0 = a4
                a1 = a5
                invoke _zstd_shl
                res -= tsz_s                // baseline (fits u16)

                // Pack entry: sym | (nb_bits << 8) | (baseline << 16)
                res <<= 16
                t0 = a5
                t0 <<= 8
                res |= t0
                t1 = mem64[stack + frame.pos]
                res |= t1
                t0 = sym_s
                t0 <<= 2
                mem32[tbl_s + t0] = res:32

                sym_s += 1
            end

            res = ZSTD_OK
        .fb_done:
        end
        ret
    end

// ---- FSE NCount Header Reader (RFC 8878 §4.1.1, forward LSB-first bitstream) ----
// _zstd_fse_read_ncount(arg0=src, arg1=src_end, arg2=norm_u16*, arg3=max_sym, arg4=max_log, arg5=out_log_u64*)
// Returns bytes consumed (>0) or negative ZSTD_ERR_*.
_zstd_fse_read_ncount:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let src_s @ abi.s0, end_s @ abi.s1, norm_s @ abi.s2, bpos_s @ abi.s3, rem_s @ abi.s4, sym_s @ abi.s5

        if a0 >=u a1 then
            movi @res, ZSTD_ERR_TRUNCATED
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(msym: u64, mlog: u64, out_lp: u64, thr: u64, bcnt: u64, prev0: u64, tot_bits: u64, acc_log: u64, max_v: u64, nz_cnt: u64), align 16
            src_s  = a0
            end_s  = a1
            norm_s = a2
            mem64[stack + frame.msym]   = a3
            mem64[stack + frame.mlog]   = a4
            mem64[stack + frame.out_lp] = a5

            t0 = end_s
            t0 -= src_s
            t0 <<= 3
            mem64[stack + frame.tot_bits] = t0

            // Zero norm[0..max_sym]
            t0 = 0
            t1 = 0
            while t0 <=u a3 do
                a4 = t0
                a4 <<= 1
                mem16[norm_s + a4] = t1
                t0 += 1
            end

            // First 4 bits = accuracy_log - 5
            t0 = mem8[src_s]
            t0 &= 0x0f
            t0 += 5
            t1 = mem64[stack + frame.mlog]
            if t0 >u t1 then
                movi @res, ZSTD_ERR_CORRUPT
                goto .nc_done
            end
            mem64[stack + frame.acc_log] = t0
            a5 = mem64[stack + frame.out_lp]
            mem64[a5] = t0

            bpos_s = 4
            a0 = 1
            a1 = t0
            invoke _zstd_shl
            mem64[stack + frame.thr] = res      // threshold = 1 << acc_log
            rem_s = res
            rem_s += 1                          // remaining = (1 << acc_log) + 1
            t0 = mem64[stack + frame.acc_log]
            t0 += 1
            mem64[stack + frame.bcnt] = t0      // bit_count = acc_log + 1
            t0 = 0
            mem64[stack + frame.prev0]  = t0
            mem64[stack + frame.nz_cnt] = t0
            sym_s = 0

            while rem_s >u 1 do
                t0 = mem64[stack + frame.msym]
                if sym_s >u t0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .nc_done
                end

                // Handle chained 2-bit zero repeats if prev0 == 1
                t0 = mem64[stack + frame.prev0]
                if t0 ~= 0 then
                    while t0 ~= 0 do
                        // Peek 2 bits at bpos_s (bounded zero-padded)
                        a2 = bpos_s
                        a2 >>= 3
                        a3 = bpos_s
                        a3 &= 7
                        a4 = 0
                        t1 = src_s
                        t1 += a2
                        if t1 <u end_s then
                            a4 = mem8[t1]
                            t1 += 1
                            if t1 <u end_s then
                                a5 = mem8[t1]
                                a5 <<= 8
                                a4 |= a5
                            end
                        end
                        a0 = a4
                        a1 = a3
                        invoke _zstd_shr
                        res &= 3
                        bpos_s += 2
                        if res == 3 then
                            sym_s += 3
                            t1 = mem64[stack + frame.msym]
                            t1 += 1
                            if sym_s >u t1 then
                                movi @res, ZSTD_ERR_CORRUPT
                                goto .nc_done
                            end
                        else
                            sym_s += res
                            t1 = mem64[stack + frame.msym]
                            t1 += 1
                            if sym_s >u t1 then
                                movi @res, ZSTD_ERR_CORRUPT
                                goto .nc_done
                            end
                            break
                        end
                    end
                    t0 = 0
                    mem64[stack + frame.prev0] = t0
                    t1 = mem64[stack + frame.msym]
                    if sym_s >u t1 then
                        movi @res, ZSTD_ERR_CORRUPT
                        goto .nc_done
                    end
                end

                // Load 32-bit window at bpos_s (up to 4 bytes, zero-padded past end_s)
                a2 = bpos_s
                a2 >>= 3
                a3 = bpos_s
                a3 &= 7
                a4 = 0
                a5 = 4
                while a5 ~= 0 do
                    a5 -= 1
                    a4 <<= 8
                    t1 = src_s
                    t1 += a2
                    t1 += a5
                    if t1 <u end_s then
                        t0 = mem8[t1]
                        a4 |= t0
                    end
                end
                a0 = a4
                a1 = a3
                invoke _zstd_shr
                a4 = res                        // window aligned to bit 0

                // max_v = 2 * thr - 1 - rem_s
                t0 = mem64[stack + frame.thr]
                t0 <<= 1
                t0 -= 1
                t0 -= rem_s
                mem64[stack + frame.max_v] = t0

                // small = window & ((1 << (bcnt - 1)) - 1)
                a0 = 1
                a1 = mem64[stack + frame.bcnt]
                a1 -= 1
                invoke _zstd_shl
                res -= 1
                a3 = a4
                a3 &= res                       // small

                t0 = mem64[stack + frame.max_v]
                if a3 <u t0 then
                    t1 = mem64[stack + frame.bcnt]
                    t1 -= 1
                    bpos_s += t1
                    a2 = a3                     // raw = small
                else
                    t1 = mem64[stack + frame.bcnt]
                    bpos_s += t1
                    a0 = 1
                    a1 = t1
                    invoke _zstd_shl
                    res -= 1
                    a2 = a4
                    a2 &= res                   // full
                    t0 = mem64[stack + frame.thr]
                    if a2 >=u t0 then
                        t1 = mem64[stack + frame.max_v]
                        a2 -= t1
                    end
                end

                // Check bit budget not exceeded
                t0 = mem64[stack + frame.tot_bits]
                if bpos_s >u t0 then
                    movi @res, ZSTD_ERR_TRUNCATED
                    goto .nc_done
                end

                // count = raw - 1
                if a2 == 0 then
                    // count = -1 (0xFFFF)
                    movi @t0, 0xFFFF
                    t1 = sym_s
                    t1 <<= 1
                    mem16[norm_s + t1] = t0
                    rem_s -= 1
                    t0 = mem64[stack + frame.nz_cnt]
                    t0 += 1
                    mem64[stack + frame.nz_cnt] = t0
                elseif a2 == 1 then
                    // count = 0
                    t0 = 1
                    mem64[stack + frame.prev0] = t0
                else
                    // count = a2 - 1 > 0
                    a2 -= 1
                    if a2 >=u rem_s then
                        movi @res, ZSTD_ERR_CORRUPT
                        goto .nc_done
                    end
                    t1 = sym_s
                    t1 <<= 1
                    mem16[norm_s + t1] = a2
                    rem_s -= a2
                    t0 = mem64[stack + frame.nz_cnt]
                    t0 += 1
                    mem64[stack + frame.nz_cnt] = t0
                end
                sym_s += 1

                // Renormalize threshold & bit_count
                t0 = mem64[stack + frame.thr]
                while rem_s <u t0 do
                    t1 = mem64[stack + frame.bcnt]
                    t1 -= 1
                    mem64[stack + frame.bcnt] = t1
                    t0 >>= 1
                    mem64[stack + frame.thr] = t0
                end
            end

            if rem_s ~= 1 then
                movi @res, ZSTD_ERR_CORRUPT
                goto .nc_done
            end
            t0 = mem64[stack + frame.nz_cnt]
            if t0 <u 2 then
                movi @res, ZSTD_ERR_CORRUPT
                goto .nc_done
            end

            // Bytes consumed = (bpos_s + 7) >> 3
            res = bpos_s
            res += 7
            res >>= 3
            t0 = end_s
            t0 -= src_s
            if res >u t0 then
                movi @res, ZSTD_ERR_TRUNCATED
            end
        .nc_done:
        end
        ret
    end

// ---- Huffman Tree Reader & Flat 2048-Entry Table Builder (RFC 8878 §4.2.1) ----
// _zstd_huff_read_tree(arg0=src, arg1=src_end, arg2=scratch) -> ret0=bytes_consumed (>0) or ZSTD_ERR_*
_zstd_huff_read_tree:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0, ok @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let src_s @ abi.s0, end_s @ abi.s1, sc_s @ abi.s2, nw_s @ abi.s3, st1_s @ abi.s4, st2_s @ abi.s5

        if a0 >=u a1 then
            movi @res, ZSTD_ERR_TRUNCATED
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(hdr_b: u64, consumed: u64, sum_w: u64, max_b: u64, rank_idx: u64), align 16
            src_s = a0
            end_s = a1
            sc_s  = a2

            t0 = mem8[src_s]
            mem64[stack + frame.hdr_b] = t0

            if t0 >=u 128 then
                // Direct 4-bit weights: num_weights = hdr_b - 127, bytes = 1 + (num_weights + 1) / 2
                nw_s = t0
                nw_s -= 127
                t1 = nw_s
                t1 += 1
                t1 >>= 1
                t1 += 1
                mem64[stack + frame.consumed] = t1
                t0 = end_s
                t0 -= src_s
                if t1 >u t0 then
                    movi @res, ZSTD_ERR_TRUNCATED
                    goto .ht_done
                end

                movi @a4, ZstdDecScratch.huff_w
                a4 += sc_s
                a3 = 0
                while a3 <u nw_s do
                    t0 = a3
                    t0 >>= 1
                    t0 += 1
                    t1 = mem8[src_s + t0]
                    t0 = a3
                    t0 &= 1
                    if t0 == 0 then
                        t1 >>= 4
                    else
                        t1 &= 0x0f
                    end
                    if t1 >u 11 then
                        movi @res, ZSTD_ERR_CORRUPT
                        goto .ht_done
                    end
                    mem8[a4 + a3] = t1
                    a3 += 1
                end
            else
                // FSE-compressed Huffman weights: hdr_b = compressed payload size (1..127)
                if t0 == 0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ht_done
                end
                t1 = t0
                t1 += 1
                mem64[stack + frame.consumed] = t1
                a3 = end_s
                a3 -= src_s
                if t1 >u a3 then
                    movi @res, ZSTD_ERR_TRUNCATED
                    goto .ht_done
                end

                // Parse NCount header for Huffman weights (max_sym=12, max_log=6)
                a0 = src_s
                a0 += 1
                a1 = src_s
                a1 += t1                        // payload_end
                movi @a2, ZstdDecScratch.fse_norm
                a2 += sc_s
                a3 = 12
                a4 = 6
                a5 = sc_s
                a5 += ZstdDecState.out_log_tmp
                invoke _zstd_fse_read_ncount
                if res <s 0 then
                    goto .ht_done
                end
                st1_s = res                     // ncount_bytes

                // Build FSE table for weights in ZstdDecScratch.fse_hw
                movi @a0, ZstdDecScratch.fse_norm
                a0 += sc_s
                a1 = 12
                a2 = mem64[sc_s + ZstdDecState.out_log_tmp]
                movi @a3, ZstdDecScratch.fse_hw
                a3 += sc_s
                movi @a4, ZstdDecScratch.fse_next
                a4 += sc_s
                invoke _zstd_fse_build
                if res <s 0 then
                    goto .ht_done
                end

                // Initialize reverse bitstream over payload[ncount_bytes .. hdr_b)
                t0 = mem64[stack + frame.hdr_b]
                if st1_s >=u t0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ht_done
                end
                a0 = sc_s
                a1 = src_s
                a1 += 1
                a1 += st1_s
                a2 = t0
                a2 -= st1_s
                invoke _zstd_rbit_init
                if res <s 0 then
                    goto .ht_done
                end

                // Read 2 initial FSE states: even (st1_s), then odd (st2_s)
                a0 = sc_s
                a1 = mem64[sc_s + ZstdDecState.out_log_tmp]
                invoke _zstd_rbit_read
                if ok == 0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ht_done
                end
                st1_s = res

                a0 = sc_s
                a1 = mem64[sc_s + ZstdDecState.out_log_tmp]
                invoke _zstd_rbit_read
                if ok == 0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ht_done
                end
                st2_s = res

                // Interleaved 2-state FSE decoding with exact RFC 8878 overflow termination!
                nw_s = 0
                while nw_s <=u 255 do
                    if nw_s >=u 255 then
                        movi @res, ZSTD_ERR_CORRUPT
                        goto .ht_done
                    end
                    movi @a3, ZstdDecScratch.fse_hw
                    a3 += sc_s
                    t0 = st1_s
                    t0 <<= 2
                    a4:32 = mem32[a3 + t0]
                    t0 = a4
                    t0 &= 0xff                  // sym1
                    if t0 >u 11 then
                        movi @res, ZSTD_ERR_CORRUPT
                        goto .ht_done
                    end
                    movi @a5, ZstdDecScratch.huff_w
                    a5 += sc_s
                    mem8[a5 + nw_s] = t0
                    nw_s += 1

                    a1 = a4
                    a1 >>= 8
                    a1 &= 0xff                  // nb1
                    t1 = mem64[sc_s + ZstdDecState.rbit_rem]
                    if a1 >u t1 then
                        // Overflow on state 1 -> emit state 2's current symbol and stop!
                        if nw_s >=u 255 then
                            movi @res, ZSTD_ERR_CORRUPT
                            goto .ht_done
                        end
                        t0 = st2_s
                        t0 <<= 2
                        a4:32 = mem32[a3 + t0]
                        t0 = a4
                        t0 &= 0xff
                        if t0 >u 11 then
                            movi @res, ZSTD_ERR_CORRUPT
                            goto .ht_done
                        end
                        mem8[a5 + nw_s] = t0
                        nw_s += 1
                        break
                    end
                    // Update state 1
                    st1_s = a4
                    st1_s >>= 16                // base1
                    a0 = sc_s
                    invoke _zstd_rbit_read
                    st1_s += res

                    // Now state 2
                    if nw_s >=u 255 then
                        movi @res, ZSTD_ERR_CORRUPT
                        goto .ht_done
                    end
                    movi @a3, ZstdDecScratch.fse_hw
                    a3 += sc_s
                    t0 = st2_s
                    t0 <<= 2
                    a4:32 = mem32[a3 + t0]
                    t0 = a4
                    t0 &= 0xff                  // sym2
                    if t0 >u 11 then
                        movi @res, ZSTD_ERR_CORRUPT
                        goto .ht_done
                    end
                    movi @a5, ZstdDecScratch.huff_w
                    a5 += sc_s
                    mem8[a5 + nw_s] = t0
                    nw_s += 1

                    a1 = a4
                    a1 >>= 8
                    a1 &= 0xff                  // nb2
                    t1 = mem64[sc_s + ZstdDecState.rbit_rem]
                    if a1 >u t1 then
                        // Overflow on state 2 -> emit state 1's current symbol and stop!
                        if nw_s >=u 255 then
                            movi @res, ZSTD_ERR_CORRUPT
                            goto .ht_done
                        end
                        t0 = st1_s
                        t0 <<= 2
                        a4:32 = mem32[a3 + t0]
                        t0 = a4
                        t0 &= 0xff
                        if t0 >u 11 then
                            movi @res, ZSTD_ERR_CORRUPT
                            goto .ht_done
                        end
                        mem8[a5 + nw_s] = t0
                        nw_s += 1
                        break
                    end
                    st2_s = a4
                    st2_s >>= 16
                    a0 = sc_s
                    invoke _zstd_rbit_read
                    st2_s += res
                end
            end

            // Compute weight_sum = sum(1 << (w[i] - 1)) for w[i] > 0, and rank histogram
            movi @a4, ZstdDecScratch.huff_rank
            a4 += sc_s
            t0 = 0
            t1 = 0
            while t0 <u 16 do
                a3 = t0
                a3 <<= 1
                mem16[a4 + a3] = t1
                t0 += 1
            end

            st1_s = 0                           // sum_w
            st2_s = 0                           // idx
            while st2_s <u nw_s do
                movi @a5, ZstdDecScratch.huff_w
                a5 += sc_s
                a3 = mem8[a5 + st2_s]
                if a3 ~= 0 then
                    movi @a4, ZstdDecScratch.huff_rank
                    a4 += sc_s
                    t0 = a3
                    t0 <<= 1
                    t1 = mem16[a4 + t0]
                    t1 += 1
                    mem16[a4 + t0] = t1

                    a0 = 1
                    a1 = a3
                    a1 -= 1
                    invoke _zstd_shl
                    st1_s += res
                end
                st2_s += 1
            end

            if st1_s == 0 then
                movi @res, ZSTD_ERR_CORRUPT
                goto .ht_done
            end

            // max_bits = floor(log2(sum_w)) + 1; require max_bits <= 11
            a0 = st1_s
            invoke _zstd_highbit32
            res += 1
            if res >u 11 then
                movi @res, ZSTD_ERR_CORRUPT
                goto .ht_done
            end
            mem64[stack + frame.max_b] = res

            // leftover = (1 << max_bits) - sum_w; MUST be a positive power of 2!
            a1 = res
            a0 = 1
            invoke _zstd_shl
            res -= st1_s
            if res == 0 then
                movi @res, ZSTD_ERR_CORRUPT
                goto .ht_done
            end
            t0 = res
            t0 -= 1
            t0 &= res
            if t0 ~= 0 then
                movi @res, ZSTD_ERR_CORRUPT
                goto .ht_done
            end

            // Implied last weight = highbit32(leftover) + 1
            a0 := res
            invoke _zstd_highbit32
            res += 1
            movi @a5, ZstdDecScratch.huff_w
            a5 += sc_s
            mem8[a5 + nw_s] = res
            nw_s += 1

            // Increment rank[last_w], verify rank[1] >= 2 and even!
            movi @a4, ZstdDecScratch.huff_rank
            a4 += sc_s
            t0 = res
            t0 <<= 1
            t1 = mem16[a4 + t0]
            t1 += 1
            mem16[a4 + t0] = t1

            t0 = mem16[a4 + 2]                  // rank[1]
            if t0 <u 2 then
                movi @res, ZSTD_ERR_CORRUPT
                goto .ht_done
            end
            t1 = t0
            t1 &= 1
            if t1 ~= 0 then
                movi @res, ZSTD_ERR_CORRUPT
                goto .ht_done
            end

            // Fill flat 2^max_b Huffman lookup table in ascending weight order (w = 1..max_b)!
            st1_s = 0                           // table write cursor
            st2_s = 1                           // weight w = 1..max_b
            while st2_s <=u 11 do
                t0 = mem64[stack + frame.max_b]
                if st2_s >u t0 then
                    break
                end
                // nb_bits = max_b + 1 - w; rep_cnt = 1 << (w - 1)
                a0 = 1
                a1 = st2_s
                a1 -= 1
                invoke _zstd_shl
                mem64[stack + frame.sum_w] = res    // rep_cnt

                t0 = mem64[stack + frame.max_b]
                t0 += 1
                t0 -= st2_s
                t0 <<= 8
                mem64[stack + frame.rank_idx] = t0  // nb_bits << 8

                // Scan symbols 0..nw_s-1 matching weight st2_s
                a3 = 0
                while a3 <u nw_s do
                    movi @a5, ZstdDecScratch.huff_w
                    a5 += sc_s
                    t0 = mem8[a5 + a3]
                    if t0 == st2_s then
                        // entry u16 = sym | (nb_bits << 8)
                        a4 = mem64[stack + frame.rank_idx]
                        a4 |= a3
                        a5 = mem64[stack + frame.sum_w]
                        movi @a2, ZstdDecScratch.huff_tbl
                        a2 += sc_s
                        while a5 ~= 0 do
                            t0 = st1_s
                            t0 <<= 1
                            mem16[a2 + t0] = a4
                            st1_s += 1
                            a5 -= 1
                        end
                    end
                    a3 += 1
                end
                st2_s += 1
            end

            t0 = mem64[stack + frame.max_b]
            mem8[sc_s + ZstdDecState.huff_max_bits] = t0
            t0 = 1
            mem8[sc_s + ZstdDecState.has_huff] = t0
            res = mem64[stack + frame.consumed]
        .ht_done:
        end
        ret
    end

// ---- Single Huffman Reverse Stream Decoder ----
// _zstd_huff_decode_1stream(arg0=scratch, arg1=src, arg2=src_len, arg3=dst, arg4=expected_regen) -> ret0=0 ok / ZSTD_ERR_*
_zstd_huff_decode_1stream:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0, ok @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let sc_s @ abi.s0, dst_s @ abi.s1, exp_s @ abi.s2, out_s @ abi.s3, mb_s @ abi.s4, htbl_s @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(avail: u64, saved_rem: u64), align 16
            sc_s  = a0
            dst_s = a3
            exp_s = a4
            out_s = 0
            mb_s = mem8[sc_s + ZstdDecState.huff_max_bits]
            movi @htbl_s, ZstdDecScratch.huff_tbl
            htbl_s += sc_s

            // Init reverse bitstream (a0=sc, a1=src, a2=src_len)
            invoke _zstd_rbit_init
            if res <s 0 then
                goto .hd_done
            end

            while out_s <u exp_s do
                t0 = mem64[sc_s + ZstdDecState.rbit_rem]
                if t0 == 0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .hd_done
                end
                mem64[stack + frame.saved_rem] = t0
                if t0 >=u mb_s then
                    t1 = mb_s
                else
                    t1 = t0
                end
                mem64[stack + frame.avail] = t1

                // Peek `avail` bits (temporarily consume then restore rbit_rem)
                a0 = sc_s
                a1 = t1
                invoke _zstd_rbit_read
                t0 = mem64[stack + frame.saved_rem]
                mem64[sc_s + ZstdDecState.rbit_rem] = t0

                // Zero-fill LOW side of lookup index if avail < max_bits
                a1 = mb_s
                t1 = mem64[stack + frame.avail]
                a1 -= t1
                if a1 ~= 0 then
                    a0 := res
                    invoke _zstd_shl
                end

                // Look up (sym, nb_bits)
                t0 = res
                t0 <<= 1
                t1 = mem16[htbl_s + t0]
                a2 = t1
                a2 &= 0xff                      // sym
                t1 >>= 8                        // nb_bits

                t0 = mem64[stack + frame.saved_rem]
                if t1 == 0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .hd_done
                end
                if t1 >u t0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .hd_done
                end
                t0 -= t1
                mem64[sc_s + ZstdDecState.rbit_rem] = t0
                mem8[dst_s + out_s] = a2
                out_s += 1
            end

            // Require exact bitstream exhaustion (bits_rem == 0)!
            t0 = mem64[sc_s + ZstdDecState.rbit_rem]
            if t0 ~= 0 then
                movi @res, ZSTD_ERR_CORRUPT
            else
                res = ZSTD_OK
            end
        .hd_done:
        end
        ret
    end

// ---- Literals Section Decoder (RFC 8878 §3.1.1.3.1) ----
// _zstd_decode_literals(arg0=src, arg1=src_end, arg2=scratch) -> ret0=bytes_consumed (>0) or ZSTD_ERR_*
_zstd_decode_literals:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let src_s @ abi.s0, end_s @ abi.s1, sc_s @ abi.s2, ltype_s @ abi.s3, reg_s @ abi.s4, cmp_s @ abi.s5

        if a0 >=u a1 then
            movi @res, ZSTD_ERR_TRUNCATED
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(hdr_sz: u64, nstr: u64, tree_sz: u64, s_ptr: u64, s_rem: u64, c1: u64, c2: u64, c3: u64, q_sz: u64), align 16
            src_s = a0
            end_s = a1
            sc_s  = a2

            t0 = mem8[src_s]
            ltype_s = t0
            ltype_s &= 3                    // Literals_Block_Type (0..3)
            a3 = t0
            a3 >>= 2
            a3 &= 3                         // Size_Format (0..3)

            a4 = end_s
            a4 -= src_s                     // avail bytes

            if ltype_s <=u 1 then
                // ---- Raw (0) or RLE (1) Literals ----
                match a3
                when 0, 2 then
                    // Size_Format 0 or 2: 1-byte header, size = b0 >> 3 (5 bits)
                    reg_s = t0
                    reg_s >>= 3
                    t1 = 1
                when 1 then
                    // 2-byte header (12 bits)
                    if a4 <u 2 then
                        movi @res, ZSTD_ERR_TRUNCATED
                        goto .dl_done
                    end
                    reg_s = mem8[src_s + 1]
                    reg_s <<= 4
                    t0 >>= 4
                    reg_s |= t0
                    t1 = 2
                else
                    // 3-byte header (20 bits)
                    if a4 <u 3 then
                        movi @res, ZSTD_ERR_TRUNCATED
                        goto .dl_done
                    end
                    reg_s = mem8[src_s + 2]
                    reg_s <<= 12
                    t1 = mem8[src_s + 1]
                    t1 <<= 4
                    reg_s |= t1
                    t0 >>= 4
                    reg_s |= t0
                    t1 = 3
                end

                t0 = mem64[sc_s + ZstdDecState.block_max_size]
                if reg_s >u t0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .dl_done
                end

                if ltype_s == 0 then
                    // Raw literals: zero-copy pointer into src!
                    t0 = t1
                    t0 += reg_s
                    if t0 >u a4 then
                        movi @res, ZSTD_ERR_TRUNCATED
                        goto .dl_done
                    end
                    a0 = src_s
                    a0 += t1
                    mem64[sc_s + ZstdDecState.lit_ptr] = a0
                    mem64[sc_s + ZstdDecState.lit_len] = reg_s
                    a0 = 0
                    mem64[sc_s + ZstdDecState.lit_pos] = a0
                    mem8[sc_s + ZstdDecState.lit_is_rle] = a0
                    res = t0
                else
                    // RLE literals: 1 payload byte, zero-copy!
                    t0 = t1
                    t0 += 1
                    if t0 >u a4 then
                        movi @res, ZSTD_ERR_TRUNCATED
                        goto .dl_done
                    end
                    a0 = mem8[src_s + t1]
                    mem8[sc_s + ZstdDecState.lit_rle_byte] = a0
                    a0 = 1
                    mem8[sc_s + ZstdDecState.lit_is_rle] = a0
                    mem64[sc_s + ZstdDecState.lit_len] = reg_s
                    a0 = 0
                    mem64[sc_s + ZstdDecState.lit_pos] = a0
                    res = t0
                end
                goto .dl_done
            end

            // ---- Compressed (2) or Treeless (3) Huffman Literals ----
            match a3
            when 0, 1 then
                // 3-byte header: 10-bit reg, 10-bit cmp (1-stream if a3==0, 4-stream if a3==1)
                if a4 <u 3 then
                    movi @res, ZSTD_ERR_TRUNCATED
                    goto .dl_done
                end
                t1 = mem8[src_s + 2]
                t1 <<= 16
                cmp_s = mem8[src_s + 1]
                cmp_s <<= 8
                t1 |= cmp_s
                t1 |= t0
                reg_s = t1
                reg_s >>= 4
                reg_s &= 0x3ff
                cmp_s = t1
                cmp_s >>= 14
                cmp_s &= 0x3ff
                t0 = 3
                mem64[stack + frame.hdr_sz] = t0
                if a3 == 0 then
                    t0 = 1
                else
                    t0 = 4
                end
                mem64[stack + frame.nstr] = t0
            when 2 then
                // 4-byte header: 14-bit reg, 14-bit cmp, 4 streams
                if a4 <u 4 then
                    movi @res, ZSTD_ERR_TRUNCATED
                    goto .dl_done
                end
                t1 = mem8[src_s + 3]
                t1 <<= 24
                cmp_s = mem8[src_s + 2]
                cmp_s <<= 16
                t1 |= cmp_s
                cmp_s = mem8[src_s + 1]
                cmp_s <<= 8
                t1 |= cmp_s
                t1 |= t0
                reg_s = t1
                reg_s >>= 4
                movi @t0, 0x3fff
                reg_s &= t0
                cmp_s = t1
                cmp_s >>= 18
                cmp_s &= t0
                t0 = 4
                mem64[stack + frame.hdr_sz] = t0
                mem64[stack + frame.nstr]   = t0
            else
                // 5-byte header: 18-bit reg, 18-bit cmp, 4 streams
                if a4 <u 5 then
                    movi @res, ZSTD_ERR_TRUNCATED
                    goto .dl_done
                end
                t1 = mem8[src_s + 4]
                t1 <<= 32
                cmp_s = mem8[src_s + 3]
                cmp_s <<= 24
                t1 |= cmp_s
                cmp_s = mem8[src_s + 2]
                cmp_s <<= 16
                t1 |= cmp_s
                cmp_s = mem8[src_s + 1]
                cmp_s <<= 8
                t1 |= cmp_s
                t1 |= t0
                reg_s = t1
                reg_s >>= 4
                movi @t0, 0x3ffff
                reg_s &= t0
                cmp_s = t1
                cmp_s >>= 22
                cmp_s &= t0
                t0 = 5
                mem64[stack + frame.hdr_sz] = t0
                t0 = 4
                mem64[stack + frame.nstr]   = t0
            end

            // Validate reg_s <= block_max_size and hdr_sz + cmp_s <= avail
            t0 = mem64[sc_s + ZstdDecState.block_max_size]
            if reg_s >u t0 then
                movi @res, ZSTD_ERR_CORRUPT
                goto .dl_done
            end
            t0 = mem64[stack + frame.hdr_sz]
            t0 += cmp_s
            if t0 >u a4 then
                movi @res, ZSTD_ERR_TRUNCATED
                goto .dl_done
            end

            // Parse or reuse Huffman tree
            a0 = src_s
            t0 = mem64[stack + frame.hdr_sz]
            a0 += t0
            mem64[stack + frame.s_ptr] = a0
            mem64[stack + frame.s_rem] = cmp_s

            if ltype_s == 2 then
                a1 = a0
                a1 += cmp_s
                a2 = sc_s
                invoke _zstd_huff_read_tree
                if res <s 0 then
                    goto .dl_done
                end
                t0 = mem64[stack + frame.s_ptr]
                t0 += res
                mem64[stack + frame.s_ptr] = t0
                t1 = mem64[stack + frame.s_rem]
                t1 -= res
                mem64[stack + frame.s_rem] = t1
            else
                // Treeless: require prior Huffman tree in same frame!
                t0 = mem8[sc_s + ZstdDecState.has_huff]
                if t0 == 0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .dl_done
                end
            end

            // Decode Huffman stream(s) into scratch + ZstdDecScratch.lit_buf
            movi @a3, ZstdDecScratch.lit_buf
            a3 += sc_s
            t0 = mem64[stack + frame.nstr]
            if t0 == 1 then
                a0 = sc_s
                a1 = mem64[stack + frame.s_ptr]
                a2 = mem64[stack + frame.s_rem]
                a4 = reg_s
                invoke _zstd_huff_decode_1stream
                if res <s 0 then
                    goto .dl_done
                end
            else
                // 4-stream Huffman: RFC 8878 erratum 7297 requires regen >= 6, >= 6B jump table + 4 nonempty streams
                if reg_s <u 6 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .dl_done
                end
                t0 = mem64[stack + frame.s_rem]
                if t0 <u 10 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .dl_done
                end
                a1 = mem64[stack + frame.s_ptr]
                t0 = mem16[a1 + 0]
                mem64[stack + frame.c1] = t0
                t1 = mem16[a1 + 2]
                mem64[stack + frame.c2] = t1
                a2 = mem16[a1 + 4]
                mem64[stack + frame.c3] = a2

                // Check c1, c2, c3 >= 1 and 6 + c1 + c2 + c3 < s_rem (leaves >= 1 byte for stream 4)
                if t0 == 0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .dl_done
                end
                if t1 == 0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .dl_done
                end
                if a2 == 0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .dl_done
                end
                t0 += t1
                t0 += a2
                t0 += 6
                t1 = mem64[stack + frame.s_rem]
                if t0 >=u t1 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .dl_done
                end

                // q = (reg_s + 3) >> 2; stream 1..3 produce q bytes, stream 4 produces reg_s - 3*q
                t0 = reg_s
                t0 += 3
                t0 >>= 2
                mem64[stack + frame.q_sz] = t0

                // Advance s_ptr past 6-byte jump table
                a1 += 6
                mem64[stack + frame.s_ptr] = a1
                t1 = mem64[stack + frame.s_rem]
                t1 -= 6
                mem64[stack + frame.s_rem] = t1

                // Stream 1
                a0 = sc_s
                a2 = mem64[stack + frame.c1]
                movi @a3, ZstdDecScratch.lit_buf
                a3 += sc_s
                a4 = mem64[stack + frame.q_sz]
                invoke _zstd_huff_decode_1stream
                if res <s 0 then
                    goto .dl_done
                end

                // Stream 2
                a1 = mem64[stack + frame.s_ptr]
                t0 = mem64[stack + frame.c1]
                a1 += t0
                mem64[stack + frame.s_ptr] = a1
                a0 = sc_s
                a2 = mem64[stack + frame.c2]
                movi @a3, ZstdDecScratch.lit_buf
                a3 += sc_s
                t0 = mem64[stack + frame.q_sz]
                a3 += t0
                a4 = t0
                invoke _zstd_huff_decode_1stream
                if res <s 0 then
                    goto .dl_done
                end

                // Stream 3
                a1 = mem64[stack + frame.s_ptr]
                t0 = mem64[stack + frame.c2]
                a1 += t0
                mem64[stack + frame.s_ptr] = a1
                a0 = sc_s
                a2 = mem64[stack + frame.c3]
                movi @a3, ZstdDecScratch.lit_buf
                a3 += sc_s
                t0 = mem64[stack + frame.q_sz]
                a3 += t0
                a3 += t0
                a4 = t0
                invoke _zstd_huff_decode_1stream
                if res <s 0 then
                    goto .dl_done
                end

                // Stream 4
                a1 = mem64[stack + frame.s_ptr]
                t0 = mem64[stack + frame.c3]
                a1 += t0
                a2 = mem64[stack + frame.s_rem]
                t0 = mem64[stack + frame.c1]
                a2 -= t0
                t0 = mem64[stack + frame.c2]
                a2 -= t0
                t0 = mem64[stack + frame.c3]
                a2 -= t0
                movi @a3, ZstdDecScratch.lit_buf
                a3 += sc_s
                t0 = mem64[stack + frame.q_sz]
                t1 = t0
                t1 += t0
                t1 += t0
                a3 += t1
                a4 = reg_s
                a4 -= t1
                a0 = sc_s
                invoke _zstd_huff_decode_1stream
                if res <s 0 then
                    goto .dl_done
                end
            end

            movi @a0, ZstdDecScratch.lit_buf
            a0 += sc_s
            mem64[sc_s + ZstdDecState.lit_ptr] = a0
            mem64[sc_s + ZstdDecState.lit_len] = reg_s
            t0 = 0
            mem64[sc_s + ZstdDecState.lit_pos]    = t0
            mem8[sc_s + ZstdDecState.lit_is_rle]  = t0

            res = mem64[stack + frame.hdr_sz]
            res += cmp_s
        .dl_done:
        end
        ret
    end

// ---- Sequences Section Decoder & Executor (RFC 8878 §3.1.1.3.2) ----
// _zstd_decode_sequences(arg0=src, arg1=src_end, arg2=scratch) -> ret0=0 ok / ZSTD_ERR_*
// Updates scratch.dst_cur and scratch.rep0..2 in place.
_zstd_decode_sequences:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0, ok @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let p_s @ abi.s0, end_s @ abi.s1, sc_s @ abi.s2, nseq_s @ abi.s3, dst_s @ abi.s4, dend_s @ abi.s5

        if a0 >=u a1 then
            movi @res, ZSTD_ERR_TRUNCATED
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(modes: u64, st_ll: u64, st_of: u64, st_ml: u64, ll_v: u64, ml_v: u64, of_v: u64, ll_c: u64, ml_c: u64, of_c: u64, seq_i: u64, b_out: u64, base_tmp: u64), align 16
            p_s    = a0
            end_s  = a1
            sc_s   = a2
            dst_s  = mem64[sc_s + ZstdDecState.dst_cur]
            dend_s = mem64[sc_s + ZstdDecState.dst_end]
            mem64[stack + frame.b_out] = dst_s

            // Parse Number_of_Sequences (0 / 1..127 / 2B BE / 3B LE)
            t0 = mem8[p_s]
            p_s += 1
            if t0 == 0 then
                nseq_s = 0
            elseif t0 <u 128 then
                nseq_s = t0
            elseif t0 <u 255 then
                if p_s >=u end_s then
                    movi @res, ZSTD_ERR_TRUNCATED
                    goto .ds_done
                end
                nseq_s = t0
                nseq_s -= 128
                nseq_s <<= 8
                t1 = mem8[p_s]
                p_s += 1
                nseq_s |= t1
            else
                t1 = p_s
                t1 += 2
                if t1 >u end_s then
                    movi @res, ZSTD_ERR_TRUNCATED
                    goto .ds_done
                end
                nseq_s = mem8[p_s + 1]
                nseq_s <<= 8
                t0 = mem8[p_s + 0]
                nseq_s |= t0
                movi @t0, 0x7f00
                nseq_s += t0
                p_s += 2
            end

            // Zero sequences: demand section ends immediately, copy all literals directly!
            if nseq_s == 0 then
                if p_s ~= end_s then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ds_done
                end
                goto .ds_trailing_lits
            end

            // Compression_Modes byte (bits 0..1 reserved == 0)
            if p_s >=u end_s then
                movi @res, ZSTD_ERR_TRUNCATED
                goto .ds_done
            end
            t0 = mem8[p_s]
            p_s += 1
            t1 = t0
            t1 &= 3
            if t1 ~= 0 then
                movi @res, ZSTD_ERR_CORRUPT
                goto .ds_done
            end
            mem64[stack + frame.modes] = t0

            // ---- Build/Load LL Table (bits 6..7, max_sym=35, max_log=9, default log=6) ----
            t0 >>= 6
            match t0
            when 0 then
                // Predefined LL
                addr.near @a0, _zstd_ll_default_norm
                a1 = 35
                a2 = 6
                movi @a3, ZstdDecScratch.fse_ll
                a3 += sc_s
                movi @a4, ZstdDecScratch.fse_next
                a4 += sc_s
                invoke _zstd_fse_build
                if res <s 0 then
                    goto .ds_done
                end
                t0 = 6
                mem8[sc_s + ZstdDecState.ll_log] = t0
                t0 = 1
                mem8[sc_s + ZstdDecState.has_ll] = t0
            when 1 then
                // RLE LL (1 byte sym <= 35, log=0)
                if p_s >=u end_s then
                    movi @res, ZSTD_ERR_TRUNCATED
                    goto .ds_done
                end
                t1 = mem8[p_s]
                p_s += 1
                if t1 >u 35 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ds_done
                end
                movi @a3, ZstdDecScratch.fse_ll
                a3 += sc_s
                mem32[a3] = t1:32           // sym=t1, nb=0, base=0
                t0 = 0
                mem8[sc_s + ZstdDecState.ll_log] = t0
                t0 = 1
                mem8[sc_s + ZstdDecState.has_ll] = t0
            when 2 then
                // FSE-compressed LL
                a0 = p_s
                a1 = end_s
                movi @a2, ZstdDecScratch.fse_norm
                a2 += sc_s
                a3 = 35
                a4 = 9
                a5 = sc_s
                a5 += ZstdDecState.out_log_tmp
                invoke _zstd_fse_read_ncount
                if res <s 0 then
                    goto .ds_done
                end
                p_s += res
                movi @a0, ZstdDecScratch.fse_norm
                a0 += sc_s
                a1 = 35
                a2 = mem64[sc_s + ZstdDecState.out_log_tmp]
                movi @a3, ZstdDecScratch.fse_ll
                a3 += sc_s
                movi @a4, ZstdDecScratch.fse_next
                a4 += sc_s
                invoke _zstd_fse_build
                if res <s 0 then
                    goto .ds_done
                end
                t0 = mem64[sc_s + ZstdDecState.out_log_tmp]
                mem8[sc_s + ZstdDecState.ll_log] = t0
                t0 = 1
                mem8[sc_s + ZstdDecState.has_ll] = t0
            else
                // Repeat LL
                t0 = mem8[sc_s + ZstdDecState.has_ll]
                if t0 == 0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ds_done
                end
            end

            // ---- Build/Load OF Table (bits 4..5, max_sym=31, max_log=8, default log=5) ----
            t0 = mem64[stack + frame.modes]
            t0 >>= 4
            t0 &= 3
            match t0
            when 0 then
                addr.near @a0, _zstd_of_default_norm
                a1 = 28
                a2 = 5
                movi @a3, ZstdDecScratch.fse_of
                a3 += sc_s
                movi @a4, ZstdDecScratch.fse_next
                a4 += sc_s
                invoke _zstd_fse_build
                if res <s 0 then
                    goto .ds_done
                end
                t0 = 5
                mem8[sc_s + ZstdDecState.of_log] = t0
                t0 = 1
                mem8[sc_s + ZstdDecState.has_of] = t0
            when 1 then
                if p_s >=u end_s then
                    movi @res, ZSTD_ERR_TRUNCATED
                    goto .ds_done
                end
                t1 = mem8[p_s]
                p_s += 1
                if t1 >u 31 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ds_done
                end
                movi @a3, ZstdDecScratch.fse_of
                a3 += sc_s
                mem32[a3] = t1:32
                t0 = 0
                mem8[sc_s + ZstdDecState.of_log] = t0
                t0 = 1
                mem8[sc_s + ZstdDecState.has_of] = t0
            when 2 then
                a0 = p_s
                a1 = end_s
                movi @a2, ZstdDecScratch.fse_norm
                a2 += sc_s
                a3 = 31
                a4 = 8
                a5 = sc_s
                a5 += ZstdDecState.out_log_tmp
                invoke _zstd_fse_read_ncount
                if res <s 0 then
                    goto .ds_done
                end
                p_s += res
                movi @a0, ZstdDecScratch.fse_norm
                a0 += sc_s
                a1 = 31
                a2 = mem64[sc_s + ZstdDecState.out_log_tmp]
                movi @a3, ZstdDecScratch.fse_of
                a3 += sc_s
                movi @a4, ZstdDecScratch.fse_next
                a4 += sc_s
                invoke _zstd_fse_build
                if res <s 0 then
                    goto .ds_done
                end
                t0 = mem64[sc_s + ZstdDecState.out_log_tmp]
                mem8[sc_s + ZstdDecState.of_log] = t0
                t0 = 1
                mem8[sc_s + ZstdDecState.has_of] = t0
            else
                t0 = mem8[sc_s + ZstdDecState.has_of]
                if t0 == 0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ds_done
                end
            end

            // ---- Build/Load ML Table (bits 2..3, max_sym=52, max_log=9, default log=6) ----
            t0 = mem64[stack + frame.modes]
            t0 >>= 2
            t0 &= 3
            match t0
            when 0 then
                addr.near @a0, _zstd_ml_default_norm
                a1 = 52
                a2 = 6
                movi @a3, ZstdDecScratch.fse_ml
                a3 += sc_s
                movi @a4, ZstdDecScratch.fse_next
                a4 += sc_s
                invoke _zstd_fse_build
                if res <s 0 then
                    goto .ds_done
                end
                t0 = 6
                mem8[sc_s + ZstdDecState.ml_log] = t0
                t0 = 1
                mem8[sc_s + ZstdDecState.has_ml] = t0
            when 1 then
                if p_s >=u end_s then
                    movi @res, ZSTD_ERR_TRUNCATED
                    goto .ds_done
                end
                t1 = mem8[p_s]
                p_s += 1
                if t1 >u 52 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ds_done
                end
                movi @a3, ZstdDecScratch.fse_ml
                a3 += sc_s
                mem32[a3] = t1:32
                t0 = 0
                mem8[sc_s + ZstdDecState.ml_log] = t0
                t0 = 1
                mem8[sc_s + ZstdDecState.has_ml] = t0
            when 2 then
                a0 = p_s
                a1 = end_s
                movi @a2, ZstdDecScratch.fse_norm
                a2 += sc_s
                a3 = 52
                a4 = 9
                a5 = sc_s
                a5 += ZstdDecState.out_log_tmp
                invoke _zstd_fse_read_ncount
                if res <s 0 then
                    goto .ds_done
                end
                p_s += res
                movi @a0, ZstdDecScratch.fse_norm
                a0 += sc_s
                a1 = 52
                a2 = mem64[sc_s + ZstdDecState.out_log_tmp]
                movi @a3, ZstdDecScratch.fse_ml
                a3 += sc_s
                movi @a4, ZstdDecScratch.fse_next
                a4 += sc_s
                invoke _zstd_fse_build
                if res <s 0 then
                    goto .ds_done
                end
                t0 = mem64[sc_s + ZstdDecState.out_log_tmp]
                mem8[sc_s + ZstdDecState.ml_log] = t0
                t0 = 1
                mem8[sc_s + ZstdDecState.has_ml] = t0
            else
                t0 = mem8[sc_s + ZstdDecState.has_ml]
                if t0 == 0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ds_done
                end
            end

            // Init reverse bitstream over remaining sequence bytes [p_s, end_s)
            a0 = sc_s
            a1 = p_s
            a2 = end_s
            a2 -= p_s
            invoke _zstd_rbit_init
            if res <s 0 then
                goto .ds_done
            end

            // Initialize FSE states in exact RFC 8878 order: LL, OF, ML!
            a0 = sc_s
            a1 = mem8[sc_s + ZstdDecState.ll_log]
            invoke _zstd_rbit_read
            if ok == 0 then
                movi @res, ZSTD_ERR_CORRUPT
                goto .ds_done
            end
            mem64[stack + frame.st_ll] = res

            a0 = sc_s
            a1 = mem8[sc_s + ZstdDecState.of_log]
            invoke _zstd_rbit_read
            if ok == 0 then
                movi @res, ZSTD_ERR_CORRUPT
                goto .ds_done
            end
            mem64[stack + frame.st_of] = res

            a0 = sc_s
            a1 = mem8[sc_s + ZstdDecState.ml_log]
            invoke _zstd_rbit_read
            if ok == 0 then
                movi @res, ZSTD_ERR_CORRUPT
                goto .ds_done
            end
            mem64[stack + frame.st_ml] = res

            // ---- Sequence Decode & Execute Loop ----
            t0 = 0
            mem64[stack + frame.seq_i] = t0
            while t0 <u nseq_s do
                // Look up current symbols from LL, OF, ML tables
                movi @a2, ZstdDecScratch.fse_of
                a2 += sc_s
                t1 = mem64[stack + frame.st_of]
                t1 <<= 2
                a3:32 = mem32[a2 + t1]
                a3 &= 0xff
                if a3 >u 31 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ds_done
                end
                mem64[stack + frame.of_c] = a3

                movi @a2, ZstdDecScratch.fse_ml
                a2 += sc_s
                t1 = mem64[stack + frame.st_ml]
                t1 <<= 2
                a3:32 = mem32[a2 + t1]
                a3 &= 0xff
                if a3 >u 52 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ds_done
                end
                mem64[stack + frame.ml_c] = a3

                movi @a2, ZstdDecScratch.fse_ll
                a2 += sc_s
                t1 = mem64[stack + frame.st_ll]
                t1 <<= 2
                a3:32 = mem32[a2 + t1]
                a3 &= 0xff
                if a3 >u 35 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ds_done
                end
                mem64[stack + frame.ll_c] = a3

                // Read extra bits in exact RFC 8878 order: OF, ML, LL!
                // 1. OF extra: (1 << of_code) + read(of_code)
                a1 = mem64[stack + frame.of_c]
                a0 = sc_s
                invoke _zstd_rbit_read
                if ok == 0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ds_done
                end
                a4 = res
                a0 = 1
                a1 = mem64[stack + frame.of_c]
                invoke _zstd_shl
                res += a4
                mem64[stack + frame.of_v] = res

                // 2. ML extra: ml_base[ml_c] + read(ml_bits[ml_c])
                a2 = mem64[stack + frame.ml_c]
                addr.near @a3, _zstd_ml_bits
                a1 = mem8[a3 + a2]
                a0 = sc_s
                invoke _zstd_rbit_read
                if ok == 0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ds_done
                end
                a2 = mem64[stack + frame.ml_c]
                a2 <<= 2
                addr.near @a3, _zstd_ml_base
                t0:32 = mem32[a3 + a2]
                res += t0
                mem64[stack + frame.ml_v] = res

                // 3. LL extra: ll_base[ll_c] + read(ll_bits[ll_c])
                a2 = mem64[stack + frame.ll_c]
                addr.near @a3, _zstd_ll_bits
                a1 = mem8[a3 + a2]
                a0 = sc_s
                invoke _zstd_rbit_read
                if ok == 0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ds_done
                end
                a2 = mem64[stack + frame.ll_c]
                a2 <<= 2
                addr.near @a3, _zstd_ll_base
                t0:32 = mem32[a3 + a2]
                res += t0
                mem64[stack + frame.ll_v] = res

                // Update FSE states (except after last sequence!) in exact RFC 8878 order: LL, ML, OF!
                t0 = mem64[stack + frame.seq_i]
                t0 += 1
                if t0 <u nseq_s then
                    // LL update
                    movi @a2, ZstdDecScratch.fse_ll
                    a2 += sc_s
                    t1 = mem64[stack + frame.st_ll]
                    t1 <<= 2
                    a4:32 = mem32[a2 + t1]
                    a1 = a4
                    a1 >>= 8
                    a1 &= 0xff
                    a4 >>= 16
                    mem64[stack + frame.base_tmp] = a4
                    a0 = sc_s
                    invoke _zstd_rbit_read
                    if ok == 0 then
                        movi @res, ZSTD_ERR_CORRUPT
                        goto .ds_done
                    end
                    a4 = mem64[stack + frame.base_tmp]
                    a4 += res
                    mem64[stack + frame.st_ll] = a4

                    // ML update
                    movi @a2, ZstdDecScratch.fse_ml
                    a2 += sc_s
                    t1 = mem64[stack + frame.st_ml]
                    t1 <<= 2
                    a4:32 = mem32[a2 + t1]
                    a1 = a4
                    a1 >>= 8
                    a1 &= 0xff
                    a4 >>= 16
                    mem64[stack + frame.base_tmp] = a4
                    a0 = sc_s
                    invoke _zstd_rbit_read
                    if ok == 0 then
                        movi @res, ZSTD_ERR_CORRUPT
                        goto .ds_done
                    end
                    a4 = mem64[stack + frame.base_tmp]
                    a4 += res
                    mem64[stack + frame.st_ml] = a4

                    // OF update
                    movi @a2, ZstdDecScratch.fse_of
                    a2 += sc_s
                    t1 = mem64[stack + frame.st_of]
                    t1 <<= 2
                    a4:32 = mem32[a2 + t1]
                    a1 = a4
                    a1 >>= 8
                    a1 &= 0xff
                    a4 >>= 16
                    mem64[stack + frame.base_tmp] = a4
                    a0 = sc_s
                    invoke _zstd_rbit_read
                    if ok == 0 then
                        movi @res, ZSTD_ERR_CORRUPT
                        goto .ds_done
                    end
                    a4 = mem64[stack + frame.base_tmp]
                    a4 += res
                    mem64[stack + frame.st_of] = a4
                end

                // ---- Resolve Repeat Offsets (RFC 8878 §3.1.1.5) ----
                a2 = mem64[stack + frame.of_v]      // raw_off
                a3 = mem64[stack + frame.ll_v]      // lit_len
                if a2 >u 3 then
                    a2 -= 3                         // actual = raw_off - 3
                    t0 = mem64[sc_s + ZstdDecState.rep1]
                    mem64[sc_s + ZstdDecState.rep2] = t0
                    t0 = mem64[sc_s + ZstdDecState.rep0]
                    mem64[sc_s + ZstdDecState.rep1] = t0
                    mem64[sc_s + ZstdDecState.rep0] = a2
                else
                    // raw_off in 1..3
                    if a3 == 0 then
                        // lit_len == 0 shifts index by +1: 1->rep1, 2->rep2, 3->rep0-1!
                        match a2
                        when 1 then
                            a2 = mem64[sc_s + ZstdDecState.rep1]
                            t0 = mem64[sc_s + ZstdDecState.rep0]
                            mem64[sc_s + ZstdDecState.rep1] = t0
                            mem64[sc_s + ZstdDecState.rep0] = a2
                        when 2 then
                            a2 = mem64[sc_s + ZstdDecState.rep2]
                            t0 = mem64[sc_s + ZstdDecState.rep1]
                            mem64[sc_s + ZstdDecState.rep2] = t0
                            t0 = mem64[sc_s + ZstdDecState.rep0]
                            mem64[sc_s + ZstdDecState.rep1] = t0
                            mem64[sc_s + ZstdDecState.rep0] = a2
                        else
                            a2 = mem64[sc_s + ZstdDecState.rep0]
                            if a2 <=u 1 then
                                movi @res, ZSTD_ERR_CORRUPT
                                goto .ds_done
                            end
                            a2 -= 1
                            t0 = mem64[sc_s + ZstdDecState.rep1]
                            mem64[sc_s + ZstdDecState.rep2] = t0
                            t0 = mem64[sc_s + ZstdDecState.rep0]
                            mem64[sc_s + ZstdDecState.rep1] = t0
                            mem64[sc_s + ZstdDecState.rep0] = a2
                        end
                    else
                        // lit_len > 0: 1->rep0, 2->rep1, 3->rep2
                        match a2
                        when 1 then
                            a2 = mem64[sc_s + ZstdDecState.rep0]
                        when 2 then
                            a2 = mem64[sc_s + ZstdDecState.rep1]
                            t0 = mem64[sc_s + ZstdDecState.rep0]
                            mem64[sc_s + ZstdDecState.rep1] = t0
                            mem64[sc_s + ZstdDecState.rep0] = a2
                        else
                            a2 = mem64[sc_s + ZstdDecState.rep2]
                            t0 = mem64[sc_s + ZstdDecState.rep1]
                            mem64[sc_s + ZstdDecState.rep2] = t0
                            t0 = mem64[sc_s + ZstdDecState.rep0]
                            mem64[sc_s + ZstdDecState.rep1] = t0
                            mem64[sc_s + ZstdDecState.rep0] = a2
                        end
                    end
                end
                // a2 = actual offset, a3 = lit_len, a4 = match_len
                a4 = mem64[stack + frame.ml_v]

                // Validate literal budget
                t0 = mem64[sc_s + ZstdDecState.lit_len]
                t1 = mem64[sc_s + ZstdDecState.lit_pos]
                t0 -= t1
                if a3 >u t0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ds_done
                end

                // Validate output budget (dst_cur + ll + ml <= dst_end) and block regen <= block_max_size
                t0 = dend_s
                t0 -= dst_s
                t1 = a3
                t1 += a4
                if t1 <u a3 then
                    movi @res, ZSTD_ERR_DST_TOO_SMALL
                    goto .ds_done
                end
                if t1 >u t0 then
                    movi @res, ZSTD_ERR_DST_TOO_SMALL
                    goto .ds_done
                end
                t0 = dst_s
                t0 += t1
                t1 = mem64[stack + frame.b_out]
                t0 -= t1
                t1 = mem64[sc_s + ZstdDecState.block_max_size]
                if t0 >u t1 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ds_done
                end

                // Copy `a3` literals
                if a3 ~= 0 then
                    t0 = mem8[sc_s + ZstdDecState.lit_is_rle]
                    if t0 ~= 0 then
                        t1 = mem8[sc_s + ZstdDecState.lit_rle_byte]
                        t0 = 0
                        while t0 <u a3 do
                            mem8[dst_s + t0] = t1
                            t0 += 1
                        end
                    else
                        a5 = mem64[sc_s + ZstdDecState.lit_ptr]
                        t0 = mem64[sc_s + ZstdDecState.lit_pos]
                        a5 += t0
                        t0 = 0
                        while t0 <u a3 do
                            t1 = mem8[a5 + t0]
                            mem8[dst_s + t0] = t1
                            t0 += 1
                        end
                    end
                    dst_s += a3
                    t0 = mem64[sc_s + ZstdDecState.lit_pos]
                    t0 += a3
                    mem64[sc_s + ZstdDecState.lit_pos] = t0
                end

                // Validate match offset against frame history & window_size (AFTER copying literals!)
                if a2 == 0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ds_done
                end
                t0 = dst_s
                t1 = mem64[sc_s + ZstdDecState.frame_start]
                t0 -= t1
                if a2 >u t0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ds_done
                end
                t0 = mem64[sc_s + ZstdDecState.window_size]
                if a2 >u t0 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ds_done
                end

                // Forward byte-by-byte LZ match copy (overlapping-safe!)
                a5 = dst_s
                a5 -= a2
                t0 = 0
                while t0 <u a4 do
                    t1 = mem8[a5 + t0]
                    mem8[dst_s + t0] = t1
                    t0 += 1
                end
                dst_s += a4

                t0 = mem64[stack + frame.seq_i]
                t0 += 1
                mem64[stack + frame.seq_i] = t0
            end

            // Require exact exhaustion of sequences reverse bitstream!
            t0 = mem64[sc_s + ZstdDecState.rbit_rem]
            if t0 ~= 0 then
                movi @res, ZSTD_ERR_CORRUPT
                goto .ds_done
            end

        .ds_trailing_lits:
            // Copy remaining trailing literals
            a3 = mem64[sc_s + ZstdDecState.lit_len]
            t0 = mem64[sc_s + ZstdDecState.lit_pos]
            a3 -= t0
            if a3 ~= 0 then
                t0 = dend_s
                t0 -= dst_s
                if a3 >u t0 then
                    movi @res, ZSTD_ERR_DST_TOO_SMALL
                    goto .ds_done
                end
                t0 = dst_s
                t0 += a3
                t1 = mem64[stack + frame.b_out]
                t0 -= t1
                t1 = mem64[sc_s + ZstdDecState.block_max_size]
                if t0 >u t1 then
                    movi @res, ZSTD_ERR_CORRUPT
                    goto .ds_done
                end

                t0 = mem8[sc_s + ZstdDecState.lit_is_rle]
                if t0 ~= 0 then
                    t1 = mem8[sc_s + ZstdDecState.lit_rle_byte]
                    t0 = 0
                    while t0 <u a3 do
                        mem8[dst_s + t0] = t1
                        t0 += 1
                    end
                else
                    a5 = mem64[sc_s + ZstdDecState.lit_ptr]
                    t0 = mem64[sc_s + ZstdDecState.lit_pos]
                    a5 += t0
                    t0 = 0
                    while t0 <u a3 do
                        t1 = mem8[a5 + t0]
                        mem8[dst_s + t0] = t1
                        t0 += 1
                    end
                end
                dst_s += a3
            end

            mem64[sc_s + ZstdDecState.dst_cur] = dst_s
            res = ZSTD_OK
        .ds_done:
        end
        ret
    end

// ============================================================================
// Public API: compress_bound, content_size, decompress
// ============================================================================

// compress_bound(arg0=src_len) -> ret0=max_compressed_bytes (0 on overflow)
compress_bound:
    do
        let n @ abi.arg0
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        // Blocks of up to 65535B (3B header each) + 18B frame header + 4B checksum = n + 3*max(1, ceil(n/65535)) + 24
        t0 = n
        t0 >>= 15                       // >= ceil(n / 65535) / 2 -> conservative 3 * ((n >> 15) + 1)
        t0 += 1
        t1 = t0
        t0 <<= 1
        t0 += t1                        // 3 * ((n >> 15) + 1)
        t0 += 24
        t1 = n
        t1 += t0
        if t1 <u n then
            res = 0
            ret
        end
        res = t1
        ret
    end

// content_size(arg0=src, arg1=src_len) -> (ret0=size, ret1=ZSTD_OK | ZSTD_SIZE_UNKNOWN | ZSTD_ERR_*)
// Queries header of first physical frame (skippable frame returns (0, ZSTD_OK)).
content_size:
    do
        let src @ abi.arg0, slen @ abi.arg1
        let fhd @ abi.arg2, pos @ abi.arg3, fcs_f @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1

        if src == 0 then
            r0 = 0
            movi @r1, ZSTD_ERR_INVALID
            ret
        end
        if slen <u 4 then
            r0 = 0
            movi @r1, ZSTD_ERR_TRUNCATED
            ret
        end

        t0:32 = mem32[src]
        // Check skippable frame magic (0x184D2A50..0x184D2A5F)
        movi @t1, ZSTD_SKIP_MAGIC_LO
        if t0 >=u t1 then
            movi @t1, ZSTD_SKIP_MAGIC_HI
            if t0 <=u t1 then
                if slen <u 8 then
                    r0 = 0
                    movi @r1, ZSTD_ERR_TRUNCATED
                    ret
                end
                r0 = 0
                r1 = ZSTD_OK
                ret
            end
        end

        movi @t1, ZSTD_MAGIC
        if t0 ~= t1 then
            r0 = 0
            movi @r1, ZSTD_ERR_CORRUPT
            ret
        end
        if slen <u 5 then
            r0 = 0
            movi @r1, ZSTD_ERR_TRUNCATED
            ret
        end

        fhd = mem8[src + 4]
        // Reserved bit 3 must be 0
        t0 = fhd
        t0 &= 8
        if t0 ~= 0 then
            r0 = 0
            movi @r1, ZSTD_ERR_CORRUPT
            ret
        end

        pos = 5
        // Window_Descriptor absent iff Single_Segment (bit 5) == 1
        t0 = fhd
        t0 &= 0x20
        if t0 == 0 then
            pos += 1
        end
        // Dictionary_ID size: 0->0, 1->1, 2->2, 3->4
        t1 = fhd
        t1 &= 3
        if t1 == 3 then
            pos += 4
        else
            pos += t1
        end

        fcs_f = fhd
        fcs_f >>= 6
        match fcs_f
        when 0 then
            if t0 == 0 then
                // Single_Segment == 0 && FCS_Flag == 0 -> unknown size
                if pos >u slen then
                    r0 = 0
                    movi @r1, ZSTD_ERR_TRUNCATED
                    ret
                end
                r0 = 0
                r1 = ZSTD_SIZE_UNKNOWN
                ret
            end
            // 1-byte FCS
            t0 = pos
            t0 += 1
            if t0 >u slen then
                r0 = 0
                movi @r1, ZSTD_ERR_TRUNCATED
                ret
            end
            t0 = mem8[src + pos]
            r0 = t0
            r1 = ZSTD_OK
            ret
        when 1 then
            // 2-byte FCS + 256
            t0 = pos
            t0 += 2
            if t0 >u slen then
                r0 = 0
                movi @r1, ZSTD_ERR_TRUNCATED
                ret
            end
            t0 = mem16[src + pos]
            t0 += 256
            r0 = t0
            r1 = ZSTD_OK
            ret
        when 2 then
            // 4-byte FCS
            t0 = pos
            t0 += 4
            if t0 >u slen then
                r0 = 0
                movi @r1, ZSTD_ERR_TRUNCATED
                ret
            end
            t0:32 = mem32[src + pos]
            r0 = t0
            r1 = ZSTD_OK
            ret
        else
            // 8-byte FCS
            t0 = pos
            t0 += 8
            if t0 >u slen then
                r0 = 0
                movi @r1, ZSTD_ERR_TRUNCATED
                ret
            end
            t0 = mem64[src + pos]
            r0 = t0
            r1 = ZSTD_OK
            ret
        end
    end

// decompress(arg0=src, arg1=src_len, arg2=dst, arg3=dst_cap, arg4=scratch) -> (ret0=written, ret1=err)
decompress:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let p_s @ abi.s0, end_s @ abi.s1, sc_s @ abi.s2, fhd_s @ abi.s3, bsz_s @ abi.s4, err_s @ abi.s5

        if a0 == 0 then
            r0 = 0
            movi @r1, ZSTD_ERR_INVALID
            ret
        end
        if a1 == 0 then
            r0 = 0
            movi @r1, ZSTD_ERR_TRUNCATED
            ret
        end
        if a4 == 0 then
            r0 = 0
            movi @r1, ZSTD_ERR_INVALID
            ret
        end
        if a3 ~= 0 then
            if a2 == 0 then
                r0 = 0
                movi @r1, ZSTD_ERR_INVALID
                ret
            end
        end
        // VA wrap checks
        t0 = a0
        t0 += a1
        if t0 <u a0 then
            r0 = 0
            movi @r1, ZSTD_ERR_INVALID
            ret
        end
        t0 = a2
        t0 += a3
        if t0 <u a2 then
            r0 = 0
            movi @r1, ZSTD_ERR_INVALID
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(last_blk: u64, btype: u64, blk_end: u64), align 16
            p_s   = a0
            end_s = a0
            end_s += a1
            sc_s  = a4
            err_s = ZSTD_OK

            mem64[sc_s + ZstdDecState.dst_base] = a2
            mem64[sc_s + ZstdDecState.dst_cur]  = a2
            t0 = a2
            t0 += a3
            mem64[sc_s + ZstdDecState.dst_end]  = t0

            // Loop over concatenated standard & skippable frames
            while p_s <u end_s do
                t0 = end_s
                t0 -= p_s
                if t0 <u 4 then
                    movi @err_s, ZSTD_ERR_TRUNCATED
                    break
                end

                a2:32 = mem32[p_s]
                // Skippable frame?
                movi @t1, ZSTD_SKIP_MAGIC_LO
                if a2 >=u t1 then
                    movi @t1, ZSTD_SKIP_MAGIC_HI
                    if a2 <=u t1 then
                        if t0 <u 8 then
                            movi @err_s, ZSTD_ERR_TRUNCATED
                            break
                        end
                        a3:32 = mem32[p_s + 4]
                        p_s += 8
                        t0 = end_s
                        t0 -= p_s
                        if a3 >u t0 then
                            movi @err_s, ZSTD_ERR_TRUNCATED
                            break
                        end
                        p_s += a3
                        continue
                    end
                end

                // Standard Zstandard frame magic
                movi @t1, ZSTD_MAGIC
                if a2 ~= t1 then
                    movi @err_s, ZSTD_ERR_CORRUPT
                    break
                end
                p_s += 4
                if p_s >=u end_s then
                    movi @err_s, ZSTD_ERR_TRUNCATED
                    break
                end

                // Reset per-frame state: rep=[1,4,8], entropy table validity=0, frame_start=dst_cur
                t0 = 1
                mem64[sc_s + ZstdDecState.rep0] = t0
                t0 = 4
                mem64[sc_s + ZstdDecState.rep1] = t0
                t0 = 8
                mem64[sc_s + ZstdDecState.rep2] = t0
                t0 = 0
                mem8[sc_s + ZstdDecState.has_fcs]  = t0
                mem8[sc_s + ZstdDecState.has_csum] = t0
                mem8[sc_s + ZstdDecState.has_huff] = t0
                mem8[sc_s + ZstdDecState.has_ll]   = t0
                mem8[sc_s + ZstdDecState.has_ml]   = t0
                mem8[sc_s + ZstdDecState.has_of]   = t0
                t0 = mem64[sc_s + ZstdDecState.dst_cur]
                mem64[sc_s + ZstdDecState.frame_start] = t0

                // Frame_Header_Descriptor
                fhd_s = mem8[p_s]
                p_s += 1
                // Reserved bit 3 must be 0
                t0 = fhd_s
                t0 &= 8
                if t0 ~= 0 then
                    movi @err_s, ZSTD_ERR_CORRUPT
                    break
                end
                // Content_Checksum_Flag (bit 2)
                t0 = fhd_s
                t0 >>= 2
                t0 &= 1
                mem8[sc_s + ZstdDecState.has_csum] = t0

                // Window_Descriptor (present iff Single_Segment bit 5 == 0)
                t0 = fhd_s
                t0 &= 0x20
                if t0 == 0 then
                    if p_s >=u end_s then
                        movi @err_s, ZSTD_ERR_TRUNCATED
                        break
                    end
                    a2 = mem8[p_s]
                    p_s += 1
                    // window_log = 10 + (wd >> 3); window_base = 1 << window_log; window_size = base + (base >> 3) * (wd & 7)
                    a1 = a2
                    a1 >>= 3
                    a1 += 10
                    if a1 >u 31 then
                        movi @err_s, ZSTD_ERR_WINDOW
                        break
                    end
                    a0 = 1
                    invoke _zstd_shl
                    a3 = r0                 // window_base
                    t0 = a3
                    t0 >>= 3
                    t1 = a2
                    t1 &= 7
                    t0 *= t1
                    a3 += t0                // window_size
                    movi @t0, ZSTD_MAX_WINDOW_SZ
                    if a3 >u t0 then
                        movi @err_s, ZSTD_ERR_WINDOW
                        break
                    end
                    mem64[sc_s + ZstdDecState.window_size] = a3
                end

                // Dictionary_ID (0 / 1 / 2 / 4 bytes; reject non-zero)
                t1 = fhd_s
                t1 &= 3
                if t1 ~= 0 then
                    if t1 == 3 then
                        a2 = 4
                    else
                        a2 = t1
                    end
                    t0 = end_s
                    t0 -= p_s
                    if a2 >u t0 then
                        movi @err_s, ZSTD_ERR_TRUNCATED
                        break
                    end
                    // Check if any Dictionary_ID byte is non-zero
                    a3 = 0
                    t0 = 0
                    while t0 <u a2 do
                        t1 = mem8[p_s + t0]
                        a3 |= t1
                        t0 += 1
                    end
                    p_s += a2
                    if a3 ~= 0 then
                        movi @err_s, ZSTD_ERR_DICT
                        break
                    end
                end

                // Frame_Content_Size
                a2 = fhd_s
                a2 >>= 6                    // fcs_flag (0..3)
                t0 = fhd_s
                t0 &= 0x20                  // single_segment
                match a2
                when 0 then
                    if t0 ~= 0 then
                        if p_s >=u end_s then
                            movi @err_s, ZSTD_ERR_TRUNCATED
                            break
                        end
                        a3 = mem8[p_s]
                        p_s += 1
                        mem64[sc_s + ZstdDecState.fcs] = a3
                        t1 = 1
                        mem8[sc_s + ZstdDecState.has_fcs] = t1
                    end
                when 1 then
                    t1 = end_s
                    t1 -= p_s
                    if t1 <u 2 then
                        movi @err_s, ZSTD_ERR_TRUNCATED
                        break
                    end
                    a3 = mem16[p_s]
                    a3 += 256
                    p_s += 2
                    mem64[sc_s + ZstdDecState.fcs] = a3
                    t1 = 1
                    mem8[sc_s + ZstdDecState.has_fcs] = t1
                when 2 then
                    t1 = end_s
                    t1 -= p_s
                    if t1 <u 4 then
                        movi @err_s, ZSTD_ERR_TRUNCATED
                        break
                    end
                    a3:32 = mem32[p_s]
                    p_s += 4
                    mem64[sc_s + ZstdDecState.fcs] = a3
                    t1 = 1
                    mem8[sc_s + ZstdDecState.has_fcs] = t1
                else
                    t1 = end_s
                    t1 -= p_s
                    if t1 <u 8 then
                        movi @err_s, ZSTD_ERR_TRUNCATED
                        break
                    end
                    a3 = mem64[p_s]
                    p_s += 8
                    mem64[sc_s + ZstdDecState.fcs] = a3
                    t1 = 1
                    mem8[sc_s + ZstdDecState.has_fcs] = t1
                end

                // If Single_Segment == 1, window_size = fcs (check <= ZSTD_MAX_WINDOW_SZ)
                if t0 ~= 0 then
                    a3 = mem64[sc_s + ZstdDecState.fcs]
                    movi @t1, ZSTD_MAX_WINDOW_SZ
                    if a3 >u t1 then
                        movi @err_s, ZSTD_ERR_WINDOW
                        break
                    end
                    mem64[sc_s + ZstdDecState.window_size] = a3
                end

                // If has_fcs, pre-check dst remaining >= fcs
                t0 = mem8[sc_s + ZstdDecState.has_fcs]
                if t0 ~= 0 then
                    t0 = mem64[sc_s + ZstdDecState.dst_end]
                    t1 = mem64[sc_s + ZstdDecState.dst_cur]
                    t0 -= t1
                    a3 = mem64[sc_s + ZstdDecState.fcs]
                    if a3 >u t0 then
                        movi @err_s, ZSTD_ERR_DST_TOO_SMALL
                        break
                    end
                end

                // block_max_size = min(window_size, ZSTD_MAX_BLOCK_SZ)
                t0 = mem64[sc_s + ZstdDecState.window_size]
                movi @t1, ZSTD_MAX_BLOCK_SZ
                if t0 >u t1 then
                    t0 = t1
                end
                mem64[sc_s + ZstdDecState.block_max_size] = t0

                // ---- Block Loop ----
                t0 = 0
                mem64[stack + frame.last_blk] = t0
                while t0 == 0 do
                    t1 = end_s
                    t1 -= p_s
                    if t1 <u 3 then
                        movi @err_s, ZSTD_ERR_TRUNCATED
                        break
                    end
                    // 3-byte LE block header: bit0=Last_Block, bits1..2=Block_Type, bits3..23=Block_Size
                    bsz_s = mem8[p_s + 2]
                    bsz_s <<= 16
                    t0 = mem8[p_s + 1]
                    t0 <<= 8
                    bsz_s |= t0
                    t0 = mem8[p_s + 0]
                    bsz_s |= t0
                    p_s += 3

                    t0 = bsz_s
                    t0 &= 1
                    mem64[stack + frame.last_blk] = t0
                    t1 = bsz_s
                    t1 >>= 1
                    t1 &= 3
                    mem64[stack + frame.btype] = t1
                    bsz_s >>= 3

                    if t1 == 3 then
                        movi @err_s, ZSTD_ERR_CORRUPT
                        break
                    end
                    t0 = mem64[sc_s + ZstdDecState.block_max_size]
                    if bsz_s >u t0 then
                        movi @err_s, ZSTD_ERR_CORRUPT
                        break
                    end

                    match t1
                    when 0 then
                        // ---- Raw_Block ----
                        t0 = end_s
                        t0 -= p_s
                        if bsz_s >u t0 then
                            movi @err_s, ZSTD_ERR_TRUNCATED
                            break
                        end
                        a2 = mem64[sc_s + ZstdDecState.dst_cur]
                        t0 = mem64[sc_s + ZstdDecState.dst_end]
                        t0 -= a2
                        if bsz_s >u t0 then
                            movi @err_s, ZSTD_ERR_DST_TOO_SMALL
                            break
                        end
                        t0 = 0
                        while t0 <u bsz_s do
                            t1 = mem8[p_s + t0]
                            mem8[a2 + t0] = t1
                            t0 += 1
                        end
                        p_s += bsz_s
                        a2 += bsz_s
                        mem64[sc_s + ZstdDecState.dst_cur] = a2

                    when 1 then
                        // ---- RLE_Block (1 payload byte repeated bsz_s times) ----
                        if p_s >=u end_s then
                            movi @err_s, ZSTD_ERR_TRUNCATED
                            break
                        end
                        a3 = mem8[p_s]
                        p_s += 1
                        a2 = mem64[sc_s + ZstdDecState.dst_cur]
                        t0 = mem64[sc_s + ZstdDecState.dst_end]
                        t0 -= a2
                        if bsz_s >u t0 then
                            movi @err_s, ZSTD_ERR_DST_TOO_SMALL
                            break
                        end
                        t0 = 0
                        while t0 <u bsz_s do
                            mem8[a2 + t0] = a3
                            t0 += 1
                        end
                        a2 += bsz_s
                        mem64[sc_s + ZstdDecState.dst_cur] = a2

                    else
                        // ---- Compressed_Block ----
                        t0 = end_s
                        t0 -= p_s
                        if bsz_s >u t0 then
                            movi @err_s, ZSTD_ERR_TRUNCATED
                            break
                        end
                        a3 = p_s
                        a3 += bsz_s
                        mem64[stack + frame.blk_end] = a3

                        // 1. Literals section
                        a0 = p_s
                        a1 = a3
                        a2 = sc_s
                        invoke _zstd_decode_literals
                        if r0 <s 0 then
                            err_s = r0
                            break
                        end
                        p_s += r0

                        // 2. Sequences section
                        a0 = p_s
                        a1 = mem64[stack + frame.blk_end]
                        a2 = sc_s
                        invoke _zstd_decode_sequences
                        if r0 <s 0 then
                            err_s = r0
                            break
                        end
                        p_s = mem64[stack + frame.blk_end]
                    end

                    t0 = mem64[stack + frame.last_blk]
                end

                if err_s ~= ZSTD_OK then
                    break
                end

                // Verify exact FCS match if has_fcs == 1
                a2 = mem64[sc_s + ZstdDecState.dst_cur]
                a3 = mem64[sc_s + ZstdDecState.frame_start]
                a2 -= a3                    // frame_out_len
                t0 = mem8[sc_s + ZstdDecState.has_fcs]
                if t0 ~= 0 then
                    t1 = mem64[sc_s + ZstdDecState.fcs]
                    if a2 ~= t1 then
                        movi @err_s, ZSTD_ERR_CORRUPT
                        break
                    end
                end

                // Verify Content_Checksum (low 32 bits of XXH64(seed=0)) if has_csum == 1
                t0 = mem8[sc_s + ZstdDecState.has_csum]
                if t0 ~= 0 then
                    t1 = end_s
                    t1 -= p_s
                    if t1 <u 4 then
                        movi @err_s, ZSTD_ERR_TRUNCATED
                        break
                    end
                    a0 = a3                 // frame_start
                    a1 = a2                 // frame_out_len
                    invoke _zstd_xxh64
                    t0:32 = mem32[p_s]
                    p_s += 4
                    r0:32 := r0:32
                    if r0 ~= t0 then
                        movi @err_s, ZSTD_ERR_CHECKSUM
                        break
                    end
                end
            end

            if err_s ~= ZSTD_OK then
                r0 = 0
                r1 = err_s
            else
                r0 = mem64[sc_s + ZstdDecState.dst_cur]
                t0 = mem64[sc_s + ZstdDecState.dst_base]
                r0 -= t0
                r1 = ZSTD_OK
            end
        end
        ret
    end

// ============================================================================
// RFC 8878 Zstandard Encoder (RLE + Greedy LZ77 + Predefined-FSE + Raw Fallback)
// ============================================================================

// _zstd_bw_put(arg0=enc_state, arg1=val, arg2=nbits:0..32)
// Appends low `nbits` of `val` LSB-first into forward byte buffer; flushes complete bytes.
_zstd_bw_put:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let st_s @ abi.s0, nb_s @ abi.s1

        if a2 == 0 then
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, align 16
            st_s = a0
            nb_s = a2

            // Shift val left by current bw_bits and OR into bw_acc
            a0 = a1
            a1 = mem64[st_s + ZstdEncState.bw_bits]
            invoke _zstd_shl
            t0 = mem64[st_s + ZstdEncState.bw_acc]
            t0 |= res
            t1 = mem64[st_s + ZstdEncState.bw_bits]
            t1 += nb_s

            // Flush complete bytes while bw_bits >= 8
            a0 = mem64[st_s + ZstdEncState.bw_cur]
            a1 = mem64[st_s + ZstdEncState.bw_end]
            while t1 >=u 8 do
                if a0 <u a1 then
                    mem8[a0] = t0
                    a0 += 1
                else
                    a2 = 1
                    mem64[st_s + ZstdEncState.bw_err] = a2
                end
                t0 >>= 8
                t1 -= 8
            end
            mem64[st_s + ZstdEncState.bw_cur]  = a0
            mem64[st_s + ZstdEncState.bw_acc]  = t0
            mem64[st_s + ZstdEncState.bw_bits] = t1
        end
        ret
    end

// _zstd_fse_enc_init(arg0=dec_tbl, arg1=tbl_sz, arg2=sym) -> ret0=initial_state
_zstd_fse_enc_init:
    do
        let tbl @ abi.arg0, tsz @ abi.arg1, sym @ abi.arg2
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        t0 = 0
        while t0 <u tsz do
            t1 = t0
            t1 <<= 2
            t1:32 = mem32[tbl + t1]
            t1 &= 0xff
            if t1 == sym then
                res = t0
                ret
            end
            t0 += 1
        end
        res = 0
        ret
    end

// _zstd_fse_enc_step(arg0=dec_tbl, arg1=tbl_sz, arg2=sym, arg3=next_state, arg4=enc_state) -> ret0=prev_state
// Inverts the predefined FSE decoder table: finds row u with sym and base <= next_state < base + (1<<nb),
// emits (next_state - base) in nb bits, and returns u.
_zstd_fse_enc_step:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let tbl_s @ abi.s0, tsz_s @ abi.s1, sym_s @ abi.s2, nxt_s @ abi.s3, bw_s @ abi.s4, u_s @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(nb_v: u64, base_v: u64), align 16
            tbl_s = a0
            tsz_s = a1
            sym_s = a2
            nxt_s = a3
            bw_s  = a4
            u_s   = 0
            res   = 0

            while u_s <u tsz_s do
                t0 = u_s
                t0 <<= 2
                a4:32 = mem32[tbl_s + t0]
                t1 = a4
                t1 &= 0xff
                if t1 == sym_s then
                    t0 = a4
                    t0 >>= 8
                    t0 &= 0xff              // nb_bits
                    t1 = a4
                    t1 >>= 16               // baseline
                    if nxt_s >=u t1 then
                        mem64[stack + frame.nb_v]   = t0
                        mem64[stack + frame.base_v] = t1
                        a0 = 1
                        a1 = t0
                        invoke _zstd_shl    // 1 << nb_bits
                        t1 = mem64[stack + frame.base_v]
                        res += t1           // base + (1 << nb_bits)
                        if nxt_s <u res then
                            // Match! Emit (nxt_s - base_v) in nb_v bits and return u_s
                            a0 = bw_s
                            a1 = nxt_s
                            a1 -= t1
                            a2 = mem64[stack + frame.nb_v]
                            invoke _zstd_bw_put
                            res = u_s
                            break
                        end
                    end
                end
                u_s += 1
            end
        end
        ret
    end

// _zstd_ll_code(arg0=ll:0..65535) -> ret0=code (0..35)
_zstd_ll_code:
    do
        let ll @ abi.arg0, tbl @ abi.arg1
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        if ll <u 16 then
            res := ll
            ret
        end
        addr.near @tbl, _zstd_ll_base
        t0 = 35
        while t0 >=u 16 do
            t1 = t0
            t1 <<= 2
            t1:32 = mem32[tbl + t1]
            if ll >=u t1 then
                res = t0
                ret
            end
            t0 -= 1
        end
        res = 0
        ret
    end

// _zstd_ml_code(arg0=ml:3..65535) -> ret0=code (0..52)
_zstd_ml_code:
    do
        let ml @ abi.arg0, tbl @ abi.arg1
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        if ml <u 35 then
            res := ml
            res -= 3
            ret
        end
        addr.near @tbl, _zstd_ml_base
        t0 = 52
        while t0 >=u 32 do
            t1 = t0
            t1 <<= 2
            t1:32 = mem32[tbl + t1]
            if ml >=u t1 then
                res = t0
                ret
            end
            t0 -= 1
        end
        res = 0
        ret
    end

// compress(arg0=src, arg1=src_len, arg2=dst, arg3=dst_cap, arg4=scratch) -> (ret0=written, ret1=err)
// Emits 100% RFC 8878 compliant Zstandard frames with XXH64 checksum using RLE blocks,
// greedy LZ77 + Predefined-FSE Compressed blocks, and automatic Raw block fallback.
compress:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let src_s @ abi.s0, slen_s @ abi.s1, dcur_s @ abi.s2, dend_s @ abi.s3, sc_s @ abi.s4, pos_s @ abi.s5

        if a4 == 0 then
            r0 = 0
            movi @r1, ZSTD_ERR_INVALID
            ret
        end
        if a2 == 0 then
            r0 = 0
            movi @r1, ZSTD_ERR_INVALID
            ret
        end
        if a1 ~= 0 then
            if a0 == 0 then
                r0 = 0
                movi @r1, ZSTD_ERR_INVALID
                ret
            end
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(dbase: u64, blk_pos: u64, blk_len: u64, last_f: u64, lit_cnt: u64, seq_cnt: u64, ip_v: u64, anch_v: u64, blk_end: u64, m_pos: u64, m_len: u64, st_ll: u64, st_of: u64, st_ml: u64, seq_i: u64, ll_v: u64, ml_v: u64, of_v: u64, ll_c: u64, ml_c: u64, of_c: u64, comp_ok: u64), align 16
            src_s  = a0
            slen_s = a1
            dcur_s = a2
            dend_s = a2
            dend_s += a3
            sc_s   = a4
            mem64[stack + frame.dbase] = a2

            // Build predefined FSE decoder tables once in encoder scratch (for row-inversion encoding!)
            addr.near @a0, _zstd_ll_default_norm
            a1 = 35
            a2 = 6
            movi @a3, ZstdEncScratch.fse_ll
            a3 += sc_s
            movi @a4, ZstdEncScratch.fse_next
            a4 += sc_s
            invoke _zstd_fse_build

            addr.near @a0, _zstd_ml_default_norm
            a1 = 52
            a2 = 6
            movi @a3, ZstdEncScratch.fse_ml
            a3 += sc_s
            movi @a4, ZstdEncScratch.fse_next
            a4 += sc_s
            invoke _zstd_fse_build

            addr.near @a0, _zstd_of_default_norm
            a1 = 28
            a2 = 5
            movi @a3, ZstdEncScratch.fse_of
            a3 += sc_s
            movi @a4, ZstdEncScratch.fse_next
            a4 += sc_s
            invoke _zstd_fse_build

            // Zero 4096-entry u32 hash table
            movi @a0, ZstdEncScratch.hash
            a0 += sc_s
            t0 = 0
            t1 = 0
            movi @a1, ZSTD_ENC_HASH_SIZE * 4
            while t0 <u a1 do
                mem64[a0 + t0] = t1
                t0 += 8
            end

            // ---- Emit Frame Header (Magic + FHD + [Window_Descriptor] + FCS) ----
            t0 = dend_s
            t0 -= dcur_s
            if t0 <u 18 then
                // Check exact minimum frame header size (6B for <=255, 7B for <=65791, 9B for <=8MiB, 14B for >8MiB)
                if t0 <u 6 then
                    r0 = 0
                    movi @r1, ZSTD_ERR_DST_TOO_SMALL
                    goto .zc_done
                end
            end

            movi @t0, ZSTD_MAGIC
            mem32[dcur_s] = t0:32
            dcur_s += 4

            movi @t0, ZSTD_MAX_WINDOW_SZ
            if slen_s <=u t0 then
                // Single_Segment = 1, Content_Checksum = 1
                if slen_s <=u 255 then
                    t0 = 0x24
                    mem8[dcur_s] = t0
                    mem8[dcur_s + 1] = slen_s
                    dcur_s += 2
                else
                    movi @t1, 65791
                    if slen_s <=u t1 then
                        t0 = dend_s
                        t0 -= dcur_s
                        if t0 <u 3 then
                            r0 = 0
                            movi @r1, ZSTD_ERR_DST_TOO_SMALL
                            goto .zc_done
                        end
                        t0 = 0x64
                        mem8[dcur_s] = t0
                        t1 = slen_s
                        t1 -= 256
                        mem16[dcur_s + 1] = t1
                        dcur_s += 3
                    else
                        t0 = dend_s
                        t0 -= dcur_s
                        if t0 <u 5 then
                            r0 = 0
                            movi @r1, ZSTD_ERR_DST_TOO_SMALL
                            goto .zc_done
                        end
                        t0 = 0xa4
                        mem8[dcur_s] = t0
                        mem32[dcur_s + 1] = slen_s:32
                        dcur_s += 5
                    end
                end
            else
                // > 8 MiB: non-single-segment with explicit 8 MiB Window_Descriptor (0x68) + 8-byte FCS + checksum
                t0 = dend_s
                t0 -= dcur_s
                if t0 <u 10 then
                    r0 = 0
                    movi @r1, ZSTD_ERR_DST_TOO_SMALL
                    goto .zc_done
                end
                t0 = 0xc4                   // FCS_Flag=3 (8B), Single_Segment=0, Checksum=1
                mem8[dcur_s] = t0
                t0 = 0x68                   // window_log = 10 + 13 = 23 -> 8 MiB
                mem8[dcur_s + 1] = t0
                mem64[dcur_s + 2] = slen_s
                dcur_s += 10
            end

            // ---- Empty Input: emit single 0-length final Raw block ----
            if slen_s == 0 then
                t0 = dend_s
                t0 -= dcur_s
                if t0 <u 7 then
                    r0 = 0
                    movi @r1, ZSTD_ERR_DST_TOO_SMALL
                    goto .zc_done
                end
                t0 = 1                      // Last_Block=1, Block_Type=0 (Raw), Block_Size=0
                mem8[dcur_s + 0] = t0
                t0 = 0
                mem8[dcur_s + 1] = t0
                mem8[dcur_s + 2] = t0
                dcur_s += 3
                goto .zc_checksum
            end

            // ---- Block Loop (chunks <= ZSTD_ENC_MAX_BLK = 65535 bytes) ----
            pos_s = 0
            while pos_s <u slen_s do
                a2 = slen_s
                a2 -= pos_s
                movi @t0, ZSTD_ENC_MAX_BLK
                if a2 >u t0 then
                    a2 = t0
                end
                mem64[stack + frame.blk_pos] = pos_s
                mem64[stack + frame.blk_len] = a2

                t0 = pos_s
                t0 += a2
                if t0 == slen_s then
                    t1 = 1
                else
                    t1 = 0
                end
                mem64[stack + frame.last_f] = t1

                // 1. Check if entire block is a single repeated byte -> 4-byte RLE block!
                a3 = mem8[src_s + pos_s]
                t0 = 1
                while t0 <u a2 do
                    a4 = pos_s
                    a4 += t0
                    t1 = mem8[src_s + a4]
                    if t1 ~= a3 then
                        break
                    end
                    t0 += 1
                end
                if t0 == a2 then
                    if a2 >=u 2 then
                        t0 = dend_s
                        t0 -= dcur_s
                        if t0 <u 4 then
                            r0 = 0
                            movi @r1, ZSTD_ERR_DST_TOO_SMALL
                            goto .zc_done
                        end
                        // Header = (blk_len << 3) | (1 << 1) | last_f
                        t1 = a2
                        t1 <<= 3
                        t1 |= 2
                        t0 = mem64[stack + frame.last_f]
                        t1 |= t0
                        mem8[dcur_s + 0] = t1
                        t1 >>= 8
                        mem8[dcur_s + 1] = t1
                        t1 >>= 8
                        mem8[dcur_s + 2] = t1
                        mem8[dcur_s + 3] = a3
                        dcur_s += 4
                        pos_s += a2
                        continue
                    end
                end

                // 2. Greedy 4-byte hash LZ77 over [pos_s, pos_s + blk_len)
                t0 = 0
                mem64[stack + frame.lit_cnt] = t0
                mem64[stack + frame.seq_cnt] = t0
                mem64[stack + frame.anch_v]  = pos_s
                mem64[stack + frame.ip_v]    = pos_s
                t0 = pos_s
                t0 += a2
                mem64[stack + frame.blk_end] = t0

                // Match limit = blk_end - 4
                if a2 >=u 8 then
                    a5 = t0
                    a5 -= 4                     // match_limit
                    while pos_s <=u a5 do
                        t0 = mem64[stack + frame.seq_cnt]
                        movi @t1, ZSTD_ENC_MAX_SEQS
                        if t0 >=u t1 then
                            break
                        end

                        // Hash 4 bytes at src_s + pos_s -> 12-bit index
                        a0:32 = mem32[src_s + pos_s]
                        movi @t0, 2654435761
                        a1 = a0
                        a1 *= t0
                        a1 >>= 20
                        a1 &= 0xfff             // hash slot 0..4095

                        movi @a2, ZstdEncScratch.hash
                        a2 += sc_s
                        t0 = a1
                        t0 <<= 2
                        a3:32 = mem32[a2 + t0]  // cand_pos_plus_1
                        t1 = pos_s
                        t1 += 1
                        mem32[a2 + t0] = t1:32

                        // Validate candidate: non-zero, dist in [1..ZSTD_MAX_WINDOW_SZ], 4 bytes match!
                        a4 = 0                  // found_match flag
                        if a3 ~= 0 then
                            a3 -= 1
                            if a3 <u pos_s then
                                t0 = pos_s
                                t0 -= a3
                                movi @t1, ZSTD_MAX_WINDOW_SZ
                                if t0 <=u t1 then
                                    t1:32 = mem32[src_s + a3]
                                    if t1 == a0 then
                                        a4 = 1
                                    end
                                end
                            end
                        end

                        if a4 == 0 then
                            pos_s += 1
                            continue
                        end

                        // Extend match forward up to blk_end
                        mem64[stack + frame.m_pos] = a3
                        a2 = 4
                        a4 = mem64[stack + frame.blk_end]
                        a4 -= pos_s             // max possible match length
                        while a2 <u a4 do
                            t0 = a3
                            t0 += a2
                            t0 = mem8[src_s + t0]
                            t1 = pos_s
                            t1 += a2
                            t1 = mem8[src_s + t1]
                            if t0 ~= t1 then
                                break
                            end
                            a2 += 1
                        end
                        mem64[stack + frame.m_len] = a2

                        // Copy literals [anch_v .. pos_s) into lit_buf
                        a0 = mem64[stack + frame.anch_v]
                        a1 = pos_s
                        a1 -= a0                // lit_len
                        movi @a4, ZstdEncScratch.lit_buf
                        a4 += sc_s
                        t0 = mem64[stack + frame.lit_cnt]
                        a4 += t0
                        t1 = 0
                        while t1 <u a1 do
                            a3 = a0
                            a3 += t1
                            a3 = mem8[src_s + a3]
                            mem8[a4 + t1] = a3
                            t1 += 1
                        end
                        t0 += a1
                        mem64[stack + frame.lit_cnt] = t0

                        // Record sequence: lit_len:u16 | (match_len:u16 << 16) | ((dist + 3):u32 << 32)
                        a3 = pos_s
                        t0 = mem64[stack + frame.m_pos]
                        a3 -= t0
                        a3 += 3                 // raw_off = dist + 3 (explicit, no repeat-offset dependency!)
                        a3 <<= 32
                        a2 = mem64[stack + frame.m_len]
                        a2 <<= 16
                        a3 |= a2
                        a3 |= a1                // lit_len
                        movi @a4, ZstdEncScratch.seq_buf
                        a4 += sc_s
                        t0 = mem64[stack + frame.seq_cnt]
                        t1 = t0
                        t1 <<= 3
                        mem64[a4 + t1] = a3
                        t0 += 1
                        mem64[stack + frame.seq_cnt] = t0

                        // Advance pos_s += match_len and set anch_v = pos_s
                        a2 = mem64[stack + frame.m_len]
                        pos_s += a2
                        mem64[stack + frame.anch_v] = pos_s
                    end
                end

                // Copy trailing literals [anch_v .. blk_end) into lit_buf
                a0 = mem64[stack + frame.anch_v]
                a1 = mem64[stack + frame.blk_end]
                a1 -= a0
                if a1 ~= 0 then
                    movi @a4, ZstdEncScratch.lit_buf
                    a4 += sc_s
                    t0 = mem64[stack + frame.lit_cnt]
                    a4 += t0
                    t1 = 0
                    while t1 <u a1 do
                        a3 = a0
                        a3 += t1
                        a3 = mem8[src_s + a3]
                        mem8[a4 + t1] = a3
                        t1 += 1
                    end
                    t0 += a1
                    mem64[stack + frame.lit_cnt] = t0
                end

                // 3. Try emitting Compressed block if seq_cnt > 0; fallback to Raw if not smaller!
                t0 = 0
                mem64[stack + frame.comp_ok] = t0
                a2 = mem64[stack + frame.seq_cnt]
                if a2 ~= 0 then
                    // Trial budget = min(dend_s, dcur_s + 3 + blk_len - 1) so compressed MUST beat Raw!
                    a3 = dcur_s
                    a3 += 3
                    t0 = mem64[stack + frame.blk_len]
                    a3 += t0
                    a3 -= 1
                    if a3 >u dend_s then
                        a3 = dend_s
                    end
                    a4 = dcur_s
                    a4 += 3                 // payload start after 3-byte block header
                    if a4 <u a3 then
                        // Init bitstream writer struct with trial budget
                        mem64[sc_s + ZstdEncState.bw_cur]  = a4
                        mem64[sc_s + ZstdEncState.bw_end]  = a3
                        t0 = 0
                        mem64[sc_s + ZstdEncState.bw_acc]  = t0
                        mem64[sc_s + ZstdEncState.bw_bits] = t0
                        mem64[sc_s + ZstdEncState.bw_err]  = t0

                        // 3a. Emit Raw Literals Section (header 1/2/3B + lit_cnt bytes)
                        a0 = mem64[stack + frame.lit_cnt]
                        if a0 <u 32 then
                            t0 = a0
                            t0 <<= 3            // type=0 (Raw), size_fmt=0
                            mem8[a4] = t0
                            a4 += 1
                        else
                            movi @t1, 4096
                            if a0 <u t1 then
                                t0 = a3
                                t0 -= a4
                                if t0 <u 2 then
                                    t1 = 1
                                    mem64[sc_s + ZstdEncState.bw_err] = t1
                                else
                                    t0 = a0
                                    t0 <<= 4
                                    t0 |= 0x04      // type=0, size_fmt=1 (2B)
                                    mem8[a4 + 0] = t0
                                    t0 >>= 8
                                    mem8[a4 + 1] = t0
                                    a4 += 2
                                end
                            else
                                t0 = a3
                                t0 -= a4
                                if t0 <u 3 then
                                    t1 = 1
                                    mem64[sc_s + ZstdEncState.bw_err] = t1
                                else
                                    t0 = a0
                                    t0 <<= 4
                                    t0 |= 0x0c      // type=0, size_fmt=3 (3B)
                                    mem8[a4 + 0] = t0
                                    t0 >>= 8
                                    mem8[a4 + 1] = t0
                                    t0 >>= 8
                                    mem8[a4 + 2] = t0
                                    a4 += 3
                                end
                            end
                        end

                        t0 = mem64[sc_s + ZstdEncState.bw_err]
                        if t0 == 0 then
                            t1 = a3
                            t1 -= a4
                            if a0 >u t1 then
                                t1 = 1
                                mem64[sc_s + ZstdEncState.bw_err] = t1
                            else
                                movi @a5, ZstdEncScratch.lit_buf
                                a5 += sc_s
                                t0 = 0
                                while t0 <u a0 do
                                    t1 = mem8[a5 + t0]
                                    mem8[a4 + t0] = t1
                                    t0 += 1
                                end
                                a4 += a0
                            end
                        end

                        // 3b. Emit Sequences Header (Number_of_Sequences + Compression_Modes = 0x00)
                        t0 = mem64[sc_s + ZstdEncState.bw_err]
                        if t0 == 0 then
                            a0 = mem64[stack + frame.seq_cnt]
                            t1 = a3
                            t1 -= a4
                            if t1 <u 4 then
                                t1 = 1
                                mem64[sc_s + ZstdEncState.bw_err] = t1
                            else
                                if a0 <u 128 then
                                    mem8[a4] = a0
                                    a4 += 1
                                else
                                    t0 = a0
                                    t0 >>= 8
                                    t0 += 128
                                    mem8[a4 + 0] = t0
                                    mem8[a4 + 1] = a0
                                    a4 += 2
                                end
                                t0 = 0          // Compression_Modes = 0x00 (all Predefined FSE!)
                                mem8[a4] = t0
                                a4 += 1
                                mem64[sc_s + ZstdEncState.bw_cur] = a4
                            end
                        end

                        // 3c. Reverse-encode sequences N-1 .. 0 using Predefined-FSE row inversion!
                        t0 = mem64[sc_s + ZstdEncState.bw_err]
                        if t0 == 0 then
                            a0 = mem64[stack + frame.seq_cnt]
                            a0 -= 1
                            mem64[stack + frame.seq_i] = a0

                            while a0 >=s 0 do
                                // Unpack seq_buf[seq_i]
                                movi @a4, ZstdEncScratch.seq_buf
                                a4 += sc_s
                                t0 = a0
                                t0 <<= 3
                                a5 = mem64[a4 + t0]
                                t0 = a5
                                t0 &= 0xffff
                                mem64[stack + frame.ll_v] = t0
                                t0 = a5
                                t0 >>= 16
                                t0 &= 0xffff
                                mem64[stack + frame.ml_v] = t0
                                t0 = a5
                                t0 >>= 32
                                mem64[stack + frame.of_v] = t0

                                // Compute codes: ll_c, ml_c, of_c
                                a0 = mem64[stack + frame.ll_v]
                                invoke _zstd_ll_code
                                mem64[stack + frame.ll_c] = r0

                                a0 = mem64[stack + frame.ml_v]
                                invoke _zstd_ml_code
                                mem64[stack + frame.ml_c] = r0

                                a0 = mem64[stack + frame.of_v]
                                invoke _zstd_highbit32
                                mem64[stack + frame.of_c] = r0

                                // Last sequence (seq_i == seq_cnt - 1): init FSE states (0 bits)
                                // Earlier sequences: emit inverse transitions in order OF, ML, LL!
                                t0 = mem64[stack + frame.seq_i]
                                t1 = mem64[stack + frame.seq_cnt]
                                t1 -= 1
                                if t0 == t1 then
                                    movi @a0, ZstdEncScratch.fse_ll
                                    a0 += sc_s
                                    a1 = 64
                                    a2 = mem64[stack + frame.ll_c]
                                    invoke _zstd_fse_enc_init
                                    mem64[stack + frame.st_ll] = r0

                                    movi @a0, ZstdEncScratch.fse_of
                                    a0 += sc_s
                                    a1 = 32
                                    a2 = mem64[stack + frame.of_c]
                                    invoke _zstd_fse_enc_init
                                    mem64[stack + frame.st_of] = r0

                                    movi @a0, ZstdEncScratch.fse_ml
                                    a0 += sc_s
                                    a1 = 64
                                    a2 = mem64[stack + frame.ml_c]
                                    invoke _zstd_fse_enc_init
                                    mem64[stack + frame.st_ml] = r0
                                else
                                    // Transition OF
                                    movi @a0, ZstdEncScratch.fse_of
                                    a0 += sc_s
                                    a1 = 32
                                    a2 = mem64[stack + frame.of_c]
                                    a3 = mem64[stack + frame.st_of]
                                    a4 = sc_s
                                    invoke _zstd_fse_enc_step
                                    mem64[stack + frame.st_of] = r0

                                    // Transition ML
                                    movi @a0, ZstdEncScratch.fse_ml
                                    a0 += sc_s
                                    a1 = 64
                                    a2 = mem64[stack + frame.ml_c]
                                    a3 = mem64[stack + frame.st_ml]
                                    a4 = sc_s
                                    invoke _zstd_fse_enc_step
                                    mem64[stack + frame.st_ml] = r0

                                    // Transition LL
                                    movi @a0, ZstdEncScratch.fse_ll
                                    a0 += sc_s
                                    a1 = 64
                                    a2 = mem64[stack + frame.ll_c]
                                    a3 = mem64[stack + frame.st_ll]
                                    a4 = sc_s
                                    invoke _zstd_fse_enc_step
                                    mem64[stack + frame.st_ll] = r0
                                end

                                // Emit extra bits in exact reverse-of-decode order: LL, ML, OF!
                                // 1. LL extra
                                a4 = mem64[stack + frame.ll_c]
                                addr.near @a5, _zstd_ll_bits
                                a2 = mem8[a5 + a4]
                                if a2 ~= 0 then
                                    a4 <<= 2
                                    addr.near @a5, _zstd_ll_base
                                    t0:32 = mem32[a5 + a4]
                                    a1 = mem64[stack + frame.ll_v]
                                    a1 -= t0
                                    a0 = sc_s
                                    invoke _zstd_bw_put
                                end

                                // 2. ML extra
                                a4 = mem64[stack + frame.ml_c]
                                addr.near @a5, _zstd_ml_bits
                                a2 = mem8[a5 + a4]
                                if a2 ~= 0 then
                                    a4 <<= 2
                                    addr.near @a5, _zstd_ml_base
                                    t0:32 = mem32[a5 + a4]
                                    a1 = mem64[stack + frame.ml_v]
                                    a1 -= t0
                                    a0 = sc_s
                                    invoke _zstd_bw_put
                                end

                                // 3. OF extra: low `of_c` bits of `of_v`
                                a2 = mem64[stack + frame.of_c]
                                if a2 ~= 0 then
                                    a0 = 1
                                    a1 = a2
                                    invoke _zstd_shl
                                    r0 -= 1
                                    a1 = mem64[stack + frame.of_v]
                                    a1 &= r0
                                    a2 = mem64[stack + frame.of_c]
                                    a0 = sc_s
                                    invoke _zstd_bw_put
                                end

                                t0 = mem64[sc_s + ZstdEncState.bw_err]
                                if t0 ~= 0 then
                                    break
                                end

                                a0 = mem64[stack + frame.seq_i]
                                a0 -= 1
                                mem64[stack + frame.seq_i] = a0
                            end

                            // Flush initial decoder states in reverse-of-decode order: ML (6b), OF (5b), LL (6b), then sentinel '1' (1b)!
                            t0 = mem64[sc_s + ZstdEncState.bw_err]
                            if t0 == 0 then
                                a0 = sc_s
                                a1 = mem64[stack + frame.st_ml]
                                a2 = 6
                                invoke _zstd_bw_put

                                a0 = sc_s
                                a1 = mem64[stack + frame.st_of]
                                a2 = 5
                                invoke _zstd_bw_put

                                a0 = sc_s
                                a1 = mem64[stack + frame.st_ll]
                                a2 = 6
                                invoke _zstd_bw_put

                                a0 = sc_s
                                a1 = 1
                                a2 = 1
                                invoke _zstd_bw_put

                                // Pad remaining partial byte (if bw_bits > 0)
                                t1 = mem64[sc_s + ZstdEncState.bw_bits]
                                if t1 ~= 0 then
                                    a4 = mem64[sc_s + ZstdEncState.bw_cur]
                                    a5 = mem64[sc_s + ZstdEncState.bw_end]
                                    if a4 <u a5 then
                                        t0 = mem64[sc_s + ZstdEncState.bw_acc]
                                        mem8[a4] = t0
                                        a4 += 1
                                        mem64[sc_s + ZstdEncState.bw_cur] = a4
                                    else
                                        t0 = 1
                                        mem64[sc_s + ZstdEncState.bw_err] = t0
                                    end
                                end
                            end

                            // Commit Compressed block if no overflow!
                            t0 = mem64[sc_s + ZstdEncState.bw_err]
                            if t0 == 0 then
                                a4 = mem64[sc_s + ZstdEncState.bw_cur]
                                t1 = a4
                                t1 -= dcur_s
                                t1 -= 3         // compressed payload size
                                t1 <<= 3
                                t1 |= 4         // Block_Type = 2 (Compressed)
                                t0 = mem64[stack + frame.last_f]
                                t1 |= t0
                                mem8[dcur_s + 0] = t1
                                t1 >>= 8
                                mem8[dcur_s + 1] = t1
                                t1 >>= 8
                                mem8[dcur_s + 2] = t1
                                dcur_s = a4
                                t0 = 1
                                mem64[stack + frame.comp_ok] = t0
                            end
                        end
                    end
                end

                // 4. Raw block fallback if Compressed wasn't smaller
                t0 = mem64[stack + frame.comp_ok]
                if t0 == 0 then
                    a2 = mem64[stack + frame.blk_len]
                    t0 = dend_s
                    t0 -= dcur_s
                    t1 = a2
                    t1 += 3
                    if t1 >u t0 then
                        r0 = 0
                        movi @r1, ZSTD_ERR_DST_TOO_SMALL
                        goto .zc_done
                    end
                    t1 = a2
                    t1 <<= 3                // Block_Type = 0 (Raw)
                    t0 = mem64[stack + frame.last_f]
                    t1 |= t0
                    mem8[dcur_s + 0] = t1
                    t1 >>= 8
                    mem8[dcur_s + 1] = t1
                    t1 >>= 8
                    mem8[dcur_s + 2] = t1
                    dcur_s += 3

                    a3 = mem64[stack + frame.blk_pos]
                    t0 = 0
                    while t0 <u a2 do
                        a4 = a3
                        a4 += t0
                        t1 = mem8[src_s + a4]
                        mem8[dcur_s + t0] = t1
                        t0 += 1
                    end
                    dcur_s += a2
                end

                pos_s = mem64[stack + frame.blk_pos]
                t0 = mem64[stack + frame.blk_len]
                pos_s += t0
            end

        .zc_checksum:
            // Append 4-byte LE XXH64(seed=0) Content_Checksum
            t0 = dend_s
            t0 -= dcur_s
            if t0 <u 4 then
                r0 = 0
                movi @r1, ZSTD_ERR_DST_TOO_SMALL
                goto .zc_done
            end
            a0 = src_s
            a1 = slen_s
            invoke _zstd_xxh64
            mem32[dcur_s] = r0:32
            dcur_s += 4

            r0 = dcur_s
            t0 = mem64[stack + frame.dbase]
            r0 -= t0
            r1 = ZSTD_OK
        .zc_done:
        end
        ret
    end

// ============================================================================
// Immutable RFC 8878 Predefined Tables & XXH64 Primes (in region text; 0B on import)
// ============================================================================

align 8
_zstd_xxh_primes:
    qword 0x9E3779B185EBCA87                // P1
    qword 0xC2B2AE3D27D4EB4F                // P2
    qword 0x165667B19E3779F9                // P3
    qword 0x85EBCA77C2B2AE63                // P4
    qword 0x27D4EB2F165667C5                // P5

align 2
// RFC 8878 §3.1.1.3.2.2 Predefined FSE distributions (0xFFFF = -1)
_zstd_ll_default_norm:
    word 4, 3, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 1, 1, 1
    word 2, 2, 2, 2, 2, 2, 2, 2, 2, 3, 2, 1, 1, 1, 1, 1
    word 65535, 65535, 65535, 65535

_zstd_ml_default_norm:
    word 1, 4, 3, 2, 2, 2, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1
    word 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1
    word 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 65535, 65535
    word 65535, 65535, 65535, 65535, 65535

_zstd_of_default_norm:
    word 1, 1, 1, 1, 1, 1, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1
    word 1, 1, 1, 1, 1, 1, 1, 1, 65535, 65535, 65535, 65535, 65535

align 4
// RFC 8878 §3.1.1.3.2.1.1 LL & ML baselines (u32) and extra bits (u8)
_zstd_ll_base:
    dword 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15
    dword 16, 18, 20, 22, 24, 28, 32, 40, 48, 64, 128, 256, 512, 1024, 2048, 4096
    dword 8192, 16384, 32768, 65536

_zstd_ml_base:
    dword 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18
    dword 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34
    dword 35, 37, 39, 41, 43, 47, 51, 59, 67, 83, 99, 131, 259, 515, 1027, 2051
    dword 4099, 8195, 16387, 32771, 65539

_zstd_ll_bits:
    byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    byte 1, 1, 1, 1, 2, 2, 3, 3, 4, 6, 7, 8, 9, 10, 11, 12
    byte 13, 14, 15, 16

_zstd_ml_bits:
    byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    byte 1, 1, 1, 1, 2, 2, 3, 3, 4, 4, 5, 7, 8, 9, 10, 11
    byte 12, 13, 14, 15, 16
align 4

end
