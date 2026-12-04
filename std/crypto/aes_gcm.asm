// std/crypto/aes_gcm.asm — Layer 1: Dual-Arch FIPS 197 AES-128/AES-256 & NIST SP 800-38D GCM AEAD
// Dependencies: none (freestanding, zero OS, zero heap, zero hidden mutable globals)
// Emits 0 bytes on import. 100% pure portable `do ... end` (only PC-relative `addr` uses arch arms).
// Supports both AArch64 (--target aapcs64) and x86-64 (--target sysv_x64).

if_arch x86
    bits 64
end

// ============================================================================
// Constants & Structs (C layout)
// ============================================================================
AES128_KEY_SIZE    = 16
AES256_KEY_SIZE    = 32
AES_BLOCK_SIZE     = 16
AES_GCM_NONCE_SIZE = 12
AES_GCM_TAG_SIZE   = 16

struct AesGcmParams, layout=c
    key:     u64                // +0   *const u8 (16 bytes for AES-128, 32 bytes for AES-256)
    nonce:   u64                // +8   *const u8 (12 bytes)
    aad:     u64                // +16  *const u8 (aad_len bytes)
    aad_len: u64                // +24  usize
    src:     u64                // +32  *const u8 (len bytes)
    dst:     u64                // +40  *u8 (len bytes)
    len:     u64                // +48  usize
    tag:     u64                // +56  *u8 / *const u8 (16 bytes)
end
assert AesGcmParams.SIZE == 64
assert AesGcmParams.key == 0
assert AesGcmParams.nonce == 8
assert AesGcmParams.aad == 16
assert AesGcmParams.aad_len == 24
assert AesGcmParams.src == 32
assert AesGcmParams.dst == 40
assert AesGcmParams.len == 48
assert AesGcmParams.tag == 56

struct AesCtx, layout=c
    rk:     u32[60]             // +0..239   expanded round keys (44 words AES-128, 60 words AES-256)
    rounds: u64                 // +240..247 10 for AES-128, 14 for AES-256
end
assert AesCtx.SIZE == 248
assert AesCtx.rk == 0
assert AesCtx.rounds == 240

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

contract aes_sub_word
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg2, abi.arg3, abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function aes128_init(ctx: *AesCtx, key16: *const u8)
contract aes128_init
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// hydro: function aes256_init(ctx: *AesCtx, key32: *const u8)
contract aes256_init
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// hydro: function aes_encrypt_block(ctx: *const AesCtx, in16: *const u8, out16: *u8)
contract aes_encrypt_block
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end

// hydro: function ghash_mul(x16: *u8, h16: *const u8)
contract ghash_mul
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

contract gcm_gctr
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 224
    stack_net 0
end

contract gcm_ghash_update
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 144
    stack_net 0
end

contract gcm_compute_tag
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 320
    stack_net 0
end

contract gcm_seal_ctx
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 400
    stack_net 0
end

contract gcm_open_ctx
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 416
    stack_net 0
end

// hydro: function aes128_gcm_seal(params: *const AesGcmParams): bool
contract aes128_gcm_seal
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 704
    stack_net 0
end

// hydro: function aes128_gcm_open(params: *const AesGcmParams): bool
contract aes128_gcm_open
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 720
    stack_net 0
end

// hydro: function aes256_gcm_seal(params: *const AesGcmParams): bool
contract aes256_gcm_seal
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 704
    stack_net 0
end

// hydro: function aes256_gcm_open(params: *const AesGcmParams): bool
contract aes256_gcm_open
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 720
    stack_net 0
end

// ============================================================================
// Read-Only Constants Region (FIPS 197 Forward S-Box & Rcon)
// ============================================================================
region rodata, align=16

aes_sbox:
    byte 0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76
    byte 0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0
    byte 0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15
    byte 0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75
    byte 0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84
    byte 0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf
    byte 0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8
    byte 0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2
    byte 0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73
    byte 0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb
    byte 0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79
    byte 0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08
    byte 0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a
    byte 0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e
    byte 0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf
    byte 0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16
assert $ - aes_sbox == 256

aes_rcon:
    byte 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36
assert $ - aes_rcon == 10

end

// ============================================================================
// Implementation
// ============================================================================
region text, align=16

// ---- Internal: aes_sub_word(w: u32, sbox: *const u8) -> u32 ----
align 4
aes_sub_word:
    do
        let w @ abi.arg0, sbox @ abi.arg1
        let acc @ abi.arg2, idx @ abi.arg3, b @ abi.t0, rv @ abi.ret0

        idx:32 = w:32
        idx:32 >>= 24
        b = mem8[sbox + idx]
        acc:32 = b:32
        acc:32 <<= 24

        idx:32 = w:32
        idx:32 >>= 16
        idx:32 &= 0xff
        b = mem8[sbox + idx]
        b:32 <<= 16
        acc:32 |= b:32

        idx:32 = w:32
        idx:32 >>= 8
        idx:32 &= 0xff
        b = mem8[sbox + idx]
        b:32 <<= 8
        acc:32 |= b:32

        idx:32 = w:32
        idx:32 &= 0xff
        b = mem8[sbox + idx]
        acc:32 |= b:32

        rv:32 = acc:32
        ret
    end

// ---- FIPS 197 §5.2: aes128_init(ctx: *AesCtx, key16: *const u8) ----
align 4
aes128_init:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let ctx_s @ abi.s0, sbox_s @ abi.s1, rcon_s @ abi.s2, i_s @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            ctx_s = a0
            if_arch aarch64
                addr @sbox_s, aes_sbox
                addr @rcon_s, aes_rcon
            elseif_arch x86
                lea @sbox_s, [rel aes_sbox]
                lea @rcon_s, [rel aes_rcon]
            end

            t0 = 10
            mem64[ctx_s + AesCtx.rounds] = t0

            // Load initial 4 big-endian u32 words from key16
            i_s = 0
            while i_s <u 4 do
                a2 = i_s
                a2 <<= 2
                a3 = mem8[a1 + a2]
                a3:32 <<= 24
                a4 = a2
                a4 += 1
                t0 = mem8[a1 + a4]
                t0:32 <<= 16
                a3:32 |= t0:32
                a4 += 1
                t0 = mem8[a1 + a4]
                t0:32 <<= 8
                a3:32 |= t0:32
                a4 += 1
                t0 = mem8[a1 + a4]
                a3:32 |= t0:32
                mem32[ctx_s + i_s * 4] = a3:32
                i_s += 1
            end

            // Expand w[4..43]
            while i_s <u 44 do
                a2 = i_s
                a2 -= 1
                a3 = mem32[ctx_s + a2 * 4]

                t0 = i_s
                t0 &= 3
                if t0 == 0 then
                    // RotWord(a3)
                    t1:32 = a3:32
                    a3:32 <<= 8
                    t1:32 >>= 24
                    a3:32 |= t1:32

                    // SubWord
                    a0:32 = a3:32
                    a1 = sbox_s
                    invoke aes_sub_word
                    a3:32 = rv:32

                    // XOR Rcon[i/4 - 1] << 24
                    a4 = i_s
                    a4 >>= 2
                    a4 -= 1
                    t0 = mem8[rcon_s + a4]
                    t0:32 <<= 24
                    a3:32 ~= t0:32
                end

                a2 = i_s
                a2 -= 4
                t0 = mem32[ctx_s + a2 * 4]
                a3:32 ~= t0:32
                mem32[ctx_s + i_s * 4] = a3:32
                i_s += 1
            end
        end
        ret
    end

// ---- FIPS 197 §5.2: aes256_init(ctx: *AesCtx, key32: *const u8) ----
align 4
aes256_init:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let ctx_s @ abi.s0, sbox_s @ abi.s1, rcon_s @ abi.s2, i_s @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            ctx_s = a0
            if_arch aarch64
                addr @sbox_s, aes_sbox
                addr @rcon_s, aes_rcon
            elseif_arch x86
                lea @sbox_s, [rel aes_sbox]
                lea @rcon_s, [rel aes_rcon]
            end

            t0 = 14
            mem64[ctx_s + AesCtx.rounds] = t0

            // Load initial 8 big-endian u32 words from key32
            i_s = 0
            while i_s <u 8 do
                a2 = i_s
                a2 <<= 2
                a3 = mem8[a1 + a2]
                a3:32 <<= 24
                a4 = a2
                a4 += 1
                t0 = mem8[a1 + a4]
                t0:32 <<= 16
                a3:32 |= t0:32
                a4 += 1
                t0 = mem8[a1 + a4]
                t0:32 <<= 8
                a3:32 |= t0:32
                a4 += 1
                t0 = mem8[a1 + a4]
                a3:32 |= t0:32
                mem32[ctx_s + i_s * 4] = a3:32
                i_s += 1
            end

            // Expand w[8..59]
            while i_s <u 60 do
                a2 = i_s
                a2 -= 1
                a3 = mem32[ctx_s + a2 * 4]

                t0 = i_s
                t0 &= 7
                if t0 == 0 then
                    // RotWord(a3)
                    t1:32 = a3:32
                    a3:32 <<= 8
                    t1:32 >>= 24
                    a3:32 |= t1:32

                    // SubWord
                    a0:32 = a3:32
                    a1 = sbox_s
                    invoke aes_sub_word
                    a3:32 = rv:32

                    // XOR Rcon[i/8 - 1] << 24
                    a4 = i_s
                    a4 >>= 3
                    a4 -= 1
                    t0 = mem8[rcon_s + a4]
                    t0:32 <<= 24
                    a3:32 ~= t0:32
                else
                    if t0 == 4 then
                        a0:32 = a3:32
                        a1 = sbox_s
                        invoke aes_sub_word
                        a3:32 = rv:32
                    end
                end

                a2 = i_s
                a2 -= 8
                t0 = mem32[ctx_s + a2 * 4]
                a3:32 ~= t0:32
                mem32[ctx_s + i_s * 4] = a3:32
                i_s += 1
            end
        end
        ret
    end

// ---- FIPS 197 §5.1: aes_encrypt_block(ctx: *const AesCtx, in16: *const u8, out16: *u8) ----
// In-place safe (in16 == out16).
align 4
aes_encrypt_block:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let ctx_s @ abi.s0, out_s @ abi.s1, st_p @ abi.s2
        let sbox_s @ abi.s3, r_s @ abi.s4, rounds_s @ abi.s5
        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(st: u8[16]), align 16
            ctx_s = a0
            out_s = a2
            addr_stack @st_p, frame.st
            if_arch aarch64
                addr @sbox_s, aes_sbox
            elseif_arch x86
                lea @sbox_s, [rel aes_sbox]
            end
            rounds_s = mem64[ctx_s + AesCtx.rounds]

            // Copy in16 -> st[0..15]
            t0 = mem64[a1 + 0]
            mem64[st_p + 0] = t0
            t0 = mem64[a1 + 8]
            mem64[st_p + 8] = t0

            // Initial AddRoundKey (round 0)
            a3 = 0
            while a3 <u 4 do
                a4 = mem32[ctx_s + a3 * 4]
                a5 = a3
                a5 <<= 2

                t0 = a4
                t0 >>= 24
                t1 = mem8[st_p + a5]
                t1 ~= t0
                mem8[st_p + a5] = t1

                a5 += 1
                t0 = a4
                t0 >>= 16
                t0 &= 0xff
                t1 = mem8[st_p + a5]
                t1 ~= t0
                mem8[st_p + a5] = t1

                a5 += 1
                t0 = a4
                t0 >>= 8
                t0 &= 0xff
                t1 = mem8[st_p + a5]
                t1 ~= t0
                mem8[st_p + a5] = t1

                a5 += 1
                t0 = a4
                t0 &= 0xff
                t1 = mem8[st_p + a5]
                t1 ~= t0
                mem8[st_p + a5] = t1

                a3 += 1
            end

            // Rounds 1 .. rounds
            r_s = 1
            while r_s <=u rounds_s do
                // SubBytes
                a3 = 0
                while a3 <u 16 do
                    t0 = mem8[st_p + a3]
                    t1 = mem8[sbox_s + t0]
                    mem8[st_p + a3] = t1
                    a3 += 1
                end

                // ShiftRows
                // Row 1: (1, 5, 9, 13) <- (5, 9, 13, 1)
                t0 = mem8[st_p + 1]
                t1 = mem8[st_p + 5]
                mem8[st_p + 1] = t1
                t1 = mem8[st_p + 9]
                mem8[st_p + 5] = t1
                t1 = mem8[st_p + 13]
                mem8[st_p + 9] = t1
                mem8[st_p + 13] = t0

                // Row 2: (2, 6, 10, 14) <- (10, 14, 2, 6)
                t0 = mem8[st_p + 2]
                t1 = mem8[st_p + 10]
                mem8[st_p + 2] = t1
                mem8[st_p + 10] = t0
                t0 = mem8[st_p + 6]
                t1 = mem8[st_p + 14]
                mem8[st_p + 6] = t1
                mem8[st_p + 14] = t0

                // Row 3: (3, 7, 11, 15) <- (15, 3, 7, 11)
                t0 = mem8[st_p + 15]
                t1 = mem8[st_p + 11]
                mem8[st_p + 15] = t1
                t1 = mem8[st_p + 7]
                mem8[st_p + 11] = t1
                t1 = mem8[st_p + 3]
                mem8[st_p + 7] = t1
                mem8[st_p + 3] = t0

                // MixColumns (all rounds except final round)
                if r_s <u rounds_s then
                    a0 = 0
                    while a0 <u 16 do
                        a1 = mem8[st_p + a0]
                        t0 = a0
                        t0 += 1
                        a2 = mem8[st_p + t0]
                        t0 += 1
                        a3 = mem8[st_p + t0]
                        t0 += 1
                        a4 = mem8[st_p + t0]

                        // a5 = tt = a1 ^ a2 ^ a3 ^ a4
                        a5 = a1
                        a5 ~= a2
                        a5 ~= a3
                        a5 ~= a4

                        // st[a0 + 0] = a1 ^ tt ^ xtime(a1 ^ a2)
                        t0 = a1
                        t0 ~= a2
                        t1 = t0
                        t1 >>= 7
                        t0 <<= 1
                        t0 &= 0xff
                        t0 ~= t1
                        t1 <<= 1
                        t0 ~= t1
                        t1 <<= 2
                        t0 ~= t1
                        t1 <<= 1
                        t0 ~= t1
                        t0 ~= a1
                        t0 ~= a5
                        mem8[st_p + a0] = t0

                        // st[a0 + 1] = a2 ^ tt ^ xtime(a2 ^ a3)
                        t0 = a2
                        t0 ~= a3
                        t1 = t0
                        t1 >>= 7
                        t0 <<= 1
                        t0 &= 0xff
                        t0 ~= t1
                        t1 <<= 1
                        t0 ~= t1
                        t1 <<= 2
                        t0 ~= t1
                        t1 <<= 1
                        t0 ~= t1
                        t0 ~= a2
                        t0 ~= a5
                        t1 = a0
                        t1 += 1
                        mem8[st_p + t1] = t0

                        // st[a0 + 2] = a3 ^ tt ^ xtime(a3 ^ a4)
                        t0 = a3
                        t0 ~= a4
                        t1 = t0
                        t1 >>= 7
                        t0 <<= 1
                        t0 &= 0xff
                        t0 ~= t1
                        t1 <<= 1
                        t0 ~= t1
                        t1 <<= 2
                        t0 ~= t1
                        t1 <<= 1
                        t0 ~= t1
                        t0 ~= a3
                        t0 ~= a5
                        t1 = a0
                        t1 += 2
                        mem8[st_p + t1] = t0

                        // st[a0 + 3] = a4 ^ tt ^ xtime(a4 ^ a1)
                        t0 = a4
                        t0 ~= a1
                        t1 = t0
                        t1 >>= 7
                        t0 <<= 1
                        t0 &= 0xff
                        t0 ~= t1
                        t1 <<= 1
                        t0 ~= t1
                        t1 <<= 2
                        t0 ~= t1
                        t1 <<= 1
                        t0 ~= t1
                        t0 ~= a4
                        t0 ~= a5
                        t1 = a0
                        t1 += 3
                        mem8[st_p + t1] = t0

                        a0 += 4
                    end
                end

                // AddRoundKey (round r_s)
                a2 = r_s
                a2 <<= 4
                a2 += ctx_s
                a3 = 0
                while a3 <u 4 do
                    a4 = mem32[a2 + a3 * 4]
                    a5 = a3
                    a5 <<= 2

                    t0 = a4
                    t0 >>= 24
                    t1 = mem8[st_p + a5]
                    t1 ~= t0
                    mem8[st_p + a5] = t1

                    a5 += 1
                    t0 = a4
                    t0 >>= 16
                    t0 &= 0xff
                    t1 = mem8[st_p + a5]
                    t1 ~= t0
                    mem8[st_p + a5] = t1

                    a5 += 1
                    t0 = a4
                    t0 >>= 8
                    t0 &= 0xff
                    t1 = mem8[st_p + a5]
                    t1 ~= t0
                    mem8[st_p + a5] = t1

                    a5 += 1
                    t0 = a4
                    t0 &= 0xff
                    t1 = mem8[st_p + a5]
                    t1 ~= t0
                    mem8[st_p + a5] = t1

                    a3 += 1
                end

                r_s += 1
            end

            // Copy st[0..15] -> out16 and scrub st
            t0 = mem64[st_p + 0]
            mem64[out_s + 0] = t0
            t0 = mem64[st_p + 8]
            mem64[out_s + 8] = t0

            t0 = 0
            mem64[st_p + 0] = t0
            mem64[st_p + 8] = t0
        end
        ret
    end

// ---- NIST SP 800-38D §6.3: ghash_mul(x16: *u8, h16: *const u8) ----
// Branchless constant-time GF(2^128) multiplication mod x^128 + x^7 + x^2 + x + 1.
align 4
ghash_mul:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let xh @ abi.arg2, xl @ abi.arg3, cnt @ abi.arg4, mask @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let xptr @ abi.s0, zh @ abi.s1, zl @ abi.s2
        let vh @ abi.s3, vl @ abi.s4, rpoly @ abi.s5
        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            xptr = a0

            // Load X = be64(x16[0..7]) || be64(x16[8..15])
            xh = 0
            cnt = 0
            while cnt <u 8 do
                xh <<= 8
                t0 = mem8[xptr + cnt]
                xh |= t0
                cnt += 1
            end
            xl = 0
            while cnt <u 16 do
                xl <<= 8
                t0 = mem8[xptr + cnt]
                xl |= t0
                cnt += 1
            end

            // Load V = H = be64(h16[0..7]) || be64(h16[8..15])
            vh = 0
            cnt = 0
            while cnt <u 8 do
                vh <<= 8
                t0 = mem8[a1 + cnt]
                vh |= t0
                cnt += 1
            end
            vl = 0
            while cnt <u 16 do
                vl <<= 8
                t0 = mem8[a1 + cnt]
                vl |= t0
                cnt += 1
            end

            zh = 0
            zl = 0
            rpoly = 0xe1
            rpoly <<= 56

            // Bits 0..63 (from xh, MSB-first)
            cnt = 64
            while cnt ~= 0 do
                mask = xh
                mask >>>= 63
                t0 = vh
                t0 &= mask
                zh ~= t0
                t0 = vl
                t0 &= mask
                zl ~= t0
                xh <<= 1

                t0 = vl
                t0 &= 1
                t0 = -t0
                t0 &= rpoly

                t1 = vh
                t1 &= 1
                t1 <<= 63
                vl >>= 1
                vl |= t1
                vh >>= 1
                vh ~= t0

                cnt -= 1
            end

            // Bits 64..127 (from xl, MSB-first)
            cnt = 64
            while cnt ~= 0 do
                mask = xl
                mask >>>= 63
                t0 = vh
                t0 &= mask
                zh ~= t0
                t0 = vl
                t0 &= mask
                zl ~= t0
                xl <<= 1

                t0 = vl
                t0 &= 1
                t0 = -t0
                t0 &= rpoly

                t1 = vh
                t1 &= 1
                t1 <<= 63
                vl >>= 1
                vl |= t1
                vh >>= 1
                vh ~= t0

                cnt -= 1
            end

            // Store Z big-endian back to x16[0..15]
            cnt = 8
            while cnt ~= 0 do
                cnt -= 1
                mem8[xptr + cnt] = zh
                zh >>= 8
            end
            cnt = 16
            while cnt >u 8 do
                cnt -= 1
                mem8[xptr + cnt] = zl
                zl >>= 8
            end
        end
        ret
    end

// ---- Internal: gcm_gctr(ctx, icb16, src, dst, len) ----
// NIST SP 800-38D §6.5 GCTR mode (in-place safe src == dst).
align 4
gcm_gctr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let ctx_s @ abi.s0, src_s @ abi.s1, dst_s @ abi.s2, rem_s @ abi.s3, cb_p @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cb: u8[16], ks: u8[16]), align 16
            ctx_s = a0
            src_s = a2
            dst_s = a3
            rem_s = a4
            addr_stack @cb_p, frame.cb

            // Copy icb16 -> cb
            t0 = mem64[a1 + 0]
            mem64[cb_p + 0] = t0
            t0 = mem64[a1 + 8]
            mem64[cb_p + 8] = t0

            while rem_s ~= 0 do
                a0 = ctx_s
                a1 = cb_p
                addr_stack @a2, frame.ks
                invoke aes_encrypt_block

                // inc32(cb): increment big-endian u32 at cb[12..15]
                t0 = mem8[cb_p + 12]
                t0:32 <<= 24
                t1 = mem8[cb_p + 13]
                t1:32 <<= 16
                t0:32 |= t1:32
                t1 = mem8[cb_p + 14]
                t1:32 <<= 8
                t0:32 |= t1:32
                t1 = mem8[cb_p + 15]
                t0:32 |= t1:32
                t0:32 += 1
                mem8[cb_p + 15] = t0
                t0:32 >>= 8
                mem8[cb_p + 14] = t0
                t0:32 >>= 8
                mem8[cb_p + 13] = t0
                t0:32 >>= 8
                mem8[cb_p + 12] = t0

                // chunk = min(rem_s, 16)
                a4 = rem_s
                if a4 >u 16 then
                    a4 = 16
                end

                addr_stack @a3, frame.ks
                a5 = 0
                while a5 <u a4 do
                    t0 = mem8[src_s + a5]
                    t1 = mem8[a3 + a5]
                    t0 ~= t1
                    mem8[dst_s + a5] = t0
                    a5 += 1
                end

                src_s += a4
                dst_s += a4
                rem_s -= a4
            end

            // Scrub cb and ks
            t0 = 0
            mem64[cb_p + 0] = t0
            mem64[cb_p + 8] = t0
            addr_stack @a3, frame.ks
            mem64[a3 + 0] = t0
            mem64[a3 + 8] = t0
        end
        ret
    end

