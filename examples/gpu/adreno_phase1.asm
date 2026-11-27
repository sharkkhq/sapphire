// examples/gpu/adreno_phase1.asm — Phase 1 Live Silicon Proof on Qualcomm Adreno X1-85 (A7xx)
// ZERO libc, ZERO libdxcore.so, ZERO Mesa, ZERO Vulkan, ZERO D3D12 — 100% pure selfhosted Kyogre assembly!
//
// End-to-end hardware proof via /dev/dxg (WDDM) + Layer 1 Adreno PM4 emitter (std/gpu/adreno/pm4.asm):
//   1. Enumerate adapters, select Adreno X1-85 hardware render GPU (render=1, compute_only=0, sw=0)
//   2. Create WDDM device (TDR enabled), paging queue, virtual context (node 0), and monitored fence
//   3. Allocate 1 GPU page (4 KiB), CPU-map (Lock2), MakeResident, MapGpuVirtualAddress, wait paging fence
//   4. Emit live Adreno A7xx PM4 command stream into GPU memory:
//        - CP_NOP(2)
//        - CP_MEM_WRITE(gpu_va + 256, 0xCAFEBABE)
//        - CP_MEM_WRITE(gpu_va + 264, 0x4B594F4752453031)
//        - CP_EVENT_WRITE7(CACHE_FLUSH_TS | WRITE_ENABLED, gpu_va + 272, 0x1337C0DE)
//        - CP_WAIT_MEM_WRITES + CP_WAIT_FOR_IDLE
//   5. Submit raw PM4 IB1 (null_rendering=0), signal monitored fence from GPU, wait on CPU
//   6. Invalidate cache, verify all 3 GPU-written values + monitored fence + device_exec_state == ACTIVE
//
// Build (byte-for-byte identical under ./kyogre-selfhost and ./kyogre):
//   ./kyogre-selfhost as --arch aarch64 -I . examples/gpu/adreno_phase1.asm -o adreno_phase1
//   chmod +x adreno_phase1 && ./adreno_phase1

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/abi/dxg.asm" as dxg
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/fmt.asm" as fmt
import "std/os/linux.asm" as linux
import "std/gpu/adreno/pm4_regs.asm" as pm4r
import "std/gpu/adreno/pm4.asm" as pm4
import "std/gpu/dxg/rt.asm" as dxgrt

// ============================================================================
// Constants
// ============================================================================
QC_ALLOC_PRIV_SIZE = 304            // 76 dwords (Qualcomm Snapdragon X Elite WDDM alloc header)

OFF_OUT32    = 256
OFF_OUT64    = 264
OFF_OUT_EV7  = 272

SENTINEL_32  = 0x11111111
SENTINEL_EV7 = 0x44444444

EXPECT_32    = 0xcafebabe
EXPECT_64_LO = 0x52453031           // "10ER"
EXPECT_64_HI = 0x4b594f47           // "GOYK" -> 0x4b594f4752453031 ("KYOGRE01")
EXPECT_EV7   = 0x1337c0de

// ============================================================================
// ELF64 Executable Header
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
// Print Helpers
// ============================================================================
align 4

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

// fail_code(x0=msg_cstr, x1=code, x2=exit_status) -> noreturn
fail_code:
    mov x27, x1
    mov x28, x2
    bl print_cstr
    mov x0, x27
    bl print_i64
    adr x0, s_nl
    bl print_cstr
    mov x0, x28
    b linux.exit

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
    mov x1, x0
    adr x0, s_err_open
    mov x2, 1
    b fail_code
.open_ok:
    mov x19, x0                     // x19 = dxg_fd

    // 2. Enumerate adapters & select Adreno X1-85 hardware render GPU
    mov x0, x19
    mov x1, dxg.ENUMADAPTERS_INCLUDE_COMPUTE_ONLY | dxg.ENUMADAPTERS_INCLUDE_DISPLAY_ONLY
    addr x2, g_adapters
    mov w3, 16
    bl dxgrt.dxg_enum_adapters3
    cmp x1, 0
    b.ge .enum_ok
    adr x0, s_err_enum
    mov x2, 2
    b fail_code
.enum_ok:
    mov x20, x0                     // x20 = adapter_count
    mov x21, 0                      // i
    mov w22, 0                      // w22 = selected GPU adapter
.enum_lp:
    cmp x21, x20
    b.hs .enum_done
    addr x9, g_adapters
    mov x1, dxg.D3dkmtAdapterInfo.SIZE
    mul x2, x21, x1
    add x9, x9, x2
    ldr w23, [x9, dxg.D3dkmtAdapterInfo.adapter_handle]
    mov x0, x19
    mov w1, w23
    bl dxgrt.dxg_query_adapter_type
    cbnz w22, .close_adp
    tst w0, dxg.ADAPTERTYPE_RENDER_SUPPORTED
    b.eq .close_adp
    tst w0, dxg.ADAPTERTYPE_COMPUTE_ONLY
    b.ne .close_adp
    tst w0, dxg.ADAPTERTYPE_SOFTWARE_DEVICE
    b.ne .close_adp
    mov w22, w23
    b .next_adp
.close_adp:
    mov x0, x19
    mov w1, w23
    bl dxgrt.dxg_close_adapter
.next_adp:
    add x21, x21, 1
    b .enum_lp
.enum_done:
    cbnz w22, .have_gpu
    adr x0, s_err_nogpu
    mov x1, 0
    mov x2, 3
    b fail_code

.have_gpu:
    // 3. Create Device (TDR active), Paging Queue, Virtual Context (node 0), Monitored Fence
    mov x0, x19
    mov w1, w22
    bl dxgrt.dxg_create_device
    cmp x1, 0
    b.ge .dev_ok
    adr x0, s_err_dev
    mov x2, 4
    b fail_code
.dev_ok:
    mov w23, w0                     // w23 = device

    mov x0, x19
    mov w1, w23
    addr x2, g_pq
    bl dxgrt.dxg_create_paging_queue
    cmp x0, 0
    b.ge .pq_ok
    mov x1, x0
    adr x0, s_err_pq
    mov x2, 5
    b fail_code
.pq_ok:

    mov x0, x19
    mov w1, w23
    mov w2, 0                       // node 0 (3D/CP ring)
    mov w3, 0                       // flags (disable_gpu_timeout=0)
    mov x4, 0                       // priv_drv_data = NULL
    mov w5, 0
    bl dxgrt.dxg_create_context
    cmp x1, 0
    b.ge .ctx_ok
    adr x0, s_err_ctx
    mov x2, 6
    b fail_code
.ctx_ok:
    mov w24, w0                     // w24 = context

    mov x0, x19
    mov w1, w23
    mov x2, 0
    addr x3, g_sync
    bl dxgrt.dxg_create_monitored_fence
    cmp x0, 0
    b.ge .sync_ok
    mov x1, x0
    adr x0, s_err_sync
    mov x2, 7
    b fail_code
.sync_ok:

    // 4. Create 1-page GPU allocation with Qualcomm 304B allocation private driver data
    addr x0, g_qc_priv
    mov x1, QC_ALLOC_PRIV_SIZE
    bl mem.zero
    addr x9, g_qc_priv
    mov w1, 0x130                   // size = 304 bytes
    str w1, [x9, 0]
    mov w1, 0x1                     // type
    str w1, [x9, 8]
    mov w1, 1                       // pages = 1 (4096 B)
    str w1, [x9, 16]
    mov w1, 0x4                     // format
    str w1, [x9, 24]
    mov w1, 0x1
    str w1, [x9, 56]
    mov w1, 0x3d                    // Qualcomm GPU-format tag
    str w1, [x9, 68]

    addr x0, g_ainfo
    mov x1, dxg.D3dddiAllocationInfo2.SIZE
    bl mem.zero
    addr x9, g_ainfo
    addr x1, g_qc_priv
    str x1, [x9, dxg.D3dddiAllocationInfo2.priv_drv_data]
    mov w1, QC_ALLOC_PRIV_SIZE
    str w1, [x9, dxg.D3dddiAllocationInfo2.priv_drv_data_size]

    addr x0, g_calloc
    mov x1, dxg.D3dkmtCreateAllocation.SIZE
    bl mem.zero
    addr x9, g_calloc
    str w23, [x9, dxg.D3dkmtCreateAllocation.device]
    mov w1, 1
    str w1, [x9, dxg.D3dkmtCreateAllocation.alloc_count]
    addr x1, g_ainfo
    str x1, [x9, dxg.D3dkmtCreateAllocation.allocation_info]

    mov x0, x19
    mov x1, x9
    bl dxgrt.dxg_create_alloc
    cmp x0, 0
    b.ge .alloc_ok
    mov x1, x0
    adr x0, s_err_alloc
    mov x2, 8
    b fail_code
.alloc_ok:
    addr x9, g_ainfo
    ldr w25, [x9, dxg.D3dddiAllocationInfo2.allocation]   // w25 = alloc handle

    // 5. Lock2 -> get CPU VA
    mov x0, x19
    mov w1, w23
    mov w2, w25
    addr x3, g_cpu_va
    bl dxgrt.dxg_lock2
    cmp x0, 0
    b.ge .lock_ok
    mov x1, x0
    adr x0, s_err_lock
    mov x2, 9
    b fail_code
.lock_ok:
    addr x9, g_cpu_va
    ldr x26, [x9]                   // x26 = CPU VA of 4 KiB GPU page

    // 6. MakeResident + MapGpuVirtualAddress + Wait on Paging Fence
    addr x9, g_alloc_arr
    str w25, [x9]
    mov x0, x19
    addr x10, g_pq
    ldr w1, [x10, dxg.D3dkmtCreatePagingQueue.paging_queue]
    mov x2, x9
    mov w3, 1
    addr x4, g_pfence
    bl dxgrt.dxg_make_resident
    cmp x0, 0
    b.ge .res_ok
    mov x1, x0
    adr x0, s_err_res
    mov x2, 10
    b fail_code
.res_ok:

    addr x0, g_mapva
    mov x1, dxg.D3dddiMapGpuVirtualAddress.SIZE
    bl mem.zero
    addr x9, g_mapva
    addr x10, g_pq
    ldr w1, [x10, dxg.D3dkmtCreatePagingQueue.paging_queue]
    str w1, [x9, dxg.D3dddiMapGpuVirtualAddress.paging_queue]
    str w25, [x9, dxg.D3dddiMapGpuVirtualAddress.allocation]
    mov x1, 1
    str x1, [x9, dxg.D3dddiMapGpuVirtualAddress.size_in_pages]
    mov x1, dxg.D3DDDI_GPUVA_PROT_WRITE | dxg.D3DDDI_GPUVA_PROT_EXECUTE
    str x1, [x9, dxg.D3dddiMapGpuVirtualAddress.protection]

    mov x0, x19
    mov x1, x9
    bl dxgrt.dxg_map_gpu_va
    cmp x0, 0
    b.ge .map_ok
    mov x1, x0
    adr x0, s_err_map
    mov x2, 11
    b fail_code
.map_ok:
    addr x9, g_mapva
    ldr x27, [x9, dxg.D3dddiMapGpuVirtualAddress.virtual_address]     // x27 = GPU VA
    ldr x3,  [x9, dxg.D3dddiMapGpuVirtualAddress.paging_fence_value]
    addr x10, g_pfence
    ldr x4, [x10]
    cmp x3, x4
    csel x3, x3, x4, hi             // max(make_resident_fence, map_gpu_va_fence)
    cbz x3, .paging_done
    mov x0, x19
    mov w1, w23
    addr x10, g_pq
    ldr w2, [x10, dxg.D3dkmtCreatePagingQueue.sync_object]
    bl dxgrt.dxg_wait_fence_cpu
    cmp x0, 0
    b.ge .paging_done
    mov x1, x0
    adr x0, s_err_pwait
    mov x2, 12
    b fail_code
