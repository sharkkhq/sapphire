// examples/gpu/adreno_compute_ppm.asm — Phase 2 Live Silicon Proof: 65,536-Thread GPU Compute Shader -> PPM
// ZERO libc, ZERO libdxcore.so, ZERO Mesa, ZERO Vulkan, ZERO D3D12, ZERO LLVM!
// 100% pure selfhosted Kyogre AArch64 assembly:
//   1. Defines a 256x256 procedural RGBA shader ONCE using backend-agnostic std/gpu/shader_ir.asm
//   2. Lowers the portable ShaderIr -> native 64-bit Adreno A7xx `ir3` machine code (std/gpu/adreno/ir3.asm)
//   3. Dispatches 65,536 GPU threads (32x32 workgroups of 8x8) on live Qualcomm Adreno X1-85 via /dev/dxg
//   4. Verifies ALL 65,536 GPU-computed pixels bit-for-bit on CPU (R=x, G=y, B=x^y, A=255)
//   5. Optional `--out <path.ppm>` packs RGBA8 -> P6 PPM via std/gfx/ppm.asm and writes to disk
//
// Build (byte-for-byte identical under ./kyogre-selfhost and ./kyogre):
//   ./kyogre-selfhost as --arch aarch64 -I . examples/gpu/adreno_compute_ppm.asm -o adreno_compute_ppm
//   chmod +x adreno_compute_ppm && ./adreno_compute_ppm [--out /tmp/adreno_xor.ppm]

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/abi/dxg.asm" as dxg
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/fmt.asm" as fmt
import "std/os/linux.asm" as linux
import "std/gfx/ppm.asm" as ppm
import "std/gpu/shader_ir.asm" as shir
import "std/gpu/adreno/pm4_regs.asm" as pm4r
import "std/gpu/adreno/pm4.asm" as pm4
import "std/gpu/adreno/ir3.asm" as ir3
import "std/gpu/adreno/compute.asm" as cs
import "std/gpu/dxg/rt.asm" as dxgrt

// ============================================================================
// Constants
// ============================================================================
IMG_W      = 256
IMG_H      = 256
IMG_PIXELS = IMG_W * IMG_H          // 65,536 pixels
RGBA_BYTES = IMG_PIXELS * 4         // 262,144 bytes (64 pages)
RGB_BYTES  = IMG_PIXELS * 3         // 196,608 bytes

LOCAL_X    = 8
LOCAL_Y    = 8
LOCAL_Z    = 1
GRID_X     = IMG_W >> 3             // 32 (IMG_W / LOCAL_X)
GRID_Y     = IMG_H >> 3             // 32 (IMG_H / LOCAL_Y)
GRID_Z     = 1

// Single 320 KiB (80-page) GPU allocation layout:
//   +0x00000 : PM4 IB1 command stream (4 KiB)
//   +0x01000 : Native Adreno A7xx ir3 shader binary (4 KiB)
//   +0x10000 : 256x256 RGBA8 output framebuffer (256 KiB, 64 KiB aligned)
GPU_ALLOC_PAGES = 80
GPU_ALLOC_BYTES = GPU_ALLOC_PAGES * 4096
OFF_SHADER      = 0x1000
OFF_FB          = 0x10000

