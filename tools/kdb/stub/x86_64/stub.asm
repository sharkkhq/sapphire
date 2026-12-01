// tools/kdb/stub/x86_64/stub.asm — x86-64 bare-metal KDP v1 debug stub
// Features:
//   - 64-bit IDT: #DB(1), NMI(2), #BP(3), #UD(6), #DF(8), #GP(13), #PF(14)
//   - Fault-safe memory read/write via #PF/#GP recovery fixup
//   - Reentrancy guard against nested faults inside monitor
//   - DR0-DR3 / DR6 / DR7 hardware execute breakpoints & write/rw watchpoints
//   - Software breakpoints (0xCC INT3) with transparent step-over & RIP-1 normalization
//   - RFLAGS.TF single-step & RFLAGS.RF resume flag for HW execute breakpoints
//   - Full GP + RIP + RFLAGS + CS/SS + DR6/DR7 context save/restore
//   - Optional FXSAVE64/FXRSTOR64 SSE state after CPUID.1:EDX[24] check
//
// Dependencies: tools/kdb/target/kdp/proto.asm, tools/kdb/stub/common/kdp_state.asm,
//               tools/kdb/stub/common/kdp_server.asm, tools/kdb/stub/board/com1.asm
// Regions: text

import "../../target/kdp/proto.asm" as proto
import "../common/kdp_state.asm" as st
import "../common/kdp_server.asm" as srv
import "../board/com1.asm" as com1

if_arch x86
    bits 64
end

// Fixed RAM addresses (within 32 MiB identity-mapped region)
X64_IDT_BASE     = 0x28000          // 256 * 16 = 4096 bytes
X64_RAM_BASE     = 0x30000          // X64StubRam (~6 KiB)
X64_STUB_STACK   = 0x60000          // 32 KiB stub emergency stack

X64_MAX_SW_BP    = 16
X64_MAX_HW_SLOTS = 4
X64_CORE_REGS    = 22
X64_CORE_BYTES   = 176              // 22 * 8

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

struct X64StubRam
    kdp:                 u8[3912]   // +0    KdpStubState (SIZE = 3912)
    _pad_regs:           u8[8]      // +3912 align to 16 (3920)
    regs:                u64[22]    // +3920 RAX..R15, RIP, RFLAGS, CS, SS, DR6, DR7
    _pad_fx:             u8[16]     // +4096 align to 64 (4112 -> wait: 3920+176=4096! Already 64-byte aligned!)
    fxsave_area:         u8[512]    // +4112 (we'll use exact 4096 below)
end

// Exact flat offsets inside X64_RAM_BASE (all 64-byte aligned where needed)
OFF_KDP             = 0             // 3912 bytes (0..3911)
OFF_REGS            = 3920          // 176 bytes  (3920..4095)
OFF_FXSAVE          = 4096          // 512 bytes  (4096..4607, 64-byte aligned!)
OFF_SW_BPS          = 4608          // 16 * 24 = 384 bytes (4608..4991)
OFF_HW_SLOTS        = 4992          // 4 * 24  = 96 bytes  (4992..5087)
OFF_DR7_SHADOW      = 5088          // u64
OFF_NEXT_ID         = 5096          // u32
OFF_FXSAVE_OK       = 5100          // u32 (1 if FXSAVE enabled)
OFF_STEP_OVER_BP    = 5104          // i32 (-1 if none, else sw_bp index)
OFF_CONT_AFTER_STEP = 5108          // u32 (1 if CONTINUE after stepping over SW BP)
OFF_FAULT_ACTIVE    = 5112          // u32 (1 during fault-safe mem access)
OFF_FAULT_OCCURRED  = 5116          // u32 (vector number if faulted)
OFF_FAULT_FIXUP_RIP = 5120          // u64
OFF_FAULT_CR2       = 5128          // u64
OFF_IDT_DESC        = 5136          // 10 bytes (u16 limit + u64 base)
X64_RAM_TOTAL       = 5152

// Register offsets inside OFF_REGS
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

if_arch x86_64
    contract init_and_run
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rbx, rcx, rdx, rsi, rdi, rbp, r8..r15, flags
        stack_max 256
        stack_net 0
    end
end

region text
if_arch x86_64
    // ---- Helper: install 64-bit IDT interrupt gate ----
    // _set_idt_gate(edi=vec, rsi=handler_addr)
    _set_idt_gate:
        mov eax, edi
        shl rax, 4
        add rax, X64_IDT_BASE
        mov rdx, rsi
        mov word  [rax + 0], dx         // offset[15:0]
        mov word  [rax + 2], 0x18       // 64-bit code selector
        mov byte  [rax + 4], 0          // IST = 0
        mov byte  [rax + 5], 0x8E       // P=1, DPL=0, Interrupt Gate (0xE)
        shr rdx, 16
        mov word  [rax + 6], dx         // offset[31:16]
        shr rdx, 16
        mov dword [rax + 8], edx        // offset[63:32]
        mov dword [rax + 12], 0
        ret

    // ---- Arch callbacks for kdp_server ----

    // cb_read_regs(edi=bank, rsi=dst, edx=cap) -> rax (bytes or -KDP_ERR_*)
    cb_read_regs:
        cmp edi, proto.KDP_BANK_CORE
        je .core
        cmp edi, proto.KDP_BANK_FP
        je .fp
        mov rax, -proto.KDP_ERR_BAD_ARGS
        ret
    .core:
        cmp edx, X64_CORE_BYTES
        jb .too_small
        mov r8, X64_RAM_BASE + OFF_REGS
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
        mov r9, X64_RAM_BASE + OFF_FXSAVE_OK
        cmp dword [r9], 0
        je .no_fp
        cmp edx, 512
        jb .too_small
        mov r8, X64_RAM_BASE + OFF_FXSAVE
        mov ecx, 512
    .cp_fp:
        movzx eax, byte [r8]
        mov byte [rsi], al
        inc r8
        inc rsi
        dec ecx
        jnz .cp_fp
        mov eax, 512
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
        jne .bad
        xor ecx, ecx                    // written
        mov r8, X64_RAM_BASE + OFF_REGS
    .lp:
        cmp ecx, edx
        jae .done
        mov eax, dword [rsi + 0]        // reg_idx
        cmp eax, X64_CORE_REGS
        jae .bad
        mov r9, qword [rsi + 8]         // value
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

    // cb_read_mem(rdi=addr, rsi=dst, edx=len, rcx=out_fault) -> eax (bytes read)
    cb_read_mem:
        push rbx
        mov rbx, X64_RAM_BASE
        lea rax, [rel .fault_fixup]
        mov qword [rbx + OFF_FAULT_FIXUP_RIP], rax
        mov dword [rbx + OFF_FAULT_OCCURRED], 0
        mov dword [rbx + OFF_FAULT_ACTIVE], 1
        xor r8d, r8d                    // bytes read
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
        mov rbx, X64_RAM_BASE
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

    // Helper: _rebuild_dr7() -> rebuilds OFF_DR7_SHADOW from HW_SLOTS
    _rebuild_dr7:
        mov r8, X64_RAM_BASE
        mov rax, 0x400                  // bit 10 fixed 1
        lea r9, [r8 + OFF_HW_SLOTS]
        xor ecx, ecx                    // slot 0..3
    .lp:
        cmp dword [r9 + X64HwSlot.id], 0
        je .next
        // Set local enable bit (2 * slot)
        mov r10d, ecx
        shl r10d, 1
        mov r11d, 1
        shl r11, cl
        shl r11, cl                     // 1 << (2*slot)
        or rax, r11
        // Compute RW (2 bits) and LEN (2 bits) at shift 16 + 4*slot
        mov edx, dword [r9 + X64HwSlot.kind]
        xor r10d, r10d                  // RW=00 (exec)
        cmp edx, 2
        jne .chk_rw
        mov r10d, 1                     // RW=01 (write)
        jmp .rw_done
    .chk_rw:
        cmp edx, 3
        jne .rw_done
        mov r10d, 3                     // RW=11 (read/write)
    .rw_done:
        // LEN encoding: 1->00, 2->01, 4->11, 8->10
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
        or r10d, r11d                   // 4-bit (LEN<<2 | RW)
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

    // Helper: _alloc_id() -> eax
    _alloc_id:
        mov r8, X64_RAM_BASE + OFF_NEXT_ID
        mov eax, dword [r8]
        inc eax
        mov dword [r8], eax
        ret

    // cb_bp_set(edi=kind, esi=size, rdx=addr) -> rax (bp_id or -KDP_ERR_*)
    cb_bp_set:
        cmp edi, proto.KDP_BP_SW
        je .sw
        cmp edi, proto.KDP_BP_HW_EXEC
        je .hw
        mov rax, -proto.KDP_ERR_BAD_ARGS
        ret
    .sw:
        mov r8, X64_RAM_BASE + OFF_SW_BPS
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
        // Save original byte & patch 0xCC (fault-safe)
        mov r9, X64_RAM_BASE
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
        mov r8, X64_RAM_BASE + OFF_HW_SLOTS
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
        mov dword [r8 + X64HwSlot.kind], 1      // exec
        mov dword [r8 + X64HwSlot.size], 1      // LEN=00
        mov qword [r8 + X64HwSlot.addr], rdx
        push r8
        call _alloc_id
        pop r8
        mov dword [r8 + X64HwSlot.id], eax
        push rax
        call _rebuild_dr7
        pop rax
        ret

    // cb_bp_clear(edi=bp_id) -> rax (0 or -KDP_ERR_NOT_FOUND)
    cb_bp_clear:
        // Search SW BPs
        mov r8, X64_RAM_BASE + OFF_SW_BPS
        xor ecx, ecx
    .sw_lp:
        cmp dword [r8 + X64SwBp.id], edi
        je .sw_rm
        add r8, X64SwBp.SIZE
        inc ecx
        cmp ecx, X64_MAX_SW_BP
        jb .sw_lp
        // Search HW slots
        mov r8, X64_RAM_BASE + OFF_HW_SLOTS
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

    // cb_wp_set(edi=access, esi=size, rdx=addr) -> rax (wp_id or -KDP_ERR_*)
    cb_wp_set:
        // Validate access: x86 supports write (1) and rw (3); pure read (2) unsupported
        cmp edi, proto.KDP_WP_WRITE
        je .acc_w
        cmp edi, proto.KDP_WP_RW
        je .acc_rw
        mov rax, -proto.KDP_ERR_BAD_ARGS
        ret
    .acc_w:
        mov r10d, 2                     // internal kind=2 (write)
        jmp .chk_sz
    .acc_rw:
        mov r10d, 3                     // internal kind=3 (rw)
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
        mov r8, X64_RAM_BASE + OFF_HW_SLOTS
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

    // cb_wp_clear(edi=wp_id) -> rax (0 or -KDP_ERR_NOT_FOUND)
    cb_wp_clear:
        jmp cb_bp_clear

    // cb_detach() -> remove all SW & HW BPs/WPs
    cb_detach:
        mov r8, X64_RAM_BASE + OFF_SW_BPS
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
        mov r8, X64_RAM_BASE + OFF_HW_SLOTS
        xor ecx, ecx
    .hw_lp:
        mov dword [r8 + X64HwSlot.id], 0
        add r8, X64HwSlot.SIZE
        inc ecx
        cmp ecx, X64_MAX_HW_SLOTS
        jb .hw_lp
        call _rebuild_dr7
        ret

    // ---- Helper: find active SW BP by address ----
    // _find_sw_bp(rdi=addr) -> eax (index 0..15, or -1)
    _find_sw_bp:
        mov r8, X64_RAM_BASE + OFF_SW_BPS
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

    // ---- Exception Entry Stubs ----
    // Convention into common_trap:
    //   Stack: [saved_r12(+0), err(+8), RIP(+16), CS(+24), RFLAGS(+32), RSP(+40), SS(+48)]
    //   r12d = exception vector number
    isr_db:
        sub rsp, 8                      // dummy error code
        push r12
        mov r12d, 1                     // vector #DB
        jmp common_trap

    isr_nmi:
        sub rsp, 8
        push r12
        mov r12d, 2                     // vector NMI
        jmp common_trap

    isr_bp:
        sub rsp, 8
        push r12
        mov r12d, 3                     // vector #BP
        jmp common_trap

    isr_ud:
        sub rsp, 8
        push r12
        mov r12d, 6                     // vector #UD
        jmp common_trap

    isr_df:
        push r12
        mov r12d, 8                     // vector #DF (has error code)
        jmp common_trap

    isr_gp:
        // Fast fault-safe memory access recovery check
        push rax
        mov rax, X64_RAM_BASE
        cmp dword [rax + OFF_FAULT_ACTIVE], 0
        je .gp_normal
        mov dword [rax + OFF_FAULT_OCCURRED], 13
        mov rax, qword [rax + OFF_FAULT_FIXUP_RIP]
        mov qword [rsp + 16], rax       // overwrite saved RIP
        pop rax
        add rsp, 8                      // pop error code
        iretq
    .gp_normal:
        pop rax
        push r12
        mov r12d, 13
        jmp common_trap

    isr_pf:
        // Fast fault-safe memory access recovery check
        push rax
        mov rax, X64_RAM_BASE
        cmp dword [rax + OFF_FAULT_ACTIVE], 0
        je .pf_normal
        push rdx
        mov dword [rax + OFF_FAULT_OCCURRED], 14
        mov rdx, cr2
        mov qword [rax + OFF_FAULT_CR2], rdx
        mov rdx, qword [rax + OFF_FAULT_FIXUP_RIP]
        mov qword [rsp + 24], rdx       // rsp+0=rdx, +8=rax, +16=err, +24=RIP
        pop rdx
        pop rax
        add rsp, 8
        iretq
    .pf_normal:
        pop rax
        push r12
        mov r12d, 14
        jmp common_trap

    // ---- Common Trap Save/Dispatch/Restore ----
    common_trap:
        // Stack: [saved_r12(+0), err(+8), RIP(+16), CS(+24), RFLAGS(+32), RSP(+40), SS(+48)]
        // Check reentrancy guard before touching saved target registers!
        push rax
        mov rax, X64_RAM_BASE
        cmp dword [rax + OFF_KDP + st.KdpStubState.in_monitor], 0
        je .save_ctx
        inc dword [rax + OFF_KDP + st.KdpStubState.reentry_count]
        pop rax
        pop r12
        add rsp, 8
        iretq

    .save_ctx:
        // Save target RBX first so we can use RBX as scratch for popping RAX & R12
        mov qword [rax + OFF_REGS + REG_RBX], rbx
        pop rbx
        mov qword [rax + OFF_REGS + REG_RAX], rbx
        pop rbx
        mov qword [rax + OFF_REGS + REG_R12], rbx
        mov qword [rax + OFF_REGS + REG_RCX], rcx
        mov qword [rax + OFF_REGS + REG_RDX], rdx
        mov qword [rax + OFF_REGS + REG_RSI], rsi
        mov qword [rax + OFF_REGS + REG_RDI], rdi
        mov qword [rax + OFF_REGS + REG_RBP], rbp
        mov qword [rax + OFF_REGS + REG_R8],  r8
        mov qword [rax + OFF_REGS + REG_R9],  r9
        mov qword [rax + OFF_REGS + REG_R10], r10
        mov qword [rax + OFF_REGS + REG_R11], r11
        mov qword [rax + OFF_REGS + REG_R13], r13
        mov qword [rax + OFF_REGS + REG_R14], r14
        mov qword [rax + OFF_REGS + REG_R15], r15

        // Save err and hardware exception frame (now stack is [err(+0), RIP(+8), CS(+16), RFLAGS(+24), RSP(+32), SS(+40)])
        mov r13, qword [rsp + 0]        // err
        mov rdx, qword [rsp + 8]        // RIP
        mov qword [rax + OFF_REGS + REG_RIP], rdx
        mov rdx, qword [rsp + 16]       // CS
        mov qword [rax + OFF_REGS + REG_CS], rdx
        mov rdx, qword [rsp + 24]       // RFLAGS
        mov qword [rax + OFF_REGS + REG_RFLAGS], rdx
        mov rdx, qword [rsp + 32]       // RSP
        mov qword [rax + OFF_REGS + REG_RSP], rdx
        mov rdx, qword [rsp + 40]       // SS
        mov qword [rax + OFF_REGS + REG_SS], rdx

        // Save DR6 & DR7, then disable DR7 and clear DR6 while in monitor
        mov rdx, dr6
        mov qword [rax + OFF_REGS + REG_DR6], rdx
        mov rdx, dr7
        mov qword [rax + OFF_REGS + REG_DR7], rdx
        mov rdx, 0x400
        mov dr7, rdx
        mov rdx, 0xFFFF0FF0
        mov dr6, rdx

        // Optional FXSAVE64
        cmp dword [rax + OFF_FXSAVE_OK], 0
        je .no_fx_save
        fxsave64 [rax + OFF_FXSAVE]
    .no_fx_save:
        // Switch to stub emergency stack
        mov rsp, X64_STUB_STACK
        cld

        mov rbx, X64_RAM_BASE
        // Clear TF in saved RFLAGS
        and qword [rbx + OFF_REGS + REG_RFLAGS], ~0x100

        // Check if we were stepping over an active SW BP
        mov eax, dword [rbx + OFF_STEP_OVER_BP]
        cmp eax, 0
        jl .classify
        // Re-insert 0xCC for the SW BP we stepped over
        imul rcx, rax, X64SwBp.SIZE
        lea r8, [rbx + OFF_SW_BPS + rcx]
        cmp dword [r8 + X64SwBp.id], 0
        je .step_over_done
        mov rdx, qword [r8 + X64SwBp.addr]
        mov byte [rdx], 0xCC
    .step_over_done:
        mov dword [rbx + OFF_STEP_OVER_BP], -1
        cmp dword [rbx + OFF_CONT_AFTER_STEP], 0
        je .report_step
        mov dword [rbx + OFF_CONT_AFTER_STEP], 0
        jmp restore_and_iretq
    .report_step:
        mov esi, proto.KDP_STOP_STEP
        xor ecx, ecx
        jmp .enter_mon

    .classify:
        cmp r12d, 3                     // #BP
        je .is_bp
        cmp r12d, 1                     // #DB
        je .is_db
        cmp r12d, 2                     // NMI
        je .is_nmi
        // Other fault (#UD, #DF, #GP, #PF)
        mov esi, proto.KDP_STOP_FAULT
        mov rcx, r12
        jmp .enter_mon

    .is_nmi:
        mov esi, proto.KDP_STOP_HALT
        xor ecx, ecx
        jmp .enter_mon

    .is_bp:
        mov rdi, qword [rbx + OFF_REGS + REG_RIP]
        dec rdi
        call _find_sw_bp
        cmp eax, 0
        jl .app_trap
        // Owned SW BP: rewind RIP by 1
        mov qword [rbx + OFF_REGS + REG_RIP], rdi
        imul rcx, rax, X64SwBp.SIZE
        lea r8, [rbx + OFF_SW_BPS + rcx]
        mov ecx, dword [r8 + X64SwBp.id]
        mov esi, proto.KDP_STOP_SW_BP
        jmp .enter_mon
    .app_trap:
        mov esi, proto.KDP_STOP_APP_TRAP
        mov rcx, qword [rbx + OFF_REGS + REG_RIP]
        jmp .enter_mon

    .is_db:
        mov rdx, qword [rbx + OFF_REGS + REG_DR6]
        // Check B0..B3 against active HW slots
        xor ecx, ecx
        lea r8, [rbx + OFF_HW_SLOTS]
    .db_chk:
        bt rdx, rcx
        jnc .db_nx
        cmp dword [r8 + X64HwSlot.id], 0
        je .db_nx
        cmp dword [r8 + X64HwSlot.kind], 1
        jne .is_wp
        // HW execute BP: set RF (bit 16) so resuming advances past it
        or qword [rbx + OFF_REGS + REG_RFLAGS], 0x10000
        mov esi, proto.KDP_STOP_HW_BP
        mov ecx, dword [r8 + X64HwSlot.id]
        jmp .enter_mon
    .is_wp:
        mov esi, proto.KDP_STOP_WATCHPOINT
        mov rcx, qword [r8 + X64HwSlot.addr]
        jmp .enter_mon
    .db_nx:
        add r8, X64HwSlot.SIZE
        inc ecx
        cmp ecx, X64_MAX_HW_SLOTS
        jb .db_chk
        // Single-step BS (bit 14)?
        test rdx, 0x4000
        jz .db_other
        mov esi, proto.KDP_STOP_STEP
        xor ecx, ecx
        jmp .enter_mon
    .db_other:
        mov esi, proto.KDP_STOP_APP_TRAP
        mov rcx, rdx

    .enter_mon:
        // enter_stop(state, reason=esi, pc=rdx, detail=rcx, send_notify=1)
        mov rdi, X64_RAM_BASE + OFF_KDP
        mov rdx, qword [rbx + OFF_REGS + REG_RIP]
        mov r8d, 1
        call srv.enter_stop

    prepare_resume:
        // eax = KDP_ACT_STEP(1) | KDP_ACT_CONTINUE(2) | KDP_ACT_DETACH(3)
        mov rbx, X64_RAM_BASE
        cmp eax, st.KDP_ACT_STEP
        je .do_step
        cmp eax, st.KDP_ACT_CONTINUE
        je .do_cont
        // DETACH: clear TF and resume
        and qword [rbx + OFF_REGS + REG_RFLAGS], ~0x100
        jmp restore_and_iretq

    .do_step:
        // If RIP is at an active SW BP, temporarily restore orig byte
        mov rdi, qword [rbx + OFF_REGS + REG_RIP]
        call _find_sw_bp
        cmp eax, 0
        jl .step_no_bp
        mov dword [rbx + OFF_STEP_OVER_BP], eax
        mov dword [rbx + OFF_CONT_AFTER_STEP], 0
        imul rcx, rax, X64SwBp.SIZE
        lea r8, [rbx + OFF_SW_BPS + rcx]
        mov rdx, qword [r8 + X64SwBp.addr]
        movzx eax, byte [r8 + X64SwBp.orig_byte]
        mov byte [rdx], al
    .step_no_bp:
        or qword [rbx + OFF_REGS + REG_RFLAGS], 0x100
        jmp restore_and_iretq

    .do_cont:
        // If RIP is at an active SW BP, step over it once then auto-continue
        mov rdi, qword [rbx + OFF_REGS + REG_RIP]
        call _find_sw_bp
        cmp eax, 0
        jl .cont_no_bp
        mov dword [rbx + OFF_STEP_OVER_BP], eax
        mov dword [rbx + OFF_CONT_AFTER_STEP], 1
        imul rcx, rax, X64SwBp.SIZE
        lea r8, [rbx + OFF_SW_BPS + rcx]
        mov rdx, qword [r8 + X64SwBp.addr]
        movzx eax, byte [r8 + X64SwBp.orig_byte]
        mov byte [rdx], al
        or qword [rbx + OFF_REGS + REG_RFLAGS], 0x100
        jmp restore_and_iretq
    .cont_no_bp:
        and qword [rbx + OFF_REGS + REG_RFLAGS], ~0x100
        jmp restore_and_iretq

    restore_and_iretq:
        mov rbx, X64_RAM_BASE
        // Optional FXRSTOR64
        cmp dword [rbx + OFF_FXSAVE_OK], 0
        je .no_fx_rst
        fxrstor64 [rbx + OFF_FXSAVE]
    .no_fx_rst:
        // Program DR0..DR3 and DR7 (skip DR7 if stepping over SW BP)
        cmp dword [rbx + OFF_STEP_OVER_BP], 0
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
        mov rax, 0xFFFF0FF0
        mov dr6, rax
        mov rax, qword [rbx + OFF_DR7_SHADOW]
        mov dr7, rax
    .skip_dr:
        // Build IRETQ frame on stub stack: [RIP, CS, RFLAGS, RSP, SS]
        mov rsp, X64_STUB_STACK
        mov rax, qword [rbx + OFF_REGS + REG_SS]
        push rax
        mov rax, qword [rbx + OFF_REGS + REG_RSP]
        push rax
        mov rax, qword [rbx + OFF_REGS + REG_RFLAGS]
        push rax
        mov rax, qword [rbx + OFF_REGS + REG_CS]
        push rax
        mov rax, qword [rbx + OFF_REGS + REG_RIP]
        push rax

        // Restore all GP registers
        mov rax, qword [rbx + OFF_REGS + REG_RAX]
        mov rcx, qword [rbx + OFF_REGS + REG_RCX]
        mov rdx, qword [rbx + OFF_REGS + REG_RDX]
        mov rsi, qword [rbx + OFF_REGS + REG_RSI]
        mov rdi, qword [rbx + OFF_REGS + REG_RDI]
        mov rbp, qword [rbx + OFF_REGS + REG_RBP]
        mov r8,  qword [rbx + OFF_REGS + REG_R8]
        mov r9,  qword [rbx + OFF_REGS + REG_R9]
        mov r10, qword [rbx + OFF_REGS + REG_R10]
        mov r11, qword [rbx + OFF_REGS + REG_R11]
        mov r12, qword [rbx + OFF_REGS + REG_R12]
        mov r13, qword [rbx + OFF_REGS + REG_R13]
        mov r14, qword [rbx + OFF_REGS + REG_R14]
        mov r15, qword [rbx + OFF_REGS + REG_R15]
        mov rbx, qword [rbx + OFF_REGS + REG_RBX]
        iretq

    // ---- init_and_run(rdi=payload_entry, rsi=payload_stack) ----
    init_and_run:
        mov r12, rdi                    // payload_entry
        mov r13, rsi                    // payload_stack

        // Zero X64StubRam and IDT
        mov rdi, X64_RAM_BASE
        xor eax, eax
        mov ecx, X64_RAM_TOTAL >> 3
        rep stosq
        mov rdi, X64_IDT_BASE
        mov ecx, 4096 >> 3
        rep stosq

        // Mask legacy 8259 PIC IRQs (0x21 master, 0xA1 slave) so PIT IRQ0 cannot alias vector 0x08
        mov al, 0xFF
        out 0x21, al
        out 0xA1, al

        // Initialize COM1 UART
        call com1.init

        // Check CPUID.1:EDX[24] (FXSR) and enable CR4.OSFXSR (bit 9)
        // Note: CPUID clobbers EAX, EBX, ECX, EDX!
        mov eax, 1
        cpuid
        mov rbx, X64_RAM_BASE
        mov dword [rbx + OFF_STEP_OVER_BP], -1
        mov qword [rbx + OFF_DR7_SHADOW], 0x400
        test edx, 0x01000000
        jz .no_fxsr
        mov rax, cr4
        or rax, 0x200                   // CR4.OSFXSR
        mov cr4, rax
        mov dword [rbx + OFF_FXSAVE_OK], 1
        fxsave64 [rbx + OFF_FXSAVE]
    .no_fxsr:
        // Install IDT gates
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

        // Load IDT
        mov word  [rbx + OFF_IDT_DESC + 0], 4095
        mov qword [rbx + OFF_IDT_DESC + 2], X64_IDT_BASE
        lidt [rbx + OFF_IDT_DESC]

        // Clear DR7/DR6
        mov rax, 0x400
        mov dr7, rax
        mov rax, 0xFFFF0FF0
        mov dr6, rax

        // Populate KdpStubState
        lea r8, [rbx + OFF_KDP]
        mov qword [r8 + st.KdpStubState.session_gen], 1
        mov dword [r8 + st.KdpStubState.arch_id], proto.KDP_ARCH_X86_64
        mov dword [r8 + st.KdpStubState.priv_level], 0
        mov dword [r8 + st.KdpStubState.hw_bp_slots], X64_MAX_HW_SLOTS
        mov dword [r8 + st.KdpStubState.hw_wp_slots], X64_MAX_HW_SLOTS
        mov dword [r8 + st.KdpStubState.core_reg_count], X64_CORE_REGS
        mov dword [r8 + st.KdpStubState.core_reg_bytes], X64_CORE_BYTES
        mov eax, dword [rbx + OFF_FXSAVE_OK]
        mov dword [r8 + st.KdpStubState.fp_simd_cap], eax
        test eax, eax
        jz .fp_sz_zero
        mov dword [r8 + st.KdpStubState.fp_reg_bytes], 512
    .fp_sz_zero:
        mov dword [r8 + st.KdpStubState.max_frame], st.KDP_STUB_MAX_FRAME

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

        // Initialize initial payload register context (IF=0 for deterministic bare-metal execution)
        mov qword [rbx + OFF_REGS + REG_RIP], r12
        mov qword [rbx + OFF_REGS + REG_RSP], r13
        mov qword [rbx + OFF_REGS + REG_RFLAGS], 0x002
        mov qword [rbx + OFF_REGS + REG_CS], 0x18
        mov qword [rbx + OFF_REGS + REG_SS], 0x20
        mov qword [rbx + OFF_REGS + REG_DR6], 0xFFFF0FF0
        mov qword [rbx + OFF_REGS + REG_DR7], 0x400

        // Enter initial stop (send_notify=0 so we wait cleanly for host HELLO)
        mov rdi, X64_RAM_BASE + OFF_KDP
        mov esi, proto.KDP_STOP_INIT
        mov rdx, r12
        xor ecx, ecx
        xor r8d, r8d
        call srv.enter_stop
        jmp prepare_resume
end
end
