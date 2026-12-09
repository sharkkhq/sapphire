// std/net/ws.asm — Layer 1: Freestanding Dual-Arch RFC 6455 WebSockets & FIPS 180-4 SHA-1
// Dependencies: std/enc/codec.asm (for base64_encode ONLY; zero OS/syscall, zero mutable globals, 0 bytes on import)
// Portable dual-arch (`aapcs64`, `sysv_x64`), 100% pure portable `do ... end`.
// Regions: rodata, text

import "std/enc/codec.asm" as codec

if_arch x86
    bits 64
end

// ============================================================================
// Constants & Structs
// ============================================================================

WS_OP_CONT  = 0
WS_OP_TEXT  = 1
WS_OP_BIN   = 2
WS_OP_CLOSE = 8
WS_OP_PING  = 9
WS_OP_PONG  = 10

WS_FIN      = 0x80
WS_MASK     = 0x100

WS_OK         = 0
WS_INCOMPLETE = 1
WS_ERR        = -1

struct WsFrame, layout=c
    fin:         u8         // +0
    opcode:      u8         // +1
    masked:      u8         // +2
    _pad0:       u8         // +3
    mask_key:    u32        // +4  (little-endian 4-byte mask key, 0 if unmasked)
    hdr_len:     u64        // +8  (total frame header length in bytes)
    payload_len: u64        // +16 (payload length in bytes)
end
assert WsFrame.SIZE == 24
assert WsFrame.fin == 0
assert WsFrame.opcode == 1
assert WsFrame.masked == 2
assert WsFrame._pad0 == 3
assert WsFrame.mask_key == 4
assert WsFrame.hdr_len == 8
assert WsFrame.payload_len == 16

struct TxQueue, layout=c
    buf:  u64               // +0  (*u8 caller-owned backing storage)
    cap:  u64               // +8  (backing capacity in bytes)
    head: u64               // +16 (read/drain offset, 0 <= head <= tail <= cap)
    tail: u64               // +24 (write offset)
end
assert TxQueue.SIZE == 32
assert TxQueue.buf == 0
assert TxQueue.cap == 8
assert TxQueue.head == 16
assert TxQueue.tail == 24

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

contract _ws_sha1_compress
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 416
    stack_net 0
end

// hydro: function ws_sha1_hash(src: *const u8, len: usize, out20: *u8)
contract ws_sha1_hash
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 608
    stack_net 0
end

// hydro: function accept_key(client_key: *const u8, key_len: usize, out28: *u8, out_cap: usize): (usize, bool)
contract accept_key
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 992
    stack_net 0
end

