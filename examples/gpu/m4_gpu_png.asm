// examples/gpu/m4_gpu_png.asm — Zero-C Apple M4 GPU Procedural Render -> RFC 2083 PNG Encode & Decode Round-Trip!
// Built with ONLY `./sapphire build --target darwin_a64 --gpu apple_msl` + `sapphire_sign` (NO C, NO libpng, NO zlib!).
//   1. Renders a 64x64 RGBA8 procedural pattern on the Apple M4 10-core GPU via unified `std/gpu/backend.asm`
//   2. Encodes the M4 GPU framebuffer into a real RFC 2083 Deflate-compressed PNG via `std/image/png.hydro`
//   3. Optionally writes the PNG file to argv[1] for external inspection/validation (e.g. macOS `sips` / Python)
//   4. Decodes the PNG right back via `std/image/png.hydro` + `std/compress/deflate.hydro` and verifies all 4,096 pixels bit-exact!

org 0x100000000

import "std/abi/darwin.asm" as dar
import "std/macho64_exe.asm" as mo_exe
import "std/mem.hydro" as mem
import "std/os/darwin.asm" as dos
import "std/compress/deflate.hydro" as deflate
import "std/image/types.asm" as it
import "std/image/png.hydro" as png
import "std/gpu/types.asm" as gt
import "std/gpu/mem.hydro" as gmem
import "std/gpu/backend.asm" as gbe

IMG_W = 64
IMG_H = 64
FB_BYTES = IMG_W * IMG_H * 4            // 16,384 bytes

// Portable Shader IR 64x64 RGBA8 procedural pattern kernel
shader compute plasma_png_cs, local=(8, 8, 1)
    buffer fb @ 0

    let x @ v0, y @ v1, idx @ v2, off @ v3
    let r @ v4, g @ v5, b @ v6, a @ v7, px @ v8

    x   = global_id.x
    y   = global_id.y
    r   = x << 2                        // 0..252 horizontal gradient
    g   = y << 2                        // 0..252 vertical gradient
    b   = x ^ y
    b   = b << 2                        // XOR checkerboard
    a   = 255
    px  = g << 8
    px  = px | r
    b   = b << 16
    px  = px | b
    a   = a << 24
    px  = px | a

    idx = y << 6                        // y * 64
    idx = idx + x
    off = idx << 2
    store32 fb[off], px
    end_shader
end

mach_hdr:
    emit mo_exe.hdr_metal(entry=_start, base=mach_hdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end, uuid1=0x676e7034)

align 4
_start:
    frame save x19..x26, x29, x30, locals(out_path: u64, dev: u8[288], slab: u8[48], arena: u8[48], b_ib: u8[40], b_fb: u8[40], sdesc: u8[56], pipe: u8[88], cb: u8[48], disp: u8[96], fence: u8[24], ed: it.EncodeDesc, dd: it.DecodeDesc, pinfo: it.ImageInfo, png_len: u64), align 16
        str xzr, [sp, frame.out_path]
        cmp x0, 2
        b.lt .no_arg
        ldr x9, [x1, 8]
        str x9, [sp, frame.out_path]
    .no_arg:

        // 1. Render 64x64 RGBA8 image on Apple M4 GPU via unified std/gpu/backend.asm
        add x0, sp, frame.dev
        adrp x1, got_metal_procs
        bl gbe.dev_open_procs
        cbnz x0, .fail

        add x0, sp, frame.dev
        movz x1, 0x0002, lsl 16         // 128 KiB slab
        mov w2, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_STORAGE_BUF
        add x3, sp, frame.slab
        bl gbe.slab_alloc
        cbnz x0, .fail

        add x0, sp, frame.arena
        add x1, sp, frame.slab
        bl gmem.arena_init
        cbnz x0, .fail

        add x0, sp, frame.arena
        mov x1, 4096
        mov x2, 64
        mov w3, gt.GPU_MEM_CMD_BUFFER
        add x4, sp, frame.b_ib
        bl gmem.arena_alloc
        cbnz x0, .fail

        add x0, sp, frame.arena
        mov x1, FB_BYTES
        mov x2, 64
        mov w3, gt.GPU_MEM_STORAGE_BUF
        add x4, sp, frame.b_fb
        bl gmem.arena_alloc
        cbnz x0, .fail

        adr x9, sh_msl
        str x9, [sp, frame.sdesc + gt.GpuShaderDesc.code_ptr]
        mov x9, sh_msl_end - sh_msl
        str x9, [sp, frame.sdesc + gt.GpuShaderDesc.code_bytes]
        mov w9, 8
        str w9, [sp, frame.sdesc + gt.GpuShaderDesc.local_x]
        str w9, [sp, frame.sdesc + gt.GpuShaderDesc.local_y]
        mov w9, 1
        str w9, [sp, frame.sdesc + gt.GpuShaderDesc.local_z]
        str w9, [sp, frame.sdesc + gt.GpuShaderDesc.num_bufs]
        add x0, sp, frame.pipe
        add x1, sp, frame.sdesc
        add x2, sp, frame.arena
        bl gbe.pipeline_create
        cbnz x0, .fail

        add x0, sp, frame.cb
        add x1, sp, frame.b_ib
        bl gbe.cmd_begin
        cbnz x0, .fail

        add x9, sp, frame.pipe
        str x9, [sp, frame.disp + gt.GpuDispatch.pipeline_ptr]
        ldr x9, [sp, frame.b_fb + gt.GpuBuffer.gpu_va]
        str x9, [sp, frame.disp + gt.GpuDispatch.buf_va + 0]
        str xzr, [sp, frame.disp + gt.GpuDispatch.buf_va + 8]
        str xzr, [sp, frame.disp + gt.GpuDispatch.buf_va + 16]
        str xzr, [sp, frame.disp + gt.GpuDispatch.buf_va + 24]
        mov w9, 8                       // 8x8 workgroups * 8x8 threads = 64x64
        str w9, [sp, frame.disp + gt.GpuDispatch.grid_x]
        str w9, [sp, frame.disp + gt.GpuDispatch.grid_y]
        mov w9, 1
        str w9, [sp, frame.disp + gt.GpuDispatch.grid_z]
        str wzr, [sp, frame.disp + gt.GpuDispatch.num_uniforms]
        str wzr, [sp, frame.disp + gt.GpuDispatch.flags]

        add x0, sp, frame.cb
        add x1, sp, frame.disp
        bl gbe.cmd_dispatch
        cbnz x0, .fail
        add x0, sp, frame.cb
        bl gbe.cmd_end
        cbnz x0, .fail
        add x0, sp, frame.dev
        add x1, sp, frame.cb
        add x2, sp, frame.fence
        bl gbe.submit
        cbnz x0, .fail

        // 2. Allocate 512 KiB workspace via Darwin mmap:
        //    [+0..+64K) = png_out, [+64K..+80K) = dec_rgba, [+80K..+512K) = PngScratch (432 KiB)
        mov x0, 0
        movz x1, 0x0008, lsl 16         // 512 KiB
        mov x2, dar.PROT_READ | dar.PROT_WRITE
        mov x3, dar.MAP_PRIV_ANON
        mov x4, -1
        mov x5, 0
        bl dos.mmap
        cmp x0, 0
        b.le .fail
        mov x19, x0                     // png_out (64 KiB)
        movz x9, 0x0001, lsl 16
        add x20, x19, x9                // dec_rgba (16 KiB)
        add x21, x20, FB_BYTES          // scratch (432 KiB)

        // 3. Encode M4 GPU 64x64 RGBA8 framebuffer -> RFC 2083 PNG!
        ldr x22, [sp, frame.b_fb + gt.GpuBuffer.cpu_va]
        add x0, sp, frame.ed
        mov x1, it.EncodeDesc.SIZE
        bl mem.zero
        str xzr, [sp, frame.png_len]
        str x22, [sp, frame.ed + it.EncodeDesc.src]
        str x19, [sp, frame.ed + it.EncodeDesc.dst]
        movz x9, 0x0001, lsl 16         // 64 KiB dst cap
        str x9, [sp, frame.ed + it.EncodeDesc.dst_capacity]
        str x21, [sp, frame.ed + it.EncodeDesc.scratch_ptr]
        movz x9, 0x0006, lsl 16         // 384 KiB scratch cap
        str x9, [sp, frame.ed + it.EncodeDesc.scratch_len]
        add x9, sp, frame.png_len
        str x9, [sp, frame.ed + it.EncodeDesc.out_bytes]
        mov w9, IMG_W
        str w9, [sp, frame.ed + it.EncodeDesc.width]
        mov w9, IMG_H
        str w9, [sp, frame.ed + it.EncodeDesc.height]
        mov w9, it.FMT_RGBA8
        str w9, [sp, frame.ed + it.EncodeDesc.src_format]
        add x0, sp, frame.ed
        bl png.encode
        cbnz w0, .fail
        ldr x23, [sp, frame.png_len]    // x23 = encoded PNG length
        cmp x23, 64
        b.lo .fail
        movz x9, 0x0001, lsl 16         // < 64 KiB
        cmp x23, x9
        b.hs .fail

        // Verify 8-byte PNG signature: 89 50 4e 47 0d 0a 1a 0a (LE u64 = 0x0a1a0a0d474e5089)
        ldr x9, [x19, 0]
        movz x10, 0x5089
        movk x10, 0x474e, lsl 16
        movk x10, 0x0a0d, lsl 32
        movk x10, 0x0a1a, lsl 48
        cmp x9, x10
        b.ne .fail

        // 4. Optional file output if argv[1] was provided
        ldr x1, [sp, frame.out_path]
        cbz x1, .skip_write
        mov x0, dar.AT_FDCWD
        mov x2, dar.O_WRCREAT
        mov x3, 0x1a4                   // 0644
        bl dos.openat
        cmp x0, 0
        b.lt .fail
        mov x24, x0
        mov x1, x19
        mov x2, x23
        bl dos.write_all
        cmp x0, 0
        b.lt .fail
        mov x0, x24
        bl dos.close
    .skip_write:

        // 5. Decode encoded PNG right back with std/image/png.hydro & verify all 4,096 pixels bit-exact!
        add x0, sp, frame.dd
        mov x1, it.DecodeDesc.SIZE
        bl mem.zero
        str x19, [sp, frame.dd + it.DecodeDesc.src]
        str x23, [sp, frame.dd + it.DecodeDesc.src_len]
        str x20, [sp, frame.dd + it.DecodeDesc.dst]
        mov x9, FB_BYTES
        str x9, [sp, frame.dd + it.DecodeDesc.dst_capacity]
        str x21, [sp, frame.dd + it.DecodeDesc.scratch_ptr]
        movz x9, 0x0006, lsl 16
        str x9, [sp, frame.dd + it.DecodeDesc.scratch_len]
        add x9, sp, frame.pinfo
        str x9, [sp, frame.dd + it.DecodeDesc.info_out]
        mov w9, it.FMT_RGBA8
        str w9, [sp, frame.dd + it.DecodeDesc.desired_format]
        add x0, sp, frame.dd
        bl png.decode
        cbnz w0, .fail
        ldr w9, [sp, frame.pinfo + it.ImageInfo.width]
        cmp w9, IMG_W
        b.ne .fail
        ldr w9, [sp, frame.pinfo + it.ImageInfo.height]
        cmp w9, IMG_H
        b.ne .fail

        mov x9, 0
    .px_cmp:
        ldr x10, [x22, x9]
        ldr x11, [x20, x9]
        cmp x10, x11
        b.ne .fail
        add x9, x9, 8
        cmp x9, FB_BYTES
        b.lt .px_cmp

        mov x0, 1
        adr x1, s_pass
        mov x2, s_pass_end - s_pass
        bl dos.write_all
        mov x0, 0
        bl dos.exit

    .fail:
        mov x0, 2
        adr x1, s_fail
        mov x2, s_fail_end - s_fail
        bl dos.write_all
        mov x0, 1
        bl dos.exit
    end
    ret

s_pass: byte "PASS: Zero-C M4 GPU 64x64 render -> RFC 2083 PNG encode/decode (4,096/4,096 pixels bit-exact)!\n"
s_pass_end:
s_fail: byte "FAIL: M4 GPU PNG round-trip failed!\n"
s_fail_end:

emit mem.text
emit dos.text
emit deflate.rodata
emit deflate.text
emit png.text
emit gmem.text
emit gbe.text

align 8
sh_msl:
    emit plasma_png_cs as gpu.target
sh_msl_end:

text_end:
align 0x4000

data_seg:
got_metal_procs:
    emit mo_exe.got_metal

linkedit_seg:
    emit mo_exe.fixups_metal(base=mach_hdr, data_seg=data_seg, linkedit_seg=linkedit_seg)
linkedit_end:
