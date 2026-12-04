// std/gfx/image_abisysv_x64.asm — Layer 1: Freestanding Image Codec & Procedural Texture Library (x86-64 SysV AMD64)
// Automatically selected by `import "std/gfx/image.asm"` under `--target sysv_x64`.
// Dependencies: none (zero OS, zero heap allocation, 0 bytes emitted on import).
// All routines machine-verified by `kyogre check --target sysv_x64 --contracts`.
//
// Supported formats (all decode/generate into caller-owned tightly-packed RGBA8 buffers):
//   - QOI (Quite OK Image, https://qoiformat.org): exact lossless RGB/RGBA encoder & decoder
//   - TGA (Truevision Targa): 24-bit BGR & 32-bit BGRA, uncompressed (type 2) & RLE (type 10),
//     handling both bottom-up (default) and top-down (descriptor bit 5) origins
//   - Procedural RGBA8 texture generators: checkerboard (`img_gen_checker`) & PBR tile (`img_gen_pbr_tile`)

bits 64

// ============================================================================
// Layer 0: Portable Image Constants & Structs (dual-arch aarch64/x86)
// ============================================================================

IMG_QOI_MAGIC_BE  = 0x716f6966      // "qoif" big-endian
IMG_MAX_DIM       = 16384           // max width or height (prevents u32 overflow)

// 16-byte image metadata header returned by decoders
struct ImageInfo
    width:    u32                   // +0  pixels (1..IMG_MAX_DIM)
    height:   u32                   // +4  pixels (1..IMG_MAX_DIM)
    channels: u32                   // +8  source channels (3=RGB, 4=RGBA); output is ALWAYS RGBA8!
    colorsp:  u32                   // +12 colorspace (0=sRGB+linear alpha, 1=all linear)
end
assert ImageInfo.SIZE == 16

// ============================================================================
// Machine-Checkable Contracts
// ============================================================================

// hydro: function img_decode_qoi(src: *const u8, src_len: usize, dst_rgba: *u8, dst_cap: usize, info_out: *ImageInfo): bool
contract img_decode_qoi
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rdi, rsi, rdx, rcx, r8..r11, flags
    stack_max 352
    stack_net 0
end

// hydro: function img_encode_qoi(rgba: *const u8, width: usize, height: usize, dst: *u8, dst_cap: usize): usize
contract img_encode_qoi
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rdi, rsi, rdx, rcx, r8..r11, flags
    stack_max 352
    stack_net 0
end

// hydro: function img_decode_tga(src: *const u8, src_len: usize, dst_rgba: *u8, dst_cap: usize, info_out: *ImageInfo): bool
contract img_decode_tga
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rdi, rsi, rdx, rcx, r8..r11, flags
    stack_max 112
    stack_net 0
end

// hydro: function img_gen_checker(dst_rgba: *u8, width: usize, height: usize, tile_shift: usize, col_a: u32, col_b: u32): bool
contract img_gen_checker
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rdi, rcx, r10, r11, flags
    stack_max 0
    stack_net 0
end

// hydro: function img_gen_pbr_tile(dst_rgba: *u8, width: usize, height: usize): bool
contract img_gen_pbr_tile
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rdi, rcx, r8..r11, flags
    stack_max 0
    stack_net 0
end

// ============================================================================
// Region `text` — Pure-Scalar Freestanding Image Codecs (Zero SIMD Required)
// ============================================================================

region text, align=16

