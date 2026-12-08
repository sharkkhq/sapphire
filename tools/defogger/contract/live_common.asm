// tools/defogger/contract/live_common.asm — Layer 2: Common-Target Live Contract Runner (AArch64 / x86-64 via RSP/KDP/Native)
// Consumes tools/defogger/target/common/{types,dispatch}.asm read-only (zero modifications to target/common).
// Supports per-thread activation stacks (eng.cur_tid), AArch64 (x0..x30, sp, x30/LR return addr, NZCV,
// stack_net, stack_max poison lower-bound), and x86-64 over any TargetHandle.
// Zero hidden globals: caller supplies CommonLiveWork*.
// Regions: rodata, text

import "defogger/contract/types.asm" as ct
import "defogger/contract/engine.asm" as eng
import "defogger/contract/live.asm" as live
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/api/types.asm" as kapi
import "defogger/target/common/types.asm" as ctgt
import "defogger/target/common/dispatch.asm" as disp
import "defogger/target/rsp/client.asm" as rcli
import "defogger/target/kdp/proto.asm" as kproto
import "defogger/target/kdp/client.asm" as kcli
import "std/mem.asm" as mem

if_arch x86
    bits 64
end

struct CommonLiveWork
    entry_n:      u32
    pad0:         u32
    entries:      u8[ct.CT_MAX_ENTRIES * live.EntryBpRec.SIZE]
    retbps:       u8[ct.CT_MAX_RET_BPS * live.RetBpRec.SIZE]
    desc:         u8[ctgt.TargetDesc.SIZE]
    stop:         u8[ctgt.TargetStopInfo.SIZE]
    reg_idx:      u8[34 * 4]    // u32[34]: A64 x0..x30,sp,pc,cpsr/pstate OR x64 rax..r15,rip,eflags
    gp_vals:      u8[32 * 8]    // u64[32]
    a64_fpcr_idx: u32
    a64_fpsr_idx: u32
    a64_vg_idx:   u32
    a64_has_sve:  u32
    a64_has_v:    u32
    pad1:         u32
    a64_v_regnum: u8[32 * 4]    // u32[32]: RSP regnum for v0..v31 or z0..z31
    a64_p_regnum: u8[16 * 4]    // u32[16]: RSP regnum for p0..p15
    a64_snap:     u8[ct.A64FpSveSnap.SIZE]
    raw_reg_buf:  u8[9216]      // scratch for RSP Z-reg (256B) or KDP FP(528B)/SVE(<=8744B)
    code_buf:     u8[4096]      // code bytes read at contracted entry for CPU tier validation
    psn_buf:      u8[4096]
end

if_arch x86_64
    contract _clc_fnv1a
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract _clc_init_regs
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 72
        stack_net 0
    end
    contract _clc_init_a64_ext
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
    contract _clc_read_a64_fp_sve
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 640
        stack_net 0
    end
    contract _clc_read_regs
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 496
        stack_net 0
    end
    contract _clc_paint_poison
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 704
        stack_net 0
    end
    contract _clc_scan_poison
        inputs    rdi, rsi, rdx, rcx
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract _clc_add_ret_bp
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 480
        stack_net 0
    end
    contract _clc_del_ret_bp
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract _clc_step_over_bp
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1704
        stack_net 0
    end
    contract ct_live_common_run
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 2720
        stack_net 0
    end
end

region rodata, align=8
if_arch x86_64
    // AArch64 register names: x0..x30, sp, pc, cpsr (34 entries)
    a64_r0:  byte "x0"
    a64_r1:  byte "x1"
    a64_r2:  byte "x2"
    a64_r3:  byte "x3"
    a64_r4:  byte "x4"
    a64_r5:  byte "x5"
    a64_r6:  byte "x6"
    a64_r7:  byte "x7"
    a64_r8:  byte "x8"
    a64_r9:  byte "x9"
    a64_r10: byte "x10"
    a64_r11: byte "x11"
    a64_r12: byte "x12"
    a64_r13: byte "x13"
    a64_r14: byte "x14"
    a64_r15: byte "x15"
    a64_r16: byte "x16"
    a64_r17: byte "x17"
    a64_r18: byte "x18"
    a64_r19: byte "x19"
    a64_r20: byte "x20"
    a64_r21: byte "x21"
    a64_r22: byte "x22"
    a64_r23: byte "x23"
    a64_r24: byte "x24"
    a64_r25: byte "x25"
    a64_r26: byte "x26"
    a64_r27: byte "x27"
    a64_r28: byte "x28"
    a64_r29: byte "x29"
    a64_r30: byte "x30"
    a64_sp:  byte "sp"
    a64_pc:  byte "pc"
    a64_fl:  byte "cpsr"

    align 8
    a64_name_ptrs:
        qword a64_r0,  a64_r1,  a64_r2,  a64_r3,  a64_r4,  a64_r5,  a64_r6,  a64_r7
        qword a64_r8,  a64_r9,  a64_r10, a64_r11, a64_r12, a64_r13, a64_r14, a64_r15
        qword a64_r16, a64_r17, a64_r18, a64_r19, a64_r20, a64_r21, a64_r22, a64_r23
        qword a64_r24, a64_r25, a64_r26, a64_r27, a64_r28, a64_r29, a64_r30
        qword a64_sp,  a64_pc,  a64_fl
    a64_name_lens:
        byte 2, 2, 2, 2, 2, 2, 2, 2, 2, 2
        byte 3, 3, 3, 3, 3, 3, 3, 3, 3, 3
        byte 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3
        byte 2, 2, 4

    // x86-64 register names in canonical 0..15 order + rip + eflags (18 entries)
    x64_r0:  byte "rax"
    x64_r1:  byte "rcx"
    x64_r2:  byte "rdx"
    x64_r3:  byte "rbx"
    x64_r4:  byte "rsp"
    x64_r5:  byte "rbp"
    x64_r6:  byte "rsi"
    x64_r7:  byte "rdi"
    x64_r8:  byte "r8"
    x64_r9:  byte "r9"
    x64_r10: byte "r10"
    x64_r11: byte "r11"
    x64_r12: byte "r12"
    x64_r13: byte "r13"
    x64_r14: byte "r14"
    x64_r15: byte "r15"
    x64_pc:  byte "rip"
    x64_fl:  byte "eflags"

    align 8
    x64_name_ptrs:
        qword x64_r0,  x64_r1,  x64_r2,  x64_r3,  x64_r4,  x64_r5,  x64_r6,  x64_r7
        qword x64_r8,  x64_r9,  x64_r10, x64_r11, x64_r12, x64_r13, x64_r14, x64_r15
        qword x64_pc,  x64_fl
    x64_name_lens:
        byte 3, 3, 3, 3, 3, 3, 3, 3, 2, 2, 3, 3, 3, 3, 3, 3, 3, 6

    a64_pstate: byte "pstate"
    a64_fpcr:   byte "fpcr"
    a64_fpsr:   byte "fpsr"
    a64_vg:     byte "vg"
end
end

region text, align=16
if_arch x86_64

// _clc_fnv1a(rdi=ptr, rsi=len) -> rax=64-bit FNV-1a hash
_clc_fnv1a:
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

// _clc_init_regs(rdi=TargetDesc*, rsi=u32[34] reg_idx) -> rax=CT_ARCH_* (or -1)
_clc_init_regs:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                // TargetDesc*
    mov r12, rsi                // reg_idx*

    mov eax, dword [rbx + ctgt.TargetDesc.arch]
    cmp eax, ctgt.TARCH_AARCH64
    je .ir_a64
    cmp eax, ctgt.TARCH_X86_64
    jne .ir_err

    lea r13, [x64_name_ptrs]
    lea r14, [x64_name_lens]
    mov r15d, 18
    jmp .ir_loop
.ir_a64:
    lea r13, [a64_name_ptrs]
    lea r14, [a64_name_lens]
    mov r15d, 34

.ir_loop:
    xor ecx, ecx
.ir_lp:
    cmp ecx, r15d
    jae .ir_done
    push rcx
    mov rdi, rbx
    mov rsi, qword [r13 + rcx*8]
    movzx edx, byte [r14 + rcx]
    call disp.tgt_find_reg_by_name
    pop rcx
    test rax, rax
    js .ir_unavail
    mov dword [r12 + rcx*4], eax
    jmp .ir_nx
.ir_unavail:
    mov dword [r12 + rcx*4], ctgt.TREG_IDX_NONE
.ir_nx:
    inc ecx
    jmp .ir_lp

.ir_done:
    xor eax, eax
    cmp dword [rbx + ctgt.TargetDesc.arch], ctgt.TARCH_AARCH64
    jne .ir_ret
    mov eax, ct.CT_ARCH_AARCH64
    jmp .ir_ret
.ir_err:
    mov rax, -1
.ir_ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// _clc_init_a64_ext(rdi=TargetDesc*, rsi=CommonLiveWork*)
// Resolves AArch64 pstate fallback (for KDP), fpcr, fpsr, vg, z0..z31/p0..p15 (SVE), or v0..v31.
_clc_init_a64_ext:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32                 // [rsp+0..7] name_buf
    mov rbx, rdi                // TargetDesc*
    mov r12, rsi                // CommonLiveWork*

    mov dword [r12 + CommonLiveWork.a64_fpcr_idx], ctgt.TREG_IDX_NONE
    mov dword [r12 + CommonLiveWork.a64_fpsr_idx], ctgt.TREG_IDX_NONE
    mov dword [r12 + CommonLiveWork.a64_vg_idx],   ctgt.TREG_IDX_NONE
    mov dword [r12 + CommonLiveWork.a64_has_sve], 0
    mov dword [r12 + CommonLiveWork.a64_has_v],   0

    cmp dword [rbx + ctgt.TargetDesc.arch], ctgt.TARCH_AARCH64
    jne .iae_ret

    // Fallback: if "cpsr" was not found, look up "pstate" (KDP AArch64)
    cmp dword [r12 + CommonLiveWork.reg_idx + 33*4], ctgt.TREG_IDX_NONE
    jne .iae_fpcr
    mov rdi, rbx
    lea rsi, [a64_pstate]
    mov edx, 6
    call disp.tgt_find_reg_by_name
    test rax, rax
    js .iae_fpcr
    mov dword [r12 + CommonLiveWork.reg_idx + 33*4], eax

.iae_fpcr:
    mov rdi, rbx
    lea rsi, [a64_fpcr]
    mov edx, 4
    call disp.tgt_find_reg_by_name
    test rax, rax
    js .iae_fpsr
    mov dword [r12 + CommonLiveWork.a64_fpcr_idx], eax

.iae_fpsr:
    mov rdi, rbx
    lea rsi, [a64_fpsr]
    mov edx, 4
    call disp.tgt_find_reg_by_name
    test rax, rax
    js .iae_vg
    mov dword [r12 + CommonLiveWork.a64_fpsr_idx], eax

.iae_vg:
    mov rdi, rbx
    lea rsi, [a64_vg]
    mov edx, 2
    call disp.tgt_find_reg_by_name
    test rax, rax
    js .iae_z_try
    mov dword [r12 + CommonLiveWork.a64_vg_idx], eax

.iae_z_try:
    // Probe "z0" first (SVE target)
    mov byte [rsp + 0], 'z'
    mov byte [rsp + 1], '0'
    mov rdi, rbx
    mov rsi, rsp
    mov edx, 2
    call disp.tgt_find_reg_by_name
    test rax, rax
    js .iae_v_try

    // SVE target: resolve z0..z31 and p0..p15 RSP regnums
    mov dword [r12 + CommonLiveWork.a64_has_sve], 1
    mov r13, qword [rbx + ctgt.TargetDesc.regs_ptr]
    xor r14d, r14d
.iae_z_lp:
    cmp r14d, 32
    jae .iae_p_init
    mov byte [rsp + 0], 'z'
    cmp r14d, 10
    jae .iae_z_2d
    lea eax, [r14d + '0']
    mov byte [rsp + 1], al
    mov edx, 2
    jmp .iae_z_lk
.iae_z_2d:
    mov eax, r14d
    xor edx, edx
    mov ecx, 10
    div ecx
    add eax, '0'
    add edx, '0'
    mov byte [rsp + 1], al
    mov byte [rsp + 2], dl
    mov edx, 3
.iae_z_lk:
    mov rdi, rbx
    mov rsi, rsp
    call disp.tgt_find_reg_by_name
    test rax, rax
    js .iae_z_none
    imul rax, ctgt.TargetRegDesc.SIZE
    mov eax, dword [r13 + rax + ctgt.TargetRegDesc.reg_id]
    mov dword [r12 + CommonLiveWork.a64_v_regnum + r14*4], eax
    jmp .iae_z_nx
.iae_z_none:
    mov dword [r12 + CommonLiveWork.a64_v_regnum + r14*4], ctgt.TREG_IDX_NONE
.iae_z_nx:
    inc r14d
    jmp .iae_z_lp

.iae_p_init:
    xor r14d, r14d
.iae_p_lp:
    cmp r14d, 16
    jae .iae_ret
    mov byte [rsp + 0], 'p'
    cmp r14d, 10
    jae .iae_p_2d
    lea eax, [r14d + '0']
    mov byte [rsp + 1], al
    mov edx, 2
    jmp .iae_p_lk
.iae_p_2d:
    mov eax, r14d
    xor edx, edx
    mov ecx, 10
    div ecx
    add eax, '0'
    add edx, '0'
    mov byte [rsp + 1], al
    mov byte [rsp + 2], dl
    mov edx, 3
.iae_p_lk:
    mov rdi, rbx
    mov rsi, rsp
    call disp.tgt_find_reg_by_name
    test rax, rax
    js .iae_p_none
    imul rax, ctgt.TargetRegDesc.SIZE
    mov eax, dword [r13 + rax + ctgt.TargetRegDesc.reg_id]
    mov dword [r12 + CommonLiveWork.a64_p_regnum + r14*4], eax
    jmp .iae_p_nx
.iae_p_none:
    mov dword [r12 + CommonLiveWork.a64_p_regnum + r14*4], ctgt.TREG_IDX_NONE
.iae_p_nx:
    inc r14d
    jmp .iae_p_lp

.iae_v_try:
    // Non-SVE target: probe "v0".."v31"
    mov byte [rsp + 0], 'v'
    mov byte [rsp + 1], '0'
    mov rdi, rbx
    mov rsi, rsp
    mov edx, 2
    call disp.tgt_find_reg_by_name
    test rax, rax
    js .iae_ret

    mov dword [r12 + CommonLiveWork.a64_has_v], 1
    mov r13, qword [rbx + ctgt.TargetDesc.regs_ptr]
    xor r14d, r14d
.iae_v_lp:
    cmp r14d, 32
    jae .iae_ret
    mov byte [rsp + 0], 'v'
    cmp r14d, 10
    jae .iae_v_2d
    lea eax, [r14d + '0']
    mov byte [rsp + 1], al
    mov edx, 2
    jmp .iae_v_lk
.iae_v_2d:
    mov eax, r14d
    xor edx, edx
    mov ecx, 10
    div ecx
    add eax, '0'
    add edx, '0'
    mov byte [rsp + 1], al
    mov byte [rsp + 2], dl
    mov edx, 3
.iae_v_lk:
    mov rdi, rbx
    mov rsi, rsp
    call disp.tgt_find_reg_by_name
    test rax, rax
    js .iae_v_none
    imul rax, ctgt.TargetRegDesc.SIZE
    mov eax, dword [r13 + rax + ctgt.TargetRegDesc.reg_id]
    mov dword [r12 + CommonLiveWork.a64_v_regnum + r14*4], eax
    jmp .iae_v_nx
.iae_v_none:
    mov dword [r12 + CommonLiveWork.a64_v_regnum + r14*4], ctgt.TREG_IDX_NONE
.iae_v_nx:
    inc r14d
    jmp .iae_v_lp

.iae_ret:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// _clc_read_a64_fp_sve(rdi=TargetHandle*, rsi=CommonLiveWork*) -> rax=CT_EVID_A64_*
// Populates work->a64_snap from KDP (KDP_BANK_FP + KDP_BANK_SVE) or RSP (fpcr/fpsr/vg + z/p or v).
_clc_read_a64_fp_sve:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32                 // [rsp+0] tmp_u64, [rsp+8] vl_bytes, [rsp+16] total_bytes
    mov rbx, rdi                // TargetHandle*
    mov r12, rsi                // CommonLiveWork*
    xor r13d, r13d              // evid = 0

    // Zero work->a64_snap
    lea rdi, [r12 + CommonLiveWork.a64_snap]
    mov esi, ct.A64FpSveSnap.SIZE
    call mem.zero

    mov eax, dword [r12 + CommonLiveWork.desc + ctgt.TargetDesc.backend]
    cmp eax, ctgt.TBACKEND_KDP
    je .ra_kdp
    cmp eax, ctgt.TBACKEND_RSP
    je .ra_rsp
    jmp .ra_done

.ra_kdp:
    // KDPAdapter.cli is at offset 0 of handle.self
    mov rdi, qword [rbx + ctgt.TargetHandle.self]
    mov esi, kproto.KDP_BANK_FP
    lea rdx, [r12 + CommonLiveWork.raw_reg_buf]
    mov ecx, 528
    call kcli.kdp_read_regs
    cmp rax, 528
    jl .ra_kdp_sve

    // Copy Q0..Q31 (512B) -> a64_snap.vec + CT_A64_V_OFF
    lea rdi, [r12 + CommonLiveWork.a64_snap + ct.A64FpSveSnap.vec + ct.CT_A64_V_OFF]
    lea rsi, [r12 + CommonLiveWork.raw_reg_buf]
    mov edx, 512
    call mem.copy
    mov eax, dword [r12 + CommonLiveWork.raw_reg_buf + 512]
    mov dword [r12 + CommonLiveWork.a64_snap + ct.A64FpSveSnap.fpcr], eax
    mov eax, dword [r12 + CommonLiveWork.raw_reg_buf + 520]
    mov dword [r12 + CommonLiveWork.a64_snap + ct.A64FpSveSnap.fpsr], eax
    or r13d, ct.CT_EVID_A64_SIMD | ct.CT_EVID_A64_FP_FLAGS

.ra_kdp_sve:
    mov rdi, qword [rbx + ctgt.TargetHandle.self]
    mov esi, kproto.KDP_BANK_SVE
    lea rdx, [r12 + CommonLiveWork.raw_reg_buf]
    mov ecx, 9216
    call kcli.kdp_read_regs
    cmp rax, 8
    jl .ra_done
    mov qword [rsp + 16], rax   // total_bytes
    mov r14d, dword [r12 + CommonLiveWork.raw_reg_buf + 0] // vl_bytes
    cmp r14d, 16
    jb .ra_done
    cmp r14d, 256
    ja .ra_done
    mov dword [r12 + CommonLiveWork.a64_snap + ct.A64FpSveSnap.sve_vl], r14d
    or r13d, ct.CT_EVID_A64_SVE

    // Hash Z0..Z31 upper lanes [16..vl-1] if vl > 16
    cmp r14d, 16
    jbe .ra_kdp_p
    xor r15d, r15d
.ra_kz_lp:
    cmp r15d, 32
    jae .ra_kdp_p
    mov rax, r15
    imul rax, r14
    add rax, 8
    lea rcx, [rax + r14]
    cmp rcx, qword [rsp + 16]
    ja .ra_kdp_p
    lea rdi, [r12 + CommonLiveWork.raw_reg_buf + rax + 16]
    mov rcx, qword [rdi]
    mov qword [r12 + CommonLiveWork.a64_snap + ct.A64FpSveSnap.vec + ct.CT_A64_Z_HI64_OFF + r15*8], rcx
    lea rsi, [r14 - 16]
    call _clc_fnv1a
    mov qword [r12 + CommonLiveWork.a64_snap + ct.A64FpSveSnap.vec + ct.CT_A64_Z_HASH_OFF + r15*8], rax
    inc r15d
    jmp .ra_kz_lp

.ra_kdp_p:
    // Copy P0..P15 at offset 8 + 32*vl (stride pl = vl/8)
    mov ebp, r14d
    shr ebp, 3                  // pl_bytes
    mov rax, r14
    shl rax, 5
    add rax, 8                  // p0_off = 8 + 32*vl
    mov rcx, rbp
    shl rcx, 4                  // 16 * pl
    add rcx, rax
    cmp rcx, qword [rsp + 16]
    ja .ra_done
    mov r14, rax                // cur_off
    xor r15d, r15d
.ra_kp_lp:
    cmp r15d, 16
    jae .ra_done
    mov rax, r15
    shl rax, 5                  // p * 32
    lea rdi, [r12 + CommonLiveWork.a64_snap + ct.A64FpSveSnap.vec + ct.CT_A64_P_OFF + rax]
    lea rsi, [r12 + CommonLiveWork.raw_reg_buf + r14]
    mov edx, ebp
    call mem.copy
    add r14, rbp
    inc r15d
    jmp .ra_kp_lp

.ra_rsp:
    // 1. Read FPCR & FPSR via tgt_read_reg if exposed
    mov esi, dword [r12 + CommonLiveWork.a64_fpcr_idx]
    cmp esi, ctgt.TREG_IDX_NONE
    je .ra_rsp_vec
    mov rdi, rbx
    mov rdx, rsp
    call disp.tgt_read_reg
    test rax, rax
    js .ra_rsp_vec
    mov eax, dword [rsp]
    mov dword [r12 + CommonLiveWork.a64_snap + ct.A64FpSveSnap.fpcr], eax

    mov esi, dword [r12 + CommonLiveWork.a64_fpsr_idx]
    cmp esi, ctgt.TREG_IDX_NONE
    je .ra_rsp_vec
    mov rdi, rbx
    mov rdx, rsp
    call disp.tgt_read_reg
    test rax, rax
    js .ra_rsp_vec
    mov eax, dword [rsp]
    mov dword [r12 + CommonLiveWork.a64_snap + ct.A64FpSveSnap.fpsr], eax
    or r13d, ct.CT_EVID_A64_FP_FLAGS

.ra_rsp_vec:
    cmp dword [r12 + CommonLiveWork.a64_has_sve], 0
    je .ra_rsp_v

    // SVE over RSP: read vg -> vl_bytes = vg * 8 (default 16, clamp [16, 256])
    mov r14d, 16
    mov esi, dword [r12 + CommonLiveWork.a64_vg_idx]
    cmp esi, ctgt.TREG_IDX_NONE
    je .ra_rsp_vl_ok
    mov rdi, rbx
    mov rdx, rsp
    call disp.tgt_read_reg
    test rax, rax
    js .ra_rsp_vl_ok
    mov rax, qword [rsp]
    shl rax, 3
    cmp rax, 16
    jb .ra_rsp_vl_ok
    cmp rax, 256
    ja .ra_rsp_vl_cap
    mov r14d, eax
    jmp .ra_rsp_vl_ok
.ra_rsp_vl_cap:
    mov r14d, 256
.ra_rsp_vl_ok:
    mov dword [r12 + CommonLiveWork.a64_snap + ct.A64FpSveSnap.sve_vl], r14d
    mov qword [rsp + 8], r14

    // Read Z0..Z31 via rcli.rsp_read_reg(handle.self, regnum, raw_reg_buf, 256)
    xor r15d, r15d
.ra_rz_lp:
    cmp r15d, 32
    jae .ra_rp_init
    mov esi, dword [r12 + CommonLiveWork.a64_v_regnum + r15*4]
    cmp esi, ctgt.TREG_IDX_NONE
    je .ra_rz_nx
    mov rdi, qword [rbx + ctgt.TargetHandle.self]
    lea rdx, [r12 + CommonLiveWork.raw_reg_buf]
    mov ecx, 256
    call rcli.rsp_read_reg
    cmp rax, 16
    jl .ra_rz_nx
    mov rbp, rax                // bytes read
    mov rax, r15
    shl rax, 4                  // * 16
    lea rdi, [r12 + CommonLiveWork.a64_snap + ct.A64FpSveSnap.vec + ct.CT_A64_V_OFF + rax]
    lea rsi, [r12 + CommonLiveWork.raw_reg_buf]
    mov edx, 16
    call mem.copy

    mov r14, qword [rsp + 8]    // vl_bytes
    cmp r14, 16
    jbe .ra_rz_nx
    cmp rbp, r14
    jb .ra_rz_nx
    mov rax, qword [r12 + CommonLiveWork.raw_reg_buf + 16]
    mov qword [r12 + CommonLiveWork.a64_snap + ct.A64FpSveSnap.vec + ct.CT_A64_Z_HI64_OFF + r15*8], rax
    lea rdi, [r12 + CommonLiveWork.raw_reg_buf + 16]
    lea rsi, [r14 - 16]
    call _clc_fnv1a
    mov qword [r12 + CommonLiveWork.a64_snap + ct.A64FpSveSnap.vec + ct.CT_A64_Z_HASH_OFF + r15*8], rax
.ra_rz_nx:
    inc r15d
    jmp .ra_rz_lp

.ra_rp_init:
    // Read P0..P15 via rcli.rsp_read_reg
    xor r15d, r15d
.ra_rp_lp:
    cmp r15d, 16
    jae .ra_rsp_sve_done
    mov esi, dword [r12 + CommonLiveWork.a64_p_regnum + r15*4]
    cmp esi, ctgt.TREG_IDX_NONE
    je .ra_rp_nx
    mov rdi, qword [rbx + ctgt.TargetHandle.self]
    mov rax, r15
    shl rax, 5                  // * 32
    lea rdx, [r12 + CommonLiveWork.a64_snap + ct.A64FpSveSnap.vec + ct.CT_A64_P_OFF + rax]
    mov ecx, 32
    call rcli.rsp_read_reg
.ra_rp_nx:
    inc r15d
    jmp .ra_rp_lp

.ra_rsp_sve_done:
    or r13d, ct.CT_EVID_A64_SIMD | ct.CT_EVID_A64_SVE
    jmp .ra_done

.ra_rsp_v:
    cmp dword [r12 + CommonLiveWork.a64_has_v], 0
    je .ra_done
    xor r15d, r15d
.ra_rv_lp:
    cmp r15d, 32
    jae .ra_rsp_v_done
    mov esi, dword [r12 + CommonLiveWork.a64_v_regnum + r15*4]
    cmp esi, ctgt.TREG_IDX_NONE
    je .ra_rv_nx
    mov rdi, qword [rbx + ctgt.TargetHandle.self]
    mov rax, r15
    shl rax, 4
    lea rdx, [r12 + CommonLiveWork.a64_snap + ct.A64FpSveSnap.vec + ct.CT_A64_V_OFF + rax]
    mov ecx, 16
    call rcli.rsp_read_reg
.ra_rv_nx:
    inc r15d
    jmp .ra_rv_lp
.ra_rsp_v_done:
    or r13d, ct.CT_EVID_A64_SIMD

.ra_done:
    mov dword [r12 + CommonLiveWork.a64_snap + ct.A64FpSveSnap.evid], r13d
    mov eax, r13d
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

// _clc_read_regs(rdi=TargetHandle*, rsi=u32[34] reg_idx, rdx=u64[32] gp_out, rcx=arch, r8=out_pc*, r9=out_flags*) -> rax=0_ok_or_-1
_clc_read_regs:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24
    // [rsp+0]  out_pc*
    // [rsp+8]  out_flags*
    // [rsp+16] temp_val
    mov rbx, rdi                // handle*
    mov r12, rsi                // reg_idx*
    mov r13, rdx                // gp_out*
    mov r14d, ecx               // arch
    mov qword [rsp + 0], r8
    mov qword [rsp + 8], r9

    mov ebp, 16                 // gp_cnt = 16 (x64)
    cmp r14d, ct.CT_ARCH_AARCH64
    jne .rr_gp
    mov ebp, 32                 // gp_cnt = 32 (A64: x0..x30 + sp)

.rr_gp:
    xor r15d, r15d
.rr_lp:
    cmp r15d, ebp
    jae .rr_pc
    mov esi, dword [r12 + r15*4]
    cmp esi, ctgt.TREG_IDX_NONE
    je .rr_zero
    mov rdi, rbx
    lea rdx, [r13 + r15*8]
    call disp.tgt_read_reg
    test rax, rax
    js .rr_err
    jmp .rr_nx
.rr_zero:
    mov qword [r13 + r15*8], 0
.rr_nx:
    inc r15d
    jmp .rr_lp

.rr_pc:
    // PC is at index ebp (16 for x64, 32 for A64)
    mov esi, dword [r12 + rbp*4]
    cmp esi, ctgt.TREG_IDX_NONE
    je .rr_err
    mov rdi, rbx
    mov rdx, qword [rsp + 0]
    call disp.tgt_read_reg
    test rax, rax
    js .rr_err

    // Flags is at index ebp + 1 (17 for x64, 33 for A64)
    mov rdx, qword [rsp + 8]
    mov qword [rdx], 0
    mov esi, dword [r12 + rbp*4 + 4]
    cmp esi, ctgt.TREG_IDX_NONE
    je .rr_ok
    mov rdi, rbx
    call disp.tgt_read_reg
.rr_ok:
    xor eax, eax
    jmp .rr_ret
.rr_err:
    mov rax, -1
.rr_ret:
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

// _clc_paint_poison(rdi=TargetHandle*, rsi=entry_sp, rdx=len_bytes, rcx=scratch_4096) -> rax=painted_bytes
_clc_paint_poison:
    push rbx
    push r12
    push r13
    mov rbx, rdi                // handle*
    mov r12, rsi
    and r12, -8                 // aligned sp
    mov r13, rdx
    and r13, -8
    cmp r13, 4096
    jbe .cpp_fill
    mov r13d, 4096
.cpp_fill:
    test r13, r13
    jz .cpp_zero
    mov rax, ct.CT_POISON_PATTERN
    xor r8d, r8d
.cpp_lp:
    cmp r8, r13
    jae .cpp_wr
    mov qword [rcx + r8], rax
    add r8, 8
    jmp .cpp_lp
.cpp_wr:
    sub r12, r13                // poison_base = sp_aligned - len
    mov rdi, rbx
    mov rsi, r12
    mov rdx, rcx
    mov rcx, r13
    call disp.tgt_write_mem
    cmp rax, r13
    jne .cpp_zero
    mov rax, r13
    jmp .cpp_ret
.cpp_zero:
    xor eax, eax
.cpp_ret:
    pop r13
    pop r12
    pop rbx
    ret

// _clc_scan_poison(rdi=TargetHandle*, rsi=poison_base, rdx=poison_len, rcx=scratch_4096) -> (rax=used_bytes, rdx=valid)
_clc_scan_poison:
    push rbx
    push r12
    push r13
    mov rbx, rdx                // len
    mov r12, rcx                // scratch
    test rbx, rbx
    jz .csp_fail
    cmp rbx, 4096
    jbe .csp_rd
    mov ebx, 4096
.csp_rd:
    mov rdx, r12
    mov rcx, rbx
    call disp.tgt_read_mem
    cmp rax, rbx
    jne .csp_fail
    test rdx, rdx
    jnz .csp_fail

    xor r13d, r13d
    mov rcx, ct.CT_POISON_PATTERN
.csp_lp:
    cmp r13, rbx
    jae .csp_zero
    cmp qword [r12 + r13], rcx
    jne .csp_found
    add r13, 8
    jmp .csp_lp
.csp_found:
    mov rax, rbx
    sub rax, r13
    mov edx, 1
    jmp .csp_ret
.csp_zero:
    xor eax, eax
    mov edx, 1
    jmp .csp_ret
.csp_fail:
    xor eax, eax
    xor edx, edx
.csp_ret:
    pop r13
    pop r12
    pop rbx
    ret

// _clc_add_ret_bp(rdi=CommonLiveWork*, rsi=TargetHandle*, rdx=ret_va) -> rax=0_ok_or_-1
_clc_add_ret_bp:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 24                 // [rsp+0] out_bp_id
    mov rbx, rdi                // work*
    mov r12, rsi                // handle*
    mov r13, rdx                // ret_va

    // Check if already tracked in retbps[]
    xor ecx, ecx
.car_find:
    cmp ecx, ct.CT_MAX_RET_BPS
    jae .car_new
    imul rax, rcx, live.RetBpRec.SIZE
    lea r8, [rbx + CommonLiveWork.retbps]
    add rax, r8
    cmp dword [rax + live.RetBpRec.refcnt], 0
    je .car_fnx
    cmp qword [rax + live.RetBpRec.va], r13
    jne .car_fnx
    inc dword [rax + live.RetBpRec.refcnt]
    xor eax, eax
    jmp .car_ret
.car_fnx:
    inc ecx
    jmp .car_find

.car_new:
    // Find free slot in retbps[]
    xor ecx, ecx
.car_free:
    cmp ecx, ct.CT_MAX_RET_BPS
    jae .car_err
    imul rax, rcx, live.RetBpRec.SIZE
    lea r8, [rbx + CommonLiveWork.retbps]
    add rax, r8
    cmp dword [rax + live.RetBpRec.refcnt], 0
    je .car_alloc
    inc ecx
    jmp .car_free

.car_alloc:
    mov r14, rax                // RetBpRec*
    // Check if ret_va aliases an entry BP
    xor ecx, ecx
.car_alias:
    cmp ecx, dword [rbx + CommonLiveWork.entry_n]
    jae .car_ins
    imul rax, rcx, live.EntryBpRec.SIZE
    lea r8, [rbx + CommonLiveWork.entries]
    add rax, r8
    cmp qword [rax + live.EntryBpRec.va], r13
    je .car_is_alias
    inc ecx
    jmp .car_alias

.car_is_alias:
    mov qword [r14 + live.RetBpRec.va], r13
    mov dword [r14 + live.RetBpRec.refcnt], 1
    mov dword [r14 + live.RetBpRec.bp_id], 0
    mov dword [r14 + live.RetBpRec.is_entry_alias], 1
    xor eax, eax
    jmp .car_ret

.car_ins:
    mov rdi, r12
    mov esi, kapi.BP_SW
    mov rdx, r13
    mov rcx, rsp
    call disp.tgt_break_set
    test rax, rax
    js .car_err
    mov eax, dword [rsp]
    mov qword [r14 + live.RetBpRec.va], r13
    mov dword [r14 + live.RetBpRec.refcnt], 1
    mov dword [r14 + live.RetBpRec.bp_id], eax
    mov dword [r14 + live.RetBpRec.is_entry_alias], 0
    xor eax, eax
    jmp .car_ret

.car_err:
    mov rax, -1
.car_ret:
    add rsp, 24
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// _clc_del_ret_bp(rdi=CommonLiveWork*, rsi=TargetHandle*, rdx=ret_va)
_clc_del_ret_bp:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    xor ecx, ecx
.cdr_lp:
    cmp ecx, ct.CT_MAX_RET_BPS
    jae .cdr_done
    imul rax, rcx, live.RetBpRec.SIZE
    lea r8, [rbx + CommonLiveWork.retbps]
    add rax, r8
    cmp dword [rax + live.RetBpRec.refcnt], 0
    je .cdr_nx
    cmp qword [rax + live.RetBpRec.va], r13
    jne .cdr_nx
    dec dword [rax + live.RetBpRec.refcnt]
    jnz .cdr_done
    cmp dword [rax + live.RetBpRec.is_entry_alias], 0
    jne .cdr_done
    mov esi, dword [rax + live.RetBpRec.bp_id]
    mov dword [rax + live.RetBpRec.bp_id], 0
    mov rdi, r12
    call disp.tgt_break_clear
    jmp .cdr_done
.cdr_nx:
    inc ecx
    jmp .cdr_lp
.cdr_done:
    pop r13
    pop r12
    pop rbx
    ret

// _clc_step_over_bp(rdi=CommonLiveWork*, rsi=TargetHandle*, rdx=pc, rcx=out_stop*) -> rax=0_ok_or_1_exited
// If an active entry or return BP sits at `pc`, temporarily removes it, single-steps 1 insn,
// and re-installs it so `tgt_resume` makes forward progress on GDB RSP targets.
_clc_step_over_bp:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24                 // [rsp+0] new_bp_id
    mov rbx, rdi                // work*
    mov r12, rsi                // handle*
    mov r13, rdx                // pc
    mov r14, rcx                // out_stop*

    // Check entries[] first
    xor ecx, ecx
.sob_ent:
    cmp ecx, dword [rbx + CommonLiveWork.entry_n]
    jae .sob_chk_ret
    imul rax, rcx, live.EntryBpRec.SIZE
    lea r8, [rbx + CommonLiveWork.entries]
    add rax, r8
    cmp qword [rax + live.EntryBpRec.va], r13
    je .sob_do_ent
    inc ecx
    jmp .sob_ent

.sob_do_ent:
    mov r15, rax                // EntryBpRec*
    mov rdi, r12
    mov esi, dword [r15 + live.EntryBpRec.bp_id]
    call disp.tgt_break_clear
    mov rdi, r12
    mov rsi, r14
    call disp.tgt_step
    test rax, rax
    js .sob_exited
    mov eax, dword [r14 + ctgt.TargetStopInfo.reason]
    cmp eax, kapi.STOP_EXITED
    je .sob_exited
    cmp eax, kapi.STOP_KILLED
    je .sob_exited
    mov rdi, r12
    mov esi, kapi.BP_SW
    mov rdx, r13
    mov rcx, rsp
    call disp.tgt_break_set
    mov eax, dword [rsp]
    mov dword [r15 + live.EntryBpRec.bp_id], eax
    xor eax, eax
    jmp .sob_ret

.sob_chk_ret:
    xor ecx, ecx
.sob_ret_lp:
    cmp ecx, ct.CT_MAX_RET_BPS
    jae .sob_none
    imul rax, rcx, live.RetBpRec.SIZE
    lea r8, [rbx + CommonLiveWork.retbps]
    add rax, r8
    cmp dword [rax + live.RetBpRec.refcnt], 0
    je .sob_rnx
    cmp dword [rax + live.RetBpRec.is_entry_alias], 0
    jne .sob_rnx
    cmp qword [rax + live.RetBpRec.va], r13
    je .sob_do_ret
.sob_rnx:
    inc ecx
    jmp .sob_ret_lp

.sob_do_ret:
    mov r15, rax                // RetBpRec*
    mov rdi, r12
    mov esi, dword [r15 + live.RetBpRec.bp_id]
    call disp.tgt_break_clear
    mov rdi, r12
    mov rsi, r14
    call disp.tgt_step
    test rax, rax
    js .sob_exited
    mov eax, dword [r14 + ctgt.TargetStopInfo.reason]
    cmp eax, kapi.STOP_EXITED
    je .sob_exited
    cmp eax, kapi.STOP_KILLED
    je .sob_exited
    mov rdi, r12
    mov esi, kapi.BP_SW
    mov rdx, r13
    mov rcx, rsp
    call disp.tgt_break_set
    mov eax, dword [rsp]
    mov dword [r15 + live.RetBpRec.bp_id], eax
    xor eax, eax
    jmp .sob_ret

.sob_none:
    xor eax, eax
    jmp .sob_ret
.sob_exited:
    mov eax, 1
.sob_ret:
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ============================================================================
// ct_live_common_run(rdi=ContractEngine*, rsi=DefoggerView*, rdx=TargetHandle*,
//                    rcx=ContractOpts*, r8=CommonLiveWork*) -> rax=0_ok_or_-1
// ============================================================================
ct_live_common_run:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 232
    // Stack layout:
    //   [rsp+0..79]    EntryParams (80B)
    //   [rsp+80..151]  ExitParams (72B)
    //   [rsp+152]      pc (u64)
    //   [rsp+160]      flags (u64)
    //   [rsp+168]      ret_addr_tmp (u64)
    //   [rsp+176]      handle* (TargetHandle*)
    //   [rsp+184]      opts* (ContractOpts*)
    //   [rsp+192]      work* (CommonLiveWork*)
    //   [rsp+200]      load_bias (u64)
    //   [rsp+208]      bp_id_tmp (u32), [rsp+212] arch (u32)

    mov rbx, rdi                // ContractEngine*
    mov r12, rsi                // DefoggerView*
    mov qword [rsp + 176], rdx  // TargetHandle*
    mov qword [rsp + 184], rcx  // ContractOpts*
    mov qword [rsp + 192], r8   // CommonLiveWork*
    mov rax, qword [rcx + ct.ContractOpts.load_bias]
    mov qword [rsp + 200], rax

    // Zero CommonLiveWork
    mov rdi, r8
    mov esi, CommonLiveWork.SIZE
    call mem.zero

    // Describe target & resolve register map
    mov r15, qword [rsp + 192]  // work*
    mov rdi, qword [rsp + 176]  // handle*
    lea rsi, [r15 + CommonLiveWork.desc]
    call disp.tgt_describe
    test rax, rax
    js .clc_err

    lea rdi, [r15 + CommonLiveWork.desc]
    lea rsi, [r15 + CommonLiveWork.reg_idx]
    call _clc_init_regs
    test rax, rax
    js .clc_err
    mov dword [rsp + 212], eax
    mov dword [rbx + ct.ContractEngine.arch], eax

    // Resolve AArch64 pstate fallback, fpcr/fpsr/vg, and SIMD/SVE regnums
    lea rdi, [r15 + CommonLiveWork.desc]
    mov rsi, r15
    call _clc_init_a64_ext

    // Configure engine options
    mov rcx, qword [rsp + 184]
    mov rax, qword [rcx + ct.ContractOpts.poison_bytes]
    mov qword [rbx + ct.ContractEngine.poison_bytes], rax
    mov rax, qword [rsp + 200]
    mov qword [rbx + ct.ContractEngine.load_bias], rax
    mov dword [rbx + ct.ContractEngine.mode_exact], 0

    // Install entry SW breakpoints for all contracted symbols (or filtered sym_id)
    mov r13, qword [r12 + sidecar.DefoggerView.contracts_cnt]
    xor r14d, r14d              // ct_idx = 0
.clc_bp_lp:
    cmp r14, r13
    jae .clc_loop
    mov r15, qword [rsp + 192]
    cmp dword [r15 + CommonLiveWork.entry_n], ct.CT_MAX_ENTRIES
    jae .clc_loop

    imul rbp, r14, sidecar.DFG_CONTRACT_SZ
    add rbp, qword [r12 + sidecar.DefoggerView.contracts_ptr]
    mov eax, dword [rbp + sidecar.CT_SYM_ID]
    cmp eax, sidecar.DFG_NONE
    je .clc_bp_nx
    cmp rax, qword [r12 + sidecar.DefoggerView.syms_cnt]
    jae .clc_bp_nx

    mov rcx, qword [rsp + 184]
    mov edx, dword [rcx + ct.ContractOpts.filter_sym]
    cmp edx, sidecar.DFG_NONE
    je .clc_bp_ok
    cmp eax, edx
    jne .clc_bp_nx

.clc_bp_ok:
    imul rcx, rax, sidecar.DFG_SYM_SZ
    add rcx, qword [r12 + sidecar.DefoggerView.syms_ptr]
    mov rdx, qword [rcx + sidecar.SYM_ADDR]
    add rdx, qword [rsp + 200]  // entry_va
    mov r8, qword [rcx + sidecar.SYM_SIZE]

    // Avoid duplicate entry BP at same VA
    xor ecx, ecx
.clc_dup:
    cmp ecx, dword [r15 + CommonLiveWork.entry_n]
    jae .clc_set_bp
    imul r9, rcx, live.EntryBpRec.SIZE
    lea r10, [r15 + CommonLiveWork.entries + r9]
    cmp qword [r10 + live.EntryBpRec.va], rdx
    je .clc_bp_nx
    inc ecx
    jmp .clc_dup

.clc_set_bp:
    push rax                    // sym_id
    push rdx                    // entry_va
    push r8                     // sym_size
    mov rdi, qword [rsp + 176 + 24]
    mov esi, kapi.BP_SW
    // rdx = entry_va
    lea rcx, [rsp + 208 + 24]   // &bp_id_tmp
    call disp.tgt_break_set
    pop r8
    pop rdx
    pop r9                      // sym_id
    test rax, rax
    js .clc_bp_nx

    mov r15, qword [rsp + 192]
    mov ecx, dword [r15 + CommonLiveWork.entry_n]
    inc dword [r15 + CommonLiveWork.entry_n]
    imul rcx, live.EntryBpRec.SIZE
    lea r10, [r15 + CommonLiveWork.entries + rcx]
    mov qword [r10 + live.EntryBpRec.va], rdx
    mov qword [r10 + live.EntryBpRec.sym_size], r8
    mov qword [r10 + live.EntryBpRec.contract_ptr], rbp
    mov dword [r10 + live.EntryBpRec.sym_id], r9d
    mov dword [r10 + live.EntryBpRec.contract_idx], r14d
    mov eax, dword [rsp + 208]
    mov dword [r10 + live.EntryBpRec.bp_id], eax

.clc_bp_nx:
    inc r14
    jmp .clc_bp_lp

    // ---- Main Common-Target Live Event Loop ----
.clc_loop:
    mov r15, qword [rsp + 192]
    mov rdi, qword [rsp + 176]
    lea rsi, [r15 + CommonLiveWork.stop]
    call disp.tgt_resume
    test rax, rax
    js .clc_exited

    mov eax, dword [r15 + CommonLiveWork.stop + ctgt.TargetStopInfo.reason]
    cmp eax, kapi.STOP_EXITED
    je .clc_exited
    cmp eax, kapi.STOP_APP_TRAP
    je .clc_exited
    cmp eax, kapi.STOP_KILLED
    je .clc_signaled
    cmp eax, kapi.STOP_SW_BP
    je .clc_bp_hit
    cmp eax, kapi.STOP_HW_BP
    je .clc_bp_hit
    // SIGTRAP (5) from QEMU RSP may report as STOP_SIGNAL
    cmp eax, kapi.STOP_SIGNAL
    jne .clc_signaled
    cmp dword [r15 + CommonLiveWork.stop + ctgt.TargetStopInfo.signal], 5
    jne .clc_signaled

.clc_bp_hit:
    // Bind per-thread activation stack ID
    mov eax, dword [r15 + CommonLiveWork.stop + ctgt.TargetStopInfo.tid]
    test eax, eax
    jg .clc_tid_ok
    xor eax, eax
.clc_tid_ok:
    mov dword [rbx + ct.ContractEngine.cur_tid], eax

    // Read all GP regs + PC + flags via TargetHandle
    mov rdi, qword [rsp + 176]
    lea rsi, [r15 + CommonLiveWork.reg_idx]
    lea rdx, [r15 + CommonLiveWork.gp_vals]
    mov ecx, dword [rsp + 212]
    lea r8, [rsp + 152]         // &pc
    lea r9, [rsp + 160]         // &flags
    call _clc_read_regs
    test rax, rax
    js .clc_signaled

    // On AArch64, also capture SIMD/FP (v0..v31), FPCR/FPSR, and SVE (z0..z31, p0..p15)
    cmp dword [rsp + 212], ct.CT_ARCH_AARCH64
    jne .clc_got_regs
    mov rdi, qword [rsp + 176]
    mov rsi, r15
    call _clc_read_a64_fp_sve

.clc_got_regs:
    mov r13, qword [rsp + 152]  // pc
    // sp = gp_vals[31] (A64) or gp_vals[4] (x64)
    cmp dword [rsp + 212], ct.CT_ARCH_AARCH64
    je .clc_sp_a64
    mov r14, qword [r15 + CommonLiveWork.gp_vals + 4*8]
    jmp .clc_chk_ret
.clc_sp_a64:
    mov r14, qword [r15 + CommonLiveWork.gp_vals + 31*8]

    // 1. Check return-address match(es) on this thread
.clc_chk_ret:
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r14
    call eng.ct_find_matching_act
    test rax, rax
    js .clc_chk_unwind
    mov rbp, rax                // matching act_slot

    mov rdi, rbx
    mov rsi, rbp
    call eng.ct_act_ptr
    push rax                    // save act*

    lea rdi, [rsp + 80 + 8]
    mov esi, eng.ExitParams.SIZE
    call mem.zero
    mov qword [rsp + 80 + 8 + eng.ExitParams.exit_pc], r13
    mov rax, qword [rsp + 160 + 8]
    mov qword [rsp + 80 + 8 + eng.ExitParams.rflags], rax
    mov r15, qword [rsp + 192 + 8]
    lea rax, [r15 + CommonLiveWork.gp_vals]
    mov qword [rsp + 80 + 8 + eng.ExitParams.gp_ptr], rax
    cmp dword [rsp + 212 + 8], ct.CT_ARCH_AARCH64
    jne .clc_ex_psn
    cmp dword [r15 + CommonLiveWork.a64_snap + ct.A64FpSveSnap.evid], 0
    je .clc_ex_psn
    lea rax, [r15 + CommonLiveWork.a64_snap]
    mov qword [rsp + 80 + 8 + eng.ExitParams.xmm_raw_ptr], rax

.clc_ex_psn:
    pop rax                     // act*
    cmp dword [rax + ct.ContractActivation.poison_active], 0
    je .clc_do_exit
    mov rdi, qword [rsp + 176]
    mov rsi, qword [rax + ct.ContractActivation.poison_base]
    mov rdx, qword [rax + ct.ContractActivation.poison_len]
    lea rcx, [r15 + CommonLiveWork.psn_buf]
    call _clc_scan_poison
    mov qword [rsp + 80 + eng.ExitParams.poison_used_bytes], rax
    mov dword [rsp + 80 + eng.ExitParams.poison_valid], edx

