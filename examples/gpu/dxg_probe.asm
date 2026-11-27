// examples/gpu/dxg_probe.asm — Freestanding AArch64 Live Hardware Probe for Qualcomm Adreno X1-85
// ZERO libc, ZERO libdxcore.so, ZERO Mesa/Vulkan/D3D12 — pure selfhosted Kyogre assembly
// talking directly to /dev/dxg via Linux SYS_OPENAT / SYS_IOCTL.
//
// Build (byte-for-byte identical under ./kyogre-selfhost and ./kyogre):
//   ./kyogre-selfhost as --arch aarch64 -I . examples/gpu/dxg_probe.asm -o dxg_probe
//   chmod +x dxg_probe && ./dxg_probe

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/abi/dxg.asm" as dxg
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/fmt.asm" as fmt
import "std/os/linux.asm" as linux
import "std/gpu/dxg/rt.asm" as dxgrt

// ============================================================================
// ELF64 Executable Header (Single RWX PT_LOAD for minimal freestanding binary)
// ============================================================================
ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC
    word elf.EM_AARCH64
    dword elf.EV_CURRENT
    qword _start
    qword phdr - ehdr
    qword 0
    dword 0
    word elf.Elf64Ehdr.SIZE
    word elf.Elf64Phdr.SIZE
    word 1
    word 0, 0, 0
assert $ - ehdr == elf.Elf64Ehdr.SIZE

phdr:
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_W | elf.PF_X
    qword 0
    qword ehdr
    qword ehdr
    qword file_end - ehdr
    qword mem_end - ehdr
    qword 0x1000
assert $ - phdr == elf.Elf64Phdr.SIZE

// ============================================================================
// Small Print Helpers (stdout via linux.write_all)
// ============================================================================
align 4

// print_cstr(x0=cstr)
print_cstr:
    frame save x30, x19 align 16
        mov x19, x0
        bl str.len
        mov x2, x0
        mov x1, x19
        mov x0, sys.STDOUT
        bl linux.write_all
    end
    ret

// print_u64(x0=val)
print_u64:
    frame save x30, locals(buf: u8[32]) align 16
        mov x2, x0
        add x0, sp, frame.buf
        mov x1, 32
        bl fmt.u64_dec
        mov x2, x0
        add x1, sp, frame.buf
        mov x0, sys.STDOUT
        bl linux.write_all
    end
    ret

// print_hex(x0=val) -> prints "0x..."
print_hex:
    frame save x30, x19, locals(buf: u8[32]) align 16
        mov x19, x0
        adr x0, s_0x
        bl print_cstr
        add x0, sp, frame.buf
        mov x1, 32
        mov x2, x19
        bl fmt.u64_hex
        mov x2, x0
        add x1, sp, frame.buf
        mov x0, sys.STDOUT
        bl linux.write_all
    end
    ret

// print_i64(x0=val)
print_i64:
    frame save x30, locals(buf: u8[32]) align 16
        mov x2, x0
        add x0, sp, frame.buf
        mov x1, 32
        bl fmt.i64_dec
        mov x2, x0
        add x1, sp, frame.buf
        mov x0, sys.STDOUT
        bl linux.write_all
    end
    ret

// ============================================================================
// Entry Point
// ============================================================================
align 4
_start:
    adr x0, s_banner
    bl print_cstr

    // 1. Open /dev/dxg
    adr x0, s_dev_dxg
    bl dxgrt.dxg_open
    cmp x0, 0
    b.ge .open_ok
    mov x19, x0
    adr x0, s_err_open
    bl print_cstr
    mov x0, x19
    bl print_i64
    adr x0, s_nl
    bl print_cstr
    mov x0, 1
    b linux.exit

.open_ok:
    mov x19, x0                     // x19 = dxg_fd

    // 2. Enumerate adapters (include compute-only + display-only)
    mov x0, x19
    mov x1, dxg.ENUMADAPTERS_INCLUDE_COMPUTE_ONLY | dxg.ENUMADAPTERS_INCLUDE_DISPLAY_ONLY
    addr x2, g_adapters
    mov w3, 16
    bl dxgrt.dxg_enum_adapters3
    cmp x1, 0
    b.ge .enum_ok
    mov x20, x1
    adr x0, s_err_enum
    bl print_cstr
    mov x0, x20
    bl print_i64
    adr x0, s_nl
    bl print_cstr
    mov x0, 2
    b linux.exit

.enum_ok:
    mov x20, x0                     // x20 = adapter_count
    adr x0, s_found_n
    bl print_cstr
    mov x0, x20
    bl print_u64
    adr x0, s_nl
    bl print_cstr

    // Loop over adapters, print details, pick render GPU (render=1 && compute_only=0 && sw=0)
    mov x21, 0                      // i = 0
    mov w22, 0                      // selected GPU adapter handle
    mov w23, 0                      // selected GPU luid_a
    mov w24, 0                      // selected GPU luid_b
.enum_lp:
    cmp x21, x20
    b.hs .enum_done
    addr x25, g_adapters
    mov x1, dxg.D3dkmtAdapterInfo.SIZE
    mul x2, x21, x1
    add x25, x25, x2                // x25 = &g_adapters[i]

    ldr w26, [x25, dxg.D3dkmtAdapterInfo.adapter_handle]
    mov x0, x19
    mov w1, w26
    bl dxgrt.dxg_query_adapter_type
    mov w27, w0                     // w27 = adapter_type bits

    adr x0, s_adp_pre
    bl print_cstr
    mov x0, x21
    bl print_u64
    adr x0, s_adp_h
    bl print_cstr
    mov w0, w26
    bl print_hex
    adr x0, s_adp_luid
    bl print_cstr
    ldr w0, [x25, dxg.D3dkmtAdapterInfo.luid_a]
    bl print_u64
    adr x0, s_colon
    bl print_cstr
    ldr w0, [x25, dxg.D3dkmtAdapterInfo.luid_b]
    bl print_u64
    adr x0, s_adp_type
    bl print_cstr
    mov w0, w27
    bl print_hex
    adr x0, s_nl
    bl print_cstr

    // Select first hardware render GPU (render=1, compute_only=0, software=0)
    cbnz w22, .next_adp
    tst w27, dxg.ADAPTERTYPE_RENDER_SUPPORTED
    b.eq .next_adp
    tst w27, dxg.ADAPTERTYPE_COMPUTE_ONLY
    b.ne .next_adp
    tst w27, dxg.ADAPTERTYPE_SOFTWARE_DEVICE
    b.ne .next_adp
    mov w22, w26
    ldr w23, [x25, dxg.D3dkmtAdapterInfo.luid_a]
    ldr w24, [x25, dxg.D3dkmtAdapterInfo.luid_b]
    b .keep_adp

.next_adp:
    // Close non-selected adapter handle
    mov x0, x19
    mov w1, w26
    bl dxgrt.dxg_close_adapter
.keep_adp:
    add x21, x21, 1
    b .enum_lp

.enum_done:
    cbnz w22, .have_gpu
    adr x0, s_err_nogpu
    bl print_cstr
    mov x0, 3
    b linux.exit

.have_gpu:
    adr x0, s_sel_gpu
    bl print_cstr
    mov w0, w22
    bl print_hex
    adr x0, s_nl
    bl print_cstr

    // 3. Query Local Video Memory Info
    mov x0, x19
    mov w1, w22
    mov w2, dxg.D3DKMT_MEMORY_SEGMENT_GROUP_LOCAL
    addr x3, g_vmem
    bl dxgrt.dxg_query_video_mem
    cmp x0, 0
    b.lt .skip_vmem
    adr x0, s_vmem_bud
    bl print_cstr
    addr x9, g_vmem
    ldr x0, [x9, dxg.D3dkmtQueryVideoMemoryInfo.budget]
    lsr x0, x0, 20                  // MiB
    bl print_u64
    adr x0, s_vmem_use
    bl print_cstr
    addr x9, g_vmem
    ldr x0, [x9, dxg.D3dkmtQueryVideoMemoryInfo.current_usage]
    lsr x0, x0, 20                  // MiB
    bl print_u64
    adr x0, s_mib_nl
    bl print_cstr
.skip_vmem:

    // 4. Query Live GPU Hardware Clock Calibration (twice to observe live ticks!)
    mov x0, x19
    mov w1, w22
    mov w2, 0
    addr x3, g_clk0
    bl dxgrt.dxg_query_clock
    cmp x0, 0
    b.lt .skip_clk
    mov x0, x19
    mov w1, w22
    mov w2, 0
    addr x3, g_clk1
    bl dxgrt.dxg_query_clock
    adr x0, s_clk_freq
    bl print_cstr
    addr x9, g_clk0
    ldr x0, [x9, dxg.D3dkmtQueryClockCalibration.gpu_frequency]
    bl print_u64
    adr x0, s_clk_t0
    bl print_cstr
    addr x9, g_clk0
    ldr x0, [x9, dxg.D3dkmtQueryClockCalibration.gpu_clock_counter]
    bl print_u64
    adr x0, s_clk_t1
    bl print_cstr
    addr x9, g_clk1
    ldr x0, [x9, dxg.D3dkmtQueryClockCalibration.gpu_clock_counter]
    bl print_u64
    adr x0, s_nl
    bl print_cstr
.skip_clk:

    // 5. Query WDDM Features: HWSCH (0) & NATIVE_FENCE (36)
    mov x0, x19
    mov w1, w22
    mov w2, dxg.DXGK_FEATURE_HWSCH
    addr x3, g_feat
    bl dxgrt.dxg_is_feature_enabled
    adr x0, s_feat_hwsch
    bl print_cstr
    addr x9, g_feat
    ldrh w0, [x9, dxg.D3dkmtIsFeatureEnabled.flags]
    bl print_hex
    mov x0, x19
    mov w1, w22
    mov w2, dxg.DXGK_FEATURE_NATIVE_FENCE
    addr x3, g_feat
    bl dxgrt.dxg_is_feature_enabled
    adr x0, s_feat_nf
    bl print_cstr
    addr x9, g_feat
    ldrh w0, [x9, dxg.D3dkmtIsFeatureEnabled.flags]
    bl print_hex
    adr x0, s_nl
    bl print_cstr

    // 6. Query Adapter Statistics (node_count / segment_count from result dwords)
    addr x0, g_stats
    mov x1, dxg.D3dkmtQueryStatistics.SIZE
    bl mem.zero
    addr x9, g_stats
    mov w1, dxg.D3DKMT_QUERYSTATISTICS_ADAPTER
    str w1, [x9, dxg.D3dkmtQueryStatistics.type]
    str w23, [x9, dxg.D3dkmtQueryStatistics.luid_a]
    str w24, [x9, dxg.D3dkmtQueryStatistics.luid_b]
    mov x0, x19
    movi w1, dxg.LX_DXQUERYSTATISTICS
    mov x2, x9
    bl linux.ioctl
    cmp x0, 0
    b.lt .skip_stats
    adr x0, s_stats_nodes
    bl print_cstr
    addr x9, g_stats
    ldr w0, [x9, dxg.D3dkmtQueryStatistics.result + 0]
    bl print_u64
    adr x0, s_stats_segs
    bl print_cstr
    addr x9, g_stats
    ldr w0, [x9, dxg.D3dkmtQueryStatistics.result + 4]
    bl print_u64
    adr x0, s_nl
    bl print_cstr
.skip_stats:

    // 7. Create Device -> Paging Queue -> Monitored Fence -> Context -> GetDeviceState
    mov x0, x19
    mov w1, w22
    bl dxgrt.dxg_create_device
    cmp x1, 0
    b.lt .err_dev
    mov w25, w0                     // w25 = device

    adr x0, s_dev_h
    bl print_cstr
    mov w0, w25
    bl print_hex

    mov x0, x19
    mov w1, w25
    addr x2, g_pq
    bl dxgrt.dxg_create_paging_queue
    cmp x0, 0
    b.lt .err_pq
    adr x0, s_pq_h
    bl print_cstr
    addr x9, g_pq
    ldr w0, [x9, dxg.D3dkmtCreatePagingQueue.paging_queue]
    bl print_hex

    mov x0, x19
    mov w1, w25
    mov x2, 0
    addr x3, g_sync
    bl dxgrt.dxg_create_monitored_fence
    cmp x0, 0
    b.lt .err_sync
    adr x0, s_sync_gpuva
    bl print_cstr
    addr x9, g_sync
    ldr x0, [x9, dxg.D3dkmtCreateSynchronizationObject2.fence_gpu_va]
    bl print_hex
    adr x0, s_sync_cpuva
    bl print_cstr
    addr x9, g_sync
    ldr x0, [x9, dxg.D3dkmtCreateSynchronizationObject2.fence_cpu_va]
    bl print_hex
    adr x0, s_nl
    bl print_cstr

    // Create virtual context on node 0 (disable_gpu_timeout=0)
    mov x0, x19
    mov w1, w25
    mov w2, 0
    mov w3, 0
    mov x4, 0
    mov w5, 0
    bl dxgrt.dxg_create_context
    mov w26, w0                     // w26 = context
    mov x27, x1                     // x27 = ioctl return value
    adr x0, s_ctx_h
    bl print_cstr
    mov w0, w26
    bl print_hex
    adr x0, s_ret
    bl print_cstr
    mov x0, x27
    bl print_i64

    // Query execution state (1 = ACTIVE)
    mov x0, x19
    mov w1, w25
    mov w2, dxg.D3DKMT_DEVICESTATE_EXECUTION
    addr x3, g_dstate
    bl dxgrt.dxg_get_device_state
    mov x28, x0                     // x28 = get_device_state ret
    adr x0, s_dstate
    bl print_cstr
    addr x9, g_dstate
    ldr w0, [x9, dxg.D3dkmtGetDeviceState.state_data]
    bl print_u64
    adr x0, s_nl
    bl print_cstr

    // Clean teardown
    cbz w26, .no_ctx
    mov x0, x19
    mov w1, w26
    bl dxgrt.dxg_destroy_context
