// Constants-only subset of src/x86_enc.asm for WP20b difftest / standalone contracts
XR_NONE = 0
XR_GP8  = 1
XR_GP8H = 2
XR_GP16 = 3
XR_GP32 = 4
XR_GP64 = 5
XR_SEG  = 6
XR_CR   = 7
XR_DR   = 8
XR_XMM  = 9
XR_RIP  = 10
XR_YMM  = 11
XR_ZMM  = 12
XR_K    = 13
XR_MM   = 14
XR_ST   = 15

XOP_NONE    = 0
XOP_REG     = 1
XOP_MEM     = 2
XOP_IMM     = 3
XOP_FAR_PTR = 4

XO_KIND     = 0
XO_LINE     = 8
XO_SZHINT   = 16
XO_BRHINT   = 24
XO_RCLS     = 32
XO_RNUM     = 40
XO_BASE_CLS = 48
XO_BASE_NUM = 56
XO_IDX_CLS  = 64
XO_IDX_NUM  = 72
XO_SCALE    = 80
XO_DISP     = 88
XO_SIZE     = 96

XI_MNEM     = 0
XI_FILE     = 8
XI_LINE     = 16
XI_LOCK     = 24
XI_REP      = 32
XI_ASZ      = 40
XI_OSZ      = 48
XI_NOPS     = 56
XI_OPS      = 64
XI_SIZE     = 448
