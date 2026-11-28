// std/gpu/adreno/compute.asm — Layer 1: Freestanding Adreno A7xx Compute Pipeline Dispatcher (AArch64)
// Dependencies: Layer 0 (pm4_regs.asm, a7xx_cs_regs.asm), Layer 1 (pm4.asm, shader_ir.asm).
// Zero OS/kernel dependencies, 0 bytes emitted on import. All routines contract-verified.

if_arch aarch64

import "pm4_regs.asm" as pm4r
import "a7xx_cs_regs.asm" as csreg
import "pm4.asm" as pm4
import "../shader_ir.asm" as shir

// Adreno A7xx hardware register IDs matching std/gpu/adreno/ir3.asm
CS_HW_INVALID_REG = 0xfc
CS_HW_LOCAL_ID    = 0x00            // r0.x..z
CS_HW_WG_ID       = 0xc0            // r48.x..z (shared high GPRs)

// Caller-supplied compute dispatch descriptor (56 bytes)
struct CsDispatchDesc
    shader_gpu_va:      u64         // 64-byte aligned GPU VA of lowered ir3 machine code
    consts_ptr:         u64         // CPU pointer to scalar u32 constants (const_upload_vec4s * 4 dwords)
    artifact_ptr:       u64         // pointer to ShaderArtifact from ir3_lower_shader_ir
    local_x:            u32
    local_y:            u32
    local_z:            u32
    grid_x:             u32
    grid_y:             u32
    grid_z:             u32
    const_upload_vec4s: u32         // vec4 count to push via CP_LOAD_STATE6_FRAG (0 = skip)
    _pad0:              u32
end
assert CsDispatchDesc.SIZE == 56

contract cs_emit_dispatch
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x7, x9..x15, flags
    stack_max 112
    stack_net 0
end

region text, align=4

// cs_emit_dispatch(x0=Pm4Stream*, x1=CsDispatchDesc*) -> x0=1 ok / 0 overflow or invalid (atomic)
// Emits the complete A7xx compute state + constant upload + CP_EXEC_CS + UCHE cache flush + WFI sequence.
cs_emit_dispatch:
    frame save x30, x19..x27 align 16
        mov x19, x0                 // x19 = Pm4Stream*
        mov x20, x1                 // x20 = CsDispatchDesc*
        ldr x27, [x19, pm4.Pm4Stream.dwords]   // saved cursor for atomic rollback on failure
        ldr x21, [x20, CsDispatchDesc.artifact_ptr]
        cbz x21, .fail

        // Validate shader VA (nonzero, 64B aligned), instr_units (>0), full_regs (<=48),
        // flags[6:0] = branchstack (<=64), flags[15:8] = shared_kib (<=32)
        ldr x9, [x20, CsDispatchDesc.shader_gpu_va]
        cbz x9, .fail
        tst x9, 0x3f
        b.ne .fail
        ldr w9, [x21, shir.ShaderArtifact.instr_units]
        cbz w9, .fail
        ldr w9, [x21, shir.ShaderArtifact.full_regs]
        cmp w9, 48
        b.hi .fail
        ldr w9, [x21, shir.ShaderArtifact.flags]
        and w10, w9, 0x7f           // branchstack
        cmp w10, 64
        b.hi .fail
        lsr w10, w9, 8
        and w10, w10, 0xff          // shared_kib (0..32)
        cmp w10, 32
        b.hi .fail
        lsr w10, w9, 16
        cbnz w10, .fail

        // Validate workgroup local dimensions (1..1024 each, product <= 1024) & nonzero grid
        ldr w22, [x20, CsDispatchDesc.local_x]
        ldr w23, [x20, CsDispatchDesc.local_y]
        ldr w24, [x20, CsDispatchDesc.local_z]
        cbz w22, .fail
        cbz w23, .fail
        cbz w24, .fail
        cmp w22, 1024
        b.hi .fail
        cmp w23, 1024
        b.hi .fail
        cmp w24, 1024
        b.hi .fail
        mul w9, w22, w23
        mul w9, w9, w24
        cmp w9, 1024
        b.hi .fail
        ldr w9,  [x20, CsDispatchDesc.grid_x]
        ldr w10, [x20, CsDispatchDesc.grid_y]
        ldr w11, [x20, CsDispatchDesc.grid_z]
        cbz w9,  .fail
        cbz w10, .fail
        cbz w11, .fail

        // Validate aligned const_vec4s (<= 256) and const_upload_vec4s <= aligned_const_vec4s
        ldr w9, [x21, shir.ShaderArtifact.const_vec4s]
        cmp w9, 256
        b.hi .fail
        add w9, w9, 3
        lsr w9, w9, 2
        lsl w9, w9, 2               // aligned_const_vec4s = align_up(const_vec4s, 4)
        cmp w9, 256
        b.hi .fail
        ldr w10, [x20, CsDispatchDesc.const_upload_vec4s]
        cmp w10, w9
        b.hi .fail
        cbz w10, .const_chk_ok
        ldr x11, [x20, CsDispatchDesc.consts_ptr]
        cbz x11, .fail
    .const_chk_ok:

        // 1. CP_THREAD_CONTROL(BR | CONCURRENT_BIN_DISABLE) + CP_SET_MARKER(RM6_COMPUTE)
        mov x0, x19
        movi w1, pm4r.CP_SET_THREAD_BR | pm4r.CP_THREAD_CONTROL_0_CONCURRENT_BIN_DISABLE_MASK
        bl pm4.pm4_emit_thread_control
        mov x25, x0

        mov x0, x19
        mov w1, pm4r.RM6_COMPUTE
        bl pm4.pm4_emit_set_marker
        and x25, x25, x0

        // 2. SP_UPDATE_CNTL, SP_MODE_CNTL, TPL1_MODE_CNTL
        mov x0, x19
        movi w1, csreg.SP_UPDATE_CNTL_OFFSET
        mov w2, 0xff
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, csreg.SP_MODE_CNTL_OFFSET
        mov w2, csreg.SP_MODE_CNTL_CONSTANT_DEMOTION_ENABLE_MASK
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, csreg.TPL1_MODE_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // 3. SP_CS_CONST_CONFIG (ceil(const_vec4s / 4) | ENABLED) + SP_CS_CONFIG (ENABLED)
        ldr w2, [x21, shir.ShaderArtifact.const_vec4s]
        add w2, w2, 3
        lsr w2, w2, 2
        orr w2, w2, csreg.SP_CS_CONST_CONFIG_ENABLED_MASK
        mov x0, x19
        movi w1, csreg.SP_CS_CONST_CONFIG_OFFSET
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, csreg.SP_CS_CONFIG_OFFSET
        movi w2, csreg.SP_CS_CONFIG_ENABLED_MASK
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // 4. SP_CS_CNTL_0: MERGEDREGS | THREAD128 | (full_regs << 7) | (branchstack << 13) | THREADMODE_MULTI(1)
        ldr w2, [x21, shir.ShaderArtifact.full_regs]
        lsl w2, w2, csreg.SP_CS_CNTL_0_FULLREGFOOTPRINT_SHIFT
        ldr w4, [x21, shir.ShaderArtifact.flags]
        and w4, w4, 0x7f
        orr w2, w2, w4, lsl csreg.SP_CS_CNTL_0_BRANCHSTACK_SHIFT
        movi w3, csreg.SP_CS_CNTL_0_MERGEDREGS_MASK | (csreg.THREAD128 << csreg.SP_CS_CNTL_0_THREADSIZE_SHIFT) | 1
        orr w2, w2, w3
        mov x0, x19
        movi w1, csreg.SP_CS_CNTL_0_OFFSET
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // 5. SP_CS_CNTL_1 (shared_size = max(shared_kib - 1, 1) + dynamic CONSTANTRAMMODE)
        ldr w4, [x21, shir.ShaderArtifact.flags]
        ubfx w4, w4, 8, 8           // shared_kib (0..32)
        mov w3, 1
        cmp w4, 2
        sub w10, w4, 1
        csel w3, w10, w3, hi        // shared_size = max(shared_kib - 1, 1) (1=2KiB .. 31=32KiB)
        ldr w9, [x21, shir.ShaderArtifact.const_vec4s]
        mov w2, csreg.CONSTLEN_128 << csreg.SP_CS_CNTL_1_CONSTANTRAMMODE_SHIFT
        cmp w9, 128
        b.ls .have_crm
        mov w2, csreg.CONSTLEN_192 << csreg.SP_CS_CNTL_1_CONSTANTRAMMODE_SHIFT
        cmp w9, 192
        b.ls .have_crm
        mov w2, csreg.CONSTLEN_256 << csreg.SP_CS_CNTL_1_CONSTANTRAMMODE_SHIFT
    .have_crm:
        orr w2, w2, w3
        mov x0, x19
        movi w1, csreg.SP_CS_CNTL_1_OFFSET
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, csreg.SP_CS_PROGRAM_COUNTER_OFFSET_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, csreg.SP_CS_BASE_OFFSET
        ldr x2, [x20, CsDispatchDesc.shader_gpu_va]
        bl pm4.pm4_emit_pkt4_reg2
        and x25, x25, x0

        // 6. Private memory registers (zeroed — no register spilling) + SP_CS_INSTR_SIZE
        mov x0, x19
        movi w1, csreg.SP_CS_PVT_MEM_PARAM_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, csreg.SP_CS_PVT_MEM_BASE_OFFSET
        mov x2, 0
        bl pm4.pm4_emit_pkt4_reg2
        and x25, x25, x0

        mov x0, x19
        movi w1, csreg.SP_CS_PVT_MEM_SIZE_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, csreg.SP_CS_INSTR_SIZE_OFFSET
        ldr w2, [x21, shir.ShaderArtifact.instr_units]
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, csreg.SP_CS_PVT_MEM_STACK_OFFSET_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, csreg.SP_CS_HYSTERESIS_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, csreg.SP_CS_VGS_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, csreg.SP_PS_WAVE_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // 7. SP_CS_WIE_CNTL_0/1 & SP_CS_WGE_CNTL (dynamic wgtileheight per Mesa fd6_compute.cc)
        mov x0, x19
        movi w1, csreg.SP_CS_WIE_CNTL_0_OFFSET
        movi w2, (CS_HW_LOCAL_ID << csreg.SP_CS_WIE_CNTL_0_LOCALIDREGID_SHIFT) | (CS_HW_INVALID_REG << csreg.SP_CS_WIE_CNTL_0_WGOFFSETCONSTID_SHIFT) | (CS_HW_INVALID_REG << csreg.SP_CS_WIE_CNTL_0_WGSIZECONSTID_SHIFT) | CS_HW_WG_ID
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, csreg.SP_CS_WIE_CNTL_1_OFFSET
        movi w2, CS_HW_INVALID_REG | (csreg.THREAD128 << csreg.SP_CS_WIE_CNTL_1_THREADSIZE_SHIFT)
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // tile_height = (local_y % 8 == 0) ? 3 : (local_y % 4 == 0) ? 5 : (local_y % 2 == 0) ? 9 : 17
        mov w26, 17
        tst w23, 1
        b.ne .have_th
        mov w26, 9
        tst w23, 3
        b.ne .have_th
        mov w26, 5
        tst w23, 7
        b.ne .have_th
        mov w26, 3
    .have_th:
        movi w2, CS_HW_INVALID_REG | (csreg.THREAD128 << csreg.SP_CS_WGE_CNTL_THREADSIZE_SHIFT) | csreg.SP_CS_WGE_CNTL_WORKGROUPRASTORDERZFIRSTEN_MASK | (4 << csreg.SP_CS_WGE_CNTL_WGTILEWIDTH_SHIFT)
        orr w2, w2, w26, lsl csreg.SP_CS_WGE_CNTL_WGTILEHEIGHT_SHIFT
        mov x0, x19
        movi w1, csreg.SP_CS_WGE_CNTL_OFFSET
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // 8. Upload constants via CP_LOAD_STATE6_FRAG (if const_upload_vec4s > 0)
        ldr w3, [x20, CsDispatchDesc.const_upload_vec4s]
        cbz w3, .skip_consts
        mov x0, x19
        mov w1, 0
        ldr x2, [x20, CsDispatchDesc.consts_ptr]
        bl pm4.pm4_emit_load_state6_consts
        and x25, x25, x0
    .skip_consts:

        // 9. SP_CS_NDRANGE_0..7 and SP_CS_KERNEL_GROUP_X..Z
        sub w9,  w22, 1
        sub w10, w23, 1
        sub w11, w24, 1
        lsl w26, w9,  csreg.SP_CS_NDRANGE_0_LOCALSIZEX_SHIFT
        orr w26, w26, w10, lsl csreg.SP_CS_NDRANGE_0_LOCALSIZEY_SHIFT
        orr w26, w26, w11, lsl csreg.SP_CS_NDRANGE_0_LOCALSIZEZ_SHIFT

        mov x0, x19
        movi w1, csreg.SP_CS_NDRANGE_0_OFFSET
        orr w2, w26, 3              // kerneldim = 3
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // GLOBALSIZE_X = local_x * grid_x, GLOBALOFF_X = 0
        ldr w9, [x20, CsDispatchDesc.grid_x]
        mul w2, w22, w9
        mov x0, x19
        movi w1, csreg.SP_CS_NDRANGE_1_OFFSET
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, csreg.SP_CS_NDRANGE_2_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // GLOBALSIZE_Y = local_y * grid_y, GLOBALOFF_Y = 0
        ldr w9, [x20, CsDispatchDesc.grid_y]
        mul w2, w23, w9
        mov x0, x19
        movi w1, csreg.SP_CS_NDRANGE_3_OFFSET
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, csreg.SP_CS_NDRANGE_4_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // GLOBALSIZE_Z = local_z * grid_z, GLOBALOFF_Z = 0
        ldr w9, [x20, CsDispatchDesc.grid_z]
        mul w2, w24, w9
        mov x0, x19
        movi w1, csreg.SP_CS_NDRANGE_5_OFFSET
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, csreg.SP_CS_NDRANGE_6_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // KERNEL_GROUP_X/Y/Z and SP_CS_NDRANGE_7
        mov x0, x19
        movi w1, csreg.SP_CS_KERNEL_GROUP_X_OFFSET
        ldr w2, [x20, CsDispatchDesc.grid_x]
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, csreg.SP_CS_KERNEL_GROUP_Y_OFFSET
        ldr w2, [x20, CsDispatchDesc.grid_y]
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, csreg.SP_CS_KERNEL_GROUP_Z_OFFSET
        ldr w2, [x20, CsDispatchDesc.grid_z]
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, csreg.SP_CS_NDRANGE_7_OFFSET
        mov w2, w26
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // 10. CP_EXEC_CS(grid_x, grid_y, grid_z) + CACHE_FLUSH7 + WAIT_MEM_WRITES + WAIT_FOR_IDLE
        mov x0, x19
        ldr w1, [x20, CsDispatchDesc.grid_x]
        ldr w2, [x20, CsDispatchDesc.grid_y]
        ldr w3, [x20, CsDispatchDesc.grid_z]
        bl pm4.pm4_emit_exec_cs
        and x25, x25, x0

        mov x0, x19
        mov w1, pm4r.CACHE_FLUSH7
        bl pm4.pm4_emit_event_write7_bare
        and x25, x25, x0

        mov x0, x19
        bl pm4.pm4_emit_wait_mem_writes
        and x25, x25, x0

        mov x0, x19
        bl pm4.pm4_emit_wait_for_idle
        and x25, x25, x0
        cbz x25, .fail

        mov x0, 1
        b .done

    .fail:
        str x27, [x19, pm4.Pm4Stream.dwords]   // atomic rollback on any overflow or invalid arg
        mov x0, 0
    .done:
    end
    ret

end
end
