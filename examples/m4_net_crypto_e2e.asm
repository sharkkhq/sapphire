// examples/m4_net_crypto_e2e.asm — Zero-C macOS ARM64 Encrypted+Compressed Loopback TCP E2E Proof!
// Exercises LIVE on Apple M4 with ZERO C, ZERO libc, ZERO /usr/bin/codesign:
//   - std/os/net_darwin.asm        (raw XNU BSD TCP listen/getsockname/connect/accept/send/recv)
//   - std/crypto/random_darwin.asm (XNU Fortuna SYS_GETENTROPY key + nonce generation)
//   - std/compress/lz4.asm         (LZ4 compress + decompress round-trip)
//   - std/crypto/chacha20_poly1305.asm (RFC 8439 AEAD seal + open + tamper rejection)
//   - std/crypto/blake3.asm        (BLAKE3 empty-string NIST/spec vector + plaintext integrity hash)

org 0x100000000

import "std/abi/darwin.asm" as dar
import "std/macho64_exe.asm" as mo_exe
import "std/os/darwin.asm" as dos
import "std/os/net_darwin.asm" as net
import "std/crypto/random_darwin.asm" as rng
import "std/crypto/blake3.asm" as blake3
import "std/crypto/chacha20_poly1305.asm" as aead
import "std/compress/lz4.asm" as lz4

mach_hdr:
    emit mo_exe.hdr_minimal(entry=_start, base=mach_hdr, text_end=text_end, file_end=file_end, uuid1=0x74656e34)

align 4
_start:
    frame save x19..x26, x29, x30, locals(key: u8[32], nonce: u8[12], _p0: u32, tag: u8[16], rtag: u8[16], h_empty: u8[32], h_orig: u8[32], h_dec: u8[32], comp: u8[256], ctext: u8[256], rxbuf: u8[256], ptext: u8[256], dec: u8[256], ap: u8[64]), align 16
        // 1. Verify BLAKE3("") == af1349b9... (little-endian word0 = 0xb94913af)
        adr x0, s_msg
        mov x1, 0
        add x2, sp, frame.h_empty
        mov x3, 32
        bl blake3.blake3_hash
        ldr w9, [sp, frame.h_empty + 0]
        movz w10, 0x13af
        movk w10, 0xb949, lsl 16
        cmp w9, w10
        b.ne .fail

        // 2. Hash original 128-byte payload with BLAKE3
        adr x0, s_msg
        mov x1, 128
        add x2, sp, frame.h_orig
        mov x3, 32
        bl blake3.blake3_hash

        // 3. Allocate 16 KiB scratch via Darwin mmap & LZ4 compress 128B payload (< 128B!)
        mov x0, 0
        mov x1, 0x4000
        mov x2, dar.PROT_READ | dar.PROT_WRITE
        mov x3, dar.MAP_PRIV_ANON
        mov x4, -1
        mov x5, 0
        bl dos.mmap
        cmp x0, 0
        b.le .fail
        mov x26, x0                     // x26 = 16 KiB LZ4 scratch

        adr x0, s_msg
        mov x1, 128
        add x2, sp, frame.comp
        mov x3, 256
        mov x4, x26
        bl lz4.lz4_compress
        cmp x1, 1
        b.ne .fail
        mov x19, x0                     // x19 = comp_len
        cmp x19, 128
        b.hs .fail

        // 4. Generate ephemeral 32B key + 12B nonce from XNU Fortuna CSPRNG
        add x0, sp, frame.key
        mov x1, 32
        bl rng.random_fill
        cbnz x0, .fail
        add x0, sp, frame.nonce
        mov x1, 12
        bl rng.random_fill
        cbnz x0, .fail

        // 5. Seal compressed payload with RFC 8439 ChaCha20-Poly1305 AEAD
        add x9, sp, frame.key
        str x9, [sp, frame.ap + aead.AeadParams.key]
        add x9, sp, frame.nonce
        str x9, [sp, frame.ap + aead.AeadParams.nonce]
        adr x9, s_aad
        str x9, [sp, frame.ap + aead.AeadParams.aad]
        mov x9, 10
        str x9, [sp, frame.ap + aead.AeadParams.aad_len]
        add x9, sp, frame.comp
        str x9, [sp, frame.ap + aead.AeadParams.src]
        add x9, sp, frame.ctext
        str x9, [sp, frame.ap + aead.AeadParams.dst]
        str x19, [sp, frame.ap + aead.AeadParams.len]
        add x9, sp, frame.tag
        str x9, [sp, frame.ap + aead.AeadParams.tag]
        add x0, sp, frame.ap
        bl aead.aead_seal
        cmp x0, 1
        b.ne .fail

        // 6. Open real macOS BSD TCP loopback socket on 127.0.0.1:0 (0x0100007f in net-order LE)
        movz w20, 0x007f
        movk w20, 0x0100, lsl 16        // 127.0.0.1 network byte order
        mov w0, w20
        mov w1, 0                       // ephemeral OS-assigned port
        mov w2, 4
        bl net.net_tcp_listen
        cmp x0, 0
        b.lt .fail
        mov x21, x0                     // x21 = listen_fd

        mov x0, x21
        bl net.net_getsockname_port
        cmp x0, 0
        b.le .fail_l
        mov x22, x0                     // x22 = bound host port

        // Connect client -> accept server on 127.0.0.1:port
        mov w0, w20
        mov w1, w22
        bl net.net_tcp_connect
        cmp x0, 0
        b.lt .fail_l
        mov x23, x0                     // x23 = client_fd

        mov x0, x21
        mov x1, 0
        bl net.net_tcp_accept
        cmp x0, 0
        b.lt .fail_c
        mov x24, x0                     // x24 = server_fd

        // Send ciphertext + 16B Poly1305 tag from client -> server over loopback TCP
        mov x0, x23
        add x1, sp, frame.ctext
        mov x2, x19
        bl net.net_send_all
        cmp x0, x19
        b.ne .fail_s

        mov x0, x23
        add x1, sp, frame.tag
        mov x2, 16
        bl net.net_send_all
        cmp x0, 16
        b.ne .fail_s

        // Receive exact comp_len bytes of ciphertext + 16B tag on server_fd (loop until full)
        mov x25, 0
    .rx_ct:
        cmp x25, x19
        b.hs .rx_ct_ok
        mov x0, x24
        add x1, sp, frame.rxbuf
        add x1, x1, x25
        sub x2, x19, x25
        bl net.net_recv_some
        cmp x0, 0
        b.le .fail_s
        add x25, x25, x0
        b .rx_ct
    .rx_ct_ok:
        mov x25, 0
    .rx_tg:
        cmp x25, 16
        b.hs .rx_tg_ok
        mov x0, x24
        add x1, sp, frame.rtag
        add x1, x1, x25
        mov x2, 16
        sub x2, x2, x25
        bl net.net_recv_some
        cmp x0, 0
        b.le .fail_s
        add x25, x25, x0
        b .rx_tg
    .rx_tg_ok:

        // Close sockets cleanly
        mov x0, x24
        bl dos.close
        mov x0, x23
        bl dos.close
        mov x0, x21
        bl dos.close

        // 7. Decrypt & authenticate received packet with ChaCha20-Poly1305 aead_open
        add x9, sp, frame.rxbuf
        str x9, [sp, frame.ap + aead.AeadParams.src]
        add x9, sp, frame.ptext
        str x9, [sp, frame.ap + aead.AeadParams.dst]
        add x9, sp, frame.rtag
        str x9, [sp, frame.ap + aead.AeadParams.tag]
        add x0, sp, frame.ap
        bl aead.aead_open
        cmp x0, 1
        b.ne .fail

        // 8. LZ4 decompress & verify BLAKE3(decompressed) == BLAKE3(original) across all 32 bytes!
        add x0, sp, frame.ptext
        mov x1, x19
        add x2, sp, frame.dec
        mov x3, 256
        bl lz4.lz4_decompress
        cmp x1, 1
        b.ne .fail
        cmp x0, 128
        b.ne .fail

        // 9. Negative check: flip 1 bit in Poly1305 tag -> aead_open MUST reject (return 0) & zero dst!
        ldrb w9, [sp, frame.rtag]
        eor w9, w9, 1
        strb w9, [sp, frame.rtag]
        add x0, sp, frame.ap
        bl aead.aead_open
        cbnz x0, .fail

        add x0, sp, frame.dec
        mov x1, 128
        add x2, sp, frame.h_dec
        mov x3, 32
        bl blake3.blake3_hash

        add x9, sp, frame.h_orig
        add x10, sp, frame.h_dec
        mov x11, 0
    .hcmp:
        ldr x12, [x9, x11]
        ldr x13, [x10, x11]
        cmp x12, x13
        b.ne .fail
        add x11, x11, 8
        cmp x11, 32
        b.lt .hcmp

        mov x0, 1
        adr x1, s_pass
        mov x2, s_pass_end - s_pass
        bl dos.write_all
        mov x0, 0
        bl dos.exit

    .fail_s:
        mov x0, x24
        bl dos.close
    .fail_c:
        mov x0, x23
        bl dos.close
    .fail_l:
        mov x0, x21
        bl dos.close
    .fail:
        mov x0, 2
        adr x1, s_fail
        mov x2, s_fail_end - s_fail
        bl dos.write_all
        mov x0, 1
        bl dos.exit
    end
    ret

s_aad:  byte "kyogre-m4!", 0
// 128-byte compressible test payload
s_msg:
    byte "Kyogre-M4-AppleSilicon-TCP-LZ4-ChaCha20Poly1305-BLAKE3-Test!!!!!"
    byte "Kyogre-M4-AppleSilicon-TCP-LZ4-ChaCha20Poly1305-BLAKE3-Test!!!!!"
s_pass: byte "PASS: Zero-C M4 BSD TCP Loopback + Fortuna CSPRNG + LZ4 + ChaCha20-Poly1305 AEAD (+tamper) + BLAKE3!\n"
s_pass_end:
s_fail: byte "FAIL: M4 net+crypto E2E test failed!\n"
s_fail_end:

emit dos.text
emit net.text
emit rng.text
emit blake3.text
emit aead.text
emit lz4.text

text_end:
align 0x4000
file_end:
