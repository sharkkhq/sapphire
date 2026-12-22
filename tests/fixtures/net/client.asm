import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux
import "std/mem.asm" as mem
import "std/parse/asn1.asm" as asn1
import "std/parse/pem.asm" as pem
import "std/enc/codec.asm" as codec
import "std/hash/crc32.asm" as crc32
import "std/hash/xxhash.asm" as xxhash
import "std/compress/deflate.asm" as deflate
import "std/compress/gzip.asm" as gzip
import "std/compress/brotli.asm" as brotli
import "std/compress/zstd.asm" as zstd
import "std/crypto/sha256.asm" as sha
import "std/crypto/sha512.asm" as sha512
import "std/crypto/fe25519.asm" as fe
import "std/crypto/aes_gcm.asm" as aes
import "std/crypto/chacha20_poly1305.asm" as cc
import "std/crypto/x25519.asm" as x25519
import "std/crypto/p256.asm" as p256
import "std/crypto/p384.asm" as p384
import "std/crypto/ed25519.asm" as ed25519
import "std/crypto/rsa_verify.asm" as rsa
import "std/crypto/x509.asm" as x509
import "std/crypto/csprng.asm" as csprng
import "std/crypto/random.asm" as rng
import "std/crypto/pki.asm" as pki
import "std/net/url.asm" as url
import "std/net/udp.asm" as udp
import "std/net/tls13_record.asm" as rec
import "std/net/tls13.asm" as tls13
import "std/net/tls12.asm" as tls12
import "std/net/ca_bundle.asm" as ca
import "std/net/tls.asm" as tls
import "std/net/http.asm" as http
import "std/net/http_chunked.asm" as chunked
import "std/net/hpack.asm" as hpack
import "std/net/http2.asm" as http2
import "std/net/quic.asm" as quic
import "std/net/qpack.asm" as qpack
import "std/net/http3.asm" as http3
import "std/net/http_util.asm" as hu
import "std/net/client.asm" as client
import "std/os/fs.asm" as osfs
import "std/os/poll.asm" as poll
import "std/os/net.asm" as net
import "std/os/time.asm" as otime
import "std/os/sync.asm" as sync
import "std/os/thread.asm" as thr
import "client_e2e.asm" as e2e

org 0x400000
ehdr:
	emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

align 16
emit crc32.rodata
emit xxhash.rodata
emit deflate.rodata
emit brotli.rodata
emit sha512.rodata
emit aes.rodata
emit p256.rodata
emit p384.rodata
emit ed25519.rodata
emit rsa.rodata
emit x509.rodata
emit rec.rodata
emit tls13.rodata
emit tls12.rodata
emit ca.rodata
emit pki.rodata
emit codec.rodata
emit hpack.rodata
emit http2.rodata
emit qpack.rodata
emit http3.rodata
emit hu.rodata
emit client.rodata
emit e2e.rodata

align 16
emit mem.text
emit asn1.text
emit pem.text
emit codec.text
emit crc32.text
emit xxhash.text
emit deflate.text
emit gzip.text
emit brotli.text
emit zstd.text
emit sha.text
emit sha512.text
emit fe.text
emit aes.text
emit cc.text
emit x25519.text
emit p256.text
emit p384.text
emit ed25519.text
emit rsa.text
emit x509.text
emit csprng.text
emit rng.text
emit pki.text
emit url.text
emit udp.text
emit rec.text
emit tls13.text
emit tls12.text
emit ca.text
emit tls.text
emit http.text
emit chunked.text
emit hpack.text
emit http2.text
emit quic.text
emit qpack.text
emit http3.text
emit hu.text
emit client.text
emit osfs.text
emit poll.text
emit net.text
emit otime.text
emit sync.text
emit thr.text
emit linux.text
emit e2e.text

align 16
_start:
	do
		let a0 @ abi.arg0, rv @ abi.ret0
		addr.near @a0, g_state
		invoke e2e.run_e2e
		a0 = rv
		invoke linux.exit
	end

text_end:
align 4096
rw_start:
file_end:
align 16
g_state:
mem_end = g_state + e2e.E2EState.SIZE
