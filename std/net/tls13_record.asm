// std/net/tls13_record.asm — Layer 1: Dual-Arch RFC 8446 TLS 1.3 Key Schedule & Record Protection Layer
// Dependencies: Layer 1 only (std/crypto/sha256.asm, std/crypto/aes_gcm.asm, std/crypto/chacha20_poly1305.asm).
// Zero OS dependencies, zero syscalls, zero libc, zero heap, zero hidden mutable globals.
// Emits 0 bytes on import. 100% pure portable `do ... end` (zero native arms).
// Supports both AArch64 (--target aapcs64) and x86-64 (--target sysv_x64).
// Regions: rodata, text

import "std/crypto/sha256.asm" as sha
import "std/crypto/aes_gcm.asm" as aes
import "std/crypto/chacha20_poly1305.asm" as cc

if_arch x86
    bits 64
end

// ============================================================================
// Constants (RFC 8446 §5 & §B.4)
// ============================================================================

// Cipher suites
TLS_AES_128_GCM_SHA256       = 0x1301
TLS_CHACHA20_POLY1305_SHA256 = 0x1303

// Record content types
TLS_CT_CHANGE_CIPHER_SPEC    = 20
TLS_CT_ALERT                 = 21
TLS_CT_HANDSHAKE             = 22
TLS_CT_APPDATA               = 23

// Record sizing
TLS_RECORD_HDR_LEN           = 5
TLS_MAX_PLAINTEXT            = 16384
TLS_MAX_CIPHERTEXT           = 16640
TLS_TAG_LEN                  = 16

// ============================================================================
// Structs (C layout)
// ============================================================================

struct Tls13Traffic, layout=c
    cipher: u32                 // +0..3    TLS_AES_128_GCM_SHA256 (0x1301) or TLS_CHACHA20_POLY1305_SHA256 (0x1303)
    active: u32                 // +4..7    1 if initialized/active, 0 otherwise
    seq:    u64                 // +8..15   64-bit record sequence number
    secret: u8[32]              // +16..47  current traffic secret
    key:    u8[32]              // +48..79  derived AEAD key (16B for 0x1301, 32B for 0x1303)
    iv:     u8[12]              // +80..91  derived 12-byte static IV
    _pad:   u32                 // +92..95  alignment padding
end
assert Tls13Traffic.SIZE == 96
assert Tls13Traffic.cipher == 0
assert Tls13Traffic.active == 4
assert Tls13Traffic.seq == 8
assert Tls13Traffic.secret == 16
assert Tls13Traffic.key == 48
assert Tls13Traffic.iv == 80
assert Tls13Traffic._pad == 92

struct Tls13KeySched, layout=c
    early_secret:  u8[32]       // +0..31
    hs_secret:     u8[32]       // +32..63
    master_secret: u8[32]       // +64..95
    c_hs_secret:   u8[32]       // +96..127
    s_hs_secret:   u8[32]       // +128..159
    c_ap_secret:   u8[32]       // +160..191
    s_ap_secret:   u8[32]       // +192..223
end
assert Tls13KeySched.SIZE == 224
assert Tls13KeySched.early_secret == 0
assert Tls13KeySched.hs_secret == 32
assert Tls13KeySched.master_secret == 64
assert Tls13KeySched.c_hs_secret == 96
assert Tls13KeySched.s_hs_secret == 128
assert Tls13KeySched.c_ap_secret == 160
assert Tls13KeySched.s_ap_secret == 192

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function tls13_hkdf_expand_label(secret32: *const u8, label_cstr: *const u8, ctx: *const u8, ctx_len: usize, out: *u8, out_len: usize): bool
contract tls13_hkdf_expand_label
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 1856
    stack_net 0
end

// hydro: function tls13_derive_secret(secret32: *const u8, label_cstr: *const u8, transcript_hash32: *const u8, out32: *u8): bool
contract tls13_derive_secret
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 1856
    stack_net 0
end

// hydro: function tls13_ks_init(ks: *Tls13KeySched)
contract tls13_ks_init
    inputs    abi.arg0
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 1120
    stack_net 0
end

// hydro: function tls13_ks_derive_handshake(ks: *Tls13KeySched, shared_secret: *const u8, shared_len: usize, sh_transcript_hash32: *const u8): bool
contract tls13_ks_derive_handshake
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 2048
    stack_net 0
end

// hydro: function tls13_ks_derive_master(ks: *Tls13KeySched, sf_transcript_hash32: *const u8): bool
contract tls13_ks_derive_master
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 2048
    stack_net 0
end

// hydro: function tls13_finished_verify_data(base_secret32: *const u8, transcript_hash32: *const u8, out32: *u8): bool
contract tls13_finished_verify_data
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 2048
    stack_net 0
end

// hydro: function tls13_traffic_init(tr: *Tls13Traffic, cipher: u32, secret32: *const u8): bool
contract tls13_traffic_init
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 2048
    stack_net 0
end

// hydro: function tls13_traffic_update_key(tr: *Tls13Traffic): bool
contract tls13_traffic_update_key
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 2208
    stack_net 0
end

contract tls13_build_nonce
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg1, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function tls13_record_seal(tr: *Tls13Traffic, inner_type: u32, pt: *const u8, pt_len: usize, rec_out: *u8, rec_cap: usize): (usize, bool)
contract tls13_record_seal
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_max 960
    stack_net 0
end

// hydro: function tls13_record_open(tr: *Tls13Traffic, rec: *const u8, rec_len: usize, pt_out: *u8, pt_cap: usize, inner_type_out: *u8): (usize, bool)
contract tls13_record_open
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_max 960
    stack_net 0
end

// ============================================================================
// Read-Only Constants Region
// ============================================================================
region rodata, align=16

tls13_zeros32:
    fill 32, 0
assert $ - tls13_zeros32 == 32

// SHA-256("") = e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
tls13_empty_sha256:
    byte 0xe3, 0xb0, 0xc4, 0x42, 0x98, 0xfc, 0x1c, 0x14
    byte 0x9a, 0xfb, 0xf4, 0xc8, 0x99, 0x6f, 0xb9, 0x24
    byte 0x27, 0xae, 0x41, 0xe4, 0x64, 0x9b, 0x93, 0x4c
    byte 0xa4, 0x95, 0x99, 0x1b, 0x78, 0x52, 0xb8, 0x55
assert $ - tls13_empty_sha256 == 32

tls13_lbl_derived:
    byte "derived", 0

tls13_lbl_c_hs:
    byte "c hs traffic", 0

tls13_lbl_s_hs:
    byte "s hs traffic", 0

tls13_lbl_c_ap:
    byte "c ap traffic", 0

tls13_lbl_s_ap:
    byte "s ap traffic", 0

tls13_lbl_finished:
    byte "finished", 0

tls13_lbl_key:
    byte "key", 0

tls13_lbl_iv:
    byte "iv", 0

tls13_lbl_upd:
    byte "traffic upd", 0

end

// ============================================================================
// Implementation
// ============================================================================
region text, align=16

