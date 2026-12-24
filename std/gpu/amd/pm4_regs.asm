// std/gpu/amd/pm4_regs.asm — Layer 0: AMD GFX10+ PM4 Type-3 Packet Opcodes & Fields
// Source: Mesa src/amd/common/sid.h & src/amd/registers/pkt3.json (0 bytes emitted, zero dependencies)

module_version 1, 0, 0

// ---- PM4 Packet Header Layout ----
// Type-3 header: (3 << 30) | ((count & 0x3fff) << 16) | ((op & 0xff) << 8) | (shader_type << 1) | predicate
// Note: `count` is (payload_dwords - 1); special header-only NOP uses count = 0x3fff.
PM4_TYPE3_SHIFT        = 30
PM4_COUNT_SHIFT        = 16
PM4_OPCODE_SHIFT       = 8
PM4_SHADER_TYPE_SHIFT  = 1
PM4_SHADER_TYPE_GFX    = 0
PM4_SHADER_TYPE_COMPUTE = 1
PM4_PKT3_NOP_PAD       = (3 << 30) | (0x3fff << 16) | (0x10 << 8)

// ---- Register Space Byte Offsets (convert to dword offset via (reg - BASE) >> 2) ----
SI_SH_REG_OFFSET       = 0x0000b000
SI_CONTEXT_REG_OFFSET  = 0x00028000
CIK_UCONFIG_REG_OFFSET = 0x00030000

// ---- Core PM4 Type-3 Opcodes (Mesa sid.h) ----
PKT3_NOP                    = 0x10
PKT3_SET_BASE               = 0x11
PKT3_CLEAR_STATE            = 0x12
PKT3_INDEX_BUFFER_SIZE      = 0x13
PKT3_DISPATCH_DIRECT        = 0x15
PKT3_DISPATCH_INDIRECT      = 0x16
PKT3_DRAW_INDIRECT          = 0x24
PKT3_DRAW_INDEX_INDIRECT    = 0x25
PKT3_INDEX_BASE             = 0x26
PKT3_DRAW_INDEX_2           = 0x27
PKT3_CONTEXT_CONTROL        = 0x28
PKT3_INDEX_TYPE             = 0x2a
PKT3_DRAW_INDIRECT_MULTI    = 0x2c
PKT3_DRAW_INDEX_AUTO        = 0x2d
PKT3_NUM_INSTANCES          = 0x2f
PKT3_WRITE_DATA             = 0x37
PKT3_DRAW_INDEX_INDIRECT_MULTI = 0x38
PKT3_WAIT_REG_MEM           = 0x3c
PKT3_INDIRECT_BUFFER        = 0x3f
PKT3_COPY_DATA              = 0x40
PKT3_PFP_SYNC_ME            = 0x42
PKT3_EVENT_WRITE            = 0x46
PKT3_RELEASE_MEM            = 0x49
PKT3_DMA_DATA               = 0x50
PKT3_ACQUIRE_MEM            = 0x58
PKT3_SET_CONTEXT_REG        = 0x69
PKT3_SET_SH_REG             = 0x76
PKT3_SET_UCONFIG_REG        = 0x79
PKT3_SET_UCONFIG_REG_INDEX  = 0x7a
PKT3_HDP_FLUSH              = 0x95

// Hardware PKT3_DRAW_INDEX_INDIRECT command struct in GPU memory (20 bytes, matches VkDrawIndexedIndirectCommand)
struct AmdDrawIndexedIndirectCmd
	index_count:    u32         // +0
	instance_count: u32         // +4  (atomically incremented by GPU compute shader!)
	first_index:    u32         // +8
	vertex_offset:  u32         // +12
	first_instance: u32         // +16
end
assert AmdDrawIndexedIndirectCmd.SIZE == 20

// ---- PKT3_WRITE_DATA Control Word Fields ----
WRITE_DATA_DST_SEL_SHIFT      = 8
WRITE_DATA_DST_MEM_GRBM       = 1
WRITE_DATA_DST_TC_L2          = 2
WRITE_DATA_DST_MEM_ASYNC      = 5
WRITE_DATA_ADDR_INCR          = 0 << 16
WRITE_DATA_ADDR_NO_INCR       = 1 << 16
WRITE_DATA_WR_CONFIRM         = 1 << 20
WRITE_DATA_CACHE_POLICY_SHIFT = 25
WRITE_DATA_ENGINE_ME          = 0 << 30
WRITE_DATA_ENGINE_PFP         = 1 << 30

