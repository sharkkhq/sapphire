// std/gpu/amd/pm4.asm — Layer 1: Freestanding AMD GFX10+ PM4 Type-3 Packet Emitter (x86-64)
// Dependencies: Layer 0 (std/gpu/amd/pm4_regs.asm, std/gpu/amd/gfx10_regs.asm).
// Zero OS/kernel dependencies, zero hidden allocations, 0 bytes emitted on import.
// All emitters validate capacity atomically before writing (never emit partial packets).
// All routines are contract-verified by kyogre advise --contracts.

import "pm4_regs.asm" as apm4r
import "gfx10_regs.asm" as ag10r

if_arch x86
    bits 64
end

// Caller-owned AMD PM4 command stream state (24 bytes)
struct AmdPm4Stream
    base:   u64                 // +0  pointer to caller u32[] command buffer
    dwords: u64                 // +8  dwords written so far
    cap:    u64                 // +16 capacity in dwords
end
assert AmdPm4Stream.SIZE == 24
assert AmdPm4Stream.dwords == 8
assert AmdPm4Stream.cap == 16

if_arch x86_64

// ============================================================================
// Machine-Checkable Contracts (x86-64 SysV AMD64)
// ============================================================================

contract amd_pm4_init
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_len_bytes
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_pkt3_hdr
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_emit_nop
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, r8, r9, flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_emit_pad_align
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, r8, r9, flags
    stack_max 16
    stack_net 0
end

contract amd_pm4_emit_set_sh_reg1
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, r8, r9, r10, flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_emit_set_sh_regs
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, r8, r9, r10, r11, flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_emit_set_context_reg1
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  r8, r9, r10, flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_emit_set_uconfig_reg1
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  r8, r9, r10, flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_emit_set_uconfig_reg_idx1
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, r8, r9, r10, flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_emit_write_data32
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, r8, r9, r10, flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_emit_write_data64
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, r8, r9, r10, flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_emit_release_mem
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  r10, r11, flags
    stack_max 16
    stack_net 0
end

contract amd_pm4_emit_acquire_mem
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  r8, r9, r10, flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_emit_event_write
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, r8, r9, r10, flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_emit_dispatch_direct
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  r9, r10, r11, flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_emit_context_control
    inputs    rdi
    outputs   rax
    clobbers  r8, r9, r10, flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_emit_clear_state
    inputs    rdi
    outputs   rax
    clobbers  r8, r9, r10, flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_emit_draw_auto
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  r8, r9, r10, flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_emit_draw_index2
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  r9, r10, r11, flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_emit_dma_fill32
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract amd_pm4_emit_draw_index2_only
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  r8, r9, r10, flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_emit_pfp_sync_me
    inputs    rdi
    outputs   rax
    clobbers  r8, r9, r10, flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_emit_index_base
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  r8, r9, r10, flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_emit_set_base
    inputs    rdi, rsi
    outputs   rax
    clobbers  r8, r9, r10, flags
    stack_max 0
    stack_net 0
end

contract amd_pm4_emit_draw_index_indirect
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  r8, r9, r10, flags
    stack_max 0
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// amd_pm4_init(rdi=AmdPm4Stream*, rsi=u32* buf, rdx=cap_dwords) -> rax=stream (or 0 if null)
amd_pm4_init:
    test rdi, rdi
    jz .null
    test rsi, rsi
    jz .null
    mov [rdi + AmdPm4Stream.base], rsi
    xor eax, eax
    mov [rdi + AmdPm4Stream.dwords], rax
    mov [rdi + AmdPm4Stream.cap], rdx
    mov rax, rdi
    ret
.null:
    xor eax, eax
    ret

// amd_pm4_len_bytes(rdi=AmdPm4Stream*) -> rax=dwords*4 (0 if null)
amd_pm4_len_bytes:
    test rdi, rdi
    jz .zero
    mov rax, [rdi + AmdPm4Stream.dwords]
    shl rax, 2
    ret
.zero:
    xor eax, eax
    ret

// amd_pm4_pkt3_hdr(edi=op, esi=payload_cnt, edx=shader_type) -> eax=Type-3 header
// payload_cnt == 0 encodes count=0x3fff (header-only PKT3_NOP); otherwise count=(payload_cnt-1)&0x3fff.
amd_pm4_pkt3_hdr:
    mov eax, 0x3fff
    test esi, esi
    jz .have_cnt
    lea eax, [esi - 1]
    and eax, 0x3fff