// ---- 1. QOI Lossless Decoder ----
// img_decode_qoi(rdi=src*, rsi=src_len, rdx=dst_rgba*, rcx=dst_cap, r8=ImageInfo* out) -> rax=1 ok / 0 fail
// Strictly enforces QOI spec: "qoif" magic, channels in {3,4}, colorspace in {0,1},
// checked QOI_OP_RGB(0xfe)/QOI_OP_RGBA(0xff) before QOI_OP_RUN, 8-byte 0x00..0x01 end marker.
align 16
img_decode_qoi:
    frame save rbx, rbp, r12..r15, locals(index: u32[64]) align 16
        test rdi, rdi
        jz .fail
        test rdx, rdx
        jz .fail
        test r8, r8
        jz .fail
        // Minimum valid QOI = 14-byte header + 8-byte end marker = 22 bytes
        cmp rsi, 22
        jb .fail

        // Magic "qoif"
        cmp byte [rdi + 0], 'q'
        jne .fail
        cmp byte [rdi + 1], 'o'
        jne .fail
        cmp byte [rdi + 2], 'i'
        jne .fail
        cmp byte [rdi + 3], 'f'
        jne .fail

        // Big-endian width [4..7] and height [8..11]
        mov eax, [rdi + 4]
        bswap eax
        mov r12d, eax                   // r12 = width
        mov eax, [rdi + 8]
        bswap eax
        mov r13d, eax                   // r13 = height

        test r12d, r12d
        jz .fail
        test r13d, r13d
        jz .fail
        cmp r12d, IMG_MAX_DIM
        ja .fail
        cmp r13d, IMG_MAX_DIM
        ja .fail

        movzx r10d, byte [rdi + 12]     // channels (3 or 4)
        cmp r10d, 3
        je .ch_ok
        cmp r10d, 4
        jne .fail
    .ch_ok:
        movzx r11d, byte [rdi + 13]     // colorspace (0 or 1)
        cmp r11d, 1
        ja .fail

        // Total output bytes = width * height * 4 (fits in u64 cleanly since dim <= 16384)
        mov r14, r12
        imul r14, r13                   // r14 = total_pixels
        lea rax, [r14 * 4]
        cmp rax, rcx
        ja .fail

        // Verify 8-byte QOI end marker at [src_len-8 .. src_len-1]: 0,0,0,0,0,0,0,1
        lea r9, [rsi - 8]               // data_end_off
        cmp dword [rdi + r9], 0
        jne .fail
        cmp dword [rdi + r9 + 4], 0x01000000
        jne .fail

        // Store ImageInfo metadata
        mov [r8 + ImageInfo.width], r12d
        mov [r8 + ImageInfo.height], r13d
        mov [r8 + ImageInfo.channels], r10d
        mov [r8 + ImageInfo.colorsp], r11d

        // Zero index[0..63] (all-zero (0,0,0,0) per QOI spec)
        lea rbp, [rsp + frame.index]
        xor eax, eax
    .z_idx:
        mov qword [rbp + rax], 0
        add rax, 8
        cmp rax, 256
        jb .z_idx

        // Decode loop:
        //   r12 = src_cur (src + 14), r13 = src_data_end (src + src_len - 8)
        //   r15 = dst_cur, r14 = pixels_left
        //   ebx = cur_rgba (packed little-endian: bits[7:0]=r, [15:8]=g, [23:16]=b, [31:24]=a)
        //   r8d = run
        lea r12, [rdi + 14]
        lea r13, [rdi + r9]
        mov r15, rdx
        mov ebx, 0xff000000             // initial px = (0, 0, 0, 255)
        xor r8d, r8d                    // run = 0

    .px_lp:
        test r14, r14
        jz .px_done
        test r8d, r8d
        jz .read_tag
        dec r8d
        jmp .emit_px

    .read_tag:
        cmp r12, r13
        jae .fail                       // truncated stream before all pixels decoded!
        movzx eax, byte [r12]
        inc r12

        // Check 8-bit tags FIRST (0xfe = RGB, 0xff = RGBA) before 2-bit QOI_OP_RUN!
        cmp eax, 0xfe
        je .op_rgb
        cmp eax, 0xff
        je .op_rgba

        mov ecx, eax
        and ecx, 0xc0
        jz .op_index                    // 00xxxxxx: QOI_OP_INDEX
        cmp ecx, 0x40
        je .op_diff                     // 01xxxxxx: QOI_OP_DIFF
        cmp ecx, 0x80
        je .op_luma                     // 10xxxxxx: QOI_OP_LUMA
        // 11xxxxxx (0..61 -> run 1..62): QOI_OP_RUN (still updates index[hash(px)] per QOI 1.0 spec)
        mov r8d, eax
        and r8d, 0x3f                   // remaining repeats after emitting this pixel
        jmp .upd_idx

    .op_rgb:
        mov rcx, r13
        sub rcx, r12
        cmp rcx, 3
        jb .fail
        movzx edx, byte [r12 + 0]       // r
        movzx esi, byte [r12 + 1]       // g
        movzx edi, byte [r12 + 2]       // b
        add r12, 3
        and ebx, 0xff000000             // preserve alpha
        shl esi, 8
        shl edi, 16
        or ebx, edx
        or ebx, esi
        or ebx, edi
        jmp .upd_idx

    .op_rgba:
        mov rcx, r13
        sub rcx, r12
        cmp rcx, 4
        jb .fail
        mov ebx, [r12]
        add r12, 4
        jmp .upd_idx

    .op_index:
        and eax, 0x3f
        mov ebx, [rbp + rax * 4]
        jmp .upd_idx

    .op_diff:
        // dr = ((b1 >> 4) & 3) - 2, dg = ((b1 >> 2) & 3) - 2, db = (b1 & 3) - 2
        mov edx, ebx
        and edx, 0xff                   // r
        mov esi, ebx
        shr esi, 8
        and esi, 0xff                   // g
        mov edi, ebx
        shr edi, 16
        and edi, 0xff                   // b
        and ebx, 0xff000000             // a

        mov ecx, eax
        shr ecx, 4
        and ecx, 3
        sub ecx, 2
        add edx, ecx
        and edx, 0xff

        mov ecx, eax
        shr ecx, 2
        and ecx, 3
        sub ecx, 2
        add esi, ecx
        and esi, 0xff

        mov ecx, eax
        and ecx, 3
        sub ecx, 2
        add edi, ecx
        and edi, 0xff

        shl esi, 8
        shl edi, 16
        or ebx, edx
        or ebx, esi
        or ebx, edi
        jmp .upd_idx

    .op_luma:
        cmp r12, r13
        jae .fail
        movzx r9d, byte [r12]           // b2
        inc r12

        mov edx, ebx
        and edx, 0xff                   // r
        mov esi, ebx
        shr esi, 8
        and esi, 0xff                   // g
        mov edi, ebx
        shr edi, 16
        and edi, 0xff                   // b
        and ebx, 0xff000000             // a

        mov ecx, eax
        and ecx, 0x3f
        sub ecx, 32                     // dg = (b1 & 0x3f) - 32

        mov r10d, r9d
        shr r10d, 4
        sub r10d, 8
        add r10d, ecx                   // dr = dg + ((b2 >> 4) - 8)

        and r9d, 0x0f
        sub r9d, 8
        add r9d, ecx                    // db = dg + ((b2 & 0xf) - 8)

        add edx, r10d
        and edx, 0xff
        add esi, ecx
        and esi, 0xff
        add edi, r9d
        and edi, 0xff

        shl esi, 8
        shl edi, 16
        or ebx, edx
        or ebx, esi
        or ebx, edi

    .upd_idx:
        // hash = (r*3 + g*5 + b*7 + a*11) & 63
        movzx ecx, bl                   // r
        lea edx, [rcx + rcx * 2]        // r*3
        mov ecx, ebx
        shr ecx, 8
        and ecx, 0xff                   // g
        lea ecx, [rcx + rcx * 4]        // g*5
        add edx, ecx
        mov ecx, ebx
        shr ecx, 16
        and ecx, 0xff                   // b
        mov esi, ecx
        shl esi, 3
        sub esi, ecx                    // b*7
        add edx, esi
        mov ecx, ebx
        shr ecx, 24                     // a
        imul ecx, ecx, 11               // a*11
        add edx, ecx
        and edx, 63
        mov [rbp + rdx * 4], ebx

    .emit_px:
        mov [r15], ebx
        add r15, 4
        dec r14
        jmp .px_lp

    .px_done:
        test r8d, r8d
        jnz .fail                       // run overflow past image end!
        cmp r12, r13
        jne .fail                       // trailing unconsumed bytes before end marker!
        mov eax, 1
        jmp .done
    .fail:
        xor eax, eax
    .done:
    end
    ret