// ---- RFC 8446 §7.1: tls13_hkdf_expand_label(secret32, label_cstr, ctx, ctx_len, out, out_len) -> bool ----
// Builds HkdfLabel = be16(out_len) || u8(6 + strlen(label)) || "tls13 " || label || u8(ctx_len) || ctx
// and invokes sha.hkdf_sha256_expand.
align 4
tls13_hkdf_expand_label:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let sec_s @ abi.s0, lbl_s @ abi.s1, ctx_s @ abi.s2
        let ctx_len_s @ abi.s3, out_s @ abi.s4, out_len_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(info: u8[256]), align 16
            sec_s = a0
            lbl_s = a1
            ctx_s = a2
            ctx_len_s = a3
            out_s = a4
            out_len_s = a5

            // Validate out_len <= 65535 and ctx_len <= 255
            t0 = 65535
            if out_len_s >u t0 then
                rv = 0
            else
                if ctx_len_s >u 255 then
                    rv = 0
                else
                    // Compute label_len = strlen(lbl_s), bounded at 246 (since 10 + label_len + ctx_len <= 256)
                    a0 = 0
                    a1 = 1
                    while a1 ~= 0 do
                        t0 = mem8[lbl_s + a0]
                        if t0 == 0 then
                            a1 = 0
                        else
                            a0 += 1
                            if a0 >u 246 then
                                a1 = 0
                            end
                        end
                    end

                    // Check total HkdfLabel length: 10 + label_len + ctx_len <= 256
                    a2 = a0
                    a2 += ctx_len_s
                    a2 += 10
                    if a0 >u 246 then
                        rv = 0
                    else
                        if a2 >u 256 then
                            rv = 0
                        else
                            addr_stack @a3, frame.info

                            // be16(out_len)
                            t0 = out_len_s
                            t0 >>= 8
                            mem8[a3 + 0] = t0
                            mem8[a3 + 1] = out_len_s

                            // u8(6 + label_len)
                            t0 = a0
                            t0 += 6
                            mem8[a3 + 2] = t0

                            // "tls13 "
                            t0 = 0x74
                            mem8[a3 + 3] = t0
                            t0 = 0x6c
                            mem8[a3 + 4] = t0
                            t0 = 0x73
                            mem8[a3 + 5] = t0
                            t0 = 0x31
                            mem8[a3 + 6] = t0
                            t0 = 0x33
                            mem8[a3 + 7] = t0
                            t0 = 0x20
                            mem8[a3 + 8] = t0

                            // label bytes
                            a4 = 0
                            while a4 <u a0 do
                                t0 = mem8[lbl_s + a4]
                                t1 = a4
                                t1 += 9
                                mem8[a3 + t1] = t0
                                a4 += 1
                            end

                            // u8(ctx_len)
                            a5 = a0
                            a5 += 9
                            mem8[a3 + a5] = ctx_len_s
                            a5 += 1

                            // ctx bytes
                            a4 = 0
                            while a4 <u ctx_len_s do
                                t0 = mem8[ctx_s + a4]
                                t1 = a5
                                t1 += a4
                                mem8[a3 + t1] = t0
                                a4 += 1
                            end

                            // Call sha.hkdf_sha256_expand(sec_s, info, a2, out_s, out_len_s)
                            a0 = sec_s
                            a1 = a3
                            // a2 already holds total_len
                            a3 = out_s
                            a4 = out_len_s
                            invoke sha.hkdf_sha256_expand
                        end
                    end
                end
            end
        end
        ret
    end

// ---- RFC 8446 §7.1: tls13_derive_secret(secret32, label_cstr, transcript_hash32, out32) -> bool ----
align 4
tls13_derive_secret:
    do
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        a4 = a3
        a3 = 32
        a5 = 32
        tail_invoke tls13_hkdf_expand_label
    end

// ---- RFC 8446 §7.1: tls13_ks_init(ks: *Tls13KeySched) ----
// Zeroes ks and sets early_secret = HKDF-Extract(0^32, 0^32).
align 4
tls13_ks_init:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        let ks_s @ abi.s0
        frame save abi.lr, abi.s0, align 16
            ks_s = a0

            // Zero entire Tls13KeySched (224 bytes = 28 qwords)
            t0 = 0
            t1 = 0
            while t1 <u Tls13KeySched.SIZE do
                mem64[ks_s + t1] = t0
                t1 += 8
            end

            // early_secret = HKDF-Extract(0^32, 0^32)
            addr.near @a0, tls13_zeros32
            a1 = 32
            a2 = a0
            a3 = 32
            a4 = ks_s
            invoke sha.hkdf_sha256_extract
        end
        ret
    end

// ---- RFC 8446 §7.1: tls13_ks_derive_handshake(ks, shared_secret, shared_len, sh_transcript_hash32) -> bool ----
align 4
tls13_ks_derive_handshake:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4
        let rv @ abi.ret0, t0 @ abi.t0
        let ks_s @ abi.s0, ss_s @ abi.s1, ss_len_s @ abi.s2, sh_s @ abi.s3, ok_s @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(derived: u8[32]), align 16
            ks_s = a0
            ss_s = a1
            ss_len_s = a2
            sh_s = a3
            ok_s = 0

            // 1. derived = Derive-Secret(early_secret, "derived", SHA256(""))
            a0 = ks_s
            addr.near @a1, tls13_lbl_derived
            addr.near @a2, tls13_empty_sha256
            addr_stack @a3, frame.derived
            invoke tls13_derive_secret

            if rv ~= 0 then
                // 2. hs_secret = HKDF-Extract(derived, shared_secret)
                addr_stack @a0, frame.derived
                a1 = 32
                a2 = ss_s
                a3 = ss_len_s
                a4 = ks_s
                a4 += Tls13KeySched.hs_secret
                invoke sha.hkdf_sha256_extract

                // 3. c_hs_secret = Derive-Secret(hs_secret, "c hs traffic", sh_hash)
                a0 = ks_s
                a0 += Tls13KeySched.hs_secret
                addr.near @a1, tls13_lbl_c_hs
                a2 = sh_s
                a3 = ks_s
                a3 += Tls13KeySched.c_hs_secret
                invoke tls13_derive_secret

                if rv ~= 0 then
                    // 4. s_hs_secret = Derive-Secret(hs_secret, "s hs traffic", sh_hash)
                    a0 = ks_s
                    a0 += Tls13KeySched.hs_secret
                    addr.near @a1, tls13_lbl_s_hs
                    a2 = sh_s
                    a3 = ks_s
                    a3 += Tls13KeySched.s_hs_secret
                    invoke tls13_derive_secret
                    ok_s = rv
                end
            end

            // Scrub derived secret
            t0 = 0
            mem64[stack + frame.derived + 0] = t0
            mem64[stack + frame.derived + 8] = t0
            mem64[stack + frame.derived + 16] = t0
            mem64[stack + frame.derived + 24] = t0

            rv = ok_s
        end
        ret
    end

// ---- RFC 8446 §7.1: tls13_ks_derive_master(ks, sf_transcript_hash32) -> bool ----
align 4
tls13_ks_derive_master:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4
        let rv @ abi.ret0, t0 @ abi.t0
        let ks_s @ abi.s0, sf_s @ abi.s1, ok_s @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(derived: u8[32]), align 16
            ks_s = a0
            sf_s = a1
            ok_s = 0

            // 1. derived = Derive-Secret(hs_secret, "derived", SHA256(""))
            a0 = ks_s
            a0 += Tls13KeySched.hs_secret
            addr.near @a1, tls13_lbl_derived
            addr.near @a2, tls13_empty_sha256
            addr_stack @a3, frame.derived
            invoke tls13_derive_secret

            if rv ~= 0 then
                // 2. master_secret = HKDF-Extract(derived, 0^32)
                addr_stack @a0, frame.derived
                a1 = 32
                addr.near @a2, tls13_zeros32
                a3 = 32
                a4 = ks_s
                a4 += Tls13KeySched.master_secret
                invoke sha.hkdf_sha256_extract

                // 3. c_ap_secret = Derive-Secret(master_secret, "c ap traffic", sf_hash)
                a0 = ks_s
                a0 += Tls13KeySched.master_secret
                addr.near @a1, tls13_lbl_c_ap
                a2 = sf_s
                a3 = ks_s
                a3 += Tls13KeySched.c_ap_secret
                invoke tls13_derive_secret

                if rv ~= 0 then
                    // 4. s_ap_secret = Derive-Secret(master_secret, "s ap traffic", sf_hash)
                    a0 = ks_s
                    a0 += Tls13KeySched.master_secret
                    addr.near @a1, tls13_lbl_s_ap
                    a2 = sf_s
                    a3 = ks_s
                    a3 += Tls13KeySched.s_ap_secret
                    invoke tls13_derive_secret
                    ok_s = rv
                end
            end

            // Scrub derived secret
            t0 = 0
            mem64[stack + frame.derived + 0] = t0
            mem64[stack + frame.derived + 8] = t0
            mem64[stack + frame.derived + 16] = t0
            mem64[stack + frame.derived + 24] = t0

            rv = ok_s
        end
        ret
    end

// ---- RFC 8446 §4.4.4: tls13_finished_verify_data(base_secret32, transcript_hash32, out32) -> bool ----
align 4
tls13_finished_verify_data:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv @ abi.ret0, t0 @ abi.t0
        let hash_s @ abi.s0, out_s @ abi.s1, ok_s @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(fin_key: u8[32]), align 16
            hash_s = a1
            out_s = a2
            ok_s = 0

            // finished_key = HKDF-Expand-Label(base_secret, "finished", "", 32)
            // a0 already holds base_secret32
            addr.near @a1, tls13_lbl_finished
            a2 = 0
            a3 = 0
            addr_stack @a4, frame.fin_key
            a5 = 32
            invoke tls13_hkdf_expand_label

            if rv ~= 0 then
                // verify_data = HMAC-SHA256(finished_key, transcript_hash32)
                addr_stack @a0, frame.fin_key
                a1 = 32
                a2 = hash_s
                a3 = 32
                a4 = out_s
                invoke sha.hmac_sha256
                ok_s = 1
            end

            // Scrub finished_key on stack
            t0 = 0
            mem64[stack + frame.fin_key + 0] = t0
            mem64[stack + frame.fin_key + 8] = t0
            mem64[stack + frame.fin_key + 16] = t0
            mem64[stack + frame.fin_key + 24] = t0

            rv = ok_s
        end
        ret
    end

// ---- RFC 8446 §7.3: tls13_traffic_init(tr: *Tls13Traffic, cipher: u32, secret32: *const u8) -> bool ----
align 4
tls13_traffic_init:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv @ abi.ret0, t0 @ abi.t0
        let tr_s @ abi.s0, cipher_s @ abi.s1, klen_s @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            tr_s = a0
            cipher_s:32 = a1:32

            klen_s = 0
            t0 = TLS_AES_128_GCM_SHA256
            if cipher_s == t0 then
                klen_s = 16
            else
                t0 = TLS_CHACHA20_POLY1305_SHA256
                if cipher_s == t0 then
                    klen_s = 32
                end
            end

            if klen_s == 0 then
                rv = 0
            else
                // Copy secret32 -> tr.secret (safe even if secret32 == &tr.secret)
                t0 = mem64[a2 + 0]
                mem64[tr_s + Tls13Traffic.secret + 0] = t0
                t0 = mem64[a2 + 8]
                mem64[tr_s + Tls13Traffic.secret + 8] = t0
                t0 = mem64[a2 + 16]
                mem64[tr_s + Tls13Traffic.secret + 16] = t0
                t0 = mem64[a2 + 24]
                mem64[tr_s + Tls13Traffic.secret + 24] = t0

                // Zero tr.key[0..31]
                t0 = 0
                mem64[tr_s + Tls13Traffic.key + 0] = t0
                mem64[tr_s + Tls13Traffic.key + 8] = t0
                mem64[tr_s + Tls13Traffic.key + 16] = t0
                mem64[tr_s + Tls13Traffic.key + 24] = t0

                // Derive key = HKDF-Expand-Label(secret, "key", "", klen)
                a0 = tr_s
                a0 += Tls13Traffic.secret
                addr.near @a1, tls13_lbl_key
                a2 = 0
                a3 = 0
                a4 = tr_s
                a4 += Tls13Traffic.key
                a5 = klen_s
                invoke tls13_hkdf_expand_label

                if rv ~= 0 then
                    // Derive iv = HKDF-Expand-Label(secret, "iv", "", 12)
                    a0 = tr_s
                    a0 += Tls13Traffic.secret
                    addr.near @a1, tls13_lbl_iv
                    a2 = 0
                    a3 = 0
                    a4 = tr_s
                    a4 += Tls13Traffic.iv
                    a5 = 12
                    invoke tls13_hkdf_expand_label

                    if rv ~= 0 then
                        mem32[tr_s + Tls13Traffic.cipher] = cipher_s:32
                        t0 = 1
                        mem32[tr_s + Tls13Traffic.active] = t0:32
                        t0 = 0
                        mem64[tr_s + Tls13Traffic.seq] = t0
                        mem32[tr_s + Tls13Traffic._pad] = t0:32
                        rv = 1
                    end
                end
            end
        end
        ret
    end

// ---- RFC 8446 §7.2: tls13_traffic_update_key(tr: *Tls13Traffic) -> bool ----
align 4
tls13_traffic_update_key:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv @ abi.ret0, t0 @ abi.t0
        let tr_s @ abi.s0, ok_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(next_sec: u8[32]), align 16
            tr_s = a0
            ok_s = 0

            t0 = mem32[tr_s + Tls13Traffic.active]
            if t0 ~= 0 then
                // next_sec = HKDF-Expand-Label(tr.secret, "traffic upd", "", 32)
                a0 = tr_s
                a0 += Tls13Traffic.secret
                addr.near @a1, tls13_lbl_upd
                a2 = 0
                a3 = 0
                addr_stack @a4, frame.next_sec
                a5 = 32
                invoke tls13_hkdf_expand_label

                if rv ~= 0 then
                    a0 = tr_s
                    a1 = mem32[tr_s + Tls13Traffic.cipher]
                    addr_stack @a2, frame.next_sec
                    invoke tls13_traffic_init
                    ok_s = rv
                end

                // Scrub next_sec
                t0 = 0
                mem64[stack + frame.next_sec + 0] = t0
                mem64[stack + frame.next_sec + 8] = t0
                mem64[stack + frame.next_sec + 16] = t0
                mem64[stack + frame.next_sec + 24] = t0
            end

            rv = ok_s
        end
        ret
    end

