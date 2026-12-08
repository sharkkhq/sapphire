// tools/defogger/decode/pm4.asm — Layer 1: Freestanding Offline PM4 Packet Decoder (x86-64)
// Supports AMD PM4 (Type-3, Type-2, Type-0; RDNA2 gfx10.3 & RDNA3 gfx11) and
// Adreno A7xx PM4 (Type-4, Type-7 with odd-parity & reserved-bit validation).
// Dependencies: tools/defogger/desc/schema.asm, tools/defogger/desc/lookup.asm, std/fmt.asm.
// Zero OS calls, zero global state, zero hidden allocations, 0 bytes emitted on import.
// All exported routines carry machine-checked contracts (`kyogre advise --abi sysv_x64 --contracts`).

if_arch x86_64
bits 64

import "defogger/desc/schema.asm" as khd
import "defogger/desc/lookup.asm" as klook
import "std/fmt.asm" as fmt

// ---- View Mode Bitmask ----
PM4_VIEW_SYMBOLIC       = 1 << 0
PM4_VIEW_BITFIELD       = 1 << 1
PM4_VIEW_RAW            = 1 << 2
PM4_VIEW_PROTOCOL       = 1 << 3
PM4_VIEW_ALL            = PM4_VIEW_SYMBOLIC | PM4_VIEW_BITFIELD | PM4_VIEW_RAW

// ---- Return Status Codes ----
PM4_DEC_OK              = 0
PM4_DEC_HAS_ERRORS      = 1
PM4_DEC_BAD_ARGS        = -1

PM4_DEFAULT_IB_DEPTH    = 4
PM4_MAX_IB_DEPTH        = 8

// ---- Public Structures ----
struct Pm4DecodeOpts
    khd_base:     u64   // +0  pointer to KHD binary image
    khd_len:      u64   // +8  byte length of KHD binary image
    vendor:       u32   // +16 KHD_VENDOR_AMD or KHD_VENDOR_QCOM
    gen_mask:     u32   // +20 generation bitmask (e.g. KHD_GEN_AMD_GFX103)
    view_mask:    u32   // +24 PM4_VIEW_* bitmask
    max_ib_depth: u32   // +28 max nested IB depth (0 => default 4, capped at 8)
    ib_resolver:  u64   // +32 optional fn(ctx, gpu_va, size_bytes, Pm4IbSpan*) -> 1/0
    ib_ctx:       u64   // +40 opaque caller context for ib_resolver
    reserved:     u64   // +48
end
assert Pm4DecodeOpts.SIZE == 56

struct Pm4IbSpan
    ptr:          u64   // +0  CPU pointer to captured IB bytes
    len:          u64   // +8  byte length of captured IB
end
assert Pm4IbSpan.SIZE == 16

struct Pm4DecodeStats
    bytes_written:    u64 // +0
    packets_ok:       u32 // +8
    packets_err:      u32 // +12
    undescribed_ops:  u32 // +16
    undescribed_regs: u32 // +20
    ib_followed:      u32 // +24
    ib_cycles:        u32 // +28
    ib_depth_hits:    u32 // +32
    truncated:        u32 // +36
    parity_errs:      u32 // +40
    proto_errs:       u32 // +44
end
assert Pm4DecodeStats.SIZE == 48

// ---- Internal Decoder Context (stack-allocated, 120 bytes) ----
struct Pm4DecCtx
    opts:        u64    // +0
    out_buf:     u64    // +8
    out_cap:     u64    // +16
    out_pos:     u64    // +24
    stats:       u64    // +32
    ib_depth:    u32    // +40
    max_depth:   u32    // +44
    active_va0:  u64    // +48
    active_va1:  u64    // +56
    active_va2:  u64    // +64
    active_va3:  u64    // +72
    active_va4:  u64    // +80
    active_va5:  u64    // +88
    active_va6:  u64    // +96
    active_va7:  u64    // +104
    proto_state: u32    // +112
    proto_pad:   u32    // +116
end
assert Pm4DecCtx.SIZE == 120

// ============================================================================
// Machine-Checkable Contracts (x86-64 SysV AMD64)
// ============================================================================

contract cb_ib_resolve
    callback
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract _out_ch
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, flags
    stack_max 0
    stack_net 0
end

contract _out_cstr
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract _out_indent
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract _out_hex_fixed
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 48
    stack_net 0
end

contract _out_hex0x
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end

contract _out_dec
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end

contract _extract_bits
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, r8, flags
    stack_max 0
    stack_net 0
end

contract _emit_offset_prefix
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end

contract _emit_raw_line
    inputs    rdi, rsi, rdx, rcx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 160
    stack_net 0
end

contract _decode_reg_write_one
    inputs    rdi, rsi, rdx, rcx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 208
    stack_net 0
end

contract _decode_pkt_fields
    inputs    rdi, rsi, rdx, rcx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 224
    stack_net 0
end

contract _check_protocol
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 160
    stack_net 0
end

contract _follow_ib
    inputs    rdi, rsi, rdx, rcx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_net 0
end

contract _decode_buffer
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_net 0
end

contract pm4_odd_parity
    inputs    rdi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract pm4_decode_stream
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 512
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// pm4_odd_parity(rdi=u64 val) -> rax=1 if popcount(val) is even, else 0
// Ensures (popcount(val) + parity_bit) is odd, matching Adreno PM4 Type-4/7 encoding.
pm4_odd_parity:
    mov rax, rdi
    mov rcx, rax
    shr rcx, 32
    xor eax, ecx
    mov ecx, eax
    shr ecx, 16
    xor eax, ecx
    mov ecx, eax
    shr ecx, 8
    xor eax, ecx
    mov ecx, eax
    shr ecx, 4
    xor eax, ecx
    mov ecx, eax
    shr ecx, 2
    xor eax, ecx
    mov ecx, eax
    shr ecx, 1
    xor eax, ecx
    and eax, 1
    xor eax, 1
    ret

// ---- Internal Output Helpers (ctx in rdi, never over-write out_cap) ----

// _out_ch(rdi=ctx, sil=byte)
_out_ch:
    mov rax, [rdi + Pm4DecCtx.out_pos]
    cmp rax, [rdi + Pm4DecCtx.out_cap]
    jae .trunc
    mov rcx, [rdi + Pm4DecCtx.out_buf]
    mov [rcx + rax], sil
    inc rax
    mov [rdi + Pm4DecCtx.out_pos], rax
    ret
.trunc:
    mov rcx, [rdi + Pm4DecCtx.stats]
    test rcx, rcx
    jz .done
    mov dword [rcx + Pm4DecodeStats.truncated], 1
.done:
    ret

// _out_cstr(rdi=ctx, rsi=cstr_ptr)
_out_cstr:
    test rsi, rsi
    jz .done
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
.loop:
    movzx esi, byte [r12]
    test esi, esi
    jz .end_loop
    mov rdi, rbx
    call _out_ch
    inc r12
    jmp .loop
.end_loop:
    pop r12
    pop rbx
.done:
    ret

// _out_indent(rdi=ctx) — emits 2 * ib_depth spaces
_out_indent:
    push rbx
    push r12
    mov rbx, rdi
    mov r12d, [rbx + Pm4DecCtx.ib_depth]
    shl r12d, 1
.loop:
    test r12d, r12d
    jz .done
    mov rdi, rbx
    mov sil, 32                             // ' '
    call _out_ch
    dec r12d
    jmp .loop
.done:
    pop r12
    pop rbx
    ret

// _out_hex_fixed(rdi=ctx, rsi=val, edx=nibbles 1..16) — emits exact lowercase hex digits (no 0x)
_out_hex_fixed:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13d, edx
.loop:
    test r13d, r13d
    jz .done
    dec r13d
    mov ecx, r13d
    shl ecx, 2
    mov rax, r12
    shr rax, cl
    and eax, 0xf
    cmp eax, 10
    jb .digit
    add eax, 87                             // 'a' - 10
    jmp .emit
.digit:
    add eax, 48                             // '0'
.emit:
    mov rdi, rbx
    mov esi, eax
    call _out_ch
    jmp .loop
.done:
    pop r13
    pop r12
    pop rbx
    ret

// _out_hex0x(rdi=ctx, rsi=val) — emits "0x" + minimal lowercase hex via std/fmt.u64_hex
_out_hex0x:
    push rbx
    push r12
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    mov sil, 48                             // '0'
    call _out_ch
    mov rdi, rbx
    mov sil, 120                            // 'x'
    call _out_ch
    mov rdi, rsp
    mov esi, 24
    mov rdx, r12
    call fmt.u64_hex                        // rax=len, rdx=ok
    test rdx, rdx
    jz .done
    xor r12d, r12d
.loop:
    cmp r12, rax
    jae .done
    push rax
    mov rdi, rbx
    movzx esi, byte [rsp + 8 + r12]
    call _out_ch
    pop rax
    inc r12
    jmp .loop
.done:
    add rsp, 32
    pop r12
    pop rbx
    ret

// _out_dec(rdi=ctx, rsi=u64 val) — emits unsigned decimal via std/fmt.u64_dec
_out_dec:
    push rbx
    push r12
    sub rsp, 32
    mov rbx, rdi
    mov rdi, rsp
    mov rdx, rsi
    mov esi, 24
    call fmt.u64_dec
    test rdx, rdx
    jz .done
    xor r12d, r12d
.loop:
    cmp r12, rax
    jae .done
    push rax
    mov rdi, rbx
    movzx esi, byte [rsp + 8 + r12]
    call _out_ch
    pop rax
    inc r12
    jmp .loop
.done:
    add rsp, 32
    pop r12
    pop rbx
    ret

// _extract_bits(edi=u32 word, esi=lsb, edx=width 1..32) -> eax=extracted value
_extract_bits:
    mov eax, edi
    mov ecx, esi
    shr eax, cl
    cmp edx, 32
    jae .done
    mov ecx, edx
    mov r8d, 1
    shl r8d, cl
    dec r8d
    and eax, r8d
.done:
    ret

// _emit_offset_prefix(rdi=ctx, rsi=byte_off) — emits "<indent>+0xXXXX: "
_emit_offset_prefix:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    call _out_indent
    mov rdi, rbx
    lea rsi, [s_plus_0x]
    call _out_cstr
    mov rdi, rbx
    mov rsi, r12
    mov edx, 4
    call _out_hex_fixed
    mov rdi, rbx
    lea rsi, [s_colon_sp]
    call _out_cstr
    pop r12
    pop rbx
    ret

// _emit_raw_line(rdi=ctx, rsi=byte_off, rdx=u32* dwords, ecx=total_dw)
_emit_raw_line:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rdx
    mov r13d, ecx
    call _emit_offset_prefix
    mov rdi, rbx
    lea rsi, [s_raw_open]
    call _out_cstr
    mov rdi, rbx
    mov esi, r13d
    call _out_dec
    mov rdi, rbx
    lea rsi, [s_dw_close]
    call _out_cstr
    xor r14d, r14d
.loop:
    cmp r14d, r13d
    jae .eol
    mov rdi, rbx
    mov sil, 32
    call _out_ch
    mov rdi, rbx
    mov esi, [r12 + r14 * 4]
    mov edx, 8
    call _out_hex_fixed
    inc r14d
    jmp .loop
.eol:
    mov rdi, rbx
    mov sil, 10
    call _out_ch
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// _decode_reg_write_one(rdi=ctx, esi=space_id, rdx=reg_addr, ecx=reg_val)
// Looks up register in KHD via O(log n) khd_find_reg, emits symbolic and/or bitfield lines.
_decode_reg_write_one:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    // [rsp+0]  = space_id (u64)
    // [rsp+8]  = reg_addr (u64)
    // [rsp+16] = reg_val (u32)
    // [rsp+24] = KhdReg* (or 0)
    mov rbx, rdi
    mov [rsp + 0], rsi
    mov [rsp + 8], rdx
    mov [rsp + 16], ecx

    mov r12, [rbx + Pm4DecCtx.opts]
    mov r13, [r12 + Pm4DecodeOpts.khd_base]
    mov r14d, [r12 + Pm4DecodeOpts.gen_mask]

    // Lookup register
    mov rdi, r13
    mov rsi, [rsp + 0]
    mov rdx, [rsp + 8]
    mov ecx, r14d
    call klook.khd_find_reg
    mov [rsp + 24], rax

    // Lookup space name
    mov rdi, r13
    mov rsi, [rsp + 0]
    call klook.khd_find_space
    test rax, rax
    jz .sp_unk
    mov rdi, r13
    mov esi, [rax + khd.KhdSpace.name_off]
    call klook.khd_str
    mov r15, rax
    jmp .sp_ready
.sp_unk:
    lea r15, [s_unk_space]
.sp_ready:
    // Emit symbolic register line if VIEW_SYMBOLIC or VIEW_BITFIELD
    mov eax, [r12 + Pm4DecodeOpts.view_mask]
    test eax, PM4_VIEW_SYMBOLIC | PM4_VIEW_BITFIELD
    jz .done

    mov rdi, rbx
    call _out_indent
    mov rdi, rbx
    lea rsi, [s_reg_pfx]
    call _out_cstr
    mov rdi, rbx
    mov rsi, r15
    call _out_cstr
    mov rdi, rbx
    mov sil, 91                             // '['
    call _out_ch
    mov rdi, rbx
    mov rsi, [rsp + 8]
    call _out_hex0x
    mov rdi, rbx
    lea rsi, [s_rbrack_sp]
    call _out_cstr

    mov r15, [rsp + 24]                     // KhdReg*
    test r15, r15
    jnz .reg_found
    // Undescribed register!
    mov rax, [rbx + Pm4DecCtx.stats]
    test rax, rax
    jz .emit_undesc_reg
    inc dword [rax + Pm4DecodeStats.undescribed_regs]
.emit_undesc_reg:
    mov rdi, rbx
    lea rsi, [s_undesc]
    call _out_cstr
    mov rdi, rbx
    lea rsi, [s_eq_0x]
    call _out_cstr
    mov rdi, rbx
    mov esi, [rsp + 16]
    mov edx, 8
    call _out_hex_fixed
    mov rdi, rbx
    mov sil, 10
    call _out_ch
    jmp .done

.reg_found:
    mov rdi, r13
    mov esi, [r15 + khd.KhdReg.name_off]
    call klook.khd_str
    mov rdi, rbx
    mov rsi, rax
    call _out_cstr
    mov rdi, rbx
    lea rsi, [s_eq_0x]
    call _out_cstr
    mov rdi, rbx
    mov esi, [rsp + 16]
    mov edx, 8
    call _out_hex_fixed

    // Emit fields if field_count > 0
    mov ecx, [r15 + khd.KhdReg.field_count]
    test ecx, ecx
    jz .reg_eol
    mov eax, [r15 + khd.KhdReg.field_off]
    lea r15, [r13 + rax]                    // KhdField*
    // Loop over fields: r14d = gen_mask, rcx = remaining count
    push rcx
    push r15
    mov rdi, rbx
    lea rsi, [s_brace_open]
    call _out_cstr
    xor r14d, r14d                          // printed_any = 0
.fld_loop:
    mov rcx, [rsp + 8]
    test rcx, rcx
    jz .fld_end
    mov r15, [rsp + 0]
    // Check gen_mask
    mov eax, [r12 + Pm4DecodeOpts.gen_mask]
    test eax, eax
    jz .fld_gen_ok
    test [r15 + khd.KhdField.gen_mask], eax
    jz .fld_next
.fld_gen_ok:
    // Extract field value
    mov edi, [rsp + 16 + 16]                // reg_val (offset +16 for 2 pushes)
    movzx esi, byte [r15 + khd.KhdField.lsb]
    movzx edx, byte [r15 + khd.KhdField.width]
    call _extract_bits
    // In symbolic-only mode, skip zero fields if there are many, OR always show non-zero + show all in bitfield mode.
    // To keep output concise and readable: show non-zero fields in symbolic mode, and ALL fields in bitfield mode.
    mov edx, [r12 + Pm4DecodeOpts.view_mask]
    test edx, PM4_VIEW_BITFIELD
    jnz .fld_emit
    test eax, eax
    jz .fld_next
.fld_emit:
    push rax                                // save extracted value
    test r14d, r14d
    jz .no_comma
    mov rdi, rbx
    lea rsi, [s_comma_sp]
    call _out_cstr
.no_comma:
    inc r14d
    mov rdi, r13
    mov esi, [r15 + khd.KhdField.name_off]
    call klook.khd_str
    mov rdi, rbx
    mov rsi, rax
    call _out_cstr

    // If VIEW_BITFIELD, emit [hi:lo]
    mov edx, [r12 + Pm4DecodeOpts.view_mask]
    test edx, PM4_VIEW_BITFIELD
    jz .fld_eq
    mov rdi, rbx
    mov sil, 91                             // '['
    call _out_ch
    movzx esi, byte [r15 + khd.KhdField.lsb]
    movzx eax, byte [r15 + khd.KhdField.width]
    add esi, eax
    dec esi
    mov rdi, rbx
    call _out_dec
    mov rdi, rbx
    mov sil, 58                             // ':'
    call _out_ch
    movzx esi, byte [r15 + khd.KhdField.lsb]
    mov rdi, rbx
    call _out_dec
    mov rdi, rbx
    mov sil, 93                             // ']'
    call _out_ch
.fld_eq:
    mov rdi, rbx
    mov sil, 61                             // '='
    call _out_ch
    pop rax                                 // restore extracted value
    // Check enum lookup
    mov edx, [r15 + khd.KhdField.enum_count]
    test edx, edx
    jz .fld_hex
    push rax
    mov rdi, r13
    mov esi, [r15 + khd.KhdField.enum_off]
    mov rcx, rax
    mov r8d, [r12 + Pm4DecodeOpts.gen_mask]
    call klook.khd_find_enum
    test rax, rax
    jz .fld_no_enum
    mov rdi, r13
    mov esi, [rax + khd.KhdEnum.name_off]
    call klook.khd_str
    mov rdi, rbx
    mov rsi, rax
    call _out_cstr
    mov rdi, rbx
    mov sil, 40                             // '('
    call _out_ch
    pop rax
    mov rdi, rbx
    mov rsi, rax
    call _out_hex0x
    mov rdi, rbx
    mov sil, 41                             // ')'
    call _out_ch
    jmp .fld_next
