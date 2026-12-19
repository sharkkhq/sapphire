// tools/defogger/stub/x86_64/stub.asm — x86-64 bare-metal KDP v1 debug stub (Wave 3 complete)
// Features:
//   - 64-bit IDT: #DB(1), NMI(2), #BP(3), #UD(6), #DF(8), #GP(13), #PF(14),
//                 PIC IRQ4(0x24) COM1 RX break-in, LAPIC Stop IPI(0xF0), Spurious(0xFF)
//   - SMP up to 4 cores: LAPIC INIT-SIPI-SIPI AP bring-up (16->32->64 trampoline at 0x6000),
//     per-core contexts & 16 KiB stacks, Fixed-IPI stop-all rendezvous with ack/timeout masks,
//     per-core register reads/writes, resume-all & step-one semantics
//   - Full XSAVE (XCR0 via CPUID 0xD incl. AVX/AVX-512 when guest CPU supports it)
//     with FXSAVE64 fallback, plus KDP_BANK_XSTATE_LAYOUT (bank 3)
//   - Interrupt-driven COM1 UART RX break-in (PIC remapped 0x20..0x2F, IRQ4 -> vector 0x24)
//   - In-stub KSP1 conditional breakpoints (verified on receipt, budgeted, zero host round-trip when false)
//   - 32-bit compatibility mode support (CS=0x08, SS=0x10) & mode-aware register reporting (24 x u64 incl. DS/ES)
//   - Fault-safe memory read/write via #PF/#GP recovery fixup & reentrancy guard
//
// Dependencies: tools/defogger/target/kdp/proto.asm, tools/defogger/stub/common/kdp_state.asm,
//               tools/defogger/stub/common/kdp_server.asm, tools/defogger/stub/common/ksp1.asm,
//               tools/defogger/stub/board/uart16550.asm
// Regions: rodata, text

import "defogger/target/kdp/proto.asm" as proto
import "defogger/stub/common/kdp_state.asm" as st
import "defogger/stub/common/kdp_server.asm" as srv
import "defogger/stub/common/ksp1.asm" as ksp1
import "defogger/stub/board/uart16550.asm" as com1

if_arch x86
    bits 64
end

// Fixed RAM addresses (within 32 MiB identity-mapped region + LAPIC at 0xFEE00000)
X64_AP_TRAMP     = 0x06000          // 16->32->64 AP trampoline (SIPI vector 0x06)
X64_IDT_BASE     = 0x28000          // 256 * 16 = 4096 bytes
X64_RAM_BASE     = 0x30000          // X64StubRam (24 KiB: 0x30000..0x35FFF)
X64_CORES_BASE   = 0x40000          // 4 * 4096 = 16 KiB per-core contexts (0x40000..0x43FFF)
X64_STUB_STACK   = 0x60000          // Per-core stub stacks: 0x60000 - core_id * 0x4000
X64_AP_PSTACK    = 0x70000          // Per-core AP payload stacks: 0x70000 - core_id * 0x4000
LAPIC_BASE       = 0xFEE00000

X64_MAX_CORES    = 4
X64_CORE_STRIDE  = 4096
X64_MAX_SW_BP    = 16
X64_MAX_HW_SLOTS = 4
X64_MAX_COND_BPS = 8
X64_CORE_REGS    = 24
X64_CORE_BYTES   = 192              // 24 * 8 (RAX..R15, RIP, RFLAGS, CS, SS, DR6, DR7, DS, ES)
X64_XSAVE_MAX    = 2688             // AVX-512 standard XSAVE size

X64_VEC_IRQ4     = 0x24
X64_VEC_IPI_STOP = 0xF0
X64_VEC_SPURIOUS = 0xFF

X64_RENDEZVOUS_TIMEOUT = 2000000

struct X64SwBp
    id:        u32                  // +0  0 = free
    enabled:   u32                  // +4
    addr:      u64                  // +8
    orig_byte: u8                   // +16
    _pad:      u8[7]                // +17
end
assert X64SwBp.SIZE == 24

struct X64HwSlot
    id:     u32                     // +0  0 = free
    kind:   u32                     // +4  1=exec, 2=write, 3=rw
    size:   u32                     // +8  1/2/4/8
    _pad:   u32                     // +12
    addr:   u64                     // +16
end
assert X64HwSlot.SIZE == 24

struct X64BpCond
    bp_id:  u32                     // +0  0 = free
    len:    u32                     // +4  KSP1 byte length
    code:   u8[256]                 // +8  verified KSP1 bytecode
end
assert X64BpCond.SIZE == 264

// Per-core context offsets (inside X64_CORES_BASE + core_id * 4096)
CORE_REGS            = 0            // 192 bytes (24 * u64)
CORE_XSAVE           = 256          // 3072 bytes (64-byte aligned!)
CORE_ONLINE          = 3328         // u32
CORE_STOPPED         = 3332         // u32
CORE_APIC_ID         = 3336         // u32
CORE_RESUME_CMD      = 3340         // u32 (0=parked, 1=step, 2=cont, 3=detach)
CORE_STEP_OVER_BP    = 3344         // i32 (-1 if none)
CORE_CONT_AFTER_STEP = 3348         // u32

// Flat offsets inside X64_RAM_BASE (0x30000..0x35FFF)
OFF_SW_BPS          = 0             // 16 * 24 = 384 bytes (0..383)
OFF_HW_SLOTS        = 384           // 4 * 24  = 96 bytes  (384..479)
OFF_DR7_SHADOW      = 480           // u64
OFF_NEXT_ID         = 488           // u32
OFF_FXSAVE_OK       = 492           // u32 (1=FXSAVE, 2=XSAVE)
OFF_XCR0            = 496           // u64
OFF_XSAVE_BYTES     = 504           // u32 (512 for FXSAVE, up to 2688 for XSAVE)
OFF_FAULT_ACTIVE    = 508           // u32
OFF_FAULT_OCCURRED  = 512           // u32
OFF_MON_LOCK        = 516           // u32 (spinlock: 0=free, 1=held)
OFF_FAULT_FIXUP_RIP = 520           // u64
OFF_FAULT_CR2       = 528           // u64
OFF_IDT_DESC        = 536           // 10 bytes
OFF_ONLINE_CORES    = 548           // u32 (atomic counter during AP bring-up)
OFF_MON_OWNER       = 552           // i32 (-1 if none, else core_id)
OFF_STEP_ONE_OWNER  = 556           // u32 (1 if owner is stepping alone with APs parked)
OFF_AP_ENTRY        = 560           // u64 (AP payload entry RIP)
OFF_INIT_FLAGS      = 568           // u32 (bit0=SMP, bit1=IF=1, bit2=32-bit compat)
OFF_LAPIC_OK        = 572           // u32 (1 if LAPIC enabled)
OFF_XSTATE_LAYOUT   = 576           // 96 bytes: xcr0:u64, xsave_bytes:u32, flags:u32, comp_off[10]:u32, comp_sz[10]:u32
OFF_APIC_TO_CORE    = 768           // 256 bytes (apic_id -> core_id)
OFF_COND_BPS        = 1024          // 8 * 264 = 2112 bytes (1024..3135)
OFF_KDP             = 0x2000        // 14224 bytes (0x2000..0x578F)
X64_RAM_TOTAL       = 0x6000        // 24576 bytes

// Register offsets inside CORE_REGS
REG_RAX    = 0
REG_RBX    = 8
REG_RCX    = 16
REG_RDX    = 24
REG_RSI    = 32
REG_RDI    = 40
REG_RBP    = 48
REG_RSP    = 56
REG_R8     = 64
REG_R9     = 72
REG_R10    = 80
REG_R11    = 88
REG_R12    = 96
REG_R13    = 104
REG_R14    = 112
REG_R15    = 120
REG_RIP    = 128
REG_RFLAGS = 136
REG_CS     = 144
REG_SS     = 152
REG_DR6    = 160
REG_DR7    = 168
REG_DS     = 176
REG_ES     = 184

if_arch x86_64
    contract _set_idt_gate
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract _init_xstate
        inputs    none
        outputs   none
        clobbers  rax, rcx, rdx, r8, r9, flags
        stack_max 32
        stack_net 0
    end
    contract _init_smp_aps
        inputs    none
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 16
        stack_net 0
    end
    contract _find_sw_bp
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract _smp_release_others
        inputs    none
        outputs   none
        clobbers  rax, rcx, rdx, r8..r11, flags
        stack_max 0
        stack_net 0
    end
end

region rodata, align=8
// Verified 16->32->64 AP trampoline copied to physical 0x6000 (SIPI vector 0x06).
ap_tramp_bin:
    byte 0xfa, 0x31, 0xc0, 0x8e, 0xd8, 0x8e, 0xc0, 0x8e, 0xd0, 0x0f, 0x01, 0x16, 0x00, 0x61, 0x0f, 0x20
    byte 0xc0, 0x66, 0x83, 0xc8, 0x01, 0x0f, 0x22, 0xc0, 0xea, 0x40, 0x60, 0x08, 0x00, 0x00, 0x00, 0x00
    byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    byte 0x66, 0xb8, 0x10, 0x00, 0x8e, 0xd8, 0x8e, 0xc0, 0x8e, 0xd0, 0xb8, 0x00, 0x00, 0x02, 0x00, 0x0f
    byte 0x22, 0xd8, 0x0f, 0x20, 0xe0, 0x83, 0xc8, 0x20, 0x0f, 0x22, 0xe0, 0xb9, 0x80, 0x00, 0x00, 0xc0
    byte 0x0f, 0x32, 0x0d, 0x00, 0x01, 0x00, 0x00, 0x0f, 0x30, 0x0f, 0x20, 0xc0, 0x25, 0xfb, 0xff, 0xff
    byte 0xff, 0x0d, 0x02, 0x00, 0x00, 0x80, 0x0f, 0x22, 0xc0, 0xea, 0x80, 0x60, 0x00, 0x00, 0x18, 0x00
    byte 0x66, 0xb8, 0x20, 0x00, 0x8e, 0xd8, 0x8e, 0xc0, 0x8e, 0xe0, 0x8e, 0xe8, 0x8e, 0xd0, 0x48, 0x8b
    byte 0x04, 0x25, 0x40, 0x61, 0x00, 0x00, 0xff, 0xe0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
end

region text
if_arch x86_64
    // ---- Helper: get selected core's X64CoreCtx* in rax ----
    _sel_core_ptr:
        mov r10d, X64_RAM_BASE
        mov eax, dword [r10 + OFF_KDP + st.KdpStubState.selected_core]
        cmp eax, X64_MAX_CORES
        jb .ok
        xor eax, eax
    .ok:
        shl rax, 12
        add rax, X64_CORES_BASE
        ret

    // ---- Helper: install 64-bit IDT interrupt gate ----
    _set_idt_gate:
        mov eax, edi
        shl rax, 4
        add rax, X64_IDT_BASE
        mov rdx, rsi
        mov word  [rax + 0], dx
        mov word  [rax + 2], 0x18
        mov byte  [rax + 4], 0
        mov byte  [rax + 5], 0x8E
        shr rdx, 16
        mov word  [rax + 6], dx
        shr rdx, 16
        mov dword [rax + 8], edx
        mov dword [rax + 12], 0
        ret

    // ---- Arch callbacks for kdp_server ----

    // cb_select_core(edi=core_id) -> rax (0 or -KDP_ERR_BAD_ARGS)
    cb_select_core:
        mov r8d, X64_RAM_BASE
        cmp edi, dword [r8 + OFF_ONLINE_CORES]
        jae .bad
        xor eax, eax
        ret
    .bad:
        mov rax, -proto.KDP_ERR_BAD_ARGS
        ret

    // cb_read_regs(edi=bank, rsi=dst, edx=cap) -> rax (bytes or -KDP_ERR_*)
    cb_read_regs:
        test edi, edi
        je .core
        cmp edi, proto.KDP_BANK_FP
        je .fp
        cmp edi, proto.KDP_BANK_XSTATE_LAYOUT
        je .layout
        mov rax, -proto.KDP_ERR_BAD_ARGS
        ret
    .core:
        cmp edx, X64_CORE_BYTES
        jb .too_small
        call _sel_core_ptr
        lea r8, [rax + CORE_REGS]
        mov ecx, X64_CORE_BYTES
    .cp_core:
        movzx eax, byte [r8]
        mov byte [rsi], al
        inc r8
        inc rsi
        dec ecx
        jnz .cp_core
        mov eax, X64_CORE_BYTES
        ret
    .fp:
        mov r9d, X64_RAM_BASE
        cmp dword [r9 + OFF_FXSAVE_OK], 0
        je .no_fp
        mov ecx, dword [r9 + OFF_XSAVE_BYTES]
        cmp edx, ecx
        jb .too_small
        call _sel_core_ptr
        lea r8, [rax + CORE_XSAVE]
        mov r10d, ecx
    .cp_fp:
        movzx eax, byte [r8]
        mov byte [rsi], al
        inc r8
        inc rsi
        dec ecx
        jnz .cp_fp
        mov eax, r10d
        ret
    .layout:
        cmp edx, 96
        jb .too_small
        mov r8d, X64_RAM_BASE + OFF_XSTATE_LAYOUT
        mov ecx, 96
    .cp_lay:
        movzx eax, byte [r8]
        mov byte [rsi], al
        inc r8
        inc rsi
        dec ecx
        jnz .cp_lay
        mov eax, 96
        ret
    .no_fp:
        mov rax, -proto.KDP_ERR_UNSUP_CAP
        ret
    .too_small:
        mov rax, -proto.KDP_ERR_BAD_LEN
        ret

    // cb_write_regs(edi=bank, rsi=pairs, edx=count) -> rax (written or -KDP_ERR_*)
    cb_write_regs:
        cmp edi, proto.KDP_BANK_CORE
        je .core
        cmp edi, proto.KDP_BANK_FP
        je .fp
        mov rax, -proto.KDP_ERR_BAD_ARGS
        ret
    .core:
        call _sel_core_ptr
        lea r8, [rax + CORE_REGS]
        xor ecx, ecx
    .lp_c:
        cmp ecx, edx
        jae .done
        mov eax, dword [rsi + 0]
        cmp eax, X64_CORE_REGS
        jae .bad
        mov r9, qword [rsi + 8]
        mov qword [r8 + rax * 8], r9
        add rsi, 16
        inc ecx
        jmp .lp_c
    .fp:
        mov r11d, X64_RAM_BASE
        cmp dword [r11 + OFF_FXSAVE_OK], 0
        je .bad
        mov r10d, dword [r11 + OFF_XSAVE_BYTES]
        call _sel_core_ptr
        lea r8, [rax + CORE_XSAVE]
        xor ecx, ecx
    .lp_f:
        cmp ecx, edx
        jae .fp_done
        mov eax, dword [rsi + 0]
        test eax, 7
        jnz .bad
        lea r9d, [eax + 8]
        cmp r9d, r10d
        ja .bad
        mov r9, qword [rsi + 8]
        mov qword [r8 + rax], r9
        add rsi, 16
        inc ecx
        jmp .lp_f
    .fp_done:
        cmp dword [r11 + OFF_FXSAVE_OK], 2
        jne .done
        mov rax, qword [r11 + OFF_XCR0]
        or qword [r8 + 512], rax
    .done:
        mov eax, ecx
        ret
    .bad:
        mov rax, -proto.KDP_ERR_BAD_ARGS
        ret

    // cb_read_mem(rdi=addr, rsi=dst, edx=len, rcx=out_fault) -> eax (bytes read)
    cb_read_mem:
        push rbx
        mov ebx, X64_RAM_BASE
        lea rax, [rel .fault_fixup]
        mov qword [rbx + OFF_FAULT_FIXUP_RIP], rax
        mov dword [rbx + OFF_FAULT_OCCURRED], 0
        mov dword [rbx + OFF_FAULT_ACTIVE], 1
        xor r8d, r8d
        test edx, edx
        jz .done
    .lp:
        movzx eax, byte [rdi]
        mov byte [rsi], al
        inc rdi
        inc rsi
        inc r8d
        dec edx
        jnz .lp
    .fault_fixup:
    .done:
        mov dword [rbx + OFF_FAULT_ACTIVE], 0
        cmp dword [rbx + OFF_FAULT_OCCURRED], 0
        je .no_fault
        mov dword [rcx], proto.KDP_ERR_FAULT
    .no_fault:
        mov eax, r8d
        pop rbx
        ret

    // cb_write_mem(rdi=addr, rsi=src, edx=len, rcx=out_fault) -> eax (bytes written)
    cb_write_mem:
        push rbx
        mov ebx, X64_RAM_BASE
        lea rax, [rel .fault_fixup]
        mov qword [rbx + OFF_FAULT_FIXUP_RIP], rax
        mov dword [rbx + OFF_FAULT_OCCURRED], 0
        mov dword [rbx + OFF_FAULT_ACTIVE], 1
        xor r8d, r8d
        test edx, edx
        jz .done
    .lp:
        movzx eax, byte [rsi]
        mov byte [rdi], al
        inc rdi
        inc rsi
        inc r8d
        dec edx
        jnz .lp
    .fault_fixup:
    .done:
        mov dword [rbx + OFF_FAULT_ACTIVE], 0
        cmp dword [rbx + OFF_FAULT_OCCURRED], 0
        je .no_fault
        mov dword [rcx], proto.KDP_ERR_FAULT
    .no_fault:
        mov eax, r8d
        pop rbx
        ret

    _rebuild_dr7:
        mov r8d, X64_RAM_BASE
        mov eax, 0x400
        lea r9, [r8 + OFF_HW_SLOTS]
        xor ecx, ecx
    .lp:
        cmp dword [r9 + X64HwSlot.id], 0
        je .next
        mov r11d, 1
        shl r11, cl
        shl r11, cl
        or rax, r11
        mov edx, dword [r9 + X64HwSlot.kind]
        xor r10d, r10d
        cmp edx, 2
        jne .chk_rw
        mov r10d, 1
        jmp .rw_done
    .chk_rw:
        cmp edx, 3
        jne .rw_done
        mov r10d, 3
    .rw_done:
        mov edx, dword [r9 + X64HwSlot.size]
        xor r11d, r11d
        cmp edx, 2
        jne .l4
        mov r11d, 1
        jmp .len_done
    .l4:
        cmp edx, 4
        jne .l8
        mov r11d, 3
        jmp .len_done
    .l8:
        cmp edx, 8
        jne .len_done
        mov r11d, 2
    .len_done:
        shl r11d, 2
        or r10d, r11d
        push rcx
        shl ecx, 2
        add ecx, 16
        shl r10, cl
        pop rcx
        or rax, r10
    .next:
        add r9, X64HwSlot.SIZE
        inc ecx
        cmp ecx, X64_MAX_HW_SLOTS
        jb .lp
        mov qword [r8 + OFF_DR7_SHADOW], rax
        ret

    _alloc_id:
        mov r8d, X64_RAM_BASE + OFF_NEXT_ID
        mov eax, dword [r8]
        inc eax
        mov dword [r8], eax
        ret

    _clear_cond_for_bp:
        mov r8d, X64_RAM_BASE + OFF_COND_BPS
        xor ecx, ecx
    .lp:
        cmp dword [r8 + X64BpCond.bp_id], edi
        jne .nx
        mov dword [r8 + X64BpCond.bp_id], 0
        mov dword [r8 + X64BpCond.len], 0
    .nx:
        add r8, X64BpCond.SIZE
        inc ecx
        cmp ecx, X64_MAX_COND_BPS
        jb .lp
        ret

    cb_bp_set:
        cmp edi, proto.KDP_BP_SW
        je .sw
        cmp edi, proto.KDP_BP_HW_EXEC
        je .hw
        mov rax, -proto.KDP_ERR_BAD_ARGS
        ret
    .sw:
        mov r8d, X64_RAM_BASE + OFF_SW_BPS
        xor ecx, ecx
    .sw_find:
        cmp dword [r8 + X64SwBp.id], 0
        je .sw_found
        add r8, X64SwBp.SIZE
        inc ecx
        cmp ecx, X64_MAX_SW_BP
        jb .sw_find
        mov rax, -proto.KDP_ERR_NO_SLOTS
        ret
    .sw_found:
        mov r9d, X64_RAM_BASE
        lea rax, [rel .sw_fault]
        mov qword [r9 + OFF_FAULT_FIXUP_RIP], rax
        mov dword [r9 + OFF_FAULT_OCCURRED], 0
        mov dword [r9 + OFF_FAULT_ACTIVE], 1
        movzx eax, byte [rdx]
        mov byte [r8 + X64SwBp.orig_byte], al
        mov byte [rdx], 0xCC
    .sw_fault:
        mov dword [r9 + OFF_FAULT_ACTIVE], 0
        cmp dword [r9 + OFF_FAULT_OCCURRED], 0
        jne .err_fault
        mov qword [r8 + X64SwBp.addr], rdx
        mov dword [r8 + X64SwBp.enabled], 1
        push r8
        call _alloc_id
        pop r8
        mov dword [r8 + X64SwBp.id], eax
        ret
    .err_fault:
        mov rax, -proto.KDP_ERR_FAULT
        ret
    .hw:
        mov r8d, X64_RAM_BASE + OFF_HW_SLOTS
        xor ecx, ecx
    .hw_find:
        cmp dword [r8 + X64HwSlot.id], 0
        je .hw_found
        add r8, X64HwSlot.SIZE
        inc ecx
        cmp ecx, X64_MAX_HW_SLOTS
        jb .hw_find
        mov rax, -proto.KDP_ERR_NO_SLOTS
        ret
    .hw_found:
        mov dword [r8 + X64HwSlot.kind], 1
        mov dword [r8 + X64HwSlot.size], 1
        mov qword [r8 + X64HwSlot.addr], rdx
        push r8
        call _alloc_id
        pop r8
        mov dword [r8 + X64HwSlot.id], eax
        push rax
        call _rebuild_dr7
        pop rax
        ret

    cb_bp_clear:
        push rdi
        call _clear_cond_for_bp
        pop rdi
        mov r8d, X64_RAM_BASE + OFF_SW_BPS
        xor ecx, ecx
    .sw_lp:
        cmp dword [r8 + X64SwBp.id], edi
        je .sw_rm
        add r8, X64SwBp.SIZE
        inc ecx
        cmp ecx, X64_MAX_SW_BP
        jb .sw_lp
        mov r8d, X64_RAM_BASE + OFF_HW_SLOTS
        xor ecx, ecx
    .hw_lp:
        cmp dword [r8 + X64HwSlot.id], edi
        je .hw_rm
        add r8, X64HwSlot.SIZE
        inc ecx
        cmp ecx, X64_MAX_HW_SLOTS
        jb .hw_lp
        mov rax, -proto.KDP_ERR_NOT_FOUND
        ret
    .sw_rm:
        mov rdx, qword [r8 + X64SwBp.addr]
        movzx eax, byte [r8 + X64SwBp.orig_byte]
        mov byte [rdx], al
        mov dword [r8 + X64SwBp.id], 0
        mov dword [r8 + X64SwBp.enabled], 0
        xor eax, eax
        ret
    .hw_rm:
        mov dword [r8 + X64HwSlot.id], 0
        call _rebuild_dr7
        xor eax, eax
        ret

    cb_bp_set_cond:
        push rbx
        push r12
        push r13
        mov ebx, edi
        mov r12, rsi
        mov r13d, edx
        test r13d, r13d
        jnz .attach
        call _clear_cond_for_bp
        xor eax, eax
        jmp .out
    .attach:
        cmp r13d, ksp1.KSP_MAX_BYTES
        ja .bad
        mov rdi, r12
        mov esi, r13d
        call ksp1.ksp_verify
        test rax, rax
        js .bad
        mov r8d, X64_RAM_BASE + OFF_COND_BPS
        xor ecx, ecx
        xor r9d, r9d
    .find:
        cmp dword [r8 + X64BpCond.bp_id], ebx
        je .use_slot
        cmp dword [r8 + X64BpCond.bp_id], 0
        jne .nx
        test r9, r9
        jnz .nx
        mov r9, r8
    .nx:
        add r8, X64BpCond.SIZE
        inc ecx
        cmp ecx, X64_MAX_COND_BPS
        jb .find
        test r9, r9
        jz .no_slots
        mov r8, r9
    .use_slot:
        mov dword [r8 + X64BpCond.bp_id], ebx
        mov dword [r8 + X64BpCond.len], r13d
        lea rdi, [r8 + X64BpCond.code]
        mov rsi, r12
        mov ecx, r13d
    .cp:
        movzx eax, byte [rsi]
        mov byte [rdi], al
        inc rsi
        inc rdi
        dec ecx
        jnz .cp
        xor eax, eax
        jmp .out
    .bad:
        mov rax, -proto.KDP_ERR_BAD_ARGS
        jmp .out
    .no_slots:
        mov rax, -proto.KDP_ERR_NO_SLOTS
    .out:
        pop r13
        pop r12
        pop rbx
        ret

    cb_wp_set:
        cmp edi, proto.KDP_WP_WRITE
        je .acc_w
        cmp edi, proto.KDP_WP_RW
        je .acc_rw
        mov rax, -proto.KDP_ERR_BAD_ARGS
        ret
    .acc_w:
        mov r10d, 2
        jmp .chk_sz
    .acc_rw:
        mov r10d, 3
    .chk_sz:
        cmp esi, 1
        je .sz_ok
        cmp esi, 2
        je .sz_ok
        cmp esi, 4
        je .sz_ok
        cmp esi, 8
        je .sz_ok
        mov rax, -proto.KDP_ERR_BAD_ARGS
        ret
    .sz_ok:
        mov r8d, X64_RAM_BASE + OFF_HW_SLOTS
        xor ecx, ecx
    .find:
        cmp dword [r8 + X64HwSlot.id], 0
        je .found
        add r8, X64HwSlot.SIZE
        inc ecx
        cmp ecx, X64_MAX_HW_SLOTS
        jb .find
        mov rax, -proto.KDP_ERR_NO_SLOTS
        ret
    .found:
        mov dword [r8 + X64HwSlot.kind], r10d
        mov dword [r8 + X64HwSlot.size], esi
        mov qword [r8 + X64HwSlot.addr], rdx
        push r8
        call _alloc_id
        pop r8
        mov dword [r8 + X64HwSlot.id], eax
        push rax
        call _rebuild_dr7
        pop rax
        ret

    cb_wp_clear:
        jmp cb_bp_clear

    cb_detach:
        mov r8d, X64_RAM_BASE + OFF_SW_BPS
        xor ecx, ecx
    .sw_lp:
        cmp dword [r8 + X64SwBp.id], 0
        je .sw_nx
        mov rdx, qword [r8 + X64SwBp.addr]
        movzx eax, byte [r8 + X64SwBp.orig_byte]
        mov byte [rdx], al
        mov dword [r8 + X64SwBp.id], 0
        mov dword [r8 + X64SwBp.enabled], 0
    .sw_nx:
        add r8, X64SwBp.SIZE
        inc ecx
        cmp ecx, X64_MAX_SW_BP
        jb .sw_lp
        mov r8d, X64_RAM_BASE + OFF_HW_SLOTS
        xor ecx, ecx
    .hw_lp:
        mov dword [r8 + X64HwSlot.id], 0
        add r8, X64HwSlot.SIZE
        inc ecx
        cmp ecx, X64_MAX_HW_SLOTS
        jb .hw_lp
        mov r8d, X64_RAM_BASE + OFF_COND_BPS
        xor ecx, ecx
    .cn_lp:
        mov dword [r8 + X64BpCond.bp_id], 0
        add r8, X64BpCond.SIZE
        inc ecx
        cmp ecx, X64_MAX_COND_BPS
        jb .cn_lp
        call _rebuild_dr7
        ret

    _find_sw_bp:
        mov r8d, X64_RAM_BASE + OFF_SW_BPS
        xor ecx, ecx
    .lp:
        cmp dword [r8 + X64SwBp.id], 0
        je .nx
        cmp qword [r8 + X64SwBp.addr], rdi
        je .hit
    .nx:
        add r8, X64SwBp.SIZE
        inc ecx
        cmp ecx, X64_MAX_SW_BP
        jb .lp
        mov eax, -1
        ret
    .hit:
        mov eax, ecx
        ret

    // _eval_bp_cond_ctx(edi=bp_id, rdx=regs_ptr) -> eax (1=stop, 0=false/skip)
    _eval_bp_cond_ctx:
        mov r8d, X64_RAM_BASE + OFF_COND_BPS
        xor ecx, ecx
    .find:
        cmp dword [r8 + X64BpCond.bp_id], edi
        je .found
        add r8, X64BpCond.SIZE
        inc ecx
        cmp ecx, X64_MAX_COND_BPS
        jb .find
        mov eax, 1
        ret
    .found:
        lea rdi, [r8 + X64BpCond.code]
        mov esi, dword [r8 + X64BpCond.len]
        mov ecx, X64_CORE_REGS
        lea r8, [rel cb_read_mem]
        call ksp1.ksp_eval
        cmp eax, ksp1.KSP_RES_FALSE
        je .is_false
        mov eax, 1
        ret
    .is_false:
        mov r8d, X64_RAM_BASE
        lock inc qword [r8 + OFF_KDP + st.KdpStubState.cond_saved_rt]
        xor eax, eax
        ret

    // ---- Exception Entry Stubs ----
    isr_db:
        sub rsp, 8
        push r12
        mov r12d, 1
        jmp common_trap

    isr_nmi:
        sub rsp, 8
        push r12
        mov r12d, 2
        jmp common_trap

    isr_bp:
        sub rsp, 8
        push r12
        mov r12d, 3
        jmp common_trap

    isr_ud:
        sub rsp, 8
        push r12
        mov r12d, 6
        jmp common_trap

    isr_df:
        push r12
        mov r12d, 8
        jmp common_trap

    isr_gp:
        push rax
        mov eax, X64_RAM_BASE
        cmp dword [rax + OFF_FAULT_ACTIVE], 0
        je .gp_normal
        mov dword [rax + OFF_FAULT_OCCURRED], 13
        mov rax, qword [rax + OFF_FAULT_FIXUP_RIP]
        mov qword [rsp + 16], rax
        pop rax
        add rsp, 8
        iretq
    .gp_normal:
        pop rax
        push r12
        mov r12d, 13
        jmp common_trap

    isr_pf:
        push rax
        mov eax, X64_RAM_BASE
        cmp dword [rax + OFF_FAULT_ACTIVE], 0
        je .pf_normal
        push rdx
        mov dword [rax + OFF_FAULT_OCCURRED], 14
        mov rdx, cr2
        mov qword [rax + OFF_FAULT_CR2], rdx
        mov rdx, qword [rax + OFF_FAULT_FIXUP_RIP]
        mov qword [rsp + 24], rdx
        pop rdx
        pop rax
        add rsp, 8
        iretq
    .pf_normal:
        pop rax
        push r12
        mov r12d, 14
        jmp common_trap

    isr_irq4:
        sub rsp, 8
        push r12
        mov r12d, X64_VEC_IRQ4
        jmp common_trap

    isr_ipi_stop:
        sub rsp, 8
        push r12
        mov r12d, X64_VEC_IPI_STOP
        jmp common_trap

    isr_spurious:
        iretq

    // ---- Common Trap Save/Dispatch/Restore (SMP-safe, per-core ctx & stack) ----
    common_trap:
        push rax
        push rbx

        mov ebx, X64_RAM_BASE
        cmp dword [rbx + OFF_ONLINE_CORES], 1
        jbe .cid_zero
        mov eax, LAPIC_BASE
        mov eax, dword [rax + 0x20]
        shr eax, 24
        movzx eax, byte [rbx + OFF_APIC_TO_CORE + rax]
        jmp .cid_ok
    .cid_zero:
        xor eax, eax
    .cid_ok:
        cmp dword [rbx + OFF_KDP + st.KdpStubState.in_monitor], 0
        je .save_ctx
        cmp dword [rbx + OFF_MON_OWNER], eax
        jne .save_ctx
        inc dword [rbx + OFF_KDP + st.KdpStubState.reentry_count]
        pop rbx
        pop rax
        pop r12
        add rsp, 8
        iretq

    .save_ctx:
        mov rbx, rax
        shl rbx, 12
        add rbx, X64_CORES_BASE

        mov qword [rbx + CORE_REGS + REG_RCX], rcx
        pop rcx
        mov qword [rbx + CORE_REGS + REG_RBX], rcx
        pop rcx
        mov qword [rbx + CORE_REGS + REG_RAX], rcx
        pop rcx
        mov qword [rbx + CORE_REGS + REG_R12], rcx

        mov qword [rbx + CORE_REGS + REG_RDX], rdx
        mov qword [rbx + CORE_REGS + REG_RSI], rsi
        mov qword [rbx + CORE_REGS + REG_RDI], rdi
        mov qword [rbx + CORE_REGS + REG_RBP], rbp
        mov qword [rbx + CORE_REGS + REG_R8],  r8
        mov qword [rbx + CORE_REGS + REG_R9],  r9
        mov qword [rbx + CORE_REGS + REG_R10], r10
        mov qword [rbx + CORE_REGS + REG_R11], r11
        mov qword [rbx + CORE_REGS + REG_R13], r13
        mov qword [rbx + CORE_REGS + REG_R14], r14
        mov qword [rbx + CORE_REGS + REG_R15], r15

        xor ecx, ecx
        mov cx, ds
        mov qword [rbx + CORE_REGS + REG_DS], rcx
        mov cx, es
        mov qword [rbx + CORE_REGS + REG_ES], rcx

        mov rdx, qword [rsp + 8]
        mov qword [rbx + CORE_REGS + REG_RIP], rdx
        mov rdx, qword [rsp + 16]
        mov qword [rbx + CORE_REGS + REG_CS], rdx
        mov rdx, qword [rsp + 24]
        mov qword [rbx + CORE_REGS + REG_RFLAGS], rdx
        mov rdx, qword [rsp + 32]
        mov qword [rbx + CORE_REGS + REG_RSP], rdx
        mov rdx, qword [rsp + 40]
        mov qword [rbx + CORE_REGS + REG_SS], rdx

        mov rdx, dr6
        mov qword [rbx + CORE_REGS + REG_DR6], rdx
        mov rdx, dr7
        mov qword [rbx + CORE_REGS + REG_DR7], rdx
        mov edx, 0x400
        mov dr7, rdx
        mov edx, 0xFFFF0FF0
        mov dr6, rdx

        mov r14d, eax
        mov r15, rbx
        mov ebx, X64_RAM_BASE

        mov ecx, dword [rbx + OFF_FXSAVE_OK]
        cmp ecx, 2
        je .do_xsave
        cmp ecx, 1
        jne .no_fp_save
        fxsave64 [r15 + CORE_XSAVE]
        jmp .no_fp_save
    .do_xsave:
        mov eax, dword [rbx + OFF_XCR0]
        xor edx, edx
        xsave64 [r15 + CORE_XSAVE]
    .no_fp_save:
        mov ecx, r14d
        shl ecx, 14
        mov rsp, X64_STUB_STACK
        sub rsp, rcx
        cld

        and qword [r15 + CORE_REGS + REG_RFLAGS], ~0x100

        cmp r12d, X64_VEC_IRQ4
        jne .chk_ipi_eoi
        call com1.irq_disable
        mov al, 0x20
        out 0x20, al
        jmp .eoi_done
    .chk_ipi_eoi:
        cmp r12d, X64_VEC_IPI_STOP
        jne .eoi_done
        mov eax, LAPIC_BASE
        mov dword [rax + 0xB0], 0
        jmp park_this_core
    .eoi_done:

        mov eax, dword [r15 + CORE_STEP_OVER_BP]
        test eax, eax
        jl .classify
        imul rcx, rax, X64SwBp.SIZE
        lea r8, [rbx + OFF_SW_BPS + rcx]
        cmp dword [r8 + X64SwBp.id], 0
        je .so_done
        mov rdx, qword [r8 + X64SwBp.addr]
        mov byte [rdx], 0xCC
    .so_done:
        mov dword [r15 + CORE_STEP_OVER_BP], -1
        cmp dword [r15 + CORE_CONT_AFTER_STEP], 0
        je .report_step
        mov dword [r15 + CORE_CONT_AFTER_STEP], 0
        jmp restore_core_and_iretq
    .report_step:
        cmp dword [rbx + OFF_MON_OWNER], r14d
        je .step_is_owner
        cmp dword [rbx + OFF_MON_LOCK], 0
        jne park_this_core
    .step_is_owner:
        mov esi, proto.KDP_STOP_STEP
        xor ecx, ecx
        jmp .acquire_and_enter

    .classify:
        cmp r12d, 3
        je .is_bp
        cmp r12d, 1
        je .is_db
        cmp r12d, 2
        je .is_halt
        cmp r12d, X64_VEC_IRQ4
        je .is_halt
        mov esi, proto.KDP_STOP_FAULT
        mov rcx, r12
        jmp .acquire_and_enter

    .is_halt:
        mov esi, proto.KDP_STOP_HALT
        xor ecx, ecx
        jmp .acquire_and_enter

    .is_bp:
        mov rdi, qword [r15 + CORE_REGS + REG_RIP]
        dec rdi
        call _find_sw_bp
        test eax, eax
        jl .app_trap
        mov qword [r15 + CORE_REGS + REG_RIP], rdi
        mov r13d, eax
        imul rcx, rax, X64SwBp.SIZE
        lea r8, [rbx + OFF_SW_BPS + rcx]
        mov edi, dword [r8 + X64SwBp.id]
        lea rdx, [r15 + CORE_REGS]
        push rdi
        call _eval_bp_cond_ctx
        pop rcx
        test eax, eax
        jnz .sw_bp_stop
        mov dword [r15 + CORE_STEP_OVER_BP], r13d
        mov dword [r15 + CORE_CONT_AFTER_STEP], 1
        imul rcx, r13, X64SwBp.SIZE
        lea r8, [rbx + OFF_SW_BPS + rcx]
        mov rdx, qword [r8 + X64SwBp.addr]
        movzx eax, byte [r8 + X64SwBp.orig_byte]
        mov byte [rdx], al
        or qword [r15 + CORE_REGS + REG_RFLAGS], 0x100
        jmp restore_core_and_iretq
    .sw_bp_stop:
        mov esi, proto.KDP_STOP_SW_BP
        jmp .acquire_and_enter
    .app_trap:
        mov esi, proto.KDP_STOP_APP_TRAP
        mov rcx, qword [r15 + CORE_REGS + REG_RIP]
        jmp .acquire_and_enter

    .is_db:
        mov rdx, qword [r15 + CORE_REGS + REG_DR6]
        xor ecx, ecx
        lea r8, [rbx + OFF_HW_SLOTS]
    .db_chk:
        bt rdx, rcx
        jnc .db_nx
        cmp dword [r8 + X64HwSlot.id], 0
        je .db_nx
        cmp dword [r8 + X64HwSlot.kind], 1
        jne .is_wp
        or qword [r15 + CORE_REGS + REG_RFLAGS], 0x10000
        mov edi, dword [r8 + X64HwSlot.id]
        lea rdx, [r15 + CORE_REGS]
        push rdi
        call _eval_bp_cond_ctx
        pop rcx
        test eax, eax
        jnz .hw_bp_stop
        jmp restore_core_and_iretq
    .hw_bp_stop:
        mov esi, proto.KDP_STOP_HW_BP
        jmp .acquire_and_enter
    .is_wp:
        mov esi, proto.KDP_STOP_WATCHPOINT
        mov rcx, qword [r8 + X64HwSlot.addr]
        jmp .acquire_and_enter
    .db_nx:
        add r8, X64HwSlot.SIZE
        inc ecx
        cmp ecx, X64_MAX_HW_SLOTS
        jb .db_chk
        test rdx, 0x4000
        jz .db_other
        cmp dword [rbx + OFF_MON_OWNER], r14d
        je .db_step_owner
        cmp dword [rbx + OFF_MON_LOCK], 0
        jne park_this_core
    .db_step_owner:
        mov esi, proto.KDP_STOP_STEP
        xor ecx, ecx
        jmp .acquire_and_enter
    .db_other:
        mov esi, proto.KDP_STOP_APP_TRAP
        mov rcx, rdx

    .acquire_and_enter:
        mov r12d, esi
        mov r13, rcx

        cmp dword [rbx + OFF_STEP_ONE_OWNER], 0
        je .try_lock
        cmp dword [rbx + OFF_MON_OWNER], r14d
        jne .try_lock
        mov dword [rbx + OFF_STEP_ONE_OWNER], 0
        mov dword [r15 + CORE_STOPPED], 1
        jmp .enter_mon_loop

    .try_lock:
        lock bts dword [rbx + OFF_MON_LOCK], 0
        jc park_this_core

        mov dword [rbx + OFF_MON_OWNER], r14d
        mov dword [r15 + CORE_STOPPED], 1
        mfence

        call com1.irq_disable
        call _smp_stop_others

    .enter_mon_loop:
        mov dword [rbx + OFF_KDP + st.KdpStubState.last_stop_core], r14d
        mov dword [rbx + OFF_KDP + st.KdpStubState.selected_core], r14d

        mov edi, X64_RAM_BASE + OFF_KDP
        mov esi, r12d
        mov rdx, qword [r15 + CORE_REGS + REG_RIP]
        mov rcx, r13
        mov r8d, 1
        call srv.enter_stop

    owner_handle_resume:
        mov ebx, X64_RAM_BASE
        cmp eax, st.KDP_ACT_STEP
        jne .release_all

        cmp dword [rbx + OFF_ONLINE_CORES], 1
        jbe .release_all
        test dword [rbx + OFF_KDP + st.KdpStubState.step_flags], proto.KDP_STEP_FLAG_ONE_CORE
        jz .release_all

        mov ecx, dword [rbx + OFF_KDP + st.KdpStubState.selected_core]
        cmp ecx, r14d
        je .step_one_self

        mov rax, rcx
        shl rax, 12
        add rax, X64_CORES_BASE
        mov dword [rax + CORE_RESUME_CMD], st.KDP_ACT_STEP
        mfence
        mov edx, X64_RENDEZVOUS_TIMEOUT
    .w_ap_go:
        cmp dword [rax + CORE_STOPPED], 0
        je .w_ap_back
        pause
        dec edx
        jnz .w_ap_go
    .w_ap_back:
        mov edx, X64_RENDEZVOUS_TIMEOUT
    .w_ap_done:
        cmp dword [rax + CORE_STOPPED], 1
        je .ap_stepped
        pause
        dec edx
        jnz .w_ap_done
    .ap_stepped:
        mov dword [rbx + OFF_KDP + st.KdpStubState.last_stop_core], ecx
        mov edi, X64_RAM_BASE + OFF_KDP
        mov esi, proto.KDP_STOP_STEP
        mov rdx, qword [rax + CORE_REGS + REG_RIP]
        xor ecx, ecx
        mov r8d, 1
        call srv.enter_stop
        jmp owner_handle_resume

    .step_one_self:
        mov dword [rbx + OFF_STEP_ONE_OWNER], 1
        mov dword [r15 + CORE_STOPPED], 0
        mov eax, st.KDP_ACT_STEP
        jmp prepare_resume_core

    .release_all:
        push rax
        call _smp_release_others
        mov dword [r15 + CORE_STOPPED], 0
        mov dword [rbx + OFF_MON_OWNER], -1
        mfence
        mov dword [rbx + OFF_MON_LOCK], 0
        pop rax
        jmp prepare_resume_core

    park_this_core:
        mov dword [r15 + CORE_STOPPED], 1
        mfence
    .park_spin:
        mov eax, dword [r15 + CORE_RESUME_CMD]
        test eax, eax
        jnz .park_wake
        pause
        jmp .park_spin
    .park_wake:
        mov dword [r15 + CORE_RESUME_CMD], 0
        mov dword [r15 + CORE_STOPPED], 0
        mfence
        jmp prepare_resume_core

    _smp_stop_others:
        mov ecx, dword [rbx + OFF_ONLINE_CORES]
        mov eax, 1
        shl eax, cl
        dec eax
        cmp ecx, 1
        jbe .single
        mov r8d, LAPIC_BASE
        mov dword [r8 + 0x310], 0
        mov dword [r8 + 0x300], 0x000C4000 | X64_VEC_IPI_STOP

        mov r9d, X64_RENDEZVOUS_TIMEOUT
    .wait_lp:
        xor edx, edx
        xor r10d, r10d
    .chk_lp:
        mov r11, r10
        shl r11, 12
        add r11, X64_CORES_BASE
        cmp dword [r11 + CORE_STOPPED], 0
        je .chk_nx
        bts edx, r10d
    .chk_nx:
        inc r10d
        cmp r10d, ecx
        jb .chk_lp
        cmp edx, eax
        je .all_acked
        pause
        dec r9d
        jnz .wait_lp
    .all_acked:
        mov dword [rbx + OFF_KDP + st.KdpStubState.ack_mask], edx
        mov r10d, eax
        xor r10d, edx
        mov dword [rbx + OFF_KDP + st.KdpStubState.timeout_mask], r10d
        xor r11d, r11d
        test r10d, r10d
        setne r11b
        mov dword [rbx + OFF_KDP + st.KdpStubState.non_atomic], r11d
        ret
    .single:
        mov dword [rbx + OFF_KDP + st.KdpStubState.ack_mask], 1
        mov dword [rbx + OFF_KDP + st.KdpStubState.timeout_mask], 0
        mov dword [rbx + OFF_KDP + st.KdpStubState.non_atomic], 0
        ret

    _smp_release_others:
        mov ecx, dword [rbx + OFF_ONLINE_CORES]
        cmp ecx, 1
        jbe .done
        mov r8d, eax
        cmp r8d, st.KDP_ACT_DETACH
        je .cmd_ok
        mov r8d, st.KDP_ACT_CONTINUE
    .cmd_ok:
        xor r10d, r10d
    .rel_lp:
        cmp r10d, r14d
        je .rel_nx
        mov r11, r10
        shl r11, 12
        add r11, X64_CORES_BASE
        cmp dword [r11 + CORE_STOPPED], 0
        je .rel_nx
        mov dword [r11 + CORE_RESUME_CMD], r8d
    .rel_nx:
        inc r10d
        cmp r10d, ecx
        jb .rel_lp
        mfence
        mov r9d, X64_RENDEZVOUS_TIMEOUT
    .w_lp:
        xor r10d, r10d
        xor edx, edx
    .w_chk:
        cmp r10d, r14d
        je .w_nx
        mov r11, r10
        shl r11, 12
        add r11, X64_CORES_BASE
        or edx, dword [r11 + CORE_STOPPED]
    .w_nx:
        inc r10d
        cmp r10d, ecx
        jb .w_chk
        test edx, edx
        jz .done
        pause
        dec r9d
        jnz .w_lp
    .done:
        ret

    prepare_resume_core:
        mov ebx, X64_RAM_BASE
        cmp eax, st.KDP_ACT_STEP
        je .do_step
        cmp eax, st.KDP_ACT_CONTINUE
        je .do_cont
        and qword [r15 + CORE_REGS + REG_RFLAGS], ~0x100
        jmp restore_core_and_iretq

    .do_step:
        mov rdi, qword [r15 + CORE_REGS + REG_RIP]
        call _find_sw_bp
        test eax, eax
        jl .step_no_bp
        mov dword [r15 + CORE_STEP_OVER_BP], eax
        mov dword [r15 + CORE_CONT_AFTER_STEP], 0
        imul rcx, rax, X64SwBp.SIZE
        lea r8, [rbx + OFF_SW_BPS + rcx]
        mov rdx, qword [r8 + X64SwBp.addr]
        movzx eax, byte [r8 + X64SwBp.orig_byte]
        mov byte [rdx], al
    .step_no_bp:
        or qword [r15 + CORE_REGS + REG_RFLAGS], 0x100
        jmp restore_core_and_iretq

    .do_cont:
        mov rdi, qword [r15 + CORE_REGS + REG_RIP]
        call _find_sw_bp
        test eax, eax
        jl .cont_no_bp
        mov dword [r15 + CORE_STEP_OVER_BP], eax
        mov dword [r15 + CORE_CONT_AFTER_STEP], 1
        imul rcx, rax, X64SwBp.SIZE
        lea r8, [rbx + OFF_SW_BPS + rcx]
        mov rdx, qword [r8 + X64SwBp.addr]
        movzx eax, byte [r8 + X64SwBp.orig_byte]
        mov byte [rdx], al
        or qword [r15 + CORE_REGS + REG_RFLAGS], 0x100
        jmp restore_core_and_iretq
    .cont_no_bp:
        and qword [r15 + CORE_REGS + REG_RFLAGS], ~0x100

    restore_core_and_iretq:
        mov ebx, X64_RAM_BASE
        test r14d, r14d
        jnz .no_irq_en
        cmp dword [r15 + CORE_STEP_OVER_BP], 0
        jge .no_irq_en
        cmp dword [rbx + OFF_KDP + st.KdpStubState.irq_halt_cap], 0
        je .no_irq_en
        call com1.irq_enable
    .no_irq_en:
        mov ecx, dword [rbx + OFF_FXSAVE_OK]
        cmp ecx, 2
        je .do_xrstor
        cmp ecx, 1
        jne .no_fp_rst
        fxrstor64 [r15 + CORE_XSAVE]
        jmp .no_fp_rst
    .do_xrstor:
        mov eax, dword [rbx + OFF_XCR0]
        xor edx, edx
        xrstor64 [r15 + CORE_XSAVE]
    .no_fp_rst:
        cmp dword [r15 + CORE_STEP_OVER_BP], 0
        jge .skip_dr
        lea r8, [rbx + OFF_HW_SLOTS]
        mov rax, qword [r8 + 0 * X64HwSlot.SIZE + X64HwSlot.addr]
        mov dr0, rax
        mov rax, qword [r8 + 1 * X64HwSlot.SIZE + X64HwSlot.addr]
        mov dr1, rax
        mov rax, qword [r8 + 2 * X64HwSlot.SIZE + X64HwSlot.addr]
        mov dr2, rax
        mov rax, qword [r8 + 3 * X64HwSlot.SIZE + X64HwSlot.addr]
        mov dr3, rax
        mov eax, 0xFFFF0FF0
        mov dr6, rax
        mov rax, qword [rbx + OFF_DR7_SHADOW]
        mov dr7, rax
    .skip_dr:
        mov ecx, r14d
        shl ecx, 14
        mov rsp, X64_STUB_STACK
        sub rsp, rcx
        mov rax, qword [r15 + CORE_REGS + REG_SS]
        push rax
        mov rax, qword [r15 + CORE_REGS + REG_RSP]
        push rax
        mov rax, qword [r15 + CORE_REGS + REG_RFLAGS]
        push rax
        mov rax, qword [r15 + CORE_REGS + REG_CS]
        push rax
        mov rax, qword [r15 + CORE_REGS + REG_RIP]
        push rax

        mov rbx, r15
        mov rax, qword [rbx + CORE_REGS + REG_RAX]
        mov rcx, qword [rbx + CORE_REGS + REG_RCX]
        mov rdx, qword [rbx + CORE_REGS + REG_RDX]
        mov rsi, qword [rbx + CORE_REGS + REG_RSI]
        mov rdi, qword [rbx + CORE_REGS + REG_RDI]
        mov rbp, qword [rbx + CORE_REGS + REG_RBP]
        mov r8,  qword [rbx + CORE_REGS + REG_R8]
        mov r9,  qword [rbx + CORE_REGS + REG_R9]
        mov r10, qword [rbx + CORE_REGS + REG_R10]
        mov r11, qword [rbx + CORE_REGS + REG_R11]
        mov r12, qword [rbx + CORE_REGS + REG_R12]
        mov r13, qword [rbx + CORE_REGS + REG_R13]
        mov r14, qword [rbx + CORE_REGS + REG_R14]
        mov r15, qword [rbx + CORE_REGS + REG_R15]
        mov rbx, qword [rbx + CORE_REGS + REG_RBX]
        iretq

    // ---- AP 64-bit Entry Point (reached from 0x6000 trampoline) ----
    ap_entry64:
        mov ebx, X64_RAM_BASE
    .ap_spin_id:
        lock bts dword [rbx + OFF_MON_LOCK], 1
        jc .ap_spin_id
        mov eax, dword [rbx + OFF_ONLINE_CORES]
        cmp eax, X64_MAX_CORES
        jae .ap_unlock_halt
        inc dword [rbx + OFF_ONLINE_CORES]
        lock btr dword [rbx + OFF_MON_LOCK], 1
        jmp .ap_id_ok
    .ap_unlock_halt:
        lock btr dword [rbx + OFF_MON_LOCK], 1
    .ap_halt:
        hlt
        jmp .ap_halt
    .ap_id_ok:
        mov r14d, eax
        mov ecx, r14d
        shl ecx, 14
        mov rsp, X64_STUB_STACK
        sub rsp, rcx
        cld

        lidt [rbx + OFF_IDT_DESC]

        mov r8d, LAPIC_BASE
        mov dword [r8 + 0xF0], 0x100 | X64_VEC_SPURIOUS
        mov eax, dword [r8 + 0x20]
        shr eax, 24
        mov byte [rbx + OFF_APIC_TO_CORE + rax], r14b

        mov ecx, dword [rbx + OFF_FXSAVE_OK]
        test ecx, ecx
        jz .ap_no_fp
        mov rax, cr4
        or rax, 0x600
        cmp ecx, 2
        jne .ap_set_cr4
        or rax, 0x40000
    .ap_set_cr4:
        mov cr4, rax
        cmp ecx, 2
        jne .ap_no_fp
        mov eax, dword [rbx + OFF_XCR0]
        xor edx, edx
        xor ecx, ecx
        xsetbv
    .ap_no_fp:
        mov eax, 0x400
        mov dr7, rax
        mov eax, 0xFFFF0FF0
        mov dr6, rax

        mov r15, r14
        shl r15, 12
        add r15, X64_CORES_BASE
        mov rax, qword [rbx + OFF_AP_ENTRY]
        mov qword [r15 + CORE_REGS + REG_RIP], rax
        mov ecx, r14d
        shl ecx, 14
        mov eax, X64_AP_PSTACK
        sub rax, rcx
        mov qword [r15 + CORE_REGS + REG_RSP], rax
        mov qword [r15 + CORE_REGS + REG_RFLAGS], 0x202
        mov qword [r15 + CORE_REGS + REG_CS], 0x18
        mov qword [r15 + CORE_REGS + REG_SS], 0x20
        mov qword [r15 + CORE_REGS + REG_DS], 0x20
        mov qword [r15 + CORE_REGS + REG_ES], 0x20
        mov eax, 0xFFFF0FF0
        mov qword [r15 + CORE_REGS + REG_DR6], rax
        mov qword [r15 + CORE_REGS + REG_DR7], 0x400
        mov qword [r15 + CORE_REGS + REG_RDI], r14
        mov dword [r15 + CORE_STEP_OVER_BP], -1

        mov ecx, dword [rbx + OFF_FXSAVE_OK]
        cmp ecx, 2
        je .ap_init_xs
        cmp ecx, 1
        jne .ap_init_fp_done
        fxsave64 [r15 + CORE_XSAVE]
        jmp .ap_init_fp_done
    .ap_init_xs:
        mov eax, dword [rbx + OFF_XCR0]
        xor edx, edx
        xsave64 [r15 + CORE_XSAVE]
    .ap_init_fp_done:
        mov dword [r15 + CORE_ONLINE], 1
        mov dword [r15 + CORE_STOPPED], 1
        mfence
    .ap_park:
        mov eax, dword [r15 + CORE_RESUME_CMD]
        test eax, eax
        jnz .ap_wake
        pause
        jmp .ap_park
    .ap_wake:
        mov dword [r15 + CORE_RESUME_CMD], 0
        mov dword [r15 + CORE_STOPPED], 0
        mfence
        jmp prepare_resume_core

    // ---- Helper: probe & enable FXSAVE / XSAVE (with CPUID 0xD layout) ----
    _init_xstate:
        push rbx
        push r12
        push r13
        mov r12d, X64_RAM_BASE
        mov eax, 1
        cpuid
        test edx, 0x01000000
        jz .done
        mov rax, cr4
        or rax, 0x600
        mov cr4, rax
        mov dword [r12 + OFF_FXSAVE_OK], 1
        mov dword [r12 + OFF_XSAVE_BYTES], 512

        test ecx, 0x04000000
        jz .save_init_fx
        mov rax, cr4
        or rax, 0x40000
        mov cr4, rax

        mov eax, 0x0D
        xor ecx, ecx
        cpuid
        and eax, 0xE7
        mov edx, eax
        and edx, 0xE0
        cmp edx, 0xE0
        je .xcr0_ready
        and eax, 0x07
    .xcr0_ready:
        or eax, 0x03
        mov r13d, eax
        xor edx, edx
        xor ecx, ecx
        xsetbv

        mov eax, 0x0D
        xor ecx, ecx
        cpuid
        cmp ebx, X64_XSAVE_MAX
        jbe .xs_sz_ok
        and r13d, 0x07
        mov eax, r13d
        xor edx, edx
        xor ecx, ecx
        xsetbv
        mov eax, 0x0D
        xor ecx, ecx
        cpuid
    .xs_sz_ok:
        mov dword [r12 + OFF_FXSAVE_OK], 2
        mov qword [r12 + OFF_XCR0], r13
        mov dword [r12 + OFF_XSAVE_BYTES], ebx

        lea r8, [r12 + OFF_XSTATE_LAYOUT]
        mov qword [r8 + 0], r13
        mov dword [r8 + 8], ebx
        mov dword [r8 + 12], 1
        mov r9d, 2
    .comp_lp:
        bt r13d, r9d
        jnc .comp_nx
        mov eax, 0x0D
        mov ecx, r9d
        cpuid
        lea r8, [r12 + OFF_XSTATE_LAYOUT]
        mov dword [r8 + 16 + r9 * 4], ebx
        mov dword [r8 + 56 + r9 * 4], eax
    .comp_nx:
        inc r9d
        cmp r9d, 8
        jb .comp_lp

        mov r8d, X64_CORES_BASE + CORE_XSAVE
        mov eax, r13d
        xor edx, edx
        xsave64 [r8]
        jmp .done

    .save_init_fx:
        mov r8d, X64_CORES_BASE + CORE_XSAVE
        fxsave64 [r8]
    .done:
        pop r13
        pop r12
        pop rbx
        ret

    // ---- Helper: bring up APs via LAPIC INIT-SIPI-SIPI ----
    _init_smp_aps:
        push rbx
        mov ebx, X64_RAM_BASE

        lea rsi, [rel ap_tramp_bin]
        mov edi, X64_AP_TRAMP
        mov ecx, 160
    .cp_tr:
        movzx eax, byte [rsi]
        mov byte [rdi], al
        inc rsi
        inc rdi
        dec ecx
        jnz .cp_tr

        mov edi, X64_AP_TRAMP + 0x100
        mov word  [rdi + 0], 39
        mov dword [rdi + 2], X64_AP_TRAMP + 0x110
        xor eax, eax
        mov qword [rdi + 0x10], rax
        mov rax, 0x00CF9A000000FFFF
        mov qword [rdi + 0x18], rax
        mov rax, 0x00CF92000000FFFF
        mov qword [rdi + 0x20], rax
        mov rax, 0x00AF9A000000FFFF
        mov qword [rdi + 0x28], rax
        mov rax, 0x00CF92000000FFFF
        mov qword [rdi + 0x30], rax
        lea rax, [rel ap_entry64]
        mov qword [rdi + 0x40], rax

        mov r8d, LAPIC_BASE
        mov dword [r8 + 0xF0], 0x100 | X64_VEC_SPURIOUS
        mov dword [rbx + OFF_LAPIC_OK], 1

        mov eax, dword [r8 + 0x20]
        shr eax, 24
        mov byte [rbx + OFF_APIC_TO_CORE + rax], 0

        mov dword [r8 + 0x310], 0
        mov dword [r8 + 0x300], 0x000C4500
        mov ecx, 200000
    .d1:
        pause
        dec ecx
        jnz .d1

        mov dword [r8 + 0x310], 0
        mov dword [r8 + 0x300], 0x000C4606
        mov ecx, 200000
    .d2:
        pause
        dec ecx
        jnz .d2

        mov dword [r8 + 0x310], 0
        mov dword [r8 + 0x300], 0x000C4606
        mov ecx, 400000
    .d3:
        pause
        dec ecx
        jnz .d3

        pop rbx
        ret

    // ---- init_and_run(rdi=payload_entry, rsi=payload_stack) ----
    init_and_run:
        xor edx, edx
        xor ecx, ecx
        // fall through to init_and_run_smp

    // ---- init_and_run_smp(rdi=bsp_entry, rsi=bsp_stack, rdx=ap_entry, rcx=flags) ----
    init_and_run_smp:
        mov r12, rdi
        mov r13, rsi
        mov r14, rdx
        mov r15, rcx

        mov edi, X64_RAM_BASE
        xor eax, eax
        mov ecx, X64_RAM_TOTAL >> 3
        rep stosq
        mov edi, X64_CORES_BASE
        mov ecx, (X64_MAX_CORES * X64_CORE_STRIDE) >> 3
        rep stosq
        mov edi, X64_IDT_BASE
        mov ecx, 4096 >> 3
        rep stosq

        mov ebx, X64_RAM_BASE
        mov qword [rbx + OFF_DR7_SHADOW], 0x400
        mov dword [rbx + OFF_ONLINE_CORES], 1
        mov dword [rbx + OFF_MON_OWNER], 0
        mov dword [rbx + OFF_MON_LOCK], 1
        mov qword [rbx + OFF_AP_ENTRY], r14
        mov dword [rbx + OFF_INIT_FLAGS], r15d

        // Remap 8259 PIC: Master -> 0x20..0x27, Slave -> 0x28..0x2F, unmask IRQ4 (COM1) only
        mov al, 0x11
        out 0x20, al
        out 0xA0, al
        mov al, 0x20
        out 0x21, al
        mov al, 0x28
        out 0xA1, al
        mov al, 0x04
        out 0x21, al
        mov al, 0x02
        out 0xA1, al
        mov al, 0x01
        out 0x21, al
        out 0xA1, al
        mov al, 0xEF
        out 0x21, al
        mov al, 0xFF
        out 0xA1, al

        call com1.init
        call _init_xstate

        mov edi, 1
        lea rsi, [rel isr_db]
        call _set_idt_gate
        mov edi, 2
        lea rsi, [rel isr_nmi]
        call _set_idt_gate
        mov edi, 3
        lea rsi, [rel isr_bp]
        call _set_idt_gate
        mov edi, 6
        lea rsi, [rel isr_ud]
        call _set_idt_gate
        mov edi, 8
        lea rsi, [rel isr_df]
        call _set_idt_gate
        mov edi, 13
        lea rsi, [rel isr_gp]
        call _set_idt_gate
        mov edi, 14
        lea rsi, [rel isr_pf]
        call _set_idt_gate
        mov edi, X64_VEC_IRQ4
        lea rsi, [rel isr_irq4]
        call _set_idt_gate
        mov edi, X64_VEC_IPI_STOP
        lea rsi, [rel isr_ipi_stop]
        call _set_idt_gate
        mov edi, X64_VEC_SPURIOUS
        lea rsi, [rel isr_spurious]
        call _set_idt_gate

        mov word  [rbx + OFF_IDT_DESC + 0], 4095
        mov qword [rbx + OFF_IDT_DESC + 2], X64_IDT_BASE
        lidt [rbx + OFF_IDT_DESC]

        mov eax, 0x400
        mov dr7, rax
        mov eax, 0xFFFF0FF0
        mov dr6, rax

        mov r9d, X64_CORES_BASE
        mov dword [r9 + CORE_ONLINE], 1
        mov dword [r9 + CORE_STOPPED], 1
        mov dword [r9 + CORE_STEP_OVER_BP], -1
        mov qword [r9 + CORE_REGS + REG_RIP], r12
        mov qword [r9 + CORE_REGS + REG_RSP], r13
        mov eax, 0x002
        test r15d, 2
        jz .if_done
        or rax, 0x200
    .if_done:
        mov qword [r9 + CORE_REGS + REG_RFLAGS], rax
        test r15d, 4
        jnz .mode32
        mov qword [r9 + CORE_REGS + REG_CS], 0x18
        mov qword [r9 + CORE_REGS + REG_SS], 0x20
        mov qword [r9 + CORE_REGS + REG_DS], 0x20
        mov qword [r9 + CORE_REGS + REG_ES], 0x20
        jmp .mode_done
    .mode32:
        mov qword [r9 + CORE_REGS + REG_CS], 0x08
        mov qword [r9 + CORE_REGS + REG_SS], 0x10
        mov qword [r9 + CORE_REGS + REG_DS], 0x10
        mov qword [r9 + CORE_REGS + REG_ES], 0x10
    .mode_done:
        mov eax, 0xFFFF0FF0
        mov qword [r9 + CORE_REGS + REG_DR6], rax
        mov qword [r9 + CORE_REGS + REG_DR7], 0x400

        test r15d, 1
        jz .no_smp
        test r14, r14
        jz .no_smp
        call _init_smp_aps
    .no_smp:

        lea r8, [rbx + OFF_KDP]
        mov qword [r8 + st.KdpStubState.session_gen], 1
        test r15d, 4
        jnz .desc32
        mov dword [r8 + st.KdpStubState.arch_id], proto.KDP_ARCH_X86_64
        mov dword [r8 + st.KdpStubState.ptr_bytes], 8
        mov dword [r8 + st.KdpStubState.mode_bits], 64
        jmp .desc_mode_ok
    .desc32:
        mov dword [r8 + st.KdpStubState.arch_id], proto.KDP_ARCH_X86_32
        mov dword [r8 + st.KdpStubState.ptr_bytes], 4
        mov dword [r8 + st.KdpStubState.mode_bits], 32
    .desc_mode_ok:
        mov dword [r8 + st.KdpStubState.priv_level], 0
        mov dword [r8 + st.KdpStubState.hw_bp_slots], X64_MAX_HW_SLOTS
        mov dword [r8 + st.KdpStubState.hw_wp_slots], X64_MAX_HW_SLOTS
        mov dword [r8 + st.KdpStubState.core_reg_count], X64_CORE_REGS
        mov dword [r8 + st.KdpStubState.core_reg_bytes], X64_CORE_BYTES
        mov eax, dword [rbx + OFF_FXSAVE_OK]
        mov dword [r8 + st.KdpStubState.fp_simd_cap], eax
        mov eax, dword [rbx + OFF_XSAVE_BYTES]
        mov dword [r8 + st.KdpStubState.fp_reg_bytes], eax
        mov dword [r8 + st.KdpStubState.max_frame], st.KDP_STUB_MAX_FRAME
        mov eax, dword [rbx + OFF_ONLINE_CORES]
        mov dword [r8 + st.KdpStubState.online_cores], eax
        mov ecx, eax
        mov eax, 1
        shl eax, cl
        dec eax
        mov dword [r8 + st.KdpStubState.ack_mask], eax
        mov dword [r8 + st.KdpStubState.irq_halt_cap], 1
        mov dword [r8 + st.KdpStubState.ksp1_cap], 1
        mov dword [r8 + st.KdpStubState.x86_modes_cap], 7

        lea rax, [rel com1.putc]
        mov qword [r8 + st.KdpStubState.fn_putc], rax
        lea rax, [rel com1.getc]
        mov qword [r8 + st.KdpStubState.fn_getc], rax
        lea rax, [rel com1.rx_ready]
        mov qword [r8 + st.KdpStubState.fn_rx_ready], rax
        lea rax, [rel cb_read_regs]
        mov qword [r8 + st.KdpStubState.fn_read_regs], rax
        lea rax, [rel cb_write_regs]
        mov qword [r8 + st.KdpStubState.fn_write_regs], rax
        lea rax, [rel cb_read_mem]
        mov qword [r8 + st.KdpStubState.fn_read_mem], rax
        lea rax, [rel cb_write_mem]
        mov qword [r8 + st.KdpStubState.fn_write_mem], rax
        lea rax, [rel cb_bp_set]
        mov qword [r8 + st.KdpStubState.fn_bp_set], rax
        lea rax, [rel cb_bp_clear]
        mov qword [r8 + st.KdpStubState.fn_bp_clear], rax
        lea rax, [rel cb_wp_set]
        mov qword [r8 + st.KdpStubState.fn_wp_set], rax
        lea rax, [rel cb_wp_clear]
        mov qword [r8 + st.KdpStubState.fn_wp_clear], rax
        lea rax, [rel cb_detach]
        mov qword [r8 + st.KdpStubState.fn_detach], rax
        lea rax, [rel cb_bp_set_cond]
        mov qword [r8 + st.KdpStubState.fn_bp_set_cond], rax
        lea rax, [rel cb_select_core]
        mov qword [r8 + st.KdpStubState.fn_select_core], rax

        xor r14d, r14d
        mov r15d, X64_CORES_BASE
        mov edi, X64_RAM_BASE + OFF_KDP
        mov esi, proto.KDP_STOP_INIT
        mov rdx, r12
        xor ecx, ecx
        xor r8d, r8d
        call srv.enter_stop
        jmp owner_handle_resume
end
end
