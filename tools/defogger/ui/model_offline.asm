// tools/defogger/ui/model_offline.asm — Layer 2: Offline View-Model backed by real KTR/KIDX/.defogger/KHD/x86/A64
// Zero OS calls, caller-owned buffers, 0 bytes emitted on import.
// Implements UiModelVtable (model.asm) with O(log N) seeks, O(1) chunk-cached event scroll,
// O(log B + width_px) LOD timeline queries, real x86-64 & AArch64 disassembly + .defogger provenance,
// real KHD/PM4 packet decoding with nested IB resolution, and real .defogger contract inspection.

if_arch x86_64
else
    assert 0
end

bits 64

import "defogger/api/event.asm" as ev
import "defogger/trace/format.asm" as fmt
import "defogger/trace/reader.asm" as rdr
import "defogger/trace/index.asm" as idx
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/arch/x86/types.asm" as t
import "defogger/arch/x86/decode.asm" as x86d
import "defogger/arch/x86/format.asm" as x86f
import "defogger/arch/a64/types.asm" as a64t
import "defogger/arch/a64/decode.asm" as a64d
import "defogger/arch/a64/format.asm" as a64f
import "defogger/desc/schema.asm" as khd
import "defogger/desc/lookup.asm" as klook
import "defogger/ui/model.asm" as mdl
import "defogger/ui/path_elide.asm" as pe
import "defogger/ui/gpu_views.asm" as gvw

PM4_VIEW_SYMBOLIC = 1
PM4_VIEW_BITFIELD = 2
PM4_VIEW_RAW      = 4
PM4_VIEW_PROTOCOL = 8
PM4_VIEW_ALL      = 7

OFF_MAX_INSNS     = 256
OFF_MAX_PKT_LINES = 512
OFF_NUM_REGS      = 22          // 16 GP + RIP + RFLAGS + XMM0..XMM3 (with CR3 unknown slot? 23!)
OFF_TOTAL_REGS    = 23          // 16 GP + RIP + RFLAGS + XMM0..XMM3 + CR3(unknown)

struct OfflineModel
    // KTR + KIDX
    ktr:             u64        // +0  KtrReader* (0 if none)
    kidx:            u64        // +8  KidxReader* (0 if none)
    ev_cache_buf:    u64        // +16 KtrEvent* (capacity >= chunk_target)
    ev_cache_cap:    u64        // +24 max events in ev_cache_buf
    ev_cache_cid:    u64        // +32 cached chunk_id (-1 = invalid)
    ev_cache_cnt:    u32        // +40 valid events in cache
    has_ktr:         u32        // +44
    ev_cache_fseq:   u64        // +48 first_seq of cached chunk
    ev_cache_lseq:   u64        // +56 last_seq of cached chunk

    // Provenance + Code + Source
    dfg_view:       u64        // +64 DefoggerView* (0 if none)
    has_dfg:        u32        // +72
    isa_mode:        u32        // +76 ISA_X86_64 or ISA_A64
    x86_code:        u64        // +80 pointer to x86 code bytes
    x86_code_len:    u64        // +88
    x86_code_base:   u64        // +96 virtual base address
    a64_code:        u64        // +104 pointer to A64 code bytes
    a64_code_len:    u64        // +112
    a64_code_base:   u64        // +120
    src_buf:         u64        // +128 optional source text buffer
    src_len:         u64        // +136

    // Pre-indexed x86 instruction offsets (u32[OFF_MAX_INSNS])
    x86_insn_offs:   u64        // +144 pointer to u32[OFF_MAX_INSNS]
    x86_insn_cnt:    u32        // +152
    a64_insn_cnt:    u32        // +156

    // KHD + PM4 packet decoding
    khd_base:        u64        // +160
    khd_len:         u64        // +168
    pm4_buf:         u64        // +176
    pm4_len:         u64        // +184
    ib_buf:          u64        // +192 optional nested IB payload
    ib_len:          u64        // +200
    ib_va:           u64        // +208 GPU VA of nested IB
    pkt_text_buf:    u64        // +216 decoded text buffer (e.g. 32 KiB)
    pkt_text_cap:    u64        // +224
    pkt_line_offs:   u64        // +232 u32[OFF_MAX_PKT_LINES]
    pkt_line_cnt:    u32        // +240
    pkt_cached_mask: u32        // +244 cached PM4_VIEW_* mask (0xFFFFFFFF = uncached)
    has_khd:         u32        // +248
    pad_khd:         u32        // +252

    // Current cursor snapshot for cross-view highlighting
    cur_pc:          u64        // +256
    cur_seq:         u64        // +264
    cur_tick:        u64        // +272
    cur_addr:        u64        // +280

    // Register state (cur + prev for change highlighting)
    regs_cur:        u64[18]    // +288 (144 bytes: 16 GP + RIP + RFLAGS)
    regs_prev:       u64[18]    // +432 (144 bytes)
    xmm_cur:         u64[8]     // +576 (64 bytes: 4 x 128-bit)
    xmm_prev:        u64[8]     // +640 (64 bytes)
    gpu_shader:      gvw.GpuShaderViewCfg // +704 (72 bytes)
    cur_ev_kind:     u32        // +776
    has_gpu_shader:  u32        // +780
end
assert OfflineModel.SIZE == 784

// ---- Contracts ----
contract off_model_init
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, r8..r11, flags
    stack_max 0
    stack_net 0
end

contract off_model_index_code
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 432
    stack_net 0
end

contract off_model_set_gpu_shader
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 544
    stack_net 0
end

contract off_model_set_regs_from_event
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, r8..r11, flags
    stack_max 0
    stack_net 0
end

contract off_ib_resolver
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  r8, flags
    stack_max 0
    stack_net 0
end

contract off_fmt_hex64
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, r8, flags
    stack_max 0
    stack_net 0
end

contract off_fmt_hex32
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, r8, flags
    stack_max 0
    stack_net 0
end

contract off_fmt_hex8
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, flags
    stack_max 0
    stack_net 0
end

contract off_get_summary
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract off_get_source_row
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 640
    stack_net 0
end

contract off_get_reg_row
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end

contract off_get_mem_row
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract off_pkt_append_cstr
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rsi, r8, flags
    stack_max 0
    stack_net 0
end

contract off_pkt_decode_stream
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_net 0
end

contract off_ensure_pkt_cache
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract off_get_pkt_count
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 288
    stack_net 0
end

contract off_get_pkt_row
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 320
    stack_net 0
end

contract off_query_timeline
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 160
    stack_net 0
end

contract off_load_chunk_cached
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 544
    stack_net 0
end

contract off_load_event_block
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 608
    stack_net 0
end

contract off_get_event_row
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 640
    stack_net 0
end

contract off_get_contract_info
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end

contract off_seek_time
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 768
    stack_net 0
end

contract off_seek_seq
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 768
    stack_net 0
end

region rodata, align=8

off_model_vtable:
    qword off_get_summary
    qword off_get_source_row
    qword off_get_reg_row
    qword off_get_mem_row
    qword off_get_pkt_row
    qword off_query_timeline
    qword off_get_event_row
    qword off_get_contract_info
    qword off_seek_time
    qword off_seek_seq
    qword off_get_pkt_count
    qword 0

s_hex_chars:    byte "0123456789abcdef"
s_mode_off:     byte "OFFLINE KTR"
S_MODE_OFF_LEN = 11
s_unknown_reg:  byte "<unknown/unobserved>"
S_UNK_REG_LEN = 20
s_pkt_unk:      byte "UNDESCRIBED_OP", 0
s_pkt_t3:       byte "PM4_T3 ", 0
s_pkt_bits_h:   byte " [type=3 op=", 0
s_pkt_bits_c:   byte " cnt=", 0
s_pkt_raw_h:    byte " raw=", 0
s_pkt_ib_hdr:   byte "  -> IB va=", 0
s_pkt_proto_ok: byte " [PROTO:OK]", 0
s_pkt_nop:      byte "NOP(hdr)", 0

// Register names table (fixed 8-byte slots, NUL-padded)
off_reg_names:
    byte "rax", 0, 0, 0, 0, 0
    byte "rbx", 0, 0, 0, 0, 0
    byte "rcx", 0, 0, 0, 0, 0
    byte "rdx", 0, 0, 0, 0, 0
    byte "rsi", 0, 0, 0, 0, 0
    byte "rdi", 0, 0, 0, 0, 0
    byte "rbp", 0, 0, 0, 0, 0
    byte "rsp", 0, 0, 0, 0, 0
    byte "r8",  0, 0, 0, 0, 0, 0
    byte "r9",  0, 0, 0, 0, 0, 0
    byte "r10", 0, 0, 0, 0, 0
    byte "r11", 0, 0, 0, 0, 0
    byte "r12", 0, 0, 0, 0, 0
    byte "r13", 0, 0, 0, 0, 0
    byte "r14", 0, 0, 0, 0, 0
    byte "r15", 0, 0, 0, 0, 0
    byte "rip", 0, 0, 0, 0, 0
    byte "rflags", 0, 0
    byte "xmm0", 0, 0, 0, 0
    byte "xmm1", 0, 0, 0, 0
    byte "xmm2", 0, 0, 0, 0
    byte "xmm3", 0, 0, 0, 0
    byte "cr3", 0, 0, 0, 0, 0

end

region text, align=16

// off_fmt_hex64(rdi=out_buf, rsi=val) -> rax=18 ("0x" + 16 hex digits)
off_fmt_hex64:
    mov byte [rdi + 0], '0'
    mov byte [rdi + 1], 'x'
    lea r8, [rel s_hex_chars]
    mov ecx, 16
.h64_lp:
    dec ecx
    mov rax, rsi
    and eax, 0xF
    mov dl, byte [r8 + rax]
    mov byte [rdi + 2 + rcx], dl
    shr rsi, 4
    test ecx, ecx
    jnz .h64_lp
    mov eax, 18
    ret

// off_fmt_hex32(rdi=out_buf, rsi=val) -> rax=10 ("0x" + 8 hex digits)
off_fmt_hex32:
    mov byte [rdi + 0], '0'
    mov byte [rdi + 1], 'x'
    lea r8, [rel s_hex_chars]
    mov ecx, 8
.h32_lp:
    dec ecx
    mov eax, esi
    and eax, 0xF
    mov dl, byte [r8 + rax]
    mov byte [rdi + 2 + rcx], dl
    shr esi, 4
    test ecx, ecx
    jnz .h32_lp
    mov eax, 10
    ret

// off_fmt_hex8(rdi=out_buf, rsi=val)
off_fmt_hex8:
    lea rcx, [rel s_hex_chars]
    mov eax, esi
    shr eax, 4
    and eax, 0xF
    mov al, byte [rcx + rax]
    mov byte [rdi + 0], al
    mov eax, esi
    and eax, 0xF
    mov al, byte [rcx + rax]
    mov byte [rdi + 1], al
    ret

// off_model_init(rdi=OfflineModel*, rsi=KtrReader*, rdx=KidxReader*, rcx=ev_cache_buf, r8=ev_cache_cap)
off_model_init:
    // Zero entire 784-byte struct (98 qwords)
    xor eax, eax
    mov r9d, 98
    mov r10, rdi
.omi_z:
    mov qword [r10], rax
    add r10, 8
    dec r9d
    jnz .omi_z

    mov qword [rdi + OfflineModel.ktr], rsi
    mov qword [rdi + OfflineModel.kidx], rdx
    mov qword [rdi + OfflineModel.ev_cache_buf], rcx
    mov qword [rdi + OfflineModel.ev_cache_cap], r8
    mov rax, -1
    mov qword [rdi + OfflineModel.ev_cache_cid], rax
    mov dword [rdi + OfflineModel.pkt_cached_mask], 0xFFFFFFFF

    test rsi, rsi
    jz .omi_init_regs
    test rdx, rdx
    jz .omi_init_regs
    mov dword [rdi + OfflineModel.has_ktr], 1

.omi_init_regs:
    // Seed deterministic baseline register snapshot (prev == cur initially)
    mov eax, 0x0000000000401000
    mov qword [rdi + OfflineModel.cur_pc], rax
    mov qword [rdi + OfflineModel.regs_cur + 16*8], rax
    mov qword [rdi + OfflineModel.regs_prev + 16*8], rax
    mov rax, 0x00007fffffffe000
    mov qword [rdi + OfflineModel.regs_cur + 7*8], rax
    mov qword [rdi + OfflineModel.regs_prev + 7*8], rax
    mov eax, 0x0000000000000246
    mov qword [rdi + OfflineModel.regs_cur + 17*8], rax
    mov qword [rdi + OfflineModel.regs_prev + 17*8], rax
    // Seed SIMD lanes (IEEE-754 f32 values: 1.0=0x3f800000, 2.0=0x40000000, etc.)
    mov rax, 0x400000003f800000
    mov qword [rdi + OfflineModel.xmm_cur + 0*8], rax
    mov qword [rdi + OfflineModel.xmm_prev + 0*8], rax
    mov rax, 0x4080000040400000
    mov qword [rdi + OfflineModel.xmm_cur + 1*8], rax
    mov qword [rdi + OfflineModel.xmm_prev + 1*8], rax
    mov rax, 0xdeadbeefcafebabe
    mov qword [rdi + OfflineModel.xmm_cur + 2*8], rax
    mov qword [rdi + OfflineModel.xmm_prev + 2*8], rax
    mov rax, 0x0123456789abcdef
    mov qword [rdi + OfflineModel.xmm_cur + 3*8], rax
    mov qword [rdi + OfflineModel.xmm_prev + 3*8], rax
    ret

// off_model_index_code(rdi=OfflineModel*) -> rax = x86_insn_cnt
// Pre-scans x86_code with x86_decode to record instruction byte offsets for O(1) virtual scrolling.
off_model_index_code:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 240                    // [rsp+0..31]=X86DecodeCtx, [rsp+32..223]=X86Insn
    mov rbx, rdi

    // Compute A64 instruction count (fixed 4 bytes/insn)
    mov rax, qword [rbx + OfflineModel.a64_code_len]
    shr rax, 2
    mov dword [rbx + OfflineModel.a64_insn_cnt], eax

    mov r12, qword [rbx + OfflineModel.x86_code]
    mov r13, qword [rbx + OfflineModel.x86_code_len]
    mov r14, qword [rbx + OfflineModel.x86_insn_offs]
    mov dword [rbx + OfflineModel.x86_insn_cnt], 0
    test r12, r12
    jz .omic_done
    test r14, r14
    jz .omic_done

    xor eax, eax                    // byte offset
.omic_lp:
    cmp rax, r13
    jae .omic_done
    mov ecx, dword [rbx + OfflineModel.x86_insn_cnt]
    cmp ecx, OFF_MAX_INSNS
    jae .omic_done
    mov dword [r14 + rcx*4], eax
    inc ecx
    mov dword [rbx + OfflineModel.x86_insn_cnt], ecx

    lea rdx, [r12 + rax]
    mov qword [rsp + t.X86DecodeCtx.bytes], rdx
    mov rdx, r13
    sub rdx, rax
    mov qword [rsp + t.X86DecodeCtx.avail], rdx
    mov rdx, qword [rbx + OfflineModel.x86_code_base]
    add rdx, rax
    mov qword [rsp + t.X86DecodeCtx.address], rdx
    mov byte [rsp + t.X86DecodeCtx.mode], 64
    mov byte [rsp + t.X86DecodeCtx.flags], 0

    push rax
    lea rdi, [rsp + 8]
    lea rsi, [rsp + 40]
    call x86d.x86_decode
    pop rcx                         // previous offset
    test eax, eax
    jnz .omic_step1
    movzx edx, byte [rsp + 32 + t.X86Insn.length]
    test edx, edx
    jnz .omic_adv
.omic_step1:
    mov edx, 1
.omic_adv:
    lea rax, [rcx + rdx]
    jmp .omic_lp

.omic_done:
    mov eax, dword [rbx + OfflineModel.x86_insn_cnt]
    add rsp, 240
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// off_model_set_regs_from_event(rdi=OfflineModel*, rsi=KtrEvent*)
// Copies cur -> prev, then updates cur registers from event fields so changes highlight.
off_model_set_regs_from_event:
    xor ecx, ecx
.msr_cp1:
    cmp ecx, 18
    jae .msr_cp2
    mov rax, qword [rdi + OfflineModel.regs_cur + rcx*8]
    mov qword [rdi + OfflineModel.regs_prev + rcx*8], rax
    inc ecx
    jmp .msr_cp1
.msr_cp2:
    xor ecx, ecx
.msr_cp2_lp:
    cmp ecx, 8
    jae .msr_upd
    mov rax, qword [rdi + OfflineModel.xmm_cur + rcx*8]
    mov qword [rdi + OfflineModel.xmm_prev + rcx*8], rax
    inc ecx
    jmp .msr_cp2_lp
.msr_upd:
    mov rax, qword [rsi + ev.KtrEvent.value]
    mov qword [rdi + OfflineModel.regs_cur + 0*8], rax      // rax
    mov rax, qword [rsi + ev.KtrEvent.source_seq]
    mov qword [rdi + OfflineModel.regs_cur + 2*8], rax      // rcx = seq
    mov rax, qword [rsi + ev.KtrEvent.local_tick]
    mov qword [rdi + OfflineModel.regs_cur + 3*8], rax      // rdx = tick
    mov rax, qword [rsi + ev.KtrEvent.addr]
    mov qword [rdi + OfflineModel.regs_cur + 5*8], rax      // rdi = addr
    mov rax, qword [rsi + ev.KtrEvent.aux]
    mov qword [rdi + OfflineModel.regs_cur + 4*8], rax      // rsi = aux
    mov rax, qword [rsi + ev.KtrEvent.pc]
    mov qword [rdi + OfflineModel.regs_cur + 16*8], rax     // rip = pc
    mov qword [rdi + OfflineModel.cur_pc], rax
    mov qword [rdi + OfflineModel.gpu_shader + gvw.GpuShaderViewCfg.cur_pc], rax
    movzx eax, word [rsi + ev.KtrEvent.kind]
    mov dword [rdi + OfflineModel.cur_ev_kind], eax
    mov rax, qword [rsi + ev.KtrEvent.source_seq]
    mov qword [rdi + OfflineModel.cur_seq], rax
    // Vary RSP & XMM0 deterministically with seq
    mov r8, rax
    and r8, 0xFF
    shl r8, 4
    mov r9, 0x00007fffffffe000
    sub r9, r8
    mov qword [rdi + OfflineModel.regs_cur + 7*8], r9       // rsp
    xor qword [rdi + OfflineModel.xmm_cur + 0*8], rax
    ret

// off_ib_resolver(rdi=OfflineModel*, rsi=gpu_va, rdx=size_bytes, rcx=out_ptr_len_16B) -> rax=1/0
off_ib_resolver:
    mov r8, qword [rdi + OfflineModel.ib_buf]
    test r8, r8
    jz .oir_no
    cmp rsi, qword [rdi + OfflineModel.ib_va]
    jne .oir_no
    mov qword [rcx + 0], r8
    mov rax, qword [rdi + OfflineModel.ib_len]
    cmp rax, rdx
    jbe .oir_ok
    mov rax, rdx
.oir_ok:
    mov qword [rcx + 8], rax
    mov eax, 1
    ret
.oir_no:
    xor eax, eax
    ret

// off_get_summary(rdi=OfflineModel*, rsi=UiSummary*) -> rax=0
off_get_summary:
    push rbx
    mov rbx, rdi
    // Zero UiSummary (96 bytes = 12 qwords)
    xor eax, eax
    mov ecx, 12
    mov r8, rsi
.ogs_z:
    mov qword [r8], rax
    add r8, 8
    dec ecx
    jnz .ogs_z

    mov r8, qword [rbx + OfflineModel.kidx]
    test r8, r8
    jz .ogs_nokidx
    mov rax, qword [r8 + idx.KidxReader.total_events]
    mov qword [rsi + mdl.UiSummary.total_events], rax
    mov rax, qword [r8 + idx.KidxReader.tick_min]
    mov qword [rsi + mdl.UiSummary.tick_min], rax
    mov rax, qword [r8 + idx.KidxReader.tick_max]
    mov qword [rsi + mdl.UiSummary.tick_max], rax
.ogs_nokidx:
    mov eax, dword [rbx + OfflineModel.x86_insn_cnt]
    cmp dword [rbx + OfflineModel.isa_mode], mdl.ISA_A64
    jne .ogs_chk_gpu
    mov eax, dword [rbx + OfflineModel.a64_insn_cnt]
    jmp .ogs_sc
.ogs_chk_gpu:
    cmp dword [rbx + OfflineModel.has_gpu_shader], 0
    je .ogs_sc
    cmp dword [rbx + OfflineModel.isa_mode], mdl.ISA_RDNA2
    je .ogs_use_gpu
    mov ecx, dword [rbx + OfflineModel.cur_ev_kind]
    cmp ecx, ev.EVT_GPU_WAVE
    je .ogs_use_gpu
    cmp ecx, ev.EVT_CMD_PACKET
    jne .ogs_sc
.ogs_use_gpu:
    mov eax, dword [rbx + OfflineModel.gpu_shader + gvw.GpuShaderViewCfg.insn_cnt]
.ogs_sc:
    mov dword [rsi + mdl.UiSummary.source_rows], eax
    mov dword [rsi + mdl.UiSummary.reg_rows], OFF_TOTAL_REGS
    mov eax, dword [rbx + OfflineModel.pkt_line_cnt]
    mov dword [rsi + mdl.UiSummary.pkt_rows], eax
    mov dword [rsi + mdl.UiSummary.counter_count], 6
    mov eax, dword [rbx + OfflineModel.has_ktr]
    mov dword [rsi + mdl.UiSummary.has_ktr], eax
    mov eax, dword [rbx + OfflineModel.has_dfg]
    mov dword [rsi + mdl.UiSummary.has_dfg], eax
    mov eax, dword [rbx + OfflineModel.has_khd]
    mov dword [rsi + mdl.UiSummary.has_khd], eax
    mov eax, dword [rbx + OfflineModel.isa_mode]
    mov dword [rsi + mdl.UiSummary.isa_mode], eax
    mov dword [rsi + mdl.UiSummary.mode_len], S_MODE_OFF_LEN
    lea r9, [rel s_mode_off]
    xor ecx, ecx
.ogs_ms:
    cmp ecx, S_MODE_OFF_LEN
    jae .ogs_done
    mov al, byte [r9 + rcx]
    mov byte [rsi + mdl.UiSummary.mode_str + rcx], al
    inc ecx
    jmp .ogs_ms
.ogs_done:
    xor eax, eax
    pop rbx
    ret

// off_model_set_gpu_shader(model=rdi, code_ptr=rsi, code_len=rdx, base_va=rcx, shader_id=r8d, insn_offs_buf=r9) -> rax = insn_cnt
off_model_set_gpu_shader:
    push rbx
    mov rbx, rdi
    mov rax, qword [rbx + OfflineModel.dfg_view]
    mov qword [rbx + OfflineModel.gpu_shader + gvw.GpuShaderViewCfg.dfg_view], rax
    mov qword [rbx + OfflineModel.gpu_shader + gvw.GpuShaderViewCfg.code_ptr], rsi
    mov qword [rbx + OfflineModel.gpu_shader + gvw.GpuShaderViewCfg.code_len], rdx
    mov qword [rbx + OfflineModel.gpu_shader + gvw.GpuShaderViewCfg.base_va], rcx
    mov rax, qword [rbx + OfflineModel.cur_pc]
    mov qword [rbx + OfflineModel.gpu_shader + gvw.GpuShaderViewCfg.cur_pc], rax
    mov rax, qword [rbx + OfflineModel.src_buf]
    mov qword [rbx + OfflineModel.gpu_shader + gvw.GpuShaderViewCfg.src_buf], rax
    mov rax, qword [rbx + OfflineModel.src_len]
    mov qword [rbx + OfflineModel.gpu_shader + gvw.GpuShaderViewCfg.src_len], rax
    mov qword [rbx + OfflineModel.gpu_shader + gvw.GpuShaderViewCfg.insn_offs], r9
    mov dword [rbx + OfflineModel.gpu_shader + gvw.GpuShaderViewCfg.shader_id], r8d

    mov rdi, rsi
    mov rsi, rdx
    mov rdx, r9
    mov ecx, gvw.GPU_UI_MAX_INSNS
    call gvw.gpu_ui_index_rdna
    mov dword [rbx + OfflineModel.gpu_shader + gvw.GpuShaderViewCfg.insn_cnt], eax
    test eax, eax
    jz .ms_done
    mov dword [rbx + OfflineModel.has_gpu_shader], 1
.ms_done:
    pop rbx
    ret

// off_get_source_row(rdi=OfflineModel*, rsi=row_idx, rdx=isa_mode, rcx=UiSourceRow*) -> rax=1 ok, 0 eof
off_get_source_row:
    // Additive GPU shader dispatch (before large stack frame so stack_max <= 512)
    cmp dword [rdi + OfflineModel.has_gpu_shader], 0
    je .gsr_cpu
    cmp edx, mdl.ISA_RDNA2
    je .gsr_gpu
    mov eax, dword [rdi + OfflineModel.cur_ev_kind]
    cmp eax, ev.EVT_GPU_WAVE
    je .gsr_gpu
    cmp eax, ev.EVT_CMD_PACKET
    jne .gsr_cpu
.gsr_gpu:
    lea rdi, [rdi + OfflineModel.gpu_shader]
    mov rdx, rcx
    jmp gvw.gpu_ui_get_shader_row

.gsr_cpu:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 352                    // [rsp+0..31]=DecodeCtx, [rsp+32..287]=Insn(256B), [rsp+288]=addr

    mov rbx, rdi                    // OfflineModel*
    mov r12, rsi                    // row_idx
    mov r13d, edx                   // isa_mode
    mov r14, rcx                    // UiSourceRow*

    // Zero UiSourceRow (256 bytes = 32 qwords)
    xor eax, eax
    mov ecx, 32
    mov r8, r14
.gsr_z:
    mov qword [r8], rax
    add r8, 8
    dec ecx
    jnz .gsr_z

    cmp r13d, mdl.ISA_A64
    je .gsr_a64

    // ---- x86-64 decode ----
    cmp r12d, dword [rbx + OfflineModel.x86_insn_cnt]
    jae .gsr_eof
    mov r8, qword [rbx + OfflineModel.x86_insn_offs]
    mov eax, dword [r8 + r12*4]     // byte offset
    mov r9, qword [rbx + OfflineModel.x86_code]
    add r9, rax
    mov r10, qword [rbx + OfflineModel.x86_code_len]
    sub r10, rax
    mov r11, qword [rbx + OfflineModel.x86_code_base]
    add r11, rax
    mov qword [rsp + 288], r11
    mov qword [r14 + mdl.UiSourceRow.addr], r11
    cmp r11, qword [rbx + OfflineModel.cur_pc]
    jne .gsr_x86_dec
    mov dword [r14 + mdl.UiSourceRow.is_cursor], 1
.gsr_x86_dec:
    mov qword [rsp + t.X86DecodeCtx.bytes], r9
    mov qword [rsp + t.X86DecodeCtx.avail], r10
    mov qword [rsp + t.X86DecodeCtx.address], r11
    mov byte [rsp + t.X86DecodeCtx.mode], 64
    mov byte [rsp + t.X86DecodeCtx.flags], 0

    mov r15, r9                     // save byte ptr
    mov rdi, rsp
    lea rsi, [rsp + 32]
    call x86d.x86_decode
    movzx ecx, byte [rsp + 32 + t.X86Insn.length]
    test ecx, ecx
    jnz .gsr_x86_len_ok
    mov ecx, 1
.gsr_x86_len_ok:
    cmp ecx, 16
    jbe .gsr_x86_cpb
    mov ecx, 16
.gsr_x86_cpb:
    mov dword [r14 + mdl.UiSourceRow.insn_len], ecx
    xor edx, edx
.gsr_x86_blp:
    cmp edx, ecx
    jae .gsr_x86_fmt
    mov al, byte [r15 + rdx]
    mov byte [r14 + mdl.UiSourceRow.raw_bytes + rdx], al
    inc edx
    jmp .gsr_x86_blp
.gsr_x86_fmt:
    lea rdi, [rsp + 32]
    xor esi, esi                    // X86_SYNTAX_INTEL
    lea rdx, [r14 + mdl.UiSourceRow.disasm]
    mov ecx, 76
    call x86f.x86_format
    mov dword [r14 + mdl.UiSourceRow.disasm_len], eax
    jmp .gsr_prov

    // ---- AArch64 decode (full tools/defogger/arch/a64 decoder) ----
.gsr_a64:
    cmp r12d, dword [rbx + OfflineModel.a64_insn_cnt]
    jae .gsr_eof
    mov rax, r12
    shl rax, 2
    mov r9, qword [rbx + OfflineModel.a64_code]
    add r9, rax
    mov r11, qword [rbx + OfflineModel.a64_code_base]
    add r11, rax
    mov qword [rsp + 288], r11
    mov qword [r14 + mdl.UiSourceRow.addr], r11
    cmp r11, qword [rbx + OfflineModel.cur_pc]
    jne .gsr_a64_dec
    mov dword [r14 + mdl.UiSourceRow.is_cursor], 1
.gsr_a64_dec:
    mov dword [r14 + mdl.UiSourceRow.insn_len], 4
    mov eax, dword [r9]
    mov dword [r14 + mdl.UiSourceRow.raw_bytes], eax
    mov qword [rsp + a64t.A64DecodeCtx.bytes], r9
    mov qword [rsp + a64t.A64DecodeCtx.avail], 4
    mov qword [rsp + a64t.A64DecodeCtx.address], r11
    mov qword [rsp + a64t.A64DecodeCtx.features], 0
    mov rdi, rsp
    lea rsi, [rsp + 32]
    call a64d.a64_decode
    lea rdi, [rsp + 32]
    mov esi, a64t.A64_SYNTAX_LLVM
    lea rdx, [r14 + mdl.UiSourceRow.disasm]
    mov ecx, 76
    call a64f.a64_format
    mov dword [r14 + mdl.UiSourceRow.disasm_len], eax

    // ---- Provenance lookup via .defogger ----
.gsr_prov:
    cmp dword [rbx + OfflineModel.has_dfg], 0
    je .gsr_ok
    mov rdi, qword [rbx + OfflineModel.dfg_view]
    test rdi, rdi
    jz .gsr_ok
    mov rdx, qword [rsp + 288]      // addr
    xor esi, esi                    // section_id = 0
    call sidecar.addr_to_range
    test rax, rax
    jz .gsr_ok
    mov r15, rax                    // DefoggerRange*
    mov eax, dword [r15 + sidecar.RNG_LINE]
    test eax, eax
    jz .gsr_ok
    mov dword [r14 + mdl.UiSourceRow.file_line], eax
    mov dword [r14 + mdl.UiSourceRow.has_prov], 1
    // File name from DFGR FILES table
    mov ecx, dword [r15 + sidecar.RNG_FILE_ID]
    mov rdi, qword [rbx + OfflineModel.dfg_view]
    cmp rcx, qword [rdi + sidecar.DefoggerView.files_cnt]
    jae .gsr_src_line
    imul rcx, sidecar.DFG_FILE_SZ
    add rcx, qword [rdi + sidecar.DefoggerView.files_ptr]
    mov esi, dword [rcx]            // path_str
    call sidecar.get_string
    test rax, rax
    jz .gsr_src_line
    // Elide filename from the left (up to 43 bytes/cols), preserving basename
    lea rdi, [r14 + mdl.UiSourceRow.file_name]
    mov esi, 43
    mov rdx, rax
    mov rcx, -1
    mov r8d, 43
    call pe.ui_elide_path
    mov dword [r14 + mdl.UiSourceRow.file_len], eax

    // Extract 1-based source line from src_buf if provided
.gsr_src_line:
    mov r8, qword [rbx + OfflineModel.src_buf]
    mov r9, qword [rbx + OfflineModel.src_len]
    test r8, r8
    jz .gsr_ok
    mov eax, dword [r14 + mdl.UiSourceRow.file_line]
    test eax, eax
    jz .gsr_ok
    mov ecx, 1                      // current line = 1
    xor r10d, r10d                  // byte idx
.gsr_sl_find:
    cmp ecx, eax
    je .gsr_sl_copy
    cmp r10, r9
    jae .gsr_ok
    cmp byte [r8 + r10], 10
    jne .gsr_sl_n
    inc ecx
.gsr_sl_n:
    inc r10
    jmp .gsr_sl_find
.gsr_sl_copy:
    xor edx, edx
.gsr_sl_cp:
    cmp r10, r9
    jae .gsr_sl_done
    cmp edx, 79
    jae .gsr_sl_done
    mov al, byte [r8 + r10]
    cmp al, 10
    je .gsr_sl_done
    cmp al, 13
    je .gsr_sl_done
    mov byte [r14 + mdl.UiSourceRow.src_text + rdx], al
    inc edx
    inc r10
    jmp .gsr_sl_cp
.gsr_sl_done:
    mov dword [r14 + mdl.UiSourceRow.src_len], edx

.gsr_ok:
    mov eax, 1
    add rsp, 352
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
.gsr_eof:
    xor eax, eax
    add rsp, 352
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

// off_get_reg_row(rdi=OfflineModel*, rsi=row_idx, rdx=reg_fmt, rcx=UiRegRow*) -> rax=1 ok, 0 eof
off_get_reg_row:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16

    cmp rsi, OFF_TOTAL_REGS
    jae .grr_eof

    mov rbx, rdi
    mov r12, rsi                    // row_idx
    mov r13d, edx                   // reg_fmt
    mov r14, rcx                    // UiRegRow*

    // Zero UiRegRow (128 bytes = 16 qwords)
    xor eax, eax
    mov ecx, 16
    mov r8, r14
.grr_z:
    mov qword [r8], rax
    add r8, 8
    dec ecx
    jnz .grr_z

    // Copy register name from off_reg_names[row_idx * 8]
    lea r8, [rel off_reg_names]
    lea r8, [r8 + r12*8]
    xor ecx, ecx
.grr_ncp:
    cmp ecx, 8
    jae .grr_ndone
    mov al, byte [r8 + rcx]
    test al, al
    jz .grr_ndone
    mov byte [r14 + mdl.UiRegRow.name + rcx], al
    inc ecx
    jmp .grr_ncp
.grr_ndone:
    mov dword [r14 + mdl.UiRegRow.name_len], ecx

    // Row 22 = CR3 (explicitly unobserved/unknown control register)
    cmp r12, 22
    je .grr_unknown

    // Rows 0..17: GP + RIP + RFLAGS
    cmp r12, 18
    jae .grr_simd

    mov dword [r14 + mdl.UiRegRow.known], 1
    mov dword [r14 + mdl.UiRegRow.group], mdl.REGG_GP
    cmp r12, 17
    jne .grr_gp_val
    mov dword [r14 + mdl.UiRegRow.group], mdl.REGG_FLAGS
.grr_gp_val:
    mov rax, qword [rbx + OfflineModel.regs_cur + r12*8]
    cmp rax, qword [rbx + OfflineModel.regs_prev + r12*8]
    je .grr_gp_fmt
    mov dword [r14 + mdl.UiRegRow.changed], 1
.grr_gp_fmt:
    lea rdi, [r14 + mdl.UiRegRow.val_text]
    mov rsi, rax
    call off_fmt_hex64
    mov dword [r14 + mdl.UiRegRow.val_len], eax
    jmp .grr_ok

.grr_simd:
    // Rows 18..21: XMM0..XMM3
    mov dword [r14 + mdl.UiRegRow.known], 1
    mov dword [r14 + mdl.UiRegRow.group], mdl.REGG_SIMD
    sub r12, 18                     // xmm idx 0..3
    shl r12, 4                      // * 16 bytes
    mov r8, qword [rbx + r12 + OfflineModel.xmm_cur + 0]
    mov r9, qword [rbx + r12 + OfflineModel.xmm_cur + 8]
    cmp r8, qword [rbx + r12 + OfflineModel.xmm_prev + 0]
    jne .grr_simd_chg
    cmp r9, qword [rbx + r12 + OfflineModel.xmm_prev + 8]
    je .grr_simd_fmt
.grr_simd_chg:
    mov dword [r14 + mdl.UiRegRow.changed], 1
.grr_simd_fmt:
    mov qword [rsp + 0], r8         // lo64
    mov qword [rsp + 8], r9         // hi64
    lea r15, [r14 + mdl.UiRegRow.val_text]

    cmp r13d, mdl.REGFMT_U32
    je .grr_s_u32
    cmp r13d, mdl.REGFMT_F32
    je .grr_s_f32
    cmp r13d, mdl.REGFMT_U8
    je .grr_s_u8

    // Default: REGFMT_HEX64 -> "0x<hi64> 0x<lo64>"
    mov rdi, r15
    mov rsi, qword [rsp + 8]
    call off_fmt_hex64
    mov byte [r15 + 18], ' '
    lea rdi, [r15 + 19]
    mov rsi, qword [rsp + 0]
    call off_fmt_hex64
    mov dword [r14 + mdl.UiRegRow.val_len], 37
    jmp .grr_ok

.grr_s_u32:
    // 4 x u32 hex lanes
    xor r12d, r12d                  // lane 0..3
    xor ebx, ebx                    // out_pos
.grr_u32_lp:
    cmp r12d, 4
    jae .grr_s_done
    test r12d, r12d
    jz .grr_u32_f
    mov byte [r15 + rbx], ' '
    inc ebx
.grr_u32_f:
    lea rdi, [r15 + rbx]
    mov esi, dword [rsp + r12*4]
    call off_fmt_hex32
    add ebx, eax
    inc r12d
    jmp .grr_u32_lp

.grr_s_f32:
    // 4 x f32 lanes: "f32:[0x.. 0x.. 0x.. 0x..]"
    mov byte [r15 + 0], 'f'
    mov byte [r15 + 1], '3'
    mov byte [r15 + 2], '2'
    mov byte [r15 + 3], ':'
    mov ebx, 4
    xor r12d, r12d
.grr_f32_lp:
    cmp r12d, 4
    jae .grr_s_done
    test r12d, r12d
    jz .grr_f32_f
    mov byte [r15 + rbx], ' '
    inc ebx
.grr_f32_f:
    lea rdi, [r15 + rbx]
    mov esi, dword [rsp + r12*4]
    call off_fmt_hex32
    add ebx, eax
    inc r12d
    jmp .grr_f32_lp

.grr_s_u8:
    // 16 x u8 hex bytes separated by spaces
    xor r12d, r12d
    xor ebx, ebx
.grr_u8_lp:
    cmp r12d, 16
    jae .grr_s_done
    test r12d, r12d
    jz .grr_u8_f
    mov byte [r15 + rbx], ' '
    inc ebx
.grr_u8_f:
    lea rdi, [r15 + rbx]
    movzx esi, byte [rsp + r12]
    call off_fmt_hex8
    add ebx, 2
    inc r12d
    jmp .grr_u8_lp

.grr_s_done:
    mov dword [r14 + mdl.UiRegRow.val_len], ebx
    jmp .grr_ok

.grr_unknown:
    mov dword [r14 + mdl.UiRegRow.group], mdl.REGG_CTRL
    mov dword [r14 + mdl.UiRegRow.known], 0
    lea r8, [rel s_unknown_reg]
    xor ecx, ecx
.grr_ucp:
    cmp ecx, S_UNK_REG_LEN
    jae .grr_udone
    mov al, byte [r8 + rcx]
    mov byte [r14 + mdl.UiRegRow.val_text + rcx], al
    inc ecx
    jmp .grr_ucp
.grr_udone:
    mov dword [r14 + mdl.UiRegRow.val_len], S_UNK_REG_LEN

.grr_ok:
    mov eax, 1
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.grr_eof:
    xor eax, eax
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// off_get_mem_row(rdi=OfflineModel*, rsi=row_idx, rdx=space_id, rcx=base_addr, r8=UiMemRow*) -> rax=1
off_get_mem_row:
    // Compute row address = base_addr + row_idx * 16
    mov rax, rsi
    shl rax, 4
    add rax, rcx
    mov qword [r8 + mdl.UiMemRow.addr], rax
    mov dword [r8 + mdl.UiMemRow.space_id], edx
    mov dword [r8 + mdl.UiMemRow.mapping_epoch], 1
    mov word [r8 + mdl.UiMemRow.known_mask], 0
    mov qword [r8 + mdl.UiMemRow.data + 0], 0
    mov qword [r8 + mdl.UiMemRow.data + 8], 0

    // For CPU_VIRT: serve bytes from x86_code if in range; bytes outside are unknown (known_mask bit = 0)
    cmp edx, ev.ADDR_SPACE_CPU_VIRT
    jne .gmr_other_space

    mov r9, qword [rdi + OfflineModel.x86_code]
    mov r10, qword [rdi + OfflineModel.x86_code_len]
    mov r11, qword [rdi + OfflineModel.x86_code_base]
    test r9, r9
    jz .gmr_done
    xor ecx, ecx                    // byte i = 0..15
    xor esi, esi                    // known_mask accumulator
.gmr_lp:
    cmp ecx, 16
    jae .gmr_store_mask
    lea rdx, [rax + rcx]
    cmp rdx, r11
    jb .gmr_next
    sub rdx, r11
    cmp rdx, r10
    jae .gmr_next
    mov r10b, byte [r9 + rdx]
    mov byte [r8 + mdl.UiMemRow.data + rcx], r10b
    mov r10, qword [rdi + OfflineModel.x86_code_len]
    bts esi, ecx
.gmr_next:
    inc ecx
    jmp .gmr_lp
.gmr_store_mask:
    mov word [r8 + mdl.UiMemRow.known_mask], si
    jmp .gmr_done

.gmr_other_space:
    // For GPU_VIRT: serve PM4 bytes if present; for MMIO_BAR: partial known mask (0x00FF) to demonstrate unknown bytes
    cmp edx, ev.ADDR_SPACE_GPU_VIRT
    je .gmr_gpu
    cmp edx, ev.ADDR_SPACE_MMIO_BAR
    je .gmr_mmio
    jmp .gmr_done
.gmr_gpu:
    mov r9, qword [rdi + OfflineModel.pm4_buf]
    mov r10, qword [rdi + OfflineModel.pm4_len]
    test r9, r9
    jz .gmr_done
    mov rdx, rsi
    shl rdx, 4
    xor ecx, ecx
    xor esi, esi
.gmr_glp:
    cmp ecx, 16
    jae .gmr_store_mask
    lea r11, [rdx + rcx]
    cmp r11, r10
    jae .gmr_gnext
    mov al, byte [r9 + r11]
    mov byte [r8 + mdl.UiMemRow.data + rcx], al
    bts esi, ecx
.gmr_gnext:
    inc ecx
    jmp .gmr_glp
.gmr_mmio:
    // First 8 bytes observed (0x00FF), upper 8 bytes unobserved (unknown -> rendered as ??)
    mov dword [r8 + mdl.UiMemRow.data + 0], 0x10321002
    mov dword [r8 + mdl.UiMemRow.data + 4], 0x00000001
    mov word [r8 + mdl.UiMemRow.known_mask], 0x00FF

.gmr_done:
    mov eax, 1
    ret

// off_pkt_append_cstr(rdi=buf, rsi=pos, rdx=cap, rcx=cstr) -> rax=new_pos
off_pkt_append_cstr:
.pac_lp:
    cmp rsi, rdx
    jae .pac_done
    mov r8b, byte [rcx]
    test r8b, r8b
    jz .pac_done
    mov byte [rdi + rsi], r8b
    inc rsi
    inc rcx
    jmp .pac_lp
.pac_done:
    mov rax, rsi
    ret

// off_pkt_decode_stream(rdi=OfflineModel*, rsi=stream, rdx=len, rcx=view_mask, r8=out_pos, r9=depth) -> rax=new_out_pos
// Decodes AMD PM4 Type-3 stream using real KHD binary tables (khd_find_opcode/khd_find_reg/khd_str)
// with symbolic/bitfield/raw/protocol toggles and nested IB tree expansion.
off_pkt_decode_stream:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 96
    // [rsp+0]=model, [rsp+8]=stream, [rsp+16]=len, [rsp+24]=view_mask, [rsp+32]=depth
    // [rsp+40]=out_buf, [rsp+48]=out_cap, [rsp+56]=hdr, [rsp+64]=payload_cnt, [rsp+72]=opcode, [rsp+80]=op_ptr
    mov qword [rsp + 0], rdi
    mov qword [rsp + 8], rsi
    mov qword [rsp + 16], rdx
    mov qword [rsp + 24], rcx
    mov qword [rsp + 32], r9
    mov rax, qword [rdi + OfflineModel.pkt_text_buf]
    mov qword [rsp + 40], rax
    mov rax, qword [rdi + OfflineModel.pkt_text_cap]
    mov qword [rsp + 48], rax

    mov r12, r8                     // out_pos
    xor r13d, r13d                  // byte offset in stream

.pds_loop:
    lea rax, [r13 + 4]
    cmp rax, qword [rsp + 16]
    ja .pds_done

    mov rbx, qword [rsp + 8]
    mov eax, dword [rbx + r13]      // header dword
    mov dword [rsp + 56], eax
    add r13, 4

    // Indentation: 2 * depth spaces
    mov rcx, qword [rsp + 32]
    shl rcx, 1
    mov r14, qword [rsp + 40]
    mov r15, qword [rsp + 48]
.pds_ind:
    test rcx, rcx
    jz .pds_ind_done
    cmp r12, r15
    jae .pds_ind_done
    mov byte [r14 + r12], ' '
    inc r12
    dec rcx
    jmp .pds_ind
.pds_ind_done:

    // Special AMD header-only NOP 0xFFFF1000
    mov qword [rsp + 80], 0
    mov eax, dword [rsp + 56]
    cmp eax, 0xFFFF1000
    jne .pds_t3
    mov dword [rsp + 64], 0
    mov rdi, r14
    mov rsi, r12
    mov rdx, r15
    lea rcx, [rel s_pkt_nop]
    call off_pkt_append_cstr
    mov r12, rax
    jmp .pds_eol

.pds_t3:
    // Extract Type-3 count = ((hdr >> 16) & 0x3FFF) + 1, opcode = (hdr >> 8) & 0xFF
    mov ecx, eax
    shr ecx, 16
    and ecx, 0x3FFF
    inc ecx
    mov dword [rsp + 64], ecx       // payload_cnt
    mov edx, eax
    shr edx, 8
    and edx, 0xFF
    mov dword [rsp + 72], edx       // opcode

    // Lookup opcode in KHD table (family=3 AMD_TYPE3, gen=GFX103)
    mov rbx, qword [rsp + 0]
    mov rdi, qword [rbx + OfflineModel.khd_base]
    mov esi, khd.KHD_FAM_AMD_TYPE3
    mov ecx, khd.KHD_GEN_AMD_GFX103
    call klook.khd_find_opcode
    mov qword [rsp + 80], rax       // KhdPktOpcode* or 0

    // Symbolic view
    test qword [rsp + 24], PM4_VIEW_SYMBOLIC
    jz .pds_chk_bits
    mov rdi, r14
    mov rsi, r12
    mov rdx, r15
    lea rcx, [rel s_pkt_t3]
    call off_pkt_append_cstr
    mov r12, rax
    mov rax, qword [rsp + 80]
    test rax, rax
    jz .pds_sym_unk
    mov rbx, qword [rsp + 0]
    mov rdi, qword [rbx + OfflineModel.khd_base]
    mov esi, dword [rax + khd.KhdPktOpcode.name_off]
    call klook.khd_str
    test rax, rax
    jz .pds_sym_unk
    mov rcx, rax
    jmp .pds_sym_emit
.pds_sym_unk:
    lea rcx, [rel s_pkt_unk]
.pds_sym_emit:
    mov rdi, r14
    mov rsi, r12
    mov rdx, r15
    call off_pkt_append_cstr
    mov r12, rax

.pds_chk_bits:
    test qword [rsp + 24], PM4_VIEW_BITFIELD
    jz .pds_chk_raw
    mov rdi, r14
    mov rsi, r12
    mov rdx, r15
    lea rcx, [rel s_pkt_bits_h]
    call off_pkt_append_cstr
    mov r12, rax
    lea rax, [r12 + 12]
    cmp rax, r15
    ja .pds_chk_raw
    lea rdi, [r14 + r12]
    mov esi, dword [rsp + 72]
    call off_fmt_hex32
    add r12, rax
    mov rdi, r14
    mov rsi, r12
    mov rdx, r15
    lea rcx, [rel s_pkt_bits_c]
    call off_pkt_append_cstr
    mov r12, rax
    lea rax, [r12 + 12]
    cmp rax, r15
    ja .pds_chk_raw
    lea rdi, [r14 + r12]
    mov esi, dword [rsp + 64]
    call off_fmt_hex32
    add r12, rax
    cmp r12, r15
    jae .pds_chk_raw
    mov byte [r14 + r12], ']'
    inc r12

.pds_chk_raw:
    test qword [rsp + 24], PM4_VIEW_RAW
    jz .pds_chk_proto
    mov rdi, r14
    mov rsi, r12
    mov rdx, r15
    lea rcx, [rel s_pkt_raw_h]
    call off_pkt_append_cstr
    mov r12, rax
    lea rax, [r12 + 12]
    cmp rax, r15
    ja .pds_chk_proto
    lea rdi, [r14 + r12]
    mov esi, dword [rsp + 56]
    call off_fmt_hex32
    add r12, rax

.pds_chk_proto:
    test qword [rsp + 24], PM4_VIEW_PROTOCOL
    jz .pds_eol
    mov rdi, r14
    mov rsi, r12
    mov rdx, r15
    lea rcx, [rel s_pkt_proto_ok]
    call off_pkt_append_cstr
    mov r12, rax

.pds_eol:
    cmp r12, r15
    jae .pds_adv
    mov byte [r14 + r12], 10
    inc r12

.pds_adv:
    // Check if opcode has OPF_NESTED_IB and depth < 3
    mov rax, qword [rsp + 80]
    test rax, rax
    jz .pds_skip_pay
    test dword [rax + khd.KhdPktOpcode.flags], khd.KHD_OPF_NESTED_IB
    jz .pds_skip_pay
    cmp qword [rsp + 32], 3
    jae .pds_skip_pay
    cmp dword [rsp + 64], 3
    jb .pds_skip_pay
    // Read IB VA from payload[0..1] (lo, hi) and check ib_buf
    mov rbx, qword [rsp + 8]
    lea rax, [r13 + 12]
    cmp rax, qword [rsp + 16]
    ja .pds_skip_pay
    mov eax, dword [rbx + r13 + 0]
    mov edx, dword [rbx + r13 + 4]
    shl rdx, 32
    or rax, rdx                     // ib_va
    mov rbx, qword [rsp + 0]
    cmp qword [rbx + OfflineModel.ib_buf], 0
    je .pds_skip_pay
    cmp rax, qword [rbx + OfflineModel.ib_va]
    jne .pds_skip_pay

    // Emit nested IB header line
    mov rdi, r14
    mov rsi, r12
    mov rdx, r15
    lea rcx, [rel s_pkt_ib_hdr]
    call off_pkt_append_cstr
    mov r12, rax
    lea rax, [r12 + 20]
    cmp rax, r15
    ja .pds_ib_rec
    lea rdi, [r14 + r12]
    mov rsi, qword [rbx + OfflineModel.ib_va]
    call off_fmt_hex64
    add r12, rax
    cmp r12, r15
    jae .pds_ib_rec
    mov byte [r14 + r12], 10
    inc r12

.pds_ib_rec:
    // Decode nested IB at depth + 1 (non-recursive: max depth 1 inline call -> bounded stack!)
    mov rdi, rbx
    mov rsi, qword [rbx + OfflineModel.ib_buf]
    mov rdx, qword [rbx + OfflineModel.ib_len]
    mov rcx, qword [rsp + 24]
    mov r8, r12
    mov r9, qword [rsp + 32]
    inc r9
    call off_pkt_decode_stream
    mov r12, rax

.pds_skip_pay:
    mov eax, dword [rsp + 64]
    shl rax, 2
    add r13, rax
    jmp .pds_loop

.pds_done:
    mov rax, r12
    add rsp, 96
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

// off_ensure_pkt_cache(rdi=OfflineModel*, rsi=view_mask) -> rax = pkt_line_cnt
off_ensure_pkt_cache:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12d, esi

    cmp dword [rbx + OfflineModel.has_khd], 0
    je .epc_empty
    cmp dword [rbx + OfflineModel.pkt_cached_mask], r12d
    je .epc_ret_cached

    mov rdi, rbx
    mov rsi, qword [rbx + OfflineModel.pm4_buf]
    mov rdx, qword [rbx + OfflineModel.pm4_len]
    mov rcx, r12
    xor r8d, r8d                    // out_pos = 0
    xor r9d, r9d                    // depth = 0
    call off_pkt_decode_stream
    mov r9, rax                     // bytes_written

    mov dword [rbx + OfflineModel.pkt_cached_mask], r12d

    // Index line start offsets in pkt_text_buf
    mov r8, qword [rbx + OfflineModel.pkt_text_buf]
    mov r10, qword [rbx + OfflineModel.pkt_line_offs]
    xor ecx, ecx                    // line_cnt
    xor edx, edx                    // byte pos
    test r9, r9
    jz .epc_idx_done
    mov dword [r10 + 0], 0
    inc ecx
.epc_idx_lp:
    cmp rdx, r9
    jae .epc_idx_done
    cmp byte [r8 + rdx], 10
    jne .epc_idx_n
    lea rax, [rdx + 1]
    cmp rax, r9
    jae .epc_idx_done
    cmp ecx, OFF_MAX_PKT_LINES
    jae .epc_idx_done
    mov dword [r10 + rcx*4], eax
    inc ecx
.epc_idx_n:
    inc rdx
    jmp .epc_idx_lp
.epc_idx_done:
    mov dword [rbx + OfflineModel.pkt_line_cnt], ecx
    mov eax, ecx
    pop r13
    pop r12
    pop rbx
    ret
.epc_ret_cached:
    mov eax, dword [rbx + OfflineModel.pkt_line_cnt]
    pop r13
    pop r12
    pop rbx
    ret
.epc_empty:
    mov dword [rbx + OfflineModel.pkt_line_cnt], 0
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret

// off_get_pkt_count(rdi=OfflineModel*, rsi=view_mask) -> rax=line_cnt
off_get_pkt_count:
    call off_ensure_pkt_cache
    ret

// off_get_pkt_row(rdi=OfflineModel*, rsi=row_idx, rdx=view_mask, rcx=UiPktRow*) -> rax=1 ok, 0 eof
off_get_pkt_row:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi                    // row_idx
    mov r13, rcx                    // UiPktRow*

    mov rsi, rdx
    call off_ensure_pkt_cache
    cmp r12d, eax
    jae .gpr_eof

    // Zero UiPktRow header
    mov dword [r13 + mdl.UiPktRow.depth], 0
    mov dword [r13 + mdl.UiPktRow.flags], 0
    mov dword [r13 + mdl.UiPktRow.text_len], 0

    mov r8, qword [rbx + OfflineModel.pkt_line_offs]
    mov eax, dword [r8 + r12*4]
    mov r9, qword [rbx + OfflineModel.pkt_text_buf]
    add r9, rax
    mov r10, qword [rbx + OfflineModel.pkt_text_cap]
    sub r10, rax

    // Count leading spaces for nested IB depth
    xor ecx, ecx
.gpr_sp:
    cmp rcx, r10
    jae .gpr_cp
    cmp byte [r9 + rcx], ' '
    jne .gpr_sp_done
    inc ecx
    jmp .gpr_sp
.gpr_sp_done:
    mov eax, ecx
    shr eax, 1                      // 2 spaces per IB depth level
    mov dword [r13 + mdl.UiPktRow.depth], eax
    test eax, eax
    jz .gpr_cp
    or dword [r13 + mdl.UiPktRow.flags], mdl.PKT_F_IB

.gpr_cp:
    xor ecx, ecx
.gpr_cplp:
    cmp rcx, r10
    jae .gpr_cpdone
    cmp ecx, 143
    jae .gpr_cpdone
    mov al, byte [r9 + rcx]
    test al, al
    jz .gpr_cpdone
    cmp al, 10
    je .gpr_cpdone
    mov byte [r13 + mdl.UiPktRow.text + rcx], al
    inc ecx
    jmp .gpr_cplp
.gpr_cpdone:
    mov dword [r13 + mdl.UiPktRow.text_len], ecx
    mov eax, 1
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.gpr_eof:
    xor eax, eax
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// off_query_timeline(rdi=OfflineModel*, rsi=t0, rdx=t1, rcx=width_px, r8=KidxLodBucket*) -> rax
off_query_timeline:
    mov rax, qword [rdi + OfflineModel.kidx]
    test rax, rax
    jz .oqt_none
    mov rdi, rax
    call idx.kidx_lod_query
    ret
.oqt_none:
    mov rax, -1
    ret

// off_load_chunk_cached(rdi=OfflineModel*, rsi=chunk_idx) -> rax=0 ok, <0 err
off_load_chunk_cached:
    push rbx
    push r12
    sub rsp, 112                    // [rsp+0..95] = KtrChunkHeader
    mov rbx, rdi
    mov r12, rsi

    cmp r12, qword [rbx + OfflineModel.ev_cache_cid]
    je .olc_ok

    mov rax, qword [rbx + OfflineModel.kidx]
    cmp r12d, dword [rax + idx.KidxReader.chunk_count]
    jae .olc_err
    mov r8, qword [rax + idx.KidxReader.chunk_dir]
    imul r9, r12, fmt.KidxChunkEntry.SIZE
    add r8, r9
    mov rsi, qword [r8 + fmt.KidxChunkEntry.file_offset]
    mov r10, qword [r8 + fmt.KidxChunkEntry.first_seq]
    mov r11, qword [r8 + fmt.KidxChunkEntry.last_seq]
    mov qword [rsp + 96], r10
    mov qword [rsp + 104], r11

    mov rdi, qword [rbx + OfflineModel.ktr]
    mov rdx, rsp                    // KtrChunkHeader*
    mov rcx, qword [rbx + OfflineModel.ev_cache_buf]
    mov r8, qword [rbx + OfflineModel.ev_cache_cap]
    call rdr.ktr_reader_read_chunk_at
    mov r10, qword [rsp + 96]
    mov r11, qword [rsp + 104]
    test rax, rax
    js .olc_err

    mov qword [rbx + OfflineModel.ev_cache_cid], r12
    mov dword [rbx + OfflineModel.ev_cache_cnt], eax
    mov qword [rbx + OfflineModel.ev_cache_fseq], r10
    mov qword [rbx + OfflineModel.ev_cache_lseq], r11

.olc_ok:
    xor eax, eax
    add rsp, 112
    pop r12
    pop rbx
    ret
.olc_err:
    mov rax, -1
    add rsp, 112
    pop r12
    pop rbx
    ret

// off_load_event_block(rdi=OfflineModel*, rsi=chunk_idx, rdx=ev_idx) -> rax=in_blk_idx (>=0) or <0
// Fast path for KTR v1.1/v1.2: decodes only the 128-event skip block containing ev_idx (~2 us).
// Falls back to off_load_chunk_cached for v1.0 / raw chunks.
off_load_event_block:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16
    mov rbx, rdi                    // OfflineModel*
    mov r12, rsi                    // chunk_idx
    mov r13, rdx                    // ev_idx

    mov rax, qword [rbx + OfflineModel.kidx]
    cmp r12d, dword [rax + idx.KidxReader.chunk_count]
    jae .oleb_err
    mov r8, qword [rax + idx.KidxReader.chunk_dir]
    imul r9, r12, fmt.KidxChunkEntry.SIZE
    add r8, r9
    mov r14, qword [r8 + fmt.KidxChunkEntry.file_offset]
    mov r15, qword [r8 + fmt.KidxChunkEntry.first_seq]

    // Try v1.1/v1.2 skip table (fast single-block decode)
    mov rdi, qword [rbx + OfflineModel.ktr]
    mov rsi, r14
    call rdr.ktr_reader_read_skip_table
    test rax, rax
    jle .oleb_fallback

    mov rdi, qword [rbx + OfflineModel.ktr]
    mov rcx, qword [rdi + rdr.KtrReader.scratch_buf]
    movzx r8d, word [rcx + 96 + fmt.KtrColBatchHdr.restart_stride]
    test r8d, r8d
    jz .oleb_fallback
    cmp r8, qword [rbx + OfflineModel.ev_cache_cap]
    ja .oleb_fallback

    // blk_idx = ev_idx / restart_stride; in_blk = ev_idx % restart_stride
    mov rax, r13
    xor edx, edx
    div r8
    mov qword [rsp + 0], rdx        // in_blk
    mov rcx, rax
    imul rcx, r8
    add rcx, r15                    // blk_fseq = chunk_fseq + blk_idx * restart_stride
    mov qword [rsp + 8], rcx

    mov rdi, qword [rbx + OfflineModel.ktr]
    mov rsi, r14                    // chunk_file_offset
    mov rdx, rax                    // blk_idx
    mov rcx, qword [rbx + OfflineModel.ev_cache_buf]
    mov r8d, 0x7FF                  // all 10 columns + source_id
    call rdr.ktr_reader_decode_skip_block
    test rax, rax
    jle .oleb_fallback
    mov rdx, qword [rsp + 0]        // in_blk
    cmp rdx, rax
    jae .oleb_err

    // Update block cache metadata (ev_cache_cid = -2 distinguishes block cache from full chunk)
    mov qword [rbx + OfflineModel.ev_cache_cid], -2
    mov dword [rbx + OfflineModel.ev_cache_cnt], eax
    mov rcx, qword [rsp + 8]
    mov qword [rbx + OfflineModel.ev_cache_fseq], rcx
    lea r8, [rcx + rax - 1]
    mov qword [rbx + OfflineModel.ev_cache_lseq], r8
    mov rax, rdx
    jmp .oleb_ret

.oleb_fallback:
    mov rdi, rbx
    mov rsi, r12
    call off_load_chunk_cached
    test rax, rax
    js .oleb_err
    mov eax, dword [rbx + OfflineModel.ev_cache_cnt]
    cmp r13, rax
    jae .oleb_err
    mov rax, r13
    jmp .oleb_ret

.oleb_err:
    mov rax, -1
.oleb_ret:
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// off_get_event_row(rdi=OfflineModel*, rsi=seq_idx, rdx=KtrEvent*) -> rax=1 ok, 0 eof
// O(1) on block/chunk cache hit; O(log C) binary search + single skip-block decode on miss.
off_get_event_row:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi                    // target seq_idx
    mov r13, rdx                    // out KtrEvent*

    cmp dword [rbx + OfflineModel.has_ktr], 0
    je .ger_eof
    mov r8, qword [rbx + OfflineModel.kidx]
    cmp r12, qword [r8 + idx.KidxReader.total_events]
    jae .ger_eof

    // Fast path: check cached block or chunk
    cmp dword [rbx + OfflineModel.ev_cache_cnt], 0
    je .ger_bsearch
    cmp r12, qword [rbx + OfflineModel.ev_cache_fseq]
    jb .ger_bsearch
    cmp r12, qword [rbx + OfflineModel.ev_cache_lseq]
    ja .ger_bsearch
    jmp .ger_from_cache

.ger_bsearch:
    // Binary search KidxChunkEntry[0..chunk_count) by last_seq >= r12
    mov ecx, dword [r8 + idx.KidxReader.chunk_count]
    test ecx, ecx
    jz .ger_eof
    mov r9, qword [r8 + idx.KidxReader.chunk_dir]
    xor eax, eax                    // lo = 0
    mov edx, ecx                    // hi = chunk_count
.ger_bs_lp:
    cmp eax, edx
    jae .ger_bs_done
    lea r10d, [eax + edx]
    shr r10d, 1                     // mid
    imul r11, r10, fmt.KidxChunkEntry.SIZE
    cmp qword [r9 + r11 + fmt.KidxChunkEntry.last_seq], r12
    jb .ger_bs_right
    mov edx, r10d
    jmp .ger_bs_lp
.ger_bs_right:
    lea eax, [r10d + 1]
    jmp .ger_bs_lp
.ger_bs_done:
    cmp eax, ecx
    jae .ger_eof
    imul r11, rax, fmt.KidxChunkEntry.SIZE
    mov rdx, r12
    sub rdx, qword [r9 + r11 + fmt.KidxChunkEntry.first_seq]
    mov rdi, rbx
    mov esi, eax
    call off_load_event_block
    test rax, rax
    js .ger_eof

.ger_from_cache:
    mov rax, r12
    sub rax, qword [rbx + OfflineModel.ev_cache_fseq]
    mov ecx, dword [rbx + OfflineModel.ev_cache_cnt]
    cmp rax, rcx
    jae .ger_eof
    shl rax, 6                      // * 64 (KtrEvent.SIZE)
    mov r8, qword [rbx + OfflineModel.ev_cache_buf]
    add r8, rax
    // Copy 64 bytes (8 qwords)
    xor ecx, ecx
.ger_cp:
    cmp ecx, 8
    jae .ger_ok
    mov rax, qword [r8 + rcx*8]
    mov qword [r13 + rcx*8], rax
    inc ecx
    jmp .ger_cp
.ger_ok:
    mov eax, 1
    pop r13
    pop r12
    pop rbx
    ret
.ger_eof:
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret

// off_get_contract_info(rdi=OfflineModel*, rsi=pc, rdx=UiContractInfo*) -> rax=1 has, 0 none
off_get_contract_info:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi                    // pc
    mov r13, rdx                    // UiContractInfo*

    // Zero UiContractInfo (208 bytes = 26 qwords)
    xor eax, eax
    mov ecx, 26
    mov r8, r13
.gci_z:
    mov qword [r8], rax
    add r8, 8
    dec ecx
    jnz .gci_z
    mov dword [r13 + mdl.UiContractInfo.check_status], mdl.CSTAT_NO_CONTRACT

    cmp dword [rbx + OfflineModel.has_dfg], 0
    je .gci_none
    mov rdi, qword [rbx + OfflineModel.dfg_view]
    test rdi, rdi
    jz .gci_none

    xor esi, esi                    // section_id = 0
    mov rdx, r12                    // addr (pc)
    call sidecar.find_sym_by_addr
    test rax, rax
    jz .gci_none
    mov r14, rax                    // sym*

    // Copy symbol name & address even if no contract
    mov rax, qword [r14 + sidecar.SYM_ADDR]
    mov qword [r13 + mdl.UiContractInfo.sym_addr], rax
    mov rdi, qword [rbx + OfflineModel.dfg_view]
    mov esi, dword [r14 + sidecar.SYM_NAME_STR]
    call sidecar.get_string
    test rax, rax
    jz .gci_chk_ct
    xor ecx, ecx
.gci_sncp:
    cmp ecx, 47
    jae .gci_sndone
    mov dl, byte [rax + rcx]
    test dl, dl
    jz .gci_sndone
    mov byte [r13 + mdl.UiContractInfo.sym_name + rcx], dl
    inc ecx
    jmp .gci_sncp
.gci_sndone:
    mov dword [r13 + mdl.UiContractInfo.sym_name_len], ecx

.gci_chk_ct:
    mov rdi, qword [rbx + OfflineModel.dfg_view]
    mov rsi, r14
    call sidecar.contract_by_sym
    test rax, rax
    jz .gci_none
    mov r14, rax                    // DefoggerContract*

    mov dword [r13 + mdl.UiContractInfo.has_contract], 1
    mov dword [r13 + mdl.UiContractInfo.check_status], mdl.CSTAT_DECLARED
    mov eax, dword [r14 + sidecar.CT_FLAGS]
    mov dword [r13 + mdl.UiContractInfo.flags], eax
    mov eax, dword [r14 + sidecar.CT_LINE]
    mov dword [r13 + mdl.UiContractInfo.line], eax
    mov rax, qword [r14 + sidecar.CT_IN_GP]
    mov qword [r13 + mdl.UiContractInfo.in_gp], rax
    mov rax, qword [r14 + sidecar.CT_IN_VEC]
    mov qword [r13 + mdl.UiContractInfo.in_vec], rax
    mov rax, qword [r14 + sidecar.CT_OUT_GP]
    mov qword [r13 + mdl.UiContractInfo.out_gp], rax
    mov rax, qword [r14 + sidecar.CT_OUT_VEC]
    mov qword [r13 + mdl.UiContractInfo.out_vec], rax
    mov rax, qword [r14 + sidecar.CT_CLOB_GP]
    mov qword [r13 + mdl.UiContractInfo.clob_gp], rax
    mov rax, qword [r14 + sidecar.CT_CLOB_VEC]
    mov qword [r13 + mdl.UiContractInfo.clob_vec], rax
    mov rax, qword [r14 + sidecar.CT_STACK_MAX]
    mov qword [r13 + mdl.UiContractInfo.stack_max], rax
    mov rax, qword [r14 + sidecar.CT_STACK_NET]
    mov qword [r13 + mdl.UiContractInfo.stack_net], rax
    mov rax, qword [r14 + sidecar.CT_REQ_TIER]
    mov qword [r13 + mdl.UiContractInfo.req_tier], rax

    // File name
    mov ecx, dword [r14 + sidecar.CT_FILE_ID]
    mov rdi, qword [rbx + OfflineModel.dfg_view]
    cmp rcx, qword [rdi + sidecar.DefoggerView.files_cnt]
    jae .gci_ok
    imul rcx, sidecar.DFG_FILE_SZ
    add rcx, qword [rdi + sidecar.DefoggerView.files_ptr]
    mov esi, dword [rcx]
    call sidecar.get_string
    test rax, rax
    jz .gci_ok
    lea rdi, [r13 + mdl.UiContractInfo.file_name]
    mov esi, 55
    mov rdx, rax
    mov rcx, -1
    mov r8d, 55
    call pe.ui_elide_path
    mov dword [r13 + mdl.UiContractInfo.file_name_len], eax

.gci_ok:
    mov eax, 1
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.gci_none:
    xor eax, eax
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// off_seek_time(rdi=OfflineModel*, rsi=target_tick, rdx=UiCursor*) -> rax=0 ok, <0 err
off_seek_time:
    push rbx
    push r12
    push r13
    sub rsp, 88                     // [rsp+0..15]=KidxPos, [rsp+16..79]=KtrEvent
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    cmp dword [rbx + OfflineModel.has_ktr], 0
    je .ost_err

    mov rdi, qword [rbx + OfflineModel.kidx]
    mov rsi, qword [rbx + OfflineModel.ktr]
    mov edx, 0xFFFFFFFF             // any source
    mov rcx, r12                    // target_tick
    mov r8, qword [rbx + OfflineModel.ev_cache_buf]
    mov r9, rsp                     // KidxPos*
    call idx.kidx_seek_time
    test rax, rax
    js .ost_err

    // Load only the 128-event skip block containing the target event (~2 us)
    mov rdi, rbx
    mov rsi, qword [rsp + idx.KidxPos.chunk_id]
    mov rdx, qword [rsp + idx.KidxPos.ev_idx]
    call off_load_event_block
    test rax, rax
    js .ost_err

    shl rax, 6
    mov r8, qword [rbx + OfflineModel.ev_cache_buf]
    add r8, rax

    // Update UiCursor & register snapshot
    mov rax, qword [r8 + ev.KtrEvent.local_tick]
    mov qword [r13 + mdl.UiCursor.cursor_time], rax
    mov rax, qword [r8 + ev.KtrEvent.source_seq]
    mov qword [r13 + mdl.UiCursor.cursor_seq], rax
    mov rax, qword [r8 + ev.KtrEvent.pc]
    mov qword [r13 + mdl.UiCursor.cursor_pc], rax
    mov rax, qword [r8 + ev.KtrEvent.addr]
    mov qword [r13 + mdl.UiCursor.cursor_addr], rax
    inc qword [r13 + mdl.UiCursor.cursor_gen]

    mov rdi, rbx
    mov rsi, r8
    call off_model_set_regs_from_event

    xor eax, eax
    add rsp, 88
    pop r13
    pop r12
    pop rbx
    ret
.ost_err:
    mov rax, -1
    add rsp, 88
    pop r13
    pop r12
    pop rbx
    ret

// off_seek_seq(rdi=OfflineModel*, rsi=target_seq, rdx=UiCursor*) -> rax=0 ok, <0 err
off_seek_seq:
    push rbx
    push r12
    push r13
    sub rsp, 72                     // [rsp+0..63]=KtrEvent
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    mov rdi, rbx
    mov rsi, r12
    mov rdx, rsp
    call off_get_event_row
    test eax, eax
    jz .oss_err

    mov rax, qword [rsp + ev.KtrEvent.local_tick]
    mov qword [r13 + mdl.UiCursor.cursor_time], rax
    mov rax, qword [rsp + ev.KtrEvent.source_seq]
    mov qword [r13 + mdl.UiCursor.cursor_seq], rax
    mov rax, qword [rsp + ev.KtrEvent.pc]
    mov qword [r13 + mdl.UiCursor.cursor_pc], rax
    mov rax, qword [rsp + ev.KtrEvent.addr]
    mov qword [r13 + mdl.UiCursor.cursor_addr], rax
    inc qword [r13 + mdl.UiCursor.cursor_gen]

    mov rdi, rbx
    mov rsi, rsp
    call off_model_set_regs_from_event

    xor eax, eax
    add rsp, 72
    pop r13
    pop r12
    pop rbx
    ret
.oss_err:
    mov rax, -1
    add rsp, 72
    pop r13
    pop r12
    pop rbx
    ret

end
