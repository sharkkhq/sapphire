// tools/defogger/capture/gpuperf/rgp_fmt.asm — Layer 0: Radeon GPU Profiler (.rgp) SQTT File Format ABI
// Zero bytes emitted on import; zero OS dependencies.
//
// Format version: RGP SQTT File Format v1.6 (SQTT_FILE_MAGIC_NUMBER = 0x50303042)
// Authoritative references (Mesa main / 26.x):
//   - src/amd/common/ac_rgp.c:
//       lines 25-27:   SQTT_FILE_MAGIC_NUMBER (0x50303042), VERSION 1.6
//       lines 37-58:   enum sqtt_file_chunk_type (0..12, 128)
//       lines 60-72:   struct sqtt_file_chunk_id / sqtt_file_chunk_header (16B)
//       lines 77-102:  struct sqtt_file_header (56B)
//       lines 130-143: struct sqtt_file_chunk_cpu_info (112B, v0.0)
//       lines 215-315: struct sqtt_file_chunk_asic_info (768B, v0.5)
//       lines 454-534: struct sqtt_file_chunk_api_info (560B, v0.2)
//       lines 536-561: struct sqtt_file_chunk_code_object_database (32B, v0.0)
//       lines 563-595: struct sqtt_file_chunk_code_object_loader_events (32B + N*40B, v1.0)
//       lines 597-625: struct sqtt_file_chunk_pso_correlation (32B + N*88B, v0.0)
//       lines 630-677: struct sqtt_file_chunk_sqtt_desc (32B, v0.2)
//       lines 682-693: struct sqtt_file_chunk_sqtt_data (24B + data, v0.0)
//       lines 695-749: struct sqtt_file_chunk_queue_event_timings (32B + M*24B + N*56B, v1.1)
//       lines 751-771: struct sqtt_file_chunk_clock_calibration (40B, v0.0)
//       lines 795-883: struct sqtt_file_chunk_spm_db (40B + ts + info + vals, v2.0)
//       lines 982-1075: ac_sqtt_dump_data() canonical chunk ordering
//   - src/amd/common/ac_rgp.h:
//       lines 24-44:   enum elf_gfxip_level (GFX1030=0x036), enum sqtt_version (2_4=0x7)
//       lines 94-156:  loader event, queue_type, engine_type, queue_event_type enums
//   - src/amd/common/ac_rgp_elf_object_pack.c:
//       lines 22-375:  64-bit AMDGPU PAL ELF (.strtab, .text, .symtab, .note MsgPack)
//   - src/amd/common/ac_msgpack.c:
//       lines 22-45:   MsgPack opcodes (fixmap, fixarray, fixstr, uint8/16/32/64)
//   - src/amd/common/ac_perfcounter.h:
//       lines 41-101:  enum ac_pc_gpu_block (GRBM=0x11, SQ=0x6, TCP=0xA, GL1C=0x23, GL2C=0x26)

if_arch x86
    bits 64
end

// ---- RGP File Header Constants (ac_rgp.c:25-27) ----
RGP_FILE_MAGIC_NUMBER           = 0x50303042
RGP_FILE_VERSION_MAJOR          = 1
RGP_FILE_VERSION_MINOR          = 6
RGP_HEADER_FLAG_SEM_ETW         = 1         // is_semaphore_queue_timing_etw

// ---- Chunk Types (ac_rgp.c:37-58) ----
RGP_CHUNK_ASIC_INFO                 = 0
RGP_CHUNK_SQTT_DESC                 = 1
RGP_CHUNK_SQTT_DATA                 = 2
RGP_CHUNK_API_INFO                  = 3
RGP_CHUNK_RESERVED                  = 4
RGP_CHUNK_QUEUE_EVENT_TIMINGS       = 5
RGP_CHUNK_CLOCK_CALIBRATION         = 6
RGP_CHUNK_CPU_INFO                  = 7
RGP_CHUNK_SPM_DB                    = 8
RGP_CHUNK_CODE_OBJECT_DATABASE      = 9
RGP_CHUNK_CODE_OBJECT_LOADER_EVENTS = 10
RGP_CHUNK_PSO_CORRELATION           = 11
RGP_CHUNK_INSTRUMENTATION_TABLE     = 12
RGP_CHUNK_DERIVED_SPM_DB            = 128

// ---- ASIC Info Enums (ac_rgp.c:215-256) ----
RGP_ASIC_FLAG_SC_PACKER_NUMBERING   = 1 << 0
RGP_ASIC_FLAG_PS1_EVENT_TOKENS      = 1 << 1

RGP_GPU_TYPE_UNKNOWN                = 0
RGP_GPU_TYPE_INTEGRATED             = 1
RGP_GPU_TYPE_DISCRETE               = 2
RGP_GPU_TYPE_VIRTUAL                = 3

RGP_GFXIP_LEVEL_GFX10_1             = 0x7
RGP_GFXIP_LEVEL_GFX10_3             = 0x9
RGP_GFXIP_LEVEL_GFX11_0             = 0xc

RGP_MEM_TYPE_UNKNOWN                = 0x0
RGP_MEM_TYPE_DDR4                   = 0x4
RGP_MEM_TYPE_DDR5                   = 0x5
RGP_MEM_TYPE_GDDR6                  = 0x13
RGP_MEM_TYPE_LPDDR4                 = 0x30
RGP_MEM_TYPE_LPDDR5                 = 0x31

// ---- API Info Enums (ac_rgp.c:454-475) ----
RGP_API_TYPE_DIRECTX_12             = 0
RGP_API_TYPE_VULKAN                 = 1
RGP_API_TYPE_GENERIC                = 2
RGP_API_TYPE_OPENCL                 = 3

RGP_INST_TRACE_DISABLED             = 0
RGP_INST_TRACE_FULL_FRAME           = 1
RGP_INST_TRACE_API_PSO              = 2

RGP_PROF_MODE_PRESENT               = 0
RGP_PROF_MODE_USER_MARKERS          = 1

// ---- SQTT Version & ELF Constants (ac_rgp.h:24-44, ac_rgp_elf_object_pack.c:22-304) ----
RGP_SQTT_VERSION_2_4                = 0x7       // GFX10 / GFX10.3
RGP_ELF_MACH_AMDGCN_GFX1030         = 0x036
RGP_EM_AMDGPU                       = 224
RGP_ELFOSABI_AMDGPU_PAL             = 65
RGP_NT_AMDGPU_METADATA              = 32

// ---- Queue / Loader Enums (ac_rgp.h:94-156) ----
RGP_LOADER_LOAD_TO_GPU              = 0
RGP_LOADER_UNLOAD_FROM_GPU          = 1

RGP_QUEUE_TYPE_UNKNOWN              = 0
RGP_QUEUE_TYPE_UNIVERSAL            = 1
RGP_QUEUE_TYPE_COMPUTE              = 2
RGP_QUEUE_TYPE_DMA                  = 3

RGP_ENGINE_TYPE_UNKNOWN             = 0
RGP_ENGINE_TYPE_UNIVERSAL           = 1
RGP_ENGINE_TYPE_COMPUTE             = 2
RGP_ENGINE_TYPE_EXCLUSIVE_COMPUTE   = 3
RGP_ENGINE_TYPE_DMA                 = 4

RGP_QEVENT_CMDBUF_SUBMIT            = 0
RGP_QEVENT_SIGNAL_SEMAPHORE         = 1
RGP_QEVENT_WAIT_SEMAPHORE           = 2
RGP_QEVENT_PRESENT                  = 3

// ---- Mesa ac_pc_gpu_block IDs (ac_perfcounter.h:41-101) ----
RGP_SPM_BLOCK_SPI                   = 0x05
RGP_SPM_BLOCK_SQ                    = 0x06
RGP_SPM_BLOCK_TA                    = 0x08
RGP_SPM_BLOCK_TCP                   = 0x0A
RGP_SPM_BLOCK_GRBM                  = 0x11
RGP_SPM_BLOCK_GL1C                  = 0x23
RGP_SPM_BLOCK_GL2C                  = 0x26

// ---- AMDGPU_INFO ioctl queries (linux include/uapi/drm/amdgpu_drm.h) ----
RGP_AMDGPU_INFO_VRAM_GTT            = 0x14
RGP_AMDGPU_INFO_SENSOR              = 0x1d
RGP_AMDGPU_SENSOR_GFX_SCLK          = 0x01
RGP_AMDGPU_SENSOR_GFX_MCLK          = 0x02
RGP_AMDGPU_IDS_FLAGS_FUSION         = 1 << 0    // Integrated APU

// ---- Exact On-Disk RGP Structs (all sizes static_asserted against ac_rgp.c) ----