.fld_no_enum:
    pop rax
.fld_hex:
    mov rdi, rbx
    mov rsi, rax
    call _out_hex0x

.fld_next:
    add qword [rsp + 0], khd.KhdField.SIZE
    dec qword [rsp + 8]
    jmp .fld_loop

.fld_end:
    pop r15
    pop rcx
    mov rdi, rbx
    mov sil, 125                            // '}'
    call _out_ch
.reg_eol:
    mov rdi, rbx
    mov sil, 10
    call _out_ch
.done:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// _decode_pkt_fields(rdi=ctx, rsi=KhdPktOpcode*, rdx=u32* payload, ecx=payload_dw)
_decode_pkt_fields:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    // [rsp+0]  = payload ptr
    // [rsp+8]  = payload_dw (u64)
    // [rsp+16] = KhdPktField* cur
    // [rsp+24] = remaining field count
    mov rbx, rdi
    mov [rsp + 0], rdx
    mov [rsp + 8], rcx

    mov r12, [rbx + Pm4DecCtx.opts]
    mov eax, [r12 + Pm4DecodeOpts.view_mask]
    test eax, PM4_VIEW_SYMBOLIC | PM4_VIEW_BITFIELD
    jz .done

    mov ecx, [rsi + khd.KhdPktOpcode.field_count]
    test ecx, ecx
    jz .done
    mov [rsp + 24], rcx
    mov r13, [r12 + Pm4DecodeOpts.khd_base]
    mov eax, [rsi + khd.KhdPktOpcode.field_off]
    lea rax, [r13 + rax]
    mov [rsp + 16], rax

    // Emit indented field line: "  FIELDS: ..."
    mov rdi, rbx
    call _out_indent
    mov rdi, rbx
    lea rsi, [s_fields_pfx]
    call _out_cstr
    xor r14d, r14d                          // printed_count = 0

.loop:
    cmp qword [rsp + 24], 0
    je .eol
    mov r15, [rsp + 16]                     // KhdPktField*

    // Check generation guard
    mov eax, [r12 + Pm4DecodeOpts.gen_mask]
    test eax, eax
    jz .gen_ok
    test [r15 + khd.KhdPktField.gen_mask], eax
    jz .next
.gen_ok:
    // Check word_idx < payload_dw
    movzx eax, byte [r15 + khd.KhdPktField.word_idx]
    cmp rax, [rsp + 8]
    jae .next

    // Check PFLD_REPEAT
    movzx edx, byte [r15 + khd.KhdPktField.flags]
    test edx, khd.KHD_PFLD_REPEAT
    jnz .repeat_field

    // Single field
    test r14d, r14d
    jz .no_sep
    mov rdi, rbx
    lea rsi, [s_comma_sp]
    call _out_cstr
.no_sep:
    inc r14d
    mov rdi, r13
    mov esi, [r15 + khd.KhdPktField.name_off]
    call klook.khd_str
    mov rdi, rbx
    mov rsi, rax
    call _out_cstr

    // If VIEW_BITFIELD, emit @wN[hi:lo]
    mov edx, [r12 + Pm4DecodeOpts.view_mask]
    test edx, PM4_VIEW_BITFIELD
    jz .do_eq
    mov rdi, rbx
    lea rsi, [s_at_w]
    call _out_cstr
    movzx esi, byte [r15 + khd.KhdPktField.word_idx]
    mov rdi, rbx
    call _out_dec
    mov rdi, rbx
    mov sil, 91
    call _out_ch
    movzx esi, byte [r15 + khd.KhdPktField.lsb]
    movzx eax, byte [r15 + khd.KhdPktField.width]
    add esi, eax
    dec esi
    mov rdi, rbx
    call _out_dec
    mov rdi, rbx
    mov sil, 58
    call _out_ch
    movzx esi, byte [r15 + khd.KhdPktField.lsb]
    mov rdi, rbx
    call _out_dec
    mov rdi, rbx
    mov sil, 93
    call _out_ch
.do_eq:
    mov rdi, rbx
    mov sil, 61
    call _out_ch

    movzx eax, byte [r15 + khd.KhdPktField.word_idx]
    mov rcx, [rsp + 0]
    mov edi, [rcx + rax * 4]
    movzx esi, byte [r15 + khd.KhdPktField.lsb]
    movzx edx, byte [r15 + khd.KhdPktField.width]
    call _extract_bits
    push rax

    // Enum lookup?
    mov edx, [r15 + khd.KhdPktField.enum_count]
    test edx, edx
    jz .not_enum
    mov rdi, r13
    mov esi, [r15 + khd.KhdPktField.enum_off]
    mov rcx, [rsp + 0]
    mov r8d, [r12 + Pm4DecodeOpts.gen_mask]
    call klook.khd_find_enum
    test rax, rax
    jz .not_enum
    mov rdi, r13
    mov esi, [rax + khd.KhdEnum.name_off]
    call klook.khd_str
    mov rdi, rbx
    mov rsi, rax
    call _out_cstr
    mov rdi, rbx
    mov sil, 40
    call _out_ch
    pop rax
    mov rdi, rbx
    mov rsi, rax
    call _out_hex0x
    mov rdi, rbx
    mov sil, 41
    call _out_ch
    jmp .next

.not_enum:
    pop rax
    movzx edx, byte [r15 + khd.KhdPktField.flags]
    test edx, khd.KHD_PFLD_HEX
    jnz .val_hex
    mov rdi, rbx
    mov rsi, rax
    call _out_dec
    jmp .next
.val_hex:
    mov rdi, rbx
    mov rsi, rax
    call _out_hex0x
    jmp .next

.repeat_field:
    // Emit name[i]=0x... for w = word_idx .. payload_dw - 1
    movzx rax, byte [r15 + khd.KhdPktField.word_idx]
    push rax                                // [rsp+0] = w
.rep_loop:
    mov rax, [rsp + 0]
    cmp rax, [rsp + 8 + 8]
    jae .rep_done
    test r14d, r14d
    jz .rep_no_sep
    mov rdi, rbx
    lea rsi, [s_comma_sp]
    call _out_cstr
.rep_no_sep:
    inc r14d
    mov rdi, r13
    mov esi, [r15 + khd.KhdPktField.name_off]
    call klook.khd_str
    mov rdi, rbx
    mov rsi, rax
    call _out_cstr
    mov rdi, rbx
    mov sil, 91
    call _out_ch
    mov rsi, [rsp + 0]
    movzx eax, byte [r15 + khd.KhdPktField.word_idx]
    sub rsi, rax
    mov rdi, rbx
    call _out_dec
    mov rdi, rbx
    lea rsi, [s_rbrack_eq]
    call _out_cstr
    mov rax, [rsp + 0]
    mov rcx, [rsp + 0 + 8]
    mov esi, [rcx + rax * 4]
    mov rdi, rbx
    call _out_hex0x
    inc qword [rsp + 0]
    jmp .rep_loop
.rep_done:
    pop rax

.next:
    add qword [rsp + 16], khd.KhdPktField.SIZE
    dec qword [rsp + 24]
    jmp .loop

.eol:
    mov rdi, rbx
    mov sil, 10
    call _out_ch
.done:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// _follow_ib(rdi=ctx, rsi=KhdPktOpcode*, rdx=u32* payload, ecx=payload_dw)
_follow_ib:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40                             // [rsp+0..15]=Pm4IbSpan, [rsp+16]=ib_va, [rsp+24]=ib_bytes, [rsp+32]=ib_dw
    mov rbx, rdi                            // ctx
    mov r14, rsi                            // KhdPktOpcode*
    mov r15, rdx                            // payload
    mov r12, [rbx + Pm4DecCtx.opts]

    movzx eax, byte [r14 + khd.KhdPktOpcode.ib_addr_lo_word]
    cmp eax, ecx
    jae .done
    movzx r8d, byte [r14 + khd.KhdPktOpcode.ib_addr_hi_word]
    cmp r8d, ecx
    jae .done
    movzx r9d, byte [r14 + khd.KhdPktOpcode.ib_size_word]
    cmp r9d, ecx
    jae .done

    // Reconstruct 64-bit GPU VA (clear low 2 alignment bits)
    mov r10d, [r15 + rax * 4]
    and r10d, 0xfffffffc
    mov r11d, [r15 + r8 * 4]
    shl r11, 32
    or r10, r11
    mov [rsp + 16], r10                     // ib_va

    // Extract ib_size_dw
    mov edi, [r15 + r9 * 4]
    xor esi, esi
    movzx edx, byte [r14 + khd.KhdPktOpcode.ib_size_bits]
    test edx, edx
    jnz .have_bits
    mov edx, 20
.have_bits:
    call _extract_bits
    mov [rsp + 32], rax                     // ib_dw
    shl rax, 2
    mov [rsp + 24], rax                     // ib_bytes

    // If no resolver, report and return
    mov r13, [r12 + Pm4DecodeOpts.ib_resolver]
    test r13, r13
    jnz .have_resolver
    mov rdi, rbx
    call _out_indent
    mov rdi, rbx
    lea rsi, [s_ib_no_res]
    call _out_cstr
    mov rdi, rbx
    mov rsi, [rsp + 16]
    call _out_hex0x
    mov rdi, rbx
    mov sil, 10
    call _out_ch
    jmp .done

.have_resolver:
    // Cycle detection: check active_va[0..ib_depth-1]
    mov ecx, [rbx + Pm4DecCtx.ib_depth]
    xor eax, eax
    mov r10, [rsp + 16]
.cyc_loop:
    cmp eax, ecx
    jae .no_cycle
    cmp [rbx + Pm4DecCtx.active_va0 + rax * 8], r10
    je .cycle_hit
    inc eax
    jmp .cyc_loop
.cycle_hit:
    mov rax, [rbx + Pm4DecCtx.stats]
    test rax, rax
    jz .emit_cyc
    inc dword [rax + Pm4DecodeStats.ib_cycles]
    inc dword [rax + Pm4DecodeStats.packets_err]
.emit_cyc:
    mov rdi, rbx
    call _out_indent
    mov rdi, rbx
    lea rsi, [s_ib_cycle]
    call _out_cstr
    mov rdi, rbx
    mov rsi, [rsp + 16]
    call _out_hex0x
    mov rdi, rbx
    mov sil, 10
    call _out_ch
    jmp .done

.no_cycle:
    // Depth limit check
    mov eax, [rbx + Pm4DecCtx.ib_depth]
    cmp eax, [rbx + Pm4DecCtx.max_depth]
    jb .depth_ok
    mov rax, [rbx + Pm4DecCtx.stats]
    test rax, rax
    jz .emit_depth
    inc dword [rax + Pm4DecodeStats.ib_depth_hits]
    inc dword [rax + Pm4DecodeStats.packets_err]
.emit_depth:
    mov rdi, rbx
    call _out_indent
    mov rdi, rbx
    lea rsi, [s_ib_depth]
    call _out_cstr
    mov rdi, rbx
    mov rsi, [rsp + 16]
    call _out_hex0x
    mov rdi, rbx
    mov sil, 10
    call _out_ch
    jmp .done

.depth_ok:
    // Call caller resolver(ctx, gpu_va, ib_bytes, &Pm4IbSpan) -> rax=1 if resolved
    mov qword [rsp + 0], 0
    mov qword [rsp + 8], 0
    mov rdi, [r12 + Pm4DecodeOpts.ib_ctx]
    mov rsi, [rsp + 16]
    mov rdx, [rsp + 24]
    mov rcx, rsp
    call r13                                // advise:contract cb_ib_resolve
    test rax, rax
    jnz .resolved
    mov rdi, rbx
    call _out_indent
    mov rdi, rbx
    lea rsi, [s_ib_unres]
    call _out_cstr
    mov rdi, rbx
    mov rsi, [rsp + 16]
    call _out_hex0x
    mov rdi, rbx
    mov sil, 10
    call _out_ch
    jmp .done

.resolved:
    mov rax, [rbx + Pm4DecCtx.stats]
    test rax, rax
    jz .emit_enter
    inc dword [rax + Pm4DecodeStats.ib_followed]
.emit_enter:
    mov rdi, rbx
    call _out_indent
    mov rdi, rbx
    lea rsi, [s_ib_enter]
    call _out_cstr
    mov rdi, rbx
    mov rsi, [rsp + 16]
    call _out_hex0x
    mov rdi, rbx
    lea rsi, [s_ib_open]
    call _out_cstr

    // Push VA onto active stack and increment ib_depth
    mov eax, [rbx + Pm4DecCtx.ib_depth]
    mov r10, [rsp + 16]
    mov [rbx + Pm4DecCtx.active_va0 + rax * 8], r10
    inc dword [rbx + Pm4DecCtx.ib_depth]

    // Recurse on min(ib_bytes, span.len)
    mov rsi, [rsp + 0]                      // span.ptr
    mov rdx, [rsp + 8]                      // span.len
    mov rax, [rsp + 24]                     // ib_bytes
    cmp rdx, rax
    jbe .use_span_len
    mov rdx, rax
.use_span_len:
    mov rdi, rbx
    call _decode_buffer

    // Pop VA & decrement ib_depth
    dec dword [rbx + Pm4DecCtx.ib_depth]
    mov rdi, rbx
    call _out_indent
    mov rdi, rbx
    lea rsi, [s_ib_close]
    call _out_cstr
.done:
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// _decode_buffer(rdi=ctx, rsi=u8* stream, rdx=stream_len)
// Walks command stream buffer for AMD or Adreno vendor, never over-reads stream_len.
_decode_buffer:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    // [rsp+0]  = stream_base
    // [rsp+8]  = stream_len (bytes)
    // [rsp+16] = byte_off (cursor)
    // [rsp+24] = hdr (u32)
    // [rsp+32] = payload_dw (u32)
    // [rsp+40] = KhdPktOpcode* (or 0)
    mov rbx, rdi
    mov [rsp + 0], rsi
    mov [rsp + 8], rdx
    mov qword [rsp + 16], 0
    mov r12, [rbx + Pm4DecCtx.opts]

.pkt_loop:
    mov r13, [rsp + 16]                     // byte_off
    mov rax, [rsp + 8]
    sub rax, r13                            // remaining bytes
    jz .done
    cmp rax, 4
    jae .have_hdr
    // Unaligned tail (< 4 bytes)
    mov rcx, [rbx + Pm4DecCtx.stats]
    test rcx, rcx
    jz .emit_tail
    inc dword [rcx + Pm4DecodeStats.packets_err]
.emit_tail:
    push rax
    mov rdi, rbx
    mov rsi, r13
    call _emit_offset_prefix
    mov rdi, rbx
    lea rsi, [s_err_tail]
    call _out_cstr
    pop rsi
    mov rdi, rbx
    call _out_dec
    mov rdi, rbx
    lea rsi, [s_bytes_nl]
    call _out_cstr
    jmp .done

.have_hdr:
    mov r14, [rsp + 0]
    add r14, r13                            // r14 = u32* pkt_ptr
    mov r15d, [r14]                         // r15d = hdr
    mov [rsp + 24], r15

    // Dispatch by vendor
    cmp dword [r12 + Pm4DecodeOpts.vendor], khd.KHD_VENDOR_QCOM
    je .decode_adreno

// ---------------- AMD PM4 Decode ----------------
.decode_amd:
    mov eax, r15d
    shr eax, 30                             // pkt_type = hdr[31:30]
    cmp eax, 3
    je .amd_type3
    cmp eax, 2
    je .amd_type2
    cmp eax, 0
    je .amd_type0
    // Type 1: reserved/invalid
    mov rcx, [rbx + Pm4DecCtx.stats]
    test rcx, rcx
    jz .amd_t1_msg
    inc dword [rcx + Pm4DecodeStats.packets_err]
.amd_t1_msg:
    mov rdi, rbx
    mov rsi, r13
    call _emit_offset_prefix
    mov rdi, rbx
    lea rsi, [s_err_amd_t1]
    call _out_cstr
    mov rdi, rbx
    mov esi, r15d
    mov edx, 8
    call _out_hex_fixed
    mov rdi, rbx
    mov sil, 10
    call _out_ch
    add qword [rsp + 16], 4
    jmp .pkt_loop

.amd_type2:
    // Header-only Type-2 filler
    mov eax, [r12 + Pm4DecodeOpts.view_mask]
    test eax, PM4_VIEW_RAW
    jz .amd_t2_sym
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r14
    mov ecx, 1
    call _emit_raw_line
.amd_t2_sym:
    mov eax, [r12 + Pm4DecodeOpts.view_mask]
    test eax, PM4_VIEW_SYMBOLIC | PM4_VIEW_BITFIELD
    jz .amd_t2_done
    mov rdi, rbx
    mov rsi, r13
    call _emit_offset_prefix
    mov rdi, rbx
    lea rsi, [s_amd_t2_msg]
    call _out_cstr
    mov rdi, rbx
    mov esi, r15d
    mov edx, 8
    call _out_hex_fixed
    mov rdi, rbx
    lea rsi, [s_rparen_nl]
    call _out_cstr
.amd_t2_done:
    mov rcx, [rbx + Pm4DecCtx.stats]
    test rcx, rcx
    jz .amd_t2_adv
    inc dword [rcx + Pm4DecodeStats.packets_ok]
.amd_t2_adv:
    add qword [rsp + 16], 4
    jmp .pkt_loop

.amd_type0:
    // Type-0: base_reg = hdr[15:0], count = hdr[29:16] + 1
    mov eax, r15d
    shr eax, 16
    and eax, 0x3fff
    inc eax                                 // payload_dw
    mov [rsp + 32], eax
    // Bounds check: (1 + payload_dw) * 4 <= remaining
    lea rcx, [rax + 1]
    shl rcx, 2
    mov rdx, [rsp + 8]
    sub rdx, r13
    cmp rcx, rdx
    ja .pkt_truncated

    mov eax, [r12 + Pm4DecodeOpts.view_mask]
    test eax, PM4_VIEW_RAW
    jz .amd_t0_sym
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r14
    mov ecx, [rsp + 32]
    inc ecx
    call _emit_raw_line
.amd_t0_sym:
    mov eax, [r12 + Pm4DecodeOpts.view_mask]
    test eax, PM4_VIEW_SYMBOLIC | PM4_VIEW_BITFIELD
    jz .amd_t0_ok
    mov rdi, rbx
    mov rsi, r13
    call _emit_offset_prefix
    mov rdi, rbx
    lea rsi, [s_amd_t0_msg]
    call _out_cstr
    mov eax, r15d
    and eax, 0xffff
    shl eax, 2
    mov rdi, rbx
    mov esi, eax
    call _out_hex0x
    mov rdi, rbx
    lea rsi, [s_cnt_sp]
    call _out_cstr
    mov rdi, rbx
    mov esi, [rsp + 32]
    call _out_dec
    mov rdi, rbx
    lea rsi, [s_dw_nl]
    call _out_cstr
    // Expand Type-0 registers in MMIO space
    xor ecx, ecx
.amd_t0_rloop:
    cmp ecx, [rsp + 32]
    jae .amd_t0_ok
    push rcx
    mov eax, r15d
    and eax, 0xffff
    add eax, ecx
    shl eax, 2                              // byte offset
    mov rdi, rbx
    mov esi, khd.KHD_SPACE_AMD_MMIO
    mov edx, eax
    mov ecx, [r14 + 4 + rcx * 4]
    call _decode_reg_write_one
    pop rcx
    inc ecx
    jmp .amd_t0_rloop
.amd_t0_ok:
    mov rcx, [rbx + Pm4DecCtx.stats]
    test rcx, rcx
    jz .amd_t0_adv
    inc dword [rcx + Pm4DecodeStats.packets_ok]
.amd_t0_adv:
    mov eax, [rsp + 32]
    inc eax
    shl rax, 2
    add [rsp + 16], rax
    jmp .pkt_loop

.amd_type3:
    // Check special header-only NOP: 0xffff1000 (count=0x3fff, op=0x10)
    mov eax, r15d
    and eax, 0xfffffffc                     // ignore shader_type/predicate bits
    cmp eax, 0xffff1000
    jne .amd_t3_normal_cnt
    mov dword [rsp + 32], 0                 // 0 payload dwords!
    jmp .amd_t3_bounds
.amd_t3_normal_cnt:
    mov eax, r15d
    shr eax, 16
    and eax, 0x3fff
    inc eax                                 // payload_dw = count + 1
    mov [rsp + 32], eax
.amd_t3_bounds:
    mov eax, [rsp + 32]
    lea rcx, [rax + 1]
    shl rcx, 2
    mov rdx, [rsp + 8]
    sub rdx, r13
    cmp rcx, rdx
    ja .pkt_truncated

    // RAW view
    mov eax, [r12 + Pm4DecodeOpts.view_mask]
    test eax, PM4_VIEW_RAW
    jz .amd_t3_lookup
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r14
    mov ecx, [rsp + 32]
    inc ecx
    call _emit_raw_line

.amd_t3_lookup:
    // Lookup opcode in KHD via O(log n) khd_find_opcode
    mov eax, r15d
    shr eax, 8
    and eax, 0xff                           // opcode
    mov rdi, [r12 + Pm4DecodeOpts.khd_base]
    mov esi, khd.KHD_FAM_AMD_TYPE3
    mov edx, eax
    mov ecx, [r12 + Pm4DecodeOpts.gen_mask]
    call klook.khd_find_opcode
    mov [rsp + 40], rax

    // Emit symbolic header line
    mov ecx, [r12 + Pm4DecodeOpts.view_mask]
    test ecx, PM4_VIEW_SYMBOLIC | PM4_VIEW_BITFIELD
    jz .amd_t3_body
    mov rdi, rbx
    mov rsi, r13
    call _emit_offset_prefix
    mov rdi, rbx
    lea rsi, [s_amd_t3_pfx]
    call _out_cstr
    mov rax, [rsp + 40]
    test rax, rax
    jnz .amd_t3_op_known
    // Undescribed opcode
    mov rcx, [rbx + Pm4DecCtx.stats]
    test rcx, rcx
    jz .amd_t3_emit_undesc
    inc dword [rcx + Pm4DecodeStats.undescribed_ops]
.amd_t3_emit_undesc:
    mov rdi, rbx
    lea rsi, [s_undesc_op]
    call _out_cstr
    jmp .amd_t3_hdr_meta
.amd_t3_op_known:
    mov rdi, [r12 + Pm4DecodeOpts.khd_base]
    mov esi, [rax + khd.KhdPktOpcode.name_off]
    call klook.khd_str
    mov rdi, rbx
    mov rsi, rax
    call _out_cstr
.amd_t3_hdr_meta:
    mov rdi, rbx
    lea rsi, [s_op_open]
    call _out_cstr
    mov eax, r15d
    shr eax, 8
    and eax, 0xff
    mov rdi, rbx
    mov esi, eax
    call _out_hex0x
    mov rdi, rbx
    lea rsi, [s_pay_sp]
    call _out_cstr
    mov rdi, rbx
    mov esi, [rsp + 32]
    call _out_dec
    mov rdi, rbx
    lea rsi, [s_dw_sh]
    call _out_cstr
    test r15d, 2                            // shader_type bit 1
    jnz .sh_comp
    lea rsi, [s_sh_gfx]
    jmp .sh_emit
.sh_comp:
    lea rsi, [s_sh_comp]
.sh_emit:
    mov rdi, rbx
    call _out_cstr
    mov rdi, rbx
    lea rsi, [s_rparen_nl]
    call _out_cstr

    // Bitfield header line if VIEW_BITFIELD
    mov ecx, [r12 + Pm4DecodeOpts.view_mask]
    test ecx, PM4_VIEW_BITFIELD
    jz .amd_t3_body
    mov rdi, rbx
    call _out_indent
    mov rdi, rbx
    lea rsi, [s_bits_amd_t3]
    call _out_cstr
    mov eax, r15d
    shr eax, 16
    and eax, 0x3fff
    mov rdi, rbx
    mov esi, eax
    call _out_hex0x
    mov rdi, rbx
    lea rsi, [s_bits_op15_8]
    call _out_cstr
    mov eax, r15d
    shr eax, 8
    and eax, 0xff
    mov rdi, rbx
    mov esi, eax
    call _out_hex0x
    mov rdi, rbx
    lea rsi, [s_bits_sh1]
    call _out_cstr
    mov eax, r15d
    shr eax, 1
    and eax, 1
    mov rdi, rbx
    mov esi, eax
    call _out_dec
    mov rdi, rbx
    lea rsi, [s_bits_pred0]
    call _out_cstr
    mov eax, r15d
    and eax, 1
    mov rdi, rbx
    mov esi, eax
    call _out_dec
    mov rdi, rbx
    mov sil, 10
    call _out_ch

.amd_t3_body:
    mov rax, [rsp + 40]                     // KhdPktOpcode*
    test rax, rax
    jz .amd_t3_ok                           // unknown opcode -> already marked undescribed
    // Validate min_payload <= payload_dw <= max_payload
    mov ecx, [rsp + 32]
    movzx edx, word [rax + khd.KhdPktOpcode.min_payload]
    cmp ecx, edx
    jb .amd_t3_bad_len
    movzx edx, word [rax + khd.KhdPktOpcode.max_payload]
    cmp ecx, edx
    ja .amd_t3_bad_len

    // Check OPF_REG_WRITE (SET_SH_REG, SET_CONTEXT_REG, SET_UCONFIG_REG, *_INDEX)
    mov edx, [rax + khd.KhdPktOpcode.flags]
    test edx, khd.KHD_OPF_REG_WRITE
    jz .amd_t3_fields
    // Expand consecutive register writes!
    movzx esi, word [rax + khd.KhdPktOpcode.reg_space_id]
    mov rdi, [r12 + Pm4DecodeOpts.khd_base]
    call klook.khd_find_space
    xor r8d, r8d
    test rax, rax
    jz .amd_reg_loop_init
    mov r8, [rax + khd.KhdSpace.base_addr]
.amd_reg_loop_init:
    mov rax, [rsp + 40]
    movzx r9d, word [rax + khd.KhdPktOpcode.reg_space_id]
    mov r10d, [r14 + 4]                     // payload[0] = reg_offset
    and r10d, 0xffff                        // low 16 bits = dword offset from space base
    mov ecx, 1                              // i = 1..payload_dw-1
.amd_reg_loop:
    cmp ecx, [rsp + 32]
    jae .amd_t3_ok
    push rcx
    push r8
    push r9
    push r10
    lea edx, [r10d + ecx - 1]
    shl edx, 2                              // dword offset -> byte offset
    add rdx, r8                             // + space.base_addr
    mov rdi, rbx
    mov esi, r9d
    mov ecx, [r14 + 4 + rcx * 4]            // payload[i]
    call _decode_reg_write_one
    pop r10
    pop r9
    pop r8
    pop rcx
    inc ecx
    jmp .amd_reg_loop

.amd_t3_fields:
    mov rdi, rbx
    mov rsi, [rsp + 40]
    lea rdx, [r14 + 4]
    mov ecx, [rsp + 32]
    call _decode_pkt_fields

    // Check OPF_NESTED_IB
    mov rax, [rsp + 40]
    test dword [rax + khd.KhdPktOpcode.flags], khd.KHD_OPF_NESTED_IB
    jz .amd_t3_ok
    mov rdi, rbx
    mov rsi, rax
    lea rdx, [r14 + 4]
    mov ecx, [rsp + 32]
    call _follow_ib
    jmp .amd_t3_ok

.amd_t3_bad_len:
    mov rcx, [rbx + Pm4DecCtx.stats]
    test rcx, rcx
    jz .amd_t3_bl_msg
    inc dword [rcx + Pm4DecodeStats.packets_err]
.amd_t3_bl_msg:
    mov rdi, rbx
    call _out_indent
    mov rdi, rbx
    lea rsi, [s_err_bad_len]
    call _out_cstr
    mov rdi, rbx
    mov esi, [rsp + 32]
    call _out_dec
    mov rdi, rbx
    mov sil, 10
    call _out_ch
    jmp .amd_t3_adv

.amd_t3_ok:
    mov rcx, [rbx + Pm4DecCtx.stats]
    test rcx, rcx
    jz .amd_t3_proto
    inc dword [rcx + Pm4DecodeStats.packets_ok]
.amd_t3_proto:
    mov rdi, rbx
    mov esi, khd.KHD_FAM_AMD_TYPE3
    mov edx, r15d
    shr edx, 8
    and edx, 0xff
    call _check_protocol
.amd_t3_adv:
    mov eax, [rsp + 32]
    inc eax
    shl rax, 2
    add [rsp + 16], rax
    jmp .pkt_loop

// ---------------- Adreno A7xx PM4 Decode ----------------
.decode_adreno:
    mov eax, r15d
    shr eax, 28                             // top nibble: 4 or 7
    cmp eax, 4
    je .adr_type4
    cmp eax, 7
    je .adr_type7
    // Unknown Adreno packet type
    mov rcx, [rbx + Pm4DecCtx.stats]
    test rcx, rcx
    jz .adr_unk_msg
    inc dword [rcx + Pm4DecodeStats.packets_err]
.adr_unk_msg:
    mov rdi, rbx
    mov rsi, r13
    call _emit_offset_prefix
    mov rdi, rbx
    lea rsi, [s_err_adr_type]
    call _out_cstr
    mov rdi, rbx
    mov esi, r15d
    mov edx, 8
    call _out_hex_fixed
    mov rdi, rbx
    mov sil, 10
    call _out_ch
    add qword [rsp + 16], 4
    jmp .pkt_loop

.adr_type4:
    // Validate Type-4 odd parity + reserved bit 26
    // cnt = hdr[6:0], p_cnt = hdr[7], reg = hdr[25:8], rsv = hdr[26], p_reg = hdr[27]
    test r15d, 0x04000000                   // bit 26 must be 0
    jnz .adr_t4_parity_err
    mov edi, r15d
    and edi, 0x7f
    call pm4_odd_parity
    mov ecx, r15d
    shr ecx, 7
    and ecx, 1
    cmp eax, ecx
    jne .adr_t4_parity_err
    mov edi, r15d
    shr edi, 8
    and edi, 0x3ffff
    call pm4_odd_parity
    mov ecx, r15d
    shr ecx, 27
    and ecx, 1
    cmp eax, ecx
    jne .adr_t4_parity_err

    // Valid Type-4 header: payload_dw = hdr & 0x7f
    mov eax, r15d
    and eax, 0x7f
    mov [rsp + 32], eax
    lea rcx, [rax + 1]
    shl rcx, 2
    mov rdx, [rsp + 8]
    sub rdx, r13
    cmp rcx, rdx
    ja .pkt_truncated

    mov eax, [r12 + Pm4DecodeOpts.view_mask]
    test eax, PM4_VIEW_RAW
    jz .adr_t4_sym
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r14
    mov ecx, [rsp + 32]
    inc ecx
    call _emit_raw_line

.adr_t4_sym:
    mov eax, [r12 + Pm4DecodeOpts.view_mask]
    test eax, PM4_VIEW_SYMBOLIC | PM4_VIEW_BITFIELD
    jz .adr_t4_ok
    mov rdi, rbx
    mov rsi, r13
    call _emit_offset_prefix
    mov rdi, rbx
    lea rsi, [s_adr_t4_msg]
    call _out_cstr
    mov eax, r15d
    shr eax, 8
    and eax, 0x3ffff
    mov rdi, rbx
    mov esi, eax
    call _out_hex0x
    mov rdi, rbx
    lea rsi, [s_cnt_sp]
    call _out_cstr
    mov rdi, rbx
    mov esi, [rsp + 32]
    call _out_dec
    mov rdi, rbx
    lea rsi, [s_dw_nl]
    call _out_cstr

    // Bitfield header if VIEW_BITFIELD
    mov ecx, [r12 + Pm4DecodeOpts.view_mask]
    test ecx, PM4_VIEW_BITFIELD
    jz .adr_t4_regs
    mov rdi, rbx
    call _out_indent
    mov rdi, rbx
    lea rsi, [s_bits_adr_t4]
    call _out_cstr
    mov eax, r15d
    shr eax, 27
    and eax, 1
    mov rdi, rbx
    mov esi, eax
    call _out_dec
    mov rdi, rbx
    lea rsi, [s_bits_reg25_8]
    call _out_cstr
    mov eax, r15d
    shr eax, 8
    and eax, 0x3ffff
    mov rdi, rbx
    mov esi, eax
    call _out_hex0x
    mov rdi, rbx
    lea rsi, [s_bits_pcnt7]
    call _out_cstr
    mov eax, r15d
    shr eax, 7
    and eax, 1
    mov rdi, rbx
    mov esi, eax
    call _out_dec
    mov rdi, rbx
    lea rsi, [s_bits_cnt6_0]
    call _out_cstr
    mov eax, r15d
    and eax, 0x7f
    mov rdi, rbx
    mov esi, eax
    call _out_dec
    mov rdi, rbx
    mov sil, 10
    call _out_ch

.adr_t4_regs:
    xor ecx, ecx
.adr_t4_rloop:
    cmp ecx, [rsp + 32]
    jae .adr_t4_ok
    push rcx
    mov eax, r15d
    shr eax, 8
    and eax, 0x3ffff
    add eax, ecx                            // Adreno dword register index
    mov rdi, rbx
    mov esi, khd.KHD_SPACE_ADRENO_REG
    mov edx, eax
    mov ecx, [r14 + 4 + rcx * 4]
    call _decode_reg_write_one
    pop rcx
    inc ecx
    jmp .adr_t4_rloop

.adr_t4_ok:
    mov rcx, [rbx + Pm4DecCtx.stats]
    test rcx, rcx
    jz .adr_t4_adv
    inc dword [rcx + Pm4DecodeStats.packets_ok]
.adr_t4_adv:
    mov eax, [rsp + 32]
    inc eax
    shl rax, 2
    add [rsp + 16], rax
    jmp .pkt_loop

.adr_t4_parity_err:
    mov rcx, [rbx + Pm4DecCtx.stats]
    test rcx, rcx
    jz .adr_t4_pe_msg
    inc dword [rcx + Pm4DecodeStats.parity_errs]
    inc dword [rcx + Pm4DecodeStats.packets_err]
.adr_t4_pe_msg:
    mov rdi, rbx
    mov rsi, r13
    call _emit_offset_prefix
    mov rdi, rbx
    lea rsi, [s_err_adr_t4_par]
    call _out_cstr
    mov rdi, rbx
    mov esi, r15d
    mov edx, 8
    call _out_hex_fixed
    mov rdi, rbx
    mov sil, 10
    call _out_ch
    add qword [rsp + 16], 4
    jmp .pkt_loop

.adr_type7:
    // Validate Type-7 odd parity + reserved bits [27:24] and bit [14]
    test r15d, 0x0f004000
    jnz .adr_t7_parity_err
    mov edi, r15d
    and edi, 0x3fff
    call pm4_odd_parity
    mov ecx, r15d
    shr ecx, 15
    and ecx, 1
    cmp eax, ecx
    jne .adr_t7_parity_err
    mov edi, r15d
    shr edi, 16
    and edi, 0x7f
    call pm4_odd_parity
    mov ecx, r15d
    shr ecx, 23
    and ecx, 1
    cmp eax, ecx
    jne .adr_t7_parity_err

    // Valid Type-7 header: payload_dw = hdr & 0x3fff
    mov eax, r15d
    and eax, 0x3fff
    mov [rsp + 32], eax
    lea rcx, [rax + 1]
    shl rcx, 2
    mov rdx, [rsp + 8]
    sub rdx, r13
    cmp rcx, rdx
    ja .pkt_truncated

    mov eax, [r12 + Pm4DecodeOpts.view_mask]
    test eax, PM4_VIEW_RAW
    jz .adr_t7_lookup
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r14
    mov ecx, [rsp + 32]
    inc ecx
    call _emit_raw_line

.adr_t7_lookup:
    mov eax, r15d
    shr eax, 16
    and eax, 0x7f                           // 7-bit opcode
    mov rdi, [r12 + Pm4DecodeOpts.khd_base]
    mov esi, khd.KHD_FAM_ADRENO_TYPE7
    mov edx, eax
    mov ecx, [r12 + Pm4DecodeOpts.gen_mask]
    call klook.khd_find_opcode
    mov [rsp + 40], rax

    mov ecx, [r12 + Pm4DecodeOpts.view_mask]
    test ecx, PM4_VIEW_SYMBOLIC | PM4_VIEW_BITFIELD
    jz .adr_t7_body
    mov rdi, rbx
    mov rsi, r13
    call _emit_offset_prefix
    mov rdi, rbx
    lea rsi, [s_adr_t7_pfx]
    call _out_cstr
    mov rax, [rsp + 40]
    test rax, rax
    jnz .adr_t7_op_known
    mov rcx, [rbx + Pm4DecCtx.stats]
    test rcx, rcx
    jz .adr_t7_emit_undesc
    inc dword [rcx + Pm4DecodeStats.undescribed_ops]
.adr_t7_emit_undesc:
    mov rdi, rbx
    lea rsi, [s_undesc_op]
    call _out_cstr
    jmp .adr_t7_hdr_meta
.adr_t7_op_known:
    mov rdi, [r12 + Pm4DecodeOpts.khd_base]
    mov esi, [rax + khd.KhdPktOpcode.name_off]
    call klook.khd_str
    mov rdi, rbx
    mov rsi, rax
    call _out_cstr
.adr_t7_hdr_meta:
    mov rdi, rbx
    lea rsi, [s_op_open]
    call _out_cstr
    mov eax, r15d
    shr eax, 16
    and eax, 0x7f
    mov rdi, rbx
    mov esi, eax
    call _out_hex0x
    mov rdi, rbx
    lea rsi, [s_pay_sp]
    call _out_cstr
    mov rdi, rbx
    mov esi, [rsp + 32]
    call _out_dec
    mov rdi, rbx
    lea rsi, [s_dw_rparen_nl]
    call _out_cstr

    mov ecx, [r12 + Pm4DecodeOpts.view_mask]
    test ecx, PM4_VIEW_BITFIELD
    jz .adr_t7_body
    mov rdi, rbx
    call _out_indent
    mov rdi, rbx
    lea rsi, [s_bits_adr_t7]
    call _out_cstr
    mov eax, r15d
    shr eax, 23
    and eax, 1
    mov rdi, rbx
    mov esi, eax
    call _out_dec
    mov rdi, rbx
    lea rsi, [s_bits_op22_16]
    call _out_cstr
    mov eax, r15d
    shr eax, 16
    and eax, 0x7f
    mov rdi, rbx
    mov esi, eax
    call _out_hex0x
    mov rdi, rbx
    lea rsi, [s_bits_pcnt15]
    call _out_cstr
    mov eax, r15d
    shr eax, 15
    and eax, 1
    mov rdi, rbx
    mov esi, eax
    call _out_dec
    mov rdi, rbx
    lea rsi, [s_bits_cnt13_0]
    call _out_cstr
    mov eax, r15d
    and eax, 0x3fff
    mov rdi, rbx
    mov esi, eax
    call _out_dec
    mov rdi, rbx
    mov sil, 10
    call _out_ch

.adr_t7_body:
    mov rax, [rsp + 40]
    test rax, rax
    jz .adr_t7_ok
    mov ecx, [rsp + 32]
    movzx edx, word [rax + khd.KhdPktOpcode.min_payload]
    cmp ecx, edx
    jb .adr_t7_bad_len
    movzx edx, word [rax + khd.KhdPktOpcode.max_payload]
    cmp ecx, edx
    ja .adr_t7_bad_len

    mov rdi, rbx
    mov rsi, rax
    lea rdx, [r14 + 4]
    mov ecx, [rsp + 32]
    call _decode_pkt_fields

    mov rax, [rsp + 40]
    test dword [rax + khd.KhdPktOpcode.flags], khd.KHD_OPF_NESTED_IB
    jz .adr_t7_ok
    mov rdi, rbx
    mov rsi, rax
    lea rdx, [r14 + 4]
    mov ecx, [rsp + 32]
    call _follow_ib
    jmp .adr_t7_ok

.adr_t7_bad_len:
    mov rcx, [rbx + Pm4DecCtx.stats]
    test rcx, rcx
    jz .adr_t7_bl_msg
    inc dword [rcx + Pm4DecodeStats.packets_err]
.adr_t7_bl_msg:
    mov rdi, rbx
    call _out_indent
    mov rdi, rbx
    lea rsi, [s_err_bad_len]
    call _out_cstr
    mov rdi, rbx
    mov esi, [rsp + 32]
    call _out_dec
    mov rdi, rbx
    mov sil, 10
    call _out_ch
    jmp .adr_t7_adv

.adr_t7_ok:
    mov rcx, [rbx + Pm4DecCtx.stats]
    test rcx, rcx
    jz .adr_t7_proto
    inc dword [rcx + Pm4DecodeStats.packets_ok]
.adr_t7_proto:
    mov rdi, rbx
    mov esi, khd.KHD_FAM_ADRENO_TYPE7
    mov edx, r15d
    shr edx, 16
    and edx, 0x7f
    call _check_protocol
.adr_t7_adv:
    mov eax, [rsp + 32]
    inc eax
    shl rax, 2
    add [rsp + 16], rax
    jmp .pkt_loop

.adr_t7_parity_err:
    mov rcx, [rbx + Pm4DecCtx.stats]
    test rcx, rcx
    jz .adr_t7_pe_msg
    inc dword [rcx + Pm4DecodeStats.parity_errs]
    inc dword [rcx + Pm4DecodeStats.packets_err]
.adr_t7_pe_msg:
    mov rdi, rbx
    mov rsi, r13
    call _emit_offset_prefix
    mov rdi, rbx
    lea rsi, [s_err_adr_t7_par]
    call _out_cstr
    mov rdi, rbx
    mov esi, r15d
    mov edx, 8
    call _out_hex_fixed
    mov rdi, rbx
    mov sil, 10
    call _out_ch
    add qword [rsp + 16], 4
    jmp .pkt_loop

.pkt_truncated:
    mov rcx, [rbx + Pm4DecCtx.stats]
    test rcx, rcx
    jz .trunc_msg
    inc dword [rcx + Pm4DecodeStats.packets_err]
.trunc_msg:
    mov rdi, rbx
    mov rsi, r13
    call _emit_offset_prefix
    mov rdi, rbx
    lea rsi, [s_err_trunc]
    call _out_cstr
    mov rdi, rbx
    mov esi, [rsp + 32]
    inc esi
    call _out_dec
    mov rdi, rbx
    lea rsi, [s_trunc_have]
    call _out_cstr
    mov rax, [rsp + 8]
    sub rax, r13
    shr rax, 2
    mov rdi, rbx
    mov rsi, rax
    call _out_dec
    mov rdi, rbx
    lea rsi, [s_trunc_hdr]
    call _out_cstr
    mov rdi, rbx
    mov esi, r15d
    mov edx, 8
    call _out_hex_fixed
    mov rdi, rbx
    lea rsi, [s_rparen_nl]
    call _out_cstr

.done:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// pm4_decode_stream(rdi=Pm4DecodeOpts*, rsi=stream, rdx=len, rcx=out_buf, r8=out_cap, r9=Pm4DecodeStats*) -> rax
pm4_decode_stream:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 128                            // [rsp+0..111] = Pm4DecCtx

    test rdi, rdi
    jz .bad_args
    test rcx, rcx
    jz .bad_args
    test rdx, rdx
    jz .stream_ptr_ok
    test rsi, rsi
    jz .bad_args
.stream_ptr_ok:
    mov r12, rdi                            // opts
    mov r13, rsi                            // stream
    mov r14, rdx                            // len
    mov r15, r9                             // stats (optional)
    mov [rsp + Pm4DecCtx.opts], r12
    mov [rsp + Pm4DecCtx.out_buf], rcx
    mov [rsp + Pm4DecCtx.out_cap], r8
    mov qword [rsp + Pm4DecCtx.out_pos], 0
    mov [rsp + Pm4DecCtx.stats], r15
    mov dword [rsp + Pm4DecCtx.ib_depth], 0
    mov dword [rsp + Pm4DecCtx.proto_state], 0

    // Zero caller stats struct if provided
    test r15, r15
    jz .no_zero_stats
    xor eax, eax
    mov [r15 + 0], rax
    mov [r15 + 8], rax
    mov [r15 + 16], rax
    mov [r15 + 24], rax
    mov [r15 + 32], rax
    mov [r15 + 40], rax
.no_zero_stats:

    // Validate KHD binary table before decoding
    mov rdi, [r12 + Pm4DecodeOpts.khd_base]
    mov rsi, [r12 + Pm4DecodeOpts.khd_len]
    call klook.khd_validate
    test eax, eax
    jnz .bad_args

    // Resolve max_ib_depth
    mov eax, [r12 + Pm4DecodeOpts.max_ib_depth]
    test eax, eax
    jnz .have_depth
    mov eax, PM4_DEFAULT_IB_DEPTH
.have_depth:
    cmp eax, PM4_MAX_IB_DEPTH
    jbe .depth_clamped
    mov eax, PM4_MAX_IB_DEPTH
.depth_clamped:
    mov [rsp + Pm4DecCtx.max_depth], eax

    // Decode top-level stream
    mov rdi, rsp
    mov rsi, r13
    mov rdx, r14
    call _decode_buffer

    // End-of-stream stateful protocol check: must return to idle state 0
    test dword [r12 + Pm4DecodeOpts.view_mask], PM4_VIEW_PROTOCOL
    jz .after_proto_eof
    mov eax, [rsp + Pm4DecCtx.proto_state]
    test eax, eax
    jz .after_proto_eof
    test r15, r15
    jz .emit_proto_eof
    inc dword [r15 + Pm4DecodeStats.proto_errs]
    inc dword [r15 + Pm4DecodeStats.packets_err]
.emit_proto_eof:
    mov rdi, rsp
    lea rsi, [s_proto_eof1]
    call _out_cstr
    mov rdi, rsp
    mov esi, [rsp + Pm4DecCtx.proto_state]
    call _out_dec
    mov rdi, rsp
    lea rsi, [s_proto_eof2]
    call _out_cstr
.after_proto_eof:

    // Record bytes_written
    mov rax, [rsp + Pm4DecCtx.out_pos]
    test r15, r15
    jz .ret_ok
    mov [r15 + Pm4DecodeStats.bytes_written], rax
    cmp dword [r15 + Pm4DecodeStats.packets_err], 0
    jne .ret_has_err
.ret_ok:
    xor eax, eax
    jmp .done
.ret_has_err:
    mov eax, PM4_DEC_HAS_ERRORS
    jmp .done
.bad_args:
    mov rax, PM4_DEC_BAD_ARGS
.done:
    add rsp, 128
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// _check_protocol(rdi=Pm4DecCtx*, esi=family_id, edx=opcode)
// Validates stateful protocol edge transitions when PM4_VIEW_PROTOCOL is enabled.
_check_protocol:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi                            // ctx
    mov r12, [rbx + Pm4DecCtx.opts]
    test dword [r12 + Pm4DecodeOpts.view_mask], PM4_VIEW_PROTOCOL
    jz .cp_ret

    mov r13d, edx                           // opcode
    mov rdi, [r12 + Pm4DecodeOpts.khd_base]
    mov ecx, [r12 + Pm4DecodeOpts.gen_mask]
    mov r8d, [rbx + Pm4DecCtx.proto_state]
    call klook.khd_proto_step
    cmp rax, khd.KHD_PROTO_OK
    je .cp_ok
    cmp rax, khd.KHD_PROTO_VIOLATION
    jne .cp_ret

    // Protocol violation: rdx = first matching KhdProtocol*
    mov r14, rdx
    mov rax, [rbx + Pm4DecCtx.stats]
    test rax, rax
    jz .cp_emit
    inc dword [rax + Pm4DecodeStats.proto_errs]
    inc dword [rax + Pm4DecodeStats.packets_err]
.cp_emit:
    mov rdi, rbx
    call _out_indent
    mov rdi, rbx
    lea rsi, [s_proto_err1]
    call _out_cstr
    mov rdi, [r12 + Pm4DecodeOpts.khd_base]
    mov esi, [r14 + khd.KhdProtocol.name_off]
    call klook.khd_str
    mov rdi, rbx
    mov rsi, rax
    call _out_cstr
    mov rdi, rbx
    lea rsi, [s_proto_err2]
    call _out_cstr
    mov rdi, rbx
    mov esi, r13d
    call _out_hex0x
    mov rdi, rbx
    lea rsi, [s_proto_err3]
    call _out_cstr
    mov rdi, rbx
    mov esi, [rbx + Pm4DecCtx.proto_state]
    call _out_dec
    mov rdi, rbx
    lea rsi, [s_proto_err4]
    call _out_cstr
    mov rdi, rbx
    movzx esi, word [r14 + khd.KhdProtocol.from_state]
    call _out_dec
    mov rdi, rbx
    lea rsi, [s_proto_err5]
    call _out_cstr
    jmp .cp_ret

.cp_ok:
    mov [rbx + Pm4DecCtx.proto_state], edx
.cp_ret:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ---- Read-only format strings ----
s_proto_err1:   byte "  PROTOCOL_ERR: ", 0
s_proto_err2:   byte " (op=", 0
s_proto_err3:   byte ") invalid in state ", 0
s_proto_err4:   byte " (expected state ", 0
s_proto_err5:   byte ")\n", 0
s_proto_eof1:   byte "PROTOCOL_ERR: stream ended in non-idle state ", 0
s_proto_eof2:   byte " (expected state 0)\n", 0
s_plus_0x:      byte "+0x", 0
s_colon_sp:     byte ": ", 0
s_raw_open:     byte "RAW [", 0
s_dw_close:     byte " dw]", 0
s_reg_pfx:      byte "  REG ", 0
s_unk_space:    byte "UNK_SPACE", 0
s_rbrack_sp:    byte "] ", 0
s_rbrack_eq:    byte "]=", 0
s_undesc:       byte "undescribed", 0
s_undesc_op:    byte "undescribed_opcode", 0
s_eq_0x:        byte " = 0x", 0
s_brace_open:   byte " {", 0
s_comma_sp:     byte ", ", 0
s_fields_pfx:   byte "  FIELDS: ", 0
s_at_w:         byte "@w", 0
s_amd_t3_pfx:   byte "AMD_PM4_TYPE3 ", 0
s_amd_t2_msg:   byte "AMD_PM4_TYPE2 FILLER (hdr=0x", 0
s_amd_t0_msg:   byte "AMD_PM4_TYPE0 REG_WRITE (base=", 0
s_adr_t4_msg:   byte "ADRENO_PM4_TYPE4 REG_WRITE (reg=", 0
s_adr_t7_pfx:   byte "ADRENO_PM4_TYPE7 ", 0
s_op_open:      byte " (op=", 0
s_pay_sp:       byte ", payload=", 0
s_dw_sh:        byte " dw, shader=", 0
s_sh_gfx:       byte "GFX", 0
s_sh_comp:      byte "COMPUTE", 0
s_dw_rparen_nl: byte " dw)", 10, 0
s_rparen_nl:    byte ")", 10, 0
s_cnt_sp:       byte ", count=", 0
s_dw_nl:        byte " dw)", 10, 0
s_bits_amd_t3:  byte "  BITS hdr: [31:30]=3 [29:16]=", 0
s_bits_op15_8:  byte " [15:8]=", 0
s_bits_sh1:     byte " [1]=", 0
s_bits_pred0:   byte " [0]=", 0
s_bits_adr_t4:  byte "  BITS hdr: [31:28]=4 [27]=", 0
s_bits_reg25_8: byte " [25:8]=", 0
s_bits_pcnt7:   byte " [7]=", 0
s_bits_cnt6_0:  byte " [6:0]=", 0
s_bits_adr_t7:  byte "  BITS hdr: [31:28]=7 [23]=", 0
s_bits_op22_16: byte " [22:16]=", 0
s_bits_pcnt15:  byte " [15]=", 0
s_bits_cnt13_0: byte " [13:0]=", 0
s_ib_no_res:    byte "  IB no resolver: ", 0
s_ib_cycle:     byte "  ERROR IB cycle detected: ", 0
s_ib_depth:     byte "  ERROR IB max depth exceeded: ", 0
s_ib_unres:     byte "  IB unresolved: ", 0
s_ib_enter:     byte "  IB ", 0
s_ib_open:      byte " {", 10, 0
s_ib_close:     byte "  }", 10, 0
s_err_tail:     byte "ERROR unaligned tail (", 0
s_bytes_nl:     byte " bytes)", 10, 0
s_err_amd_t1:   byte "ERROR AMD_PM4_TYPE1 undescribed header=0x", 0
s_err_adr_type: byte "ERROR ADRENO undescribed packet type header=0x", 0
s_err_adr_t4_par: byte "ERROR ADRENO_PM4_TYPE4 parity/reserved error header=0x", 0
s_err_adr_t7_par: byte "ERROR ADRENO_PM4_TYPE7 parity/reserved error header=0x", 0
s_err_bad_len:  byte "  ERROR malformed payload length: ", 0
s_err_trunc:    byte "ERROR truncated packet (need ", 0
s_trunc_have:   byte " dw, have ", 0
s_trunc_hdr:    byte " dw, hdr=0x", 0

end
end
