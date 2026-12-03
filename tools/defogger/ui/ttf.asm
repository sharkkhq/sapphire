// tools/defogger/ui/ttf.asm — Layer 1: Pure-Assembly TrueType/OpenType Glyph Rasterizer & Cache
// Zero OS calls, zero heap allocations, 0 bytes emitted on import.
// Parses SFNT tables (head, hhea, maxp, cmap fmt 4/12, loca 16/32, glyf simple+compound, hmtx),
// flattens quadratic Bezier outlines, and rasterizes with 4x vertical supersampled analytic
// scanline coverage anti-aliasing (nonzero winding rule) into a 512-slot glyph cache.
// Missing glyphs (gid == 0) render as a crisp tofu box.

if_arch x86_64
else
    assert 0
end

bits 64

TTF_CACHE_SLOTS  = 512          // power of 2
TTF_MAX_GW       = 32           // max physical glyph width (4x of 8px)
TTF_MAX_GH       = 64           // max physical glyph height (4x of 16px)
TTF_SLOT_PIXELS  = 2048         // 32 * 64 alpha bytes per slot

// Scratch workspace laid out immediately after the 512 cache slots in caller-supplied cache_buf:
//   cache[512]   : 512 * 2064 = 1,056,768 bytes (offset 0)
//   pts_x[512]   : 512 * 4 = 2048 bytes         (offset 1056768)
//   pts_y[512]   : 512 * 4 = 2048 bytes         (offset 1058816)
//   pts_flg[512] : 512 * 1 = 512 bytes          (offset 1060864)
//   end_pts[64]  : 64 * 2  = 128 bytes          (offset 1061376)
//   edges[1024]  : 1024 * 16 = 16384 bytes      (offset 1061504)
//   xings[64]    : 64 * 8  = 512 bytes          (offset 1077888)
//   Total needed : 1,078,400 bytes (< 1.1 MB)
TTF_OFF_PTS_X    = 1056768
TTF_OFF_PTS_Y    = 1058816
TTF_OFF_PTS_FLG  = 1060864
TTF_OFF_END_PTS  = 1061376
TTF_OFF_EDGES    = 1061504
TTF_OFF_XINGS    = 1077888
TTF_WORKSPACE_SZ = 1081344      // 1,056 KB aligned to 4096

TTF_MAX_PTS      = 512
TTF_MAX_CONTOURS = 64
TTF_MAX_EDGES    = 1024
TTF_MAX_XINGS    = 64

struct TtfCacheEntry
    key_cp:  u32                // +0  Unicode codepoint (0xFFFFFFFF = empty)
    key_wh:  u32                // +4  phys_gw | (phys_gh << 16)
    gw:      u16                // +8
    gh:      u16                // +10
    valid:   u32                // +12
    alpha:   u8[2048]           // +16..2063 row-major 8-bit coverage (0..255)
end
assert TtfCacheEntry.SIZE == 2064

struct TtfEdge
    x0:  i32                    // +0  1/256-pixel fixed point
    y0:  i32                    // +4  1/4-pixel sub-scanline
    x1:  i32                    // +8  1/256-pixel fixed point
    y1:  i32                    // +12 1/4-pixel sub-scanline (sign of dir in y1 > y0)
end
assert TtfEdge.SIZE == 16

struct TtfFont
    data:         u64           // +0  mmap'd TTF file base
    size:         u64           // +8  file size in bytes
    cache:        u64           // +16 workspace base (TtfCacheEntry[512] + scratch)
    valid:        u32           // +24 1 if TTF loaded & parsed
    upem:         u32           // +28 head.unitsPerEm
    loca_fmt:     u32           // +32 head.indexToLocFormat (0=u16*2, 1=u32)
    num_glyphs:   u32           // +36 maxp.numGlyphs
    ascent:       i32           // +40 hhea.ascender
    descent:      i32           // +44 hhea.descender (<= 0)
    cmap_off:     u32           // +48 chosen cmap subtable offset
    cmap_fmt:     u32           // +52 4 or 12
    loca_off:     u32           // +56 loca table offset
    glyf_off:     u32           // +60 glyf table offset
    glyf_len:     u32           // +64 glyf table length
    hmtx_off:     u32           // +68 hmtx table offset
    num_hmetrics: u32           // +72 hhea.numberOfHMetrics
    adv_width:    u32           // +76 monospace advance width in font units
    edge_cnt:     u32           // +80 transient edge count during rasterization
    _pad:         u32           // +84
end
assert TtfFont.SIZE == 88

// ---- Contracts ----
contract ttf_init
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 192
    stack_net 0
end

contract ttf_cmap_lookup
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract ttf_add_edge
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, r9, r10, r11, flags
    stack_max 0
    stack_net 0
end

contract ttf_add_quad
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 112
    stack_net 0
end

contract ttf_extract_simple
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract ttf_scanline_fill
    inputs    rdi, rsi, rdx, rcx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 192
    stack_net 0
end

contract ttf_draw_tofu
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract ttf_get_glyph
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 368
    stack_net 0
end

region text, align=16

