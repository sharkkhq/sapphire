// std/crypto/noise.asm — Layer 1: Dual-Arch Noise Protocol Framework (Rev 34)
// Patterns: Noise_XX_25519_ChaChaPoly_SHA256 & Noise_IK_25519_ChaChaPoly_SHA256
// Dependencies: Layer 1 only (x25519.asm, chacha20_poly1305.asm, sha256.asm).
// Zero OS dependencies, zero syscalls, zero libc, zero heap, zero mutable globals.
// Emits 0 bytes on import. 100% pure portable `do ... end` (zero native arms).
// Supports both AArch64 (--target aapcs64) and x86-64 (--target sysv_x64).

if_arch x86
    bits 64
end

import "x25519.asm" as x25519
import "chacha20_poly1305.asm" as cc
import "sha256.asm" as sha

// ---- Constants ----
NOISE_KEY_SIZE   = 32
NOISE_HASH_SIZE  = 32
NOISE_TAG_SIZE   = 16
NOISE_NONCE_SIZE = 12

NOISE_PAT_XX     = 1
NOISE_PAT_IK     = 2

NOISE_RESPONDER  = 0
NOISE_INITIATOR  = 1

// ---- CipherState (48 bytes, C layout) ----
struct NoiseCipher, layout=c
    k:       u8[32]             // +0..31   symmetric AEAD key
    n:       u64                // +32..39  64-bit nonce counter
    has_key: u64                // +40..47  1 if key is set, 0 if empty
end
assert NoiseCipher.SIZE == 48
assert NoiseCipher.k == 0
assert NoiseCipher.n == 32
assert NoiseCipher.has_key == 40

// ---- Handshake Configuration Record (56 bytes, C layout) ----
struct NoiseConfig, layout=c
    pattern:      u32           // +0..3    NOISE_PAT_XX (1) or NOISE_PAT_IK (2)
    is_initiator: u32           // +4..7    NOISE_INITIATOR (1) or NOISE_RESPONDER (0)
    prologue:     u64           // +8..15   *const u8 (optional if prologue_len == 0)
    prologue_len: u64           // +16..23  usize
    s_priv:       u64           // +24..31  *const u8 (32-byte static private key, required)
    s_pub:        u64           // +32..39  *const u8 (32-byte static public key; if 0, derived)
    e_priv:       u64           // +40..47  *const u8 (32-byte ephemeral private key, required)
    rs_pub:       u64           // +48..55  *const u8 (32-byte remote static pub; required for IK initiator)
end
assert NoiseConfig.SIZE == 56
assert NoiseConfig.pattern == 0
assert NoiseConfig.is_initiator == 4
assert NoiseConfig.prologue == 8
assert NoiseConfig.prologue_len == 16
assert NoiseConfig.s_priv == 24
assert NoiseConfig.s_pub == 32
assert NoiseConfig.e_priv == 40
assert NoiseConfig.rs_pub == 48

// ---- SymmetricState + HandshakeState (328 bytes, C layout) ----
struct NoiseState, layout=c
    cs:           NoiseCipher   // +0..47   CipherState (k, n, has_key)
    ck:           u8[32]        // +48..79  chaining key
    h:            u8[32]        // +80..111 handshake hash
    s_priv:       u8[32]        // +112..143 local static private key
    s_pub:        u8[32]        // +144..175 local static public key
    e_priv:       u8[32]        // +176..207 local ephemeral private key
    e_pub:        u8[32]        // +208..239 local ephemeral public key
    rs:           u8[32]        // +240..271 remote static public key
    re:           u8[32]        // +272..303 remote ephemeral public key
    pattern:      u32           // +304..307 NOISE_PAT_XX or NOISE_PAT_IK
    is_initiator: u32           // +308..311 NOISE_INITIATOR or NOISE_RESPONDER
    step:         u32           // +312..315 message index (XX: 0..3, IK: 0..2)
    has_rs:       u32           // +316..319 1 if rs is populated & authenticated
    has_re:       u32           // +320..323 1 if re is populated
    failed:       u32           // +324..327 1 if handshake failed or already split
end
assert NoiseState.SIZE == 328
assert NoiseState.cs == 0
assert NoiseState.ck == 48
assert NoiseState.h == 80
assert NoiseState.s_priv == 112
assert NoiseState.s_pub == 144
assert NoiseState.e_priv == 176
assert NoiseState.e_pub == 208
assert NoiseState.rs == 240
assert NoiseState.re == 272
assert NoiseState.pattern == 304
assert NoiseState.is_initiator == 308
assert NoiseState.step == 312
assert NoiseState.has_rs == 316
assert NoiseState.has_re == 320
assert NoiseState.failed == 324

// ============================================================================
// Contracts
// ============================================================================

// hydro: function noise_cipher_init(cs: *NoiseCipher, key32: *const u8)
contract noise_cipher_init
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function noise_cipher_encrypt(cs: *NoiseCipher, ad: *const u8, ad_len: usize, pt: *const u8, pt_len: usize, out: *u8): (usize, bool)
contract noise_cipher_encrypt
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_max 800
    stack_net 0
end

// hydro: function noise_cipher_decrypt(cs: *NoiseCipher, ad: *const u8, ad_len: usize, ct: *const u8, ct_len: usize, out: *u8): (usize, bool)
contract noise_cipher_decrypt
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_max 800
    stack_net 0
end

// hydro: function noise_cipher_rekey(cs: *NoiseCipher)
contract noise_cipher_rekey
    inputs    abi.arg0
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 448
    stack_net 0
end

// Internal helpers
contract noise_mix_hash
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 640
    stack_net 0
end

contract noise_mix_key
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 1600
    stack_net 0
end

contract noise_encrypt_and_hash
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_max 864
    stack_net 0
end

contract noise_decrypt_and_hash
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_max 880
    stack_net 0
end

contract noise_dh_and_mix
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 1696
    stack_net 0
end

// hydro: function noise_init(st: *NoiseState, cfg: *const NoiseConfig): bool
contract noise_init
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 1504
    stack_net 0
end

// hydro: function noise_write_msg(st: *NoiseState, payload: *const u8, payload_len: usize, out: *u8, out_cap: usize): (usize, bool)
contract noise_write_msg
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_max 1792
    stack_net 0
end

// hydro: function noise_read_msg(st: *NoiseState, msg: *const u8, msg_len: usize, out: *u8, out_cap: usize): (usize, bool)
contract noise_read_msg
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_max 1792
    stack_net 0
end

// hydro: function noise_split(st: *NoiseState, tx: *NoiseCipher, rx: *NoiseCipher): bool
contract noise_split
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 1600
    stack_net 0
end

// hydro: function noise_remote_static(st: *const NoiseState, out32: *u8): bool
contract noise_remote_static
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// Exact 32-byte Noise protocol names (Noise §5.2: len == HASHLEN => h = name)
align 8
noise_proto_xx:
    byte "Noise_XX_25519_ChaChaPoly_SHA256"