// ---- 2. QOI Lossless Encoder ----
// img_encode_qoi(rdi=src_rgba*, rsi=width, rdx=height, rcx=dst*, r8=dst_cap) -> rax=bytes_written (0 on fail)
// Exact QOI encoder: emits 14B header + RUN / INDEX / DIFF / LUMA / RGB / RGBA chunks + 8B end marker.
align 16
img_encode_qoi:
    frame save rbx, rbp, r12..r15, locals(index: u32[64]) align 16
        test rdi, rdi
        jz .fail
        test rcx, rcx
        jz .fail
        test rsi, rsi
        jz .fail
        test rdx, rdx
        jz .fail
        cmp rsi, IMG_MAX_DIM
        ja .fail
        cmp rdx, IMG_MAX_DIM
        ja .fail
        cmp r8, 22
        jb .fail

        mov r12, rdi                    // src_cur
        mov r13, rsi
        imul r13, rdx                   // total_pixels
        mov r14, rcx                    // dst_base
        mov r15, r8                     // dst_cap

        // Write 14-byte QOI header ("qoif", be32(w), be32(h), channels=4, colorspace=0)
        mov byte [r14 + 0], 'q'
        mov byte [r14 + 1], 'o'
        mov byte [r14 + 2], 'i'
        mov byte [r14 + 3], 'f'
        mov eax, esi
        bswap eax
        mov [r14 + 4], eax
        mov eax, edx
        bswap eax
        mov [r14 + 8], eax
        mov byte [r14 + 12], 4
        mov byte [r14 + 13], 0

        // Zero index[0..63]
        lea rbp, [rsp + frame.index]
        xor eax, eax
    .ez_idx:
        mov qword [rbp + rax], 0
        add rax, 8
        cmp rax, 256
        jb .ez_idx

        mov ebx, 14                     // out_len
        mov r9d, 0xff000000             // prev_px = (0,0,0,255)
        xor r10d, r10d                  // run = 0
        xor r8d, r8d                    // px_idx = 0

    .enc_lp:
        cmp r8, r13
        jae .enc_end
        mov eax, [r12]
        add r12, 4

        cmp eax, r9d
        jne .not_run
        inc r10d
        lea rcx, [r8 + 1]
        cmp r10d, 62
        je .flush_run
        cmp rcx, r13
        jne .enc_nx
    .flush_run:
        cmp rbx, r15
        jae .fail
        lea edx, [r10 - 1]
        or edx, 0xc0
        mov [r14 + rbx], dl
        inc rbx
        xor r10d, r10d
        jmp .enc_nx

    .not_run:
        test r10d, r10d
        jz .chk_hash
        cmp rbx, r15
        jae .fail
        lea edx, [r10 - 1]
        or edx, 0xc0
        mov [r14 + rbx], dl
        inc rbx
        xor r10d, r10d

    .chk_hash:
        // Unpack cur_px (eax): r=esi, g=edi, b=ecx, a=r11d
        mov esi, eax
        and esi, 0xff                   // r
        mov edi, eax
        shr edi, 8
        and edi, 0xff                   // g
        mov ecx, eax
        shr ecx, 16
        and ecx, 0xff                   // b
        mov r11d, eax
        shr r11d, 24                    // a

        // hash = (r*3 + g*5 + b*7 + a*11) & 63
        lea edx, [rsi + rsi * 2]        // r*3
        lea edx, [rdx + rdi * 4]
        add edx, edi                    // + g*5
        imul r11d, r11d, 11             // a*11 (temporarily in r11d)
        add edx, r11d
        mov r11d, ecx
        shl r11d, 3
        sub r11d, ecx                   // b*7
        add edx, r11d
        and edx, 63

        // Restore a in r11d
        mov r11d, eax
        shr r11d, 24

        cmp [rbp + rdx * 4], eax
        jne .miss_idx
        // QOI_OP_INDEX
        cmp rbx, r15
        jae .fail
        mov [r14 + rbx], dl
        inc rbx
        jmp .enc_upd

    .miss_idx:
        mov [rbp + rdx * 4], eax
        // Same alpha?
        mov edx, r9d
        shr edx, 24
        cmp r11d, edx
        jne .emit_rgba

        // Signed 8-bit wrapping diffs: vr (r11d), vg (edx), vb (ecx) in [-128..127]
        // Save cur_px in r9d? No, we need prev_px for g and b first!
        // Compute vr = (i8)(r - prev_r)
        mov r11d, esi
        sub r11b, r9b
        movsx r11d, r11b                // vr

        // Compute vg = (i8)(g - prev_g)
        mov edx, r9d
        shr edx, 8
        mov eax, edi
        sub al, dl
        movsx edx, al                   // vg

        // Compute vb = (i8)(b - prev_b)
        mov eax, r9d
        shr eax, 16
        sub cl, al
        movsx ecx, cl                   // vb

        // Restore cur_px into eax? We can reconstruct or reload from [r12 - 4]!
        // Reloading `mov eax, [r12 - 4]` is 1 cycle and frees eax completely!

        // Check QOI_OP_DIFF: vr, vg, vb in [-2..1]
        lea eax, [r11 + 2]
        cmp eax, 3
        ja .try_luma
        lea r9d, [rdx + 2]
        cmp r9d, 3
        ja .try_luma
        lea esi, [rcx + 2]
        cmp esi, 3
        ja .try_luma
        cmp rbx, r15
        jae .fail
        shl eax, 4
        shl r9d, 2
        or eax, r9d
        or eax, esi
        or eax, 0x40
        mov [r14 + rbx], al
        inc rbx
        mov eax, [r12 - 4]
        jmp .enc_upd

    .try_luma:
        // QOI_OP_LUMA: vg in [-32..31], (vr-vg) in [-8..7], (vb-vg) in [-8..7]
        lea eax, [rdx + 32]
        cmp eax, 63
        ja .emit_rgb
        sub r11d, edx
        add r11d, 8
        cmp r11d, 15
        ja .emit_rgb
        sub ecx, edx
        add ecx, 8
        cmp ecx, 15
        ja .emit_rgb
        mov rdx, r15
        sub rdx, rbx
        cmp rdx, 2
        jb .fail
        or eax, 0x80
        mov [r14 + rbx], al
        shl r11d, 4
        or r11d, ecx
        mov [r14 + rbx + 1], r11b
        add rbx, 2
        mov eax, [r12 - 4]
        jmp .enc_upd

    .emit_rgb:
        mov rdx, r15
        sub rdx, rbx
        cmp rdx, 4
        jb .fail
        mov eax, [r12 - 4]
        mov byte [r14 + rbx], 0xfe
        mov [r14 + rbx + 1], al
        mov edx, eax
        shr edx, 8
        mov [r14 + rbx + 2], dl
        mov edx, eax
        shr edx, 16
        mov [r14 + rbx + 3], dl
        add rbx, 4
        jmp .enc_upd

    .emit_rgba:
        mov rdx, r15
        sub rdx, rbx
        cmp rdx, 5
        jb .fail
        mov byte [r14 + rbx], 0xff
        mov [r14 + rbx + 1], eax
        add rbx, 5

    .enc_upd:
        mov r9d, eax
    .enc_nx:
        inc r8
        jmp .enc_lp

    .enc_end:
        // Write 8-byte QOI end marker: 0,0,0,0,0,0,0,1
        mov rdx, r15
        sub rdx, rbx
        cmp rdx, 8
        jb .fail
        mov dword [r14 + rbx], 0
        mov dword [r14 + rbx + 4], 0x01000000
        add rbx, 8
        mov rax, rbx
        jmp .done
    .fail:
        xor eax, eax
    .done:
    end
    ret

