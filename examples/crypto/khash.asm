// examples/crypto/khash.asm — Zero-Dependency W^X Cryptography CLI & Throughput Benchmark
// Pure self-hosted Kyogre x86-64 assembly showcasing std/crypto/{sha256,blake2b,blake3,argon2}.asm!
// ZERO OpenSSL, ZERO libsodium, ZERO libc! Strict W^X ELF64 (`elf.elf64_wx_header`).
//
// Usage:
//   ./khash "hello world"     # computes SHA-256, BLAKE2b-256, BLAKE3-256 & Argon2id
//   ./khash --bench           # runs 16 MiB throughput benchmarks (MB/s) + Argon2id (16 MiB, t=2)

bits 64
org 0x400000

import "../../std/abi/elf64.asm" as elf
import "../../std/abi/linux.asm" as sys
import "../../std/mem.asm" as mem
import "../../std/os/linux.asm" as linux
import "../../std/simd/cpu.asm" as cpu
import "../../std/crypto/sha256.asm" as sha
import "../../std/crypto/blake2b.asm" as b2b
import "../../std/crypto/blake3.asm" as blake3
import "../../std/crypto/argon2.asm" as a2

BENCH_BUF_B   = 1048576         // 1 MiB streaming buffer
BENCH_ITERS   = 16              // 16 MiB hashed per algorithm
ARGON_WORK_B  = 16777216        // 16 MiB Argon2id working memory (via mmap)

// Strict W^X ELF64 Header
ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=text_end - ehdr, rw_vaddr=text_end, rw_filesz=0, rw_memsz=mem_end - text_end)

// ============================================================================
// Contracts
// ============================================================================
contract now_ns
    inputs    none
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r11, flags
    stack_max 48
    stack_net 0
end

contract write_cstr
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 16
    stack_net 0
end

contract write_hex
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 160
    stack_net 0
end

contract write_u64
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract write_fixed1
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end

// ============================================================================
// Helpers
// ============================================================================
align 16
now_ns:
    frame locals(ts: sys.Timespec), align 16
        mov edi, sys.CLOCK_MONOTONIC
        lea rsi, [rsp + frame.ts]
        call linux.clock_gettime
        mov rax, [rsp + frame.ts + sys.Timespec.tv_sec]
        imul rax, rax, 1000000000
        add rax, [rsp + frame.ts + sys.Timespec.tv_nsec]
    end
    ret

align 16
write_cstr:
    frame align 16
        mov rsi, rdi
        xor edx, edx
    .ln:
        cmp byte [rsi + rdx], 0
        je .go
        add rdx, 1
        jmp .ln
    .go:
        mov edi, sys.STDOUT
        call linux.write_all
    end
    ret

// write_hex(rdi=bytes, rsi=len <= 64)
align 16
write_hex:
    frame locals(buf: u8[128]), align 16
        lea r8, [rel hex_digits]
        lea r9, [rsp + frame.buf]
        xor ecx, ecx
    .lp:
        cmp rcx, rsi
        jae .go
        movzx eax, byte [rdi + rcx]
        mov edx, eax
        shr edx, 4
        mov dl, [r8 + rdx]
        mov [r9 + rcx * 2], dl
        and eax, 15
        mov al, [r8 + rax]
        mov [r9 + rcx * 2 + 1], al
        add rcx, 1
        jmp .lp
    .go:
        mov edi, sys.STDOUT
        mov rsi, r9
        lea rdx, [rcx * 2]
        call linux.write_all
    end
    ret

align 16
write_u64:
    frame locals(buf: u8[32]), align 16
        lea r8, [rsp + frame.buf + 32]
        mov rax, rdi
        mov r9d, 10
        test rax, rax
        jnz .lp
        sub r8, 1
        mov byte [r8], '0'
        jmp .go
    .lp:
        xor edx, edx
        div r9
        add dl, '0'
        sub r8, 1
        mov [r8], dl
        test rax, rax
        jnz .lp
    .go:
        lea rdx, [rsp + frame.buf + 32]
        sub rdx, r8
        mov edi, sys.STDOUT
        mov rsi, r8
        call linux.write_all
    end
    ret

align 16
write_fixed1:
    frame save rbx, align 16
        mov rax, rdi
        xor edx, edx
        mov ecx, 10
        div rcx
        mov rbx, rdx
        mov rdi, rax
        call write_u64
        lea rdi, [rel s_dot]
        call write_cstr
        mov rdi, rbx
        call write_u64
    end
    ret

// ============================================================================
// Entry Point
// ============================================================================
_start:
    mov r12, [rsp]                  // argc
    cmp r12, 2
    jb .run_bench
    mov r13, [rsp + 16]             // argv[1]
    cmp dword [r13], 0x65622d2d     // "--be" (--bench)
    je .run_bench

    // Hash argv[1] with SHA-256, BLAKE2b-256, BLAKE3-256, and Argon2id!
    xor r14, r14
.slen:
    cmp byte [r13 + r14], 0
    je .got_len
    add r14, 1
    jmp .slen
.got_len:
    lea rdi, [rel s_sha]
    call write_cstr
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel g_digest]
    call sha.sha256_hash
    lea rdi, [rel g_digest]
    mov esi, 32
    call write_hex
    lea rdi, [rel s_nl]
    call write_cstr

    lea rdi, [rel s_b2b]
    call write_cstr
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel g_digest]
    mov ecx, 32
    call b2b.blake2b_hash
    lea rdi, [rel g_digest]
    mov esi, 32
    call write_hex
    lea rdi, [rel s_nl]
    call write_cstr

    lea rdi, [rel s_b3]
    call write_cstr
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel g_digest]
    mov ecx, 32
    call blake3.blake3_hash
    lea rdi, [rel g_digest]
    mov esi, 32
    call write_hex
    lea rdi, [rel s_nl]
    call write_cstr

    // Argon2id (m=64 KiB, t=2, p=1, salt="kyogre-salt-2026")
    xor edi, edi
    mov esi, 65536
    mov edx, sys.PROT_READ | sys.PROT_WRITE
    mov ecx, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
    mov r8d, -1
    xor r9d, r9d
    call linux.mmap
    mov r15, rax

    mov [rel g_a2p + a2.Argon2Params.pwd], r13
    mov [rel g_a2p + a2.Argon2Params.pwd_len], r14d
    lea rax, [rel s_salt]
    mov [rel g_a2p + a2.Argon2Params.salt], rax
    mov dword [rel g_a2p + a2.Argon2Params.salt_len], 16
    mov qword [rel g_a2p + a2.Argon2Params.secret], 0
    mov dword [rel g_a2p + a2.Argon2Params.secret_len], 0
    mov qword [rel g_a2p + a2.Argon2Params.ad], 0
    mov dword [rel g_a2p + a2.Argon2Params.ad_len], 0
    lea rax, [rel g_digest]
    mov [rel g_a2p + a2.Argon2Params.out], rax
    mov dword [rel g_a2p + a2.Argon2Params.out_len], 32
    mov dword [rel g_a2p + a2.Argon2Params.t_cost], 2
    mov dword [rel g_a2p + a2.Argon2Params.m_cost], 64
    mov dword [rel g_a2p + a2.Argon2Params.lanes], 1
    mov dword [rel g_a2p + a2.Argon2Params.type], a2.ARGON2_ID
    lea rdi, [rel g_a2p]
    mov rsi, r15
    mov edx, 65536
    call a2.argon2_hash

    lea rdi, [rel s_a2]
    call write_cstr
    lea rdi, [rel g_digest]
    mov esi, 32
    call write_hex
    lea rdi, [rel s_nl]
    call write_cstr

    mov rdi, r15
    mov esi, 65536
    call linux.munmap
    xor edi, edi
    jmp linux.exit

.run_bench:
    // Allocate 16 MiB working arena via mmap (used for 1 MiB hash input + 16 MiB Argon2id!)
    xor edi, edi
    mov esi, ARGON_WORK_B
    mov edx, sys.PROT_READ | sys.PROT_WRITE
    mov ecx, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
    mov r8d, -1
    xor r9d, r9d
    call linux.mmap
    mov r15, rax

    // Fill 1 MiB deterministic input
    xor ecx, ecx
.fill_in:
    mov [r15 + rcx], cl
    add ecx, 1
    cmp ecx, BENCH_BUF_B
    jb .fill_in

    lea rdi, [rel s_bhdr]
    call write_cstr

    // Probe CPU capabilities explicitly via std/simd/cpu.asm
    call cpu.has_sha_ni
    mov [rel g_has_shani], eax
    call cpu.has_avx2
    mov [rel g_has_avx2], eax

    // 1. SHA-256 (16 MiB, SHA-NI when available)
    call now_ns
    mov r12, rax
    lea rdi, [rel g_sha]
    call sha.sha256_init
    xor ebx, ebx
.b_sha:
    lea rdi, [rel g_sha]
    mov rsi, r15
    mov edx, BENCH_BUF_B
    cmp dword [rel g_has_shani], 0
    je .b_sha_sc
    call sha.sha256_update_shani        // advise:ignore cpu-feature-mismatch
    jmp .b_sha_nx
.b_sha_sc:
    call sha.sha256_update
.b_sha_nx:
    add ebx, 1
    cmp ebx, BENCH_ITERS
    jb .b_sha
    lea rdi, [rel g_sha]
    lea rsi, [rel g_digest]
    call sha.sha256_final
    call now_ns
    sub rax, r12
    mov r13, rax
    mov rax, 160000000000
    xor edx, edx
    div r13
    mov r14, rax
    lea rdi, [rel s_b_sha]
    call write_cstr
    mov rdi, r14
    call write_fixed1
    lea rdi, [rel s_mbs]
    call write_cstr
    lea rdi, [rel g_digest]
    mov esi, 8
    call write_hex
    lea rdi, [rel s_nl]
    call write_cstr

    // 2. BLAKE2b-512 (16 MiB, AVX2 when available)
    call now_ns
    mov r12, rax
    lea rdi, [rel g_b2b]
    mov esi, 64
    xor edx, edx
    xor ecx, ecx
    call b2b.blake2b_init
    xor ebx, ebx
.b_b2b:
    lea rdi, [rel g_b2b]
    mov rsi, r15
    mov edx, BENCH_BUF_B
    cmp dword [rel g_has_avx2], 0
    je .b_b2b_sc
    call b2b.blake2b_update_avx2        // advise:ignore cpu-feature-mismatch
    jmp .b_b2b_nx
.b_b2b_sc:
    call b2b.blake2b_update
.b_b2b_nx:
    add ebx, 1
    cmp ebx, BENCH_ITERS
    jb .b_b2b
    lea rdi, [rel g_b2b]
    lea rsi, [rel g_digest]
    cmp dword [rel g_has_avx2], 0
    je .b_b2b_fsc
    call b2b.blake2b_final_avx2         // advise:ignore cpu-feature-mismatch
    jmp .b_b2b_fd
.b_b2b_fsc:
    call b2b.blake2b_final
.b_b2b_fd:
    call now_ns
    sub rax, r12
    mov r13, rax
    mov rax, 160000000000
    xor edx, edx
    div r13
    mov r14, rax
    lea rdi, [rel s_b_b2b]
    call write_cstr
    mov rdi, r14
    call write_fixed1
    lea rdi, [rel s_mbs]
    call write_cstr
    lea rdi, [rel g_digest]
    mov esi, 8
    call write_hex
    lea rdi, [rel s_nl]
    call write_cstr

    // 3. BLAKE3-256 (16 MiB Merkle tree, AVX2 8-chunk when available)
    call now_ns
    mov r12, rax
    lea rdi, [rel g_b3]
    call blake3.blake3_init
    xor ebx, ebx
.b_b3:
    lea rdi, [rel g_b3]
    mov rsi, r15
    mov edx, BENCH_BUF_B
    cmp dword [rel g_has_avx2], 0
    je .b_b3_sc
    call blake3.blake3_update_avx2      // advise:ignore cpu-feature-mismatch
    jmp .b_b3_nx
.b_b3_sc:
    call blake3.blake3_update