// ---- Internal: gcm_ghash_update(x16, h16, data, len) ----
// Feeds data || 0-pad to 16-byte boundary into GHASH state x16.
align 4
gcm_ghash_update:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1
        let x_s @ abi.s0, h_s @ abi.s1, cur_s @ abi.s2, rem_s @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            x_s = a0
            h_s = a1
            cur_s = a2
            rem_s = a3

            while rem_s >=u 16 do
                t0 = mem64[x_s + 0]
                t1 = mem64[cur_s + 0]
                t0 ~= t1
                mem64[x_s + 0] = t0

                t0 = mem64[x_s + 8]
                t1 = mem64[cur_s + 8]
                t0 ~= t1
                mem64[x_s + 8] = t0

                a0 = x_s
                a1 = h_s
                invoke ghash_mul

                cur_s += 16
                rem_s -= 16
            end

            if rem_s ~= 0 then
                a2 = 0
                while a2 <u rem_s do
                    t0 = mem8[x_s + a2]
                    t1 = mem8[cur_s + a2]
                    t0 ~= t1
                    mem8[x_s + a2] = t0
                    a2 += 1
                end
                a0 = x_s
                a1 = h_s
                invoke ghash_mul
            end
        end
        ret
    end

// ---- Internal: gcm_compute_tag(ctx, params, ct_ptr, tag_out16) ----
align 4
gcm_compute_tag:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1
        let ctx_s @ abi.s0, p_s @ abi.s1, ct_s @ abi.s2, tag_s @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(h: u8[16], j0: u8[16], gh: u8[16], s: u8[16], lens: u8[16]), align 16
            ctx_s = a0
            p_s = a1
            ct_s = a2
            tag_s = a3

            // Zero gh[0..15] and s[0..15] (s used as 0^128 input for H = AES_K(0^128))
            t0 = 0
            mem64[stack + frame.gh] = t0
            mem64[stack + frame.gh + 8] = t0
            mem64[stack + frame.s] = t0
            mem64[stack + frame.s + 8] = t0

            // H = AES_K(0^128)
            a0 = ctx_s
            addr_stack @a1, frame.s
            addr_stack @a2, frame.h
            invoke aes_encrypt_block

            // GHASH over AAD
            addr_stack @a0, frame.gh
            addr_stack @a1, frame.h
            a2 = mem64[p_s + AesGcmParams.aad]
            a3 = mem64[p_s + AesGcmParams.aad_len]
            invoke gcm_ghash_update

            // GHASH over ciphertext
            addr_stack @a0, frame.gh
            addr_stack @a1, frame.h
            a2 = ct_s
            a3 = mem64[p_s + AesGcmParams.len]
            invoke gcm_ghash_update

            // Build lens = be64(aad_len * 8) || be64(len * 8)
            addr_stack @a2, frame.lens
            t0 = mem64[p_s + AesGcmParams.aad_len]
            t0 <<= 3
            a3 = 8
            while a3 ~= 0 do
                a3 -= 1
                mem8[a2 + a3] = t0
                t0 >>= 8
            end
            t0 = mem64[p_s + AesGcmParams.len]
            t0 <<= 3
            a3 = 16
            while a3 >u 8 do
                a3 -= 1
                mem8[a2 + a3] = t0
                t0 >>= 8
            end

            // GHASH over lens (16 bytes)
            addr_stack @a0, frame.gh
            addr_stack @a1, frame.h
            addr_stack @a2, frame.lens
            a3 = 16
            invoke gcm_ghash_update

            // Build J0 = nonce[0..11] || 0x00, 0x00, 0x00, 0x01
            a1 = mem64[p_s + AesGcmParams.nonce]
            addr_stack @a2, frame.j0
            t0 = mem64[a1 + 0]
            mem64[a2 + 0] = t0
            t0 = mem32[a1 + 8]
            mem32[a2 + 8] = t0:32
            t0 = 0
            mem8[a2 + 12] = t0
            mem8[a2 + 13] = t0
            mem8[a2 + 14] = t0
            t0 = 1
            mem8[a2 + 15] = t0

            // S = AES_K(J0)
            a0 = ctx_s
            addr_stack @a1, frame.j0
            addr_stack @a2, frame.s
            invoke aes_encrypt_block

            // tag_out = gh XOR S
            t0 = mem64[stack + frame.gh]
            t1 = mem64[stack + frame.s]
            t0 ~= t1
            mem64[tag_s + 0] = t0

            t0 = mem64[stack + frame.gh + 8]
            t1 = mem64[stack + frame.s + 8]
            t0 ~= t1
            mem64[tag_s + 8] = t0

            // Scrub h, j0, gh, s
            t0 = 0
            mem64[stack + frame.h] = t0
            mem64[stack + frame.h + 8] = t0
            mem64[stack + frame.j0] = t0
            mem64[stack + frame.j0 + 8] = t0
            mem64[stack + frame.gh] = t0
            mem64[stack + frame.gh + 8] = t0
            mem64[stack + frame.s] = t0
            mem64[stack + frame.s + 8] = t0
        end
        ret
    end

// ---- Internal: gcm_seal_ctx(ctx, params) -> bool ----
align 4
gcm_seal_ctx:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4
        let rv @ abi.ret0, t0 @ abi.t0
        let ctx_s @ abi.s0, p_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(icb: u8[16]), align 16
            ctx_s = a0
            p_s = a1

            // icb = inc32(J0) = nonce[0..11] || 0x00, 0x00, 0x00, 0x02
            a1 = mem64[p_s + AesGcmParams.nonce]
            addr_stack @a2, frame.icb
            t0 = mem64[a1 + 0]
            mem64[a2 + 0] = t0
            t0 = mem32[a1 + 8]
            mem32[a2 + 8] = t0:32
            t0 = 0
            mem8[a2 + 12] = t0
            mem8[a2 + 13] = t0
            mem8[a2 + 14] = t0
            t0 = 2
            mem8[a2 + 15] = t0

            // 1. Encrypt src -> dst via GCTR (in-place safe)
            a0 = ctx_s
            addr_stack @a1, frame.icb
            a2 = mem64[p_s + AesGcmParams.src]
            a3 = mem64[p_s + AesGcmParams.dst]
            a4 = mem64[p_s + AesGcmParams.len]
            invoke gcm_gctr

            // 2. Compute tag over AAD + ciphertext (dst)
            a0 = ctx_s
            a1 = p_s
            a2 = mem64[p_s + AesGcmParams.dst]
            a3 = mem64[p_s + AesGcmParams.tag]
            invoke gcm_compute_tag

            // Scrub icb
            t0 = 0
            mem64[stack + frame.icb] = t0
            mem64[stack + frame.icb + 8] = t0

            rv = 1
        end
        ret
    end