.clc_do_exit:
    mov rdi, rbx
    mov rsi, rbp
    lea rdx, [rsp + 80]
    call eng.ct_on_exit

    mov rdi, qword [rsp + 192]
    mov rsi, qword [rsp + 176]
    mov rdx, r13
    call _clc_del_ret_bp
    jmp .clc_chk_ret

    // 2. Check stack unwind / longjmp skipping active frames on this thread
.clc_chk_unwind:
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r13
    call eng.ct_on_unwind

    // 3. Check contracted symbol entry
    mov r15, qword [rsp + 192]
    xor ecx, ecx
.clc_ent_lp:
    cmp ecx, dword [r15 + CommonLiveWork.entry_n]
    jae .clc_step_cont
    imul rax, rcx, live.EntryBpRec.SIZE
    lea r8, [r15 + CommonLiveWork.entries + rax]
    cmp qword [r8 + live.EntryBpRec.va], r13
    je .clc_ent_hit
    inc ecx
    jmp .clc_ent_lp

.clc_ent_hit:
    mov rbp, r8                 // EntryBpRec*
    // Obtain return address: x30 (gp_vals[30]) on AArch64, [rsp] via tgt_read_mem on x86-64
    cmp dword [rsp + 212], ct.CT_ARCH_AARCH64
    je .clc_ret_a64
    mov rdi, qword [rsp + 176]
    mov rsi, r14
    lea rdx, [rsp + 168]
    mov ecx, 8
    call disp.tgt_read_mem
    cmp rax, 8
    jne .clc_step_cont
    test rdx, rdx
    jnz .clc_step_cont
    jmp .clc_fill_en
.clc_ret_a64:
    mov rax, qword [r15 + CommonLiveWork.gp_vals + 30*8]
    mov qword [rsp + 168], rax

.clc_fill_en:
    mov rdi, rsp
    mov esi, eng.EntryParams.SIZE
    call mem.zero
    mov eax, dword [rbp + live.EntryBpRec.sym_id]
    mov dword [rsp + eng.EntryParams.sym_id], eax
    mov eax, dword [rbp + live.EntryBpRec.contract_idx]
    mov dword [rsp + eng.EntryParams.contract_idx], eax
    mov rax, qword [rbp + live.EntryBpRec.contract_ptr]
    mov qword [rsp + eng.EntryParams.contract_ptr], rax
    mov qword [rsp + eng.EntryParams.entry_va], r13
    mov rax, qword [rsp + 168]
    mov qword [rsp + eng.EntryParams.ret_addr], rax
    mov rax, qword [rsp + 160]
    mov qword [rsp + eng.EntryParams.rflags], rax
    lea rax, [r15 + CommonLiveWork.gp_vals]
    mov qword [rsp + eng.EntryParams.gp_ptr], rax
    cmp dword [rsp + 212], ct.CT_ARCH_AARCH64
    jne .clc_call_en
    cmp dword [r15 + CommonLiveWork.a64_snap + ct.A64FpSveSnap.evid], 0
    je .clc_call_en
    lea rax, [r15 + CommonLiveWork.a64_snap]
    mov qword [rsp + eng.EntryParams.xmm_raw_ptr], rax

.clc_call_en:
    mov rdi, rbx
    mov rsi, rsp
    call eng.ct_on_entry
    test rax, rax
    js .clc_step_cont
    push rax                    // [rsp] = act_slot

    // Validate CPU tier over function code bytes (if sym_size > 0)
    mov rcx, qword [rbp + live.EntryBpRec.sym_size]
    test rcx, rcx
    jz .clc_en_psn
    cmp rcx, 4096
    jbe .clc_rd_code
    mov ecx, 4096
.clc_rd_code:
    mov r15, qword [rsp + 192 + 8]
    mov rdi, qword [rsp + 176 + 8]
    mov rsi, r13
    lea rdx, [r15 + CommonLiveWork.code_buf]
    call disp.tgt_read_mem
    test rax, rax
    jle .clc_en_psn
    mov rcx, rax                // code_len
    mov rdi, rbx                // eng
    mov rsi, qword [rsp]        // act_slot
    lea rdx, [r15 + CommonLiveWork.code_buf]
    mov r8, r13                 // base_va
    call eng.ct_check_code_tier

.clc_en_psn:
    // Optional live stack poison painting (if poison_bytes > 0 and CT_F_HAS_STACK_MAX)
    mov rcx, qword [rbx + ct.ContractEngine.poison_bytes]
    test rcx, rcx
    jz .clc_en_retbp
    mov rax, qword [rbp + live.EntryBpRec.contract_ptr]
    test dword [rax + sidecar.CT_FLAGS], ct.CT_F_HAS_STACK_MAX
    jz .clc_en_retbp

    mov rdi, qword [rsp + 176 + 8]
    mov rsi, r14
    mov rdx, rcx
    mov r15, qword [rsp + 192 + 8]
    lea rcx, [r15 + CommonLiveWork.psn_buf]
    call _clc_paint_poison
    test rax, rax
    jz .clc_en_retbp
    push rax                    // painted_bytes
    mov rdi, rbx
    mov rsi, qword [rsp + 8]    // act_slot
    call eng.ct_act_ptr
    pop rdx                     // painted_bytes
    mov rcx, r14
    and rcx, -8
    sub rcx, rdx
    mov qword [rax + ct.ContractActivation.poison_base], rcx
    mov qword [rax + ct.ContractActivation.poison_len], rdx
    mov dword [rax + ct.ContractActivation.poison_active], 1

.clc_en_retbp:
    pop rax                     // discard act_slot
    mov rdi, qword [rsp + 192]
    mov rsi, qword [rsp + 176]
    mov rdx, qword [rsp + 168]  // ret_addr
    call _clc_add_ret_bp

.clc_step_cont:
    // Step over any active breakpoint remaining at pc before resuming
    mov r15, qword [rsp + 192]
    mov rdi, r15
    mov rsi, qword [rsp + 176]
    mov rdx, r13
    lea rcx, [r15 + CommonLiveWork.stop]
    call _clc_step_over_bp
    test rax, rax
    jz .clc_loop
    mov eax, dword [r15 + CommonLiveWork.stop + ctgt.TargetStopInfo.reason]
    cmp eax, kapi.STOP_EXITED
    je .clc_exited

.clc_signaled:
    mov r15, qword [rsp + 192]
    mov rdi, rbx
    xor esi, esi
    mov rdx, qword [r15 + CommonLiveWork.stop + ctgt.TargetStopInfo.pc]
    call eng.ct_finalize
    test qword [r15 + CommonLiveWork.desc + ctgt.TargetDesc.caps], ctgt.TCAP_KILL
    jz .clc_sig_ok
    mov rdi, qword [rsp + 176]
    call disp.tgt_kill
.clc_sig_ok:
    xor eax, eax
    jmp .clc_done

.clc_exited:
    mov rdi, rbx
    mov esi, 1
    xor edx, edx
    call eng.ct_finalize
    xor eax, eax
    jmp .clc_done

.clc_err:
    mov rax, -1
.clc_done:
    add rsp, 232
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

end
end