.have_cnt:
    shl eax, apm4r.PM4_COUNT_SHIFT
    or eax, 3 << apm4r.PM4_TYPE3_SHIFT
    mov ecx, edi
    and ecx, 0xff
    shl ecx, apm4r.PM4_OPCODE_SHIFT
    or eax, ecx
    mov ecx, edx
    and ecx, 1
    shl ecx, apm4r.PM4_SHADER_TYPE_SHIFT
    or eax, ecx
    ret

// amd_pm4_emit_nop(rdi=stream, esi=total_dwords) -> rax=1 ok / 0 fail
// total_dwords == 0 is a no-op (returns 1).
// total_dwords == 1 emits header-only PM4_PKT3_NOP_PAD (0xffff1000).
// total_dwords >= 2 emits PKT3_NOP with (total_dwords - 1) zero payload dwords (max 16384 total).
amd_pm4_emit_nop:
    test rdi, rdi
    jz .fail
    mov r8d, esi
    test r8d, r8d
    jz .ok
    cmp r8d, 16384
    ja .fail
    mov r9, [rdi + AmdPm4Stream.dwords]
    mov rax, r9
    add rax, r8
    jc .fail
    cmp rax, [rdi + AmdPm4Stream.cap]
    ja .fail
    mov rcx, [rdi + AmdPm4Stream.base]
    test rcx, rcx
    jz .fail
    lea rcx, [rcx + r9 * 4]
    cmp r8d, 1
    jne .multi
    mov edx, apm4r.PM4_PKT3_NOP_PAD
    mov [rcx], edx
    mov [rdi + AmdPm4Stream.dwords], rax
    jmp .ok
.multi:
    // Header: type=3, count=(total_dwords - 2), op=PKT3_NOP
    lea edx, [r8d - 2]
    shl edx, apm4r.PM4_COUNT_SHIFT
    or edx, (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_NOP << apm4r.PM4_OPCODE_SHIFT)
    mov [rcx], edx
    lea edx, [r8d - 1]
    add rcx, 4
    xor r9d, r9d
.zlp:
    mov [rcx], r9d
    add rcx, 4
    sub edx, 1
    jnz .zlp
    mov [rdi + AmdPm4Stream.dwords], rax
.ok:
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

// amd_pm4_emit_pad_align(rdi=stream, esi=align_dwords) -> rax=1 ok / 0 fail
// Pads stream length up to a power-of-two multiple of align_dwords (1..16384).
amd_pm4_emit_pad_align:
    frame save align 16
        test rdi, rdi
        jz .fail
        mov r8d, esi
        test r8d, r8d
        jz .fail
        cmp r8d, 16384
        ja .fail
        lea r9d, [r8d - 1]
        test r8d, r9d
        jnz .fail
        mov rax, [rdi + AmdPm4Stream.dwords]
        and eax, r9d
        jz .ok
        sub r8d, eax
        mov esi, r8d
        call amd_pm4_emit_nop
        jmp .done
    .ok:
        mov eax, 1
        jmp .done
    .fail:
        xor eax, eax
    .done:
    end
    ret

// amd_pm4_emit_set_sh_reg1(rdi=stream, esi=reg_byte_off, edx=val, ecx=shader_type) -> rax=1 ok / 0 fail
amd_pm4_emit_set_sh_reg1:
    test rdi, rdi
    jz .fail
    cmp esi, apm4r.SI_SH_REG_OFFSET
    jb .fail
    test esi, 3
    jnz .fail
    mov r8, [rdi + AmdPm4Stream.dwords]
    lea r9, [r8 + 3]
    cmp r9, [rdi + AmdPm4Stream.cap]
    ja .fail
    mov r10, [rdi + AmdPm4Stream.base]
    test r10, r10
    jz .fail
    lea r10, [r10 + r8 * 4]
    // Header: PKT3(PKT3_SET_SH_REG, 1, shader_type) -> count=1 (2 payload dwords: reg_off + val)
    and ecx, 1
    shl ecx, apm4r.PM4_SHADER_TYPE_SHIFT
    or ecx, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
    mov [r10], ecx
    mov eax, esi
    sub eax, apm4r.SI_SH_REG_OFFSET
    shr eax, 2
    mov [r10 + 4], eax
    mov [r10 + 8], edx
    mov [rdi + AmdPm4Stream.dwords], r9
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

// amd_pm4_emit_set_sh_regs(rdi=stream, esi=reg_byte_off, rdx=u32* vals, ecx=count, r8d=shader_type) -> rax=1 ok / 0 fail
amd_pm4_emit_set_sh_regs:
    test rdi, rdi
    jz .fail
    test rdx, rdx
    jz .fail
    mov r9d, ecx
    test r9d, r9d
    jz .fail
    cmp r9d, 16382
    ja .fail
    cmp esi, apm4r.SI_SH_REG_OFFSET
    jb .fail
    test esi, 3
    jnz .fail
    mov r10, [rdi + AmdPm4Stream.dwords]
    lea r11, [r10 + r9 + 2]
    cmp r11, [rdi + AmdPm4Stream.cap]
    ja .fail
    mov rax, [rdi + AmdPm4Stream.base]
    test rax, rax
    jz .fail
    lea rax, [rax + r10 * 4]
    // Header: count = (1 + count) - 1 = count
    mov ecx, r9d
    shl ecx, apm4r.PM4_COUNT_SHIFT
    and r8d, 1
    shl r8d, apm4r.PM4_SHADER_TYPE_SHIFT
    or ecx, r8d
    or ecx, (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
    mov [rax], ecx
    mov ecx, esi
    sub ecx, apm4r.SI_SH_REG_OFFSET
    shr ecx, 2
    mov [rax + 4], ecx
    add rax, 8
    xor r10d, r10d
.lp:
    mov ecx, [rdx + r10 * 4]
    mov [rax + r10 * 4], ecx
    add r10d, 1
    cmp r10d, r9d
    jb .lp
    mov [rdi + AmdPm4Stream.dwords], r11
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

// amd_pm4_emit_set_context_reg1(rdi=stream, esi=reg_byte_off, edx=val) -> rax=1 ok / 0 fail
amd_pm4_emit_set_context_reg1:
    test rdi, rdi
    jz .fail
    cmp esi, apm4r.SI_CONTEXT_REG_OFFSET
    jb .fail
    test esi, 3
    jnz .fail
    mov r8, [rdi + AmdPm4Stream.dwords]
    lea r9, [r8 + 3]
    cmp r9, [rdi + AmdPm4Stream.cap]
    ja .fail
    mov r10, [rdi + AmdPm4Stream.base]
    test r10, r10
    jz .fail
    lea r10, [r10 + r8 * 4]
    mov eax, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)
    mov [r10], eax
    mov eax, esi
    sub eax, apm4r.SI_CONTEXT_REG_OFFSET
    shr eax, 2
    mov [r10 + 4], eax
    mov [r10 + 8], edx
    mov [rdi + AmdPm4Stream.dwords], r9
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

// amd_pm4_emit_set_uconfig_reg1(rdi=stream, esi=reg_byte_off, edx=val) -> rax=1 ok / 0 fail
amd_pm4_emit_set_uconfig_reg1:
    test rdi, rdi
    jz .fail
    cmp esi, apm4r.CIK_UCONFIG_REG_OFFSET
    jb .fail
    test esi, 3
    jnz .fail
    mov r8, [rdi + AmdPm4Stream.dwords]
    lea r9, [r8 + 3]
    cmp r9, [rdi + AmdPm4Stream.cap]
    ja .fail
    mov r10, [rdi + AmdPm4Stream.base]
    test r10, r10
    jz .fail
    lea r10, [r10 + r8 * 4]
    mov eax, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_UCONFIG_REG << apm4r.PM4_OPCODE_SHIFT)
    mov [r10], eax
    mov eax, esi
    sub eax, apm4r.CIK_UCONFIG_REG_OFFSET
    shr eax, 2
    mov [r10 + 4], eax
    mov [r10 + 8], edx
    mov [rdi + AmdPm4Stream.dwords], r9
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

// amd_pm4_emit_set_uconfig_reg_idx1(rdi=stream, esi=reg_byte_off, edx=val, ecx=index) -> rax=1 ok / 0 fail
amd_pm4_emit_set_uconfig_reg_idx1:
    test rdi, rdi
    jz .fail
    cmp esi, apm4r.CIK_UCONFIG_REG_OFFSET
    jb .fail
    test esi, 3
    jnz .fail
    mov r8, [rdi + AmdPm4Stream.dwords]
    lea r9, [r8 + 3]
    cmp r9, [rdi + AmdPm4Stream.cap]
    ja .fail
    mov r10, [rdi + AmdPm4Stream.base]
    test r10, r10
    jz .fail
    lea r10, [r10 + r8 * 4]
    mov eax, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_UCONFIG_REG_INDEX << apm4r.PM4_OPCODE_SHIFT)
    mov [r10], eax
    mov eax, esi
    sub eax, apm4r.CIK_UCONFIG_REG_OFFSET
    shr eax, 2
    and ecx, 0xf
    shl ecx, 28
    or eax, ecx
    mov [r10 + 4], eax
    mov [r10 + 8], edx
    mov [rdi + AmdPm4Stream.dwords], r9
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

// amd_pm4_emit_write_data32(rdi=stream, rsi=gpu_va, edx=val32, ecx=shader_type) -> rax=1 ok / 0 fail
// Emits 5-dword PKT3_WRITE_DATA (DST_SEL=MEMORY(5) | WR_CONFIRM, ME engine).
amd_pm4_emit_write_data32:
    test rdi, rdi
    jz .fail
    test rsi, 3
    jnz .fail
    mov r8, [rdi + AmdPm4Stream.dwords]
    lea r9, [r8 + 5]
    cmp r9, [rdi + AmdPm4Stream.cap]
    ja .fail
    mov r10, [rdi + AmdPm4Stream.base]
    test r10, r10
    jz .fail
    lea r10, [r10 + r8 * 4]
    and ecx, 1
    shl ecx, apm4r.PM4_SHADER_TYPE_SHIFT
    or ecx, (3 << apm4r.PM4_TYPE3_SHIFT) | (3 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_WRITE_DATA << apm4r.PM4_OPCODE_SHIFT)
    mov [r10], ecx
    mov eax, (apm4r.WRITE_DATA_DST_MEM_ASYNC << apm4r.WRITE_DATA_DST_SEL_SHIFT) | apm4r.WRITE_DATA_WR_CONFIRM | apm4r.WRITE_DATA_ENGINE_ME
    mov [r10 + 4], eax
    mov [r10 + 8], esi
    mov rax, rsi
    shr rax, 32
    mov [r10 + 12], eax
    mov [r10 + 16], edx
    mov [rdi + AmdPm4Stream.dwords], r9
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

// amd_pm4_emit_write_data64(rdi=stream, rsi=gpu_va, rdx=val64, ecx=shader_type) -> rax=1 ok / 0 fail
// Emits 6-dword PKT3_WRITE_DATA (DST_SEL=MEMORY(5) | WR_CONFIRM, ME engine).
amd_pm4_emit_write_data64:
    test rdi, rdi
    jz .fail
    test rsi, 3
    jnz .fail
    mov r8, [rdi + AmdPm4Stream.dwords]
    lea r9, [r8 + 6]
    cmp r9, [rdi + AmdPm4Stream.cap]
    ja .fail
    mov r10, [rdi + AmdPm4Stream.base]
    test r10, r10
    jz .fail
    lea r10, [r10 + r8 * 4]
    and ecx, 1
    shl ecx, apm4r.PM4_SHADER_TYPE_SHIFT
    or ecx, (3 << apm4r.PM4_TYPE3_SHIFT) | (4 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_WRITE_DATA << apm4r.PM4_OPCODE_SHIFT)
    mov [r10], ecx
    mov eax, (apm4r.WRITE_DATA_DST_MEM_ASYNC << apm4r.WRITE_DATA_DST_SEL_SHIFT) | apm4r.WRITE_DATA_WR_CONFIRM | apm4r.WRITE_DATA_ENGINE_ME
    mov [r10 + 4], eax
    mov [r10 + 8], esi
    mov rax, rsi
    shr rax, 32
    mov [r10 + 12], eax
    mov [r10 + 16], edx
    mov rax, rdx
    shr rax, 32
    mov [r10 + 20], eax
    mov [rdi + AmdPm4Stream.dwords], r9
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

// amd_pm4_emit_release_mem(rdi=stream, esi=event_type, edx=data_sel_word, rcx=gpu_va, r8=data64, r9d=gcr_flags) -> rax=1 ok / 0 fail
// Emits GFX10+ 8-dword PKT3_RELEASE_MEM (count=6).
// event_index is automatically 5 (EOP TS) for *_TS events and 6 for CS_DONE/PS_DONE.
// data_sel_word: e.g. EOP_DATA_SEL_VALUE_32 | EOP_DST_SEL_MEM, or EOP_DATA_SEL_TIMESTAMP | EOP_DST_SEL_MEM.
amd_pm4_emit_release_mem:
    frame save rbx, align 16
        test rdi, rdi
        jz .fail
        test rcx, 7
        jnz .fail
        mov r10, [rdi + AmdPm4Stream.dwords]
        lea r11, [r10 + 8]
        cmp r11, [rdi + AmdPm4Stream.cap]
        ja .fail
        mov rbx, [rdi + AmdPm4Stream.base]
        test rbx, rbx
        jz .fail
        lea rbx, [rbx + r10 * 4]

        // Header: PKT3(PKT3_RELEASE_MEM, 6, 0)
        mov eax, (3 << apm4r.PM4_TYPE3_SHIFT) | (6 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_RELEASE_MEM << apm4r.PM4_OPCODE_SHIFT)
        mov [rbx], eax

        // Word 1: EVENT_TYPE | EVENT_INDEX(5 for TS, 6 for CS_DONE/PS_DONE) | gcr_flags
        mov eax, apm4r.EVENT_INDEX_EOP
        cmp esi, ag10r.CS_DONE
        je .idx6
        cmp esi, ag10r.PS_DONE
        jne .idx_ok
    .idx6:
        mov eax, 6
    .idx_ok:
        shl eax, apm4r.EVENT_INDEX_SHIFT
        mov r10d, esi
        and r10d, 0x3f
        or eax, r10d
        or eax, r9d
        mov [rbx + 4], eax

        // Word 2: data_sel / dst_sel / int_sel
        mov [rbx + 8], edx
        // Words 3..4: address_lo, address_hi
        mov [rbx + 12], ecx
        mov rax, rcx
        shr rax, 32
        mov [rbx + 16], eax
        // Words 5..6: data_lo, data_hi
        mov [rbx + 20], r8d
        mov rax, r8
        shr rax, 32
        mov [rbx + 24], eax
        // Word 7: int_ctxid = 0
        xor eax, eax
        mov [rbx + 28], eax

        mov [rdi + AmdPm4Stream.dwords], r11
        mov eax, 1
        jmp .done
    .fail:
        xor eax, eax
    .done:
    end
    ret

