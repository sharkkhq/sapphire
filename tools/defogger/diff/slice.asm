// tools/defogger/diff/slice.asm — Layer 1: Backward Dynamic Data-Dependence Slicer & Root-Cause Aligner
// Reconstructs register + memory def-use chains from KTR v1 traces (KTR_CHUNK_REG_IMAGE +
// KTR_CHUNK_CODE + KTR_CHUNK_BLOB "KDRD" deltas) + x86-64 / AArch64 decoded operands.
// Aligns slices from both sides by provenance and reports the earliest diverging root-cause
// instruction/source line. Unknown or missing deltas are honestly reported as SLICE_INC_*.
// Zero OS calls, caller-owned SliceWork.
// Regions: text

import "defogger/diff/types.asm" as dt
import "defogger/diff/align.asm" as aln
import "defogger/contract/types.asm" as ct
import "defogger/replay/schema.asm" as rsc
import "defogger/replay/delta_codec.asm" as dcod
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/trace/format.asm" as kfmt
import "defogger/trace/crc.asm" as kcrc
import "defogger/arch/x86/types.asm" as x86t
import "defogger/arch/x86/decode.asm" as x86d
import "defogger/arch/a64/types.asm" as a64t
import "defogger/arch/a64/decode.asm" as a64d
import "std/mem.hydro" as mem

if_arch x86
    bits 64
end

// Decoded instruction dataflow summary (56 bytes)
struct SliceInsnInfo
    def_regs:      u64  // +0  bitmask of GP regs written
    use_regs:      u64  // +8  bitmask of GP regs read (data operands)
    mem_read_ea:   u64  // +16 effective address of memory read (if mem_read_len > 0)
    mem_write_ea:  u64  // +24 effective address of memory write (if mem_write_len > 0)
    mem_read_len:  u32  // +32
    mem_write_len: u32  // +36
    def_vec:       u64  // +40 bitmask of vector regs written (0..31=XMM/YMM/ZMM or V/Z; 32..47=P0..15)
    use_vec:       u64  // +48 bitmask of vector regs read
end
assert SliceInsnInfo.SIZE == 56

// Active tracked memory location during backward slice (16 bytes)
struct SliceMemItem
    addr: u64           // +0
    len:  u32           // +8
    pad0: u32           // +12
end
assert SliceMemItem.SIZE == 16

if_arch x86_64
    contract x86_calc_mem_ea
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract a64_calc_mem_ea
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract x86_analyze_insn
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract a64_analyze_insn
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract diff_slice_trace
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1376
        stack_net 0
    end
    contract diff_slice_root_cause
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
end

region text, align=16
if_arch x86_64

// x86_calc_mem_ea(rdi=X86Operand*, rsi=gp_u64_16_ptr) -> rax=effective_addr
x86_calc_mem_ea:
    movzx eax, byte [rdi + x86t.X86Operand.mem_flags]
    test eax, x86t.MEM_RIP_REL
    jz .x86_ea_nonrip
    mov rax, qword [rdi + x86t.X86Operand.rip_target]
    ret
.x86_ea_nonrip:
    xor eax, eax
    test byte [rdi + x86t.X86Operand.mem_flags], x86t.MEM_HAS_DISP
    jz .x86_ea_base
    mov rax, qword [rdi + x86t.X86Operand.imm_or_disp]
.x86_ea_base:
    movzx ecx, byte [rdi + x86t.X86Operand.mem_base]
    cmp ecx, 16
    jae .x86_ea_idx
    add rax, qword [rsi + rcx*8]
.x86_ea_idx:
    movzx ecx, byte [rdi + x86t.X86Operand.mem_index]
    cmp ecx, 16
    jae .x86_ea_done
    mov rdx, qword [rsi + rcx*8]
    movzx ecx, byte [rdi + x86t.X86Operand.mem_scale]
    cmp ecx, 2
    je .x86_sc2
    cmp ecx, 4
    je .x86_sc4
    cmp ecx, 8
    je .x86_sc8
    jmp .x86_sc_add
.x86_sc2:
    shl rdx, 1
    jmp .x86_sc_add
.x86_sc4:
    shl rdx, 2
    jmp .x86_sc_add
.x86_sc8:
    shl rdx, 3
.x86_sc_add:
    add rax, rdx
.x86_ea_done:
    ret

// a64_calc_mem_ea(rdi=A64Operand*, rsi=KtrRegSnapA64*) -> rax=effective_addr
a64_calc_mem_ea:
    movzx eax, byte [rdi + a64t.A64Operand.mem_mode]
    cmp eax, a64t.MEM_LITERAL
    jne .a64_ea_base
    mov rax, qword [rdi + a64t.A64Operand.imm]
    ret
.a64_ea_base:
    xor eax, eax
    movzx ecx, byte [rdi + a64t.A64Operand.mem_base]
    cmp ecx, 31
    je .a64_use_sp
    ja .a64_ea_mode
    mov rax, qword [rsi + dt.KtrRegSnapA64.x + rcx*8]
    jmp .a64_ea_mode
.a64_use_sp:
    mov rax, qword [rsi + dt.KtrRegSnapA64.sp]
.a64_ea_mode:
    movzx edx, byte [rdi + a64t.A64Operand.mem_mode]
    cmp edx, a64t.MEM_POST
    je .a64_ea_done             // post-index accesses [base] before writeback
    cmp edx, a64t.MEM_REG
    je .a64_ea_regidx
    // MEM_OFFSET or MEM_PRE: base + signed imm
    add rax, qword [rdi + a64t.A64Operand.imm]
    ret
.a64_ea_regidx:
    movzx ecx, byte [rdi + a64t.A64Operand.mem_index]
    cmp ecx, 31
    jae .a64_ea_done
    mov rdx, qword [rsi + dt.KtrRegSnapA64.x + rcx*8]
    test byte [rdi + a64t.A64Operand.mem_flags], a64t.MEMF_IDX_32
    jz .a64_ea_sh
    mov edx, edx                // zero-extend 32-bit index
.a64_ea_sh:
    movzx r8d, byte [rdi + a64t.A64Operand.shift_amt]
    cmp r8d, 64
    jae .a64_ea_add
    mov ecx, r8d
    shl rdx, cl
.a64_ea_add:
    add rax, rdx
.a64_ea_done:
    ret

// x86_analyze_insn(rdi=X86Insn*, rsi=KtrRegSnapX64*, rdx=SliceInsnInfo*)
x86_analyze_insn:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                // insn*
    mov r12, rsi                // snap*
    mov r13, rdx                // out*

    mov qword [r13 + SliceInsnInfo.def_regs], 0
    mov qword [r13 + SliceInsnInfo.use_regs], 0
    mov qword [r13 + SliceInsnInfo.mem_read_ea], 0
    mov qword [r13 + SliceInsnInfo.mem_write_ea], 0
    mov dword [r13 + SliceInsnInfo.mem_read_len], 0
    mov dword [r13 + SliceInsnInfo.mem_write_len], 0
    mov qword [r13 + SliceInsnInfo.def_vec], 0
    mov qword [r13 + SliceInsnInfo.use_vec], 0

    // Skip control-flow instructions (except push/pop which have CF_NONE)
    movzx eax, byte [rbx + x86t.X86Insn.cf_class]
    test eax, eax
    jnz .xa_done

    movzx r14d, byte [rbx + x86t.X86Insn.op_count]
    test r14d, r14d
    jz .xa_done

    // Check if instruction is a non-writing CMP/TEST
    movzx eax, byte [rbx + x86t.X86Insn.opcode_map]
    test eax, eax
    jnz .xa_chk_ops
    movzx eax, byte [rbx + x86t.X86Insn.opcode]
    cmp eax, 0x38
    jb .xa_not_cmp
    cmp eax, 0x3D
    jbe .xa_done
.xa_not_cmp:
    cmp eax, 0x84
    je .xa_done
    cmp eax, 0x85
    je .xa_done
    cmp eax, 0xA8
    je .xa_done
    cmp eax, 0xA9
    je .xa_done
    cmp eax, 0x80
    je .xa_chk_g1
    cmp eax, 0x81
    je .xa_chk_g1
    cmp eax, 0x83
    jne .xa_chk_ops
.xa_chk_g1:
    movzx ecx, byte [rbx + x86t.X86Insn.modrm]
    shr ecx, 3
    and ecx, 7
    cmp ecx, 7                  // CMP r/m, imm
    je .xa_done

.xa_chk_ops:
    // Inspect op0
    lea r15, [rbx + x86t.X86Insn.operands]
    movzx eax, byte [r15 + x86t.X86Operand.kind]
    cmp eax, x86t.OP_MEM
    je .xa_op0_mem
    cmp eax, x86t.OP_REG
    jne .xa_done

    // op0 is OP_REG: map RC_GP / RC_GP_HI -> bit 0..15, or RC_XMM/YMM/ZMM -> def_vec
    movzx ecx, byte [r15 + x86t.X86Operand.reg_class]
    movzx r8d, byte [r15 + x86t.X86Operand.reg_id]
    cmp ecx, x86t.RC_XMM
    je .xa_op0_vec
    cmp ecx, x86t.RC_YMM
    je .xa_op0_vec
    cmp ecx, x86t.RC_ZMM
    je .xa_op0_vec
    cmp ecx, x86t.RC_GP
    je .xa_op0_gp
    cmp ecx, x86t.RC_GP_HI
    jne .xa_done
    sub r8d, 4
.xa_op0_gp:
    cmp r8d, 16
    jae .xa_done
    jmp .xa_op0_gp_cont

.xa_op0_vec:
    cmp r8d, 32
    jae .xa_done
    mov eax, 1
    mov ecx, r8d
    shl rax, cl
    mov qword [r13 + SliceInsnInfo.def_vec], rax
    // 3+ operand VEX/EVEX or shuffle (op_count >= 3): pure def on op0
    cmp r14d, 3
    jae .xa_scan_src
    // Check 2-op zeroing idioms: MAP_0F pxor (0xEF), xorps/pd (0x57), psub* (0xF8..0xFB)
    movzx r9d, byte [rbx + x86t.X86Insn.opcode_map]
    cmp r9d, x86t.MAP_0F
    jne .xa_vec_rmw
    movzx r9d, byte [rbx + x86t.X86Insn.opcode]
    cmp r9d, 0xEF
    je .xa_vchk_zero
    cmp r9d, 0x57
    je .xa_vchk_zero
    cmp r9d, 0xF8
    jb .xa_vchk_pure
    cmp r9d, 0xFB
    jbe .xa_vchk_zero
    jmp .xa_vchk_pure
.xa_vchk_zero:
    lea r10, [rbx + x86t.X86Insn.operands + x86t.X86Operand.SIZE]
    cmp byte [r10 + x86t.X86Operand.kind], x86t.OP_REG
    jne .xa_vec_rmw
    cmp byte [r10 + x86t.X86Operand.reg_id], r8b
    je .xa_done                 // pxor xmm, xmm -> pure def, zero use!
    jmp .xa_vec_rmw
.xa_vchk_pure:
    // Pure-write 2-op SSE moves/loads/converts: 0x10, 0x28, 0x6E, 0x6F, 0x7E, 0xD6, 0x70, 0x5B, 0xE6, 0x2A, 0x2C, 0x2D
    cmp r9d, 0x10
    je .xa_scan_src
    cmp r9d, 0x28
    je .xa_scan_src
    cmp r9d, 0x6E
    je .xa_scan_src
    cmp r9d, 0x6F
    je .xa_scan_src
    cmp r9d, 0x7E
    je .xa_scan_src
    cmp r9d, 0xD6
    je .xa_scan_src
    cmp r9d, 0x70
    je .xa_scan_src
    cmp r9d, 0x5B
    je .xa_scan_src
    cmp r9d, 0xE6
    je .xa_scan_src
    cmp r9d, 0x2A
    je .xa_scan_src
    cmp r9d, 0x2C
    je .xa_scan_src
    cmp r9d, 0x2D
    je .xa_scan_src
.xa_vec_rmw:
    or qword [r13 + SliceInsnInfo.use_vec], rax
    jmp .xa_scan_src

.xa_op0_gp_cont:

    // Check PUSH / POP (1-op with mem_rw != 0)
    cmp r14d, 1
    jne .xa_reg_multi
    movzx eax, byte [rbx + x86t.X86Insn.mem_rw]
    test eax, x86t.ACC_WRITE
    jnz .xa_is_push
    test eax, x86t.ACC_READ
    jnz .xa_is_pop
    // Unary RMW (neg/not/inc/dec)
    mov eax, 1
    mov ecx, r8d
    shl rax, cl
    mov qword [r13 + SliceInsnInfo.def_regs], rax
    mov qword [r13 + SliceInsnInfo.use_regs], rax
    jmp .xa_done

.xa_is_push:
    mov eax, 1
    mov ecx, r8d
    shl rax, cl
    mov qword [r13 + SliceInsnInfo.use_regs], rax
    mov rax, qword [r12 + ct.KtrRegSnapX64.gp + 4*8]
    sub rax, 8
    mov qword [r13 + SliceInsnInfo.mem_write_ea], rax
    mov dword [r13 + SliceInsnInfo.mem_write_len], 8
    jmp .xa_done

.xa_is_pop:
    mov eax, 1
    mov ecx, r8d
    shl rax, cl
    mov qword [r13 + SliceInsnInfo.def_regs], rax
    mov rax, qword [r12 + ct.KtrRegSnapX64.gp + 4*8]
    mov qword [r13 + SliceInsnInfo.mem_read_ea], rax
    mov dword [r13 + SliceInsnInfo.mem_read_len], 8
    jmp .xa_done

.xa_reg_multi:
    // op0 is def_regs
    mov eax, 1
    mov ecx, r8d
    shl rax, cl
    mov qword [r13 + SliceInsnInfo.def_regs], rax

    // Check if zeroing idiom: xor r, r or sub r, r (MAP_1B 0x31/0x33/0x29/0x2B)
    movzx r9d, byte [rbx + x86t.X86Insn.opcode_map]
    test r9d, r9d
    jnz .xa_chk_pure_0f
    movzx r9d, byte [rbx + x86t.X86Insn.opcode]
    cmp r9d, 0x31
    je .xa_chk_zero
    cmp r9d, 0x33
    je .xa_chk_zero
    cmp r9d, 0x29
    je .xa_chk_zero
    cmp r9d, 0x2B
    jne .xa_chk_pure_1b
.xa_chk_zero:
    lea r10, [rbx + x86t.X86Insn.operands + x86t.X86Operand.SIZE]
    cmp byte [r10 + x86t.X86Operand.kind], x86t.OP_REG
    jne .xa_add_op0_use
    cmp byte [r10 + x86t.X86Operand.reg_id], r8b
    je .xa_done                 // xor r, r -> pure def, zero use!
    jmp .xa_add_op0_use

.xa_chk_pure_1b:
    // Pure write (op0 NOT read): MOV (88..8B, B0..BF, C6, C7), LEA (8D), 3-op IMUL (69, 6B)
    cmp r9d, 0x88
    jb .xa_not_88
    cmp r9d, 0x8B
    jbe .xa_scan_src
.xa_not_88:
    cmp r9d, 0x8D
    je .xa_scan_src
    cmp r9d, 0xB0
    jb .xa_not_b0
    cmp r9d, 0xBF
    jbe .xa_scan_src
.xa_not_b0:
    cmp r9d, 0xC6
    je .xa_scan_src
    cmp r9d, 0xC7
    je .xa_scan_src
    cmp r9d, 0x69
    je .xa_scan_src
    cmp r9d, 0x6B
    je .xa_scan_src
    jmp .xa_add_op0_use

.xa_chk_pure_0f:
    cmp r9d, x86t.MAP_0F
    jne .xa_add_op0_use
    movzx r9d, byte [rbx + x86t.X86Insn.opcode]
    cmp r9d, 0x7E               // movd/movq r32/r64, xmm
    je .xa_scan_src
    cmp r9d, 0xB6               // movzx
    je .xa_scan_src
    cmp r9d, 0xB7
    je .xa_scan_src
    cmp r9d, 0xBE               // movsx
    je .xa_scan_src
    cmp r9d, 0xBF
    je .xa_scan_src

.xa_add_op0_use:
    // Read-modify-write: op0 is also read
    or qword [r13 + SliceInsnInfo.use_regs], rax

.xa_scan_src:
    // Scan source operands 1 .. op_count-1
    mov r9d, 1
.xa_src_lp:
    cmp r9d, r14d
    jae .xa_done
    imul r10, r9, x86t.X86Operand.SIZE
    lea r15, [rbx + x86t.X86Insn.operands + r10]
    movzx eax, byte [r15 + x86t.X86Operand.kind]
    cmp eax, x86t.OP_REG
    je .xa_src_reg
    cmp eax, x86t.OP_MEM
    je .xa_src_mem
    jmp .xa_src_nx

.xa_src_reg:
    movzx ecx, byte [r15 + x86t.X86Operand.reg_class]
    movzx r8d, byte [r15 + x86t.X86Operand.reg_id]
    cmp ecx, x86t.RC_XMM
    je .xa_svec_ok
    cmp ecx, x86t.RC_YMM
    je .xa_svec_ok
    cmp ecx, x86t.RC_ZMM
    je .xa_svec_ok
    cmp ecx, x86t.RC_GP
    je .xa_sreg_ok
    cmp ecx, x86t.RC_GP_HI
    jne .xa_src_nx
    sub r8d, 4
.xa_sreg_ok:
    cmp r8d, 16
    jae .xa_src_nx
    mov eax, 1
    mov ecx, r8d
    shl rax, cl
    or qword [r13 + SliceInsnInfo.use_regs], rax
    jmp .xa_src_nx
.xa_svec_ok:
    cmp r8d, 32
    jae .xa_src_nx
    mov eax, 1
    mov ecx, r8d
    shl rax, cl
    or qword [r13 + SliceInsnInfo.use_vec], rax
    jmp .xa_src_nx

.xa_src_mem:
    // LEA (MEM_NO_SZ) only reads address base & index registers, NOT memory
    test byte [r15 + x86t.X86Operand.mem_flags], x86t.MEM_NO_SZ
    jnz .xa_lea_regs
    // Real memory load: compute EA
    mov rdi, r15
    lea rsi, [r12 + ct.KtrRegSnapX64.gp]
    call x86_calc_mem_ea
    mov qword [r13 + SliceInsnInfo.mem_read_ea], rax
    movzx eax, byte [r15 + x86t.X86Operand.size]
    test eax, eax
    jnz .xa_mrl_ok
    movzx eax, byte [rbx + x86t.X86Insn.mem_size]
.xa_mrl_ok:
    mov dword [r13 + SliceInsnInfo.mem_read_len], eax
    jmp .xa_src_nx

.xa_lea_regs:
    movzx r8d, byte [r15 + x86t.X86Operand.mem_base]
    cmp r8d, 16
    jae .xa_lea_idx
    cmp r8d, 4                  // skip RSP in LEA unless needed
    je .xa_lea_idx
    mov eax, 1
    mov ecx, r8d
    shl rax, cl
    or qword [r13 + SliceInsnInfo.use_regs], rax
.xa_lea_idx:
    movzx r8d, byte [r15 + x86t.X86Operand.mem_index]
    cmp r8d, 16
    jae .xa_src_nx
    mov eax, 1
    mov ecx, r8d
    shl rax, cl
    or qword [r13 + SliceInsnInfo.use_regs], rax

.xa_src_nx:
    inc r9d
    jmp .xa_src_lp

.xa_op0_mem:
    // Memory destination (store or RMW memory op)
    test byte [rbx + x86t.X86Insn.mem_rw], x86t.ACC_WRITE
    jz .xa_done
    mov rdi, r15
    lea rsi, [r12 + ct.KtrRegSnapX64.gp]
    call x86_calc_mem_ea
    mov qword [r13 + SliceInsnInfo.mem_write_ea], rax
    movzx ecx, byte [r15 + x86t.X86Operand.size]
    test ecx, ecx
    jnz .xa_mwl_ok
    movzx ecx, byte [rbx + x86t.X86Insn.mem_size]
.xa_mwl_ok:
    mov dword [r13 + SliceInsnInfo.mem_write_len], ecx
    // If also ACC_READ (e.g. add [mem], reg), record mem_read_ea too
    test byte [rbx + x86t.X86Insn.mem_rw], x86t.ACC_READ
    jz .xa_scan_src
    mov qword [r13 + SliceInsnInfo.mem_read_ea], rax
    mov dword [r13 + SliceInsnInfo.mem_read_len], ecx
    jmp .xa_scan_src

.xa_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// a64_analyze_insn(rdi=A64Insn*, rsi=KtrRegSnapA64*, rdx=SliceInsnInfo*)
a64_analyze_insn:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                // insn*
    mov r12, rsi                // snap*
    mov r13, rdx                // out*

    mov qword [r13 + SliceInsnInfo.def_regs], 0
    mov qword [r13 + SliceInsnInfo.use_regs], 0
    mov qword [r13 + SliceInsnInfo.mem_read_ea], 0
    mov qword [r13 + SliceInsnInfo.mem_write_ea], 0
    mov dword [r13 + SliceInsnInfo.mem_read_len], 0
    mov dword [r13 + SliceInsnInfo.mem_write_len], 0
    mov qword [r13 + SliceInsnInfo.def_vec], 0
    mov qword [r13 + SliceInsnInfo.use_vec], 0

    // Skip branches/syscalls/traps
    movzx eax, byte [rbx + a64t.A64Insn.cf_class]
    test eax, eax
    jnz .aa_done

    movzx r14d, byte [rbx + a64t.A64Insn.op_count]
    test r14d, r14d
    jz .aa_done

    movzx eax, byte [rbx + a64t.A64Insn.mem_rw]
    test eax, a64t.ACC_WRITE
    jnz .aa_store
    test eax, a64t.ACC_READ
    jnz .aa_load

    // ALU / move / shift / mul / adr / SIMD / FP / SVE: op0 is def, op1.. are uses
    lea r15, [rbx + a64t.A64Insn.operands]
    cmp byte [r15 + a64t.A64Operand.kind], a64t.OP_REG
    jne .aa_done
    movzx ecx, byte [r15 + a64t.A64Operand.reg_class]
    movzx r8d, byte [r15 + a64t.A64Operand.reg_id]
    cmp ecx, a64t.RC_B
    jb .aa_op0_gp
    cmp ecx, a64t.RC_Z
    jbe .aa_op0_vec
    cmp ecx, a64t.RC_P
    je .aa_op0_pred
    jmp .aa_done

.aa_op0_vec:
    cmp r8d, 32
    jae .aa_done
    mov eax, 1
    mov ecx, r8d
    shl rax, cl
    mov qword [r13 + SliceInsnInfo.def_vec], rax
    // Partial lane write (e.g. ins v0.s[i], w1) also reads op0
    cmp byte [r15 + a64t.A64Operand.lane], 0xFF
    je .aa_alu_uses
    or qword [r13 + SliceInsnInfo.use_vec], rax
    jmp .aa_alu_uses

.aa_op0_pred:
    cmp r8d, 16
    jae .aa_done
    mov eax, 1
    lea ecx, [r8d + 32]
    shl rax, cl
    mov qword [r13 + SliceInsnInfo.def_vec], rax
    jmp .aa_alu_uses

.aa_op0_gp:
    cmp ecx, a64t.RC_X
    je .aa_op0_zr
    cmp ecx, a64t.RC_W
    je .aa_op0_zr
    cmp ecx, a64t.RC_XSP
    je .aa_op0_sp
    cmp ecx, a64t.RC_WSP
    jne .aa_done
.aa_op0_sp:
    cmp r8d, 31
    ja .aa_done
    jmp .aa_op0_set
.aa_op0_zr:
    cmp r8d, 31
    jae .aa_done                // XZR/WZR write (e.g. cmp/tst alias) -> no def!
.aa_op0_set:
    mov eax, 1
    mov ecx, r8d
    shl rax, cl
    mov qword [r13 + SliceInsnInfo.def_regs], rax

    // Check MOVK ((raw >> 23) & 0x3F == 0x25 and bits 30:29 == 3): also reads op0
    mov eax, dword [rbx + a64t.A64Insn.raw]
    mov ecx, eax
    shr ecx, 23
    and ecx, 0x3F
    cmp ecx, 0x25
    jne .aa_alu_uses
    shr eax, 29
    and eax, 3
    cmp eax, 3
    jne .aa_alu_uses
    mov rax, qword [r13 + SliceInsnInfo.def_regs]
    or qword [r13 + SliceInsnInfo.use_regs], rax

.aa_alu_uses:
    mov r9d, 1
.aa_use_lp:
    cmp r9d, r14d
    jae .aa_done
    imul r10, r9, a64t.A64Operand.SIZE
    lea r15, [rbx + a64t.A64Insn.operands + r10]
    cmp byte [r15 + a64t.A64Operand.kind], a64t.OP_REG
    jne .aa_use_nx
    movzx ecx, byte [r15 + a64t.A64Operand.reg_class]
    movzx r8d, byte [r15 + a64t.A64Operand.reg_id]
    cmp ecx, a64t.RC_B
    jb .aa_u_gp
    cmp ecx, a64t.RC_Z
    jbe .aa_u_vec
    cmp ecx, a64t.RC_P
    je .aa_u_pred
    jmp .aa_use_nx
.aa_u_vec:
    cmp r8d, 32
    jae .aa_use_nx
    mov eax, 1
    mov ecx, r8d
    shl rax, cl
    or qword [r13 + SliceInsnInfo.use_vec], rax
    jmp .aa_use_nx
.aa_u_pred:
    cmp r8d, 16
    jae .aa_use_nx
    mov eax, 1
    lea ecx, [r8d + 32]
    shl rax, cl
    or qword [r13 + SliceInsnInfo.use_vec], rax
    jmp .aa_use_nx
.aa_u_gp:
    cmp ecx, a64t.RC_X
    je .aa_u_zr
    cmp ecx, a64t.RC_W
    je .aa_u_zr
    cmp ecx, a64t.RC_XSP
    je .aa_u_sp
    cmp ecx, a64t.RC_WSP
    jne .aa_use_nx
.aa_u_sp:
    cmp r8d, 31
    jae .aa_use_nx              // don't pull SP into data slice unless SP is tracked
    jmp .aa_u_set
.aa_u_zr:
    cmp r8d, 31
    jae .aa_use_nx
.aa_u_set:
    mov eax, 1
    mov ecx, r8d
    shl rax, cl
    or qword [r13 + SliceInsnInfo.use_regs], rax
.aa_use_nx:
    inc r9d
    jmp .aa_use_lp

.aa_store:
    // Store: GP & VEC OP_REG operands are stored value uses; OP_MEM is write EA
    xor r9d, r9d
.aa_st_lp:
    cmp r9d, r14d
    jae .aa_done
    imul r10, r9, a64t.A64Operand.SIZE
    lea r15, [rbx + a64t.A64Insn.operands + r10]
    movzx eax, byte [r15 + a64t.A64Operand.kind]
    cmp eax, a64t.OP_MEM
    je .aa_st_mem
    cmp eax, a64t.OP_REG
    jne .aa_st_nx
    movzx ecx, byte [r15 + a64t.A64Operand.reg_class]
    movzx r8d, byte [r15 + a64t.A64Operand.reg_id]
    cmp ecx, a64t.RC_B
    jb .aa_st_gp
    cmp ecx, a64t.RC_Z
    jbe .aa_st_vec
    cmp ecx, a64t.RC_P
    je .aa_st_pred
    jmp .aa_st_nx
.aa_st_vec:
    cmp r8d, 32
    jae .aa_st_nx
    mov eax, 1
    mov ecx, r8d
    shl rax, cl
    or qword [r13 + SliceInsnInfo.use_vec], rax
    jmp .aa_st_nx
.aa_st_pred:
    cmp r8d, 16
    jae .aa_st_nx
    mov eax, 1
    lea ecx, [r8d + 32]
    shl rax, cl
    or qword [r13 + SliceInsnInfo.use_vec], rax
    jmp .aa_st_nx
.aa_st_gp:
    cmp ecx, a64t.RC_X
    je .aa_st_r
    cmp ecx, a64t.RC_W
    jne .aa_st_nx
.aa_st_r:
    cmp r8d, 31
    jae .aa_st_nx
    mov eax, 1
    mov ecx, r8d
    shl rax, cl
    or qword [r13 + SliceInsnInfo.use_regs], rax
    jmp .aa_st_nx
.aa_st_mem:
    mov rdi, r15
    mov rsi, r12
    call a64_calc_mem_ea
    mov qword [r13 + SliceInsnInfo.mem_write_ea], rax
    movzx eax, byte [rbx + a64t.A64Insn.mem_size]
    mov dword [r13 + SliceInsnInfo.mem_write_len], eax
.aa_st_nx:
    inc r9d
    jmp .aa_st_lp

.aa_load:
    // Load: GP & VEC OP_REG operands are defs; OP_MEM is read EA
    xor r9d, r9d
.aa_ld_lp:
    cmp r9d, r14d
    jae .aa_done
    imul r10, r9, a64t.A64Operand.SIZE
    lea r15, [rbx + a64t.A64Insn.operands + r10]
    movzx eax, byte [r15 + a64t.A64Operand.kind]
    cmp eax, a64t.OP_MEM
    je .aa_ld_mem
    cmp eax, a64t.OP_REG
    jne .aa_ld_nx
    movzx ecx, byte [r15 + a64t.A64Operand.reg_class]
    movzx r8d, byte [r15 + a64t.A64Operand.reg_id]
    cmp ecx, a64t.RC_B
    jb .aa_ld_gp
    cmp ecx, a64t.RC_Z
    jbe .aa_ld_vec
    cmp ecx, a64t.RC_P
    je .aa_ld_pred
    jmp .aa_ld_nx
.aa_ld_vec:
    cmp r8d, 32
    jae .aa_ld_nx
    mov eax, 1
    mov ecx, r8d
    shl rax, cl
    or qword [r13 + SliceInsnInfo.def_vec], rax
    jmp .aa_ld_nx
.aa_ld_pred:
    cmp r8d, 16
    jae .aa_ld_nx
    mov eax, 1
    lea ecx, [r8d + 32]
    shl rax, cl
    or qword [r13 + SliceInsnInfo.def_vec], rax
    jmp .aa_ld_nx
.aa_ld_gp:
    cmp ecx, a64t.RC_X
    je .aa_ld_r
    cmp ecx, a64t.RC_W
    jne .aa_ld_nx
.aa_ld_r:
    cmp r8d, 31
    jae .aa_ld_nx
    mov eax, 1
    mov ecx, r8d
    shl rax, cl
    or qword [r13 + SliceInsnInfo.def_regs], rax
    jmp .aa_ld_nx
.aa_ld_mem:
    mov rdi, r15
    mov rsi, r12
    call a64_calc_mem_ea
    mov qword [r13 + SliceInsnInfo.mem_read_ea], rax
    movzx eax, byte [rbx + a64t.A64Insn.mem_size]
    mov dword [r13 + SliceInsnInfo.mem_read_len], eax
.aa_ld_nx:
    inc r9d
    jmp .aa_ld_lp

.aa_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ============================================================================
// diff_slice_trace(rdi=SliceSideIn*, rsi=SliceTraceOut*) -> rax=0_ok_or_-1
// Parses KTR chunks (REG_IMAGE, CODE, BLOB "KDRD") and computes backward dynamic
// data-dependence slice from (start_step, seed_regs).
// ============================================================================
diff_slice_trace:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 1160
    // Stack layout:
    //   [rsp+0..511]    mem_set: SliceMemItem[32] (32 * 16 = 512B)
    //   [rsp+512..767]  decoded insn buffer (256B: X86Insn 192B or A64Insn 256B)
    //   [rsp+768..799]  decode ctx (32B: X86DecodeCtx or A64DecodeCtx)
    //   [rsp+800..855]  SliceInsnInfo (56B)
    //   [rsp+856]       vec_set (u64)
    //   [rsp+864]       vdelta_cnt (u64)
    //   [rsp+872]       vdelta_cur (i64)
    //   [rsp+880]       start_step_lim (u64)
    //   [rsp+920]       in_ptr (SliceSideIn*)
    //   [rsp+928]       out_ptr (SliceTraceOut*)
    //   [rsp+936]       work_ptr (SliceWork*)
    //   [rsp+944]       snap_cnt (u64)
    //   [rsp+952]       delta_cnt (u64)
    //   [rsp+960]       reg_set (u64)
    //   [rsp+968]       mem_cnt (u32)
    //   [rsp+972]       node_cnt (u32)
    //   [rsp+976]       cur_step (i64)
    //   [rsp+984]       base_sp (u64)
    //   [rsp+992]       img_org (u64)
    //   [rsp+1000]      img_size (u64)
    //   [rsp+1008]      has_code (u32)
    //   [rsp+1012]      has_deltas (u32)
    //   [rsp+1016]      cur_off (u64)
    //   [rsp+1024]      chunk_end (u64)
    //   [rsp+1032]      sub_rem (u32)
    //   [rsp+1040]      deltas_sorted (u32, 1 while SliceWork.deltas is monotonic non-decreasing)
    //   [rsp+1048]      prev_delta_step (u64)
    //   [rsp+1056]      delta_cur (u64, backward cursor in SliceWork.deltas when sorted)
    //   [rsp+1064]      step_delta_lo (u64)
    //   [rsp+1072]      step_delta_hi (u64)

    mov qword [rsp + 920], rdi
    mov qword [rsp + 928], rsi
    mov rbx, qword [rdi + dt.SliceSideIn.work]
    mov qword [rsp + 936], rbx

    // Zero SliceTraceOut
    mov rdi, rsi
    mov esi, dt.SliceTraceOut.SIZE
    call mem.zero

    // Zero code_ptrs and cur_vec arrays in SliceWork
    lea rdi, [rbx + dt.SliceWork.code_ptrs]
    mov esi, dt.SLICE_MAX_STEPS * 8
    call mem.zero
    lea rdi, [rbx + dt.SliceWork.cur_vec]
    mov esi, 32 * 16
    call mem.zero

    mov qword [rsp + 856], 0    // vec_set
    mov qword [rsp + 864], 0    // vdelta_cnt
    mov qword [rsp + 872], -1   // vdelta_cur
    mov r12, qword [rsp + 920]
    mov rax, qword [r12 + dt.SliceSideIn.start_step]
    mov qword [rsp + 880], rax  // start_step_lim
    mov qword [rsp + 944], 0    // snap_cnt
    mov qword [rsp + 952], 0    // delta_cnt
    mov dword [rsp + 968], 0    // mem_cnt
    mov dword [rsp + 972], 0    // node_cnt
    mov qword [rsp + 984], 0    // base_sp
    mov dword [rsp + 1008], 0   // has_code
    mov dword [rsp + 1012], 0   // has_deltas
    mov dword [rsp + 1040], 1   // deltas_sorted = 1
    mov qword [rsp + 1048], 0   // prev_delta_step = 0

    // Image org/size from DefoggerView
    mov r12, qword [rsp + 920]
    mov r13, qword [r12 + dt.SliceSideIn.dfg_view]
    mov rcx, qword [r13 + sidecar.DefoggerView.image_org]
    add rcx, qword [r12 + dt.SliceSideIn.load_bias]
    mov qword [rsp + 992], rcx
    mov rcx, qword [r13 + sidecar.DefoggerView.image_size]
    mov qword [rsp + 1000], rcx

    // ---- Pass 1: Scan KTR v1 file chunks ----
    mov r14, qword [r12 + dt.SliceSideIn.ktr_buf]
    mov r15, qword [r12 + dt.SliceSideIn.ktr_len]
    cmp r15, kfmt.KtrFileHeader.SIZE
    jb .sl_err
    cmp dword [r14 + kfmt.KtrFileHeader.magic], kfmt.KTR_FILE_MAGIC
    jne .sl_err

    mov qword [rsp + 1016], kfmt.KtrFileHeader.SIZE
.p1_chunk_lp:
    mov rcx, qword [rsp + 1016]
    lea rax, [rcx + kfmt.KtrChunkHeader.SIZE]
    cmp rax, r15
    ja .p1_done
    lea rbp, [r14 + rcx]        // KtrChunkHeader*
    cmp dword [rbp + kfmt.KtrChunkHeader.magic], kfmt.KTR_CHUNK_MAGIC
    jne .p1_done
    mov rax, qword [rbp + kfmt.KtrChunkHeader.stored_bytes]
    lea rdx, [rax + 7]
    and rdx, -8
    add rdx, kfmt.KtrChunkHeader.SIZE + kfmt.KtrChunkTrailer.SIZE
    add rdx, rcx
    cmp rdx, r15
    ja .p1_done
    mov qword [rsp + 1016], rdx // next chunk offset

    lea r8, [rbp + kfmt.KtrChunkHeader.SIZE] // payload_ptr
    lea r9, [r8 + rax]                       // payload_end
    movzx eax, word [rbp + kfmt.KtrChunkHeader.kind]

    cmp eax, kfmt.KTR_CHUNK_REG_IMAGE
    je .p1_reg_chunk
    cmp eax, kfmt.KTR_CHUNK_CODE
    je .p1_code_chunk
    cmp eax, kfmt.KTR_CHUNK_BLOB
    je .p1_blob_chunk
    jmp .p1_chunk_lp

.p1_reg_chunk:
    mov r12, qword [rsp + 920]
    mov ecx, dword [r12 + dt.SliceSideIn.arch]
    test ecx, ecx
    jnz .p1_reg_a64
    // x86-64: KtrRegSnapX64 (416B)
.p1_rx64_lp:
    lea rax, [r8 + ct.KtrRegSnapX64.SIZE]
    cmp rax, r9
    ja .p1_chunk_lp
    cmp dword [r8 + ct.KtrRegSnapX64.magic], ct.KTR_REG_X64_MAGIC
    jne .p1_chunk_lp
    mov rcx, qword [rsp + 944]
    cmp rcx, dt.SLICE_MAX_STEPS
    jae .p1_chunk_lp
    test rcx, rcx
    jnz .p1_rx64_st
    mov rax, qword [r8 + ct.KtrRegSnapX64.gp + 4*8]
    mov qword [rsp + 984], rax
.p1_rx64_st:
    lea rdx, [rbx + dt.SliceWork.snap_ptrs]
    mov qword [rdx + rcx*8], r8
    inc qword [rsp + 944]
    add r8, ct.KtrRegSnapX64.SIZE
    jmp .p1_rx64_lp

.p1_reg_a64:
    // AArch64: KtrRegSnapA64 (280B)
.p1_ra64_lp:
    lea rax, [r8 + dt.KtrRegSnapA64.SIZE]
    cmp rax, r9
    ja .p1_chunk_lp
    cmp dword [r8 + dt.KtrRegSnapA64.magic], dt.KTR_REG_A64_MAGIC
    jne .p1_chunk_lp
    mov rcx, qword [rsp + 944]
    cmp rcx, dt.SLICE_MAX_STEPS
    jae .p1_chunk_lp
    test rcx, rcx
    jnz .p1_ra64_st
    mov rax, qword [r8 + dt.KtrRegSnapA64.sp]
    mov qword [rsp + 984], rax
.p1_ra64_st:
    lea rdx, [rbx + dt.SliceWork.snap_ptrs]
    mov qword [rdx + rcx*8], r8
    inc qword [rsp + 944]
    add r8, dt.KtrRegSnapA64.SIZE
    jmp .p1_ra64_lp

.p1_code_chunk:
    mov dword [rsp + 1008], 1
.p1_code_lp:
    lea rax, [r8 + dt.KtrStepCode.SIZE]
    cmp rax, r9
    ja .p1_chunk_lp
    mov rcx, qword [r8 + dt.KtrStepCode.step_idx]
    cmp rcx, dt.SLICE_MAX_STEPS
    jae .p1_code_nx
    lea rdx, [rbx + dt.SliceWork.code_ptrs]
    mov qword [rdx + rcx*8], r8
.p1_code_nx:
    add r8, dt.KtrStepCode.SIZE
    jmp .p1_code_lp

.p1_blob_chunk:
    lea rax, [r8 + rsc.KdbrDeltaChunkHdr.SIZE]
    cmp rax, r9
    ja .p1_chunk_lp
    cmp dword [r8 + rsc.KdbrDeltaChunkHdr.magic], rsc.KDBR_DELTA_MAGIC
    jne .p1_chunk_lp
    mov dword [rsp + 1012], 1
    movzx eax, word [r8 + rsc.KdbrDeltaChunkHdr.version]
    mov qword [rsp + 1144], rax             // blob_ver (1 or 2)
    mov rax, qword [r8 + rsc.KdbrDeltaChunkHdr.first_step]
    mov qword [rsp + 1152], rax             // cur_step_idx
    mov r10d, dword [r8 + rsc.KdbrDeltaChunkHdr.step_count]
    add r8, rsc.KdbrDeltaChunkHdr.SIZE
.p1_dstep_lp:
    test r10d, r10d
    jz .p1_chunk_lp
    // Decode step header via shared version-tagged replay/delta_codec.asm (v2 + legacy v1)
    mov rdi, r8
    mov rsi, r9
    mov rdx, qword [rsp + 1144]
    mov rcx, qword [rsp + 1152]
    lea r8, [rsp + 1080]                    // KdbrDecStep*
    push r9
    push r10
    call dcod.decode_step_header
    pop r10
    pop r9
    test rax, rax
    jz .p1_chunk_lp
    mov r8, rax                             // body_ptr
    mov r11, qword [rsp + 1080 + dcod.KdbrDecStep.step_idx]
    mov ecx, dword [rsp + 1080 + dcod.KdbrDecStep.delta_count]
.p1_dsub_lp:
    test ecx, ecx
    jz .p1_dstep_nx
    push rcx
    push r9
    push r10
    push r11
    mov rdi, r8
    mov rsi, r9
    mov rdx, qword [rsp + 1144 + 32]
    lea rcx, [rsp + 1112 + 32]              // KdbrDecDelta*
    call dcod.decode_delta
    pop r11
    pop r10
    pop r9
    pop rcx
    test rax, rax
    jz .p1_chunk_lp
    mov rbp, rax                            // next_delta_ptr
    mov edx, dword [rsp + 1112 + dcod.KdbrDecDelta.kind]
    mov r8,  qword [rsp + 1112 + dcod.KdbrDecDelta.payload_ptr]
    mov eax, dword [rsp + 1112 + dcod.KdbrDecDelta.payload_bytes]

    cmp edx, rsc.DELTA_MEM
    je .p1_rec_dmem
    cmp edx, rsc.DELTA_MEM_UNKNOWN
    je .p1_rec_dunk
    cmp edx, rsc.DELTA_A64_VREG
    je .p1_rec_dvreg
    cmp edx, rsc.DELTA_A64_ZREG
    je .p1_rec_dzreg
    jmp .p1_dsub_nx

.p1_rec_dvreg:
    cmp eax, rsc.KdbrDeltaA64Vreg.SIZE
    jb .p1_dsub_nx
    cmp r11, qword [rsp + 880]
    ja .p1_dsub_nx
    mov edx, dword [r8 + rsc.KdbrDeltaA64Vreg.reg_idx]
    cmp edx, 32
    jae .p1_dsub_nx
    mov r12, qword [r8 + rsc.KdbrDeltaA64Vreg.xor_lo]
    mov rax, qword [r8 + rsc.KdbrDeltaA64Vreg.xor_hi]
    // Apply XOR to work.cur_vec[reg_idx]
    mov edi, edx
    shl edi, 4
    xor qword [rbx + dt.SliceWork.cur_vec + rdi + 0], r12
    xor qword [rbx + dt.SliceWork.cur_vec + rdi + 8], rax
    // Record in work.vec_deltas
    mov rsi, qword [rsp + 864]
    cmp rsi, dt.SLICE_MAX_DELTAS
    jae .p1_dsub_nx
    imul rsi, dt.SliceVecDelta.SIZE
    lea rdi, [rbx + dt.SliceWork.vec_deltas + rsi]
    mov qword [rdi + dt.SliceVecDelta.step], r11
    mov dword [rdi + dt.SliceVecDelta.reg_idx], edx
    mov dword [rdi + dt.SliceVecDelta.flags], 0
    mov qword [rdi + dt.SliceVecDelta.xor_lo], r12
    mov qword [rdi + dt.SliceVecDelta.xor_hi], rax
    inc qword [rsp + 864]
    jmp .p1_dsub_nx

.p1_rec_dzreg:
    cmp eax, rsc.KdbrDeltaA64ZregHdr.SIZE
    jb .p1_dsub_nx
    cmp r11, qword [rsp + 880]
    ja .p1_dsub_nx
    movzx edx, word [r8 + rsc.KdbrDeltaA64ZregHdr.reg_idx]
    cmp edx, 32
    jae .p1_dsub_nx
    movzx r12d, word [r8 + rsc.KdbrDeltaA64ZregHdr.offset]
    cmp r12d, 16
    jae .p1_dsub_nx             // only low 16B overlaps V0..V31
    movzx edi, word [r8 + rsc.KdbrDeltaA64ZregHdr.len]
    lea esi, [edi + rsc.KdbrDeltaA64ZregHdr.SIZE]
    cmp esi, eax
    ja .p1_dsub_nx
    // Extract overlapping XOR bytes into 16B buffer at [rsp+888..903]
    mov qword [rsp + 888], 0
    mov qword [rsp + 896], 0
    lea rsi, [r8 + rsc.KdbrDeltaA64ZregHdr.SIZE]
    xor eax, eax
.p1_dz_cp:
    cmp eax, edi
    jae .p1_dz_done
    lea r8d, [r12d + eax]
    cmp r8d, 16
    jae .p1_dz_done
    mov r13b, byte [rsi + rax]
    mov byte [rsp + 888 + r8], r13b
    inc eax
    jmp .p1_dz_cp
.p1_dz_done:
    mov r12, qword [rsp + 888]
    mov rax, qword [rsp + 896]
    mov rsi, r12
    or rsi, rax
    jz .p1_dsub_nx
    mov edi, edx
    shl edi, 4
    xor qword [rbx + dt.SliceWork.cur_vec + rdi + 0], r12
    xor qword [rbx + dt.SliceWork.cur_vec + rdi + 8], rax
    mov rsi, qword [rsp + 864]
    cmp rsi, dt.SLICE_MAX_DELTAS
    jae .p1_dsub_nx
    imul rsi, dt.SliceVecDelta.SIZE
    lea rdi, [rbx + dt.SliceWork.vec_deltas + rsi]
    mov qword [rdi + dt.SliceVecDelta.step], r11
    mov dword [rdi + dt.SliceVecDelta.reg_idx], edx
    mov dword [rdi + dt.SliceVecDelta.flags], 0
    mov qword [rdi + dt.SliceVecDelta.xor_lo], r12
    mov qword [rdi + dt.SliceVecDelta.xor_hi], rax
    inc qword [rsp + 864]
    jmp .p1_dsub_nx

.p1_rec_dmem:
    cmp eax, rsc.KdbrDeltaMemHdr.SIZE
    jb .p1_dsub_nx
    mov rdx, qword [rsp + 952]
    cmp rdx, dt.SLICE_MAX_DELTAS
    jae .p1_dsub_nx
    imul rdx, dt.SliceMemDelta.SIZE
    lea rdi, [rbx + dt.SliceWork.deltas + rdx]
    mov qword [rdi + dt.SliceMemDelta.step], r11
    mov rax, qword [r8 + rsc.KdbrDeltaMemHdr.addr]
    mov qword [rdi + dt.SliceMemDelta.addr], rax
    mov edx, dword [r8 + rsc.KdbrDeltaMemHdr.len]
    mov dword [rdi + dt.SliceMemDelta.len], edx
    mov dword [rdi + dt.SliceMemDelta.flags], 0
    // Read up to 8 bytes of new_bytes at [r8 + 16 + len] (0 if DMEM_ZERO_PAGE)
    mov qword [rdi + dt.SliceMemDelta.new_val], 0
    test dword [r8 + rsc.KdbrDeltaMemHdr.mem_flags], rsc.DMEM_ZERO_PAGE
    jnz .p1_dm_done
    cmp edx, 8
    jbe .p1_dm_cp
    mov edx, 8
.p1_dm_cp:
    mov eax, dword [r8 + rsc.KdbrDeltaMemHdr.len]
    lea rsi, [r8 + rsc.KdbrDeltaMemHdr.SIZE + rax]
    xor eax, eax
.p1_dm_blp:
    cmp eax, edx
    jae .p1_dm_done
    movzx r12d, byte [rsi + rax]
    mov byte [rdi + dt.SliceMemDelta.new_val + rax], r12b
    inc eax
    jmp .p1_dm_blp
.p1_dm_done:
    cmp r11, qword [rsp + 1048]
    jae .p1_dm_mono_ok
    mov dword [rsp + 1040], 0   // deltas_sorted = 0
.p1_dm_mono_ok:
    mov qword [rsp + 1048], r11 // prev_delta_step = r11
    inc qword [rsp + 952]
    jmp .p1_dsub_nx

.p1_rec_dunk:
    cmp eax, rsc.KdbrDeltaMemUnknown.SIZE
    jb .p1_dsub_nx
    mov rdx, qword [rsp + 952]
    cmp rdx, dt.SLICE_MAX_DELTAS
    jae .p1_dsub_nx
    imul rdx, dt.SliceMemDelta.SIZE
    lea rdi, [rbx + dt.SliceWork.deltas + rdx]
    mov qword [rdi + dt.SliceMemDelta.step], r11
    mov rax, qword [r8 + rsc.KdbrDeltaMemUnknown.addr]
    mov qword [rdi + dt.SliceMemDelta.addr], rax
    mov qword [rdi + dt.SliceMemDelta.new_val], 0
    mov rax, qword [r8 + rsc.KdbrDeltaMemUnknown.len]
    mov dword [rdi + dt.SliceMemDelta.len], eax
    mov dword [rdi + dt.SliceMemDelta.flags], 1 // unknown!
    cmp r11, qword [rsp + 1048]
    jae .p1_du_mono_ok
    mov dword [rsp + 1040], 0   // deltas_sorted = 0
.p1_du_mono_ok:
    mov qword [rsp + 1048], r11 // prev_delta_step = r11
    inc qword [rsp + 952]

.p1_dsub_nx:
    mov r8, rbp
    dec ecx
    jmp .p1_dsub_lp
.p1_dstep_nx:
    inc qword [rsp + 1152]
    dec r10d
    jmp .p1_dstep_lp

.p1_done:
    // Populate SliceTraceOut metadata
    mov rsi, qword [rsp + 928]
    lea rax, [rbx + dt.SliceWork.nodes]
    mov qword [rsi + dt.SliceTraceOut.nodes_ptr], rax
    mov eax, dword [rsp + 1008]
    mov dword [rsi + dt.SliceTraceOut.has_code], eax
    mov eax, dword [rsp + 1012]
    mov dword [rsi + dt.SliceTraceOut.has_deltas], eax
    mov rax, qword [rsp + 944]
    mov dword [rsi + dt.SliceTraceOut.total_steps], eax
    mov rax, qword [rsp + 984]
    mov qword [rsi + dt.SliceTraceOut.base_sp], rax

    // Require code chunks to decode operands
    cmp dword [rsp + 1008], 0
    je .sl_inc_nocode

    // ---- Pass 2: Backward Dynamic Data-Dependence Slice ----
    mov r12, qword [rsp + 920]
    mov rax, qword [r12 + dt.SliceSideIn.seed_regs]
    mov qword [rsp + 960], rax  // reg_set
    mov rax, qword [r12 + dt.SliceSideIn.start_step]
    cmp rax, qword [rsp + 944]
    jb .p2_start_ok
    mov rax, qword [rsp + 944]
    test rax, rax
    jz .sl_finish
    dec rax
.p2_start_ok:
    // Start at start_step - 1 (start_step is the state AT the anchor; instruction at t produces state t+1)
    dec rax
    mov qword [rsp + 976], rax  // cur_step
    mov rax, qword [rsp + 864]
    dec rax
    mov qword [rsp + 872], rax  // vdelta_cur = vdelta_cnt - 1
    mov rax, qword [rsp + 952]
    mov qword [rsp + 1056], rax // delta_cur = delta_cnt

.p2_loop:
    mov r14, qword [rsp + 976]  // r14 = t
    test r14, r14
    js .sl_finish
    // Stop if reg_set == 0, vec_set == 0, and mem_cnt == 0
    cmp qword [rsp + 960], 0
    jne .p2_active
    cmp qword [rsp + 856], 0
    jne .p2_active
    cmp dword [rsp + 968], 0
    je .sl_finish
.p2_active:
    // Check if any DELTA_MEM_UNKNOWN at step t overlaps tracked mem_set (or whole-mem unknown len==0)
    cmp dword [rsp + 968], 0
    je .p2_decode
    // Compute delta index range [step_delta_lo, step_delta_hi) for step r14:
    // O(1) amortized backward cursor when deltas_sorted != 0; full [0, delta_cnt) fallback otherwise.
    cmp dword [rsp + 1040], 0
    je .p2_delta_unsorted
    mov rcx, qword [rsp + 1056] // hi = delta_cur
.p2_dhi_lp:
    test rcx, rcx
    jz .p2_dhi_done
    lea rdx, [rcx - 1]
    imul rdx, dt.SliceMemDelta.SIZE
    cmp qword [rbx + dt.SliceWork.deltas + rdx + dt.SliceMemDelta.step], r14
    jbe .p2_dhi_done
    dec rcx
    jmp .p2_dhi_lp
.p2_dhi_done:
    mov rdx, rcx                // lo = hi
