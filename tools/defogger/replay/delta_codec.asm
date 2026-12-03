// tools/defogger/replay/delta_codec.asm — Single-source-of-truth KDRD delta encode/decode helpers
// Freestanding Layer 1 module (zero OS calls). Shared by audit.asm, reverse.asm,
// diff/tracer_x64.asm, diff/tracer_a64.asm, and diff/slice.asm.
// Writers emit compact v2 (KDBR_DELTA_VERSION = 2); readers decode both v2 and legacy v1.
// Dependencies: std/mem.asm, tools/defogger/replay/schema.asm
// Regions: text

import "std/mem.asm" as mem
import "tools/defogger/replay/schema.asm" as sch

if_arch x86
    bits 64
end

// Argument descriptor for kdbr_enc_mem (32 bytes)
struct KdbrMemEncDesc
    addr:      u64                  // +0
    old_ptr:   u64                  // +8
    new_ptr:   u64                  // +16
    len:       u32                  // +24
    mem_flags: u32                  // +28
end
assert KdbrMemEncDesc.SIZE == 32

// Argument descriptor for kdbr_enc_xstate (24 bytes)
struct KdbrXsEncDesc
    old_ptr:   u64                  // +0
    new_ptr:   u64                  // +8
    offset:    u32                  // +16
    len:       u32                  // +20
end
assert KdbrXsEncDesc.SIZE == 24

// Argument descriptor for kdbr_enc_a64_zreg (16 bytes)
struct KdbrA64ZEncDesc
    xor_ptr:   u64                  // +0  pointer to len XOR bytes
    reg_idx:   u16                  // +8  0..31
    vl_bytes:  u16                  // +10 16..256
    offset:    u16                  // +12 byte offset within Z reg
    len:       u16                  // +14 byte length of XOR slice
end
assert KdbrA64ZEncDesc.SIZE == 16

// Decoded step header (32 bytes, version-independent)
struct KdbrDecStep
    step_idx:      u64              // +0
    pc:            u64              // +8
    flags:         u32              // +16
    delta_count:   u32              // +20
    next_step_ptr: u64              // +24 (non-zero for v2; 0 for v1)
end
assert KdbrDecStep.SIZE == 32

// Decoded delta sub-record (32 bytes, version-independent)
struct KdbrDecDelta
    kind:          u32              // +0  DELTA_*
    reg_idx:       u32              // +4  valid when kind == DELTA_REG_GP
    xor_val:       u64              // +8  old ^ new when kind == DELTA_REG_GP
    payload_ptr:   u64              // +16 payload start for extended kinds (0 for v2 GP reg)
    payload_bytes: u32              // +24
    reserved:      u32              // +28
end
assert KdbrDecDelta.SIZE == 32

if_arch x86_64
    contract kdbr_enc_chunk_hdr
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   none
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract kdbr_enc_chunk_hdr_v3
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   none
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract kdbr_enc_step_begin
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract kdbr_enc_step_end
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   none
        clobbers  rax, r9, flags
        stack_max 0
        stack_net 0
    end
    contract kdbr_enc_reg_xor
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  r8, r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract kdbr_enc_mem
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract kdbr_enc_xstate
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract kdbr_enc_mem_unk
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract kdbr_enc_stop
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract kdbr_enc_a64_fp_ctrl
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  r9, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract kdbr_enc_a64_vreg
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract kdbr_enc_a64_zreg
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 40
        stack_net 0
    end
    contract kdbr_enc_a64_preg
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 40
        stack_net 0
    end
    contract kdbr_enc_a64_ffr
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 40
        stack_net 0
    end
    contract kdbr_dec_step_hdr
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract kdbr_dec_delta
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdi, r8..r11, flags
        stack_max 0
        stack_net 0
    end
end

region text, align=16
if_arch x86_64
    // kdbr_enc_chunk_hdr(buf=rdi, step_count=rsi, first_step=rdx, last_step=rcx, body_bytes=r8, flags=r9)
    kdbr_enc_chunk_hdr:
        mov dword [rdi + sch.KdbrDeltaChunkHdr.magic], sch.KDBR_DELTA_MAGIC
        mov word  [rdi + sch.KdbrDeltaChunkHdr.version], sch.KDBR_DELTA_VERSION
        mov word  [rdi + sch.KdbrDeltaChunkHdr.flags], r9w
        mov dword [rdi + sch.KdbrDeltaChunkHdr.step_count], esi
        mov dword [rdi + sch.KdbrDeltaChunkHdr.reserved], r8d
        mov qword [rdi + sch.KdbrDeltaChunkHdr.first_step], rdx
        mov qword [rdi + sch.KdbrDeltaChunkHdr.last_step], rcx
        ret

    // kdbr_enc_chunk_hdr_v3(buf=rdi, step_count=rsi, first_step=rdx, last_step=rcx, body_bytes=r8, flags=r9)
    kdbr_enc_chunk_hdr_v3:
        mov dword [rdi + sch.KdbrDeltaChunkHdr.magic], sch.KDBR_DELTA_MAGIC
        mov word  [rdi + sch.KdbrDeltaChunkHdr.version], sch.KDBR_DELTA_VERSION_V3
        mov word  [rdi + sch.KdbrDeltaChunkHdr.flags], r9w
        mov dword [rdi + sch.KdbrDeltaChunkHdr.step_count], esi
        mov dword [rdi + sch.KdbrDeltaChunkHdr.reserved], r8d
        mov qword [rdi + sch.KdbrDeltaChunkHdr.first_step], rdx
        mov qword [rdi + sch.KdbrDeltaChunkHdr.last_step], rcx
        ret

    // kdbr_enc_step_begin(buf=rdi, pos=rsi, cap=rdx, pc=rcx, flags=r8) -> rax=new_pos or -1
    kdbr_enc_step_begin:
        lea r9, [rsi + sch.KdbrStepHdrV2.SIZE]
        cmp r9, rdx
        ja .sb_fail
        lea r10, [rdi + rsi]
        mov qword [r10 + sch.KdbrStepHdrV2.pc], rcx
        mov word  [r10 + sch.KdbrStepHdrV2.flags], r8w
        mov word  [r10 + sch.KdbrStepHdrV2.delta_count], 0
        mov dword [r10 + sch.KdbrStepHdrV2.step_bytes], sch.KdbrStepHdrV2.SIZE
        mov rax, r9
        ret
    .sb_fail:
        mov rax, -1
        ret

    // kdbr_enc_step_end(buf=rdi, hdr_pos=rsi, end_pos=rdx, delta_count=rcx, extra_flags=r8)
    kdbr_enc_step_end:
        lea r9, [rdi + rsi]
        or  word  [r9 + sch.KdbrStepHdrV2.flags], r8w
        mov word  [r9 + sch.KdbrStepHdrV2.delta_count], cx
        mov rax, rdx
        sub rax, rsi
        mov dword [r9 + sch.KdbrStepHdrV2.step_bytes], eax
        ret

    // kdbr_enc_reg_xor(buf=rdi, pos=rsi, cap=rdx, reg_idx=rcx, xor_val=r8) -> rax=new_pos or -1
    kdbr_enc_reg_xor:
        lea r9, [rsi + 11]              // max 1B tag + 10B uleb128
        cmp r9, rdx
        ja .rx_fail
        lea r10, [rdi + rsi]
        mov byte [r10], cl
        inc r10
    .rx_uleb:
        mov r9b, r8b
        shr r8, 7
        test r8, r8
        jz .rx_last
        or r9b, 0x80
        mov byte [r10], r9b
        inc r10
        jmp .rx_uleb
    .rx_last:
        mov byte [r10], r9b
        inc r10
        mov rax, r10
        sub rax, rdi
        ret
    .rx_fail:
        mov rax, -1
        ret

    // kdbr_enc_mem(buf=rdi, pos=rsi, cap=rdx, desc=rcx:KdbrMemEncDesc*) -> rax=new_pos or -1
    kdbr_enc_mem:
        push rbx
        push r12
        push r13
        push r14
        mov rbx, rdi                    // buf
        mov r12, rsi                    // pos
        mov r13, rcx                    // desc*
        mov r14d, dword [r13 + KdbrMemEncDesc.len]
        mov r9d, dword [r13 + KdbrMemEncDesc.mem_flags]
        mov eax, sch.KdbrDeltaMemHdr.SIZE
        test r9d, sch.DMEM_ZERO_PAGE
        jnz .em_sz_ok
        lea rax, [r14 + r14 + sch.KdbrDeltaMemHdr.SIZE]
    .em_sz_ok:
        lea r10, [r12 + 5 + rax]
        cmp r10, rdx
        ja .em_fail
        lea r11, [rbx + r12]
        mov byte  [r11 + 0], 0x80 | sch.DELTA_MEM
        mov dword [r11 + 1], eax
        mov r8, qword [r13 + KdbrMemEncDesc.addr]
        mov qword [r11 + 5 + sch.KdbrDeltaMemHdr.addr], r8
        mov dword [r11 + 5 + sch.KdbrDeltaMemHdr.len], r14d
        mov dword [r11 + 5 + sch.KdbrDeltaMemHdr.mem_flags], r9d
        test r9d, sch.DMEM_ZERO_PAGE
        jnz .em_done
        push r10
        lea rdi, [r11 + 5 + sch.KdbrDeltaMemHdr.SIZE]
        mov rsi, qword [r13 + KdbrMemEncDesc.old_ptr]
        mov edx, r14d
        call mem.copy
        lea rdi, [rbx + r12 + 5 + sch.KdbrDeltaMemHdr.SIZE]
        add rdi, r14
        mov rsi, qword [r13 + KdbrMemEncDesc.new_ptr]
        mov edx, r14d
        call mem.copy
        pop r10
    .em_done:
        mov rax, r10
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
    .em_fail:
        mov rax, -1
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // kdbr_enc_xstate(buf=rdi, pos=rsi, cap=rdx, desc=rcx:KdbrXsEncDesc*) -> rax=new_pos or -1
    kdbr_enc_xstate:
        push rbx
        push r12
        push r13
        push r14
        mov rbx, rdi                    // buf
        mov r12, rsi                    // pos
        mov r13, rcx                    // desc*
        mov r14d, dword [r13 + KdbrXsEncDesc.len]
        lea rax, [r14 + r14 + sch.KdbrDeltaXstateHdr.SIZE]
        lea r10, [r12 + 5 + rax]
        cmp r10, rdx
        ja .ex_fail
        lea r11, [rbx + r12]
        mov byte  [r11 + 0], 0x80 | sch.DELTA_XSTATE
        mov dword [r11 + 1], eax
        mov r8d, dword [r13 + KdbrXsEncDesc.offset]
        mov dword [r11 + 5 + sch.KdbrDeltaXstateHdr.offset], r8d
        mov dword [r11 + 5 + sch.KdbrDeltaXstateHdr.len], r14d
        push r10
        lea rdi, [r11 + 5 + sch.KdbrDeltaXstateHdr.SIZE]
        mov rsi, qword [r13 + KdbrXsEncDesc.old_ptr]
        mov edx, r14d
        call mem.copy
        lea rdi, [rbx + r12 + 5 + sch.KdbrDeltaXstateHdr.SIZE]
        add rdi, r14
        mov rsi, qword [r13 + KdbrXsEncDesc.new_ptr]
        mov edx, r14d
        call mem.copy
        pop r10
        mov rax, r10
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
    .ex_fail:
        mov rax, -1
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // kdbr_enc_mem_unk(buf=rdi, pos=rsi, cap=rdx, addr=rcx, len=r8, reason_and_sys=r9) -> rax=new_pos or -1
    // reason = r9d (low 32), syscall_nr = r9 >> 32 (high 32)
    kdbr_enc_mem_unk:
        lea r10, [rsi + 5 + sch.KdbrDeltaMemUnknown.SIZE]
        cmp r10, rdx
        ja .eu_fail
        lea r11, [rdi + rsi]
        mov byte  [r11 + 0], 0x80 | sch.DELTA_MEM_UNKNOWN
        mov dword [r11 + 1], sch.KdbrDeltaMemUnknown.SIZE
        mov qword [r11 + 5 + sch.KdbrDeltaMemUnknown.addr], rcx
        mov qword [r11 + 5 + sch.KdbrDeltaMemUnknown.len], r8
        mov dword [r11 + 5 + sch.KdbrDeltaMemUnknown.reason], r9d
        mov rax, r9
        shr rax, 32
        mov dword [r11 + 5 + sch.KdbrDeltaMemUnknown.syscall_nr], eax
        mov rax, r10
        ret
    .eu_fail:
        mov rax, -1
        ret

    // kdbr_enc_stop(buf=rdi, pos=rsi, cap=rdx, kind_and_code=rcx, val0=r8, val1=r9) -> rax=new_pos or -1
    // stop_kind = ecx (low 32), code = rcx >> 32 (high 32)
    kdbr_enc_stop:
        lea r10, [rsi + 5 + sch.KdbrDeltaStop.SIZE]
        cmp r10, rdx
        ja .es_fail
        lea r11, [rdi + rsi]
        mov byte  [r11 + 0], 0x80 | sch.DELTA_STOP_EVENT
        mov dword [r11 + 1], sch.KdbrDeltaStop.SIZE
        mov dword [r11 + 5 + sch.KdbrDeltaStop.stop_kind], ecx
        mov rax, rcx
        shr rax, 32
        mov dword [r11 + 5 + sch.KdbrDeltaStop.code], eax
        mov qword [r11 + 5 + sch.KdbrDeltaStop.val0], r8
        mov qword [r11 + 5 + sch.KdbrDeltaStop.val1], r9
        mov rax, r10
        ret
    .es_fail:
        mov rax, -1
        ret

    // kdbr_enc_a64_fp_ctrl(buf=rdi, pos=rsi, cap=rdx, fpcr_fpsr=rcx, vl_evid=r8) -> rax=new_pos or -1
    // fpcr = ecx (low 32), fpsr = rcx >> 32 (high 32), sve_vl = r8d (low 32), evid_flags = r8 >> 32
    kdbr_enc_a64_fp_ctrl:
        lea r10, [rsi + 5 + sch.KdbrDeltaA64FpCtrl.SIZE]
        cmp r10, rdx
        ja .efc_fail
        lea r11, [rdi + rsi]
        mov byte  [r11 + 0], 0x80 | sch.DELTA_A64_FP_CTRL
        mov dword [r11 + 1], sch.KdbrDeltaA64FpCtrl.SIZE
        mov dword [r11 + 5 + sch.KdbrDeltaA64FpCtrl.fpcr], ecx
        mov r9, rcx
        shr r9, 32
        mov dword [r11 + 5 + sch.KdbrDeltaA64FpCtrl.fpsr], r9d
        mov dword [r11 + 5 + sch.KdbrDeltaA64FpCtrl.sve_vl], r8d
        mov r9, r8
        shr r9, 32
        mov dword [r11 + 5 + sch.KdbrDeltaA64FpCtrl.evid_flags], r9d
        mov rax, r10
        ret
    .efc_fail:
        mov rax, -1
        ret

    // kdbr_enc_a64_vreg(buf=rdi, pos=rsi, cap=rdx, reg_idx=rcx, xor_lo=r8, xor_hi=r9) -> rax=new_pos or -1
    kdbr_enc_a64_vreg:
        lea r10, [rsi + 5 + sch.KdbrDeltaA64Vreg.SIZE]
        cmp r10, rdx
        ja .ev_fail
        lea r11, [rdi + rsi]
        mov byte  [r11 + 0], 0x80 | sch.DELTA_A64_VREG
        mov dword [r11 + 1], sch.KdbrDeltaA64Vreg.SIZE
        mov dword [r11 + 5 + sch.KdbrDeltaA64Vreg.reg_idx], ecx
        mov dword [r11 + 5 + sch.KdbrDeltaA64Vreg.flags], 0
        mov qword [r11 + 5 + sch.KdbrDeltaA64Vreg.xor_lo], r8
        mov qword [r11 + 5 + sch.KdbrDeltaA64Vreg.xor_hi], r9
        mov rax, r10
        ret
    .ev_fail:
        mov rax, -1
        ret

    // kdbr_enc_a64_zreg(buf=rdi, pos=rsi, cap=rdx, desc=rcx:KdbrA64ZEncDesc*) -> rax=new_pos or -1
    kdbr_enc_a64_zreg:
        push rbx
        push r12
        push r13
        mov rbx, rdi
        mov r12, rsi
        mov r13, rcx
        movzx r8d, word [r13 + KdbrA64ZEncDesc.len]
        lea eax, [r8d + sch.KdbrDeltaA64ZregHdr.SIZE]
        lea r10, [r12 + 5 + rax]
        cmp r10, rdx
        ja .ez_fail
        lea r11, [rbx + r12]
        mov byte  [r11 + 0], 0x80 | sch.DELTA_A64_ZREG
        mov dword [r11 + 1], eax
        movzx eax, word [r13 + KdbrA64ZEncDesc.reg_idx]
        mov word  [r11 + 5 + sch.KdbrDeltaA64ZregHdr.reg_idx], ax
        movzx eax, word [r13 + KdbrA64ZEncDesc.vl_bytes]
        mov word  [r11 + 5 + sch.KdbrDeltaA64ZregHdr.vl_bytes], ax
        movzx eax, word [r13 + KdbrA64ZEncDesc.offset]
        mov word  [r11 + 5 + sch.KdbrDeltaA64ZregHdr.offset], ax
        mov word  [r11 + 5 + sch.KdbrDeltaA64ZregHdr.len], r8w
        push r10
        lea rdi, [r11 + 5 + sch.KdbrDeltaA64ZregHdr.SIZE]
        mov rsi, qword [r13 + KdbrA64ZEncDesc.xor_ptr]
        mov edx, r8d
        call mem.copy
        pop rax
        pop r13
        pop r12
        pop rbx
        ret
    .ez_fail:
        mov rax, -1
        pop r13
        pop r12
        pop rbx
        ret

    // kdbr_enc_a64_preg(buf=rdi, pos=rsi, cap=rdx, reg_and_pl=rcx, xor_ptr=r8) -> rax=new_pos or -1
    // reg_idx = cx (low 16), pl_bytes = (ecx >> 16) (high 16)
    kdbr_enc_a64_preg:
        push rbx
        push r12
        push r13
        mov rbx, rdi
        mov r12, rsi
        mov r13, rcx
        mov r9d, ecx
        shr r9d, 16
        and r9d, 0xffff                 // pl_bytes
        lea eax, [r9d + sch.KdbrDeltaA64PregHdr.SIZE]
        lea r10, [r12 + 5 + rax]
        cmp r10, rdx
        ja .ep_fail
        lea r11, [rbx + r12]
        mov byte  [r11 + 0], 0x80 | sch.DELTA_A64_PREG
        mov dword [r11 + 1], eax
        mov word  [r11 + 5 + sch.KdbrDeltaA64PregHdr.reg_idx], r13w
        mov word  [r11 + 5 + sch.KdbrDeltaA64PregHdr.pl_bytes], r9w
        mov dword [r11 + 5 + sch.KdbrDeltaA64PregHdr.flags], 0
        push r10
        lea rdi, [r11 + 5 + sch.KdbrDeltaA64PregHdr.SIZE]
        mov rsi, r8
        mov edx, r9d
        call mem.copy
        pop rax
        pop r13
        pop r12
        pop rbx
        ret
    .ep_fail:
        mov rax, -1
        pop r13
        pop r12
        pop rbx
        ret

    // kdbr_enc_a64_ffr(buf=rdi, pos=rsi, cap=rdx, pl_bytes=rcx, xor_ptr=r8) -> rax=new_pos or -1
    kdbr_enc_a64_ffr:
        push rbx
        push r12
        push r13
        mov rbx, rdi
        mov r12, rsi
        mov r13d, ecx                   // pl_bytes
        and r13d, 0xffff
        lea eax, [r13d + sch.KdbrDeltaA64FfrHdr.SIZE]
        lea r10, [r12 + 5 + rax]
        cmp r10, rdx
        ja .ef_fail
        lea r11, [rbx + r12]
        mov byte  [r11 + 0], 0x80 | sch.DELTA_A64_FFR
        mov dword [r11 + 1], eax
        mov word  [r11 + 5 + sch.KdbrDeltaA64FfrHdr.pl_bytes], r13w
        mov word  [r11 + 5 + sch.KdbrDeltaA64FfrHdr.flags], 0
        mov dword [r11 + 5 + sch.KdbrDeltaA64FfrHdr.reserved], 0
        push r10
        lea rdi, [r11 + 5 + sch.KdbrDeltaA64FfrHdr.SIZE]
        mov rsi, r8
        mov edx, r13d
        call mem.copy
        pop rax
        pop r13
        pop r12
        pop rbx
        ret
    .ef_fail:
        mov rax, -1
        pop r13
        pop r12
        pop rbx
        ret

    // kdbr_dec_step_hdr(ptr=rdi, end=rsi, version=rdx, step_idx_in=rcx, out_step=r8:KdbrDecStep*) -> rax=body_ptr or 0
    // Version-tagged decoder supporting v3, v2 (16B KdbrStepHdrV2), and legacy v1 (32B KdbrStepHdrV1).
    kdbr_dec_step_hdr:
        cmp edx, sch.KDBR_DELTA_VERSION_V3
        je .ds_v2
        cmp edx, sch.KDBR_DELTA_VERSION
        je .ds_v2
        cmp edx, sch.KDBR_DELTA_VERSION_V1
        je .ds_v1
        xor eax, eax
        ret
    .ds_v2:
        lea r9, [rdi + sch.KdbrStepHdrV2.SIZE]
        cmp r9, rsi
        ja .ds_fail
        mov r10d, dword [rdi + sch.KdbrStepHdrV2.step_bytes]
        cmp r10d, sch.KdbrStepHdrV2.SIZE
        jb .ds_fail
        lea rax, [rdi + r10]
        cmp rax, rsi
        ja .ds_fail
        mov qword [r8 + KdbrDecStep.step_idx], rcx
        mov r10, qword [rdi + sch.KdbrStepHdrV2.pc]
        mov qword [r8 + KdbrDecStep.pc], r10
        movzx r10d, word [rdi + sch.KdbrStepHdrV2.flags]
        mov dword [r8 + KdbrDecStep.flags], r10d
        movzx r10d, word [rdi + sch.KdbrStepHdrV2.delta_count]
        mov dword [r8 + KdbrDecStep.delta_count], r10d
        mov qword [r8 + KdbrDecStep.next_step_ptr], rax
        mov rax, r9
        ret
    .ds_v1:
        lea r9, [rdi + sch.KdbrStepHdrV1.SIZE]
        cmp r9, rsi
        ja .ds_fail
        mov r10, qword [rdi + sch.KdbrStepHdrV1.step_idx]
        mov qword [r8 + KdbrDecStep.step_idx], r10
        mov r10, qword [rdi + sch.KdbrStepHdrV1.pc]
        mov qword [r8 + KdbrDecStep.pc], r10
        mov r10d, dword [rdi + sch.KdbrStepHdrV1.flags]
        mov dword [r8 + KdbrDecStep.flags], r10d
        movzx r10d, word [rdi + sch.KdbrStepHdrV1.delta_count]
        mov dword [r8 + KdbrDecStep.delta_count], r10d
        mov qword [r8 + KdbrDecStep.next_step_ptr], 0
        mov rax, r9
        ret
    .ds_fail:
        xor eax, eax
        ret

    // kdbr_dec_delta(ptr=rdi, end=rsi, version=rdx, out_delta=rcx:KdbrDecDelta*) -> rax=next_ptr or 0
    // Version-tagged delta sub-record decoder supporting v3, v2, and legacy v1.
    kdbr_dec_delta:
        cmp edx, sch.KDBR_DELTA_VERSION_V3
        je .dd_v2
        cmp edx, sch.KDBR_DELTA_VERSION
        je .dd_v2
        cmp edx, sch.KDBR_DELTA_VERSION_V1
        je .dd_v1
        xor eax, eax
        ret

    .dd_v2:
        cmp rdi, rsi
        jae .dd_fail
        movzx eax, byte [rdi]
        inc rdi
        cmp eax, 27
        jb .dd_v2_gp
        test eax, 0x80
        jz .dd_fail
        and eax, 0x7f
        lea r8, [rdi + 4]
        cmp r8, rsi
        ja .dd_fail
        mov r9d, dword [rdi]            // payload_bytes
        lea r10, [r8 + r9]
        cmp r10, rsi
        ja .dd_fail
        mov dword [rcx + KdbrDecDelta.kind], eax
        mov dword [rcx + KdbrDecDelta.reg_idx], 0
        mov qword [rcx + KdbrDecDelta.xor_val], 0
        mov qword [rcx + KdbrDecDelta.payload_ptr], r8
        mov dword [rcx + KdbrDecDelta.payload_bytes], r9d
        mov rax, r10
        ret

    .dd_v2_gp:
        mov dword [rcx + KdbrDecDelta.kind], sch.DELTA_REG_GP
        mov dword [rcx + KdbrDecDelta.reg_idx], eax
        mov qword [rcx + KdbrDecDelta.payload_ptr], 0
        mov dword [rcx + KdbrDecDelta.payload_bytes], 0
        xor r8d, r8d                    // xor_val = 0
        xor r9d, r9d                    // shift = 0
    .dd_uleb:
        cmp rdi, rsi
        jae .dd_fail
        movzx r10d, byte [rdi]
        inc rdi
        mov r11, r10
        and r11d, 0x7f
        // shift by r9b via cl? Save rcx (out_delta) in rax!
        mov rax, rcx
        mov ecx, r9d
        shl r11, cl
        mov rcx, rax
        or r8, r11
        add r9d, 7
        test r10d, 0x80
        jnz .dd_uleb
        mov qword [rcx + KdbrDecDelta.xor_val], r8
        mov rax, rdi
        ret

    .dd_v1:
        lea r8, [rdi + sch.KdbrDeltaHdr.SIZE]
        cmp r8, rsi
        ja .dd_fail
        movzx eax, word [rdi + sch.KdbrDeltaHdr.kind]
        mov r9d, dword [rdi + sch.KdbrDeltaHdr.payload_bytes]
        lea r10, [r8 + r9]
        cmp r10, rsi
        ja .dd_fail
        mov dword [rcx + KdbrDecDelta.kind], eax
        mov qword [rcx + KdbrDecDelta.payload_ptr], r8
        mov dword [rcx + KdbrDecDelta.payload_bytes], r9d
        mov dword [rcx + KdbrDecDelta.reg_idx], 0
        mov qword [rcx + KdbrDecDelta.xor_val], 0
        cmp eax, sch.DELTA_REG_GP
        jne .dd_v1_ret
        cmp r9d, sch.KdbrDeltaRegGp.SIZE
        jb .dd_fail
        mov eax, dword [r8 + sch.KdbrDeltaRegGp.reg_idx]
        mov dword [rcx + KdbrDecDelta.reg_idx], eax
        mov r11, qword [r8 + sch.KdbrDeltaRegGp.old_val]
        xor r11, qword [r8 + sch.KdbrDeltaRegGp.new_val]
        mov qword [rcx + KdbrDecDelta.xor_val], r11
    .dd_v1_ret:
        mov rax, r10
        ret

    .dd_fail:
        xor eax, eax
        ret
end
end
