// std/net/tls13.asm — Layer 1: Freestanding Dual-Arch RFC 8446 TLS 1.3 Client & Server Engine
// Dependencies: Layer 1 only (tls13_record, sha256, sha512, x25519, p256, p384, ed25519, rsa_verify, x509, csprng, asn1).
// Zero OS dependencies, zero syscalls/svc, zero libc, zero heap, zero hidden mutable globals.
// Emits 0 bytes on import. 100% pure portable `do ... end` (`aapcs64`, `sysv_x64`).
// Caller-owned state (`Tls13Conn`) and caller-owned I/O buffers (`Tls13Io`) — sans-IO state machine.
// Regions: rodata, text

module_version 1, 0, 0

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

// ============================================================================
// Constants (RFC 8446)
// ============================================================================

// Return status codes for feed_record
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
TLS_AES_256_GCM_SHA384       = rec.TLS_AES_256_GCM_SHA384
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
TLS_HS_MESSAGE_HASH         = 254

// TLS extensions
TLS_EXT_SNI                = 0x0000
TLS_EXT_SUPPORTED_GROUPS   = 0x000A
TLS_EXT_SIG_ALGS           = 0x000D
TLS_EXT_ALPN               = 0x0010
TLS_EXT_SUPPORTED_VERSIONS = 0x002B
TLS_EXT_KEY_SHARE          = 0x0033
TLS_EXT_QUIC_TP            = 0x0039

// Named groups & signature schemes (RFC 8446 §4.2.3)
TLS_GROUP_SECP256R1            = 0x0017
TLS_GROUP_X25519               = 0x001D
TLS_SIG_ECDSA_SECP256R1_SHA256 = 0x0403
TLS_SIG_ECDSA_SECP384R1_SHA384 = 0x0503
TLS_SIG_RSA_PSS_RSAE_SHA256    = 0x0804
TLS_SIG_RSA_PSS_RSAE_SHA384    = 0x0805
TLS_SIG_RSA_PSS_RSAE_SHA512    = 0x0806
TLS_SIG_ED25519                = 0x0807

// QUIC-TLS encryption levels (RFC 9001)
TLS_QUIC_LEVEL_INITIAL   = 0
TLS_QUIC_LEVEL_HANDSHAKE = 2
TLS_QUIC_LEVEL_APP       = 3

// Alerts
TLS_ALERT_WARNING      = 1
TLS_ALERT_FATAL        = 2
TLS_ALERT_CLOSE_NOTIFY = 0

// Client certificate verification flags (Tls13ClientCfg.verify_flags)
TLS_VERIFY_SKIP_HOSTNAME      = 1
TLS_VERIFY_INSECURE_NO_VERIFY = 2

// Internal buffer sizes in Tls13Conn
TLS_LEAF_DER_CAP = 4096
TLS_HS_BUF_CAP   = 12288
TLS_RX_TMP_CAP   = 16640
TLS_ALPN_CAP     = 64
TLS_QUIC_TP_CAP  = 256

// ============================================================================
// Structs (C layout)
// ============================================================================

struct Tls13ClientCfg, layout=c
	sni_ptr:      u64           // +0   *const u8  server hostname for SNI & X.509 verify
	sni_len:      u64           // +8   usize
	roots_ders:   u64           // +16  *const u64 array of trusted root DER pointers
	roots_lens:   u64           // +24  *const u64 array of trusted root DER lengths
	roots_count:  u64           // +32  usize
	now_unix:     i64           // +40  i64        current Unix timestamp for cert validity
	seed32:       u64           // +48  *const u8  32-byte CSPRNG seed
	cipher_pref:  u32           // +56  u32        0=all, 0x1301, 0x1302, or 0x1303
	verify_flags: u32           // +60  u32        TLS_VERIFY_* bitmask (0 = fail-closed full verify)
	alpn_ptr:     u64           // +64  *const u8  wire-encoded ALPN list (e.g. "\x02h2"), 0 if none
	alpn_len:     u64           // +72  usize
	quic_tp_ptr:  u64           // +80  *const u8  RFC 9001 quic_transport_parameters (0x0039), 0 if none
	quic_tp_len:  u64           // +88  usize
end
assert Tls13ClientCfg.SIZE == 96
assert Tls13ClientCfg.sni_ptr == 0
assert Tls13ClientCfg.sni_len == 8
assert Tls13ClientCfg.roots_ders == 16
assert Tls13ClientCfg.roots_lens == 24
assert Tls13ClientCfg.roots_count == 32
assert Tls13ClientCfg.now_unix == 40
assert Tls13ClientCfg.seed32 == 48
assert Tls13ClientCfg.cipher_pref == 56
assert Tls13ClientCfg.verify_flags == 60
assert Tls13ClientCfg.alpn_ptr == 64
assert Tls13ClientCfg.alpn_len == 72
assert Tls13ClientCfg.quic_tp_ptr == 80
assert Tls13ClientCfg.quic_tp_len == 88

struct Tls13ServerCfg, layout=c
	cert_der:       u64         // +0   *const u8  server leaf cert DER
	cert_len:       u64         // +8   usize
	priv32:         u64         // +16  *const u8  32-byte private key (Ed25519 seed32 or P-256 scalar32)
	pub_ptr:        u64         // +24  *const u8  32-byte pubkey (Ed25519; unused for P-256)
	seed32:         u64         // +32  *const u8  32-byte CSPRNG seed
	key_type:       u32         // +40  u32        X509_KEY_ED25519 (3) or X509_KEY_P256 (2)
	cipher_pref:    u32         // +44  u32        0=any supported, 0x1301, 0x1302, or 0x1303
	extra_cert_der: u64         // +48  *const u8  optional intermediate cert DER (0 if none)
	extra_cert_len: u64         // +56  usize      optional intermediate cert len (0 if none)
	alpn_ptr:       u64         // +64  *const u8  wire-encoded ALPN list (e.g. "\x02h2"), 0 if none
	alpn_len:       u64         // +72  usize
	quic_tp_ptr:    u64         // +80  *const u8  RFC 9001 quic_transport_parameters (0x0039), 0 if none
	quic_tp_len:    u64         // +88  usize
end
assert Tls13ServerCfg.SIZE == 96
assert Tls13ServerCfg.cert_der == 0
assert Tls13ServerCfg.cert_len == 8
assert Tls13ServerCfg.priv32 == 16
assert Tls13ServerCfg.pub_ptr == 24
assert Tls13ServerCfg.seed32 == 32
assert Tls13ServerCfg.key_type == 40
assert Tls13ServerCfg.cipher_pref == 44
assert Tls13ServerCfg.extra_cert_der == 48
assert Tls13ServerCfg.extra_cert_len == 56
assert Tls13ServerCfg.alpn_ptr == 64
assert Tls13ServerCfg.alpn_len == 72
assert Tls13ServerCfg.quic_tp_ptr == 80
assert Tls13ServerCfg.quic_tp_len == 88

struct Tls13QuicSecrets, layout=c
	cipher:      u32            // +0   0x1301, 0x1302, or 0x1303
	secret_len:  u32            // +4   32 (SHA-256) or 48 (SHA-384)
	c_hs_secret: u8[48]         // +8
	s_hs_secret: u8[48]         // +56
	c_ap_secret: u8[48]         // +104
	s_ap_secret: u8[48]         // +152
end
assert Tls13QuicSecrets.SIZE == 200
assert Tls13QuicSecrets.cipher == 0
assert Tls13QuicSecrets.secret_len == 4
assert Tls13QuicSecrets.c_hs_secret == 8
assert Tls13QuicSecrets.s_hs_secret == 56
assert Tls13QuicSecrets.c_ap_secret == 104
assert Tls13QuicSecrets.s_ap_secret == 152

struct Tls13Io, layout=c
	tx_buf:  u64                // +0   *u8    caller-owned outgoing TLS record buffer
	tx_cap:  u64                // +8   usize
	tx_len:  u64                // +16  usize  updated by feed_record
	app_buf: u64                // +24  *u8    caller-owned incoming app plaintext buffer
	app_cap: u64                // +32  usize
	app_len: u64                // +40  usize  updated by feed_record
end
assert Tls13Io.SIZE == 48
assert Tls13Io.tx_buf == 0
assert Tls13Io.tx_cap == 8
assert Tls13Io.tx_len == 16
assert Tls13Io.app_buf == 24
assert Tls13Io.app_cap == 32
assert Tls13Io.app_len == 40

struct Tls13Conn, layout=c
	role:             u32                 // +0
	state:            u32                 // +4
	cipher:           u32                 // +8
	last_alert:       u32                 // +12
	peer_closed:      u32                 // +16
	hs_buf_len:       u32                 // +20
	cfg_ptr:          u64                 // +24
	e_priv:           u8[32]              // +32
	e_pub:            u8[65]              // +64  32B X25519 or 65B P-256 uncompressed
	_pad_pub:         u8[7]               // +129..135
	client_sid:       u8[32]              // +136
	client_sid_len:   u32                 // +168
	ccs_count:        u32                 // +172
	key_group:        u16                 // +176  TLS_GROUP_X25519 or TLS_GROUP_SECP256R1
	hrr_done:         u8                  // +178
	quic_mode:        u8                  // +179
	app_off:          u32                 // +180  pending decrypted app-data offset in rx_tmp
	app_rem:          u32                 // +184  pending decrypted app-data bytes remaining
	alpn_len:         u32                 // +188
	peer_quic_tp_len: u32                 // +192
	_pad1:            u32                 // +196
	cert_hash:        u8[48]              // +200  Transcript-Hash(CH..Cert) on client; post-SF hash on server
	alpn_buf:         u8[64]              // +248
	peer_quic_tp:     u8[256]             // +312
	rng:              csprng.Csprng       // +568  48 bytes -> +616
	hs_hash:          sha.Sha256Ctx       // +616  112 bytes -> +728
	hs_hash384:       sha512.Sha512Ctx    // +728  216 bytes -> +944
	ks:               rec.Tls13KeySched   // +944  344 bytes -> +1288
	tx:               rec.Tls13Traffic    // +1288 112 bytes -> +1400
	rx:               rec.Tls13Traffic    // +1400 112 bytes -> +1512
	peer_cert:        x509.X509Cert       // +1512 160 bytes -> +1672
	peer_leaf_der:    u8[4096]            // +1672 4096 bytes -> +5768
	hs_buf:           u8[12288]           // +5768 12288 bytes -> +18056
	rx_tmp:           u8[16640]           // +18056 16640 bytes -> +34696
end
assert Tls13Conn.SIZE == 34696
assert Tls13Conn.peer_leaf_der == 1672
assert Tls13Conn.hs_buf == 5768
assert Tls13Conn.rx_tmp == 18056

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// ---- Public Sans-IO RFC 8446 TLS 1.3 API ----

// hydro: function client_init(conn: *Tls13Conn, cfg: *const Tls13ClientCfg): bool
contract client_init
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 2560
	stack_net 0
end

// hydro: function client_start(conn: *Tls13Conn, out: *u8, out_cap: usize): (usize, bool)
contract client_start
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 1280
	stack_net 0
end

// hydro: function server_init(conn: *Tls13Conn, cfg: *const Tls13ServerCfg): bool
contract server_init
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 2560
	stack_net 0
end

// hydro: function feed_record(conn: *Tls13Conn, rec_buf: *const u8, rec_len: usize, io: *Tls13Io): i64
contract feed_record
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 7680
	stack_net 0
end

// hydro: function read_pending(conn: *Tls13Conn, out: *u8, cap: usize): usize
contract read_pending
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
	requires  no_uadd_ovf(abi.arg0, 188)
	requires  no_uadd_ovf(abi.arg1, abi.arg2)
	reads     abi.arg0, 188
	writes    abi.arg0, 188
	writes    abi.arg1, abi.arg2
	ensures   abi.ret0 <=u old(abi.arg2)
end

// hydro: function write_app(conn: *Tls13Conn, pt: *const u8, pt_len: usize, rec_out: *u8, rec_cap: usize): (usize, bool)
contract write_app
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 1088
	stack_net 0
end

// hydro: function close_notify(conn: *Tls13Conn, rec_out: *u8, rec_cap: usize): (usize, bool)
contract close_notify
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 1088
	stack_net 0
end

// hydro: function send_key_update(conn: *Tls13Conn, req_update: u32, rec_out: *u8, rec_cap: usize): (usize, bool)
contract send_key_update
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 3648
	stack_net 0
end

// hydro: function get_alpn(conn: *const Tls13Conn, out_buf: *u8, out_cap: usize): usize
contract get_alpn
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function get_peer_quic_tp(conn: *const Tls13Conn, out: *u8, cap: usize): usize
contract get_peer_quic_tp
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function feed_hs_raw(conn: *Tls13Conn, level: u32, hs_bytes: *const u8, len: usize, io: *Tls13Io): i64
contract feed_hs_raw
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 7680
	stack_net 0
end

// hydro: function get_quic_secrets(conn: *const Tls13Conn, out: *Tls13QuicSecrets): bool
contract get_quic_secrets
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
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

// prove: secret_mem abi.arg0, abi.arg1
contract tls13_ct_eq
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
	requires  no_uadd_ovf(abi.arg0, abi.arg2)
	requires  no_uadd_ovf(abi.arg1, abi.arg2)
	reads     abi.arg0, abi.arg2
	reads     abi.arg1, abi.arg2
	ensures   abi.ret0 <=u 1
end

contract tls13_transcript_update
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end

contract tls13_transcript_digest
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1408
	stack_net 0
end

contract tls13_build_cv_input
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
	requires  no_uadd_ovf(abi.arg2, 98)
	requires  no_uadd_ovf(abi.arg0, abi.arg2 + 98)
	requires  no_uadd_ovf(abi.arg1, abi.arg2)
	reads     abi.arg1, abi.arg2
	writes    abi.arg0, abi.arg2 + 98
	disjoint  abi.arg0, abi.arg2 + 98, abi.arg1, abi.arg2
	ensures   abi.ret0 == old(abi.arg2) + 98
end

contract tls13_encode_ecdsa_der
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract tls13_verify_ecdsa_der
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 2304
	stack_net 0
end

contract tls13_verify_ecdsa_p384_der
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 2624
	stack_net 0
end

contract tls13_build_client_hello
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 1216
	stack_net 0
end

contract tls13_client_handle_sh
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 3840
	stack_net 0
end

contract tls13_client_handle_ee
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1152
	stack_net 0
end

contract tls13_client_handle_cert
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 6400
	stack_net 0
end

contract tls13_client_handle_cv
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 5120
	stack_net 0
end

contract tls13_client_handle_sfin
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 3840
	stack_net 0
end

contract tls13_server_handle_ch
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 4608
	stack_net 0
end

contract tls13_server_handle_cfin
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 3840
	stack_net 0
end

contract tls13_dispatch_hs_msg
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 7168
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

	// RFC 8446 §4.1.3 TLS 1.2 / TLS 1.1 downgrade protection sentinels (8 bytes each)
tls13_downgrd_12:
	byte 0x44, 0x4f, 0x57, 0x4e, 0x47, 0x52, 0x44, 0x01
	assert $ - tls13_downgrd_12 == 8

tls13_downgrd_11:
	byte 0x44, 0x4f, 0x57, 0x4e, 0x47, 0x52, 0x44, 0x00
	assert $ - tls13_downgrd_11 == 8

	// RFC 8446 §5 middlebox compatibility dummy ChangeCipherSpec record (6 bytes)
tls13_dummy_ccs:
	byte 0x14, 0x03, 0x03, 0x00, 0x01, 0x01
	assert $ - tls13_dummy_ccs == 6

	// Static ClientHello extensions (groups: x25519 + secp256r1, sig_algs, supported_versions) — 35 bytes