QC_ALLOC_PRIV_SIZE = 304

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
// Backend-Agnostic Compute Shader Definition (Zero Vendor Assumptions!)
// ============================================================================
// build_xor_rgba_shader(x0=ShaderIr*, x1=ShaderIrOp* buf, x2=cap) -> x0=1 ok / 0 fail
//   v0  = GLOBAL_ID_X (R = x)
//   v1  = GLOBAL_ID_Y (G = y)
//   v2  = uniform[0]  (width = 256)
//   v3  = MUL_U32(v1, v2)
//   v4  = ADD_U32(v3, v0)           (pixel index)
//   v5  = SHL_U32_IMM(v4, 2)        (byte offset)
//   v6  = XOR_U32(v0, v1)           (B = x ^ y)
//   v7  = SHL_U32_IMM(v1, 8)        (G << 8)
//   v8  = OR_U32(v0, v7)            ((G << 8) | R)
//   v9  = SHL_U32_IMM(v6, 16)       (B << 16)
//   v10 = OR_U32(v8, v9)            ((B << 16) | (G << 8) | R)
//   v11 = OR_U32_IMM(v10, 0xff000000) (little-endian RGBA8)
//   STORE_U32(buf=0, byte_off=v5, val=v11)
//   END
align 4
build_xor_rgba_shader:
    frame save x30, x19, x20 align 16
        mov x19, x0
        mov w3, LOCAL_X
        mov w4, LOCAL_Y
        mov w5, LOCAL_Z
        mov w6, 1                   // 1 abstract storage buffer (buf0 = RGBA framebuffer)
        bl shir.shir_init
        mov x20, x0

        mov x0, x19
        mov w1, 0
        mov w2, shir.SH_SYS_GLOBAL_ID_X
        bl shir.shir_mov_sys
        and x20, x20, x0

        mov x0, x19
        mov w1, 1
        mov w2, shir.SH_SYS_GLOBAL_ID_Y
        bl shir.shir_mov_sys
        and x20, x20, x0

        mov x0, x19
        mov w1, 2
        mov w2, 0                   // uniform[0] = IMG_W
        bl shir.shir_mov_uniform
        and x20, x20, x0

        mov x0, x19
        mov w1, shir.SH_OP_MUL_U32
        mov w2, 3
        mov w3, 1
        mov w4, 2
        bl shir.shir_binop
        and x20, x20, x0

        mov x0, x19
        mov w1, shir.SH_OP_ADD_U32
        mov w2, 4
        mov w3, 3
        mov w4, 0
        bl shir.shir_binop
        and x20, x20, x0

        mov x0, x19
        mov w1, shir.SH_OP_SHL_U32_IMM
        mov w2, 5
        mov w3, 4
        mov w4, 2
        bl shir.shir_immop
        and x20, x20, x0

        mov x0, x19
        mov w1, shir.SH_OP_XOR_U32
        mov w2, 6
        mov w3, 0
        mov w4, 1
        bl shir.shir_binop
        and x20, x20, x0

        mov x0, x19
        mov w1, shir.SH_OP_SHL_U32_IMM
        mov w2, 7
        mov w3, 1
        mov w4, 8
        bl shir.shir_immop
        and x20, x20, x0

        mov x0, x19
        mov w1, shir.SH_OP_OR_U32
        mov w2, 8
        mov w3, 0
        mov w4, 7
        bl shir.shir_binop
        and x20, x20, x0

        mov x0, x19
        mov w1, shir.SH_OP_SHL_U32_IMM
        mov w2, 9
        mov w3, 6
        mov w4, 16
        bl shir.shir_immop
        and x20, x20, x0

        mov x0, x19
        mov w1, shir.SH_OP_OR_U32
        mov w2, 10
        mov w3, 8
        mov w4, 9
        bl shir.shir_binop
        and x20, x20, x0

        mov x0, x19
        mov w1, shir.SH_OP_OR_U32_IMM
        mov w2, 11
        mov w3, 10
        movi w4, 0xff000000
        bl shir.shir_immop
        and x20, x20, x0

        mov x0, x19
        mov w1, 0                   // buf0
        mov w2, 5                   // byte_off = v5
        mov w3, 11                  // val = v11
        bl shir.shir_store_u32
        and x20, x20, x0

        mov x0, x19
        bl shir.shir_end
        and x0, x20, x0
    end
    ret

// ============================================================================
// Entry Point
// ============================================================================
align 4
_start:
    // Parse optional `--out <path>` from Linux ELF initial stack: [sp]=argc, [sp+8]=argv[0], ...
    ldr x9, [sp]                    // argc
    add x10, sp, 8                  // argv
    addr x11, g_out_path
    str xzr, [x11]
    cmp x9, 1
    b.le .arg_done
    cmp x9, 3
    b.ne .bad_args
    ldr x0, [x10, 8]                // argv[1]
    adr x1, s_flag_out
    stp x10, x11, [sp, -16]!
    bl str.eq
    ldp x10, x11, [sp], 16
    cbz x0, .bad_args
    ldr x14, [x10, 16]              // argv[2]
    str x14, [x11]
    b .arg_done
.bad_args:
    adr x0, s_err_args
    mov x1, 0
    mov x2, 2
    b fail_code
.arg_done:

    adr x0, s_banner
    bl print_cstr

    // 1. Open /dev/dxg & select Adreno X1-85 render GPU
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
    mov x20, x0
    mov x21, 0
    mov w22, 0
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
    // 2. Create Device, Paging Queue, Virtual Context (node 0), Monitored Fence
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
    mov w2, 0
    mov w3, 0
    mov x4, 0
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

    // 3. Allocate 320 KiB (80 pages) GPU buffer (priv[4] = byte size!)
    addr x0, g_qc_priv
    mov x1, QC_ALLOC_PRIV_SIZE
    bl mem.zero
    addr x9, g_qc_priv
    mov w1, 0x130
    str w1, [x9, 0]
    mov w1, 0x1
    str w1, [x9, 8]
    movi w1, GPU_ALLOC_BYTES        // priv[4] = allocation size in bytes (327,680 B)
    str w1, [x9, 16]
    mov w1, 0x4
    str w1, [x9, 24]
    mov w1, 0x1
    str w1, [x9, 56]
    mov w1, 0x3d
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

    // 4. Lock2 -> CPU VA, MakeResident, MapGpuVirtualAddress (80 pages), wait max paging fence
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
    ldr x26, [x9]                   // x26 = CPU base VA (320 KiB)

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
    mov x1, GPU_ALLOC_PAGES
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
    ldr x27, [x9, dxg.D3dddiMapGpuVirtualAddress.virtual_address]     // x27 = GPU base VA
    ldr x3,  [x9, dxg.D3dddiMapGpuVirtualAddress.paging_fence_value]
    addr x10, g_pfence
    ldr x4, [x10]
    cmp x3, x4
    csel x3, x3, x4, hi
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

    // Zero command + shader area, fill framebuffer with sentinel 0x55
    mov x0, x26
    mov x1, OFF_FB
    bl mem.zero
    add x0, x26, OFF_FB
    mov x1, 0x55
    movi x2, RGBA_BYTES
    bl mem.set

    // 5. Build portable ShaderIr and lower to native Adreno A7xx ir3 machine code at +OFF_SHADER!
    addr x0, g_shir
    addr x1, g_ir_ops
    mov x2, 64
    bl build_xor_rgba_shader
    cbnz x0, .ir_ok
    adr x0, s_err_ir
    mov x1, 0
    mov x2, 13
    b fail_code
.ir_ok:

    addr x0, g_shir
    add x1, x26, OFF_SHADER         // write native ir3 machine code directly into GPU memory!
    mov x2, 512                     // 4 KiB capacity (512 x 64-bit ir3 instructions)
    addr x3, g_artifact
    bl ir3.ir3_lower_shader_ir
    cbnz x0, .lower_ok
    adr x0, s_err_lower
    mov x1, 0
    mov x2, 14
    b fail_code
.lower_ok:

    // 6. Populate shader constants: c0:c1 = fb_gpu_va (buf0), c2 = IMG_W (uniform[0]), c3 = 0
    addr x9, g_consts
    add x10, x27, OFF_FB            // fb_gpu_va
    str w10, [x9, 0]                // c0 = fb_va_lo
    lsr x11, x10, 32
    str w11, [x9, 4]                // c1 = fb_va_hi
    mov w11, IMG_W
    str w11, [x9, 8]                // c2 = uniform[0] = 256
    str wzr, [x9, 12]               // c3 = 0

    // 7. Build A7xx compute dispatch PM4 IB1 at +0 using std/gpu/adreno/compute.asm
    addr x0, g_pm4
    mov x1, x26
    mov x2, 1024                    // 4 KiB command buffer
    bl pm4.pm4_init

    addr x9, g_desc
    add x10, x27, OFF_SHADER
    str x10, [x9, cs.CsDispatchDesc.shader_gpu_va]
    addr x10, g_consts
    str x10, [x9, cs.CsDispatchDesc.consts_ptr]
    addr x10, g_artifact
    str x10, [x9, cs.CsDispatchDesc.artifact_ptr]
    mov w10, LOCAL_X
    str w10, [x9, cs.CsDispatchDesc.local_x]
    mov w10, LOCAL_Y
    str w10, [x9, cs.CsDispatchDesc.local_y]
    mov w10, LOCAL_Z
    str w10, [x9, cs.CsDispatchDesc.local_z]
    mov w10, GRID_X
    str w10, [x9, cs.CsDispatchDesc.grid_x]
    mov w10, GRID_Y
    str w10, [x9, cs.CsDispatchDesc.grid_y]
    mov w10, GRID_Z
    str w10, [x9, cs.CsDispatchDesc.grid_z]
    mov w10, 1                      // upload 1 vec4 (c0..c3)
    str w10, [x9, cs.CsDispatchDesc.const_upload_vec4s]
    str wzr, [x9, cs.CsDispatchDesc._pad0]

    addr x0, g_pm4
    mov x1, x9
    bl cs.cs_emit_dispatch
    cbnz x0, .cs_ok
    adr x0, s_err_cs
    mov x1, 0
    mov x2, 15
    b fail_code
.cs_ok:

    addr x0, g_pm4
    bl pm4.pm4_len_bytes
    mov w28, w0                     // w28 = IB1 byte length
    dsb sy

    // Print lowered artifact & dispatch summary
    adr x0, s_info_ir
    bl print_cstr
    addr x9, g_shir
    ldr x0, [x9, shir.ShaderIr.count]
    bl print_u64
    adr x0, s_info_ir3
    bl print_cstr
    addr x9, g_artifact
    ldr x0, [x9, shir.ShaderArtifact.code_bytes]
    bl print_u64
    adr x0, s_info_ib
    bl print_cstr
    mov w0, w28
    bl print_u64
    adr x0, s_info_end
    bl print_cstr

    // 8. Submit IB1 to Adreno X1-85, signal monitored fence, wait on CPU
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
    mov x2, 16
    b fail_code
.sub_ok:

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
    mov x2, 17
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
    mov x2, 18
    b fail_code
.wait_ok:

    // 9. Invalidate CPU cache across full 320 KiB allocation & check device execution state
    mov x0, x19
    mov w1, w23
    mov w2, w25
    mov x3, 0
    movi x4, GPU_ALLOC_BYTES
    bl dxgrt.dxg_invalidate_cache
    cmp x0, 0
    b.ge .inv_ok
    mov x1, x0
    adr x0, s_err_inv
    mov x2, 19
    b fail_code
.inv_ok:
    dsb sy

    mov x0, x19
    mov w1, w23
    mov w2, dxg.D3DKMT_DEVICESTATE_EXECUTION
    addr x3, g_dstate
    bl dxgrt.dxg_get_device_state
    cmp x0, 0
    b.ge .state_ok
    mov x1, x0
    adr x0, s_err_state
    mov x2, 20
    b fail_code
.state_ok:

    // 10. Exhaustively verify ALL 65,536 GPU-computed RGBA8 pixels bit-for-bit!
    add x9, x26, OFF_FB             // fb ptr
    mov x10, 0                      // mismatch_count = 0
    mov w11, 0                      // y = 0
.vy_lp:
    cmp w11, IMG_H
    b.hs .vy_done
    mov w12, 0                      // x = 0