// ============================================================================
// ttf_init(rdi=TtfFont*, rsi=data, rdx=size, rcx=workspace_buf) -> rax (1=ok, 0=fail)
// ============================================================================
ttf_init:
    frame save rbx, r12, r13, r14, r15, locals(head_off: u32, hhea_off: u32, maxp_off: u32, cmap_tbl: u32, num_tbl: u32, pad0: u32), align 16
        mov rbx, rdi                // TtfFont*
        mov r12, rsi                // data
        mov r13, rdx                // size
        mov r14, rcx                // workspace_buf

        // Zero TtfFont (11 qwords)
        xor eax, eax
        mov ecx, 11
    .z_lp:
        mov [rbx + rcx * 8 - 8], rax
        sub ecx, 1
        jnz .z_lp

        mov [rbx + TtfFont.data], r12
        mov [rbx + TtfFont.size], r13
        mov [rbx + TtfFont.cache], r14

        // Invalidate all 512 cache slots
        test r14, r14
        jz .fail
        mov rdi, r14
        mov ecx, TTF_CACHE_SLOTS
    .inv_lp:
        mov dword [rdi + TtfCacheEntry.key_cp], 0xFFFFFFFF
        mov dword [rdi + TtfCacheEntry.valid], 0
        add rdi, TtfCacheEntry.SIZE
        sub ecx, 1
        jnz .inv_lp

        test r12, r12
        jz .fail
        cmp r13, 12
        jb .fail

        // Verify SFNT magic (0x00010000 or 'true' 0x74727565)
        mov eax, [r12]
        bswap eax
        cmp eax, 0x00010000
        je .magic_ok
        cmp eax, 0x74727565
        jne .fail
    .magic_ok:
        movzx eax, word [r12 + 4]
        rol ax, 8
        mov [rsp + frame.num_tbl], eax
        // Ensure table directory fits in file
        mov ecx, eax
        shl ecx, 4
        add ecx, 12
        cmp rcx, r13
        ja .fail

        mov dword [rsp + frame.head_off], 0
        mov dword [rsp + frame.hhea_off], 0
        mov dword [rsp + frame.maxp_off], 0
        mov dword [rsp + frame.cmap_tbl], 0

        // Scan table directory
        xor r15d, r15d
    .tbl_lp:
        cmp r15d, [rsp + frame.num_tbl]
        jae .tbl_done
        mov eax, r15d
        shl eax, 4
        add eax, 12
        mov ecx, [r12 + rax]        // tag (raw bytes in memory, little-endian u32)
        mov edx, [r12 + rax + 8]    // offset BE
        bswap edx
        mov r8d, [r12 + rax + 12]   // length BE
        bswap r8d
        // Bounds check offset + length <= size
        mov r9d, edx
        add r9, r8
        cmp r9, r13
        ja .tbl_nxt

        cmp ecx, 0x64616568         // 'head'
        jne .chk_hhea
        mov [rsp + frame.head_off], edx
        jmp .tbl_nxt
    .chk_hhea:
        cmp ecx, 0x61656868         // 'hhea'
        jne .chk_maxp
        mov [rsp + frame.hhea_off], edx
        jmp .tbl_nxt
    .chk_maxp:
        cmp ecx, 0x7078616D         // 'maxp'
        jne .chk_cmap
        mov [rsp + frame.maxp_off], edx
        jmp .tbl_nxt
    .chk_cmap:
        cmp ecx, 0x70616D63         // 'cmap'
        jne .chk_loca
        mov [rsp + frame.cmap_tbl], edx
        jmp .tbl_nxt
    .chk_loca:
        cmp ecx, 0x61636F6C         // 'loca'
        jne .chk_glyf
        mov [rbx + TtfFont.loca_off], edx
        jmp .tbl_nxt
    .chk_glyf:
        cmp ecx, 0x66796C67         // 'glyf'
        jne .chk_hmtx
        mov [rbx + TtfFont.glyf_off], edx
        mov [rbx + TtfFont.glyf_len], r8d
        jmp .tbl_nxt
    .chk_hmtx:
        cmp ecx, 0x78746D68         // 'hmtx'
        jne .tbl_nxt
        mov [rbx + TtfFont.hmtx_off], edx
    .tbl_nxt:
        add r15d, 1
        jmp .tbl_lp

    .tbl_done:
        // Require head, hhea, maxp, cmap, loca, glyf
        mov eax, [rsp + frame.head_off]
        test eax, eax
        jz .fail
        mov ecx, [rsp + frame.hhea_off]
        test ecx, ecx
        jz .fail
        mov edx, [rsp + frame.maxp_off]
        test edx, edx
        jz .fail
        cmp dword [rsp + frame.cmap_tbl], 0
        je .fail
        cmp dword [rbx + TtfFont.loca_off], 0
        je .fail
        cmp dword [rbx + TtfFont.glyf_off], 0
        je .fail

        // Parse head: upem (+18), indexToLocFormat (+50)
        lea r8, [r12 + rax]
        movzx r9d, word [r8 + 18]
        rol r9w, 8
        cmp r9d, 64
        jb .fail
        mov [rbx + TtfFont.upem], r9d
        movzx r9d, word [r8 + 50]
        rol r9w, 8
        mov [rbx + TtfFont.loca_fmt], r9d

        // Parse hhea: ascender (+4), descender (+6), numberOfHMetrics (+34)
        lea r8, [r12 + rcx]
        movzx r9d, word [r8 + 4]
        rol r9w, 8
        movsx r9d, r9w
        mov [rbx + TtfFont.ascent], r9d
        movzx r9d, word [r8 + 6]
        rol r9w, 8
        movsx r9d, r9w
        mov [rbx + TtfFont.descent], r9d
        movzx r9d, word [r8 + 34]
        rol r9w, 8
        mov [rbx + TtfFont.num_hmetrics], r9d

        // Parse maxp: numGlyphs (+4)
        lea r8, [r12 + rdx]
        movzx r9d, word [r8 + 4]
        rol r9w, 8
        test r9d, r9d
        jz .fail
        mov [rbx + TtfFont.num_glyphs], r9d

        // Parse cmap subtables: prefer format 12, fallback format 4
        mov eax, [rsp + frame.cmap_tbl]
        lea r8, [r12 + rax]
        movzx r9d, word [r8 + 2]    // numSubtables
        rol r9w, 8
        xor r15d, r15d
    .cm_lp:
        cmp r15d, r9d
        jae .cm_done
        mov ecx, r15d
        shl ecx, 3
        movzx edx, word [r8 + 4 + rcx]      // platformID
        rol dx, 8
        cmp edx, 3
        je .cm_plat_ok
        test edx, edx
        jne .cm_nxt
    .cm_plat_ok:
        mov edx, [r8 + 8 + rcx]             // subtable offset
        bswap edx
        add edx, [rsp + frame.cmap_tbl]
        lea r10, [rdx + 16]
        cmp r10, r13
        ja .cm_nxt
        movzx r11d, word [r12 + rdx]        // format
        rol r11w, 8
        cmp r11d, 12
        je .cm_use12
        cmp r11d, 4
        jne .cm_nxt
        cmp dword [rbx + TtfFont.cmap_fmt], 12
        je .cm_nxt
        mov [rbx + TtfFont.cmap_off], edx
        mov dword [rbx + TtfFont.cmap_fmt], 4
        jmp .cm_nxt
    .cm_use12:
        mov [rbx + TtfFont.cmap_off], edx
        mov dword [rbx + TtfFont.cmap_fmt], 12
        jmp .cm_done
    .cm_nxt:
        add r15d, 1
        jmp .cm_lp
    .cm_done:
        cmp dword [rbx + TtfFont.cmap_fmt], 0
        je .fail

        // Determine monospace advance width from 'M' (0x4D) in hmtx, fallback upem*6/10
        mov eax, [rbx + TtfFont.upem]
        imul eax, 6
        xor edx, edx
        mov ecx, 10
        div ecx
        mov [rbx + TtfFont.adv_width], eax

        cmp dword [rbx + TtfFont.hmtx_off], 0
        je .ok_done
        mov rdi, rbx
        mov esi, 'M'
        call ttf_cmap_lookup
        test eax, eax
        jz .ok_done
        mov ecx, [rbx + TtfFont.num_hmetrics]
        test ecx, ecx
        jz .ok_done
        cmp eax, ecx
        jb .hm_ok
        lea eax, [ecx - 1]
    .hm_ok:
        shl eax, 2
        add eax, [rbx + TtfFont.hmtx_off]
        lea rcx, [rax + 2]
        cmp rcx, r13
        ja .ok_done
        movzx eax, word [r12 + rax]
        rol ax, 8
        cmp eax, 64
        jb .ok_done
        mov [rbx + TtfFont.adv_width], eax

    .ok_done:
        mov dword [rbx + TtfFont.valid], 1
        mov eax, 1
        jmp .ret
    .fail:
        xor eax, eax
    .ret:
    end
    ret

