// std/gpu/adreno/a7xx_3d_regs.asm — Layer 0: Adreno A7xx Hardware 3D Rasterizer Register Constants
// Derived & verified against Mesa 25.1 freedreno/registers/adreno/{a6xx,adreno_pm4,adreno_common}.xml (variant=A7XX).
// Zero dependencies, dual-arch aarch64/x86, 0 bytes emitted on import.

module_version 1, 0, 0

// ---- Surface / Vertex Formats (a6xx_format) ----
FMT6_8_8_8_8_UNORM      = 0x30
FMT6_32_32_FLOAT        = 0x67
FMT6_32_32_32_FLOAT     = 0x74
FMT6_32_32_32_32_FLOAT  = 0x82

// ---- Depth Formats (a6xx_depth_format) ----
DEPTH6_NONE             = 0
DEPTH6_16               = 1
DEPTH6_24_8             = 2
DEPTH6_32               = 4

// ---- Color Swap (a3xx_color_swap) & Tile Mode ----
SWAP_WZYX               = 0
SWAP_WXYZ               = 1
SWAP_ZYXW               = 2
SWAP_XYZW               = 3
TILE6_LINEAR            = 0

// ---- Compare Functions (adreno_compare_func) ----
FUNC_NEVER              = 0
FUNC_LESS               = 1
FUNC_EQUAL              = 2
FUNC_LEQUAL             = 3
FUNC_GREATER            = 4
FUNC_NOTEQUAL           = 5
FUNC_GEQUAL             = 6
FUNC_ALWAYS             = 7

// ---- Binning / Raster Modes ----
BUFFERS_IN_SYSMEM       = 3
TYPE_TILED              = 0
LR_TB                   = 0
INVALID_REG             = 0xfc

// ---- CP_DRAW_INDX_OFFSET Initiator Fields ----
DI_PT_TRILIST           = 4
DI_PT_TRISTRIP          = 6
DI_PT_RECTLIST          = 8
DI_SRC_SEL_DMA          = 0
DI_SRC_SEL_AUTO_INDEX   = 2
DI_VIS_IGNORE           = 0
DI_VIS_USE              = 1
DI_INDEX_SIZE_8         = 0
DI_INDEX_SIZE_16        = 1
DI_INDEX_SIZE_32        = 2

// ---- CP_LOAD_STATE6 Opcodes, Blocks & Types for 3D Stages ----
CP_LOAD_STATE6_GEOM     = 0x32
CP_LOAD_STATE6_FRAG     = 0x34
SB6_FS_TEX              = 0x4
SB6_VS_SHADER           = 0x8
SB6_FS_SHADER           = 0xc
ST6_SHADER              = 0
ST6_CONSTANTS           = 1

// ---- TPL1 Texture / Sampler Enums (Mesa a6xx_enums.xml / a6xx_descriptors.xml) ----
A6XX_TEX_NEAREST        = 0
A6XX_TEX_LINEAR         = 1
A6XX_TEX_REPEAT         = 0
A6XX_TEX_CLAMP_TO_EDGE  = 1
A6XX_TEX_2D             = 1

// ---- GRAS (Geometry / Clip / Viewport / Setup / Scissor / LRZ) ----
GRAS_CL_CNTL_OFFSET                 = 0x8000
GRAS_VS_CL_CNTL_OFFSET              = 0x8001
GRAS_CNTL_OFFSET                    = 0x8005
GRAS_CL_GUARDBAND_CLIP_ADJ_OFFSET   = 0x8006
GRAS_UNKNOWN_8007_OFFSET            = 0x8007
GRAS_CL_VPORT_XOFFSET_0             = 0x8010
GRAS_CL_VPORT_XSCALE_0              = 0x8011
GRAS_CL_VPORT_YOFFSET_0             = 0x8012
GRAS_CL_VPORT_YSCALE_0              = 0x8013
GRAS_CL_VPORT_ZOFFSET_0             = 0x8014
GRAS_CL_VPORT_ZSCALE_0              = 0x8015
GRAS_CL_Z_CLAMP_MIN_0               = 0x8070
GRAS_CL_Z_CLAMP_MAX_0               = 0x8071
GRAS_SU_CNTL_OFFSET                 = 0x8090
GRAS_SU_DEPTH_PLANE_CNTL_OFFSET     = 0x8094
GRAS_SU_DEPTH_BUFFER_INFO_OFFSET    = 0x8098
GRAS_SU_CONSERVATIVE_RAS_CNTL_OFF   = 0x8099
GRAS_VS_LAYER_CNTL_OFFSET           = 0x809b
GRAS_SC_CNTL_OFFSET                 = 0x80a0
GRAS_BIN_CONTROL_OFFSET             = 0x80a1
GRAS_RAS_MSAA_CNTL_OFFSET           = 0x80a2
GRAS_DEST_MSAA_CNTL_OFFSET          = 0x80a3
GRAS_SC_SCREEN_SCISSOR_TL_0         = 0x80b0
GRAS_SC_SCREEN_SCISSOR_BR_0         = 0x80b1
GRAS_SC_VIEWPORT_SCISSOR_TL_0       = 0x80d0
GRAS_SC_VIEWPORT_SCISSOR_BR_0       = 0x80d1
GRAS_SC_WINDOW_SCISSOR_TL_OFFSET    = 0x80f0
GRAS_SC_WINDOW_SCISSOR_BR_OFFSET    = 0x80f1
GRAS_FSR_CONFIG_OFFSET              = 0x80f4
GRAS_LRZ_CNTL_OFFSET                = 0x8100
GRAS_LRZ_CNTL2_OFFSET               = 0x810b
GRAS_UNKNOWN_8110_OFFSET            = 0x8110
GRAS_LRZ_DEPTH_BUFFER_INFO_OFFSET   = 0x8113
GRAS_SU_DEPTH_CNTL_OFFSET           = 0x8114
GRAS_SU_STENCIL_CNTL_OFFSET         = 0x8115
GRAS_SU_RENDER_CNTL_OFFSET          = 0x8116

// ---- RB (Render Backend: MRT0, Blend, Depth/Stencil, MSAA, CCU) ----
RB_BIN_CONTROL_OFFSET               = 0x8800
RB_RENDER_CNTL_OFFSET               = 0x8801
RB_RAS_MSAA_CNTL_OFFSET             = 0x8802
RB_DEST_MSAA_CNTL_OFFSET            = 0x8803
RB_RENDER_CONTROL0_OFFSET           = 0x8809
RB_RENDER_CONTROL1_OFFSET           = 0x880a
RB_FS_OUTPUT_CNTL0_OFFSET           = 0x880b
RB_FS_OUTPUT_CNTL1_OFFSET           = 0x880c
RB_RENDER_COMPONENTS_OFFSET         = 0x880d
RB_DITHER_CNTL_OFFSET               = 0x880e
RB_SRGB_CNTL_OFFSET                 = 0x880f
RB_UNKNOWN_8811_OFFSET              = 0x8811
RB_UNKNOWN_8812_OFFSET              = 0x8812
RB_MRT_CONTROL_0                    = 0x8820
RB_MRT_BLEND_CONTROL_0              = 0x8821
RB_MRT_BUF_INFO_0                   = 0x8822
RB_MRT_PITCH_0                      = 0x8823
RB_MRT_ARRAY_PITCH_0                = 0x8824
RB_MRT_BASE_0                       = 0x8825
RB_MRT_BASE_GMEM_0                  = 0x8827
RB_ALPHA_CONTROL_OFFSET             = 0x8864
RB_BLEND_CNTL_OFFSET                = 0x8865
RB_DEPTH_PLANE_CNTL_OFFSET          = 0x8870
RB_DEPTH_CNTL_OFFSET                = 0x8871
RB_DEPTH_BUFFER_INFO_OFFSET         = 0x8872
RB_DEPTH_BUFFER_PITCH_OFFSET        = 0x8873
RB_DEPTH_BUFFER_ARRAY_PITCH_OFFSET  = 0x8874
RB_DEPTH_BUFFER_BASE_OFFSET         = 0x8875
RB_DEPTH_BUFFER_BASE_GMEM_OFFSET    = 0x8877
RB_STENCIL_CONTROL_OFFSET           = 0x8880
RB_STENCILREF_OFFSET                = 0x8887
RB_STENCILMASK_OFFSET               = 0x8888
RB_STENCILWRMASK_OFFSET             = 0x8889
RB_WINDOW_OFFSET_OFFSET             = 0x8890
RB_SAMPLE_COUNT_CONTROL_OFFSET      = 0x8891
RB_LRZ_CNTL_OFFSET                  = 0x8898
RB_WINDOW_OFFSET2_OFFSET            = 0x88d4
RB_BLIT_CLEAR_MODE_OFFSET           = 0x88e4
RB_CCU_CNTL2_OFFSET                 = 0x88e5
RB_UNKNOWN_88F0_OFFSET              = 0x88f0
RB_FSR_CONFIG_OFFSET                = 0x88f4
RB_UNKNOWN_8E06_OFFSET              = 0x8e06
RB_CCU_CNTL_OFFSET                  = 0x8e07
RB_UNKNOWN_8E09_OFFSET              = 0x8e09

// ---- VPC & PC (Varying Parameter Cache & Primitive Controller) ----
VPC_VS_CLIP_CNTL_OFFSET             = 0x9101
VPC_VS_LAYER_CNTL_OFFSET            = 0x9104
PC_RASTER_CNTL_OFFSET               = 0x9107
VPC_PRIMITIVE_CNTL_0_OFFSET         = 0x9109
VPC_VARYING_INTERP_0                = 0x9200
VPC_VARYING_PS_REPL_0               = 0x9208
VPC_VAR_DISABLE_0                   = 0x9212
VPC_VS_PACK_OFFSET                  = 0x9301
VPC_CNTL_0_OFFSET                   = 0x9304
VPC_SO_DISABLE_OFFSET               = 0x9306
VPC_POLYGON_MODE2_OFFSET            = 0x9307
VPC_VS_CLIP_CNTL_V2_OFFSET          = 0x9311
VPC_VS_LAYER_CNTL_V2_OFFSET         = 0x9314
PC_RASTER_CNTL_V2_OFFSET            = 0x9317
PC_MODE_CNTL_OFFSET                 = 0x9804
PC_PS_CNTL_OFFSET                   = 0x9806
PC_POLYGON_MODE_OFFSET              = 0x9809
PC_DGEN_SU_CONSERVATIVE_RAS_CNTL    = 0x980a
PC_PRIMITIVE_CNTL_0_OFFSET          = 0x9b00
PC_VS_OUT_CNTL_OFFSET               = 0x9b01

// ---- VFD (Vertex Fetch & Decode) ----
VFD_CONTROL_0_OFFSET                = 0xa000
VFD_CONTROL_1_OFFSET                = 0xa001
VFD_CONTROL_2_OFFSET                = 0xa002
VFD_CONTROL_3_OFFSET                = 0xa003
VFD_CONTROL_4_OFFSET                = 0xa004
VFD_CONTROL_5_OFFSET                = 0xa005
VFD_CONTROL_6_OFFSET                = 0xa006
VFD_MODE_CNTL_OFFSET                = 0xa007
VFD_ADD_OFFSET_OFFSET               = 0xa009
VFD_INDEX_OFFSET_OFFSET             = 0xa00e
VFD_INSTANCE_START_OFFSET_OFFSET    = 0xa00f
VFD_FETCH_0_BASE                    = 0xa010
VFD_FETCH_0_SIZE                    = 0xa012
VFD_FETCH_0_STRIDE                  = 0xa013
VFD_DECODE_0_INSTR                  = 0xa090
VFD_DECODE_0_STEP_RATE              = 0xa091
VFD_DECODE_1_INSTR                  = 0xa092
VFD_DECODE_1_STEP_RATE              = 0xa093
VFD_DECODE_2_INSTR                  = 0xa094
VFD_DECODE_2_STEP_RATE              = 0xa095
VFD_DEST_CNTL_0                     = 0xa0d0
VFD_DEST_CNTL_1                     = 0xa0d1
VFD_DEST_CNTL_2                     = 0xa0d2

// ---- SP & HLSQ (Vertex Shader, Unused HS/DS/GS, Fragment Shader) ----
SP_VS_CTRL_REG0_OFFSET              = 0xa800
SP_VS_PRIMITIVE_CNTL_OFFSET         = 0xa802
SP_VS_OUT_0                         = 0xa803
SP_VS_OUT_1                         = 0xa804
SP_VS_VPC_DST_0                     = 0xa813
SP_VS_OBJ_FIRST_EXEC_OFFSET         = 0xa81b
SP_VS_OBJ_START_OFFSET              = 0xa81c
SP_VS_PVT_MEM_PARAM_OFFSET          = 0xa81e
SP_VS_PVT_MEM_ADDR_OFFSET           = 0xa81f
SP_VS_PVT_MEM_SIZE_OFFSET           = 0xa821
SP_VS_CONFIG_OFFSET                 = 0xa823
SP_VS_INSTRLEN_OFFSET               = 0xa824
SP_VS_PVT_MEM_HW_STACK_OFFSET       = 0xa825
HLSQ_VS_CNTL_OFFSET                 = 0xa827
SP_VS_VGPR_CONFIG_OFFSET            = 0xa82d
SP_HS_CONFIG_OFFSET                 = 0xa83b
HLSQ_HS_CNTL_OFFSET                 = 0xa83f
SP_DS_CONFIG_OFFSET                 = 0xa863
HLSQ_DS_CNTL_OFFSET                 = 0xa867
SP_GS_CONFIG_OFFSET                 = 0xa894
HLSQ_GS_CNTL_OFFSET                 = 0xa898

SP_FS_CTRL_REG0_OFFSET              = 0xa980
SP_FS_OBJ_FIRST_EXEC_OFFSET         = 0xa982
SP_FS_OBJ_START_OFFSET              = 0xa983
SP_FS_PVT_MEM_PARAM_OFFSET          = 0xa985
SP_FS_PVT_MEM_ADDR_OFFSET           = 0xa986
SP_FS_PVT_MEM_SIZE_OFFSET           = 0xa988
SP_BLEND_CNTL_OFFSET                = 0xa989
SP_SRGB_CNTL_OFFSET                 = 0xa98a
SP_FS_RENDER_COMPONENTS_OFFSET      = 0xa98b
SP_FS_OUTPUT_CNTL0_OFFSET           = 0xa98c
SP_FS_OUTPUT_CNTL1_OFFSET           = 0xa98d
SP_FS_OUTPUT_0                      = 0xa98e
SP_FS_MRT_0                         = 0xa996
SP_FS_PREFETCH_CNTL_OFFSET          = 0xa99e
SP_PS_TSIZE_OFFSET                  = 0xa9a7
SP_FS_PVT_MEM_HW_STACK_OFFSET       = 0xa9a9
HLSQ_FS_UNKNOWN_A9AA_OFFSET         = 0xa9aa
SP_DITHER_CNTL_OFFSET               = 0xa9ac
SP_FSR_CONFIG_OFFSET                = 0xa9ad
HLSQ_UNKNOWN_A9AE_OFFSET            = 0xa9ae
HLSQ_FS_CNTL_0_OFFSET               = 0xa9c6
HLSQ_CONTROL_1_REG_OFFSET           = 0xa9c7
HLSQ_CONTROL_2_REG_OFFSET           = 0xa9c8
HLSQ_CONTROL_3_REG_OFFSET           = 0xa9c9
HLSQ_CONTROL_4_REG_OFFSET           = 0xa9ca
HLSQ_CONTROL_5_REG_OFFSET           = 0xa9cb
SP_PS_SAMPLER_BASE_OFFSET           = 0xa9e0
SP_PS_TEXMEMOBJ_BASE_OFFSET         = 0xa9e4
SP_FS_VGPR_CONFIG_OFFSET            = 0xaa01
SP_PS_ALIASED_COMPONENTS_CTRL       = 0xaa02
SP_PS_ALIASED_COMPONENTS            = 0xaa03
SP_MODE_CONTROL_OFFSET              = 0xab00
HLSQ_FS_CNTL_OFFSET                 = 0xab03
SP_FS_CONFIG_OFFSET                 = 0xab04
SP_FS_INSTRLEN_OFFSET               = 0xab05
HLSQ_INVALIDATE_CMD_OFFSET          = 0xab1f
SP_WINDOW_OFFSET_OFFSET             = 0xab21
SP_PS_2D_WINDOW_OFFSET_OFFSET       = 0xb2d1
SP_TP_RAS_MSAA_CNTL_OFFSET          = 0xb300
SP_TP_DEST_MSAA_CNTL_OFFSET         = 0xb301
SP_TP_WINDOW_OFFSET_OFFSET          = 0xb307
TPL1_MODE_CNTL_OFFSET               = 0xb309

// ---- A2D (2D solid-fill blit) ----
GRAS_A2D_BLT_CNTL_OFFSET            = 0x8400
GRAS_A2D_DEST_TL_OFFSET             = 0x8405
GRAS_A2D_DEST_BR_OFFSET             = 0x8406
RB_A2D_BLT_CNTL_OFFSET             = 0x8c00
RB_A2D_PIXEL_CNTL_OFFSET            = 0x8c01
RB_A2D_DEST_BUFFER_INFO_OFFSET      = 0x8c17
RB_A2D_DEST_BUFFER_BASE_OFFSET      = 0x8c18
RB_A2D_DEST_BUFFER_PITCH_OFFSET     = 0x8c1a
RB_A2D_CLEAR_COLOR_DW0_OFFSET      = 0x8c2c
SP_A2D_OUTPUT_INFO_OFFSET           = 0xa9bf
TPL1_A2D_BLT_CNTL_OFFSET            = 0xb2d2