tls13_ch_static_exts:
	// supported_groups (0x000A): x25519 (0x001D), secp256r1 (0x0017) — 10 bytes
	byte 0x00, 0x0a, 0x00, 0x06, 0x00, 0x04, 0x00, 0x1d, 0x00, 0x17
	// signature_algorithms (0x000D): ecdsa_secp256r1_sha256, ecdsa_secp384r1_sha384,
	//   rsa_pss_rsae_sha256, rsa_pss_rsae_sha384, rsa_pss_rsae_sha512, ed25519 — 18 bytes
	byte 0x00, 0x0d, 0x00, 0x0e, 0x00, 0x0c
	byte 0x04, 0x03, 0x05, 0x03, 0x08, 0x04, 0x08, 0x05, 0x08, 0x06, 0x08, 0x07
	// supported_versions (0x002B): TLS 1.3 (0x0304) — 7 bytes
	byte 0x00, 0x2b, 0x00, 0x03, 0x02, 0x03, 0x04
	assert $ - tls13_ch_static_exts == 35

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
		// prove: invariant abi.arg0 == old(abi.arg0) && abi.arg1 == old(abi.arg1) && abi.arg2 == old(abi.arg2)
		// prove: invariant abi.arg3 <=u old(abi.arg2)
		// prove: decreases old(abi.arg2) - abi.arg3
		while i <u n do
			ba = mem8[pa + i]
			bb = mem8[pb + i]
			ba ~= bb
			diff |= ba
			i += 1
		end
		// Branchless diff == 0 -> 1 else 0 (constant-time Finished MAC/session-id compare)
		rv = 0
		rv -= diff
		rv |= diff
		rv >>= 63
		rv ^= 1
		ret
	end

// ---- Internal: tls13_transcript_update(conn, data, len) ----
// Updates both SHA-256 and SHA-384 transcript hashes.
align 16
tls13_transcript_update:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let conn_s @ abi.s0, data_s @ abi.s1, len_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			conn_s = a0
			data_s = a1
			len_s = a2

			a0 = conn_s
			a0 += Tls13Conn.hs_hash
			a1 = data_s
			a2 = len_s
			invoke sha.update

			a0 = conn_s
			a0 += Tls13Conn.hs_hash384
			a1 = data_s
			a2 = len_s
			invoke sha512.update_384
		end
		ret
	end

// ---- Internal: tls13_transcript_digest(conn, out48) -> hash_len (32 or 48) ----
// Snapshots conn.hs_hash or conn.hs_hash384 without mutating it.
align 16
tls13_transcript_digest:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let out_s @ abi.s0
		frame save abi.lr, abi.s0, locals(tmp256: sha.Sha256Ctx, tmp384: sha512.Sha512Ctx), align 16
			out_s = a1
			t0 = mem32[a0 + Tls13Conn.cipher]
			t1 = TLS_AES_256_GCM_SHA384
			if t0 == t1 then
				a0 += Tls13Conn.hs_hash384
				addr_stack @a1, frame.tmp384
				t0 = 0
				while t0 <u sha512.Sha512Ctx.SIZE do
					t1 = mem64[a0 + t0]
					mem64[a1 + t0] = t1
					t0 += 8
				end
				addr_stack @a0, frame.tmp384
				a1 = out_s
				invoke sha512.finish_384
				rv = 48
			else
				a0 += Tls13Conn.hs_hash
				addr_stack @a1, frame.tmp256
				t0 = 0
				while t0 <u sha.Sha256Ctx.SIZE do
					t1 = mem64[a0 + t0]
					mem64[a1 + t0] = t1
					t0 += 8
				end
				addr_stack @a0, frame.tmp256
				a1 = out_s
				invoke sha.finish
				rv = 32
			end
		end
		ret
	end

// ---- Internal: tls13_build_cv_input(out, hash, hash_len) -> total_len (130 or 146) ----
// Builds RFC 8446 §4.4.3 server CertificateVerify signing input:
//   64 * 0x20 || "TLS 1.3, server CertificateVerify\0" (34B) || hash (32B or 48B)
align 16
tls13_build_cv_input:
	do
		let out @ abi.arg0, hp @ abi.arg1, hlen @ abi.arg2
		let ctx @ abi.arg3, i @ abi.arg4, t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		// 64 bytes of 0x20
		t0 = 0x20
		i = 0
		// prove: invariant abi.arg0 == old(abi.arg0) && abi.arg1 == old(abi.arg1) && abi.arg2 == old(abi.arg2)
		// prove: invariant abi.arg4 <=u 64
		// prove: decreases 64 - abi.arg4
		while i <u 64 do
			mem8[out + i] = t0
			i += 1
		end

		// 34-byte context string: "TLS 1.3, server CertificateVerify\0"
		movi @t0, 0x2c332e3120534c54
		mem64[out + 64] = t0
		movi @t0, 0x2072657672657320
		mem64[out + 72] = t0
		movi @t0, 0x6369666974726543
		mem64[out + 80] = t0
		movi @t0, 0x6669726556657461
		mem64[out + 88] = t0
		t0 = 0x79
		mem8[out + 96] = t0
		t0 = 0
		mem8[out + 97] = t0

		// hash bytes (32 or 48)
		i = 0
		// prove: invariant abi.arg0 == old(abi.arg0) && abi.arg1 == old(abi.arg1) && abi.arg2 == old(abi.arg2)
		// prove: invariant abi.arg4 <=u old(abi.arg2)
		// prove: decreases old(abi.arg2) - abi.arg4
		while i <u hlen do
			t0 = mem8[hp + i]
			t1 = i
			t1 += 98
			mem8[out + t1] = t0
			i += 1
		end
		rv = hlen
		rv += 98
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

// ---- Internal: tls13_verify_ecdsa_der(pub65, msg, msg_len, sig_der, sig_len) -> bool ----
// Verifies DER-encoded ECDSA-P256-SHA256 signature over msg[0..msg_len).
align 16
tls13_verify_ecdsa_der:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let pub_s @ abi.s0, msg_s @ abi.s1, cur_s @ abi.s2, rem_s @ abi.s3, ok_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(seq_el: asn1.Asn1Elem, r_el: asn1.Asn1Elem, s_el: asn1.Asn1Elem, sig64: u8[64], tmp32: u8[32], hash32: u8[32], mlen_v: u64), align 16
			pub_s = a0
			msg_s = a1
			mem64[stack + frame.mlen_v] = a2
			cur_s = a3
			rem_s = a4
			ok_s = 0

			// Expect outer SEQUENCE spanning entire sig_der
			a0 = cur_s
			a1 = rem_s
			a2 = asn1.ASN1_SEQ
			addr_stack @a3, frame.seq_el
			invoke asn1.expect_tag
			if rv0 ~= 0 then
				t0 = mem64[stack + frame.seq_el + asn1.Asn1Elem.total_len]
				if t0 == rem_s then
					cur_s = mem64[stack + frame.seq_el + asn1.Asn1Elem.val_ptr]
					rem_s = mem64[stack + frame.seq_el + asn1.Asn1Elem.val_len]

					a0 = cur_s
					a1 = rem_s
					a2 = asn1.ASN1_INT
					addr_stack @a3, frame.r_el
					invoke asn1.expect_tag
					if rv0 ~= 0 then
						t0 = mem64[stack + frame.r_el + asn1.Asn1Elem.total_len]
						cur_s += t0
						rem_s -= t0

						a0 = cur_s
						a1 = rem_s
						a2 = asn1.ASN1_INT
						addr_stack @a3, frame.s_el
						invoke asn1.expect_tag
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
								invoke asn1.read_uint_bytes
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
										invoke asn1.read_uint_bytes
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

												// Hash msg and verify ECDSA P-256
												a0 = msg_s
												a1 = mem64[stack + frame.mlen_v]
												addr_stack @a2, frame.hash32
												invoke sha.hash

												a0 = pub_s
												addr_stack @a1, frame.hash32
												addr_stack @a2, frame.sig64
												invoke p256.verify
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

// ---- Internal: tls13_verify_ecdsa_p384_der(pub97, msg, msg_len, sig_der, sig_len) -> bool ----
// Verifies DER-encoded ECDSA-P384-SHA384 signature over msg[0..msg_len).
align 16
tls13_verify_ecdsa_p384_der:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let pub_s @ abi.s0, msg_s @ abi.s1, cur_s @ abi.s2, rem_s @ abi.s3, ok_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(seq_el: asn1.Asn1Elem, r_el: asn1.Asn1Elem, s_el: asn1.Asn1Elem, sig96: u8[96], tmp48: u8[48], hash48: u8[48], mlen_v: u64), align 16
			pub_s = a0
			msg_s = a1
			mem64[stack + frame.mlen_v] = a2
			cur_s = a3
			rem_s = a4
			ok_s = 0

			// Expect outer SEQUENCE spanning entire sig_der
			a0 = cur_s
			a1 = rem_s
			a2 = asn1.ASN1_SEQ
			addr_stack @a3, frame.seq_el
			invoke asn1.expect_tag
			if rv0 ~= 0 then
				t0 = mem64[stack + frame.seq_el + asn1.Asn1Elem.total_len]
				if t0 == rem_s then
					cur_s = mem64[stack + frame.seq_el + asn1.Asn1Elem.val_ptr]
					rem_s = mem64[stack + frame.seq_el + asn1.Asn1Elem.val_len]

					a0 = cur_s
					a1 = rem_s
					a2 = asn1.ASN1_INT
					addr_stack @a3, frame.r_el
					invoke asn1.expect_tag
					if rv0 ~= 0 then
						t0 = mem64[stack + frame.r_el + asn1.Asn1Elem.total_len]
						cur_s += t0
						rem_s -= t0

						a0 = cur_s
						a1 = rem_s
						a2 = asn1.ASN1_INT
						addr_stack @a3, frame.s_el
						invoke asn1.expect_tag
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
								invoke asn1.read_uint_bytes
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
										invoke asn1.read_uint_bytes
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

												// Hash msg with SHA-384 and verify ECDSA P-384
												a0 = msg_s
												a1 = mem64[stack + frame.mlen_v]
												addr_stack @a2, frame.hash48
												invoke sha512.hash_384

												a0 = pub_s
												addr_stack @a1, frame.hash48
												addr_stack @a2, frame.sig96
												invoke p384.verify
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

// ---- Public: client_init(conn: *Tls13Conn, cfg: *const Tls13ClientCfg): bool ----
align 16
client_init:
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
									invoke csprng.init

									// Init transcript SHA-256 + SHA-384 & key schedule
									a0 = conn_s
									a0 += Tls13Conn.hs_hash
									invoke sha.init

									a0 = conn_s
									a0 += Tls13Conn.hs_hash384
									invoke sha512.init_384

									a0 = conn_s
									a0 += Tls13Conn.ks
									invoke rec.key_schedule_init

									t0 = TLS_GROUP_X25519
									mem16[conn_s + Tls13Conn.key_group] = t0

									// Generate ephemeral X25519 keypair
									a0 = conn_s
									a0 += Tls13Conn.rng
									a1 = conn_s
									a1 += Tls13Conn.e_priv
									a2 = 32
									invoke csprng.fill_bytes

									a0 = conn_s
									a0 += Tls13Conn.e_pub
									a1 = conn_s
									a1 += Tls13Conn.e_priv
									invoke x25519.pubkey
								end
							end
						end
					end
				end
			end
		end
		ret
	end

// ---- Public: server_init(conn: *Tls13Conn, cfg: *const Tls13ServerCfg): bool ----
align 16
server_init:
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
							invoke csprng.init

							// Init transcript SHA-256 + SHA-384 & key schedule
							a0 = conn_s
							a0 += Tls13Conn.hs_hash
							invoke sha.init

							a0 = conn_s
							a0 += Tls13Conn.hs_hash384
							invoke sha512.init_384

							a0 = conn_s
							a0 += Tls13Conn.ks
							invoke rec.key_schedule_init

							t0 = TLS_GROUP_X25519
							mem16[conn_s + Tls13Conn.key_group] = t0

							// Generate ephemeral X25519 keypair
							a0 = conn_s
							a0 += Tls13Conn.rng
							a1 = conn_s
							a1 += Tls13Conn.e_priv
							a2 = 32
							invoke csprng.fill_bytes

							a0 = conn_s
							a0 += Tls13Conn.e_pub
							a1 = conn_s
							a1 += Tls13Conn.e_priv
							invoke x25519.pubkey
						end
					end
				end
			end
		end
		ret
	end

