// tools/defogger/stub/gpu/trap_gfx103.asm — kdb GFX10.3 (RDNA2) Second-Level GPU Trap Handler
// Pure Sapphire assembly (TBA machine code + TMA metadata layout).
// Installed via AMDKFD_IOC_SET_TRAP_HANDLER(tba_addr, tma_addr, gpu_id).
//
// Sources & ABI Compliance:
//   - Linux 7.2.15 drivers/gpu/drm/amd/amdkfd/cwsr_trap_handler_gfx10.asm (1st-level trap handler)
//   - Linux 7.2.15 drivers/gpu/drm/amd/amdkfd/kfd_int_process_v9.c (SQ_INTERRUPT_WORD_ENCODING_INST)
//   - ROCm/rocm-systems projects/rocr-runtime/runtime/hsa-runtime/core/runtime/trap_handler/trap_handler.s
//   - ROCm/rocm-systems projects/rocdbgapi/src/architecture.cpp (amdgcn_architecture_t / gfx10_architecture_t)
//
// Entry ABI from 1st-level CWSR trap handler (GFX10.3):
//   ttmp0     = PC[31:0]
//   ttmp1     = {0[0], PCRewind[5:0], HostTrap[0](b24), TrapId[7:0](b23:16), PC[47:32](b15:0)}
//   ttmp6     = {0[6:0], DispatchPktIndx[24:0]}
//   ttmp8..10 = WorkgroupId X, Y, Z
//   ttmp11    = {0[7:0], DebugEnabled[0](b23), 0[15:0], NoScratch[0], WaveIdInWG[5:0]}
//   ttmp12    = saved SQ_WAVE_STATUS
//   ttmp14:15 = 2nd-level TMA address
//   Scratch:    ttmp2..5, ttmp7, ttmp13

import "defogger/stub/gpu/rdna2_isa.asm" as r2

// ---- GFX10.3 Trap / Exception Bit Constants ----
KDB_GPU_TRAP_ID_BREAKPOINT          = 1
KDB_GPU_TRAP_ID_ABORT               = 2
KDB_GPU_TRAP_ID_DEBUGTRAP           = 3

KDB_SQ_WAVE_PC_HI_TRAP_ID_BFE       = 16 | (8 << 16)     // 0x00080010
KDB_SQ_WAVE_PC_HI_HT_SHIFT          = 24
KDB_SQ_WAVE_STATUS_HALT_SHIFT       = 13
KDB_SQ_WAVE_STATUS_HALT_BFE         = 13 | (1 << 16)     // 0x0001000D
KDB_SQ_WAVE_STATUS_SKIP_EXP_SHIFT   = 18
KDB_SQ_WAVE_TRAPSTS_MEM_VIOL_BIT    = 8
KDB_SQ_WAVE_TRAPSTS_ILL_INST_BIT    = 11
KDB_SQ_WAVE_TRAPSTS_XNACK_ERR_BIT   = 28
KDB_SQ_WAVE_TRAPSTS_MATH_MASK       = 0x7F
KDB_SQ_WAVE_MODE_EXCP_EN_SHIFT      = 12

KDB_TTMP6_SAVED_TRAP_ID_SHIFT       = 25
KDB_TTMP6_SAVED_TRAP_ID_BFE         = 25 | (4 << 16)     // 0x00040019
KDB_TTMP6_SAVED_HALT_SHIFT          = 29
KDB_TTMP6_WAVE_STOPPED_SHIFT        = 30
KDB_TTMP6_SAVE_CLEAR_MASK           = 0x3E000000         // bits 29:25
KDB_TTMP11_DEBUG_EN_SHIFT           = 23

KDB_DOORBELL_ID_SIZE                = 10
KDB_DOORBELL_ID_MASK                = 0x3FF

// m0 interrupt payload = (EC_QUEUE_WAVE_*_M0) | doorbell_id
KDB_EC_WAVE_ABORT_M0                = 1 << (KDB_DOORBELL_ID_SIZE + 0) // 0x0400
KDB_EC_WAVE_TRAP_M0                 = 1 << (KDB_DOORBELL_ID_SIZE + 1) // 0x0800
KDB_EC_WAVE_MATH_ERROR_M0           = 1 << (KDB_DOORBELL_ID_SIZE + 2) // 0x1000
KDB_EC_WAVE_ILLEGAL_INST_M0         = 1 << (KDB_DOORBELL_ID_SIZE + 3) // 0x2000
KDB_EC_WAVE_MEM_VIOL_M0             = 1 << (KDB_DOORBELL_ID_SIZE + 4) // 0x4000
KDB_EC_WAVE_APERTURE_VIOL_M0        = 1 << (KDB_DOORBELL_ID_SIZE + 5) // 0x8000

// ---- Second-Level TMA Metadata Layout (64 bytes, 256-byte aligned in GPU memory) ----
KDB_GPU_TMA_MAGIC                   = 0x4B444254         // "KDBT"
KDB_GPU_TMA_VERSION                 = 1

struct KdbGpuTma
    magic:      u32             // +0   KDB_GPU_TMA_MAGIC
    version:    u32             // +4   KDB_GPU_TMA_VERSION
    flags:      u32             // +8   bit0=icache_inv_on_exit
    reserved0:  u32             // +12
    tba_gpu_va: u64             // +16  installed 2nd-level TBA GPU VA
    tba_bytes:  u32             // +24  installed 2nd-level TBA size in bytes
    gpu_id:     u32             // +28  KFD gpu_id
    reserved1:  u64[4]          // +32..63
end
assert KdbGpuTma.SIZE == 64

region rodata, align=256

kdb_gpu_trap_gfx103_tba:
    // s_mov_b32 ttmp13, 0
    dword r2.RDNA2_SOP1_MOV_B32 | (r2.RDNA2_TTMP13 << 16) | (r2.RDNA2_IMM0 + 0)

    // s_bfe_u32 ttmp2, ttmp1, 0x00080010  (extract trap_id = ttmp1[23:16])
    dword r2.RDNA2_SOP2_BFE_U32 | (r2.RDNA2_TTMP2 << 16) | (r2.RDNA2_LIT32 << 8) | r2.RDNA2_TTMP1
    dword KDB_SQ_WAVE_PC_HI_TRAP_ID_BFE
    // s_cbranch_scc0 .no_skip_debugtrap
    dword r2.RDNA2_SOPP_CBRANCH_SCC0 | (((.no_skip_debugtrap - ($ + 4)) >> 2) & 0xFFFF)

    // s_bitcmp1_b32 ttmp1, 24  (ignore host trap on GFX10.3)
    dword r2.RDNA2_SOPC_BITCMP1_B32 | ((r2.RDNA2_IMM0 + KDB_SQ_WAVE_PC_HI_HT_SHIFT) << 8) | r2.RDNA2_TTMP1
    // s_cbranch_scc1 .no_skip_debugtrap
    dword r2.RDNA2_SOPP_CBRANCH_SCC1 | (((.no_skip_debugtrap - ($ + 4)) >> 2) & 0xFFFF)

    // Software s_trap: advance PC by +4 except for TRAP_ID_ABORT (2)
    // s_cmp_eq_u32 ttmp2, 2
    dword r2.RDNA2_SOPC_CMP_EQ_U32 | ((r2.RDNA2_IMM0 + KDB_GPU_TRAP_ID_ABORT) << 8) | r2.RDNA2_TTMP2
    // s_cbranch_scc1 .skip_advance_pc
    dword r2.RDNA2_SOPP_CBRANCH_SCC1 | (((.skip_advance_pc - ($ + 4)) >> 2) & 0xFFFF)
    // s_add_u32 ttmp0, ttmp0, 4
    dword r2.RDNA2_SOP2_ADD_U32 | (r2.RDNA2_TTMP0 << 16) | ((r2.RDNA2_IMM0 + 4) << 8) | r2.RDNA2_TTMP0
    // s_addc_u32 ttmp1, ttmp1, 0
    dword r2.RDNA2_SOP2_ADDC_U32 | (r2.RDNA2_TTMP1 << 16) | ((r2.RDNA2_IMM0 + 0) << 8) | r2.RDNA2_TTMP1

.skip_advance_pc:
    // If TRAP_ID_DEBUGTRAP (3) and debugger is NOT attached (ttmp11[23] == 0), skip
    // s_cmp_eq_u32 ttmp2, 3
    dword r2.RDNA2_SOPC_CMP_EQ_U32 | ((r2.RDNA2_IMM0 + KDB_GPU_TRAP_ID_DEBUGTRAP) << 8) | r2.RDNA2_TTMP2
    // s_cbranch_scc0 .no_skip_debugtrap
    dword r2.RDNA2_SOPP_CBRANCH_SCC0 | (((.no_skip_debugtrap - ($ + 4)) >> 2) & 0xFFFF)
    // s_bitcmp0_b32 ttmp11, 23
    dword r2.RDNA2_SOPC_BITCMP0_B32 | ((r2.RDNA2_IMM0 + KDB_TTMP11_DEBUG_EN_SHIFT) << 8) | r2.RDNA2_TTMP11
    // s_cbranch_scc0 .no_skip_debugtrap
    dword r2.RDNA2_SOPP_CBRANCH_SCC0 | (((.no_skip_debugtrap - ($ + 4)) >> 2) & 0xFFFF)
    // s_branch .exit_trap
    dword r2.RDNA2_SOPP_BRANCH | (((.exit_trap - ($ + 4)) >> 2) & 0xFFFF)

.no_skip_debugtrap:
    // Save trap_id (clamped 0..15) and STATUS.HALT into ttmp6[29:25]
    // s_andn2_b32 ttmp6, ttmp6, 0x3E000000
    dword r2.RDNA2_SOP2_ANDN2_B32 | (r2.RDNA2_TTMP6 << 16) | (r2.RDNA2_LIT32 << 8) | r2.RDNA2_TTMP6
    dword KDB_TTMP6_SAVE_CLEAR_MASK
    // s_bfe_u32 ttmp2, ttmp1, 0x00080010
    dword r2.RDNA2_SOP2_BFE_U32 | (r2.RDNA2_TTMP2 << 16) | (r2.RDNA2_LIT32 << 8) | r2.RDNA2_TTMP1
    dword KDB_SQ_WAVE_PC_HI_TRAP_ID_BFE
    // s_min_u32 ttmp2, ttmp2, 15
    dword r2.RDNA2_SOP2_MIN_U32 | (r2.RDNA2_TTMP2 << 16) | ((r2.RDNA2_IMM0 + 15) << 8) | r2.RDNA2_TTMP2
    // s_lshl_b32 ttmp2, ttmp2, 25
    dword r2.RDNA2_SOP2_LSHL_B32 | (r2.RDNA2_TTMP2 << 16) | ((r2.RDNA2_IMM0 + KDB_TTMP6_SAVED_TRAP_ID_SHIFT) << 8) | r2.RDNA2_TTMP2
    // s_or_b32 ttmp6, ttmp6, ttmp2
    dword r2.RDNA2_SOP2_OR_B32 | (r2.RDNA2_TTMP6 << 16) | (r2.RDNA2_TTMP2 << 8) | r2.RDNA2_TTMP6
    // s_bfe_u32 ttmp2, ttmp12, 0x0001000D
    dword r2.RDNA2_SOP2_BFE_U32 | (r2.RDNA2_TTMP2 << 16) | (r2.RDNA2_LIT32 << 8) | r2.RDNA2_TTMP12
    dword KDB_SQ_WAVE_STATUS_HALT_BFE
    // s_lshl_b32 ttmp2, ttmp2, 29
    dword r2.RDNA2_SOP2_LSHL_B32 | (r2.RDNA2_TTMP2 << 16) | ((r2.RDNA2_IMM0 + KDB_TTMP6_SAVED_HALT_SHIFT) << 8) | r2.RDNA2_TTMP2
    // s_or_b32 ttmp6, ttmp6, ttmp2
    dword r2.RDNA2_SOP2_OR_B32 | (r2.RDNA2_TTMP6 << 16) | (r2.RDNA2_TTMP2 << 8) | r2.RDNA2_TTMP6

    // Query queue doorbell_id via MSG_GET_DOORBELL (preserving EXEC in ttmp2:ttmp3)
    // s_mov_b32 ttmp2, exec_lo
    dword r2.RDNA2_SOP1_MOV_B32 | (r2.RDNA2_TTMP2 << 16) | r2.RDNA2_EXEC_LO
    // s_mov_b32 ttmp3, exec_hi
    dword r2.RDNA2_SOP1_MOV_B32 | (r2.RDNA2_TTMP3 << 16) | r2.RDNA2_EXEC_HI
    // s_mov_b32 exec_lo, 0x80000000
    dword r2.RDNA2_SOP1_MOV_B32 | (r2.RDNA2_EXEC_LO << 16) | r2.RDNA2_LIT32
    dword 0x80000000
    // s_sendmsg sendmsg(MSG_GET_DOORBELL)
    dword r2.RDNA2_SOPP_SENDMSG | r2.RDNA2_MSG_GET_DOORBELL
.wait_doorbell:
    // s_nop 7
    dword r2.RDNA2_SOPP_NOP | 7
    // s_bitcmp0_b32 exec_lo, 31
    dword r2.RDNA2_SOPC_BITCMP0_B32 | ((r2.RDNA2_IMM0 + 31) << 8) | r2.RDNA2_EXEC_LO
    // s_cbranch_scc0 .wait_doorbell  (-3 dwords = 0xFFFD)
    dword r2.RDNA2_SOPP_CBRANCH_SCC0 | (((.wait_doorbell - ($ + 4)) >> 2) & 0xFFFF)
    // s_mov_b32 exec_hi, ttmp3
    dword r2.RDNA2_SOP1_MOV_B32 | (r2.RDNA2_EXEC_HI << 16) | r2.RDNA2_TTMP3
    // s_and_b32 ttmp3, exec_lo, 0x3FF
    dword r2.RDNA2_SOP2_AND_B32 | (r2.RDNA2_TTMP3 << 16) | (r2.RDNA2_LIT32 << 8) | r2.RDNA2_EXEC_LO
    dword KDB_DOORBELL_ID_MASK
    // s_mov_b32 exec_lo, ttmp2
    dword r2.RDNA2_SOP1_MOV_B32 | (r2.RDNA2_EXEC_LO << 16) | r2.RDNA2_TTMP2

    // Classify TRAPSTS -> EC_QUEUE_WAVE_*_M0 bits in ttmp3
    // s_getreg_b32 ttmp2, hwreg(HW_REG_TRAPSTS)
    dword r2.RDNA2_SOPK_GETREG_B32 | (r2.RDNA2_TTMP2 << 16) | r2.RDNA2_HWREG_TRAPSTS

    // XNACK_ERROR -> EC_QUEUE_WAVE_MEMORY_VIOLATION
    // s_bitcmp1_b32 ttmp2, 28
    dword r2.RDNA2_SOPC_BITCMP1_B32 | ((r2.RDNA2_IMM0 + KDB_SQ_WAVE_TRAPSTS_XNACK_ERR_BIT) << 8) | r2.RDNA2_TTMP2
    // s_cbranch_scc0 .not_mem_viol
    dword r2.RDNA2_SOPP_CBRANCH_SCC0 | (((.not_mem_viol - ($ + 4)) >> 2) & 0xFFFF)
    // s_or_b32 ttmp3, ttmp3, KDB_EC_WAVE_MEM_VIOL_M0
    dword r2.RDNA2_SOP2_OR_B32 | (r2.RDNA2_TTMP3 << 16) | (r2.RDNA2_LIT32 << 8) | r2.RDNA2_TTMP3
    dword KDB_EC_WAVE_MEM_VIOL_M0
    // s_branch .not_aperture_viol
    dword r2.RDNA2_SOPP_BRANCH | (((.not_aperture_viol - ($ + 4)) >> 2) & 0xFFFF)

.not_mem_viol:
    // MEM_VIOL (with XNACK_ERROR==0) -> EC_QUEUE_WAVE_APERTURE_VIOLATION
    // s_bitcmp1_b32 ttmp2, 8
    dword r2.RDNA2_SOPC_BITCMP1_B32 | ((r2.RDNA2_IMM0 + KDB_SQ_WAVE_TRAPSTS_MEM_VIOL_BIT) << 8) | r2.RDNA2_TTMP2
    // s_cbranch_scc0 .not_aperture_viol
    dword r2.RDNA2_SOPP_CBRANCH_SCC0 | (((.not_aperture_viol - ($ + 4)) >> 2) & 0xFFFF)
    // s_or_b32 ttmp3, ttmp3, KDB_EC_WAVE_APERTURE_VIOL_M0
    dword r2.RDNA2_SOP2_OR_B32 | (r2.RDNA2_TTMP3 << 16) | (r2.RDNA2_LIT32 << 8) | r2.RDNA2_TTMP3
    dword KDB_EC_WAVE_APERTURE_VIOL_M0

.not_aperture_viol:
    // ILLEGAL_INST -> EC_QUEUE_WAVE_ILLEGAL_INSTRUCTION
    // s_bitcmp1_b32 ttmp2, 11
    dword r2.RDNA2_SOPC_BITCMP1_B32 | ((r2.RDNA2_IMM0 + KDB_SQ_WAVE_TRAPSTS_ILL_INST_BIT) << 8) | r2.RDNA2_TTMP2
    // s_cbranch_scc0 .not_ill_inst
    dword r2.RDNA2_SOPP_CBRANCH_SCC0 | (((.not_ill_inst - ($ + 4)) >> 2) & 0xFFFF)
    // s_or_b32 ttmp3, ttmp3, KDB_EC_WAVE_ILLEGAL_INST_M0
    dword r2.RDNA2_SOP2_OR_B32 | (r2.RDNA2_TTMP3 << 16) | (r2.RDNA2_LIT32 << 8) | r2.RDNA2_TTMP3
    dword KDB_EC_WAVE_ILLEGAL_INST_M0

.not_ill_inst:
    // Maskable math exceptions: (TRAPSTS[6:0] << 12) & MODE
    // s_and_b32 ttmp2, ttmp2, 0x7F
    dword r2.RDNA2_SOP2_AND_B32 | (r2.RDNA2_TTMP2 << 16) | (r2.RDNA2_LIT32 << 8) | r2.RDNA2_TTMP2
    dword KDB_SQ_WAVE_TRAPSTS_MATH_MASK
    // s_cbranch_scc0 .not_math_excp
    dword r2.RDNA2_SOPP_CBRANCH_SCC0 | (((.not_math_excp - ($ + 4)) >> 2) & 0xFFFF)
    // s_getreg_b32 ttmp7, hwreg(HW_REG_MODE)
    dword r2.RDNA2_SOPK_GETREG_B32 | (r2.RDNA2_TTMP7 << 16) | r2.RDNA2_HWREG_MODE
    // s_lshl_b32 ttmp2, ttmp2, 12
    dword r2.RDNA2_SOP2_LSHL_B32 | (r2.RDNA2_TTMP2 << 16) | ((r2.RDNA2_IMM0 + KDB_SQ_WAVE_MODE_EXCP_EN_SHIFT) << 8) | r2.RDNA2_TTMP2
    // s_and_b32 ttmp2, ttmp2, ttmp7
    dword r2.RDNA2_SOP2_AND_B32 | (r2.RDNA2_TTMP2 << 16) | (r2.RDNA2_TTMP7 << 8) | r2.RDNA2_TTMP2
    // s_cbranch_scc0 .not_math_excp
    dword r2.RDNA2_SOPP_CBRANCH_SCC0 | (((.not_math_excp - ($ + 4)) >> 2) & 0xFFFF)
    // s_or_b32 ttmp3, ttmp3, KDB_EC_WAVE_MATH_ERROR_M0
    dword r2.RDNA2_SOP2_OR_B32 | (r2.RDNA2_TTMP3 << 16) | (r2.RDNA2_LIT32 << 8) | r2.RDNA2_TTMP3
    dword KDB_EC_WAVE_MATH_ERROR_M0

.not_math_excp:
    // TRAP_ID_ABORT (2) -> EC_QUEUE_WAVE_ABORT
    // s_bfe_u32 ttmp2, ttmp6, 0x00040019
    dword r2.RDNA2_SOP2_BFE_U32 | (r2.RDNA2_TTMP2 << 16) | (r2.RDNA2_LIT32 << 8) | r2.RDNA2_TTMP6
    dword KDB_TTMP6_SAVED_TRAP_ID_BFE
    // s_cmp_eq_u32 ttmp2, 2
    dword r2.RDNA2_SOPC_CMP_EQ_U32 | ((r2.RDNA2_IMM0 + KDB_GPU_TRAP_ID_ABORT) << 8) | r2.RDNA2_TTMP2
    // s_cbranch_scc0 .not_abort
    dword r2.RDNA2_SOPP_CBRANCH_SCC0 | (((.not_abort - ($ + 4)) >> 2) & 0xFFFF)
    // s_or_b32 ttmp3, ttmp3, KDB_EC_WAVE_ABORT_M0
    dword r2.RDNA2_SOP2_OR_B32 | (r2.RDNA2_TTMP3 << 16) | (r2.RDNA2_LIT32 << 8) | r2.RDNA2_TTMP3
    dword KDB_EC_WAVE_ABORT_M0

.not_abort:
    // Default (s_trap 1/3/4..255, single-step MODE.DEBUG_EN, watchpoint): EC_QUEUE_WAVE_TRAP
    // s_andn2_b32 ttmp2, ttmp3, 0x3FF
    dword r2.RDNA2_SOP2_ANDN2_B32 | (r2.RDNA2_TTMP2 << 16) | (r2.RDNA2_LIT32 << 8) | r2.RDNA2_TTMP3
    dword KDB_DOORBELL_ID_MASK
    // s_cbranch_scc1 .send_interrupt
    dword r2.RDNA2_SOPP_CBRANCH_SCC1 | (((.send_interrupt - ($ + 4)) >> 2) & 0xFFFF)
    // s_or_b32 ttmp3, ttmp3, KDB_EC_WAVE_TRAP_M0
    dword r2.RDNA2_SOP2_OR_B32 | (r2.RDNA2_TTMP3 << 16) | (r2.RDNA2_LIT32 << 8) | r2.RDNA2_TTMP3
    dword KDB_EC_WAVE_TRAP_M0

.send_interrupt:
    // Notify KFD host via MSG_INTERRUPT with m0 = (ec_mask << 10) | doorbell_id
    // s_mov_b32 ttmp2, m0
    dword r2.RDNA2_SOP1_MOV_B32 | (r2.RDNA2_TTMP2 << 16) | r2.RDNA2_M0
    // s_mov_b32 m0, ttmp3
    dword r2.RDNA2_SOP1_MOV_B32 | (r2.RDNA2_M0 << 16) | r2.RDNA2_TTMP3
    // s_nop 0
    dword r2.RDNA2_SOPP_NOP | 0
    // s_sendmsg sendmsg(MSG_INTERRUPT)
    dword r2.RDNA2_SOPP_SENDMSG | r2.RDNA2_MSG_INTERRUPT
    // s_waitcnt lgkmcnt(0)
    dword r2.RDNA2_SOPP_WAITCNT_LGKM0
    // s_mov_b32 m0, ttmp2
    dword r2.RDNA2_SOP1_MOV_B32 | (r2.RDNA2_M0 << 16) | r2.RDNA2_TTMP2

    // Halt wave in place (GFX10.3 does not park waves; ttmp0:ttmp1 holds exact wave PC)
    // s_bitset1_b32 ttmp6, 30
    dword r2.RDNA2_SOP1_BITSET1_B32 | (r2.RDNA2_TTMP6 << 16) | (r2.RDNA2_IMM0 + KDB_TTMP6_WAVE_STOPPED_SHIFT)
    // s_bitset1_b32 ttmp12, 13
    dword r2.RDNA2_SOP1_BITSET1_B32 | (r2.RDNA2_TTMP12 << 16) | (r2.RDNA2_IMM0 + KDB_SQ_WAVE_STATUS_HALT_SHIFT)
    // s_bitset1_b32 ttmp12, 18
    dword r2.RDNA2_SOP1_BITSET1_B32 | (r2.RDNA2_TTMP12 << 16) | (r2.RDNA2_IMM0 + KDB_SQ_WAVE_STATUS_SKIP_EXP_SHIFT)

.exit_trap:
    // Restore STATUS.EXECZ & STATUS.VCCZ (not writable via s_setreg_b32), invalidate SQC I$, RFE
    // s_and_b64 exec, exec, exec
    dword r2.RDNA2_SOP2_AND_B64 | (r2.RDNA2_EXEC_LO << 16) | (r2.RDNA2_EXEC_LO << 8) | r2.RDNA2_EXEC_LO
    // s_and_b64 vcc, vcc, vcc
    dword r2.RDNA2_SOP2_AND_B64 | (r2.RDNA2_VCC_LO << 16) | (r2.RDNA2_VCC_LO << 8) | r2.RDNA2_VCC_LO
    // s_setreg_b32 hwreg(HW_REG_STATUS), ttmp12
    dword r2.RDNA2_SOPK_SETREG_B32 | (r2.RDNA2_TTMP12 << 16) | r2.RDNA2_HWREG_STATUS
    // s_icache_inv
    dword r2.RDNA2_SOPP_ICACHE_INV
    // s_rfe_b64 ttmp[0:1]
    dword r2.RDNA2_SOP1_RFE_B64 | r2.RDNA2_TTMP0

kdb_gpu_trap_gfx103_tba_end:
    align 256
kdb_gpu_trap_gfx103_tba_padded_end:

end

KDB_GPU_TRAP_GFX103_CODE_BYTES = kdb_gpu_trap_gfx103_tba_end - kdb_gpu_trap_gfx103_tba
KDB_GPU_TRAP_GFX103_ALLOC_BYTES = kdb_gpu_trap_gfx103_tba_padded_end - kdb_gpu_trap_gfx103_tba
