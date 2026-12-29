# STUN codec fixtures (`std/net/stun`)

Check a [STUN codec](../../../../std/net/stun.hydro) change against published packets and independent round trips without a network server. From the repository root on Linux x86-64 with Python 3 and `qemu-aarch64`:

```sh
make hydro
bash tests/test_std_stun.sh
```

Expect both `sysv_x64` and `aapcs64` runtime passes. Each pair of hex digits is one byte; whitespace is ignored. For a new project vector, record its decoded fields below and add the corresponding assertions to the [driver](../../../test_std_stun.sh).

## RFC 5769 test vectors (verbatim, unpinned modifications: none)

| File | Bytes | Source | Expected decoded content |
| --- | --- | --- | --- |
| `rfc5769_request.hex` | 108 | RFC 5769 §2.1 Sample Request | Binding request, body 88, txid `b7e7a701bc34d686fa87dfae`, 6 attributes, USERNAME `evtj:h6vY` (9 B, space padding), SOFTWARE `STUN test client` (16 B), PRIORITY, ICE-CONTROLLED, MESSAGE-INTEGRITY, FINGERPRINT `0xe57a3bcf` |
| `rfc5769_ipv4_response.hex` | 80 | RFC 5769 §2.2 Sample IPv4 Response | Binding success response, body 60, same txid, XOR-MAPPED-ADDRESS at offset 36 decoding to `192.0.2.1:32853`, SOFTWARE `test vector` (11 B, space padding), MESSAGE-INTEGRITY, FINGERPRINT `0xc07d4c96` |
| `rfc5769_ipv6_response.hex` | 92 | RFC 5769 §2.3 Sample IPv6 Response | Binding success response, body 72, same txid, XOR-MAPPED-ADDRESS at offset 36 decoding to `[2001:db8:1234:5678:11:2233:4455:6677]:32853`, FINGERPRINT `0xc8fb0b4c` |
| `rfc5769_long_term_request.hex` | 116 | RFC 5769 §2.4 Long-Term Authentication Request | Binding request, body 96, txid `78ad3433c6ad72c029da412e`, USERNAME 18 B UTF-8, NONCE, REALM, MESSAGE-INTEGRITY, no FINGERPRINT |

The RFC vectors carry MESSAGE-INTEGRITY (HMAC-SHA1, out of scope for this layer) and non-zero
padding bytes (spaces), so they are decode-only: the codec recognises MESSAGE-INTEGRITY and
accepts arbitrary padding, but never re-emits MESSAGE-INTEGRITY.

## Project fixtures (independent Python reference)

These were produced by the reference encoder below, which does not share code with the Hydro
module; `tests/test_std_stun.sh` requires `stun.decode` + `stun.encode` to reproduce each fixture
byte-for-byte and to match the field values asserted by hand in the driver.

| File | Bytes | Message | Contents |
| --- | --- | --- | --- |
| `sapphire_ipv4_response.hex` | 60 | Binding success response | XOR-MAPPED-ADDRESS `203.0.113.7:4444`, SOFTWARE `sapphire-stun` (13 B + 3 zero pad), FINGERPRINT `0x4b3dc580` |
| `sapphire_ipv6_response.hex` | 44 | Binding success response | XOR-MAPPED-ADDRESS `[2001:db8::42]:3478` (no padding) |
| `sapphire_error_response.hex` | 40 | Binding error response | ERROR-CODE 400 `Bad Request` (1 zero pad byte) |
| `sapphire_request_username.hex` | 52 | Binding request | USERNAME `silphroad` (9 B + 3 zero pad), SOFTWARE `stun` (4 B), FINGERPRINT `0xd66bda0b` |
| `sapphire_mapped_response.hex` | 32 | Binding success response | MAPPED-ADDRESS (un-XORed) `192.168.1.9:8080` |

### Reference encoder

```python
import struct, zlib

COOKIE = bytes.fromhex("2112a442")

def pad4(b):
    return b + b"\x00" * ((4 - len(b) % 4) % 4)

def attr(kind, value):
    return struct.pack(">HH", kind, len(value)) + pad4(value)

def xor_mapped(family, port, addr, txid):
    key = COOKIE + txid
    head = struct.pack(">BBH", 0, family, port ^ 0x2112)
    return attr(0x0020, head + bytes(x ^ y for x, y in zip(addr, key)))

def message(msg_type, txid, body):
    return struct.pack(">HH", msg_type, len(body)) + COOKIE + txid + body
```

FINGERPRINT is appended last as `attr(0x8028, struct.pack(">I", zlib.crc32(header + body) ^ 0x5354554e))`
with the header length field already counting those final 8 bytes, exactly as RFC 5389 §15.5 requires.
