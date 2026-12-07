// std/crypto/x509.asm — Layer 1: Freestanding Dual-Arch RFC 5280 X.509 v3 Parser,
//                       Signature Verifier, Strict RFC 6125 Hostname/SAN Validator & Chain Verifier
// Dependencies: Layer 1 only (asn1, sha256, sha512, p256, p384, ed25519, rsa_verify).
// Zero OS dependencies, zero syscalls/svc, zero libc, zero heap, zero hidden mutable globals.
// Emits 0 bytes on import. 100% pure portable `do ... end` (`aapcs64`, `sysv_x64`).
// Regions: rodata, text

import "std/parse/asn1.asm" as asn1
import "std/crypto/sha256.asm" as sha256
import "std/crypto/sha512.asm" as sha512
import "std/crypto/p256.asm" as p256
import "std/crypto/p384.asm" as p384
import "std/crypto/ed25519.asm" as ed25519
import "std/crypto/rsa_verify.asm" as rsa

if_arch x86
    bits 64
end

// ============================================================================
// Constants & Structs (C layout)
// ============================================================================

X509_KEY_UNKNOWN = 0
X509_KEY_RSA     = 1
X509_KEY_P256    = 2
X509_KEY_ED25519 = 3
X509_KEY_P384    = 4

X509_SIG_UNKNOWN           = 0
X509_SIG_RSA_PKCS1_SHA256  = 1
X509_SIG_RSA_PSS_SHA256    = 2
X509_SIG_ECDSA_P256_SHA256 = 3
X509_SIG_ED25519           = 4
X509_SIG_RSA_PKCS1_SHA384  = 5
X509_SIG_RSA_PKCS1_SHA512  = 6
X509_SIG_RSA_PSS_SHA384    = 7
X509_SIG_ECDSA_SHA384      = 8

X509_VERIFY_SKIP_HOSTNAME  = 1

X509_MAX_CHAIN_DEPTH       = 8

struct X509Cert, layout=c
    tbs_ptr:     u64            // +0
    tbs_len:     u64            // +8
    issuer_ptr:  u64            // +16
    issuer_len:  u64            // +24
    subject_ptr: u64            // +32
    subject_len: u64            // +40
    not_before:  i64            // +48
    not_after:   i64            // +56
    key_type:    u32            // +64
    sig_alg:     u32            // +68
    pub_ptr:     u64            // +72
    pub_len:     u64            // +80
    rsa_exp:     u64            // +88
    sig_ptr:     u64            // +96
    sig_len:     u64            // +104
    san_ptr:     u64            // +112
    san_len:     u64            // +120
    cn_ptr:      u64            // +128
    cn_len:      u64            // +136
    is_ca:       u8             // +144
    has_pathlen: u8             // +145
    pathlen:     u8             // +146
    version:     u8             // +147
    _pad:        u32            // +148
end
assert X509Cert.SIZE == 152
assert X509Cert.tbs_ptr == 0
assert X509Cert.tbs_len == 8
assert X509Cert.issuer_ptr == 16
assert X509Cert.issuer_len == 24
assert X509Cert.subject_ptr == 32
assert X509Cert.subject_len == 40
assert X509Cert.not_before == 48
assert X509Cert.not_after == 56
assert X509Cert.key_type == 64
assert X509Cert.sig_alg == 68
assert X509Cert.pub_ptr == 72
assert X509Cert.pub_len == 80
assert X509Cert.rsa_exp == 88
assert X509Cert.sig_ptr == 96
assert X509Cert.sig_len == 104
assert X509Cert.san_ptr == 112
assert X509Cert.san_len == 120
assert X509Cert.cn_ptr == 128
assert X509Cert.cn_len == 136
assert X509Cert.is_ca == 144
assert X509Cert.has_pathlen == 145
assert X509Cert.pathlen == 146
assert X509Cert.version == 147
assert X509Cert._pad == 148

struct X509VerifyReq, layout=c
    chain_ders:  u64            // +0   *const u64 (array of DER pointers)
    chain_lens:  u64            // +8   *const u64 (array of DER lengths)
    chain_count: u64            // +16  usize
    root_ders:   u64            // +24  *const u64 (array of trusted root DER pointers)
    root_lens:   u64            // +32  *const u64 (array of trusted root DER lengths)
    root_count:  u64            // +40  usize
    now_unix:    i64            // +48  i64 (Unix epoch seconds)
    host:        u64            // +56  *const u8 (required hostname unless X509_VERIFY_SKIP_HOSTNAME set)
    host_len:    u64            // +64  usize
    flags:       u64            // +72  u64 (0 = fail-closed hostname check; bit 0 = X509_VERIFY_SKIP_HOSTNAME)
end
assert X509VerifyReq.SIZE == 80
assert X509VerifyReq.chain_ders == 0
assert X509VerifyReq.chain_lens == 8
assert X509VerifyReq.chain_count == 16
assert X509VerifyReq.root_ders == 24
assert X509VerifyReq.root_lens == 32
assert X509VerifyReq.root_count == 40
assert X509VerifyReq.now_unix == 48
assert X509VerifyReq.host == 56
assert X509VerifyReq.host_len == 64
assert X509VerifyReq.flags == 72

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// ---- Public X.509 v3 API ----

// hydro: function x509_parse(der: *const u8, der_len: usize, out: *X509Cert): bool
contract x509_parse
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 576
    stack_net 0
end

// hydro: function x509_verify_sig(child: *const X509Cert, issuer: *const X509Cert): bool
contract x509_verify_sig
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 4736
    stack_net 0
end

// hydro: function x509_verify_hostname(cert: *const X509Cert, host: *const u8, host_len: usize): bool
contract x509_verify_hostname
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 192
    stack_net 0
end

// hydro: function x509_verify_chain(req: *const X509VerifyReq): bool
contract x509_verify_chain
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 5632
    stack_net 0
end

// ---- Internal Helpers ----

contract x509_memeq
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract x509_case_eq
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract x509_dns_match
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 64
    stack_net 0
end

contract x509_parse_pss_params
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 256
    stack_net 0
end

contract x509_parse_sig_alg
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 384
    stack_net 0
end

contract x509_decode_ecdsa_der
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 256
    stack_net 0
end

contract x509_extract_cn
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 256
    stack_net 0
end

contract x509_parse_spki
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 256
    stack_net 0
end

contract x509_parse_extensions
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 320
    stack_net 0
end

contract x509_check_roots
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 5120
    stack_net 0
end

// ============================================================================
// Read-Only DER OID Constants (region rodata)
// ============================================================================
region rodata, align=8

// 1.2.840.113549.1.1.1 (rsaEncryption) — 9 bytes
x509_oid_rsa:
    byte 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01
assert $ - x509_oid_rsa == 9

// 1.2.840.113549.1.1.11 (sha256WithRSAEncryption) — 9 bytes
x509_oid_rsa_pkcs1_sha256:
    byte 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x0b
assert $ - x509_oid_rsa_pkcs1_sha256 == 9

// 1.2.840.113549.1.1.12 (sha384WithRSAEncryption) — 9 bytes
x509_oid_rsa_pkcs1_sha384:
    byte 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x0c
assert $ - x509_oid_rsa_pkcs1_sha384 == 9

// 1.2.840.113549.1.1.13 (sha512WithRSAEncryption) — 9 bytes
x509_oid_rsa_pkcs1_sha512:
    byte 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x0d
assert $ - x509_oid_rsa_pkcs1_sha512 == 9

// 1.2.840.113549.1.1.10 (rsassaPss) — 9 bytes
x509_oid_rsa_pss:
    byte 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x0a
assert $ - x509_oid_rsa_pss == 9

// 2.16.840.1.101.3.4.2.1 (id-sha256) — 9 bytes
x509_oid_sha256:
    byte 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x01
assert $ - x509_oid_sha256 == 9

// 2.16.840.1.101.3.4.2.2 (id-sha384) — 9 bytes
x509_oid_sha384:
    byte 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x02
assert $ - x509_oid_sha384 == 9

// 1.2.840.113549.1.1.8 (id-mgf1) — 9 bytes
x509_oid_mgf1:
    byte 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x08
assert $ - x509_oid_mgf1 == 9

// 1.2.840.10045.2.1 (ecPublicKey) — 7 bytes
x509_oid_ec_pubkey:
    byte 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01
assert $ - x509_oid_ec_pubkey == 7

// 1.2.840.10045.3.1.7 (prime256v1 / secp256r1 / P-256) — 8 bytes
x509_oid_p256:
    byte 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07
assert $ - x509_oid_p256 == 8

// 1.3.132.0.34 (secp384r1 / P-384) — 5 bytes
x509_oid_p384:
    byte 0x2b, 0x81, 0x04, 0x00, 0x22
assert $ - x509_oid_p384 == 5

// 1.2.840.10045.4.3.2 (ecdsa-with-SHA256) — 8 bytes
x509_oid_ecdsa_sha256:
    byte 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x04, 0x03, 0x02
assert $ - x509_oid_ecdsa_sha256 == 8

// 1.2.840.10045.4.3.3 (ecdsa-with-SHA384) — 8 bytes
x509_oid_ecdsa_sha384:
    byte 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x04, 0x03, 0x03
assert $ - x509_oid_ecdsa_sha384 == 8

// 1.3.101.112 (id-Ed25519) — 3 bytes
x509_oid_ed25519:
    byte 0x2b, 0x65, 0x70
assert $ - x509_oid_ed25519 == 3

// 2.5.4.3 (commonName) — 3 bytes
x509_oid_cn:
    byte 0x55, 0x04, 0x03
assert $ - x509_oid_cn == 3

// 2.5.29.17 (subjectAltName) — 3 bytes
x509_oid_san:
    byte 0x55, 0x1d, 0x11
assert $ - x509_oid_san == 3

// 2.5.29.19 (basicConstraints) — 3 bytes
x509_oid_bc:
    byte 0x55, 0x1d, 0x13
assert $ - x509_oid_bc == 3

end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// ---- x509_memeq(a, b, len) -> bool ----
align 16
x509_memeq:
    do
        let pa @ abi.arg0, pb @ abi.arg1, n @ abi.arg2
        let idx @ abi.arg3, ba @ abi.t0, bb @ abi.t1
        let rv0 @ abi.ret0

        idx = 0
        while idx <u n do
            ba = mem8[pa + idx]
            bb = mem8[pb + idx]
            if ba ~= bb then
                rv0 = 0
                ret
            end
            idx += 1
        end
        rv0 = 1
        ret
    end

// ---- x509_case_eq(a, b, len) -> bool ----
// ASCII case-insensitive equality for DNS labels.
align 16
x509_case_eq:
    do
        let pa @ abi.arg0, pb @ abi.arg1, n @ abi.arg2
        let idx @ abi.arg3, ba @ abi.t0, bb @ abi.t1
        let rv0 @ abi.ret0

        idx = 0
        while idx <u n do
            ba = mem8[pa + idx]
            if ba >=u 'A' then
                if ba <=u 'Z' then
                    ba |= 0x20
                end
            end
            bb = mem8[pb + idx]
            if bb >=u 'A' then
                if bb <=u 'Z' then
                    bb |= 0x20
                end
            end
            if ba ~= bb then
                rv0 = 0
                ret
            end
            idx += 1
        end
        rv0 = 1
        ret
    end

// ---- x509_dns_match(pat, pat_len, host, host_len) -> bool ----
// Strict RFC 6125 DNS matching: exact case-insensitive OR single leftmost `*.domain.tld`.
align 16
x509_dns_match:
    do
        let pat_in @ abi.arg0, plen_in @ abi.arg1, host_in @ abi.arg2, hlen_in @ abi.arg3
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv0 @ abi.ret0
        let u0 @ abi.t0, u1 @ abi.t1
        let pat @ abi.s0, plen @ abi.s1, host @ abi.s2, hlen @ abi.s3, stars @ abi.s4, idx @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            pat = pat_in
            plen = plen_in
            host = host_in
            hlen = hlen_in
            rv0 = 0

            if plen ~= 0 then
                if hlen ~= 0 then
                    // Count '*' in pattern
                    stars = 0
                    idx = 0
                    while idx <u plen do
                        u0 = mem8[pat + idx]
                        if u0 == '*' then
                            stars += 1
                        end
                        idx += 1
                    end

                    if stars == 0 then
                        if plen == hlen then
                            a0 = pat
                            a1 = host
                            a2 = plen
                            invoke x509_case_eq
                        end
                    else
                        if stars == 1 then
                            // Must start with "*." and have at least 1 more '.' in suffix
                            if plen >=u 4 then
                                u0 = mem8[pat]
                                u1 = mem8[pat + 1]
                                if u0 == '*' then
                                    if u1 == '.' then
                                        // Check at least one '.' in pat[2..plen) (rejects "*.com")
                                        idx = 2
                                        u1 = 0
                                        while idx <u plen do
                                            u0 = mem8[pat + idx]
                                            if u0 == '.' then
                                                u1 = 1
                                                break
                                            end
                                            idx += 1
                                        end
                                        if u1 ~= 0 then
                                            // Find first '.' in host (leftmost label must be non-empty)
                                            idx = 0
                                            while idx <u hlen do
                                                u0 = mem8[host + idx]
                                                if u0 == '.' then
                                                    break
                                                end
                                                idx += 1
                                            end
                                            // idx > 0 and idx < hlen => host[idx..hlen) must match pat[1..plen)
                                            if idx >u 0 then
                                                if idx <u hlen then
                                                    u0 = hlen
                                                    u0 -= idx
                                                    u1 = plen
                                                    u1 -= 1
                                                    if u0 == u1 then
                                                        a0 = pat
                                                        a0 += 1
                                                        a1 = host
                                                        a1 += idx
                                                        a2 = u1
                                                        invoke x509_case_eq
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
        ret
    end

// ---- x509_parse_pss_params(buf, len) -> X509_SIG_* ----
// Parses RSASSA-PSS-params SEQUENCE:
//   SHA-256 + MGF1-SHA256 + saltLength=32 (+ optional trailer=1) -> X509_SIG_RSA_PSS_SHA256
//   SHA-384 + MGF1-SHA384 + saltLength=48 (+ optional trailer=1) -> X509_SIG_RSA_PSS_SHA384
//   Anything mismatched or unsupported -> X509_SIG_UNKNOWN (0).
align 16
x509_parse_pss_params:
    do
        let buf_in @ abi.arg0, len_in @ abi.arg1
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let u0 @ abi.t0, u1 @ abi.t1
        let cur @ abi.s0, rem @ abi.s1, ok @ abi.s2, h_kind @ abi.s3, m_kind @ abi.s4, salt_v @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(el: asn1.Asn1Elem, sub: asn1.Asn1Elem, sub2: asn1.Asn1Elem), align 16
            ok = 1
            h_kind = 0
            m_kind = 0
            salt_v = 0
            rem = len_in

            // Outer SEQUENCE of RSASSA-PSS-params
            a0 := buf_in
            a1 := len_in
            a2 = asn1.ASN1_SEQ
            addr_stack @a3, frame.el
            invoke asn1.asn1_expect_tag
            if rv0 == 0 then
                ok = 0
            else
                u0 = mem64[stack + frame.el + asn1.Asn1Elem.total_len]
                if u0 ~= rem then
                    ok = 0
                end
            end

            if ok ~= 0 then
                cur = mem64[stack + frame.el + asn1.Asn1Elem.val_ptr]
                rem = mem64[stack + frame.el + asn1.Asn1Elem.val_len]

                while rem >u 0 do
                    a0 = cur
                    a1 = rem
                    addr_stack @a2, frame.el
                    invoke asn1.asn1_next
                    if rv0 == 0 then
                        ok = 0
                        break
                    end

                    u0 = mem8[stack + frame.el + asn1.Asn1Elem.tag]
                    if u0 == 0xA0 then
                        // [0] hashAlgorithm: SEQUENCE { id-sha256 | id-sha384, optional NULL }
                        if h_kind ~= 0 then
                            ok = 0
                            break
                        end
                        a0 = mem64[stack + frame.el + asn1.Asn1Elem.val_ptr]
                        a1 = mem64[stack + frame.el + asn1.Asn1Elem.val_len]
                        a2 = asn1.ASN1_SEQ
                        addr_stack @a3, frame.sub
                        invoke asn1.asn1_expect_tag
                        if rv0 == 0 then
                            ok = 0
                            break
                        end
                        u0 = mem64[stack + frame.sub + asn1.Asn1Elem.total_len]
                        u1 = mem64[stack + frame.el + asn1.Asn1Elem.val_len]
                        if u0 ~= u1 then
                            ok = 0
                            break
                        end
                        a0 = mem64[stack + frame.sub + asn1.Asn1Elem.val_ptr]
                        a1 = mem64[stack + frame.sub + asn1.Asn1Elem.val_len]
                        a2 = asn1.ASN1_OID
                        addr_stack @a3, frame.sub2
                        invoke asn1.asn1_expect_tag
                        if rv0 == 0 then
                            ok = 0
                            break
                        end
                        addr_stack @a0, frame.sub2
                        addr.near @a1, x509_oid_sha256
                        a2 = 9
                        invoke asn1.asn1_oid_eq
                        if rv0 ~= 0 then
                            h_kind = 1
                        else
                            addr_stack @a0, frame.sub2
                            addr.near @a1, x509_oid_sha384
                            a2 = 9
                            invoke asn1.asn1_oid_eq
                            if rv0 ~= 0 then
                                h_kind = 2
                            else
                                ok = 0
                                break
                            end
                        end
                        // Optional NULL after OID (must consume remainder exactly)
                        u0 = mem64[stack + frame.sub + asn1.Asn1Elem.val_len]
                        u1 = mem64[stack + frame.sub2 + asn1.Asn1Elem.total_len]
                        if u0 >u u1 then
                            a0 = mem64[stack + frame.sub + asn1.Asn1Elem.val_ptr]
                            a0 += u1
                            a1 = u0
                            a1 -= u1
                            a2 = asn1.ASN1_NULL
                            addr_stack @a3, frame.sub2
                            invoke asn1.asn1_expect_tag
                            if rv0 == 0 then
                                ok = 0
                                break
                            end
                            u0 = mem64[stack + frame.sub + asn1.Asn1Elem.val_len]
                            u1 = mem64[stack + frame.sub2 + asn1.Asn1Elem.val_len]
                            if u1 ~= 0 then
                                ok = 0
                                break
                            end
                            u1 = mem64[stack + frame.sub2 + asn1.Asn1Elem.total_len]
                            // Verify NULL ended right at end of sub SEQUENCE
                            a0 = mem64[stack + frame.sub2 + asn1.Asn1Elem.val_ptr]
                            u1 = mem64[stack + frame.sub + asn1.Asn1Elem.val_ptr]
                            a0 -= u1
                            if a0 ~= u0 then
                                ok = 0
                                break
                            end
                        end
                    else
                        if u0 == 0xA1 then
                            // [1] maskGenAlgorithm: SEQUENCE { id-mgf1, SEQUENCE { id-sha256 | id-sha384, optional NULL } }
                            if m_kind ~= 0 then
                                ok = 0
                                break
                            end
                            a0 = mem64[stack + frame.el + asn1.Asn1Elem.val_ptr]
                            a1 = mem64[stack + frame.el + asn1.Asn1Elem.val_len]
                            a2 = asn1.ASN1_SEQ
                            addr_stack @a3, frame.sub
                            invoke asn1.asn1_expect_tag
                            if rv0 == 0 then
                                ok = 0
                                break
                            end
                            u0 = mem64[stack + frame.sub + asn1.Asn1Elem.total_len]
                            u1 = mem64[stack + frame.el + asn1.Asn1Elem.val_len]
                            if u0 ~= u1 then
                                ok = 0
                                break
                            end
                            // First element inside MGF1 AlgorithmIdentifier: id-mgf1 OID
                            a0 = mem64[stack + frame.sub + asn1.Asn1Elem.val_ptr]
                            a1 = mem64[stack + frame.sub + asn1.Asn1Elem.val_len]
                            a2 = asn1.ASN1_OID
                            addr_stack @a3, frame.sub2
                            invoke asn1.asn1_expect_tag
                            if rv0 == 0 then
                                ok = 0
                                break
                            end
                            addr_stack @a0, frame.sub2
                            addr.near @a1, x509_oid_mgf1
                            a2 = 9
                            invoke asn1.asn1_oid_eq
                            if rv0 == 0 then
                                ok = 0
                                break
                            end
                            // Second element: hash AlgorithmIdentifier SEQUENCE (must consume remainder)
                            u0 = mem64[stack + frame.sub + asn1.Asn1Elem.val_len]
                            u1 = mem64[stack + frame.sub2 + asn1.Asn1Elem.total_len]
                            if u0 <=u u1 then
                                ok = 0
                                break
                            end
                            a0 = mem64[stack + frame.sub + asn1.Asn1Elem.val_ptr]
                            a0 += u1
                            a1 = u0
                            a1 -= u1
                            a2 = asn1.ASN1_SEQ
                            addr_stack @a3, frame.sub
                            invoke asn1.asn1_expect_tag
                            if rv0 == 0 then
                                ok = 0
                                break
                            end
                            u0 = mem64[stack + frame.sub + asn1.Asn1Elem.val_ptr]
                            u1 = mem64[stack + frame.sub + asn1.Asn1Elem.val_len]
                            u0 += u1
                            a0 = mem64[stack + frame.el + asn1.Asn1Elem.val_ptr]
                            u1 = mem64[stack + frame.el + asn1.Asn1Elem.val_len]
                            a0 += u1
                            if u0 ~= a0 then
                                ok = 0
                                break
                            end
                            // Inside hash AlgorithmIdentifier: id-sha256 or id-sha384 OID
                            a0 = mem64[stack + frame.sub + asn1.Asn1Elem.val_ptr]
                            a1 = mem64[stack + frame.sub + asn1.Asn1Elem.val_len]
                            a2 = asn1.ASN1_OID
                            addr_stack @a3, frame.sub2
                            invoke asn1.asn1_expect_tag
                            if rv0 == 0 then
                                ok = 0
                                break
                            end
                            addr_stack @a0, frame.sub2
                            addr.near @a1, x509_oid_sha256
                            a2 = 9
                            invoke asn1.asn1_oid_eq
                            if rv0 ~= 0 then
                                m_kind = 1
                            else
                                addr_stack @a0, frame.sub2
                                addr.near @a1, x509_oid_sha384
                                a2 = 9
                                invoke asn1.asn1_oid_eq
                                if rv0 ~= 0 then
                                    m_kind = 2
                                else
                                    ok = 0
                                    break
                                end
                            end
                            // Optional NULL after hash OID inside MGF1
                            u0 = mem64[stack + frame.sub + asn1.Asn1Elem.val_len]
                            u1 = mem64[stack + frame.sub2 + asn1.Asn1Elem.total_len]
                            if u0 >u u1 then
                                a0 = mem64[stack + frame.sub + asn1.Asn1Elem.val_ptr]
                                a0 += u1
                                a1 = u0
                                a1 -= u1
                                a2 = asn1.ASN1_NULL
                                addr_stack @a3, frame.sub2
                                invoke asn1.asn1_expect_tag
                                if rv0 == 0 then
                                    ok = 0
                                    break
                                end
                                u1 = mem64[stack + frame.sub2 + asn1.Asn1Elem.val_len]
                                if u1 ~= 0 then
                                    ok = 0
                                    break
                                end
                                u0 = mem64[stack + frame.sub + asn1.Asn1Elem.val_len]
                                a0 = mem64[stack + frame.sub2 + asn1.Asn1Elem.val_ptr]
                                u1 = mem64[stack + frame.sub + asn1.Asn1Elem.val_ptr]
                                a0 -= u1
                                if a0 ~= u0 then
                                    ok = 0
                                    break
                                end
                            end
                        else
                            if u0 == 0xA2 then
                                // [2] saltLength: INTEGER (32 for SHA-256, 48 for SHA-384)
                                if salt_v ~= 0 then
                                    ok = 0
                                    break
                                end
                                a0 = mem64[stack + frame.el + asn1.Asn1Elem.val_ptr]
                                a1 = mem64[stack + frame.el + asn1.Asn1Elem.val_len]
                                a2 = asn1.ASN1_INT
                                addr_stack @a3, frame.sub
                                invoke asn1.asn1_expect_tag
                                if rv0 == 0 then
                                    ok = 0
                                    break
                                end
                                u0 = mem64[stack + frame.sub + asn1.Asn1Elem.total_len]
                                u1 = mem64[stack + frame.el + asn1.Asn1Elem.val_len]
                                if u0 ~= u1 then
                                    ok = 0
                                    break
                                end
                                addr_stack @a0, frame.sub
                                invoke asn1.asn1_read_u64
                                if rv1 == 0 then
                                    ok = 0
                                    break
                                end
                                if rv0 == 0 then
                                    ok = 0
                                    break
                                end
                                salt_v = rv0
                            else
                                if u0 == 0xA3 then
                                    // [3] trailerField: INTEGER == 1
                                    a0 = mem64[stack + frame.el + asn1.Asn1Elem.val_ptr]
                                    a1 = mem64[stack + frame.el + asn1.Asn1Elem.val_len]
                                    a2 = asn1.ASN1_INT
                                    addr_stack @a3, frame.sub
                                    invoke asn1.asn1_expect_tag
                                    if rv0 == 0 then
                                        ok = 0
                                        break
                                    end
                                    u0 = mem64[stack + frame.sub + asn1.Asn1Elem.total_len]
                                    u1 = mem64[stack + frame.el + asn1.Asn1Elem.val_len]
                                    if u0 ~= u1 then
                                        ok = 0
                                        break
                                    end
                                    addr_stack @a0, frame.sub
                                    invoke asn1.asn1_read_u64
                                    if rv1 == 0 then
                                        ok = 0
                                        break
                                    end
                                    if rv0 ~= 1 then
                                        ok = 0
                                        break
                                    end
                                else
                                    ok = 0
                                    break
                                end
                            end
                        end
                    end

                    u0 = mem64[stack + frame.el + asn1.Asn1Elem.total_len]
                    cur += u0
                    rem -= u0
                end
            end

            rv0 = X509_SIG_UNKNOWN
            if ok ~= 0 then
                if h_kind == 1 then
                    if m_kind == 1 then
                        if salt_v == 32 then
                            rv0 = X509_SIG_RSA_PSS_SHA256
                        end
                    end
                else
                    if h_kind == 2 then
                        if m_kind == 2 then
                            if salt_v == 48 then
                                rv0 = X509_SIG_RSA_PSS_SHA384
                            end
                        end
                    end
                end
            end
        end
        ret
    end

// ---- x509_parse_sig_alg(alg_val_ptr, alg_val_len) -> X509_SIG_* ----
// Parses interior of AlgorithmIdentifier SEQUENCE -> X509_SIG_* constant.
align 16
x509_parse_sig_alg:
    do
        let ptr_in @ abi.arg0, len_in @ abi.arg1
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv0 @ abi.ret0
        let u0 @ abi.t0, u1 @ abi.t1
        let cur @ abi.s0, rem @ abi.s1, res @ abi.s2, rsa_cand @ abi.s3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(oid_el: asn1.Asn1Elem, par_el: asn1.Asn1Elem), align 16
            cur = ptr_in
            rem = len_in
            res = X509_SIG_UNKNOWN
            rsa_cand = X509_SIG_UNKNOWN

            a0 = cur
            a1 = rem
            a2 = asn1.ASN1_OID
            addr_stack @a3, frame.oid_el
            invoke asn1.asn1_expect_tag
            if rv0 ~= 0 then
                u0 = mem64[stack + frame.oid_el + asn1.Asn1Elem.total_len]
                cur += u0
                rem -= u0

                // 1. ecdsa-with-SHA256 (1.2.840.10045.4.3.2): parameters must be absent
                addr_stack @a0, frame.oid_el
                addr.near @a1, x509_oid_ecdsa_sha256
                a2 = 8
                invoke asn1.asn1_oid_eq
                if rv0 ~= 0 then
                    if rem == 0 then
                        res = X509_SIG_ECDSA_P256_SHA256
                    end
                else
                    // 2. ecdsa-with-SHA384 (1.2.840.10045.4.3.3): parameters must be absent
                    addr_stack @a0, frame.oid_el
                    addr.near @a1, x509_oid_ecdsa_sha384
                    a2 = 8
                    invoke asn1.asn1_oid_eq
                    if rv0 ~= 0 then
                        if rem == 0 then
                            res = X509_SIG_ECDSA_SHA384
                        end
                    else
                        // 3. id-Ed25519 (1.3.101.112): parameters must be absent
                        addr_stack @a0, frame.oid_el
                        addr.near @a1, x509_oid_ed25519
                        a2 = 3
                        invoke asn1.asn1_oid_eq
                        if rv0 ~= 0 then
                            if rem == 0 then
                                res = X509_SIG_ED25519
                            end
                        else
                            // 4. sha256WithRSAEncryption (1.2.840.113549.1.1.11): NULL or absent
                            addr_stack @a0, frame.oid_el
                            addr.near @a1, x509_oid_rsa_pkcs1_sha256
                            a2 = 9
                            invoke asn1.asn1_oid_eq
                            if rv0 ~= 0 then
                                rsa_cand = X509_SIG_RSA_PKCS1_SHA256
                            else
                                // 5. sha384WithRSAEncryption (1.2.840.113549.1.1.12): NULL or absent
                                addr_stack @a0, frame.oid_el
                                addr.near @a1, x509_oid_rsa_pkcs1_sha384
                                a2 = 9
                                invoke asn1.asn1_oid_eq
                                if rv0 ~= 0 then
                                    rsa_cand = X509_SIG_RSA_PKCS1_SHA384
                                else
                                    // 6. sha512WithRSAEncryption (1.2.840.113549.1.1.13): NULL or absent
                                    addr_stack @a0, frame.oid_el
                                    addr.near @a1, x509_oid_rsa_pkcs1_sha512
                                    a2 = 9
                                    invoke asn1.asn1_oid_eq
                                    if rv0 ~= 0 then
                                        rsa_cand = X509_SIG_RSA_PKCS1_SHA512
                                    else
                                        // 7. rsassaPss (1.2.840.113549.1.1.10): SHA-256 or SHA-384 PSS params
                                        addr_stack @a0, frame.oid_el
                                        addr.near @a1, x509_oid_rsa_pss
                                        a2 = 9
                                        invoke asn1.asn1_oid_eq
                                        if rv0 ~= 0 then
                                            a0 = cur
                                            a1 = rem
                                            invoke x509_parse_pss_params
                                            res = rv0
                                        end
                                    end
                                end
                            end

                            // Validate absent or exact DER NULL for RSA PKCS#1 v1.5 candidates
                            if rsa_cand ~= X509_SIG_UNKNOWN then
                                if rem == 0 then
                                    res = rsa_cand
                                else
                                    a0 = cur
                                    a1 = rem
                                    a2 = asn1.ASN1_NULL
                                    addr_stack @a3, frame.par_el
                                    invoke asn1.asn1_expect_tag
                                    if rv0 ~= 0 then
                                        u0 = mem64[stack + frame.par_el + asn1.Asn1Elem.total_len]
                                        u1 = mem64[stack + frame.par_el + asn1.Asn1Elem.val_len]
                                        if u0 == rem then
                                            if u1 == 0 then
                                                res = rsa_cand
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            rv0 = res
        end
        ret
    end

// ---- x509_extract_cn(name_val_ptr, name_val_len, cert_out) -> bool ----
// Walks Name ::= SEQUENCE OF SET OF SEQUENCE { OID, value } and records CN (2.5.4.3).
align 16
x509_extract_cn:
    do
        let ptr_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv0 @ abi.ret0
        let u0 @ abi.t0, u1 @ abi.t1
        let cur @ abi.s0, rem @ abi.s1, scur @ abi.s2, srem @ abi.s3, out_p @ abi.s4, ok @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(rdn: asn1.Asn1Elem, atv: asn1.Asn1Elem, oid_el: asn1.Asn1Elem, val_el: asn1.Asn1Elem), align 16
            cur = ptr_in
            rem = len_in
            out_p = out_in
            ok = 1

            while rem >u 0 do
                // Each RDN is a SET (0x31)
                a0 = cur
                a1 = rem
                a2 = asn1.ASN1_SET
                addr_stack @a3, frame.rdn
                invoke asn1.asn1_expect_tag
                if rv0 == 0 then
                    ok = 0
                    break
                end

                scur = mem64[stack + frame.rdn + asn1.Asn1Elem.val_ptr]
                srem = mem64[stack + frame.rdn + asn1.Asn1Elem.val_len]
                while srem >u 0 do
                    // Each ATV is a SEQUENCE { OID, value }
                    a0 = scur
                    a1 = srem
                    a2 = asn1.ASN1_SEQ
                    addr_stack @a3, frame.atv
                    invoke asn1.asn1_expect_tag
                    if rv0 == 0 then
                        ok = 0
                        break
                    end

                    // Parse OID
                    a0 = mem64[stack + frame.atv + asn1.Asn1Elem.val_ptr]
                    a1 = mem64[stack + frame.atv + asn1.Asn1Elem.val_len]
                    a2 = asn1.ASN1_OID
                    addr_stack @a3, frame.oid_el
                    invoke asn1.asn1_expect_tag
                    if rv0 == 0 then
                        ok = 0
                        break
                    end

                    // Parse value
                    u0 = mem64[stack + frame.atv + asn1.Asn1Elem.val_len]
                    u1 = mem64[stack + frame.oid_el + asn1.Asn1Elem.total_len]
                    if u0 <=u u1 then
                        ok = 0
                        break
                    end
                    a0 = mem64[stack + frame.atv + asn1.Asn1Elem.val_ptr]
                    a0 += u1
                    a1 = u0
                    a1 -= u1
                    addr_stack @a2, frame.val_el
                    invoke asn1.asn1_next
                    if rv0 == 0 then
                        ok = 0
                        break
                    end

                    // Check exact consumption of ATV
                    u0 = mem64[stack + frame.oid_el + asn1.Asn1Elem.total_len]
                    u1 = mem64[stack + frame.val_el + asn1.Asn1Elem.total_len]
                    u0 += u1
                    u1 = mem64[stack + frame.atv + asn1.Asn1Elem.val_len]
                    if u0 ~= u1 then
                        ok = 0
                        break
                    end

                    // Check if OID == CN (2.5.4.3)
                    addr_stack @a0, frame.oid_el
                    addr.near @a1, x509_oid_cn
                    a2 = 3
                    invoke asn1.asn1_oid_eq
                    if rv0 ~= 0 then
                        u0 = mem64[stack + frame.val_el + asn1.Asn1Elem.val_ptr]
                        u1 = mem64[stack + frame.val_el + asn1.Asn1Elem.val_len]
                        mem64[out_p + X509Cert.cn_ptr] = u0
                        mem64[out_p + X509Cert.cn_len] = u1
                    end

                    u0 = mem64[stack + frame.atv + asn1.Asn1Elem.total_len]
                    scur += u0
                    srem -= u0
                end

                if ok == 0 then
                    break
                end
                u0 = mem64[stack + frame.rdn + asn1.Asn1Elem.total_len]
                cur += u0
                rem -= u0
            end

            rv0 = ok
        end
        ret
    end

// ---- x509_parse_spki(spki_val_ptr, spki_val_len, cert_out) -> bool ----
// Parses SubjectPublicKeyInfo { AlgorithmIdentifier, BIT STRING } for RSA, P-256, Ed25519.
align 16
x509_parse_spki:
    do
        let ptr_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let u0 @ abi.t0, u1 @ abi.t1
        let cur @ abi.s0, rem @ abi.s1, pk_p @ abi.s2, pk_n @ abi.s3, out_p @ abi.s4, ok @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(alg_el: asn1.Asn1Elem, bit_el: asn1.Asn1Elem, oid_el: asn1.Asn1Elem, sub_el: asn1.Asn1Elem), align 16
            cur = ptr_in
            rem = len_in
            out_p = out_in
            ok = 0

            // 1. AlgorithmIdentifier SEQUENCE
            a0 = cur
            a1 = rem
            a2 = asn1.ASN1_SEQ
            addr_stack @a3, frame.alg_el
            invoke asn1.asn1_expect_tag
            if rv0 ~= 0 then
                u0 = mem64[stack + frame.alg_el + asn1.Asn1Elem.total_len]
                cur += u0
                rem -= u0

                // 2. subjectPublicKey BIT STRING
                a0 = cur
                a1 = rem
                a2 = asn1.ASN1_BIT_STR
                addr_stack @a3, frame.bit_el
                invoke asn1.asn1_expect_tag
                if rv0 ~= 0 then
                    u0 = mem64[stack + frame.bit_el + asn1.Asn1Elem.total_len]
                    if u0 == rem then
                        // Verify BIT STRING has 0 unused bits
                        pk_p = mem64[stack + frame.bit_el + asn1.Asn1Elem.val_ptr]
                        pk_n = mem64[stack + frame.bit_el + asn1.Asn1Elem.val_len]
                        if pk_n >=u 1 then
                            u0 = mem8[pk_p]
                            if u0 == 0 then
                                pk_p += 1
                                pk_n -= 1

                                // Parse algorithm OID
                                cur = mem64[stack + frame.alg_el + asn1.Asn1Elem.val_ptr]
                                rem = mem64[stack + frame.alg_el + asn1.Asn1Elem.val_len]
                                a0 = cur
                                a1 = rem
                                a2 = asn1.ASN1_OID
                                addr_stack @a3, frame.oid_el
                                invoke asn1.asn1_expect_tag
                                if rv0 ~= 0 then
                                    u0 = mem64[stack + frame.oid_el + asn1.Asn1Elem.total_len]
                                    cur += u0
                                    rem -= u0

                                    // Case A: RSA (1.2.840.113549.1.1.1)
                                    addr_stack @a0, frame.oid_el
                                    addr.near @a1, x509_oid_rsa
                                    a2 = 9
                                    invoke asn1.asn1_oid_eq
                                    if rv0 ~= 0 then
                                        // Parameters: absent or NULL
                                        ok = 1
                                        if rem ~= 0 then
                                            a0 = cur
                                            a1 = rem
                                            a2 = asn1.ASN1_NULL
                                            addr_stack @a3, frame.sub_el
                                            invoke asn1.asn1_expect_tag
                                            if rv0 == 0 then
                                                ok = 0
                                            else
                                                u0 = mem64[stack + frame.sub_el + asn1.Asn1Elem.total_len]
                                                u1 = mem64[stack + frame.sub_el + asn1.Asn1Elem.val_len]
                                                if u0 ~= rem then
                                                    ok = 0
                                                end
                                                if u1 ~= 0 then
                                                    ok = 0
                                                end
                                            end
                                        end

                                        if ok ~= 0 then
                                            // Parse RSAPublicKey ::= SEQUENCE { modulus INT, exponent INT }
                                            ok = 0
                                            a0 = pk_p
                                            a1 = pk_n
                                            a2 = asn1.ASN1_SEQ
                                            addr_stack @a3, frame.sub_el
                                            invoke asn1.asn1_expect_tag
                                            if rv0 ~= 0 then
                                                u0 = mem64[stack + frame.sub_el + asn1.Asn1Elem.total_len]
                                                if u0 == pk_n then
                                                    cur = mem64[stack + frame.sub_el + asn1.Asn1Elem.val_ptr]
                                                    rem = mem64[stack + frame.sub_el + asn1.Asn1Elem.val_len]
                                                    // Modulus INTEGER
                                                    a0 = cur
                                                    a1 = rem
                                                    a2 = asn1.ASN1_INT
                                                    addr_stack @a3, frame.alg_el
                                                    invoke asn1.asn1_expect_tag
                                                    if rv0 ~= 0 then
                                                        u0 = mem64[stack + frame.alg_el + asn1.Asn1Elem.total_len]
                                                        cur += u0
                                                        rem -= u0
                                                        // Exponent INTEGER
                                                        a0 = cur
                                                        a1 = rem
                                                        a2 = asn1.ASN1_INT
                                                        addr_stack @a3, frame.bit_el
                                                        invoke asn1.asn1_expect_tag
                                                        if rv0 ~= 0 then
                                                            u0 = mem64[stack + frame.bit_el + asn1.Asn1Elem.total_len]
                                                            if u0 == rem then
                                                                // Validate canonical positive modulus & strip single leading 0x00
                                                                pk_p = mem64[stack + frame.alg_el + asn1.Asn1Elem.val_ptr]
                                                                pk_n = mem64[stack + frame.alg_el + asn1.Asn1Elem.val_len]
                                                                if pk_n >=u 1 then
                                                                    u0 = mem8[pk_p]
                                                                    u1 = u0
                                                                    u1 &= 0x80
                                                                    if u1 == 0 then
                                                                        ok = 1
                                                                        if pk_n >u 1 then
                                                                            if u0 == 0 then
                                                                                u1 = mem8[pk_p + 1]
                                                                                u1 &= 0x80
                                                                                if u1 == 0 then
                                                                                    ok = 0
                                                                                else
                                                                                    pk_p += 1
                                                                                    pk_n -= 1
                                                                                end
                                                                            end
                                                                        end
                                                                        if ok ~= 0 then
                                                                            addr_stack @a0, frame.bit_el
                                                                            invoke asn1.asn1_read_u64
                                                                            if rv1 == 0 then
                                                                                ok = 0
                                                                            else
                                                                                mem64[out_p + X509Cert.pub_ptr] = pk_p
                                                                                mem64[out_p + X509Cert.pub_len] = pk_n
                                                                                mem64[out_p + X509Cert.rsa_exp] = rv0
                                                                                u0 = X509_KEY_RSA
                                                                                mem32[out_p + X509Cert.key_type] = u0:32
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
                                    else
                                        // Case B: EC (1.2.840.10045.2.1) with P-256 (1.2.840.10045.3.1.7) or P-384 (1.3.132.0.34)
                                        addr_stack @a0, frame.oid_el
                                        addr.near @a1, x509_oid_ec_pubkey
                                        a2 = 7
                                        invoke asn1.asn1_oid_eq
                                        if rv0 ~= 0 then
                                            a0 = cur
                                            a1 = rem
                                            a2 = asn1.ASN1_OID
                                            addr_stack @a3, frame.sub_el
                                            invoke asn1.asn1_expect_tag
                                            if rv0 ~= 0 then
                                                u0 = mem64[stack + frame.sub_el + asn1.Asn1Elem.total_len]
                                                if u0 == rem then
                                                    addr_stack @a0, frame.sub_el
                                                    addr.near @a1, x509_oid_p256
                                                    a2 = 8
                                                    invoke asn1.asn1_oid_eq
                                                    if rv0 ~= 0 then
                                                        if pk_n == 65 then
                                                            u0 = mem8[pk_p]
                                                            if u0 == 0x04 then
                                                                mem64[out_p + X509Cert.pub_ptr] = pk_p
                                                                mem64[out_p + X509Cert.pub_len] = pk_n
                                                                u0 = X509_KEY_P256
                                                                mem32[out_p + X509Cert.key_type] = u0:32
                                                                ok = 1
                                                            end
                                                        end
                                                    else
                                                        addr_stack @a0, frame.sub_el
                                                        addr.near @a1, x509_oid_p384
                                                        a2 = 5
                                                        invoke asn1.asn1_oid_eq
                                                        if rv0 ~= 0 then
                                                            if pk_n == 97 then
                                                                u0 = mem8[pk_p]
                                                                if u0 == 0x04 then
                                                                    mem64[out_p + X509Cert.pub_ptr] = pk_p
                                                                    mem64[out_p + X509Cert.pub_len] = pk_n
                                                                    u0 = X509_KEY_P384
                                                                    mem32[out_p + X509Cert.key_type] = u0:32
                                                                    ok = 1
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        else
                                            // Case C: Ed25519 (1.3.101.112) — RFC 8410: no params, 32-byte key
                                            addr_stack @a0, frame.oid_el
                                            addr.near @a1, x509_oid_ed25519
                                            a2 = 3
                                            invoke asn1.asn1_oid_eq
                                            if rv0 ~= 0 then
                                                if rem == 0 then
                                                    if pk_n == 32 then
                                                        mem64[out_p + X509Cert.pub_ptr] = pk_p
                                                        mem64[out_p + X509Cert.pub_len] = pk_n
                                                        u0 = X509_KEY_ED25519
                                                        mem32[out_p + X509Cert.key_type] = u0:32
                                                        ok = 1
                                                    end
                                                end
                                            else
                                                // Unknown key type: valid ASN.1, key_type remains X509_KEY_UNKNOWN
                                                ok = 1
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            rv0 = ok
        end
        ret
    end

