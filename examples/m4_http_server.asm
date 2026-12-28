// examples/m4_http_server.asm — Zero-C Apple M4 GPU-Rendered HTTP/1.1 PNG Microserver!
// Built with ONLY `./sapphire build --target darwin_a64 --gpu apple_msl` + `sapphire_sign` (NO C, NO libc, NO libpng!).
// Combines:
//   - std/os/net_darwin.asm    (raw XNU BSD TCP listen/accept/send/recv)
//   - std/os/kqueue_darwin.asm (XNU kqueue(2)/kevent(2) readiness loop)
//   - std/net/http.hydro         (freestanding HTTP/1.1 request parser & response builder)
//   - std/gpu/backend.asm      (unified Apple Silicon Metal compute backend)
//   - std/image/png.hydro + std/compress/deflate.hydro (freestanding RFC 2083 PNG encoder)
//
// Usage: m4_http_server [port=18080] [max_requests=0(forever)]
//   Prints `PORT=<bound_port>\n` immediately after bind+listen (supports port=0 ephemeral).
// Endpoints:
//   GET /health     -> 200 OK application/json {"gpu":"Apple M4","arch":"darwin_a64","status":"ok"}
//   GET /render.png -> 200 OK image/png (live Apple M4 GPU 64x64 procedural render, animated per request!)

org 0x100000000

import "std/abi/darwin.asm" as dar
import "std/macho64_exe.asm" as mo_exe
import "std/mem.hydro" as mem
import "std/os/darwin.asm" as dos
import "std/os/net_darwin.asm" as net
import "std/os/kqueue_darwin.asm" as kq
import "std/net/http.hydro" as http
import "std/compress/deflate.hydro" as deflate
import "std/image/types.asm" as it
import "std/image/png.hydro" as png
import "std/gpu/types.asm" as gt
import "std/gpu/mem.hydro" as gmem
import "std/gpu/backend.asm" as gbe

IMG_W    = 64
IMG_H    = 64
FB_BYTES = IMG_W * IMG_H * 4            // 16,384 bytes

// Animated 64x64 RGBA8 procedural GPU kernel (uniform seed = request number)
shader compute http_render_cs, local=(8, 8, 1)
    buffer fb @ 0
    uniform seed @ 0

    let x @ v0, y @ v1, s @ v2, idx @ v3, off @ v4
    let r @ v5, g @ v6, b @ v7, a @ v8, px @ v9

    x   = global_id.x
    y   = global_id.y
    s   = seed
    r   = x + s
    r   = r << 2
    r   = r & 255
    g   = y << 2
    b   = x ^ y
    b   = b + s
    b   = b << 2
    b   = b & 255
    a   = 255
    px  = g << 8
    px  = px | r
    b   = b << 16
    px  = px | b
    a   = a << 24
    px  = px | a

    idx = y << 6
    idx = idx + x
    off = idx << 2
    store32 fb[off], px
    end_shader
end

mach_hdr:
    emit mo_exe.hdr_metal(entry=_start, base=mach_hdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end, uuid1=0x70747468)

align 4
// parse_u32_cstr(x0=cstr) -> x0=val
parse_u32_cstr:
    mov x1, 0
.pu_lp:
    ldrb w2, [x0], 1
    cbz w2, .pu_done
    sub w2, w2, '0'
    cmp w2, 9
    b.hi .pu_done
    mov x3, 10
    madd x1, x1, x3, x2
    b .pu_lp
.pu_done:
    mov x0, x1
    ret

align 4
// print_port_line(x0=port_u64) -> prints "PORT=<N>\n" to stdout
print_port_line:
    frame save x19, x29, x30, locals(buf: u8[32]), align 16
        mov x19, x0
        mov x0, 1
        adr x1, s_port_pfx
        mov x2, 5
        bl dos.write_all
        add x1, sp, frame.buf + 30
        mov w2, '\n'
        strb w2, [x1]
        mov x2, x1
        add x2, x2, 1
        mov x0, x19
        mov x3, 10
    .pp_lp:
        udiv x4, x0, x3
        msub x5, x4, x3, x0
        add w5, w5, '0'
        sub x1, x1, 1
        strb w5, [x1]
        mov x0, x4
        cbnz x0, .pp_lp
        sub x2, x2, x1
        mov x0, 1
        bl dos.write_all
    end
    ret

align 4
_start:
    frame save x19..x27, x29, x30, locals(port: u64, max_req: u64, req_cnt: u64, lfd: u64, kqfd: u64, cfd: u64, dev: u8[288], slab: u8[48], arena: u8[48], b_ib: u8[40], b_fb: u8[40], sdesc: u8[56], pipe: u8[88], cb: u8[48], disp: u8[96], fence: u8[24], ed: it.EncodeDesc, png_len: u64, hreq: http.HttpRequest, kev: dar.Kevent), align 16
        // Parse optional argv[1]=port (default 18080), argv[2]=max_requests (default 0=forever)
        mov x19, x0                     // argc
        mov x20, x1                     // argv
        mov x9, 18080
        str x9, [sp, frame.port]
        str xzr, [sp, frame.max_req]
        str xzr, [sp, frame.req_cnt]
        cmp x19, 2
        b.lt .args_done
        ldr x0, [x20, 8]
        bl parse_u32_cstr
        str x0, [sp, frame.port]
        cmp x19, 3
        b.lt .args_done
        ldr x0, [x20, 16]
        bl parse_u32_cstr
        str x0, [sp, frame.max_req]
    .args_done:

        // 1. Initialize unified Apple M4 GPU backend & allocate 128 KiB GPU slab
        add x0, sp, frame.dev
        adrp x1, got_metal_procs
        bl gbe.dev_open_procs
        cbnz x0, .fail

        add x0, sp, frame.dev
        movz x1, 0x0002, lsl 16         // 128 KiB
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

        // 2. Allocate 512 KiB HTTP + PNG workspace via Darwin mmap:
        //    +0x00000 (4K):   rx_buf
        //    +0x01000 (64K):  png_buf
        //    +0x11000 (128K): tx_buf
        //    +0x31000 (316K): PngScratch
        mov x0, 0
        movz x1, 0x0008, lsl 16         // 512 KiB
        mov x2, dar.PROT_READ | dar.PROT_WRITE
        mov x3, dar.MAP_PRIV_ANON
        mov x4, -1
        mov x5, 0
        bl dos.mmap
        cmp x0, 0
        b.le .fail
        mov x19, x0                     // rx_buf
        add x20, x19, 0x1000            // png_buf (64 KiB)
        movz x9, 0x0001, lsl 16
        add x21, x20, x9                // tx_buf (128 KiB)
        movz x9, 0x0002, lsl 16
        add x22, x21, x9                // PNG scratch (316 KiB)

        // 3. Listen on 127.0.0.1:<port> & attach to kqueue
        movz w0, 0x007f
        movk w0, 0x0100, lsl 16         // 127.0.0.1
        ldr x1, [sp, frame.port]
        mov x2, 16
        bl net.tcp_listen
        cmp x0, 0
        b.lt .fail
        str x0, [sp, frame.lfd]

        bl net.local_port
        cmp x0, 0
        b.le .fail
        bl print_port_line

        bl kq.create
        cmp x0, 0
        b.lt .fail
        str x0, [sp, frame.kqfd]

        ldr x1, [sp, frame.lfd]
        mov x2, 1
        bl kq.add_read
        cbnz x0, .fail

        // 4. Main kqueue HTTP/1.1 accept + dispatch loop
    .srv_loop:
        ldr x0, [sp, frame.kqfd]
        add x1, sp, frame.kev
        mov x2, 1
        mov x3, -1                      // block until incoming connection
        bl kq.wait_ms
        cmp x0, 1
        b.lt .srv_loop

        ldr x0, [sp, frame.lfd]
        mov x1, 0
        bl net.tcp_accept
        cmp x0, 0
        b.lt .srv_loop
        str x0, [sp, frame.cfd]

        // Read HTTP request into rx_buf (x19)
        mov x1, x19
        mov x2, 4095
        bl net.recv_some
        cmp x0, 0
        b.le .close_client
        mov x23, x0                     // req bytes

        mov x0, x19
        mov x1, x23
        add x2, sp, frame.hreq
        bl http.parse_request
        cmp x0, http.HTTP_OK
        b.ne .resp_404

        // Route based on path_off / path_len: "/health" (7B) or "/render.png" (11B)
        ldr w24, [sp, frame.hreq + http.HttpRequest.path_off]
        ldr w25, [sp, frame.hreq + http.HttpRequest.path_len]
        add x24, x19, x24               // path ptr

        cmp w25, 7
        b.ne .chk_png
        // Check "/health"
        adr x9, s_path_health
        mov x10, 0
    .cmp_h:
        ldrb w11, [x24, x10]
        ldrb w12, [x9, x10]
        cmp w11, w12
        b.ne .resp_404
        add x10, x10, 1
        cmp x10, 7
        b.lt .cmp_h

        // Build 200 OK JSON health response
        mov x0, x21                     // tx_buf
        movz x1, 0x0002, lsl 16
        mov x2, 200
        adr x3, s_ct_json
        adr x4, s_body_health
        mov x5, s_body_health_end - s_body_health
        bl http.build_response
        b .send_resp

    .chk_png:
        cmp w25, 11
        b.ne .resp_404
        adr x9, s_path_png
        mov x10, 0
    .cmp_p:
        ldrb w11, [x24, x10]
        ldrb w12, [x9, x10]
        cmp w11, w12
        b.ne .resp_404
        add x10, x10, 1
        cmp x10, 11
        b.lt .cmp_p

        // LIVE Apple M4 GPU render (seed = req_cnt * 7) -> RFC 2083 PNG encode -> HTTP 200 image/png!
        add x0, sp, frame.cb
        add x1, sp, frame.b_ib
        bl gbe.cmd_begin
        cbnz x0, .resp_404

        add x9, sp, frame.pipe
        str x9, [sp, frame.disp + gt.GpuDispatch.pipeline_ptr]
        ldr x9, [sp, frame.b_fb + gt.GpuBuffer.gpu_va]
        str x9, [sp, frame.disp + gt.GpuDispatch.buf_va + 0]
        str xzr, [sp, frame.disp + gt.GpuDispatch.buf_va + 8]
        str xzr, [sp, frame.disp + gt.GpuDispatch.buf_va + 16]
        str xzr, [sp, frame.disp + gt.GpuDispatch.buf_va + 24]
        ldr x9, [sp, frame.req_cnt]
        mov x10, 7
        mul x9, x9, x10
        str w9, [sp, frame.disp + gt.GpuDispatch.uniforms + 0]
        mov w9, 8
        str w9, [sp, frame.disp + gt.GpuDispatch.grid_x]
        str w9, [sp, frame.disp + gt.GpuDispatch.grid_y]
        mov w9, 1
        str w9, [sp, frame.disp + gt.GpuDispatch.grid_z]
        str w9, [sp, frame.disp + gt.GpuDispatch.num_uniforms]
        str wzr, [sp, frame.disp + gt.GpuDispatch.flags]

        add x0, sp, frame.cb
        add x1, sp, frame.disp
        bl gbe.cmd_dispatch
        cbnz x0, .resp_404
        add x0, sp, frame.cb
        bl gbe.cmd_end
        cbnz x0, .resp_404
        add x0, sp, frame.dev
        add x1, sp, frame.cb
        add x2, sp, frame.fence
        bl gbe.submit
        cbnz x0, .resp_404

        // Encode M4 GPU 64x64 RGBA8 framebuffer -> PNG into png_buf (x20)
        add x0, sp, frame.ed
        mov x1, it.EncodeDesc.SIZE
        bl mem.zero
        str xzr, [sp, frame.png_len]
        ldr x9, [sp, frame.b_fb + gt.GpuBuffer.cpu_va]
        str x9, [sp, frame.ed + it.EncodeDesc.src]
        str x20, [sp, frame.ed + it.EncodeDesc.dst]
        movz x9, 0x0001, lsl 16
        str x9, [sp, frame.ed + it.EncodeDesc.dst_capacity]
        str x22, [sp, frame.ed + it.EncodeDesc.scratch_ptr]
        movz x9, 0x0004, lsl 16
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
        cbnz w0, .resp_404
        ldr x26, [sp, frame.png_len]    // PNG length

        mov x0, x21                     // tx_buf
        movz x1, 0x0002, lsl 16
        mov x2, 200
        adr x3, s_ct_png
        mov x4, x20                     // png_buf
        mov x5, x26                     // PNG length
        bl http.build_response
        b .send_resp

    .resp_404:
        mov x0, x21
        movz x1, 0x0002, lsl 16
        mov x2, 404
        adr x3, s_ct_txt
        adr x4, s_body_404
        mov x5, s_body_404_end - s_body_404
        bl http.build_response

    .send_resp:
        cmp x0, 0
        b.le .close_client
        mov x2, x0
        ldr x0, [sp, frame.cfd]
        mov x1, x21
        bl net.send_all

    .close_client:
        ldr x0, [sp, frame.cfd]
        bl dos.close

        // Increment req_cnt & stop cleanly if max_req > 0 and reached
        ldr x9, [sp, frame.req_cnt]
        add x9, x9, 1
        str x9, [sp, frame.req_cnt]
        ldr x10, [sp, frame.max_req]
        cbz x10, .srv_loop
        cmp x9, x10
        b.lt .srv_loop

        ldr x0, [sp, frame.kqfd]
        bl dos.close
        ldr x0, [sp, frame.lfd]
        bl dos.close
        mov x0, 0
        bl dos.exit

    .fail:
        mov x0, 1
        bl dos.exit
    end
    ret

s_port_pfx:    byte "PORT="
s_path_health: byte "/health"
s_path_png:    byte "/render.png"
s_ct_json:     byte "application/json", 0
s_ct_png:      byte "image/png", 0
s_ct_txt:      byte "text/plain", 0
s_body_health: byte "{\"gpu\":\"Apple M4\",\"arch\":\"darwin_a64\",\"status\":\"ok\"}"
s_body_health_end:
s_body_404:    byte "Not Found\n"
s_body_404_end:

emit dos.text
emit net.text
emit kq.text
emit http.text
emit deflate.rodata
emit deflate.text
emit mem.text
emit png.text
emit gmem.text
emit gbe.text

align 8
sh_msl:
    emit http_render_cs as gpu.target
sh_msl_end:

text_end:
align 0x4000

data_seg:
got_metal_procs:
    emit mo_exe.got_metal

linkedit_seg:
    emit mo_exe.fixups_metal(base=mach_hdr, data_seg=data_seg, linkedit_seg=linkedit_seg)
linkedit_end:
