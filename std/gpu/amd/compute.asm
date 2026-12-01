// std/gpu/amd/compute.asm — Layer 1: Freestanding AMD RDNA 2 (GFX10.3) Compute Dispatch Emitter (x86-64)
// Dependencies: Layer 0 (pm4_regs.asm, gfx10_regs.asm), Layer 1 (pm4.asm).
// Zero OS/kernel dependencies, zero hidden allocations, 0 bytes emitted on import.
// All routines are contract-verified by kyogre advise --contracts.

import "pm4_regs.asm" as apm4r
import "gfx10_regs.asm" as ag10r
import "pm4.asm" as apm4

if_arch x86
    bits 64
end

// Caller-owned AMD RDNA 2 Wave32 compute dispatch descriptor (104 bytes)
struct AmdCsDispatchDesc
    shader_gpu_va: u64          // +0   256B-aligned RDNA2 code GPU VA
    vgprs:         u32          // +8   VGPR count (<lbl>.FULLREGS, 8..256)
    lds_blocks:    u32          // +12  512B LDS blocks (<lbl>.CONSTVEC4S, 0..128)
    local_x:       u32          // +16  workgroup local size X (1..1024)
    local_y:       u32          // +20  workgroup local size Y (1..1024)
    local_z:       u32          // +24  workgroup local size Z (1..1024)
    grid_x:        u32          // +28  dispatch grid X (>= 1)
    grid_y:        u32          // +32  dispatch grid Y (>= 1)
    grid_z:        u32          // +36  dispatch grid Z (>= 1)
    buf_va:        u64[4]       // +40..71  4x 64-bit buffer GPU VAs (s0..s7)
    uniforms:      u32[8]       // +72..103 8x 32-bit scalar uniforms (s8..s15)
end
assert AmdCsDispatchDesc.SIZE == 104
assert AmdCsDispatchDesc.buf_va == 40
assert AmdCsDispatchDesc.uniforms == 72

if_arch x86_64

// ============================================================================
// Machine-Checkable Contracts (x86-64 SysV AMD64)
// ============================================================================

contract amd_cs_emit_barrier
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r10, flags
    stack_max 32
    stack_net 0
end

contract amd_cs_emit_barrier_l1
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r10, flags
    stack_max 32
    stack_net 0
end

contract amd_cs_emit_dispatch
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 160
    stack_net 0
end

contract amd_cs_emit_dispatch_flags
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 160
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// amd_cs_emit_barrier(rdi=AmdPm4Stream*) -> rax=1 ok / 0 fail
// Emits CS_PARTIAL_FLUSH + full GLV/GL1/GL2 writeback & invalidate on compute ring.
amd_cs_emit_barrier:
    frame save rbx, align 16
        test rdi, rdi
        jz .fail
        mov rbx, rdi
        mov esi, ag10r.CS_PARTIAL_FLUSH
        mov edx, apm4r.EVENT_INDEX_PARTIAL_FLUSH
        mov ecx, apm4r.PM4_SHADER_TYPE_COMPUTE
        call apm4.amd_pm4_emit_event_write
        test rax, rax
        jz .fail
        mov rdi, rbx
        mov esi, apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_WB | apm4r.GCR_GL2_INV
        mov edx, apm4r.PM4_SHADER_TYPE_COMPUTE
        call apm4.amd_pm4_emit_acquire_mem
        jmp .done
    .fail:
        xor eax, eax
    .done:
    end
    ret

// amd_cs_emit_barrier_l1(rdi=AmdPm4Stream*) -> rax=1 ok / 0 fail
// Emits CS_PARTIAL_FLUSH + GLV/GL1 invalidate only (keeps intermediate GPU buffers hot in GL2!).
amd_cs_emit_barrier_l1:
    frame save rbx, align 16
        test rdi, rdi
        jz .fail
        mov rbx, rdi
        mov esi, ag10r.CS_PARTIAL_FLUSH
        mov edx, apm4r.EVENT_INDEX_PARTIAL_FLUSH
        mov ecx, apm4r.PM4_SHADER_TYPE_COMPUTE
        call apm4.amd_pm4_emit_event_write
        test rax, rax
        jz .fail
        mov rdi, rbx
        mov esi, apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV
        mov edx, apm4r.PM4_SHADER_TYPE_COMPUTE
        call apm4.amd_pm4_emit_acquire_mem
        jmp .done
    .fail:
        xor eax, eax
    .done:
    end
    ret

// amd_cs_emit_dispatch(rdi=AmdPm4Stream*, rsi=AmdCsDispatchDesc*) -> rax=1 ok / 0 fail
// Atomically rolls back stream->dwords if any packet overflows capacity.
amd_cs_emit_dispatch:
    xor edx, edx                    // default: full GL2 writeback/invalidate barrier
// amd_cs_emit_dispatch_flags(rdi=AmdPm4Stream*, rsi=AmdCsDispatchDesc*, edx=flags) -> rax=1 ok / 0 fail
// flags: bit0=NO_FLUSH (skip barrier), bit1=L1_ONLY (GLV+GL1 inv, keep L2 hot), 0=full GL2 WB+INV.
amd_cs_emit_dispatch_flags:
    frame save rbx, r12, r13, r14, locals(regs: u32[16]), align 16
        test rdi, rdi
        jz .fail_no_rb
        test rsi, rsi
        jz .fail_no_rb
        mov rbx, rdi                // stream
        mov r12, rsi                // desc
        mov r14d, edx               // barrier flags
        mov r13, [rbx + apm4.AmdPm4Stream.dwords]

        // Validate shader VA (256B aligned, nonzero), vgprs, lds_blocks, local & grid dims
        mov rax, [r12 + AmdCsDispatchDesc.shader_gpu_va]
        test rax, rax
        jz .fail_rb
        test rax, 255
        jnz .fail_rb
        mov eax, [r12 + AmdCsDispatchDesc.vgprs]
        test eax, eax
        jz .fail_rb
        cmp eax, 256
        ja .fail_rb
        cmp dword [r12 + AmdCsDispatchDesc.lds_blocks], 128
        ja .fail_rb
        mov eax, [r12 + AmdCsDispatchDesc.local_x]
        test eax, eax
        jz .fail_rb
        mov ecx, [r12 + AmdCsDispatchDesc.local_y]
        test ecx, ecx
        jz .fail_rb
        mov r8d, [r12 + AmdCsDispatchDesc.local_z]
        test r8d, r8d
        jz .fail_rb
        mul rcx
        cmp rax, 1024
        ja .fail_rb
        mul r8
        cmp rax, 1024
        ja .fail_rb
        cmp dword [r12 + AmdCsDispatchDesc.grid_x], 0
        je .fail_rb
        cmp dword [r12 + AmdCsDispatchDesc.grid_y], 0
        je .fail_rb
        cmp dword [r12 + AmdCsDispatchDesc.grid_z], 0
        je .fail_rb

        // 1. Invalidate instruction, scalar, vector, L1, and L2 caches before dispatch
        mov rdi, rbx
        mov esi, apm4r.GCR_GLI_INV_ALL | apm4r.GCR_GLK_INV | apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_INV
        mov edx, apm4r.PM4_SHADER_TYPE_COMPUTE
        call apm4.amd_pm4_emit_acquire_mem
        test rax, rax
        jz .fail_rb

        // 2. COMPUTE_PGM_LO / HI (va >> 8)
        mov rax, [r12 + AmdCsDispatchDesc.shader_gpu_va]
        shr rax, 8
        mov [rsp + frame.regs + 0], eax
        shr rax, 32
        and eax, 0xff
        mov [rsp + frame.regs + 4], eax
        mov rdi, rbx
        mov esi, ag10r.COMPUTE_PGM_LO
        lea rdx, [rsp + frame.regs]
        mov ecx, 2
        mov r8d, apm4r.PM4_SHADER_TYPE_COMPUTE
        call apm4.amd_pm4_emit_set_sh_regs
        test rax, rax
        jz .fail_rb

        // 3. COMPUTE_PGM_RSRC1 & COMPUTE_PGM_RSRC2
        // RSRC1: VGPRS = ((align_up(vgprs, 8) >> 3) - 1) | FLOAT_MODE(0xc0) | WGP_MODE | MEM_ORDERED | FWD_PROGRESS
        mov eax, [r12 + AmdCsDispatchDesc.vgprs]
        add eax, 7
        shr eax, 3
        sub eax, 1
        and eax, 0x3f
        or eax, (0xc0 << ag10r.COMPUTE_PGM_RSRC1_FLOAT_MODE_SHIFT) | ag10r.COMPUTE_PGM_RSRC1_WGP_MODE_MASK | ag10r.COMPUTE_PGM_RSRC1_MEM_ORDERED_MASK | ag10r.COMPUTE_PGM_RSRC1_FWD_PROGRESS_MASK
        mov [rsp + frame.regs + 0], eax

        // RSRC2: USER_SGPR(16) | TGID_X/Y/Z_EN | TIDIG_COMP_CNT(2) | LDS_SIZE(lds_blocks)
        mov eax, [r12 + AmdCsDispatchDesc.lds_blocks]
        and eax, 0x1ff
        shl eax, ag10r.COMPUTE_PGM_RSRC2_LDS_SIZE_SHIFT
        or eax, (16 << ag10r.COMPUTE_PGM_RSRC2_USER_SGPR_SHIFT) | ag10r.COMPUTE_PGM_RSRC2_TGID_X_EN_MASK | ag10r.COMPUTE_PGM_RSRC2_TGID_Y_EN_MASK | ag10r.COMPUTE_PGM_RSRC2_TGID_Z_EN_MASK | (2 << ag10r.COMPUTE_PGM_RSRC2_TIDIG_COMP_CNT_SHIFT)
        mov [rsp + frame.regs + 4], eax
        mov rdi, rbx
        mov esi, ag10r.COMPUTE_PGM_RSRC1
        lea rdx, [rsp + frame.regs]
        mov ecx, 2
        mov r8d, apm4r.PM4_SHADER_TYPE_COMPUTE
        call apm4.amd_pm4_emit_set_sh_regs
        test rax, rax
        jz .fail_rb

        // 4. COMPUTE_PGM_RSRC3 = 0, COMPUTE_RESOURCE_LIMITS = 0, COMPUTE_TMPRING_SIZE = 0
        mov rdi, rbx
        mov esi, ag10r.COMPUTE_PGM_RSRC3
        xor edx, edx
        mov ecx, apm4r.PM4_SHADER_TYPE_COMPUTE
        call apm4.amd_pm4_emit_set_sh_reg1
        test rax, rax
        jz .fail_rb

        mov rdi, rbx
        mov esi, ag10r.COMPUTE_RESOURCE_LIMITS
        xor edx, edx
        mov ecx, apm4r.PM4_SHADER_TYPE_COMPUTE
        call apm4.amd_pm4_emit_set_sh_reg1
        test rax, rax
        jz .fail_rb

        mov rdi, rbx
        mov esi, ag10r.COMPUTE_TMPRING_SIZE
        xor edx, edx
        mov ecx, apm4r.PM4_SHADER_TYPE_COMPUTE
        call apm4.amd_pm4_emit_set_sh_reg1
        test rax, rax
        jz .fail_rb

        // 5. COMPUTE_START_X/Y/Z = 0, COMPUTE_NUM_THREAD_X/Y/Z = local_x/y/z (6 consecutive regs at 0xb810)
        xor eax, eax
        mov [rsp + frame.regs + 0], eax
        mov [rsp + frame.regs + 4], eax
        mov [rsp + frame.regs + 8], eax
        mov eax, [r12 + AmdCsDispatchDesc.local_x]
        mov [rsp + frame.regs + 12], eax
        mov eax, [r12 + AmdCsDispatchDesc.local_y]
        mov [rsp + frame.regs + 16], eax
        mov eax, [r12 + AmdCsDispatchDesc.local_z]
        mov [rsp + frame.regs + 20], eax
        mov rdi, rbx
        mov esi, ag10r.COMPUTE_START_X
        lea rdx, [rsp + frame.regs]
        mov ecx, 6
        mov r8d, apm4r.PM4_SHADER_TYPE_COMPUTE
        call apm4.amd_pm4_emit_set_sh_regs
        test rax, rax
        jz .fail_rb

        // 6. COMPUTE_USER_DATA_0..15 (buf_va[0..3] in s0..s7 + uniforms[0..7] in s8..s15 = 16 dwords at desc+40!)
        mov rdi, rbx
        mov esi, ag10r.COMPUTE_USER_DATA_0
        lea rdx, [r12 + AmdCsDispatchDesc.buf_va]
        mov ecx, 16
        mov r8d, apm4r.PM4_SHADER_TYPE_COMPUTE
        call apm4.amd_pm4_emit_set_sh_regs
        test rax, rax
        jz .fail_rb

        // 7. PKT3_DISPATCH_DIRECT (Wave32: COMPUTE_SHADER_EN | FORCE_START_AT_000 | CS_W32_EN = 0x8005)
        mov rdi, rbx
        mov esi, [r12 + AmdCsDispatchDesc.grid_x]
        mov edx, [r12 + AmdCsDispatchDesc.grid_y]
        mov ecx, [r12 + AmdCsDispatchDesc.grid_z]
        mov r8d, ag10r.COMPUTE_DISPATCH_INITIATOR_COMPUTE_SHADER_EN_MASK | ag10r.COMPUTE_DISPATCH_INITIATOR_FORCE_START_AT_000_MASK | ag10r.COMPUTE_DISPATCH_INITIATOR_CS_W32_EN_MASK
        call apm4.amd_pm4_emit_dispatch_direct
        test rax, rax
        jz .fail_rb

        // 8. Select barrier mode: bit0=NO_FLUSH, bit1=L1_ONLY (L2 hot!), 0=full GL2 WB+INV
        test r14d, 1
        jnz .ok
        mov rdi, rbx
        test r14d, 2
        jnz .l1_bar
        call amd_cs_emit_barrier
        jmp .chk_bar
    .l1_bar:
        call amd_cs_emit_barrier_l1
    .chk_bar:
        test rax, rax
        jz .fail_rb
    .ok:
        mov eax, 1
        jmp .done

    .fail_rb:
        mov [rbx + apm4.AmdPm4Stream.dwords], r13
    .fail_no_rb:
        xor eax, eax
    .done:
    end
    ret

end
end
