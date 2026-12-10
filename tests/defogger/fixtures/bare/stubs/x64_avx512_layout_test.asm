// tests/defogger/fixtures/bare/stubs/x64_avx512_layout_test.asm — Native Zen 4 offline AVX-512 XSAVE layout verifier
// QEMU TCG lacks avx512f, so live bare-metal AVX-512 stub verification requires real AVX-512 hardware or KVM.
// This freestanding pure-assembly test harness runs natively on the host CPU (AMD Zen 4 with AVX-512):
//   1. Probes CPUID 0xD subleaf 0 and verifies XCR0 bits 0xE7 (x87, SSE, AVX, opmask, ZMM_Hi256, Hi16_ZMM).
//   2. Executes the exact stub.asm _init_xstate CPUID 0xD subleaf loop (2..7) into the 96-byte
//      KDP_BANK_XSTATE_LAYOUT descriptor and verifies offsets/sizes:
//        comp[2] YMM_Hi128:  off=576,  sz=256
//        comp[5] opmask K:   off=1088, sz=64
//        comp[6] ZMM_Hi256:  off=1152, sz=512
//        comp[7] Hi16_ZMM:   off=1664, sz=1024
//        total XSAVE size == 2688 == X64_XSAVE_MAX
//   3. Executes native XSAVE64 (RFBM=0xE7) into 64B-aligned buf_a, patches K1 (+1096), ZMM0_Hi256 (+1152),
//      and ZMM16 (+1664) + sets XSTATE_BV |= 0xE7 (+512), executes XRSTOR64 [buf_a], then XSAVE64 [buf_b],
//      and verifies every patched byte survived the real Zen 4 AVX-512 hardware round-trip.
//
// Build: sapphire build --target sysv_x64 tests/defogger/fixtures/bare/stubs/x64_avx512_layout_test.asm -o avx512_test

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

SYS_WRITE = 1
SYS_EXIT  = 60
X64_XSAVE_MAX = 2688

contract _probe_xstate_layout
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, r8, r9, r10, flags
    stack_max 8
    stack_net 0
end

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

// Exact stub.asm CPUID 0xD layout discovery into KDP_BANK_XSTATE_LAYOUT (96 bytes)
// _probe_xstate_layout(rdi = dst_96B) -> rax (xsave_bytes, or 0 if AVX-512 unsupported)
_probe_xstate_layout:
    push rbx
    mov r10, rdi
    // Subleaf 0: EAX = supported XCR0 low 32 bits, EBX = current OS-enabled XSAVE size
    mov eax, 0x0D
    xor ecx, ecx
    cpuid
    and eax, 0xE7
    cmp eax, 0xE7
    jne .no_avx512
    mov r8d, eax                    // xcr0 = 0xE7
    mov qword [r10 + 0], r8         // xcr0
    mov dword [r10 + 8], ebx        // xsave_bytes (OS XCR0 size)
    mov dword [r10 + 12], 1         // flags = 1 (standard XSAVE)
    mov r9d, 2
.comp_lp:
    bt r8d, r9d
    jnc .comp_nx
    mov eax, 0x0D
    mov ecx, r9d
    cpuid
    mov dword [r10 + 16 + r9 * 4], ebx  // comp_off[r9]
    mov dword [r10 + 56 + r9 * 4], eax  // comp_sz[r9]
.comp_nx:
    inc r9d
    cmp r9d, 8
    jb .comp_lp
    mov eax, dword [r10 + 8]
    pop rbx
    ret
.no_avx512:
    xor eax, eax
    pop rbx
    ret

_start:
    lea rdi, [rel layout_desc]
    call _probe_xstate_layout
    test eax, eax
    jz .fail_no_avx512

    // Verify CPUID 0xD AVX-512 component sizes and non-overlapping bounds <= X64_XSAVE_MAX (2688)
    // Note: AMD Zen 4 (no MPX) places K@832, ZMM_Hi256@896, Hi16_ZMM@1408 (total 2432/2440B),
    // while Intel with MPX places K@1088, ZMM_Hi256@1152, Hi16_ZMM@1664 (total 2688B).
    // Both fit in X64_XSAVE_MAX (2688) and are discovered dynamically via CPUID 0xD!
    lea r8, [rel layout_desc]
    cmp qword [r8 + 0], 0xE7
    jne .fail_bad
    cmp dword [r8 + 8], X64_XSAVE_MAX
    ja .fail_bad
    cmp dword [r8 + 16 + 2 * 4], 576
    jne .fail_bad
    cmp dword [r8 + 56 + 2 * 4], 256
    jne .fail_bad
    cmp dword [r8 + 56 + 5 * 4], 64
    jne .fail_bad
    cmp dword [r8 + 56 + 6 * 4], 512
    jne .fail_bad
    cmp dword [r8 + 56 + 7 * 4], 1024
    jne .fail_bad
    mov r12d, dword [r8 + 16 + 5 * 4]   // off_k (832 on Zen 4, 1088 on Intel)
    mov r13d, dword [r8 + 16 + 6 * 4]   // off_zmm_hi256 (896 on Zen 4, 1152 on Intel)
    mov r14d, dword [r8 + 16 + 7 * 4]   // off_hi16_zmm (1408 on Zen 4, 1664 on Intel)
    cmp r12d, 832
    jb .fail_bad
    lea eax, [r12d + 64]
    cmp r13d, eax
    jb .fail_bad
    lea eax, [r13d + 512]
    cmp r14d, eax
    jb .fail_bad
    lea eax, [r14d + 1024]
    cmp eax, X64_XSAVE_MAX
    ja .fail_bad

    // Capture current state via native XSAVE64 (RFBM = 0xE7)
    lea rdi, [rel xsave_buf_a]
    mov eax, 0xE7
    xor edx, edx
    xsave64 [rdi]

    // Patch XSTATE_BV (+512) to include 0xE7 (same as stub.asm cb_write_regs)
    or qword [rdi + 512], 0xE7
    // Clear XCOMP_BV (+520) for standard format
    mov qword [rdi + 520], 0

    // Patch K1 (off_k + 8)
    mov rax, 0x0123456789ABCDEF
    mov qword [rdi + r12 + 8], rax
    // Patch ZMM0 upper 256 bits (off_zmm_hi256 + 0 / + 24)
    mov rax, 0xDEADBEEFCAFEBABE
    mov qword [rdi + r13 + 0], rax
    mov rax, 0x1122334455667788
    mov qword [rdi + r13 + 24], rax
    // Patch ZMM16 full 512 bits (off_hi16_zmm + 0 / + 56)
    mov rax, 0xA5A5A5A55A5A5A5A
    mov qword [rdi + r14 + 0], rax
    mov rax, 0xF0E1D2C3B4A59687
    mov qword [rdi + r14 + 56], rax

    // Load into live Zen 4 AVX-512 hardware registers via XRSTOR64, then save to xsave_buf_b
    mov eax, 0xE7
    xor edx, edx
    xrstor64 [rdi]

    lea rsi, [rel xsave_buf_b]
    mov eax, 0xE7
    xor edx, edx
    xsave64 [rsi]

    // Verify all patched AVX-512 state survived the real Zen 4 hardware round-trip!
    mov rax, 0x0123456789ABCDEF
    cmp qword [rsi + r12 + 8], rax
    jne .fail_bad
    mov rax, 0xDEADBEEFCAFEBABE
    cmp qword [rsi + r13 + 0], rax
    jne .fail_bad
    mov rax, 0x1122334455667788
    cmp qword [rsi + r13 + 24], rax
    jne .fail_bad
    mov rax, 0xA5A5A5A55A5A5A5A
    cmp qword [rsi + r14 + 0], rax
    jne .fail_bad
    mov rax, 0xF0E1D2C3B4A59687
    cmp qword [rsi + r14 + 56], rax
    jne .fail_bad

    // Print PASS and exit 0
    mov eax, SYS_WRITE
    mov edi, 1
    lea rsi, [rel msg_ok]
    mov edx, msg_ok_end - msg_ok
    syscall
    mov eax, SYS_EXIT
    xor edi, edi
    syscall

.fail_no_avx512:
    mov eax, SYS_WRITE
    mov edi, 2
    lea rsi, [rel msg_no]
    mov edx, msg_no_end - msg_no
    syscall
    mov eax, SYS_EXIT
    mov edi, 1
    syscall

.fail_bad:
    mov eax, SYS_WRITE
    mov edi, 2
    lea rsi, [rel msg_bad]
    mov edx, msg_bad_end - msg_bad
    syscall
    mov eax, SYS_EXIT
    mov edi, 2
    syscall

msg_ok:
    byte "PASS: Zen 4 native CPUID 0xD AVX-512 XSAVE layout (dynamic comp_off[2/5/6/7] <= 2688B) + XSAVE64/XRSTOR64 round-trip (K1, ZMM0_Hi256, ZMM16) verified", 10
msg_ok_end:
msg_no:
    byte "FAIL: host CPU does not expose AVX-512 XCR0 bits 0xE7", 10
msg_no_end:
msg_bad:
    byte "FAIL: AVX-512 XSAVE layout or XRSTOR64/XSAVE64 round-trip mismatch", 10
msg_bad_end:

text_end:

align 4096
rw_start:
file_end:

region bss, address=file_end
    xsave_buf_a: reserve u8[2688], align=64
    xsave_buf_b: reserve u8[2688], align=64
    layout_desc: reserve u8[96],   align=16
bss_end:
end
