// tools/defogger/diff/tracer_a64.asm — Layer 2: AArch64 RSP Single-Step KTR v1 Tracer
// Consumes tools/defogger/target/rsp/* read-only to connect to `qemu-aarch64 -g <port>`,
// single-step until target exit or max_steps, and emit KTR v1 KTR_CHUNK_REG_IMAGE chunks
// containing KtrRegSnapA64 snapshots (280 bytes each).
// Zero hidden globals: caller supplies TracerA64Work*.
// Dependencies: target/rsp/*, trace/format.asm, diff/types.asm, diff/ktr_mini.asm, std/mem.asm
// Regions: text

import "std/mem.asm" as mem
import "defogger/target/rsp/types.asm" as t
import "defogger/target/rsp/xml.asm" as rxml
import "defogger/target/rsp/client.asm" as rcli
import "defogger/target/rsp/transport_linux.asm" as tr
import "defogger/trace/format.asm" as kfmt
import "defogger/replay/schema.asm" as rsc
import "defogger/replay/delta_codec.asm" as dcod
import "defogger/arch/a64/types.asm" as a64t
import "defogger/arch/a64/decode.asm" as a64d
import "defogger/diff/types.asm" as dt
import "defogger/diff/ktr_mini.asm" as kmini
import "defogger/diff/slice.asm" as slc

if_arch x86
    bits 64
end

TR_A64_BATCH     = 64           // 64 * 280 = 17920 bytes per chunk
TR_A64_DELTA_CAP = 65536        // 64 KiB delta buffer (handles SVE up to VL=256B)
TR_A64_XML_CAP   = 32768
TR_A64_REG_CAP   = 256
TR_A64_STR_CAP   = 4096
TR_A64_REG_NONE  = 0xFFFFFFFF
TR_A64_ICACHE_SZ = 256          // Direct-mapped instruction fetch cache entries

TA64_DIRTY_FPCR  = 0x01
TA64_DIRTY_FPSR  = 0x02
TA64_DIRTY_VG    = 0x04
TA64_DIRTY_FFR   = 0x08
TA64_DIRTY_ALL   = 0x0F

// A64 feature bits that can modify FPSR (cumulative FP/saturating SIMD/SVE flags)
TA64_FPSR_FEATS  = a64t.FEAT_FP | a64t.FEAT_ASIMD | a64t.FEAT_SVE | a64t.FEAT_SVE2 | a64t.FEAT_FP16 | a64t.FEAT_BF16 | a64t.FEAT_JSCVT | a64t.FEAT_FCMA | a64t.FEAT_FRINTTS | a64t.FEAT_RDM | a64t.FEAT_DOTPROD | a64t.FEAT_I8MM | a64t.FEAT_FP8 | a64t.FEAT_FAMINMAX | a64t.FEAT_LSFE

struct Ta64ICacheEnt
    pc:    u64
    insn:  u32
    valid: u32
end
assert Ta64ICacheEnt.SIZE == 16

struct TracerA64Work
    vt:          u8[t.RspTransport.SIZE]
    lt:          u8[tr.LinuxTransport.SIZE]
    rsp:         u8[t.RspCtx.SIZE]
    stop:        u8[t.RspStopReply.SIZE]
    rx_buf:      u8[8192]
    pkt_buf:     u8[8192]
    tx_buf:      u8[8192]
    regs_raw:    u8[4096]
    regs_avail:  u8[512]
    regtab:      u8[t.RspRegTable.SIZE]
    rsp_regs:    u8[TR_A64_REG_CAP * t.RspRegDesc.SIZE]
    rsp_strs:    u8[TR_A64_STR_CAP]
    xml_buf:     u8[TR_A64_XML_CAP]
    fpcr_regnum: u32
    fpsr_regnum: u32
    vg_regnum:   u32
    ffr_regnum:  u32
    fpcr_goff:   u32
    fpsr_goff:   u32
    vg_goff:     u32
    ffr_goff:    u32
    has_sve:     u32
    has_v:       u32
    prev_fpcr:   u32
    prev_fpsr:   u32
    prev_vl:     u32
    prev_evid:   u32
    last_g_len:  u32
    dirty_vec:   u32
    dirty_p:     u32
    dirty_ctrl:  u32
    v_regnum:    u8[32 * 4]     // u32[32]: RSP regnum for v0..v31 or z0..z31
    p_regnum:    u8[16 * 4]     // u32[16]: RSP regnum for p0..p15
    v_goff:      u8[32 * 4]     // u32[32]: g-packet byte offset (or RSP_REG_GOFF_UNKNOWN)
    p_goff:      u8[16 * 4]     // u32[16]: g-packet byte offset (or RSP_REG_GOFF_UNKNOWN)
    prev_z:      u8[32 * 256]   // previous V0..V31 (low 16B) or Z0..Z31 (up to 256B)
    prev_p:      u8[16 * 32]    // previous P0..P15 (up to 32B)
    prev_ffr:    u8[32]         // previous FFR (up to 32B)
    cur_z:       u8[32 * 256]   // bulk-read buffer for Z0..Z31 / V0..V31
    cur_p:       u8[16 * 32]    // bulk-read buffer for P0..P15
    cur_ffr:     u8[32]         // bulk-read buffer for FFR
    cur_fpcr:    u64            // bulk-read buffer for FPCR
    cur_fpsr:    u64            // bulk-read buffer for FPSR
    cur_vg:      u64            // bulk-read buffer for VG
    bulk_reqs:   u8[64 * t.RspRegReadReq.SIZE]
    z_req_idx:   u8[32 * 4]     // i32[32]: index in bulk_reqs or -1
    p_req_idx:   u8[16 * 4]     // i32[16]: index in bulk_reqs or -1
    xor_buf:     u8[256]
    icache:      u8[TR_A64_ICACHE_SZ * Ta64ICacheEnt.SIZE]
    writer:      u8[kmini.KtrMiniWriter.SIZE]
    batch:       u8[TR_A64_BATCH * dt.KtrRegSnapA64.SIZE]
    code_batch:  u8[TR_A64_BATCH * dt.KtrStepCode.SIZE]
    delta_buf:   u8[TR_A64_DELTA_CAP]
    dctx:        u8[a64t.A64DecodeCtx.SIZE]
    insn:        u8[a64t.A64Insn.SIZE]
    sinfo:       u8[slc.SliceInsnInfo.SIZE]
    old_mem:     u8[16]
    new_mem:     u8[16]
end

if_arch x86_64
    contract _ta64_init_fp_sve
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1056
        stack_net 0
    end
    contract _ta64_insn_dirty_mask
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rdi, r8..r11, flags
        stack_max 40
        stack_net 0
    end
    contract _ta64_capture_fp_sve_deltas
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 584
        stack_net 0
    end
    contract trace_record_a64
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1600
        stack_net 0
    end
end

region text, align=16
if_arch x86_64

// _ta64_init_fp_sve(rdi=TracerA64Work*)
// Fetches target.xml and resolves FPCR/FPSR/VG/FFR and SVE Z0..Z31/P0..P15 or V0..V31 regnums.
_ta64_init_fp_sve:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 24                 // [rsp+0..7] name_buf
    mov rbx, rdi

    mov dword [rbx + TracerA64Work.fpcr_regnum], TR_A64_REG_NONE
    mov dword [rbx + TracerA64Work.fpsr_regnum], TR_A64_REG_NONE
    mov dword [rbx + TracerA64Work.vg_regnum],   TR_A64_REG_NONE
    mov dword [rbx + TracerA64Work.ffr_regnum],  TR_A64_REG_NONE
    mov dword [rbx + TracerA64Work.fpcr_goff],   t.RSP_REG_GOFF_UNKNOWN
    mov dword [rbx + TracerA64Work.fpsr_goff],   t.RSP_REG_GOFF_UNKNOWN
    mov dword [rbx + TracerA64Work.vg_goff],     t.RSP_REG_GOFF_UNKNOWN
    mov dword [rbx + TracerA64Work.ffr_goff],    t.RSP_REG_GOFF_UNKNOWN
    mov dword [rbx + TracerA64Work.has_sve],     0
    mov dword [rbx + TracerA64Work.has_v],       0
    mov dword [rbx + TracerA64Work.prev_fpcr],   0
    mov dword [rbx + TracerA64Work.prev_fpsr],   0
    mov dword [rbx + TracerA64Work.prev_vl],     0
    mov dword [rbx + TracerA64Work.prev_evid],   0
    mov dword [rbx + TracerA64Work.last_g_len],  0
    mov dword [rbx + TracerA64Work.dirty_vec],   0xFFFFFFFF
    mov dword [rbx + TracerA64Work.dirty_p],     0xFFFF
    mov dword [rbx + TracerA64Work.dirty_ctrl],  TA64_DIRTY_ALL

    lea rdi, [rbx + TracerA64Work.prev_z]
    mov esi, 32 * 256 + 16 * 32 + 32
    call mem.zero

    lea rdi, [rbx + TracerA64Work.icache]
    mov esi, TR_A64_ICACHE_SZ * Ta64ICacheEnt.SIZE
    call mem.zero

    lea rdi, [rbx + TracerA64Work.regtab]
    lea rsi, [rbx + TracerA64Work.rsp_regs]
    mov edx, TR_A64_REG_CAP
    lea rcx, [rbx + TracerA64Work.rsp_strs]
    mov r8d, TR_A64_STR_CAP
    call rxml.regtab_init

    lea rdi, [rbx + TracerA64Work.rsp]
    lea rsi, [rbx + TracerA64Work.regtab]
    lea rdx, [rbx + TracerA64Work.xml_buf]
    mov ecx, TR_A64_XML_CAP
    call rxml.fetch_target_xml

    lea r12, [rbx + TracerA64Work.regtab]

    // Lookup "fpcr", "fpsr", "vg", "ffr" via stack buffer (no rodata region needed)
    mov dword [rsp + 0], 0x72637066     // "fpcr"
    mov rdi, r12
    mov rsi, rsp
    mov edx, 4
    call rxml.regtab_find_by_name
    test rax, rax
    jz .i_fpsr
    mov eax, dword [rax + t.RspRegDesc.regnum]
    mov dword [rbx + TracerA64Work.fpcr_regnum], eax
    mov rdi, r12
    mov rsi, rsp
    mov edx, 4
    call rxml.regtab_find_by_name
    mov eax, dword [rax + t.RspRegDesc.g_offset]
    mov dword [rbx + TracerA64Work.fpcr_goff], eax
.i_fpsr:
    mov dword [rsp + 0], 0x72737066     // "fpsr"
    mov rdi, r12
    mov rsi, rsp
    mov edx, 4
    call rxml.regtab_find_by_name
    test rax, rax
    jz .i_vg
    mov ecx, dword [rax + t.RspRegDesc.g_offset]
    mov eax, dword [rax + t.RspRegDesc.regnum]
    mov dword [rbx + TracerA64Work.fpsr_regnum], eax
    mov dword [rbx + TracerA64Work.fpsr_goff], ecx
.i_vg:
    mov word [rsp + 0], 0x6776          // "vg"
    mov rdi, r12
    mov rsi, rsp
    mov edx, 2
    call rxml.regtab_find_by_name
    test rax, rax
    jz .i_ffr
    mov ecx, dword [rax + t.RspRegDesc.g_offset]
    mov eax, dword [rax + t.RspRegDesc.regnum]
    mov dword [rbx + TracerA64Work.vg_regnum], eax
    mov dword [rbx + TracerA64Work.vg_goff], ecx
.i_ffr:
    mov dword [rsp + 0], 0x00726666     // "ffr"
    mov rdi, r12
    mov rsi, rsp
    mov edx, 3
    call rxml.regtab_find_by_name
    test rax, rax
    jz .i_z_probe
    mov ecx, dword [rax + t.RspRegDesc.g_offset]
    mov eax, dword [rax + t.RspRegDesc.regnum]
    mov dword [rbx + TracerA64Work.ffr_regnum], eax
    mov dword [rbx + TracerA64Work.ffr_goff], ecx

.i_z_probe:
    mov byte [rsp + 0], 'z'
    mov byte [rsp + 1], '0'
    mov rdi, r12
    mov rsi, rsp
    mov edx, 2
    call rxml.regtab_find_by_name
    test rax, rax
    jz .i_v_probe

    mov dword [rbx + TracerA64Work.has_sve], 1
    xor r13d, r13d
.i_z_lp:
    cmp r13d, 32
    jae .i_p_init
    mov byte [rsp + 0], 'z'
    cmp r13d, 10
    jae .i_z_2d
    lea eax, [r13d + '0']
    mov byte [rsp + 1], al
    mov edx, 2
    jmp .i_z_lk
.i_z_2d:
    mov eax, r13d
    xor edx, edx
    mov ecx, 10
    div ecx
    add eax, '0'
    add edx, '0'
    mov byte [rsp + 1], al
    mov byte [rsp + 2], dl
    mov edx, 3
.i_z_lk:
    mov rdi, r12
    mov rsi, rsp
    call rxml.regtab_find_by_name
    test rax, rax
    jz .i_z_none
    mov ecx, dword [rax + t.RspRegDesc.g_offset]
    mov eax, dword [rax + t.RspRegDesc.regnum]
    mov dword [rbx + TracerA64Work.v_regnum + r13*4], eax
    mov dword [rbx + TracerA64Work.v_goff + r13*4], ecx
    jmp .i_z_nx
.i_z_none:
    mov dword [rbx + TracerA64Work.v_regnum + r13*4], TR_A64_REG_NONE
    mov dword [rbx + TracerA64Work.v_goff + r13*4], t.RSP_REG_GOFF_UNKNOWN
.i_z_nx:
    inc r13d
    jmp .i_z_lp

.i_p_init:
    xor r13d, r13d
.i_p_lp:
    cmp r13d, 16
    jae .i_ret
    mov byte [rsp + 0], 'p'
    cmp r13d, 10
    jae .i_p_2d
    lea eax, [r13d + '0']
    mov byte [rsp + 1], al
    mov edx, 2
    jmp .i_p_lk
.i_p_2d:
    mov eax, r13d
    xor edx, edx
    mov ecx, 10
    div ecx
    add eax, '0'
    add edx, '0'
    mov byte [rsp + 1], al
    mov byte [rsp + 2], dl
    mov edx, 3
.i_p_lk:
    mov rdi, r12
    mov rsi, rsp
    call rxml.regtab_find_by_name
    test rax, rax
    jz .i_p_none
    mov ecx, dword [rax + t.RspRegDesc.g_offset]
    mov eax, dword [rax + t.RspRegDesc.regnum]
    mov dword [rbx + TracerA64Work.p_regnum + r13*4], eax
    mov dword [rbx + TracerA64Work.p_goff + r13*4], ecx
    jmp .i_p_nx
.i_p_none:
    mov dword [rbx + TracerA64Work.p_regnum + r13*4], TR_A64_REG_NONE
    mov dword [rbx + TracerA64Work.p_goff + r13*4], t.RSP_REG_GOFF_UNKNOWN
.i_p_nx:
    inc r13d
    jmp .i_p_lp

.i_v_probe:
    mov byte [rsp + 0], 'v'
    mov byte [rsp + 1], '0'
    mov rdi, r12
    mov rsi, rsp
    mov edx, 2
    call rxml.regtab_find_by_name
    test rax, rax
    jz .i_ret

    mov dword [rbx + TracerA64Work.has_v], 1
    xor r13d, r13d
.i_v_lp:
    cmp r13d, 32
    jae .i_ret
    mov byte [rsp + 0], 'v'
    cmp r13d, 10
    jae .i_v_2d
    lea eax, [r13d + '0']
    mov byte [rsp + 1], al
    mov edx, 2
    jmp .i_v_lk
.i_v_2d:
    mov eax, r13d
    xor edx, edx
    mov ecx, 10
    div ecx
    add eax, '0'
    add edx, '0'
    mov byte [rsp + 1], al
    mov byte [rsp + 2], dl
    mov edx, 3
.i_v_lk:
    mov rdi, r12
    mov rsi, rsp
    call rxml.regtab_find_by_name
    test rax, rax
    jz .i_v_none
    mov ecx, dword [rax + t.RspRegDesc.g_offset]
    mov eax, dword [rax + t.RspRegDesc.regnum]
    mov dword [rbx + TracerA64Work.v_regnum + r13*4], eax
    mov dword [rbx + TracerA64Work.v_goff + r13*4], ecx
    jmp .i_v_nx
.i_v_none:
    mov dword [rbx + TracerA64Work.v_regnum + r13*4], TR_A64_REG_NONE
    mov dword [rbx + TracerA64Work.v_goff + r13*4], t.RSP_REG_GOFF_UNKNOWN
.i_v_nx:
    inc r13d
    jmp .i_v_lp

.i_ret:
    add rsp, 24
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// _ta64_insn_dirty_mask(rdi=TracerA64Work*, rsi=A64Insn*) -> rax=1_if_full_icache_flush_else_0
// Conservative A64 write-set analysis for FP/SIMD/SVE/FPCR/FPSR/VG/FFR.
// Unknown / decode failure / syscall / MSR / SME => conservatively mark ALL dirty.
_ta64_insn_dirty_mask:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                // TracerA64Work*
    mov r12, rsi                // A64Insn*

    // Decode failure or exception/syscall/trap -> conservative ALL dirty + flush icache
    cmp byte [r12 + a64t.A64Insn.status], a64t.A64_OK
    jne .dm_all_flush
    movzx eax, byte [r12 + a64t.A64Insn.cf_class]
    cmp eax, a64t.CF_ERET
    jae .dm_all_flush

    // SME / SME2 -> conservative ALL dirty
    mov rax, qword [r12 + a64t.A64Insn.feature]
    mov rcx, a64t.FEAT_SME | a64t.FEAT_SME2
    test rax, rcx
    jnz .dm_all_noflush

    xor r13d, r13d              // vec_mask = 0
    xor r14d, r14d              // p_mask = 0
    xor r15d, r15d              // ctrl_mask = 0

    // Scan all operands for MSR / PSTATE / SYSOP / SME tiles
    movzx ecx, byte [r12 + a64t.A64Insn.op_count]
    xor edx, edx
.dm_sys_lp:
    cmp edx, ecx
    jae .dm_sys_done
    imul r8, rdx, a64t.A64Operand.SIZE
    lea r9, [r12 + a64t.A64Insn.operands + r8]
    movzx eax, byte [r9 + a64t.A64Operand.kind]
    cmp eax, a64t.OP_SYSOP
    je .dm_all_flush
    cmp eax, a64t.OP_PSTATE
    je .dm_all_noflush
    cmp eax, a64t.OP_ZA_SLICE
    je .dm_all_noflush
    cmp eax, a64t.OP_P_IDX
    je .dm_all_noflush
    cmp eax, a64t.OP_SYSREG
    jne .dm_sys_nx
    test word [r9 + a64t.A64Operand.flags], a64t.OPF_SYSREG_W
    jnz .dm_all_noflush
.dm_sys_nx:
    inc edx
    jmp .dm_sys_lp

.dm_sys_done:
    // Pure store (mem_rw == ACC_WRITE, not atomic FEAT_LSFE) never writes FP/SIMD/SVE/FPSR/FFR
    movzx eax, byte [r12 + a64t.A64Insn.mem_rw]
    cmp eax, a64t.ACC_WRITE
    jne .dm_not_store
    mov rdx, qword [r12 + a64t.A64Insn.feature]
    mov r8, a64t.FEAT_LSFE
    test rdx, r8
    jz .dm_store_ret

.dm_not_store:
    // SVE instruction -> conservatively mark FFR dirty (covers setffr/wrffr/ldff1*/ldnf1*)
    test word [r12 + a64t.A64Insn.insn_flags], a64t.IF_SVE
    jnz .dm_mark_ffr
    mov rdx, qword [r12 + a64t.A64Insn.feature]
    mov r8d, a64t.FEAT_SVE | a64t.FEAT_SVE2
    test rdx, r8
    jz .dm_chk_fpsr
.dm_mark_ffr:
    or r15d, TA64_DIRTY_FFR

.dm_chk_fpsr:
    // Non-load/non-store FP/SIMD/SVE ops (or FEAT_LSFE atomic FP) can modify FPSR
    movzx eax, byte [r12 + a64t.A64Insn.mem_rw]
    test eax, eax
    jz .dm_fpsr_feat
    mov rdx, qword [r12 + a64t.A64Insn.feature]
    mov r8, a64t.FEAT_LSFE
    test rdx, r8
    jz .dm_scan_dst
.dm_fpsr_feat:
    mov rdx, qword [r12 + a64t.A64Insn.feature]
    mov r8, TA64_FPSR_FEATS
    test rdx, r8
    jz .dm_scan_dst
    or r15d, TA64_DIRTY_FPSR

.dm_scan_dst:
    // Destination operand range: op0 for ALU/move (mem_rw==0), all ops for loads/RMW (ldp/ld1..4/cas/swp)
    movzx ecx, byte [r12 + a64t.A64Insn.op_count]
    test ecx, ecx
    jz .dm_store_ret
    cmp byte [r12 + a64t.A64Insn.mem_rw], a64t.ACC_NONE
    jne .dm_dst_lim_ok
    mov ecx, 1
.dm_dst_lim_ok:
    xor edx, edx
.dm_dst_lp:
    cmp edx, ecx
    jae .dm_store_ret
    imul r8, rdx, a64t.A64Operand.SIZE
    lea r9, [r12 + a64t.A64Insn.operands + r8]
    movzx eax, byte [r9 + a64t.A64Operand.kind]
    cmp eax, a64t.OP_REG
    je .dm_op_reg
    cmp eax, a64t.OP_VLIST
    je .dm_op_vlist
    jmp .dm_dst_nx

.dm_op_reg:
    movzx eax, byte [r9 + a64t.A64Operand.reg_class]
    cmp eax, a64t.RC_B
    jb .dm_dst_nx
    cmp eax, a64t.RC_Z
    jbe .dm_set_vec
    cmp eax, a64t.RC_P
    je .dm_set_pred
    cmp eax, a64t.RC_PN
    je .dm_set_pred
    // RC_ZA / RC_ZT0 -> conservative ALL
    jmp .dm_all_noflush
.dm_set_vec:
    movzx eax, byte [r9 + a64t.A64Operand.reg_id]
    and eax, 31
    bts r13d, eax
    jmp .dm_dst_nx
.dm_set_pred:
    movzx eax, byte [r9 + a64t.A64Operand.reg_id]
    and eax, 15
    bts r14d, eax
    jmp .dm_dst_nx

.dm_op_vlist:
    movzx r10d, byte [r9 + a64t.A64Operand.lane]    // count (1..4)
    test r10d, r10d
    jz .dm_all_noflush
    cmp r10d, 4
    ja .dm_all_noflush
    mov r11d, 1                                     // stride = 1
    test word [r9 + a64t.A64Operand.flags], a64t.OPF_VLIST_STRIDE
    jz .dm_vl_go
    mov r11d, dword [r9 + a64t.A64Operand.aux]
.dm_vl_go:
    movzx r8d, byte [r9 + a64t.A64Operand.reg_id]
    movzx eax, byte [r9 + a64t.A64Operand.reg_class]
.dm_vl_lp:
    test r10d, r10d
    jz .dm_dst_nx
    cmp eax, a64t.RC_P
    je .dm_vl_p
    cmp eax, a64t.RC_PN
    je .dm_vl_p
    mov edi, r8d
    and edi, 31
    bts r13d, edi
    jmp .dm_vl_nx
.dm_vl_p:
    mov edi, r8d
    and edi, 15
    bts r14d, edi
.dm_vl_nx:
    add r8d, r11d
    dec r10d
    jmp .dm_vl_lp

.dm_dst_nx:
    inc edx
    jmp .dm_dst_lp

.dm_store_ret:
    mov dword [rbx + TracerA64Work.dirty_vec], r13d
    mov dword [rbx + TracerA64Work.dirty_p], r14d
    mov dword [rbx + TracerA64Work.dirty_ctrl], r15d
    xor eax, eax
    jmp .dm_ret

.dm_all_noflush:
    mov dword [rbx + TracerA64Work.dirty_vec], 0xFFFFFFFF
    mov dword [rbx + TracerA64Work.dirty_p], 0xFFFF
    mov dword [rbx + TracerA64Work.dirty_ctrl], TA64_DIRTY_ALL
    xor eax, eax
    jmp .dm_ret

.dm_all_flush:
    mov dword [rbx + TracerA64Work.dirty_vec], 0xFFFFFFFF
    mov dword [rbx + TracerA64Work.dirty_p], 0xFFFF
    mov dword [rbx + TracerA64Work.dirty_ctrl], TA64_DIRTY_ALL
    mov eax, 1
.dm_ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// _ta64_capture_fp_sve_deltas(rdi=TracerA64Work*, rsi=delta_pos, rdx=is_step0, rcx=delta_cnt_ptr) -> rax=new_delta_pos
_ta64_capture_fp_sve_deltas:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 80
    // [rsp+0]  is_step0
    // [rsp+8]  delta_cnt_ptr
    // [rsp+16] cur_fpcr (u32), [rsp+20] cur_fpsr (u32)
    // [rsp+24] cur_vl (u32),   [rsp+28] cur_evid (u32)
    // [rsp+32] KdbrA64ZEncDesc (16B)
    // [rsp+48] fpcr_req_idx (i32), [rsp+52] fpsr_req_idx (i32)
    // [rsp+56] vg_req_idx (i32),   [rsp+60] ffr_req_idx (i32)
    // [rsp+64] req_cnt (u32)
    mov rbx, rdi
    mov r12, rsi                // cur_delta_pos
    mov qword [rsp + 0], rdx
    mov qword [rsp + 8], rcx

    // Fast path: on step > 0, if previous instruction could not touch any FP/SIMD/SVE/ctrl reg, 0 packets!
    test rdx, rdx
    jnz .cap_slow
    mov eax, dword [rbx + TracerA64Work.dirty_vec]
    or eax, dword [rbx + TracerA64Work.dirty_p]
    or eax, dword [rbx + TracerA64Work.dirty_ctrl]
    jz .cap_done

.cap_slow:
    // Start with previous control values (overwritten if read below)
    mov eax, dword [rbx + TracerA64Work.prev_fpcr]
    mov dword [rsp + 16], eax
    mov eax, dword [rbx + TracerA64Work.prev_fpsr]
    mov dword [rsp + 20], eax
    mov eax, dword [rbx + TracerA64Work.prev_vl]
    mov dword [rsp + 24], eax
    mov eax, dword [rbx + TracerA64Work.prev_evid]
    mov dword [rsp + 28], eax
    cmp qword [rsp + 0], 0
    je .cap_init_reqs
    mov dword [rsp + 16], 0
    mov dword [rsp + 20], 0
    mov dword [rsp + 24], 0
    mov dword [rsp + 28], 0

.cap_init_reqs:
    mov dword [rsp + 48], -1
    mov dword [rsp + 52], -1
    mov dword [rsp + 56], -1
    mov dword [rsp + 60], -1
    xor r15d, r15d              // req_cnt = 0

    // Queue FPCR if dirty & exposed
    test dword [rbx + TracerA64Work.dirty_ctrl], TA64_DIRTY_FPCR
    jz .q_fpsr
    mov eax, dword [rbx + TracerA64Work.fpcr_regnum]
    cmp eax, TR_A64_REG_NONE
    je .q_fpsr
    mov qword [rbx + TracerA64Work.cur_fpcr], 0
    imul rdx, r15, t.RspRegReadReq.SIZE
    lea rcx, [rbx + TracerA64Work.bulk_reqs + rdx]
    mov dword [rcx + t.RspRegReadReq.regnum], eax
    mov dword [rcx + t.RspRegReadReq.out_cap], 4
    lea rax, [rbx + TracerA64Work.cur_fpcr]
    mov qword [rcx + t.RspRegReadReq.out_buf], rax
    mov eax, dword [rbx + TracerA64Work.fpcr_goff]
    mov dword [rcx + t.RspRegReadReq.g_offset], eax
    mov dword [rsp + 48], r15d
    inc r15d

.q_fpsr:
    test dword [rbx + TracerA64Work.dirty_ctrl], TA64_DIRTY_FPSR
    jz .q_vg
    mov eax, dword [rbx + TracerA64Work.fpsr_regnum]
    cmp eax, TR_A64_REG_NONE
    je .q_vg
    mov qword [rbx + TracerA64Work.cur_fpsr], 0
    imul rdx, r15, t.RspRegReadReq.SIZE
    lea rcx, [rbx + TracerA64Work.bulk_reqs + rdx]
    mov dword [rcx + t.RspRegReadReq.regnum], eax
    mov dword [rcx + t.RspRegReadReq.out_cap], 4
    lea rax, [rbx + TracerA64Work.cur_fpsr]
    mov qword [rcx + t.RspRegReadReq.out_buf], rax
    mov eax, dword [rbx + TracerA64Work.fpsr_goff]
    mov dword [rcx + t.RspRegReadReq.g_offset], eax
    mov dword [rsp + 52], r15d
    inc r15d

.q_vg:
    cmp dword [rbx + TracerA64Work.has_sve], 0
    je .q_vecs
    test dword [rbx + TracerA64Work.dirty_ctrl], TA64_DIRTY_VG
    jz .q_vecs
    mov eax, dword [rbx + TracerA64Work.vg_regnum]
    cmp eax, TR_A64_REG_NONE
    je .q_vecs
    mov qword [rbx + TracerA64Work.cur_vg], 0
    imul rdx, r15, t.RspRegReadReq.SIZE
    lea rcx, [rbx + TracerA64Work.bulk_reqs + rdx]
    mov dword [rcx + t.RspRegReadReq.regnum], eax
    mov dword [rcx + t.RspRegReadReq.out_cap], 8
    lea rax, [rbx + TracerA64Work.cur_vg]
    mov qword [rcx + t.RspRegReadReq.out_buf], rax
    mov eax, dword [rbx + TracerA64Work.vg_goff]
    mov dword [rcx + t.RspRegReadReq.g_offset], eax
    mov dword [rsp + 56], r15d
    inc r15d

.q_vecs:
    // Queue dirty Z0..Z31 (SVE) or V0..V31 (non-SVE)
    xor r13d, r13d
.q_v_lp:
    cmp r13d, 32
    jae .q_p_init
    mov dword [rbx + TracerA64Work.z_req_idx + r13*4], -1
    mov eax, dword [rbx + TracerA64Work.dirty_vec]
    bt eax, r13d
    jnc .q_v_nx
    mov eax, dword [rbx + TracerA64Work.v_regnum + r13*4]
    cmp eax, TR_A64_REG_NONE
    je .q_v_nx
    imul rdx, r15, t.RspRegReadReq.SIZE
    lea rcx, [rbx + TracerA64Work.bulk_reqs + rdx]
    mov dword [rcx + t.RspRegReadReq.regnum], eax
    mov eax, dword [rbx + TracerA64Work.v_goff + r13*4]
    mov dword [rcx + t.RspRegReadReq.g_offset], eax
    cmp dword [rbx + TracerA64Work.has_sve], 0
    je .q_v_16
    mov dword [rcx + t.RspRegReadReq.out_cap], 256
    mov rbp, r13
    shl rbp, 8
    lea rax, [rbx + TracerA64Work.cur_z + rbp]
    mov qword [rcx + t.RspRegReadReq.out_buf], rax
    jmp .q_v_add
.q_v_16:
    cmp dword [rbx + TracerA64Work.has_v], 0
    je .q_v_nx
    mov dword [rcx + t.RspRegReadReq.out_cap], 16
    mov rbp, r13
    shl rbp, 4
    lea rax, [rbx + TracerA64Work.cur_z + rbp]
    mov qword [rcx + t.RspRegReadReq.out_buf], rax
.q_v_add:
    mov dword [rbx + TracerA64Work.z_req_idx + r13*4], r15d
    inc r15d
.q_v_nx:
    inc r13d
    jmp .q_v_lp

.q_p_init:
    cmp dword [rbx + TracerA64Work.has_sve], 0
    je .q_exec
    xor r13d, r13d
.q_p_lp:
    cmp r13d, 16
    jae .q_ffr
    mov dword [rbx + TracerA64Work.p_req_idx + r13*4], -1
    mov eax, dword [rbx + TracerA64Work.dirty_p]
    bt eax, r13d
    jnc .q_p_nx
    mov eax, dword [rbx + TracerA64Work.p_regnum + r13*4]
    cmp eax, TR_A64_REG_NONE
    je .q_p_nx
    imul rdx, r15, t.RspRegReadReq.SIZE
    lea rcx, [rbx + TracerA64Work.bulk_reqs + rdx]
    mov dword [rcx + t.RspRegReadReq.regnum], eax
    mov dword [rcx + t.RspRegReadReq.out_cap], 32
    mov rbp, r13
    shl rbp, 5
    lea rax, [rbx + TracerA64Work.cur_p + rbp]
    mov qword [rcx + t.RspRegReadReq.out_buf], rax
    mov eax, dword [rbx + TracerA64Work.p_goff + r13*4]
    mov dword [rcx + t.RspRegReadReq.g_offset], eax
    mov dword [rbx + TracerA64Work.p_req_idx + r13*4], r15d
    inc r15d
.q_p_nx:
    inc r13d
    jmp .q_p_lp

.q_ffr:
    test dword [rbx + TracerA64Work.dirty_ctrl], TA64_DIRTY_FFR
    jz .q_exec
    mov eax, dword [rbx + TracerA64Work.ffr_regnum]
    cmp eax, TR_A64_REG_NONE
    je .q_exec
    imul rdx, r15, t.RspRegReadReq.SIZE
    lea rcx, [rbx + TracerA64Work.bulk_reqs + rdx]
    mov dword [rcx + t.RspRegReadReq.regnum], eax
    mov dword [rcx + t.RspRegReadReq.out_cap], 32
    lea rax, [rbx + TracerA64Work.cur_ffr]
    mov qword [rcx + t.RspRegReadReq.out_buf], rax
    mov eax, dword [rbx + TracerA64Work.ffr_goff]
    mov dword [rcx + t.RspRegReadReq.g_offset], eax
    mov dword [rsp + 60], r15d
    inc r15d

.q_exec:
    mov dword [rsp + 64], r15d
    test r15d, r15d
    jz .cap_process
    lea rdi, [rbx + TracerA64Work.rsp]
    lea rsi, [rbx + TracerA64Work.bulk_reqs]
    mov edx, r15d
    lea rcx, [rbx + TracerA64Work.regs_raw]
    mov r8d, dword [rbx + TracerA64Work.last_g_len]
    call rcli.rsp_read_regs_bulk

.cap_process:
    // 1. Update FPCR & FPSR from bulk results
    mov eax, dword [rsp + 48]
    cmp eax, 0
    jl .cap_upd_fpsr
    imul rdx, rax, t.RspRegReadReq.SIZE
    cmp dword [rbx + TracerA64Work.bulk_reqs + rdx + t.RspRegReadReq.out_len], 4
    jl .cap_upd_fpsr
    mov eax, dword [rbx + TracerA64Work.cur_fpcr]
    mov dword [rsp + 16], eax
    cmp qword [rsp + 0], 0
    je .cap_upd_fpsr
    // On step 0, require both FPCR & FPSR readable to set A64_FP_EVID_FP_FLAGS (matching old path)
    mov eax, dword [rsp + 52]
    cmp eax, 0
    jl .cap_upd_fpsr
    imul rdx, rax, t.RspRegReadReq.SIZE
    cmp dword [rbx + TracerA64Work.bulk_reqs + rdx + t.RspRegReadReq.out_len], 4
    jl .cap_upd_fpsr
    or dword [rsp + 28], rsc.A64_FP_EVID_FP_FLAGS

.cap_upd_fpsr:
    mov eax, dword [rsp + 52]
    cmp eax, 0
    jl .cap_upd_sve
    imul rdx, rax, t.RspRegReadReq.SIZE
    cmp dword [rbx + TracerA64Work.bulk_reqs + rdx + t.RspRegReadReq.out_len], 4
    jl .cap_upd_sve
    mov eax, dword [rbx + TracerA64Work.cur_fpsr]
    mov dword [rsp + 20], eax

.cap_upd_sve:
    cmp dword [rbx + TracerA64Work.has_sve], 0
    je .cap_chk_v
    mov eax, dword [rsp + 56]
    cmp eax, 0
    jl .cap_sve_evid
    mov r14d, 16
    imul rdx, rax, t.RspRegReadReq.SIZE
    cmp dword [rbx + TracerA64Work.bulk_reqs + rdx + t.RspRegReadReq.out_len], 4
    jl .cap_vl_set
    mov rax, qword [rbx + TracerA64Work.cur_vg]
    shl rax, 3
    cmp rax, 16
    jb .cap_vl_set
    cmp rax, 256
    ja .cap_vl_cap
    mov r14d, eax
    jmp .cap_vl_set
.cap_vl_cap:
    mov r14d, 256
.cap_vl_set:
    mov dword [rsp + 24], r14d
.cap_sve_evid:
    cmp dword [rsp + 24], 0
    jne .cap_sve_evid2
    mov dword [rsp + 24], 16
.cap_sve_evid2:
    or dword [rsp + 28], rsc.A64_FP_EVID_SIMD | rsc.A64_FP_EVID_SVE
    cmp dword [rbx + TracerA64Work.ffr_regnum], TR_A64_REG_NONE
    je .cap_ctrl_emit
    or dword [rsp + 28], rsc.A64_FP_EVID_FFR
    jmp .cap_ctrl_emit

.cap_chk_v:
    cmp dword [rbx + TracerA64Work.has_v], 0
    je .cap_ctrl_emit
    or dword [rsp + 28], rsc.A64_FP_EVID_SIMD

.cap_ctrl_emit:
    // Emit DELTA_A64_FP_CTRL on step 0 (if any evid) or on any ctrl change
    mov eax, dword [rsp + 28]
    test eax, eax
    jz .cap_done
    cmp qword [rsp + 0], 0
    jne .cap_do_ctrl
    mov ecx, dword [rsp + 16]
    cmp ecx, dword [rbx + TracerA64Work.prev_fpcr]
    jne .cap_do_ctrl
    mov ecx, dword [rsp + 20]
    cmp ecx, dword [rbx + TracerA64Work.prev_fpsr]
    jne .cap_do_ctrl
    mov ecx, dword [rsp + 24]
    cmp ecx, dword [rbx + TracerA64Work.prev_vl]
    jne .cap_do_ctrl
    cmp eax, dword [rbx + TracerA64Work.prev_evid]
    je .cap_regs
.cap_do_ctrl:
    mov ecx, dword [rsp + 20]   // fpsr
    shl rcx, 32
    mov eax, dword [rsp + 16]   // fpcr
    or rcx, rax
    mov r8d, dword [rsp + 28]   // evid
    shl r8, 32
    mov eax, dword [rsp + 24]   // vl
    or r8, rax
    lea rdi, [rbx + TracerA64Work.delta_buf]
    mov rsi, r12
    mov edx, TR_A64_DELTA_CAP
    call dcod.kdbr_enc_a64_fp_ctrl
    test rax, rax
    js .cap_done
    mov r12, rax
    mov rcx, qword [rsp + 8]
    inc dword [rcx]
    mov eax, dword [rsp + 16]
    mov dword [rbx + TracerA64Work.prev_fpcr], eax
    mov eax, dword [rsp + 20]
    mov dword [rbx + TracerA64Work.prev_fpsr], eax
    mov eax, dword [rsp + 24]
    mov dword [rbx + TracerA64Work.prev_vl], eax
    mov eax, dword [rsp + 28]
    mov dword [rbx + TracerA64Work.prev_evid], eax

.cap_regs:
    cmp dword [rbx + TracerA64Work.has_sve], 0
    je .cap_v_regs

    // ---- SVE Z0..Z31 ----
    mov r14d, dword [rsp + 24]  // vl_bytes (16..256)
    xor r13d, r13d              // i = 0..31
.cap_z_lp:
    cmp r13d, 32
    jae .cap_p_init
    mov eax, dword [rbx + TracerA64Work.z_req_idx + r13*4]
    cmp eax, 0
    jl .cap_z_nx
    imul rdx, rax, t.RspRegReadReq.SIZE
    mov eax, dword [rbx + TracerA64Work.bulk_reqs + rdx + t.RspRegReadReq.out_len]
    cmp eax, r14d
    jl .cap_z_nx

    // XOR cur_z[i*256..vl-1] with prev_z[i*256..], find changed 8B-aligned [first, last)
    mov rbp, r13
    shl rbp, 8                  // i * 256
    lea r8, [rbx + TracerA64Work.prev_z + rbp]
    lea r9, [rbx + TracerA64Work.cur_z + rbp]
    lea r10, [rbx + TracerA64Work.xor_buf]
    mov r15d, -1                // first_nz = -1
    xor ecx, ecx                // last_nz = 0
    xor edx, edx                // off = 0
.cap_z_xor:
    cmp edx, r14d
    jae .cap_z_chk
    mov rax, qword [r9 + rdx]
    xor rax, qword [r8 + rdx]
    mov qword [r10 + rdx], rax
    test rax, rax
    jz .cap_z_xnx
    cmp r15d, -1
    jne .cap_z_setl
    mov r15d, edx
.cap_z_setl:
    lea ecx, [edx + 8]
.cap_z_xnx:
    add edx, 8
    jmp .cap_z_xor

.cap_z_chk:
    cmp r15d, -1
    je .cap_z_nx
    // Update prev_z[i] and emit DELTA_A64_ZREG for slice [r15d, ecx)
    push rcx
    mov rdi, r8
    mov rsi, r9
    mov edx, r14d
    call mem.copy
    pop rcx

    sub ecx, r15d               // len
    lea rax, [rbx + TracerA64Work.xor_buf + r15]
    mov qword [rsp + 32 + dcod.KdbrA64ZEncDesc.xor_ptr], rax
    mov word  [rsp + 32 + dcod.KdbrA64ZEncDesc.reg_idx], r13w
    mov word  [rsp + 32 + dcod.KdbrA64ZEncDesc.vl_bytes], r14w
    mov word  [rsp + 32 + dcod.KdbrA64ZEncDesc.offset], r15w
    mov word  [rsp + 32 + dcod.KdbrA64ZEncDesc.len], cx
    lea rdi, [rbx + TracerA64Work.delta_buf]
    mov rsi, r12
    mov edx, TR_A64_DELTA_CAP
    lea rcx, [rsp + 32]
    call dcod.kdbr_enc_a64_zreg
    test rax, rax
    js .cap_done
    mov r12, rax
    mov rcx, qword [rsp + 8]
    inc dword [rcx]
.cap_z_nx:
    inc r13d
    jmp .cap_z_lp

.cap_p_init:
    // ---- SVE P0..P15 ----
    mov r14d, dword [rsp + 24]
    shr r14d, 3                 // pl_bytes = vl / 8 (2..32)
    xor r13d, r13d
.cap_p_lp:
    cmp r13d, 16
    jae .cap_ffr
    mov eax, dword [rbx + TracerA64Work.p_req_idx + r13*4]
    cmp eax, 0
    jl .cap_p_nx
    imul rdx, rax, t.RspRegReadReq.SIZE
    mov eax, dword [rbx + TracerA64Work.bulk_reqs + rdx + t.RspRegReadReq.out_len]
    cmp eax, r14d
    jl .cap_p_nx

    mov rbp, r13
    shl rbp, 5                  // p * 32
    lea r8, [rbx + TracerA64Work.prev_p + rbp]
    lea r9, [rbx + TracerA64Work.cur_p + rbp]
    lea r10, [rbx + TracerA64Work.xor_buf]
    xor ecx, ecx                // any_nz
    xor edx, edx
.cap_p_xor:
    cmp edx, r14d
    jae .cap_p_chk
    movzx eax, byte [r9 + rdx]
    xor al, byte [r8 + rdx]
    mov byte [r10 + rdx], al
    or ecx, eax
    inc edx
    jmp .cap_p_xor
.cap_p_chk:
    test ecx, ecx
    jz .cap_p_nx
    mov rdi, r8
    mov rsi, r9
    mov edx, r14d
    call mem.copy
    mov ecx, r14d
    shl ecx, 16
    or ecx, r13d
    lea rdi, [rbx + TracerA64Work.delta_buf]
    mov rsi, r12
    mov edx, TR_A64_DELTA_CAP
    lea r8, [rbx + TracerA64Work.xor_buf]
    call dcod.kdbr_enc_a64_preg
    test rax, rax
    js .cap_done
    mov r12, rax
    mov rcx, qword [rsp + 8]
    inc dword [rcx]
.cap_p_nx:
    inc r13d
    jmp .cap_p_lp

.cap_ffr:
    // ---- SVE FFR ----
    mov eax, dword [rsp + 60]
    cmp eax, 0
    jl .cap_done
    imul rdx, rax, t.RspRegReadReq.SIZE
    mov eax, dword [rbx + TracerA64Work.bulk_reqs + rdx + t.RspRegReadReq.out_len]
    cmp eax, r14d
    jl .cap_done
    lea r8, [rbx + TracerA64Work.prev_ffr]
    lea r9, [rbx + TracerA64Work.cur_ffr]
    lea r10, [rbx + TracerA64Work.xor_buf]
    xor ecx, ecx
    xor edx, edx
.cap_f_xor:
    cmp edx, r14d
    jae .cap_f_chk
    movzx eax, byte [r9 + rdx]
    xor al, byte [r8 + rdx]
    mov byte [r10 + rdx], al
    or ecx, eax
    inc edx
    jmp .cap_f_xor
.cap_f_chk:
    test ecx, ecx
    jz .cap_done
    mov rdi, r8
    mov rsi, r9
    mov edx, r14d
    call mem.copy
    lea rdi, [rbx + TracerA64Work.delta_buf]
    mov rsi, r12
    mov edx, TR_A64_DELTA_CAP
    mov ecx, r14d
    lea r8, [rbx + TracerA64Work.xor_buf]
    call dcod.kdbr_enc_a64_ffr
    test rax, rax
    js .cap_done
    mov r12, rax
    mov rcx, qword [rsp + 8]
    inc dword [rcx]
    jmp .cap_done

.cap_v_regs:
    // ---- Non-SVE V0..V31 ----
    cmp dword [rbx + TracerA64Work.has_v], 0
    je .cap_done
    xor r13d, r13d
.cap_v_lp:
    cmp r13d, 32
    jae .cap_done
    mov eax, dword [rbx + TracerA64Work.z_req_idx + r13*4]
    cmp eax, 0
    jl .cap_v_nx
    imul rdx, rax, t.RspRegReadReq.SIZE
    cmp dword [rbx + TracerA64Work.bulk_reqs + rdx + t.RspRegReadReq.out_len], 16
    jl .cap_v_nx

    mov rbp, r13
    shl rbp, 4                  // i * 16
    mov r8, qword [rbx + TracerA64Work.cur_z + rbp + 0]
    mov r9, qword [rbx + TracerA64Work.cur_z + rbp + 8]
    mov rax, r8
    xor rax, qword [rbx + TracerA64Work.prev_z + rbp + 0]
    mov rdx, r9
    xor rdx, qword [rbx + TracerA64Work.prev_z + rbp + 8]
    mov rcx, rax
    or rcx, rdx
    jz .cap_v_nx

    mov qword [rbx + TracerA64Work.prev_z + rbp + 0], r8
    mov qword [rbx + TracerA64Work.prev_z + rbp + 8], r9
    mov r8, rax                 // xor_lo
    mov r9, rdx                 // xor_hi
    lea rdi, [rbx + TracerA64Work.delta_buf]
    mov rsi, r12
    mov edx, TR_A64_DELTA_CAP
    mov ecx, r13d
    call dcod.kdbr_enc_a64_vreg
    test rax, rax
    js .cap_done
    mov r12, rax
    mov rcx, qword [rsp + 8]
    inc dword [rcx]
.cap_v_nx:
    inc r13d
    jmp .cap_v_lp

.cap_done:
    mov rax, r12
    add rsp, 80
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

// trace_record_a64(rdi=TracerA64Work*, rsi=port, rdx=out_ktr_path, rcx=max_steps) -> rax=steps_or_neg
trace_record_a64:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 120
    // [rsp+0]  out_ktr_path
    // [rsp+8]  max_steps
    // [rsp+16] steps_recorded
    // [rsp+24] batch_cnt
    // [rsp+32] delta_pos (starts at KdbrDeltaChunkHdr.SIZE = 32)
    // [rsp+40] batch_first_step
    // [rsp+48] pending_kind (u32), [rsp+52] step_exited (u32)
    // [rsp+56] pending_ea
    // [rsp+64] pending_len (u32), [rsp+68] pending_sysno (u32)
    // [rsp+72..103] KdbrMemEncDesc (32B)
    // [rsp+104] step_delta_cnt (u32), [rsp+108] step_hdr_ok (u32)
    // [rsp+112] step_hdr_pos (u64)

    mov rbx, rdi                // TracerA64Work*
    mov r12, rsi                // port
    mov qword [rsp + 0], rdx
    mov qword [rsp + 8], rcx
    mov qword [rsp + 16], 0
    mov qword [rsp + 24], 0
    mov qword [rsp + 32], rsc.KdbrDeltaChunkHdr.SIZE
    mov qword [rsp + 40], 0
    mov dword [rsp + 52], 0

    // Setup Linux TCP transport to 127.0.0.1:<port>
    lea rdi, [rbx + TracerA64Work.vt]
    call tr.init_vtable

    lea rdi, [rbx + TracerA64Work.lt]
    mov rsi, r12
    call tr.connect_tcp_loopback
    test rax, rax
    js .err_conn

    // Init RspCtx + buffers
    lea rdi, [rbx + TracerA64Work.rsp]
    lea rsi, [rbx + TracerA64Work.vt]
    lea rdx, [rbx + TracerA64Work.lt]
    call rcli.rsp_init

    lea rdi, [rbx + TracerA64Work.rsp]
    lea rsi, [rbx + TracerA64Work.rx_buf]
    mov edx, 8192
    lea rcx, [rbx + TracerA64Work.pkt_buf]
    mov r8d, 8192
    call rcli.rsp_set_rx_pkt

    lea rdi, [rbx + TracerA64Work.rsp]
    lea rsi, [rbx + TracerA64Work.tx_buf]
    mov edx, 8192
    call rcli.rsp_set_tx

    // Handshake with qemu-aarch64
    lea rdi, [rbx + TracerA64Work.rsp]
    lea rsi, [rbx + TracerA64Work.stop]
    call rcli.rsp_handshake
    test rax, rax
    js .err_proto

    // Fetch target.xml and resolve AArch64 FP/SIMD/SVE/FFR regnums
    mov rdi, rbx
    call _ta64_init_fp_sve

    // Create output KTR file (source_id = 2 for aarch64)
    lea rdi, [rbx + TracerA64Work.writer]
    mov rsi, qword [rsp + 0]
    mov edx, 2
    call kmini.ktr_mini_create
    test rax, rax
    js .err_io

    // ---- Single-Step Loop ----
.step_lp:
    mov rax, qword [rsp + 16]
    cmp rax, qword [rsp + 8]
    jae .flush_end

    // Read all AArch64 registers via RSP 'g' packet
    lea rdi, [rbx + TracerA64Work.rsp]
    lea rsi, [rbx + TracerA64Work.regs_raw]
    mov edx, 4096
    lea rcx, [rbx + TracerA64Work.regs_avail]
    call rcli.rsp_read_all_regs
    test rax, rax
    js .flush_end
    // Need at least 268 bytes (x0..x30 = 248B, sp = 8B, pc = 8B, cpsr = 4B)
    cmp rax, 268
    jb .flush_end
    mov dword [rbx + TracerA64Work.last_g_len], eax

    // Populate KtrRegSnapA64 at work->batch[batch_cnt]
    mov rax, qword [rsp + 24]
    imul rax, dt.KtrRegSnapA64.SIZE
    lea r14, [rbx + TracerA64Work.batch]
    add r14, rax

    mov dword [r14 + dt.KtrRegSnapA64.magic], dt.KTR_REG_A64_MAGIC
    mov dword [r14 + dt.KtrRegSnapA64.flags], 0
    mov rax, qword [rbx + TracerA64Work.regs_raw + 256]   // pc
    mov qword [r14 + dt.KtrRegSnapA64.pc], rax
    mov rax, qword [rbx + TracerA64Work.regs_raw + 248]   // sp
    mov qword [r14 + dt.KtrRegSnapA64.sp], rax
    mov eax, dword [rbx + TracerA64Work.regs_raw + 264]   // cpsr (u32 -> u64)
    mov qword [r14 + dt.KtrRegSnapA64.cpsr], rax

    lea rdi, [r14 + dt.KtrRegSnapA64.x]
    lea rsi, [rbx + TracerA64Work.regs_raw]
    mov edx, 248
    call mem.copy

    // Capture 4-byte A64 instruction at pc into code_batch[batch_cnt] and decode for pre-step memory tracking
    mov dword [rsp + 48], 0     // pending_kind = 0
    mov qword [rsp + 56], 0     // pending_ea
    mov dword [rsp + 64], 0     // pending_len
    mov dword [rsp + 68], 0     // pending_sysno

    mov rax, qword [rsp + 24]
    imul rax, dt.KtrStepCode.SIZE
    lea r15, [rbx + TracerA64Work.code_batch]
    add r15, rax
    mov rdi, r15
    mov esi, dt.KtrStepCode.SIZE
    call mem.zero

    mov rax, qword [rsp + 16]
    mov qword [r15 + dt.KtrStepCode.step_idx], rax
    mov rax, qword [r14 + dt.KtrRegSnapA64.pc]
    mov qword [r15 + dt.KtrStepCode.pc], rax

    // Check sound direct-mapped instruction fetch cache (invalidated on writes/SVC/SYSOP)
    mov rdx, rax
    shr rdx, 2
    and edx, TR_A64_ICACHE_SZ - 1
    shl rdx, 4
    lea rcx, [rbx + TracerA64Work.icache + rdx]
    cmp dword [rcx + Ta64ICacheEnt.valid], 0
    je .a64_ic_miss
    cmp qword [rcx + Ta64ICacheEnt.pc], rax
    jne .a64_ic_miss
    mov edx, dword [rcx + Ta64ICacheEnt.insn]
    mov dword [r15 + dt.KtrStepCode.bytes], edx
    jmp .a64_ic_hit

.a64_ic_miss:
    push rcx
    lea rdi, [rbx + TracerA64Work.rsp]
    mov rsi, rax
    mov edx, 4
    lea rcx, [r15 + dt.KtrStepCode.bytes]
    call rcli.rsp_read_mem
    pop rcx
    cmp rax, 4
    jne .a64_code_fail
    mov rax, qword [r14 + dt.KtrRegSnapA64.pc]
    mov qword [rcx + Ta64ICacheEnt.pc], rax
    mov edx, dword [r15 + dt.KtrStepCode.bytes]
    mov dword [rcx + Ta64ICacheEnt.insn], edx
    mov dword [rcx + Ta64ICacheEnt.valid], 1

.a64_ic_hit:
    mov byte [r15 + dt.KtrStepCode.insn_len], 4

    // Decode A64 instruction
    lea rdi, [rbx + TracerA64Work.dctx]
    lea rcx, [r15 + dt.KtrStepCode.bytes]
    mov qword [rdi + a64t.A64DecodeCtx.bytes], rcx
    mov qword [rdi + a64t.A64DecodeCtx.avail], 4
    mov rcx, qword [r14 + dt.KtrRegSnapA64.pc]
    mov qword [rdi + a64t.A64DecodeCtx.address], rcx
    mov qword [rdi + a64t.A64DecodeCtx.features], 0
    lea rsi, [rbx + TracerA64Work.insn]
    call a64d.a64_decode
    cmp byte [rbx + TracerA64Work.insn + a64t.A64Insn.status], a64t.A64_OK
    jne .a64_code_fail

    // Check SVC syscall
    cmp byte [rbx + TracerA64Work.insn + a64t.A64Insn.cf_class], a64t.CF_SVC
    jne .a64_chk_memw
    mov rax, qword [r14 + dt.KtrRegSnapA64.x + 8*8] // x8 = sysno
    cmp rax, 64                 // write
    je .a64_pre_done
    cmp rax, 93                 // exit
    je .a64_pre_done
    cmp rax, 94                 // exit_group
    je .a64_pre_done
    mov dword [rsp + 48], 2     // unk_syscall
    mov dword [rsp + 68], eax
    jmp .a64_pre_done

.a64_chk_memw:
    lea rdi, [rbx + TracerA64Work.insn]
    mov rsi, r14
    lea rdx, [rbx + TracerA64Work.sinfo]
    call slc.a64_analyze_insn
    mov eax, dword [rbx + TracerA64Work.sinfo + slc.SliceInsnInfo.mem_write_len]
    test eax, eax
    jz .a64_pre_done
    cmp eax, 16
    jbe .a64_mw_lenok
    mov eax, 16
.a64_mw_lenok:
    mov r13, qword [rbx + TracerA64Work.sinfo + slc.SliceInsnInfo.mem_write_ea]
    mov qword [rsp + 56], r13
    mov dword [rsp + 64], eax
    lea rdi, [rbx + TracerA64Work.rsp]
    mov rsi, r13
    mov edx, eax
    lea rcx, [rbx + TracerA64Work.old_mem]
    call rcli.rsp_read_mem
    mov ecx, dword [rsp + 64]
    cmp rax, rcx
    jne .a64_mw_unrd
    mov dword [rsp + 48], 1     // mem_write
    jmp .a64_pre_done
.a64_mw_unrd:
    mov dword [rsp + 48], 4     // unk_unreadable
    jmp .a64_pre_done
.a64_code_fail:
    mov dword [rsp + 48], 3     // unk_decode

.a64_pre_done:
    // Begin step delta record and capture pre-step A64 FP/SIMD/SVE deltas BEFORE rsp_step
    mov dword [rsp + 104], 0    // step_delta_cnt = 0
    mov dword [rsp + 108], 0    // step_hdr_ok = 0
    mov r13, qword [rsp + 32]   // delta_pos
    mov qword [rsp + 112], r13  // step_hdr_pos
    lea rdi, [rbx + TracerA64Work.delta_buf]
    mov rsi, r13
    mov edx, TR_A64_DELTA_CAP
    mov rcx, qword [r14 + dt.KtrRegSnapA64.pc]
    mov r8d, rsc.STEP_FL_RETIRED
    call dcod.kdbr_enc_step_begin
    test rax, rax
    js .a64_do_step
    mov dword [rsp + 108], 1
    mov r13, rax

    // Capture FP/SIMD/SVE/FFR XOR deltas (state at step t)
    mov rdi, rbx
    mov rsi, r13
    xor edx, edx
    cmp qword [rsp + 16], 0
    sete dl                     // is_step0 = (steps_recorded == 0)
    lea rcx, [rsp + 104]        // &step_delta_cnt
    call _ta64_capture_fp_sve_deltas
    mov r13, rax

.a64_do_step:
    // Execute single step now so we can read post-step memory for DELTA_MEM
    mov dword [rsp + 52], 0
    lea rdi, [rbx + TracerA64Work.rsp]
    lea rsi, [rbx + TracerA64Work.stop]
    call rcli.rsp_step
    test rax, rax
    js .a64_mark_exited
    mov eax, dword [rbx + TracerA64Work.stop + t.RspStopReply.kind]
    cmp eax, t.RSP_STOP_EXITED
    je .a64_mark_exited
    cmp eax, t.RSP_STOP_TERMINATED
    jne .a64_rec_delta
.a64_mark_exited:
    mov dword [rsp + 52], 1

.a64_rec_delta:
    cmp dword [rsp + 108], 0
    je .a64_skip_delta
    mov r15, qword [rsp + 112]  // hdr_pos

    mov eax, dword [rsp + 48]
    test eax, eax
    jz .a64_fin_step_hdr
    cmp eax, 1
    jne .a64_emit_unk
    cmp dword [rsp + 52], 0
    jne .a64_emit_unk

    // Read post-step memory at pending_ea
    lea rdi, [rbx + TracerA64Work.rsp]
    mov rsi, qword [rsp + 56]
    mov edx, dword [rsp + 64]
    lea rcx, [rbx + TracerA64Work.new_mem]
    call rcli.rsp_read_mem
    mov ecx, dword [rsp + 64]
    cmp rax, rcx
    jne .a64_emit_unk

    // Emit DELTA_MEM via shared encoder
    mov rax, qword [rsp + 56]
    mov qword [rsp + 72 + dcod.KdbrMemEncDesc.addr], rax
    lea rax, [rbx + TracerA64Work.old_mem]
    mov qword [rsp + 72 + dcod.KdbrMemEncDesc.old_ptr], rax
    lea rax, [rbx + TracerA64Work.new_mem]
    mov qword [rsp + 72 + dcod.KdbrMemEncDesc.new_ptr], rax
    mov eax, dword [rsp + 64]
    mov dword [rsp + 72 + dcod.KdbrMemEncDesc.len], eax
    mov dword [rsp + 72 + dcod.KdbrMemEncDesc.mem_flags], 0
    lea rdi, [rbx + TracerA64Work.delta_buf]
    mov rsi, r13
    mov edx, TR_A64_DELTA_CAP
    lea rcx, [rsp + 72]
    call dcod.kdbr_enc_mem
    test rax, rax
    js .a64_fin_step_hdr
    mov r13, rax
    inc dword [rsp + 104]
    jmp .a64_fin_step_hdr

.a64_emit_unk:
    mov r9d, dword [rsp + 68]
    shl r9, 32
    mov eax, dword [rsp + 48]
    or r9, rax
    lea rdi, [rbx + TracerA64Work.delta_buf]
    mov rsi, r13
    mov edx, TR_A64_DELTA_CAP
    mov rcx, qword [rsp + 56]
    mov r8d, dword [rsp + 64]
    call dcod.kdbr_enc_mem_unk
    test rax, rax
    js .a64_fin_step_hdr
    mov r13, rax
    inc dword [rsp + 104]
    lea rdi, [rbx + TracerA64Work.delta_buf]
    mov rsi, r15
    mov rdx, r13
    mov ecx, dword [rsp + 104]
    mov r8d, rsc.STEP_FL_UNKNOWN_MEM
    call dcod.kdbr_enc_step_end
    jmp .a64_delta_done

.a64_fin_step_hdr:
    lea rdi, [rbx + TracerA64Work.delta_buf]
    mov rsi, r15
    mov rdx, r13
    mov ecx, dword [rsp + 104]
    xor r8d, r8d
    call dcod.kdbr_enc_step_end

.a64_delta_done:
    mov qword [rsp + 32], r13
.a64_skip_delta:
    // Compute conservative FP/SIMD/SVE dirty mask for the NEXT step from the instruction just executed
    cmp dword [rsp + 52], 0
    jne .a64_post_next
    cmp dword [rsp + 48], 3     // decode failed?
    je .a64_dirty_all
    cmp dword [rbx + TracerA64Work.stop + t.RspStopReply.kind], t.RSP_STOP_SIGNAL
    jne .a64_dirty_all
    cmp dword [rbx + TracerA64Work.stop + t.RspStopReply.signal], 5 // SIGTRAP
    jne .a64_dirty_all
    mov rdi, rbx
    lea rsi, [rbx + TracerA64Work.insn]
    call _ta64_insn_dirty_mask
    test eax, eax
    jnz .a64_flush_ic
    // If the instruction wrote memory, invalidate overlapping icache slots
    mov eax, dword [rsp + 48]
    cmp eax, 1
    je .a64_inv_mw
    cmp eax, 4
    jne .a64_post_next
.a64_inv_mw:
    mov rdx, qword [rsp + 56]   // pending_ea
    mov ecx, dword [rsp + 64]   // pending_len (1..16)
    test ecx, ecx
    jz .a64_flush_ic
    lea r8, [rdx + rcx - 1]
    shr rdx, 2
    shr r8, 2
.a64_inv_lp:
    cmp rdx, r8
    ja .a64_post_next
    mov rax, rdx
    and eax, TR_A64_ICACHE_SZ - 1
    shl rax, 4
    mov dword [rbx + TracerA64Work.icache + rax + Ta64ICacheEnt.valid], 0
    inc rdx
    jmp .a64_inv_lp

.a64_dirty_all:
    mov dword [rbx + TracerA64Work.dirty_vec], 0xFFFFFFFF
    mov dword [rbx + TracerA64Work.dirty_p], 0xFFFF
    mov dword [rbx + TracerA64Work.dirty_ctrl], TA64_DIRTY_ALL
.a64_flush_ic:
    lea rdi, [rbx + TracerA64Work.icache]
    mov esi, TR_A64_ICACHE_SZ * Ta64ICacheEnt.SIZE
    call mem.zero

.a64_post_next:
    inc qword [rsp + 16]
    inc qword [rsp + 24]
    cmp dword [rsp + 52], 0
    jne .flush_end
    cmp qword [rsp + 24], TR_A64_BATCH
    jae .flush_batch
    cmp qword [rsp + 32], TR_A64_DELTA_CAP - 12288
    jb .step_lp

.flush_batch:
    // Flush REG_IMAGE + CODE + BLOB ("KDRD" v3) chunks for current batch_cnt
    mov r8, qword [rsp + 24]
    mov rcx, r8
    imul rcx, dt.KtrRegSnapA64.SIZE
    lea rdi, [rbx + TracerA64Work.writer]
    mov esi, kfmt.KTR_CHUNK_REG_IMAGE
    lea rdx, [rbx + TracerA64Work.batch]
    call kmini.ktr_mini_write_chunk
    test rax, rax
    js .err_io

    mov r8, qword [rsp + 24]
    mov rcx, r8
    imul rcx, dt.KtrStepCode.SIZE
    lea rdi, [rbx + TracerA64Work.writer]
    mov esi, kfmt.KTR_CHUNK_CODE
    lea rdx, [rbx + TracerA64Work.code_batch]
    call kmini.ktr_mini_write_chunk
    test rax, rax
    js .err_io

    lea rdi, [rbx + TracerA64Work.delta_buf]
    mov rsi, qword [rsp + 24]
    mov rdx, qword [rsp + 40]
    mov rcx, qword [rsp + 16]
    dec rcx
    mov r8, qword [rsp + 32]
    sub r8, rsc.KdbrDeltaChunkHdr.SIZE
    xor r9d, r9d
    call dcod.kdbr_enc_chunk_hdr_v3
    lea rdi, [rbx + TracerA64Work.writer]
    mov esi, kfmt.KTR_CHUNK_BLOB
    lea rdx, [rbx + TracerA64Work.delta_buf]
    mov rcx, qword [rsp + 32]
    mov r8, qword [rsp + 24]
    call kmini.ktr_mini_write_chunk
    test rax, rax
    js .err_io

    mov qword [rsp + 24], 0
    mov qword [rsp + 32], rsc.KdbrDeltaChunkHdr.SIZE
    mov rax, qword [rsp + 16]
    mov qword [rsp + 40], rax
    jmp .step_lp

.flush_end:
    mov r8, qword [rsp + 24]
    test r8, r8
    jz .done_ok
    mov rcx, r8
    imul rcx, dt.KtrRegSnapA64.SIZE
    lea rdi, [rbx + TracerA64Work.writer]
    mov esi, kfmt.KTR_CHUNK_REG_IMAGE
    lea rdx, [rbx + TracerA64Work.batch]
    call kmini.ktr_mini_write_chunk

    mov r8, qword [rsp + 24]
    mov rcx, r8
    imul rcx, dt.KtrStepCode.SIZE
    lea rdi, [rbx + TracerA64Work.writer]
    mov esi, kfmt.KTR_CHUNK_CODE
    lea rdx, [rbx + TracerA64Work.code_batch]
    call kmini.ktr_mini_write_chunk

    lea rdi, [rbx + TracerA64Work.delta_buf]
    mov rsi, qword [rsp + 24]
    mov rdx, qword [rsp + 40]
    mov rcx, qword [rsp + 16]
    dec rcx
    mov r8, qword [rsp + 32]
    sub r8, rsc.KdbrDeltaChunkHdr.SIZE
    xor r9d, r9d
    call dcod.kdbr_enc_chunk_hdr_v3
    lea rdi, [rbx + TracerA64Work.writer]
    mov esi, kfmt.KTR_CHUNK_BLOB
    lea rdx, [rbx + TracerA64Work.delta_buf]
    mov rcx, qword [rsp + 32]
    mov r8, qword [rsp + 24]
    call kmini.ktr_mini_write_chunk

.done_ok:
    lea rdi, [rbx + TracerA64Work.writer]
    call kmini.ktr_mini_close
    mov rax, qword [rsp + 16]
    jmp .ret

.err_conn:
    mov rax, -4
    jmp .ret
.err_proto:
    mov rax, -5
    jmp .ret
.err_io:
    mov rax, -6
.ret:
    add rsp, 120
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

end
end
