// tools/defogger/stub/gpu/rdna2_isa.asm — Pure Sapphire RDNA2 (GFX10.3) Scalar ISA Encoding Constants
// Zero bytes emitted on import. All encodings verified bit-for-bit against
// `llvm-mc -triple=amdgcn-amd-amdhsa -mcpu=gfx1030 --show-encoding` and decoded by
// `tools/defogger/arch/gpu/rdna/decode.asm`.

// ---- Scalar Register Numbers (GFX10.3) ----
RDNA2_VCC_LO   = 0x6A
RDNA2_VCC_HI   = 0x6B
RDNA2_TTMP0    = 0x6C
RDNA2_TTMP1    = 0x6D
RDNA2_TTMP2    = 0x6E
RDNA2_TTMP3    = 0x6F
RDNA2_TTMP4    = 0x70
RDNA2_TTMP5    = 0x71
RDNA2_TTMP6    = 0x72
RDNA2_TTMP7    = 0x73
RDNA2_TTMP8    = 0x74
RDNA2_TTMP9    = 0x75
RDNA2_TTMP10   = 0x76
RDNA2_TTMP11   = 0x77
RDNA2_TTMP12   = 0x78
RDNA2_TTMP13   = 0x79
RDNA2_TTMP14   = 0x7A
RDNA2_TTMP15   = 0x7B
RDNA2_M0       = 0x7C
RDNA2_EXEC_LO  = 0x7E
RDNA2_EXEC_HI  = 0x7F
RDNA2_IMM0     = 0x80           // inline integer 0..64 = 0x80 + n
RDNA2_LIT32    = 0xFF           // 32-bit literal follows instruction word

// ---- Hardware Registers (imm16 = id | (offset << 6) | ((size - 1) << 11)) ----
RDNA2_HWREG_MODE     = 1 | (0 << 6) | (31 << 11)   // 0xF801
RDNA2_HWREG_STATUS   = 2 | (0 << 6) | (31 << 11)   // 0xF802
RDNA2_HWREG_TRAPSTS  = 3 | (0 << 6) | (31 << 11)   // 0xF803
RDNA2_HWREG_HW_ID1   = 23 | (0 << 6) | (31 << 11)  // 0xF817

// ---- s_sendmsg Message IDs ----
RDNA2_MSG_INTERRUPT    = 1
RDNA2_MSG_GET_DOORBELL = 10

// ---- SOP1 Opcodes: 0xBE800000 | (sdst << 16) | (op << 8) | ssrc0 ----
RDNA2_SOP1_MOV_B32     = 0xBE800300
RDNA2_SOP1_BITSET0_B32 = 0xBE801C00
RDNA2_SOP1_BITSET1_B32 = 0xBE801D00
RDNA2_SOP1_RFE_B64     = 0xBE802200

// ---- SOP2 Opcodes: 0x80000000 | (op << 23) | (sdst << 16) | (ssrc1 << 8) | ssrc0 ----
RDNA2_SOP2_ADD_U32     = 0x80000000
RDNA2_SOP2_ADDC_U32    = 0x82000000
RDNA2_SOP2_MIN_U32     = 0x83800000
RDNA2_SOP2_AND_B32     = 0x87000000
RDNA2_SOP2_AND_B64     = 0x87800000
RDNA2_SOP2_OR_B32      = 0x88000000
RDNA2_SOP2_ANDN2_B32   = 0x8A000000
RDNA2_SOP2_LSHL_B32    = 0x8F000000
RDNA2_SOP2_BFE_U32     = 0x93800000

// ---- SOPC Opcodes: 0xBF000000 | (op << 16) | (ssrc1 << 8) | ssrc0 ----
RDNA2_SOPC_CMP_EQ_U32  = 0xBF060000
RDNA2_SOPC_BITCMP0_B32 = 0xBF0C0000
RDNA2_SOPC_BITCMP1_B32 = 0xBF0D0000

// ---- SOPK Opcodes: 0xB0000000 | (op << 23) | (sdst << 16) | simm16 ----
RDNA2_SOPK_GETREG_B32  = 0xB9000000
RDNA2_SOPK_SETREG_B32  = 0xB9800000

// ---- SOPP Opcodes: 0xBF800000 | (op << 16) | simm16 ----
RDNA2_SOPP_NOP           = 0xBF800000
RDNA2_SOPP_ENDPGM        = 0xBF810000
RDNA2_SOPP_BRANCH        = 0xBF820000
RDNA2_SOPP_CBRANCH_SCC0  = 0xBF840000
RDNA2_SOPP_CBRANCH_SCC1  = 0xBF850000
RDNA2_SOPP_WAITCNT_LGKM0 = 0xBF8CC07F
RDNA2_SOPP_SENDMSG       = 0xBF900000
RDNA2_SOPP_TRAP          = 0xBF920000
RDNA2_SOPP_ICACHE_INV    = 0xBF930000