// ---- Internal: tls13_build_client_hello(conn, out, out_cap, raw_mode) -> (usize, bool) ----
// Emits ClientHello (with 5B TLS record header if raw_mode==0, or raw handshake bytes if raw_mode!=0),
// updates both SHA-256 and SHA-384 transcripts. Uses conn.client_sid & conn.key_group.
align 16
tls13_build_client_hello:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let conn_s @ abi.s0, out_s @ abi.s1, pos_s @ abi.s2
		let cfg_s @ abi.s3, ext_pos_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ok_v: u64, raw_v: u64, hs_off: u64), align 16
			conn_s = a0
			out_s = a1
			mem64[stack + frame.raw_v] = a3
			t0 = 0
			mem64[stack + frame.ok_v] = t0
			pos_s = 0

			cfg_s = mem64[conn_s + Tls13Conn.cfg_ptr]
			// Compute required minimum capacity: 512 + alpn_len + quic_tp_len
			t0 = 512
			t1 = mem64[cfg_s + Tls13ClientCfg.alpn_len]
			if t1 <=u 255 then
				t0 += t1
			end
			t1 = mem64[cfg_s + Tls13ClientCfg.quic_tp_len]
			if t1 <=u 512 then
				t0 += t1
			end

			if a2 >=u t0 then
				// Optional 5B TLS record header when raw_mode == 0
				t0 = mem64[stack + frame.raw_v]
				if t0 == 0 then
					t0 = TLS_CT_HANDSHAKE
					mem8[out_s + 0] = t0
					t0 = 0x03
					mem8[out_s + 1] = t0
					t0 = 0x01
					mem8[out_s + 2] = t0
					pos_s = 5
				else
					pos_s = 0
				end
				mem64[stack + frame.hs_off] = pos_s

				// Handshake header (4B): 0x01, len24 (patched later)
				t0 = TLS_HS_CLIENT_HELLO
				mem8[out_s + pos_s] = t0
				pos_s += 4

				// legacy_version = 0x0303
				t0 = 0x03
				mem8[out_s + pos_s] = t0
				pos_s += 1
				mem8[out_s + pos_s] = t0
				pos_s += 1

				// random (32B)
				a0 = conn_s
				a0 += Tls13Conn.rng
				a1 = out_s
				a1 += pos_s
				a2 = 32
				invoke csprng.fill_bytes
				pos_s += 32

				// legacy_session_id (conn.client_sid[0..client_sid_len))
				t0 = mem32[conn_s + Tls13Conn.client_sid_len]
				mem8[out_s + pos_s] = t0
				pos_s += 1
				if t0 ~= 0 then
					a0 = out_s
					a0 += pos_s
					a1 = conn_s
					a1 += Tls13Conn.client_sid
					a2 = t0
					invoke tls13_memcpy
					t0 = mem32[conn_s + Tls13Conn.client_sid_len]
					pos_s += t0
				end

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
					t1 = TLS_AES_256_GCM_SHA384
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
						t1 = 0x02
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
							// Advertise all 3: 0x1301, 0x1302, 0x1303
							t1 = 0x00
							mem8[out_s + pos_s] = t1
							pos_s += 1
							t1 = 0x06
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
							t1 = 0x02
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

				// 1. SNI extension (0x0000)
				t0 = mem64[cfg_s + Tls13ClientCfg.sni_len]
				if t0 ~= 0 then
					if t0 <=u 253 then
						t1 = 0
						mem8[out_s + pos_s] = t1
						pos_s += 1
						mem8[out_s + pos_s] = t1
						pos_s += 1
						t1 = t0
						t1 += 5
						a0 = t1
						a0 >>= 8
						mem8[out_s + pos_s] = a0
						pos_s += 1
						mem8[out_s + pos_s] = t1
						pos_s += 1
						t1 = t0
						t1 += 3
						a0 = t1
						a0 >>= 8
						mem8[out_s + pos_s] = a0
						pos_s += 1
						mem8[out_s + pos_s] = t1
						pos_s += 1
						t1 = 0
						mem8[out_s + pos_s] = t1
						pos_s += 1
						a0 = t0
						a0 >>= 8
						mem8[out_s + pos_s] = a0
						pos_s += 1
						mem8[out_s + pos_s] = t0
						pos_s += 1
						a0 = out_s
						a0 += pos_s
						a1 = mem64[cfg_s + Tls13ClientCfg.sni_ptr]
						a2 = t0
						invoke tls13_memcpy
						t0 = mem64[cfg_s + Tls13ClientCfg.sni_len]
						pos_s += t0
					end
				end

				// 2..4. Static extensions: supported_groups (x25519+p256), sig_algs, supported_versions (35B)
				a0 = out_s
				a0 += pos_s
				addr @a1, tls13_ch_static_exts
				a2 = 35
				invoke tls13_memcpy
				pos_s += 35

				// 5. Optional ALPN extension (0x0010)
				t0 = mem64[cfg_s + Tls13ClientCfg.alpn_ptr]
				t1 = mem64[cfg_s + Tls13ClientCfg.alpn_len]
				if t0 ~= 0 then
					if t1 >=u 2 then
						if t1 <=u 255 then
							a0 = 0x00
							mem8[out_s + pos_s] = a0
							pos_s += 1
							a0 = 0x10
							mem8[out_s + pos_s] = a0
							pos_s += 1
							a0 = t1
							a0 += 2
							a1 = a0
							a1 >>= 8
							mem8[out_s + pos_s] = a1
							pos_s += 1
							mem8[out_s + pos_s] = a0
							pos_s += 1
							a1 = t1
							a1 >>= 8
							mem8[out_s + pos_s] = a1
							pos_s += 1
							mem8[out_s + pos_s] = t1
							pos_s += 1
							a0 = out_s
							a0 += pos_s
							a1 = t0
							a2 = t1
							invoke tls13_memcpy
							t1 = mem64[cfg_s + Tls13ClientCfg.alpn_len]
							pos_s += t1
						end
					end
				end

				// 6. Optional QUIC transport_parameters extension (0x0039)
				t0 = mem64[cfg_s + Tls13ClientCfg.quic_tp_ptr]
				t1 = mem64[cfg_s + Tls13ClientCfg.quic_tp_len]
				if t0 ~= 0 then
					if t1 >=u 1 then
						if t1 <=u 512 then
							a0 = 0x00
							mem8[out_s + pos_s] = a0
							pos_s += 1
							a0 = 0x39
							mem8[out_s + pos_s] = a0
							pos_s += 1
							a1 = t1
							a1 >>= 8
							mem8[out_s + pos_s] = a1
							pos_s += 1
							mem8[out_s + pos_s] = t1
							pos_s += 1
							a0 = out_s
							a0 += pos_s
							a1 = t0
							a2 = t1
							invoke tls13_memcpy
							t1 = mem64[cfg_s + Tls13ClientCfg.quic_tp_len]
							pos_s += t1
						end
					end
				end

				// 7. key_share extension (0x0033): X25519 (32B) or P-256 (65B)
				t0 = mem16[conn_s + Tls13Conn.key_group]
				if t0 == TLS_GROUP_SECP256R1 then
					// ext_len = 71 (0x47), client_shares_len = 69 (0x45), group = 0x0017, klen = 65 (0x41)
					t1 = 0x00
					mem8[out_s + pos_s] = t1
					pos_s += 1
					t1 = 0x33
					mem8[out_s + pos_s] = t1
					pos_s += 1
					t1 = 0x00
					mem8[out_s + pos_s] = t1
					pos_s += 1
					t1 = 0x47
					mem8[out_s + pos_s] = t1
					pos_s += 1
					t1 = 0x00
					mem8[out_s + pos_s] = t1
					pos_s += 1
					t1 = 0x45
					mem8[out_s + pos_s] = t1
					pos_s += 1
					t1 = 0x00
					mem8[out_s + pos_s] = t1
					pos_s += 1
					t1 = 0x17
					mem8[out_s + pos_s] = t1
					pos_s += 1
					t1 = 0x00
					mem8[out_s + pos_s] = t1
					pos_s += 1
					t1 = 0x41
					mem8[out_s + pos_s] = t1
					pos_s += 1
					a0 = out_s
					a0 += pos_s
					a1 = conn_s
					a1 += Tls13Conn.e_pub
					a2 = 65
					invoke tls13_memcpy
					pos_s += 65
				else
					// X25519: ext_len = 38 (0x26), client_shares_len = 36 (0x24), group = 0x001D, klen = 32 (0x20)
					t1 = 0x00
					mem8[out_s + pos_s] = t1
					pos_s += 1
					t1 = 0x33
					mem8[out_s + pos_s] = t1
					pos_s += 1
					t1 = 0x00
					mem8[out_s + pos_s] = t1
					pos_s += 1
					t1 = 0x26
					mem8[out_s + pos_s] = t1
					pos_s += 1
					t1 = 0x00
					mem8[out_s + pos_s] = t1
					pos_s += 1
					t1 = 0x24
					mem8[out_s + pos_s] = t1
					pos_s += 1
					t1 = 0x00
					mem8[out_s + pos_s] = t1
					pos_s += 1
					t1 = 0x1d
					mem8[out_s + pos_s] = t1
					pos_s += 1
					t1 = 0x00
					mem8[out_s + pos_s] = t1
					pos_s += 1
					t1 = 0x20
					mem8[out_s + pos_s] = t1
					pos_s += 1
					a0 = out_s
					a0 += pos_s
					a1 = conn_s
					a1 += Tls13Conn.e_pub
					a2 = 32
					invoke tls13_memcpy
					pos_s += 32
				end

				// Patch extensions length at ext_pos_s
				t0 = pos_s
				t0 -= ext_pos_s
				t0 -= 2
				t1 = t0
				t1 >>= 8
				mem8[out_s + ext_pos_s] = t1
				ext_pos_s += 1
				mem8[out_s + ext_pos_s] = t0

				// Patch handshake body length (be24 at out_s + hs_off + 1..3)
				a0 = mem64[stack + frame.hs_off]
				t0 = pos_s
				t0 -= a0
				t0 -= 4
				t1 = t0
				t1 >>= 16
				a1 = a0
				a1 += 1
				mem8[out_s + a1] = t1
				t1 = t0
				t1 >>= 8
				a1 += 1
				mem8[out_s + a1] = t1
				a1 += 1
				mem8[out_s + a1] = t0

				// Patch record length if raw_mode == 0
				t0 = mem64[stack + frame.raw_v]
				if t0 == 0 then
					t0 = pos_s
					t0 -= 5
					t1 = t0
					t1 >>= 8
					mem8[out_s + 3] = t1
					mem8[out_s + 4] = t0
				end

				// Update both SHA-256 and SHA-384 transcripts with ClientHello handshake message
				a1 = mem64[stack + frame.hs_off]
				a2 = pos_s
				a2 -= a1
				a1 += out_s
				a0 = conn_s
				invoke tls13_transcript_update

				t0 = 1
				mem64[stack + frame.ok_v] = t0
			end

			rv0 = pos_s
			rv1 = mem64[stack + frame.ok_v]
		end
		ret
	end

// ---- Public: client_start(conn: *Tls13Conn, out: *u8, out_cap: usize): (usize, bool) ----
// Emits RFC 8446 ClientHello TLS record into out, updates transcript hash, transitions to WAIT_SH.
align 16
client_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let conn_s @ abi.s0, out_s @ abi.s1, cap_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			conn_s = a0
			out_s = a1
			cap_s = a2
			rv0 = 0
			rv1 = 0

			t0 = mem32[conn_s + Tls13Conn.role]
			t1 = mem32[conn_s + Tls13Conn.state]
			if t0 == TLS_ROLE_CLIENT then
				if t1 == TLS_ST_INIT then
					// Generate 32B legacy_session_id for RFC 8446 middlebox compat
					t0 = 32
					mem32[conn_s + Tls13Conn.client_sid_len] = t0:32
					a0 = conn_s
					a0 += Tls13Conn.rng
					a1 = conn_s
					a1 += Tls13Conn.client_sid
					a2 = 32
					invoke csprng.fill_bytes

					a0 = conn_s
					a1 = out_s
					a2 = cap_s
					a3 = 0
					invoke tls13_build_client_hello
					if rv1 ~= 0 then
						t0 = TLS_ST_WAIT_SH
						mem32[conn_s + Tls13Conn.state] = t0:32
					end
				end
			end
		end
		ret
	end

// ---- Internal: tls13_client_handle_sh(conn, hs_msg, hs_len, io) -> bool ----
// Parses ServerHello or HelloRetryRequest (full handshake msg including 4B header).
// Enforces downgrade sentinel, session_id echo, duplicate-extension rejection, P-256/X25519 ECDH,
// 0x1301/0x1302/0x1303 key schedule, and immediate e_priv zeroization.
align 16
tls13_client_handle_sh:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let conn_s @ abi.s0, msg_s @ abi.s1, mlen_s @ abi.s2
		let pos_s @ abi.s3, peer_pub_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(shared32: u8[32], sh_hash: u8[48], mh_buf: u8[56], seen: u16[16], seen_cnt: u64, ext_end: u64, cipher_v: u64, flags_v: u64, is_hrr: u64, hrr_grp: u64, io_p: u64, ok_v: u64), align 16
			conn_s = a0
			msg_s = a1
			mlen_s = a2
			mem64[stack + frame.io_p] = a3
			peer_pub_s = 0
			t0 = 0
			mem64[stack + frame.flags_v] = t0
			mem64[stack + frame.is_hrr] = t0
			mem64[stack + frame.hrr_grp] = t0
			mem64[stack + frame.seen_cnt] = t0
			mem64[stack + frame.ok_v] = t0

			// Minimum ServerHello: 4(hdr) + 2(ver) + 32(rand) + 1(sid_len) + 2(cs) + 1(comp) + 2(ext_len) = 44
			if mlen_s >=u 44 then
				// Check legacy_version == 0x0303
				t0 = mem8[msg_s + 4]
				t1 = mem8[msg_s + 5]
				if t0 == 0x03 then
					if t1 == 0x03 then
						// Check HelloRetryRequest sentinel random
						a0 = msg_s
						a0 += 6
						addr @a1, tls13_hrr_random
						a2 = 32
						invoke tls13_ct_eq
						mem64[stack + frame.is_hrr] = rv0

						// Reject second HRR, or reject DOWNGRD\x01 / DOWNGRD\x00 on normal SH
						if rv0 ~= 0 then
							a0 = 1
							t0 = mem8[conn_s + Tls13Conn.hrr_done]
							if t0 ~= 0 then
								a0 = 0
							end
						else
							a0 = msg_s
							a0 += 30
							addr @a1, tls13_downgrd_12
							a2 = 8
							invoke tls13_ct_eq
							if rv0 ~= 0 then
								a0 = 0
							else
								a0 = msg_s
								a0 += 30
								addr @a1, tls13_downgrd_11
								a2 = 8
								invoke tls13_ct_eq
								if rv0 ~= 0 then
									a0 = 0
								else
									a0 = 1
								end
							end
						end

						if a0 ~= 0 then
							// Verify legacy_session_id_echo matches conn.client_sid exactly
							t0 = mem8[msg_s + 38]
							t1 = mem32[conn_s + Tls13Conn.client_sid_len]
							if t0 == t1 then
								if t0 <=u 32 then
									a0 = 1
									if t0 ~= 0 then
										a0 = msg_s
										a0 += 39
										a1 = conn_s
										a1 += Tls13Conn.client_sid
										a2 = t0
										invoke tls13_ct_eq
										a0 := rv0
									end
									if a0 ~= 0 then
										t0 = mem8[msg_s + 38]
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

											// Check supported cipher (0x1301, 0x1302, 0x1303) & cipher_pref & HRR consistency
											a0 = 0
											t1 = TLS_AES_128_GCM_SHA256
											if t0 == t1 then
												a0 = 1
											else
												t1 = TLS_AES_256_GCM_SHA384
												if t0 == t1 then
													a0 = 1
												else
													t1 = TLS_CHACHA20_POLY1305_SHA256
													if t0 == t1 then
														a0 = 1
													end
												end
											end
											a1 = mem64[conn_s + Tls13Conn.cfg_ptr]
											a2 = mem32[a1 + Tls13ClientCfg.cipher_pref]
											if a2 ~= 0 then
												if a2 ~= t0 then
													a0 = 0
												end
											end
											a1 = mem8[conn_s + Tls13Conn.hrr_done]
											if a1 ~= 0 then
												a2 = mem32[conn_s + Tls13Conn.cipher]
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

													// Parse ServerHello / HRR extensions (rejecting duplicates)
													while pos_s <u t1 do
														a0 = pos_s
														a0 += 4
														if a0 >u t1 then
															t0 = 0
															mem64[stack + frame.flags_v] = t0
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
															t0 = 0
															mem64[stack + frame.flags_v] = t0
															break
														end

														// Check for duplicate extension type
														a0 = mem64[stack + frame.seen_cnt]
														addr_stack @a3, frame.seen
														t0 = 0
														t1 = 0              // dup flag
														while t0 <u a0 do
															a4 = mem16[a3 + t0 * 2]
															if a4 == a1 then
																t1 = 1
																break
															end
															t0 += 1
														end
														if t1 ~= 0 then
															t0 = 0
															mem64[stack + frame.flags_v] = t0
															break
														end
														if a0 <u 16 then
															mem16[a3 + a0 * 2] = a1
															a0 += 1
															mem64[stack + frame.seen_cnt] = a0
														else
															t0 = 0
															mem64[stack + frame.flags_v] = t0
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
																		t0 = mem64[stack + frame.flags_v]
																		t0 |= 1
																		mem64[stack + frame.flags_v] = t0
																	end
																end
															end
														else
															if a1 == TLS_EXT_KEY_SHARE then
																t0 = mem64[stack + frame.is_hrr]
																if t0 ~= 0 then
																	// HRR key_share: 2-byte selected_group
																	if a2 == 2 then
																		a3 = mem8[msg_s + pos_s]
																		a3 <<= 8
																		t0 = pos_s
																		t0 += 1
																		t0 = mem8[msg_s + t0]
																		a3 |= t0
																		t1 = mem16[conn_s + Tls13Conn.key_group]
																		if a3 ~= t1 then
																			if a3 == TLS_GROUP_SECP256R1 then
																				mem64[stack + frame.hrr_grp] = a3
																				t0 = mem64[stack + frame.flags_v]
																				t0 |= 2
																				mem64[stack + frame.flags_v] = t0
																			elseif a3 == TLS_GROUP_X25519 then
																				mem64[stack + frame.hrr_grp] = a3
																				t0 = mem64[stack + frame.flags_v]
																				t0 |= 2
																				mem64[stack + frame.flags_v] = t0
																			end
																		end
																	end
																else
																	// Normal ServerHello key_share: group(2) + klen(2) + key
																	if a2 >=u 4 then
																		a3 = mem8[msg_s + pos_s]
																		a3 <<= 8
																		t0 = pos_s
																		t0 += 1
																		t0 = mem8[msg_s + t0]
																		a3 |= t0            // group
																		t1 = pos_s
																		t1 += 2
																		t0 = mem8[msg_s + t1]
																		t0 <<= 8
																		t1 += 1
																		t1 = mem8[msg_s + t1]
																		t0 |= t1            // klen

																		t1 = mem16[conn_s + Tls13Conn.key_group]
																		if a3 == t1 then
																			if a3 == TLS_GROUP_X25519 then
																				if a2 == 36 then
																					if t0 == 32 then
																						peer_pub_s = msg_s
																						peer_pub_s += pos_s
																						peer_pub_s += 4
																						t0 = mem64[stack + frame.flags_v]
																						t0 |= 2
																						mem64[stack + frame.flags_v] = t0
																					end
																				end
																			elseif a3 == TLS_GROUP_SECP256R1 then
																				if a2 == 69 then
																					if t0 == 65 then
																						peer_pub_s = msg_s
																						peer_pub_s += pos_s
																						peer_pub_s += 4
																						t0 = mem8[peer_pub_s]
																						if t0 == 0x04 then
																							t0 = mem64[stack + frame.flags_v]
																							t0 |= 2
																							mem64[stack + frame.flags_v] = t0
																						end
																					end
																				end
																			end
																		end
																	end
																end
															end
														end

														pos_s += a2
														t1 = mem64[stack + frame.ext_end]
													end

													t0 = mem64[stack + frame.flags_v]
													if t0 == 3 then
														t0 = mem64[stack + frame.is_hrr]
														if t0 ~= 0 then
															// ---- HelloRetryRequest path (RFC 8446 §4.4.1) ----
															// 1. Replace SHA-256 transcript with message_hash(CH1) || HRR
															t0 = TLS_AES_128_GCM_SHA256
															mem32[conn_s + Tls13Conn.cipher] = t0:32
															a0 = conn_s
															addr_stack @a1, frame.mh_buf + 4
															invoke tls13_transcript_digest
															t0 = TLS_HS_MESSAGE_HASH
															mem8[stack + frame.mh_buf + 0] = t0
															t0 = 0
															mem8[stack + frame.mh_buf + 1] = t0
															mem8[stack + frame.mh_buf + 2] = t0
															t0 = 32
															mem8[stack + frame.mh_buf + 3] = t0
															a0 = conn_s
															a0 += Tls13Conn.hs_hash
															invoke sha.init
															a0 = conn_s
															a0 += Tls13Conn.hs_hash
															addr_stack @a1, frame.mh_buf
															a2 = 36
															invoke sha.update

															// 2. Replace SHA-384 transcript with message_hash(CH1) || HRR
															t0 = TLS_AES_256_GCM_SHA384
															mem32[conn_s + Tls13Conn.cipher] = t0:32
															a0 = conn_s
															addr_stack @a1, frame.mh_buf + 4
															invoke tls13_transcript_digest
															t0 = TLS_HS_MESSAGE_HASH
															mem8[stack + frame.mh_buf + 0] = t0
															t0 = 0
															mem8[stack + frame.mh_buf + 1] = t0
															mem8[stack + frame.mh_buf + 2] = t0
															t0 = 48
															mem8[stack + frame.mh_buf + 3] = t0
															a0 = conn_s
															a0 += Tls13Conn.hs_hash384
															invoke sha512.init_384
															a0 = conn_s
															a0 += Tls13Conn.hs_hash384
															addr_stack @a1, frame.mh_buf
															a2 = 52
															invoke sha512.update_384

															// 3. Hash HRR into both transcripts
															a0 = conn_s
															a1 = msg_s
															a2 = mlen_s
															invoke tls13_transcript_update

															// 4. Record selected cipher, hrr_done = 1, key_group = hrr_grp
															t0 = mem64[stack + frame.cipher_v]
															mem32[conn_s + Tls13Conn.cipher] = t0:32
															t0 = 1
															mem8[conn_s + Tls13Conn.hrr_done] = t0
															t0 = mem64[stack + frame.hrr_grp]
															mem16[conn_s + Tls13Conn.key_group] = t0

															// 5. Generate new ephemeral keypair for hrr_grp
															a0 = 0
															if t0 == TLS_GROUP_SECP256R1 then
																pos_s = 0
																while pos_s <u 8 do
																	a0 = conn_s
																	a0 += Tls13Conn.rng
																	a1 = conn_s
																	a1 += Tls13Conn.e_priv
																	a2 = 32
																	invoke csprng.fill_bytes
																	a0 = conn_s
																	a0 += Tls13Conn.e_pub
																	a1 = conn_s
																	a1 += Tls13Conn.e_priv
																	invoke p256.pubkey
																	if rv0 ~= 0 then
																		a0 = 1
																		break
																	end
																	pos_s += 1
																	a0 = 0
																end
															else
																a0 = conn_s
																a0 += Tls13Conn.rng
																a1 = conn_s
																a1 += Tls13Conn.e_priv
																a2 = 32
																invoke csprng.fill_bytes
																a0 = conn_s
																a0 += Tls13Conn.e_pub
																a1 = conn_s
																a1 += Tls13Conn.e_priv
																invoke x25519.pubkey
																a0 := rv0
															end

															// 6. Emit CH2 into io.tx_buf
															if a0 ~= 0 then
																t1 = mem64[stack + frame.io_p]
																t0 = mem64[t1 + Tls13Io.tx_len]
																a1 = mem64[t1 + Tls13Io.tx_buf]
																a1 += t0
																a2 = mem64[t1 + Tls13Io.tx_cap]
																a2 -= t0
																a3 = mem8[conn_s + Tls13Conn.quic_mode]
																a0 = conn_s
																invoke tls13_build_client_hello
																if rv1 ~= 0 then
																	t1 = mem64[stack + frame.io_p]
																	t0 = mem64[t1 + Tls13Io.tx_len]
																	t0 += rv0
																	mem64[t1 + Tls13Io.tx_len] = t0
																	t0 = 1
																	mem64[stack + frame.ok_v] = t0
																end
															end
														else
															// ---- Normal ServerHello path ----
															t0 = mem64[stack + frame.cipher_v]
															mem32[conn_s + Tls13Conn.cipher] = t0:32

															// Hash ServerHello into both transcripts
															a0 = conn_s
															a1 = msg_s
															a2 = mlen_s
															invoke tls13_transcript_update

															// Compute ECDH shared secret (X25519 or P-256)
															addr_stack @a0, frame.shared32
															a1 = conn_s
															a1 += Tls13Conn.e_priv
															a2 = peer_pub_s
															t0 = mem16[conn_s + Tls13Conn.key_group]
															if t0 == TLS_GROUP_SECP256R1 then
																invoke p256.shared_secret
															else
																invoke x25519.shared_secret
															end
															pos_s = rv0

															// P1 #10: Immediately zero conn.e_priv (32B) after ECDH
															t0 = 0
															mem64[conn_s + Tls13Conn.e_priv + 0] = t0
															mem64[conn_s + Tls13Conn.e_priv + 8] = t0
															mem64[conn_s + Tls13Conn.e_priv + 16] = t0
															mem64[conn_s + Tls13Conn.e_priv + 24] = t0

															if pos_s ~= 0 then
																// Init key schedule for selected cipher
																a0 = conn_s
																a0 += Tls13Conn.ks
																a1 = mem32[conn_s + Tls13Conn.cipher]
																invoke rec.key_schedule_init_cipher

																// Derive handshake traffic secrets
																a0 = conn_s
																addr_stack @a1, frame.sh_hash
																invoke tls13_transcript_digest

																a0 = conn_s
																a0 += Tls13Conn.ks
																addr_stack @a1, frame.shared32
																a2 = 32
																addr_stack @a3, frame.sh_hash
																invoke rec.derive_handshake
																if rv0 ~= 0 then
																	// Client rx = s_hs_secret, tx = c_hs_secret
																	a0 = conn_s
																	a0 += Tls13Conn.rx
																	a1 = mem32[conn_s + Tls13Conn.cipher]
																	a2 = conn_s
																	a2 += Tls13Conn.ks
																	a2 += rec.Tls13KeySched.s_hs_secret
																	invoke rec.traffic_init
																	if rv0 ~= 0 then
																		a0 = conn_s
																		a0 += Tls13Conn.tx
																		a1 = mem32[conn_s + Tls13Conn.cipher]
																		a2 = conn_s
																		a2 += Tls13Conn.ks
																		a2 += rec.Tls13KeySched.c_hs_secret
																		invoke rec.traffic_init
																		if rv0 ~= 0 then
																			t0 = TLS_ST_WAIT_EE
																			mem32[conn_s + Tls13Conn.state] = t0:32
																			t0 = 1
																			mem64[stack + frame.ok_v] = t0
																		end
																	end
																end
															end

															// Scrub shared32 and sh_hash on stack
															t0 = 0
															mem64[stack + frame.shared32 + 0] = t0
															mem64[stack + frame.shared32 + 8] = t0
															mem64[stack + frame.shared32 + 16] = t0
															mem64[stack + frame.shared32 + 24] = t0
															mem64[stack + frame.sh_hash + 0] = t0
															mem64[stack + frame.sh_hash + 8] = t0
															mem64[stack + frame.sh_hash + 16] = t0
															mem64[stack + frame.sh_hash + 24] = t0
															mem64[stack + frame.sh_hash + 32] = t0
															mem64[stack + frame.sh_hash + 40] = t0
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
			rv0 = mem64[stack + frame.ok_v]
		end
		ret
	end

