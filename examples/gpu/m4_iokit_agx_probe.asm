// examples/gpu/m4_iokit_agx_probe.asm — ZERO-C, ZERO-METAL Direct IOKit -> AGXAcceleratorG16G Kernel Probe!
// Built with ONLY `./sapphire build --target darwin_a64` + `codesign -s -` (NO clang, NO ld, NO Metal, NO libc!).
// Directly binds IOKit.framework via LC_DYLD_CHAINED_FIXUPS, opens AGXAcceleratorG16G (type=0x100005),
// executes safe read-only G16G config getters (sel=2 536B + sel=256 152B verified via tools/m4_iokit_trace.c),
// validates non-zero kernel responses, closes cleanly, and exits 0.

org 0x100000000

import "std/abi/macho64.asm" as mo
import "std/abi/darwin.asm" as dar
import "std/gpu/apple/agx.hydro" as agx

// ============================================================================
// Mach-O 64-bit ARM64 Header (11 Load Commands, PIE, IOKit Chained Fixups)
// ============================================================================
mach_hdr:
    dword mo.MH_MAGIC_64, mo.CPU_TYPE_ARM64, mo.CPU_SUBTYPE_ARM64_ALL, mo.MH_EXECUTE
    dword 11, cmds_end - cmds_start
    dword mo.MH_NOUNDEFS | mo.MH_DYLDLINK | mo.MH_TWOLEVEL | mo.MH_PIE, 0

cmds_start:
    // Seg 0: __PAGEZERO
    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
    byte "__PAGEZERO", 0, 0, 0, 0, 0, 0
    qword 0, mo.PAGEZERO_SIZE, 0, 0
    dword mo.VM_PROT_NONE, mo.VM_PROT_NONE, 0, 0

    // Seg 1: __TEXT + __text
    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE
    byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR, data_seg - mach_hdr, 0, data_seg - mach_hdr
    dword mo.VM_PROT_RX, mo.VM_PROT_RX, 1, 0
    byte "__text", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR + (_start - mach_hdr), text_end - _start
    dword _start - mach_hdr, 2, 0, 0, mo.S_ATTR_TEXT, 0, 0, 0

    // Seg 2: __DATA (16 KiB GOT page)
    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
    byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR + (data_seg - mach_hdr), mo.ARM64_PAGE_SIZE, data_seg - mach_hdr, mo.ARM64_PAGE_SIZE
    dword mo.VM_PROT_RW, mo.VM_PROT_RW, 0, 0

    // Seg 3: __LINKEDIT
    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
    byte "__LINKEDIT", 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR + (linkedit_seg - mach_hdr), mo.ARM64_PAGE_SIZE, linkedit_seg - mach_hdr, linkedit_end - linkedit_seg
    dword mo.VM_PROT_READ, mo.VM_PROT_READ, 0, 0

    // LC_DYLD_CHAINED_FIXUPS
    dword mo.LC_DYLD_CHAINED_FIXUPS, 16
    dword linkedit_seg - mach_hdr, linkedit_end - linkedit_seg

    // LC_LOAD_DYLINKER
    dword mo.LC_LOAD_DYLINKER, 32, 12
    byte "/usr/lib/dyld", 0, 0, 0, 0, 0, 0, 0

    // Ordinal 1: libSystem.B.dylib (56B = 24 + 26 + 6)
    dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x054f2803, 0x00010000
    byte "/usr/lib/libSystem.B.dylib", 0, 0, 0, 0, 0, 0

    // Ordinal 2: IOKit.framework (88B = 24 + 59 + 5)
    dword mo.LC_LOAD_DYLIB, 88, 24, 2, 0x01130000, 0x00010000
    byte "/System/Library/Frameworks/IOKit.framework/Versions/A/IOKit", 0, 0, 0, 0, 0

    // LC_BUILD_VERSION
    dword mo.LC_BUILD_VERSION, mo.BUILD_VER_CMD_SIZE
    dword mo.PLATFORM_MACOS, 0x000e0000, 0x000e0000, 0

    // LC_UUID
    dword mo.LC_UUID, mo.UUID_CMD_SIZE
    dword 0x676f796b, 0x6b6f6965, 0x78676174, 0x36316734

    // LC_MAIN
    dword mo.LC_MAIN, mo.ENTRY_POINT_CMD_SIZE
    qword _start - mach_hdr, 0

cmds_end:
    fill 64, 0

// ============================================================================
// Entry Point — Direct Pure-Assembly IOKit -> AGXAcceleratorG16G Kernel Query
// ============================================================================
align 4
_start:
    frame save x19..x23, x29, x30, locals(conn: u32, _p0: u32, out_sz: u64, cfg_buf: u8[544], ext_buf: u8[160], res_in: u8[112], res_out: u8[96], q_in: u8[1040], q_out: u8[16], sh_in: u64[2], sh_out: u64[2], call_args: u64[4]), align 16
        adrp x19, got_iokit             // x19 = GOT base

        // 1. dict = IOServiceMatching("AGXAcceleratorG16G")
        adr x0, s_agx_cls
        ldr x9, [x19, 8]                // IOServiceMatching
        blr x9
        cbz x0, .fail

        // 2. svc = IOServiceGetMatchingService(kIOMainPortDefault=0, dict)
        mov x1, x0
        mov x0, 0
        ldr x9, [x19, 16]               // IOServiceGetMatchingService
        blr x9
        cbz w0, .fail
        mov w20, w0                     // w20 = io_service_t svc

        // 3. IOServiceOpen(svc, *mach_task_self_, AGX_UC_DEVICE_METAL=0x100005, &conn)
        ldr x9, [x19, 0]                // &_mach_task_self_
        ldr w1, [x9]                    // mach_task_self()
        mov w0, w20
        movz w2, 0x0005
        movk w2, 0x0010, lsl 16         // agx.AGX_UC_DEVICE_METAL (0x100005)
        add x3, sp, frame.conn
        ldr x9, [x19, 24]               // IOServiceOpen
        blr x9
        cbnz w0, .fail_rel_svc
        ldr w21, [sp, frame.conn]       // w21 = io_connect_t conn
        cbz w21, .fail_rel_svc

        // 4. Safe read-only getter #1: AGX_SEL_GET_CONFIG (sel=2, out=536B)
        mov x9, 536
        str x9, [sp, frame.out_sz]
        mov w0, w21
        mov w1, agx.AGX_SEL_GET_CONFIG
        mov x2, 0
        mov x3, 0
        add x4, sp, frame.cfg_buf
        add x5, sp, frame.out_sz
        ldr x9, [x19, 48]               // IOConnectCallStructMethod
        blr x9
        cbnz w0, .fail_close
        ldr x9, [sp, frame.out_sz]
        cmp x9, 536
        b.ne .fail_close

        // Verify kernel returned non-zero G16G config data
        add x9, sp, frame.cfg_buf
        mov x10, 0
        mov x11, 0
    .sum_cfg:
        ldr x12, [x9, x10]
        orr x11, x11, x12
        add x10, x10, 8
        cmp x10, 536
        b.lt .sum_cfg
        cbz x11, .fail_close

        // 5. Safe read-only getter #2: AGX_SEL_G16_EXT256 (sel=256, out=152B)
        mov x9, 152
        str x9, [sp, frame.out_sz]
        mov w0, w21
        mov w1, agx.AGX_SEL_G16_EXT256
        mov x2, 0
        mov x3, 0
        add x4, sp, frame.ext_buf
        add x5, sp, frame.out_sz
        ldr x9, [x19, 48]               // IOConnectCallStructMethod
        blr x9
        cbnz w0, .fail_close
        ldr x9, [sp, frame.out_sz]
        cmp x9, 152
        b.ne .fail_close

        // 6. Direct Zero-Metal GPU BO Allocation: AGX_SEL_NEW_RESOURCE (sel=9, in=104B, out=88B -> 64 KiB shared BO!)
        add x9, sp, frame.res_in
        mov x10, 0
    .z_res:
        str xzr, [x9, x10]
        add x10, x10, 8
        cmp x10, 112
        b.lt .z_res
        movz w10, 0x0001
        movk w10, 0x0001, lsl 16
        str w10, [x9, 0x08]
        mov w10, 1
        str w10, [x9, 0x0c]
        movz w10, 0x0101
        movk w10, 0x0100, lsl 16
        str w10, [x9, 0x10]
        mov w10, 0x0430
        str w10, [x9, 0x14]
        movz w10, 0x0001, lsl 16        // 64 KiB (0x10000)
        str w10, [x9, 0x48]
        movz w10, 0x0800, lsl 16
        str w10, [x9, 0x58]
        mov w10, 0x18
        str w10, [x9, 0x5c]

        mov x10, 88
        str x10, [sp, frame.out_sz]
        mov w0, w21
        mov w1, agx.AGX_SEL_NEW_RESOURCE
        add x2, sp, frame.res_in
        mov x3, 104
        add x4, sp, frame.res_out
        add x5, sp, frame.out_sz
        ldr x9, [x19, 48]               // IOConnectCallStructMethod (inS=0, outS=0!)
        blr x9
        cbnz w0, .fail_close
        ldr x9, [sp, frame.out_sz]
        cmp x9, 88
        b.ne .fail_close

        // Verify returned 64-bit M4 UAT GPU VA (+0x00), CPU-mapped VA (+0x08), and 64 KiB size (+0x28)!
        ldr x10, [sp, frame.res_out + 0x00]   // GPU VA
        cbz x10, .fail_close
        ldr x11, [sp, frame.res_out + 0x08]   // CPU-mapped VA
        cbz x11, .fail_close
        ldr x12, [sp, frame.res_out + 0x28]   // allocated bytes
        movz x13, 0x0001, lsl 16
        cmp x12, x13
        b.ne .fail_close

        // Write & readback sentinel directly through the kernel-mapped shared M4 GPU buffer!
        movz w14, 0xbeef
        movk w14, 0xdead, lsl 16
        str w14, [x11]
        ldr w15, [x11]
        cmp w15, w14
        b.ne .fail_close

        // 7. Direct Zero-Metal Hardware Command Queue Creation: AGX_SEL_NEW_CMD_QUEUE (sel=7, in=1040B, out=16B)
        add x9, sp, frame.q_in
        mov x10, 0
    .z_q:
        str xzr, [x9, x10]
        add x10, x10, 8
        cmp x10, 1040
        b.lt .z_q
        // Label "sapphire\0" at +0x000 and +0x3b0, type=2 at +0x400, flags=1 at +0x408
        movz x10, 0x796b
        movk x10, 0x676f, lsl 16
        movk x10, 0x6572, lsl 32
        str x10, [x9, 0]
        str x10, [x9, 0x3b0]
        mov w10, 2
        str w10, [x9, 0x400]
        mov w10, 1
        str w10, [x9, 0x408]

        mov x10, 16
        str x10, [sp, frame.out_sz]
        mov w0, w21
        mov w1, agx.AGX_SEL_NEW_CMD_QUEUE
        add x2, sp, frame.q_in
        mov x3, 1040
        add x4, sp, frame.q_out
        add x5, sp, frame.out_sz
        ldr x9, [x19, 48]               // IOConnectCallStructMethod
        blr x9
        cbnz w0, .fail_close
        ldr x10, [sp, frame.q_out + 0]  // queue_id
        cbz x10, .fail_close

        // 8. Direct Zero-Metal Shared Memory Creation: AGX_SEL_CREATE_SHMEM (sel=16, inS=[0x100, 0x28], out=16B)
        mov x10, 0x100
        str x10, [sp, frame.sh_in + 0]
        mov x10, 0x28
        str x10, [sp, frame.sh_in + 8]
        mov x10, 16
        str x10, [sp, frame.out_sz]

        // IOConnectCallMethod(conn, sel=16, in=sh_in, inCnt=2, inStruct=0, inStructCnt=0, out=0, outCnt=0, outStruct=sh_out, outStructCnt=&out_sz)
        sub sp, sp, 16
        add x10, sp, 16 + frame.sh_out
        add x11, sp, 16 + frame.out_sz
        stp x10, x11, [sp, 0]
        mov w0, w21
        mov w1, agx.AGX_SEL_CREATE_SHMEM
        add x2, sp, 16 + frame.sh_in
        mov w3, 2
        mov x4, 0
        mov x5, 0
        mov x6, 0
        mov x7, 0
        ldr x9, [x19, 56]               // IOConnectCallMethod
        blr x9
        add sp, sp, 16
        cbnz w0, .fail_close
        ldr x10, [sp, frame.sh_out + 0] // shmem CPU VA
        cbz x10, .fail_close
        ldr x22, [sp, frame.sh_out + 8] // x22 = shmem ID
        cbz x22, .fail_close

        // 9. Bind HW Command Queue -> Shmem via AGX_SEL_QUEUE_CFG (sel=28, inS=[queue_id, shmem_id], out=0B)
        ldr x10, [sp, frame.q_out + 0]  // queue_id
        str x10, [sp, frame.sh_in + 0]
        str x22, [sp, frame.sh_in + 8]
        sub sp, sp, 16
        stp xzr, xzr, [sp, 0]
        mov w0, w21
        mov w1, agx.AGX_SEL_QUEUE_CFG
        add x2, sp, 16 + frame.sh_in
        mov w3, 2
        mov x4, 0
        mov x5, 0
        mov x6, 0
        mov x7, 0
        ldr x9, [x19, 56]               // IOConnectCallMethod
        blr x9
        add sp, sp, 16
        cbnz w0, .fail_close

        // 10. Allocate 16 KiB Command-Buffer Ring Shmem via AGX_SEL_QUEUE_EVENT (sel=14, inS=[0x4000, 0], out=16B)
        mov x10, 0x4000
        str x10, [sp, frame.sh_in + 0]
        str xzr, [sp, frame.sh_in + 8]
        mov x10, 16
        str x10, [sp, frame.out_sz]
        sub sp, sp, 16
        add x10, sp, 16 + frame.sh_out
        add x11, sp, 16 + frame.out_sz
        stp x10, x11, [sp, 0]
        mov w0, w21
        mov w1, agx.AGX_SEL_QUEUE_EVENT
        add x2, sp, 16 + frame.sh_in
        mov w3, 2
        mov x4, 0
        mov x5, 0
        mov x6, 0
        mov x7, 0
        ldr x9, [x19, 56]               // IOConnectCallMethod
        blr x9
        add sp, sp, 16
        cbnz w0, .fail_close
        ldr x10, [sp, frame.sh_out + 0] // cmdbuf ring VA
        cbz x10, .fail_close

        // 11. Clean teardown: IOServiceClose(conn) + IOObjectRelease(svc) (releases BO, queue & shmem cleanly!)
        mov w0, w21
        ldr x9, [x19, 32]               // IOServiceClose
        blr x9
        mov w0, w20
        ldr x9, [x19, 40]               // IOObjectRelease
        blr x9

        mov x0, 1
        adr x1, s_pass
        mov x2, s_pass_end - s_pass
        mov x16, dar.SYS_WRITE
        svc 0x80
        mov x0, 0
        mov x16, dar.SYS_EXIT
        svc 0x80

    .fail_close:
        mov w0, w21
        ldr x9, [x19, 32]
        blr x9
    .fail_rel_svc:
        mov w0, w20
        ldr x9, [x19, 40]
        blr x9
    .fail:
        mov x0, 2
        adr x1, s_fail
        mov x2, s_fail_end - s_fail
        mov x16, dar.SYS_WRITE
        svc 0x80
        mov x0, 1
        mov x16, dar.SYS_EXIT
        svc 0x80
    end
    ret