// ---- Internal: tls13_build_nonce(iv12: *const u8, seq: u64, out12: *u8) ----
// RFC 8446 §5.3: nonce = iv XOR (0x00000000 || be64(seq)).
align 4
tls13_build_nonce:
    do
        let iv @ abi.arg0, seq @ abi.arg1, outp @ abi.arg2
        let idx @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1

        // Copy iv[0..11] -> outp[0..11]
        t0 = mem64[iv + 0]
        mem64[outp + 0] = t0
        t0 = mem32[iv + 8]
        mem32[outp + 8] = t0:32

        // XOR big-endian seq into outp[4..11]
        idx = 12
        while idx >u 4 do
            idx -= 1
            t0 = mem8[outp + idx]
            t1 = seq
            t1 &= 0xff
            t0 ~= t1
            mem8[outp + idx] = t0
            seq >>= 8
        end
        ret
    end

// ---- RFC 8446 §5.2: tls13_record_seal(tr, inner_type, pt, pt_len, rec_out, rec_cap) -> (rec_len, ok) ----
align 4
tls13_record_seal:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let tr_s @ abi.s0, type_s @ abi.s1, pt_s @ abi.s2
        let pt_len_s @ abi.s3, out_s @ abi.s4, cap_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(ap: aes.AesGcmParams, nonce: u8[16], out_len: u64, ok: u64), align 16
            tr_s = a0
            type_s:32 = a1:32
            pt_s = a2
            pt_len_s = a3
            out_s = a4
            cap_s = a5

            // Default failure return
            t0 = 0
            mem64[stack + frame.out_len] = t0
            mem64[stack + frame.ok] = t0

            // Validate active, inner_type in 1..255, pt_len <= TLS_MAX_PLAINTEXT, rec_cap >= pt_len + 22, seq != ~0
            t0 = mem32[tr_s + Tls13Traffic.active]
            if t0 ~= 0 then
                if type_s ~= 0 then
                    if type_s <=u 255 then
                        t0 = TLS_MAX_PLAINTEXT
                        if pt_len_s <=u t0 then
                            t0 = pt_len_s
                            t0 += 22
                            if cap_s >=u t0 then
                                t0 = mem64[tr_s + Tls13Traffic.seq]
                                t1 = t0
                                t1 = ~t1
                                if t1 ~= 0 then
                                    // Validate cipher suite
                                    a1 = mem32[tr_s + Tls13Traffic.cipher]
                                    t0 = TLS_AES_128_GCM_SHA256
                                    t1 = TLS_CHACHA20_POLY1305_SHA256
                                    if a1 == t0 then
                                        a2 = 1
                                    else
                                        if a1 == t1 then
                                            a2 = 1
                                        else
                                            a2 = 0
                                        end
                                    end

                                    if a2 ~= 0 then
                                        // 1. Build 5-byte TLS 1.3 record header at out_s[0..4]
                                        t0 = TLS_CT_APPDATA
                                        mem8[out_s + 0] = t0
                                        t0 = 0x03
                                        mem8[out_s + 1] = t0
                                        mem8[out_s + 2] = t0
                                        t0 = pt_len_s
                                        t0 += 17
                                        t1 = t0
                                        t1 >>= 8
                                        mem8[out_s + 3] = t1
                                        mem8[out_s + 4] = t0

                                        // 2. Copy pt -> out_s + 5 (if not already in-place) and append inner_type
                                        a0 = out_s
                                        a0 += 5
                                        if pt_s ~= a0 then
                                            t0 = 0
                                            while t0 <u pt_len_s do
                                                t1 = mem8[pt_s + t0]
                                                mem8[a0 + t0] = t1
                                                t0 += 1
                                            end
                                        end
                                        mem8[a0 + pt_len_s] = type_s

                                        // 3. Construct 12-byte per-record nonce
                                        a0 = tr_s
                                        a0 += Tls13Traffic.iv
                                        a1 = mem64[tr_s + Tls13Traffic.seq]
                                        addr_stack @a2, frame.nonce
                                        invoke tls13_build_nonce

                                        // 4. Populate AEAD params (AesGcmParams and AeadParams share identical 64B layout)
                                        t0 = tr_s
                                        t0 += Tls13Traffic.key
                                        mem64[stack + frame.ap + aes.AesGcmParams.key] = t0
                                        addr_stack @t0, frame.nonce
                                        mem64[stack + frame.ap + aes.AesGcmParams.nonce] = t0
                                        mem64[stack + frame.ap + aes.AesGcmParams.aad] = out_s
                                        t0 = 5
                                        mem64[stack + frame.ap + aes.AesGcmParams.aad_len] = t0
                                        t0 = out_s
                                        t0 += 5
                                        mem64[stack + frame.ap + aes.AesGcmParams.src] = t0
                                        mem64[stack + frame.ap + aes.AesGcmParams.dst] = t0
                                        t1 = pt_len_s
                                        t1 += 1
                                        mem64[stack + frame.ap + aes.AesGcmParams.len] = t1
                                        t0 += t1
                                        mem64[stack + frame.ap + aes.AesGcmParams.tag] = t0

                                        // 5. Seal with selected AEAD cipher
                                        addr_stack @a0, frame.ap
                                        a1 = mem32[tr_s + Tls13Traffic.cipher]
                                        t0 = TLS_AES_128_GCM_SHA256
                                        if a1 == t0 then
                                            invoke aes.aes128_gcm_seal
                                        else
                                            invoke cc.aead_seal
                                        end

                                        // Scrub nonce
                                        t0 = 0
                                        mem64[stack + frame.nonce + 0] = t0
                                        mem64[stack + frame.nonce + 8] = t0

                                        if rv0 ~= 0 then
                                            // Advance sequence number and record (pt_len + 22, 1)
                                            t0 = mem64[tr_s + Tls13Traffic.seq]
                                            t0 += 1
                                            mem64[tr_s + Tls13Traffic.seq] = t0
                                            t0 = pt_len_s
                                            t0 += 22
                                            mem64[stack + frame.out_len] = t0
                                            t0 = 1
                                            mem64[stack + frame.ok] = t0
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            rv0 = mem64[stack + frame.out_len]
            rv1 = mem64[stack + frame.ok]
        end
        ret
    end