.paging_done:

    adr x0, s_mapped
    bl print_cstr
    mov x0, x27
    bl print_hex
    adr x0, s_cpuva
    bl print_cstr
    mov x0, x26
    bl print_hex
    adr x0, s_nl
    bl print_cstr

    // 7. Zero page, plant CPU sentinels at +256/+264/+272, emit Adreno A7xx PM4 stream at +0!
    mov x0, x26
    mov x1, 4096
    bl mem.zero

    movi w1, SENTINEL_32
    str w1, [x26, OFF_OUT32]
    movi x1, 0x2222222233333333
    str x1, [x26, OFF_OUT64]
    movi w1, SENTINEL_EV7
    str w1, [x26, OFF_OUT_EV7]

    addr x0, g_pm4
    mov x1, x26
    mov x2, 64                      // 256-byte command buffer capacity (before +256 targets)
    bl pm4.pm4_init

    // CP_NOP(2)
    addr x0, g_pm4
    mov w1, 2
    bl pm4.pm4_emit_nop
    mov x28, x0

    // CP_MEM_WRITE32(gpu_va + 256, 0xCAFEBABE)
    addr x0, g_pm4
    add x1, x27, OFF_OUT32
    movi w2, EXPECT_32
    bl pm4.pm4_emit_mem_write32
    and x28, x28, x0

    // CP_MEM_WRITE64(gpu_va + 264, 0x4B594F4752453031)
    addr x0, g_pm4
    add x1, x27, OFF_OUT64
    movi x2, (EXPECT_64_HI << 32) | EXPECT_64_LO
    bl pm4.pm4_emit_mem_write64
    and x28, x28, x0

    // CP_EVENT_WRITE7(CACHE_FLUSH_TS | WRITE_ENABLED, gpu_va + 272, 0x1337C0DE)
    addr x0, g_pm4
    mov w1, pm4r.CACHE_FLUSH_TS
    add x2, x27, OFF_OUT_EV7
    movi w3, EXPECT_EV7
    bl pm4.pm4_emit_event_write7_ts32
    and x28, x28, x0

    // CP_WAIT_MEM_WRITES + CP_WAIT_FOR_IDLE
    addr x0, g_pm4
    bl pm4.pm4_emit_wait_mem_writes
    and x28, x28, x0
    addr x0, g_pm4
    bl pm4.pm4_emit_wait_for_idle
    and x28, x28, x0

    cbnz x28, .pm4_ok
    adr x0, s_err_pm4
    mov x1, 0
    mov x2, 16
    b fail_code
.pm4_ok:

    addr x0, g_pm4
    bl pm4.pm4_len_bytes
    mov w28, w0                     // w28 = PM4 command stream byte length

    dsb sy                          // ensure CPU writes to command buffer are visible before submit

    adr x0, s_pm4_len
    bl print_cstr
    mov w0, w28
    bl print_u64
    adr x0, s_bytes_nl
    bl print_cstr

    // 8. Submit raw Adreno PM4 IB1 (null_rendering=0, priv_drv_data_size=0)
    addr x0, g_submit
    mov x1, dxg.D3dkmtSubmitCommand.SIZE
    bl mem.zero
    addr x9, g_submit
    str x27, [x9, dxg.D3dkmtSubmitCommand.command_buffer]
    str w28, [x9, dxg.D3dkmtSubmitCommand.command_length]
    mov w1, 1
    str w1,  [x9, dxg.D3dkmtSubmitCommand.broadcast_context_count]
    str w24, [x9, dxg.D3dkmtSubmitCommand.broadcast_context]

    mov x0, x19
    mov x1, x9
    bl dxgrt.dxg_submit_command
    cmp x0, 0
    b.ge .sub_ok
    mov x1, x0
    adr x0, s_err_sub
    mov x2, 13
    b fail_code
.sub_ok:

    // 9. Signal monitored fence (value = 1) on GPU context and wait on CPU
    mov x0, x19
    mov w1, w24
    addr x10, g_sync
    ldr w2, [x10, dxg.D3dkmtCreateSynchronizationObject2.sync_object]
    mov x3, 1
    bl dxgrt.dxg_signal_fence_gpu2
    cmp x0, 0
    b.ge .sig_ok
    mov x1, x0
    adr x0, s_err_sig
    mov x2, 14
    b fail_code
.sig_ok:

    mov x0, x19
    mov w1, w23
    addr x10, g_sync
    ldr w2, [x10, dxg.D3dkmtCreateSynchronizationObject2.sync_object]
    mov x3, 1
    bl dxgrt.dxg_wait_fence_cpu
    cmp x0, 0
    b.ge .wait_ok
    mov x1, x0
    adr x0, s_err_wait
    mov x2, 15
    b fail_code
.wait_ok:

    // 10. Invalidate CPU cache on allocation & inspect hardware-written memory + device state
    mov x0, x19
    mov w1, w23
    mov w2, w25
    mov x3, 0
    mov x4, 4096
    bl dxgrt.dxg_invalidate_cache
    cmp x0, 0
    b.ge .inv_ok
    mov x1, x0
    adr x0, s_err_inv
    mov x2, 17
    b fail_code
.inv_ok:
    dsb sy

    mov x0, x19
    mov w1, w23
    mov w2, dxg.D3DKMT_DEVICESTATE_EXECUTION
    addr x3, g_dstate
    bl dxgrt.dxg_get_device_state
    cmp x0, 0
    b.ge .dstate_ok
    mov x1, x0
    adr x0, s_err_state
    mov x2, 18
    b fail_code
.dstate_ok:

    // Print readback values
    adr x0, s_res_w32
    bl print_cstr
    ldr w0, [x26, OFF_OUT32]
    bl print_hex
    adr x0, s_res_w64
    bl print_cstr
    ldr x0, [x26, OFF_OUT64]
    bl print_hex
    adr x0, s_res_ev7
    bl print_cstr
    ldr w0, [x26, OFF_OUT_EV7]
    bl print_hex
    adr x0, s_res_fence
    bl print_cstr
    addr x10, g_sync
    ldr x11, [x10, dxg.D3dkmtCreateSynchronizationObject2.fence_cpu_va]
    ldr x0, [x11]
    bl print_u64
    adr x0, s_res_state
    bl print_cstr
    addr x10, g_dstate
    ldr w0, [x10, dxg.D3dkmtGetDeviceState.state_data]
    bl print_u64
    adr x0, s_nl
    bl print_cstr

    // Verify all 5 hardware invariants strictly (never fake success!)
    mov x28, 0                      // exit code (0 = all verified)

    ldr w0, [x26, OFF_OUT32]
    movi w1, EXPECT_32
    cmp w0, w1
    b.eq .chk_64
    mov x28, 20
.chk_64:
    ldr x0, [x26, OFF_OUT64]
    movi x1, (EXPECT_64_HI << 32) | EXPECT_64_LO
    cmp x0, x1
    b.eq .chk_ev7
    mov x28, 21
.chk_ev7:
    ldr w0, [x26, OFF_OUT_EV7]
    movi w1, EXPECT_EV7
    cmp w0, w1
    b.eq .chk_fence
    mov x28, 22
.chk_fence:
    addr x10, g_sync
    ldr x11, [x10, dxg.D3dkmtCreateSynchronizationObject2.fence_cpu_va]
    ldr x0, [x11]
    cmp x0, 1
    b.eq .chk_state
    mov x28, 23
.chk_state:
    addr x10, g_dstate
    ldr w0, [x10, dxg.D3dkmtGetDeviceState.state_data]
    cmp w0, dxg.D3DKMT_DEVICEEXECUTION_ACTIVE
    b.eq .teardown
    mov x28, 24

.teardown:
    mov x0, x19
    mov w1, w23
    mov w2, w25
    bl dxgrt.dxg_unlock2

    addr x9, g_alloc_arr
    str w25, [x9]
    mov x0, x19
    mov w1, w23
    mov w2, 0
    mov x3, x9
    mov w4, 1
    bl dxgrt.dxg_destroy_alloc

    mov x0, x19
    mov w1, w24
    bl dxgrt.dxg_destroy_context

    mov x0, x19
    addr x10, g_sync
    ldr w1, [x10, dxg.D3dkmtCreateSynchronizationObject2.sync_object]
    bl dxgrt.dxg_destroy_syncobj

    mov x0, x19
    addr x10, g_pq
    ldr w1, [x10, dxg.D3dkmtCreatePagingQueue.paging_queue]
    bl dxgrt.dxg_destroy_paging_queue

    mov x0, x19
    mov w1, w23
    bl dxgrt.dxg_destroy_device

    mov x0, x19
    mov w1, w22
    bl dxgrt.dxg_close_adapter

    mov x0, x19
    bl linux.close

    cbnz x28, .verify_failed
    adr x0, s_ok
    bl print_cstr
    mov x0, 0
    b linux.exit

.verify_failed:
    adr x0, s_fail_verify
    bl print_cstr
    mov x0, x28
    bl print_u64
    adr x0, s_nl
    bl print_cstr
    mov x0, x28
    b linux.exit

// ============================================================================
// Emitted Standard Library Regions
// ============================================================================
emit mem.text
emit str.text
emit fmt.text
emit linux.text
emit pm4.text
emit dxgrt.text

// ============================================================================
// Read-Only Strings
// ============================================================================
s_banner:      cstr "=== Kyogre Phase 1: Raw Adreno X1-85 PM4 Silicon Proof ===\n"
s_dev_dxg:     cstr "/dev/dxg"
s_0x:          cstr "0x"
s_nl:          cstr "\n"
s_mapped:      cstr "gpu_buf gpu_va="
s_cpuva:       cstr " cpu_va="
s_pm4_len:     cstr "pm4_ib1 len="
s_bytes_nl:    cstr " bytes (CP_NOP + CP_MEM_WRITE32 + CP_MEM_WRITE64 + CP_EVENT_WRITE7[CACHE_FLUSH_TS] + WAITS)\n"
s_res_w32:     cstr "gpu_readback mem32="
s_res_w64:     cstr " mem64="
s_res_ev7:     cstr " event_ts32="
s_res_fence:   cstr " fence="
s_res_state:   cstr " exec_state="
s_ok:          cstr "ADRENO_PHASE1_SILICON_PROVEN\n"
s_fail_verify: cstr "ERR hardware readback mismatch code="
s_err_open:    cstr "ERR open /dev/dxg: "
s_err_enum:    cstr "ERR enum_adapters3: "
s_err_nogpu:   cstr "ERR no render GPU: "
s_err_dev:     cstr "ERR create_device: "
s_err_pq:      cstr "ERR create_paging_queue: "
s_err_ctx:     cstr "ERR create_context: "
s_err_sync:    cstr "ERR create_monitored_fence: "
s_err_alloc:   cstr "ERR create_alloc: "
s_err_lock:    cstr "ERR lock2: "
s_err_res:     cstr "ERR make_resident: "
s_err_map:     cstr "ERR map_gpu_va: "
s_err_pwait:   cstr "ERR wait_paging_fence: "
s_err_sub:     cstr "ERR submit_command: "
s_err_sig:     cstr "ERR signal_fence_gpu2: "
s_err_wait:    cstr "ERR wait_fence_cpu: "
s_err_pm4:     cstr "ERR pm4_emit overflow: "
s_err_inv:     cstr "ERR invalidate_cache: "
s_err_state:   cstr "ERR get_device_state: "

align 8
file_end:

// ============================================================================
// BSS (Zero-Initialized Buffers, address-only region — 0 bytes on disk)
// ============================================================================
region bss, address=file_end
    g_adapters:  reserve u8[16 * dxg.D3dkmtAdapterInfo.SIZE], align=8
    g_pq:        reserve u8[dxg.D3dkmtCreatePagingQueue.SIZE], align=8
    g_sync:      reserve u8[dxg.D3dkmtCreateSynchronizationObject2.SIZE], align=8
    g_qc_priv:   reserve u8[QC_ALLOC_PRIV_SIZE], align=8
    g_ainfo:     reserve u8[dxg.D3dddiAllocationInfo2.SIZE], align=8
    g_calloc:    reserve u8[dxg.D3dkmtCreateAllocation.SIZE], align=8
    g_alloc_arr: reserve u32[4], align=8
    g_cpu_va:    reserve u64, align=8
    g_pfence:    reserve u64, align=8
    g_mapva:     reserve u8[dxg.D3dddiMapGpuVirtualAddress.SIZE], align=8
    g_pm4:       reserve pm4.Pm4Stream, align=8
    g_submit:    reserve u8[dxg.D3dkmtSubmitCommand.SIZE], align=8
    g_dstate:    reserve u8[dxg.D3dkmtGetDeviceState.SIZE], align=8
    mem_end:
end
