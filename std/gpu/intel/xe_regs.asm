// std/gpu/intel/xe_regs.asm — Layer 0: Intel Display Engine (Gen12/Xe) Bare-Metal MMIO Offsets & Masks
// Dependencies: none (strictly freestanding Layer 0, dual-arch, 0 bytes emitted on import).

module_version 1, 0, 0

// ============================================================================
// Pipe / Transcoder Timing Registers (Pipe A base; +PIPE_STRIDE per pipe B/C/D)
// ============================================================================

PIPE_STRIDE = 0x1000

TRANS_HTOTAL_A = 0x60000
TRANS_HBLANK_A = 0x60004
TRANS_HSYNC_A  = 0x60008
TRANS_VTOTAL_A = 0x6000c
TRANS_VBLANK_A = 0x60010
TRANS_VSYNC_A  = 0x60014
PIPE_SRCSZ_A   = 0x6001c
TRANS_CONF_A   = 0x70008

TRANS_CONF_ENABLE     = 1 << 31
TRANS_CONF_STATE      = 1 << 30
TRANS_CONF_INTERLACED = 1 << 21

// ============================================================================
// Universal Plane Registers (Plane 1A base; +0x100 per plane, +0x1000 per pipe)
// ============================================================================

PLANE_STRIDE_OFF = 0x100

PLANE_CTL_1_A    = 0x70180
PLANE_STRIDE_1_A = 0x70188
PLANE_POS_1_A    = 0x7018c
PLANE_SIZE_1_A   = 0x70190
PLANE_SURF_1_A   = 0x7019c
PLANE_OFFSET_1_A = 0x701a4

PLANE_CTL_ENABLE        = 1 << 31
PLANE_CTL_FMT_XRGB8888  = 0x04 << 24
PLANE_CTL_FMT_ARGB8888  = 0x04 << 24
PLANE_CTL_FMT_RGBX1010102 = 0x08 << 24
PLANE_CTL_TILING_LINEAR = 0 << 10
PLANE_CTL_TILING_X      = 1 << 10
PLANE_CTL_TILING_Y      = 4 << 10
PLANE_CTL_TILING_4      = 5 << 10

// ============================================================================
// Digital Display Interface (DDI) & Transcoder DDI Function Control
// ============================================================================

DDI_BUF_STRIDE = 0x100

DDI_BUF_CTL_A        = 0x64000
DDI_BUF_CTL_ENABLE   = 1 << 31
DDI_BUF_PORT_WIDTH_1 = 0 << 1
DDI_BUF_PORT_WIDTH_2 = 1 << 1
DDI_BUF_PORT_WIDTH_4 = 3 << 1
DDI_BUF_IS_IDLE      = 1 << 7

TRANS_DDI_FUNC_CTL_A = 0x60400
TRANS_DDI_ENABLE     = 1 << 31
TRANS_DDI_MODE_HDMI  = 0 << 24
TRANS_DDI_MODE_DVI   = 1 << 24
TRANS_DDI_MODE_DP_SST = 2 << 24
TRANS_DDI_MODE_DP_MST = 3 << 24
TRANS_DDI_BPC_8      = 0 << 20
TRANS_DDI_BPC_10     = 1 << 20
TRANS_DDI_BPC_6      = 2 << 20
TRANS_DDI_BPC_12     = 3 << 20

// ============================================================================
// GMBUS (I2C / DDC EDID Controller)
// ============================================================================

GMBUS0 = 0xc5100 // clock / port select
GMBUS1 = 0xc5104 // command / status
GMBUS2 = 0xc5108 // status
GMBUS3 = 0xc510c // data buffer (4 bytes)
GMBUS4 = 0xc5110 // interrupt mask
GMBUS5 = 0xc5120 // 2-byte index

GMBUS_SW_CLR_INT = 1 << 31
GMBUS_SW_RDY     = 1 << 30
GMBUS_CYCLE_WAIT = 1 << 25
GMBUS_CYCLE_STOP = 1 << 27
GMBUS_INUSE      = 1 << 15
GMBUS_HW_WAIT    = 1 << 14
GMBUS_HW_RDY     = 1 << 11
GMBUS_SATOER     = 1 << 10
GMBUS_ACTIVE     = 1 << 9

// ============================================================================
// DisplayPort AUX Channel (AUX A base; +DP_AUX_STRIDE per port)
// ============================================================================

DP_AUX_STRIDE = 0x100

DP_AUX_CH_CTL_A   = 0x64010
DP_AUX_CH_DATA1_A = 0x64014
DP_AUX_CH_DATA2_A = 0x64018
DP_AUX_CH_DATA3_A = 0x6401c
DP_AUX_CH_DATA4_A = 0x64020
DP_AUX_CH_DATA5_A = 0x64024

DP_AUX_SEND_BUSY     = 1 << 31
DP_AUX_DONE          = 1 << 30
DP_AUX_IRQ_ON_DONE   = 1 << 29
DP_AUX_TIMEOUT_ERROR = 1 << 28
DP_AUX_RECV_ERROR    = 1 << 25
DP_AUX_MSG_SIZE_SHIFT = 20

// ============================================================================
// eDP Panel Power Sequencer & South Backlight PWM
// ============================================================================

PP_STATUS     = 0xc7200
PP_CONTROL    = 0xc7204
PP_ON_DELAYS  = 0xc7208
PP_OFF_DELAYS = 0xc720c

PP_ON_STATE       = 1 << 31
PP_POWER_TARGET   = 1 << 0
PP_VDD_OVERRIDE   = 1 << 3
PP_BACKLIGHT_EN   = 1 << 2

SBLC_PWM_CTL1   = 0xc8250
SBLC_PWM_FREQ   = 0xc8254
SBLC_PWM_DUTY   = 0xc8258
SBLC_PWM_ENABLE = 1 << 31

// ============================================================================
// Display Engine Pipe Interrupts (Pipe A base; +0x10 per pipe)
// ============================================================================

DE_PIPE_ISR_A  = 0x44400
DE_PIPE_IMR_A  = 0x44404
DE_PIPE_IIR_A  = 0x44408
DE_PIPE_IER_A  = 0x4440c
DE_PIPE_VBLANK = 1 << 0
DE_PIPE_FLIP   = 1 << 3