// ---- 3. TGA True-Color Decoder (24/32-bit, Uncompressed Type 2 & RLE Type 10) ----
// img_decode_tga(rdi=src*, rsi=src_len, rdx=dst_rgba*, rcx=dst_cap, r8=ImageInfo* out) -> rax=1 ok / 0 fail
// Converts BGR/BGRA -> RGBA8 and handles both bottom-up (default) and top-down (desc & 0x20) rows.
align 16
img_decode_tga:
    frame save rbx, rbp, r12..r15 align 16
        test rdi, rdi
        jz .fail
        test rdx, rdx
        jz .fail
        test r8, r8
        jz .fail
        cmp rsi, 18
        jb .fail

        movzx eax, byte [rdi + 0]       // id_len
        cmp byte [rdi + 1], 0           // cmap_type (must be 0)
        jne .fail
        movzx r9d, byte [rdi + 2]       // image_type: 2 (uncompressed) or 10 (RLE)
        cmp r9d, 2
        je .type_ok
        cmp r9d, 10
        jne .fail
    .type_ok:
        // Little-endian width [12..13], height [14..15]
        movzx r12d, word [rdi + 12]     // width
        movzx r13d, word [rdi + 14]     // height
        test r12d, r12d
        jz .fail
        test r13d, r13d
        jz .fail
        cmp r12d, IMG_MAX_DIM
        ja .fail
        cmp r13d, IMG_MAX_DIM
        ja .fail

        movzx r14d, byte [rdi + 16]     // bpp (24 or 32)
        cmp r14d, 24
        je .bpp_ok
        cmp r14d, 32
        jne .fail
    .bpp_ok:
        shr r14d, 3                     // r14 = bytes_per_pixel (3 or 4)
        movzx r10d, byte [rdi + 17]     // descriptor
        test r10d, 0xd0
        jnz .fail                       // right-to-left & interleaved variants unsupported
        shr r10d, 5
        and r10d, 1                     // top_down = (desc >> 5) & 1

        // Skip 18-byte header + id_len
        add rax, 18
        cmp rax, rsi
        ja .fail
        lea rbx, [rdi + rax]            // rbx = src_cur
        lea rbp, [rdi + rsi]            // rbp = src_end

        // Check output capacity = width * height * 4
        mov r15, r12
        imul r15, r13                   // r15 = total_pixels
        lea rax, [r15 * 4]
        cmp rax, rcx
        ja .fail

        // Populate ImageInfo
        mov [r8 + ImageInfo.width], r12d
        mov [r8 + ImageInfo.height], r13d
        mov [r8 + ImageInfo.channels], r14d
        mov dword [r8 + ImageInfo.colorsp], 0

        // Row pointer setup:
        //   rsi = row_ptr, rdi = row_step (+width*4 for top-down, -width*4 for bottom-up)
        //   r8  = x (0..width-1), rcx = pixels_left (total_pixels)
        lea rdi, [r12 * 4]              // row_bytes = width * 4
        mov rsi, rdx                    // dst_base
        test r10d, r10d
        jnz .row_ok
        lea rax, [r13 - 1]
        imul rax, rdi
        add rsi, rax                    // bottom row = dst_base + (height - 1) * width * 4
        neg rdi                         // row_step = -width * 4
    .row_ok:
        xor r8d, r8d                    // x = 0
        mov rcx, r15                    // pixels_left = total_pixels

        cmp r9d, 10
        je .tga_rle

        // Uncompressed type 2: verify exact source bytes available
        mov rax, r15
        imul rax, r14
        mov rdx, rbp
        sub rdx, rbx
        cmp rdx, rax
        jb .fail
    .raw_lp:
        test rcx, rcx
        jz .ok
        movzx r9d, byte [rbx + 0]       // B
        movzx r10d, byte [rbx + 1]      // G
        movzx r11d, byte [rbx + 2]      // R
        mov eax, 255
        add rbx, 3
        cmp r14d, 4
        jne .raw_st
        movzx eax, byte [rbx]           // A
        inc rbx
    .raw_st:
        shl r10d, 8
        shl r9d, 16
        shl eax, 24
        or eax, r11d
        or eax, r10d
        or eax, r9d
        mov [rsi + r8 * 4], eax
        inc r8
        cmp r8, r12
        jb .raw_nx
        xor r8d, r8d
        add rsi, rdi
    .raw_nx:
        dec rcx
        jmp .raw_lp

    .tga_rle:
        test rcx, rcx
        jz .ok
        cmp rbx, rbp
        jae .fail
        movzx eax, byte [rbx]           // packet header
        inc rbx
        mov rdx, rax
        and edx, 0x7f
        inc edx                         // count = (hdr & 0x7f) + 1
        cmp rdx, rcx
        ja .fail                        // packet exceeds remaining pixels!
        test eax, 0x80
        jz .rle_raw

        // RLE run packet: 1 pixel repeated count times
        mov rax, rbp
        sub rax, rbx
        cmp rax, r14
        jb .fail
        movzx r9d, byte [rbx + 0]       // B
        movzx r10d, byte [rbx + 1]      // G
        movzx r11d, byte [rbx + 2]      // R
        mov eax, 255
        add rbx, 3
        cmp r14d, 4
        jne .rle_pk
        movzx eax, byte [rbx]           // A
        inc rbx
    .rle_pk:
        shl r10d, 8
        shl r9d, 16
        shl eax, 24
        or eax, r11d
        or eax, r10d
        or eax, r9d
        sub rcx, rdx
    .rle_rlp:
        mov [rsi + r8 * 4], eax
        inc r8
        cmp r8, r12
        jb .rle_rnx
        xor r8d, r8d
        add rsi, rdi
    .rle_rnx:
        dec edx
        jnz .rle_rlp
        jmp .tga_rle

    .rle_raw:
        mov rax, rdx
        imul rax, r14
        mov r9, rbp
        sub r9, rbx
        cmp r9, rax
        jb .fail
        sub rcx, rdx
    .rle_nlp:
        movzx r9d, byte [rbx + 0]       // B
        movzx r10d, byte [rbx + 1]      // G
        movzx r11d, byte [rbx + 2]      // R
        mov eax, 255
        add rbx, 3
        cmp r14d, 4
        jne .rn_st
        movzx eax, byte [rbx]           // A
        inc rbx
    .rn_st:
        shl r10d, 8
        shl r9d, 16
        shl eax, 24
        or eax, r11d
        or eax, r10d
        or eax, r9d
        mov [rsi + r8 * 4], eax
        inc r8
        cmp r8, r12
        jb .rn_nx
        xor r8d, r8d
        add rsi, rdi
    .rn_nx:
        dec edx
        jnz .rle_nlp
        jmp .tga_rle

    .ok:
        mov eax, 1
        jmp .done
    .fail:
        xor eax, eax
    .done:
    end
    ret