// ============================================================================
// ttf_cmap_lookup(rdi=TtfFont*, esi=codepoint) -> rax=glyph_id (0 if missing)
// ============================================================================
ttf_cmap_lookup:
    push rbx
    push r12
    push r13

    mov r8, [rdi + TtfFont.data]
    mov r9d, [rdi + TtfFont.cmap_off]
    add r8, r9                      // subtable ptr
    cmp dword [rdi + TtfFont.cmap_fmt], 12
    je .fmt12

    // ---- cmap format 4 (BMP only) ----
    cmp esi, 0xFFFF
    ja .miss
    movzx r10d, word [r8 + 6]       // segCountX2
    rol r10w, 8
    mov r11d, r10d
    shr r11d, 1                     // segCount
    test r11d, r11d
    jz .miss

    // Binary search endCode[0..segCount-1] at r8 + 14
    xor eax, eax                    // lo = 0
    lea ecx, [r11d - 1]             // hi = segCount - 1
.f4_bs:
    cmp eax, ecx
    jg .miss
    lea edx, [eax + ecx]
    shr edx, 1                      // mid
    movzx ebx, word [r8 + 14 + rdx * 2]
    rol bx, 8
    cmp esi, ebx
    ja .f4_hi
    // Check if mid == 0 or endCode[mid-1] < cp
    test edx, edx
    jz .f4_found
    movzx r12d, word [r8 + 12 + rdx * 2]
    rol r12w, 8
    cmp esi, r12d
    ja .f4_found
    lea ecx, [edx - 1]
    jmp .f4_bs
.f4_hi:
    lea eax, [edx + 1]
    jmp .f4_bs

.f4_found:
    // edx = segment index, r10d = segCountX2
    lea r12, [r8 + 16]
    add r12, r10                    // startCode[]
    movzx ebx, word [r12 + rdx * 2]
    rol bx, 8
    cmp esi, ebx
    jb .miss
    mov r13d, ebx                   // startCode[i]

    add r12, r10                    // idDelta[]
    movzx eax, word [r12 + rdx * 2]
    rol ax, 8
    movsx eax, ax                   // idDelta[i]

    add r12, r10                    // idRangeOffset[]
    lea rcx, [r12 + rdx * 2]        // &idRangeOffset[i]
    movzx ebx, word [rcx]
    rol bx, 8
    test ebx, ebx
    jnz .f4_range
    add eax, esi
    and eax, 0xFFFF
    jmp .clamp

.f4_range:
    sub esi, r13d                   // cp - startCode[i]
    add rcx, rbx
    lea rcx, [rcx + rsi * 2]
    // Bounds check against file end
    mov r9, [rdi + TtfFont.data]
    add r9, [rdi + TtfFont.size]
    sub r9, 2
    cmp rcx, r9
    ja .miss
    movzx edx, word [rcx]
    rol dx, 8
    test edx, edx
    jz .miss
    add eax, edx
    and eax, 0xFFFF
    jmp .clamp

.fmt12:
    // ---- cmap format 12 (full Unicode) ----
    mov r10d, [r8 + 12]             // numGroups
    bswap r10d
    test r10d, r10d
    jz .miss
    xor eax, eax                    // lo
    lea ecx, [r10d - 1]             // hi
.f12_bs:
    cmp eax, ecx
    jg .miss
    lea edx, [eax + ecx]
    shr edx, 1
    imul r11d, edx, 12
    mov ebx, [r8 + 16 + r11]        // startCharCode
    bswap ebx
    cmp esi, ebx
    jb .f12_lo
    mov r12d, [r8 + 20 + r11]       // endCharCode
    bswap r12d
    cmp esi, r12d
    ja .f12_hi
    mov eax, [r8 + 24 + r11]        // startGlyphID
    bswap eax
    sub esi, ebx
    add eax, esi
    jmp .clamp
.f12_lo:
    lea ecx, [edx - 1]
    jmp .f12_bs
.f12_hi:
    lea eax, [edx + 1]
    jmp .f12_bs

.clamp:
    cmp eax, [rdi + TtfFont.num_glyphs]
    jae .miss
    jmp .ret
.miss:
    xor eax, eax
.ret:
    pop r13
    pop r12
    pop rbx
    ret

// ============================================================================
// ttf_add_edge(rdi=TtfFont*, esi=x0_fp8, edx=y0_sub4, ecx=x1_fp8, r8d=y1_sub4)
// Appends a non-horizontal edge to scratch edges[].
// ============================================================================
ttf_add_edge:
    cmp edx, r8d
    je .done                        // skip horizontal edge
    mov eax, [rdi + TtfFont.edge_cnt]
    cmp eax, TTF_MAX_EDGES
    jae .done
    mov r9, [rdi + TtfFont.cache]
    add r9, TTF_OFF_EDGES
    shl rax, 4
    add r9, rax
    mov [r9 + TtfEdge.x0], esi
    mov [r9 + TtfEdge.y0], edx
    mov [r9 + TtfEdge.x1], ecx
    mov [r9 + TtfEdge.y1], r8d
    add dword [rdi + TtfFont.edge_cnt], 1
.done:
    ret

// ============================================================================
// ttf_add_quad(rdi=TtfFont*, esi=x0, edx=y0, ecx=cx, r8d=cy, r9=x1|(y1<<32))
// Flattens quadratic Bezier P0->C->P1 into 4 line segments (t = 1/4, 2/4, 3/4, 4/4).
// Coordinates are x in 1/256-px, y in 1/4-px sub-scanlines.
// ============================================================================
ttf_add_quad:
    frame save rbx, r12, r13, r14, r15, locals(font: u64, x0: i32, y0: i32, cx: i32, cy: i32, x1: i32, y1: i32, px: i32, py: i32), align 16
        mov [rsp + frame.font], rdi
        mov [rsp + frame.x0], esi
        mov [rsp + frame.y0], edx
        mov [rsp + frame.cx], ecx
        mov [rsp + frame.cy], r8d
        mov [rsp + frame.x1], r9d
        shr r9, 32
        mov [rsp + frame.y1], r9d
        mov [rsp + frame.px], esi
        mov [rsp + frame.py], edx

        // Step k = 1, 2, 3 (and k = 4 is exact endpoint x1, y1)
        mov r12d, 1
    .q_lp:
        cmp r12d, 4
        je .q_last
        // w0 = (4-k)^2, w1 = 2*k*(4-k), w2 = k^2 (sum = 16)
        mov r13d, 4
        sub r13d, r12d              // 4 - k
        mov r14d, r13d
        imul r14d, r13d             // w0
        mov r15d, r12d
        imul r15d, r13d
        shl r15d, 1                 // w1
        mov ebx, r12d
        imul ebx, r12d              // w2

        // nx = (w0*x0 + w1*cx + w2*x1 + 8) >> 4
        mov eax, [rsp + frame.x0]
        imul eax, r14d
        mov ecx, [rsp + frame.cx]
        imul ecx, r15d
        add eax, ecx
        mov ecx, [rsp + frame.x1]
        imul ecx, ebx
        add eax, ecx
        add eax, 8
        sar eax, 4
        mov r13d, eax               // nx

        // ny = (w0*y0 + w1*cy + w2*y1 + 8) >> 4
        mov eax, [rsp + frame.y0]
        imul eax, r14d
        mov ecx, [rsp + frame.cy]
        imul ecx, r15d
        add eax, ecx
        mov ecx, [rsp + frame.y1]
        imul ecx, ebx
        add eax, ecx
        add eax, 8
        sar eax, 4
        mov r14d, eax               // ny

        mov rdi, [rsp + frame.font]
        mov esi, [rsp + frame.px]
        mov edx, [rsp + frame.py]
        mov ecx, r13d
        mov r8d, r14d
        call ttf_add_edge
        mov [rsp + frame.px], r13d
        mov [rsp + frame.py], r14d
        add r12d, 1
        jmp .q_lp

    .q_last:
        mov rdi, [rsp + frame.font]
        mov esi, [rsp + frame.px]
        mov edx, [rsp + frame.py]
        mov ecx, [rsp + frame.x1]
        mov r8d, [rsp + frame.y1]
        call ttf_add_edge
    end
    ret

// ============================================================================
// ttf_extract_simple(rdi=TtfFont*, rsi=glyf_ptr, edx=phys_gw, ecx=phys_gh, r8d=dx_fu, r9d=dy_fu)
// Decodes a simple glyph's contours and appends flattened edges to font->edges[].
// ============================================================================
ttf_extract_simple:
    frame save rbx, r12, r13, r14, r15, locals(font: u64, gptr: u64, gw: i32, gh: i32, dx_fu: i32, dy_fu: i32, ncont: i32, npts: i32, em_h: i32, adv_w: i32, c_start: i32, c_end: i32, cur_x: i32, cur_y: i32, st_x: i32, st_y: i32, has_off: i32, off_x: i32, off_y: i32, c_idx: i32), align 16
        mov [rsp + frame.font], rdi
        mov [rsp + frame.gptr], rsi
        mov [rsp + frame.gw], edx
        mov [rsp + frame.gh], ecx
        mov [rsp + frame.dx_fu], r8d
        mov [rsp + frame.dy_fu], r9d

        mov eax, [rdi + TtfFont.ascent]
        sub eax, [rdi + TtfFont.descent]
        cmp eax, 1
        jge .em_ok
        mov eax, [rdi + TtfFont.upem]
    .em_ok:
        mov [rsp + frame.em_h], eax
        mov eax, [rdi + TtfFont.adv_width]
        cmp eax, 1
        jge .aw_ok
        mov eax, [rdi + TtfFont.upem]
    .aw_ok:
        mov [rsp + frame.adv_w], eax

        movzx eax, word [rsi]
        rol ax, 8
        movsx eax, ax
        cmp eax, 1
        jl .done
        cmp eax, TTF_MAX_CONTOURS
        jg .done
        mov [rsp + frame.ncont], eax

        // Read endPtsOfContours[0..ncont-1]
        mov r12, [rdi + TtfFont.cache]
        add r12, TTF_OFF_END_PTS
        xor ecx, ecx
    .ep_lp:
        cmp ecx, eax
        jae .ep_done
        movzx edx, word [rsi + 10 + rcx * 2]
        rol dx, 8
        mov [r12 + rcx * 2], dx
        add ecx, 1
        jmp .ep_lp
    .ep_done:
        movzx edx, word [r12 + rax * 2 - 2]
        add edx, 1
        cmp edx, TTF_MAX_PTS
        ja .done
        mov [rsp + frame.npts], edx

        // Pointer after endPtsOfContours -> instructionLength
        lea r13, [rsi + 10 + rax * 2]
        movzx ecx, word [r13]
        rol cx, 8
        lea r13, [r13 + 2 + rcx]    // r13 = flags stream ptr

        // Decode flags into pts_flg[0..npts-1]
        mov r14, [rdi + TtfFont.cache]
        add r14, TTF_OFF_PTS_FLG
        xor r15d, r15d              // pt idx
        mov ebx, [rsp + frame.npts]
    .flg_lp:
        cmp r15d, ebx
        jae .flg_done
        movzx eax, byte [r13]
        add r13, 1
        mov [r14 + r15], al
        add r15d, 1
        test al, 0x08               // REPEAT_FLAG
        jz .flg_lp
        movzx ecx, byte [r13]
        add r13, 1
    .flg_rep:
        test ecx, ecx
        jz .flg_lp
        cmp r15d, ebx
        jae .flg_done
        mov [r14 + r15], al
        add r15d, 1
        sub ecx, 1
        jmp .flg_rep
    .flg_done:

        // Decode xCoordinates (delta-encoded) -> scale to 1/256-px into pts_x[]
        mov r12, [rdi + TtfFont.cache]
        add r12, TTF_OFF_PTS_X
        xor r15d, r15d
        mov r8d, [rsp + frame.dx_fu]    // running x in font units
    .x_lp:
        cmp r15d, ebx
        jae .x_done
        movzx eax, byte [r14 + r15]
        test al, 0x02               // X_SHORT_VECTOR
        jz .x_long
        movzx ecx, byte [r13]
        add r13, 1
        test al, 0x10               // positive?
        jnz .x_add
        neg ecx
        jmp .x_add
    .x_long:
        test al, 0x10               // same as previous?
        jnz .x_store
        movzx ecx, word [r13]
        rol cx, 8
        movsx ecx, cx
        add r13, 2
    .x_add:
        add r8d, ecx
    .x_store:
        // sx = (x * gw * 256) / adv_w
        mov eax, r8d
        imul eax, [rsp + frame.gw]
        shl eax, 8
        mov edx, eax
        sar edx, 31
        mov ecx, [rsp + frame.adv_w]
        idiv ecx
        mov [r12 + r15 * 4], eax
        add r15d, 1
        jmp .x_lp
    .x_done:

        // Decode yCoordinates (delta-encoded) -> scale to 1/4-px sub-scanlines into pts_y[]
        mov r12, [rdi + TtfFont.cache]
        add r12, TTF_OFF_PTS_Y
        xor r15d, r15d
        mov r8d, [rsp + frame.dy_fu]    // running y in font units
        mov r9d, [rdi + TtfFont.ascent]
    .y_lp:
        cmp r15d, ebx
        jae .y_done
        movzx eax, byte [r14 + r15]
        test al, 0x04               // Y_SHORT_VECTOR
        jz .y_long
        movzx ecx, byte [r13]
        add r13, 1
        test al, 0x20               // positive?
        jnz .y_add
        neg ecx
        jmp .y_add
    .y_long:
        test al, 0x20               // same as previous?
        jnz .y_store
        movzx ecx, word [r13]
        rol cx, 8
        movsx ecx, cx
        add r13, 2
    .y_add:
        add r8d, ecx
    .y_store:
        // sy = ((ascent - y) * gh * 4) / em_h
        mov eax, r9d
        sub eax, r8d
        imul eax, [rsp + frame.gh]
        shl eax, 2
        mov edx, eax
        sar edx, 31
        mov ecx, [rsp + frame.em_h]
        idiv ecx
        mov [r12 + r15 * 4], eax
        add r15d, 1
        jmp .y_lp
    .y_done:

        // Walk each contour and emit line / quadratic Bezier edges
        mov rdi, [rsp + frame.font]
        mov r12, [rdi + TtfFont.cache]  // cache base
        mov dword [rsp + frame.c_start], 0
        mov dword [rsp + frame.c_idx], 0

    .cont_lp:
        mov eax, [rsp + frame.c_idx]
        cmp eax, [rsp + frame.ncont]
        jae .done
        movzx ecx, word [r12 + TTF_OFF_END_PTS + rax * 2]
        mov [rsp + frame.c_end], ecx
        mov edx, [rsp + frame.c_start]
        cmp edx, ecx
        jg .cont_next

        // Determine starting on-curve point (st_x, st_y) for contour [c_start..c_end]
        // Check if first point is on-curve
        movzx eax, byte [r12 + TTF_OFF_PTS_FLG + rdx]
        test al, 1
        jnz .start_first_on
        // First point is off-curve; check last point
        movzx eax, byte [r12 + TTF_OFF_PTS_FLG + rcx]
        test al, 1
        jnz .start_last_on
        // Both first and last are off-curve -> start at midpoint(last, first)
        mov eax, [r12 + TTF_OFF_PTS_X + rcx * 4]
        add eax, [r12 + TTF_OFF_PTS_X + rdx * 4]
        sar eax, 1
        mov [rsp + frame.st_x], eax
        mov eax, [r12 + TTF_OFF_PTS_Y + rcx * 4]
        add eax, [r12 + TTF_OFF_PTS_Y + rdx * 4]
        sar eax, 1
        mov [rsp + frame.st_y], eax
        mov r15d, edx               // iterate from c_start..c_end
        jmp .start_ready

    .start_last_on:
        mov eax, [r12 + TTF_OFF_PTS_X + rcx * 4]
        mov [rsp + frame.st_x], eax
        mov eax, [r12 + TTF_OFF_PTS_Y + rcx * 4]
        mov [rsp + frame.st_y], eax
        mov r15d, edx               // iterate from c_start..c_end-1 (close to last)
        jmp .start_ready

    .start_first_on:
        mov eax, [r12 + TTF_OFF_PTS_X + rdx * 4]
        mov [rsp + frame.st_x], eax
        mov eax, [r12 + TTF_OFF_PTS_Y + rdx * 4]
        mov [rsp + frame.st_y], eax
        lea r15d, [edx + 1]         // iterate from c_start+1..c_end

    .start_ready:
        mov eax, [rsp + frame.st_x]
        mov [rsp + frame.cur_x], eax
        mov eax, [rsp + frame.st_y]
        mov [rsp + frame.cur_y], eax
        mov dword [rsp + frame.has_off], 0

    .pt_lp:
        cmp r15d, [rsp + frame.c_end]
        jg .pt_close
        mov r13d, [r12 + TTF_OFF_PTS_X + r15 * 4]
        mov r14d, [r12 + TTF_OFF_PTS_Y + r15 * 4]
        movzx eax, byte [r12 + TTF_OFF_PTS_FLG + r15]
        test al, 1
        jnz .pt_on

        // Off-curve point
        cmp dword [rsp + frame.has_off], 0
        je .pt_set_off
        // Consecutive off-curve -> implied on-curve midpoint
        mov ebx, [rsp + frame.off_x]
        add ebx, r13d
        sar ebx, 1                  // mid_x
        mov eax, [rsp + frame.off_y]
        add eax, r14d
        sar eax, 1                  // mid_y
        mov r9d, eax
        shl r9, 32
        mov eax, ebx
        or r9, rax
        mov rdi, [rsp + frame.font]
        mov esi, [rsp + frame.cur_x]
        mov edx, [rsp + frame.cur_y]
        mov ecx, [rsp + frame.off_x]
        mov r8d, [rsp + frame.off_y]
        call ttf_add_quad
        mov [rsp + frame.cur_x], ebx
        mov eax, [rsp + frame.off_y]
        add eax, r14d
        sar eax, 1
        mov [rsp + frame.cur_y], eax
    .pt_set_off:
        mov [rsp + frame.off_x], r13d
        mov [rsp + frame.off_y], r14d
        mov dword [rsp + frame.has_off], 1
        jmp .pt_nxt

    .pt_on:
        cmp dword [rsp + frame.has_off], 0
        je .pt_line
        // Emit quad cur -> off -> (r13d, r14d)
        mov r9d, r14d
        shl r9, 32
        mov eax, r13d
        or r9, rax
        mov rdi, [rsp + frame.font]
        mov esi, [rsp + frame.cur_x]
        mov edx, [rsp + frame.cur_y]
        mov ecx, [rsp + frame.off_x]
        mov r8d, [rsp + frame.off_y]
        call ttf_add_quad
        mov dword [rsp + frame.has_off], 0
        jmp .pt_adv
    .pt_line:
        mov rdi, [rsp + frame.font]
        mov esi, [rsp + frame.cur_x]
        mov edx, [rsp + frame.cur_y]
        mov ecx, r13d
        mov r8d, r14d
        call ttf_add_edge
    .pt_adv:
        mov [rsp + frame.cur_x], r13d
        mov [rsp + frame.cur_y], r14d
    .pt_nxt:
        add r15d, 1
        jmp .pt_lp

    .pt_close:
        // Close contour back to (st_x, st_y)
        cmp dword [rsp + frame.has_off], 0
        je .close_line
        mov r9d, [rsp + frame.st_y]
        shl r9, 32
        mov eax, [rsp + frame.st_x]
        or r9, rax
        mov rdi, [rsp + frame.font]
        mov esi, [rsp + frame.cur_x]
        mov edx, [rsp + frame.cur_y]
        mov ecx, [rsp + frame.off_x]
        mov r8d, [rsp + frame.off_y]
        call ttf_add_quad
        jmp .cont_next
    .close_line:
        mov rdi, [rsp + frame.font]
        mov esi, [rsp + frame.cur_x]
        mov edx, [rsp + frame.cur_y]
        mov ecx, [rsp + frame.st_x]
        mov r8d, [rsp + frame.st_y]
        call ttf_add_edge

    .cont_next:
        mov eax, [rsp + frame.c_end]
        add eax, 1
        mov [rsp + frame.c_start], eax
        add dword [rsp + frame.c_idx], 1
        jmp .cont_lp

    .done:
    end
    ret

// ============================================================================
// ttf_scanline_fill(rdi=TtfFont*, rsi=alpha_buf, edx=gw, ecx=gh)
// 4x vertical supersampled analytic scanline rasterizer (nonzero winding rule).
// Accumulates 0..64 coverage per sub-scanline into alpha_buf[0..gw*gh-1], clamped to 255.
// ============================================================================
ttf_scanline_fill:
    frame save rbx, r12, r13, r14, r15, locals(edges: u64, xings: u64, alpha: u64, ecnt: i32, gw: i32, gh: i32, max_sy: i32, sy: i32, xcnt: i32, pad0: i32), align 16
        mov eax, [rdi + TtfFont.edge_cnt]
        test eax, eax
        jz .done
        mov [rsp + frame.ecnt], eax
        mov r8, [rdi + TtfFont.cache]
        lea r9, [r8 + TTF_OFF_EDGES]
        mov [rsp + frame.edges], r9
        lea r9, [r8 + TTF_OFF_XINGS]
        mov [rsp + frame.xings], r9
        mov [rsp + frame.alpha], rsi
        mov [rsp + frame.gw], edx
        mov [rsp + frame.gh], ecx
        shl ecx, 2
        mov [rsp + frame.max_sy], ecx
        mov dword [rsp + frame.sy], 0

    .sy_lp:
        mov r12d, [rsp + frame.sy]
        cmp r12d, [rsp + frame.max_sy]
        jae .done

        // Collect all edges crossing sub-scanline r12d (y_min <= sy < y_max)
        mov rbx, [rsp + frame.edges]
        mov r13, [rsp + frame.xings]
        xor r14d, r14d              // xcnt = 0
        xor r15d, r15d              // edge idx = 0
    .e_lp:
        cmp r15d, [rsp + frame.ecnt]
        jae .e_done
        mov eax, [rbx + TtfEdge.y0]
        mov ecx, [rbx + TtfEdge.y1]
        mov r8d, [rbx + TtfEdge.x0]
        mov r9d, [rbx + TtfEdge.x1]
        mov r10d, 1                 // dir = +1 (downward)
        cmp eax, ecx
        jl .e_ord
        mov edx, eax
        mov eax, ecx
        mov ecx, edx
        mov edx, r8d
        mov r8d, r9d
        mov r9d, edx
        mov r10d, -1                // dir = -1 (upward)
    .e_ord:
        cmp r12d, eax
        jl .e_nxt
        cmp r12d, ecx
        jge .e_nxt
        // x_int = r8d + ((r9d - r8d) * (sy - y0)) / (y1 - y0)
        mov r11d, ecx
        sub r11d, eax               // dy > 0
        mov eax, r12d
        sub eax, [rbx + TtfEdge.y0]
        // Use ordered y0: re-derive dy_cur = sy - y_min
        mov edi, [rbx + TtfEdge.y0]
        mov esi, [rbx + TtfEdge.y1]
        cmp edi, esi
        jl .e_ymin_ok
        mov edi, esi
    .e_ymin_ok:
        mov eax, r12d
        sub eax, edi
        sub r9d, r8d                // dx
        imul eax, r9d
        mov edx, eax
        sar edx, 31
        idiv r11d
        add eax, r8d                // x_int (1/256-px)

        cmp r14d, TTF_MAX_XINGS
        jae .e_nxt
        mov [r13 + r14 * 8], eax
        mov [r13 + r14 * 8 + 4], r10d
        add r14d, 1
    .e_nxt:
        add rbx, TtfEdge.SIZE
        add r15d, 1
        jmp .e_lp

    .e_done:
        cmp r14d, 2
        jl .sy_next
        mov [rsp + frame.xcnt], r14d

        // Insertion sort xings[0..xcnt-1] by x_int (signed i32)
        mov ecx, 1
    .sort_i:
        cmp ecx, r14d
        jae .sort_done
        mov eax, [r13 + rcx * 8]
        mov edx, [r13 + rcx * 8 + 4]
        mov r8d, ecx
        sub r8, 1
    .sort_j:
        test r8, r8
        js .sort_ins
        cmp [r13 + r8 * 8], eax
        jle .sort_ins
        mov r9d, [r13 + r8 * 8]
        mov r10d, [r13 + r8 * 8 + 4]
        mov [r13 + r8 * 8 + 8], r9d
        mov [r13 + r8 * 8 + 12], r10d
        sub r8, 1
        jmp .sort_j
    .sort_ins:
        mov [r13 + r8 * 8 + 8], eax
        mov [r13 + r8 * 8 + 12], edx
        add ecx, 1
        jmp .sort_i
    .sort_done:

        // Row pointer in alpha_buf: py = sy >> 2
        mov eax, r12d
        shr eax, 2
        imul eax, [rsp + frame.gw]
        mov rbx, [rsp + frame.alpha]
        add rbx, rax                // alpha row ptr

        // Walk sorted crossings with nonzero winding rule
        xor r15d, r15d              // winding = 0
        xor ecx, ecx                // idx = 0
        mov r11d, [rsp + frame.gw]
        shl r11d, 8                 // max_x_fp8 = gw * 256
    .w_lp:
        lea eax, [ecx + 1]
        cmp eax, r14d
        jae .sy_next
        add r15d, [r13 + rcx * 8 + 4]
        test r15d, r15d
        jz .w_nxt

        // Filled span [xa, xb] in 1/256-px
        mov r8d, [r13 + rcx * 8]
        mov r9d, [r13 + rcx * 8 + 8]
        test r8d, r8d
        jns .xa_lo_ok
        xor r8d, r8d
    .xa_lo_ok:
        cmp r9d, r11d
        jle .xb_hi_ok
        mov r9d, r11d
    .xb_hi_ok:
        cmp r8d, r9d
        jge .w_nxt

        // Rasterize span [r8d, r9d] into pixels [px0..px1]
        mov eax, r8d
        shr eax, 8                  // px0
        lea edx, [r9d - 1]
        shr edx, 8                  // px1
    .px_lp:
        cmp eax, edx
        jg .w_nxt
        mov edi, eax
        shl edi, 8                  // px_lo = px * 256
        lea esi, [edi + 256]        // px_hi = (px+1) * 256
        cmp edi, r8d
        jge .p_lo_ok
        mov edi, r8d
    .p_lo_ok:
        cmp esi, r9d
        jle .p_hi_ok
        mov esi, r9d
    .p_hi_ok:
        sub esi, edi                // overlap in 0..256
        add esi, 2
        shr esi, 2                  // coverage in 0..64
        movzx r10d, byte [rbx + rax]
        add r10d, esi
        cmp r10d, 255
        jbe .cov_ok
        mov r10d, 255
    .cov_ok:
        mov [rbx + rax], r10b
        add eax, 1
        jmp .px_lp

    .w_nxt:
        add ecx, 1
        jmp .w_lp

    .sy_next:
        add dword [rsp + frame.sy], 1
        jmp .sy_lp

    .done:
    end
    ret