noise_proto_xx_end:
assert noise_proto_xx_end - noise_proto_xx == 32

align 8
noise_proto_ik:
    byte "Noise_IK_25519_ChaChaPoly_SHA256"
noise_proto_ik_end:
assert noise_proto_ik_end - noise_proto_ik == 32

// ---- Noise §5.1: noise_cipher_init(cs, key32) ----
align 4
noise_cipher_init:
    do
        let cstate @ abi.arg0, key @ abi.arg1, t0 @ abi.t0
        t0 = mem64[key + 0]
        mem64[cstate + 0] = t0
        t0 = mem64[key + 8]
        mem64[cstate + 8] = t0
        t0 = mem64[key + 16]
        mem64[cstate + 16] = t0
        t0 = mem64[key + 24]
        mem64[cstate + 24] = t0
        t0 = 0
        mem64[cstate + NoiseCipher.n] = t0
        t0 = 1
        mem64[cstate + NoiseCipher.has_key] = t0
        ret
    end

// ---- Noise §5.1: noise_cipher_encrypt(cs, ad, ad_len, pt, pt_len, out) -> (out_len, ok) ----
align 4
noise_cipher_encrypt:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let cs_s @ abi.s0, ad_s @ abi.s1, ad_len_s @ abi.s2
        let pt_s @ abi.s3, pt_len_s @ abi.s4, out_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(ap: cc.AeadParams, nonce: u8[16]), align 16
            cs_s = a0
            ad_s = a1
            ad_len_s = a2
            pt_s = a3
            pt_len_s = a4
            out_s = a5

            t0 = mem64[cs_s + NoiseCipher.has_key]
            if t0 == 0 then
                // No key set: copy plaintext verbatim
                if pt_s ~= out_s then
                    t0 = 0
                    while t0 <u pt_len_s do
                        t1 = mem8[pt_s + t0]
                        mem8[out_s + t0] = t1
                        t0 += 1
                    end
                end
                rv0 = pt_len_s
                rv1 = 1
            else
                // Check nonce exhaustion: n == 0xFFFFFFFFFFFFFFFF
                t0 = mem64[cs_s + NoiseCipher.n]
                t1 = t0
                t1 = ~t1
                if t1 == 0 then
                    rv0 = 0
                    rv1 = 0
                else
                    // Build 12-byte Noise nonce: 0x00000000 || le64(n)
                    t1 = 0
                    mem32[stack + frame.nonce + 0] = t1:32
                    mem32[stack + frame.nonce + 4] = t0:32
                    t0 >>= 32
                    mem32[stack + frame.nonce + 8] = t0:32

                    // Fill AeadParams
                    mem64[stack + frame.ap + cc.AeadParams.key] = cs_s
                    addr_stack @t0, frame.nonce
                    mem64[stack + frame.ap + cc.AeadParams.nonce] = t0
                    mem64[stack + frame.ap + cc.AeadParams.aad] = ad_s
                    mem64[stack + frame.ap + cc.AeadParams.aad_len] = ad_len_s
                    mem64[stack + frame.ap + cc.AeadParams.src] = pt_s
                    mem64[stack + frame.ap + cc.AeadParams.dst] = out_s
                    mem64[stack + frame.ap + cc.AeadParams.len] = pt_len_s
                    t0 = out_s
                    t0 += pt_len_s
                    mem64[stack + frame.ap + cc.AeadParams.tag] = t0

                    addr_stack @a0, frame.ap
                    invoke cc.aead_seal

                    // Increment n on success
                    t0 = mem64[cs_s + NoiseCipher.n]
                    t0 += 1
                    mem64[cs_s + NoiseCipher.n] = t0

                    t0 = pt_len_s
                    t0 += 16
                    rv0 = t0
                    rv1 = 1
                end
            end
        end
        ret
    end

// ---- Noise §5.1: noise_cipher_decrypt(cs, ad, ad_len, ct, ct_len, out) -> (out_len, ok) ----
align 4
noise_cipher_decrypt:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let cs_s @ abi.s0, ad_s @ abi.s1, ad_len_s @ abi.s2
        let ct_s @ abi.s3, ct_len_s @ abi.s4, out_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(ap: cc.AeadParams, nonce: u8[16]), align 16
            cs_s = a0
            ad_s = a1
            ad_len_s = a2
            ct_s = a3
            ct_len_s = a4
            out_s = a5

            t0 = mem64[cs_s + NoiseCipher.has_key]
            if t0 == 0 then
                // No key set: copy verbatim
                if ct_s ~= out_s then
                    t0 = 0
                    while t0 <u ct_len_s do
                        t1 = mem8[ct_s + t0]
                        mem8[out_s + t0] = t1
                        t0 += 1
                    end
                end
                rv0 = ct_len_s
                rv1 = 1
            else
                if ct_len_s <u 16 then
                    rv0 = 0
                    rv1 = 0
                else
                    // Check nonce exhaustion: n == 0xFFFFFFFFFFFFFFFF
                    t0 = mem64[cs_s + NoiseCipher.n]
                    t1 = t0
                    t1 = ~t1
                    if t1 == 0 then
                        rv0 = 0
                        rv1 = 0
                    else
                        // Build 12-byte Noise nonce: 0x00000000 || le64(n)
                        t1 = 0
                        mem32[stack + frame.nonce + 0] = t1:32
                        mem32[stack + frame.nonce + 4] = t0:32
                        t0 >>= 32
                        mem32[stack + frame.nonce + 8] = t0:32

                        ct_len_s -= 16

                        // Fill AeadParams
                        mem64[stack + frame.ap + cc.AeadParams.key] = cs_s
                        addr_stack @t0, frame.nonce
                        mem64[stack + frame.ap + cc.AeadParams.nonce] = t0
                        mem64[stack + frame.ap + cc.AeadParams.aad] = ad_s
                        mem64[stack + frame.ap + cc.AeadParams.aad_len] = ad_len_s
                        mem64[stack + frame.ap + cc.AeadParams.src] = ct_s
                        mem64[stack + frame.ap + cc.AeadParams.dst] = out_s
                        mem64[stack + frame.ap + cc.AeadParams.len] = ct_len_s
                        t0 = ct_s
                        t0 += ct_len_s
                        mem64[stack + frame.ap + cc.AeadParams.tag] = t0

                        addr_stack @a0, frame.ap
                        invoke cc.aead_open

                        if rv0 == 0 then
                            // Auth failed: do NOT advance nonce n!
                            rv0 = 0
                            rv1 = 0
                        else
                            t0 = mem64[cs_s + NoiseCipher.n]
                            t0 += 1
                            mem64[cs_s + NoiseCipher.n] = t0
                            rv0 = ct_len_s
                            rv1 = 1
                        end
                    end
                end
            end
        end
        ret
    end

// ---- Noise §4.2: noise_cipher_rekey(cs) ----
// Replaces k with first 32 bytes of ENCRYPT(k, 2^64-1, "", 0^32); does NOT modify n.
align 4
noise_cipher_rekey:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0
        let cs_s @ abi.s0
        frame save abi.lr, abi.s0, locals(nonce: u8[16], buf: u8[32]), align 16
            cs_s = a0
            t0 = mem64[cs_s + NoiseCipher.has_key]
            if t0 ~= 0 then
                // Nonce = 0x00000000 || 0xFFFFFFFFFFFFFFFF
                t0 = 0
                mem32[stack + frame.nonce + 0] = t0:32
                t0 = -1
                mem32[stack + frame.nonce + 4] = t0:32
                mem32[stack + frame.nonce + 8] = t0:32

                // Plaintext = 32 zero bytes
                t0 = 0
                mem64[stack + frame.buf + 0] = t0
                mem64[stack + frame.buf + 8] = t0
                mem64[stack + frame.buf + 16] = t0
                mem64[stack + frame.buf + 24] = t0

                // ChaCha20 counter=1 produces the exact AEAD ciphertext bytes (tag discarded)
                a0 = cs_s
                a1 = 1
                addr_stack @a2, frame.nonce
                addr_stack @a3, frame.buf
                addr_stack @a4, frame.buf
                a5 = 32
                invoke cc.chacha20_xor

                // Copy new key into cs.k and scrub stack buffer
                t0 = mem64[stack + frame.buf + 0]
                mem64[cs_s + 0] = t0
                t0 = mem64[stack + frame.buf + 8]
                mem64[cs_s + 8] = t0
                t0 = mem64[stack + frame.buf + 16]
                mem64[cs_s + 16] = t0
                t0 = mem64[stack + frame.buf + 24]
                mem64[cs_s + 24] = t0

                t0 = 0
                mem64[stack + frame.buf + 0] = t0
                mem64[stack + frame.buf + 8] = t0
                mem64[stack + frame.buf + 16] = t0
                mem64[stack + frame.buf + 24] = t0
            end
        end
        ret
    end

// ---- Internal: noise_mix_hash(st, data, len) ----
// h = SHA256(h || data)
align 4
noise_mix_hash:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let st_s @ abi.s0, data_s @ abi.s1, len_s @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ctx: sha.Sha256Ctx), align 16
            st_s = a0
            data_s = a1
            len_s = a2

            addr_stack @a0, frame.ctx
            invoke sha.sha256_init

            addr_stack @a0, frame.ctx
            a1 = st_s
            a1 += NoiseState.h
            a2 = 32
            invoke sha.sha256_update

            if len_s ~= 0 then
                addr_stack @a0, frame.ctx
                a1 = data_s
                a2 = len_s
                invoke sha.sha256_update
            end

            addr_stack @a0, frame.ctx
            a1 = st_s
            a1 += NoiseState.h
            invoke sha.sha256_final
        end
        ret
    end

// ---- Internal: noise_mix_key(st, ikm, ikm_len) ----
// (ck, temp_k) = HKDF(ck, ikm, 2); InitializeKey(temp_k)
align 4
noise_mix_key:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0
        let st_s @ abi.s0, ikm_s @ abi.s1, len_s @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(prk: u8[32], okm: u8[64]), align 16
            st_s = a0
            ikm_s = a1
            len_s = a2

            // prk = HMAC-SHA256(ck, ikm)
            a0 = st_s
            a0 += NoiseState.ck
            a1 = 32
            a2 = ikm_s
            a3 = len_s
            addr_stack @a4, frame.prk
            invoke sha.hkdf_sha256_extract

            // okm[0..64) = HKDF-Expand(prk, "", 64)
            addr_stack @a0, frame.prk
            addr_stack @a1, frame.prk
            a2 = 0
            addr_stack @a3, frame.okm
            a4 = 64
            invoke sha.hkdf_sha256_expand

            // st.ck = okm[0..32)
            t0 = mem64[stack + frame.okm + 0]
            mem64[st_s + NoiseState.ck + 0] = t0
            t0 = mem64[stack + frame.okm + 8]
            mem64[st_s + NoiseState.ck + 8] = t0
            t0 = mem64[stack + frame.okm + 16]
            mem64[st_s + NoiseState.ck + 16] = t0
            t0 = mem64[stack + frame.okm + 24]
            mem64[st_s + NoiseState.ck + 24] = t0

            // cs.InitializeKey(okm[32..64))
            a0 = st_s
            addr_stack @a1, frame.okm + 32
            invoke noise_cipher_init

            // Scrub PRK and OKM on stack
            t0 = 0
            mem64[stack + frame.prk + 0] = t0
            mem64[stack + frame.prk + 8] = t0
            mem64[stack + frame.prk + 16] = t0
            mem64[stack + frame.prk + 24] = t0
            mem64[stack + frame.okm + 0] = t0
            mem64[stack + frame.okm + 8] = t0
            mem64[stack + frame.okm + 16] = t0
            mem64[stack + frame.okm + 24] = t0
            mem64[stack + frame.okm + 32] = t0
            mem64[stack + frame.okm + 40] = t0
            mem64[stack + frame.okm + 48] = t0
            mem64[stack + frame.okm + 56] = t0
        end
        ret
    end

// ---- Internal: noise_encrypt_and_hash(st, pt, pt_len, out) -> (out_len, ok) ----
align 4
noise_encrypt_and_hash:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let st_s @ abi.s0, out_s @ abi.s1, out_len_s @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            st_s = a0
            out_s = a3

            a5 = a3
            a4 = a2
            a3 = a1
            a1 = st_s
            a1 += NoiseState.h
            a2 = 32
            invoke noise_cipher_encrypt

            if rv1 == 0 then
                rv0 = 0
                rv1 = 0
            else
                out_len_s = rv0
                a0 = st_s
                a1 = out_s
                a2 = out_len_s
                invoke noise_mix_hash
                rv0 = out_len_s
                rv1 = 1
            end
        end
        ret
    end

// ---- Internal: noise_decrypt_and_hash(st, ct, ct_len, out) -> (out_len, ok) ----
align 4
noise_decrypt_and_hash:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let st_s @ abi.s0, ct_s @ abi.s1, ct_len_s @ abi.s2, out_len_s @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            st_s = a0
            ct_s = a1
            ct_len_s = a2

            a5 = a3
            a4 = a2
            a3 = a1
            a1 = st_s
            a1 += NoiseState.h
            a2 = 32
            invoke noise_cipher_decrypt

            if rv1 == 0 then
                rv0 = 0
                rv1 = 0
            else
                out_len_s = rv0
                a0 = st_s
                a1 = ct_s
                a2 = ct_len_s
                invoke noise_mix_hash
                rv0 = out_len_s
                rv1 = 1
            end
        end
        ret
    end

// ---- Internal: noise_dh_and_mix(st, priv32, pub32) -> ok ----
align 4
noise_dh_and_mix:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0
        let st_s @ abi.s0, ok_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(dh_out: u8[32]), align 16
            st_s = a0
            addr_stack @a0, frame.dh_out
            invoke x25519.x25519_scalarmult
            ok_s = rv

            if ok_s ~= 0 then
                a0 = st_s
                addr_stack @a1, frame.dh_out
                a2 = 32
                invoke noise_mix_key
            end

            // Scrub DH shared secret on stack
            t0 = 0
            mem64[stack + frame.dh_out + 0] = t0
            mem64[stack + frame.dh_out + 8] = t0
            mem64[stack + frame.dh_out + 16] = t0
            mem64[stack + frame.dh_out + 24] = t0

            rv = ok_s
        end
        ret
    end

// ---- Noise §5.3: noise_init(st, cfg) -> bool ----
align 4
noise_init:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let st_s @ abi.s0, cfg_s @ abi.s1, pat_s @ abi.s2, init_s @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            st_s = a0
            cfg_s = a1

            // Validate pattern, role, and required keys
            pat_s = mem32[cfg_s + NoiseConfig.pattern]
            init_s = mem32[cfg_s + NoiseConfig.is_initiator]
            if pat_s ~= NOISE_PAT_XX then
                if pat_s ~= NOISE_PAT_IK then
                    rv = 0
                    goto .done
                end
            end
            if init_s >u 1 then
                rv = 0
                goto .done
            end
            t0 = mem64[cfg_s + NoiseConfig.s_priv]
            if t0 == 0 then
                rv = 0
                goto .done
            end
            t0 = mem64[cfg_s + NoiseConfig.e_priv]
            if t0 == 0 then
                rv = 0
                goto .done
            end
            if pat_s == NOISE_PAT_IK then
                if init_s == NOISE_INITIATOR then
                    t0 = mem64[cfg_s + NoiseConfig.rs_pub]
                    if t0 == 0 then
                        rv = 0
                        goto .done
                    end
                end
            end

            // Zero entire NoiseState (328 bytes = 41 qwords)
            t0 = 0
            t1 = 0
            while t1 <u NoiseState.SIZE do
                mem64[st_s + t1] = t0
                t1 += 8
            end

            mem32[st_s + NoiseState.pattern] = pat_s:32
            mem32[st_s + NoiseState.is_initiator] = init_s:32

            // InitializeSymmetric: h = protocol_name (exact 32B), ck = h
            if pat_s == NOISE_PAT_XX then
                addr.near @t0, noise_proto_xx
            else
                addr.near @t0, noise_proto_ik
            end
            t1 = mem64[t0 + 0]
            mem64[st_s + NoiseState.h + 0] = t1
            mem64[st_s + NoiseState.ck + 0] = t1
            t1 = mem64[t0 + 8]
            mem64[st_s + NoiseState.h + 8] = t1
            mem64[st_s + NoiseState.ck + 8] = t1
            t1 = mem64[t0 + 16]
            mem64[st_s + NoiseState.h + 16] = t1
            mem64[st_s + NoiseState.ck + 16] = t1
            t1 = mem64[t0 + 24]
            mem64[st_s + NoiseState.h + 24] = t1
            mem64[st_s + NoiseState.ck + 24] = t1

            // Copy local static private key
            t0 = mem64[cfg_s + NoiseConfig.s_priv]
            t1 = mem64[t0 + 0]
            mem64[st_s + NoiseState.s_priv + 0] = t1
            t1 = mem64[t0 + 8]
            mem64[st_s + NoiseState.s_priv + 8] = t1
            t1 = mem64[t0 + 16]
            mem64[st_s + NoiseState.s_priv + 16] = t1
            t1 = mem64[t0 + 24]
            mem64[st_s + NoiseState.s_priv + 24] = t1

            // Copy or derive local static public key
            t0 = mem64[cfg_s + NoiseConfig.s_pub]
            if t0 ~= 0 then
                t1 = mem64[t0 + 0]
                mem64[st_s + NoiseState.s_pub + 0] = t1
                t1 = mem64[t0 + 8]
                mem64[st_s + NoiseState.s_pub + 8] = t1
                t1 = mem64[t0 + 16]
                mem64[st_s + NoiseState.s_pub + 16] = t1
                t1 = mem64[t0 + 24]
                mem64[st_s + NoiseState.s_pub + 24] = t1
            else
                a0 = st_s
                a0 += NoiseState.s_pub
                a1 = st_s
                a1 += NoiseState.s_priv
                invoke x25519.x25519_base
                if rv == 0 then
                    rv = 0
                    goto .done
                end
            end

            // Copy local ephemeral private key and derive ephemeral public key
            t0 = mem64[cfg_s + NoiseConfig.e_priv]
            t1 = mem64[t0 + 0]
            mem64[st_s + NoiseState.e_priv + 0] = t1
            t1 = mem64[t0 + 8]
            mem64[st_s + NoiseState.e_priv + 8] = t1
            t1 = mem64[t0 + 16]
            mem64[st_s + NoiseState.e_priv + 16] = t1
            t1 = mem64[t0 + 24]
            mem64[st_s + NoiseState.e_priv + 24] = t1

            a0 = st_s
            a0 += NoiseState.e_pub
            a1 = st_s
            a1 += NoiseState.e_priv
            invoke x25519.x25519_base
            if rv == 0 then
                rv = 0
                goto .done
            end

            // MixHash(prologue) — always called even if prologue_len == 0
            a0 = st_s
            a1 = mem64[cfg_s + NoiseConfig.prologue]
            a2 = mem64[cfg_s + NoiseConfig.prologue_len]
            invoke noise_mix_hash

            // Pre-message for Noise_IK: <- s (responder's static public key)
            if pat_s == NOISE_PAT_IK then
                if init_s == NOISE_INITIATOR then
                    t0 = mem64[cfg_s + NoiseConfig.rs_pub]
                    t1 = mem64[t0 + 0]
                    mem64[st_s + NoiseState.rs + 0] = t1
                    t1 = mem64[t0 + 8]
                    mem64[st_s + NoiseState.rs + 8] = t1
                    t1 = mem64[t0 + 16]
                    mem64[st_s + NoiseState.rs + 16] = t1
                    t1 = mem64[t0 + 24]
                    mem64[st_s + NoiseState.rs + 24] = t1
                    t0 = 1
                    mem32[st_s + NoiseState.has_rs] = t0:32

                    a0 = st_s
                    a1 = st_s
                    a1 += NoiseState.rs
                    a2 = 32
                    invoke noise_mix_hash
                else
                    a0 = st_s
                    a1 = st_s
                    a1 += NoiseState.s_pub
                    a2 = 32
                    invoke noise_mix_hash
                end
            end

            rv = 1
        .done:
        end
        ret
    end