struct RgpFileHeader
    magic_number:        u32        // +0  0x50303042
    version_major:       u32        // +4  1
    version_minor:       u32        // +8  6
    flags:               u32        // +12 1 (is_semaphore_queue_timing_etw)
    chunk_offset:        i32        // +16 56
    second:              i32        // +20
    minute:              i32        // +24
    hour:                i32        // +28
    day_in_month:        i32        // +32
    month:               i32        // +36
    year:                i32        // +40
    day_in_week:         i32        // +44
    day_in_year:         i32        // +48
    is_daylight_savings: i32        // +52
end
assert RgpFileHeader.SIZE == 56

struct RgpChunkHeader
    chunk_id:            u32        // +0  bits[7:0]=type, bits[15:8]=index, bits[31:16]=0
    minor_version:       u16        // +4
    major_version:       u16        // +6
    size_in_bytes:       i32        // +8
    padding:             i32        // +12
end
assert RgpChunkHeader.SIZE == 16

struct RgpChunkCpuInfo
    header:              u8[16]     // +0  RgpChunkHeader
    vendor_id:           u8[16]     // +16
    processor_brand:     u8[48]     // +32
    reserved:            u32[2]     // +80
    cpu_timestamp_freq:  u64        // +88 1000000000
    clock_speed:         u32        // +96 MHz
    num_logical_cores:   u32        // +100
    num_physical_cores:  u32        // +104
    system_ram_size:     u32        // +108 MiB
end
assert RgpChunkCpuInfo.SIZE == 112

struct RgpChunkAsicInfo
    header:                         u8[16]      // +0
    flags:                          u64         // +16
    trace_shader_core_clock:        u64         // +24
    trace_memory_clock:             u64         // +32
    device_id:                      i32         // +40
    device_revision_id:             i32         // +44
    vgprs_per_simd:                 i32         // +48
    sgprs_per_simd:                 i32         // +52
    shader_engines:                 i32         // +56
    compute_unit_per_shader_engine: i32         // +60
    simd_per_compute_unit:          i32         // +64
    wavefronts_per_simd:            i32         // +68
    minimum_vgpr_alloc:             i32         // +72
    vgpr_alloc_granularity:         i32         // +76
    minimum_sgpr_alloc:             i32         // +80
    sgpr_alloc_granularity:         i32         // +84
    hardware_contexts:              i32         // +88
    gpu_type:                       u32         // +92
    gfxip_level:                    u32         // +96
    gpu_index:                      i32         // +100
    gds_size:                       i32         // +104
    gds_per_shader_engine:          i32         // +108
    ce_ram_size:                    i32         // +112
    ce_ram_size_graphics:           i32         // +116
    ce_ram_size_compute:            i32         // +120
    max_number_of_dedicated_cus:    i32         // +124
    vram_size:                      i64         // +128
    vram_bus_width:                 i32         // +136
    l2_cache_size:                  i32         // +140
    l1_cache_size:                  i32         // +144
    lds_size:                       i32         // +148
    gpu_name:                       u8[256]     // +152
    alu_per_clock:                  u32         // +408 (f32)
    texture_per_clock:              u32         // +412 (f32)
    prims_per_clock:                u32         // +416 (f32)
    pixels_per_clock:               u32         // +420 (f32)
    gpu_timestamp_frequency:        u64         // +424
    max_shader_core_clock:          u64         // +432
    max_memory_clock:               u64         // +440
    memory_ops_per_clock:           u32         // +448
    memory_chip_type:               u32         // +452
    lds_granularity:                u32         // +456
    cu_mask:                        u16[64]     // +460 [32][2]
    reserved1:                      u8[128]     // +588
    active_pixel_packer_mask:       u32[4]      // +716
    reserved2:                      u8[16]      // +732
    gl1_cache_size:                 u32         // +748
    instruction_cache_size:         u32         // +752
    scalar_cache_size:              u32         // +756
    mall_cache_size:                u32         // +760
    padding:                        u8[4]       // +764
end
assert RgpChunkAsicInfo.SIZE == 768

struct RgpChunkApiInfo
    header:                 u8[16]      // +0
    api_type:               u32         // +16
    major_version:          u16         // +20
    minor_version:          u16         // +22
    profiling_mode:         u32         // +24
    reserved:               u32         // +28
    profiling_mode_data:    u8[512]     // +32
    instruction_trace_mode: u32         // +544
    reserved2:              u32         // +548
    instruction_trace_data: u64         // +552
end
assert RgpChunkApiInfo.SIZE == 560

struct RgpChunkCodeObjectDb
    header:       u8[16]    // +0
    offset:       u32       // +16
    flags:        u32       // +20
    size:         u32       // +24
    record_count: u32       // +28
end
assert RgpChunkCodeObjectDb.SIZE == 32

struct RgpChunkCodeObjectLoaderEvents
    header:       u8[16]    // +0
    offset:       u32       // +16
    flags:        u32       // +20
    record_size:  u32       // +24 (40)
    record_count: u32       // +28
end
assert RgpChunkCodeObjectLoaderEvents.SIZE == 32

struct RgpLoaderEventRecord
    loader_event_type:  u32     // +0
    reserved:           u32     // +4
    base_address:       u64     // +8
    code_object_hash0:  u64     // +16
    code_object_hash1:  u64     // +24
    time_stamp:         u64     // +32
end
assert RgpLoaderEventRecord.SIZE == 40

struct RgpChunkPsoCorrelation
    header:       u8[16]    // +0
    offset:       u32       // +16
    flags:        u32       // +20
    record_size:  u32       // +24 (88)
    record_count: u32       // +28
end
assert RgpChunkPsoCorrelation.SIZE == 32

struct RgpPsoCorrelationRecord
    api_pso_hash:       u64     // +0
    pipeline_hash0:     u64     // +8
    pipeline_hash1:     u64     // +16
    api_level_obj_name: u8[64]  // +24
end
assert RgpPsoCorrelationRecord.SIZE == 88

struct RgpChunkSqttDesc
    header:                       u8[16]    // +0
    shader_engine_index:          i32       // +16
    sqtt_version:                 u32       // +20
    instrumentation_spec_version: i16       // +24
    instrumentation_api_version:  i16       // +26
    compute_unit_index:           i32       // +28
end
assert RgpChunkSqttDesc.SIZE == 32

struct RgpChunkSqttData
    header: u8[16]  // +0
    offset: i32     // +16 file_offset + 24
    size:   i32     // +20 payload bytes
end
assert RgpChunkSqttData.SIZE == 24

struct RgpChunkQueueEventTimings
    header:                         u8[16]  // +0
    queue_info_table_record_count:  u32     // +16
    queue_info_table_size:          u32     // +20
    queue_event_table_record_count: u32     // +24
    queue_event_table_size:         u32     // +28
end
assert RgpChunkQueueEventTimings.SIZE == 32

struct RgpQueueInfoRecord
    queue_id:      u64      // +0
    queue_context: u64      // +8
    hardware_info: u32      // +16
    reserved:      u32      // +20
end
assert RgpQueueInfoRecord.SIZE == 24

struct RgpQueueEventRecord
    event_type:       u32   // +0
    sqtt_cb_id:       u32   // +4
    frame_index:      u64   // +8
    queue_info_index: u32   // +16
    submit_sub_index: u32   // +20
    api_id:           u64   // +24
    cpu_timestamp:    u64   // +32
    gpu_timestamp0:   u64   // +40
    gpu_timestamp1:   u64   // +48
end
assert RgpQueueEventRecord.SIZE == 56

struct RgpChunkClockCalibration
    header:        u8[16]   // +0
    cpu_timestamp: u64      // +16
    gpu_timestamp: u64      // +24
    reserved:      u64      // +32
end
assert RgpChunkClockCalibration.SIZE == 40

struct RgpChunkSpmDb
    header:                u8[16]   // +0
    flags:                 u32      // +16
    preamble_size:         u32      // +20 (40)
    num_timestamps:        u32      // +24
    num_spm_counter_info:  u32      // +28
    spm_counter_info_size: u32      // +32 (20)
    sample_interval:       u32      // +36
end
assert RgpChunkSpmDb.SIZE == 40

struct RgpSpmCounterInfo
    block:       u32        // +0  enum ac_pc_gpu_block
    instance:    u32        // +4
    event_index: u32        // +8
    data_offset: u32        // +12 offset from end of preamble (bytes)
    data_size:   u32        // +16 2 (uint16_t)
end
assert RgpSpmCounterInfo.SIZE == 20

// ---- High-level Input Descriptors for Freestanding RGP Writer ----

RGP_MAX_SE_TRACES = 8

// Per-SE SQTT trace input (24 bytes)
struct RgpSeTrace
    data_ptr:            u64    // +0
    data_len:            u32    // +8
    shader_engine_index: u32    // +12
    compute_unit_index:  u32    // +16
    _pad0:               u32    // +20
end
assert RgpSeTrace.SIZE == 24

// Hardware ASIC info populated from AMDGPU_INFO or offline preset (256 bytes)
struct RgpAsicInfo
    device_id:              u32         // +0
    pci_rev_id:             u32         // +4
    shader_engines:         u32         // +8
    sa_per_se:              u32         // +12
    cu_per_se:              u32         // +16
    gpu_type:               u32         // +20 RGP_GPU_TYPE_*
    gfxip_level:            u32         // +24 RGP_GFXIP_LEVEL_*
    vram_bus_width:         u32         // +28
    vram_type:              u32         // +32 RGP_MEM_TYPE_*
    memory_ops_per_clock:   u32         // +36
    l2_cache_size:          u32         // +40
    l1_cache_size:          u32         // +44 (TCP L0 = 16 KiB)
    gl1_cache_size:         u32         // +48 (GL1 = 128 KiB)
    inst_cache_size:        u32         // +52 (32 KiB)
    scalar_cache_size:      u32         // +56 (16 KiB)
    mall_cache_size:        u32         // +60
    vram_size:              u64         // +64 bytes
    gpu_timestamp_freq:     u64         // +72 Hz (e.g. 100000000)
    max_shader_core_clock:  u64         // +80 Hz
    max_memory_clock:       u64         // +88 Hz
    trace_shader_clock:     u64         // +96 Hz
    trace_memory_clock:     u64         // +104 Hz
    cal_cpu_timestamp:      u64         // +112 CLOCK_MONOTONIC ns
    cal_gpu_timestamp:      u64         // +120 AMDGPU_INFO_TIMESTAMP ticks
    cu_mask:                u16[16]     // +128 [8 SE][2 SA]
    gpu_name:               u8[64]      // +160 null-terminated ASIC name
    _reserved:              u8[32]      // +224
end
assert RgpAsicInfo.SIZE == 256

// Complete capture descriptor passed to rgp_write_file() (192 bytes)
struct RgpCaptureDesc
    asic_ptr:           u64     // +0   RgpAsicInfo*
    se_traces_ptr:      u64     // +8   RgpSeTrace*
    num_se_traces:      u32     // +16
    inst_trace_se_mask: u32     // +20  bitmask of SEs with instruction timing (e.g. 1)
    shader_code_ptr:    u64     // +24  optional RDNA2 shader code bytes (0 -> omit CodeObject/Loader/Pso)
    shader_code_size:   u32     // +32
    shader_vgpr_count:  u32     // +36
    shader_sgpr_count:  u32     // +40
    shader_lds_size:    u32     // +44
    shader_wave_size:   u32     // +48  32 or 64 (default 32)
    _pad0:              u32     // +52
    shader_base_va:     u64     // +56
    pipeline_hash_lo:   u64     // +64
    pipeline_hash_hi:   u64     // +72
    api_pso_hash:       u64     // +80
    shader_name_ptr:    u64     // +88  optional cstr (0 -> "kdb_compute")
    queue_cpu_ts:       u64     // +96
    queue_gpu_ts_begin: u64     // +104
    queue_gpu_ts_end:   u64     // +112
    cal_cpu_ts:         u64     // +120 (0 -> use asic.cal_cpu_timestamp)
    cal_gpu_ts:         u64     // +128 (0 -> use asic.cal_gpu_timestamp)
    spm_ring_ptr:       u64     // +136 optional raw SPM ring buffer (0 -> omit SpmDb)
    spm_ring_len:       u32     // +144
    spm_sample_size:    u32     // +148 (default 32)
    spm_sample_interval:u32     // +152 (default 64)
    spm_num_counters:   u32     // +156 (1..4, default 1: GRBM GUI_ACTIVE)
    cpu_cores_logical:  u32     // +160 (0 -> default 1)
    cpu_cores_physical: u32     // +164 (0 -> default 1)
    cpu_clock_mhz:      u32     // +168
    system_ram_mb:      u32     // +172
    year_since_1900:    i32     // +176 deterministic header date (e.g. 126 for 2026)
    month_0_11:         i32     // +180
    day_in_month:       i32     // +184
    _pad1:              i32     // +188
end
assert RgpCaptureDesc.SIZE == 192