.vx_lp:
    cmp w12, IMG_W
    b.hs .vx_done
    eor w13, w12, w11               // B = x ^ y
    movi w14, 0xff000000
    orr w14, w14, w13, lsl 16       // B << 16
    orr w14, w14, w11, lsl 8        // G << 8
    orr w14, w14, w12               // R
    lsl w15, w11, 8                 // y * 256
    add w15, w15, w12               // idx
    ldr w0, [x9, x15, lsl 2]
    cmp w0, w14
    b.eq .v_match
    add x10, x10, 1
.v_match:
    add w12, w12, 1
    b .vx_lp
.vx_done:
    add w11, w11, 1
    b .vy_lp
.vy_done:
    mov x28, x10                    // x28 = mismatch_count

    adr x0, s_verify_pre
    bl print_cstr
    mov x0, x28
    bl print_u64
    adr x0, s_verify_st
    bl print_cstr
    addr x9, g_dstate
    ldr w0, [x9, dxg.D3dkmtGetDeviceState.state_data]
    bl print_u64
    adr x0, s_verify_p0
    bl print_cstr
    add x9, x26, OFF_FB
    movi x10, (123 * IMG_W + 45) * 4        // sample pixel (45, 123)
    ldr w0, [x9, x10]
    bl print_hex
    adr x0, s_nl
    bl print_cstr

    // 11. Optional `--out <path.ppm>`: pack 256x256 RGBA8 -> P6 PPM via std/gfx/ppm.asm!
    addr x9, g_out_path
    ldr x10, [x9]
    cbz x10, .skip_ppm
    cbnz x28, .skip_ppm

    // Write P6 header + pack RGBA8 -> RGB24 into g_ppm_hdr / g_rgb_buf
    addr x0, g_ppm_hdr
    mov w1, IMG_W
    mov w2, IMG_H
    bl ppm.write_header
    mov x20, x0                     // x20 = header byte length

    addr x0, g_rgb_buf
    add x1, x26, OFF_FB
    mov w2, IMG_W
    mov w3, IMG_H
    mov w4, IMG_W * 4               // row_pitch
    mov w5, 0                       // is_bgra = 0 (RGBA8!)
    mov w6, 0                       // lit_thresh = 0 (unused; satisfies ppm.pack_rgba8 contract)
    bl ppm.pack_rgba8

    mov x0, sys.AT_FDCWD
    addr x9, g_out_path
    ldr x1, [x9]
    mov x2, sys.O_WRCREAT
    mov x3, 0x1a4                   // 0644
    bl linux.openat
    cmp x0, 0
    b.lt .ppm_err
    mov x21, x0                     // x21 = out_fd

    mov x0, x21
    addr x1, g_ppm_hdr
    mov x2, x20
    bl linux.write_all
    cmp x0, x20
    b.ne .ppm_err_close

    mov x0, x21
    addr x1, g_rgb_buf
    movi x2, RGB_BYTES
    bl linux.write_all
    movi x1, RGB_BYTES
    cmp x0, x1
    b.ne .ppm_err_close

    mov x0, x21
    bl linux.close

    adr x0, s_ppm_ok
    bl print_cstr
    addr x9, g_out_path
    ldr x0, [x9]
    bl print_cstr
    adr x0, s_nl
    bl print_cstr
    b .skip_ppm

.ppm_err_close:
    mov x0, x21
    bl linux.close
.ppm_err:
    addr x9, g_ppm_fail
    mov w1, 1
    str w1, [x9]

.skip_ppm:
    // 12. Clean teardown of all WDDM handles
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

    // Strict verification exit code (separate GPU verification vs PPM I/O failure)
    cbnz x28, .verify_fail
    addr x9, g_dstate
    ldr w0, [x9, dxg.D3dkmtGetDeviceState.state_data]
    cmp w0, dxg.D3DKMT_DEVICEEXECUTION_ACTIVE
    b.ne .verify_fail
    addr x9, g_ppm_fail
    ldr w0, [x9]
    cbnz w0, .ppm_io_fail

    adr x0, s_ok
    bl print_cstr
    mov x0, 0
    b linux.exit