// amd_pm4_emit_acquire_mem(rdi=stream, esi=gcr_cntl, edx=shader_type) -> rax=1 ok / 0 fail
// Emits GFX10+ 8-dword PKT3_ACQUIRE_MEM (count=6) covering full address space in ME.
amd_pm4_emit_acquire_mem:
    test rdi, rdi
    jz .fail
    mov r8, [rdi + AmdPm4Stream.dwords]
    lea r9, [r8 + 8]
    cmp r9, [rdi + AmdPm4Stream.cap]
    ja .fail
    mov r10, [rdi + AmdPm4Stream.base]
    test r10, r10
    jz .fail
    lea r10, [r10 + r8 * 4]
    mov eax, edx
    and eax, 1
    shl eax, apm4r.PM4_SHADER_TYPE_SHIFT
    or eax, (3 << apm4r.PM4_TYPE3_SHIFT) | (6 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_ACQUIRE_MEM << apm4r.PM4_OPCODE_SHIFT)
    mov [r10], eax
    xor eax, eax
    mov [r10 + 4], eax              // engine = ME (0)
    mov dword [r10 + 8], 0xffffffff // CP_COHER_SIZE
    mov dword [r10 + 12], 0xff      // CP_COHER_SIZE_HI (GFX10)
    mov [r10 + 16], eax             // CP_COHER_BASE_LO
    mov [r10 + 20], eax             // CP_COHER_BASE_HI
    mov dword [r10 + 24], 0xa       // POLL_INTERVAL
    mov [r10 + 28], esi             // GCR_CNTL
    mov [rdi + AmdPm4Stream.dwords], r9
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

// amd_pm4_emit_event_write(rdi=stream, esi=event_type, edx=event_index, ecx=shader_type) -> rax=1 ok / 0 fail
amd_pm4_emit_event_write:
    test rdi, rdi
    jz .fail
    mov r8, [rdi + AmdPm4Stream.dwords]
    lea r9, [r8 + 2]
    cmp r9, [rdi + AmdPm4Stream.cap]
    ja .fail
    mov r10, [rdi + AmdPm4Stream.base]
    test r10, r10
    jz .fail
    lea r10, [r10 + r8 * 4]
    and ecx, 1
    shl ecx, apm4r.PM4_SHADER_TYPE_SHIFT
    or ecx, (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_EVENT_WRITE << apm4r.PM4_OPCODE_SHIFT)
    mov [r10], ecx
    mov eax, esi
    and eax, 0x3f
    mov ecx, edx
    and ecx, 0xf
    shl ecx, apm4r.EVENT_INDEX_SHIFT
    or eax, ecx
    mov [r10 + 4], eax
    mov [rdi + AmdPm4Stream.dwords], r9
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

// amd_pm4_emit_dispatch_direct(rdi=stream, esi=gx, edx=gy, ecx=gz, r8d=initiator) -> rax=1 ok / 0 fail
// Emits 5-dword PKT3_DISPATCH_DIRECT on compute shader path.
amd_pm4_emit_dispatch_direct:
    test rdi, rdi
    jz .fail
    test esi, esi
    jz .fail
    test edx, edx
    jz .fail
    test ecx, ecx
    jz .fail
    mov r9, [rdi + AmdPm4Stream.dwords]
    lea r10, [r9 + 5]
    cmp r10, [rdi + AmdPm4Stream.cap]
    ja .fail
    mov r11, [rdi + AmdPm4Stream.base]
    test r11, r11
    jz .fail
    lea r11, [r11 + r9 * 4]
    mov eax, (3 << apm4r.PM4_TYPE3_SHIFT) | (3 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DISPATCH_DIRECT << apm4r.PM4_OPCODE_SHIFT) | (apm4r.PM4_SHADER_TYPE_COMPUTE << apm4r.PM4_SHADER_TYPE_SHIFT)
    mov [r11], eax
    mov [r11 + 4], esi
    mov [r11 + 8], edx
    mov [r11 + 12], ecx
    mov [r11 + 16], r8d
    mov [rdi + AmdPm4Stream.dwords], r10
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

// amd_pm4_emit_context_control(rdi=stream) -> rax=1 ok / 0 fail
amd_pm4_emit_context_control:
    test rdi, rdi
    jz .fail
    mov r8, [rdi + AmdPm4Stream.dwords]
    lea r9, [r8 + 3]
    cmp r9, [rdi + AmdPm4Stream.cap]
    ja .fail
    mov r10, [rdi + AmdPm4Stream.base]
    test r10, r10
    jz .fail
    lea r10, [r10 + r8 * 4]
    mov dword [r10], (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_CONTEXT_CONTROL << apm4r.PM4_OPCODE_SHIFT)
    mov dword [r10 + 4], 0x80000000
    mov dword [r10 + 8], 0x80000000
    mov [rdi + AmdPm4Stream.dwords], r9
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

// amd_pm4_emit_clear_state(rdi=stream) -> rax=1 ok / 0 fail
amd_pm4_emit_clear_state:
    test rdi, rdi
    jz .fail
    mov r8, [rdi + AmdPm4Stream.dwords]
    lea r9, [r8 + 2]
    cmp r9, [rdi + AmdPm4Stream.cap]
    ja .fail
    mov r10, [rdi + AmdPm4Stream.base]
    test r10, r10
    jz .fail
    lea r10, [r10 + r8 * 4]
    mov dword [r10], (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_CLEAR_STATE << apm4r.PM4_OPCODE_SHIFT)
    mov dword [r10 + 4], 0
    mov [rdi + AmdPm4Stream.dwords], r9
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

// amd_pm4_emit_draw_auto(rdi=stream, esi=vertex_count, edx=num_instances) -> rax=1 ok / 0 fail
// Emits PKT3_NUM_INSTANCES (2 dw) + PKT3_DRAW_INDEX_AUTO (3 dw) = 5 dwords.
amd_pm4_emit_draw_auto:
    test rdi, rdi
    jz .fail
    test esi, esi
    jz .fail
    test edx, edx
    jz .fail
    mov r8, [rdi + AmdPm4Stream.dwords]
    lea r9, [r8 + 5]
    cmp r9, [rdi + AmdPm4Stream.cap]
    ja .fail
    mov r10, [rdi + AmdPm4Stream.base]
    test r10, r10
    jz .fail
    lea r10, [r10 + r8 * 4]
    mov dword [r10 + 0], (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_NUM_INSTANCES << apm4r.PM4_OPCODE_SHIFT)
    mov [r10 + 4], edx
    mov dword [r10 + 8], (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DRAW_INDEX_AUTO << apm4r.PM4_OPCODE_SHIFT)
    mov [r10 + 12], esi
    mov dword [r10 + 16], apm4r.DI_SRC_SEL_AUTO_INDEX
    mov [rdi + AmdPm4Stream.dwords], r9
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

// amd_pm4_emit_draw_index2(rdi=stream, rsi=idx_gpu_va, edx=index_count, ecx=vgt_index_type(0=u16,1=u32), r8d=num_instances) -> rax=1/0
// Emits PKT3_NUM_INSTANCES (2 dw) + PKT3_INDEX_TYPE (2 dw) + PKT3_DRAW_INDEX_2 (6 dw) = 10 dwords.
amd_pm4_emit_draw_index2:
    test rdi, rdi
    jz .fail
    test rsi, rsi
    jz .fail
    test edx, edx
    jz .fail
    test r8d, r8d
    jz .fail
    cmp ecx, 1
    ja .fail
    // Alignment check: 2B for u16, 4B for u32
    test ecx, ecx
    jnz .chk4
    test rsi, 1
    jnz .fail
    jmp .chk_cap
.chk4:
    test rsi, 3
    jnz .fail
.chk_cap:
    mov r9, [rdi + AmdPm4Stream.dwords]
    lea r10, [r9 + 10]
    cmp r10, [rdi + AmdPm4Stream.cap]
    ja .fail
    mov r11, [rdi + AmdPm4Stream.base]
    test r11, r11
    jz .fail
    lea r11, [r11 + r9 * 4]
    mov dword [r11 + 0], (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_NUM_INSTANCES << apm4r.PM4_OPCODE_SHIFT)
    mov [r11 + 4], r8d
    mov dword [r11 + 8], (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_INDEX_TYPE << apm4r.PM4_OPCODE_SHIFT)
    mov [r11 + 12], ecx
    mov dword [r11 + 16], (3 << apm4r.PM4_TYPE3_SHIFT) | (4 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DRAW_INDEX_2 << apm4r.PM4_OPCODE_SHIFT)
    mov [r11 + 20], edx         // max_index_count
    mov [r11 + 24], esi         // idx_va_lo
    mov rax, rsi
    shr rax, 32
    mov [r11 + 28], eax         // idx_va_hi
    mov [r11 + 32], edx         // index_count
    mov dword [r11 + 36], apm4r.DI_SRC_SEL_DMA
    mov [rdi + AmdPm4Stream.dwords], r10
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

// amd_pm4_emit_dma_fill32(rdi=stream, rsi=dst_gpu_va, rdx=size_bytes, ecx=fill_u32, r8d=shader_type) -> rax=1/0
// Emits one or more 7-dword GFX10+ PKT3_DMA_DATA constant-fill packets (CP_SYNC | SRC_DATA | DST_TC_L2).
// Atomically rolls back stream->dwords on invalid inputs or buffer overflow.
amd_pm4_emit_dma_fill32:
    frame save rbx, r12, align 16
        test rdi, rdi
        jz .fail_no_rb
        test rsi, rsi
        jz .fail_no_rb
        test rsi, 3
        jnz .fail_no_rb
        test rdx, rdx
        jz .fail_no_rb
        test rdx, 3
        jnz .fail_no_rb
        mov rbx, [rdi + AmdPm4Stream.dwords] // rollback snapshot
        mov r12, [rdi + AmdPm4Stream.base]
        test r12, r12
        jz .fail_no_rb
        and r8d, 1
        shl r8d, apm4r.PM4_SHADER_TYPE_SHIFT
        or r8d, (3 << apm4r.PM4_TYPE3_SHIFT) | (5 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DMA_DATA << apm4r.PM4_OPCODE_SHIFT)

    .chunk_lp:
        test rdx, rdx
        jz .ok
        mov r9, [rdi + AmdPm4Stream.dwords]
        lea r10, [r9 + 7]
        cmp r10, [rdi + AmdPm4Stream.cap]
        ja .fail_rb
        mov rax, rdx
        mov r11d, apm4r.DMA_DATA_MAX_CHUNK
        cmp rax, r11
        jbe .have_chunk
        mov rax, r11
    .have_chunk:
        lea r11, [r12 + r9 * 4]
        mov [r11 + 0], r8d          // PKT3(PKT3_DMA_DATA, 5, shader_type)
        mov dword [r11 + 4], apm4r.DMA_DATA_CP_SYNC | apm4r.DMA_DATA_SRC_DATA | apm4r.DMA_DATA_DST_TC_L2
        mov [r11 + 8], ecx          // src_lo = constant 32-bit fill pattern
        mov dword [r11 + 12], 0     // src_hi = 0
        mov [r11 + 16], esi         // dst_lo
        mov r9, rsi
        shr r9, 32
        mov [r11 + 20], r9d         // dst_hi
        mov [r11 + 24], eax         // byte_count
        mov [rdi + AmdPm4Stream.dwords], r10
        add rsi, rax
        sub rdx, rax
        jmp .chunk_lp

    .ok:
        mov eax, 1
        jmp .done
    .fail_rb:
        mov [rdi + AmdPm4Stream.dwords], rbx
    .fail_no_rb:
        xor eax, eax
    .done:
    end
    ret

// amd_pm4_emit_draw_index2_only(rdi=stream, rsi=idx_gpu_va, edx=index_count) -> rax=1/0
// Fast-path 6-dword PKT3_DRAW_INDEX_2 assuming NUM_INSTANCES and INDEX_TYPE are already bound.
amd_pm4_emit_draw_index2_only:
    test rdi, rdi
    jz .fail
    test rsi, rsi
    jz .fail
    test edx, edx
    jz .fail
    mov r8, [rdi + AmdPm4Stream.dwords]
    lea r9, [r8 + 6]
    cmp r9, [rdi + AmdPm4Stream.cap]
    ja .fail
    mov r10, [rdi + AmdPm4Stream.base]
    test r10, r10
    jz .fail
    lea r10, [r10 + r8 * 4]
    mov dword [r10 + 0], (3 << apm4r.PM4_TYPE3_SHIFT) | (4 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DRAW_INDEX_2 << apm4r.PM4_OPCODE_SHIFT)
    mov [r10 + 4], edx          // max_index_count
    mov [r10 + 8], esi          // idx_va_lo
    mov rax, rsi
    shr rax, 32
    mov [r10 + 12], eax         // idx_va_hi
    mov [r10 + 16], edx         // index_count
    mov dword [r10 + 20], apm4r.DI_SRC_SEL_DMA
    mov [rdi + AmdPm4Stream.dwords], r9
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

// amd_pm4_emit_pfp_sync_me(rdi=stream) -> rax=1/0
// Stalls PFP until ME completes prior ACQUIRE_MEM / DMA / Compute writes (required before indirect draws!).
amd_pm4_emit_pfp_sync_me:
    test rdi, rdi
    jz .fail
    mov r8, [rdi + AmdPm4Stream.dwords]
    lea r9, [r8 + 2]
    cmp r9, [rdi + AmdPm4Stream.cap]
    ja .fail
    mov r10, [rdi + AmdPm4Stream.base]
    test r10, r10
    jz .fail
    lea r10, [r10 + r8 * 4]
    mov dword [r10 + 0], (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_PFP_SYNC_ME << apm4r.PM4_OPCODE_SHIFT)
    mov dword [r10 + 4], 0
    mov [rdi + AmdPm4Stream.dwords], r9
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

// amd_pm4_emit_index_base(rdi=stream, rsi=idx_gpu_va, edx=max_index_count) -> rax=1/0
// Emits PKT3_INDEX_BASE (3 dw) + PKT3_INDEX_BUFFER_SIZE (2 dw) = 5 dwords for indirect indexed draws.
amd_pm4_emit_index_base:
    test rdi, rdi
    jz .fail
    test rsi, rsi
    jz .fail
    test rsi, 1
    jnz .fail
    test edx, edx
    jz .fail
    mov r8, [rdi + AmdPm4Stream.dwords]
    lea r9, [r8 + 5]
    cmp r9, [rdi + AmdPm4Stream.cap]
    ja .fail
    mov r10, [rdi + AmdPm4Stream.base]
    test r10, r10
    jz .fail
    lea r10, [r10 + r8 * 4]
    mov dword [r10 + 0], (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_INDEX_BASE << apm4r.PM4_OPCODE_SHIFT)
    mov [r10 + 4], esi
    mov rax, rsi
    shr rax, 32
    mov [r10 + 8], eax
    mov dword [r10 + 12], (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_INDEX_BUFFER_SIZE << apm4r.PM4_OPCODE_SHIFT)
    mov [r10 + 16], edx
    mov [rdi + AmdPm4Stream.dwords], r9
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

// amd_pm4_emit_set_base(rdi=stream, rsi=indirect_gpu_va) -> rax=1/0
// Emits 4-dword PKT3_SET_BASE (BASE_INDEX=1: DRAW_INDIRECT base address in GPU memory).
amd_pm4_emit_set_base:
    test rdi, rdi
    jz .fail
    test rsi, rsi
    jz .fail
    test rsi, 3
    jnz .fail
    mov r8, [rdi + AmdPm4Stream.dwords]
    lea r9, [r8 + 4]
    cmp r9, [rdi + AmdPm4Stream.cap]
    ja .fail
    mov r10, [rdi + AmdPm4Stream.base]
    test r10, r10
    jz .fail
    lea r10, [r10 + r8 * 4]
    mov dword [r10 + 0], (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_BASE << apm4r.PM4_OPCODE_SHIFT)
    mov dword [r10 + 4], 1
    mov [r10 + 8], esi
    mov rax, rsi
    shr rax, 32
    mov [r10 + 12], eax
    mov [rdi + AmdPm4Stream.dwords], r9
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

// amd_pm4_emit_draw_index_indirect(rdi=stream, esi=byte_off, edx=base_vtx_sh_off, ecx=start_inst_sh_off) -> rax=1/0
// Emits 5-dword PKT3_DRAW_INDEX_INDIRECT reading AmdDrawIndexedIndirectCmd at (SET_BASE + byte_off).
amd_pm4_emit_draw_index_indirect:
    test rdi, rdi
    jz .fail
    test esi, 3
    jnz .fail
    mov r8, [rdi + AmdPm4Stream.dwords]
    lea r9, [r8 + 5]
    cmp r9, [rdi + AmdPm4Stream.cap]
    ja .fail
    mov r10, [rdi + AmdPm4Stream.base]
    test r10, r10
    jz .fail
    lea r10, [r10 + r8 * 4]
    mov dword [r10 + 0], (3 << apm4r.PM4_TYPE3_SHIFT) | (3 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DRAW_INDEX_INDIRECT << apm4r.PM4_OPCODE_SHIFT)
    mov [r10 + 4], esi
    mov [r10 + 8], edx
    mov [r10 + 12], ecx
    mov dword [r10 + 16], apm4r.DI_SRC_SEL_DMA
    mov [rdi + AmdPm4Stream.dwords], r9
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

end
end
