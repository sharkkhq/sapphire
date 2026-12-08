// std/net/tls13.asm — Layer 1: Freestanding Dual-Arch RFC 8446 TLS 1.3 Client & Server Engine
// Dependencies: Layer 1 only (tls13_record, sha256, sha512, x25519, p256, p384, ed25519, rsa_verify, x509, csprng, asn1).
// Zero OS dependencies, zero syscalls/svc, zero libc, zero heap, zero hidden mutable globals.
// Emits 0 bytes on import. 100% pure portable `do ... end` (`aapcs64`, `sysv_x64`).
// Caller-owned state (`Tls13Conn`) and caller-owned I/O buffers (`Tls13Io`) — sans-IO state machine.
// Regions: rodata, text

import "std/net/tls13_record.asm" as rec
import "std/crypto/sha256.asm" as sha
import "std/crypto/sha512.asm" as sha512
import "std/crypto/x25519.asm" as x25519
import "std/crypto/p256.asm" as p256
import "std/crypto/p384.asm" as p384
import "std/crypto/ed25519.asm" as ed25519
import "std/crypto/rsa_verify.asm" as rsa
import "std/crypto/x509.asm" as x509
import "std/crypto/csprng.asm" as csprng
import "std/parse/asn1.asm" as asn1

if_arch x86
    bits 64
end

// ============================================================================
// Constants (RFC 8446)
// ============================================================================

// Return status codes for tls13_feed_record
TLS_OK          = 0
TLS_ESTABLISHED = 1
TLS_CLOSED      = 2
TLS_ERR         = -1

// Connection roles
TLS_ROLE_CLIENT = 1
TLS_ROLE_SERVER = 2

// Handshake state machine states
TLS_ST_INIT        = 0
TLS_ST_WAIT_SH     = 1
TLS_ST_WAIT_EE     = 2
TLS_ST_WAIT_CERT   = 3
TLS_ST_WAIT_CV     = 4
TLS_ST_WAIT_SFIN   = 5
TLS_ST_WAIT_CH     = 6
TLS_ST_WAIT_CFIN   = 7
TLS_ST_ESTABLISHED = 8
TLS_ST_CLOSED      = 9
TLS_ST_ERROR       = 10

// Cipher suites (re-exported from tls13_record)
TLS_AES_128_GCM_SHA256       = rec.TLS_AES_128_GCM_SHA256
TLS_CHACHA20_POLY1305_SHA256 = rec.TLS_CHACHA20_POLY1305_SHA256

// Record content types (re-exported from tls13_record)
TLS_CT_CHANGE_CIPHER_SPEC = rec.TLS_CT_CHANGE_CIPHER_SPEC
TLS_CT_ALERT              = rec.TLS_CT_ALERT
TLS_CT_HANDSHAKE          = rec.TLS_CT_HANDSHAKE
TLS_CT_APPDATA            = rec.TLS_CT_APPDATA

// Handshake message types (RFC 8446 §4)
TLS_HS_CLIENT_HELLO         = 1
TLS_HS_SERVER_HELLO         = 2
TLS_HS_NEW_SESSION_TICKET   = 4
TLS_HS_ENCRYPTED_EXTENSIONS = 8
TLS_HS_CERTIFICATE          = 11
TLS_HS_CERTIFICATE_VERIFY   = 15
TLS_HS_FINISHED             = 20
TLS_HS_KEY_UPDATE           = 24

// TLS extensions
TLS_EXT_SNI                = 0x0000
TLS_EXT_SUPPORTED_GROUPS   = 0x000A
TLS_EXT_SIG_ALGS           = 0x000D
TLS_EXT_SUPPORTED_VERSIONS = 0x002B
TLS_EXT_KEY_SHARE          = 0x0033

// Named groups & signature schemes (RFC 8446 §4.2.3)
TLS_GROUP_X25519               = 0x001D
TLS_SIG_ECDSA_SECP256R1_SHA256 = 0x0403
TLS_SIG_ECDSA_SECP384R1_SHA384 = 0x0503
TLS_SIG_RSA_PSS_RSAE_SHA256    = 0x0804
TLS_SIG_RSA_PSS_RSAE_SHA384    = 0x0805
TLS_SIG_RSA_PSS_RSAE_SHA512    = 0x0806
TLS_SIG_ED25519                = 0x0807

// Alerts
TLS_ALERT_WARNING      = 1
TLS_ALERT_FATAL        = 2
TLS_ALERT_CLOSE_NOTIFY = 0

// Internal buffer sizes in Tls13Conn
TLS_LEAF_DER_CAP = 4096
TLS_HS_BUF_CAP   = 12288
TLS_RX_TMP_CAP   = 16640

// ============================================================================
// Structs (C layout)
// ============================================================================

struct Tls13ClientCfg, layout=c
    sni_ptr:     u64            // +0   *const u8  server hostname for SNI & X.509 verify
    sni_len:     u64            // +8   usize
    roots_ders:  u64            // +16  *const u64 array of trusted root DER pointers
    roots_lens:  u64            // +24  *const u64 array of trusted root DER lengths
    roots_count: u64            // +32  usize
    now_unix:    i64            // +40  i64        current Unix timestamp for cert validity
    seed32:      u64            // +48  *const u8  32-byte CSPRNG seed
    cipher_pref: u32            // +56  u32        0=both, 0x1301, or 0x1303
    _pad:        u32            // +60
end
assert Tls13ClientCfg.SIZE == 64
assert Tls13ClientCfg.sni_ptr == 0
assert Tls13ClientCfg.sni_len == 8
assert Tls13ClientCfg.roots_ders == 16
assert Tls13ClientCfg.roots_lens == 24
assert Tls13ClientCfg.roots_count == 32
assert Tls13ClientCfg.now_unix == 40
assert Tls13ClientCfg.seed32 == 48
assert Tls13ClientCfg.cipher_pref == 56

struct Tls13ServerCfg, layout=c
    cert_der:       u64         // +0   *const u8  server leaf cert DER
    cert_len:       u64         // +8   usize
    priv32:         u64         // +16  *const u8  32-byte private key (Ed25519 seed32 or P-256 scalar32)
    pub_ptr:        u64         // +24  *const u8  32-byte pubkey (Ed25519; unused for P-256)
    seed32:         u64         // +32  *const u8  32-byte CSPRNG seed
    key_type:       u32         // +40  u32        X509_KEY_ED25519 (3) or X509_KEY_P256 (2)
    cipher_pref:    u32         // +44  u32        0=any supported, 0x1301, or 0x1303
    extra_cert_der: u64         // +48  *const u8  optional intermediate cert DER (0 if none)
    extra_cert_len: u64         // +56  usize      optional intermediate cert len (0 if none)
end
assert Tls13ServerCfg.SIZE == 64
assert Tls13ServerCfg.cert_der == 0
assert Tls13ServerCfg.cert_len == 8
assert Tls13ServerCfg.priv32 == 16
assert Tls13ServerCfg.pub_ptr == 24
assert Tls13ServerCfg.seed32 == 32
assert Tls13ServerCfg.key_type == 40
assert Tls13ServerCfg.cipher_pref == 44
assert Tls13ServerCfg.extra_cert_der == 48
assert Tls13ServerCfg.extra_cert_len == 56

struct Tls13Io, layout=c
    tx_buf:  u64                // +0   *u8    caller-owned outgoing TLS record buffer
    tx_cap:  u64                // +8   usize
    tx_len:  u64                // +16  usize  updated by tls13_feed_record
    app_buf: u64                // +24  *u8    caller-owned incoming app plaintext buffer
    app_cap: u64                // +32  usize
    app_len: u64                // +40  usize  updated by tls13_feed_record
end
assert Tls13Io.SIZE == 48
assert Tls13Io.tx_buf == 0
assert Tls13Io.tx_cap == 8
assert Tls13Io.tx_len == 16
assert Tls13Io.app_buf == 24
assert Tls13Io.app_cap == 32
assert Tls13Io.app_len == 40

struct Tls13Conn, layout=c
    role:           u32                 // +0
    state:          u32                 // +4
    cipher:         u32                 // +8
    last_alert:     u32                 // +12
    peer_closed:    u32                 // +16
    hs_buf_len:     u32                 // +20
    cfg_ptr:        u64                 // +24
    e_priv:         u8[32]              // +32
    e_pub:          u8[32]              // +64
    client_sid:     u8[32]              // +96
    client_sid_len: u32                 // +128
    _pad0:          u32                 // +132
    cert_hash:      u8[32]              // +136  Transcript-Hash(CH..Cert) on client; post-SF hash on server
    rng:            csprng.Csprng       // +168  48 bytes -> +216
    hs_hash:        sha.Sha256Ctx       // +216  112 bytes -> +328
    ks:             rec.Tls13KeySched   // +328  224 bytes -> +552
    tx:             rec.Tls13Traffic    // +552  96 bytes -> +648
    rx:             rec.Tls13Traffic    // +648  96 bytes -> +744
    peer_cert:      x509.X509Cert       // +744  152 bytes -> +896
    peer_leaf_der:  u8[4096]            // +896  4096 bytes -> +4992
    hs_buf:         u8[12288]           // +4992 12288 bytes -> +17280
    rx_tmp:         u8[16640]           // +17280 16640 bytes -> +33920
end
assert Tls13Conn.SIZE == 33920
assert Tls13Conn.role == 0
assert Tls13Conn.state == 4
assert Tls13Conn.cipher == 8
assert Tls13Conn.last_alert == 12
assert Tls13Conn.peer_closed == 16
assert Tls13Conn.hs_buf_len == 20
assert Tls13Conn.cfg_ptr == 24
assert Tls13Conn.e_priv == 32
assert Tls13Conn.e_pub == 64
assert Tls13Conn.client_sid == 96
assert Tls13Conn.client_sid_len == 128
assert Tls13Conn.cert_hash == 136
assert Tls13Conn.rng == 168
assert Tls13Conn.hs_hash == 216
assert Tls13Conn.ks == 328
assert Tls13Conn.tx == 552
assert Tls13Conn.rx == 648
assert Tls13Conn.peer_cert == 744
assert Tls13Conn.peer_leaf_der == 896
assert Tls13Conn.hs_buf == 4992
assert Tls13Conn.rx_tmp == 17280

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// ---- Public Sans-IO RFC 8446 TLS 1.3 API ----

// hydro: function tls13_client_init(conn: *Tls13Conn, cfg: *const Tls13ClientCfg): bool
contract tls13_client_init
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 1536
    stack_net 0
end

// hydro: function tls13_client_start(conn: *Tls13Conn, out: *u8, out_cap: usize): (usize, bool)
contract tls13_client_start
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_max 640
    stack_net 0
end

// hydro: function tls13_server_init(conn: *Tls13Conn, cfg: *const Tls13ServerCfg): bool
contract tls13_server_init
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 1536
    stack_net 0
end

// hydro: function tls13_feed_record(conn: *Tls13Conn, rec_buf: *const u8, rec_len: usize, io: *Tls13Io): i64
contract tls13_feed_record
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 7168
    stack_net 0
end

// hydro: function tls13_write_app(conn: *Tls13Conn, pt: *const u8, pt_len: usize, rec_out: *u8, rec_cap: usize): (usize, bool)
contract tls13_write_app
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_max 1088
    stack_net 0
end

// hydro: function tls13_write_close_notify(conn: *Tls13Conn, rec_out: *u8, rec_cap: usize): (usize, bool)
contract tls13_write_close_notify
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_max 1088
    stack_net 0
end

// ---- Internal Helpers ----

contract tls13_memcpy
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg3, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract tls13_ct_eq
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract tls13_transcript_digest
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 640
    stack_net 0
end

contract tls13_build_cv_input
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract tls13_encode_ecdsa_der
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

contract tls13_verify_ecdsa_der
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 2240
    stack_net 0
end

contract tls13_verify_ecdsa_p384_der
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 2560
    stack_net 0
end

contract tls13_client_handle_sh
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 2304
    stack_net 0
end

contract tls13_client_handle_cert
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 6144
    stack_net 0
end

contract tls13_client_handle_cv
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 4864
    stack_net 0
end

contract tls13_client_handle_sfin
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 2560
    stack_net 0
end

contract tls13_server_handle_ch
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 3328
    stack_net 0
end

contract tls13_server_handle_cfin
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 2304
    stack_net 0
end

contract tls13_dispatch_hs_msg
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 6656
    stack_net 0
end

// ============================================================================
// Read-Only Constants Region
// ============================================================================
region rodata, align=16

// RFC 8446 §4.4.3 server CertificateVerify context string (34 bytes incl. NUL)
tls13_cv_server_ctx:
    byte "TLS 1.3, server CertificateVerify", 0
assert $ - tls13_cv_server_ctx == 34

// RFC 8446 §4.1.3 HelloRetryRequest sentinel random (32 bytes)
tls13_hrr_random:
    byte 0xcf, 0x21, 0xad, 0x74, 0xe5, 0x9a, 0x61, 0x11
    byte 0xbe, 0x1d, 0x8c, 0x02, 0x1e, 0x65, 0xb8, 0x91
    byte 0xc2, 0xa2, 0x11, 0x16, 0x7a, 0xbb, 0x8c, 0x5e
    byte 0x07, 0x9e, 0x09, 0xe2, 0xc8, 0xa8, 0x33, 0x9c
assert $ - tls13_hrr_random == 32

// RFC 8446 §5 middlebox compatibility dummy ChangeCipherSpec record (6 bytes)
tls13_dummy_ccs:
    byte 0x14, 0x03, 0x03, 0x00, 0x01, 0x01
assert $ - tls13_dummy_ccs == 6

// Static ClientHello extensions (groups, sig_algs, supported_versions) — 33 bytes
tls13_ch_static_exts:
    // supported_groups (0x000A): x25519 (0x001D) — 8 bytes
    byte 0x00, 0x0a, 0x00, 0x04, 0x00, 0x02, 0x00, 0x1d
    // signature_algorithms (0x000D): ecdsa_secp256r1_sha256, ecdsa_secp384r1_sha384,
    //   rsa_pss_rsae_sha256, rsa_pss_rsae_sha384, rsa_pss_rsae_sha512, ed25519 — 18 bytes
    byte 0x00, 0x0d, 0x00, 0x0e, 0x00, 0x0c
    byte 0x04, 0x03, 0x05, 0x03, 0x08, 0x04, 0x08, 0x05, 0x08, 0x06, 0x08, 0x07
    // supported_versions (0x002B): TLS 1.3 (0x0304) — 7 bytes
    byte 0x00, 0x2b, 0x00, 0x03, 0x02, 0x03, 0x04
assert $ - tls13_ch_static_exts == 33

end

// ============================================================================
// Implementation Region
// ============================================================================
region text, align=16

// ---- Internal: tls13_memcpy(dst, src, len) ----
align 16
tls13_memcpy:
    do
        let dst @ abi.arg0, src @ abi.arg1, n @ abi.arg2
        let i @ abi.arg3, b @ abi.t0
        i = 0
        while i <u n do
            b = mem8[src + i]
            mem8[dst + i] = b
            i += 1
        end
        ret
    end

// ---- Internal: tls13_ct_eq(a, b, len) -> bool ----
align 16
tls13_ct_eq:
    do
        let pa @ abi.arg0, pb @ abi.arg1, n @ abi.arg2
        let i @ abi.arg3, diff @ abi.arg4, ba @ abi.t0, bb @ abi.t1
        let rv @ abi.ret0
        diff = 0
        i = 0
        while i <u n do
            ba = mem8[pa + i]
            bb = mem8[pb + i]
            ba ~= bb
            diff |= ba
            i += 1
        end
        if diff == 0 then
            rv = 1
        else
            rv = 0
        end
        ret
    end

// ---- Internal: tls13_transcript_digest(conn, out32) ----
// Snapshots conn.hs_hash without mutating it, computes 32-byte SHA-256 digest into out32.
align 16
tls13_transcript_digest:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let t0 @ abi.t0, t1 @ abi.t1
        let out_s @ abi.s0
        frame save abi.lr, abi.s0, locals(tmp_ctx: sha.Sha256Ctx), align 16
            out_s = a1
            // Copy 112 bytes (14 qwords) from conn.hs_hash -> tmp_ctx
            a0 += Tls13Conn.hs_hash
            addr_stack @a1, frame.tmp_ctx
            t0 = 0
            while t0 <u sha.Sha256Ctx.SIZE do
                t1 = mem64[a0 + t0]
                mem64[a1 + t0] = t1
                t0 += 8
            end
            addr_stack @a0, frame.tmp_ctx
            a1 = out_s
            invoke sha.sha256_final
        end
        ret
    end

// ---- Internal: tls13_build_cv_input(out130, hash32) ----
// Builds RFC 8446 §4.4.3 server CertificateVerify 130-byte signing input:
//   64 * 0x20 || "TLS 1.3, server CertificateVerify\0" (34B) || hash32 (32B)
align 16
tls13_build_cv_input:
    do
        let out @ abi.arg0, h32 @ abi.arg1
        let ctx @ abi.arg2, i @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1

        // 64 bytes of 0x20
        t0 = 0x20
        i = 0
        while i <u 64 do
            mem8[out + i] = t0
            i += 1
        end

        // 34-byte context string
        addr.near @ctx, tls13_cv_server_ctx
        i = 0
        while i <u 34 do
            t0 = mem8[ctx + i]
            t1 = i
            t1 += 64
            mem8[out + t1] = t0
            i += 1
        end

        // 32-byte transcript hash
        i = 0
        while i <u 32 do
            t0 = mem8[h32 + i]
            t1 = i
            t1 += 98
            mem8[out + t1] = t0
            i += 1
        end
        ret
    end

// ---- Internal: tls13_encode_ecdsa_der(raw_sig64, out_der72) -> der_len ----
// Encodes raw 64-byte (r||s) ECDSA P-256 signature into DER SEQUENCE { INTEGER r, INTEGER s }.
align 16
tls13_encode_ecdsa_der:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
        let raw_s @ abi.s0, out_s @ abi.s1, pos_s @ abi.s2, part_s @ abi.s3
        frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
            raw_s = a0
            out_s = a1
            t0 = 0x30
            mem8[out_s + 0] = t0
            pos_s = 2

            part_s = 0
            while part_s <u 2 do
                // Base of 32-byte component
                a2 = raw_s
                if part_s == 1 then
                    a2 += 32
                end
                // Skip leading zero bytes (keep at least 1 byte)
                a3 = 0
                while a3 <u 31 do
                    t0 = mem8[a2 + a3]
                    if t0 ~= 0 then
                        break
                    end
                    a3 += 1
                end
                // Check if MSB >= 0x80 -> needs leading 0x00 pad byte
                t0 = mem8[a2 + a3]
                a4 = 0
                if t0 >=u 0x80 then
                    a4 = 1
                end
                // int_len = (32 - a3) + a4
                a5 = 32
                a5 -= a3
                t1 = a5
                t1 += a4

                // Write ASN1_INT tag and length
                t0 = asn1.ASN1_INT
                mem8[out_s + pos_s] = t0
                pos_s += 1
                mem8[out_s + pos_s] = t1
                pos_s += 1
                if a4 ~= 0 then
                    t0 = 0
                    mem8[out_s + pos_s] = t0
                    pos_s += 1
                end
                // Copy remaining bytes
                while a3 <u 32 do
                    t0 = mem8[a2 + a3]
                    mem8[out_s + pos_s] = t0
                    pos_s += 1
                    a3 += 1
                end
                part_s += 1
            end

            // Patch SEQUENCE payload length
            t0 = pos_s
            t0 -= 2
            mem8[out_s + 1] = t0
            rv = pos_s
        end
        ret
    end

// ---- Internal: tls13_verify_ecdsa_der(pub65, msg130, sig_der, sig_len) -> bool ----
// Verifies DER-encoded ECDSA-P256-SHA256 signature over 130-byte msg130.
align 16
tls13_verify_ecdsa_der:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let pub_s @ abi.s0, msg_s @ abi.s1, cur_s @ abi.s2, rem_s @ abi.s3, ok_s @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(seq_el: asn1.Asn1Elem, r_el: asn1.Asn1Elem, s_el: asn1.Asn1Elem, sig64: u8[64], tmp32: u8[32], hash32: u8[32]), align 16
            pub_s = a0
            msg_s = a1
            cur_s = a2
            rem_s = a3
            ok_s = 0

            // Expect outer SEQUENCE spanning entire sig_der
            a0 = cur_s
            a1 = rem_s
            a2 = asn1.ASN1_SEQ
            addr_stack @a3, frame.seq_el
            invoke asn1.asn1_expect_tag
            if rv0 ~= 0 then
                t0 = mem64[stack + frame.seq_el + asn1.Asn1Elem.total_len]
                if t0 == rem_s then
                    cur_s = mem64[stack + frame.seq_el + asn1.Asn1Elem.val_ptr]
                    rem_s = mem64[stack + frame.seq_el + asn1.Asn1Elem.val_len]

                    a0 = cur_s
                    a1 = rem_s
                    a2 = asn1.ASN1_INT
                    addr_stack @a3, frame.r_el
                    invoke asn1.asn1_expect_tag
                    if rv0 ~= 0 then
                        t0 = mem64[stack + frame.r_el + asn1.Asn1Elem.total_len]
                        cur_s += t0
                        rem_s -= t0

                        a0 = cur_s
                        a1 = rem_s
                        a2 = asn1.ASN1_INT
                        addr_stack @a3, frame.s_el
                        invoke asn1.asn1_expect_tag
                        if rv0 ~= 0 then
                            t0 = mem64[stack + frame.s_el + asn1.Asn1Elem.total_len]
                            if t0 == rem_s then
                                // Zero sig64
                                addr_stack @a0, frame.sig64
                                t0 = 0
                                t1 = 0
                                while t1 <u 64 do
                                    mem64[a0 + t1] = t0
                                    t1 += 8
                                end

                                // Read r -> right-aligned sig64[0..32)
                                addr_stack @a0, frame.r_el
                                addr_stack @a1, frame.tmp32
                                a2 = 32
                                invoke asn1.asn1_read_uint_bytes
                                if rv1 ~= 0 then
                                    if rv0 >=u 1 then
                                        rem_s = rv0
                                        t0 = 32
                                        t0 -= rem_s
                                        addr_stack @a0, frame.sig64
                                        a0 += t0
                                        addr_stack @a1, frame.tmp32
                                        a2 = rem_s
                                        invoke tls13_memcpy

                                        // Read s -> right-aligned sig64[32..64)
                                        addr_stack @a0, frame.s_el
                                        addr_stack @a1, frame.tmp32
                                        a2 = 32
                                        invoke asn1.asn1_read_uint_bytes
                                        if rv1 ~= 0 then
                                            if rv0 >=u 1 then
                                                rem_s = rv0
                                                t0 = 64
                                                t0 -= rem_s
                                                addr_stack @a0, frame.sig64
                                                a0 += t0
                                                addr_stack @a1, frame.tmp32
                                                a2 = rem_s
                                                invoke tls13_memcpy

                                                // Hash 130-byte msg and verify ECDSA P-256
                                                a0 = msg_s
                                                a1 = 130
                                                addr_stack @a2, frame.hash32
                                                invoke sha.sha256_hash

                                                a0 = pub_s
                                                addr_stack @a1, frame.hash32
                                                addr_stack @a2, frame.sig64
                                                invoke p256.p256_ecdsa_verify
                                                ok_s = rv0
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            rv0 = ok_s
        end
        ret
    end

// ---- Internal: tls13_verify_ecdsa_p384_der(pub97, msg130, sig_der, sig_len) -> bool ----
// Verifies DER-encoded ECDSA-P384-SHA384 signature over 130-byte msg130.
align 16
tls13_verify_ecdsa_p384_der:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let pub_s @ abi.s0, msg_s @ abi.s1, cur_s @ abi.s2, rem_s @ abi.s3, ok_s @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(seq_el: asn1.Asn1Elem, r_el: asn1.Asn1Elem, s_el: asn1.Asn1Elem, sig96: u8[96], tmp48: u8[48], hash48: u8[48]), align 16
            pub_s = a0
            msg_s = a1
            cur_s = a2
            rem_s = a3
            ok_s = 0

            // Expect outer SEQUENCE spanning entire sig_der
            a0 = cur_s
            a1 = rem_s
            a2 = asn1.ASN1_SEQ
            addr_stack @a3, frame.seq_el
            invoke asn1.asn1_expect_tag
            if rv0 ~= 0 then
                t0 = mem64[stack + frame.seq_el + asn1.Asn1Elem.total_len]
                if t0 == rem_s then
                    cur_s = mem64[stack + frame.seq_el + asn1.Asn1Elem.val_ptr]
                    rem_s = mem64[stack + frame.seq_el + asn1.Asn1Elem.val_len]

                    a0 = cur_s
                    a1 = rem_s
                    a2 = asn1.ASN1_INT
                    addr_stack @a3, frame.r_el
                    invoke asn1.asn1_expect_tag
                    if rv0 ~= 0 then
                        t0 = mem64[stack + frame.r_el + asn1.Asn1Elem.total_len]
                        cur_s += t0
                        rem_s -= t0

                        a0 = cur_s
                        a1 = rem_s
                        a2 = asn1.ASN1_INT
                        addr_stack @a3, frame.s_el
                        invoke asn1.asn1_expect_tag
                        if rv0 ~= 0 then
                            t0 = mem64[stack + frame.s_el + asn1.Asn1Elem.total_len]
                            if t0 == rem_s then
                                // Zero sig96
                                addr_stack @a0, frame.sig96
                                t0 = 0
                                t1 = 0
                                while t1 <u 96 do
                                    mem64[a0 + t1] = t0
                                    t1 += 8
                                end

                                // Read r -> right-aligned sig96[0..48) (up to 49B DER int with canonical 0x00)
                                addr_stack @a0, frame.r_el
                                addr_stack @a1, frame.tmp48
                                a2 = 48
                                invoke asn1.asn1_read_uint_bytes
                                if rv1 ~= 0 then
                                    if rv0 >=u 1 then
                                        rem_s = rv0
                                        t0 = 48
                                        t0 -= rem_s
                                        addr_stack @a0, frame.sig96
                                        a0 += t0
                                        addr_stack @a1, frame.tmp48
                                        a2 = rem_s
                                        invoke tls13_memcpy

                                        // Read s -> right-aligned sig96[48..96)
                                        addr_stack @a0, frame.s_el
                                        addr_stack @a1, frame.tmp48
                                        a2 = 48
                                        invoke asn1.asn1_read_uint_bytes
                                        if rv1 ~= 0 then
                                            if rv0 >=u 1 then
                                                rem_s = rv0
                                                t0 = 96
                                                t0 -= rem_s
                                                addr_stack @a0, frame.sig96
                                                a0 += t0
                                                addr_stack @a1, frame.tmp48
                                                a2 = rem_s
                                                invoke tls13_memcpy

                                                // Hash 130-byte msg with SHA-384 and verify ECDSA P-384
                                                a0 = msg_s
                                                a1 = 130
                                                addr_stack @a2, frame.hash48
                                                invoke sha512.sha384_hash

                                                a0 = pub_s
                                                addr_stack @a1, frame.hash48
                                                addr_stack @a2, frame.sig96
                                                invoke p384.p384_ecdsa_verify
                                                ok_s = rv0
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            rv0 = ok_s
        end
        ret
    end

// ---- Public: tls13_client_init(conn: *Tls13Conn, cfg: *const Tls13ClientCfg): bool ----
align 16
tls13_client_init:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let conn_s @ abi.s0, cfg_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            conn_s = a0
            cfg_s = a1
            rv = 0
            if conn_s ~= 0 then
                if cfg_s ~= 0 then
                    t0 = mem64[cfg_s + Tls13ClientCfg.seed32]
                    if t0 ~= 0 then
                        // Fail closed if SNI / expected hostname is missing or exceeds RFC 6066 253B limit
                        t0 = mem64[cfg_s + Tls13ClientCfg.sni_ptr]
                        t1 = mem64[cfg_s + Tls13ClientCfg.sni_len]
                        if t0 ~= 0 then
                            if t1 ~= 0 then
                                if t1 <=u 253 then
                                    // Zero header fields up to peer_leaf_der (896 bytes)
                                    t0 = 0
                                    t1 = 0
                                    while t1 <u Tls13Conn.peer_leaf_der do
                                        mem64[conn_s + t1] = t0
                                        t1 += 8
                                    end

                                    t0 = TLS_ROLE_CLIENT
                                    mem32[conn_s + Tls13Conn.role] = t0:32
                                    t0 = TLS_ST_INIT
                                    mem32[conn_s + Tls13Conn.state] = t0:32
                                    mem64[conn_s + Tls13Conn.cfg_ptr] = cfg_s

                                    // Init CSPRNG
                                    a0 = conn_s
                                    a0 += Tls13Conn.rng
                                    a1 = mem64[cfg_s + Tls13ClientCfg.seed32]
                                    invoke csprng.csprng_init

                                    // Init transcript SHA-256 & key schedule
                                    a0 = conn_s
                                    a0 += Tls13Conn.hs_hash
                                    invoke sha.sha256_init

                                    a0 = conn_s
                                    a0 += Tls13Conn.ks
                                    invoke rec.tls13_ks_init

                                    // Generate ephemeral X25519 keypair
                                    a0 = conn_s
                                    a0 += Tls13Conn.rng
                                    a1 = conn_s
                                    a1 += Tls13Conn.e_priv
                                    a2 = 32
                                    invoke csprng.csprng_fill

                                    a0 = conn_s
                                    a0 += Tls13Conn.e_pub
                                    a1 = conn_s
                                    a1 += Tls13Conn.e_priv
                                    invoke x25519.x25519_base
                                end
                            end
                        end
                    end
                end
            end
        end
        ret
    end

// ---- Public: tls13_server_init(conn: *Tls13Conn, cfg: *const Tls13ServerCfg): bool ----
align 16
tls13_server_init:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let conn_s @ abi.s0, cfg_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            conn_s = a0
            cfg_s = a1
            rv = 0
            if conn_s ~= 0 then
                if cfg_s ~= 0 then
                    t0 = mem64[cfg_s + Tls13ServerCfg.seed32]
                    if t0 ~= 0 then
                        t0 = mem64[cfg_s + Tls13ServerCfg.cert_der]
                        if t0 ~= 0 then
                            // Zero header fields up to peer_leaf_der (896 bytes)
                            t0 = 0
                            t1 = 0
                            while t1 <u Tls13Conn.peer_leaf_der do
                                mem64[conn_s + t1] = t0
                                t1 += 8
                            end

                            t0 = TLS_ROLE_SERVER
                            mem32[conn_s + Tls13Conn.role] = t0:32
                            t0 = TLS_ST_WAIT_CH
                            mem32[conn_s + Tls13Conn.state] = t0:32
                            mem64[conn_s + Tls13Conn.cfg_ptr] = cfg_s

                            // Init CSPRNG
                            a0 = conn_s
                            a0 += Tls13Conn.rng
                            a1 = mem64[cfg_s + Tls13ServerCfg.seed32]
                            invoke csprng.csprng_init

                            // Init transcript SHA-256 & key schedule
                            a0 = conn_s
                            a0 += Tls13Conn.hs_hash
                            invoke sha.sha256_init

                            a0 = conn_s
                            a0 += Tls13Conn.ks
                            invoke rec.tls13_ks_init

                            // Generate ephemeral X25519 keypair
                            a0 = conn_s
                            a0 += Tls13Conn.rng
                            a1 = conn_s
                            a1 += Tls13Conn.e_priv
                            a2 = 32
                            invoke csprng.csprng_fill

                            a0 = conn_s
                            a0 += Tls13Conn.e_pub
                            a1 = conn_s
                            a1 += Tls13Conn.e_priv
                            invoke x25519.x25519_base
                        end
                    end
                end
            end
        end
        ret
    end

// ---- Public: tls13_client_start(conn: *Tls13Conn, out: *u8, out_cap: usize): (usize, bool) ----
// Emits RFC 8446 ClientHello TLS record into out, updates transcript hash, transitions to WAIT_SH.
align 16
tls13_client_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let conn_s @ abi.s0, out_s @ abi.s1, pos_s @ abi.s2
        let cfg_s @ abi.s3, ext_pos_s @ abi.s4, ok_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            conn_s = a0
            out_s = a1
            ok_s = 0
            pos_s = 0

            // Require client in INIT state, valid non-empty SNI (1..253B), and out_cap >= 512
            t0 = mem32[conn_s + Tls13Conn.role]
            t1 = mem32[conn_s + Tls13Conn.state]
            if t0 == TLS_ROLE_CLIENT then
                if t1 == TLS_ST_INIT then
                    if a2 >=u 512 then
                        cfg_s = mem64[conn_s + Tls13Conn.cfg_ptr]
                        t0 = mem64[cfg_s + Tls13ClientCfg.sni_ptr]
                        t1 = mem64[cfg_s + Tls13ClientCfg.sni_len]
                        if t0 ~= 0 then
                            if t1 >=u 1 then
                                if t1 <=u 253 then
                                    ok_s = 1
                                end
                            end
                        end
                    end
                end
            end

            if ok_s ~= 0 then
                        ok_s = 0

                        // Outer TLS record header (5B): 0x16, 0x03, 0x01, len16 (patched later)
                        t0 = TLS_CT_HANDSHAKE
                        mem8[out_s + 0] = t0
                        t0 = 0x03
                        mem8[out_s + 1] = t0
                        t0 = 0x01
                        mem8[out_s + 2] = t0

                        // Handshake header (4B): 0x01, len24 (patched later)
                        t0 = TLS_HS_CLIENT_HELLO
                        mem8[out_s + 5] = t0

                        // legacy_version = 0x0303
                        t0 = 0x03
                        mem8[out_s + 9] = t0
                        mem8[out_s + 10] = t0

                        // random (32B)
                        a0 = conn_s
                        a0 += Tls13Conn.rng
                        a1 = out_s
                        a1 += 11
                        a2 = 32
                        invoke csprng.csprng_fill

                        // legacy_session_id (32B for RFC 8446 middlebox compat)
                        t0 = 32
                        mem8[out_s + 43] = t0
                        mem32[conn_s + Tls13Conn.client_sid_len] = t0:32
                        a0 = conn_s
                        a0 += Tls13Conn.rng
                        a1 = conn_s
                        a1 += Tls13Conn.client_sid
                        a2 = 32
                        invoke csprng.csprng_fill

                        a0 = out_s
                        a0 += 44
                        a1 = conn_s
                        a1 += Tls13Conn.client_sid
                        a2 = 32
                        invoke tls13_memcpy

                        pos_s = 76

                        // cipher_suites
                        t0 = mem32[cfg_s + Tls13ClientCfg.cipher_pref]
                        t1 = TLS_AES_128_GCM_SHA256
                        if t0 == t1 then
                            t1 = 0x00
                            mem8[out_s + pos_s] = t1
                            pos_s += 1
                            t1 = 0x02
                            mem8[out_s + pos_s] = t1
                            pos_s += 1
                            t1 = 0x13
                            mem8[out_s + pos_s] = t1
                            pos_s += 1
                            t1 = 0x01
                            mem8[out_s + pos_s] = t1
                            pos_s += 1
                        else
                            t1 = TLS_CHACHA20_POLY1305_SHA256
                            if t0 == t1 then
                                t1 = 0x00
                                mem8[out_s + pos_s] = t1
                                pos_s += 1
                                t1 = 0x02
                                mem8[out_s + pos_s] = t1
                                pos_s += 1
                                t1 = 0x13
                                mem8[out_s + pos_s] = t1
                                pos_s += 1
                                t1 = 0x03
                                mem8[out_s + pos_s] = t1
                                pos_s += 1
                            else
                                // Advertise both 0x1301 and 0x1303
                                t1 = 0x00
                                mem8[out_s + pos_s] = t1
                                pos_s += 1
                                t1 = 0x04
                                mem8[out_s + pos_s] = t1
                                pos_s += 1
                                t1 = 0x13
                                mem8[out_s + pos_s] = t1
                                pos_s += 1
                                t1 = 0x01
                                mem8[out_s + pos_s] = t1
                                pos_s += 1
                                t1 = 0x13
                                mem8[out_s + pos_s] = t1
                                pos_s += 1
                                t1 = 0x03
                                mem8[out_s + pos_s] = t1
                                pos_s += 1
                            end
                        end

                        // legacy_compression_methods: 0x01, 0x00
                        t0 = 0x01
                        mem8[out_s + pos_s] = t0
                        pos_s += 1
                        t0 = 0x00
                        mem8[out_s + pos_s] = t0
                        pos_s += 1

                        // Reserve 2 bytes for extensions total length
                        ext_pos_s = pos_s
                        pos_s += 2

                        // 1. Optional SNI extension (0x0000)
                        t0 = mem64[cfg_s + Tls13ClientCfg.sni_len]
                        if t0 ~= 0 then
                            if t0 <=u 253 then
                                // ext_type = 0x0000
                                t1 = 0
                                mem8[out_s + pos_s] = t1
                                pos_s += 1
                                mem8[out_s + pos_s] = t1
                                pos_s += 1
                                // ext_len = sni_len + 5
                                t1 = t0
                                t1 += 5
                                a0 = t1
                                a0 >>= 8
                                mem8[out_s + pos_s] = a0
                                pos_s += 1
                                mem8[out_s + pos_s] = t1
                                pos_s += 1
                                // list_len = sni_len + 3
                                t1 = t0
                                t1 += 3
                                a0 = t1
                                a0 >>= 8
                                mem8[out_s + pos_s] = a0
                                pos_s += 1
                                mem8[out_s + pos_s] = t1
                                pos_s += 1
                                // name_type = 0 (host_name)
                                t1 = 0
                                mem8[out_s + pos_s] = t1
                                pos_s += 1
                                // host_name_len = sni_len
                                a0 = t0
                                a0 >>= 8
                                mem8[out_s + pos_s] = a0
                                pos_s += 1
                                mem8[out_s + pos_s] = t0
                                pos_s += 1
                                // host_name bytes
                                a0 = out_s
                                a0 += pos_s
                                a1 = mem64[cfg_s + Tls13ClientCfg.sni_ptr]
                                a2 = t0
                                invoke tls13_memcpy
                                t0 = mem64[cfg_s + Tls13ClientCfg.sni_len]
                                pos_s += t0
                            end
                        end

                        // 2..4. Static extensions: supported_groups, signature_algorithms, supported_versions (33B)
                        a0 = out_s
                        a0 += pos_s
                        addr.near @a1, tls13_ch_static_exts
                        a2 = 33
                        invoke tls13_memcpy
                        pos_s += 33

                        // 5. key_share extension (0x0033): 10B header + 32B x25519 pubkey
                        t0 = 0x00
                        mem8[out_s + pos_s] = t0
                        pos_s += 1
                        t0 = 0x33
                        mem8[out_s + pos_s] = t0
                        pos_s += 1
                        t0 = 0x00
                        mem8[out_s + pos_s] = t0
                        pos_s += 1
                        t0 = 0x26
                        mem8[out_s + pos_s] = t0
                        pos_s += 1
                        t0 = 0x00
                        mem8[out_s + pos_s] = t0
                        pos_s += 1
                        t0 = 0x24
                        mem8[out_s + pos_s] = t0
                        pos_s += 1
                        t0 = 0x00
                        mem8[out_s + pos_s] = t0
                        pos_s += 1
                        t0 = 0x1d
                        mem8[out_s + pos_s] = t0
                        pos_s += 1
                        t0 = 0x00
                        mem8[out_s + pos_s] = t0
                        pos_s += 1
                        t0 = 0x20
                        mem8[out_s + pos_s] = t0
                        pos_s += 1

                        a0 = out_s
                        a0 += pos_s
                        a1 = conn_s
                        a1 += Tls13Conn.e_pub
                        a2 = 32
                        invoke tls13_memcpy
                        pos_s += 32

                        // Patch extensions length at ext_pos_s
                        t0 = pos_s
                        t0 -= ext_pos_s
                        t0 -= 2
                        t1 = t0
                        t1 >>= 8
                        mem8[out_s + ext_pos_s] = t1
                        ext_pos_s += 1
                        mem8[out_s + ext_pos_s] = t0

                        // Patch handshake body length (be24 at out_s + 6..8)
                        t0 = pos_s
                        t0 -= 9
                        t1 = t0
                        t1 >>= 16
                        mem8[out_s + 6] = t1
                        t1 = t0
                        t1 >>= 8
                        mem8[out_s + 7] = t1
                        mem8[out_s + 8] = t0

                        // Patch record length (be16 at out_s + 3..4)
                        t0 = pos_s
                        t0 -= 5
                        t1 = t0
                        t1 >>= 8
                        mem8[out_s + 3] = t1
                        mem8[out_s + 4] = t0

                        // Update transcript hash with ClientHello handshake message (out_s + 5, pos_s - 5)
                        a0 = conn_s
                        a0 += Tls13Conn.hs_hash
                        a1 = out_s
                        a1 += 5
                        a2 = pos_s
                        a2 -= 5
                        invoke sha.sha256_update

                        t0 = TLS_ST_WAIT_SH
                        mem32[conn_s + Tls13Conn.state] = t0:32
                        ok_s = 1
            end

            rv0 = pos_s
            rv1 = ok_s
        end
        ret
    end

// ---- Internal: tls13_client_handle_sh(conn, hs_msg, hs_len) -> bool ----
// Parses ServerHello (full handshake msg including 4B header), runs X25519 ECDH,
// derives handshake secrets & activates encrypted rx/tx.
align 16
tls13_client_handle_sh:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let conn_s @ abi.s0, msg_s @ abi.s1, mlen_s @ abi.s2
        let pos_s @ abi.s3, peer_pub_s @ abi.s4, flags_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(shared32: u8[32], sh_hash: u8[32], ext_end: u64, cipher_v: u64), align 16
            conn_s = a0
            msg_s = a1
            mlen_s = a2
            peer_pub_s = 0
            flags_s = 0             // bit0 = got supported_versions 0x0304, bit1 = got x25519 key_share

            // Minimum ServerHello: 4(hdr) + 2(ver) + 32(rand) + 1(sid_len) + 2(cs) + 1(comp) + 2(ext_len) = 44
            rv = 0
            if mlen_s >=u 44 then
                // Check legacy_version == 0x0303
                t0 = mem8[msg_s + 4]
                t1 = mem8[msg_s + 5]
                if t0 == 0x03 then
                    if t1 == 0x03 then
                        // Reject HelloRetryRequest sentinel random
                        a0 = msg_s
                        a0 += 6
                        addr.near @a1, tls13_hrr_random
                        a2 = 32
                        invoke tls13_ct_eq
                        if rv == 0 then
                            // legacy_session_id_echo
                            t0 = mem8[msg_s + 38]
                            if t0 <=u 32 then
                                pos_s = 39
                                pos_s += t0
                                t1 = pos_s
                                t1 += 5
                                if t1 <=u mlen_s then
                                    // cipher_suite (be16)
                                    t0 = mem8[msg_s + pos_s]
                                    t0 <<= 8
                                    pos_s += 1
                                    t1 = mem8[msg_s + pos_s]
                                    t0 |= t1
                                    pos_s += 1
                                    mem64[stack + frame.cipher_v] = t0

                                    // Check supported cipher & client cipher_pref
                                    a0 = 0
                                    t1 = TLS_AES_128_GCM_SHA256
                                    if t0 == t1 then
                                        a0 = 1
                                    else
                                        t1 = TLS_CHACHA20_POLY1305_SHA256
                                        if t0 == t1 then
                                            a0 = 1
                                        end
                                    end
                                    a1 = mem64[conn_s + Tls13Conn.cfg_ptr]
                                    a2 = mem32[a1 + Tls13ClientCfg.cipher_pref]
                                    if a2 ~= 0 then
                                        if a2 ~= t0 then
                                            a0 = 0
                                        end
                                    end

                                    // legacy_compression_method must be 0
                                    t1 = mem8[msg_s + pos_s]
                                    pos_s += 1
                                    if t1 ~= 0 then
                                        a0 = 0
                                    end

                                    if a0 ~= 0 then
                                        // Extensions length (be16)
                                        t0 = mem8[msg_s + pos_s]
                                        t0 <<= 8
                                        pos_s += 1
                                        t1 = mem8[msg_s + pos_s]
                                        t0 |= t1
                                        pos_s += 1
                                        t1 = pos_s
                                        t1 += t0
                                        if t1 == mlen_s then
                                            mem64[stack + frame.ext_end] = t1

                                            // Parse ServerHello extensions
                                            while pos_s <u t1 do
                                                a0 = pos_s
                                                a0 += 4
                                                if a0 >u t1 then
                                                    flags_s = 0
                                                    break
                                                end
                                                a1 = mem8[msg_s + pos_s]
                                                a1 <<= 8
                                                pos_s += 1
                                                a2 = mem8[msg_s + pos_s]
                                                a1 |= a2
                                                pos_s += 1          // a1 = ext_type

                                                a2 = mem8[msg_s + pos_s]
                                                a2 <<= 8
                                                pos_s += 1
                                                a3 = mem8[msg_s + pos_s]
                                                a2 |= a3
                                                pos_s += 1          // a2 = ext_len

                                                a0 = pos_s
                                                a0 += a2
                                                if a0 >u t1 then
                                                    flags_s = 0
                                                    break
                                                end

                                                if a1 == TLS_EXT_SUPPORTED_VERSIONS then
                                                    if a2 == 2 then
                                                        a3 = mem8[msg_s + pos_s]
                                                        if a3 == 0x03 then
                                                            a3 = pos_s
                                                            a3 += 1
                                                            a3 = mem8[msg_s + a3]
                                                            if a3 == 0x04 then
                                                                flags_s |= 1
                                                            end
                                                        end
                                                    end
                                                else
                                                    if a1 == TLS_EXT_KEY_SHARE then
                                                        if a2 == 36 then
                                                            // group == 0x001D, key_len == 0x0020
                                                            a3 = mem8[msg_s + pos_s]
                                                            a3 <<= 8
                                                            t0 = pos_s
                                                            t0 += 1
                                                            t0 = mem8[msg_s + t0]
                                                            a3 |= t0
                                                            if a3 == TLS_GROUP_X25519 then
                                                                a3 = pos_s
                                                                a3 += 2
                                                                t0 = mem8[msg_s + a3]
                                                                t0 <<= 8
                                                                a3 += 1
                                                                a3 = mem8[msg_s + a3]
                                                                t0 |= a3
                                                                if t0 == 32 then
                                                                    peer_pub_s = msg_s
                                                                    peer_pub_s += pos_s
                                                                    peer_pub_s += 4
                                                                    flags_s |= 2
                                                                end
                                                            end
                                                        end
                                                    end
                                                end

                                                pos_s += a2
                                                t1 = mem64[stack + frame.ext_end]
                                            end

                                            if flags_s == 3 then
                                                // Hash ServerHello into transcript
                                                a0 = conn_s
                                                a0 += Tls13Conn.hs_hash
                                                a1 = msg_s
                                                a2 = mlen_s
                                                invoke sha.sha256_update

                                                // Compute X25519 shared secret
                                                addr_stack @a0, frame.shared32
                                                a1 = conn_s
                                                a1 += Tls13Conn.e_priv
                                                a2 = peer_pub_s
                                                invoke x25519.x25519_scalarmult
                                                if rv ~= 0 then
                                                    // Derive handshake traffic secrets
                                                    a0 = conn_s
                                                    addr_stack @a1, frame.sh_hash
                                                    invoke tls13_transcript_digest

                                                    a0 = conn_s
                                                    a0 += Tls13Conn.ks
                                                    addr_stack @a1, frame.shared32
                                                    a2 = 32
                                                    addr_stack @a3, frame.sh_hash
                                                    invoke rec.tls13_ks_derive_handshake
                                                    if rv ~= 0 then
                                                        t0 = mem64[stack + frame.cipher_v]
                                                        mem32[conn_s + Tls13Conn.cipher] = t0:32

                                                        // Client rx = s_hs_secret, tx = c_hs_secret
                                                        a0 = conn_s
                                                        a0 += Tls13Conn.rx
                                                        a1 = t0
                                                        a2 = conn_s
                                                        a2 += Tls13Conn.ks
                                                        a2 += rec.Tls13KeySched.s_hs_secret
                                                        invoke rec.tls13_traffic_init
                                                        if rv ~= 0 then
                                                            a0 = conn_s
                                                            a0 += Tls13Conn.tx
                                                            a1 = mem32[conn_s + Tls13Conn.cipher]
                                                            a2 = conn_s
                                                            a2 += Tls13Conn.ks
                                                            a2 += rec.Tls13KeySched.c_hs_secret
                                                            invoke rec.tls13_traffic_init
                                                            if rv ~= 0 then
                                                                t0 = TLS_ST_WAIT_EE
                                                                mem32[conn_s + Tls13Conn.state] = t0:32
                                                                rv = 1
                                                            end
                                                        end
                                                    end
                                                end

                                                // Scrub shared32 on stack
                                                t0 = 0
                                                mem64[stack + frame.shared32 + 0] = t0
                                                mem64[stack + frame.shared32 + 8] = t0
                                                mem64[stack + frame.shared32 + 16] = t0
                                                mem64[stack + frame.shared32 + 24] = t0
                                            else
                                                rv = 0
                                            end
                                        else
                                            rv = 0
                                        end
                                    else
                                        rv = 0
                                    end
                                else
                                    rv = 0
                                end
                            else
                                rv = 0
                            end
                        else
                            rv = 0
                        end
                    end
                end
            end
        end
        ret
    end

// ---- Internal: tls13_client_handle_cert(conn, msg, mlen) -> bool ----
// Parses RFC 8446 Certificate message, copies leaf DER into conn.peer_leaf_der,
// parses conn.peer_cert, and verifies full X.509 chain + validity + hostname.
align 16
tls13_client_handle_cert:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let conn_s @ abi.s0, msg_s @ abi.s1, mlen_s @ abi.s2
        let pos_s @ abi.s3, count_s @ abi.s4, ok_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(ders: u64[8], lens: u64[8], vreq: x509.X509VerifyReq, list_end: u64), align 16
            conn_s = a0
            msg_s = a1
            mlen_s = a2
            ok_s = 0

            // Hash Certificate message into transcript & snapshot cert_hash
            a0 = conn_s
            a0 += Tls13Conn.hs_hash
            a1 = msg_s
            a2 = mlen_s
            invoke sha.sha256_update

            a0 = conn_s
            a1 = conn_s
            a1 += Tls13Conn.cert_hash
            invoke tls13_transcript_digest

            // Minimum: 4(hdr) + 1(ctx_len) + 3(list_len) = 8
            if mlen_s >=u 8 then
                t0 = mem8[msg_s + 4]
                if t0 == 0 then
                    // list_len (be24 at msg_s + 5..7)
                    t0 = mem8[msg_s + 5]
                    t0 <<= 16
                    t1 = mem8[msg_s + 6]
                    t1 <<= 8
                    t0 |= t1
                    t1 = mem8[msg_s + 7]
                    t0 |= t1

                    t1 = t0
                    t1 += 8
                    if t1 == mlen_s then
                        mem64[stack + frame.list_end] = t1
                        pos_s = 8
                        count_s = 0
                        ok_s = 1

                        while pos_s <u t1 do
                            if count_s >=u 8 then
                                ok_s = 0
                                break
                            end
                            a0 = pos_s
                            a0 += 3
                            if a0 >u t1 then
                                ok_s = 0
                                break
                            end
                            // cert_data len (be24)
                            a1 = mem8[msg_s + pos_s]
                            a1 <<= 16
                            pos_s += 1
                            a2 = mem8[msg_s + pos_s]
                            a2 <<= 8
                            a1 |= a2
                            pos_s += 1
                            a2 = mem8[msg_s + pos_s]
                            a1 |= a2
                            pos_s += 1

                            if a1 == 0 then
                                ok_s = 0
                                break
                            end
                            a0 = pos_s
                            a0 += a1
                            a0 += 2
                            if a0 >u t1 then
                                ok_s = 0
                                break
                            end

                            // Store ptr & len into ders[count_s], lens[count_s]
                            a2 = msg_s
                            a2 += pos_s
                            addr_stack @a0, frame.ders
                            mem64[a0 + count_s * 8] = a2
                            addr_stack @a0, frame.lens
                            mem64[a0 + count_s * 8] = a1
                            count_s += 1

                            // Skip cert_data + extensions
                            pos_s += a1
                            a1 = mem8[msg_s + pos_s]
                            a1 <<= 8
                            pos_s += 1
                            a2 = mem8[msg_s + pos_s]
                            a1 |= a2
                            pos_s += 1
                            a0 = pos_s
                            a0 += a1
                            if a0 >u t1 then
                                ok_s = 0
                                break
                            end
                            pos_s = a0
                        end

                        if ok_s ~= 0 then
                            if count_s >=u 1 then
                                // Copy leaf DER into conn.peer_leaf_der (must fit in 4096B)
                                a2 = mem64[stack + frame.lens + 0]
                                t0 = TLS_LEAF_DER_CAP
                                if a2 <=u t0 then
                                    a0 = conn_s
                                    a0 += Tls13Conn.peer_leaf_der
                                    a1 = mem64[stack + frame.ders + 0]
                                    invoke tls13_memcpy

                                    // Parse leaf cert from persistent conn.peer_leaf_der
                                    a0 = conn_s
                                    a0 += Tls13Conn.peer_leaf_der
                                    a1 = mem64[stack + frame.lens + 0]
                                    a2 = conn_s
                                    a2 += Tls13Conn.peer_cert
                                    invoke x509.x509_parse
                                    if rv ~= 0 then
                                        // Verify full chain + validity + hostname
                                        t1 = mem64[conn_s + Tls13Conn.cfg_ptr]
                                        addr_stack @t0, frame.ders
                                        mem64[stack + frame.vreq + x509.X509VerifyReq.chain_ders] = t0
                                        addr_stack @t0, frame.lens
                                        mem64[stack + frame.vreq + x509.X509VerifyReq.chain_lens] = t0
                                        mem64[stack + frame.vreq + x509.X509VerifyReq.chain_count] = count_s
                                        t0 = mem64[t1 + Tls13ClientCfg.roots_ders]
                                        mem64[stack + frame.vreq + x509.X509VerifyReq.root_ders] = t0
                                        t0 = mem64[t1 + Tls13ClientCfg.roots_lens]
                                        mem64[stack + frame.vreq + x509.X509VerifyReq.root_lens] = t0
                                        t0 = mem64[t1 + Tls13ClientCfg.roots_count]
                                        mem64[stack + frame.vreq + x509.X509VerifyReq.root_count] = t0
                                        t0 = mem64[t1 + Tls13ClientCfg.now_unix]
                                        mem64[stack + frame.vreq + x509.X509VerifyReq.now_unix] = t0
                                        t0 = mem64[t1 + Tls13ClientCfg.sni_ptr]
                                        mem64[stack + frame.vreq + x509.X509VerifyReq.host] = t0
                                        t0 = mem64[t1 + Tls13ClientCfg.sni_len]
                                        mem64[stack + frame.vreq + x509.X509VerifyReq.host_len] = t0
                                        t0 = 0
                                        mem64[stack + frame.vreq + x509.X509VerifyReq.flags] = t0

                                        addr_stack @a0, frame.vreq
                                        invoke x509.x509_verify_chain
                                        if rv ~= 0 then
                                            t0 = TLS_ST_WAIT_CV
                                            mem32[conn_s + Tls13Conn.state] = t0:32
                                            ok_s = 1
                                        else
                                            ok_s = 0
                                        end
                                    else
                                        ok_s = 0
                                    end
                                else
                                    ok_s = 0
                                end
                            else
                                ok_s = 0
                            end
                        end
                    end
                end
            end
            rv = ok_s
        end
        ret
    end

// ---- Internal: tls13_client_handle_cv(conn, msg, mlen) -> bool ----
// Verifies RFC 8446 §4.4.3 CertificateVerify signature over 130-byte server context.
align 16
tls13_client_handle_cv:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let conn_s @ abi.s0, msg_s @ abi.s1, mlen_s @ abi.s2
        let alg_s @ abi.s3, sig_len_s @ abi.s4, ok_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(msg130: u8[136], rp: rsa.RsaVerifyParams), align 16
            conn_s = a0
            msg_s = a1
            mlen_s = a2
            ok_s = 0

            // Minimum: 4(hdr) + 2(alg) + 2(sig_len) = 8
            if mlen_s >=u 8 then
                alg_s = mem8[msg_s + 4]
                alg_s <<= 8
                t0 = mem8[msg_s + 5]
                alg_s |= t0

                sig_len_s = mem8[msg_s + 6]
                sig_len_s <<= 8
                t0 = mem8[msg_s + 7]
                sig_len_s |= t0

                t0 = sig_len_s
                t0 += 8
                if t0 == mlen_s then
                    // Build 130-byte signing input from conn.cert_hash
                    addr_stack @a0, frame.msg130
                    a1 = conn_s
                    a1 += Tls13Conn.cert_hash
                    invoke tls13_build_cv_input

                    t0 = mem32[conn_s + Tls13Conn.peer_cert + x509.X509Cert.key_type]

                    if alg_s == TLS_SIG_ECDSA_SECP256R1_SHA256 then
                        if t0 == x509.X509_KEY_P256 then
                            t1 = mem64[conn_s + Tls13Conn.peer_cert + x509.X509Cert.pub_len]
                            if t1 == 65 then
                                a0 = mem64[conn_s + Tls13Conn.peer_cert + x509.X509Cert.pub_ptr]
                                addr_stack @a1, frame.msg130
                                a2 = msg_s
                                a2 += 8
                                a3 = sig_len_s
                                invoke tls13_verify_ecdsa_der
                                ok_s = rv
                            end
                        end
                    else
                        if alg_s == TLS_SIG_ECDSA_SECP384R1_SHA384 then
                            if t0 == x509.X509_KEY_P384 then
                                t1 = mem64[conn_s + Tls13Conn.peer_cert + x509.X509Cert.pub_len]
                                if t1 == 97 then
                                    a0 = mem64[conn_s + Tls13Conn.peer_cert + x509.X509Cert.pub_ptr]
                                    addr_stack @a1, frame.msg130
                                    a2 = msg_s
                                    a2 += 8
                                    a3 = sig_len_s
                                    invoke tls13_verify_ecdsa_p384_der
                                    ok_s = rv
                                end
                            end
                        else
                            if alg_s == TLS_SIG_ED25519 then
                                if t0 == x509.X509_KEY_ED25519 then
                                    if sig_len_s == 64 then
                                        a0 = msg_s
                                        a0 += 8
                                        addr_stack @a1, frame.msg130
                                        a2 = 130
                                        a3 = mem64[conn_s + Tls13Conn.peer_cert + x509.X509Cert.pub_ptr]
                                        invoke ed25519.ed25519_verify
                                        ok_s = rv
                                    end
                                end
                            else
                                if t0 == x509.X509_KEY_RSA then
                                    t1 = mem64[conn_s + Tls13Conn.peer_cert + x509.X509Cert.pub_ptr]
                                    mem64[stack + frame.rp + rsa.RsaVerifyParams.mod_n] = t1
                                    t1 = mem64[conn_s + Tls13Conn.peer_cert + x509.X509Cert.pub_len]
                                    mem64[stack + frame.rp + rsa.RsaVerifyParams.mod_len] = t1
                                    t1 = mem64[conn_s + Tls13Conn.peer_cert + x509.X509Cert.rsa_exp]
                                    mem64[stack + frame.rp + rsa.RsaVerifyParams.exp_e] = t1
                                    t1 = msg_s
                                    t1 += 8
                                    mem64[stack + frame.rp + rsa.RsaVerifyParams.sig] = t1
                                    mem64[stack + frame.rp + rsa.RsaVerifyParams.sig_len] = sig_len_s
                                    addr_stack @t1, frame.msg130
                                    mem64[stack + frame.rp + rsa.RsaVerifyParams.msg] = t1
                                    t1 = 130
                                    mem64[stack + frame.rp + rsa.RsaVerifyParams.msg_len] = t1

                                    addr_stack @a0, frame.rp
                                    if alg_s == TLS_SIG_RSA_PSS_RSAE_SHA256 then
                                        invoke rsa.rsa_pss_verify_sha256
                                        ok_s = rv
                                    else
                                        if alg_s == TLS_SIG_RSA_PSS_RSAE_SHA384 then
                                            invoke rsa.rsa_pss_verify_sha384
                                            ok_s = rv
                                        else
                                            if alg_s == TLS_SIG_RSA_PSS_RSAE_SHA512 then
                                                invoke rsa.rsa_pss_verify_sha512
                                                ok_s = rv
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end

                    if ok_s ~= 0 then
                        // Hash CertificateVerify into transcript
                        a0 = conn_s
                        a0 += Tls13Conn.hs_hash
                        a1 = msg_s
                        a2 = mlen_s
                        invoke sha.sha256_update

                        t0 = TLS_ST_WAIT_SFIN
                        mem32[conn_s + Tls13Conn.state] = t0:32
                    end
                end
            end
            rv = ok_s
        end
        ret
    end

// ---- Internal: tls13_client_handle_sfin(conn, msg, mlen, io) -> bool ----
// Verifies server Finished, derives master/app keys, emits CCS + client Finished, switches to app keys.
align 16
tls13_client_handle_sfin:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let conn_s @ abi.s0, msg_s @ abi.s1, mlen_s @ abi.s2, io_s @ abi.s3, ok_s @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(thash: u8[32], exp_fin: u8[32], cfin_msg: u8[40]), align 16
            conn_s = a0
            msg_s = a1
            mlen_s = a2
            io_s = a3
            ok_s = 0

            if mlen_s == 36 then
                // Snapshot transcript before server Finished
                a0 = conn_s
                addr_stack @a1, frame.thash
                invoke tls13_transcript_digest

                a0 = conn_s
                a0 += Tls13Conn.ks
                a0 += rec.Tls13KeySched.s_hs_secret
                addr_stack @a1, frame.thash
                addr_stack @a2, frame.exp_fin
                invoke rec.tls13_finished_verify_data
                if rv0 ~= 0 then
                    addr_stack @a0, frame.exp_fin
                    a1 = msg_s
                    a1 += 4
                    a2 = 32
                    invoke tls13_ct_eq
                    if rv0 ~= 0 then
                        // Hash server Finished into transcript
                        a0 = conn_s
                        a0 += Tls13Conn.hs_hash
                        a1 = msg_s
                        a2 = 36
                        invoke sha.sha256_update

                        // Snapshot post-SF transcript
                        a0 = conn_s
                        addr_stack @a1, frame.thash
                        invoke tls13_transcript_digest

                        // Derive master + app secrets
                        a0 = conn_s
                        a0 += Tls13Conn.ks
                        addr_stack @a1, frame.thash
                        invoke rec.tls13_ks_derive_master
                        if rv0 ~= 0 then
                            // Build client Finished message (36B)
                            t0 = TLS_HS_FINISHED
                            mem8[stack + frame.cfin_msg + 0] = t0
                            t0 = 0
                            mem8[stack + frame.cfin_msg + 1] = t0
                            mem8[stack + frame.cfin_msg + 2] = t0
                            t0 = 32
                            mem8[stack + frame.cfin_msg + 3] = t0

                            a0 = conn_s
                            a0 += Tls13Conn.ks
                            a0 += rec.Tls13KeySched.c_hs_secret
                            addr_stack @a1, frame.thash
                            addr_stack @a2, frame.cfin_msg + 4
                            invoke rec.tls13_finished_verify_data
                            if rv0 ~= 0 then
                                // Check io.tx_buf has room for 6B CCS + 58B encrypted Finished = 64B
                                t0 = mem64[io_s + Tls13Io.tx_len]
                                t1 = mem64[io_s + Tls13Io.tx_cap]
                                a0 = t0
                                a0 += 64
                                if a0 <=u t1 then
                                    // Emit dummy CCS (6B)
                                    a0 = mem64[io_s + Tls13Io.tx_buf]
                                    a0 += t0
                                    addr.near @a1, tls13_dummy_ccs
                                    a2 = 6
                                    invoke tls13_memcpy

                                    t0 = mem64[io_s + Tls13Io.tx_len]
                                    t0 += 6
                                    mem64[io_s + Tls13Io.tx_len] = t0

                                    // Seal client Finished with client handshake key
                                    a0 = conn_s
                                    a0 += Tls13Conn.tx
                                    a1 = TLS_CT_HANDSHAKE
                                    addr_stack @a2, frame.cfin_msg
                                    a3 = 36
                                    a4 = mem64[io_s + Tls13Io.tx_buf]
                                    a4 += t0
                                    a5 = mem64[io_s + Tls13Io.tx_cap]
                                    a5 -= t0
                                    invoke rec.tls13_record_seal
                                    if rv1 ~= 0 then
                                        t0 = mem64[io_s + Tls13Io.tx_len]
                                        t0 += rv0
                                        mem64[io_s + Tls13Io.tx_len] = t0

                                        // Switch rx -> s_ap_secret, tx -> c_ap_secret
                                        a0 = conn_s
                                        a0 += Tls13Conn.rx
                                        a1 = mem32[conn_s + Tls13Conn.cipher]
                                        a2 = conn_s
                                        a2 += Tls13Conn.ks
                                        a2 += rec.Tls13KeySched.s_ap_secret
                                        invoke rec.tls13_traffic_init
                                        if rv0 ~= 0 then
                                            a0 = conn_s
                                            a0 += Tls13Conn.tx
                                            a1 = mem32[conn_s + Tls13Conn.cipher]
                                            a2 = conn_s
                                            a2 += Tls13Conn.ks
                                            a2 += rec.Tls13KeySched.c_ap_secret
                                            invoke rec.tls13_traffic_init
                                            if rv0 ~= 0 then
                                                t0 = TLS_ST_ESTABLISHED
                                                mem32[conn_s + Tls13Conn.state] = t0:32
                                                ok_s = 1
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            rv0 = ok_s
        end
        ret
    end

// ---- Internal: tls13_server_handle_ch(conn, msg, mlen, io) -> bool ----
// Parses ClientHello, negotiates cipher & X25519, emits ServerHello + CCS + encrypted
// {EncryptedExtensions, Certificate, CertificateVerify, Finished}, transitions to WAIT_CFIN.
align 16
tls13_server_handle_ch:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let conn_s @ abi.s0, msg_s @ abi.s1, mlen_s @ abi.s2
        let io_s @ abi.s3, pos_s @ abi.s4, fl_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(shared32: u8[32], thash: u8[32], msg130: u8[136], sig_buf: u8[80], raw_sig: u8[64], k32: u8[32], peer_pub: u64, ext_end: u64, sel_cs: u64, fl_ptr: u64, fl_len: u64, ok: u64), align 16
            conn_s = a0
            msg_s = a1
            mlen_s = a2
            io_s = a3
            t0 = 0
            mem64[stack + frame.ok] = t0
            mem64[stack + frame.peer_pub] = t0
            mem64[stack + frame.sel_cs] = t0
            fl_s = 0                // bit0=ver13, bit1=x25519

            // Minimum ClientHello: 4(hdr) + 2(ver) + 32(rand) + 1(sid) + 2(cs_len) + 1(comp_len) + 2(ext_len) = 44
            if mlen_s >=u 44 then
                // Hash ClientHello into transcript
                a0 = conn_s
                a0 += Tls13Conn.hs_hash
                a1 = msg_s
                a2 = mlen_s
                invoke sha.sha256_update

                // Save legacy_session_id (0..32 bytes)
                t0 = mem8[msg_s + 38]
                if t0 <=u 32 then
                    mem32[conn_s + Tls13Conn.client_sid_len] = t0:32
                    if t0 ~= 0 then
                        a0 = conn_s
                        a0 += Tls13Conn.client_sid
                        a1 = msg_s
                        a1 += 39
                        a2 = t0
                        invoke tls13_memcpy
                    end
                    t0 = mem32[conn_s + Tls13Conn.client_sid_len]
                    pos_s = 39
                    pos_s += t0

                    // Parse cipher_suites (be16 len)
                    t1 = pos_s
                    t1 += 2
                    if t1 <=u mlen_s then
                        a0 = mem8[msg_s + pos_s]
                        a0 <<= 8
                        pos_s += 1
                        a1 = mem8[msg_s + pos_s]
                        a0 |= a1
                        pos_s += 1      // a0 = cs_len

                        t0 = pos_s
                        t0 += a0
                        if t0 <=u mlen_s then
                            a2 = mem64[conn_s + Tls13Conn.cfg_ptr]
                            a3 = mem32[a2 + Tls13ServerCfg.cipher_pref]
                            a4 = 0
                            while a4 <u a0 do
                                a1 = a4
                                a1 += 2
                                if a1 >u a0 then
                                    break
                                end
                                a5 = pos_s
                                a5 += a4
                                t0 = mem8[msg_s + a5]
                                t0 <<= 8
                                a5 += 1
                                t1 = mem8[msg_s + a5]
                                t0 |= t1
                                t1 = mem64[stack + frame.sel_cs]
                                if t1 == 0 then
                                    if a3 ~= 0 then
                                        if t0 == a3 then
                                            mem64[stack + frame.sel_cs] = t0
                                        end
                                    else
                                        t1 = TLS_AES_128_GCM_SHA256
                                        if t0 == t1 then
                                            mem64[stack + frame.sel_cs] = t0
                                        else
                                            t1 = TLS_CHACHA20_POLY1305_SHA256
                                            if t0 == t1 then
                                                mem64[stack + frame.sel_cs] = t0
                                            end
                                        end
                                    end
                                end
                                a4 += 2
                            end
                            pos_s += a0

                            // Skip legacy_compression_methods
                            t0 = pos_s
                            t0 += 1
                            if t0 <=u mlen_s then
                                a0 = mem8[msg_s + pos_s]
                                pos_s += 1
                                pos_s += a0

                                // Parse extensions (be16 len)
                                t0 = pos_s
                                t0 += 2
                                if t0 <=u mlen_s then
                                    a0 = mem8[msg_s + pos_s]
                                    a0 <<= 8
                                    pos_s += 1
                                    a1 = mem8[msg_s + pos_s]
                                    a0 |= a1
                                    pos_s += 1
                                    t1 = pos_s
                                    t1 += a0
                                    if t1 == mlen_s then
                                        mem64[stack + frame.ext_end] = t1
                                        while pos_s <u t1 do
                                            a0 = pos_s
                                            a0 += 4
                                            if a0 >u t1 then
                                                fl_s = 0
                                                break
                                            end
                                            a1 = mem8[msg_s + pos_s]
                                            a1 <<= 8
                                            pos_s += 1
                                            a2 = mem8[msg_s + pos_s]
                                            a1 |= a2
                                            pos_s += 1      // ext_type

                                            a2 = mem8[msg_s + pos_s]
                                            a2 <<= 8
                                            pos_s += 1
                                            a3 = mem8[msg_s + pos_s]
                                            a2 |= a3
                                            pos_s += 1      // ext_len

                                            a0 = pos_s
                                            a0 += a2
                                            if a0 >u t1 then
                                                fl_s = 0
                                                break
                                            end

                                            if a1 == TLS_EXT_SUPPORTED_VERSIONS then
                                                // 1B list len + pairs of 2B versions
                                                if a2 >=u 3 then
                                                    a3 = mem8[msg_s + pos_s]
                                                    a4 = 1
                                                    a5 = a3
                                                    a5 += 1
                                                    if a5 == a2 then
                                                        while a4 <u a2 do
                                                            t0 = pos_s
                                                            t0 += a4
                                                            a5 = mem8[msg_s + t0]
                                                            t0 += 1
                                                            t0 = mem8[msg_s + t0]
                                                            if a5 == 0x03 then
                                                                if t0 == 0x04 then
                                                                    fl_s |= 1
                                                                end
                                                            end
                                                            a4 += 2
                                                        end
                                                    end
                                                end
                                            else
                                                if a1 == TLS_EXT_KEY_SHARE then
                                                    // 2B client_shares len + entries { be16 group, be16 klen, bytes }
                                                    if a2 >=u 6 then
                                                        a3 = pos_s
                                                        a4 = mem8[msg_s + a3]
                                                        a4 <<= 8
                                                        a3 += 1
                                                        t0 = mem8[msg_s + a3]
                                                        a4 |= t0
                                                        a3 += 1
                                                        a5 = a3
                                                        a5 += a4
                                                        t0 = pos_s
                                                        t0 += a2
                                                        if a5 == t0 then
                                                            while a3 <u a5 do
                                                                t0 = a3
                                                                t0 += 4
                                                                if t0 >u a5 then
                                                                    break
                                                                end
                                                                a0 = mem8[msg_s + a3]
                                                                a0 <<= 8
                                                                a3 += 1
                                                                t0 = mem8[msg_s + a3]
                                                                a0 |= t0
                                                                a3 += 1     // group

                                                                t1 = mem8[msg_s + a3]
                                                                t1 <<= 8
                                                                a3 += 1
                                                                t0 = mem8[msg_s + a3]
                                                                t1 |= t0
                                                                a3 += 1     // klen

                                                                t0 = a3
                                                                t0 += t1
                                                                if t0 >u a5 then
                                                                    break
                                                                end
                                                                if a0 == TLS_GROUP_X25519 then
                                                                    if t1 == 32 then
                                                                        t0 = msg_s
                                                                        t0 += a3
                                                                        mem64[stack + frame.peer_pub] = t0
                                                                        fl_s |= 2
                                                                    end
                                                                end
                                                                a3 += t1
                                                            end
                                                        end
                                                    end
                                                end
                                            end

                                            pos_s += a2
                                            t1 = mem64[stack + frame.ext_end]
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            // Proceed if TLS 1.3 + X25519 + cipher selected
            t0 = mem64[stack + frame.sel_cs]
            if fl_s == 3 then
                if t0 ~= 0 then
                    mem32[conn_s + Tls13Conn.cipher] = t0:32

                    // 1. Compute X25519 shared secret
                    addr_stack @a0, frame.shared32
                    a1 = conn_s
                    a1 += Tls13Conn.e_priv
                    a2 = mem64[stack + frame.peer_pub]
                    invoke x25519.x25519_scalarmult
                    if rv0 ~= 0 then
                        // 2. Emit plaintext ServerHello into io.tx_buf
                        // ServerHello size = 5(rec) + 4(hs) + 2(ver) + 32(rand) + 1(sid_len) + sid_len + 2(cs) + 1(comp) + 2(ext_len) + 6(ver_ext) + 40(ks_ext)
                        //                  = 95 + sid_len
                        t0 = mem32[conn_s + Tls13Conn.client_sid_len]
                        a2 = t0
                        a2 += 95
                        t1 = mem64[io_s + Tls13Io.tx_len]
                        a0 = t1
                        a0 += a2
                        a0 += 6             // + 6B dummy CCS
                        a1 = mem64[io_s + Tls13Io.tx_cap]
                        if a0 <=u a1 then
                            pos_s = mem64[io_s + Tls13Io.tx_buf]
                            pos_s += t1     // pos_s = start of ServerHello record

                            // Record header (5B): 0x16, 0x03, 0x03, be16(90 + sid_len)
                            t0 = TLS_CT_HANDSHAKE
                            mem8[pos_s + 0] = t0
                            t0 = 0x03
                            mem8[pos_s + 1] = t0
                            mem8[pos_s + 2] = t0
                            a0 = a2
                            a0 -= 5
                            t0 = a0
                            t0 >>= 8
                            mem8[pos_s + 3] = t0
                            mem8[pos_s + 4] = a0

                            // Handshake header (4B): 0x02, be24(86 + sid_len)
                            t0 = TLS_HS_SERVER_HELLO
                            mem8[pos_s + 5] = t0
                            t0 = 0
                            mem8[pos_s + 6] = t0
                            a0 = a2
                            a0 -= 9
                            t0 = a0
                            t0 >>= 8
                            mem8[pos_s + 7] = t0
                            mem8[pos_s + 8] = a0

                            // legacy_version 0x0303
                            t0 = 0x03
                            mem8[pos_s + 9] = t0
                            mem8[pos_s + 10] = t0

                            // random (32B)
                            a0 = conn_s
                            a0 += Tls13Conn.rng
                            a1 = pos_s
                            a1 += 11
                            a2 = 32
                            invoke csprng.csprng_fill

                            // legacy_session_id_echo
                            fl_s = mem32[conn_s + Tls13Conn.client_sid_len]
                            mem8[pos_s + 43] = fl_s
                            if fl_s ~= 0 then
                                a0 = pos_s
                                a0 += 44
                                a1 = conn_s
                                a1 += Tls13Conn.client_sid
                                a2 = fl_s
                                invoke tls13_memcpy
                            end

                            a3 = pos_s
                            a3 += 44
                            a3 += fl_s

                            // cipher_suite + compression(0) + ext_len(46)
                            t0 = mem32[conn_s + Tls13Conn.cipher]
                            t1 = t0
                            t1 >>= 8
                            mem8[a3 + 0] = t1
                            mem8[a3 + 1] = t0
                            t0 = 0
                            mem8[a3 + 2] = t0
                            mem8[a3 + 3] = t0
                            t0 = 46
                            mem8[a3 + 4] = t0

                            // supported_versions (6B): 00 2b 00 02 03 04
                            t0 = 0x00
                            mem8[a3 + 5] = t0
                            t0 = 0x2b
                            mem8[a3 + 6] = t0
                            t0 = 0x00
                            mem8[a3 + 7] = t0
                            t0 = 0x02
                            mem8[a3 + 8] = t0
                            t0 = 0x03
                            mem8[a3 + 9] = t0
                            t0 = 0x04
                            mem8[a3 + 10] = t0

                            // key_share (40B): 00 33 00 24 00 1d 00 20 + e_pub(32B)
                            t0 = 0x00
                            mem8[a3 + 11] = t0
                            t0 = 0x33
                            mem8[a3 + 12] = t0
                            t0 = 0x00
                            mem8[a3 + 13] = t0
                            t0 = 0x24
                            mem8[a3 + 14] = t0
                            t0 = 0x00
                            mem8[a3 + 15] = t0
                            t0 = 0x1d
                            mem8[a3 + 16] = t0
                            t0 = 0x00
                            mem8[a3 + 17] = t0
                            t0 = 0x20
                            mem8[a3 + 18] = t0

                            a0 = a3
                            a0 += 19
                            a1 = conn_s
                            a1 += Tls13Conn.e_pub
                            a2 = 32
                            invoke tls13_memcpy

                            // Advance io.tx_len by (95 + sid_len) and hash ServerHello
                            a2 = fl_s
                            a2 += 95
                            t0 = mem64[io_s + Tls13Io.tx_len]
                            t0 += a2
                            mem64[io_s + Tls13Io.tx_len] = t0

                            a0 = conn_s
                            a0 += Tls13Conn.hs_hash
                            a1 = pos_s
                            a1 += 5
                            a2 -= 5
                            invoke sha.sha256_update

                            // 3. Derive handshake traffic secrets & activate server hs keys
                            a0 = conn_s
                            addr_stack @a1, frame.thash
                            invoke tls13_transcript_digest

                            a0 = conn_s
                            a0 += Tls13Conn.ks
                            addr_stack @a1, frame.shared32
                            a2 = 32
                            addr_stack @a3, frame.thash
                            invoke rec.tls13_ks_derive_handshake
                            if rv0 ~= 0 then
                                // Server tx = s_hs_secret, rx = c_hs_secret
                                a0 = conn_s
                                a0 += Tls13Conn.tx
                                a1 = mem32[conn_s + Tls13Conn.cipher]
                                a2 = conn_s
                                a2 += Tls13Conn.ks
                                a2 += rec.Tls13KeySched.s_hs_secret
                                invoke rec.tls13_traffic_init
                                if rv0 ~= 0 then
                                    a0 = conn_s
                                    a0 += Tls13Conn.rx
                                    a1 = mem32[conn_s + Tls13Conn.cipher]
                                    a2 = conn_s
                                    a2 += Tls13Conn.ks
                                    a2 += rec.Tls13KeySched.c_hs_secret
                                    invoke rec.tls13_traffic_init
                                    if rv0 ~= 0 then
                                        // Emit dummy CCS (6B) into io.tx_buf
                                        t0 = mem64[io_s + Tls13Io.tx_len]
                                        a0 = mem64[io_s + Tls13Io.tx_buf]
                                        a0 += t0
                                        addr.near @a1, tls13_dummy_ccs
                                        a2 = 6
                                        invoke tls13_memcpy
                                        t0 = mem64[io_s + Tls13Io.tx_len]
                                        t0 += 6
                                        mem64[io_s + Tls13Io.tx_len] = t0

                                        // 4. Assemble encrypted flight in conn.rx_tmp:
                                        //    EncryptedExtensions + Certificate + CertificateVerify + Finished
                                        t0 = Tls13Conn.rx_tmp
                                        pos_s = conn_s
                                        pos_s += t0
                                        mem64[stack + frame.fl_ptr] = pos_s
                                        fl_s = 0

                                        // 4a. EncryptedExtensions (6B): 08 00 00 02 00 00
                                        t0 = TLS_HS_ENCRYPTED_EXTENSIONS
                                        mem8[pos_s + 0] = t0
                                        t0 = 0
                                        mem8[pos_s + 1] = t0
                                        mem8[pos_s + 2] = t0
                                        t0 = 2
                                        mem8[pos_s + 3] = t0
                                        t0 = 0
                                        mem8[pos_s + 4] = t0
                                        mem8[pos_s + 5] = t0
                                        fl_s = 6

                                        a0 = conn_s
                                        a0 += Tls13Conn.hs_hash
                                        a1 = pos_s
                                        a2 = 6
                                        invoke sha.sha256_update

                                        // 4b. Certificate message
                                        a3 = mem64[conn_s + Tls13Conn.cfg_ptr]
                                        a4 = mem64[a3 + Tls13ServerCfg.cert_len]
                                        a5 = mem64[a3 + Tls13ServerCfg.extra_cert_len]
                                        // list_len = (5 + cert_len) + (extra ? 5 + extra_len : 0)
                                        t0 = a4
                                        t0 += 5
                                        if a5 ~= 0 then
                                            t0 += a5
                                            t0 += 5
                                        end
                                        // body_len = 4 + list_len; total_msg = 8 + list_len
                                        t1 = t0
                                        t1 += 4         // body_len
                                        a0 = fl_s
                                        a0 += t1
                                        a0 += 4
                                        a1 = 15000
                                        if a0 <=u a1 then
                                            a2 = pos_s
                                            a2 += fl_s  // start of Certificate msg
                                            mem64[stack + frame.fl_len] = a2

                                            a0 = TLS_HS_CERTIFICATE
                                            mem8[a2 + 0] = a0
                                            a0 = t1
                                            a0 >>= 16
                                            mem8[a2 + 1] = a0
                                            a0 = t1
                                            a0 >>= 8
                                            mem8[a2 + 2] = a0
                                            mem8[a2 + 3] = t1

                                            // cert_request_context len = 0
                                            a0 = 0
                                            mem8[a2 + 4] = a0
                                            // list_len (be24)
                                            a0 = t0
                                            a0 >>= 16
                                            mem8[a2 + 5] = a0
                                            a0 = t0
                                            a0 >>= 8
                                            mem8[a2 + 6] = a0
                                            mem8[a2 + 7] = t0
                                            fl_s += 8

                                            // Leaf cert entry: be24(cert_len) + der + 00 00
                                            a2 = pos_s
                                            a2 += fl_s
                                            a0 = a4
                                            a0 >>= 16
                                            mem8[a2 + 0] = a0
                                            a0 = a4
                                            a0 >>= 8
                                            mem8[a2 + 1] = a0
                                            mem8[a2 + 2] = a4
                                            fl_s += 3

                                            a0 = pos_s
                                            a0 += fl_s
                                            a1 = mem64[a3 + Tls13ServerCfg.cert_der]
                                            a2 = a4
                                            invoke tls13_memcpy
                                            fl_s += a4

                                            a2 = pos_s
                                            a2 += fl_s
                                            a0 = 0
                                            mem8[a2 + 0] = a0
                                            mem8[a2 + 1] = a0
                                            fl_s += 2

                                            // Optional intermediate cert entry
                                            a3 = mem64[conn_s + Tls13Conn.cfg_ptr]
                                            a5 = mem64[a3 + Tls13ServerCfg.extra_cert_len]
                                            if a5 ~= 0 then
                                                a2 = pos_s
                                                a2 += fl_s
                                                a0 = a5
                                                a0 >>= 16
                                                mem8[a2 + 0] = a0
                                                a0 = a5
                                                a0 >>= 8
                                                mem8[a2 + 1] = a0
                                                mem8[a2 + 2] = a5
                                                fl_s += 3

                                                a0 = pos_s
                                                a0 += fl_s
                                                a1 = mem64[a3 + Tls13ServerCfg.extra_cert_der]
                                                a2 = a5
                                                invoke tls13_memcpy
                                                fl_s += a5

                                                a2 = pos_s
                                                a2 += fl_s
                                                a0 = 0
                                                mem8[a2 + 0] = a0
                                                mem8[a2 + 1] = a0
                                                fl_s += 2
                                            end

                                            // Hash Certificate message into transcript
                                            a1 = mem64[stack + frame.fl_len]
                                            a2 = pos_s
                                            a2 += fl_s
                                            a2 -= a1
                                            a0 = conn_s
                                            a0 += Tls13Conn.hs_hash
                                            invoke sha.sha256_update

                                            // 4c. CertificateVerify
                                            a0 = conn_s
                                            addr_stack @a1, frame.thash
                                            invoke tls13_transcript_digest

                                            addr_stack @a0, frame.msg130
                                            addr_stack @a1, frame.thash
                                            invoke tls13_build_cv_input

                                            a3 = mem64[conn_s + Tls13Conn.cfg_ptr]
                                            a4 = mem32[a3 + Tls13ServerCfg.key_type]
                                            a5 = 0          // sig_len (0 = failure)

                                            if a4 == x509.X509_KEY_ED25519 then
                                                addr_stack @a0, frame.sig_buf
                                                addr_stack @a1, frame.msg130
                                                a2 = 130
                                                a4 = mem64[a3 + Tls13ServerCfg.pub_ptr]
                                                a3 = mem64[a3 + Tls13ServerCfg.priv32]
                                                invoke ed25519.ed25519_sign
                                                a5 = 64
                                                t0 = TLS_SIG_ED25519
                                                mem64[stack + frame.ext_end] = t0
                                            else
                                                if a4 == x509.X509_KEY_P256 then
                                                    // Hash 130B signing input -> thash
                                                    addr_stack @a0, frame.msg130
                                                    a1 = 130
                                                    addr_stack @a2, frame.thash
                                                    invoke sha.sha256_hash

                                                    // Sign with CSPRNG k32 (up to 8 retries)
                                                    a5 = 0
                                                    t1 = 0
                                                    while t1 <u 8 do
                                                        mem64[stack + frame.fl_len] = t1
                                                        a0 = conn_s
                                                        a0 += Tls13Conn.rng
                                                        addr_stack @a1, frame.k32
                                                        a2 = 32
                                                        invoke csprng.csprng_fill

                                                        a3 = mem64[conn_s + Tls13Conn.cfg_ptr]
                                                        addr_stack @a0, frame.raw_sig
                                                        addr_stack @a1, frame.thash
                                                        a2 = mem64[a3 + Tls13ServerCfg.priv32]
                                                        addr_stack @a3, frame.k32
                                                        invoke p256.p256_ecdsa_sign_k
                                                        if rv0 ~= 0 then
                                                            addr_stack @a0, frame.raw_sig
                                                            addr_stack @a1, frame.sig_buf
                                                            invoke tls13_encode_ecdsa_der
                                                            a5 = rv0
                                                            break
                                                        end
                                                        a5 = 0
                                                        t1 = mem64[stack + frame.fl_len]
                                                        t1 += 1
                                                    end
                                                    // Scrub k32
                                                    t0 = 0
                                                    mem64[stack + frame.k32 + 0] = t0
                                                    mem64[stack + frame.k32 + 8] = t0
                                                    mem64[stack + frame.k32 + 16] = t0
                                                    mem64[stack + frame.k32 + 24] = t0
                                                    t0 = TLS_SIG_ECDSA_SECP256R1_SHA256
                                                    mem64[stack + frame.ext_end] = t0
                                                end
                                            end

                                            if a5 ~= 0 then
                                                // Append CertificateVerify: 0F, be24(4+sig_len), be16(alg), be16(sig_len), sig_bytes
                                                a2 = pos_s
                                                a2 += fl_s
                                                mem64[stack + frame.fl_len] = a2

                                                t0 = TLS_HS_CERTIFICATE_VERIFY
                                                mem8[a2 + 0] = t0
                                                t0 = 0
                                                mem8[a2 + 1] = t0
                                                t0 = a5
                                                t0 += 4
                                                t1 = t0
                                                t1 >>= 8
                                                mem8[a2 + 2] = t1
                                                mem8[a2 + 3] = t0

                                                t0 = mem64[stack + frame.ext_end]
                                                t1 = t0
                                                t1 >>= 8
                                                mem8[a2 + 4] = t1
                                                mem8[a2 + 5] = t0

                                                t1 = a5
                                                t1 >>= 8
                                                mem8[a2 + 6] = t1
                                                mem8[a2 + 7] = a5
                                                fl_s += 8

                                                a0 = pos_s
                                                a0 += fl_s
                                                addr_stack @a1, frame.sig_buf
                                                a2 = a5
                                                invoke tls13_memcpy
                                                fl_s += a5

                                                // Hash CertificateVerify into transcript
                                                a0 = conn_s
                                                a0 += Tls13Conn.hs_hash
                                                a1 = mem64[stack + frame.fl_len]
                                                a2 = a5
                                                a2 += 8
                                                invoke sha.sha256_update

                                                // 4d. Server Finished (36B)
                                                a0 = conn_s
                                                addr_stack @a1, frame.thash
                                                invoke tls13_transcript_digest

                                                a2 = pos_s
                                                a2 += fl_s
                                                mem64[stack + frame.fl_len] = a2
                                                t0 = TLS_HS_FINISHED
                                                mem8[a2 + 0] = t0
                                                t0 = 0
                                                mem8[a2 + 1] = t0
                                                mem8[a2 + 2] = t0
                                                t0 = 32
                                                mem8[a2 + 3] = t0

                                                a0 = conn_s
                                                a0 += Tls13Conn.ks
                                                a0 += rec.Tls13KeySched.s_hs_secret
                                                addr_stack @a1, frame.thash
                                                a2 += 4
                                                invoke rec.tls13_finished_verify_data
                                                if rv0 ~= 0 then
                                                    fl_s += 36

                                                    // Hash server Finished into transcript
                                                    a0 = conn_s
                                                    a0 += Tls13Conn.hs_hash
                                                    a1 = mem64[stack + frame.fl_len]
                                                    a2 = 36
                                                    invoke sha.sha256_update

                                                    // Seal coalesced flight into io.tx_buf
                                                    t0 = mem64[io_s + Tls13Io.tx_len]
                                                    a0 = conn_s
                                                    a0 += Tls13Conn.tx
                                                    a1 = TLS_CT_HANDSHAKE
                                                    a2 = pos_s
                                                    a3 = fl_s
                                                    a4 = mem64[io_s + Tls13Io.tx_buf]
                                                    a4 += t0
                                                    a5 = mem64[io_s + Tls13Io.tx_cap]
                                                    a5 -= t0
                                                    invoke rec.tls13_record_seal
                                                    if rv1 ~= 0 then
                                                        t0 = mem64[io_s + Tls13Io.tx_len]
                                                        t0 += rv0
                                                        mem64[io_s + Tls13Io.tx_len] = t0

                                                        // Save post-SF transcript hash in conn.cert_hash (for client Finished check)
                                                        a0 = conn_s
                                                        a1 = conn_s
                                                        a1 += Tls13Conn.cert_hash
                                                        invoke tls13_transcript_digest

                                                        // Derive master + app secrets
                                                        a0 = conn_s
                                                        a0 += Tls13Conn.ks
                                                        a1 = conn_s
                                                        a1 += Tls13Conn.cert_hash
                                                        invoke rec.tls13_ks_derive_master
                                                        if rv0 ~= 0 then
                                                            // Switch server tx -> s_ap_secret (keep rx on c_hs_secret for client Finished)
                                                            a0 = conn_s
                                                            a0 += Tls13Conn.tx
                                                            a1 = mem32[conn_s + Tls13Conn.cipher]
                                                            a2 = conn_s
                                                            a2 += Tls13Conn.ks
                                                            a2 += rec.Tls13KeySched.s_ap_secret
                                                            invoke rec.tls13_traffic_init
                                                            if rv0 ~= 0 then
                                                                t0 = TLS_ST_WAIT_CFIN
                                                                mem32[conn_s + Tls13Conn.state] = t0:32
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

                    // Scrub shared32
                    t0 = 0
                    mem64[stack + frame.shared32 + 0] = t0
                    mem64[stack + frame.shared32 + 8] = t0
                    mem64[stack + frame.shared32 + 16] = t0
                    mem64[stack + frame.shared32 + 24] = t0
                end
            end

            rv0 = mem64[stack + frame.ok]
        end
        ret
    end

// ---- Internal: tls13_server_handle_cfin(conn, msg, mlen) -> bool ----
// Verifies client Finished against conn.cert_hash (post-SF transcript), switches server rx to c_ap_secret.
align 16
tls13_server_handle_cfin:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0
        let conn_s @ abi.s0, msg_s @ abi.s1, ok_s @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(exp_fin: u8[32]), align 16
            conn_s = a0
            msg_s = a1
            ok_s = 0

            if a2 == 36 then
                a0 = conn_s
                a0 += Tls13Conn.ks
                a0 += rec.Tls13KeySched.c_hs_secret
                a1 = conn_s
                a1 += Tls13Conn.cert_hash
                addr_stack @a2, frame.exp_fin
                invoke rec.tls13_finished_verify_data
                if rv ~= 0 then
                    addr_stack @a0, frame.exp_fin
                    a1 = msg_s
                    a1 += 4
                    a2 = 32
                    invoke tls13_ct_eq
                    if rv ~= 0 then
                        // Switch server rx -> c_ap_secret
                        a0 = conn_s
                        a0 += Tls13Conn.rx
                        a1 = mem32[conn_s + Tls13Conn.cipher]
                        a2 = conn_s
                        a2 += Tls13Conn.ks
                        a2 += rec.Tls13KeySched.c_ap_secret
                        invoke rec.tls13_traffic_init
                        if rv ~= 0 then
                            t0 = TLS_ST_ESTABLISHED
                            mem32[conn_s + Tls13Conn.state] = t0:32
                            ok_s = 1
                        end
                    end
                end
            end
            rv = ok_s
        end
        ret
    end

// ---- Internal: tls13_dispatch_hs_msg(conn, msg, mlen, io) -> bool ----
// Dispatches one complete handshake message (4B header + body) according to conn.state.
align 16
tls13_dispatch_hs_msg:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let conn_s @ abi.s0, msg_s @ abi.s1, mlen_s @ abi.s2, io_s @ abi.s3, st_s @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ku_msg: u8[8]), align 16
            conn_s = a0
            msg_s = a1
            mlen_s = a2
            io_s = a3
            st_s = mem32[conn_s + Tls13Conn.state]
            t0 = mem8[msg_s + 0]        // handshake msg_type
            rv0 = 0

            if st_s == TLS_ST_WAIT_SH then
                if t0 == TLS_HS_SERVER_HELLO then
                    a0 = conn_s
                    a1 = msg_s
                    a2 = mlen_s
                    invoke tls13_client_handle_sh
                end
            else
                if st_s == TLS_ST_WAIT_EE then
                    if t0 == TLS_HS_ENCRYPTED_EXTENSIONS then
                        if mlen_s >=u 6 then
                            t1 = mem8[msg_s + 4]
                            t1 <<= 8
                            a4 = mem8[msg_s + 5]
                            t1 |= a4
                            t1 += 6
                            if t1 == mlen_s then
                                a0 = conn_s
                                a0 += Tls13Conn.hs_hash
                                a1 = msg_s
                                a2 = mlen_s
                                invoke sha.sha256_update
                                t0 = TLS_ST_WAIT_CERT
                                mem32[conn_s + Tls13Conn.state] = t0:32
                                rv0 = 1
                            end
                        end
                    end
                else
                    if st_s == TLS_ST_WAIT_CERT then
                        if t0 == TLS_HS_CERTIFICATE then
                            a0 = conn_s
                            a1 = msg_s
                            a2 = mlen_s
                            invoke tls13_client_handle_cert
                        end
                    else
                        if st_s == TLS_ST_WAIT_CV then
                            if t0 == TLS_HS_CERTIFICATE_VERIFY then
                                a0 = conn_s
                                a1 = msg_s
                                a2 = mlen_s
                                invoke tls13_client_handle_cv
                            end
                        else
                            if st_s == TLS_ST_WAIT_SFIN then
                                if t0 == TLS_HS_FINISHED then
                                    a0 = conn_s
                                    a1 = msg_s
                                    a2 = mlen_s
                                    a3 = io_s
                                    invoke tls13_client_handle_sfin
                                end
                            else
                                if st_s == TLS_ST_WAIT_CH then
                                    if t0 == TLS_HS_CLIENT_HELLO then
                                        a0 = conn_s
                                        a1 = msg_s
                                        a2 = mlen_s
                                        a3 = io_s
                                        invoke tls13_server_handle_ch
                                    end
                                else
                                    if st_s == TLS_ST_WAIT_CFIN then
                                        if t0 == TLS_HS_FINISHED then
                                            a0 = conn_s
                                            a1 = msg_s
                                            a2 = mlen_s
                                            invoke tls13_server_handle_cfin
                                        end
                                    else
                                        if st_s == TLS_ST_ESTABLISHED then
                                            // Post-handshake: ignore NewSessionTicket (0x04), handle KeyUpdate (0x18)
                                            if t0 == TLS_HS_NEW_SESSION_TICKET then
                                                rv0 = 1
                                            else
                                                if t0 == TLS_HS_KEY_UPDATE then
                                                    if mlen_s == 5 then
                                                        t1 = mem8[msg_s + 4]
                                                        if t1 <=u 1 then
                                                            a0 = conn_s
                                                            a0 += Tls13Conn.rx
                                                            invoke rec.tls13_traffic_update_key
                                                            if rv0 ~= 0 then
                                                                t1 = mem8[msg_s + 4]
                                                                if t1 == 1 then
                                                                    // Emit KeyUpdate(0) and rotate tx key
                                                                    t0 = TLS_HS_KEY_UPDATE
                                                                    mem8[stack + frame.ku_msg + 0] = t0
                                                                    t0 = 0
                                                                    mem8[stack + frame.ku_msg + 1] = t0
                                                                    mem8[stack + frame.ku_msg + 2] = t0
                                                                    t0 = 1
                                                                    mem8[stack + frame.ku_msg + 3] = t0
                                                                    t0 = 0
                                                                    mem8[stack + frame.ku_msg + 4] = t0

                                                                    t0 = mem64[io_s + Tls13Io.tx_len]
                                                                    a0 = conn_s
                                                                    a0 += Tls13Conn.tx
                                                                    a1 = TLS_CT_HANDSHAKE
                                                                    addr_stack @a2, frame.ku_msg
                                                                    a3 = 5
                                                                    a4 = mem64[io_s + Tls13Io.tx_buf]
                                                                    a4 += t0
                                                                    a5 = mem64[io_s + Tls13Io.tx_cap]
                                                                    a5 -= t0
                                                                    invoke rec.tls13_record_seal
                                                                    if rv1 ~= 0 then
                                                                        t0 = mem64[io_s + Tls13Io.tx_len]
                                                                        t0 += rv0
                                                                        mem64[io_s + Tls13Io.tx_len] = t0
                                                                        a0 = conn_s
                                                                        a0 += Tls13Conn.tx
                                                                        invoke rec.tls13_traffic_update_key
                                                                    else
                                                                        rv0 = 0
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
                end
            end
        end
        ret
    end

// ---- Public: tls13_feed_record(conn: *Tls13Conn, rec_buf: *const u8, rec_len: usize, io: *Tls13Io): i64 ----
// Processes one complete TLS record (5B header + payload).
// Returns TLS_OK (0), TLS_ESTABLISHED (1), TLS_CLOSED (2), or TLS_ERR (-1).
align 16
tls13_feed_record:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let conn_s @ abi.s0, rec_s @ abi.s1, rlen_s @ abi.s2
        let io_s @ abi.s3, pt_s @ abi.s4, plen_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(inner_ct: u64, res: u64, hs_ptr: u64), align 16
            conn_s = a0
            rec_s = a1
            rlen_s = a2
            io_s = a3
            t0 = TLS_ERR
            mem64[stack + frame.res] = t0

            // Validate minimum 5B TLS record header and exact framing
            if rlen_s >=u 5 then
                t0 = mem8[rec_s + 3]
                t0 <<= 8
                t1 = mem8[rec_s + 4]
                t0 |= t1
                t1 = rlen_s
                t1 -= 5
                if t0 == t1 then
                    a0 = mem8[rec_s + 0]        // outer record content type

                    // RFC 8446 §5: silently ignore ChangeCipherSpec (0x14) during/after handshake
                    if a0 == TLS_CT_CHANGE_CIPHER_SPEC then
                        t0 = mem32[conn_s + Tls13Conn.state]
                        if t0 == TLS_ST_ESTABLISHED then
                            t1 = TLS_ESTABLISHED
                        else
                            t1 = TLS_OK
                        end
                        mem64[stack + frame.res] = t1
                    else
                        t0 = mem32[conn_s + Tls13Conn.rx + rec.Tls13Traffic.active]
                        if t0 == 0 then
                            // Plaintext record phase (ClientHello or ServerHello)
                            if a0 == TLS_CT_ALERT then
                                if t1 == 2 then
                                    a1 = mem8[rec_s + 5]
                                    a1 <<= 8
                                    a2 = mem8[rec_s + 6]
                                    a1 |= a2
                                    mem32[conn_s + Tls13Conn.last_alert] = a1:32
                                end
                                t0 = TLS_ST_ERROR
                                mem32[conn_s + Tls13Conn.state] = t0:32
                            else
                                if a0 == TLS_CT_HANDSHAKE then
                                    pt_s = rec_s
                                    pt_s += 5
                                    plen_s = t1
                                    t0 = TLS_CT_HANDSHAKE
                                    mem64[stack + frame.inner_ct] = t0
                                    t0 = 1
                                    mem64[stack + frame.res] = t0   // temp flag: proceed
                                end
                            end
                        else
                            // Encrypted record phase
                            if a0 == TLS_CT_ALERT then
                                // Unencrypted fatal alert during handshake
                                if t1 == 2 then
                                    a1 = mem8[rec_s + 5]
                                    a1 <<= 8
                                    a2 = mem8[rec_s + 6]
                                    a1 |= a2
                                    mem32[conn_s + Tls13Conn.last_alert] = a1:32
                                end
                                t0 = TLS_ST_ERROR
                                mem32[conn_s + Tls13Conn.state] = t0:32
                            else
                                if a0 == TLS_CT_APPDATA then
                                    t0 = Tls13Conn.rx_tmp
                                    pt_s = conn_s
                                    pt_s += t0
                                    a0 = conn_s
                                    a0 += Tls13Conn.rx
                                    a1 = rec_s
                                    a2 = rlen_s
                                    a3 = pt_s
                                    a4 = TLS_RX_TMP_CAP
                                    addr_stack @a5, frame.inner_ct
                                    invoke rec.tls13_record_open
                                    if rv1 ~= 0 then
                                        plen_s = rv0
                                        t0 = 1
                                        mem64[stack + frame.res] = t0
                                    else
                                        t0 = TLS_ST_ERROR
                                        mem32[conn_s + Tls13Conn.state] = t0:32
                                    end
                                end
                            end
                        end

                        // If we have a decrypted/plaintext payload to process (res == 1)
                        t0 = mem64[stack + frame.res]
                        if t0 == 1 then
                            t1 = TLS_ERR
                            mem64[stack + frame.res] = t1
                            a0 = mem8[stack + frame.inner_ct]

                            if a0 == TLS_CT_ALERT then
                                if plen_s == 2 then
                                    a1 = mem8[pt_s + 0]
                                    a2 = mem8[pt_s + 1]
                                    t0 = a1
                                    t0 <<= 8
                                    t0 |= a2
                                    mem32[conn_s + Tls13Conn.last_alert] = t0:32
                                    if a2 == TLS_ALERT_CLOSE_NOTIFY then
                                        t0 = 1
                                        mem32[conn_s + Tls13Conn.peer_closed] = t0:32
                                        t0 = TLS_ST_CLOSED
                                        mem32[conn_s + Tls13Conn.state] = t0:32
                                        t0 = TLS_CLOSED
                                        mem64[stack + frame.res] = t0
                                    else
                                        t0 = TLS_ST_ERROR
                                        mem32[conn_s + Tls13Conn.state] = t0:32
                                    end
                                end
                            else
                                if a0 == TLS_CT_APPDATA then
                                    t0 = mem32[conn_s + Tls13Conn.state]
                                    if t0 == TLS_ST_ESTABLISHED then
                                        t0 = mem64[io_s + Tls13Io.app_len]
                                        t1 = t0
                                        t1 += plen_s
                                        a1 = mem64[io_s + Tls13Io.app_cap]
                                        if t1 <=u a1 then
                                            a0 = mem64[io_s + Tls13Io.app_buf]
                                            a0 += t0
                                            a1 = pt_s
                                            a2 = plen_s
                                            invoke tls13_memcpy
                                            t0 = mem64[io_s + Tls13Io.app_len]
                                            t0 += plen_s
                                            mem64[io_s + Tls13Io.app_len] = t0
                                            t0 = TLS_ESTABLISHED
                                            mem64[stack + frame.res] = t0
                                        end
                                    end
                                else
                                    if a0 == TLS_CT_HANDSHAKE then
                                        // Append payload to conn.hs_buf and drain all complete messages
                                        t0 = Tls13Conn.hs_buf
                                        a3 = conn_s
                                        a3 += t0
                                        mem64[stack + frame.hs_ptr] = a3

                                        t0 = mem32[conn_s + Tls13Conn.hs_buf_len]
                                        t1 = t0
                                        t1 += plen_s
                                        a4 = TLS_HS_BUF_CAP
                                        if t1 <=u a4 then
                                            a0 = a3
                                            a0 += t0
                                            a1 = pt_s
                                            a2 = plen_s
                                            invoke tls13_memcpy
                                            mem32[conn_s + Tls13Conn.hs_buf_len] = t1:32

                                            // Drain complete handshake messages from hs_buf
                                            a4 = 1
                                            while a4 ~= 0 do
                                                a4 = 0
                                                t0 = mem32[conn_s + Tls13Conn.hs_buf_len]
                                                if t0 >=u 4 then
                                                    a3 = mem64[stack + frame.hs_ptr]
                                                    a1 = mem8[a3 + 1]
                                                    a1 <<= 16
                                                    a2 = mem8[a3 + 2]
                                                    a2 <<= 8
                                                    a1 |= a2
                                                    a2 = mem8[a3 + 3]
                                                    a1 |= a2
                                                    a1 += 4         // total msg len = 4 + body_len
                                                    if a1 <=u t0 then
                                                        // Dispatch message
                                                        a0 = conn_s
                                                        a2 = a1
                                                        a1 = a3
                                                        a3 = io_s
                                                        plen_s = a2 // save msg_len across invoke
                                                        invoke tls13_dispatch_hs_msg
                                                        if rv0 == 0 then
                                                            t0 = TLS_ST_ERROR
                                                            mem32[conn_s + Tls13Conn.state] = t0:32
                                                            t0 = TLS_ERR
                                                            mem64[stack + frame.res] = t0
                                                            break
                                                        end

                                                        // Shift remaining bytes in hs_buf left by plen_s
                                                        t0 = mem32[conn_s + Tls13Conn.hs_buf_len]
                                                        t0 -= plen_s
                                                        mem32[conn_s + Tls13Conn.hs_buf_len] = t0:32
                                                        if t0 ~= 0 then
                                                            a0 = mem64[stack + frame.hs_ptr]
                                                            a1 = a0
                                                            a1 += plen_s
                                                            a2 = t0
                                                            invoke tls13_memcpy
                                                        end
                                                        a4 = 1
                                                    end
                                                end
                                            end

                                            t0 = mem32[conn_s + Tls13Conn.state]
                                            if t0 ~= TLS_ST_ERROR then
                                                if t0 == TLS_ST_ESTABLISHED then
                                                    t1 = TLS_ESTABLISHED
                                                else
                                                    t1 = TLS_OK
                                                end
                                                mem64[stack + frame.res] = t1
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            rv0 = mem64[stack + frame.res]
        end
        ret
    end

// ---- Public: tls13_write_app(conn: *Tls13Conn, pt: *const u8, pt_len: usize, rec_out: *u8, rec_cap: usize): (usize, bool) ----
align 16
tls13_write_app:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv0 @ abi.ret0, rv1 @ abi.ret1, t0 @ abi.t0
        frame save abi.lr, align 16
            t0 = mem32[a0 + Tls13Conn.state]
            if t0 == TLS_ST_ESTABLISHED then
                a5 = a4
                a4 = a3
                a3 = a2
                a2 = a1
                a1 = TLS_CT_APPDATA
                a0 += Tls13Conn.tx
                invoke rec.tls13_record_seal
            else
                rv0 = 0
                rv1 = 0
            end
        end
        ret
    end

// ---- Public: tls13_write_close_notify(conn: *Tls13Conn, rec_out: *u8, rec_cap: usize): (usize, bool) ----
align 16
tls13_write_close_notify:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv0 @ abi.ret0, rv1 @ abi.ret1, t0 @ abi.t0
        frame save abi.lr, locals(alert2: u8[8]), align 16
            t0 = mem32[a0 + Tls13Conn.tx + rec.Tls13Traffic.active]
            if t0 ~= 0 then
                t0 = TLS_ALERT_WARNING
                mem8[stack + frame.alert2 + 0] = t0
                t0 = TLS_ALERT_CLOSE_NOTIFY
                mem8[stack + frame.alert2 + 1] = t0

                a5 = a2
                a4 = a1
                a3 = 2
                addr_stack @a2, frame.alert2
                a1 = TLS_CT_ALERT
                a0 += Tls13Conn.tx
                invoke rec.tls13_record_seal
            else
                rv0 = 0
                rv1 = 0
            end
        end
        ret
    end

end
