// tools/defogger/target/linux/xstate.asm — CPUID(0xD) XSAVE discovery + NT_X86_XSTATE fetch & dump
// Dependencies: tools/defogger/api/types.asm, tools/defogger/target/linux/abi/ptrace_x64.asm,
//               tools/defogger/platform/linux/sys.asm, tools/defogger/platform/linux/io.asm, std/mem.hydro
// Regions: text

import "defogger/api/types.asm" as kapi
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/platform/linux/sys.asm" as psys
import "defogger/platform/linux/io.asm" as io
import "std/mem.hydro" as mem

if_arch x86
    bits 64
end

if_arch x86_64
    contract discover_layout
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 40
        stack_net 0
    end
    contract fetch_xstate
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract print_xstate
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 224
        stack_net 0
    end
    contract detect_amd_bpext
        inputs    none
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 8
        stack_net 0
    end
end

region text
if_arch x86_64
    // discover_layout(layout=rdi) — probes CPUID(1), CPUID(0xD,0), XGETBV(0), and subleaves 2,5,6,7,9
    discover_layout:
        push rbx
        push r12
        mov r12, rdi
        mov esi, kapi.XstateLayout.SIZE
        call mem.zero

        // Check CPUID(1).ECX bit 27 (OSXSAVE)
        mov eax, 1
        xor ecx, ecx
        cpuid
        bt ecx, 27
        jnc .done

        // XGETBV(0) -> EDX:EAX = xcr0_enabled
        xor ecx, ecx
        xgetbv
        shl rdx, 32
        or rax, rdx
        mov qword [r12 + kapi.XstateLayout.xcr0_enabled], rax

        // CPUID(0xD, 0) -> EDX:EAX = xcr0_supported, EBX = std_size, ECX = max_size
        mov eax, 0xd
        xor ecx, ecx
        cpuid
        mov dword [r12 + kapi.XstateLayout.std_size], ebx
        mov dword [r12 + kapi.XstateLayout.max_size], ecx
        shl rdx, 32
        or rax, rdx
        mov qword [r12 + kapi.XstateLayout.xcr0_supported], rax
        mov r8, rax

        // Subleaf 2: YMM_Hi128
        bt r8d, 2
        jnc .chk5
        mov eax, 0xd
        mov ecx, 2
        cpuid
        mov dword [r12 + kapi.XstateLayout.ymm_off], ebx
        mov dword [r12 + kapi.XstateLayout.ymm_size], eax

    .chk5:
        // Subleaf 5: Opmask (K0-K7)
        mov r8, qword [r12 + kapi.XstateLayout.xcr0_supported]
        bt r8d, 5
        jnc .chk6
        mov eax, 0xd
        mov ecx, 5
        cpuid
        mov dword [r12 + kapi.XstateLayout.opmask_off], ebx
        mov dword [r12 + kapi.XstateLayout.opmask_size], eax

    .chk6:
        // Subleaf 6: ZMM_Hi256 (ZMM0-15 upper 256 bits)
        mov r8, qword [r12 + kapi.XstateLayout.xcr0_supported]
        bt r8d, 6
        jnc .chk7
        mov eax, 0xd
        mov ecx, 6
        cpuid
        mov dword [r12 + kapi.XstateLayout.zmm_hi256_off], ebx
        mov dword [r12 + kapi.XstateLayout.zmm_hi256_size], eax

    .chk7:
        // Subleaf 7: Hi16_ZMM (ZMM16-31 full 512 bits)
        mov r8, qword [r12 + kapi.XstateLayout.xcr0_supported]
        bt r8d, 7
        jnc .chk9
        mov eax, 0xd
        mov ecx, 7
        cpuid
        mov dword [r12 + kapi.XstateLayout.hi16_zmm_off], ebx
        mov dword [r12 + kapi.XstateLayout.hi16_zmm_size], eax

    .chk9:
        // Subleaf 9: PKRU
        mov r8, qword [r12 + kapi.XstateLayout.xcr0_supported]
        bt r8d, 9
        jnc .done
        mov eax, 0xd
        mov ecx, 9
        cpuid
        mov dword [r12 + kapi.XstateLayout.pkru_off], ebx
        mov dword [r12 + kapi.XstateLayout.pkru_size], eax

    .done:
        pop r12
        pop rbx
        ret

    // fetch_xstate(pid=rdi, buf=rsi, buf_size=rdx) -> rax=actual_len_or_neg_errno
    fetch_xstate:
        sub rsp, 16
        mov qword [rsp + 0], rsi
        mov qword [rsp + 8], rdx
        mov rsi, rdi            // pid
        mov edi, pt.PTRACE_GETREGSET
        mov edx, pt.NT_X86_XSTATE
        mov rcx, rsp            // &iov
        call psys.ptrace
        test rax, rax
        js .err
        mov rax, qword [rsp + 8]
    .err:
        add rsp, 16
        ret

    // print_xstate(layout=rdi, buf=rsi, len=rdx)
    // Prints XSTATE_BV, MXCSR, XMM0-15, YMM0-15 (using CPUID-0xD offset), K0-K7, and ZMM0-15/16-31 summary.
    // Respects XSTATE_BV: if a component bit is 0, architectural state is zero (never reads stale bytes).
    print_xstate:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 48
        mov r12, rdi            // layout
        mov r13, rsi            // buf
        mov r14, rdx            // len

        // Load XSTATE_BV (at +512) and XCOMP_BV (at +520)
        xor r15d, r15d
        cmp r14, 528
        jb .hdr_done
        mov r15, qword [r13 + pt.XSAVE_XSTATE_BV_OFF]
    .hdr_done:
        // Print header: "xstate_bv=0x... mxcsr=0x... size=...\n"
        lea rdi, [.s_xbv]
        call io.write_cstr
        mov rdi, r15
        call io.write_hex64
        lea rdi, [.s_mxcsr]
        call io.write_cstr
        mov edi, dword [r13 + pt.XSAVE_MXCSR_OFF]
        call io.write_hex32
        lea rdi, [.s_sz]
        call io.write_cstr
        mov rdi, r14
        call io.write_dec64
        call io.write_nl

        // Print XMM0..XMM15 (128-bit = hi64 lo64)
        // If XSTATE_BV bit 1 == 0, architectural value is 0!
        xor ebx, ebx
    .xmm_lp:
        cmp ebx, 16
        jae .ymm_sec
        lea rdi, [.s_xmm]
        call io.write_cstr
        mov edi, ebx
        call io.write_dec64
        lea rdi, [.s_eq]
        call io.write_cstr
        bt r15d, 1
        jnc .xmm_zero
        mov eax, ebx
        shl eax, 4
        add eax, pt.XSAVE_XMM_OFF
        mov rdi, qword [r13 + rax + 8]
        mov qword [rsp + 0], rdi
        mov rdi, qword [r13 + rax + 0]
        mov qword [rsp + 8], rdi
        jmp .xmm_pr
    .xmm_zero:
        mov qword [rsp + 0], 0
        mov qword [rsp + 8], 0
    .xmm_pr:
        mov rdi, qword [rsp + 0]
        call io.write_hex64
        lea rdi, [.s_sp]
        call io.write_cstr
        mov rdi, qword [rsp + 8]
        call io.write_hex64
        call io.write_nl
        inc ebx
        jmp .xmm_lp

    .ymm_sec:
        // Print YMM0..YMM15 if ymm_off != 0 and len >= ymm_off + 256
        mov eax, dword [r12 + kapi.XstateLayout.ymm_off]
        test eax, eax
        jz .k_sec
        mov ecx, eax
        add ecx, 256
        cmp r14, rcx
        jb .k_sec
        xor ebx, ebx
    .ymm_lp:
        cmp ebx, 16
        jae .k_sec
        lea rdi, [.s_ymm]
        call io.write_cstr
        mov edi, ebx
        call io.write_dec64
        lea rdi, [.s_eq]
        call io.write_cstr
        // Upper 128 bits from component 2 (only if XSTATE_BV bit 2 set)
        bt r15d, 2
        jnc .ymm_hi_zero
        mov eax, dword [r12 + kapi.XstateLayout.ymm_off]
        mov ecx, ebx
        shl ecx, 4
        add eax, ecx
        mov rdi, qword [r13 + rax + 8]
        mov qword [rsp + 0], rdi
        mov rdi, qword [r13 + rax + 0]
        mov qword [rsp + 8], rdi
        jmp .ymm_lo
    .ymm_hi_zero:
        mov qword [rsp + 0], 0
        mov qword [rsp + 8], 0
    .ymm_lo:
        // Lower 128 bits from XMM (only if XSTATE_BV bit 1 set)
        bt r15d, 1
        jnc .ymm_lo_zero
        mov eax, ebx
        shl eax, 4
        add eax, pt.XSAVE_XMM_OFF
        mov rdi, qword [r13 + rax + 8]
        mov qword [rsp + 16], rdi
        mov rdi, qword [r13 + rax + 0]
        mov qword [rsp + 24], rdi
        jmp .ymm_pr
    .ymm_lo_zero:
        mov qword [rsp + 16], 0
        mov qword [rsp + 24], 0
    .ymm_pr:
        mov rdi, qword [rsp + 0]
        call io.write_hex64
        lea rdi, [.s_sp]
        call io.write_cstr
        mov rdi, qword [rsp + 8]
        call io.write_hex64
        lea rdi, [.s_sp]
        call io.write_cstr
        mov rdi, qword [rsp + 16]
        call io.write_hex64
        lea rdi, [.s_sp]
        call io.write_cstr
        mov rdi, qword [rsp + 24]
        call io.write_hex64
        call io.write_nl
        inc ebx
        jmp .ymm_lp

    .k_sec:
        // Print K0..K7 if opmask_off != 0 and len >= opmask_off + 64
        mov eax, dword [r12 + kapi.XstateLayout.opmask_off]
        test eax, eax
        jz .zmm_sec
        mov ecx, eax
        add ecx, 64
        cmp r14, rcx
        jb .zmm_sec
        xor ebx, ebx
    .k_lp:
        cmp ebx, 8
        jae .zmm_sec
        lea rdi, [.s_k]
        call io.write_cstr
        mov edi, ebx
        call io.write_dec64
        lea rdi, [.s_eq]
        call io.write_cstr
        bt r15d, 5
        jnc .k_zero
        mov eax, dword [r12 + kapi.XstateLayout.opmask_off]
        add rax, r13
        mov rdi, qword [rax + rbx * 8]
        jmp .k_pr
    .k_zero:
        xor edi, edi
    .k_pr:
        call io.write_hex64
        call io.write_nl
        inc ebx
        jmp .k_lp

    .zmm_sec:
        // Print ZMM0..ZMM15 upper-256 presence/values if zmm_hi256_off != 0 and XSTATE_BV bit 6 set
        mov eax, dword [r12 + kapi.XstateLayout.zmm_hi256_off]
        test eax, eax
        jz .done
        lea rdi, [.s_zmm_info]
        call io.write_cstr
        bt r15d, 6
        jc .zmm_act
        lea rdi, [.s_init]
        call io.write_cstr
        jmp .done
    .zmm_act:
        lea rdi, [.s_active]
        call io.write_cstr
        // Print ZMM0 hi256 qwords as proof of component 6 offset
        mov eax, dword [r12 + kapi.XstateLayout.zmm_hi256_off]
        mov rdi, qword [r13 + rax + 24]
        call io.write_hex64
        lea rdi, [.s_sp]
        call io.write_cstr
        mov eax, dword [r12 + kapi.XstateLayout.zmm_hi256_off]
        mov rdi, qword [r13 + rax + 16]
        call io.write_hex64
        call io.write_nl

    .done:
        add rsp, 48
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    .s_xbv:      byte "xstate_bv=", 0
    .s_mxcsr:    byte " mxcsr=0x", 0
    .s_sz:       byte " size=", 0
    .s_xmm:      byte "xmm", 0
    .s_ymm:      byte "ymm", 0
    .s_k:        byte "k", 0
    .s_eq:       byte " = ", 0
    .s_sp:       byte " ", 0
    .s_zmm_info: byte "zmm_hi256: ", 0
    .s_init:     byte "initial (all zero)\n", 0
    .s_active:   byte "active zmm0_hi=", 0

    // detect_amd_bpext() -> rax=1 if AuthenticAMD CPUID 0x80000001:ECX[26] (bpext) is set, else 0
    detect_amd_bpext:
        push rbx
        mov eax, 0x80000000
        xor ecx, ecx
        cpuid
        cmp eax, 0x80000001
        jb .no_bpext
        // Check vendor "AuthenticAMD" (EBX='Auth', EDX='enti', ECX='cAMD')
        cmp ebx, 0x68747541
        jne .no_bpext
        mov eax, 0x80000001
        xor ecx, ecx
        cpuid
        bt ecx, 26
        jnc .no_bpext
        mov eax, 1
        pop rbx
        ret
    .no_bpext:
        xor eax, eax
        pop rbx
        ret
end
end