s_agx_cls: byte "AGXAcceleratorG16G", 0
s_pass:    byte "PASS: Zero-C zero-Metal Sapphire queried AGXAcceleratorG16G, allocated 64 KiB BO + bound HW CmdQueue + 16 KiB CmdRing via IOKit!\n"
s_pass_end:
s_fail:    byte "FAIL: Direct IOKit AGXAcceleratorG16G query failed!\n"
s_fail_end:

text_end:
align 0x4000

// ============================================================================
// Segment 2: __DATA — IOKit GOT (8 slots)
// ============================================================================
data_seg:
got_iokit:
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 0   // +0  _mach_task_self_
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 1   // +8  _IOServiceMatching
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 2   // +16 _IOServiceGetMatchingService
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 3   // +24 _IOServiceOpen
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 4   // +32 _IOServiceClose
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 5   // +40 _IOObjectRelease
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 6   // +48 _IOConnectCallStructMethod
    qword mo.DYLD_CHAINED_BIND64 | (0 << mo.DYLD_CHAINED_NEXT_SHIFT) | 7   // +56 _IOConnectCallMethod
align 0x4000

// ============================================================================
// Segment 3: __LINKEDIT — LC_DYLD_CHAINED_FIXUPS
// ============================================================================
linkedit_seg:
    dword 0, cf_starts - linkedit_seg, cf_imports - linkedit_seg, cf_syms - linkedit_seg
    dword 8, mo.DYLD_CHAINED_IMPORT, 0, 0
cf_starts:
    dword 4, 0, 0, cf_seg_data - cf_starts, 0, 0
cf_seg_data:
    dword 24
    word  mo.ARM64_PAGE_SIZE, mo.DYLD_CHAINED_PTR_64
    qword data_seg - mach_hdr
    dword 0
    word  1, 0
cf_imports:
    dword 1 | ((sym_task - cf_syms) << 9)
    dword 2 | ((sym_match - cf_syms) << 9)
    dword 2 | ((sym_getsvc - cf_syms) << 9)
    dword 2 | ((sym_open - cf_syms) << 9)
    dword 2 | ((sym_close - cf_syms) << 9)
    dword 2 | ((sym_rel - cf_syms) << 9)
    dword 2 | ((sym_struct - cf_syms) << 9)
    dword 2 | ((sym_method - cf_syms) << 9)
cf_syms:
    byte 0
sym_task:   byte "_mach_task_self_", 0
sym_match:  byte "_IOServiceMatching", 0
sym_getsvc: byte "_IOServiceGetMatchingService", 0
sym_open:   byte "_IOServiceOpen", 0
sym_close:  byte "_IOServiceClose", 0
sym_rel:    byte "_IOObjectRelease", 0
sym_struct: byte "_IOConnectCallStructMethod", 0
sym_method: byte "_IOConnectCallMethod", 0
align 16
linkedit_end:
