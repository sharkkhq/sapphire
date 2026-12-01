// tools/kdb/contract/offline.asm — Layer 2: Offline KTR v1 Trace Runtime Contract Validator
// Validates KTR v1 header + CRC32C chunks, replays KTR_CHUNK_REG_IMAGE snapshots against
// KDBG v1 + optional binary image for exact stack_max, GP/SIMD/flags preservation,
// output definedness, and CPU tier checks.
// Dependencies: contract/{types,engine}.asm, provenance/kdbg.asm, trace/{format,crc}.asm,
//               platform/linux/io.asm, std/mem.asm
// Regions: text, bss

import "types.asm" as ct
import "engine.asm" as eng
import "../provenance/kdbg.asm" as kdbg
import "../trace/format.asm" as kfmt
import "../trace/crc.asm" as kcrc
import "../replay/schema.asm" as rsc
import "../replay/delta_codec.asm" as dcod
import "../platform/linux/io.asm" as io
import "std/mem.asm" as mem

if_arch x86
    bits 64
end

OFF_KTR_MAX       = 4194304     // 4 MiB offline trace buffer
OFF_STATE_RESERVE = 16384       // Top 16 KiB of work_buf reserved for OffA64State
OFF_KTR_READ_CAP  = OFF_KTR_MAX - OFF_STATE_RESERVE
OFF_MAX_BLOBS     = 256

struct OffA64State
    a64_snap:     u8[ct.A64FpSveSnap.SIZE]  // +0..2063 (2064B)
    z_raw:        u8[32 * 256]              // +2064..10255 (8192B: raw Z0..Z31 for any VL)
    ffr:          u8[32]                    // +10256..10287 (32B)
    blob_cnt:     u32                       // +10288
    cur_blob_idx: u32                       // +10292
    cur_blob_ver: u32                       // +10296
    cur_step_rem: u32                       // +10300
    cur_ptr:      u64                       // +10304
    cur_end:      u64                       // +10312
    cur_step_idx: u64                       // +10320
    global_step:  u64                       // +10328
    blob_hdrs:    u8[OFF_MAX_BLOBS * 8]     // +10336..12383 (2048B: validated KtrChunkHeader*)
end
assert OffA64State.SIZE <= OFF_STATE_RESERVE

if_arch x86_64
    contract _off_fnv1a
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract _off_a64_apply_step
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 160
        stack_net 0
    end
    contract ct_offline_run
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 3104
        stack_net 0
    end
end

region text, align=16
if_arch x86_64

// _off_fnv1a(rdi=ptr, rsi=len) -> rax=64-bit FNV-1a hash
_off_fnv1a:
    mov rax, 0xcbf29ce484222325
    mov rdx, 0x100000001b3
    xor ecx, ecx
.fnv_lp:
    cmp rcx, rsi
    jae .fnv_done
    movzx r8d, byte [rdi + rcx]
    xor rax, r8
    imul rax, rdx
    inc rcx
    jmp .fnv_lp
.fnv_done:
    ret

// _off_a64_apply_step(rdi=OffA64State*, rsi=target_step)
// Advances the KDRD delta stream through target_step, updating state->a64_snap, z_raw, and ffr.
_off_a64_apply_step:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 88
    // [rsp+0..31]  KdbrDecStep (32B)
    // [rsp+32..63] KdbrDecDelta (32B)
    // [rsp+64]     target_step
    // [rsp+72]     delta_rem (u32)
    mov rbx, rdi
    mov qword [rsp + 64], rsi

.oas_step_lp:
    cmp dword [rbx + OffA64State.cur_step_rem], 0
    jne .oas_have_step

    // Load next blob chunk
    mov eax, dword [rbx + OffA64State.cur_blob_idx]
    cmp eax, dword [rbx + OffA64State.blob_cnt]
    jae .oas_done
    mov rcx, qword [rbx + OffA64State.blob_hdrs + rax*8] // KtrChunkHeader*
    inc eax
    mov dword [rbx + OffA64State.cur_blob_idx], eax

    lea rdx, [rcx + kfmt.KtrChunkHeader.SIZE]            // KdbrDeltaChunkHdr*
    mov r8, qword [rcx + kfmt.KtrChunkHeader.stored_bytes]
    lea r9, [rdx + r8]                                   // payload_end
    movzx eax, word [rdx + rsc.KdbrDeltaChunkHdr.version]
    mov dword [rbx + OffA64State.cur_blob_ver], eax
    mov eax, dword [rdx + rsc.KdbrDeltaChunkHdr.step_count]
    mov dword [rbx + OffA64State.cur_step_rem], eax
    mov rax, qword [rdx + rsc.KdbrDeltaChunkHdr.first_step]
    mov qword [rbx + OffA64State.cur_step_idx], rax
    add rdx, rsc.KdbrDeltaChunkHdr.SIZE
    mov qword [rbx + OffA64State.cur_ptr], rdx
    mov qword [rbx + OffA64State.cur_end], r9
    jmp .oas_step_lp

.oas_have_step:
    mov rax, qword [rbx + OffA64State.cur_step_idx]
    cmp rax, qword [rsp + 64]
    ja .oas_done

    // Decode step header
    mov rdi, qword [rbx + OffA64State.cur_ptr]
    mov rsi, qword [rbx + OffA64State.cur_end]
    mov edx, dword [rbx + OffA64State.cur_blob_ver]
    mov rcx, rax
    mov r8, rsp
    call dcod.kdbr_dec_step_hdr
    test rax, rax
    jz .oas_abort_blob

    mov r12, rax                                         // cur_delta_ptr
    mov eax, dword [rsp + dcod.KdbrDecStep.delta_count]
    mov dword [rsp + 72], eax

.oas_dl_lp:
    cmp dword [rsp + 72], 0
    je .oas_step_fin
    mov rdi, r12
    mov rsi, qword [rbx + OffA64State.cur_end]
    mov edx, dword [rbx + OffA64State.cur_blob_ver]
    lea rcx, [rsp + 32]
    call dcod.kdbr_dec_delta
    test rax, rax
    jz .oas_abort_blob
    mov r12, rax                                         // next_delta_ptr

    mov eax, dword [rsp + 32 + dcod.KdbrDecDelta.kind]
    mov r13, qword [rsp + 32 + dcod.KdbrDecDelta.payload_ptr]
    mov r14d, dword [rsp + 32 + dcod.KdbrDecDelta.payload_bytes]

    cmp eax, rsc.DELTA_A64_FP_CTRL
    je .oas_fp_ctrl
    cmp eax, rsc.DELTA_A64_VREG
    je .oas_vreg
    cmp eax, rsc.DELTA_A64_ZREG
    je .oas_zreg
    cmp eax, rsc.DELTA_A64_PREG
    je .oas_preg
    cmp eax, rsc.DELTA_A64_FFR
    je .oas_ffr
    jmp .oas_dl_nx

.oas_fp_ctrl:
    cmp r14d, rsc.KdbrDeltaA64FpCtrl.SIZE
    jb .oas_dl_nx
    mov eax, dword [r13 + rsc.KdbrDeltaA64FpCtrl.fpcr]
    mov dword [rbx + OffA64State.a64_snap + ct.A64FpSveSnap.fpcr], eax
    mov eax, dword [r13 + rsc.KdbrDeltaA64FpCtrl.fpsr]
    mov dword [rbx + OffA64State.a64_snap + ct.A64FpSveSnap.fpsr], eax
    mov eax, dword [r13 + rsc.KdbrDeltaA64FpCtrl.sve_vl]
    mov dword [rbx + OffA64State.a64_snap + ct.A64FpSveSnap.sve_vl], eax
    mov ecx, dword [r13 + rsc.KdbrDeltaA64FpCtrl.evid_flags]
    xor edx, edx
    test ecx, rsc.A64_FP_EVID_SIMD
    jz .oas_fc_sve
    or edx, ct.CT_EVID_A64_SIMD
.oas_fc_sve:
    test ecx, rsc.A64_FP_EVID_SVE
    jz .oas_fc_fp
    or edx, ct.CT_EVID_A64_SVE
.oas_fc_fp:
    test ecx, rsc.A64_FP_EVID_FP_FLAGS
    jz .oas_fc_st
    or edx, ct.CT_EVID_A64_FP_FLAGS
.oas_fc_st:
    mov dword [rbx + OffA64State.a64_snap + ct.A64FpSveSnap.evid], edx
    jmp .oas_dl_nx

.oas_vreg:
    cmp r14d, rsc.KdbrDeltaA64Vreg.SIZE
    jb .oas_dl_nx
    mov eax, dword [r13 + rsc.KdbrDeltaA64Vreg.reg_idx]
    cmp eax, 32
    jae .oas_dl_nx
    shl eax, 4
    mov rcx, qword [r13 + rsc.KdbrDeltaA64Vreg.xor_lo]
    xor qword [rbx + OffA64State.a64_snap + ct.A64FpSveSnap.vec + ct.CT_A64_V_OFF + rax + 0], rcx
    mov rcx, qword [r13 + rsc.KdbrDeltaA64Vreg.xor_hi]
    xor qword [rbx + OffA64State.a64_snap + ct.A64FpSveSnap.vec + ct.CT_A64_V_OFF + rax + 8], rcx
    jmp .oas_dl_nx

.oas_zreg:
    cmp r14d, rsc.KdbrDeltaA64ZregHdr.SIZE
    jb .oas_dl_nx
    movzx r15d, word [r13 + rsc.KdbrDeltaA64ZregHdr.reg_idx]
    cmp r15d, 32
    jae .oas_dl_nx
    movzx ecx, word [r13 + rsc.KdbrDeltaA64ZregHdr.offset]
    movzx edx, word [r13 + rsc.KdbrDeltaA64ZregHdr.len]
    lea eax, [edx + rsc.KdbrDeltaA64ZregHdr.SIZE]
    cmp eax, r14d
    ja .oas_dl_nx
    lea eax, [ecx + edx]
    cmp eax, 256
    ja .oas_dl_nx
    // XOR payload bytes into z_raw[r15*256 + offset ..]
    mov rbp, r15
    shl rbp, 8
    lea r8, [rbx + OffA64State.z_raw + rbp]
    add r8, rcx
    lea r9, [r13 + rsc.KdbrDeltaA64ZregHdr.SIZE]
    xor eax, eax
.oas_zx_lp:
    cmp eax, edx
    jae .oas_z_sync
    mov r10b, byte [r9 + rax]
    xor byte [r8 + rax], r10b
    inc eax
    jmp .oas_zx_lp
.oas_z_sync:
    // Sync low 16B -> a64_snap.vec + CT_A64_V_OFF + r15*16
    mov rax, r15
    shl rax, 4
    mov rcx, qword [rbx + OffA64State.z_raw + rbp + 0]
    mov qword [rbx + OffA64State.a64_snap + ct.A64FpSveSnap.vec + ct.CT_A64_V_OFF + rax + 0], rcx
    mov rcx, qword [rbx + OffA64State.z_raw + rbp + 8]
    mov qword [rbx + OffA64State.a64_snap + ct.A64FpSveSnap.vec + ct.CT_A64_V_OFF + rax + 8], rcx
    // If sve_vl > 16, update z_hi_lo64 and z_hi_hash (FNV-1a of [16..vl-1])
    mov esi, dword [rbx + OffA64State.a64_snap + ct.A64FpSveSnap.sve_vl]
    cmp esi, 16
    jbe .oas_dl_nx
    cmp esi, 256
    ja .oas_dl_nx
    mov rcx, qword [rbx + OffA64State.z_raw + rbp + 16]
    mov qword [rbx + OffA64State.a64_snap + ct.A64FpSveSnap.vec + ct.CT_A64_Z_HI64_OFF + r15*8], rcx
    lea rdi, [rbx + OffA64State.z_raw + rbp + 16]
    sub esi, 16
    call _off_fnv1a
    mov qword [rbx + OffA64State.a64_snap + ct.A64FpSveSnap.vec + ct.CT_A64_Z_HASH_OFF + r15*8], rax
    jmp .oas_dl_nx

.oas_preg:
    cmp r14d, rsc.KdbrDeltaA64PregHdr.SIZE
    jb .oas_dl_nx
    movzx r15d, word [r13 + rsc.KdbrDeltaA64PregHdr.reg_idx]
    cmp r15d, 16
    jae .oas_dl_nx
    movzx edx, word [r13 + rsc.KdbrDeltaA64PregHdr.pl_bytes]
    cmp edx, 32
    ja .oas_dl_nx
    lea eax, [edx + rsc.KdbrDeltaA64PregHdr.SIZE]
    cmp eax, r14d
    ja .oas_dl_nx
    mov rbp, r15
    shl rbp, 5
    lea r8, [rbx + OffA64State.a64_snap + ct.A64FpSveSnap.vec + ct.CT_A64_P_OFF + rbp]
    lea r9, [r13 + rsc.KdbrDeltaA64PregHdr.SIZE]
    xor eax, eax
.oas_px_lp:
    cmp eax, edx
    jae .oas_dl_nx
    mov r10b, byte [r9 + rax]
    xor byte [r8 + rax], r10b
    inc eax
    jmp .oas_px_lp

.oas_ffr:
    cmp r14d, rsc.KdbrDeltaA64FfrHdr.SIZE
    jb .oas_dl_nx
    movzx edx, word [r13 + rsc.KdbrDeltaA64FfrHdr.pl_bytes]
    cmp edx, 32
    ja .oas_dl_nx
    lea eax, [edx + rsc.KdbrDeltaA64FfrHdr.SIZE]
    cmp eax, r14d
    ja .oas_dl_nx
    lea r8, [rbx + OffA64State.ffr]
    lea r9, [r13 + rsc.KdbrDeltaA64FfrHdr.SIZE]
    xor eax, eax
.oas_fx_lp:
    cmp eax, edx
    jae .oas_dl_nx
    mov r10b, byte [r9 + rax]
    xor byte [r8 + rax], r10b
    inc eax
    jmp .oas_fx_lp

.oas_dl_nx:
    dec dword [rsp + 72]
    jmp .oas_dl_lp

.oas_step_fin:
    mov qword [rbx + OffA64State.cur_ptr], r12
    dec dword [rbx + OffA64State.cur_step_rem]
    mov rax, qword [rbx + OffA64State.cur_step_idx]
    inc qword [rbx + OffA64State.cur_step_idx]
    cmp rax, qword [rsp + 64]
    jb .oas_step_lp
    jmp .oas_done

.oas_abort_blob:
    mov dword [rbx + OffA64State.cur_step_rem], 0
    jmp .oas_step_lp

.oas_done:
    add rsp, 88
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

// ct_offline_run(rdi=ContractEngine*, rsi=KdbgView*, rdx=ktr_path, rcx=bin_buf_or_0, r8=bin_len, r9=ContractOpts*) -> rax=0_ok_or_-1
// opts.work_buf must point to a caller-owned OFF_KTR_MAX-byte buffer.
ct_offline_run:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 624
    // Stack layout:
    //   [rsp+0..127]   temp header copy for CRC check (128B)
    //   [rsp+128..207] EntryParams (80B)
    //   [rsp+208..279] ExitParams (72B)
    //   [rsp+280]      bin_buf
    //   [rsp+288]      bin_len
    //   [rsp+296]      opts*
    //   [rsp+304]      last_rip
    //   [rsp+312]      ktr_len (Pass 1) / valid_end (Pass 2)
    //   [rsp+320]      cur_off
    //   [rsp+328]      chunk_end
    //   [rsp+336]      ktr_buf
    //   [rsp+344]      a64_state* (OffA64State* in upper 16 KiB of work_buf)
    //   [rsp+352..607] gp_a64 (256B: x0..x30 + sp)

    mov rbx, rdi                // ContractEngine*
    mov r12, rsi                // KdbgView*
    mov qword [rsp + 280], rcx  // bin_buf
    mov qword [rsp + 288], r8   // bin_len
    mov qword [rsp + 296], r9   // opts*
    mov qword [rsp + 304], 0    // last_rip

    mov rax, qword [r9 + ct.ContractOpts.work_buf]
    test rax, rax
    jz .or_err
    mov qword [rsp + 336], rax  // ktr_buf
    lea rcx, [rax + OFF_KTR_READ_CAP]
    mov qword [rsp + 344], rcx  // a64_state*

    push rdx
    mov rdi, rcx
    mov esi, OffA64State.SIZE
    call mem.zero
    pop rdx

    mov dword [rbx + ct.ContractEngine.mode_exact], 1
    mov rax, qword [r9 + ct.ContractOpts.load_bias]
    mov qword [rbx + ct.ContractEngine.load_bias], rax

    // Read KTR file into ktr_buf (leaving upper 16 KiB for OffA64State)
    mov rdi, rdx                // ktr_path
    mov rsi, qword [rsp + 336]
    mov edx, OFF_KTR_READ_CAP
    call io.read_file
    test rdx, rdx
    jz .or_err
    cmp rax, kfmt.KtrFileHeader.SIZE
    jb .or_err
    mov qword [rsp + 312], rax  // ktr_len

    // Validate KtrFileHeader magic, version, header_bytes, CRC32C
    mov rsi, qword [rsp + 336]
    cmp dword [rsi + kfmt.KtrFileHeader.magic], kfmt.KTR_FILE_MAGIC
    jne .or_err
    cmp word  [rsi + kfmt.KtrFileHeader.version_major], kfmt.KTR_VERSION_MAJOR
    jne .or_err
    cmp dword [rsi + kfmt.KtrFileHeader.header_bytes], kfmt.KtrFileHeader.SIZE
    jne .or_err

    // Verify header CRC32C
    mov rdi, rsp
    mov edx, kfmt.KtrFileHeader.SIZE
    call mem.copy
    mov r14d, dword [rsp + kfmt.KtrFileHeader.header_crc32c]
    mov dword [rsp + kfmt.KtrFileHeader.header_crc32c], 0
    xor edi, edi
    mov rsi, rsp
    mov edx, kfmt.KtrFileHeader.SIZE
    call kcrc.crc32c
    cmp eax, r14d
    jne .or_err

    // ---- Pass 1: Validate all chunks (CRC32C + trailer) & index KDRD blob chunks ----
    mov qword [rsp + 320], kfmt.KtrFileHeader.SIZE
.or_p1_lp:
    mov rax, qword [rsp + 320]
    lea rcx, [rax + kfmt.KtrChunkHeader.SIZE + kfmt.KtrChunkTrailer.SIZE]
    cmp rcx, qword [rsp + 312]
    ja .or_p1_done

    mov r13, qword [rsp + 336]
    add r13, rax                // KtrChunkHeader*
    cmp dword [r13 + kfmt.KtrChunkHeader.magic], kfmt.KTR_CHUNK_MAGIC
    jne .or_p1_done
    cmp word  [r13 + kfmt.KtrChunkHeader.header_bytes], kfmt.KtrChunkHeader.SIZE
    jne .or_p1_done

    mov r14, qword [r13 + kfmt.KtrChunkHeader.stored_bytes]
    lea r15, [r14 + 7]
    and r15, -8                 // aligned_stored
    lea rcx, [r15 + kfmt.KtrChunkHeader.SIZE + kfmt.KtrChunkTrailer.SIZE]
    mov rdx, qword [rsp + 320]
    add rdx, rcx
    cmp rdx, qword [rsp + 312]
    ja .or_p1_done

    lea rdi, [r13 + kfmt.KtrChunkHeader.SIZE + r15]
    cmp dword [rdi + kfmt.KtrChunkTrailer.trailer_magic], kfmt.KTR_TRAILER_MAGIC
    jne .or_p1_done
    mov eax, dword [r13 + kfmt.KtrChunkHeader.payload_crc32c]
    cmp dword [rdi + kfmt.KtrChunkTrailer.payload_crc32c], eax
    jne .or_p1_done

    push rdx
    push r14
    xor edi, edi
    lea rsi, [r13 + kfmt.KtrChunkHeader.SIZE]
    mov rdx, r14
    call kcrc.crc32c
    pop r14
    pop rdx
    cmp eax, dword [r13 + kfmt.KtrChunkHeader.payload_crc32c]
    jne .or_p1_done

    mov qword [rsp + 320], rdx

    // Index validated KTR_CHUNK_BLOB ("KDRD") chunks for A64 FP/SIMD/SVE delta replay
    movzx eax, word [r13 + kfmt.KtrChunkHeader.kind]
    cmp eax, kfmt.KTR_CHUNK_BLOB
    jne .or_p1_lp
    cmp r14, rsc.KdbrDeltaChunkHdr.SIZE
    jb .or_p1_lp
    cmp dword [r13 + kfmt.KtrChunkHeader.SIZE + rsc.KdbrDeltaChunkHdr.magic], rsc.KDBR_DELTA_MAGIC
    jne .or_p1_lp
    mov rsi, qword [rsp + 344]  // a64_state*
    mov eax, dword [rsi + OffA64State.blob_cnt]
    cmp eax, OFF_MAX_BLOBS
    jae .or_p1_lp
    mov qword [rsi + OffA64State.blob_hdrs + rax*8], r13
    inc eax
    mov dword [rsi + OffA64State.blob_cnt], eax
    jmp .or_p1_lp

.or_p1_done:
    mov rax, qword [rsp + 320]
    mov qword [rsp + 312], rax  // valid_end (reuses ktr_len slot)
    mov qword [rsp + 320], kfmt.KtrFileHeader.SIZE

    // ---- Pass 2: Chunk Replay Loop (already CRC32C-validated up to valid_end) ----
.or_chunk_lp:
    mov rax, qword [rsp + 320]
    cmp rax, qword [rsp + 312]
    jae .or_eof

    mov r13, qword [rsp + 336]
    add r13, rax                // r13 = KtrChunkHeader*
    mov r14, qword [r13 + kfmt.KtrChunkHeader.stored_bytes]
    lea r15, [r14 + 7]
    and r15, -8
    lea rcx, [r15 + kfmt.KtrChunkHeader.SIZE + kfmt.KtrChunkTrailer.SIZE]
    add rcx, rax
    mov qword [rsp + 320], rcx

    // Only process KTR_CHUNK_REG_IMAGE
    movzx eax, word [r13 + kfmt.KtrChunkHeader.kind]
    cmp eax, kfmt.KTR_CHUNK_REG_IMAGE
    jne .or_chunk_lp

    // Iterate over KtrRegSnapX64 records in payload
    lea r15, [r13 + kfmt.KtrChunkHeader.SIZE]
    lea rax, [r15 + r14]
    mov qword [rsp + 328], rax  // payload_end
    mov r13, r15                // snap_ptr

.or_snap_lp:
    lea rax, [r13 + 4]
    cmp rax, qword [rsp + 328]
    ja .or_chunk_lp

    cmp dword [r13 + 0], ct.KTR_REG_A64_MAGIC
    je .or_snap_a64

    lea rax, [r13 + ct.KtrRegSnapX64.SIZE]
    cmp rax, qword [rsp + 328]
    ja .or_chunk_lp

    cmp dword [r13 + ct.KtrRegSnapX64.magic], ct.KTR_REG_X64_MAGIC
    jne .or_snap_nx

    mov r14, qword [r13 + ct.KtrRegSnapX64.rip]
    mov r15, qword [r13 + ct.KtrRegSnapX64.gp + 4*8] // rsp
    mov qword [rsp + 304], r14  // last_rip

    // 1. Check return address match first (even when stack_net != 0!)
.or_chk_ret:
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r15
    call eng.ct_find_matching_act
    test rax, rax
    js .or_chk_unwind

    push rax                    // act_slot
    lea rdi, [rsp + 208 + 8]    // ExitParams
    mov esi, eng.ExitParams.SIZE
    call mem.zero
    mov qword [rsp + 208 + 8 + eng.ExitParams.exit_pc], r14
    mov rax, qword [r13 + ct.KtrRegSnapX64.rflags]
    mov qword [rsp + 208 + 8 + eng.ExitParams.rflags], rax
    lea rax, [r13 + ct.KtrRegSnapX64.gp]
    mov qword [rsp + 208 + 8 + eng.ExitParams.gp_ptr], rax
    test dword [r13 + ct.KtrRegSnapX64.flags], 1
    jz .or_do_exit
    lea rax, [r13 + ct.KtrRegSnapX64.xmm]
    mov qword [rsp + 208 + 8 + eng.ExitParams.xmm_raw_ptr], rax
.or_do_exit:
    pop rsi                     // act_slot
    mov rdi, rbx
    lea rdx, [rsp + 208]
    call eng.ct_on_exit
    jmp .or_chk_ret

    // 2. Check stack unwind / longjmp
.or_chk_unwind:
    mov rdi, rbx
    mov rsi, r15
    mov rdx, r14
    call eng.ct_on_unwind

    // 3. Check contracted symbol entry
.or_chk_entry:
    mov rdi, r12                // KdbgView*
    xor esi, esi                // section_id = 0
    mov rdx, r14
    sub rdx, qword [rbx + ct.ContractEngine.load_bias]
    call kdbg.find_sym_by_addr
    test rax, rax
    jz .or_do_step
    mov rcx, r14
    sub rcx, qword [rbx + ct.ContractEngine.load_bias]
    cmp qword [rax + kdbg.SYM_ADDR], rcx
    jne .or_do_step

    mov rcx, rax                // sym*
    mov rdi, r12
    mov rsi, rcx
    push rcx
    call kdbg.contract_by_sym
    pop rcx
    test rax, rax
    jz .or_do_step

    push rax                    // [rsp] = contract_ptr
    mov rax, rcx
    sub rax, qword [r12 + kdbg.KdbgView.syms_ptr]
    xor edx, edx
    mov ecx, kdbg.KDBG_SYM_SZ
    div rcx
    mov r8, rax                 // sym_id

    mov rcx, qword [rsp + 296 + 8]
    mov edx, dword [rcx + ct.ContractOpts.filter_sym]
    cmp edx, kdbg.KDBG_NONE
    je .or_en_ok
    cmp r8d, edx
    je .or_en_ok
    pop rax
    jmp .or_do_step

.or_en_ok:
    mov rax, qword [rsp]        // contract_ptr
    sub rax, qword [r12 + kdbg.KdbgView.contracts_ptr]
    xor edx, edx
    mov ecx, kdbg.KDBG_CONTRACT_SZ
    div rcx
    mov r9, rax                 // contract_idx

    push r8
    push r9
    lea rdi, [rsp + 128 + 24]
    mov esi, eng.EntryParams.SIZE
    call mem.zero
    pop r9
    pop r8
    pop rax                     // contract_ptr

    mov dword [rsp + 128 + eng.EntryParams.sym_id], r8d
    mov dword [rsp + 128 + eng.EntryParams.contract_idx], r9d
    mov qword [rsp + 128 + eng.EntryParams.contract_ptr], rax
    mov qword [rsp + 128 + eng.EntryParams.entry_va], r14
    mov rax, qword [r13 + ct.KtrRegSnapX64.ret_addr]
    mov qword [rsp + 128 + eng.EntryParams.ret_addr], rax
    mov rax, qword [r13 + ct.KtrRegSnapX64.rflags]
    mov qword [rsp + 128 + eng.EntryParams.rflags], rax
    lea rax, [r13 + ct.KtrRegSnapX64.gp]
    mov qword [rsp + 128 + eng.EntryParams.gp_ptr], rax
    test dword [r13 + ct.KtrRegSnapX64.flags], 1
    jz .or_call_en
    lea rax, [r13 + ct.KtrRegSnapX64.xmm]
    mov qword [rsp + 128 + eng.EntryParams.xmm_raw_ptr], rax
.or_call_en:
    mov rdi, rbx
    lea rsi, [rsp + 128]
    call eng.ct_on_entry

    // 4. Step active activations (exact min_rsp + decode instruction)
.or_do_step:
    mov rax, qword [rsp + 280]  // bin_buf
    test rax, rax
    jz .or_no_bytes
    mov rdi, r12
    xor esi, esi                // section_id = 0
    mov rdx, r14
    sub rdx, qword [rbx + ct.ContractEngine.load_bias]
    call kdbg.addr_to_range
    test rax, rax
    jz .or_no_bytes
    mov rcx, r14
    sub rcx, qword [rbx + ct.ContractEngine.load_bias]
    sub rcx, qword [rax + kdbg.RNG_ADDR]
    add rcx, qword [rax + kdbg.RNG_FOFF]
    cmp rcx, qword [rsp + 288]  // bin_len
    jae .or_no_bytes
    mov r8, qword [rsp + 288]
    sub r8, rcx
    cmp r8, 15
    jbe .or_ptr_ok
    mov r8d, 15
.or_ptr_ok:
    add rcx, qword [rsp + 280]
    jmp .or_call_step
.or_no_bytes:
    xor ecx, ecx
    xor r8d, r8d

.or_call_step:
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r15
    call eng.ct_on_step

.or_snap_nx:
    add r13, ct.KtrRegSnapX64.SIZE
    jmp .or_snap_lp

.or_snap_a64:
    lea rax, [r13 + ct.KtrRegSnapA64.SIZE]
    cmp rax, qword [rsp + 328]
    ja .or_chunk_lp

    mov dword [rbx + ct.ContractEngine.arch], ct.CT_ARCH_AARCH64

    // Apply AArch64 FP/SIMD/SVE/FFR delta records for this step (if present)
    mov rdi, qword [rsp + 344]  // OffA64State*
    mov rsi, qword [rdi + OffA64State.global_step]
    call _off_a64_apply_step

    // Build gp_a64[0..30] = snap.x[0..30], gp_a64[31] = snap.sp at [rsp+352]
    lea rdi, [rsp + 352]
    lea rsi, [r13 + ct.KtrRegSnapA64.x]
    mov edx, 248
    call mem.copy
    mov r14, qword [r13 + ct.KtrRegSnapA64.pc]
    mov r15, qword [r13 + ct.KtrRegSnapA64.sp]
    mov qword [rsp + 352 + 31*8], r15
    mov qword [rsp + 304], r14  // last_rip

    // 1. Check return address match
.or_a64_chk_ret:
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r15
    call eng.ct_find_matching_act
    test rax, rax
    js .or_a64_chk_unwind

    push rax                    // act_slot
    lea rdi, [rsp + 208 + 8]    // ExitParams
    mov esi, eng.ExitParams.SIZE
    call mem.zero
    mov qword [rsp + 208 + 8 + eng.ExitParams.exit_pc], r14
    mov rax, qword [r13 + ct.KtrRegSnapA64.cpsr]
    mov qword [rsp + 208 + 8 + eng.ExitParams.rflags], rax
    lea rax, [rsp + 352 + 8]    // &gp_a64
    mov qword [rsp + 208 + 8 + eng.ExitParams.gp_ptr], rax
    mov rax, qword [rsp + 344 + 8] // OffA64State* (a64_snap is at +0)
    cmp dword [rax + ct.A64FpSveSnap.evid], 0
    je .or_a64_do_exit
    mov qword [rsp + 208 + 8 + eng.ExitParams.xmm_raw_ptr], rax
.or_a64_do_exit:
    pop rsi                     // act_slot
    mov rdi, rbx
    lea rdx, [rsp + 208]
    call eng.ct_on_exit
    jmp .or_a64_chk_ret

    // 2. Check stack unwind / longjmp
.or_a64_chk_unwind:
    mov rdi, rbx
    mov rsi, r15
    mov rdx, r14
    call eng.ct_on_unwind

    // 3. Check contracted symbol entry
    mov rdi, r12                // KdbgView*
    xor esi, esi                // section_id = 0
    mov rdx, r14
    sub rdx, qword [rbx + ct.ContractEngine.load_bias]
    call kdbg.find_sym_by_addr
    test rax, rax
    jz .or_a64_step
    mov rcx, r14
    sub rcx, qword [rbx + ct.ContractEngine.load_bias]
    cmp qword [rax + kdbg.SYM_ADDR], rcx
    jne .or_a64_step

    mov rcx, rax                // sym*
    mov rdi, r12
    mov rsi, rcx
    push rcx
    call kdbg.contract_by_sym
    pop rcx
    test rax, rax
    jz .or_a64_step

    push rax                    // [rsp] = contract_ptr
    mov rax, rcx
    sub rax, qword [r12 + kdbg.KdbgView.syms_ptr]
    xor edx, edx
    mov ecx, kdbg.KDBG_SYM_SZ
    div rcx
    mov r8, rax                 // sym_id

    mov rcx, qword [rsp + 296 + 8]
    mov edx, dword [rcx + ct.ContractOpts.filter_sym]
    cmp edx, kdbg.KDBG_NONE
    je .or_a64_en_ok
    cmp r8d, edx
    je .or_a64_en_ok
    pop rax
    jmp .or_a64_step

.or_a64_en_ok:
    mov rax, qword [rsp]        // contract_ptr
    sub rax, qword [r12 + kdbg.KdbgView.contracts_ptr]
    xor edx, edx
    mov ecx, kdbg.KDBG_CONTRACT_SZ
    div rcx
    mov r9, rax                 // contract_idx

    push r8
    push r9
    lea rdi, [rsp + 128 + 24]
    mov esi, eng.EntryParams.SIZE
    call mem.zero
    pop r9
    pop r8
    pop rax                     // contract_ptr

    mov dword [rsp + 128 + eng.EntryParams.sym_id], r8d
    mov dword [rsp + 128 + eng.EntryParams.contract_idx], r9d
    mov qword [rsp + 128 + eng.EntryParams.contract_ptr], rax
    mov qword [rsp + 128 + eng.EntryParams.entry_va], r14
    mov rax, qword [r13 + ct.KtrRegSnapA64.x + 30*8] // x30 (LR)
    mov qword [rsp + 128 + eng.EntryParams.ret_addr], rax
    mov rax, qword [r13 + ct.KtrRegSnapA64.cpsr]
    mov qword [rsp + 128 + eng.EntryParams.rflags], rax
    lea rax, [rsp + 352]        // &gp_a64
    mov qword [rsp + 128 + eng.EntryParams.gp_ptr], rax
    mov rax, qword [rsp + 344]  // OffA64State* (a64_snap is at +0)
    cmp dword [rax + ct.A64FpSveSnap.evid], 0
    je .or_a64_call_en
    mov qword [rsp + 128 + eng.EntryParams.xmm_raw_ptr], rax
.or_a64_call_en:
    mov rdi, rbx
    lea rsi, [rsp + 128]
    call eng.ct_on_entry

    // 4. Step active activations (exact min_rsp + A64 decode for tier & output dataflow)
.or_a64_step:
    mov rax, qword [rsp + 280]  // bin_buf
    test rax, rax
    jz .or_a64_nobytes
    mov rdi, r12
    xor esi, esi
    mov rdx, r14
    sub rdx, qword [rbx + ct.ContractEngine.load_bias]
    call kdbg.addr_to_range
    test rax, rax
    jz .or_a64_nobytes
    mov rcx, r14
    sub rcx, qword [rbx + ct.ContractEngine.load_bias]
    sub rcx, qword [rax + kdbg.RNG_ADDR]
    add rcx, qword [rax + kdbg.RNG_FOFF]
    lea rdx, [rcx + 4]
    cmp rdx, qword [rsp + 288]
    ja .or_a64_nobytes
    add rcx, qword [rsp + 280]
    mov r8d, 4
    jmp .or_a64_call_step
.or_a64_nobytes:
    xor ecx, ecx
    xor r8d, r8d
.or_a64_call_step:
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r15
    call eng.ct_on_step

    mov rax, qword [rsp + 344]
    inc qword [rax + OffA64State.global_step]
    add r13, ct.KtrRegSnapA64.SIZE
    jmp .or_snap_lp

.or_eof:
    mov rdi, rbx
    mov esi, 1
    mov rdx, qword [rsp + 304]
    call eng.ct_finalize
    xor eax, eax
    jmp .or_ret

.or_err:
    mov rax, -1
.or_ret:
    add rsp, 624
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

end
end