// ---- RFC 8446 §5.2: tls13_record_open(tr, rec, rec_len, pt_out, pt_cap, inner_type_out) -> (pt_len, ok) ----
align 4
tls13_record_open:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let tr_s @ abi.s0, rec_s @ abi.s1, inner_len_s @ abi.s2
        let pt_s @ abi.s3, cap_s @ abi.s4, type_out_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(ap: aes.AesGcmParams, nonce: u8[16], out_len: u64, ok: u64), align 16
            tr_s = a0
            rec_s = a1
            inner_len_s = a2        // temporarily holds rec_len
            pt_s = a3
            cap_s = a4
            type_out_s = a5

            // Default failure return
            t0 = 0
            mem64[stack + frame.out_len] = t0
            mem64[stack + frame.ok] = t0

            // Validate active, seq != ~0, rec_len >= 22 (5 hdr + 1 inner_type + 16 tag)
            t0 = mem32[tr_s + Tls13Traffic.active]
            if t0 ~= 0 then
                t0 = mem64[tr_s + Tls13Traffic.seq]
                t1 = t0
                t1 = ~t1
                if t1 ~= 0 then
                    if inner_len_s >=u 22 then
                        // Validate 5-byte TLS 1.3 outer record header: 0x17 0x03 0x03 be16(rec_len - 5)
                        a0 = mem8[rec_s + 0]
                        a1 = mem8[rec_s + 1]
                        a2 = mem8[rec_s + 2]
                        if a0 == TLS_CT_APPDATA then
                            if a1 == 0x03 then
                                if a2 == 0x03 then
                                    a3 = mem8[rec_s + 3]
                                    a3 <<= 8
                                    t0 = mem8[rec_s + 4]
                                    a3 |= t0                // a3 = frag_len from header

                                    t0 = inner_len_s
                                    t0 -= 5                 // expected frag_len = rec_len - 5
                                    if a3 == t0 then
                                        t1 = TLS_MAX_CIPHERTEXT
                                        if a3 <=u t1 then
                                            // inner_len_s = frag_len - 16 (>= 1 since rec_len >= 22)
                                            inner_len_s = a3
                                            inner_len_s -= 16

                                            if cap_s >=u inner_len_s then
                                                // Validate cipher suite
                                                a1 = mem32[tr_s + Tls13Traffic.cipher]
                                                t0 = TLS_AES_128_GCM_SHA256
                                                t1 = TLS_CHACHA20_POLY1305_SHA256
                                                if a1 == t0 then
                                                    a2 = 1
                                                else
                                                    if a1 == t1 then
                                                        a2 = 1
                                                    else
                                                        a2 = 0
                                                    end
                                                end

                                                if a2 ~= 0 then
                                                    // 1. Construct 12-byte per-record nonce
                                                    a0 = tr_s
                                                    a0 += Tls13Traffic.iv
                                                    a1 = mem64[tr_s + Tls13Traffic.seq]
                                                    addr_stack @a2, frame.nonce
                                                    invoke tls13_build_nonce

                                                    // 2. Populate AEAD params
                                                    t0 = tr_s
                                                    t0 += Tls13Traffic.key
                                                    mem64[stack + frame.ap + aes.AesGcmParams.key] = t0
                                                    addr_stack @t0, frame.nonce
                                                    mem64[stack + frame.ap + aes.AesGcmParams.nonce] = t0
                                                    mem64[stack + frame.ap + aes.AesGcmParams.aad] = rec_s
                                                    t0 = 5
                                                    mem64[stack + frame.ap + aes.AesGcmParams.aad_len] = t0
                                                    t0 = rec_s
                                                    t0 += 5
                                                    mem64[stack + frame.ap + aes.AesGcmParams.src] = t0
                                                    mem64[stack + frame.ap + aes.AesGcmParams.dst] = pt_s
                                                    mem64[stack + frame.ap + aes.AesGcmParams.len] = inner_len_s
                                                    t0 += inner_len_s
                                                    mem64[stack + frame.ap + aes.AesGcmParams.tag] = t0

                                                    // 3. Open with selected AEAD cipher
                                                    addr_stack @a0, frame.ap
                                                    a1 = mem32[tr_s + Tls13Traffic.cipher]
                                                    t0 = TLS_AES_128_GCM_SHA256
                                                    if a1 == t0 then
                                                        invoke aes.aes128_gcm_open
                                                    else
                                                        invoke cc.aead_open
                                                    end

                                                    // Scrub nonce
                                                    t0 = 0
                                                    mem64[stack + frame.nonce + 0] = t0
                                                    mem64[stack + frame.nonce + 8] = t0

                                                    if rv0 ~= 0 then
                                                        // 4. Strip trailing 0x00 padding to find non-zero inner content type
                                                        a0 = inner_len_s
                                                        a1 = 1
                                                        while a1 ~= 0 do
                                                            if a0 == 0 then
                                                                a1 = 0
                                                            else
                                                                t0 = a0
                                                                t0 -= 1
                                                                t1 = mem8[pt_s + t0]
                                                                if t1 == 0 then
                                                                    a0 = t0
                                                                else
                                                                    a1 = 0
                                                                end
                                                            end
                                                        end

                                                        // Reject all-zero inner plaintext (RFC 8446 §5.4)
                                                        if a0 ~= 0 then
                                                            a0 -= 1
                                                            t0 = TLS_MAX_PLAINTEXT
                                                            if a0 <=u t0 then
                                                                t1 = mem8[pt_s + a0]
                                                                mem8[type_out_s] = t1
                                                                t0 = mem64[tr_s + Tls13Traffic.seq]
                                                                t0 += 1
                                                                mem64[tr_s + Tls13Traffic.seq] = t0
                                                                mem64[stack + frame.out_len] = a0
                                                                t0 = 1
                                                                mem64[stack + frame.ok] = t0
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            rv0 = mem64[stack + frame.out_len]
            rv1 = mem64[stack + frame.ok]
        end
        ret
    end

end