// ---- 4. Procedural RGBA8 Texture Generators ----

// img_gen_checker(rdi=dst_rgba*, rsi=width, rdx=height, rcx=tile_shift, r8=rgba_a, r9=rgba_b) -> rax=1 ok / 0 fail
align 16
img_gen_checker:
    test rdi, rdi
    jz .fail
    test rsi, rsi
    jz .fail
    test rdx, rdx
    jz .fail
    cmp rsi, IMG_MAX_DIM
    ja .fail
    cmp rdx, IMG_MAX_DIM
    ja .fail
    and ecx, 15
    xor r10d, r10d                      // y = 0
.ylp:
    cmp r10, rdx
    jae .ok
    xor r11d, r11d                      // x = 0
.xlp:
    cmp r11, rsi
    jae .ynx
    mov rax, r11
    xor rax, r10
    shr rax, cl
    test al, 1
    mov eax, r8d
    cmovnz eax, r9d
    mov [rdi], eax
    add rdi, 4
    inc r11
    jmp .xlp
.ynx:
    inc r10
    jmp .ylp
.ok:
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

// img_gen_pbr_tile(rdi=dst_rgba*, rsi=width, rdx=height) -> rax=1 ok / 0 fail
// Generates a high-contrast architectural gold-veined emerald & slate tile texture (RGBA8)
// with crisp borders + diagonal sheen so hardware TPL1 UV interpolation & filtering are unmistakable.
align 16
img_gen_pbr_tile:
    test rdi, rdi
    jz .fail
    test rsi, rsi
    jz .fail
    test rdx, rdx
    jz .fail
    cmp rsi, IMG_MAX_DIM
    ja .fail
    cmp rdx, IMG_MAX_DIM
    ja .fail
    xor ecx, ecx                        // y = 0
.ylp:
    cmp rcx, rdx
    jae .ok
    xor r8d, r8d                        // x = 0
.xlp:
    cmp r8, rsi
    jae .ynx
    // Grout border when x%16==0 or y%16==0 -> warm gold trim (235, 185, 65, 255)
    test r8d, 15
    jz .gold
    test ecx, 15
    jz .gold
    // Diagonal highlight wave: ((x + y) & 15) * 4
    lea r9d, [r8 + rcx]
    and r9d, 15
    shl r9d, 2
    // Alternate checker cells: ((x >> 4) ^ (y >> 4)) & 1
    mov rax, r8
    xor rax, rcx
    test eax, 16
    jnz .cell_b
    // Cell A: rich emerald-teal (R=30+w, G=165+w, B=130+w, A=255)
    lea r10d, [r9 + 30]
    lea r11d, [r9 + 165]
    lea eax,  [r9 + 130]
    jmp .pack
.cell_b:
    // Cell B: warm copper-amber (R=185+w, G=115+w, B=45+w, A=255)
    lea r10d, [r9 + 185]
    lea r11d, [r9 + 115]
    lea eax,  [r9 + 45]
    jmp .pack
.gold:
    mov r10d, 0xff41b9eb                // R=235, G=185, B=65, A=255
    jmp .store
.pack:
    shl r11d, 8
    shl eax, 16
    or r10d, r11d
    or r10d, eax
    or r10d, 0xff000000
.store:
    mov [rdi], r10d
    add rdi, 4
    inc r8
    jmp .xlp
.ynx:
    inc rcx
    jmp .ylp
.ok:
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

end
