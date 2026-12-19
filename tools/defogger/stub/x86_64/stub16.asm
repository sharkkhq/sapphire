// tools/defogger/stub/x86_64/stub16.asm — x86 16-bit Real Mode KDP v1 bare-metal debug stub
// Runs target payloads in genuine 16-bit Real Mode (CR0.PE=0, real IVT at 0x0000,
// segmented CS:IP / DS / ES / SS:SP addressing) and trampolines 16->32->64 into the
// shared KDP v1 server on IVT[1] (#DB) and IVT[3] (#BP), returning 64->32->16->IRET.
//
// Dependencies: tools/defogger/target/kdp/proto.asm, tools/defogger/stub/common/kdp_state.asm,
//               tools/defogger/stub/common/kdp_server.asm, tools/defogger/stub/board/uart16550.asm
// Regions: rodata, text

import "defogger/target/kdp/proto.asm" as proto
import "defogger/stub/common/kdp_state.asm" as st
import "defogger/stub/common/kdp_server.asm" as srv
import "defogger/stub/board/uart16550.asm" as com1

if_arch x86
    bits 64
end

RM16_TRAMP_BASE = 0x5000
RM16_GDT_DESC   = 0x5100
RM16_GDT_TABLE  = 0x5110
RM16_RM_IDTR    = 0x5180
RM16_TRAP64_PTR = 0x5190
RM16_EXIT_BASE  = 0x5200
RM16_SAVE_BASE  = 0x5380

RM16_IDT64_BASE = 0x28000
RM16_RAM_BASE   = 0x30000
RM16_STUB_STACK = 0x60000

RM16_MAX_SW_BP  = 16
RM16_MAX_HW_SLOTS = 4
RM16_CORE_REGS  = 24
RM16_CORE_BYTES = 192

struct Rm16SwBp
    id:        u32
    enabled:   u32
    addr:      u64                  // linear address = (CS << 4) + IP
    orig_byte: u8
    _pad:      u8[7]
end
assert Rm16SwBp.SIZE == 24

struct Rm16HwSlot
    id:        u32                  // +0  0 = free
    kind:      u32                  // +4  0=exec, 1=write, 3=rw (DR7 R/W bits)
    size_enc:  u32                  // +8  0=1B, 1=2B, 3=4B (DR7 LEN bits)
    enabled:   u32                  // +12 1=active
    addr:      u64                  // +16 20-bit linear address = (seg << 4) + off
end
assert Rm16HwSlot.SIZE == 24

// Offsets inside RM16_RAM_BASE
R16_REGS            = 0             // 24 * u64 = 192 bytes
R16_SW_BPS          = 256           // 16 * 24 = 384 bytes
R16_NEXT_ID         = 640           // u32
R16_STEP_OVER_BP    = 644           // i32 (-1 if none)
R16_CONT_AFTER_STEP = 648           // u32
R16_FAULT_ACTIVE    = 652           // u32
R16_FAULT_OCCURRED  = 656           // u32
R16_FAULT_FIXUP_RIP = 664           // u64
R16_IDT64_DESC      = 672           // 10 bytes
R16_STEP_OVER_HW    = 688           // i32 (-1 if none, else 0..3)
R16_HW_SLOTS        = 704           // 4 * 24 = 96 bytes
R16_KDP             = 0x2000        // 14240 bytes
R16_RAM_TOTAL       = 0x6000

// Register indices inside R16_REGS (same layout as x86-64: 0..23)
R16_RAX    = 0
R16_RBX    = 8
R16_RCX    = 16
R16_RDX    = 24
R16_RSI    = 32
R16_RDI    = 40
R16_RBP    = 48
R16_RSP    = 56
R16_RIP    = 128                    // 16-bit IP
R16_RFLAGS = 136                    // 16-bit FLAGS
R16_CS     = 144                    // 16-bit CS
R16_SS     = 152                    // 16-bit SS
R16_DR6    = 160                    // 32-bit DR6
R16_DR7    = 168                    // 32-bit DR7
R16_DS     = 176                    // 16-bit DS
R16_ES     = 184                    // 16-bit ES

if_arch x86_64
    contract _set_idt_gate
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract _linear_pc
        inputs    none
        outputs   rax
        clobbers  r8, flags
        stack_max 0
        stack_net 0
    end
    contract _find_sw_bp
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract _find_hw_exec_bp
        inputs    rdi
        outputs   rax
        clobbers  rcx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract _hw_build_dr7
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, r8, r9, r10, r11, flags
        stack_max 0
        stack_net 0
    end
end

region rodata, align=8
// Verified 16->32->64 IVT entry trampoline with real-mode DR6 save & DR7 disable (256 bytes, copied to 0x5000)
rm16_enter_bin:
    byte 0xfa, 0x2e, 0xc7, 0x06, 0xac, 0x53, 0x01, 0x00, 0xeb, 0x0e, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    byte 0xfa, 0x2e, 0xc7, 0x06, 0xac, 0x53, 0x03, 0x00, 0x2e, 0x66, 0x89, 0x06, 0x80, 0x53, 0x2e, 0x8c
    byte 0x1e, 0xa8, 0x53, 0x31, 0xc0, 0x8e, 0xd8, 0x66, 0x89, 0x1e, 0x84, 0x53, 0x66, 0x89, 0x0e, 0x88
    byte 0x53, 0x66, 0x89, 0x16, 0x8c, 0x53, 0x66, 0x89, 0x36, 0x90, 0x53, 0x66, 0x89, 0x3e, 0x94, 0x53
    byte 0x66, 0x89, 0x2e, 0x98, 0x53, 0x8c, 0x06, 0xaa, 0x53, 0x8c, 0x16, 0xa6, 0x53, 0x58, 0x89, 0x06
    byte 0xa0, 0x53, 0x58, 0x89, 0x06, 0xa2, 0x53, 0x58, 0x89, 0x06, 0xa4, 0x53, 0x66, 0x89, 0x26, 0x9c
    byte 0x53, 0x0f, 0x21, 0xf0, 0x66, 0x89, 0x06, 0xc0, 0x53, 0x66, 0x31, 0xc0, 0x0f, 0x23, 0xf8, 0x0f
    byte 0x23, 0xf0, 0x8e, 0x06, 0xae, 0x53, 0x0f, 0x01, 0x16, 0x00, 0x51, 0x0f, 0x20, 0xc0, 0x66, 0x83
    byte 0xc8, 0x01, 0x0f, 0x22, 0xc0, 0xea, 0xa0, 0x50, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    byte 0x66, 0xb8, 0x10, 0x00, 0x8e, 0xd8, 0x8e, 0xc0, 0x8e, 0xd0, 0xb8, 0x00, 0x00, 0x02, 0x00, 0x0f
    byte 0x22, 0xd8, 0x0f, 0x20, 0xe0, 0x83, 0xc8, 0x20, 0x0f, 0x22, 0xe0, 0xb9, 0x80, 0x00, 0x00, 0xc0
    byte 0x0f, 0x32, 0x0d, 0x00, 0x01, 0x00, 0x00, 0x0f, 0x30, 0x0f, 0x20, 0xc0, 0x25, 0xfb, 0xff, 0xff
    byte 0xff, 0x0d, 0x02, 0x00, 0x00, 0x80, 0x0f, 0x22, 0xc0, 0xea, 0xe0, 0x50, 0x00, 0x00, 0x18, 0x00
    byte 0x66, 0xb8, 0x20, 0x00, 0x8e, 0xd8, 0x8e, 0xc0, 0x8e, 0xe0, 0x8e, 0xe8, 0x8e, 0xd0, 0x48, 0x8b
    byte 0x04, 0x25, 0x90, 0x51, 0x00, 0x00, 0xff, 0xe0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00

// Verified 64->32->16->Real Mode IRET trampoline with real-mode 32-bit DR0-DR7 load (288 bytes, copied to 0x5200)
rm16_exit_bin:
    byte 0xfa, 0x48, 0xc7, 0xc4, 0x00, 0x54, 0x00, 0x00, 0xb8, 0x08, 0x00, 0x00, 0x00, 0x50, 0xb8, 0x20
    byte 0x52, 0x00, 0x00, 0x50, 0x48, 0xcb, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    byte 0x66, 0xb8, 0x10, 0x00, 0x8e, 0xd8, 0x8e, 0xc0, 0x8e, 0xd0, 0x0f, 0x20, 0xc0, 0x25, 0xff, 0xff
    byte 0xff, 0x7f, 0x0f, 0x22, 0xc0, 0xb9, 0x80, 0x00, 0x00, 0xc0, 0x0f, 0x32, 0x25, 0xff, 0xfe, 0xff
    byte 0xff, 0x0f, 0x30, 0x66, 0xb8, 0x30, 0x00, 0x8e, 0xd8, 0x8e, 0xc0, 0x8e, 0xe0, 0x8e, 0xe8, 0x8e
    byte 0xd0, 0xea, 0x60, 0x52, 0x00, 0x00, 0x28, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    byte 0x0f, 0x20, 0xc0, 0x66, 0x25, 0xfe, 0xff, 0xff, 0xff, 0x0f, 0x22, 0xc0, 0xea, 0x80, 0x52, 0x00
    byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    byte 0x31, 0xc0, 0x8e, 0xd8, 0x8e, 0xe0, 0x8e, 0xe8, 0x0f, 0x01, 0x1e, 0x80, 0x51, 0x66, 0x8b, 0x06
    byte 0xb0, 0x53, 0x0f, 0x23, 0xc0, 0x66, 0x8b, 0x06, 0xb4, 0x53, 0x0f, 0x23, 0xc8, 0x66, 0x8b, 0x06
    byte 0xb8, 0x53, 0x0f, 0x23, 0xd0, 0x66, 0x8b, 0x06, 0xbc, 0x53, 0x0f, 0x23, 0xd8, 0x66, 0x31, 0xc0
    byte 0x0f, 0x23, 0xf0, 0x66, 0x8b, 0x06, 0xc4, 0x53, 0x0f, 0x23, 0xf8, 0x8e, 0x16, 0xa6, 0x53, 0x66
    byte 0x8b, 0x26, 0x9c, 0x53, 0x8b, 0x06, 0xa4, 0x53, 0x50, 0x8b, 0x06, 0xa2, 0x53, 0x50, 0x8b, 0x06
    byte 0xa0, 0x53, 0x50, 0x66, 0x8b, 0x1e, 0x84, 0x53, 0x66, 0x8b, 0x0e, 0x88, 0x53, 0x66, 0x8b, 0x16
    byte 0x8c, 0x53, 0x66, 0x8b, 0x36, 0x90, 0x53, 0x66, 0x8b, 0x3e, 0x94, 0x53, 0x66, 0x8b, 0x2e, 0x98
    byte 0x53, 0x8e, 0x06, 0xaa, 0x53, 0x66, 0x8b, 0x06, 0x80, 0x53, 0x8e, 0x1e, 0xa8, 0x53, 0xcf, 0x00
    byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
end

region text
if_arch x86_64
    _set_idt_gate:
        mov eax, edi
        shl rax, 4
        add rax, RM16_IDT64_BASE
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

    isr_pf_gp:
        push rax
        mov eax, RM16_RAM_BASE
        cmp dword [rax + R16_FAULT_ACTIVE], 0
        je .halt
        mov dword [rax + R16_FAULT_OCCURRED], 1
        mov rax, qword [rax + R16_FAULT_FIXUP_RIP]
        mov qword [rsp + 16], rax
        pop rax
        add rsp, 8
        iretq
    .halt:
        hlt
        jmp .halt

    // Helper: compute linear PC = (CS << 4) + IP in rax
    _linear_pc:
        mov r8d, RM16_RAM_BASE
        mov rax, qword [r8 + R16_REGS + R16_CS]
        shl rax, 4
        add rax, qword [r8 + R16_REGS + R16_RIP]
        ret

    cb_read_regs:
        cmp edi, proto.KDP_BANK_CORE
        jne .bad
        cmp edx, RM16_CORE_BYTES
        jb .small
        mov r8d, RM16_RAM_BASE + R16_REGS
        mov ecx, RM16_CORE_BYTES
    .cp:
        movzx eax, byte [r8]
        mov byte [rsi], al
        inc r8
        inc rsi
        dec ecx
        jnz .cp
        mov eax, RM16_CORE_BYTES
        ret
    .bad:
        mov rax, -proto.KDP_ERR_BAD_ARGS
        ret
    .small:
        mov rax, -proto.KDP_ERR_BAD_LEN
        ret

    cb_write_regs:
        cmp edi, proto.KDP_BANK_CORE
        jne .bad
        mov r8d, RM16_RAM_BASE + R16_REGS
        xor ecx, ecx
    .lp:
        cmp ecx, edx
        jae .done
        mov eax, dword [rsi + 0]
        cmp eax, RM16_CORE_REGS
        jae .bad
        mov r9, qword [rsi + 8]
        mov qword [r8 + rax * 8], r9
        add rsi, 16
        inc ecx
        jmp .lp
    .done:
        mov eax, ecx
        ret
    .bad:
        mov rax, -proto.KDP_ERR_BAD_ARGS
        ret

    cb_read_mem:
        push rbx
        mov ebx, RM16_RAM_BASE
        lea rax, [rel .fix]
        mov qword [rbx + R16_FAULT_FIXUP_RIP], rax
        mov dword [rbx + R16_FAULT_OCCURRED], 0
        mov dword [rbx + R16_FAULT_ACTIVE], 1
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
    .fix:
    .done:
        mov dword [rbx + R16_FAULT_ACTIVE], 0
        cmp dword [rbx + R16_FAULT_OCCURRED], 0
        je .ok
        mov dword [rcx], proto.KDP_ERR_FAULT
    .ok:
        mov eax, r8d
        pop rbx
        ret

    cb_write_mem:
        push rbx
        mov ebx, RM16_RAM_BASE
        lea rax, [rel .fix]
        mov qword [rbx + R16_FAULT_FIXUP_RIP], rax
        mov dword [rbx + R16_FAULT_OCCURRED], 0
        mov dword [rbx + R16_FAULT_ACTIVE], 1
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
    .fix:
    .done:
        mov dword [rbx + R16_FAULT_ACTIVE], 0
        cmp dword [rbx + R16_FAULT_OCCURRED], 0
        je .ok
        mov dword [rcx], proto.KDP_ERR_FAULT
    .ok:
        mov eax, r8d
        pop rbx
        ret

    cb_bp_set:
        cmp edi, proto.KDP_BP_SW
        je .sw
        cmp edi, proto.KDP_BP_HW_EXEC
        jne .bad
        // Allocate free HW DR0..DR3 slot for execute BP
        mov r8d, RM16_RAM_BASE + R16_HW_SLOTS
        xor ecx, ecx
    .hw_find:
        cmp dword [r8 + Rm16HwSlot.id], 0
        je .hw_found
        add r8, Rm16HwSlot.SIZE
        inc ecx
        cmp ecx, RM16_MAX_HW_SLOTS
        jb .hw_find
        mov rax, -proto.KDP_ERR_NO_SLOTS
        ret
    .hw_found:
        mov dword [r8 + Rm16HwSlot.kind], 0         // exec
        mov dword [r8 + Rm16HwSlot.size_enc], 0     // 1B
        mov dword [r8 + Rm16HwSlot.enabled], 1
        mov qword [r8 + Rm16HwSlot.addr], rdx
        mov r9d, RM16_RAM_BASE + R16_NEXT_ID
        mov eax, dword [r9]
        inc eax
        mov dword [r9], eax
        mov dword [r8 + Rm16HwSlot.id], eax
        ret
    .sw:
        mov r8d, RM16_RAM_BASE + R16_SW_BPS
        xor ecx, ecx
    .find:
        cmp dword [r8 + Rm16SwBp.id], 0
        je .found
        add r8, Rm16SwBp.SIZE
        inc ecx
        cmp ecx, RM16_MAX_SW_BP
        jb .find
        mov rax, -proto.KDP_ERR_NO_SLOTS
        ret
    .found:
        movzx eax, byte [rdx]
        mov byte [r8 + Rm16SwBp.orig_byte], al
        mov byte [rdx], 0xCC
        mov qword [r8 + Rm16SwBp.addr], rdx
        mov dword [r8 + Rm16SwBp.enabled], 1
        mov r9d, RM16_RAM_BASE + R16_NEXT_ID
        mov eax, dword [r9]
        inc eax
        mov dword [r9], eax
        mov dword [r8 + Rm16SwBp.id], eax
        ret
    .bad:
        mov rax, -proto.KDP_ERR_BAD_ARGS
        ret

    cb_bp_clear:
        mov r8d, RM16_RAM_BASE + R16_SW_BPS
        xor ecx, ecx
    .lp:
        cmp dword [r8 + Rm16SwBp.id], edi
        je .rm
        add r8, Rm16SwBp.SIZE
        inc ecx
        cmp ecx, RM16_MAX_SW_BP
        jb .lp
        // Check HW execute slots
        mov r8d, RM16_RAM_BASE + R16_HW_SLOTS
        xor ecx, ecx
    .hw_lp:
        cmp dword [r8 + Rm16HwSlot.id], edi
        jne .hw_nx
        cmp dword [r8 + Rm16HwSlot.kind], 0
        je .hw_rm
    .hw_nx:
        add r8, Rm16HwSlot.SIZE
        inc ecx
        cmp ecx, RM16_MAX_HW_SLOTS
        jb .hw_lp
        mov rax, -proto.KDP_ERR_NOT_FOUND
        ret
    .hw_rm:
        mov dword [r8 + Rm16HwSlot.id], 0
        mov dword [r8 + Rm16HwSlot.enabled], 0
        xor eax, eax
        ret
    .rm:
        mov rdx, qword [r8 + Rm16SwBp.addr]
        movzx eax, byte [r8 + Rm16SwBp.orig_byte]
        mov byte [rdx], al
        mov dword [r8 + Rm16SwBp.id], 0
        mov dword [r8 + Rm16SwBp.enabled], 0
        xor eax, eax
        ret

    cb_wp_set:
        // edi=access (1=W, 3=RW), esi=size (1,2,4), rdx=linear addr
        cmp edi, proto.KDP_WP_WRITE
        je .acc_ok
        cmp edi, proto.KDP_WP_RW
        jne .bad
    .acc_ok:
        xor r10d, r10d                  // size_enc = 0 (1B)
        cmp esi, 1
        je .sz_ok
        mov r10d, 1                     // 2B
        cmp esi, 2
        je .sz_ok
        mov r10d, 3                     // 4B
        cmp esi, 4
        jne .bad
    .sz_ok:
        mov r8d, RM16_RAM_BASE + R16_HW_SLOTS
        xor ecx, ecx
    .find:
        cmp dword [r8 + Rm16HwSlot.id], 0
        je .found
        add r8, Rm16HwSlot.SIZE
        inc ecx
        cmp ecx, RM16_MAX_HW_SLOTS
        jb .find
        mov rax, -proto.KDP_ERR_NO_SLOTS
        ret
    .found:
        mov dword [r8 + Rm16HwSlot.kind], edi
        mov dword [r8 + Rm16HwSlot.size_enc], r10d
        mov dword [r8 + Rm16HwSlot.enabled], 1
        mov qword [r8 + Rm16HwSlot.addr], rdx
        mov r9d, RM16_RAM_BASE + R16_NEXT_ID
        mov eax, dword [r9]
        inc eax
        mov dword [r9], eax
        mov dword [r8 + Rm16HwSlot.id], eax
        ret
    .bad:
        mov rax, -proto.KDP_ERR_BAD_ARGS
        ret

    cb_wp_clear:
        mov r8d, RM16_RAM_BASE + R16_HW_SLOTS
        xor ecx, ecx
    .lp:
        cmp dword [r8 + Rm16HwSlot.id], edi
        jne .nx
        cmp dword [r8 + Rm16HwSlot.kind], 0
        jne .rm
    .nx:
        add r8, Rm16HwSlot.SIZE
        inc ecx
        cmp ecx, RM16_MAX_HW_SLOTS
        jb .lp
        mov rax, -proto.KDP_ERR_NOT_FOUND
        ret
    .rm:
        mov dword [r8 + Rm16HwSlot.id], 0
        mov dword [r8 + Rm16HwSlot.enabled], 0
        xor eax, eax
        ret

    cb_detach:
        mov r8d, RM16_RAM_BASE + R16_SW_BPS
        xor ecx, ecx
    .lp:
        cmp dword [r8 + Rm16SwBp.id], 0
        je .nx
        mov rdx, qword [r8 + Rm16SwBp.addr]
        movzx eax, byte [r8 + Rm16SwBp.orig_byte]
        mov byte [rdx], al
        mov dword [r8 + Rm16SwBp.id], 0
        mov dword [r8 + Rm16SwBp.enabled], 0
    .nx:
        add r8, Rm16SwBp.SIZE
        inc ecx
        cmp ecx, RM16_MAX_SW_BP
        jb .lp
        mov r8d, RM16_RAM_BASE + R16_HW_SLOTS
        xor ecx, ecx
    .hw_lp:
        mov dword [r8 + Rm16HwSlot.id], 0
        mov dword [r8 + Rm16HwSlot.enabled], 0
        add r8, Rm16HwSlot.SIZE
        inc ecx
        cmp ecx, RM16_MAX_HW_SLOTS
        jb .hw_lp
        ret

    _find_sw_bp:
        mov r8d, RM16_RAM_BASE + R16_SW_BPS
        xor ecx, ecx
    .lp:
        cmp dword [r8 + Rm16SwBp.id], 0
        je .nx
        cmp qword [r8 + Rm16SwBp.addr], rdi
        je .hit
    .nx:
        add r8, Rm16SwBp.SIZE
        inc ecx
        cmp ecx, RM16_MAX_SW_BP
        jb .lp
        mov eax, -1
        ret
    .hit:
        mov eax, ecx
        ret

    _find_hw_exec_bp:
        mov r8d, RM16_RAM_BASE + R16_HW_SLOTS
        xor ecx, ecx
    .lp:
        cmp dword [r8 + Rm16HwSlot.id], 0
        je .nx
        cmp dword [r8 + Rm16HwSlot.kind], 0
        jne .nx
        cmp qword [r8 + Rm16HwSlot.addr], rdi
        je .hit
    .nx:
        add r8, Rm16HwSlot.SIZE
        inc ecx
        cmp ecx, RM16_MAX_HW_SLOTS
        jb .lp
        mov eax, -1
        ret
    .hit:
        mov eax, ecx
        ret

    // _hw_build_dr7(edi = skip_slot or -1) -> eax (dr7); populates RM16_SAVE_BASE+0x30..0x3C & +0x44
    _hw_build_dr7:
        mov r8d, RM16_RAM_BASE + R16_HW_SLOTS
        mov r9d, RM16_SAVE_BASE
        xor eax, eax                    // dr7 = 0
        xor r10d, r10d                  // slot = 0..3
    .lp:
        mov dword [r9 + 0x30 + r10 * 4], 0
        cmp r10d, edi
        je .nx
        cmp dword [r8 + Rm16HwSlot.id], 0
        je .nx
        cmp dword [r8 + Rm16HwSlot.enabled], 0
        je .nx
        mov edx, dword [r8 + Rm16HwSlot.addr]
        mov dword [r9 + 0x30 + r10 * 4], edx
        // Set L[slot] = 1 << (slot*2), LE = 0x100
        mov ecx, r10d
        shl ecx, 1
        mov edx, 1
        shl edx, cl
        or eax, edx
        or eax, 0x100
        // Set R/W and LEN at bits (16 + slot*4)
        mov ecx, r10d
        shl ecx, 2
        add ecx, 16
        mov edx, dword [r8 + Rm16HwSlot.size_enc]
        shl edx, 2
        or edx, dword [r8 + Rm16HwSlot.kind]
        shl edx, cl
        or eax, edx
    .nx:
        add r8, Rm16HwSlot.SIZE
        inc r10d
        cmp r10d, RM16_MAX_HW_SLOTS
        jb .lp
        mov dword [r9 + 0x44], eax      // saved DR7 for real-mode exit trampoline
        mov r11d, RM16_RAM_BASE
        mov qword [r11 + R16_REGS + R16_DR7], rax
        ret

    // ---- 64-bit Trap Handler Reached from Real-Mode IVT[1]/IVT[3] ----
    rm16_trap64:
        mov rsp, RM16_STUB_STACK
        cld
        mov ebx, RM16_RAM_BASE
        lidt [rbx + R16_IDT64_DESC]

        // Copy saved 16/32-bit real-mode registers from 0x5300 into R16_REGS
        mov r8d, RM16_SAVE_BASE
        mov eax, dword [r8 + 0]
        mov qword [rbx + R16_REGS + R16_RAX], rax
        mov eax, dword [r8 + 4]
        mov qword [rbx + R16_REGS + R16_RBX], rax
        mov eax, dword [r8 + 8]
        mov qword [rbx + R16_REGS + R16_RCX], rax
        mov eax, dword [r8 + 12]
        mov qword [rbx + R16_REGS + R16_RDX], rax
        mov eax, dword [r8 + 16]
        mov qword [rbx + R16_REGS + R16_RSI], rax
        mov eax, dword [r8 + 20]
        mov qword [rbx + R16_REGS + R16_RDI], rax
        mov eax, dword [r8 + 24]
        mov qword [rbx + R16_REGS + R16_RBP], rax
        mov eax, dword [r8 + 28]
        mov qword [rbx + R16_REGS + R16_RSP], rax
        movzx eax, word [r8 + 32]       // IP
        mov qword [rbx + R16_REGS + R16_RIP], rax
        movzx eax, word [r8 + 34]       // CS
        mov qword [rbx + R16_REGS + R16_CS], rax
        movzx eax, word [r8 + 36]       // FLAGS
        and eax, ~0x100                 // clear TF
        mov qword [rbx + R16_REGS + R16_RFLAGS], rax
        movzx eax, word [r8 + 38]       // SS
        mov qword [rbx + R16_REGS + R16_SS], rax
        movzx eax, word [r8 + 40]       // DS
        mov qword [rbx + R16_REGS + R16_DS], rax
        movzx eax, word [r8 + 42]       // ES
        mov qword [rbx + R16_REGS + R16_ES], rax
        mov eax, dword [r8 + 0x40]      // DR6 saved in real mode
        mov qword [rbx + R16_REGS + R16_DR6], rax
        mov r13d, eax                   // preserve DR6
        movzx r12d, word [r8 + 44]      // vec (1=#DB, 3=#BP)

        // Check step-over SW BP completion
        mov eax, dword [rbx + R16_STEP_OVER_BP]
        test eax, eax
        jl .chk_hw_so
        imul rcx, rax, Rm16SwBp.SIZE
        lea r8, [rbx + R16_SW_BPS + rcx]
        cmp dword [r8 + Rm16SwBp.id], 0
        je .so_done
        mov rdx, qword [r8 + Rm16SwBp.addr]
        mov byte [rdx], 0xCC
    .so_done:
        mov dword [rbx + R16_STEP_OVER_BP], -1
        cmp dword [rbx + R16_CONT_AFTER_STEP], 0
        je .report_step
        mov dword [rbx + R16_CONT_AFTER_STEP], 0
        mov edi, -1
        call _hw_build_dr7
        jmp rm16_resume_target

    .chk_hw_so:
        mov eax, dword [rbx + R16_STEP_OVER_HW]
        test eax, eax
        js .classify
        mov dword [rbx + R16_STEP_OVER_HW], -1
        cmp dword [rbx + R16_CONT_AFTER_STEP], 0
        je .report_step
        mov dword [rbx + R16_CONT_AFTER_STEP], 0
        mov edi, -1
        call _hw_build_dr7
        jmp rm16_resume_target
    .report_step:
        mov esi, proto.KDP_STOP_STEP
        xor ecx, ecx
        jmp .enter_mon

    .classify:
        cmp r12d, 3
        je .is_bp
        // Classify #DB using DR6 B0..B3 bits
        test r13d, 0x0F
        jz .db_step
        xor ecx, ecx
    .dr6_lp:
        bt r13d, ecx
        jc .dr6_hit
        inc ecx
        cmp ecx, RM16_MAX_HW_SLOTS
        jb .dr6_lp
    .db_step:
        mov esi, proto.KDP_STOP_STEP
        xor ecx, ecx
        jmp .enter_mon
    .dr6_hit:
        imul rax, rcx, Rm16HwSlot.SIZE
        lea r8, [rbx + R16_HW_SLOTS + rax]
        mov ecx, dword [r8 + Rm16HwSlot.id]
        cmp dword [r8 + Rm16HwSlot.kind], 0
        je .is_hwbp
        mov esi, proto.KDP_STOP_WATCHPOINT
        jmp .enter_mon
    .is_hwbp:
        mov esi, proto.KDP_STOP_HW_BP
        jmp .enter_mon

    .is_bp:
        call _linear_pc
        lea rdi, [rax - 1]              // linear PC - 1
        call _find_sw_bp
        cmp eax, 0
        jl .app_trap
        // Rewind 16-bit IP by 1
        dec qword [rbx + R16_REGS + R16_RIP]
        imul rcx, rax, Rm16SwBp.SIZE
        lea r8, [rbx + R16_SW_BPS + rcx]
        mov ecx, dword [r8 + Rm16SwBp.id]
        mov esi, proto.KDP_STOP_SW_BP
        jmp .enter_mon
    .app_trap:
        call _linear_pc
        mov rcx, rax
        mov esi, proto.KDP_STOP_APP_TRAP

    .enter_mon:
        push rsi
        push rcx
        call _linear_pc
        mov rdx, rax                    // linear PC = (CS<<4) + IP
        pop rcx
        pop rsi
        mov edi, RM16_RAM_BASE + R16_KDP
        mov r8d, 1
        call srv.enter_stop

    rm16_prepare_resume:
        mov ebx, RM16_RAM_BASE
        cmp eax, st.KDP_ACT_STEP
        je .do_step
        cmp eax, st.KDP_ACT_CONTINUE
        je .do_cont
        and qword [rbx + R16_REGS + R16_RFLAGS], ~0x100
        mov edi, -1
        call _hw_build_dr7
        jmp rm16_resume_target

    .do_step:
        call _linear_pc
        mov rdi, rax
        call _find_sw_bp
        cmp eax, 0
        jl .step_chk_hw
        mov dword [rbx + R16_STEP_OVER_BP], eax
        mov dword [rbx + R16_CONT_AFTER_STEP], 0
        imul rcx, rax, Rm16SwBp.SIZE
        lea r8, [rbx + R16_SW_BPS + rcx]
        mov rdx, qword [r8 + Rm16SwBp.addr]
        movzx eax, byte [r8 + Rm16SwBp.orig_byte]
        mov byte [rdx], al
        mov edi, -1
        call _hw_build_dr7
        jmp .step_set_tf
    .step_chk_hw:
        call _linear_pc
        mov rdi, rax
        call _find_hw_exec_bp
        cmp eax, 0
        jl .step_no_bp
        mov dword [rbx + R16_STEP_OVER_HW], eax
        mov dword [rbx + R16_CONT_AFTER_STEP], 0
        mov edi, eax
        call _hw_build_dr7
        jmp .step_set_tf
    .step_no_bp:
        mov edi, -1
        call _hw_build_dr7
    .step_set_tf:
        or qword [rbx + R16_REGS + R16_RFLAGS], 0x100
        jmp rm16_resume_target

    .do_cont:
        call _linear_pc
        mov rdi, rax
        call _find_sw_bp
        cmp eax, 0
        jl .cont_chk_hw
        mov dword [rbx + R16_STEP_OVER_BP], eax
        mov dword [rbx + R16_CONT_AFTER_STEP], 1
        imul rcx, rax, Rm16SwBp.SIZE
        lea r8, [rbx + R16_SW_BPS + rcx]
        mov rdx, qword [r8 + Rm16SwBp.addr]
        movzx eax, byte [r8 + Rm16SwBp.orig_byte]
        mov byte [rdx], al
        mov edi, -1
        call _hw_build_dr7
        or qword [rbx + R16_REGS + R16_RFLAGS], 0x100
        jmp rm16_resume_target
    .cont_chk_hw:
        call _linear_pc
        mov rdi, rax
        call _find_hw_exec_bp
        cmp eax, 0
        jl .cont_no_bp
        mov dword [rbx + R16_STEP_OVER_HW], eax
        mov dword [rbx + R16_CONT_AFTER_STEP], 1
        mov edi, eax
        call _hw_build_dr7
        or qword [rbx + R16_REGS + R16_RFLAGS], 0x100
        jmp rm16_resume_target
    .cont_no_bp:
        and qword [rbx + R16_REGS + R16_RFLAGS], ~0x100
        mov edi, -1
        call _hw_build_dr7

    rm16_resume_target:
        // Copy R16_REGS -> 0x5300 save area for 16-bit restore trampoline
        mov ebx, RM16_RAM_BASE
        mov r8d, RM16_SAVE_BASE
        mov rax, qword [rbx + R16_REGS + R16_RAX]
        mov dword [r8 + 0], eax
        mov rax, qword [rbx + R16_REGS + R16_RBX]
        mov dword [r8 + 4], eax
        mov rax, qword [rbx + R16_REGS + R16_RCX]
        mov dword [r8 + 8], eax
        mov rax, qword [rbx + R16_REGS + R16_RDX]
        mov dword [r8 + 12], eax
        mov rax, qword [rbx + R16_REGS + R16_RSI]
        mov dword [r8 + 16], eax
        mov rax, qword [rbx + R16_REGS + R16_RDI]
        mov dword [r8 + 20], eax
        mov rax, qword [rbx + R16_REGS + R16_RBP]
        mov dword [r8 + 24], eax
        mov rax, qword [rbx + R16_REGS + R16_RSP]
        mov dword [r8 + 28], eax
        mov rax, qword [rbx + R16_REGS + R16_RIP]
        mov word [r8 + 32], ax
        mov rax, qword [rbx + R16_REGS + R16_CS]
        mov word [r8 + 34], ax
        mov rax, qword [rbx + R16_REGS + R16_RFLAGS]
        mov word [r8 + 36], ax
        mov rax, qword [rbx + R16_REGS + R16_SS]
        mov word [r8 + 38], ax
        mov rax, qword [rbx + R16_REGS + R16_DS]
        mov word [r8 + 40], ax
        mov rax, qword [rbx + R16_REGS + R16_ES]
        mov word [r8 + 42], ax
        mov word [r8 + 46], 0

        // Load our 7-entry GDT (with 16-bit PM selectors 0x28/0x30) and jump to 0x5200
        mov eax, RM16_GDT_DESC
        lgdt [rax]
        mov eax, RM16_EXIT_BASE
        jmp rax

    // ---- init_and_run_rm16(rdi=cs16, rsi=ip16, rdx=ss16, rcx=sp16) ----
    init_and_run_rm16:
        mov r12, rdi
        mov r13, rsi
        mov r14, rdx
        mov r15, rcx

        // Zero RM16_RAM_BASE and 64-bit IDT
        mov edi, RM16_RAM_BASE
        xor eax, eax
        mov ecx, R16_RAM_TOTAL >> 3
        rep stosq
        mov edi, RM16_IDT64_BASE
        mov ecx, 4096 >> 3
        rep stosq

        // Mask PIC IRQs so real-mode execution is deterministic
        mov al, 0xFF
        out 0x21, al
        out 0xA1, al

        call com1.init

        // Install 64-bit #GP/#PF gates for fault-safe READ_MEM/WRITE_MEM while in monitor
        mov edi, 13
        lea rsi, [rel isr_pf_gp]
        call _set_idt_gate
        mov edi, 14
        lea rsi, [rel isr_pf_gp]
        call _set_idt_gate

        mov ebx, RM16_RAM_BASE
        mov word  [rbx + R16_IDT64_DESC + 0], 4095
        mov qword [rbx + R16_IDT64_DESC + 2], RM16_IDT64_BASE
        lidt [rbx + R16_IDT64_DESC]
        mov dword [rbx + R16_STEP_OVER_BP], -1
        mov dword [rbx + R16_STEP_OVER_HW], -1

        // Copy 16->32->64 enter trampoline to 0x5000 (256 bytes)
        lea rsi, [rel rm16_enter_bin]
        mov edi, RM16_TRAMP_BASE
        mov ecx, 256
    .cp1:
        movzx eax, byte [rsi]
        mov byte [rdi], al
        inc rsi
        inc rdi
        dec ecx
        jnz .cp1

        // Copy 64->32->16->RM exit trampoline to 0x5200 (288 bytes)
        lea rsi, [rel rm16_exit_bin]
        mov edi, RM16_EXIT_BASE
        mov ecx, 288
    .cp2:
        movzx eax, byte [rsi]
        mov byte [rdi], al
        inc rsi
        inc rdi
        dec ecx
        jnz .cp2

        // Write 7-entry GDT at 0x5110 & GDTR at 0x5100 & RM IDTR at 0x5180 & trap64 ptr at 0x5190
        mov edi, RM16_GDT_DESC
        mov word  [rdi + 0], 55         // 7 * 8 - 1
        mov dword [rdi + 2], RM16_GDT_TABLE
        xor eax, eax
        mov qword [rdi + 0x10], rax                 // 0x00: null
        mov rax, 0x00CF9A000000FFFF
        mov qword [rdi + 0x18], rax                 // 0x08: 32-bit code
        mov rax, 0x00CF92000000FFFF
        mov qword [rdi + 0x20], rax                 // 0x10: 32-bit data
        mov rax, 0x00AF9A000000FFFF
        mov qword [rdi + 0x28], rax                 // 0x18: 64-bit code
        mov rax, 0x00CF92000000FFFF
        mov qword [rdi + 0x30], rax                 // 0x20: 64-bit data
        mov rax, 0x00009A000000FFFF
        mov qword [rdi + 0x38], rax                 // 0x28: 16-bit PM code (base=0, limit=64K)
        mov rax, 0x000092000000FFFF
        mov qword [rdi + 0x40], rax                 // 0x30: 16-bit PM data (base=0, limit=64K)

        mov word  [rdi + 0x80], 0x03FF  // RM IVT limit
        mov dword [rdi + 0x82], 0       // RM IVT base = 0
        lea rax, [rel rm16_trap64]
        mov qword [rdi + 0x90], rax

        // Install real-mode IVT[1] (#DB -> 0x0000:0x5000) and IVT[3] (#BP -> 0x0000:0x5010)
        mov edi, 0x0004
        mov word [rdi + 0], RM16_TRAMP_BASE
        mov word [rdi + 2], 0
        mov edi, 0x000C
        mov word [rdi + 0], RM16_TRAMP_BASE + 0x10
        mov word [rdi + 2], 0

        // Initialize initial 16-bit real-mode context
        mov qword [rbx + R16_REGS + R16_CS], r12
        mov qword [rbx + R16_REGS + R16_DS], r12
        mov qword [rbx + R16_REGS + R16_ES], r12
        mov qword [rbx + R16_REGS + R16_RIP], r13
        mov qword [rbx + R16_REGS + R16_SS], r14
        mov qword [rbx + R16_REGS + R16_RSP], r15
        mov qword [rbx + R16_REGS + R16_RFLAGS], 0x0002

        // Populate KdpStubState (arch_id = KDP_ARCH_X86_16, ptr_bytes = 2, mode_bits = 16)
        lea r8, [rbx + R16_KDP]
        mov qword [r8 + st.KdpStubState.session_gen], 1
        mov dword [r8 + st.KdpStubState.arch_id], proto.KDP_ARCH_X86_16
        mov dword [r8 + st.KdpStubState.ptr_bytes], 2
        mov dword [r8 + st.KdpStubState.mode_bits], 16
        mov dword [r8 + st.KdpStubState.priv_level], 0
        mov dword [r8 + st.KdpStubState.hw_bp_slots], RM16_MAX_HW_SLOTS
        mov dword [r8 + st.KdpStubState.hw_wp_slots], RM16_MAX_HW_SLOTS
        mov dword [r8 + st.KdpStubState.core_reg_count], RM16_CORE_REGS
        mov dword [r8 + st.KdpStubState.core_reg_bytes], RM16_CORE_BYTES
        mov dword [r8 + st.KdpStubState.max_frame], st.KDP_STUB_MAX_FRAME
        mov dword [r8 + st.KdpStubState.online_cores], 1
        mov dword [r8 + st.KdpStubState.ack_mask], 1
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

        // Initial stop at linear PC = (CS<<4) + IP
        call _linear_pc
        mov rdx, rax
        mov edi, RM16_RAM_BASE + R16_KDP
        mov esi, proto.KDP_STOP_INIT
        xor ecx, ecx
        xor r8d, r8d
        call srv.enter_stop
        jmp rm16_prepare_resume
end
end