// ---- x509_parse_extensions(ext_ctx_val_ptr, ext_ctx_val_len, cert_out) -> bool ----
// Parses [3] EXPLICIT Extensions (BasicConstraints 2.5.29.19 & SubjectAltName 2.5.29.17).
align 16
x509_parse_extensions:
    do
        let ptr_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let u0 @ abi.t0, u1 @ abi.t1
        let cur @ abi.s0, rem @ abi.s1, ecur @ abi.s2, erem @ abi.s3, out_p @ abi.s4, ok @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(seq_el: asn1.Asn1Elem, ext_el: asn1.Asn1Elem, oid_el: asn1.Asn1Elem, val_el: asn1.Asn1Elem, sub_el: asn1.Asn1Elem), align 16
            out_p = out_in
            rem = len_in
            ok = 1

            // Outer SEQUENCE OF Extension
            a0 := ptr_in
            a1 := len_in
            a2 = asn1.ASN1_SEQ
            addr_stack @a3, frame.seq_el
            invoke asn1.asn1_expect_tag
            if rv0 == 0 then
                ok = 0
            else
                u0 = mem64[stack + frame.seq_el + asn1.Asn1Elem.total_len]
                if u0 ~= rem then
                    ok = 0
                end
            end

            if ok ~= 0 then
                cur = mem64[stack + frame.seq_el + asn1.Asn1Elem.val_ptr]
                rem = mem64[stack + frame.seq_el + asn1.Asn1Elem.val_len]

                while rem >u 0 do
                    // Extension ::= SEQUENCE { extnID OID, critical BOOL OPTIONAL, extnValue OCTET STRING }
                    a0 = cur
                    a1 = rem
                    a2 = asn1.ASN1_SEQ
                    addr_stack @a3, frame.ext_el
                    invoke asn1.asn1_expect_tag
                    if rv0 == 0 then
                        ok = 0
                        break
                    end

                    ecur = mem64[stack + frame.ext_el + asn1.Asn1Elem.val_ptr]
                    erem = mem64[stack + frame.ext_el + asn1.Asn1Elem.val_len]

                    // 1. extnID OID
                    a0 = ecur
                    a1 = erem
                    a2 = asn1.ASN1_OID
                    addr_stack @a3, frame.oid_el
                    invoke asn1.asn1_expect_tag
                    if rv0 == 0 then
                        ok = 0
                        break
                    end
                    u0 = mem64[stack + frame.oid_el + asn1.Asn1Elem.total_len]
                    ecur += u0
                    erem -= u0

                    // 2. Optional critical BOOLEAN
                    a0 = ecur
                    a1 = erem
                    addr_stack @a2, frame.val_el
                    invoke asn1.asn1_next
                    if rv0 == 0 then
                        ok = 0
                        break
                    end
                    u0 = mem8[stack + frame.val_el + asn1.Asn1Elem.tag]
                    if u0 == asn1.ASN1_BOOL then
                        // Validate DER BOOLEAN (len == 1, val == 0x00 or 0xFF)
                        u1 = mem64[stack + frame.val_el + asn1.Asn1Elem.val_len]
                        if u1 ~= 1 then
                            ok = 0
                            break
                        end
                        u0 = mem64[stack + frame.val_el + asn1.Asn1Elem.val_ptr]
                        u0 = mem8[u0]
                        if u0 ~= 0 then
                            if u0 ~= 0xFF then
                                ok = 0
                                break
                            end
                        end
                        u0 = mem64[stack + frame.val_el + asn1.Asn1Elem.total_len]
                        ecur += u0
                        erem -= u0

                        // Now parse extnValue OCTET STRING
                        a0 = ecur
                        a1 = erem
                        a2 = asn1.ASN1_OCTET_STR
                        addr_stack @a3, frame.val_el
                        invoke asn1.asn1_expect_tag
                        if rv0 == 0 then
                            ok = 0
                            break
                        end
                    else
                        if u0 ~= asn1.ASN1_OCTET_STR then
                            ok = 0
                            break
                        end
                    end

                    // Verify exact consumption of Extension SEQUENCE
                    u0 = mem64[stack + frame.val_el + asn1.Asn1Elem.total_len]
                    if u0 ~= erem then
                        ok = 0
                        break
                    end

                    // Dispatch known extensions
                    // A. BasicConstraints (2.5.29.19)
                    addr_stack @a0, frame.oid_el
                    addr.near @a1, x509_oid_bc
                    a2 = 3
                    invoke asn1.asn1_oid_eq
                    if rv0 ~= 0 then
                        a0 = mem64[stack + frame.val_el + asn1.Asn1Elem.val_ptr]
                        a1 = mem64[stack + frame.val_el + asn1.Asn1Elem.val_len]
                        a2 = asn1.ASN1_SEQ
                        addr_stack @a3, frame.sub_el
                        invoke asn1.asn1_expect_tag
                        if rv0 == 0 then
                            ok = 0
                            break
                        end
                        u0 = mem64[stack + frame.sub_el + asn1.Asn1Elem.total_len]
                        u1 = mem64[stack + frame.val_el + asn1.Asn1Elem.val_len]
                        if u0 ~= u1 then
                            ok = 0
                            break
                        end
                        ecur = mem64[stack + frame.sub_el + asn1.Asn1Elem.val_ptr]
                        erem = mem64[stack + frame.sub_el + asn1.Asn1Elem.val_len]

                        if erem >u 0 then
                            a0 = ecur
                            a1 = erem
                            addr_stack @a2, frame.sub_el
                            invoke asn1.asn1_next
                            if rv0 == 0 then
                                ok = 0
                                break
                            end
                            u0 = mem8[stack + frame.sub_el + asn1.Asn1Elem.tag]
                            if u0 == asn1.ASN1_BOOL then
                                u1 = mem64[stack + frame.sub_el + asn1.Asn1Elem.val_len]
                                if u1 ~= 1 then
                                    ok = 0
                                    break
                                end
                                u0 = mem64[stack + frame.sub_el + asn1.Asn1Elem.val_ptr]
                                u0 = mem8[u0]
                                if u0 == 0xFF then
                                    u1 = 1
                                    mem8[out_p + X509Cert.is_ca] = u1
                                else
                                    if u0 == 0 then
                                        u1 = 0
                                        mem8[out_p + X509Cert.is_ca] = u1
                                    else
                                        ok = 0
                                        break
                                    end
                                end
                                u0 = mem64[stack + frame.sub_el + asn1.Asn1Elem.total_len]
                                ecur += u0
                                erem -= u0
                            end
                        end

                        if erem >u 0 then
                            // Optional pathLenConstraint INTEGER
                            a0 = ecur
                            a1 = erem
                            a2 = asn1.ASN1_INT
                            addr_stack @a3, frame.sub_el
                            invoke asn1.asn1_expect_tag
                            if rv0 == 0 then
                                ok = 0
                                break
                            end
                            u0 = mem64[stack + frame.sub_el + asn1.Asn1Elem.total_len]
                            if u0 ~= erem then
                                ok = 0
                                break
                            end
                            addr_stack @a0, frame.sub_el
                            invoke asn1.asn1_read_u64
                            if rv1 == 0 then
                                ok = 0
                                break
                            end
                            if rv0 >u 255 then
                                rv0 = 255
                            end
                            u1 = 1
                            mem8[out_p + X509Cert.has_pathlen] = u1
                            mem8[out_p + X509Cert.pathlen] = rv0
                        end
                    else
                        // B. SubjectAltName (2.5.29.17)
                        addr_stack @a0, frame.oid_el
                        addr.near @a1, x509_oid_san
                        a2 = 3
                        invoke asn1.asn1_oid_eq
                        if rv0 ~= 0 then
                            a0 = mem64[stack + frame.val_el + asn1.Asn1Elem.val_ptr]
                            a1 = mem64[stack + frame.val_el + asn1.Asn1Elem.val_len]
                            a2 = asn1.ASN1_SEQ
                            addr_stack @a3, frame.sub_el
                            invoke asn1.asn1_expect_tag
                            if rv0 == 0 then
                                ok = 0
                                break
                            end
                            u0 = mem64[stack + frame.sub_el + asn1.Asn1Elem.total_len]
                            u1 = mem64[stack + frame.val_el + asn1.Asn1Elem.val_len]
                            if u0 ~= u1 then
                                ok = 0
                                break
                            end
                            u0 = mem64[stack + frame.sub_el + asn1.Asn1Elem.val_ptr]
                            u1 = mem64[stack + frame.sub_el + asn1.Asn1Elem.val_len]
                            mem64[out_p + X509Cert.san_ptr] = u0
                            mem64[out_p + X509Cert.san_len] = u1
                        end
                    end

                    u0 = mem64[stack + frame.ext_el + asn1.Asn1Elem.total_len]
                    cur += u0
                    rem -= u0
                end
            end

            rv0 = ok
        end
        ret
    end

// ============================================================================
// Public: x509_parse(der: *const u8, der_len: usize, out: *X509Cert) -> bool
// ============================================================================
align 16
x509_parse:
    do
        let der_in @ abi.arg0, dlen_in @ abi.arg1, out_in @ abi.arg2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let u0 @ abi.t0, u1 @ abi.t1
        let cur @ abi.s0, rem @ abi.s1, out_p @ abi.s2, ok @ abi.s3, tcur @ abi.s4, trem @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(el: asn1.Asn1Elem, sub: asn1.Asn1Elem, oalg_p: u64, oalg_n: u64, oalg_vp: u64, oalg_vn: u64), align 16
            cur = der_in
            rem = dlen_in
            out_p = out_in
            ok = 0

            // Zero X509Cert (152 bytes = 19 qwords)
            u0 = 0
            u1 = 0
            while u1 <u 19 do
                mem64[out_p + u1 * 8] = u0
                u1 += 1
            end

            // 1. Outer Certificate SEQUENCE (must consume entire DER buffer)
            a0 = cur
            a1 = rem
            a2 = asn1.ASN1_SEQ
            addr_stack @a3, frame.el
            invoke asn1.asn1_expect_tag
            if rv0 ~= 0 then
                u0 = mem64[stack + frame.el + asn1.Asn1Elem.total_len]
                if u0 == rem then
                    cur = mem64[stack + frame.el + asn1.Asn1Elem.val_ptr]
                    rem = mem64[stack + frame.el + asn1.Asn1Elem.val_len]

                    // 2. tbsCertificate SEQUENCE
                    a0 = cur
                    a1 = rem
                    a2 = asn1.ASN1_SEQ
                    addr_stack @a3, frame.el
                    invoke asn1.asn1_expect_tag
                    if rv0 ~= 0 then
                        u0 = mem64[stack + frame.el + asn1.Asn1Elem.total_len]
                        mem64[out_p + X509Cert.tbs_ptr] = cur
                        mem64[out_p + X509Cert.tbs_len] = u0
                        tcur = mem64[stack + frame.el + asn1.Asn1Elem.val_ptr]
                        trem = mem64[stack + frame.el + asn1.Asn1Elem.val_len]
                        cur += u0
                        rem -= u0

                        // 3. outer signatureAlgorithm SEQUENCE
                        a0 = cur
                        a1 = rem
                        a2 = asn1.ASN1_SEQ
                        addr_stack @a3, frame.el
                        invoke asn1.asn1_expect_tag
                        if rv0 ~= 0 then
                            u0 = mem64[stack + frame.el + asn1.Asn1Elem.total_len]
                            mem64[stack + frame.oalg_p] = cur
                            mem64[stack + frame.oalg_n] = u0
                            u1 = mem64[stack + frame.el + asn1.Asn1Elem.val_ptr]
                            mem64[stack + frame.oalg_vp] = u1
                            u1 = mem64[stack + frame.el + asn1.Asn1Elem.val_len]
                            mem64[stack + frame.oalg_vn] = u1
                            cur += u0
                            rem -= u0

                            // 4. signatureValue BIT STRING (exact consumption + 0 unused bits)
                            a0 = cur
                            a1 = rem
                            a2 = asn1.ASN1_BIT_STR
                            addr_stack @a3, frame.el
                            invoke asn1.asn1_expect_tag
                            if rv0 ~= 0 then
                                u0 = mem64[stack + frame.el + asn1.Asn1Elem.total_len]
                                if u0 == rem then
                                    u0 = mem64[stack + frame.el + asn1.Asn1Elem.val_ptr]
                                    u1 = mem64[stack + frame.el + asn1.Asn1Elem.val_len]
                                    if u1 >=u 1 then
                                        a0 = mem8[u0]
                                        if a0 == 0 then
                                            u0 += 1
                                            u1 -= 1
                                            mem64[out_p + X509Cert.sig_ptr] = u0
                                            mem64[out_p + X509Cert.sig_len] = u1

                                            // Parse outer signatureAlgorithm
                                            a0 = mem64[stack + frame.oalg_vp]
                                            a1 = mem64[stack + frame.oalg_vn]
                                            invoke x509_parse_sig_alg
                                            mem32[out_p + X509Cert.sig_alg] = rv0:32
                                            ok = 1
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            // 5. Parse TBSCertificate interior (tcur, trem)
            if ok ~= 0 then
                // 5a. Optional [0] EXPLICIT version (DEFAULT v1 = 0)
                a0 = tcur
                a1 = trem
                addr_stack @a2, frame.el
                invoke asn1.asn1_next
                if rv0 == 0 then
                    ok = 0
                else
                    u0 = mem8[stack + frame.el + asn1.Asn1Elem.tag]
                    if u0 == asn1.ASN1_CTX0 then
                        a0 = mem64[stack + frame.el + asn1.Asn1Elem.val_ptr]
                        a1 = mem64[stack + frame.el + asn1.Asn1Elem.val_len]
                        a2 = asn1.ASN1_INT
                        addr_stack @a3, frame.sub
                        invoke asn1.asn1_expect_tag
                        if rv0 == 0 then
                            ok = 0
                        else
                            u0 = mem64[stack + frame.sub + asn1.Asn1Elem.total_len]
                            u1 = mem64[stack + frame.el + asn1.Asn1Elem.val_len]
                            if u0 ~= u1 then
                                ok = 0
                            else
                                addr_stack @a0, frame.sub
                                invoke asn1.asn1_read_u64
                                if rv1 == 0 then
                                    ok = 0
                                else
                                    if rv0 >u 2 then
                                        ok = 0
                                    else
                                        mem8[out_p + X509Cert.version] = rv0
                                        u0 = mem64[stack + frame.el + asn1.Asn1Elem.total_len]
                                        tcur += u0
                                        trem -= u0
                                    end
                                end
                            end
                        end
                    end
                end
            end

            // 5b. serialNumber INTEGER
            if ok ~= 0 then
                a0 = tcur
                a1 = trem
                a2 = asn1.ASN1_INT
                addr_stack @a3, frame.el
                invoke asn1.asn1_expect_tag
                if rv0 == 0 then
                    ok = 0
                else
                    u1 = mem64[stack + frame.el + asn1.Asn1Elem.val_len]
                    if u1 == 0 then
                        ok = 0
                    else
                        u0 = mem64[stack + frame.el + asn1.Asn1Elem.total_len]
                        tcur += u0
                        trem -= u0
                    end
                end
            end

            // 5c. tbs.signature AlgorithmIdentifier (must equal outer signatureAlgorithm!)
            if ok ~= 0 then
                a0 = tcur
                a1 = trem
                a2 = asn1.ASN1_SEQ
                addr_stack @a3, frame.el
                invoke asn1.asn1_expect_tag
                if rv0 == 0 then
                    ok = 0
                else
                    u0 = mem64[stack + frame.el + asn1.Asn1Elem.total_len]
                    u1 = mem64[stack + frame.oalg_n]
                    if u0 ~= u1 then
                        ok = 0
                    else
                        a0 = tcur
                        a1 = mem64[stack + frame.oalg_p]
                        a2 = u0
                        invoke x509_memeq
                        if rv0 == 0 then
                            ok = 0
                        else
                            u0 = mem64[stack + frame.el + asn1.Asn1Elem.total_len]
                            tcur += u0
                            trem -= u0
                        end
                    end
                end
            end

            // 5d. issuer Name SEQUENCE (exact DER TLV)
            if ok ~= 0 then
                a0 = tcur
                a1 = trem
                a2 = asn1.ASN1_SEQ
                addr_stack @a3, frame.el
                invoke asn1.asn1_expect_tag
                if rv0 == 0 then
                    ok = 0
                else
                    u0 = mem64[stack + frame.el + asn1.Asn1Elem.total_len]
                    mem64[out_p + X509Cert.issuer_ptr] = tcur
                    mem64[out_p + X509Cert.issuer_len] = u0
                    tcur += u0
                    trem -= u0
                end
            end

            // 5e. validity SEQUENCE { notBefore Time, notAfter Time }
            if ok ~= 0 then
                a0 = tcur
                a1 = trem
                a2 = asn1.ASN1_SEQ
                addr_stack @a3, frame.el
                invoke asn1.asn1_expect_tag
                if rv0 == 0 then
                    ok = 0
                else
                    cur = mem64[stack + frame.el + asn1.Asn1Elem.val_ptr]
                    rem = mem64[stack + frame.el + asn1.Asn1Elem.val_len]
                    u0 = mem64[stack + frame.el + asn1.Asn1Elem.total_len]
                    tcur += u0
                    trem -= u0

                    // notBefore
                    a0 = cur
                    a1 = rem
                    addr_stack @a2, frame.sub
                    invoke asn1.asn1_next
                    if rv0 == 0 then
                        ok = 0
                    else
                        addr_stack @a0, frame.sub
                        a1 = out_p
                        a1 += X509Cert.not_before
                        invoke asn1.asn1_parse_time
                        if rv0 == 0 then
                            ok = 0
                        else
                            u0 = mem64[stack + frame.sub + asn1.Asn1Elem.total_len]
                            cur += u0
                            rem -= u0
                            // notAfter
                            a0 = cur
                            a1 = rem
                            addr_stack @a2, frame.sub
                            invoke asn1.asn1_next
                            if rv0 == 0 then
                                ok = 0
                            else
                                u0 = mem64[stack + frame.sub + asn1.Asn1Elem.total_len]
                                if u0 ~= rem then
                                    ok = 0
                                else
                                    addr_stack @a0, frame.sub
                                    a1 = out_p
                                    a1 += X509Cert.not_after
                                    invoke asn1.asn1_parse_time
                                    if rv0 == 0 then
                                        ok = 0
                                    end
                                end
                            end
                        end
                    end
                end
            end

            // 5f. subject Name SEQUENCE (exact DER TLV + CN extraction)
            if ok ~= 0 then
                a0 = tcur
                a1 = trem
                a2 = asn1.ASN1_SEQ
                addr_stack @a3, frame.el
                invoke asn1.asn1_expect_tag
                if rv0 == 0 then
                    ok = 0
                else
                    u0 = mem64[stack + frame.el + asn1.Asn1Elem.total_len]
                    mem64[out_p + X509Cert.subject_ptr] = tcur
                    mem64[out_p + X509Cert.subject_len] = u0
                    tcur += u0
                    trem -= u0

                    a0 = mem64[stack + frame.el + asn1.Asn1Elem.val_ptr]
                    a1 = mem64[stack + frame.el + asn1.Asn1Elem.val_len]
                    a2 = out_p
                    invoke x509_extract_cn
                    if rv0 == 0 then
                        ok = 0
                    end
                end
            end

            // 5g. subjectPublicKeyInfo SEQUENCE
            if ok ~= 0 then
                a0 = tcur
                a1 = trem
                a2 = asn1.ASN1_SEQ
                addr_stack @a3, frame.el
                invoke asn1.asn1_expect_tag
                if rv0 == 0 then
                    ok = 0
                else
                    u0 = mem64[stack + frame.el + asn1.Asn1Elem.total_len]
                    tcur += u0
                    trem -= u0

                    a0 = mem64[stack + frame.el + asn1.Asn1Elem.val_ptr]
                    a1 = mem64[stack + frame.el + asn1.Asn1Elem.val_len]
                    a2 = out_p
                    invoke x509_parse_spki
                    if rv0 == 0 then
                        ok = 0
                    end
                end
            end

            // 5h. Optional v2/v3 fields: [1] issuerUniqueID, [2] subjectUniqueID, [3] extensions
            if ok ~= 0 then
                if trem >u 0 then
                    a0 = tcur
                    a1 = trem
                    addr_stack @a2, frame.el
                    invoke asn1.asn1_next
                    if rv0 == 0 then
                        ok = 0
                    else
                        u0 = mem8[stack + frame.el + asn1.Asn1Elem.tag]
                        if u0 == 0x81 then
                            u1 = mem8[out_p + X509Cert.version]
                            if u1 <u 1 then
                                ok = 0
                            else
                                u0 = mem64[stack + frame.el + asn1.Asn1Elem.total_len]
                                tcur += u0
                                trem -= u0
                            end
                        end
                    end
                end
            end

            if ok ~= 0 then
                if trem >u 0 then
                    a0 = tcur
                    a1 = trem
                    addr_stack @a2, frame.el
                    invoke asn1.asn1_next
                    if rv0 == 0 then
                        ok = 0
                    else
                        u0 = mem8[stack + frame.el + asn1.Asn1Elem.tag]
                        if u0 == 0x82 then
                            u1 = mem8[out_p + X509Cert.version]
                            if u1 <u 1 then
                                ok = 0
                            else
                                u0 = mem64[stack + frame.el + asn1.Asn1Elem.total_len]
                                tcur += u0
                                trem -= u0
                            end
                        end
                    end
                end
            end

            if ok ~= 0 then
                if trem >u 0 then
                    a0 = tcur
                    a1 = trem
                    a2 = asn1.ASN1_CTX3
                    addr_stack @a3, frame.el
                    invoke asn1.asn1_expect_tag
                    if rv0 == 0 then
                        ok = 0
                    else
                        u1 = mem8[out_p + X509Cert.version]
                        if u1 ~= 2 then
                            ok = 0
                        else
                            u0 = mem64[stack + frame.el + asn1.Asn1Elem.total_len]
                            if u0 ~= trem then
                                ok = 0
                            else
                                a0 = mem64[stack + frame.el + asn1.Asn1Elem.val_ptr]
                                a1 = mem64[stack + frame.el + asn1.Asn1Elem.val_len]
                                a2 = out_p
                                invoke x509_parse_extensions
                                if rv0 == 0 then
                                    ok = 0
                                end
                            end
                        end
                    end
                end
            end

            rv0 = ok
        end
        ret
    end

// ---- x509_decode_ecdsa_der(sig_ptr, sig_len, out_raw, coord_len) -> bool ----
// Decodes DER SEQUENCE { r INTEGER, s INTEGER } into fixed-width big-endian (r || s)
// of length 2 * coord_len (coord_len = 32 for P-256, 48 for P-384).
// Canonical non-negative DER integers only (up to coord_len + 1 bytes with leading 0x00).
align 16
x509_decode_ecdsa_der:
    do
        let sig_in @ abi.arg0, slen_in @ abi.arg1, out_in @ abi.arg2, clen_in @ abi.arg3
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let u0 @ abi.t0, u1 @ abi.t1
        let cur @ abi.s0, rem @ abi.s1, out_p @ abi.s2, clen @ abi.s3, ok @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(el: asn1.Asn1Elem, r_el: asn1.Asn1Elem, s_el: asn1.Asn1Elem, tmp48: u8[48]), align 16
            cur = sig_in
            rem = slen_in
            out_p = out_in
            clen = clen_in
            ok = 0

            if clen <=u 48 then
                a0 = cur
                a1 = rem
                a2 = asn1.ASN1_SEQ
                addr_stack @a3, frame.el
                invoke asn1.asn1_expect_tag
                if rv0 ~= 0 then
                    u0 = mem64[stack + frame.el + asn1.Asn1Elem.total_len]
                    if u0 == rem then
                        cur = mem64[stack + frame.el + asn1.Asn1Elem.val_ptr]
                        rem = mem64[stack + frame.el + asn1.Asn1Elem.val_len]

                        a0 = cur
                        a1 = rem
                        a2 = asn1.ASN1_INT
                        addr_stack @a3, frame.r_el
                        invoke asn1.asn1_expect_tag
                        if rv0 ~= 0 then
                            u0 = mem64[stack + frame.r_el + asn1.Asn1Elem.total_len]
                            cur += u0
                            rem -= u0

                            a0 = cur
                            a1 = rem
                            a2 = asn1.ASN1_INT
                            addr_stack @a3, frame.s_el
                            invoke asn1.asn1_expect_tag
                            if rv0 ~= 0 then
                                u0 = mem64[stack + frame.s_el + asn1.Asn1Elem.total_len]
                                if u0 == rem then
                                    // Zero out_p[0 .. 2*clen)
                                    u1 = clen
                                    u1 <<= 1
                                    u0 = 0
                                    a0 = 0
                                    while a0 <u u1 do
                                        mem8[out_p + a0] = u0
                                        a0 += 1
                                    end

                                    // Read r into tmp48, right-align into out_p[0..clen)
                                    addr_stack @a0, frame.r_el
                                    addr_stack @a1, frame.tmp48
                                    a2 = clen
                                    invoke asn1.asn1_read_uint_bytes
                                    if rv1 ~= 0 then
                                        if rv0 >=u 1 then
                                            rem = rv0
                                            u0 = clen
                                            u0 -= rem
                                            a0 = out_p
                                            a0 += u0
                                            addr_stack @a1, frame.tmp48
                                            u1 = 0
                                            while u1 <u rem do
                                                u0 = mem8[a1 + u1]
                                                mem8[a0 + u1] = u0
                                                u1 += 1
                                            end

                                            // Read s into tmp48, right-align into out_p[clen..2*clen)
                                            addr_stack @a0, frame.s_el
                                            addr_stack @a1, frame.tmp48
                                            a2 = clen
                                            invoke asn1.asn1_read_uint_bytes
                                            if rv1 ~= 0 then
                                                if rv0 >=u 1 then
                                                    rem = rv0
                                                    u0 = clen
                                                    u0 <<= 1
                                                    u0 -= rem
                                                    a0 = out_p
                                                    a0 += u0
                                                    addr_stack @a1, frame.tmp48
                                                    u1 = 0
                                                    while u1 <u rem do
                                                        u0 = mem8[a1 + u1]
                                                        mem8[a0 + u1] = u0
                                                        u1 += 1
                                                    end
                                                    ok = 1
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

            rv0 = ok
        end
        ret
    end

// ============================================================================
// Public: x509_verify_sig(child: *const X509Cert, issuer: *const X509Cert) -> bool
// ============================================================================
align 16
x509_verify_sig:
    do
        let ch_in @ abi.arg0, iss_in @ abi.arg1
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv0 @ abi.ret0
        let u0 @ abi.t0, u1 @ abi.t1
        let ch_p @ abi.s0, iss @ abi.s1, salg @ abi.s2, ktype @ abi.s3, cur @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hash48: u8[48], sig96: u8[96], rparams: rsa.RsaVerifyParams), align 16
            ch_p = ch_in
            iss = iss_in
            salg:32 = mem32[ch_p + X509Cert.sig_alg]
            ktype:32 = mem32[iss + X509Cert.key_type]
            rv0 = 0

            // ECDSA (SHA-256 or SHA-384) — dispatch by issuer curve (P-256 or P-384)
            u0 = 0
            if salg == X509_SIG_ECDSA_P256_SHA256 then
                u0 = 1
            else
                if salg == X509_SIG_ECDSA_SHA384 then
                    u0 = 1
                end
            end

            if u0 ~= 0 then
                if ktype == X509_KEY_P256 then
                    u0 = mem64[iss + X509Cert.pub_len]
                    if u0 == 65 then
                        a0 = mem64[ch_p + X509Cert.sig_ptr]
                        a1 = mem64[ch_p + X509Cert.sig_len]
                        addr_stack @a2, frame.sig96
                        a3 = 32
                        invoke x509_decode_ecdsa_der
                        if rv0 ~= 0 then
                            a0 = mem64[ch_p + X509Cert.tbs_ptr]
                            a1 = mem64[ch_p + X509Cert.tbs_len]
                            addr_stack @a2, frame.hash48
                            if salg == X509_SIG_ECDSA_P256_SHA256 then
                                invoke sha256.sha256_hash
                            else
                                // ecdsa-with-SHA384 on P-256: leftmost 32 bytes of SHA-384 (FIPS 186-4)
                                invoke sha512.sha384_hash
                            end

                            a0 = mem64[iss + X509Cert.pub_ptr]
                            addr_stack @a1, frame.hash48
                            addr_stack @a2, frame.sig96
                            invoke p256.p256_ecdsa_verify
                        end
                    end
                else
                    if ktype == X509_KEY_P384 then
                        u0 = mem64[iss + X509Cert.pub_len]
                        if u0 == 97 then
                            a0 = mem64[ch_p + X509Cert.sig_ptr]
                            a1 = mem64[ch_p + X509Cert.sig_len]
                            addr_stack @a2, frame.sig96
                            a3 = 48
                            invoke x509_decode_ecdsa_der
                            if rv0 ~= 0 then
                                if salg == X509_SIG_ECDSA_SHA384 then
                                    a0 = mem64[ch_p + X509Cert.tbs_ptr]
                                    a1 = mem64[ch_p + X509Cert.tbs_len]
                                    addr_stack @a2, frame.hash48
                                    invoke sha512.sha384_hash
                                else
                                    // ecdsa-with-SHA256 on P-384: left-zero-pad 32B hash to 48B
                                    u0 = 0
                                    mem64[stack + frame.hash48 + 0] = u0
                                    mem64[stack + frame.hash48 + 8] = u0
                                    a0 = mem64[ch_p + X509Cert.tbs_ptr]
                                    a1 = mem64[ch_p + X509Cert.tbs_len]
                                    addr_stack @a2, frame.hash48 + 16
                                    invoke sha256.sha256_hash
                                end

                                a0 = mem64[iss + X509Cert.pub_ptr]
                                addr_stack @a1, frame.hash48
                                addr_stack @a2, frame.sig96
                                invoke p384.p384_ecdsa_verify
                            end
                        end
                    end
                end
            else
                if salg == X509_SIG_ED25519 then
                    if ktype == X509_KEY_ED25519 then
                        u0 = mem64[iss + X509Cert.pub_len]
                        u1 = mem64[ch_p + X509Cert.sig_len]
                        if u0 == 32 then
                            if u1 == 64 then
                                a0 = mem64[ch_p + X509Cert.sig_ptr]
                                a1 = mem64[ch_p + X509Cert.tbs_ptr]
                                a2 = mem64[ch_p + X509Cert.tbs_len]
                                a3 = mem64[iss + X509Cert.pub_ptr]
                                invoke ed25519.ed25519_verify
                            end
                        end
                    end
                else
                    // RSA PKCS#1 v1.5 (SHA-256/384/512) & RSASSA-PSS (SHA-256/384)
                    if ktype == X509_KEY_RSA then
                        addr_stack @cur, frame.rparams
                        u0 = mem64[iss + X509Cert.pub_ptr]
                        mem64[cur + rsa.RsaVerifyParams.mod_n] = u0
                        u0 = mem64[iss + X509Cert.pub_len]
                        mem64[cur + rsa.RsaVerifyParams.mod_len] = u0
                        u0 = mem64[iss + X509Cert.rsa_exp]
                        mem64[cur + rsa.RsaVerifyParams.exp_e] = u0
                        u0 = mem64[ch_p + X509Cert.sig_ptr]
                        mem64[cur + rsa.RsaVerifyParams.sig] = u0
                        u0 = mem64[ch_p + X509Cert.sig_len]
                        mem64[cur + rsa.RsaVerifyParams.sig_len] = u0
                        u0 = mem64[ch_p + X509Cert.tbs_ptr]
                        mem64[cur + rsa.RsaVerifyParams.msg] = u0
                        u0 = mem64[ch_p + X509Cert.tbs_len]
                        mem64[cur + rsa.RsaVerifyParams.msg_len] = u0

                        a0 = cur
                        if salg == X509_SIG_RSA_PKCS1_SHA256 then
                            invoke rsa.rsa_pkcs1_verify_sha256
                        else
                            if salg == X509_SIG_RSA_PKCS1_SHA384 then
                                invoke rsa.rsa_pkcs1_verify_sha384
                            else
                                if salg == X509_SIG_RSA_PKCS1_SHA512 then
                                    invoke rsa.rsa_pkcs1_verify_sha512
                                else
                                    if salg == X509_SIG_RSA_PSS_SHA256 then
                                        invoke rsa.rsa_pss_verify_sha256
                                    else
                                        if salg == X509_SIG_RSA_PSS_SHA384 then
                                            invoke rsa.rsa_pss_verify_sha384
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        ret
    end