// ---- Noise §5.3: noise_write_msg(st, payload, payload_len, out, out_cap) -> (written, ok) ----
align 4
noise_write_msg:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let st_s @ abi.s0, pl_s @ abi.s1, pl_len_s @ abi.s2
        let out_s @ abi.s3, cap_s @ abi.s4, step_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            st_s = a0
            pl_s = a1
            pl_len_s = a2
            out_s = a3
            cap_s = a4

            t0 = mem32[st_s + NoiseState.failed]
            if t0 ~= 0 then
                rv0 = 0
                rv1 = 0
                goto .done
            end

            step_s = mem32[st_s + NoiseState.step]
            t0 = mem32[st_s + NoiseState.pattern]
            t1 = mem32[st_s + NoiseState.is_initiator]

            if t0 == NOISE_PAT_XX then
                if step_s == 0 then
                    // XX msg 1 (Initiator): -> e
                    if t1 ~= NOISE_INITIATOR then
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end
                    t0 = pl_len_s
                    t0 += 32
                    if t0 <u pl_len_s then
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end
                    if cap_s <u t0 then
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    // Write e_pub (32B) and MixHash(e_pub)
                    t0 = mem64[st_s + NoiseState.e_pub + 0]
                    mem64[out_s + 0] = t0
                    t0 = mem64[st_s + NoiseState.e_pub + 8]
                    mem64[out_s + 8] = t0
                    t0 = mem64[st_s + NoiseState.e_pub + 16]
                    mem64[out_s + 16] = t0
                    t0 = mem64[st_s + NoiseState.e_pub + 24]
                    mem64[out_s + 24] = t0

                    a0 = st_s
                    a1 = out_s
                    a2 = 32
                    invoke noise_mix_hash

                    // Payload (plaintext, no key yet)
                    a0 = st_s
                    a1 = pl_s
                    a2 = pl_len_s
                    a3 = out_s
                    a3 += 32
                    invoke noise_encrypt_and_hash
                    if rv1 == 0 then
                        t0 = 1
                        mem32[st_s + NoiseState.failed] = t0:32
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    t0 = 1
                    mem32[st_s + NoiseState.step] = t0:32
                    t0 = pl_len_s
                    t0 += 32
                    rv0 = t0
                    rv1 = 1
                    goto .done
                end

                if step_s == 1 then
                    // XX msg 2 (Responder): <- e, ee, s, es
                    if t1 ~= NOISE_RESPONDER then
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end
                    t0 = pl_len_s
                    t0 += 96
                    if t0 <u pl_len_s then
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end
                    if cap_s <u t0 then
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    // e
                    t0 = mem64[st_s + NoiseState.e_pub + 0]
                    mem64[out_s + 0] = t0
                    t0 = mem64[st_s + NoiseState.e_pub + 8]
                    mem64[out_s + 8] = t0
                    t0 = mem64[st_s + NoiseState.e_pub + 16]
                    mem64[out_s + 16] = t0
                    t0 = mem64[st_s + NoiseState.e_pub + 24]
                    mem64[out_s + 24] = t0

                    a0 = st_s
                    a1 = out_s
                    a2 = 32
                    invoke noise_mix_hash

                    // ee: DH(e_priv, re)
                    a0 = st_s
                    a1 = st_s
                    a1 += NoiseState.e_priv
                    a2 = st_s
                    a2 += NoiseState.re
                    invoke noise_dh_and_mix
                    if rv0 == 0 then
                        t0 = 1
                        mem32[st_s + NoiseState.failed] = t0:32
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    // s: EncryptAndHash(s_pub, 32) -> out[32..80)
                    a0 = st_s
                    a1 = st_s
                    a1 += NoiseState.s_pub
                    a2 = 32
                    a3 = out_s
                    a3 += 32
                    invoke noise_encrypt_and_hash
                    if rv1 == 0 then
                        t0 = 1
                        mem32[st_s + NoiseState.failed] = t0:32
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    // es (responder): DH(s_priv, re)
                    a0 = st_s
                    a1 = st_s
                    a1 += NoiseState.s_priv
                    a2 = st_s
                    a2 += NoiseState.re
                    invoke noise_dh_and_mix
                    if rv0 == 0 then
                        t0 = 1
                        mem32[st_s + NoiseState.failed] = t0:32
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    // payload -> out[80..)
                    a0 = st_s
                    a1 = pl_s
                    a2 = pl_len_s
                    a3 = out_s
                    a3 += 80
                    invoke noise_encrypt_and_hash
                    if rv1 == 0 then
                        t0 = 1
                        mem32[st_s + NoiseState.failed] = t0:32
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    t0 = 2
                    mem32[st_s + NoiseState.step] = t0:32
                    t0 = pl_len_s
                    t0 += 96
                    rv0 = t0
                    rv1 = 1
                    goto .done
                end

                if step_s == 2 then
                    // XX msg 3 (Initiator): -> s, se
                    if t1 ~= NOISE_INITIATOR then
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end
                    t0 = pl_len_s
                    t0 += 64
                    if t0 <u pl_len_s then
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end
                    if cap_s <u t0 then
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    // s: EncryptAndHash(s_pub, 32) -> out[0..48)
                    a0 = st_s
                    a1 = st_s
                    a1 += NoiseState.s_pub
                    a2 = 32
                    a3 = out_s
                    invoke noise_encrypt_and_hash
                    if rv1 == 0 then
                        t0 = 1
                        mem32[st_s + NoiseState.failed] = t0:32
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    // se (initiator): DH(s_priv, re)
                    a0 = st_s
                    a1 = st_s
                    a1 += NoiseState.s_priv
                    a2 = st_s
                    a2 += NoiseState.re
                    invoke noise_dh_and_mix
                    if rv0 == 0 then
                        t0 = 1
                        mem32[st_s + NoiseState.failed] = t0:32
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    // payload -> out[48..)
                    a0 = st_s
                    a1 = pl_s
                    a2 = pl_len_s
                    a3 = out_s
                    a3 += 48
                    invoke noise_encrypt_and_hash
                    if rv1 == 0 then
                        t0 = 1
                        mem32[st_s + NoiseState.failed] = t0:32
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    t0 = 3
                    mem32[st_s + NoiseState.step] = t0:32
                    t0 = pl_len_s
                    t0 += 64
                    rv0 = t0
                    rv1 = 1
                    goto .done
                end

                rv0 = 0
                rv1 = 0
                goto .done
            end

            // Pattern == NOISE_PAT_IK
            if step_s == 0 then
                // IK msg 1 (Initiator): -> e, es, s, ss
                if t1 ~= NOISE_INITIATOR then
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end
                t0 = pl_len_s
                t0 += 96
                if t0 <u pl_len_s then
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end
                if cap_s <u t0 then
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end

                // e
                t0 = mem64[st_s + NoiseState.e_pub + 0]
                mem64[out_s + 0] = t0
                t0 = mem64[st_s + NoiseState.e_pub + 8]
                mem64[out_s + 8] = t0
                t0 = mem64[st_s + NoiseState.e_pub + 16]
                mem64[out_s + 16] = t0
                t0 = mem64[st_s + NoiseState.e_pub + 24]
                mem64[out_s + 24] = t0

                a0 = st_s
                a1 = out_s
                a2 = 32
                invoke noise_mix_hash

                // es (initiator): DH(e_priv, rs)
                a0 = st_s
                a1 = st_s
                a1 += NoiseState.e_priv
                a2 = st_s
                a2 += NoiseState.rs
                invoke noise_dh_and_mix
                if rv0 == 0 then
                    t0 = 1
                    mem32[st_s + NoiseState.failed] = t0:32
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end

                // s: EncryptAndHash(s_pub, 32) -> out[32..80)
                a0 = st_s
                a1 = st_s
                a1 += NoiseState.s_pub
                a2 = 32
                a3 = out_s
                a3 += 32
                invoke noise_encrypt_and_hash
                if rv1 == 0 then
                    t0 = 1
                    mem32[st_s + NoiseState.failed] = t0:32
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end

                // ss: DH(s_priv, rs)
                a0 = st_s
                a1 = st_s
                a1 += NoiseState.s_priv
                a2 = st_s
                a2 += NoiseState.rs
                invoke noise_dh_and_mix
                if rv0 == 0 then
                    t0 = 1
                    mem32[st_s + NoiseState.failed] = t0:32
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end

                // payload -> out[80..)
                a0 = st_s
                a1 = pl_s
                a2 = pl_len_s
                a3 = out_s
                a3 += 80
                invoke noise_encrypt_and_hash
                if rv1 == 0 then
                    t0 = 1
                    mem32[st_s + NoiseState.failed] = t0:32
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end

                t0 = 1
                mem32[st_s + NoiseState.step] = t0:32
                t0 = pl_len_s
                t0 += 96
                rv0 = t0
                rv1 = 1
                goto .done
            end

            if step_s == 1 then
                // IK msg 2 (Responder): <- e, ee, se
                if t1 ~= NOISE_RESPONDER then
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end
                t0 = pl_len_s
                t0 += 48
                if t0 <u pl_len_s then
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end
                if cap_s <u t0 then
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end

                // e
                t0 = mem64[st_s + NoiseState.e_pub + 0]
                mem64[out_s + 0] = t0
                t0 = mem64[st_s + NoiseState.e_pub + 8]
                mem64[out_s + 8] = t0
                t0 = mem64[st_s + NoiseState.e_pub + 16]
                mem64[out_s + 16] = t0
                t0 = mem64[st_s + NoiseState.e_pub + 24]
                mem64[out_s + 24] = t0

                a0 = st_s
                a1 = out_s
                a2 = 32
                invoke noise_mix_hash

                // ee: DH(e_priv, re)
                a0 = st_s
                a1 = st_s
                a1 += NoiseState.e_priv
                a2 = st_s
                a2 += NoiseState.re
                invoke noise_dh_and_mix
                if rv0 == 0 then
                    t0 = 1
                    mem32[st_s + NoiseState.failed] = t0:32
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end

                // se (responder): DH(e_priv, rs)
                a0 = st_s
                a1 = st_s
                a1 += NoiseState.e_priv
                a2 = st_s
                a2 += NoiseState.rs
                invoke noise_dh_and_mix
                if rv0 == 0 then
                    t0 = 1
                    mem32[st_s + NoiseState.failed] = t0:32
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end

                // payload -> out[32..)
                a0 = st_s
                a1 = pl_s
                a2 = pl_len_s
                a3 = out_s
                a3 += 32
                invoke noise_encrypt_and_hash
                if rv1 == 0 then
                    t0 = 1
                    mem32[st_s + NoiseState.failed] = t0:32
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end

                t0 = 2
                mem32[st_s + NoiseState.step] = t0:32
                t0 = pl_len_s
                t0 += 48
                rv0 = t0
                rv1 = 1
                goto .done
            end

            rv0 = 0
            rv1 = 0
        .done:
        end
        ret
    end

// ---- Noise §5.3: noise_read_msg(st, msg, msg_len, out, out_cap) -> (pt_len, ok) ----
align 4
noise_read_msg:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let st_s @ abi.s0, msg_s @ abi.s1, msg_len_s @ abi.s2
        let out_s @ abi.s3, cap_s @ abi.s4, step_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            st_s = a0
            msg_s = a1
            msg_len_s = a2
            out_s = a3
            cap_s = a4

            t0 = mem32[st_s + NoiseState.failed]
            if t0 ~= 0 then
                rv0 = 0
                rv1 = 0
                goto .done
            end

            step_s = mem32[st_s + NoiseState.step]
            t0 = mem32[st_s + NoiseState.pattern]
            t1 = mem32[st_s + NoiseState.is_initiator]

            if t0 == NOISE_PAT_XX then
                if step_s == 0 then
                    // XX msg 1 (Responder reads): -> e
                    if t1 ~= NOISE_RESPONDER then
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end
                    if msg_len_s <u 32 then
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end
                    t0 = msg_len_s
                    t0 -= 32
                    if cap_s <u t0 then
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    // re = msg[0..32)
                    t0 = mem64[msg_s + 0]
                    mem64[st_s + NoiseState.re + 0] = t0
                    t0 = mem64[msg_s + 8]
                    mem64[st_s + NoiseState.re + 8] = t0
                    t0 = mem64[msg_s + 16]
                    mem64[st_s + NoiseState.re + 16] = t0
                    t0 = mem64[msg_s + 24]
                    mem64[st_s + NoiseState.re + 24] = t0
                    t0 = 1
                    mem32[st_s + NoiseState.has_re] = t0:32

                    a0 = st_s
                    a1 = st_s
                    a1 += NoiseState.re
                    a2 = 32
                    invoke noise_mix_hash

                    // payload
                    a0 = st_s
                    a1 = msg_s
                    a1 += 32
                    a2 = msg_len_s
                    a2 -= 32
                    a3 = out_s
                    invoke noise_decrypt_and_hash
                    if rv1 == 0 then
                        t0 = 1
                        mem32[st_s + NoiseState.failed] = t0:32
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    t0 = 1
                    mem32[st_s + NoiseState.step] = t0:32
                    t0 = msg_len_s
                    t0 -= 32
                    rv0 = t0
                    rv1 = 1
                    goto .done
                end

                if step_s == 1 then
                    // XX msg 2 (Initiator reads): <- e, ee, s, es
                    if t1 ~= NOISE_INITIATOR then
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end
                    if msg_len_s <u 96 then
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end
                    t0 = msg_len_s
                    t0 -= 96
                    if cap_s <u t0 then
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    // e
                    t0 = mem64[msg_s + 0]
                    mem64[st_s + NoiseState.re + 0] = t0
                    t0 = mem64[msg_s + 8]
                    mem64[st_s + NoiseState.re + 8] = t0
                    t0 = mem64[msg_s + 16]
                    mem64[st_s + NoiseState.re + 16] = t0
                    t0 = mem64[msg_s + 24]
                    mem64[st_s + NoiseState.re + 24] = t0
                    t0 = 1
                    mem32[st_s + NoiseState.has_re] = t0:32

                    a0 = st_s
                    a1 = st_s
                    a1 += NoiseState.re
                    a2 = 32
                    invoke noise_mix_hash

                    // ee: DH(e_priv, re)
                    a0 = st_s
                    a1 = st_s
                    a1 += NoiseState.e_priv
                    a2 = st_s
                    a2 += NoiseState.re
                    invoke noise_dh_and_mix
                    if rv0 == 0 then
                        t0 = 1
                        mem32[st_s + NoiseState.failed] = t0:32
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    // s: DecryptAndHash(msg + 32, 48) -> st.rs
                    a0 = st_s
                    a1 = msg_s
                    a1 += 32
                    a2 = 48
                    a3 = st_s
                    a3 += NoiseState.rs
                    invoke noise_decrypt_and_hash
                    if rv1 == 0 then
                        t0 = 1
                        mem32[st_s + NoiseState.failed] = t0:32
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    // es (initiator): DH(e_priv, rs)
                    a0 = st_s
                    a1 = st_s
                    a1 += NoiseState.e_priv
                    a2 = st_s
                    a2 += NoiseState.rs
                    invoke noise_dh_and_mix
                    if rv0 == 0 then
                        t0 = 1
                        mem32[st_s + NoiseState.failed] = t0:32
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    // payload: DecryptAndHash(msg + 80, msg_len - 80) -> out
                    a0 = st_s
                    a1 = msg_s
                    a1 += 80
                    a2 = msg_len_s
                    a2 -= 80
                    a3 = out_s
                    invoke noise_decrypt_and_hash
                    if rv1 == 0 then
                        t0 = 1
                        mem32[st_s + NoiseState.failed] = t0:32
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    t0 = 1
                    mem32[st_s + NoiseState.has_rs] = t0:32
                    t0 = 2
                    mem32[st_s + NoiseState.step] = t0:32
                    t0 = msg_len_s
                    t0 -= 96
                    rv0 = t0
                    rv1 = 1
                    goto .done
                end

                if step_s == 2 then
                    // XX msg 3 (Responder reads): -> s, se
                    if t1 ~= NOISE_RESPONDER then
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end
                    if msg_len_s <u 64 then
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end
                    t0 = msg_len_s
                    t0 -= 64
                    if cap_s <u t0 then
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    // s: DecryptAndHash(msg, 48) -> st.rs
                    a0 = st_s
                    a1 = msg_s
                    a2 = 48
                    a3 = st_s
                    a3 += NoiseState.rs
                    invoke noise_decrypt_and_hash
                    if rv1 == 0 then
                        t0 = 1
                        mem32[st_s + NoiseState.failed] = t0:32
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    // se (responder): DH(e_priv, rs)
                    a0 = st_s
                    a1 = st_s
                    a1 += NoiseState.e_priv
                    a2 = st_s
                    a2 += NoiseState.rs
                    invoke noise_dh_and_mix
                    if rv0 == 0 then
                        t0 = 1
                        mem32[st_s + NoiseState.failed] = t0:32
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    // payload: DecryptAndHash(msg + 48, msg_len - 48) -> out
                    a0 = st_s
                    a1 = msg_s
                    a1 += 48
                    a2 = msg_len_s
                    a2 -= 48
                    a3 = out_s
                    invoke noise_decrypt_and_hash
                    if rv1 == 0 then
                        t0 = 1
                        mem32[st_s + NoiseState.failed] = t0:32
                        rv0 = 0
                        rv1 = 0
                        goto .done
                    end

                    t0 = 1
                    mem32[st_s + NoiseState.has_rs] = t0:32
                    t0 = 3
                    mem32[st_s + NoiseState.step] = t0:32
                    t0 = msg_len_s
                    t0 -= 64
                    rv0 = t0
                    rv1 = 1
                    goto .done
                end

                rv0 = 0
                rv1 = 0
                goto .done
            end

            // Pattern == NOISE_PAT_IK
            if step_s == 0 then
                // IK msg 1 (Responder reads): -> e, es, s, ss
                if t1 ~= NOISE_RESPONDER then
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end
                if msg_len_s <u 96 then
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end
                t0 = msg_len_s
                t0 -= 96
                if cap_s <u t0 then
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end

                // e
                t0 = mem64[msg_s + 0]
                mem64[st_s + NoiseState.re + 0] = t0
                t0 = mem64[msg_s + 8]
                mem64[st_s + NoiseState.re + 8] = t0
                t0 = mem64[msg_s + 16]
                mem64[st_s + NoiseState.re + 16] = t0
                t0 = mem64[msg_s + 24]
                mem64[st_s + NoiseState.re + 24] = t0
                t0 = 1
                mem32[st_s + NoiseState.has_re] = t0:32

                a0 = st_s
                a1 = st_s
                a1 += NoiseState.re
                a2 = 32
                invoke noise_mix_hash

                // es (responder): DH(s_priv, re)
                a0 = st_s
                a1 = st_s
                a1 += NoiseState.s_priv
                a2 = st_s
                a2 += NoiseState.re
                invoke noise_dh_and_mix
                if rv0 == 0 then
                    t0 = 1
                    mem32[st_s + NoiseState.failed] = t0:32
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end

                // s: DecryptAndHash(msg + 32, 48) -> st.rs
                a0 = st_s
                a1 = msg_s
                a1 += 32
                a2 = 48
                a3 = st_s
                a3 += NoiseState.rs
                invoke noise_decrypt_and_hash
                if rv1 == 0 then
                    t0 = 1
                    mem32[st_s + NoiseState.failed] = t0:32
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end

                // ss: DH(s_priv, rs)
                a0 = st_s
                a1 = st_s
                a1 += NoiseState.s_priv
                a2 = st_s
                a2 += NoiseState.rs
                invoke noise_dh_and_mix
                if rv0 == 0 then
                    t0 = 1
                    mem32[st_s + NoiseState.failed] = t0:32
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end

                // payload: DecryptAndHash(msg + 80, msg_len - 80) -> out
                a0 = st_s
                a1 = msg_s
                a1 += 80
                a2 = msg_len_s
                a2 -= 80
                a3 = out_s
                invoke noise_decrypt_and_hash
                if rv1 == 0 then
                    t0 = 1
                    mem32[st_s + NoiseState.failed] = t0:32
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end

                t0 = 1
                mem32[st_s + NoiseState.has_rs] = t0:32
                mem32[st_s + NoiseState.step] = t0:32
                t0 = msg_len_s
                t0 -= 96
                rv0 = t0
                rv1 = 1
                goto .done
            end

            if step_s == 1 then
                // IK msg 2 (Initiator reads): <- e, ee, se
                if t1 ~= NOISE_INITIATOR then
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end
                if msg_len_s <u 48 then
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end
                t0 = msg_len_s
                t0 -= 48
                if cap_s <u t0 then
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end

                // e
                t0 = mem64[msg_s + 0]
                mem64[st_s + NoiseState.re + 0] = t0
                t0 = mem64[msg_s + 8]
                mem64[st_s + NoiseState.re + 8] = t0
                t0 = mem64[msg_s + 16]
                mem64[st_s + NoiseState.re + 16] = t0
                t0 = mem64[msg_s + 24]
                mem64[st_s + NoiseState.re + 24] = t0
                t0 = 1
                mem32[st_s + NoiseState.has_re] = t0:32

                a0 = st_s
                a1 = st_s
                a1 += NoiseState.re
                a2 = 32
                invoke noise_mix_hash

                // ee: DH(e_priv, re)
                a0 = st_s
                a1 = st_s
                a1 += NoiseState.e_priv
                a2 = st_s
                a2 += NoiseState.re
                invoke noise_dh_and_mix
                if rv0 == 0 then
                    t0 = 1
                    mem32[st_s + NoiseState.failed] = t0:32
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end

                // se (initiator): DH(s_priv, re)
                a0 = st_s
                a1 = st_s
                a1 += NoiseState.s_priv
                a2 = st_s
                a2 += NoiseState.re
                invoke noise_dh_and_mix
                if rv0 == 0 then
                    t0 = 1
                    mem32[st_s + NoiseState.failed] = t0:32
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end

                // payload: DecryptAndHash(msg + 32, msg_len - 32) -> out
                a0 = st_s
                a1 = msg_s
                a1 += 32
                a2 = msg_len_s
                a2 -= 32
                a3 = out_s
                invoke noise_decrypt_and_hash
                if rv1 == 0 then
                    t0 = 1
                    mem32[st_s + NoiseState.failed] = t0:32
                    rv0 = 0
                    rv1 = 0
                    goto .done
                end

                t0 = 2
                mem32[st_s + NoiseState.step] = t0:32
                t0 = msg_len_s
                t0 -= 48
                rv0 = t0
                rv1 = 1
                goto .done
            end

            rv0 = 0
            rv1 = 0
        .done:
        end
        ret
    end

// ---- Noise §5.2: noise_split(st, tx, rx) -> bool ----
// Valid only after handshake completes; derives (c1, c2) = HKDF(ck, "") and scrubs secrets in st.
align 4
noise_split:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let st_s @ abi.s0, tx_s @ abi.s1, rx_s @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(prk: u8[32], okm: u8[64]), align 16
            st_s = a0
            tx_s = a1
            rx_s = a2

            t0 = mem32[st_s + NoiseState.failed]
            if t0 ~= 0 then
                rv = 0
                goto .done
            end

            t0 = mem32[st_s + NoiseState.pattern]
            t1 = mem32[st_s + NoiseState.step]
            if t0 == NOISE_PAT_XX then
                if t1 ~= 3 then
                    rv = 0
                    goto .done
                end
            else
                if t0 == NOISE_PAT_IK then
                    if t1 ~= 2 then
                        rv = 0
                        goto .done
                    end
                else
                    rv = 0
                    goto .done
                end
            end

            // (temp_k1, temp_k2) = HKDF(ck, zerolen, 2)
            a0 = st_s
            a0 += NoiseState.ck
            a1 = 32
            addr_stack @a2, frame.prk
            a3 = 0
            addr_stack @a4, frame.prk
            invoke sha.hkdf_sha256_extract

            addr_stack @a0, frame.prk
            addr_stack @a1, frame.prk
            a2 = 0
            addr_stack @a3, frame.okm
            a4 = 64
            invoke sha.hkdf_sha256_expand

            t0 = mem32[st_s + NoiseState.is_initiator]
            if t0 == NOISE_INITIATOR then
                a0 = tx_s
                addr_stack @a1, frame.okm + 0
                invoke noise_cipher_init

                a0 = rx_s
                addr_stack @a1, frame.okm + 32
                invoke noise_cipher_init
            else
                a0 = tx_s
                addr_stack @a1, frame.okm + 32
                invoke noise_cipher_init

                a0 = rx_s
                addr_stack @a1, frame.okm + 0
                invoke noise_cipher_init
            end

            // Scrub stack HKDF intermediates
            t0 = 0
            mem64[stack + frame.prk + 0] = t0
            mem64[stack + frame.prk + 8] = t0
            mem64[stack + frame.prk + 16] = t0
            mem64[stack + frame.prk + 24] = t0
            mem64[stack + frame.okm + 0] = t0
            mem64[stack + frame.okm + 8] = t0
            mem64[stack + frame.okm + 16] = t0
            mem64[stack + frame.okm + 24] = t0
            mem64[stack + frame.okm + 32] = t0
            mem64[stack + frame.okm + 40] = t0
            mem64[stack + frame.okm + 48] = t0
            mem64[stack + frame.okm + 56] = t0

            // Scrub handshake secrets in NoiseState (cs, ck, s_priv, e_priv),
            // preserving public h (handshake hash) and authenticated rs!
            mem64[st_s + 0] = t0
            mem64[st_s + 8] = t0
            mem64[st_s + 16] = t0
            mem64[st_s + 24] = t0
            mem64[st_s + 32] = t0
            mem64[st_s + 40] = t0
            mem64[st_s + NoiseState.ck + 0] = t0
            mem64[st_s + NoiseState.ck + 8] = t0
            mem64[st_s + NoiseState.ck + 16] = t0
            mem64[st_s + NoiseState.ck + 24] = t0
            mem64[st_s + NoiseState.s_priv + 0] = t0
            mem64[st_s + NoiseState.s_priv + 8] = t0
            mem64[st_s + NoiseState.s_priv + 16] = t0
            mem64[st_s + NoiseState.s_priv + 24] = t0
            mem64[st_s + NoiseState.e_priv + 0] = t0
            mem64[st_s + NoiseState.e_priv + 8] = t0
            mem64[st_s + NoiseState.e_priv + 16] = t0
            mem64[st_s + NoiseState.e_priv + 24] = t0

            t0 = 1
            mem32[st_s + NoiseState.failed] = t0:32
            rv = 1
        .done:
        end
        ret
    end

// ---- noise_remote_static(st, out32) -> bool ----
align 4
noise_remote_static:
    do
        let st @ abi.arg0, out @ abi.arg1
        let rv @ abi.ret0, t0 @ abi.t0
        t0 = mem32[st + NoiseState.has_rs]
        if t0 == 0 then
            rv = 0
            ret
        end
        t0 = mem64[st + NoiseState.rs + 0]
        mem64[out + 0] = t0
        t0 = mem64[st + NoiseState.rs + 8]
        mem64[out + 8] = t0
        t0 = mem64[st + NoiseState.rs + 16]
        mem64[out + 16] = t0
        t0 = mem64[st + NoiseState.rs + 24]
        mem64[out + 24] = t0
        rv = 1
        ret
    end

end