.no_ctx:
    mov x0, x19
    addr x9, g_sync
    ldr w1, [x9, dxg.D3dkmtCreateSynchronizationObject2.sync_object]
    bl dxgrt.dxg_destroy_syncobj
    mov x0, x19
    addr x9, g_pq
    ldr w1, [x9, dxg.D3dkmtCreatePagingQueue.paging_queue]
    bl dxgrt.dxg_destroy_paging_queue
    mov x0, x19
    mov w1, w25
    bl dxgrt.dxg_destroy_device
    mov x0, x19
    mov w1, w22
    bl dxgrt.dxg_close_adapter
    mov x0, x19
    bl linux.close

    // Verify context creation and active device execution state strictly
    cmp x27, 0
    b.lt .err_ctx_state
    cbz w26, .err_ctx_state
    cmp x28, 0
    b.lt .err_ctx_state
    addr x9, g_dstate
    ldr w0, [x9, dxg.D3dkmtGetDeviceState.state_data]
    cmp w0, dxg.D3DKMT_DEVICEEXECUTION_ACTIVE
    b.ne .err_ctx_state

    adr x0, s_ok
    bl print_cstr
    mov x0, 0
    b linux.exit

.err_ctx_state:
    mov x0, 7
    b linux.exit

.err_dev:
    adr x0, s_err_dev
    bl print_cstr
    mov x0, 4
    b linux.exit
.err_pq:
    adr x0, s_err_pq
    bl print_cstr
    mov x0, 5
    b linux.exit
.err_sync:
    adr x0, s_err_sync
    bl print_cstr
    mov x0, 6
    b linux.exit

// ============================================================================
// Emitted Standard Library Regions
// ============================================================================
emit mem.text
emit str.text
emit fmt.text
emit linux.text
emit dxgrt.text

// ============================================================================
// Read-Only Strings
// ============================================================================
s_banner:     cstr "=== Kyogre Freestanding /dev/dxg Live GPU Probe ===\n"
s_dev_dxg:    cstr "/dev/dxg"
s_0x:         cstr "0x"
s_colon:      cstr ":"
s_nl:         cstr "\n"
s_mib_nl:     cstr " MiB\n"
s_found_n:    cstr "adapters_found="
s_adp_pre:    cstr "  adapter["
s_adp_h:      cstr "] handle="
s_adp_luid:   cstr " luid="
s_adp_type:   cstr " type="
s_sel_gpu:    cstr "selected_render_gpu="
s_vmem_bud:   cstr "local_vram budget="
s_vmem_use:   cstr " MiB usage="
s_clk_freq:   cstr "gpu_clock freq_hz="
s_clk_t0:     cstr " tick0="
s_clk_t1:     cstr " tick1="
s_feat_hwsch: cstr "features hwsch_flags="
s_feat_nf:    cstr " native_fence_flags="
s_stats_nodes: cstr "stats nb_nodes="
s_stats_segs:  cstr " nb_segments="
s_dev_h:      cstr "device="
s_pq_h:       cstr " paging_queue="
s_sync_gpuva: cstr "\nmonitored_fence gpu_va="
s_sync_cpuva: cstr " cpu_va="
s_ctx_h:      cstr "context="
s_ret:        cstr " ret="
s_dstate:     cstr " device_exec_state="
s_ok:         cstr "DXG_PROBE_OK\n"
s_err_open:   cstr "ERR open /dev/dxg: "
s_err_enum:   cstr "ERR enum_adapters3: "
s_err_nogpu:  cstr "ERR no hardware render GPU found\n"
s_err_dev:    cstr "ERR create_device\n"
s_err_pq:     cstr "ERR create_paging_queue\n"
s_err_sync:   cstr "ERR create_monitored_fence\n"

align 8
file_end:

// ============================================================================
// BSS (Zero-Initialized Buffers, address-only region — 0 bytes on disk)
// ============================================================================
region bss, address=file_end
    g_adapters:   reserve u8[16 * dxg.D3dkmtAdapterInfo.SIZE], align=8
    g_vmem:       reserve u8[dxg.D3dkmtQueryVideoMemoryInfo.SIZE], align=8
    g_clk0:       reserve u8[dxg.D3dkmtQueryClockCalibration.SIZE], align=8
    g_clk1:       reserve u8[dxg.D3dkmtQueryClockCalibration.SIZE], align=8
    g_feat:       reserve u8[dxg.D3dkmtIsFeatureEnabled.SIZE], align=8
    g_stats:      reserve u8[dxg.D3dkmtQueryStatistics.SIZE], align=8
    g_pq:         reserve u8[dxg.D3dkmtCreatePagingQueue.SIZE], align=8
    g_sync:       reserve u8[dxg.D3dkmtCreateSynchronizationObject2.SIZE], align=8
    g_dstate:     reserve u8[dxg.D3dkmtGetDeviceState.SIZE], align=8
    mem_end:
end