.p2_dlo_lp:
    test rdx, rdx
    jz .p2_dlo_done
    lea rax, [rdx - 1]
    imul rax, dt.SliceMemDelta.SIZE
    cmp qword [rbx + dt.SliceWork.deltas + rax + dt.SliceMemDelta.step], r14
    jne .p2_dlo_done
    dec rdx
    jmp .p2_dlo_lp
.p2_dlo_done:
    mov qword [rsp + 1056], rdx // delta_cur = lo
    mov qword [rsp + 1064], rdx // step_delta_lo = lo
    mov qword [rsp + 1072], rcx // step_delta_hi = hi
    mov rcx, rdx                // scan index = step_delta_lo
    jmp .p2_unk_lp
.p2_delta_unsorted:
    mov qword [rsp + 1064], 0
    mov rax, qword [rsp + 952]
    mov qword [rsp + 1072], rax
    xor ecx, ecx
.p2_unk_lp:
    cmp rcx, qword [rsp + 1072]
    jae .p2_decode
    imul rdx, rcx, dt.SliceMemDelta.SIZE
    lea r8, [rbx + dt.SliceWork.deltas + rdx]
    cmp qword [r8 + dt.SliceMemDelta.step], r14
    jne .p2_unk_nx
    test dword [r8 + dt.SliceMemDelta.flags], 1
    jz .p2_unk_nx
    // Unknown delta at step t! If len == 0 -> whole memory unknown!
    cmp dword [r8 + dt.SliceMemDelta.len], 0
    je .sl_inc_unkmem
    // Otherwise check overlap with mem_set[0..mem_cnt-1]
    mov rax, qword [r8 + dt.SliceMemDelta.addr]
    mov edx, dword [r8 + dt.SliceMemDelta.len]
    add rdx, rax                // [rax, rdx)
    xor r9d, r9d
.p2_unk_m:
    cmp r9d, dword [rsp + 968]
    jae .p2_unk_nx
    mov r10, r9
    shl r10, 4
    mov r11, qword [rsp + r10 + SliceMemItem.addr]
    mov ebp, dword [rsp + r10 + SliceMemItem.len]
    add rbp, r11                // [r11, rbp)
    cmp rax, rbp
    jae .p2_unk_mnx
    cmp r11, rdx
    jb .sl_inc_unkmem
.p2_unk_mnx:
    inc r9d
    jmp .p2_unk_m
.p2_unk_nx:
    inc rcx
    jmp .p2_unk_lp

.p2_decode:
    // Fetch snap[t] and code[t]
    lea rax, [rbx + dt.SliceWork.snap_ptrs]
    mov r15, qword [rax + r14*8] // snap[t]
    lea rax, [rbx + dt.SliceWork.code_ptrs]
    mov rbp, qword [rax + r14*8] // code[t]
    test rbp, rbp
    jz .sl_inc_nocode
    movzx eax, byte [rbp + dt.KtrStepCode.insn_len]
    test eax, eax
    jz .sl_inc_decode

    mov r12, qword [rsp + 920]
    cmp dword [r12 + dt.SliceSideIn.arch], dt.DIFF_ARCH_AARCH64
    je .p2_dec_a64

    // Decode x86-64 instruction at step t
    lea rcx, [rbp + dt.KtrStepCode.bytes]
    mov qword [rsp + 768 + x86t.X86DecodeCtx.bytes], rcx
    mov qword [rsp + 768 + x86t.X86DecodeCtx.avail], rax
    mov rax, qword [r15 + ct.KtrRegSnapX64.rip]
    mov qword [rsp + 768 + x86t.X86DecodeCtx.address], rax
    mov byte  [rsp + 768 + x86t.X86DecodeCtx.mode], 64
    mov byte  [rsp + 768 + x86t.X86DecodeCtx.flags], 0
    lea rdi, [rsp + 768]
    lea rsi, [rsp + 512]
    call x86d.x86_decode
    cmp byte [rsp + 512 + x86t.X86Insn.status], x86t.X86_OK
    jne .sl_inc_decode

    lea rdi, [rsp + 512]
    mov rsi, r15
    lea rdx, [rsp + 800]
    call x86_analyze_insn
    jmp .p2_check_deps

.p2_dec_a64:
    // Decode AArch64 instruction at step t
    lea rcx, [rbp + dt.KtrStepCode.bytes]
    mov qword [rsp + 768 + a64t.A64DecodeCtx.bytes], rcx
    mov qword [rsp + 768 + a64t.A64DecodeCtx.avail], rax
    mov rax, qword [r15 + dt.KtrRegSnapA64.pc]
    mov qword [rsp + 768 + a64t.A64DecodeCtx.address], rax
    mov qword [rsp + 768 + a64t.A64DecodeCtx.features], 0
    lea rdi, [rsp + 768]
    lea rsi, [rsp + 512]
    call a64d.a64_decode
    cmp byte [rsp + 512 + a64t.A64Insn.status], a64t.A64_OK
    jne .sl_inc_decode

    lea rdi, [rsp + 512]
    mov rsi, r15
    lea rdx, [rsp + 800]
    call a64_analyze_insn

.p2_check_deps:
    // ---- Case 1: Register def hits tracked reg_set? ----
    mov rax, qword [rsp + 800 + SliceInsnInfo.def_regs]
    and rax, qword [rsp + 960]
    test rax, rax
    jz .p2_check_vec_def

    // First matching reg bit in rax -> r8d
    bsf r8, rax

    // Update reg_set & vec_set: kill def_regs, add use_regs & use_vec
    mov rcx, qword [rsp + 800 + SliceInsnInfo.def_regs]
    not rcx
    and qword [rsp + 960], rcx
    mov rcx, qword [rsp + 800 + SliceInsnInfo.use_regs]
    or qword [rsp + 960], rcx
    mov rcx, qword [rsp + 800 + SliceInsnInfo.use_vec]
    or qword [rsp + 856], rcx

    // If this instruction read memory, add (mem_read_ea, mem_read_len) to mem_set
    cmp dword [rsp + 800 + SliceInsnInfo.mem_read_len], 0
    je .p2_emit_reg_node
    // Must have deltas to safely trace memory def-use!
    cmp dword [rsp + 1012], 0
    je .sl_inc_nodeltas
    mov ecx, dword [rsp + 968]
    cmp ecx, dt.SLICE_MAX_MEM
    jae .sl_inc_overflow
    mov edx, ecx
    shl rdx, 4
    mov rax, qword [rsp + 800 + SliceInsnInfo.mem_read_ea]
    mov qword [rsp + rdx + SliceMemItem.addr], rax
    mov eax, dword [rsp + 800 + SliceInsnInfo.mem_read_len]
    mov dword [rsp + rdx + SliceMemItem.len], eax
    inc dword [rsp + 968]

.p2_emit_reg_node:
    // Extract pre-step (snap[t]) and post-step (snap[t+1]) value of reg r8d
    lea rax, [rbx + dt.SliceWork.snap_ptrs]
    lea rcx, [r14 + 1]
    mov r9, qword [rax + rcx*8] // snap[t+1]
    mov r12, qword [rsp + 920]
    cmp dword [r12 + dt.SliceSideIn.arch], dt.DIFF_ARCH_AARCH64
    je .p2_rval_a64
    mov r10, qword [r9 + ct.KtrRegSnapX64.gp + r8*8]   // new_val
    mov r11, qword [r15 + ct.KtrRegSnapX64.gp + r8*8]  // old_val
    mov rbp, qword [r15 + ct.KtrRegSnapX64.rip]        // pc
    jmp .p2_norm_and_rec_reg
.p2_rval_a64:
    cmp r8d, 31
    je .p2_rval_a64_sp
    mov r10, qword [r9 + dt.KtrRegSnapA64.x + r8*8]
    mov r11, qword [r15 + dt.KtrRegSnapA64.x + r8*8]
    jmp .p2_rval_a64_pc
.p2_rval_a64_sp:
    mov r10, qword [r9 + dt.KtrRegSnapA64.sp]
    mov r11, qword [r15 + dt.KtrRegSnapA64.sp]
.p2_rval_a64_pc:
    mov rbp, qword [r15 + dt.KtrRegSnapA64.pc]

.p2_norm_and_rec_reg:
    // Normalize new_val (r10) and old_val (r11)
    mov rdi, r10
    mov rsi, qword [rsp + 984]
    mov rdx, qword [rsp + 992]
    mov rcx, qword [rsp + 1000]
    call aln.diff_norm_addr
    mov r10, rax
    mov rdi, r11
    mov rsi, qword [rsp + 984]
    mov rdx, qword [rsp + 992]
    mov rcx, qword [rsp + 1000]
    call aln.diff_norm_addr
    mov r11, rax

    mov edi, dt.SLICE_DEF_REG
    jmp .p2_record_node

.p2_check_vec_def:
    // ---- Case 1b: Vector/SIMD def hits tracked vec_set? ----
    mov rax, qword [rsp + 800 + SliceInsnInfo.def_vec]
    and rax, qword [rsp + 856]
    test rax, rax
    jz .p2_check_mem_def

    bsf r8, rax                 // matching vector reg index (0..31 = XMM/V/Z, 32..47 = P0..15)

    // Update vec_set & reg_set: kill def_vec, add use_vec & use_regs
    mov rcx, qword [rsp + 800 + SliceInsnInfo.def_vec]
    not rcx
    and qword [rsp + 856], rcx
    mov rcx, qword [rsp + 800 + SliceInsnInfo.use_vec]
    or qword [rsp + 856], rcx
    mov rcx, qword [rsp + 800 + SliceInsnInfo.use_regs]
    or qword [rsp + 960], rcx

    // If this vector instruction read memory, add (mem_read_ea, mem_read_len) to mem_set
    cmp dword [rsp + 800 + SliceInsnInfo.mem_read_len], 0
    je .p2_emit_vec_node
    cmp dword [rsp + 1012], 0
    je .sl_inc_nodeltas
    mov ecx, dword [rsp + 968]
    cmp ecx, dt.SLICE_MAX_MEM
    jae .sl_inc_overflow
    mov edx, ecx
    shl rdx, 4
    mov rax, qword [rsp + 800 + SliceInsnInfo.mem_read_ea]
    mov qword [rsp + rdx + SliceMemItem.addr], rax
    mov eax, dword [rsp + 800 + SliceInsnInfo.mem_read_len]
    mov dword [rsp + rdx + SliceMemItem.len], eax
    inc dword [rsp + 968]

.p2_emit_vec_node:
    // Extract canonical 128-bit digest: (hi == 0) ? lo : (lo ^ rol64(hi, 17))
    xor r10d, r10d              // post-step val
    xor r11d, r11d              // pre-step old_val
    mov r12, qword [rsp + 920]
    cmp dword [r12 + dt.SliceSideIn.arch], dt.DIFF_ARCH_AARCH64
    je .p2_vval_a64

    // x86-64: snap[t+1].xmm[r8] (post) and snap[t].xmm[r8] (pre)
    mov rbp, qword [r15 + ct.KtrRegSnapX64.rip]
    cmp r8d, 16
    jae .p2_vec_rec
    lea rax, [rbx + dt.SliceWork.snap_ptrs]
    lea rcx, [r14 + 1]
    mov r9, qword [rax + rcx*8] // snap[t+1]
    mov rdx, r8
    shl rdx, 4
    mov r10, qword [r9 + ct.KtrRegSnapX64.xmm + rdx + 0]
    mov rax, qword [r9 + ct.KtrRegSnapX64.xmm + rdx + 8]
    test rax, rax
    jz .p2_vx_pre
    rol rax, 17
    xor r10, rax
.p2_vx_pre:
    mov r11, qword [r15 + ct.KtrRegSnapX64.xmm + rdx + 0]
    mov rax, qword [r15 + ct.KtrRegSnapX64.xmm + rdx + 8]
    test rax, rax
    jz .p2_vec_rec
    rol rax, 17
    xor r11, rax
    jmp .p2_vec_rec

.p2_vval_a64:
    mov rbp, qword [r15 + dt.KtrRegSnapA64.pc]
    cmp r8d, 32
    jae .p2_vec_rec
    mov rdx, r8
    shl rdx, 4
    // Post-step value is currently in work.cur_vec[r8]
    mov r10, qword [rbx + dt.SliceWork.cur_vec + rdx + 0]
    mov rcx, qword [rbx + dt.SliceWork.cur_vec + rdx + 8]
    // Compute pre-step by XORing any vec_deltas at step == t+1 for reg_idx == r8
    mov r11, r10
    mov r9, rcx
    lea rsi, [r14 + 1]          // t + 1
    mov rax, qword [rsp + 872]  // vdelta_cur
.p2_va_pre_lp:
    test rax, rax
    js .p2_va_dig
    imul rdi, rax, dt.SliceVecDelta.SIZE
    lea rdi, [rbx + dt.SliceWork.vec_deltas + rdi]
    cmp qword [rdi + dt.SliceVecDelta.step], rsi
    jne .p2_va_dig
    cmp dword [rdi + dt.SliceVecDelta.reg_idx], r8d
    jne .p2_va_pre_nx
    xor r11, qword [rdi + dt.SliceVecDelta.xor_lo]
    xor r9,  qword [rdi + dt.SliceVecDelta.xor_hi]
.p2_va_pre_nx:
    dec rax
    jmp .p2_va_pre_lp
.p2_va_dig:
    test rcx, rcx
    jz .p2_va_dig_pre
    rol rcx, 17
    xor r10, rcx
.p2_va_dig_pre:
    test r9, r9
    jz .p2_vec_rec
    rol r9, 17
    xor r11, r9

.p2_vec_rec:
    mov edi, dt.SLICE_DEF_VEC
    jmp .p2_record_node

.p2_check_mem_def:
    // ---- Case 2: Memory write hits tracked mem_set? ----
    cmp dword [rsp + 968], 0
    je .p2_next
    // Check DELTA_MEM entries in [step_delta_lo, step_delta_hi) against mem_set
    mov r8, qword [rsp + 1064]  // delta scan index = step_delta_lo
.p2_md_lp:
    cmp r8, qword [rsp + 1072]
    jae .p2_next
    imul rdx, r8, dt.SliceMemDelta.SIZE
    lea r9, [rbx + dt.SliceWork.deltas + rdx]
    cmp qword [r9 + dt.SliceMemDelta.step], r14
    jne .p2_md_nx
    test dword [r9 + dt.SliceMemDelta.flags], 1
    jnz .p2_md_nx
    mov rax, qword [r9 + dt.SliceMemDelta.addr]
    mov edx, dword [r9 + dt.SliceMemDelta.len]
    add rdx, rax                // [rax, rdx)
    xor ecx, ecx                // mem_set index
.p2_ms_lp:
    cmp ecx, dword [rsp + 968]
    jae .p2_md_nx
    mov r10, rcx
    shl r10, 4
    mov r11, qword [rsp + r10 + SliceMemItem.addr]
    mov ebp, dword [rsp + r10 + SliceMemItem.len]
    add rbp, r11                // [r11, rbp)
    cmp rax, rbp
    jae .p2_ms_nx
    cmp r11, rdx
    jae .p2_ms_nx
    // Overlap found! Remove mem_set[ecx] by swapping with last entry
    mov eax, dword [rsp + 968]
    dec eax
    mov dword [rsp + 968], eax
    shl rax, 4
    mov r11, qword [rsp + rax + SliceMemItem.addr]
    mov qword [rsp + r10 + SliceMemItem.addr], r11
    mov ebp, dword [rsp + rax + SliceMemItem.len]
    mov dword [rsp + r10 + SliceMemItem.len], ebp

    // Add stored value use_regs & use_vec to reg_set & vec_set
    mov rax, qword [rsp + 800 + SliceInsnInfo.use_regs]
    or qword [rsp + 960], rax
    mov rax, qword [rsp + 800 + SliceInsnInfo.use_vec]
    or qword [rsp + 856], rax

    // Normalize written value from DELTA_MEM
    mov rdi, qword [r9 + dt.SliceMemDelta.new_val]
    mov rsi, qword [rsp + 984]
    mov rdx, qword [rsp + 992]
    mov rcx, qword [rsp + 1000]
    call aln.diff_norm_addr
    mov r10, rax
    xor r11d, r11d
    mov r12, qword [rsp + 920]
    cmp dword [r12 + dt.SliceSideIn.arch], dt.DIFF_ARCH_AARCH64
    je .p2_m_a64pc
    mov rbp, qword [r15 + ct.KtrRegSnapX64.rip]
    jmp .p2_m_rec
.p2_m_a64pc:
    mov rbp, qword [r15 + dt.KtrRegSnapA64.pc]
.p2_m_rec:
    mov edi, dt.SLICE_DEF_MEM
    jmp .p2_record_node

.p2_ms_nx:
    inc ecx
    jmp .p2_ms_lp
.p2_md_nx:
    inc r8
    jmp .p2_md_lp

.p2_record_node:
    // edi = kind, rbp = pc, r10 = val, r11 = old_val, r14 = step
    mov eax, dword [rsp + 972]
    cmp eax, dt.SLICE_MAX_NODES
    jae .sl_inc_overflow
    imul rcx, rax, dt.SliceNode.SIZE
    lea r8, [rbx + dt.SliceWork.nodes + rcx]
    mov qword [r8 + dt.SliceNode.step], r14
    mov qword [r8 + dt.SliceNode.pc], rbp
    mov qword [r8 + dt.SliceNode.val], r10
    mov qword [r8 + dt.SliceNode.old_val], r11
    mov dword [r8 + dt.SliceNode.kind], edi
    mov qword [r8 + dt.SliceNode.file_hash], 0
    mov qword [r8 + dt.SliceNode.sym_hash], 0
    mov qword [r8 + dt.SliceNode.sym_name_ptr], 0
    mov dword [r8 + dt.SliceNode.line], 0
    inc dword [rsp + 972]

    // Resolve DFGR provenance (file_hash, line, sym_hash, sym_name_ptr)
    push r8
    mov r12, qword [rsp + 928]  // shifted by +8 -> [rsp+928] is in_ptr
    mov r13, qword [r12 + dt.SliceSideIn.dfg_view]
    mov rdi, r13
    xor esi, esi
    mov rdx, rbp
    sub rdx, qword [r12 + dt.SliceSideIn.load_bias]
    call sidecar.addr_to_range
    pop r8
    test rax, rax
    jz .p2_res_sym
    mov ecx, dword [rax + sidecar.RNG_LINE]
    mov dword [r8 + dt.SliceNode.line], ecx
    mov edx, dword [rax + sidecar.RNG_FILE_ID]
    cmp edx, sidecar.DFG_NONE
    je .p2_res_sym
    cmp rdx, qword [r13 + sidecar.DefoggerView.files_cnt]
    jae .p2_res_sym
    imul rax, rdx, sidecar.DFG_FILE_SZ
    add rax, qword [r13 + sidecar.DefoggerView.files_ptr]
    mov esi, dword [rax + 0]
    push r8
    mov rdi, r13
    call sidecar.get_string
    test rax, rax
    jz .p2_fhash_pop
    mov rdi, rax
    call aln.diff_basename_hash
    pop r8
    mov qword [r8 + dt.SliceNode.file_hash], rax
    jmp .p2_res_sym
.p2_fhash_pop:
    pop r8

.p2_res_sym:
    push r8
    mov r12, qword [rsp + 928]
    mov r13, qword [r12 + dt.SliceSideIn.dfg_view]
    mov rdi, r13
    xor esi, esi
    mov rdx, rbp
    sub rdx, qword [r12 + dt.SliceSideIn.load_bias]
    call sidecar.find_sym_by_addr
    test rax, rax
    jz .p2_sym_pop
    mov esi, dword [rax + sidecar.SYM_NAME_STR]
    mov rdi, r13
    call sidecar.get_string
    test rax, rax
    jz .p2_sym_pop
    pop r8
    mov qword [r8 + dt.SliceNode.sym_name_ptr], rax
    push r8
    mov rdi, rax
    call aln.diff_fnv1a
    pop r8
    mov qword [r8 + dt.SliceNode.sym_hash], rax
    jmp .p2_next
.p2_sym_pop:
    pop r8

.p2_next:
    // Undo any A64 vector XOR deltas at step == cur_step + 1 so cur_vec transitions state[t+1] -> state[t]
    mov rsi, qword [rsp + 976]
    inc rsi                     // t + 1
    mov rax, qword [rsp + 872]  // vdelta_cur
.p2_vundo_lp:
    test rax, rax
    js .p2_vundo_done
    imul rdi, rax, dt.SliceVecDelta.SIZE
    lea rdi, [rbx + dt.SliceWork.vec_deltas + rdi]
    cmp qword [rdi + dt.SliceVecDelta.step], rsi
    jb .p2_vundo_done
    ja .p2_vundo_skip
    mov edx, dword [rdi + dt.SliceVecDelta.reg_idx]
    cmp edx, 32
    jae .p2_vundo_skip
    shl edx, 4
    mov rcx, qword [rdi + dt.SliceVecDelta.xor_lo]
    xor qword [rbx + dt.SliceWork.cur_vec + rdx + 0], rcx
    mov rcx, qword [rdi + dt.SliceVecDelta.xor_hi]
    xor qword [rbx + dt.SliceWork.cur_vec + rdx + 8], rcx
.p2_vundo_skip:
    dec rax
    jmp .p2_vundo_lp
.p2_vundo_done:
    mov qword [rsp + 872], rax

    dec qword [rsp + 976]
    jmp .p2_loop

.sl_inc_nocode:
    mov eax, dt.SLICE_INC_NO_CODE
    jmp .sl_set_inc
.sl_inc_nodeltas:
    mov eax, dt.SLICE_INC_NO_DELTAS
    jmp .sl_set_inc
.sl_inc_unkmem:
    mov eax, dt.SLICE_INC_UNK_MEM
    jmp .sl_set_inc
.sl_inc_decode:
    mov eax, dt.SLICE_INC_DECODE
    jmp .sl_set_inc
.sl_inc_overflow:
    mov eax, dt.SLICE_INC_OVERFLOW
.sl_set_inc:
    mov rsi, qword [rsp + 928]
    mov dword [rsi + dt.SliceTraceOut.incomplete], 1
    mov dword [rsi + dt.SliceTraceOut.incomplete_reason], eax
    mov rax, qword [rsp + 976]
    mov qword [rsi + dt.SliceTraceOut.incomplete_step], rax

.sl_finish:
    // Reverse work.nodes[0..node_cnt-1] into chronological order (earliest first)
    mov ecx, dword [rsp + 972]
    mov rsi, qword [rsp + 928]
    mov dword [rsi + dt.SliceTraceOut.node_count], ecx
    cmp ecx, 2
    jb .sl_ok
    xor r8d, r8d                // lo = 0
    lea r9d, [ecx - 1]          // hi = cnt - 1
.rev_lp:
    cmp r8d, r9d
    jae .sl_ok
    imul r10, r8, dt.SliceNode.SIZE
    imul r11, r9, dt.SliceNode.SIZE
    lea rdi, [rbx + dt.SliceWork.nodes + r10]
    lea rsi, [rbx + dt.SliceWork.nodes + r11]
    xor edx, edx
.rev_sw:
    cmp edx, dt.SliceNode.SIZE
    jae .rev_nx
    mov rax, qword [rdi + rdx]
    mov rcx, qword [rsi + rdx]
    mov qword [rdi + rdx], rcx
    mov qword [rsi + rdx], rax
    add edx, 8
    jmp .rev_sw
.rev_nx:
    inc r8d
    dec r9d
    jmp .rev_lp

.sl_ok:
    xor eax, eax
    jmp .sl_ret
.sl_err:
    mov rax, -1
.sl_ret:
    add rsp, 1160
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

// ============================================================================
// diff_slice_root_cause(rdi=SliceTraceOut* a, rsi=SliceTraceOut* b, rdx=SliceRootCause* out) -> rax
// Aligns both chronological dynamic slices by symbol provenance (sym_hash) and
// finds the earliest slice point where side A and side B values diverge.
// If either side is incomplete and no earlier agreed-then-diverged root cause was
// proven, marks out->incomplete = 1 (never guesses).
// Returns 1 if root cause found, 2 if slice incomplete, 0 if no divergence in slice.
// ============================================================================
diff_slice_root_cause:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40
    // [rsp+0]  a*
    // [rsp+8]  b*
    // [rsp+16] out*
    // [rsp+24] sym_start_b (u32)
    // [rsp+28] sym_end_b (u32)

    mov qword [rsp + 0], rdi
    mov qword [rsp + 8], rsi
    mov qword [rsp + 16], rdx

    mov rbx, rdi                // a*
    mov r12, rsi                // b*
    mov r13, rdx                // out*

    mov rdi, r13
    mov esi, dt.SliceRootCause.SIZE
    call mem.zero

    mov eax, dword [rbx + dt.SliceTraceOut.node_count]
    mov dword [r13 + dt.SliceRootCause.slice_len_a], eax
    mov eax, dword [r12 + dt.SliceTraceOut.node_count]
    mov dword [r13 + dt.SliceRootCause.slice_len_b], eax

    // Check completeness of both sides first: if either side is incomplete, record it!
    // Never guess a root cause when the backward slice hit missing/unknown deltas.
    mov eax, dword [rbx + dt.SliceTraceOut.incomplete]
    mov ecx, dword [r12 + dt.SliceTraceOut.incomplete]
    test eax, eax
    jnz .rc_incomp
    test ecx, ecx
    jnz .rc_incomp

    // Walk chronological slice A grouped by contiguous runs of the same sym_hash
    mov r14, qword [rbx + dt.SliceTraceOut.nodes_ptr]
    mov r15, qword [r12 + dt.SliceTraceOut.nodes_ptr]
    xor ebp, ebp                // idx_a = 0
    xor r8d, r8d                // scan_b = 0

.rc_sym_lp:
    cmp ebp, dword [rbx + dt.SliceTraceOut.node_count]
    jae .rc_none
    imul rax, rbp, dt.SliceNode.SIZE
    lea rdi, [r14 + rax]        // a[idx_a]
    mov r9, qword [rdi + dt.SliceNode.sym_hash]
    test r9, r9
    jz .rc_adv_a1

    // Find end of contiguous sym_hash run in A: [ebp, r10)
    mov r10d, ebp
.rc_end_a:
    inc r10d
    cmp r10d, dword [rbx + dt.SliceTraceOut.node_count]
    jae .rc_find_b
    imul rax, r10, dt.SliceNode.SIZE
    cmp qword [r14 + rax + dt.SliceNode.sym_hash], r9
    je .rc_end_a

.rc_find_b:
    // Find matching sym_hash in B starting at scan_b (r8d)
    mov ecx, r8d
.rc_fb_lp:
    cmp ecx, dword [r12 + dt.SliceTraceOut.node_count]
    jae .rc_no_b_match
    imul rax, rcx, dt.SliceNode.SIZE
    cmp qword [r15 + rax + dt.SliceNode.sym_hash], r9
    je .rc_b_found
    inc ecx
    jmp .rc_fb_lp

.rc_no_b_match:
    mov ebp, r10d
    jmp .rc_sym_lp

.rc_b_found:
    // Find end of contiguous sym_hash run in B: [ecx, r11)
    mov dword [rsp + 24], ecx   // sym_start_b
    mov r11d, ecx
.rc_end_b:
    inc r11d
    cmp r11d, dword [r12 + dt.SliceTraceOut.node_count]
    jae .rc_cmp_sym
    imul rax, r11, dt.SliceNode.SIZE
    cmp qword [r15 + rax + dt.SliceNode.sym_hash], r9
    je .rc_end_b

.rc_cmp_sym:
    mov dword [rsp + 28], r11d  // sym_end_b
    // Compare the final produced value of this function run in A vs B:
    // a_last = a[r10 - 1], b_last = b[r11 - 1]
    lea eax, [r10d - 1]
    imul rax, dt.SliceNode.SIZE
    lea rdi, [r14 + rax]        // a_last
    lea eax, [r11d - 1]
    imul rax, dt.SliceNode.SIZE
    lea rsi, [r15 + rax]        // b_last
    mov rax, qword [rdi + dt.SliceNode.val]
    cmp rax, qword [rsi + dt.SliceNode.val]
    je .rc_sym_agreed

    // THIS FUNCTION (sym_hash = r9) IS THE EARLIEST DIVERGING FUNCTION IN THE SLICE!
    // Now pinpoint the exact earliest node in B[sym_start_b..sym_end_b) whose val does NOT
    // appear in A[ebp..r10) (e.g. an injected bug instruction on B), or vice versa!
    mov ecx, dword [rsp + 24]
.rc_pin_b:
    cmp ecx, dword [rsp + 28]
    jae .rc_use_last
    imul rax, rcx, dt.SliceNode.SIZE
    lea rsi, [r15 + rax]        // b_cand
    mov rdx, qword [rsi + dt.SliceNode.val]
    // Check if rdx appears in A[ebp..r10)
    mov eax, ebp
.rc_chk_a:
    cmp eax, r10d
    jae .rc_found_pin           // b_cand.val not in A -> b_cand is the exact diverging instruction!
    imul r9, rax, dt.SliceNode.SIZE
    cmp qword [r14 + r9 + dt.SliceNode.val], rdx
    je .rc_pin_b_nx
    inc eax
    jmp .rc_chk_a
.rc_pin_b_nx:
    inc ecx
    jmp .rc_pin_b

.rc_use_last:
    lea eax, [r11d - 1]
    imul rax, dt.SliceNode.SIZE
    lea rsi, [r15 + rax]

.rc_found_pin:
    // Also find the corresponding node in A[ebp..r10): last node in A that didn't match b_cand,
    // or a_last (rdi is already a_last!)
    mov dword [r13 + dt.SliceRootCause.found], 1
    mov eax, dword [rdi + dt.SliceNode.line]
    mov dword [r13 + dt.SliceRootCause.line_a], eax
    mov eax, dword [rsi + dt.SliceNode.line]
    mov dword [r13 + dt.SliceRootCause.line_b], eax
    mov rax, qword [rdi + dt.SliceNode.pc]
    mov qword [r13 + dt.SliceRootCause.pc_a], rax
    mov rax, qword [rsi + dt.SliceNode.pc]
    mov qword [r13 + dt.SliceRootCause.pc_b], rax
    mov rax, qword [rdi + dt.SliceNode.val]
    mov qword [r13 + dt.SliceRootCause.val_a], rax
    mov rax, qword [rsi + dt.SliceNode.val]
    mov qword [r13 + dt.SliceRootCause.val_b], rax
    mov rax, qword [rdi + dt.SliceNode.step]
    mov qword [r13 + dt.SliceRootCause.step_a], rax
    mov rax, qword [rsi + dt.SliceNode.step]
    mov qword [r13 + dt.SliceRootCause.step_b], rax
    mov rax, qword [rdi + dt.SliceNode.sym_name_ptr]
    mov qword [r13 + dt.SliceRootCause.sym_name_a], rax
    mov rax, qword [rsi + dt.SliceNode.sym_name_ptr]
    mov qword [r13 + dt.SliceRootCause.sym_name_b], rax
    mov eax, 1
    jmp .rc_ret

.rc_sym_agreed:
    mov ebp, r10d
    mov r8d, dword [rsp + 28]
    jmp .rc_sym_lp

.rc_adv_a1:
    inc ebp
    jmp .rc_sym_lp

.rc_incomp:
    mov dword [r13 + dt.SliceRootCause.incomplete], 1
    xor edx, edx
    test eax, eax
    jz .rc_inc_b
    or edx, 1
    mov r8d, dword [rbx + dt.SliceTraceOut.incomplete_reason]
    mov dword [r13 + dt.SliceRootCause.incomplete_reason], r8d
.rc_inc_b:
    test ecx, ecx
    jz .rc_inc_st
    or edx, 2
    cmp dword [r13 + dt.SliceRootCause.incomplete_reason], 0
    jne .rc_inc_st
    mov r8d, dword [r12 + dt.SliceTraceOut.incomplete_reason]
    mov dword [r13 + dt.SliceRootCause.incomplete_reason], r8d
.rc_inc_st:
    mov dword [r13 + dt.SliceRootCause.incomplete_side], edx
    mov eax, 2
    jmp .rc_ret

.rc_none:
    xor eax, eax
.rc_ret:
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

end
end
