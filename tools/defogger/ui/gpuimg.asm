// tools/defogger/ui/gpuimg.asm — Layer 1: Freestanding GPU Surface Decoder, Pixel Inspector & Diff Engine
// Decodes linear and AMD RDNA2 (GFX10.3) swizzled surfaces for RGBA8, BGRA8, R16G16B16A16F,
// R32F, D32F, and R10G10B10A2.
//
// RDNA2 swizzle bit equations derived from Mesa AMD addrlib:
//   - src/amd/addrlib/src/gfx10/gfx10SwizzlePattern.h (NIBBLE01, NIBBLE2, NIBBLE3, PATINFO)
//   - src/amd/addrlib/src/gfx10/gfx10addrlib.cpp (GetBlock256Size, ComputeSurfaceAddrFromCoordMacroTiled)
//   - src/amd/common/ac_surface.c (GFX10.3 swizzle mode selection)
//
// DCC-compressed surfaces are explicitly marked GPUIMG_ST_DCC_UNAVAIL (never fabricated).
// Zero OS calls, zero global mutable state, 0 bytes emitted on import.
// All routines carry machine-checked contracts (`kyogre advise --abi sysv_x64 --contracts`).

if_arch x86_64
bits 64

// ---- Surface Pixel Formats ----
GPUIMG_FMT_RGBA8        = 0         // 4 Bpp R8G8B8A8_UNORM
GPUIMG_FMT_BGRA8        = 1         // 4 Bpp B8G8R8A8_UNORM
GPUIMG_FMT_RGBA16F      = 2         // 8 Bpp R16G16B16A16_SFLOAT
GPUIMG_FMT_R32F         = 3         // 4 Bpp R32_SFLOAT
GPUIMG_FMT_D32F         = 4         // 4 Bpp D32_SFLOAT
GPUIMG_FMT_R10G10B10A2  = 5         // 4 Bpp R10G10B10A2_UNORM
GPUIMG_FMT_COUNT        = 6

// ---- AMD GFX10.3 Swizzle Modes (matches CB_COLOR*_ATTRIB3.COLOR_SW_MODE / DB_Z_INFO.SW_MODE) ----
GPUIMG_SW_LINEAR        = 0         // ADDR_SW_LINEAR
GPUIMG_SW_256B_S        = 1         // ADDR_SW_256B_S (8x8 @ 4Bpp, 8x4 @ 8Bpp)
GPUIMG_SW_256B_D        = 2         // ADDR_SW_256B_D (8x8 @ 4Bpp, 8x4 @ 8Bpp)
GPUIMG_SW_64KB_Z        = 8         // ADDR_SW_64KB_Z (128x128 @ 4Bpp, 128x64 @ 8Bpp; Morton Z-order)
GPUIMG_SW_64KB_S        = 9         // ADDR_SW_64KB_S (128x128 @ 4Bpp, 128x64 @ 8Bpp)
GPUIMG_SW_64KB_D        = 10        // ADDR_SW_64KB_D (128x128 @ 4Bpp, 128x64 @ 8Bpp)
GPUIMG_SW_64KB_Z_X      = 24        // ADDR_SW_64KB_Z_X (128x128 @ 4Bpp + optional pipe_xor)

// ---- Status & Evidence Codes ----
GPUIMG_ST_OK            = 0
GPUIMG_ST_DCC_UNAVAIL   = 1         // DCC-compressed surface: decode unavailable
GPUIMG_ST_OOB           = 2         // coordinate or buffer out of bounds
GPUIMG_ST_UNSUP_SW      = 3         // unsupported swizzle mode
GPUIMG_ST_BAD_ARGS      = 4

GPUIMG_EV_UNAVAIL       = 0
GPUIMG_EV_EXACT         = 1
GPUIMG_EV_INFERRED      = 2

// ---- Surface Descriptor (48 bytes) ----
struct GpuImgDesc
    data_ptr:     u64           // +0  pointer to surface bytes
    data_len:     u64           // +8  byte length of buffer
    width:        u32           // +16 pixels
    height:       u32           // +20 pixels
    pitch_bytes:  u32           // +24 linear row pitch in bytes (0 => width * bpp)
    format:       u32           // +28 GPUIMG_FMT_*
    sw_mode:      u32           // +32 GPUIMG_SW_*
    dcc_en:       u32           // +36 1 if DCC compressed
    pipe_xor:     u32           // +40 optional pipe XOR bits for _X modes (0 if none)
    _pad0:        u32           // +44
end
assert GpuImgDesc.SIZE == 48

// ---- Inspected Pixel Value (32 bytes) ----
struct GpuPixelVal
    xrgb:         u32           // +0  display XRGB8888 (0x00RRGGBB)
    r8:           u8            // +4
    g8:           u8            // +5
    b8:           u8            // +6
    a8:           u8            // +7
    raw_lo:       u32           // +8  first 32 bits of raw texel
    raw_hi:       u32           // +12 second 32 bits (for 8 Bpp formats)
    status:       u32           // +16 GPUIMG_ST_*
    last_draw_id: i32           // +20 -1 if unavailable, >=0 draw index
    last_draw_ev: u32           // +24 GPUIMG_EV_*
    _pad0:        u32           // +28
end
assert GpuPixelVal.SIZE == 32

// ---- Surface Diff Summary (32 bytes) ----
struct GpuImgDiffStats
    total_pixels:  u32          // +0
    diff_pixels:   u32          // +4
    max_chan_diff: u32          // +8
    first_diff_x:  u32          // +12
    first_diff_y:  u32          // +16
    status:        u32          // +20
    _pad0:         u64          // +24
end
assert GpuImgDiffStats.SIZE == 32

// ============================================================================
// Machine-Checkable Contracts (x86-64 SysV AMD64)
// ============================================================================

contract gpuimg_bpp
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract gpuimg_addr
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, r8..r11, flags
    stack_max 0
    stack_net 0
end

contract gpuimg_f32_to_u8
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, flags
    stack_max 0
    stack_net 0
end

contract gpuimg_f16_to_u8
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rdi, flags
    stack_max 16
    stack_net 0
end

contract gpuimg_read_pixel
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end

contract gpuimg_decode_xrgb
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 176
    stack_net 0
end

contract gpuimg_diff_surfaces
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 224
    stack_net 0
end

contract gpuimg_find_last_writer
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 208
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// gpuimg_bpp(edi=format) -> eax=bytes per pixel (4 or 8)
gpuimg_bpp:
    cmp edi, GPUIMG_FMT_RGBA16F
    je .bpp8
    mov eax, 4
    ret
.bpp8:
    mov eax, 8
    ret

// gpuimg_addr(rdi=GpuImgDesc*, esi=x, edx=y) -> rax=byte offset, or -1 if OOB / unsupported swizzle
// Implements exact Mesa GFX10.3 addrlib 2D equations:
//   SW_LINEAR:    y * pitch + x * bpp
//   SW_256B_S/D:  4Bpp 8x8 tile NIBBLE01[2] = [0,0, X0, X1, Y0, Y1, Y2, X2]
//                 8Bpp 8x4 tile NIBBLE01[3] (S) = [0,0,0, X0, Y0, Y1, X1, X2]
//                 8Bpp 8x4 tile NIBBLE01[7] (D) = [0,0,0, X0, Y0, X1, X2, Y1]
//   SW_64KB_Z:    4Bpp 128x128 Morton Z: bits 2..15 = X0,Y0,X1,Y1,X2,Y2,X3,Y3,X4,Y4,X5,Y5,X6,Y6
//                 8Bpp 128x64  Morton Z: bits 3..15 = X0,Y0,X1,Y1,X2,Y2,X3,Y3,X4,Y4,X5,Y5,X6
//   SW_64KB_S/D:  4Bpp 128x128: NIBBLE01[2] + NIBBLE2[3] (Y3,X3,Y4,X4) + (Y5,X5,Y6,X6)
//                 8Bpp 128x64:  NIBBLE01[3/7] + NIBBLE2[4] (Y2,X3,Y3,X4) + (Y4,X5,Y5,X6)
//   SW_64KB_Z_X:  SW_64KB_Z ^ ((pipe_xor & 0xff) << 8)
gpuimg_addr:
    test rdi, rdi
    jz .addr_fail
    cmp esi, dword [rdi + GpuImgDesc.width]
    jae .addr_fail
    cmp edx, dword [rdi + GpuImgDesc.height]
    jae .addr_fail

    // Determine bpp (4 or 8) in r8d
    mov r8d, 4
    cmp dword [rdi + GpuImgDesc.format], GPUIMG_FMT_RGBA16F
    jne .a_bpp_ok
    mov r8d, 8
.a_bpp_ok:
    mov ecx, dword [rdi + GpuImgDesc.sw_mode]
    test ecx, ecx
    jz .a_linear
    cmp ecx, GPUIMG_SW_256B_S
    je .a_256
    cmp ecx, GPUIMG_SW_256B_D
    je .a_256
    cmp ecx, GPUIMG_SW_64KB_Z
    je .a_64k_z
    cmp ecx, GPUIMG_SW_64KB_Z_X
    je .a_64k_z
    cmp ecx, GPUIMG_SW_64KB_S
    je .a_64k_sd
    cmp ecx, GPUIMG_SW_64KB_D
    je .a_64k_sd
.addr_fail:
    mov rax, -1
    ret

.a_linear:
    mov eax, dword [rdi + GpuImgDesc.pitch_bytes]
    test eax, eax
    jnz .a_lin_p
    mov eax, dword [rdi + GpuImgDesc.width]
    imul eax, r8d
.a_lin_p:
    mov r9d, edx
    imul r9, rax
    mov eax, esi
    imul rax, r8
    add rax, r9
    jmp .a_bounds

.a_256:
    cmp r8d, 8
    je .a_256_8bpp
    // 4 Bpp 8x8 tile (256 B): tile_cols = (w + 7) >> 3
    mov r9d, dword [rdi + GpuImgDesc.width]
    add r9d, 7
    shr r9d, 3
    mov r10d, edx
    shr r10d, 3
    imul r10, r9
    mov r11d, esi
    shr r11d, 3
    add r10, r11
    shl r10, 8                      // tile_idx * 256
    // in-tile NIBBLE01[2]: [0,0, X0, X1, Y0, Y1, Y2, X2]
    mov eax, esi
    and eax, 3
    shl eax, 2                      // X0, X1 -> bits 2..3
    mov r9d, edx
    and r9d, 7
    shl r9d, 4                      // Y0..Y2 -> bits 4..6
    or eax, r9d
    mov r9d, esi
    and r9d, 4
    shl r9d, 5                      // X2 -> bit 7
    or eax, r9d
    add rax, r10
    jmp .a_bounds

.a_256_8bpp:
    // 8 Bpp 8x4 tile (256 B): tile_cols = (w + 7) >> 3
    mov r9d, dword [rdi + GpuImgDesc.width]
    add r9d, 7
    shr r9d, 3
    mov r10d, edx
    shr r10d, 2
    imul r10, r9
    mov r11d, esi
    shr r11d, 3
    add r10, r11
    shl r10, 8
    cmp ecx, GPUIMG_SW_256B_D
    je .a_256_8d
    // S: NIBBLE01[3] = [0,0,0, X0, Y0, Y1, X1, X2]
    mov eax, esi
    and eax, 1
    shl eax, 3                      // X0 -> bit 3
    mov r9d, edx
    and r9d, 3
    shl r9d, 4                      // Y0,Y1 -> bits 4..5
    or eax, r9d
    mov r9d, esi
    and r9d, 6
    shl r9d, 5                      // X1,X2 -> bits 6..7
    or eax, r9d
    add rax, r10
    jmp .a_bounds
.a_256_8d:
    // D: NIBBLE01[7] = [0,0,0, X0, Y0, X1, X2, Y1]
    mov eax, esi
    and eax, 1
    shl eax, 3                      // X0 -> bit 3
    mov r9d, edx
    and r9d, 1
    shl r9d, 4                      // Y0 -> bit 4
    or eax, r9d
    mov r9d, esi
    and r9d, 6
    shl r9d, 4                      // X1,X2 -> bits 5..6
    or eax, r9d
    mov r9d, edx
    and r9d, 2
    shl r9d, 6                      // Y1 -> bit 7
    or eax, r9d
    add rax, r10
    jmp .a_bounds

.a_64k_z:
    cmp r8d, 8
    je .a_64k_z8
    // 4 Bpp 128x128 macrotile (65536 B): Morton interleave X[6:0] at even bits, Y[6:0] at odd bits, << 2
    mov r9d, dword [rdi + GpuImgDesc.width]
    add r9d, 127
    shr r9d, 7
    mov r10d, edx
    shr r10d, 7
    imul r10, r9
    mov r11d, esi
    shr r11d, 7
    add r10, r11
    shl r10, 16                     // macrotile_idx * 65536

    // Spread 7 bits of (x & 127) and (y & 127) via Morton bit-interleaving
    xor eax, eax
    xor r9d, r9d                    // bit i = 0..6
.mz4_lp:
    mov r11d, esi
    mov ecx, r9d
    shr r11d, cl
    and r11d, 1
    lea ecx, [r9d*2 + 2]            // bit 2*i + 2
    shl r11d, cl
    or eax, r11d

    mov r11d, edx
    mov ecx, r9d
    shr r11d, cl
    and r11d, 1
    lea ecx, [r9d*2 + 3]            // bit 2*i + 3
    shl r11d, cl
    or eax, r11d

    inc r9d
    cmp r9d, 7
    jb .mz4_lp

    // Optional pipe_xor for SW_64KB_Z_X (bits 8..15)
    cmp dword [rdi + GpuImgDesc.sw_mode], GPUIMG_SW_64KB_Z_X
    jne .mz4_nox
    mov r9d, dword [rdi + GpuImgDesc.pipe_xor]
    and r9d, 0xff
    shl r9d, 8
    xor eax, r9d
.mz4_nox:
    add rax, r10
    jmp .a_bounds

.a_64k_z8:
    // 8 Bpp 128x64 macrotile (65536 B): bits 3..15 = X0,Y0,X1,Y1,X2,Y2,X3,Y3,X4,Y4,X5,Y5,X6
    mov r9d, dword [rdi + GpuImgDesc.width]
    add r9d, 127
    shr r9d, 7
    mov r10d, edx
    shr r10d, 6
    imul r10, r9
    mov r11d, esi
    shr r11d, 7
    add r10, r11
    shl r10, 16

    xor eax, eax
    xor r9d, r9d
.mz8_lp:
    mov r11d, esi
    mov ecx, r9d
    shr r11d, cl
    and r11d, 1
    lea ecx, [r9d*2 + 3]            // bit 2*i + 3
    shl r11d, cl
    or eax, r11d

    cmp r9d, 6
    jae .mz8_noy
    mov r11d, edx
    mov ecx, r9d
    shr r11d, cl
    and r11d, 1
    lea ecx, [r9d*2 + 4]            // bit 2*i + 4
    shl r11d, cl
    or eax, r11d
.mz8_noy:
    inc r9d
    cmp r9d, 7
    jb .mz8_lp
    add rax, r10
    jmp .a_bounds

.a_64k_sd:
    cmp r8d, 8
    je .a_64k_sd8
    // 4 Bpp 128x128 macrotile: NIBBLE01[2] + NIBBLE2[3] (Y3,X3,Y4,X4) + (Y5,X5,Y6,X6)
    mov r9d, dword [rdi + GpuImgDesc.width]
    add r9d, 127
    shr r9d, 7
    mov r10d, edx
    shr r10d, 7
    imul r10, r9
    mov r11d, esi
    shr r11d, 7
    add r10, r11
    shl r10, 16

    // Low 8 bits: [0,0, X0, X1, Y0, Y1, Y2, X2]
    mov eax, esi
    and eax, 3
    shl eax, 2
    mov r9d, edx
    and r9d, 7
    shl r9d, 4
    or eax, r9d
    mov r9d, esi
    and r9d, 4
    shl r9d, 5
    or eax, r9d
    // High 8 bits (8..15): Y3(8), X3(9), Y4(10), X4(11), Y5(12), X5(13), Y6(14), X6(15)
    mov r9d, edx
    and r9d, 8
    shl r9d, 5                      // Y3 -> bit 8
    or eax, r9d
    mov r9d, esi
    and r9d, 8
    shl r9d, 6                      // X3 -> bit 9
    or eax, r9d
    mov r9d, edx
    and r9d, 16
    shl r9d, 6                      // Y4 -> bit 10
    or eax, r9d
    mov r9d, esi
    and r9d, 16
    shl r9d, 7                      // X4 -> bit 11
    or eax, r9d
    mov r9d, edx
    and r9d, 32
    shl r9d, 7                      // Y5 -> bit 12
    or eax, r9d
    mov r9d, esi
    and r9d, 32
    shl r9d, 8                      // X5 -> bit 13
    or eax, r9d
    mov r9d, edx
    and r9d, 64
    shl r9d, 8                      // Y6 -> bit 14
    or eax, r9d
    mov r9d, esi
    and r9d, 64
    shl r9d, 9                      // X6 -> bit 15
    or eax, r9d
    add rax, r10
    jmp .a_bounds

.a_64k_sd8:
    // 8 Bpp 128x64 macrotile: NIBBLE01[3/7] + NIBBLE2[4] (Y2,X3,Y3,X4) + (Y4,X5,Y5,X6)
    mov r9d, dword [rdi + GpuImgDesc.width]
    add r9d, 127
    shr r9d, 7
    mov r10d, edx
    shr r10d, 6
    imul r10, r9
    mov r11d, esi
    shr r11d, 7
    add r10, r11
    shl r10, 16

    cmp ecx, GPUIMG_SW_64KB_D
    je .a_64k_8d_lo
    // S low: X0(3), Y0(4), Y1(5), X1(6), X2(7)
    mov eax, esi
    and eax, 1
    shl eax, 3
    mov r9d, edx
    and r9d, 3
    shl r9d, 4
    or eax, r9d
    mov r9d, esi
    and r9d, 6
    shl r9d, 5
    or eax, r9d
    jmp .a_64k_8_hi
.a_64k_8d_lo:
    // D low: X0(3), Y0(4), X1(5), X2(6), Y1(7)
    mov eax, esi
    and eax, 1
    shl eax, 3
    mov r9d, edx
    and r9d, 1
    shl r9d, 4
    or eax, r9d
    mov r9d, esi
    and r9d, 6
    shl r9d, 4
    or eax, r9d
    mov r9d, edx
    and r9d, 2
    shl r9d, 6
    or eax, r9d
.a_64k_8_hi:
    // High 8 bits (8..15): Y2(8), X3(9), Y3(10), X4(11), Y4(12), X5(13), Y5(14), X6(15)
    mov r9d, edx
    and r9d, 4
    shl r9d, 6                      // Y2 -> bit 8
    or eax, r9d
    mov r9d, esi
    and r9d, 8
    shl r9d, 6                      // X3 -> bit 9
    or eax, r9d
    mov r9d, edx
    and r9d, 8
    shl r9d, 7                      // Y3 -> bit 10
    or eax, r9d
    mov r9d, esi
    and r9d, 16
    shl r9d, 7                      // X4 -> bit 11
    or eax, r9d
    mov r9d, edx
    and r9d, 16
    shl r9d, 8                      // Y4 -> bit 12
    or eax, r9d
    mov r9d, esi
    and r9d, 32
    shl r9d, 8                      // X5 -> bit 13
    or eax, r9d
    mov r9d, edx
    and r9d, 32
    shl r9d, 9                      // Y5 -> bit 14
    or eax, r9d
    mov r9d, esi
    and r9d, 64
    shl r9d, 9                      // X6 -> bit 15
    or eax, r9d
    add rax, r10

.a_bounds:
    lea r9, [rax + r8]
    cmp r9, qword [rdi + GpuImgDesc.data_len]
    ja .addr_fail
    ret

// gpuimg_f32_to_u8(edi=IEEE-754 binary32 bits) -> eax=clamped u8 [0..255]
// Pure integer IEEE-754 conversion (zero FP/XMM clobbers, NaN/neg -> 0, >=1.0 -> 255).
gpuimg_f32_to_u8:
    test edi, 0x80000000
    jnz .f32_zero                   // negative -> 0
    mov ecx, edi
    shr ecx, 23
    and ecx, 0xff                   // biased exponent
    cmp ecx, 255
    je .f32_inf_nan
    cmp ecx, 127
    jae .f32_max                    // >= 1.0 -> 255
    cmp ecx, 118
    jb .f32_zero                    // < 2^-9 -> 0
    // mantissa with implicit 1: (0x800000 | (edi & 0x7fffff))
    mov eax, edi
    and eax, 0x7fffff
    or eax, 0x800000
    // val_u8 = round((mant * 255) >> (23 + (127 - exp)))
    imul eax, eax, 255
    mov edx, 150
    sub edx, ecx                    // shift = 23 + (127 - exp) = 150 - exp (24..32)
    mov ecx, edx
    cmp ecx, 31
    ja .f32_zero
    shr eax, cl
    cmp eax, 255
    jbe .f32_ret
.f32_max:
    mov eax, 255
    ret
.f32_inf_nan:
    test edi, 0x7fffff
    jnz .f32_zero                   // NaN -> 0
    mov eax, 255                    // +Inf -> 255
    ret
.f32_zero:
    xor eax, eax
.f32_ret:
    ret

// gpuimg_f16_to_u8(edi=IEEE-754 binary16 bits) -> eax=clamped u8 [0..255]
gpuimg_f16_to_u8:
    test edi, 0x8000
    jnz .f16_zero
    mov ecx, edi
    shr ecx, 10
    and ecx, 0x1f                   // biased f16 exp (bias 15)
    mov edx, edi
    and edx, 0x3ff                  // f16 mantissa (10 bits)
    test ecx, ecx
    jz .f16_zero                    // subnormal/zero (< 2^-14) -> 0
    cmp ecx, 31
    je .f16_inf_nan
    // Convert to f32: exp32 = exp16 + (127 - 15) = exp16 + 112; mant32 = mant16 << 13
    add ecx, 112
    shl ecx, 23
    shl edx, 13
    mov edi, ecx
    or edi, edx
    call gpuimg_f32_to_u8
    ret
.f16_inf_nan:
    test edx, edx
    jnz .f16_zero
    mov eax, 255
    ret
.f16_zero:
    xor eax, eax
    ret

// gpuimg_read_pixel(rdi=GpuImgDesc*, esi=x, edx=y, rcx=GpuPixelVal* out) -> eax=status
gpuimg_read_pixel:
    frame save rbx, r12, r13, r14, align 16
        test rdi, rdi
        jz .rp_bad
        test rcx, rcx
        jz .rp_bad
        mov rbx, rdi                // desc
        mov r12, rcx                // out

        // Zero out
        mov qword [r12 + 0], 0
        mov qword [r12 + 8], 0
        mov qword [r12 + 16], 0
        mov qword [r12 + 24], 0
        mov dword [r12 + GpuPixelVal.last_draw_id], -1
        mov dword [r12 + GpuPixelVal.last_draw_ev], GPUIMG_EV_UNAVAIL

        // DCC compressed check (never fabricate pixels!)
        cmp dword [rbx + GpuImgDesc.dcc_en], 0
        jne .rp_dcc

        cmp qword [rbx + GpuImgDesc.data_ptr], 0
        je .rp_oob

        // Compute byte offset via swizzle-aware addressing
        call gpuimg_addr
        test rax, rax
        js .rp_oob

        mov r13, qword [rbx + GpuImgDesc.data_ptr]
        add r13, rax                // texel ptr
        mov eax, dword [r13 + 0]
        mov dword [r12 + GpuPixelVal.raw_lo], eax
        mov r14d, dword [rbx + GpuImgDesc.format]

        cmp r14d, GPUIMG_FMT_RGBA8
        je .fmt_rgba8
        cmp r14d, GPUIMG_FMT_BGRA8
        je .fmt_bgra8
        cmp r14d, GPUIMG_FMT_RGBA16F
        je .fmt_rgba16f
        cmp r14d, GPUIMG_FMT_R32F
        je .fmt_r32f
        cmp r14d, GPUIMG_FMT_D32F
        je .fmt_r32f
        cmp r14d, GPUIMG_FMT_R10G10B10A2
        je .fmt_rgb10a2
        jmp .rp_bad

    .fmt_rgba8:
        movzx ecx, byte [r13 + 0]   // R
        movzx edx, byte [r13 + 1]   // G
        movzx r8d, byte [r13 + 2]   // B
        movzx r9d, byte [r13 + 3]   // A
        jmp .rp_pack

    .fmt_bgra8:
        movzx r8d, byte [r13 + 0]   // B
        movzx edx, byte [r13 + 1]   // G
        movzx ecx, byte [r13 + 2]   // R
        movzx r9d, byte [r13 + 3]   // A
        jmp .rp_pack

    .fmt_rgba16f:
        mov eax, dword [r13 + 4]
        mov dword [r12 + GpuPixelVal.raw_hi], eax
        movzx edi, word [r13 + 0]
        call gpuimg_f16_to_u8
        mov r14d, eax               // R
        movzx edi, word [r13 + 2]
        call gpuimg_f16_to_u8
        push rax                    // G
        movzx edi, word [r13 + 4]
        call gpuimg_f16_to_u8
        push rax                    // B
        movzx edi, word [r13 + 6]
        call gpuimg_f16_to_u8
        mov r9d, eax                // A
        pop r8                      // B
        pop rdx                     // G
        mov ecx, r14d               // R
        jmp .rp_pack

    .fmt_r32f:
        mov edi, eax
        call gpuimg_f32_to_u8
        mov ecx, eax                // R=G=B=gray
        mov edx, eax
        mov r8d, eax
        mov r9d, 255
        jmp .rp_pack

    .fmt_rgb10a2:
        // R=[9:0]>>2, G=[19:10]>>2, B=[29:20]>>2, A=[31:30]*85
        mov ecx, eax
        shr ecx, 2
        and ecx, 0xff
        mov edx, eax
        shr edx, 12
        and edx, 0xff
        mov r8d, eax
        shr r8d, 22
        and r8d, 0xff
        mov r9d, eax
        shr r9d, 30
        imul r9d, r9d, 85

    .rp_pack:
        mov byte [r12 + GpuPixelVal.r8], cl
        mov byte [r12 + GpuPixelVal.g8], dl
        mov byte [r12 + GpuPixelVal.b8], r8b
        mov byte [r12 + GpuPixelVal.a8], r9b
        shl ecx, 16
        shl edx, 8
        or ecx, edx
        or ecx, r8d
        mov dword [r12 + GpuPixelVal.xrgb], ecx
        mov dword [r12 + GpuPixelVal.status], GPUIMG_ST_OK
        xor eax, eax
        jmp .rp_done

    .rp_dcc:
        mov dword [r12 + GpuPixelVal.status], GPUIMG_ST_DCC_UNAVAIL
        mov dword [r12 + GpuPixelVal.xrgb], 0x00442255  // distinct purple unavailable marker
        mov eax, GPUIMG_ST_DCC_UNAVAIL
        jmp .rp_done
    .rp_oob:
        mov dword [r12 + GpuPixelVal.status], GPUIMG_ST_OOB
        mov eax, GPUIMG_ST_OOB
        jmp .rp_done
    .rp_bad:
        mov eax, GPUIMG_ST_BAD_ARGS
    .rp_done:
    end
    ret

// gpuimg_decode_xrgb(rdi=GpuImgDesc*, rsi=u32* out_xrgb, edx=out_stride_px) -> eax=status
// Decodes entire surface into XRGB8888 buffer. For DCC-compressed surfaces, fills a distinct
// diagonal purple hatch pattern and returns GPUIMG_ST_DCC_UNAVAIL (never fabricates image data).
gpuimg_decode_xrgb:
    frame save rbx, r12, r13, r14, r15, locals(px: GpuPixelVal, stride: u32, w: u32, h: u32), align 16
        test rdi, rdi
        jz .dx_bad
        test rsi, rsi
        jz .dx_bad
        mov rbx, rdi
        mov r12, rsi
        mov [rsp + frame.stride], edx
        mov eax, dword [rbx + GpuImgDesc.width]
        mov [rsp + frame.w], eax
        mov eax, dword [rbx + GpuImgDesc.height]
        mov [rsp + frame.h], eax

        // DCC-compressed surface: draw unmistakable purple hatch + return GPUIMG_ST_DCC_UNAVAIL
        cmp dword [rbx + GpuImgDesc.dcc_en], 0
        jne .dx_dcc

        // Empty surface fast exit
        mov r11d, [rsp + frame.w]
        test r11d, r11d
        jz .dx_ok
        mov r13d, [rsp + frame.h]
        test r13d, r13d
        jz .dx_ok

        // Hoisted linear fast-path for common 32-bit RGBA8/BGRA8 surfaces (sw_mode == 0, dcc_en == 0)
        cmp dword [rbx + GpuImgDesc.sw_mode], GPUIMG_SW_LINEAR
        jne .dx_gen
        mov r8, qword [rbx + GpuImgDesc.data_ptr]
        test r8, r8
        jz .dx_gen
        mov edx, dword [rbx + GpuImgDesc.format]
        test edx, edx               // GPUIMG_FMT_RGBA8 == 0
        jz .dx_lin_chk
        cmp edx, GPUIMG_FMT_BGRA8
        jne .dx_gen

    .dx_lin_chk:
        // Effective row pitch in bytes (0 => w * 4)
        mov r9d, dword [rbx + GpuImgDesc.pitch_bytes]
        test r9d, r9d
        jnz .dx_lin_pitch_ok
        mov r9, r11
        shl r9, 2
    .dx_lin_pitch_ok:
        // Verify full surface fits within data_len: (h - 1) * pitch + w * 4 <= data_len
        lea eax, [r13d - 1]
        imul rax, r9
        mov rcx, r11
        shl rcx, 2
        add rax, rcx
        jc .dx_gen
        cmp rax, qword [rbx + GpuImgDesc.data_len]
        ja .dx_gen

        // Out stride in bytes
        mov r10d, [rsp + frame.stride]
        shl r10, 2
        cmp edx, GPUIMG_FMT_BGRA8
        je .dx_lin_bgra8

    .dx_lin_rgba8:
        mov rdi, r8
        mov rsi, r12
        mov rcx, r11
    .dx_rgba8_px:
        mov eax, dword [rdi]
        bswap eax
        shr eax, 8
        mov dword [rsi], eax
        add rdi, 4
        add rsi, 4
        dec rcx
        jnz .dx_rgba8_px
        add r8, r9
        add r12, r10
        dec r13d
        jnz .dx_lin_rgba8
        jmp .dx_ok

    .dx_lin_bgra8:
        mov rdi, r8
        mov rsi, r12
        mov rcx, r11
    .dx_bgra8_px:
        mov eax, dword [rdi]
        and eax, 0x00ffffff
        mov dword [rsi], eax
        add rdi, 4
        add rsi, 4
        dec rcx
        jnz .dx_bgra8_px
        add r8, r9
        add r12, r10
        dec r13d
        jnz .dx_lin_bgra8
        jmp .dx_ok

    .dx_gen:
        xor r13d, r13d              // y = 0
    .dx_y:
        cmp r13d, [rsp + frame.h]
        jae .dx_ok
        xor r14d, r14d              // x = 0
    .dx_x:
        cmp r14d, [rsp + frame.w]
        jae .dx_ynx
        mov rdi, rbx
        mov esi, r14d
        mov edx, r13d
        lea rcx, [rsp + frame.px]
        call gpuimg_read_pixel
        mov eax, dword [rsp + frame.px + GpuPixelVal.xrgb]
        mov r15d, r13d
        imul r15d, [rsp + frame.stride]
        add r15d, r14d
        mov dword [r12 + r15*4], eax
        inc r14d
        jmp .dx_x
    .dx_ynx:
        inc r13d
        jmp .dx_y

    .dx_dcc:
        xor r13d, r13d
    .dcc_y:
        cmp r13d, [rsp + frame.h]
        jae .dcc_ret
        xor r14d, r14d
    .dcc_x:
        cmp r14d, [rsp + frame.w]
        jae .dcc_ynx
        lea eax, [r13d + r14d]
        test eax, 8
        jz .dcc_c1
        mov edx, 0x00482460
        jmp .dcc_st
    .dcc_c1:
        mov edx, 0x002c143c
    .dcc_st:
        mov r15d, r13d
        imul r15d, [rsp + frame.stride]
        add r15d, r14d
        mov dword [r12 + r15*4], edx
        inc r14d
        jmp .dcc_x
    .dcc_ynx:
        inc r13d
        jmp .dcc_y
    .dcc_ret:
        mov eax, GPUIMG_ST_DCC_UNAVAIL
        jmp .dx_done

    .dx_ok:
        xor eax, eax
        jmp .dx_done
    .dx_bad:
        mov eax, GPUIMG_ST_BAD_ARGS
    .dx_done:
    end
    ret

// gpuimg_diff_surfaces(rdi=GpuImgDesc* a, rsi=GpuImgDesc* b, rdx=u32* diff_xrgb nullable,
//                      ecx=stride_px, r8=GpuImgDiffStats* out) -> eax=status
gpuimg_diff_surfaces:
    frame save rbx, r12, r13, r14, r15, locals(pa: GpuPixelVal, pb: GpuPixelVal, diff_buf: u64, stats: u64, stride: u32, w: u32, h: u32), align 16
        test rdi, rdi
        jz .df_bad
        test rsi, rsi
        jz .df_bad
        test r8, r8
        jz .df_bad
        mov rbx, rdi                // a
        mov r12, rsi                // b
        mov [rsp + frame.diff_buf], rdx
        mov [rsp + frame.stride], ecx
        mov [rsp + frame.stats], r8

        mov qword [r8 + 0], 0
        mov qword [r8 + 8], 0
        mov qword [r8 + 16], 0
        mov qword [r8 + 24], 0

        // Min(w_a, w_b), Min(h_a, h_b)
        mov eax, dword [rbx + GpuImgDesc.width]
        cmp eax, dword [r12 + GpuImgDesc.width]
        jbe .df_w_ok
        mov eax, dword [r12 + GpuImgDesc.width]
    .df_w_ok:
        mov [rsp + frame.w], eax

        mov eax, dword [rbx + GpuImgDesc.height]
        cmp eax, dword [r12 + GpuImgDesc.height]
        jbe .df_h_ok
        mov eax, dword [r12 + GpuImgDesc.height]
    .df_h_ok:
        mov [rsp + frame.h], eax

        xor r13d, r13d              // y = 0
    .df_y:
        cmp r13d, [rsp + frame.h]
        jae .df_ok
        xor r14d, r14d              // x = 0
    .df_x:
        cmp r14d, [rsp + frame.w]
        jae .df_ynx

        mov rdi, rbx
        mov esi, r14d
        mov edx, r13d
        lea rcx, [rsp + frame.pa]
        call gpuimg_read_pixel

        mov rdi, r12
        mov esi, r14d
        mov edx, r13d
        lea rcx, [rsp + frame.pb]
        call gpuimg_read_pixel

        mov r15, [rsp + frame.stats]
        inc dword [r15 + GpuImgDiffStats.total_pixels]

        // Max abs diff across R, G, B, A
        movzx eax, byte [rsp + frame.pa + GpuPixelVal.r8]
        movzx ecx, byte [rsp + frame.pb + GpuPixelVal.r8]
        sub eax, ecx
        jns .dr_pos
        neg eax
    .dr_pos:
        mov r8d, eax                // max_d

        movzx eax, byte [rsp + frame.pa + GpuPixelVal.g8]
        movzx ecx, byte [rsp + frame.pb + GpuPixelVal.g8]
        sub eax, ecx
        jns .dg_pos
        neg eax
    .dg_pos:
        cmp eax, r8d
        jbe .dg_ok
        mov r8d, eax
    .dg_ok:

        movzx eax, byte [rsp + frame.pa + GpuPixelVal.b8]
        movzx ecx, byte [rsp + frame.pb + GpuPixelVal.b8]
        sub eax, ecx
        jns .db_pos
        neg eax
    .db_pos:
        cmp eax, r8d
        jbe .db_ok
        mov r8d, eax
    .db_ok:

        movzx eax, byte [rsp + frame.pa + GpuPixelVal.a8]
        movzx ecx, byte [rsp + frame.pb + GpuPixelVal.a8]
        sub eax, ecx
        jns .da_pos
        neg eax
    .da_pos:
        cmp eax, r8d
        jbe .da_ok
        mov r8d, eax
    .da_ok:

        test r8d, r8d
        jz .df_same
        cmp dword [r15 + GpuImgDiffStats.diff_pixels], 0
        jne .df_notfirst
        mov dword [r15 + GpuImgDiffStats.first_diff_x], r14d
        mov dword [r15 + GpuImgDiffStats.first_diff_y], r13d
    .df_notfirst:
        inc dword [r15 + GpuImgDiffStats.diff_pixels]
        cmp r8d, dword [r15 + GpuImgDiffStats.max_chan_diff]
        jbe .df_heat
        mov dword [r15 + GpuImgDiffStats.max_chan_diff], r8d
    .df_heat:
        // Amplified diff heatmap pixel: bright red/yellow scaled by delta
        mov eax, r8d
        shl eax, 2
        cmp eax, 255
        jbe .df_h_cap
        mov eax, 255
    .df_h_cap:
        shl eax, 16
        or eax, 0x00402000          // vivid red/orange highlight
        jmp .df_store
    .df_same:
        // Dim grayscale of surface A when identical
        movzx eax, byte [rsp + frame.pa + GpuPixelVal.g8]
        shr eax, 2
        mov ecx, eax
        shl ecx, 16
        mov edx, eax
        shl edx, 8
        or eax, ecx
        or eax, edx
    .df_store:
        mov r9, [rsp + frame.diff_buf]
        test r9, r9
        jz .df_xnx
        mov r10d, r13d
        imul r10d, [rsp + frame.stride]
        add r10d, r14d
        mov dword [r9 + r10*4], eax
    .df_xnx:
        inc r14d
        jmp .df_x
    .df_ynx:
        inc r13d
        jmp .df_y

    .df_ok:
        xor eax, eax
        jmp .df_done
    .df_bad:
        mov eax, GPUIMG_ST_BAD_ARGS
    .df_done:
    end
    ret

// gpuimg_find_last_writer(rdi=GpuImgDesc* snaps, esi=snap_cnt, edx=x, ecx=y, r8=GpuPixelVal* out) -> eax=draw_id (-1 if none)
// Scans per-draw RT snapshots [0..snap_cnt-1] backward to find the exact last draw that modified (x, y).
gpuimg_find_last_writer:
    frame save rbx, r12, r13, r14, r15, locals(pcur: GpuPixelVal, pprev: GpuPixelVal, px: u32, py: u32, out_p: u64), align 16
        test rdi, rdi
        jz .lw_none
        test esi, esi
        jz .lw_none
        mov rbx, rdi                // snaps array
        mov r12d, esi               // snap_cnt
        mov [rsp + frame.px], edx
        mov [rsp + frame.py], ecx
        mov [rsp + frame.out_p], r8

        // Start from last snapshot (i = snap_cnt - 1) down to 1
        lea r13d, [r12d - 1]
    .lw_lp:
        test r13d, r13d
        jz .lw_zero
        // Read snaps[i] at (x, y)
        imul rax, r13, GpuImgDesc.SIZE
        lea rdi, [rbx + rax]
        mov esi, [rsp + frame.px]
        mov edx, [rsp + frame.py]
        lea rcx, [rsp + frame.pcur]
        call gpuimg_read_pixel
        test eax, eax
        jnz .lw_prev

        // Read snaps[i-1] at (x, y)
        lea r14d, [r13d - 1]
        imul rax, r14, GpuImgDesc.SIZE
        lea rdi, [rbx + rax]
        mov esi, [rsp + frame.px]
        mov edx, [rsp + frame.py]
        lea rcx, [rsp + frame.pprev]
        call gpuimg_read_pixel
        test eax, eax
        jnz .lw_prev

        // Compare raw_lo and raw_hi
        mov eax, dword [rsp + frame.pcur + GpuPixelVal.raw_lo]
        cmp eax, dword [rsp + frame.pprev + GpuPixelVal.raw_lo]
        jne .lw_found
        mov eax, dword [rsp + frame.pcur + GpuPixelVal.raw_hi]
        cmp eax, dword [rsp + frame.pprev + GpuPixelVal.raw_hi]
        jne .lw_found
    .lw_prev:
        dec r13d
        jmp .lw_lp

    .lw_zero:
        // Check if draw 0 has a valid pixel at (x, y)
        mov rdi, rbx
        mov esi, [rsp + frame.px]
        mov edx, [rsp + frame.py]
        lea rcx, [rsp + frame.pcur]
        call gpuimg_read_pixel
        test eax, eax
        jnz .lw_none
        xor r13d, r13d
    .lw_found:
        mov r15, [rsp + frame.out_p]
        test r15, r15
        jz .lw_ret
        mov dword [r15 + GpuPixelVal.last_draw_id], r13d
        mov dword [r15 + GpuPixelVal.last_draw_ev], GPUIMG_EV_EXACT
    .lw_ret:
        mov eax, r13d
        jmp .lw_done
    .lw_none:
        mov r15, [rsp + frame.out_p]
        test r15, r15
        jz .lw_ret_neg
        mov dword [r15 + GpuPixelVal.last_draw_id], -1
        mov dword [r15 + GpuPixelVal.last_draw_ev], GPUIMG_EV_UNAVAIL
    .lw_ret_neg:
        mov eax, -1
    .lw_done:
    end
    ret

end
end