// ---- Internal: gcm_open_ctx(ctx, params) -> bool ----
align 4
gcm_open_ctx:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let ctx_s @ abi.s0, p_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(icb: u8[16], calc_tag: u8[16]), align 16
            ctx_s = a0
            p_s = a1

            // 1. Compute expected tag over AAD + ciphertext (src) BEFORE decrypting (in-place safe!)
            a0 = ctx_s
            a1 = p_s
            a2 = mem64[p_s + AesGcmParams.src]
            addr_stack @a3, frame.calc_tag
            invoke gcm_compute_tag

            // 2. Constant-time tag comparison (OR-accumulator over all 16 bytes, no early exit)
            a1 = mem64[p_s + AesGcmParams.tag]
            addr_stack @a2, frame.calc_tag
            a3 = 0
            a4 = 0
            while a4 <u 16 do
                t0 = mem8[a1 + a4]
                t1 = mem8[a2 + a4]
                t0 ~= t1
                a3 |= t0
                a4 += 1
            end

            // Scrub calc_tag
            t0 = 0
            mem64[stack + frame.calc_tag] = t0
            mem64[stack + frame.calc_tag + 8] = t0

            // 3. On mismatch, zero dst[0..len) and return 0; on match, decrypt src -> dst and return 1
            if a3 ~= 0 then
                a1 = mem64[p_s + AesGcmParams.dst]
                a2 = mem64[p_s + AesGcmParams.len]
                t0 = 0
                while a2 ~= 0 do
                    mem8[a1] = t0
                    a1 += 1
                    a2 -= 1
                end
                rv = 0
            else
                a1 = mem64[p_s + AesGcmParams.nonce]
                addr_stack @a2, frame.icb
                t0 = mem64[a1 + 0]
                mem64[a2 + 0] = t0
                t0 = mem32[a1 + 8]
                mem32[a2 + 8] = t0:32
                t0 = 0
                mem8[a2 + 12] = t0
                mem8[a2 + 13] = t0
                mem8[a2 + 14] = t0
                t0 = 2
                mem8[a2 + 15] = t0

                a0 = ctx_s
                addr_stack @a1, frame.icb
                a2 = mem64[p_s + AesGcmParams.src]
                a3 = mem64[p_s + AesGcmParams.dst]
                a4 = mem64[p_s + AesGcmParams.len]
                invoke gcm_gctr

                t0 = 0
                mem64[stack + frame.icb] = t0
                mem64[stack + frame.icb + 8] = t0

                rv = 1
            end
        end
        ret
    end

// ---- NIST SP 800-38D: aes128_gcm_seal(params: *const AesGcmParams): bool ----
align 4
aes128_gcm_seal:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0
        let p_s @ abi.s0, ok_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(ctx: AesCtx), align 16
            p_s = a0

            addr_stack @a0, frame.ctx
            a1 = mem64[p_s + AesGcmParams.key]
            invoke aes128_init

            addr_stack @a0, frame.ctx
            a1 = p_s
            invoke gcm_seal_ctx
            ok_s = rv

            // Scrub expanded key schedule on stack
            addr_stack @a1, frame.ctx
            a2 = 0
            t0 = 0
            while a2 <u AesCtx.SIZE do
                mem64[a1 + a2] = t0
                a2 += 8
            end

            rv = ok_s
        end
        ret
    end

// ---- NIST SP 800-38D: aes128_gcm_open(params: *const AesGcmParams): bool ----
align 4
aes128_gcm_open:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0
        let p_s @ abi.s0, ok_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(ctx: AesCtx), align 16
            p_s = a0

            addr_stack @a0, frame.ctx
            a1 = mem64[p_s + AesGcmParams.key]
            invoke aes128_init

            addr_stack @a0, frame.ctx
            a1 = p_s
            invoke gcm_open_ctx
            ok_s = rv

            // Scrub expanded key schedule on stack
            addr_stack @a1, frame.ctx
            a2 = 0
            t0 = 0
            while a2 <u AesCtx.SIZE do
                mem64[a1 + a2] = t0
                a2 += 8
            end

            rv = ok_s
        end
        ret
    end

// ---- NIST SP 800-38D: aes256_gcm_seal(params: *const AesGcmParams): bool ----
align 4
aes256_gcm_seal:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0
        let p_s @ abi.s0, ok_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(ctx: AesCtx), align 16
            p_s = a0

            addr_stack @a0, frame.ctx
            a1 = mem64[p_s + AesGcmParams.key]
            invoke aes256_init

            addr_stack @a0, frame.ctx
            a1 = p_s
            invoke gcm_seal_ctx
            ok_s = rv

            // Scrub expanded key schedule on stack
            addr_stack @a1, frame.ctx
            a2 = 0
            t0 = 0
            while a2 <u AesCtx.SIZE do
                mem64[a1 + a2] = t0
                a2 += 8
            end

            rv = ok_s
        end
        ret
    end

// ---- NIST SP 800-38D: aes256_gcm_open(params: *const AesGcmParams): bool ----
align 4
aes256_gcm_open:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0
        let p_s @ abi.s0, ok_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(ctx: AesCtx), align 16
            p_s = a0

            addr_stack @a0, frame.ctx
            a1 = mem64[p_s + AesGcmParams.key]
            invoke aes256_init

            addr_stack @a0, frame.ctx
            a1 = p_s
            invoke gcm_open_ctx
            ok_s = rv

            // Scrub expanded key schedule on stack
            addr_stack @a1, frame.ctx
            a2 = 0
            t0 = 0
            while a2 <u AesCtx.SIZE do
                mem64[a1 + a2] = t0
                a2 += 8
            end

            rv = ok_s
        end
        ret
    end

end