// ============================================================================
// Public: x509_verify_hostname(cert: *const X509Cert, host: *const u8, host_len: usize) -> bool
// Strict RFC 6125: SAN dNSName (0x82) takes precedence (no CN fallback if any dNSName exists).
// ============================================================================
align 16
x509_verify_hostname:
    do
        let cert_in @ abi.arg0, host_in @ abi.arg1, hlen_in @ abi.arg2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv0 @ abi.ret0
        let u0 @ abi.t0
        let cert @ abi.s0, host @ abi.s1, hlen @ abi.s2, cur @ abi.s3, rem @ abi.s4, saw_dns @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(el: asn1.Asn1Elem, matched: u64, bad_san: u64), align 16
            cert = cert_in
            host = host_in
            hlen = hlen_in
            saw_dns = 0
            u0 = 0
            mem64[stack + frame.matched] = u0
            mem64[stack + frame.bad_san] = u0

            rv0 = 0
            if hlen ~= 0 then
                if host ~= 0 then
                    cur = mem64[cert + X509Cert.san_ptr]
                    rem = mem64[cert + X509Cert.san_len]

                    while rem >u 0 do
                        a0 = cur
                        a1 = rem
                        addr_stack @a2, frame.el
                        invoke asn1.asn1_next
                        if rv0 == 0 then
                            u0 = 1
                            mem64[stack + frame.bad_san] = u0
                            break
                        end

                        u0 = mem8[stack + frame.el + asn1.Asn1Elem.tag]
                        if u0 == 0x82 then
                            saw_dns = 1
                            a0 = mem64[stack + frame.el + asn1.Asn1Elem.val_ptr]
                            a1 = mem64[stack + frame.el + asn1.Asn1Elem.val_len]
                            a2 = host
                            a3 = hlen
                            invoke x509_dns_match
                            if rv0 ~= 0 then
                                u0 = 1
                                mem64[stack + frame.matched] = u0
                                break
                            end
                        end

                        u0 = mem64[stack + frame.el + asn1.Asn1Elem.total_len]
                        cur += u0
                        rem -= u0
                    end

                    u0 = mem64[stack + frame.bad_san]
                    if u0 ~= 0 then
                        rv0 = 0
                    else
                        u0 = mem64[stack + frame.matched]
                        if u0 ~= 0 then
                            rv0 = 1
                        else
                            // Fall back to exact case-insensitive CN ONLY if no dNSName SAN existed
                            if saw_dns ~= 0 then
                                rv0 = 0
                            else
                                u0 = mem64[cert + X509Cert.cn_len]
                                if u0 == hlen then
                                    a0 = mem64[cert + X509Cert.cn_ptr]
                                    a1 = host
                                    a2 = hlen
                                    invoke x509_case_eq
                                else
                                    rv0 = 0
                                end
                            end
                        end
                    end
                end
            end
        end
        ret
    end

// ---- x509_check_roots(cur_cert, req, intermediates) -> bool ----
// Returns 1 if cur_cert matches a valid trusted CA root OR is validly signed by one.
align 16
x509_check_roots:
    do
        let cur_in @ abi.arg0, req_in @ abi.arg1, inter_in @ abi.arg2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv0 @ abi.ret0
        let u0 @ abi.t0, u1 @ abi.t1
        let cur_c @ abi.s0, req_p @ abi.s1, inter_n @ abi.s2, ridx @ abi.s3, rcnt @ abi.s4, ok @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(rcert: X509Cert), align 16
            cur_c = cur_in
            req_p = req_in
            inter_n = inter_in
            rcnt = mem64[req_p + X509VerifyReq.root_count]
            ok = 0
            ridx = 0

            while ridx <u rcnt do
                u0 = mem64[req_p + X509VerifyReq.root_ders]
                a0 = mem64[u0 + ridx * 8]
                u1 = mem64[req_p + X509VerifyReq.root_lens]
                a1 = mem64[u1 + ridx * 8]
                addr_stack @a2, frame.rcert
                invoke x509_parse
                if rv0 ~= 0 then
                    // Check root validity window and is_ca == 1
                    u0 = mem64[req_p + X509VerifyReq.now_unix]
                    u1 = mem64[stack + frame.rcert + X509Cert.not_before]
                    if u1 <=s u0 then
                        u1 = mem64[stack + frame.rcert + X509Cert.not_after]
                        if u0 <=s u1 then
                            u0 = mem8[stack + frame.rcert + X509Cert.is_ca]
                            if u0 == 1 then
                                // Case A: cur_c directly equals this trusted root (exact TBS match)
                                u0 = mem64[cur_c + X509Cert.tbs_len]
                                u1 = mem64[stack + frame.rcert + X509Cert.tbs_len]
                                if u0 == u1 then
                                    a0 = mem64[cur_c + X509Cert.tbs_ptr]
                                    a1 = mem64[stack + frame.rcert + X509Cert.tbs_ptr]
                                    a2 = u0
                                    invoke x509_memeq
                                    if rv0 ~= 0 then
                                        ok = 1
                                        break
                                    end
                                end

                                // Case B: cur_c is signed by this trusted root
                                // Check pathlen constraint on root
                                u0 = mem8[stack + frame.rcert + X509Cert.has_pathlen]
                                u1 = 1
                                if u0 ~= 0 then
                                    u0 = mem8[stack + frame.rcert + X509Cert.pathlen]
                                    if inter_n >u u0 then
                                        u1 = 0
                                    end
                                end

                                if u1 ~= 0 then
                                    // Check cur_c.issuer == rcert.subject
                                    u0 = mem64[cur_c + X509Cert.issuer_len]
                                    u1 = mem64[stack + frame.rcert + X509Cert.subject_len]
                                    if u0 == u1 then
                                        a0 = mem64[cur_c + X509Cert.issuer_ptr]
                                        a1 = mem64[stack + frame.rcert + X509Cert.subject_ptr]
                                        a2 = u0
                                        invoke x509_memeq
                                        if rv0 ~= 0 then
                                            a0 = cur_c
                                            addr_stack @a1, frame.rcert
                                            invoke x509_verify_sig
                                            if rv0 ~= 0 then
                                                ok = 1
                                                break
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                ridx += 1
            end

            rv0 = ok
        end
        ret
    end

// ============================================================================
// Public: x509_verify_chain(req: *const X509VerifyReq) -> bool
// Verifies leaf hostname, validity windows at every hop, CA/pathlen constraints,
// issuer==subject chaining, signatures, and anchoring to a trusted root (depth <= 8).
// ============================================================================
align 16
x509_verify_chain:
    do
        let req_in @ abi.arg0
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv0 @ abi.ret0
        let u0 @ abi.t0, u1 @ abi.t1
        let req_p @ abi.s0, ccnt @ abi.s1, idx @ abi.s2, inter_n @ abi.s3, ok @ abi.s4, tmp_p @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(cur_c: X509Cert, nxt_c: X509Cert), align 16
            req_p = req_in
            ok = 0

            ccnt = mem64[req_p + X509VerifyReq.chain_count]
            u0 = mem64[req_p + X509VerifyReq.root_count]
            if ccnt >=u 1 then
                if ccnt <=u X509_MAX_CHAIN_DEPTH then
                    if u0 >=u 1 then
                        // 1. Parse leaf (chain[0])
                        u0 = mem64[req_p + X509VerifyReq.chain_ders]
                        a0 = mem64[u0]
                        u1 = mem64[req_p + X509VerifyReq.chain_lens]
                        a1 = mem64[u1]
                        addr_stack @a2, frame.cur_c
                        invoke x509_parse
                        if rv0 ~= 0 then
                            // 2. Check leaf validity window
                            u0 = mem64[req_p + X509VerifyReq.now_unix]
                            u1 = mem64[stack + frame.cur_c + X509Cert.not_before]
                            if u1 <=s u0 then
                                u1 = mem64[stack + frame.cur_c + X509Cert.not_after]
                                if u0 <=s u1 then
                                    // 3. Check hostname (fail closed if host_len == 0 or host == 0 unless X509_VERIFY_SKIP_HOSTNAME is set)
                                    ok = 0
                                    u0 = mem64[req_p + X509VerifyReq.flags]
                                    u0 &= X509_VERIFY_SKIP_HOSTNAME
                                    if u0 ~= 0 then
                                        ok = 1
                                    else
                                        u0 = mem64[req_p + X509VerifyReq.host_len]
                                        u1 = mem64[req_p + X509VerifyReq.host]
                                        if u0 >u 0 then
                                            if u1 ~= 0 then
                                                addr_stack @a0, frame.cur_c
                                                a1 = u1
                                                a2 = u0
                                                invoke x509_verify_hostname
                                                if rv0 ~= 0 then
                                                    ok = 1
                                                end
                                            end
                                        end
                                    end

                                    // 4. Walk chain[0..ccnt-1] until anchored in trusted roots
                                    if ok ~= 0 then
                                        ok = 0
                                        idx = 0
                                        inter_n = 0
                                        while idx <u ccnt do
                                            // Check if cur_c is trusted or signed by a trusted root
                                            addr_stack @a0, frame.cur_c
                                            a1 = req_p
                                            a2 = inter_n
                                            invoke x509_check_roots
                                            if rv0 ~= 0 then
                                                ok = 1
                                                break
                                            end

                                            // Advance to next cert in chain
                                            idx += 1
                                            if idx >=u ccnt then
                                                break
                                            end

                                            u0 = mem64[req_p + X509VerifyReq.chain_ders]
                                            a0 = mem64[u0 + idx * 8]
                                            u1 = mem64[req_p + X509VerifyReq.chain_lens]
                                            a1 = mem64[u1 + idx * 8]
                                            addr_stack @a2, frame.nxt_c
                                            invoke x509_parse
                                            if rv0 == 0 then
                                                break
                                            end

                                            // Check parent validity window
                                            u0 = mem64[req_p + X509VerifyReq.now_unix]
                                            u1 = mem64[stack + frame.nxt_c + X509Cert.not_before]
                                            if u1 >s u0 then
                                                break
                                            end
                                            u1 = mem64[stack + frame.nxt_c + X509Cert.not_after]
                                            if u0 >s u1 then
                                                break
                                            end

                                            // Check parent is_ca == 1
                                            u0 = mem8[stack + frame.nxt_c + X509Cert.is_ca]
                                            if u0 ~= 1 then
                                                break
                                            end

                                            // Check parent pathlen constraint
                                            u0 = mem8[stack + frame.nxt_c + X509Cert.has_pathlen]
                                            if u0 ~= 0 then
                                                u1 = mem8[stack + frame.nxt_c + X509Cert.pathlen]
                                                if inter_n >u u1 then
                                                    break
                                                end
                                            end

                                            // Check cur_c.issuer == nxt_c.subject
                                            u0 = mem64[stack + frame.cur_c + X509Cert.issuer_len]
                                            u1 = mem64[stack + frame.nxt_c + X509Cert.subject_len]
                                            if u0 ~= u1 then
                                                break
                                            end
                                            a0 = mem64[stack + frame.cur_c + X509Cert.issuer_ptr]
                                            a1 = mem64[stack + frame.nxt_c + X509Cert.subject_ptr]
                                            a2 = u0
                                            invoke x509_memeq
                                            if rv0 == 0 then
                                                break
                                            end

                                            // Verify signature cur_c signed by nxt_c
                                            addr_stack @a0, frame.cur_c
                                            addr_stack @a1, frame.nxt_c
                                            invoke x509_verify_sig
                                            if rv0 == 0 then
                                                break
                                            end

                                            // Copy nxt_c -> cur_c (19 qwords)
                                            addr_stack @a0, frame.cur_c
                                            addr_stack @tmp_p, frame.nxt_c
                                            u0 = 0
                                            while u0 <u 19 do
                                                u1 = mem64[tmp_p + u0 * 8]
                                                mem64[a0 + u0 * 8] = u1
                                                u0 += 1
                                            end

                                            inter_n += 1
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            rv0 = ok
        end
        ret
    end

end