// ---- PKT3_EVENT_WRITE / PKT3_RELEASE_MEM Event Word Fields ----
EVENT_TYPE_SHIFT        = 0
EVENT_INDEX_SHIFT       = 8
EVENT_INDEX_OTHER       = 0
EVENT_INDEX_ZPASS_DONE  = 1
EVENT_INDEX_PARTIAL_FLUSH = 4
EVENT_INDEX_EOP         = 5

// ---- PKT3_RELEASE_MEM (GFX10+ 8-dword packet: hdr + event + data_sel + addr_lo + addr_hi + data_lo + data_hi + int_ctxid) ----
// Word 1 (event / GCR flags, from pkt3.json RELEASE_MEM_OP):
RELEASE_MEM_GLM_WB      = 1 << 12
RELEASE_MEM_GLM_INV     = 1 << 13
RELEASE_MEM_GLV_INV     = 1 << 14
RELEASE_MEM_GL1_INV     = 1 << 15
RELEASE_MEM_GL2_US      = 1 << 16
RELEASE_MEM_GL2_RANGE_SHIFT = 17
RELEASE_MEM_GL2_DISCARD = 1 << 19
RELEASE_MEM_GL2_INV     = 1 << 20
RELEASE_MEM_GL2_WB      = 1 << 21
RELEASE_MEM_SEQ_SHIFT   = 22
RELEASE_MEM_GLK_WB      = 1 << 24
// Word 2 (data_sel / int_sel / dst_sel, from sid.h):
EOP_DST_SEL_MEM         = 0 << 16
EOP_DST_SEL_TC_L2       = 1 << 16
EOP_INT_SEL_NONE        = 0 << 24
EOP_INT_SEL_WR_CONFIRM  = 3 << 24
EOP_DATA_SEL_DISCARD    = 0 << 29
EOP_DATA_SEL_VALUE_32   = 1 << 29
EOP_DATA_SEL_VALUE_64   = 2 << 29
EOP_DATA_SEL_TIMESTAMP  = 3 << 29

// ---- PKT3_ACQUIRE_MEM (GFX10+ GCR_CNTL word, from pkt3.json GCR_CNTL) ----
// CP_ME_COHER_CNTL: wait on CB0..7 and DB destination bases before acquiring caches.
ACQUIRE_RENDER_TARGETS = (0xff << 6) | (1 << 14)
GCR_GLI_INV_ALL         = 1 << 0
GCR_GLM_WB              = 1 << 4
GCR_GLM_INV             = 1 << 5
GCR_GLK_WB              = 1 << 6
GCR_GLK_INV             = 1 << 7
GCR_GLV_INV             = 1 << 8
GCR_GL1_INV             = 1 << 9
GCR_GL2_US              = 1 << 10
GCR_GL2_DISCARD         = 1 << 13
GCR_GL2_INV             = 1 << 14
GCR_GL2_WB              = 1 << 15
GCR_SEQ_PARALLEL        = 0 << 16
GCR_SEQ_FORWARD         = 1 << 16
GCR_SEQ_REVERSE         = 2 << 16

// ---- PKT3_DMA_DATA (GFX10+ CP DMA constant-fill / copy header word1) ----
DMA_DATA_ENGINE_ME      = 0 << 0
DMA_DATA_ENGINE_PFP     = 1 << 0
DMA_DATA_DST_MC         = 0 << 20
DMA_DATA_DST_TC_L2      = 3 << 20
DMA_DATA_SRC_ADDR       = 0 << 29
DMA_DATA_SRC_DATA       = 2 << 29
DMA_DATA_SRC_TC_L2      = 3 << 29
DMA_DATA_CP_SYNC        = 1 << 31
DMA_DATA_MAX_CHUNK      = 0x02000000 // 32 MiB per packet (GFX9+ supports 26-bit byte_count)

// ---- Draw & Surface Tiling Constants (GFX10.3) ----
DI_PT_TRILIST           = 4
DI_SRC_SEL_DMA          = 0
DI_SRC_SEL_AUTO_INDEX   = 2
S_2C3_COUNT_INDIRECT_ENABLE = 1 << 30
S_2C3_DRAW_INDEX_ENABLE = 1 << 31
VGT_INDEX_16            = 0
VGT_INDEX_32            = 1
ADDR_SW_LINEAR          = 0
ADDR_SW_4KB_Z           = 4
ADDR_SW_64KB_Z          = 8
ADDR_SW_64KB_Z_X        = 24
RADEON_RESOURCE_2D      = 1
