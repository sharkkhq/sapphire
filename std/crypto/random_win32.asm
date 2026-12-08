// std/crypto/random_win32.asm — Layer 2: Dual-Arch Windows CSPRNG (bcrypt.dll!BCryptGenRandom)
// Targets: `win64_a64` and `win64_x64`.
// Dependencies: Layer 0 (std/abi/win32.asm). Zero hidden mutable globals.
// Emits 0 bytes on import. Caller emits regions explicitly:
//   .text  -> emit wrng.text
//   IAT    -> emit wrng.iat
//   IDT    -> emit wrng.idt
//   .rdata -> emit wrng.rdata

import "../abi/win32.asm" as w32

if_arch x86
    bits 64
end

// ---- Contracts ----
contract iat_BCryptGenRandom
    callback
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_max 0
    stack_net 0
end

// hydro: function fill_bytes(dst: *u8, len: usize): isize
contract fill_bytes
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 80
    stack_net 0
end

// hydro: function u64(): (u64, bool)
if_abi win64_x64
    contract u64
        inputs    none
        outputs   rax, rdx
        clobbers  abi.volatile, abi.lr, flags
        stack_max 160
        stack_net 0
    end
else
    contract u64
        inputs    none
        outputs   abi.ret0, abi.ret1
        clobbers  abi.volatile, abi.lr, flags
        stack_max 160
        stack_net 0
    end
end

// ============================================================================
// Implementation Region
// ============================================================================
region text, align=16

if_arch aarch64

// fill_bytes(x0=dst, x1=len) -> x0=0 on STATUS_SUCCESS, -1 on error
// Chunks len into <= 0x40000000-byte ULONG slices for BCryptGenRandom.
align 4
fill_bytes:
    frame save x29, x30, x19, x20, x21 align 16
        cbz x1, .rf_ok
        cbz x0, .rf_err
        mov x19, x0                     // cur ptr
        mov x20, x1                     // remaining bytes
    .rf_lp:
        cbz x20, .rf_ok
        movi x21, 0x40000000
        cmp x20, x21
        csel x21, x20, x21, lo          // chunk = min(rem, 1 GiB)
        mov x0, 0                       // hAlgorithm = NULL
        mov x1, x19                     // pbBuffer
        mov w2, w21                     // cbBuffer (ULONG)
        mov w3, w32.BCRYPT_USE_SYSTEM_PREFERRED_RNG
        call [iat_BCryptGenRandom] using x8
        cbnz w0, .rf_err                // NTSTATUS != STATUS_SUCCESS
        add x19, x19, x21
        sub x20, x20, x21
        b .rf_lp
    .rf_ok:
        mov x0, 0
        b .rf_ret
    .rf_err:
        mov x0, -1
    .rf_ret:
    end
    ret

// u64() -> (x0=val, x1=1) on success, (x0=0, x1=0) on failure
align 4
u64:
    frame save x29, x30, locals(buf: u64) align 16
        add x0, sp, frame.buf
        mov x1, 8
        bl fill_bytes
        cbnz x0, .ru_fail
        ldr x0, [sp, frame.buf]
        mov x1, 1
        b .ru_ret
    .ru_fail:
        mov x0, 0
        mov x1, 0
    .ru_ret:
    end
    ret

elseif_arch x86_64

// fill_bytes(rcx=dst, rdx=len) -> rax=0 on STATUS_SUCCESS, -1 on error
align 16
fill_bytes:
    frame save rbx, r12, r13, outargs 32 align 16
        test rdx, rdx
        jz .rf_ok
        test rcx, rcx
        jz .rf_err
        mov rbx, rcx                    // cur ptr
        mov r12, rdx                    // remaining bytes
    .rf_lp:
        test r12, r12
        jz .rf_ok
        mov r13d, 0x40000000
        cmp r12, r13
        cmovb r13, r12
        xor ecx, ecx                    // hAlgorithm = NULL
        mov rdx, rbx                    // pbBuffer
        mov r8d, r13d                   // cbBuffer (ULONG)
        mov r9d, w32.BCRYPT_USE_SYSTEM_PREFERRED_RNG
        call [iat_BCryptGenRandom] // advise:contract iat_BCryptGenRandom
        test eax, eax
        jnz .rf_err
        add rbx, r13
        sub r12, r13
        jmp .rf_lp
    .rf_ok:
        xor eax, eax
        jmp .rf_ret
    .rf_err:
        mov rax, -1
    .rf_ret:
    end
    ret

// u64() -> (rax=val, rdx=1) on success, (rax=0, rdx=0) on failure
align 16
u64:
    frame locals(buf: u64), outargs 32 align 16
        lea rcx, [rsp + frame.buf]
        mov edx, 8
        call fill_bytes
        test rax, rax
        jnz .ru_fail
        mov rax, [rsp + frame.buf]
        mov edx, 1
        jmp .ru_ret
    .ru_fail:
        xor eax, eax
        xor edx, edx
    .ru_ret:
    end
    ret

else
    assert 0
end

end

// ---- Composable PE32+ Import Regions for bcrypt.dll ----
region iat, align=8
iat_bcrypt_start:
iat_BCryptGenRandom: qword hn_BCryptGenRandom
                     qword 0
end

region idt, align=4
    dword ilt_bcrypt, 0, 0, dll_bcrypt, iat_bcrypt_start
end

region rdata, align=8
ilt_bcrypt:
    qword hn_BCryptGenRandom, 0
dll_bcrypt: cstr "bcrypt.dll"
align 2
hn_BCryptGenRandom: word 0
    cstr "BCryptGenRandom"
end