.b_b3_nx:
    add ebx, 1
    cmp ebx, BENCH_ITERS
    jb .b_b3
    lea rdi, [rel g_b3]
    lea rsi, [rel g_digest]
    mov edx, 32
    call blake3.blake3_final
    call now_ns
    sub rax, r12
    mov r13, rax
    mov rax, 160000000000
    xor edx, edx
    div r13
    mov r14, rax
    lea rdi, [rel s_b_b3]
    call write_cstr
    mov rdi, r14
    call write_fixed1
    lea rdi, [rel s_mbs]
    call write_cstr
    lea rdi, [rel g_digest]
    mov esi, 8
    call write_hex
    lea rdi, [rel s_nl]
    call write_cstr

    // 4. Argon2id (m=16 MiB, t=2, p=4, AVX2 when available)
    lea rax, [rel s_pwd]
    mov [rel g_a2p + a2.Argon2Params.pwd], rax
    mov dword [rel g_a2p + a2.Argon2Params.pwd_len], 15
    lea rax, [rel s_salt]
    mov [rel g_a2p + a2.Argon2Params.salt], rax
    mov dword [rel g_a2p + a2.Argon2Params.salt_len], 16
    mov qword [rel g_a2p + a2.Argon2Params.secret], 0
    mov dword [rel g_a2p + a2.Argon2Params.secret_len], 0
    mov qword [rel g_a2p + a2.Argon2Params.ad], 0
    mov dword [rel g_a2p + a2.Argon2Params.ad_len], 0
    lea rax, [rel g_digest]
    mov [rel g_a2p + a2.Argon2Params.out], rax
    mov dword [rel g_a2p + a2.Argon2Params.out_len], 32
    mov dword [rel g_a2p + a2.Argon2Params.t_cost], 2
    mov dword [rel g_a2p + a2.Argon2Params.m_cost], 16384
    mov dword [rel g_a2p + a2.Argon2Params.lanes], 4
    mov dword [rel g_a2p + a2.Argon2Params.type], a2.ARGON2_ID
    call now_ns
    mov r12, rax
    lea rdi, [rel g_a2p]
    mov rsi, r15
    mov edx, ARGON_WORK_B
    cmp dword [rel g_has_avx2], 0
    je .b_a2_sc
    call a2.argon2_hash_avx2            // advise:ignore cpu-feature-mismatch
    jmp .b_a2_dn
.b_a2_sc:
    call a2.argon2_hash
.b_a2_dn:
    call now_ns
    sub rax, r12
    mov ecx, 100000                 // tenths of ms
    xor edx, edx
    div rcx
    mov r14, rax
    lea rdi, [rel s_b_a2]
    call write_cstr
    mov rdi, r14
    call write_fixed1
    lea rdi, [rel s_ms]
    call write_cstr
    lea rdi, [rel g_digest]
    mov esi, 8
    call write_hex
    lea rdi, [rel s_nl]
    call write_cstr

    mov rdi, r15
    mov esi, ARGON_WORK_B
    call linux.munmap
    xor edi, edi
    jmp linux.exit

hex_digits: byte "0123456789abcdef"
s_dot:      byte ".", 0
s_nl:       byte 10, 0
s_sha:      byte "SHA-256  : ", 0
s_b2b:      byte "BLAKE2b  : ", 0
s_b3:       byte "BLAKE3   : ", 0
s_a2:       byte "Argon2id : ", 0
s_salt:     byte "kyogre-salt-2026", 0
s_pwd:      byte "kyogre-password", 0
s_bhdr:     byte "KYOGRE_CRYPTO_BENCH (16 MiB stream / 16 MiB Argon2id, W^X):", 10, 0
s_b_sha:    byte "  SHA-256  (16 MiB): ", 0
s_b_b2b:    byte "  BLAKE2b  (16 MiB): ", 0
s_b_b3:     byte "  BLAKE3   (16 MiB): ", 0
s_b_a2:     byte "  Argon2id (16 MiB, t=2, p=4): ", 0
s_mbs:      byte " MiB/s  prefix=", 0
s_ms:       byte " ms  prefix=", 0

emit mem.text
emit linux.text
emit linux.ipc
emit cpu.text
emit sha.text
emit sha.text_shani
emit b2b.text
emit b2b.text_avx2
emit blake3.text
emit blake3.text_avx2
emit a2.text
emit a2.text_avx2

align 0x1000
text_end:

region bss, address=text_end
    g_has_shani: reserve u32, align=4
    g_has_avx2:  reserve u32, align=4
    g_digest: reserve u8[64], align=16
    g_sha:    reserve sha.Sha256Ctx, align=16
    g_b2b:    reserve b2b.Blake2bCtx, align=16
    g_b3:     reserve blake3.Blake3Ctx, align=16
    g_a2p:    reserve a2.Argon2Params, align=16
    mem_end:
end