// hydro: function decode_header(buf: *const u8, len: usize, out: *WsFrame): i64
contract decode_header
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// hydro: function unmask(buf: *u8, len: usize, mask_key_le: u32)
contract unmask
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function encode_frame(fin_op_flags: u32, mask_key: u32, payload: *const u8, payload_len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract encode_frame
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end

// hydro: function rx_shift(buf: *u8, len: usize, consumed: usize): usize
contract rx_shift
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function tx_init(q: *TxQueue, buf: *u8, cap: usize)
contract tx_init
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function tx_append(q: *TxQueue, src: *const u8, len: usize): bool
contract tx_append
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.ret0, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// hydro: function tx_advance(q: *TxQueue, sent: usize)
contract tx_advance
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg2, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function tx_pending(q: *const TxQueue): (*const u8, usize)
contract tx_pending
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.ret0, abi.ret1, abi.arg2, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// ============================================================================
// Read-Only Constants
// ============================================================================
region rodata, align=16

ws_sha1_iv:
    dword 0x67452301
    dword 0xEFCDAB89
    dword 0x98BADCFE
    dword 0x10325476
    dword 0xC3D2E1F0
assert $ - ws_sha1_iv == 20

ws_sha1_k:
    dword 0x5A827999
    dword 0x6ED9EBA1
    dword 0x8F1BBCDC
    dword 0xCA62C1D6
assert $ - ws_sha1_k == 16

ws_guid:
    byte "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
assert $ - ws_guid == 36

end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// Internal FIPS 180-4 SHA-1 single 64-byte block compression.
_ws_sha1_compress:
    do
        let st_in @ abi.arg0, blk_in @ abi.arg1
        let a @ abi.s0, b @ abi.s1, c @ abi.s2, d @ abi.s3, e @ abi.s4
        let i @ abi.arg0, f @ abi.arg1, k @ abi.arg2, tmp @ abi.arg3, rot @ abi.arg4, ktbl @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1

        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(w: u8[320], st_s: u64)
            mem64[stack + frame.st_s] = st_in
            // Reuse `a` (abi.s0) as w_ptr during W[0..79] schedule initialization
            addr_stack @a, frame.w

            // Load W[0..15] big-endian from blk_in (currently in f = abi.arg1)
            i = 0
            while i <u 16 do
                tmp = i
                tmp <<= 2
                t0 = mem8[f + tmp]
                t0:32 <<= 24
                tmp += 1
                t1 = mem8[f + tmp]
                t1:32 <<= 16
                t0:32 |= t1:32
                tmp += 1
                t1 = mem8[f + tmp]
                t1:32 <<= 8
                t0:32 |= t1:32
                tmp += 1
                t1 = mem8[f + tmp]
                t0:32 |= t1:32
                mem32[a + i * 4] = t0:32
                i += 1
            end

            // Expand W[16..79]
            i = 16
            while i <u 80 do
                tmp = i
                tmp -= 3
                t0 = mem32[a + tmp * 4]
                tmp = i
                tmp -= 8
                t1 = mem32[a + tmp * 4]
                t0:32 ~= t1:32
                tmp = i
                tmp -= 14
                t1 = mem32[a + tmp * 4]
                t0:32 ~= t1:32
                tmp = i
                tmp -= 16
                t1 = mem32[a + tmp * 4]
                t0:32 ~= t1:32
                t1:32 = t0:32
                t0:32 <<= 1
                t1:32 >>= 31
                t0:32 |= t1:32
                mem32[a + i * 4] = t0:32
                i += 1
            end

            // Load working state a..e
            tmp = mem64[stack + frame.st_s]
            a = mem32[tmp + 0]
            b = mem32[tmp + 4]
            c = mem32[tmp + 8]
            d = mem32[tmp + 12]
            e = mem32[tmp + 16]

            addr.near @ktbl, ws_sha1_k
            i = 0
            while i <u 80 do
                if i <u 20 then
                    f:32 = b:32
                    f:32 &= c:32
                    t0:32 = b:32
                    t0:32 = ~t0:32
                    t0:32 &= d:32
                    f:32 |= t0:32
                    k = mem32[ktbl + 0]
                else
                    if i <u 40 then
                        f:32 = b:32
                        f:32 ~= c:32
                        f:32 ~= d:32
                        k = mem32[ktbl + 4]
                    else
                        if i <u 60 then
                            f:32 = b:32
                            f:32 &= c:32
                            t0:32 = b:32
                            t0:32 &= d:32
                            f:32 |= t0:32
                            t0:32 = c:32
                            t0:32 &= d:32
                            f:32 |= t0:32
                            k = mem32[ktbl + 8]
                        else
                            f:32 = b:32
                            f:32 ~= c:32
                            f:32 ~= d:32
                            k = mem32[ktbl + 12]
                        end
                    end
                end

                // rot = rotl32(a, 5) + f + e + k + W[i]
                rot:32 = a:32
                rot:32 <<= 5
                t0:32 = a:32
                t0:32 >>= 27
                rot:32 |= t0:32
                addr_stack @t1, frame.w
                t0 = mem32[t1 + i * 4]
                rot:32 += f:32
                rot:32 += e:32
                rot:32 += k:32
                rot:32 += t0:32

                e:32 = d:32
                d:32 = c:32
                // c = rotl32(b, 30)
                c:32 = b:32
                c:32 <<= 30
                t0:32 = b:32
                t0:32 >>= 2
                c:32 |= t0:32
                b:32 = a:32
                a:32 = rot:32
                i += 1
            end

            // Add back into state
            tmp = mem64[stack + frame.st_s]
            t0 = mem32[tmp + 0]
            t0:32 += a:32
            mem32[tmp + 0] = t0:32
            t0 = mem32[tmp + 4]
            t0:32 += b:32
            mem32[tmp + 4] = t0:32
            t0 = mem32[tmp + 8]
            t0:32 += c:32
            mem32[tmp + 8] = t0:32
            t0 = mem32[tmp + 12]
            t0:32 += d:32
            mem32[tmp + 12] = t0:32
            t0 = mem32[tmp + 16]
            t0:32 += e:32
            mem32[tmp + 16] = t0:32
        end
        ret
    end

// Freestanding FIPS 180-4 SHA-1 hash: src[0..len) -> out20[0..20).
ws_sha1_hash:
    do
        let src_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
        let cur @ abi.s0, rem @ abi.s1, out @ abi.s2, orig_len @ abi.s3, st_p @ abi.s4
        let a0 @ abi.arg0, a1 @ abi.arg1, idx @ abi.arg2, v @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st: u8[24], blk: u8[64]), align 16
            cur = src_in
            rem = len_in
            orig_len = len_in
            out = out_in
            addr_stack @st_p, frame.st

            // Initialize SHA-1 IV from rodata
            addr.near @t0, ws_sha1_iv
            t1 = mem32[t0 + 0]
            mem32[st_p + 0] = t1:32
            t1 = mem32[t0 + 4]
            mem32[st_p + 4] = t1:32
            t1 = mem32[t0 + 8]
            mem32[st_p + 8] = t1:32
            t1 = mem32[t0 + 12]
            mem32[st_p + 12] = t1:32
            t1 = mem32[t0 + 16]
            mem32[st_p + 16] = t1:32

            // Compress full 64-byte blocks
            while rem >=u 64 do
                a0 = st_p
                a1 = cur
                invoke _ws_sha1_compress
                cur += 64
                rem -= 64
            end

            // Zero 64-byte tail block (a1 holds &blk while cur is still needed)
            addr_stack @a1, frame.blk
            t0 = 0
            idx = 0
            while idx <u 64 do
                mem64[a1 + idx] = t0
                idx += 8
            end

            // Copy remaining 0..63 bytes and append 0x80
            idx = 0
            while idx <u rem do
                t0 = mem8[cur + idx]
                mem8[a1 + idx] = t0
                idx += 1
            end
            t0 = 0x80
            mem8[a1 + rem] = t0

            // cur is dead now; reuse cur (abi.s0) to hold &blk across calls
            cur = a1

            // If rem >= 56, compress this block and zero for length block
            if rem >=u 56 then
                a0 = st_p
                a1 = cur
                invoke _ws_sha1_compress
                t0 = 0
                idx = 0
                while idx <u 64 do
                    mem64[cur + idx] = t0
                    idx += 8
                end
            end

            // Write 64-bit big-endian bit length (orig_len << 3) at blk[56..63]
            v = orig_len
            v <<= 3
            t0 = v
            t0 >>= 56
            mem8[cur + 56] = t0
            t0 = v
            t0 >>= 48
            mem8[cur + 57] = t0
            t0 = v
            t0 >>= 40
            mem8[cur + 58] = t0
            t0 = v
            t0 >>= 32
            mem8[cur + 59] = t0
            t0 = v
            t0 >>= 24
            mem8[cur + 60] = t0
            t0 = v
            t0 >>= 16
            mem8[cur + 61] = t0
            t0 = v
            t0 >>= 8
            mem8[cur + 62] = t0
            mem8[cur + 63] = v

            // Final block compression
            a0 = st_p
            a1 = cur
            invoke _ws_sha1_compress

            // Serialize state[0..4] big-endian to out20[0..19]
            idx = 0
            while idx <u 5 do
                v = mem32[st_p + idx * 4]
                a0 = idx
                a0 <<= 2
                t0 = v
                t0 >>= 24
                mem8[out + a0] = t0
                a0 += 1
                t0 = v
                t0 >>= 16
                mem8[out + a0] = t0
                a0 += 1
                t0 = v
                t0 >>= 8
                mem8[out + a0] = t0
                a0 += 1
                mem8[out + a0] = v
                idx += 1
            end
        end
        ret
    end

// RFC 6455 §1.3 Sec-WebSocket-Accept key derivation:
// Base64(SHA-1(client_key || "258EAFA5-E914-47DA-95CA-C5AB0DC85B11")) -> 28 bytes.
// Returns (28, 1) on success or (0, 0) on invalid capacity or key_len > 220.
accept_key:
    do
        let key_in @ abi.arg0, klen_in @ abi.arg1, out_in @ abi.arg2, cap_in @ abi.arg3
        let out_p @ abi.s0, out_c @ abi.s1, cbuf @ abi.s2, dig @ abi.s3, klen @ abi.s4
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1

        if cap_in <u 28 then
            r0 = 0
            r1 = 0
            ret
        end
        if klen_in >u 220 then
            r0 = 0
            r1 = 0
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(concat: u8[256], digest: u8[24]), align 16
            out_p = out_in
            out_c = cap_in
            klen = klen_in
            addr_stack @cbuf, frame.concat
            addr_stack @dig, frame.digest

            // Copy client_key[0..klen)
            t0 = 0
            while t0 <u klen do
                t1 = mem8[key_in + t0]
                mem8[cbuf + t0] = t1
                t0 += 1
            end

            // Append 36-byte RFC 6455 GUID
            addr.near @a2, ws_guid
            t0 = 0
            while t0 <u 36 do
                t1 = mem8[a2 + t0]
                a3 = klen
                a3 += t0
                mem8[cbuf + a3] = t1
                t0 += 1
            end

            // SHA-1(client_key || GUID) -> digest[0..20)
            a0 = cbuf
            a1 = klen
            a1 += 36
            a2 = dig
            invoke ws_sha1_hash

            // Base64(digest[0..20)) -> out_p[0..28)
            a0 = dig
            a1 = 20
            a2 = out_p
            a3 = out_c
            invoke codec.base64_encode
        end
        ret
    end

// Parse RFC 6455 §5.2 frame header & verify full frame (header + payload) is present in buf[0..len).
// Returns WS_OK (0), WS_INCOMPLETE (1), or WS_ERR (-1).
decode_header:
    do
        let buf_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
        let buf @ abi.s0, len @ abi.s1, out @ abi.s2
        let hdr0 @ abi.arg0, hdr1 @ abi.arg1, op @ abi.arg2, len7 @ abi.arg3
        let hlen @ abi.arg4, plen @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0

        if len_in <u 2 then
            r0 = WS_INCOMPLETE
            ret
        end

        frame save abi.s0, abi.s1, abi.s2
            buf = buf_in
            len = len_in
            out = out_in

            hdr0 = mem8[buf + 0]
            hdr1 = mem8[buf + 1]

            // Reject non-zero RSV1/RSV2/RSV3 bits
            t0 = hdr0
            t0 &= 0x70
            if t0 ~= 0 then
                r0 = WS_ERR
            else
                op = hdr0
                op &= 0x0F
                len7 = hdr1
                len7 &= 0x7F

                // Reject reserved opcodes (3..7, 11..15)
                t1 = 0
                if op >=u 3 then
                    if op <=u 7 then
                        t1 = 1
                    end
                end
                if op >=u 11 then
                    t1 = 1
                end

                // Control frames (opcode >= 8) must have FIN=1 and payload_len <= 125
                if op >=u 8 then
                    t0 = hdr0
                    t0 &= 0x80
                    if t0 == 0 then
                        t1 = 1
                    end
                    if len7 >u 125 then
                        t1 = 1
                    end
                end

                if t1 ~= 0 then
                    r0 = WS_ERR
                else
                    // Decode payload length
                    t1 = 0
                    if len7 <u 126 then
                        plen = len7
                        hlen = 2
                    else
                        if len7 == 126 then
                            if len <u 4 then
                                t1 = 1
                            else
                                plen = mem8[buf + 2]
                                plen <<= 8
                                t0 = mem8[buf + 3]
                                plen |= t0
                                hlen = 4
                            end
                        else
                            // len7 == 127: 64-bit big-endian length, MSB must be 0
                            if len <u 10 then
                                t1 = 1
                            else
                                t0 = mem8[buf + 2]
                                t0 &= 0x80
                                if t0 ~= 0 then
                                    t1 = 2
                                else
                                    plen = mem8[buf + 2]
                                    plen <<= 8
                                    t0 = mem8[buf + 3]
                                    plen |= t0
                                    plen <<= 8
                                    t0 = mem8[buf + 4]
                                    plen |= t0
                                    plen <<= 8
                                    t0 = mem8[buf + 5]
                                    plen |= t0
                                    plen <<= 8
                                    t0 = mem8[buf + 6]
                                    plen |= t0
                                    plen <<= 8
                                    t0 = mem8[buf + 7]
                                    plen |= t0
                                    plen <<= 8
                                    t0 = mem8[buf + 8]
                                    plen |= t0
                                    plen <<= 8
                                    t0 = mem8[buf + 9]
                                    plen |= t0
                                    hlen = 10
                                end
                            end
                        end
                    end

                    if t1 == 1 then
                        r0 = WS_INCOMPLETE
                    else
                        if t1 == 2 then
                            r0 = WS_ERR
                        else
                            // Optional 4-byte mask key
                            t0 = hdr1
                            t0 >>= 7
                            if t0 ~= 0 then
                                t1 = hlen
                                t1 += 4
                                if len <u t1 then
                                    r0 = WS_INCOMPLETE
                                else
                                    // Overflow-safe check: len - (hlen+4) >= plen
                                    t0 = len
                                    t0 -= t1
                                    if t0 <u plen then
                                        r0 = WS_INCOMPLETE
                                    else
                                        t0 = mem32[buf + hlen]
                                        mem32[out + WsFrame.mask_key] = t0:32
                                        hlen = t1
                                        t0 = hdr0
                                        t0 >>= 7
                                        mem8[out + WsFrame.fin] = t0
                                        mem8[out + WsFrame.opcode] = op
                                        t0 = 1
                                        mem8[out + WsFrame.masked] = t0
                                        t0 = 0
                                        mem8[out + WsFrame._pad0] = t0
                                        mem64[out + WsFrame.hdr_len] = hlen
                                        mem64[out + WsFrame.payload_len] = plen
                                        r0 = WS_OK
                                    end
                                end
                            else
                                // Unmasked frame
                                t0 = len
                                t0 -= hlen
                                if t0 <u plen then
                                    r0 = WS_INCOMPLETE
                                else
                                    t0 = 0
                                    mem32[out + WsFrame.mask_key] = t0:32
                                    t0 = hdr0
                                    t0 >>= 7
                                    mem8[out + WsFrame.fin] = t0
                                    mem8[out + WsFrame.opcode] = op
                                    t0 = 0
                                    mem8[out + WsFrame.masked] = t0
                                    mem8[out + WsFrame._pad0] = t0
                                    mem64[out + WsFrame.hdr_len] = hlen
                                    mem64[out + WsFrame.payload_len] = plen
                                    r0 = WS_OK
                                end
                            end
                        end
                    end
                end
            end
        end
        ret
    end

// In-place RFC 6455 masking/unmasking: buf[i] ^= mask_key_le[i & 3].
unmask:
    do
        let buf @ abi.arg0, len @ abi.arg1, mkey @ abi.arg2
        let idx @ abi.arg3, b @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1

        idx = 0
        while idx <u len do
            b = mem8[buf + idx]
            t0 = mkey
            t0 &= 0xFF
            b ~= t0
            mem8[buf + idx] = b
            // Rotate mkey right by 8 bits so byte (i+1)&3 moves into [7:0]
            t0:32 = mkey:32
            t0:32 >>= 8
            t1:32 = mkey:32
            t1:32 <<= 24
            mkey:32 = t0:32
            mkey:32 |= t1:32
            idx += 1
        end
        ret
    end

// Build complete RFC 6455 frame into dst[0..dst_cap).
// fin_op_flags: bits 0..3 = opcode, bit 7 (WS_FIN=0x80) = FIN, bit 8 (WS_MASK=0x100) = mask with mask_key.
// Returns (total_written, 1) on success or (0, 0) on insufficient capacity.
encode_frame:
    do
        let flg_in @ abi.arg0, mkey_in @ abi.arg1, pay_in @ abi.arg2
        let plen_in @ abi.arg3, dst_in @ abi.arg4, cap_in @ abi.arg5
        let pay @ abi.s0, plen @ abi.s1, dst @ abi.s2, cap @ abi.s3, mkey @ abi.s4
        let pos @ abi.arg0, hdr0 @ abi.arg1, hdr1 @ abi.arg2, hlen @ abi.arg3
        let idx @ abi.arg4, v @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1

        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(umask: u64)
            mkey = mkey_in
            pay = pay_in
            plen = plen_in
            dst = dst_in
            cap = cap_in
            t1 = flg_in
            hdr0 = flg_in
            t0 = 0x8F
            hdr0 &= t0
            t1 >>= 8
            t1 &= 1
            mem64[stack + frame.umask] = t1

            // Compute compact header length
            if plen <u 126 then
                hdr1 = plen
                hlen = 2
            else
                t0 = plen
                t0 >>= 16
                if t0 == 0 then
                    hdr1 = 126
                    hlen = 4
                else
                    hdr1 = 127
                    hlen = 10
                end
            end
            t0 = mem64[stack + frame.umask]
            if t0 ~= 0 then
                hdr1 |= 0x80
                hlen += 4
            end

            // Overflow-safe capacity check: hlen + plen <= cap
            if cap <u hlen then
                r0 = 0
                r1 = 0
            else
                t0 = cap
                t0 -= hlen
                if plen >u t0 then
                    r0 = 0
                    r1 = 0
                else
                    // Write header bytes 0..1
                    mem8[dst + 0] = hdr0
                    mem8[dst + 1] = hdr1
                    pos = 2

                    // Write extended payload length if >= 126
                    if plen >=u 126 then
                        t0 = plen
                        t0 >>= 16
                        if t0 == 0 then
                            t0 = plen
                            t0 >>= 8
                            mem8[dst + 2] = t0
                            mem8[dst + 3] = plen
                            pos = 4
                        else
                            t0 = plen
                            t0 >>= 56
                            mem8[dst + 2] = t0
                            t0 = plen
                            t0 >>= 48
                            mem8[dst + 3] = t0
                            t0 = plen
                            t0 >>= 40
                            mem8[dst + 4] = t0
                            t0 = plen
                            t0 >>= 32
                            mem8[dst + 5] = t0
                            t0 = plen
                            t0 >>= 24
                            mem8[dst + 6] = t0
                            t0 = plen
                            t0 >>= 16
                            mem8[dst + 7] = t0
                            t0 = plen
                            t0 >>= 8
                            mem8[dst + 8] = t0
                            mem8[dst + 9] = plen
                            pos = 10
                        end
                    end

                    // Write 4-byte mask key if masked
                    t0 = mem64[stack + frame.umask]
                    if t0 ~= 0 then
                        mem32[dst + pos] = mkey:32
                        pos += 4
                    end

                    // Copy (and optionally mask) payload
                    idx = 0
                    t0 = mem64[stack + frame.umask]
                    if t0 ~= 0 then
                        while idx <u plen do
                            v = mem8[pay + idx]
                            t0 = mkey
                            t0 &= 0xFF
                            v ~= t0
                            mem8[dst + pos] = v
                            // Rotate mkey right by 8
                            t0:32 = mkey:32
                            t0:32 >>= 8
                            t1:32 = mkey:32
                            t1:32 <<= 24
                            mkey:32 = t0:32
                            mkey:32 |= t1:32
                            pos += 1
                            idx += 1
                        end
                    else
                        while idx <u plen do
                            v = mem8[pay + idx]
                            mem8[dst + pos] = v
                            pos += 1
                            idx += 1
                        end
                    end

                    r0 := pos
                    r1 = 1
                end
            end
        end
        ret
    end

// Overlap-safe RX buffer compaction: moves buf[consumed..len) down to buf[0..len-consumed).
// Returns remaining length (0 if buf == NULL or consumed >= len; len if consumed == 0).
rx_shift:
    do
        let buf @ abi.arg0, len @ abi.arg1, consumed @ abi.arg2
        let rem @ abi.arg3, src @ abi.arg4, idx @ abi.arg5
        let t0 @ abi.t0, r0 @ abi.ret0

        if buf == 0 then
            r0 = 0
            ret
        end
        if consumed >=u len then
            r0 = 0
            ret
        end
        if consumed == 0 then
            r0 = len
            ret
        end

        rem = len
        rem -= consumed
        src = buf
        src += consumed
        idx = 0
        while idx <u rem do
            t0 = mem8[src + idx]
            mem8[buf + idx] = t0
            idx += 1
        end
        r0 = rem
        ret
    end

// Initialize bounded non-blocking TX queue over caller-owned backing storage.
tx_init:
    do
        let q @ abi.arg0, buf @ abi.arg1, cap @ abi.arg2
        let t0 @ abi.t0

        if q == 0 then
            ret
        end
        t0 = 0
        if buf == 0 then
            mem64[q + TxQueue.buf] = t0
            mem64[q + TxQueue.cap] = t0
        else
            mem64[q + TxQueue.buf] = buf
            mem64[q + TxQueue.cap] = cap
        end
        mem64[q + TxQueue.head] = t0
        mem64[q + TxQueue.tail] = t0
        ret
    end

// Append src[0..len) into bounded TX queue; auto-compacts head..tail down to 0 if needed.
// Returns 1 on success, 0 if queue is full or arguments/state are invalid.
tx_append:
    do
        let q @ abi.arg0, src @ abi.arg1, len @ abi.arg2
        let buf @ abi.s0, cap @ abi.s1, tail @ abi.s2
        let head @ abi.arg3, idx @ abi.arg4, used @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0

        if q == 0 then
            r0 = 0
            ret
        end

        frame save abi.s0, abi.s1, abi.s2
            buf = mem64[q + TxQueue.buf]
            cap = mem64[q + TxQueue.cap]
            head = mem64[q + TxQueue.head]
            tail = mem64[q + TxQueue.tail]

            if buf == 0 then
                r0 = 0
            else
                if head >u tail then
                    r0 = 0
                else
                    if tail >u cap then
                        r0 = 0
                    else
                        if len == 0 then
                            r0 = 1
                        else
                            if src == 0 then
                                r0 = 0
                            else
                                // Check free tail space: avail = cap - tail
                                t0 = cap
                                t0 -= tail
                                if t0 <u len then
                                    // Check total free space after compaction: cap - (tail - head) >= len
                                    used = tail
                                    used -= head
                                    t1 = cap
                                    t1 -= used
                                    if t1 <u len then
                                        r0 = 0
                                    else
                                        // Auto-compact buf[head..tail) -> buf[0..used)
                                        if head >u 0 then
                                            idx = 0
                                            while idx <u used do
                                                t0 = head
                                                t0 += idx
                                                t1 = mem8[buf + t0]
                                                mem8[buf + idx] = t1
                                                idx += 1
                                            end
                                            head = 0
                                            tail = used
                                            mem64[q + TxQueue.head] = head
                                            mem64[q + TxQueue.tail] = tail
                                        end
                                        // Copy src[0..len) -> buf[tail..tail+len)
                                        idx = 0
                                        while idx <u len do
                                            t0 = mem8[src + idx]
                                            t1 = tail
                                            t1 += idx
                                            mem8[buf + t1] = t0
                                            idx += 1
                                        end
                                        tail += len
                                        mem64[q + TxQueue.tail] = tail
                                        r0 = 1
                                    end
                                else
                                    // Fast path: fits at tail without compaction
                                    idx = 0
                                    while idx <u len do
                                        t0 = mem8[src + idx]
                                        t1 = tail
                                        t1 += idx
                                        mem8[buf + t1] = t0
                                        idx += 1
                                    end
                                    tail += len
                                    mem64[q + TxQueue.tail] = tail
                                    r0 = 1
                                end
                            end
                        end
                    end
                end
            end
        end
        ret
    end

// Advance TX queue head by min(sent, tail - head); resets head = tail = 0 when drained.
tx_advance:
    do
        let q @ abi.arg0, sent @ abi.arg1
        let pend @ abi.arg2, head @ abi.t0, tail @ abi.t1

        if q == 0 then
            ret
        end
        head = mem64[q + TxQueue.head]
        tail = mem64[q + TxQueue.tail]
        if head >=u tail then
            head = 0
            mem64[q + TxQueue.head] = head
            mem64[q + TxQueue.tail] = head
            ret
        end
        pend = tail
        pend -= head
        if sent >=u pend then
            head = 0
            mem64[q + TxQueue.head] = head
            mem64[q + TxQueue.tail] = head
        else
            head += sent
            mem64[q + TxQueue.head] = head
        end
        ret
    end

// Return contiguous pending TX slice (ptr = buf + head, len = tail - head) or (0, 0) when empty.
tx_pending:
    do
        let q @ abi.arg0, tail @ abi.arg2
        let buf @ abi.t0, head @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1

        if q == 0 then
            r0 = 0
            r1 = 0
            ret
        end
        buf = mem64[q + TxQueue.buf]
        head = mem64[q + TxQueue.head]
        tail = mem64[q + TxQueue.tail]
        if buf == 0 then
            r0 = 0
            r1 = 0
            ret
        end
        if head >=u tail then
            r0 = 0
            r1 = 0
            ret
        end
        buf += head
        tail -= head
        r0 = buf
        r1 := tail
        ret
    end

end