// ============================================================================
// ttf_draw_tofu(rdi=alpha_buf, esi=gw, edx=gh)
// Renders a crisp hollow rectangle (missing-glyph tofu box) into alpha_buf.
// ============================================================================
ttf_draw_tofu:
    push rbx
    // Inset: x0 = 1, x1 = gw - 2, y0 = 2, y1 = gh - 3
    cmp esi, 4
    jb .done
    cmp edx, 6
    jb .done
    mov r8d, 1                      // x0
    lea r9d, [esi - 2]              // x1
    mov r10d, 2                     // y0
    lea r11d, [edx - 3]             // y1
    xor ecx, ecx                    // y
.y_lp:
    cmp ecx, edx
    jae .done
    cmp ecx, r10d
    jb .y_nxt
    cmp ecx, r11d
    ja .y_nxt
    mov eax, ecx
    imul eax, esi
    lea rbx, [rdi + rax]
    cmp ecx, r10d
    je .hline
    cmp ecx, r11d
    je .hline
    // Side walls
    mov byte [rbx + r8], 220
    mov byte [rbx + r9], 220
    jmp .y_nxt
.hline:
    mov eax, r8d
.h_lp:
    cmp eax, r9d
    ja .y_nxt
    mov byte [rbx + rax], 220
    add eax, 1
    jmp .h_lp
.y_nxt:
    add ecx, 1
    jmp .y_lp
.done:
    pop rbx
    ret

// ============================================================================
// ttf_get_glyph(rdi=TtfFont*, esi=codepoint, edx=phys_gw, ecx=phys_gh) -> rax=TtfCacheEntry*
// Looks up glyph in 512-slot cache; on miss, rasterizes from TTF (or draws tofu box).
// ============================================================================
ttf_get_glyph:
    frame save rbx, r12, r13, r14, r15, locals(font: u64, entry: u64, cp: u32, gw: u32, gh: u32, key_wh: u32, comp_cnt: u32, pad0: u32), align 16
        cmp edx, 1
        jae .gw_lo
        mov edx, 1
    .gw_lo:
        cmp edx, TTF_MAX_GW
        jbe .gw_hi
        mov edx, TTF_MAX_GW
    .gw_hi:
        cmp ecx, 1
        jae .gh_lo
        mov ecx, 1
    .gh_lo:
        cmp ecx, TTF_MAX_GH
        jbe .gh_hi
        mov ecx, TTF_MAX_GH
    .gh_hi:

        // Compute cache key & slot index
        mov r8d, ecx
        shl r8d, 16
        or r8d, edx                 // key_wh = gw | (gh << 16)
        mov eax, esi
        imul eax, 2654435761
        mov r9d, edx
        shl r9d, 5
        xor eax, r9d
        mov r9d, ecx
        shl r9d, 11
        xor eax, r9d
        and eax, TTF_CACHE_SLOTS - 1
        imul rax, TtfCacheEntry.SIZE
        add rax, [rdi + TtfFont.cache]

        // Fast path: cache hit!
        cmp [rax + TtfCacheEntry.key_cp], esi
        jne .miss
        cmp [rax + TtfCacheEntry.key_wh], r8d
        jne .miss
        cmp dword [rax + TtfCacheEntry.valid], 0
        jne .ret

    .miss:
        mov [rsp + frame.font], rdi
        mov [rsp + frame.entry], rax
        mov [rsp + frame.cp], esi
        mov [rsp + frame.gw], edx
        mov [rsp + frame.gh], ecx
        mov [rsp + frame.key_wh], r8d

        // Initialize cache slot & clear alpha buffer
        mov [rax + TtfCacheEntry.key_cp], esi
        mov [rax + TtfCacheEntry.key_wh], r8d
        mov [rax + TtfCacheEntry.gw], dx
        mov [rax + TtfCacheEntry.gh], cx
        mov dword [rax + TtfCacheEntry.valid], 1
        mov r12, rax
        lea rdi, [r12 + TtfCacheEntry.alpha]
        mov eax, edx
        imul eax, ecx
        xor r9d, r9d
    .clr_lp:
        cmp r9d, eax
        jae .clr_done
        mov byte [rdi + r9], 0
        add r9d, 1
        jmp .clr_lp
    .clr_done:

        // Space (U+0020) and NBSP (U+00A0) are blank
        mov esi, [rsp + frame.cp]
        cmp esi, 0x20
        je .ret_entry
        cmp esi, 0xA0
        je .ret_entry

        // Lookup glyph ID via cmap
        mov rdi, [rsp + frame.font]
        call ttf_cmap_lookup
        test eax, eax
        jz .do_tofu

        // Locate glyph in glyf via loca
        mov rbx, [rsp + frame.font]
        mov r13, [rbx + TtfFont.data]
        mov r10d, [rbx + TtfFont.loca_off]
        add r10, r13                // loca_ptr
        cmp dword [rbx + TtfFont.loca_fmt], 0
        jne .loca32
        movzx r8d, word [r10 + rax * 2]
        rol r8w, 8
        shl r8d, 1
        movzx r9d, word [r10 + rax * 2 + 2]
        rol r9w, 8
        shl r9d, 1
        jmp .loca_ok
    .loca32:
        mov r8d, [r10 + rax * 4]
        bswap r8d
        mov r9d, [r10 + rax * 4 + 4]
        bswap r9d
    .loca_ok:
        cmp r8d, r9d
        jae .ret_entry              // empty glyph
        cmp r9d, [rbx + TtfFont.glyf_len]
        ja .do_tofu
        mov eax, [rbx + TtfFont.glyf_off]
        add r8d, eax
        lea r14, [r13 + r8]         // glyph ptr in glyf

        mov dword [rbx + TtfFont.edge_cnt], 0
        movzx eax, word [r14]
        rol ax, 8
        movsx eax, ax
        test eax, eax
        js .compound
        jz .ret_entry

        // Simple glyph
        mov rdi, rbx
        mov rsi, r14
        mov edx, [rsp + frame.gw]
        mov ecx, [rsp + frame.gh]
        xor r8d, r8d
        xor r9d, r9d
        call ttf_extract_simple
        jmp .rasterize

    .compound:
        // Compound glyph: iterate up to 8 components (supports accented Latin-1 / Latin Extended)
        lea r15, [r14 + 10]
        mov dword [rsp + frame.comp_cnt], 0
    .comp_lp:
        cmp dword [rsp + frame.comp_cnt], 8
        jae .rasterize
        movzx r12d, word [r15]      // flags
        rol r12w, 8
        movzx eax, word [r15 + 2]   // comp_gid
        rol ax, 8
        add r15, 4

        xor r8d, r8d                // dx_fu
        xor r9d, r9d                // dy_fu
        test r12d, 0x0001           // ARG_1_AND_2_ARE_WORDS
        jz .c_bytes
        movzx r8d, word [r15]
        rol r8w, 8
        movsx r8d, r8w
        movzx r9d, word [r15 + 2]
        rol r9w, 8
        movsx r9d, r9w
        add r15, 4
        jmp .c_args_ok
    .c_bytes:
        movsx r8d, byte [r15]
        movsx r9d, byte [r15 + 1]
        add r15, 2
    .c_args_ok:
        test r12d, 0x0002           // ARGS_ARE_XY_VALUES
        jnz .c_xy_ok
        xor r8d, r8d
        xor r9d, r9d
    .c_xy_ok:
        // Skip optional transform matrix words
        test r12d, 0x0008           // WE_HAVE_A_SCALE
        jz .c_chk_xysc
        add r15, 2
        jmp .c_do_comp
    .c_chk_xysc:
        test r12d, 0x0040           // WE_HAVE_AN_X_AND_Y_SCALE
        jz .c_chk_2x2
        add r15, 4
        jmp .c_do_comp
    .c_chk_2x2:
        test r12d, 0x0080           // WE_HAVE_A_TWO_BY_TWO
        jz .c_do_comp
        add r15, 8

    .c_do_comp:
        cmp eax, [rbx + TtfFont.num_glyphs]
        jae .c_next
        mov r10d, [rbx + TtfFont.loca_off]
        add r10, r13                // loca_ptr
        cmp dword [rbx + TtfFont.loca_fmt], 0
        jne .c_loca32
        movzx ecx, word [r10 + rax * 2]
        rol cx, 8
        shl ecx, 1
        movzx edx, word [r10 + rax * 2 + 2]
        rol dx, 8
        shl edx, 1
        jmp .c_loca_ok
    .c_loca32:
        mov ecx, [r10 + rax * 4]
        bswap ecx
        mov edx, [r10 + rax * 4 + 4]
        bswap edx
    .c_loca_ok:
        cmp ecx, edx
        jae .c_next
        cmp edx, [rbx + TtfFont.glyf_len]
        ja .c_next
        add ecx, [rbx + TtfFont.glyf_off]
        lea rsi, [r13 + rcx]
        // Only extract simple sub-glyphs
        movzx eax, word [rsi]
        rol ax, 8
        movsx eax, ax
        cmp eax, 1
        jl .c_next
        mov rdi, rbx
        mov edx, [rsp + frame.gw]
        mov ecx, [rsp + frame.gh]
        call ttf_extract_simple
    .c_next:
        add dword [rsp + frame.comp_cnt], 1
        test r12d, 0x0020           // MORE_COMPONENTS
        jnz .comp_lp

    .rasterize:
        mov rdi, [rsp + frame.font]
        mov rax, [rsp + frame.entry]
        lea rsi, [rax + TtfCacheEntry.alpha]
        mov edx, [rsp + frame.gw]
        mov ecx, [rsp + frame.gh]
        call ttf_scanline_fill
        jmp .ret_entry

    .do_tofu:
        mov rax, [rsp + frame.entry]
        lea rdi, [rax + TtfCacheEntry.alpha]
        mov esi, [rsp + frame.gw]
        mov edx, [rsp + frame.gh]
        call ttf_draw_tofu

    .ret_entry:
        mov rax, [rsp + frame.entry]
    .ret:
    end
    ret
end