.ppm_io_fail:
    adr x0, s_fail_ppm
    bl print_cstr
    mov x0, 30
    b linux.exit

.verify_fail:
    adr x0, s_fail
    bl print_cstr
    mov x0, 21
    b linux.exit

// ============================================================================
// Emitted Standard Library Regions
// ============================================================================
emit mem.text
emit str.text
emit fmt.text
emit linux.text
emit ppm.text
emit shir.text
emit pm4.text
emit ir3.text
emit cs.text
emit dxgrt.text

// ============================================================================
// Read-Only Strings
// ============================================================================
s_banner:     cstr "=== Kyogre Phase 2: Portable ShaderIr -> Adreno X1-85 65,536-Thread Compute ===\n"
s_flag_out:   cstr "--out"
s_dev_dxg:    cstr "/dev/dxg"
s_0x:         cstr "0x"
s_nl:         cstr "\n"
s_info_ir:    cstr "portable_ir ops="
s_info_ir3:   cstr " -> native_ir3="
s_info_ib:    cstr " bytes, pm4_ib1="
s_info_end:   cstr " bytes (grid=32x32, local=8x8, 65536 threads)\n"
s_verify_pre: cstr "verify 65536 pixels: mismatches="
s_verify_st:  cstr " exec_state="
s_verify_p0:  cstr " sample(45,123)="
s_ppm_ok:     cstr "ppm_written="
s_ok:         cstr "ADRENO_PHASE2_COMPUTE_PROVEN\n"
s_fail:       cstr "ERR compute verification failed\n"
s_fail_ppm:   cstr "ERR ppm file write failed\n"
s_err_args:   cstr "Usage: adreno_compute_ppm [--out <path.ppm>] err="
s_err_open:   cstr "ERR open /dev/dxg: "
s_err_enum:   cstr "ERR enum_adapters3: "
s_err_nogpu:  cstr "ERR no render GPU: "
s_err_dev:    cstr "ERR create_device: "
s_err_pq:     cstr "ERR create_paging_queue: "
s_err_ctx:    cstr "ERR create_context: "
s_err_sync:   cstr "ERR create_monitored_fence: "
s_err_alloc:  cstr "ERR create_alloc: "
s_err_lock:   cstr "ERR lock2: "
s_err_res:    cstr "ERR make_resident: "
s_err_map:    cstr "ERR map_gpu_va: "
s_err_pwait:  cstr "ERR wait_paging_fence: "
s_err_ir:     cstr "ERR shader_ir build: "
s_err_lower:  cstr "ERR ir3_lower_shader_ir: "
s_err_cs:     cstr "ERR cs_emit_dispatch: "
s_err_sub:    cstr "ERR submit_command: "
s_err_sig:    cstr "ERR signal_fence_gpu2: "
s_err_wait:   cstr "ERR wait_fence_cpu: "
s_err_inv:    cstr "ERR invalidate_cache: "
s_err_state:  cstr "ERR get_device_state: "

align 8
file_end:

// ============================================================================
// BSS (Zero-Initialized Buffers — 0 bytes on disk)
// ============================================================================
region bss, address=file_end
    g_out_path:  reserve u64, align=8
    g_ppm_fail:  reserve u32, align=4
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
    g_shir:      reserve shir.ShaderIr, align=8
    g_ir_ops:    reserve u8[64 * shir.ShaderIrOp.SIZE], align=8
    g_artifact:  reserve shir.ShaderArtifact, align=8
    g_consts:    reserve u32[16], align=16
    g_pm4:       reserve pm4.Pm4Stream, align=8
    g_desc:      reserve cs.CsDispatchDesc, align=8
    g_submit:    reserve u8[dxg.D3dkmtSubmitCommand.SIZE], align=8
    g_dstate:    reserve u8[dxg.D3dkmtGetDeviceState.SIZE], align=8
    g_ppm_hdr:   reserve u8[32], align=8
    g_rgb_buf:   reserve u8[RGB_BYTES], align=16
    mem_end:
end