// ---- Internal: tls13_client_handle_ee(conn, msg, mlen) -> bool ----
// Parses EncryptedExtensions (ALPN 0x0010, QUIC transport_parameters 0x0039),
// updates transcript hash, transitions to TLS_ST_WAIT_CERT.
align 16
tls13_client_handle_ee:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let conn_s @ abi.s0, msg_s @ abi.s1, mlen_s @ abi.s2
		let pos_s @ abi.s3, ok_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			conn_s = a0
			msg_s = a1
			mlen_s = a2
			ok_s = 0

			if mlen_s >=u 6 then
				t1 = mem8[msg_s + 4]
				t1 <<= 8
				t0 = mem8[msg_s + 5]
				t1 |= t0
				t1 += 6
				if t1 == mlen_s then
					pos_s = 6
					ok_s = 1
					while pos_s <u mlen_s do
						a0 = pos_s
						a0 += 4
						if a0 >u mlen_s then
							ok_s = 0
							break
						end
						a1 = mem8[msg_s + pos_s]
						a1 <<= 8
						pos_s += 1
						a2 = mem8[msg_s + pos_s]
						a1 |= a2
						pos_s += 1              // ext_type

						a2 = mem8[msg_s + pos_s]
						a2 <<= 8
						pos_s += 1
						a3 = mem8[msg_s + pos_s]
						a2 |= a3
						pos_s += 1              // ext_len

						a0 = pos_s
						a0 += a2
						if a0 >u mlen_s then
							ok_s = 0
							break
						end

						if a1 == TLS_EXT_ALPN then
							// RFC 7301: be16(list_len) + u8(proto_len) + proto_bytes
							if a2 >=u 4 then
								t0 = mem8[msg_s + pos_s]
								t0 <<= 8
								t1 = pos_s
								t1 += 1
								t1 = mem8[msg_s + t1]
								t0 |= t1        // list_len
								t1 = t0
								t1 += 2
								if t1 == a2 then
									t1 = pos_s
									t1 += 2
									t1 = mem8[msg_s + t1]   // proto_len
									a3 = t1
									a3 += 1
									if a3 == t0 then
										if t1 >=u 1 then
											if t1 <=u TLS_ALPN_CAP then
												mem32[conn_s + Tls13Conn.alpn_len] = t1:32
												a0 = conn_s
												a0 += Tls13Conn.alpn_buf
												a1 = msg_s
												a1 += pos_s
												a1 += 3
												a2 = t1
												invoke tls13_memcpy
												// Reload a2 (ext_len) = proto_len + 3
												a2 = mem32[conn_s + Tls13Conn.alpn_len]
												a2 += 3
											else
												ok_s = 0
												break
											end
										else
											ok_s = 0
											break
										end
									else
										ok_s = 0
										break
									end
								else
									ok_s = 0
									break
								end
							else
								ok_s = 0
								break
							end
						elseif a1 == TLS_EXT_QUIC_TP then
							if a2 <=u TLS_QUIC_TP_CAP then
								mem32[conn_s + Tls13Conn.peer_quic_tp_len] = a2:32
								a0 = conn_s
								a0 += Tls13Conn.peer_quic_tp
								a1 = msg_s
								a1 += pos_s
								// a2 = ext_len
								invoke tls13_memcpy
								a2 = mem32[conn_s + Tls13Conn.peer_quic_tp_len]
							else
								ok_s = 0
								break
							end
						end

						pos_s += a2
					end

					if ok_s ~= 0 then
						a0 = conn_s
						a1 = msg_s
						a2 = mlen_s
						invoke tls13_transcript_update
						t0 = TLS_ST_WAIT_CERT
						mem32[conn_s + Tls13Conn.state] = t0:32
					end
				end
			end
			rv0 = ok_s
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
		let conn_s @ abi.s0, msg_s @ abi.s1, ok_s @ abi.s2
		let pos_s @ abi.s3, count_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ders: u64[8], lens: u64[8], vreq: x509.X509VerifyReq, list_end: u64, mlen_v: u64), align 16
			conn_s = a0
			msg_s = a1
			mem64[stack + frame.mlen_v] = a2
			ok_s = 0

			// Hash Certificate message into transcript & snapshot cert_hash
			a0 = conn_s
			a1 = msg_s
			// a2 already holds mlen
			invoke tls13_transcript_update

			a0 = conn_s
			a1 = conn_s
			a1 += Tls13Conn.cert_hash
			invoke tls13_transcript_digest

			// Minimum: 4(hdr) + 1(ctx_len) + 3(list_len) = 8
			t0 = mem64[stack + frame.mlen_v]
			if t0 >=u 8 then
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
					t0 = mem64[stack + frame.mlen_v]
					if t1 == t0 then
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
									invoke x509.parse
									if rv ~= 0 then
										// Optional cfg.verify_flags: TLS_VERIFY_INSECURE_NO_VERIFY skips
										// chain/validity/hostname checks; the leaf cert stays parsed so the
										// CertificateVerify signature still binds the handshake transcript.
										t1 = mem64[conn_s + Tls13Conn.cfg_ptr]
										t0 = mem32[t1 + Tls13ClientCfg.verify_flags]
										t0 &= TLS_VERIFY_INSECURE_NO_VERIFY
										if t0 ~= 0 then
											t0 = TLS_ST_WAIT_CV
											mem32[conn_s + Tls13Conn.state] = t0:32
											ok_s = 1
										else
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
											t0 = mem32[t1 + Tls13ClientCfg.verify_flags]
											t0 &= TLS_VERIFY_SKIP_HOSTNAME
											mem64[stack + frame.vreq + x509.X509VerifyReq.flags] = t0

											addr_stack @a0, frame.vreq
											invoke x509.verify_chain
											if rv ~= 0 then
												t0 = TLS_ST_WAIT_CV
												mem32[conn_s + Tls13Conn.state] = t0:32
												ok_s = 1
											else
												ok_s = 0
											end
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
// Verifies RFC 8446 §4.4.3 CertificateVerify signature over 130B (SHA-256) or 146B (SHA-384) server context.
align 16
tls13_client_handle_cv:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let conn_s @ abi.s0, msg_s @ abi.s1, mlen_s @ abi.s2
		let ok_s @ abi.s3, sig_len_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(msg146: u8[152], rp: rsa.RsaVerifyParams, alg_v: u64, cv_len: u64), align 16
			conn_s = a0
			msg_s = a1
			mlen_s = a2
			ok_s = 0

			// Minimum: 4(hdr) + 2(alg) + 2(sig_len) = 8
			if mlen_s >=u 8 then
				t1 = mem8[msg_s + 4]
				t1 <<= 8
				t0 = mem8[msg_s + 5]
				t1 |= t0
				mem64[stack + frame.alg_v] = t1

				sig_len_s = mem8[msg_s + 6]
				sig_len_s <<= 8
				t0 = mem8[msg_s + 7]
				sig_len_s |= t0

				t0 = sig_len_s
				t0 += 8
				if t0 == mlen_s then
					// Build 130B (SHA-256) or 146B (SHA-384) signing input from conn.cert_hash
					t0 = mem32[conn_s + Tls13Conn.cipher]
					t1 = TLS_AES_256_GCM_SHA384
					if t0 == t1 then
						a2 = 48
					else
						a2 = 32
					end
					addr_stack @a0, frame.msg146
					a1 = conn_s
					a1 += Tls13Conn.cert_hash
					invoke tls13_build_cv_input
					mem64[stack + frame.cv_len] = rv

					t0 = mem32[conn_s + Tls13Conn.peer_cert + x509.X509Cert.key_type]
					a0 = mem64[stack + frame.alg_v]

					match a0
						when TLS_SIG_ECDSA_SECP256R1_SHA256 then
							if t0 == x509.X509_KEY_P256 then
								t1 = mem64[conn_s + Tls13Conn.peer_cert + x509.X509Cert.pub_len]
								if t1 == 65 then
									a0 = mem64[conn_s + Tls13Conn.peer_cert + x509.X509Cert.pub_ptr]
									addr_stack @a1, frame.msg146
									a2 = mem64[stack + frame.cv_len]
									a3 = msg_s
									a3 += 8
									a4 = sig_len_s
									invoke tls13_verify_ecdsa_der
									ok_s = rv
								end
							end
						when TLS_SIG_ECDSA_SECP384R1_SHA384 then
							if t0 == x509.X509_KEY_P384 then
								t1 = mem64[conn_s + Tls13Conn.peer_cert + x509.X509Cert.pub_len]
								if t1 == 97 then
									a0 = mem64[conn_s + Tls13Conn.peer_cert + x509.X509Cert.pub_ptr]
									addr_stack @a1, frame.msg146
									a2 = mem64[stack + frame.cv_len]
									a3 = msg_s
									a3 += 8
									a4 = sig_len_s
									invoke tls13_verify_ecdsa_p384_der
									ok_s = rv
								end
							end
						when TLS_SIG_ED25519 then
							if t0 == x509.X509_KEY_ED25519 then
								if sig_len_s == 64 then
									a0 = msg_s
									a0 += 8
									addr_stack @a1, frame.msg146
									a2 = mem64[stack + frame.cv_len]
									a3 = mem64[conn_s + Tls13Conn.peer_cert + x509.X509Cert.pub_ptr]
									invoke ed25519.verify
									ok_s = rv
								end
							end
						when TLS_SIG_RSA_PSS_RSAE_SHA256, TLS_SIG_RSA_PSS_RSAE_SHA384, TLS_SIG_RSA_PSS_RSAE_SHA512 then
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
								addr_stack @t1, frame.msg146
								mem64[stack + frame.rp + rsa.RsaVerifyParams.msg] = t1
								t1 = mem64[stack + frame.cv_len]
								mem64[stack + frame.rp + rsa.RsaVerifyParams.msg_len] = t1

								addr_stack @a0, frame.rp
								t0 = mem64[stack + frame.alg_v]
								match t0
									when TLS_SIG_RSA_PSS_RSAE_SHA256 then
										invoke rsa.verify_pss_sha256
										ok_s = rv
									when TLS_SIG_RSA_PSS_RSAE_SHA384 then
										invoke rsa.verify_pss_sha384
										ok_s = rv
									when TLS_SIG_RSA_PSS_RSAE_SHA512 then
										invoke rsa.verify_pss_sha512
										ok_s = rv
								end
							end
					end

					if ok_s ~= 0 then
						// Hash CertificateVerify into transcript
						a0 = conn_s
						a1 = msg_s
						a2 = mlen_s
						invoke tls13_transcript_update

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
// Verifies server Finished (32B or 48B), derives master/app keys, emits CCS + client Finished
// (or raw client Finished in QUIC mode), switches to app keys, and zeroes handshake secrets.
align 16
tls13_client_handle_sfin:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let conn_s @ abi.s0, msg_s @ abi.s1, mlen_s @ abi.s2, io_s @ abi.s3, ok_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(thash: u8[48], exp_fin: u8[48], cfin_msg: u8[56], hlen_v: u64), align 16
			conn_s = a0
			msg_s = a1
			mlen_s = a2
			io_s = a3
			ok_s = 0

			t0 = mem32[conn_s + Tls13Conn.cipher]
			t1 = TLS_AES_256_GCM_SHA384
			if t0 == t1 then
				t0 = 48
			else
				t0 = 32
			end
			mem64[stack + frame.hlen_v] = t0
			t1 = t0
			t1 += 4

			if mlen_s == t1 then
				// Snapshot transcript before server Finished
				a0 = conn_s
				addr_stack @a1, frame.thash
				invoke tls13_transcript_digest

				a0 = mem32[conn_s + Tls13Conn.cipher]
				a1 = conn_s
				a1 += Tls13Conn.ks
				a1 += rec.Tls13KeySched.s_hs_secret
				addr_stack @a2, frame.thash
				addr_stack @a3, frame.exp_fin
				invoke rec.finished_verify_data_cipher
				if rv0 ~= 0 then
					addr_stack @a0, frame.exp_fin
					a1 = msg_s
					a1 += 4
					a2 = mem64[stack + frame.hlen_v]
					invoke tls13_ct_eq
					if rv0 ~= 0 then
						// Hash server Finished into transcript
						a0 = conn_s
						a1 = msg_s
						a2 = mlen_s
						invoke tls13_transcript_update

						// Snapshot post-SF transcript
						a0 = conn_s
						addr_stack @a1, frame.thash
						invoke tls13_transcript_digest

						// Derive master + app secrets
						a0 = conn_s
						a0 += Tls13Conn.ks
						addr_stack @a1, frame.thash
						invoke rec.derive_master
						if rv0 ~= 0 then
							// Build client Finished message (4 + hlen bytes)
							t0 = TLS_HS_FINISHED
							mem8[stack + frame.cfin_msg + 0] = t0
							t0 = 0
							mem8[stack + frame.cfin_msg + 1] = t0
							mem8[stack + frame.cfin_msg + 2] = t0
							t0 = mem64[stack + frame.hlen_v]
							mem8[stack + frame.cfin_msg + 3] = t0

							a0 = mem32[conn_s + Tls13Conn.cipher]
							a1 = conn_s
							a1 += Tls13Conn.ks
							a1 += rec.Tls13KeySched.c_hs_secret
							addr_stack @a2, frame.thash
							addr_stack @a3, frame.cfin_msg + 4
							invoke rec.finished_verify_data_cipher
							if rv0 ~= 0 then
								// Emit client Finished: raw in QUIC mode, or CCS + sealed record in TLS mode
								t0 = mem8[conn_s + Tls13Conn.quic_mode]
								if t0 ~= 0 then
									t0 = mem64[io_s + Tls13Io.tx_len]
									t1 = mem64[io_s + Tls13Io.tx_cap]
									a0 = t0
									a0 += mlen_s
									if a0 <=u t1 then
										a0 = mem64[io_s + Tls13Io.tx_buf]
										a0 += t0
										addr_stack @a1, frame.cfin_msg
										a2 = mlen_s
										invoke tls13_memcpy
										t0 = mem64[io_s + Tls13Io.tx_len]
										t0 += mlen_s
										mem64[io_s + Tls13Io.tx_len] = t0
										rv1 = 1
									else
										rv1 = 0
									end
								else
									// Check io.tx_buf has room for 6B CCS + (mlen_s + 22)B encrypted Finished
									t0 = mem64[io_s + Tls13Io.tx_len]
									t1 = mem64[io_s + Tls13Io.tx_cap]
									a0 = t0
									a0 += mlen_s
									a0 += 28
									if a0 <=u t1 then
										// Emit dummy CCS (6B)
										a0 = mem64[io_s + Tls13Io.tx_buf]
										a0 += t0
										addr @a1, tls13_dummy_ccs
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
										a3 = mlen_s
										a4 = mem64[io_s + Tls13Io.tx_buf]
										a4 += t0
										a5 = mem64[io_s + Tls13Io.tx_cap]
										a5 -= t0
										invoke rec.seal
										if rv1 ~= 0 then
											t0 = mem64[io_s + Tls13Io.tx_len]
											t0 += rv0
											mem64[io_s + Tls13Io.tx_len] = t0
										end
									else
										rv1 = 0
									end
								end

								if rv1 ~= 0 then
									// Switch rx -> s_ap_secret, tx -> c_ap_secret
									a0 = conn_s
									a0 += Tls13Conn.rx
									a1 = mem32[conn_s + Tls13Conn.cipher]
									a2 = conn_s
									a2 += Tls13Conn.ks
									a2 += rec.Tls13KeySched.s_ap_secret
									invoke rec.traffic_init
									if rv0 ~= 0 then
										a0 = conn_s
										a0 += Tls13Conn.tx
										a1 = mem32[conn_s + Tls13Conn.cipher]
										a2 = conn_s
										a2 += Tls13Conn.ks
										a2 += rec.Tls13KeySched.c_ap_secret
										invoke rec.traffic_init
										if rv0 ~= 0 then
											// P1 #10: Zero handshake/intermediate secrets after derive_master
											t0 = 0
											t1 = 0
											a0 = conn_s
											a0 += Tls13Conn.ks
											while t1 <u 144 do
												// early_secret(48) + hs_secret(48) + master_secret(48) = 144B
												mem64[a0 + t1] = t0
												t1 += 8
											end
											t1 = mem8[conn_s + Tls13Conn.quic_mode]
											if t1 == 0 then
												// Zero c_hs_secret(48) + s_hs_secret(48) in standard TLS mode
												t1 = rec.Tls13KeySched.c_hs_secret
												a1 = rec.Tls13KeySched.c_ap_secret
												while t1 <u a1 do
													mem64[a0 + t1] = t0
													t1 += 8
												end
											end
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

			// Scrub stack secrets (thash, exp_fin, cfin_msg)
			t0 = 0
			t1 = 0
			addr_stack @a0, frame.thash
			while t1 <u 48 do
				mem64[a0 + t1] = t0
				t1 += 8
			end
			t1 = 0
			addr_stack @a0, frame.exp_fin
			while t1 <u 48 do
				mem64[a0 + t1] = t0
				t1 += 8
			end
			t1 = 0
			addr_stack @a0, frame.cfin_msg
			while t1 <u 56 do
				mem64[a0 + t1] = t0
				t1 += 8
			end

			rv0 = ok_s
		end
		ret
	end

// ---- Internal: tls13_server_handle_ch(conn, msg, mlen, io) -> bool ----
// Parses ClientHello, negotiates cipher (0x1301/0x1302/0x1303), X25519/P-256, ALPN, QUIC TP.
// Emits ServerHello + (CCS + sealed flight in TLS mode, or raw flight in QUIC mode).
align 16
tls13_server_handle_ch:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let conn_s @ abi.s0, msg_s @ abi.s1, mlen_s @ abi.s2
		let fl_s @ abi.s3, pos_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(shared32: u8[32], thash: u8[48], msg146: u8[152], sig_buf: u8[80], raw_sig: u8[64], k32: u8[32], ed_sp: ed25519.SignParams, peer_pub: u64, ext_end: u64, sel_cs: u64, fl_ptr: u64, fl_len: u64, ok: u64, io_p: u64, hlen_v: u64, cv_len: u64, sel_grp: u64), align 16
			conn_s = a0
			msg_s = a1
			mlen_s = a2
			mem64[stack + frame.io_p] = a3
			t0 = 0
			mem64[stack + frame.ok] = t0
			mem64[stack + frame.peer_pub] = t0
			mem64[stack + frame.sel_cs] = t0
			mem64[stack + frame.sel_grp] = t0
			fl_s = 0                // bit0=ver13, bit1=key_share

			// Minimum ClientHello: 4(hdr) + 2(ver) + 32(rand) + 1(sid) + 2(cs_len) + 1(comp_len) + 2(ext_len) = 44
			if mlen_s >=u 44 then
				// Hash ClientHello into both transcripts
				a0 = conn_s
				a1 = msg_s
				a2 = mlen_s
				invoke tls13_transcript_update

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
											t1 = TLS_AES_256_GCM_SHA384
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
											elseif a1 == TLS_EXT_KEY_SHARE then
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
																	t0 = TLS_GROUP_X25519
																	mem64[stack + frame.sel_grp] = t0
																	fl_s |= 2
																end
															elseif a0 == TLS_GROUP_SECP256R1 then
																if t1 == 65 then
																	t0 = mem64[stack + frame.sel_grp]
																	if t0 == 0 then
																		t0 = msg_s
																		t0 += a3
																		a4 = mem8[t0]
																		if a4 == 0x04 then
																			mem64[stack + frame.peer_pub] = t0
																			t0 = TLS_GROUP_SECP256R1
																			mem64[stack + frame.sel_grp] = t0
																			fl_s |= 2
																		end
																	end
																end
															end
															a3 += t1
														end
													end
												end
											elseif a1 == TLS_EXT_ALPN then
												// Match first client-offered ALPN protocol present in server cfg.alpn
												mem64[stack + frame.fl_len] = a2    // save ext_len
												a3 = mem64[conn_s + Tls13Conn.cfg_ptr]
												a4 = mem64[a3 + Tls13ServerCfg.alpn_ptr]
												a5 = mem64[a3 + Tls13ServerCfg.alpn_len]
												if a4 ~= 0 then
													if a5 >=u 2 then
														if a2 >=u 4 then
															// Client ALPN list: be16(list_len) + [u8(len), bytes]...
															t0 = mem8[msg_s + pos_s]
															t0 <<= 8
															t1 = pos_s
															t1 += 1
															t1 = mem8[msg_s + t1]
															t0 |= t1
															t1 = t0
															t1 += 2
															if t1 == a2 then
																// Walk client ALPN entries
																a3 = pos_s
																a3 += 2             // client cursor
																t0 += a3            // client end
																mem64[stack + frame.fl_ptr] = t0
																while a3 <u t0 do
																	t1 = mem8[msg_s + a3]
																	a3 += 1
																	a0 = a3
																	a0 += t1
																	if a0 >u t0 then
																		break
																	end
																	if t1 >=u 1 then
																		if t1 <=u TLS_ALPN_CAP then
																			// Scan server ALPN list for matching (t1, msg_s + a3)
																			a1 = 0          // server offset
																			while a1 <u a5 do
																				a2 = mem8[a4 + a1]
																				a1 += 1
																				a0 = a1
																				a0 += a2
																				if a0 >u a5 then
																					break
																				end
																				if a2 == t1 then
																					// Compare bytes without touching rv0/rv1
																					a0 = 0
																					mem64[stack + frame.ok] = a0
																					while a0 <u a2 do
																						t0 = a3
																						t0 += a0
																						t0 = mem8[msg_s + t0]
																						t1 = a1
																						t1 += a0
																						t1 = mem8[a4 + t1]
																						if t0 ~= t1 then
																							t0 = 1
																							mem64[stack + frame.ok] = t0
																							break
																						end
																						a0 += 1
																					end
																					t1 = a2         // restore t1 = client proto_len
																					t0 = mem64[stack + frame.ok]
																					if t0 == 0 then
																						mem32[conn_s + Tls13Conn.alpn_len] = a2:32
																						a0 = conn_s
																						a0 += Tls13Conn.alpn_buf
																						a1 += a4
																						invoke tls13_memcpy
																						a1 = a5     // break server loop
																						a3 = mem64[stack + frame.fl_ptr] // break client loop
																						break
																					end
																				end
																				a1 += a2
																			end
																		end
																	end
																	t0 = mem64[stack + frame.fl_ptr]
																	a3 += t1
																end
															end
														end
													end
												end
												a2 = mem64[stack + frame.fl_len]
												t0 = 0
												mem64[stack + frame.ok] = t0
											elseif a1 == TLS_EXT_QUIC_TP then
												if a2 <=u TLS_QUIC_TP_CAP then
													mem32[conn_s + Tls13Conn.peer_quic_tp_len] = a2:32
													a0 = conn_s
													a0 += Tls13Conn.peer_quic_tp
													a1 = msg_s
													a1 += pos_s
													invoke tls13_memcpy
													a2 = mem32[conn_s + Tls13Conn.peer_quic_tp_len]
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

			// Proceed if TLS 1.3 + key_share + cipher selected
			t0 = mem64[stack + frame.sel_cs]
			if fl_s == 3 then
				if t0 ~= 0 then
					mem32[conn_s + Tls13Conn.cipher] = t0:32
					t1 = TLS_AES_256_GCM_SHA384
					if t0 == t1 then
						t0 = 48
					else
						t0 = 32
					end
					mem64[stack + frame.hlen_v] = t0

					// If client only offered P-256, generate P-256 ephemeral keypair
					t0 = mem64[stack + frame.sel_grp]
					mem16[conn_s + Tls13Conn.key_group] = t0
					rv0 = 1
					if t0 == TLS_GROUP_SECP256R1 then
						pos_s = 0
						rv0 = 0
						while pos_s <u 8 do
							a0 = conn_s
							a0 += Tls13Conn.rng
							a1 = conn_s
							a1 += Tls13Conn.e_priv
							a2 = 32
							invoke csprng.fill_bytes
							a0 = conn_s
							a0 += Tls13Conn.e_pub
							a1 = conn_s
							a1 += Tls13Conn.e_priv
							invoke p256.pubkey
							if rv0 ~= 0 then
								break
							end
							pos_s += 1
						end
					end

					if rv0 ~= 0 then
						// 1. Compute ECDH shared secret (X25519 or P-256)
						addr_stack @a0, frame.shared32
						a1 = conn_s
						a1 += Tls13Conn.e_priv
						a2 = mem64[stack + frame.peer_pub]
						t0 = mem64[stack + frame.sel_grp]
						if t0 == TLS_GROUP_SECP256R1 then
							invoke p256.shared_secret
						else
							invoke x25519.shared_secret
						end
						pos_s = rv0

						// P1 #10: Immediately zero conn.e_priv (32B) after ECDH
						t0 = 0
						mem64[conn_s + Tls13Conn.e_priv + 0] = t0
						mem64[conn_s + Tls13Conn.e_priv + 8] = t0
						mem64[conn_s + Tls13Conn.e_priv + 16] = t0
						mem64[conn_s + Tls13Conn.e_priv + 24] = t0

						if pos_s ~= 0 then
							// 2. Emit ServerHello into io.tx_buf
							// key_share_len = 32 (X25519) or 65 (P-256); ks_ext_len = 8 + klen; ext_total = 6 + 8 + klen
							// sh_hs_len = 4 + 2 + 32 + 1 + sid_len + 2 + 1 + 2 + 6 + 8 + klen = 58 + sid_len + klen
							t0 = mem32[conn_s + Tls13Conn.client_sid_len]
							a2 = t0
							a2 += 58
							t1 = mem64[stack + frame.sel_grp]
							if t1 == TLS_GROUP_SECP256R1 then
								a2 += 65
							else
								a2 += 32
							end
							// a2 = sh_hs_len; add 5 if TLS record mode (quic_mode == 0)
							t1 = mem8[conn_s + Tls13Conn.quic_mode]
							if t1 == 0 then
								a2 += 5
							end

							a3 = mem64[stack + frame.io_p]
							t1 = mem64[a3 + Tls13Io.tx_len]
							a0 = t1
							a0 += a2
							a0 += 6             // margin for CCS
							a1 = mem64[a3 + Tls13Io.tx_cap]
							if a0 <=u a1 then
								pos_s = mem64[a3 + Tls13Io.tx_buf]
								pos_s += t1     // start of ServerHello record (or raw hs)
								mem64[stack + frame.fl_len] = a2    // save total SH bytes written

								t1 = mem8[conn_s + Tls13Conn.quic_mode]
								if t1 == 0 then
									// Record header (5B): 0x16, 0x03, 0x03, be16(sh_hs_len)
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
									pos_s += 5
									a2 -= 5     // a2 = sh_hs_len
								end
								mem64[stack + frame.fl_ptr] = pos_s // start of SH handshake msg

								// Handshake header (4B): 0x02, be24(sh_hs_len - 4)
								t0 = TLS_HS_SERVER_HELLO
								mem8[pos_s + 0] = t0
								t0 = 0
								mem8[pos_s + 1] = t0
								a0 = a2
								a0 -= 4
								t0 = a0
								t0 >>= 8
								mem8[pos_s + 2] = t0
								mem8[pos_s + 3] = a0

								// legacy_version 0x0303
								t0 = 0x03
								mem8[pos_s + 4] = t0
								mem8[pos_s + 5] = t0

								// random (32B)
								a0 = conn_s
								a0 += Tls13Conn.rng
								a1 = pos_s
								a1 += 6
								a2 = 32
								invoke csprng.fill_bytes

								// legacy_session_id_echo
								fl_s = mem32[conn_s + Tls13Conn.client_sid_len]
								mem8[pos_s + 38] = fl_s
								if fl_s ~= 0 then
									a0 = pos_s
									a0 += 39
									a1 = conn_s
									a1 += Tls13Conn.client_sid
									a2 = fl_s
									invoke tls13_memcpy
								end

								a3 = pos_s
								a3 += 39
								a3 += fl_s

								// cipher_suite + compression(0) + ext_len (46 for X25519, 79 for P-256)
								t0 = mem32[conn_s + Tls13Conn.cipher]
								t1 = t0
								t1 >>= 8
								mem8[a3 + 0] = t1
								mem8[a3 + 1] = t0
								t0 = 0
								mem8[a3 + 2] = t0
								mem8[a3 + 3] = t0
								t1 = mem64[stack + frame.sel_grp]
								if t1 == TLS_GROUP_SECP256R1 then
									t0 = 79
								else
									t0 = 46
								end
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

								// key_share extension
								t0 = 0x00
								mem8[a3 + 11] = t0
								t0 = 0x33
								mem8[a3 + 12] = t0
								t0 = 0x00
								mem8[a3 + 13] = t0
								if t1 == TLS_GROUP_SECP256R1 then
									t0 = 69
									mem8[a3 + 14] = t0
									t0 = 0x00
									mem8[a3 + 15] = t0
									t0 = 0x17
									mem8[a3 + 16] = t0
									t0 = 0x00
									mem8[a3 + 17] = t0
									t0 = 65
									mem8[a3 + 18] = t0
									a2 = 65
								else
									t0 = 36
									mem8[a3 + 14] = t0
									t0 = 0x00
									mem8[a3 + 15] = t0
									t0 = 0x1d
									mem8[a3 + 16] = t0
									t0 = 0x00
									mem8[a3 + 17] = t0
									t0 = 32
									mem8[a3 + 18] = t0
									a2 = 32
								end

								a0 = a3
								a0 += 19
								a1 = conn_s
								a1 += Tls13Conn.e_pub
								invoke tls13_memcpy

								// Advance io.tx_len and hash ServerHello
								a2 = mem64[stack + frame.fl_len]
								t1 = mem64[stack + frame.io_p]
								t0 = mem64[t1 + Tls13Io.tx_len]
								t0 += a2
								mem64[t1 + Tls13Io.tx_len] = t0

								t1 = mem8[conn_s + Tls13Conn.quic_mode]
								if t1 == 0 then
									a2 -= 5
								end
								a0 = conn_s
								a1 = mem64[stack + frame.fl_ptr]
								invoke tls13_transcript_update

								// 3. Init key schedule for selected cipher & derive handshake secrets
								a0 = conn_s
								a0 += Tls13Conn.ks
								a1 = mem32[conn_s + Tls13Conn.cipher]
								invoke rec.key_schedule_init_cipher

								a0 = conn_s
								addr_stack @a1, frame.thash
								invoke tls13_transcript_digest

								a0 = conn_s
								a0 += Tls13Conn.ks
								addr_stack @a1, frame.shared32
								a2 = 32
								addr_stack @a3, frame.thash
								invoke rec.derive_handshake
								if rv0 ~= 0 then
									// Server tx = s_hs_secret, rx = c_hs_secret
									a0 = conn_s
									a0 += Tls13Conn.tx
									a1 = mem32[conn_s + Tls13Conn.cipher]
									a2 = conn_s
									a2 += Tls13Conn.ks
									a2 += rec.Tls13KeySched.s_hs_secret
									invoke rec.traffic_init
									if rv0 ~= 0 then
										a0 = conn_s
										a0 += Tls13Conn.rx
										a1 = mem32[conn_s + Tls13Conn.cipher]
										a2 = conn_s
										a2 += Tls13Conn.ks
										a2 += rec.Tls13KeySched.c_hs_secret
										invoke rec.traffic_init
										if rv0 ~= 0 then
											// Emit dummy CCS (6B) into io.tx_buf only in TLS mode
											t1 = mem8[conn_s + Tls13Conn.quic_mode]
											if t1 == 0 then
												t1 = mem64[stack + frame.io_p]
												t0 = mem64[t1 + Tls13Io.tx_len]
												a0 = mem64[t1 + Tls13Io.tx_buf]
												a0 += t0
												addr @a1, tls13_dummy_ccs
												a2 = 6
												invoke tls13_memcpy
												t1 = mem64[stack + frame.io_p]
												t0 = mem64[t1 + Tls13Io.tx_len]
												t0 += 6
												mem64[t1 + Tls13Io.tx_len] = t0
											end

											// 4. Assemble encrypted flight in conn.rx_tmp:
											//    EncryptedExtensions + Certificate + CertificateVerify + Finished
											t0 = Tls13Conn.rx_tmp
											pos_s = conn_s
											pos_s += t0
											mem64[stack + frame.fl_ptr] = pos_s
											fl_s = 0

											// 4a. EncryptedExtensions (with optional ALPN 0x0010 + optional QUIC TP 0x0039)
											t0 = TLS_HS_ENCRYPTED_EXTENSIONS
											mem8[pos_s + 0] = t0
											fl_s = 6            // reserve 4B hs hdr + 2B ext_len

											// Optional ALPN extension
											a4 = mem32[conn_s + Tls13Conn.alpn_len]
											if a4 ~= 0 then
												a2 = pos_s
												a2 += fl_s
												t0 = 0x00
												mem8[a2 + 0] = t0
												t0 = 0x10
												mem8[a2 + 1] = t0
												t0 = a4
												t0 += 3         // ext_len
												t1 = t0
												t1 >>= 8
												mem8[a2 + 2] = t1
												mem8[a2 + 3] = t0
												t0 = a4
												t0 += 1         // list_len
												t1 = t0
												t1 >>= 8
												mem8[a2 + 4] = t1
												mem8[a2 + 5] = t0
												mem8[a2 + 6] = a4
												fl_s += 7
												a0 = pos_s
												a0 += fl_s
												a1 = conn_s
												a1 += Tls13Conn.alpn_buf
												a2 = a4
												invoke tls13_memcpy
												a4 = mem32[conn_s + Tls13Conn.alpn_len]
												fl_s += a4
											end

											// Optional QUIC transport_parameters extension (0x0039)
											a3 = mem64[conn_s + Tls13Conn.cfg_ptr]
											a4 = mem64[a3 + Tls13ServerCfg.quic_tp_ptr]
											a5 = mem64[a3 + Tls13ServerCfg.quic_tp_len]
											if a4 ~= 0 then
												if a5 >=u 1 then
													if a5 <=u 512 then
														a2 = pos_s
														a2 += fl_s
														t0 = 0x00
														mem8[a2 + 0] = t0
														t0 = 0x39
														mem8[a2 + 1] = t0
														t1 = a5
														t1 >>= 8
														mem8[a2 + 2] = t1
														mem8[a2 + 3] = a5
														fl_s += 4
														a0 = pos_s
														a0 += fl_s
														a1 = a4
														a2 = a5
														invoke tls13_memcpy
														a3 = mem64[conn_s + Tls13Conn.cfg_ptr]
														a5 = mem64[a3 + Tls13ServerCfg.quic_tp_len]
														fl_s += a5
													end
												end
											end

											// Patch EE lengths: body_len = fl_s - 4, ext_len = fl_s - 6
											t0 = fl_s
											t0 -= 4
											t1 = t0
											t1 >>= 16
											mem8[pos_s + 1] = t1
											t1 = t0
											t1 >>= 8
											mem8[pos_s + 2] = t1
											mem8[pos_s + 3] = t0
											t0 = fl_s
											t0 -= 6
											t1 = t0
											t1 >>= 8
											mem8[pos_s + 4] = t1
											mem8[pos_s + 5] = t0

											a0 = conn_s
											a1 = pos_s
											a2 = fl_s
											invoke tls13_transcript_update

											// 4b. Certificate message
											a3 = mem64[conn_s + Tls13Conn.cfg_ptr]
											a4 = mem64[a3 + Tls13ServerCfg.cert_len]
											a5 = mem64[a3 + Tls13ServerCfg.extra_cert_len]
											t0 = a4
											t0 += 5
											if a5 ~= 0 then
												t0 += a5
												t0 += 5
											end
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

												a0 = 0
												mem8[a2 + 4] = a0
												a0 = t0
												a0 >>= 16
												mem8[a2 + 5] = a0
												a0 = t0
												a0 >>= 8
												mem8[a2 + 6] = a0
												mem8[a2 + 7] = t0
												fl_s += 8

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
												invoke tls13_transcript_update

												// 4c. CertificateVerify (130B or 146B signing input)
												a0 = conn_s
												addr_stack @a1, frame.thash
												invoke tls13_transcript_digest

												addr_stack @a0, frame.msg146
												addr_stack @a1, frame.thash
												a2 = mem64[stack + frame.hlen_v]
												invoke tls13_build_cv_input
												mem64[stack + frame.cv_len] = rv0

												a3 = mem64[conn_s + Tls13Conn.cfg_ptr]
												a4 = mem32[a3 + Tls13ServerCfg.key_type]
												a5 = 0          // sig_len (0 = failure)

												if a4 == x509.X509_KEY_ED25519 then
													addr_stack @a0, frame.ed_sp
													addr_stack @t0, frame.sig_buf
													mem64[a0 + ed25519.SignParams.sig] = t0
													addr_stack @t0, frame.msg146
													mem64[a0 + ed25519.SignParams.msg] = t0
													t0 = mem64[stack + frame.cv_len]
													mem64[a0 + ed25519.SignParams.msg_len] = t0
													t0 = mem64[a3 + Tls13ServerCfg.priv32]
													mem64[a0 + ed25519.SignParams.seed] = t0
													t0 = mem64[a3 + Tls13ServerCfg.pub_ptr]
													mem64[a0 + ed25519.SignParams.pub] = t0
													invoke ed25519.sign
													a5 = 64
													t0 = TLS_SIG_ED25519
													mem64[stack + frame.ext_end] = t0
												else
													if a4 == x509.X509_KEY_P256 then
														addr_stack @a0, frame.msg146
														a1 = mem64[stack + frame.cv_len]
														addr_stack @a2, frame.thash
														invoke sha.hash

														a5 = 0
														t1 = 0
														while t1 <u 8 do
															mem64[stack + frame.fl_len] = t1
															a0 = conn_s
															a0 += Tls13Conn.rng
															addr_stack @a1, frame.k32
															a2 = 32
															invoke csprng.fill_bytes

															a3 = mem64[conn_s + Tls13Conn.cfg_ptr]
															addr_stack @a0, frame.raw_sig
															addr_stack @a1, frame.thash
															a2 = mem64[a3 + Tls13ServerCfg.priv32]
															addr_stack @a3, frame.k32
															invoke p256.sign_k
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
													a1 = mem64[stack + frame.fl_len]
													a2 = a5
													a2 += 8
													invoke tls13_transcript_update

													// 4d. Server Finished (36B or 52B)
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
													t0 = mem64[stack + frame.hlen_v]
													mem8[a2 + 3] = t0

													a0 = mem32[conn_s + Tls13Conn.cipher]
													a1 = conn_s
													a1 += Tls13Conn.ks
													a1 += rec.Tls13KeySched.s_hs_secret
													a3 = a2
													a3 += 4
													addr_stack @a2, frame.thash
													invoke rec.finished_verify_data_cipher
													if rv0 ~= 0 then
														t0 = mem64[stack + frame.hlen_v]
														t0 += 4
														fl_s += t0

														// Hash server Finished into transcript
														a0 = conn_s
														a1 = mem64[stack + frame.fl_len]
														a2 = t0
														invoke tls13_transcript_update

														// Emit coalesced flight: raw in QUIC mode, or sealed record in TLS mode
														t1 = mem8[conn_s + Tls13Conn.quic_mode]
														if t1 ~= 0 then
															t1 = mem64[stack + frame.io_p]
															t0 = mem64[t1 + Tls13Io.tx_len]
															a0 = t0
															a0 += fl_s
															a1 = mem64[t1 + Tls13Io.tx_cap]
															if a0 <=u a1 then
																a0 = mem64[t1 + Tls13Io.tx_buf]
																a0 += t0
																a1 = pos_s
																a2 = fl_s
																invoke tls13_memcpy
																t1 = mem64[stack + frame.io_p]
																t0 = mem64[t1 + Tls13Io.tx_len]
																t0 += fl_s
																mem64[t1 + Tls13Io.tx_len] = t0
																rv1 = 1
															else
																rv1 = 0
															end
														else
															t1 = mem64[stack + frame.io_p]
															t0 = mem64[t1 + Tls13Io.tx_len]
															a0 = conn_s
															a0 += Tls13Conn.tx
															a1 = TLS_CT_HANDSHAKE
															a2 = pos_s
															a3 = fl_s
															a4 = mem64[t1 + Tls13Io.tx_buf]
															a4 += t0
															a5 = mem64[t1 + Tls13Io.tx_cap]
															a5 -= t0
															invoke rec.seal
															if rv1 ~= 0 then
																t1 = mem64[stack + frame.io_p]
																t0 = mem64[t1 + Tls13Io.tx_len]
																t0 += rv0
																mem64[t1 + Tls13Io.tx_len] = t0
															end
														end

														if rv1 ~= 0 then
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
															invoke rec.derive_master
															if rv0 ~= 0 then
																// Switch server tx -> s_ap_secret (keep rx on c_hs_secret for client Finished)
																a0 = conn_s
																a0 += Tls13Conn.tx
																a1 = mem32[conn_s + Tls13Conn.cipher]
																a2 = conn_s
																a2 += Tls13Conn.ks
																a2 += rec.Tls13KeySched.s_ap_secret
																invoke rec.traffic_init
																if rv0 ~= 0 then
																	// P1 #10: Zero early/hs/master secrets (+ s_hs_secret in TLS mode)
																	t0 = 0
																	t1 = 0
																	a0 = conn_s
																	a0 += Tls13Conn.ks
																	while t1 <u 144 do
																		mem64[a0 + t1] = t0
																		t1 += 8
																	end
																	t1 = mem8[conn_s + Tls13Conn.quic_mode]
																	if t1 == 0 then
																		t1 = rec.Tls13KeySched.s_hs_secret
																		a1 = rec.Tls13KeySched.c_ap_secret
																		while t1 <u a1 do
																			mem64[a0 + t1] = t0
																			t1 += 8
																		end
																	end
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
					end

					// Scrub shared32 and thash
					t0 = 0
					mem64[stack + frame.shared32 + 0] = t0
					mem64[stack + frame.shared32 + 8] = t0
					mem64[stack + frame.shared32 + 16] = t0
					mem64[stack + frame.shared32 + 24] = t0
					mem64[stack + frame.thash + 0] = t0
					mem64[stack + frame.thash + 8] = t0
					mem64[stack + frame.thash + 16] = t0
					mem64[stack + frame.thash + 24] = t0
					mem64[stack + frame.thash + 32] = t0
					mem64[stack + frame.thash + 40] = t0
				end
			end

			rv0 = mem64[stack + frame.ok]
		end
		ret
	end

// ---- Internal: tls13_server_handle_cfin(conn, msg, mlen) -> bool ----
// Verifies client Finished (32B or 48B) against conn.cert_hash, switches server rx to c_ap_secret.
align 16
tls13_server_handle_cfin:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let conn_s @ abi.s0, msg_s @ abi.s1, ok_s @ abi.s2, hlen_s @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(exp_fin: u8[48]), align 16
			conn_s = a0
			msg_s = a1
			ok_s = 0

			t0 = mem32[conn_s + Tls13Conn.cipher]
			t1 = TLS_AES_256_GCM_SHA384
			if t0 == t1 then
				hlen_s = 48
			else
				hlen_s = 32
			end
			t1 = hlen_s
			t1 += 4

			if a2 == t1 then
				a0 = mem32[conn_s + Tls13Conn.cipher]
				a1 = conn_s
				a1 += Tls13Conn.ks
				a1 += rec.Tls13KeySched.c_hs_secret
				a2 = conn_s
				a2 += Tls13Conn.cert_hash
				addr_stack @a3, frame.exp_fin
				invoke rec.finished_verify_data_cipher
				if rv ~= 0 then
					addr_stack @a0, frame.exp_fin
					a1 = msg_s
					a1 += 4
					a2 = hlen_s
					invoke tls13_ct_eq
					if rv ~= 0 then
						// Switch server rx -> c_ap_secret
						a0 = conn_s
						a0 += Tls13Conn.rx
						a1 = mem32[conn_s + Tls13Conn.cipher]
						a2 = conn_s
						a2 += Tls13Conn.ks
						a2 += rec.Tls13KeySched.c_ap_secret
						invoke rec.traffic_init
						if rv ~= 0 then
							// P1 #10: Zero c_hs_secret in standard TLS mode
							t1 = mem8[conn_s + Tls13Conn.quic_mode]
							if t1 == 0 then
								t0 = 0
								t1 = rec.Tls13KeySched.c_hs_secret
								a0 = conn_s
								a0 += Tls13Conn.ks
								a1 = rec.Tls13KeySched.s_hs_secret
								while t1 <u a1 do
									mem64[a0 + t1] = t0
									t1 += 8
								end
							end
							t0 = TLS_ST_ESTABLISHED
							mem32[conn_s + Tls13Conn.state] = t0:32
							ok_s = 1
						end
					end
				end
			end

			// Scrub exp_fin (48B)
			t0 = 0
			mem64[stack + frame.exp_fin + 0] = t0
			mem64[stack + frame.exp_fin + 8] = t0
			mem64[stack + frame.exp_fin + 16] = t0
			mem64[stack + frame.exp_fin + 24] = t0
			mem64[stack + frame.exp_fin + 32] = t0
			mem64[stack + frame.exp_fin + 40] = t0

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

			match st_s
				when TLS_ST_WAIT_SH then
					if t0 == TLS_HS_SERVER_HELLO then
						a0 = conn_s
						a1 = msg_s
						a2 = mlen_s
						a3 = io_s
						invoke tls13_client_handle_sh
					end
				when TLS_ST_WAIT_EE then
					if t0 == TLS_HS_ENCRYPTED_EXTENSIONS then
						a0 = conn_s
						a1 = msg_s
						a2 = mlen_s
						invoke tls13_client_handle_ee
					end
				when TLS_ST_WAIT_CERT then
					if t0 == TLS_HS_CERTIFICATE then
						a0 = conn_s
						a1 = msg_s
						a2 = mlen_s
						invoke tls13_client_handle_cert
					end
				when TLS_ST_WAIT_CV then
					if t0 == TLS_HS_CERTIFICATE_VERIFY then
						a0 = conn_s
						a1 = msg_s
						a2 = mlen_s
						invoke tls13_client_handle_cv
					end
				when TLS_ST_WAIT_SFIN then
					if t0 == TLS_HS_FINISHED then
						a0 = conn_s
						a1 = msg_s
						a2 = mlen_s
						a3 = io_s
						invoke tls13_client_handle_sfin
					end
				when TLS_ST_WAIT_CH then
					if t0 == TLS_HS_CLIENT_HELLO then
						a0 = conn_s
						a1 = msg_s
						a2 = mlen_s
						a3 = io_s
						invoke tls13_server_handle_ch
					end
				when TLS_ST_WAIT_CFIN then
					if t0 == TLS_HS_FINISHED then
						a0 = conn_s
						a1 = msg_s
						a2 = mlen_s
						invoke tls13_server_handle_cfin
					end
				when TLS_ST_ESTABLISHED then
					// Post-handshake: ignore NewSessionTicket (0x04), handle KeyUpdate (0x18)
					match t0
						when TLS_HS_NEW_SESSION_TICKET then
							rv0 = 1
						when TLS_HS_KEY_UPDATE then
							if mlen_s == 5 then
								t1 = mem8[msg_s + 4]
								if t1 <=u 1 then
									a0 = conn_s
									a0 += Tls13Conn.rx
									invoke rec.traffic_update_key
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
											invoke rec.seal
											if rv1 ~= 0 then
												t0 = mem64[io_s + Tls13Io.tx_len]
												t0 += rv0
												mem64[io_s + Tls13Io.tx_len] = t0
												a0 = conn_s
												a0 += Tls13Conn.tx
												invoke rec.traffic_update_key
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
		ret
	end

// ---- Public: feed_record(conn: *Tls13Conn, rec_buf: *const u8, rec_len: usize, io: *Tls13Io): i64 ----
// Processes one complete TLS record (5B header + payload).
// Returns TLS_OK (0), TLS_ESTABLISHED (1), TLS_CLOSED (2), or TLS_ERR (-1).
align 16
feed_record:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let conn_s @ abi.s0, rec_s @ abi.s1, plen_s @ abi.s2
		let io_s @ abi.s3, pt_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(inner_ct: u64, res: u64, hs_ptr: u64, rlen_v: u64, prev_st: u64, msg_t: u64), align 16
			conn_s = a0
			rec_s = a1
			mem64[stack + frame.rlen_v] = a2
			io_s = a3
			// Default to an empty payload; only validated framing/decryption supplies it.
			pt_s = rec_s
			plen_s = 0
			t0 = TLS_ERR
			mem64[stack + frame.res] = t0

			// Validate minimum 5B TLS record header and exact framing
			if a2 >=u 5 then
				t0 = mem8[rec_s + 3]
				t0 <<= 8
				t1 = mem8[rec_s + 4]
				t0 |= t1
				t1 = a2
				t1 -= 5
				if t0 == t1 then
					a0 = mem8[rec_s + 0]        // outer record content type

					// Outer record content-type dispatch
					match a0
						when TLS_CT_CHANGE_CIPHER_SPEC then
							// P1 #8: Strict CCS validation:
							// - only allowed during active handshake (never ESTABLISHED, WAIT_CH, INIT, CLOSED, ERROR)
							// - rec_len == 6, rec[5] == 0x01, legacy_version 0x0301..0x0303
							// - max 2 CCS records per connection
							t0 = mem32[conn_s + Tls13Conn.state]
							a1 = 0
							if t0 >=u TLS_ST_WAIT_SH then
								if t0 <=u TLS_ST_WAIT_SFIN then
									a1 = 1
								elseif t0 == TLS_ST_WAIT_CFIN then
									a1 = 1
								end
							end
							if a1 ~= 0 then
								a2 = mem64[stack + frame.rlen_v]
								if a2 == 6 then
									a3 = mem8[rec_s + 5]
									if a3 == 0x01 then
										a3 = mem8[rec_s + 1]
										a4 = mem8[rec_s + 2]
										if a3 == 0x03 then
											if a4 >=u 0x01 then
												if a4 <=u 0x03 then
													a3 = mem32[conn_s + Tls13Conn.ccs_count]
													a3 += 1
													mem32[conn_s + Tls13Conn.ccs_count] = a3:32
													if a3 <=u 2 then
														t1 = TLS_OK
														mem64[stack + frame.res] = t1
													end
												end
											end
										end
									end
								end
							end
						else
							t0 = mem32[conn_s + Tls13Conn.rx + rec.Tls13Traffic.active]
							if t0 == 0 then
								// Plaintext record phase: require legacy_version 0x0301..0x0303
								a1 = mem8[rec_s + 1]
								a2 = mem8[rec_s + 2]
								if a1 == 0x03 then
									if a2 >=u 0x01 then
										if a2 <=u 0x03 then
											match a0
												when TLS_CT_ALERT then
													if t1 == 2 then
														a1 = mem8[rec_s + 5]
														a1 <<= 8
														a2 = mem8[rec_s + 6]
														a1 |= a2
														mem32[conn_s + Tls13Conn.last_alert] = a1:32
													end
												when TLS_CT_HANDSHAKE then
													pt_s = rec_s
													pt_s += 5
													plen_s = t1
													t0 = TLS_CT_HANDSHAKE
													mem64[stack + frame.inner_ct] = t0
													t0 = 1
													mem64[stack + frame.res] = t0   // temp flag: proceed
											end
										end
									end
								end
							else
								// Encrypted record phase
								match a0
									when TLS_CT_ALERT then
										// Unencrypted fatal alert during handshake
										if t1 == 2 then
											a1 = mem8[rec_s + 5]
											a1 <<= 8
											a2 = mem8[rec_s + 6]
											a1 |= a2
											mem32[conn_s + Tls13Conn.last_alert] = a1:32
										end
									when TLS_CT_APPDATA then
										// P1: never overwrite unread buffered app-data in rx_tmp!
										t0 = mem32[conn_s + Tls13Conn.app_rem]
										if t0 == 0 then
											t0 = Tls13Conn.rx_tmp
											pt_s = conn_s
											pt_s += t0
											a0 = conn_s
											a0 += Tls13Conn.rx
											a1 = rec_s
											a2 = mem64[stack + frame.rlen_v]
											a3 = pt_s
											a4 = TLS_RX_TMP_CAP
											addr_stack @a5, frame.inner_ct
											invoke rec.open
											if rv1 ~= 0 then
												plen_s = rv0
												t0 = 1
												mem64[stack + frame.res] = t0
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

								match a0
									when TLS_CT_ALERT then
										if plen_s == 2 then
											a1 = mem8[pt_s + 0]
											a2 = mem8[pt_s + 1]
											t0 = a1
											t0 <<= 8
											t0 |= a2
											mem32[conn_s + Tls13Conn.last_alert] = t0:32
											if a1 == TLS_ALERT_WARNING then
												if a2 == TLS_ALERT_CLOSE_NOTIFY then
													t0 = 1
													mem32[conn_s + Tls13Conn.peer_closed] = t0:32
													t0 = TLS_ST_CLOSED
													mem32[conn_s + Tls13Conn.state] = t0:32
													t0 = TLS_CLOSED
													mem64[stack + frame.res] = t0
												end
											end
										end
									when TLS_CT_APPDATA then
										// P0 #2: Copy what fits into io.app_buf, retain remainder in conn.rx_tmp[app_off..app_off+app_rem)
										t0 = mem32[conn_s + Tls13Conn.state]
										if t0 == TLS_ST_ESTABLISHED then
											t0 = mem32[conn_s + Tls13Conn.app_rem]
											if t0 == 0 then
												t0 = mem64[io_s + Tls13Io.app_len]
												a1 = mem64[io_s + Tls13Io.app_cap]
												if a1 >=u t0 then
													a2 = a1
													a2 -= t0        // avail space in app_buf
													if a2 >u plen_s then
														a2 = plen_s
													end
													if a2 ~= 0 then
														a0 = mem64[io_s + Tls13Io.app_buf]
														a0 += t0
														a1 = pt_s
														// a2 = bytes to copy now
														mem64[stack + frame.prev_st] = a2
														invoke tls13_memcpy
														a2 = mem64[stack + frame.prev_st]
														t0 = mem64[io_s + Tls13Io.app_len]
														t0 += a2
														mem64[io_s + Tls13Io.app_len] = t0
													end
													t1 = plen_s
													t1 -= a2        // remaining bytes in rx_tmp
													if t1 ~= 0 then
														mem32[conn_s + Tls13Conn.app_off] = a2:32
														mem32[conn_s + Tls13Conn.app_rem] = t1:32
													end
													t0 = TLS_ESTABLISHED
													mem64[stack + frame.res] = t0
												end
											end
										end
									when TLS_CT_HANDSHAKE then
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
														// Save pre-dispatch state & msg_type for RFC 8446 §5.1 key-change boundary check
														t0 = mem32[conn_s + Tls13Conn.state]
														mem64[stack + frame.prev_st] = t0
														t0 = mem8[a3 + 0]
														mem64[stack + frame.msg_t] = t0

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
															// P0 #1: RFC 8446 §5.1 key-change boundary check!
															// No trailing handshake bytes allowed in the same record after SH/HRR/CH/SF/CF/KeyUpdate!
															t1 = mem64[stack + frame.prev_st]
															a0 = 0
															if t1 == TLS_ST_WAIT_SH then
																a0 = 1
															elseif t1 == TLS_ST_WAIT_CH then
																a0 = 1
															elseif t1 == TLS_ST_WAIT_SFIN then
																a0 = 1
															elseif t1 == TLS_ST_WAIT_CFIN then
																a0 = 1
															else
																t1 = mem64[stack + frame.msg_t]
																if t1 == TLS_HS_KEY_UPDATE then
																	a0 = 1
																end
															end
															if a0 ~= 0 then
																t0 = TLS_ST_ERROR
																mem32[conn_s + Tls13Conn.state] = t0:32
																t0 = TLS_ERR
																mem64[stack + frame.res] = t0
																break
															end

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

			// P1 #9: Ensure conn.state = TLS_ST_ERROR on ALL TLS_ERR paths
			rv0 = mem64[stack + frame.res]
			t0 = TLS_ERR
			if rv0 == t0 then
				t1 = TLS_ST_ERROR
				mem32[conn_s + Tls13Conn.state] = t1:32
			end
		end
		ret
	end

// ---- Public: write_app(conn: *Tls13Conn, pt: *const u8, pt_len: usize, rec_out: *u8, rec_cap: usize): (usize, bool) ----
align 16
write_app:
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
				invoke rec.seal
			else
				rv0 = 0
				rv1 = 0
			end
		end
		ret
	end

// ---- Public: close_notify(conn: *Tls13Conn, rec_out: *u8, rec_cap: usize): (usize, bool) ----
align 16
close_notify:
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
				invoke rec.seal
			else
				rv0 = 0
				rv1 = 0
			end
		end
		ret
	end

// ---- Public: read_pending(conn: *Tls13Conn, out: *u8, cap: usize): usize ----
// Drains buffered decrypted app-data bytes from conn.rx_tmp[app_off..app_off+app_rem).
align 16
read_pending:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let conn_s @ abi.s0, n_s @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			conn_s = a0
			n_s = 0
			t0 = mem32[conn_s + Tls13Conn.app_rem]
			if t0 ~= 0 then
				if a2 ~= 0 then
					n_s = t0
					if n_s >u a2 then
						n_s = a2
					end
					t1 = mem32[conn_s + Tls13Conn.app_off]
					a0 = a1
					t0 = Tls13Conn.rx_tmp
					a1 = conn_s
					a1 += t0
					a1 += t1
					a2 = n_s
					invoke tls13_memcpy
					t1 = mem32[conn_s + Tls13Conn.app_off]
					t1 += n_s
					mem32[conn_s + Tls13Conn.app_off] = t1:32
					t0 = mem32[conn_s + Tls13Conn.app_rem]
					t0 -= n_s
					mem32[conn_s + Tls13Conn.app_rem] = t0:32
					if t0 == 0 then
						mem32[conn_s + Tls13Conn.app_off] = t0:32
					end
				end
			end
			rv0 = n_s
		end
		ret
	end

// ---- Public: send_key_update(conn: *Tls13Conn, req_update: u32, rec_out: *u8, rec_cap: usize): (usize, bool) ----
// Emits encrypted KeyUpdate(req_update) record and rotates conn.tx key (RFC 8446 §4.6.3).
align 16
send_key_update:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv0 @ abi.ret0, rv1 @ abi.ret1, t0 @ abi.t0
		let conn_s @ abi.s0, rec_len_s @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(ku_msg: u8[8], ok_v: u64), align 16
			conn_s = a0
			rec_len_s = 0
			t0 = 0
			mem64[stack + frame.ok_v] = t0

			t0 = mem32[conn_s + Tls13Conn.state]
			if t0 == TLS_ST_ESTABLISHED then
				if a1 <=u 1 then
					t0 = TLS_HS_KEY_UPDATE
					mem8[stack + frame.ku_msg + 0] = t0
					t0 = 0
					mem8[stack + frame.ku_msg + 1] = t0
					mem8[stack + frame.ku_msg + 2] = t0
					t0 = 1
					mem8[stack + frame.ku_msg + 3] = t0
					mem8[stack + frame.ku_msg + 4] = a1

					a5 = a3
					a4 = a2
					a3 = 5
					addr_stack @a2, frame.ku_msg
					a1 = TLS_CT_HANDSHAKE
					a0 = conn_s
					a0 += Tls13Conn.tx
					invoke rec.seal
					if rv1 ~= 0 then
						rec_len_s = rv0
						a0 = conn_s
						a0 += Tls13Conn.tx
						invoke rec.traffic_update_key
						mem64[stack + frame.ok_v] = rv0
					end
				end
			end
			rv0 = rec_len_s
			rv1 = mem64[stack + frame.ok_v]
		end
		ret
	end

// ---- Public: get_alpn(conn: *const Tls13Conn, out_buf: *u8, out_cap: usize): usize ----
align 16
get_alpn:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv0 @ abi.ret0, t0 @ abi.t0
		let n_s @ abi.s0
		frame save abi.lr, abi.s0, align 16
			n_s = 0
			t0 = mem32[a0 + Tls13Conn.alpn_len]
			if t0 ~= 0 then
				if a1 ~= 0 then
					if a2 >=u t0 then
						n_s = t0
						t0 = a0
						a0 = a1
						a1 = t0
						a1 += Tls13Conn.alpn_buf
						a2 = n_s
						invoke tls13_memcpy
					end
				end
			end
			rv0 = n_s
		end
		ret
	end

// ---- Public: get_peer_quic_tp(conn: *const Tls13Conn, out: *u8, cap: usize): usize ----
align 16
get_peer_quic_tp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv0 @ abi.ret0, t0 @ abi.t0
		let n_s @ abi.s0
		frame save abi.lr, abi.s0, align 16
			n_s = 0
			t0 = mem32[a0 + Tls13Conn.peer_quic_tp_len]
			if t0 ~= 0 then
				if a1 ~= 0 then
					if a2 >=u t0 then
						n_s = t0
						t0 = a0
						a0 = a1
						a1 = t0
						a1 += Tls13Conn.peer_quic_tp
						a2 = n_s
						invoke tls13_memcpy
					end
				end
			end
			rv0 = n_s
		end
		ret
	end

// ---- Public: feed_hs_raw(conn: *Tls13Conn, level: u32, hs_bytes: *const u8, len: usize, io: *Tls13Io): i64 ----
// QUIC-TLS (RFC 9001): processes raw CRYPTO-frame handshake bytes without 5B TLS record headers.
// Client call with len==0 in TLS_ST_INIT emits raw ClientHello into io.tx_buf.
align 16
feed_hs_raw:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let conn_s @ abi.s0, src_s @ abi.s1, slen_s @ abi.s2, io_s @ abi.s3, plen_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(res: u64, hs_ptr: u64, lvl_v: u32, prev_st: u32, msg_t: u32, _pad0: u32), align 16
			conn_s = a0
			mem32[stack + frame.lvl_v] = a1:32
			src_s = a2
			slen_s = a3
			io_s = a4
			t0 = TLS_ERR
			mem64[stack + frame.res] = t0

			if conn_s == 0 then
				rv0 = TLS_ERR
				goto .raw_done
			end
			if io_s == 0 then
				rv0 = TLS_ERR
				goto .raw_done
			end

			// Enable QUIC raw handshake mode (reject if already started in record-layer TLS mode)
			t0 = mem32[conn_s + Tls13Conn.state]
			if t0 ~= TLS_ST_INIT then
				if t0 ~= TLS_ST_WAIT_CH then
					t1 = mem8[conn_s + Tls13Conn.quic_mode]
					if t1 == 0 then
						goto .raw_err
					end
				end
			end
			t0 = 1
			mem8[conn_s + Tls13Conn.quic_mode] = t0

			// Client initial start: emit raw ClientHello when state == TLS_ST_INIT && len == 0 && level == INITIAL
			t0 = mem32[conn_s + Tls13Conn.role]
			t1 = mem32[conn_s + Tls13Conn.state]
			if t0 == TLS_ROLE_CLIENT then
				if t1 == TLS_ST_INIT then
					if slen_s == 0 then
						a0:32 = mem32[stack + frame.lvl_v]
						if a0:32 == TLS_QUIC_LEVEL_INITIAL then
							// RFC 9001 §8.4: QUIC ClientHello MUST have empty legacy_session_id (len == 0)
							t0 = 0
							mem32[conn_s + Tls13Conn.client_sid_len] = t0:32
							t0 = mem64[io_s + Tls13Io.tx_len]
							a0 = conn_s
							a1 = mem64[io_s + Tls13Io.tx_buf]
							a1 += t0
							a2 = mem64[io_s + Tls13Io.tx_cap]
							a2 -= t0
							a3 = 1              // raw_mode = 1
							invoke tls13_build_client_hello
							if rv1 ~= 0 then
								t0 = mem64[io_s + Tls13Io.tx_len]
								t0 += rv0
								mem64[io_s + Tls13Io.tx_len] = t0
								t0 = TLS_ST_WAIT_SH
								mem32[conn_s + Tls13Conn.state] = t0:32
								t0 = TLS_OK
								mem64[stack + frame.res] = t0
							end
						end
					end
				end
			end

			if slen_s ~= 0 then
				// RFC 9001 §4.1.3: enforce exact QUIC encryption level for current handshake state
				t0 = mem32[conn_s + Tls13Conn.state]
				a0:32 = mem32[stack + frame.lvl_v]
				t1 = 0
				if t0 == TLS_ST_WAIT_CH then
					if a0:32 == TLS_QUIC_LEVEL_INITIAL then
						t1 = 1
					end
				elseif t0 == TLS_ST_WAIT_SH then
					if a0:32 == TLS_QUIC_LEVEL_INITIAL then
						t1 = 1
					end
				elseif t0 == TLS_ST_WAIT_EE then
					if a0:32 == TLS_QUIC_LEVEL_HANDSHAKE then
						t1 = 1
					end
				elseif t0 == TLS_ST_WAIT_CERT then
					if a0:32 == TLS_QUIC_LEVEL_HANDSHAKE then
						t1 = 1
					end
				elseif t0 == TLS_ST_WAIT_CV then
					if a0:32 == TLS_QUIC_LEVEL_HANDSHAKE then
						t1 = 1
					end
				elseif t0 == TLS_ST_WAIT_SFIN then
					if a0:32 == TLS_QUIC_LEVEL_HANDSHAKE then
						t1 = 1
					end
				elseif t0 == TLS_ST_WAIT_CFIN then
					if a0:32 == TLS_QUIC_LEVEL_HANDSHAKE then
						t1 = 1
					end
				elseif t0 == TLS_ST_ESTABLISHED then
					if a0:32 == TLS_QUIC_LEVEL_APP then
						t1 = 1
					end
				end
				if t1 == 0 then
					goto .raw_err
				end

				t0 = Tls13Conn.hs_buf
				a3 = conn_s
				a3 += t0
				mem64[stack + frame.hs_ptr] = a3

				t0 = mem32[conn_s + Tls13Conn.hs_buf_len]
				t1 = t0
				t1 += slen_s
				a4 = TLS_HS_BUF_CAP
				if t1 <=u a4 then
					a0 = a3
					a0 += t0
					a1 = src_s
					a2 = slen_s
					invoke tls13_memcpy
					mem32[conn_s + Tls13Conn.hs_buf_len] = t1:32

					// Drain complete handshake messages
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
							a1 += 4
							if a1 <=u t0 then
								t1 = mem32[conn_s + Tls13Conn.state]
								mem32[stack + frame.prev_st] = t1:32
								t1 = mem8[a3 + 0]
								mem32[stack + frame.msg_t] = t1:32

								a0 = conn_s
								a2 = a1
								a1 = a3
								a3 = io_s
								plen_s = a2
								invoke tls13_dispatch_hs_msg
								if rv0 == 0 then
									t0 = TLS_ST_ERROR
									mem32[conn_s + Tls13Conn.state] = t0:32
									t0 = TLS_ERR
									mem64[stack + frame.res] = t0
									break
								end

								t0 = mem32[conn_s + Tls13Conn.hs_buf_len]
								t0 -= plen_s
								mem32[conn_s + Tls13Conn.hs_buf_len] = t0:32

								// RFC 9001 §4.1.3: key-change handshake messages MUST NOT coalesce across levels
								if t0 ~= 0 then
									t1 = mem32[stack + frame.prev_st]
									a0 = 0
									if t1 == TLS_ST_WAIT_SH then
										a0 = 1
									elseif t1 == TLS_ST_WAIT_CH then
										a0 = 1
									elseif t1 == TLS_ST_WAIT_SFIN then
										a0 = 1
									elseif t1 == TLS_ST_WAIT_CFIN then
										a0 = 1
									end
									t1 = mem32[stack + frame.msg_t]
									if t1 == TLS_HS_KEY_UPDATE then
										a0 = 1
									end
									if a0 ~= 0 then
										t1 = TLS_ST_ERROR
										mem32[conn_s + Tls13Conn.state] = t1:32
										t1 = TLS_ERR
										mem64[stack + frame.res] = t1
										break
									end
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

			.raw_err:
			rv0 = mem64[stack + frame.res]
			t0 = TLS_ERR
			if rv0 == t0 then
				t1 = TLS_ST_ERROR
				mem32[conn_s + Tls13Conn.state] = t1:32
			end
			.raw_done:
		end
		ret
	end

// ---- Public: get_quic_secrets(conn: *const Tls13Conn, out: *Tls13QuicSecrets): bool ----
align 16
get_quic_secrets:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let conn_s @ abi.s0, out_s @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			conn_s = a0
			out_s = a1
			rv0 = 0
			if conn_s ~= 0 then
				if out_s ~= 0 then
					t0 = mem32[conn_s + Tls13Conn.cipher]
					if t0 ~= 0 then
						mem32[out_s + Tls13QuicSecrets.cipher] = t0:32
						t1 = TLS_AES_256_GCM_SHA384
						if t0 == t1 then
							t1 = 48
						else
							t1 = 32
						end
						mem32[out_s + Tls13QuicSecrets.secret_len] = t1:32

						// Copy c_hs, s_hs, c_ap, s_ap (4 * 48 = 192 bytes contiguous in Tls13KeySched!)
						a0 = out_s
						a0 += Tls13QuicSecrets.c_hs_secret
						a1 = conn_s
						a1 += Tls13Conn.ks
						a1 += rec.Tls13KeySched.c_hs_secret
						a2 = 192
						invoke tls13_memcpy
						rv0 = 1
					end
				end
			end
		end
		ret
	end

end
