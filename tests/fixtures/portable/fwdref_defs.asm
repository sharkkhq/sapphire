// Shared constant definitions for two-module forward-reference portable fixtures
ALU_SM      = 16
ALU_LG      = 4095
ALU_CHAIN   = ALU_CHAIN_B + 4
ALU_CHAIN_B = 12
CMP_SM      = 7
CMP_LG      = 4095
MOV_POS     = 65535
MOV_NEG     = -65536
LOG64_MASK  = ~7
LOG64_BYTE  = 0xff
LOG32_MASK  = 0xfffffff8
SH_ONE      = 1
SH_63       = 63
SH_31       = 31
DISP_SM     = 16
DISP_LG     = 256
STK_OFF     = 8

// Out-of-range / invalid constants for negative forward-reference fixtures
BAD_ALU     = 4096
BAD_MOV     = 65536
BAD_LOG_A64 = 5
BAD_LOG_X64 = 0x80000000
BAD_SH_ZERO = 0
BAD_SH_32   = 32
BAD_STK     = 16
BAD_DISP    = 5000
