// std/draw2d/pixel.asm — Layer 1: Freestanding SIMD pixel format, color, and filter kernels
// Specification: docs/simd-spec.md
// Dependencies: none (genuinely freestanding; requires FP/SIMD unit enabled; reentrant)
// Color matrix convention (color_mat3x3_f32x4): row-major 3x3 f32 [m00,m01,m02, m10,m11,m12, m20,m21,m22]:
//   dst.r = m00*r + m01*g + m02*b
//   dst.g = m10*r + m11*g + m12*b
//   dst.b = m20*r + m21*g + m22*b
//   dst.a = a (preserved bit-for-bit)
// Regions:
//   rodata    — 256-entry IEC 61966-2-1 sRGB->linear f32 LUT + B3-spline 5-tap kernel
//   text      — requires=asimd (AArch64 NEON) | requires=sse2 (x86-64 SSE2 baseline)
//   text_avx2 — requires=avx2  (x86-64 AVX2 rgba8/f32x4 linear & color_mat3x3_f32x4_avx2)

module_version 1, 0, 0

struct BlurDesc, layout=c
	dst: u64
	src: u64
	weights: u64
	width: u64
	height: u64
	radius: u64
end
assert BlurDesc.SIZE == 48

struct AtrousDesc, layout=c
	dst: u64
	src: u64
	normal: u64
	depth: u64
	width: u64
	height: u64
	step_size: u64
	sigma_c: f32
	sigma_n: f32
	sigma_z: f32
	_pad: u32
end
assert AtrousDesc.SIZE == 72

// hydro: function rgba8_to_f32x4_linear(dst_f32x4: *f32, src_rgba8: *const u8, pixel_count: u64)
// hydro: function f32x4_to_rgba8_linear(dst_rgba8: *u8, src_f32x4: *const f32, pixel_count: u64)
// hydro: function rgba8_srgb_to_f32x4(dst_f32x4: *f32, src_rgba8: *const u8, pixel_count: u64)
// hydro: function f32x4_to_rgba8_srgb(dst_rgba8: *u8, src_f32x4: *const f32, pixel_count: u64)
// hydro: function color_mat3x3_f32x4(dst: *f32, src: *const f32, mat3x3: *const f32, pixel_count: u64)
// hydro: function blur1d_h_f32x4(desc: *const BlurDesc)
// hydro: function blur1d_v_f32x4(desc: *const BlurDesc)
// hydro: function atrous_5x5_f32x4(desc: *const AtrousDesc)

if_arch aarch64
	contract rgba8_to_f32x4_linear
		inputs    x0, x1, x2
		clobbers  x0..x2, x9, v0..v5, flags
		stack_max 0
		stack_net 0
	end
	contract f32x4_to_rgba8_linear
		inputs    x0, x1, x2
		clobbers  x0..x2, x9, v0..v7, flags
		stack_max 0
		stack_net 0
	end
	contract rgba8_srgb_to_f32x4
		inputs    x0, x1, x2
		clobbers  x0..x2, x9..x13, v0..v2, flags
		stack_max 0
		stack_net 0
	end
	contract f32x4_to_rgba8_srgb
		inputs    x0, x1, x2
		clobbers  x0..x2, x9, v0..v7, v16..v23, flags
		stack_max 0
		stack_net 0
	end
	contract color_mat3x3_f32x4
		inputs    x0, x1, x2, x3
		clobbers  x0..x1, x3, x9, v0..v7, flags
		stack_max 0
		stack_net 0
	end
	contract blur1d_h_f32x4
		inputs    x0
		clobbers  x1..x15, v0..v3, flags
		stack_max 64
		stack_net 0
	end
	contract blur1d_v_f32x4
		inputs    x0
		clobbers  x1..x15, v0..v3, flags
		stack_max 64
		stack_net 0
	end
	contract atrous_5x5_f32x4
		inputs    x0
		clobbers  x1..x15, v0..v7, v16..v27, flags
		stack_max 96
		stack_net 0
	end

	// hydro: function swizzle_rb_row(pixels: *u32, count: u64)
	contract swizzle_rb_row
		inputs    x0, x1
		clobbers  x0, x1, x9, x10, x11, v0..v2, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function swizzle_rb_rect(pixels: *u32, stride_px: u64, width: u64, height: u64)
	contract swizzle_rb_rect
		inputs    x0, x1, x2, x3
		clobbers  x0..x3, x9, x10, x11, x12, x13, v0..v2, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function fill_u32_rect(pixels: *u32, stride_px: u64, dims_wh: u64, color: u32)
	contract fill_u32_rect
		inputs    x0, x1, x2, x3
		clobbers  x0, x1, x9, x10, x12, x13, v0, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function premul_rgba8_to_bgra8(dst: *u8, src: *const u8, count: u64)
	contract premul_rgba8_to_bgra8
		inputs    x0, x1, x2
		clobbers  x0..x10, v0..v8, v16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function unpremul_bgra8_to_rgba8(dst: *u8, src: *const u8, count: u64)
	contract unpremul_bgra8_to_rgba8
		inputs    x0, x1, x2
		clobbers  x0..x9, flags
		stack_max 0
		stack_net 0
	end
elseif_arch x86_64
	if_abi win64_x64
		contract _rgba8_to_f32x4_linear_sysv
			inputs    rdi, rsi, rdx
			clobbers  rax, rdi, rsi, rdx, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		contract rgba8_to_f32x4_linear
			inputs    rcx, rdx, r8
			clobbers  rax, rcx, rdx, r8, xmm0..xmm5, flags
			stack_max 24
			stack_net 0
		end
		contract _f32x4_to_rgba8_linear_sysv
			inputs    rdi, rsi, rdx
			clobbers  rax, rdi, rsi, rdx, xmm0..xmm7, flags
			stack_max 0
			stack_net 0
		end
		contract f32x4_to_rgba8_linear
			inputs    rcx, rdx, r8
			clobbers  rax, rcx, rdx, r8, xmm0..xmm5, flags
			stack_max 64
			stack_net 0
		end
		contract _rgba8_srgb_to_f32x4_sysv
			inputs    rdi, rsi, rdx
			clobbers  rax, rcx, rdi, rsi, rdx, r8, xmm0..xmm2, flags
			stack_max 0
			stack_net 0
		end
		contract rgba8_srgb_to_f32x4
			inputs    rcx, rdx, r8
			clobbers  rax, rcx, rdx, r8, xmm0..xmm2, flags
			stack_max 24
			stack_net 0
		end
		contract _f32x4_to_rgba8_srgb_sysv
			inputs    rdi, rsi, rdx
			clobbers  rax, rdi, rsi, rdx, xmm0..xmm15, flags
			stack_max 0
			stack_net 0
		end
		contract f32x4_to_rgba8_srgb
			inputs    rcx, rdx, r8
			clobbers  rax, rcx, rdx, r8, xmm0..xmm5, flags
			stack_max 192
			stack_net 0
		end
		contract _color_mat3x3_f32x4_sysv
			inputs    rdi, rsi, rdx, rcx
			clobbers  rax, rdi, rsi, rcx, xmm0..xmm6, flags
			stack_max 0
			stack_net 0
		end
		contract color_mat3x3_f32x4
			inputs    rcx, rdx, r8, r9
			clobbers  rax, rcx, rdx, r8, r9, xmm0..xmm5, flags
			stack_max 48
			stack_net 0
		end
		contract _blur1d_h_f32x4_sysv
			inputs    rdi
			clobbers  rax, rcx, rdx, rsi, r8..r11, xmm0..xmm2, flags
			stack_max 64
			stack_net 0
		end
		contract blur1d_h_f32x4
			inputs    rcx
			clobbers  rax, rcx, rdx, r8..r11, xmm0..xmm2, flags
			stack_max 96
			stack_net 0
		end
		contract _blur1d_v_f32x4_sysv
			inputs    rdi
			clobbers  rax, rcx, rdx, rdi, rsi, r8..r11, xmm0..xmm2, flags
			stack_max 64
			stack_net 0
		end
		contract blur1d_v_f32x4
			inputs    rcx
			clobbers  rax, rcx, rdx, r8..r11, xmm0..xmm2, flags
			stack_max 96
			stack_net 0
		end
		contract _atrous_5x5_f32x4_sysv
			inputs    rdi
			clobbers  rax, rcx, rdx, rsi, r8..r11, xmm0..xmm15, flags
			stack_max 128
			stack_net 0
		end
		contract atrous_5x5_f32x4
			inputs    rcx
			clobbers  rax, rcx, rdx, r8..r11, xmm0..xmm5, flags
			stack_max 320
			stack_net 0
		end
		contract _rgba8_to_f32x4_linear_avx2_sysv
			inputs    rdi, rsi, rdx
			clobbers  rax, rdi, rsi, rdx, ymm0..ymm2, flags
			stack_max 0
			stack_net 0
		end
		contract rgba8_to_f32x4_linear_avx2
			inputs    rcx, rdx, r8
			clobbers  rax, rcx, rdx, r8, ymm0..ymm2, flags
			stack_max 24
			stack_net 0
		end
		contract _f32x4_to_rgba8_linear_avx2_sysv
			inputs    rdi, rsi, rdx
			clobbers  rax, rdi, rsi, rdx, ymm0..ymm7, flags
			stack_max 0
			stack_net 0
		end
		contract f32x4_to_rgba8_linear_avx2
			inputs    rcx, rdx, r8
			clobbers  rax, rcx, rdx, r8, ymm0..ymm5, flags
			stack_max 64
			stack_net 0
		end
		contract _color_mat3x3_f32x4_avx2_sysv
			inputs    rdi, rsi, rdx, rcx
			clobbers  rax, rdi, rsi, rcx, ymm0..ymm6, flags
			stack_max 0
			stack_net 0
		end
		contract color_mat3x3_f32x4_avx2
			inputs    rcx, rdx, r8, r9
			clobbers  rax, rcx, rdx, r8, r9, ymm0..ymm5, flags
			stack_max 48
			stack_net 0
		end
		contract _swizzle_rb_row_sse2_sysv
			inputs    rdi, rsi
			clobbers  rax, rcx, rdi, rsi, xmm0..xmm3, flags
			stack_max 0
			stack_net 0
		end
		contract _swizzle_rb_rect_sse2_sysv
			inputs    rdi, rsi, rdx, rcx
			clobbers  rax, rcx, rdx, rdi, rsi, r8..r10, xmm0..xmm3, flags
			stack_max 0
			stack_net 0
		end
		contract _fill_u32_rect_sse2_sysv
			inputs    rdi, rsi, rdx, rcx
			clobbers  rax, rcx, rdx, rdi, rsi, r8..r10, xmm0, flags
			stack_max 0
			stack_net 0
		end
		contract _premul_rgba8_to_bgra8_sysv
			inputs    rdi, rsi, rdx
			clobbers  rax, rcx, rdx, rdi, rsi, r8..r10, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		contract _unpremul_bgra8_to_rgba8_sysv
			inputs    rdi, rsi, rdx
			clobbers  rax, rcx, rdx, rdi, rsi, r8..r11, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function swizzle_rb_row(pixels: *u32, count: u64)
		contract swizzle_rb_row
			inputs    rcx, rdx
			clobbers  rax, rcx, rdx, xmm0..xmm3, flags
			stack_max 32
			stack_net 0
		end
		// hydro: function swizzle_rb_rect(pixels: *u32, stride_px: u64, width: u64, height: u64)
		contract swizzle_rb_rect
			inputs    rcx, rdx, r8, r9
			clobbers  rax, rcx, rdx, r8..r10, xmm0..xmm3, flags
			stack_max 32
			stack_net 0
		end
		// hydro: function fill_u32_rect(pixels: *u32, stride_px: u64, dims_wh: u64, color: u32)
		contract fill_u32_rect
			inputs    rcx, rdx, r8, r9
			clobbers  rax, rcx, rdx, r8..r10, xmm0, flags
			stack_max 32
			stack_net 0
		end
		// hydro: function premul_rgba8_to_bgra8(dst: *u8, src: *const u8, count: u64)
		contract premul_rgba8_to_bgra8
			inputs    rcx, rdx, r8
			clobbers  rax, rcx, rdx, r8..r10, xmm0..xmm5, flags
			stack_max 32
			stack_net 0
		end
		// hydro: function unpremul_bgra8_to_rgba8(dst: *u8, src: *const u8, count: u64)
		contract unpremul_bgra8_to_rgba8
			inputs    rcx, rdx, r8
			clobbers  rax, rcx, rdx, r8..r11, flags
			stack_max 32
			stack_net 0
		end
		contract _swizzle_rb_row_avx2_sysv
			inputs    rdi, rsi
			clobbers  rax, rcx, rdi, rsi, ymm0..ymm1, flags
			stack_max 0
			stack_net 0
		end
		contract _swizzle_rb_rect_avx2_sysv
			inputs    rdi, rsi, rdx, rcx
			clobbers  rax, rcx, rdx, rdi, rsi, r8..r11, ymm0..ymm1, flags
			stack_max 0
			stack_net 0
		end
		contract _fill_u32_rect_avx2_sysv
			inputs    rdi, rsi, rdx, rcx
			clobbers  rcx, rdi, rsi, r8..r11, ymm0, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function swizzle_rb_row_avx2(pixels: *u32, count: u64)
		contract swizzle_rb_row_avx2
			inputs    rcx, rdx
			clobbers  rax, rcx, rdx, ymm0..ymm1, flags
			stack_max 32
			stack_net 0
		end
		// hydro: function swizzle_rb_rect_avx2(pixels: *u32, stride_px: u64, width: u64, height: u64)
		contract swizzle_rb_rect_avx2
			inputs    rcx, rdx, r8, r9
			clobbers  rax, rcx, rdx, r8..r11, ymm0..ymm1, flags
			stack_max 32
			stack_net 0
		end
		// hydro: function fill_u32_rect_avx2(pixels: *u32, stride_px: u64, dims_wh: u64, color: u32)
		contract fill_u32_rect_avx2
			inputs    rcx, rdx, r8, r9
			clobbers  rcx, rdx, r8..r11, ymm0, flags
			stack_max 32
			stack_net 0
		end
	else
		contract rgba8_to_f32x4_linear
			inputs    rdi, rsi, rdx
			clobbers  rax, rdi, rsi, rdx, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		contract f32x4_to_rgba8_linear
			inputs    rdi, rsi, rdx
			clobbers  rax, rdi, rsi, rdx, xmm0..xmm7, flags
			stack_max 0
			stack_net 0
		end
		contract rgba8_srgb_to_f32x4
			inputs    rdi, rsi, rdx
			clobbers  rax, rcx, rdi, rsi, rdx, r8, xmm0..xmm2, flags
			stack_max 0
			stack_net 0
		end
		contract f32x4_to_rgba8_srgb
			inputs    rdi, rsi, rdx
			clobbers  rax, rdi, rsi, rdx, xmm0..xmm15, flags
			stack_max 0
			stack_net 0
		end
		contract color_mat3x3_f32x4
			inputs    rdi, rsi, rdx, rcx
			clobbers  rax, rdi, rsi, rcx, xmm0..xmm6, flags
			stack_max 0
			stack_net 0
		end
		contract blur1d_h_f32x4
			inputs    rdi
			clobbers  rax, rcx, rdx, rsi, r8..r11, xmm0..xmm2, flags
			stack_max 64
			stack_net 0
		end
		contract blur1d_v_f32x4
			inputs    rdi
			clobbers  rax, rcx, rdx, rdi, rsi, r8..r11, xmm0..xmm2, flags
			stack_max 64
			stack_net 0
		end
		contract atrous_5x5_f32x4
			inputs    rdi
			clobbers  rax, rcx, rdx, rsi, r8..r11, xmm0..xmm15, flags
			stack_max 128
			stack_net 0
		end
		contract rgba8_to_f32x4_linear_avx2
			inputs    rdi, rsi, rdx
			clobbers  rax, rdi, rsi, rdx, ymm0..ymm2, flags
			stack_max 0
			stack_net 0
		end
		contract f32x4_to_rgba8_linear_avx2
			inputs    rdi, rsi, rdx
			clobbers  rax, rdi, rsi, rdx, ymm0..ymm7, flags
			stack_max 0
			stack_net 0
		end
		contract color_mat3x3_f32x4_avx2
			inputs    rdi, rsi, rdx, rcx
			clobbers  rax, rdi, rsi, rcx, ymm0..ymm6, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function swizzle_rb_row(pixels: *u32, count: u64)
		contract swizzle_rb_row
			inputs    rdi, rsi
			clobbers  rax, rcx, rdi, rsi, xmm0..xmm3, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function swizzle_rb_rect(pixels: *u32, stride_px: u64, width: u64, height: u64)
		contract swizzle_rb_rect
			inputs    rdi, rsi, rdx, rcx
			clobbers  rax, rcx, rdx, rdi, rsi, r8..r10, xmm0..xmm3, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function fill_u32_rect(pixels: *u32, stride_px: u64, dims_wh: u64, color: u32)
		contract fill_u32_rect
			inputs    rdi, rsi, rdx, rcx
			clobbers  rax, rcx, rdx, rdi, rsi, r8..r10, xmm0, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function premul_rgba8_to_bgra8(dst: *u8, src: *const u8, count: u64)
		contract premul_rgba8_to_bgra8
			inputs    rdi, rsi, rdx
			clobbers  rax, rcx, rdx, rdi, rsi, r8..r10, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function unpremul_bgra8_to_rgba8(dst: *u8, src: *const u8, count: u64)
		contract unpremul_bgra8_to_rgba8
			inputs    rdi, rsi, rdx
			clobbers  rax, rcx, rdx, rdi, rsi, r8..r11, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function swizzle_rb_row_avx2(pixels: *u32, count: u64)
		contract swizzle_rb_row_avx2
			inputs    rdi, rsi
			clobbers  rax, rcx, rdi, rsi, ymm0..ymm1, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function swizzle_rb_rect_avx2(pixels: *u32, stride_px: u64, width: u64, height: u64)
		contract swizzle_rb_rect_avx2
			inputs    rdi, rsi, rdx, rcx
			clobbers  rax, rcx, rdx, rdi, rsi, r8..r11, ymm0..ymm1, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function fill_u32_rect_avx2(pixels: *u32, stride_px: u64, dims_wh: u64, color: u32)
		contract fill_u32_rect_avx2
			inputs    rdi, rsi, rdx, rcx
			clobbers  rcx, rdi, rsi, r8..r11, ymm0, flags
			stack_max 0
			stack_net 0
		end
	end
end

region rodata
align 16
// Exact IEC 61966-2-1 sRGB u8 -> linear f32 LUT (256 entries, 1024 bytes)
_srgb_to_lin_lut:
	dword 0x00000000, 0x399f22b4, 0x3a1f22b4, 0x3a6eb40e, 0x3a9f22b4, 0x3ac6eb61, 0x3aeeb40e, 0x3b0b3e5d
	dword 0x3b1f22b4, 0x3b33070a, 0x3b46eb61, 0x3b5b518e, 0x3b70f18f, 0x3b83e1c6, 0x3b8fe616, 0x3b9c87fd
	dword 0x3ba9c9b6, 0x3bb7ad6f, 0x3bc6354a, 0x3bd56360, 0x3be539c1, 0x3bf5ba71, 0x3c0373b6, 0x3c0c6153
	dword 0x3c15a705, 0x3c1f45be, 0x3c293e6b, 0x3c3391f7, 0x3c3e4149, 0x3c494d44, 0x3c54b6c9, 0x3c607eb4
	dword 0x3c6ca5df, 0x3c792d22, 0x3c830aa9, 0x3c89af9f, 0x3c9085dc, 0x3c978dc6, 0x3c9ec7c2, 0x3ca63433
	dword 0x3cadd37d, 0x3cb5a602, 0x3cbdac21, 0x3cc5e63a, 0x3cce54ac, 0x3cd6f7d5, 0x3cdfd010, 0x3ce8ddba
	dword 0x3cf2212d, 0x3cfb9ac3, 0x3d02a56a, 0x3d0798dd, 0x3d0ca7e6, 0x3d11d2af, 0x3d171964, 0x3d1c7c30
	dword 0x3d21fb3c, 0x3d2796b2, 0x3d2d4ebb, 0x3d332381, 0x3d39152b, 0x3d3f23e4, 0x3d454fd2, 0x3d4b991d
	dword 0x3d51ffec, 0x3d588468, 0x3d5f26b6, 0x3d65e6fd, 0x3d6cc563, 0x3d73c20e, 0x3d7add24, 0x3d810b65
	dword 0x3d84b793, 0x3d88732e, 0x3d8c3e48, 0x3d9018f4, 0x3d940344, 0x3d97fd49, 0x3d9c0715, 0x3da020ba
	dword 0x3da44a4a, 0x3da883d6, 0x3daccd6f, 0x3db12727, 0x3db5910f, 0x3dba0b38, 0x3dbe95b3, 0x3dc33090
	dword 0x3dc7dbe0, 0x3dcc97b4, 0x3dd1641d, 0x3dd6412b, 0x3ddb2eee, 0x3de02d76, 0x3de53cd4, 0x3dea5d18
	dword 0x3def8e51, 0x3df4d090, 0x3dfa23e5, 0x3dff885e, 0x3e027f06, 0x3e05427f, 0x3e080ea2, 0x3e0ae377
	dword 0x3e0dc104, 0x3e10a753, 0x3e13966a, 0x3e168e51, 0x3e198f0f, 0x3e1c98ac, 0x3e1fab30, 0x3e22c6a1
	dword 0x3e25eb07, 0x3e29186a, 0x3e2c4ed0, 0x3e2f8e42, 0x3e32d6c5, 0x3e362862, 0x3e39831f, 0x3e3ce703
	dword 0x3e405417, 0x3e43ca60, 0x3e4749e6, 0x3e4ad2af, 0x3e4e64c3, 0x3e520029, 0x3e55a4e7, 0x3e595305
	dword 0x3e5d0a89, 0x3e60cb7a, 0x3e6495df, 0x3e6869be, 0x3e6c471f, 0x3e702e07, 0x3e741e7e, 0x3e78188b
	dword 0x3e7c1c33, 0x3e8014bf, 0x3e822039, 0x3e84308b, 0x3e8645b8, 0x3e885fc3, 0x3e8a7eb0, 0x3e8ca281
	dword 0x3e8ecb3b, 0x3e90f8df, 0x3e932b72, 0x3e9562f6, 0x3e979f6f, 0x3e99e0e0, 0x3e9c274c, 0x3e9e72b6
	dword 0x3ea0c321, 0x3ea31890, 0x3ea57307, 0x3ea7d288, 0x3eaa3716, 0x3eaca0b6, 0x3eaf0f68, 0x3eb18332
	dword 0x3eb3fc15, 0x3eb67a14, 0x3eb8fd34, 0x3ebb8576, 0x3ebe12de, 0x3ec0a56e, 0x3ec33d2a, 0x3ec5da14
	dword 0x3ec87c30, 0x3ecb2380, 0x3ecdd008, 0x3ed081ca, 0x3ed338c9, 0x3ed5f508, 0x3ed8b68a, 0x3edb7d52
	dword 0x3ede4963, 0x3ee11abf, 0x3ee3f169, 0x3ee6cd65, 0x3ee9aeb5, 0x3eec955b, 0x3eef815c, 0x3ef272b8
	dword 0x3ef56974, 0x3ef86593, 0x3efb6716, 0x3efe6e00, 0x3f00bd2b, 0x3f02460c, 0x3f03d1a5, 0x3f055ff7
	dword 0x3f06f104, 0x3f0884cd, 0x3f0a1b54, 0x3f0bb499, 0x3f0d509f, 0x3f0eef65, 0x3f1090ef, 0x3f12353d
	dword 0x3f13dc50, 0x3f15862a, 0x3f1732cc, 0x3f18e237, 0x3f1a946e, 0x3f1c4970, 0x3f1e0140, 0x3f1fbbde
	dword 0x3f21794d, 0x3f23398c, 0x3f24fc9f, 0x3f26c285, 0x3f288b41, 0x3f2a56d2, 0x3f2c253c, 0x3f2df67f
	dword 0x3f2fca9c, 0x3f31a194, 0x3f337b6a, 0x3f35581d, 0x3f3737b0, 0x3f391a24, 0x3f3aff7a, 0x3f3ce7b2
	dword 0x3f3ed2cf, 0x3f40c0d2, 0x3f42b1bc, 0x3f44a58e, 0x3f469c49, 0x3f4895ef, 0x3f4a9280, 0x3f4c91ff
	dword 0x3f4e946c, 0x3f5099c9, 0x3f52a216, 0x3f54ad56, 0x3f56bb88, 0x3f58ccaf, 0x3f5ae0cc, 0x3f5cf7df
	dword 0x3f5f11ea, 0x3f612eef, 0x3f634eee, 0x3f6571e9, 0x3f6797e0, 0x3f69c0d5, 0x3f6becca, 0x3f6e1bbf
	dword 0x3f704db5, 0x3f7282ae, 0x3f74baab, 0x3f76f5ae, 0x3f7933b6, 0x3f7b74c6, 0x3f7db8de, 0x3f800000

	align 16
	// Canonical 1D B3-spline A-Trous kernel: [1/16, 1/4, 3/8, 1/4, 1/16]
_b3_kernel:
	dword 0x3d800000, 0x3e800000, 0x3ec00000, 0x3e800000, 0x3d800000

	align 16
	// R<->B swizzle masks: swap bytes 0 and 2 of each LE u32 (0xAARRGGBB <-> 0xAABBGGRR)
_rb_mask_neon:
	byte 2, 1, 0, 3, 6, 5, 4, 7, 10, 9, 8, 11, 14, 13, 12, 15
	align 16
_rb_mask_sse2:
	dword 0x00FF00FF, 0x00FF00FF, 0x00FF00FF, 0x00FF00FF
	align 16
_rb_mask_avx2:
	byte 2, 1, 0, 3, 6, 5, 4, 7, 10, 9, 8, 11, 14, 13, 12, 15
	byte 2, 1, 0, 3, 6, 5, 4, 7, 10, 9, 8, 11, 14, 13, 12, 15
end

if_arch aarch64
	region text, requires=asimd
	align 4
	// rgba8_to_f32x4_linear(dst_f32x4=x0, src_rgba8=x1, pixel_count=x2)
	rgba8_to_f32x4_linear:
		cbz x2, .done
		movz w9, 0x3b80, lsl 16
		movk w9, 0x8081                 // 1.0f / 255.0f
		dup v5.4s, w9
	.v4:
		cmp x2, 4
		b.lo .v1
		ldr q0, [x1], 16                // 16 u8 = 4 RGBA8 pixels
		uxtl v1.8h, v0.8b
		uxtl2 v2.8h, v0.16b
		uxtl v3.4s, v1.4h
		uxtl2 v4.4s, v1.8h
		ucvtf v3.4s, v3.4s
		ucvtf v4.4s, v4.4s
		fmul v3.4s, v3.4s, v5.4s
		fmul v4.4s, v4.4s, v5.4s
		stp q3, q4, [x0], 32
		uxtl v3.4s, v2.4h
		uxtl2 v4.4s, v2.8h
		ucvtf v3.4s, v3.4s
		ucvtf v4.4s, v4.4s
		fmul v3.4s, v3.4s, v5.4s
		fmul v4.4s, v4.4s, v5.4s
		stp q3, q4, [x0], 32
		sub x2, x2, 4
		b .v4
	.v1:
		cbz x2, .done
		ldr s0, [x1], 4                 // 4 u8 = 1 RGBA8 pixel
		uxtl v1.8h, v0.8b
		uxtl v1.4s, v1.4h
		ucvtf v1.4s, v1.4s
		fmul v1.4s, v1.4s, v5.4s
		str q1, [x0], 16
		sub x2, x2, 1
		b .v1
	.done:
		ret

		align 4
		// f32x4_to_rgba8_linear(dst_rgba8=x0, src_f32x4=x1, pixel_count=x2)
	f32x4_to_rgba8_linear:
		cbz x2, .done
		movi v4.4s, 0                   // 0.0f
		fmov v5.4s, 1.0                 // 1.0f
		movz w9, 0x437f, lsl 16         // 255.0f
		dup v6.4s, w9
		fmov v7.4s, 0.5                 // 0.5f
	.v4:
		cmp x2, 4
		b.lo .v1
		ldp q0, q1, [x1], 32
		ldp q2, q3, [x1], 32
		fmaxnm v0.4s, v0.4s, v4.4s
		fminnm v0.4s, v0.4s, v5.4s
		fmul v0.4s, v0.4s, v6.4s
		fadd v0.4s, v0.4s, v7.4s
		fcvtzs v0.4s, v0.4s

		fmaxnm v1.4s, v1.4s, v4.4s
		fminnm v1.4s, v1.4s, v5.4s
		fmul v1.4s, v1.4s, v6.4s
		fadd v1.4s, v1.4s, v7.4s
		fcvtzs v1.4s, v1.4s

		fmaxnm v2.4s, v2.4s, v4.4s
		fminnm v2.4s, v2.4s, v5.4s
		fmul v2.4s, v2.4s, v6.4s
		fadd v2.4s, v2.4s, v7.4s
		fcvtzs v2.4s, v2.4s

		fmaxnm v3.4s, v3.4s, v4.4s
		fminnm v3.4s, v3.4s, v5.4s
		fmul v3.4s, v3.4s, v6.4s
		fadd v3.4s, v3.4s, v7.4s
		fcvtzs v3.4s, v3.4s

		xtn v0.4h, v0.4s
		xtn2 v0.8h, v1.4s
		xtn v2.4h, v2.4s
		xtn2 v2.8h, v3.4s
		xtn v0.8b, v0.8h
		xtn2 v0.16b, v2.8h
		str q0, [x0], 16
		sub x2, x2, 4
		b .v4
	.v1:
		cbz x2, .done
		ldr q0, [x1], 16
		fmaxnm v0.4s, v0.4s, v4.4s
		fminnm v0.4s, v0.4s, v5.4s
		fmul v0.4s, v0.4s, v6.4s
		fadd v0.4s, v0.4s, v7.4s
		fcvtzs v0.4s, v0.4s
		xtn v0.4h, v0.4s
		xtn v0.8b, v0.8h
		str s0, [x0], 4
		sub x2, x2, 1
		b .v1
	.done:
		ret

		align 4
		// rgba8_srgb_to_f32x4(dst_f32x4=x0, src_rgba8=x1, pixel_count=x2)
		// Exact IEC 61966-2-1 LUT for RGB; linear alpha (a / 255.0f).
	rgba8_srgb_to_f32x4:
		cbz x2, .done
		addr x9, _srgb_to_lin_lut
		movz w10, 0x3b80, lsl 16
		movk w10, 0x8081                // 1.0f / 255.0f
		fmov s2, w10
	.loop:
		ldrb w10, [x1, 0]
		ldrb w11, [x1, 1]
		ldrb w12, [x1, 2]
		ldrb w13, [x1, 3]
		add x1, x1, 4
		ldr s0, [x9, x10, lsl 2]
		str s0, [x0, 0]
		ldr s0, [x9, x11, lsl 2]
		str s0, [x0, 4]
		ldr s0, [x9, x12, lsl 2]
		str s0, [x0, 8]
		ucvtf s1, w13
		fmul s1, s1, s2
		str s1, [x0, 12]
		add x0, x0, 16
		subs x2, x2, 1
		b.ne .loop
	.done:
		ret

		align 4
		// f32x4_to_rgba8_srgb(dst_rgba8=x0, src_f32x4=x1, pixel_count=x2)
		// Exact piecewise IEC 61966-2-1 linear->sRGB for RGB (degree-5 Chebyshev on x^(1/4)); linear alpha.
	f32x4_to_rgba8_srgb:
		cbz x2, .done
		movi v4.4s, 0                   // 0.0f
		fmov v5.4s, 1.0                 // 1.0f
		movz w9, 0x437f, lsl 16         // 255.0f
		dup v6.4s, w9
		fmov v7.4s, 0.5                 // 0.5f

		movz w9, 0x3b4d, lsl 16
		movk w9, 0x2e1c                 // 0.0031308f
		dup v16.4s, w9
		movz w9, 0x414e, lsl 16
		movk w9, 0xb852                 // 12.92f
		dup v17.4s, w9

		// Chebyshev polynomial p5..p0 for 1.055 * t^(5/3) - 0.055
		movz w9, 0xbd81, lsl 16
		movk w9, 0x47ab                 // p5 = -0.063124974
		dup v18.4s, w9
		movz w9, 0x3e8c, lsl 16
		movk w9, 0x4585                 // p4 = 0.273967886
		dup v19.4s, w9
		movz w9, 0xbf0f, lsl 16
		movk w9, 0x2208                 // p3 = -0.559113003
		dup v20.4s, w9
		movz w9, 0x3f9f, lsl 16
		movk w9, 0x61be                 // p2 = 1.245170329
		dup v21.4s, w9
		movz w9, 0x3e28, lsl 16
		movk w9, 0xa5a2                 // p1 = 0.164694346
		dup v22.4s, w9
		movz w9, 0xbd7c, lsl 16
		movk w9, 0x4efd                 // p0 = -0.061598767
		dup v23.4s, w9
	.loop:
		ldr q0, [x1], 16
		fmaxnm v0.4s, v0.4s, v4.4s
		fminnm v0.4s, v0.4s, v5.4s      // clamped linear [r, g, b, a]

		// Linear branch: v1 = 12.92 * x
		fmul v1.4s, v0.4s, v17.4s

		// Power branch: t = sqrt(sqrt(x)), Horner(t, p5..p0) -> v2
		fsqrt v3.4s, v0.4s
		fsqrt v3.4s, v3.4s
		fmul v2.4s, v18.4s, v3.4s
		fadd v2.4s, v2.4s, v19.4s
		fmul v2.4s, v2.4s, v3.4s
		fadd v2.4s, v2.4s, v20.4s
		fmul v2.4s, v2.4s, v3.4s
		fadd v2.4s, v2.4s, v21.4s
		fmul v2.4s, v2.4s, v3.4s
		fadd v2.4s, v2.4s, v22.4s
		fmul v2.4s, v2.4s, v3.4s
		fadd v2.4s, v2.4s, v23.4s

		// Select linear if x <= 0.0031308 else poly
		fcmge v3.4s, v16.4s, v0.4s
		bsl v3.16b, v1.16b, v2.16b      // v3 = sRGB for all 4 lanes

		// Restore linear alpha in lane 3
		ins v3.s[3], v0.s[3]

		// Clamp [0, 1], * 255 + 0.5, pack to u8
		fmaxnm v3.4s, v3.4s, v4.4s
		fminnm v3.4s, v3.4s, v5.4s
		fmul v3.4s, v3.4s, v6.4s
		fadd v3.4s, v3.4s, v7.4s
		fcvtzs v3.4s, v3.4s
		xtn v3.4h, v3.4s
		xtn v3.8b, v3.8h
		str s3, [x0], 4
		subs x2, x2, 1
		b.ne .loop
	.done:
		ret

		align 4
		// color_mat3x3_f32x4(dst=x0, src=x1, mat3x3=x2, pixel_count=x3)
		// Row-major 3x3 color matrix [m00,m01,m02, m10,m11,m12, m20,m21,m22]; preserves alpha bit-for-bit.
	color_mat3x3_f32x4:
		cbz x3, .done
		// Build col0=[m00,m10,m20,0], col1=[m01,m11,m21,0], col2=[m02,m12,m22,0]
		movi v4.4s, 0
		movi v5.4s, 0
		movi v6.4s, 0
		ldr w9, [x2, 0]
		ins v4.s[0], w9
		ldr w9, [x2, 12]
		ins v4.s[1], w9
		ldr w9, [x2, 24]
		ins v4.s[2], w9

		ldr w9, [x2, 4]
		ins v5.s[0], w9
		ldr w9, [x2, 16]
		ins v5.s[1], w9
		ldr w9, [x2, 28]
		ins v5.s[2], w9

		ldr w9, [x2, 8]
		ins v6.s[0], w9
		ldr w9, [x2, 20]
		ins v6.s[1], w9
		ldr w9, [x2, 32]
		ins v6.s[2], w9
	.loop:
		ldr q0, [x1], 16
		fmul v1.4s, v4.4s, v0.s[0]
		fmul v2.4s, v5.4s, v0.s[1]
		fadd v1.4s, v1.4s, v2.4s
		fmul v3.4s, v6.4s, v0.s[2]
		fadd v1.4s, v1.4s, v3.4s
		ins v1.s[3], v0.s[3]
		str q1, [x0], 16
		subs x3, x3, 1
		b.ne .loop
	.done:
		ret

		align 4
		// blur1d_h_f32x4(desc=x0)
		// Separable 1D horizontal blur over width*height f32x4 pixels with clamp-to-edge boundaries.
	blur1d_h_f32x4:
		stp x19, x20, [sp, -64]!
		stp x21, x22, [sp, 16]
		stp x23, x24, [sp, 32]
		stp x25, x26, [sp, 48]

		ldr x19, [x0, BlurDesc.dst]
		ldr x20, [x0, BlurDesc.src]
		ldr x21, [x0, BlurDesc.weights]
		ldr x22, [x0, BlurDesc.width]
		ldr x23, [x0, BlurDesc.height]
		ldr x24, [x0, BlurDesc.radius]

		cbz x22, .done
		cbz x23, .done
		lsl x25, x24, 1
		add x25, x25, 1                 // klen = 2*radius + 1
		sub x26, x22, 1                 // max_x = width - 1
		lsl x9, x22, 4                  // row_bytes = width * 16

		mov x10, 0                      // y
	.y_loop:
		mov x11, 0                      // x
	.x_loop:
		movi v0.4s, 0                   // acc
		mov x12, 0                      // i = 0..klen-1
	.k_loop:
		add x13, x11, x12
		subs x13, x13, x24              // sx = x + i - radius
		csel x13, xzr, x13, lt          // clamp >= 0
		cmp x13, x26
		csel x13, x26, x13, gt          // clamp <= width - 1

		ldr q1, [x20, x13, lsl 4]       // src pixel
		ldr s2, [x21, x12, lsl 2]       // weight
		fmul v1.4s, v1.4s, v2.s[0]
		fadd v0.4s, v0.4s, v1.4s

		add x12, x12, 1
		cmp x12, x25
		b.lo .k_loop

		str q0, [x19, x11, lsl 4]
		add x11, x11, 1
		cmp x11, x22
		b.lo .x_loop

		add x19, x19, x9
		add x20, x20, x9
		add x10, x10, 1
		cmp x10, x23
		b.lo .y_loop
	.done:
		ldp x25, x26, [sp, 48]
		ldp x23, x24, [sp, 32]
		ldp x21, x22, [sp, 16]
		ldp x19, x20, [sp], 64
		ret

		align 4
		// blur1d_v_f32x4(desc=x0)
		// Separable 1D vertical blur over width*height f32x4 pixels with clamp-to-edge boundaries.
	blur1d_v_f32x4:
		stp x19, x20, [sp, -64]!
		stp x21, x22, [sp, 16]
		stp x23, x24, [sp, 32]
		stp x25, x26, [sp, 48]

		ldr x19, [x0, BlurDesc.dst]
		ldr x20, [x0, BlurDesc.src]
		ldr x21, [x0, BlurDesc.weights]
		ldr x22, [x0, BlurDesc.width]
		ldr x23, [x0, BlurDesc.height]
		ldr x24, [x0, BlurDesc.radius]

		cbz x22, .done
		cbz x23, .done
		lsl x25, x24, 1
		add x25, x25, 1                 // klen = 2*radius + 1
		sub x26, x23, 1                 // max_y = height - 1
		lsl x9, x22, 4                  // row_bytes = width * 16

		mov x10, 0                      // y
	.y_loop:
		mov x11, 0                      // x
	.x_loop:
		movi v0.4s, 0                   // acc
		mov x12, 0                      // i = 0..klen-1
	.k_loop:
		add x13, x10, x12
		subs x13, x13, x24              // sy = y + i - radius
		csel x13, xzr, x13, lt          // clamp >= 0
		cmp x13, x26
		csel x13, x26, x13, gt          // clamp <= height - 1

		madd x14, x13, x9, x20
		ldr q1, [x14, x11, lsl 4]       // src[sy, x]
		ldr s2, [x21, x12, lsl 2]       // weight
		fmul v1.4s, v1.4s, v2.s[0]
		fadd v0.4s, v0.4s, v1.4s

		add x12, x12, 1
		cmp x12, x25
		b.lo .k_loop

		str q0, [x19, x11, lsl 4]
		add x11, x11, 1
		cmp x11, x22
		b.lo .x_loop

		add x19, x19, x9
		add x10, x10, 1
		cmp x10, x23
		b.lo .y_loop
	.done:
		ldp x25, x26, [sp, 48]
		ldp x23, x24, [sp, 32]
		ldp x21, x22, [sp, 16]
		ldp x19, x20, [sp], 64
		ret

		align 4
		// atrous_5x5_f32x4(desc=x0)
		// 5x5 A-Trous edge-stopping bilateral filter with B3-spline kernel [1/16, 1/4, 3/8, 1/4, 1/16]
		// and optional normal (f32x4) and depth (f32) guides.
	atrous_5x5_f32x4:
		stp x19, x20, [sp, -96]!
		stp x21, x22, [sp, 16]
		stp x23, x24, [sp, 32]
		stp x25, x26, [sp, 48]
		stp x27, x29, [sp, 64]

		ldr x19, [x0, AtrousDesc.dst]
		ldr x20, [x0, AtrousDesc.src]
		ldr x21, [x0, AtrousDesc.normal]
		ldr x22, [x0, AtrousDesc.depth]
		ldr x23, [x0, AtrousDesc.width]
		ldr x24, [x0, AtrousDesc.height]
		ldr x25, [x0, AtrousDesc.step_size]

		cbz x23, .done
		cbz x24, .done

		// Compute inv_sig2_c (s16), inv_sig2_n (s17), inv_sig2_z (s18); 0.0 if disabled
		fmov s0, 1.0
		movi v16.4s, 0
		movi v17.4s, 0
		movi v18.4s, 0

		ldr s1, [x0, AtrousDesc.sigma_c]
		fcmp s1, 0.0
		b.le .skip_sc
		fmul s1, s1, s1
		fdiv s16, s0, s1
	.skip_sc:
		cbz x21, .skip_sn
		ldr s1, [x0, AtrousDesc.sigma_n]
		fcmp s1, 0.0
		b.le .skip_sn
		fmul s1, s1, s1
		fdiv s17, s0, s1
	.skip_sn:
		cbz x22, .skip_sz
		ldr s1, [x0, AtrousDesc.sigma_z]
		fcmp s1, 0.0
		b.le .skip_sz
		fmul s1, s1, s1
		fdiv s18, s0, s1
	.skip_sz:
		// exp(-t) constants in s19..s26
		movz w9, 0x3fb8, lsl 16
		movk w9, 0xaa3b
		fmov s19, w9                    // log2(e)
		movz w9, 0x3f31, lsl 16
		movk w9, 0x7218
		fmov s20, w9                    // ln(2)
		movz w9, 0xbc08, lsl 16
		movk w9, 0x8889
		fmov s21, w9                    // -1/120
		movz w9, 0x3d2a, lsl 16
		movk w9, 0xaaab
		fmov s22, w9                    // 1/24
		movz w9, 0xbe2a, lsl 16
		movk w9, 0xaaab
		fmov s23, w9                    // -1/6
		fmov s24, 0.5
		fmov s25, -1.0
		fmov s26, 1.0
		movz w9, 0x42b0, lsl 16         // 88.0f
		fmov s27, w9

		addr x26, _b3_kernel
		sub x27, x23, 1                 // max_x
		sub x29, x24, 1                 // max_y

		mov x10, 0                      // y
	.y_loop:
		mov x11, 0                      // x
	.x_loop:
		// Center pixel index: idx = y * width + x
		madd x9, x10, x23, x11
		ldr q4, [x20, x9, lsl 4]        // c_p
		cbz x21, .no_np
		ldr q5, [x21, x9, lsl 4]        // n_p
	.no_np:
		cbz x22, .no_zp
		ldr s6, [x22, x9, lsl 2]        // z_p
	.no_zp:
		movi v0.4s, 0                   // sum_rgba
		movi v7.4s, 0                   // sum_w (in s7)

		mov x12, 0                      // ky_idx = 0..4
	.ky_loop:
		sub x13, x12, 2                 // ky = ky_idx - 2
		mul x13, x13, x25               // ky * step
		adds x13, x10, x13              // sy
		csel x13, xzr, x13, lt
		cmp x13, x29
		csel x13, x29, x13, gt
		mul x13, x13, x23               // sy * width
		ldr s3, [x26, x12, lsl 2]       // h[ky_idx]

		mov x14, 0                      // kx_idx = 0..4
	.kx_loop:
		sub x15, x14, 2                 // kx = kx_idx - 2
		mul x15, x15, x25               // kx * step
		adds x15, x11, x15              // sx
		csel x15, xzr, x15, lt
		cmp x15, x27
		csel x15, x27, x15, gt
		add x15, x13, x15               // q_idx = sy * width + sx

		ldr q1, [x20, x15, lsl 4]       // c_q
		// d_c = ||c_q.rgb - c_p.rgb||^2
		fsub v2.4s, v1.4s, v4.4s
		fmul v2.4s, v2.4s, v2.4s
		mov s3, v2.s[1]
		mov w9, v2.s[2]
		fadd s2, s2, s3
		fmov s3, w9
		fadd s2, s2, s3
		fmul s2, s2, s16                // t = d_c * inv_sig2_c

		cbz x21, .no_nq
		ldr q3, [x21, x15, lsl 4]       // n_q
		fsub v3.4s, v3.4s, v5.4s
		fmul v3.4s, v3.4s, v3.4s
		mov w9, v3.s[1]
		fmov s1, w9
		mov w9, v3.s[2]
		fadd s3, s3, s1
		fmov s1, w9
		fadd s3, s3, s1
		fmul s3, s3, s17
		fadd s2, s2, s3
		ldr q1, [x20, x15, lsl 4]       // reload c_q
	.no_nq:
		cbz x22, .no_zq
		ldr s3, [x22, x15, lsl 2]       // z_q
		fsub s3, s3, s6
		fmul s3, s3, s3
		fmul s3, s3, s18
		fadd s2, s2, s3
	.no_zq:
		// Compute w_edge = exp(-s2) into s2
		fcmp s2, 0.0
		b.le .exp_one
		fcmp s2, s27
		b.ge .exp_zero
		fmul s3, s2, s19                // t * log2(e)
		fadd s3, s3, s24                // + 0.5
		fcvtzs w9, s3                   // k = floor(...)
		scvtf s3, w9
		fmul s3, s3, s20                // k * ln(2)
		fsub s2, s2, s3                 // r = t - k*ln(2)
		// Horner exp(-r)
		fmul s3, s21, s2
		fadd s3, s3, s22
		fmul s3, s3, s2
		fadd s3, s3, s23
		fmul s3, s3, s2
		fadd s3, s3, s24
		fmul s3, s3, s2
		fadd s3, s3, s25
		fmul s3, s3, s2
		fadd s3, s3, s26
		// Scale by 2^-k
		mov w15, 127
		sub w15, w15, w9
		lsl w15, w15, 23
		fmov s2, w15
		fmul s2, s3, s2
		b .exp_done
	.exp_one:
		fmov s2, 1.0
		b .exp_done
	.exp_zero:
		movi v2.4s, 0
	.exp_done:
		// Multiply by w_h = h[ky_idx] * h[kx_idx]
		ldr s3, [x26, x12, lsl 2]
		fmul s2, s2, s3
		ldr s3, [x26, x14, lsl 2]
		fmul s2, s2, s3

		fadd s7, s7, s2
		fmul v1.4s, v1.4s, v2.s[0]
		fadd v0.4s, v0.4s, v1.4s

		add x14, x14, 1
		cmp x14, 5
		b.lo .kx_loop

		add x12, x12, 1
		cmp x12, 5
		b.lo .ky_loop

		// dst[p] = sum_rgba / sum_w
		fdiv s7, s26, s7
		fmul v0.4s, v0.4s, v7.s[0]
		madd x9, x10, x23, x11
		str q0, [x19, x9, lsl 4]

		add x11, x11, 1
		cmp x11, x23
		b.lo .x_loop

		add x10, x10, 1
		cmp x10, x24
		b.lo .y_loop
	.done:
		ldp x27, x29, [sp, 64]
		ldp x25, x26, [sp, 48]
		ldp x23, x24, [sp, 32]
		ldp x21, x22, [sp, 16]
		ldp x19, x20, [sp], 96
		ret

		align 4
		// swizzle_rb_row(pixels=x0, count=x1)
		// Swaps bytes 0 and 2 of each LE u32: 0xAARRGGBB <-> 0xAABBGGRR.
	swizzle_rb_row:
		cbz x1, .done
		addr x9, _rb_mask_neon
		ldr q2, [x9]
	.loop8:
		cmp x1, 8
		b.lo .check4
		ldp q0, q1, [x0]
		tbl v0.16b, {v0.16b}, v2.16b
		tbl v1.16b, {v1.16b}, v2.16b
		stp q0, q1, [x0], 32
		sub x1, x1, 8
		b .loop8
	.check4:
		cmp x1, 4
		b.lo .tail
		ldr q0, [x0]
		tbl v0.16b, {v0.16b}, v2.16b
		str q0, [x0], 16
		sub x1, x1, 4
	.tail:
		cbz x1, .done
	.tail_loop:
		ldrb w10, [x0, 0]
		ldrb w11, [x0, 2]
		strb w11, [x0, 0]
		strb w10, [x0, 2]
		add x0, x0, 4
		subs x1, x1, 1
		b.ne .tail_loop
	.done:
		ret

		align 4
		// swizzle_rb_rect(pixels=x0, stride_px=x1, width=x2, height=x3)
	swizzle_rb_rect:
		cbz x2, .rdone
		cbz x3, .rdone
		lsl x12, x1, 2
		addr x9, _rb_mask_neon
		ldr q2, [x9]
	.rrow:
		mov x13, x0
		mov x1, x2
	.rloop8:
		cmp x1, 8
		b.lo .rcheck4
		ldp q0, q1, [x13]
		tbl v0.16b, {v0.16b}, v2.16b
		tbl v1.16b, {v1.16b}, v2.16b
		stp q0, q1, [x13], 32
		sub x1, x1, 8
		b .rloop8
	.rcheck4:
		cmp x1, 4
		b.lo .rtail
		ldr q0, [x13]
		tbl v0.16b, {v0.16b}, v2.16b
		str q0, [x13], 16
		sub x1, x1, 4
	.rtail:
		cbz x1, .rnext
	.rtail_loop:
		ldrb w10, [x13, 0]
		ldrb w11, [x13, 2]
		strb w11, [x13, 0]
		strb w10, [x13, 2]
		add x13, x13, 4
		subs x1, x1, 1
		b.ne .rtail_loop
	.rnext:
		add x0, x0, x12
		subs x3, x3, 1
		b.ne .rrow
	.rdone:
		ret

		align 4
		// fill_u32_rect(pixels=x0, stride_px=x1, dims_wh=x2 (w | h<<32), color=w3)
	fill_u32_rect:
		mov w12, w2
		lsr x13, x2, 32
		cbz w12, .fdone
		cbz x13, .fdone
		lsl x1, x1, 2
		dup v0.4s, w3
	.frow:
		mov x9, x0
		mov x10, x12
	.floop8:
		cmp x10, 8
		b.lo .fcheck4
		stp q0, q0, [x9], 32
		sub x10, x10, 8
		b .floop8
	.fcheck4:
		cmp x10, 4
		b.lo .ftail
		str q0, [x9], 16
		sub x10, x10, 4
	.ftail:
		cbz x10, .fnext
	.ftail_loop:
		str w3, [x9], 4
		subs x10, x10, 1
		b.ne .ftail_loop
	.fnext:
		add x0, x0, x1
		subs x13, x13, 1
		b.ne .frow
	.fdone:
		ret

		align 4
		// premul_rgba8_to_bgra8(dst=x0, src=x1, count=x2)
		// Straight RGBA8 -> premultiplied BGRA8 (LE 0xAARRGGBB), in-place safe.
	premul_rgba8_to_bgra8:
		cbz x2, .done
		cmp x2, 8
		b.lo .tail
		movi v16.8h, 128
	.bulk:
		ld4 {v0.8b, v1.8b, v2.8b, v3.8b}, [x1]
		add x1, x1, 32
		uxtl v4.8h, v0.8b
		uxtl v5.8h, v1.8b
		uxtl v6.8h, v2.8b
		uxtl v7.8h, v3.8b
		mul v4.8h, v4.8h, v7.8h
		add v4.8h, v4.8h, v16.8h
		ushr v8.8h, v4.8h, 8
		add v4.8h, v4.8h, v8.8h
		ushr v4.8h, v4.8h, 8
		mul v5.8h, v5.8h, v7.8h
		add v5.8h, v5.8h, v16.8h
		ushr v8.8h, v5.8h, 8
		add v5.8h, v5.8h, v8.8h
		ushr v5.8h, v5.8h, 8
		mul v6.8h, v6.8h, v7.8h
		add v6.8h, v6.8h, v16.8h
		ushr v8.8h, v6.8h, 8
		add v6.8h, v6.8h, v8.8h
		ushr v6.8h, v6.8h, 8
		xtn v0.8b, v6.8h
		xtn v1.8b, v5.8h
		xtn v2.8b, v4.8h
		st4 {v0.8b, v1.8b, v2.8b, v3.8b}, [x0]
		add x0, x0, 32
		sub x2, x2, 8
		cmp x2, 8
		b.hs .bulk
	.tail:
		cbz x2, .done
	.tail_loop:
		ldrb w3, [x1, 0]
		ldrb w4, [x1, 1]
		ldrb w5, [x1, 2]
		ldrb w6, [x1, 3]
		add x1, x1, 4
		mul w7, w5, w6
		add w7, w7, 128
		lsr w8, w7, 8
		add w7, w7, w8
		lsr w7, w7, 8
		mul w9, w4, w6
		add w9, w9, 128
		lsr w8, w9, 8
		add w9, w9, w8
		lsr w9, w9, 8
		mul w10, w3, w6
		add w10, w10, 128
		lsr w8, w10, 8
		add w10, w10, w8
		lsr w10, w10, 8
		strb w7, [x0, 0]
		strb w9, [x0, 1]
		strb w10, [x0, 2]
		strb w6, [x0, 3]
		add x0, x0, 4
		subs x2, x2, 1
		b.ne .tail_loop
	.done:
		ret

		align 4
		// unpremul_bgra8_to_rgba8(dst=x0, src=x1, count=x2)
		// Premultiplied BGRA8 -> straight RGBA8 with exact rounding and clamping; in-place safe.
	unpremul_bgra8_to_rgba8:
		cbz x2, .done
	.loop:
		ldrb w3, [x1, 0]
		ldrb w4, [x1, 1]
		ldrb w5, [x1, 2]
		ldrb w6, [x1, 3]
		add x1, x1, 4
		cbz w6, .zero
		cmp w6, 255
		b.ne .div
		strb w5, [x0, 0]
		strb w4, [x0, 1]
		strb w3, [x0, 2]
		strb w6, [x0, 3]
		b .next
	.zero:
		str wzr, [x0]
		b .next
	.div:
		movz w9, 255
		lsr w7, w6, 1
		madd w8, w5, w9, w7
		udiv w8, w8, w6
		cmp w8, w9
		csel w8, w9, w8, hi
		strb w8, [x0, 0]
		madd w8, w4, w9, w7
		udiv w8, w8, w6
		cmp w8, w9
		csel w8, w9, w8, hi
		strb w8, [x0, 1]
		madd w8, w3, w9, w7
		udiv w8, w8, w6
		cmp w8, w9
		csel w8, w9, w8, hi
		strb w8, [x0, 2]
		strb w6, [x0, 3]
	.next:
		add x0, x0, 4
		subs x2, x2, 1
		b.ne .loop
	.done:
		ret
	end

elseif_arch x86_64
	region text, requires=sse2
	if_abi win64_x64
		rgba8_to_f32x4_linear:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _rgba8_to_f32x4_linear_sysv
			pop rsi
			pop rdi
			ret

		f32x4_to_rgba8_linear:
			push rdi
			push rsi
			sub rsp, 40
			movdqu oword [rsp + 0], xmm6
			movdqu oword [rsp + 16], xmm7
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _f32x4_to_rgba8_linear_sysv
			movdqu xmm6, oword [rsp + 0]
			movdqu xmm7, oword [rsp + 16]
			add rsp, 40
			pop rsi
			pop rdi
			ret

		rgba8_srgb_to_f32x4:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _rgba8_srgb_to_f32x4_sysv
			pop rsi
			pop rdi
			ret

		f32x4_to_rgba8_srgb:
			push rdi
			push rsi
			sub rsp, 168
			movdqu oword [rsp + 0], xmm6
			movdqu oword [rsp + 16], xmm7
			movdqu oword [rsp + 32], xmm8
			movdqu oword [rsp + 48], xmm9
			movdqu oword [rsp + 64], xmm10
			movdqu oword [rsp + 80], xmm11
			movdqu oword [rsp + 96], xmm12
			movdqu oword [rsp + 112], xmm13
			movdqu oword [rsp + 128], xmm14
			movdqu oword [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _f32x4_to_rgba8_srgb_sysv
			movdqu xmm6, oword [rsp + 0]
			movdqu xmm7, oword [rsp + 16]
			movdqu xmm8, oword [rsp + 32]
			movdqu xmm9, oword [rsp + 48]
			movdqu xmm10, oword [rsp + 64]
			movdqu xmm11, oword [rsp + 80]
			movdqu xmm12, oword [rsp + 96]
			movdqu xmm13, oword [rsp + 112]
			movdqu xmm14, oword [rsp + 128]
			movdqu xmm15, oword [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret

		color_mat3x3_f32x4:
			push rdi
			push rsi
			sub rsp, 24
			movdqu oword [rsp + 0], xmm6
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _color_mat3x3_f32x4_sysv
			movdqu xmm6, oword [rsp + 0]
			add rsp, 24
			pop rsi
			pop rdi
			ret

		blur1d_h_f32x4:
			push rdi
			push rsi
			mov rdi, rcx
			call _blur1d_h_f32x4_sysv
			pop rsi
			pop rdi
			ret

		blur1d_v_f32x4:
			push rdi
			push rsi
			mov rdi, rcx
			call _blur1d_v_f32x4_sysv
			pop rsi
			pop rdi
			ret

		atrous_5x5_f32x4:
			push rdi
			push rsi
			sub rsp, 168
			movdqu oword [rsp + 0], xmm6
			movdqu oword [rsp + 16], xmm7
			movdqu oword [rsp + 32], xmm8
			movdqu oword [rsp + 48], xmm9
			movdqu oword [rsp + 64], xmm10
			movdqu oword [rsp + 80], xmm11
			movdqu oword [rsp + 96], xmm12
			movdqu oword [rsp + 112], xmm13
			movdqu oword [rsp + 128], xmm14
			movdqu oword [rsp + 144], xmm15
			mov rdi, rcx
			call _atrous_5x5_f32x4_sysv
			movdqu xmm6, oword [rsp + 0]
			movdqu xmm7, oword [rsp + 16]
			movdqu xmm8, oword [rsp + 32]
			movdqu xmm9, oword [rsp + 48]
			movdqu xmm10, oword [rsp + 64]
			movdqu xmm11, oword [rsp + 80]
			movdqu xmm12, oword [rsp + 96]
			movdqu xmm13, oword [rsp + 112]
			movdqu xmm14, oword [rsp + 128]
			movdqu xmm15, oword [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret

		swizzle_rb_row:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			call _swizzle_rb_row_sse2_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret

		swizzle_rb_rect:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _swizzle_rb_rect_sse2_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret

		fill_u32_rect:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _fill_u32_rect_sse2_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret

		premul_rgba8_to_bgra8:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _premul_rgba8_to_bgra8_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret

		unpremul_bgra8_to_rgba8:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _unpremul_bgra8_to_rgba8_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
	end

	// rgba8_to_f32x4_linear(dst=rdi, src=rsi, pixel_count=rdx)
	if_abi win64_x64
		_rgba8_to_f32x4_linear_sysv:
		else
		rgba8_to_f32x4_linear:
	end
		test rdx, rdx
		jz .done
		pxor xmm4, xmm4
		mov eax, 0x3b808081             // 1.0f / 255.0f
		movd xmm5, eax
		shufps xmm5, xmm5, 0
	.v4:
		cmp rdx, 4
		jb .v1
		movdqu xmm0, oword [rsi]        // 16 u8 = 4 RGBA8 pixels
		add rsi, 16
		movdqa xmm1, xmm0
		punpcklbw xmm0, xmm4            // 8 u16 (pixels 0, 1)
		punpckhbw xmm1, xmm4            // 8 u16 (pixels 2, 3)

		movdqa xmm2, xmm0
		punpcklwd xmm0, xmm4            // pixel 0 (4 u32)
		punpckhwd xmm2, xmm4            // pixel 1 (4 u32)
		cvtdq2ps xmm0, xmm0
		cvtdq2ps xmm2, xmm2
		mulps xmm0, xmm5
		mulps xmm2, xmm5
		movups oword [rdi + 0], xmm0
		movups oword [rdi + 16], xmm2

		movdqa xmm3, xmm1
		punpcklwd xmm1, xmm4            // pixel 2
		punpckhwd xmm3, xmm4            // pixel 3
		cvtdq2ps xmm1, xmm1
		cvtdq2ps xmm3, xmm3
		mulps xmm1, xmm5
		mulps xmm3, xmm5
		movups oword [rdi + 32], xmm1
		movups oword [rdi + 48], xmm3

		add rdi, 64
		sub rdx, 4
		jmp .v4
	.v1:
		test rdx, rdx
		jz .done
		movd xmm0, dword [rsi]
		add rsi, 4
		punpcklbw xmm0, xmm4
		punpcklwd xmm0, xmm4
		cvtdq2ps xmm0, xmm0
		mulps xmm0, xmm5
		movups oword [rdi], xmm0
		add rdi, 16
		dec rdx
		jmp .v1
	.done:
		ret

		// f32x4_to_rgba8_linear(dst=rdi, src=rsi, pixel_count=rdx)
		if_abi win64_x64
		_f32x4_to_rgba8_linear_sysv:
		else
		f32x4_to_rgba8_linear:
		end
		test rdx, rdx
		jz .done
		xorps xmm4, xmm4                // 0.0f
		mov eax, 0x3f800000
		movd xmm5, eax
		shufps xmm5, xmm5, 0            // 1.0f
		mov eax, 0x437f0000
		movd xmm6, eax
		shufps xmm6, xmm6, 0            // 255.0f
		mov eax, 0x3f000000
		movd xmm7, eax
		shufps xmm7, xmm7, 0            // 0.5f
	.v4:
		cmp rdx, 4
		jb .v1
		movups xmm0, oword [rsi + 0]
		movups xmm1, oword [rsi + 16]
		movups xmm2, oword [rsi + 32]
		movups xmm3, oword [rsi + 48]
		add rsi, 64

		maxps xmm0, xmm4
		minps xmm0, xmm5
		mulps xmm0, xmm6
		addps xmm0, xmm7
		cvttps2dq xmm0, xmm0

		maxps xmm1, xmm4
		minps xmm1, xmm5
		mulps xmm1, xmm6
		addps xmm1, xmm7
		cvttps2dq xmm1, xmm1

		maxps xmm2, xmm4
		minps xmm2, xmm5
		mulps xmm2, xmm6
		addps xmm2, xmm7
		cvttps2dq xmm2, xmm2

		maxps xmm3, xmm4
		minps xmm3, xmm5
		mulps xmm3, xmm6
		addps xmm3, xmm7
		cvttps2dq xmm3, xmm3

		packssdw xmm0, xmm1
		packssdw xmm2, xmm3
		packuswb xmm0, xmm2
		movdqu oword [rdi], xmm0
		add rdi, 16
		sub rdx, 4
		jmp .v4
	.v1:
		test rdx, rdx
		jz .done
		movups xmm0, oword [rsi]
		add rsi, 16
		maxps xmm0, xmm4
		minps xmm0, xmm5
		mulps xmm0, xmm6
		addps xmm0, xmm7
		cvttps2dq xmm0, xmm0
		packssdw xmm0, xmm0
		packuswb xmm0, xmm0
		movd dword [rdi], xmm0
		add rdi, 4
		dec rdx
		jmp .v1
	.done:
		ret

		// rgba8_srgb_to_f32x4(dst=rdi, src=rsi, pixel_count=rdx)
		if_abi win64_x64
		_rgba8_srgb_to_f32x4_sysv:
		else
		rgba8_srgb_to_f32x4:
		end
		test rdx, rdx
		jz .done
		lea r8, [rip + _srgb_to_lin_lut]
		mov eax, 0x3b808081             // 1.0f / 255.0f
		movd xmm2, eax
	.loop:
		movzx eax, byte [rsi + 0]
		movss xmm0, dword [r8 + rax * 4]
		movss dword [rdi + 0], xmm0
		movzx eax, byte [rsi + 1]
		movss xmm0, dword [r8 + rax * 4]
		movss dword [rdi + 4], xmm0
		movzx eax, byte [rsi + 2]
		movss xmm0, dword [r8 + rax * 4]
		movss dword [rdi + 8], xmm0
		movzx ecx, byte [rsi + 3]
		cvtsi2ss xmm1, ecx
		mulss xmm1, xmm2
		movss dword [rdi + 12], xmm1
		add rsi, 4
		add rdi, 16
		dec rdx
		jnz .loop
	.done:
		ret

		// f32x4_to_rgba8_srgb(dst=rdi, src=rsi, pixel_count=rdx)
		if_abi win64_x64
		_f32x4_to_rgba8_srgb_sysv:
		else
		f32x4_to_rgba8_srgb:
		end
		test rdx, rdx
		jz .done
		xorps xmm4, xmm4                // 0.0f
		mov eax, 0x3f800000
		movd xmm5, eax
		shufps xmm5, xmm5, 0            // 1.0f
		mov eax, 0x437f0000
		movd xmm6, eax
		shufps xmm6, xmm6, 0            // 255.0f
		mov eax, 0x3f000000
		movd xmm7, eax
		shufps xmm7, xmm7, 0            // 0.5f

		mov eax, 0x3b4d2e1c             // 0.0031308f
		movd xmm8, eax
		shufps xmm8, xmm8, 0
		mov eax, 0x414eb852             // 12.92f
		movd xmm9, eax
		shufps xmm9, xmm9, 0

		mov eax, 0xbd8147ab             // p5
		movd xmm10, eax
		shufps xmm10, xmm10, 0
		mov eax, 0x3e8c4585             // p4
		movd xmm11, eax
		shufps xmm11, xmm11, 0
		mov eax, 0xbf0f2208             // p3
		movd xmm12, eax
		shufps xmm12, xmm12, 0
		mov eax, 0x3f9f61be             // p2
		movd xmm13, eax
		shufps xmm13, xmm13, 0
		mov eax, 0x3e28a5a2             // p1
		movd xmm14, eax
		shufps xmm14, xmm14, 0
		mov eax, 0xbd7c4efd             // p0
		movd xmm15, eax
		shufps xmm15, xmm15, 0
	.loop:
		movups xmm0, oword [rsi]
		add rsi, 16
		maxps xmm0, xmm4
		minps xmm0, xmm5                // clamped linear [r, g, b, a]

		// Linear branch: xmm1 = 12.92 * x
		movaps xmm1, xmm0
		mulps xmm1, xmm9

		// Power branch: t = sqrt(sqrt(x)), Horner -> xmm2
		sqrtps xmm3, xmm0
		sqrtps xmm3, xmm3
		movaps xmm2, xmm10
		mulps xmm2, xmm3
		addps xmm2, xmm11
		mulps xmm2, xmm3
		addps xmm2, xmm12
		mulps xmm2, xmm3
		addps xmm2, xmm13
		mulps xmm2, xmm3
		addps xmm2, xmm14
		mulps xmm2, xmm3
		addps xmm2, xmm15

		// mask = (x <= 0.0031308)
		movaps xmm3, xmm0
		cmpps xmm3, xmm8, 2
		andps xmm1, xmm3
		andnps xmm3, xmm2
		orps xmm1, xmm3                 // xmm1 = sRGB for all 4 lanes

		// Preserve linear alpha in lane 3:
		// xmm1 = [sr, sg, sb, sa], xmm0 = [r, g, b, a]
		// Combine [sr, sg] from xmm1 and [sb, a] via shufps
		movaps xmm2, xmm1
		shufps xmm2, xmm0, 0xee         // [sb, sa, b, a]
		shufps xmm1, xmm2, 0xc4         // [sr, sg, sb, a]

		maxps xmm1, xmm4
		minps xmm1, xmm5
		mulps xmm1, xmm6
		addps xmm1, xmm7
		cvttps2dq xmm1, xmm1
		packssdw xmm1, xmm1
		packuswb xmm1, xmm1
		movd dword [rdi], xmm1
		add rdi, 4
		dec rdx
		jnz .loop
	.done:
		ret

		// color_mat3x3_f32x4(dst=rdi, src=rsi, mat3x3=rdx, pixel_count=rcx)
		if_abi win64_x64
		_color_mat3x3_f32x4_sysv:
		else
		color_mat3x3_f32x4:
		end
		test rcx, rcx
		jz .done
		// Build col0=[m00,m10,m20,0] in xmm3, col1=[m01,m11,m21,0] in xmm4, col2=[m02,m12,m22,0] in xmm5
		xorps xmm0, xmm0
		movss xmm3, dword [rdx + 0]
		movss xmm1, dword [rdx + 12]
		unpcklps xmm3, xmm1             // [m00, m10, 0, 0]
		movss xmm2, dword [rdx + 24]
		movlhps xmm3, xmm2              // [m00, m10, m20, 0]

		movss xmm4, dword [rdx + 4]
		movss xmm1, dword [rdx + 16]
		unpcklps xmm4, xmm1
		movss xmm2, dword [rdx + 28]
		movlhps xmm4, xmm2

		movss xmm5, dword [rdx + 8]
		movss xmm1, dword [rdx + 20]
		unpcklps xmm5, xmm1
		movss xmm2, dword [rdx + 32]
		movlhps xmm5, xmm2

		// Alpha mask [0, 0, 0, 0xFFFFFFFF] in xmm6
		pxor xmm6, xmm6
		mov eax, 0xffffffff
		movd xmm0, eax
		pslldq xmm0, 12
		movaps xmm6, xmm0
	.loop:
		movups xmm0, oword [rsi]
		add rsi, 16
		movaps xmm1, xmm0
		shufps xmm1, xmm1, 0x00         // r
		mulps xmm1, xmm3
		movaps xmm2, xmm0
		shufps xmm2, xmm2, 0x55         // g
		mulps xmm2, xmm4
		addps xmm1, xmm2
		movaps xmm2, xmm0
		shufps xmm2, xmm2, 0xaa         // b
		mulps xmm2, xmm5
		addps xmm1, xmm2
		movaps xmm2, xmm6               // [0, 0, 0, 0xFFFFFFFF]
		andnps xmm2, xmm1               // [r', g', b', 0] (clear -0.0 / NaN in lane 3)
		andps xmm0, xmm6                // [0, 0, 0, a]
		orps xmm2, xmm0                 // [r', g', b', a]
		movups oword [rdi], xmm2
		add rdi, 16
		dec rcx
		jnz .loop
	.done:
		ret

		// blur1d_h_f32x4(desc=rdi)
		if_abi win64_x64
		_blur1d_h_f32x4_sysv:
		else
		blur1d_h_f32x4:
		end
		push rbx
		push rbp
		push r12
		push r13
		push r14

		mov rbx, qword [rdi + BlurDesc.dst]
		mov rbp, qword [rdi + BlurDesc.src]
		mov r12, qword [rdi + BlurDesc.weights]
		mov r13, qword [rdi + BlurDesc.width]
		mov r14, qword [rdi + BlurDesc.height]
		mov r8, qword [rdi + BlurDesc.radius]

		test r13, r13
		jz .done
		test r14, r14
		jz .done

		lea r9, [r8 * 2 + 1]            // klen = 2*radius + 1
		lea r10, [r13 - 1]              // max_x = width - 1
		mov r11, r13
		shl r11, 4                      // row_bytes = width * 16

		xor esi, esi                    // y
	.y_loop:
		xor ecx, ecx                    // x
	.x_loop:
		xorps xmm0, xmm0                // acc
		xor edx, edx                    // i = 0..klen-1
	.k_loop:
		lea rax, [rcx + rdx]
		sub rax, r8                     // sx = x + i - radius
		test rax, rax
		jns .chk_hi
		xor eax, eax
	.chk_hi:
		cmp rax, r10
		jle .load_px
		mov rax, r10
	.load_px:
		shl rax, 4
		movups xmm1, oword [rbp + rax]
		movss xmm2, dword [r12 + rdx * 4]
		shufps xmm2, xmm2, 0
		mulps xmm1, xmm2
		addps xmm0, xmm1

		inc rdx
		cmp rdx, r9
		jb .k_loop

		mov rax, rcx
		shl rax, 4
		movups oword [rbx + rax], xmm0
		inc rcx
		cmp rcx, r13
		jb .x_loop

		add rbx, r11
		add rbp, r11
		inc rsi
		cmp rsi, r14
		jb .y_loop
	.done:
		pop r14
		pop r13
		pop r12
		pop rbp
		pop rbx
		ret

		// blur1d_v_f32x4(desc=rdi)
		if_abi win64_x64
		_blur1d_v_f32x4_sysv:
		else
		blur1d_v_f32x4:
		end
		push rbx
		push rbp
		push r12
		push r13
		push r14

		mov rbx, qword [rdi + BlurDesc.dst]
		mov rbp, qword [rdi + BlurDesc.src]
		mov r12, qword [rdi + BlurDesc.weights]
		mov r13, qword [rdi + BlurDesc.width]
		mov r14, qword [rdi + BlurDesc.height]
		mov r8, qword [rdi + BlurDesc.radius]

		test r13, r13
		jz .done
		test r14, r14
		jz .done

		lea r9, [r8 * 2 + 1]            // klen = 2*radius + 1
		lea r10, [r14 - 1]              // max_y = height - 1
		mov r11, r13
		shl r11, 4                      // row_bytes = width * 16

		xor esi, esi                    // y
	.y_loop:
		xor ecx, ecx                    // x
	.x_loop:
		xorps xmm0, xmm0                // acc
		xor edx, edx                    // i = 0..klen-1
	.k_loop:
		lea rax, [rsi + rdx]
		sub rax, r8                     // sy = y + i - radius
		test rax, rax
		jns .chk_hi
		xor eax, eax
	.chk_hi:
		cmp rax, r10
		jle .load_px
		mov rax, r10
	.load_px:
		imul rax, r11
		add rax, rbp
		mov rdi, rcx
		shl rdi, 4
		movups xmm1, oword [rax + rdi]
		movss xmm2, dword [r12 + rdx * 4]
		shufps xmm2, xmm2, 0
		mulps xmm1, xmm2
		addps xmm0, xmm1

		inc rdx
		cmp rdx, r9
		jb .k_loop

		mov rax, rcx
		shl rax, 4
		movups oword [rbx + rax], xmm0
		inc rcx
		cmp rcx, r13
		jb .x_loop

		add rbx, r11
		inc rsi
		cmp rsi, r14
		jb .y_loop
	.done:
		pop r14
		pop r13
		pop r12
		pop rbp
		pop rbx
		ret

		// atrous_5x5_f32x4(desc=rdi)
		if_abi win64_x64
		_atrous_5x5_f32x4_sysv:
		else
		atrous_5x5_f32x4:
		end
		sub rsp, 104
		mov qword [rsp + 72], rbx
		mov qword [rsp + 80], r12
		mov qword [rsp + 88], r13
		mov qword [rsp + 96], r14
		// Stack layout:
		//   [rsp +  0]: desc ptr
		//   [rsp +  8]: max_x (width - 1)
		//   [rsp + 16]: max_y (height - 1)
		//   [rsp + 24]: y
		//   [rsp + 32]: x
		//   [rsp + 40]: ky_idx
		//   [rsp + 48]: sy * width
		//   [rsp + 56]: _b3_kernel ptr
		//   [rsp + 64]: normal ptr
		mov qword [rsp + 0], rdi
		mov r13, qword [rdi + AtrousDesc.width]
		mov r14, qword [rdi + AtrousDesc.height]
		test r13, r13
		jz .done
		test r14, r14
		jz .done

		lea rax, [r13 - 1]
		mov qword [rsp + 8], rax
		lea rax, [r14 - 1]
		mov qword [rsp + 16], rax
		lea rax, [rip + _b3_kernel]
		mov qword [rsp + 56], rax

		mov rbx, qword [rdi + AtrousDesc.src]
		mov rax, qword [rdi + AtrousDesc.normal]
		mov qword [rsp + 64], rax
		mov r12, qword [rdi + AtrousDesc.depth]

		// Precompute inv_sig2_c (xmm8), inv_sig2_n (xmm9), inv_sig2_z (xmm10)
		xorps xmm8, xmm8
		xorps xmm9, xmm9
		xorps xmm10, xmm10
		mov eax, 0x3f800000
		movd xmm15, eax                 // 1.0f

		movss xmm0, dword [rdi + AtrousDesc.sigma_c]
		comiss xmm0, xmm8
		jbe .skip_sc
		mulss xmm0, xmm0
		movaps xmm8, xmm15
		divss xmm8, xmm0
	.skip_sc:
		cmp qword [rsp + 64], 0
		jz .skip_sn
		movss xmm0, dword [rdi + AtrousDesc.sigma_n]
		comiss xmm0, xmm9
		jbe .skip_sn
		mulss xmm0, xmm0
		movaps xmm9, xmm15
		divss xmm9, xmm0
	.skip_sn:
		test r12, r12
		jz .skip_sz
		movss xmm0, dword [rdi + AtrousDesc.sigma_z]
		comiss xmm0, xmm10
		jbe .skip_sz
		mulss xmm0, xmm0
		movaps xmm10, xmm15
		divss xmm10, xmm0
	.skip_sz:
		// exp constants in xmm11..xmm14:
		// xmm11 = log2(e), xmm12 = ln(2), xmm13 = 88.0f, xmm14 = 0.5f, xmm15 = 1.0f
		mov eax, 0x3fb8aa3b
		movd xmm11, eax
		mov eax, 0x3f317218
		movd xmm12, eax
		mov eax, 0x42b00000
		movd xmm13, eax
		mov eax, 0x3f000000
		movd xmm14, eax

		mov qword [rsp + 24], 0         // y = 0
	.y_loop:
		mov qword [rsp + 32], 0         // x = 0
	.x_loop:
		mov rax, qword [rsp + 24]
		imul rax, r13
		add rax, qword [rsp + 32]       // p_idx
		mov rcx, rax
		shl rcx, 4
		movups xmm4, oword [rbx + rcx]  // c_p
		mov rsi, qword [rsp + 64]
		test rsi, rsi
		jz .no_np
		movups xmm5, oword [rsi + rcx]  // n_p
	.no_np:
		test r12, r12
		jz .no_zp
		movss xmm6, dword [r12 + rax * 4] // z_p
	.no_zp:
		xorps xmm0, xmm0                // sum_rgba
		xorps xmm7, xmm7                // sum_w

		mov qword [rsp + 40], 0         // ky_idx = 0
	.ky_loop:
		mov rdi, qword [rsp + 0]
		mov r8, qword [rdi + AtrousDesc.step_size]
		mov rax, qword [rsp + 40]
		sub rax, 2
		imul rax, r8
		add rax, qword [rsp + 24]       // sy
		test rax, rax
		jns .sy_hi
		xor eax, eax
	.sy_hi:
		cmp rax, qword [rsp + 16]
		jle .sy_ok
		mov rax, qword [rsp + 16]
	.sy_ok:
		imul rax, r13
		mov qword [rsp + 48], rax       // sy * width

		xor r9d, r9d                    // kx_idx = 0..4
	.kx_loop:
		lea rax, [r9 - 2]
		imul rax, r8
		add rax, qword [rsp + 32]       // sx
		test rax, rax
		jns .sx_hi
		xor eax, eax
	.sx_hi:
		cmp rax, qword [rsp + 8]
		jle .sx_ok
		mov rax, qword [rsp + 8]
	.sx_ok:
		add rax, qword [rsp + 48]       // q_idx
		mov rcx, rax
		shl rcx, 4
		movups xmm1, oword [rbx + rcx]  // c_q

		// d_c = ||c_q.rgb - c_p.rgb||^2
		movaps xmm2, xmm1
		subps xmm2, xmm4
		mulps xmm2, xmm2
		movaps xmm3, xmm2
		shufps xmm3, xmm3, 0x55
		addss xmm2, xmm3
		movhlps xmm3, xmm2
		addss xmm2, xmm3
		mulss xmm2, xmm8                // t = d_c * inv_sig2_c

		mov rsi, qword [rsp + 64]
		test rsi, rsi
		jz .no_nq
		movups xmm3, oword [rsi + rcx]  // n_q
		subps xmm3, xmm5
		mulps xmm3, xmm3
		movaps xmm1, xmm3
		shufps xmm1, xmm1, 0x55
		addss xmm3, xmm1
		movhlps xmm1, xmm3
		addss xmm3, xmm1
		mulss xmm3, xmm9
		addss xmm2, xmm3
		movups xmm1, oword [rbx + rcx]  // reload c_q
	.no_nq:
		test r12, r12
		jz .no_zq
		movss xmm3, dword [r12 + rax * 4]
		subss xmm3, xmm6
		mulss xmm3, xmm3
		mulss xmm3, xmm10
		addss xmm2, xmm3
	.no_zq:
		// Compute w_edge = exp(-xmm2) into xmm2
		xorps xmm3, xmm3
		comiss xmm2, xmm3
		jbe .exp_one
		comiss xmm2, xmm13
		jae .exp_zero
		movaps xmm3, xmm2
		mulss xmm3, xmm11               // t * log2(e)
		addss xmm3, xmm14               // + 0.5
		cvttss2si eax, xmm3             // k
		cvtsi2ss xmm3, eax
		mulss xmm3, xmm12               // k * ln(2)
		subss xmm2, xmm3                // r = t - k*ln(2)
		// Horner exp(-r): ((((-1/120*r + 1/24)*r - 1/6)*r + 0.5)*r - 1.0)*r + 1.0
		mov edx, 0xbc088889
		movd xmm3, edx
		mulss xmm3, xmm2
		mov edx, 0x3d2aaaab
		movd xmm1, edx
		addss xmm3, xmm1
		mulss xmm3, xmm2
		mov edx, 0xbe2aaaab
		movd xmm1, edx
		addss xmm3, xmm1
		mulss xmm3, xmm2
		addss xmm3, xmm14
		mulss xmm3, xmm2
		subss xmm3, xmm15
		mulss xmm3, xmm2
		addss xmm3, xmm15
		// Scale by 2^-k
		mov edx, 127
		sub edx, eax
		shl edx, 23
		movd xmm2, edx
		mulss xmm2, xmm3
		movups xmm1, oword [rbx + rcx]  // reload c_q
		jmp .exp_done
	.exp_one:
		movaps xmm2, xmm15
		jmp .exp_done
	.exp_zero:
		xorps xmm2, xmm2
	.exp_done:
		// Multiply by w_h = h[ky_idx] * h[kx_idx]
		mov r10, qword [rsp + 56]
		mov r11, qword [rsp + 40]
		mulss xmm2, dword [r10 + r11 * 4]
		mulss xmm2, dword [r10 + r9 * 4]

		addss xmm7, xmm2
		shufps xmm2, xmm2, 0
		mulps xmm1, xmm2
		addps xmm0, xmm1

		inc r9
		cmp r9, 5
		jb .kx_loop

		inc qword [rsp + 40]
		cmp qword [rsp + 40], 5
		jb .ky_loop

		// dst[p] = sum_rgba / sum_w
		movaps xmm1, xmm15
		divss xmm1, xmm7
		shufps xmm1, xmm1, 0
		mulps xmm0, xmm1

		mov rdi, qword [rsp + 0]
		mov r10, qword [rdi + AtrousDesc.dst]
		mov rax, qword [rsp + 24]
		imul rax, r13
		add rax, qword [rsp + 32]
		shl rax, 4
		movups oword [r10 + rax], xmm0

		inc qword [rsp + 32]
		cmp qword [rsp + 32], r13
		jb .x_loop

		inc qword [rsp + 24]
		cmp qword [rsp + 24], r14
		jb .y_loop
	.done:
		mov r14, qword [rsp + 96]
		mov r13, qword [rsp + 88]
		mov r12, qword [rsp + 80]
		mov rbx, qword [rsp + 72]
		add rsp, 104
		ret

		align 4
		// swizzle_rb_row(pixels=rdi, count=rsi)
		if_abi win64_x64
		_swizzle_rb_row_sse2_sysv:
		else
		swizzle_rb_row:
		end
		test rsi, rsi
		jz .done
		movdqu xmm2, oword [rip + _rb_mask_sse2]
		cmp rsi, 4
		jb .tail
	.loop4:
		movdqu xmm0, oword [rdi]
		movdqa xmm1, xmm0
		pand xmm1, xmm2
		pxor xmm0, xmm1
		movdqa xmm3, xmm1
		pslld xmm1, 16
		psrld xmm3, 16
		por xmm0, xmm1
		por xmm0, xmm3
		movdqu oword [rdi], xmm0
		add rdi, 16
		sub rsi, 4
		cmp rsi, 4
		jae .loop4
	.tail:
		test rsi, rsi
		jz .done
	.tail_loop:
		movzx eax, byte [rdi]
		movzx ecx, byte [rdi + 2]
		mov byte [rdi], cl
		mov byte [rdi + 2], al
		add rdi, 4
		sub rsi, 1
		jnz .tail_loop
	.done:
		ret

		align 4
		// swizzle_rb_rect(pixels=rdi, stride_px=rsi, width=rdx, height=rcx)
		if_abi win64_x64
		_swizzle_rb_rect_sse2_sysv:
		else
		swizzle_rb_rect:
		end
		test rdx, rdx
		jz .done
		test rcx, rcx
		jz .done
		shl rsi, 2
		movdqu xmm2, oword [rip + _rb_mask_sse2]
	.row:
		mov r8, rdi
		mov r9, rdx
		cmp r9, 4
		jb .tail
	.loop4:
		movdqu xmm0, oword [r8]
		movdqa xmm1, xmm0
		pand xmm1, xmm2
		pxor xmm0, xmm1
		movdqa xmm3, xmm1
		pslld xmm1, 16
		psrld xmm3, 16
		por xmm0, xmm1
		por xmm0, xmm3
		movdqu oword [r8], xmm0
		add r8, 16
		sub r9, 4
		cmp r9, 4
		jae .loop4
	.tail:
		test r9, r9
		jz .next
	.tail_loop:
		movzx eax, byte [r8]
		movzx r10d, byte [r8 + 2]
		mov byte [r8], r10b
		mov byte [r8 + 2], al
		add r8, 4
		sub r9, 1
		jnz .tail_loop
	.next:
		add rdi, rsi
		sub rcx, 1
		jnz .row
	.done:
		ret

		align 4
		// fill_u32_rect(pixels=rdi, stride_px=rsi, dims_wh=rdx, color=ecx)
		if_abi win64_x64
		_fill_u32_rect_sse2_sysv:
		else
		fill_u32_rect:
		end
		mov eax, edx
		test eax, eax
		jz .done
		mov r8, rdx
		shr r8, 32
		test r8, r8
		jz .done
		shl rsi, 2
		movd xmm0, ecx
		pshufd xmm0, xmm0, 0
	.row:
		mov r9, rdi
		mov r10, rax
		cmp r10, 4
		jb .tail
	.loop4:
		movdqu oword [r9], xmm0
		add r9, 16
		sub r10, 4
		cmp r10, 4
		jae .loop4
	.tail:
		test r10, r10
		jz .next
	.tail_loop:
		mov dword [r9], ecx
		add r9, 4
		sub r10, 1
		jnz .tail_loop
	.next:
		add rdi, rsi
		sub r8, 1
		jnz .row
	.done:
		ret

		align 4
		// premul_rgba8_to_bgra8(dst=rdi, src=rsi, count=rdx)
		if_abi win64_x64
		_premul_rgba8_to_bgra8_sysv:
		else
		premul_rgba8_to_bgra8:
		end
		test rdx, rdx
		jz .done
		pxor xmm4, xmm4
		mov eax, 0x00800080
		movd xmm5, eax
		pshufd xmm5, xmm5, 0
		cmp rdx, 4
		jb .tail
	.loop4:
		movdqu xmm0, oword [rsi]
		movdqa xmm1, xmm0
		movdqa xmm2, xmm0
		punpcklbw xmm1, xmm4
		punpckhbw xmm2, xmm4
		movdqa xmm3, xmm1
		pshuflw xmm3, xmm3, 0xFF
		pshufhw xmm3, xmm3, 0xFF
		pmullw xmm1, xmm3
		paddw xmm1, xmm5
		movdqa xmm3, xmm1
		psrlw xmm3, 8
		paddw xmm1, xmm3
		psrlw xmm1, 8
		movdqa xmm3, xmm2
		pshuflw xmm3, xmm3, 0xFF
		pshufhw xmm3, xmm3, 0xFF
		pmullw xmm2, xmm3
		paddw xmm2, xmm5
		movdqa xmm3, xmm2
		psrlw xmm3, 8
		paddw xmm2, xmm3
		psrlw xmm2, 8
		packuswb xmm1, xmm2
		movdqu xmm2, oword [rip + _rb_mask_sse2]
		movdqa xmm3, xmm1
		pand xmm3, xmm2
		pxor xmm1, xmm3
		movdqa xmm2, xmm3
		pslld xmm3, 16
		psrld xmm2, 16
		por xmm1, xmm3
		por xmm1, xmm2
		pcmpeqd xmm2, xmm2
		pslld xmm2, 24
		movdqa xmm3, xmm0
		pand xmm3, xmm2
		pandn xmm2, xmm1
		por xmm2, xmm3
		movdqu oword [rdi], xmm2
		add rsi, 16
		add rdi, 16
		sub rdx, 4
		cmp rdx, 4
		jae .loop4
	.tail:
		test rdx, rdx
		jz .done
	.tail_loop:
		movzx r8d, byte [rsi]
		movzx ecx, byte [rsi + 1]
		movzx eax, byte [rsi + 2]
		movzx r9d, byte [rsi + 3]
		add rsi, 4
		imul r8d, r9d
		add r8d, 128
		mov r10d, r8d
		shr r10d, 8
		add r8d, r10d
		shr r8d, 8
		imul ecx, r9d
		add ecx, 128
		mov r10d, ecx
		shr r10d, 8
		add ecx, r10d
		shr ecx, 8
		imul eax, r9d
		add eax, 128
		mov r10d, eax
		shr r10d, 8
		add eax, r10d
		shr eax, 8
		mov byte [rdi], al
		mov byte [rdi + 1], cl
		mov byte [rdi + 2], r8b
		mov byte [rdi + 3], r9b
		add rdi, 4
		sub rdx, 1
		jnz .tail_loop
	.done:
		ret

		align 4
		// unpremul_bgra8_to_rgba8(dst=rdi, src=rsi, count=rdx)
		if_abi win64_x64
		_unpremul_bgra8_to_rgba8_sysv:
		else
		unpremul_bgra8_to_rgba8:
		end
		test rdx, rdx
		jz .done
		mov r11, rdx
	.loop:
		movzx r8d, byte [rsi]
		movzx r9d, byte [rsi + 1]
		movzx r10d, byte [rsi + 2]
		movzx ecx, byte [rsi + 3]
		add rsi, 4
		test ecx, ecx
		jz .zero
		cmp ecx, 255
		jne .div
		mov byte [rdi], r10b
		mov byte [rdi + 1], r9b
		mov byte [rdi + 2], r8b
		mov byte [rdi + 3], cl
		jmp .next
	.zero:
		mov dword [rdi], 0
		jmp .next
	.div:
		imul eax, r10d, 255
		mov edx, ecx
		shr edx, 1
		add eax, edx
		xor edx, edx
		div ecx
		cmp eax, 255
		jbe .r_ok
		mov eax, 255
	.r_ok:
		mov byte [rdi], al
		imul eax, r9d, 255
		mov edx, ecx
		shr edx, 1
		add eax, edx
		xor edx, edx
		div ecx
		cmp eax, 255
		jbe .g_ok
		mov eax, 255
	.g_ok:
		mov byte [rdi + 1], al
		imul eax, r8d, 255
		mov edx, ecx
		shr edx, 1
		add eax, edx
		xor edx, edx
		div ecx
		cmp eax, 255
		jbe .b_ok
		mov eax, 255
	.b_ok:
		mov byte [rdi + 2], al
		mov byte [rdi + 3], cl
	.next:
		add rdi, 4
		sub r11, 1
		jnz .loop
	.done:
		ret
	end

	region text_avx2, exec, requires=avx2
	if_abi win64_x64
		rgba8_to_f32x4_linear_avx2:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _rgba8_to_f32x4_linear_avx2_sysv
			pop rsi
			pop rdi
			ret

		f32x4_to_rgba8_linear_avx2:
			push rdi
			push rsi
			sub rsp, 40
			vmovdqu oword [rsp + 0], xmm6
			vmovdqu oword [rsp + 16], xmm7
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _f32x4_to_rgba8_linear_avx2_sysv
			vmovdqu xmm6, oword [rsp + 0]
			vmovdqu xmm7, oword [rsp + 16]
			add rsp, 40
			pop rsi
			pop rdi
			ret

		color_mat3x3_f32x4_avx2:
			push rdi
			push rsi
			sub rsp, 24
			vmovdqu oword [rsp + 0], xmm6
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _color_mat3x3_f32x4_avx2_sysv
			vmovdqu xmm6, oword [rsp + 0]
			add rsp, 24
			pop rsi
			pop rdi
			ret

		swizzle_rb_row_avx2:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			call _swizzle_rb_row_avx2_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret

		swizzle_rb_rect_avx2:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _swizzle_rb_rect_avx2_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret

		fill_u32_rect_avx2:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _fill_u32_rect_avx2_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
	end

	// rgba8_to_f32x4_linear_avx2(dst=rdi, src=rsi, pixel_count=rdx)
	if_abi win64_x64
		_rgba8_to_f32x4_linear_avx2_sysv:
		else
		rgba8_to_f32x4_linear_avx2:
	end
		test rdx, rdx
		jz .done
		mov eax, 0x3b808081             // 1.0f / 255.0f
		vmovd xmm0, eax
		vbroadcastss ymm0, xmm0
	.v2:
		cmp rdx, 2
		jb .v1
		vmovq xmm1, qword [rsi]
		add rsi, 8
		vpmovzxbd ymm1, xmm1
		vcvtdq2ps ymm1, ymm1
		vmulps ymm1, ymm1, ymm0
		vmovups yword [rdi], ymm1
		add rdi, 32
		sub rdx, 2
		jmp .v2
	.v1:
		test rdx, rdx
		jz .done
		vmovd xmm1, dword [rsi]
		vpmovzxbd xmm1, xmm1
		vcvtdq2ps xmm1, xmm1
		vmulps xmm1, xmm1, xmm0
		vmovups oword [rdi], xmm1
	.done:
		vzeroupper
		ret

		// f32x4_to_rgba8_linear_avx2(dst=rdi, src=rsi, pixel_count=rdx)
		if_abi win64_x64
		_f32x4_to_rgba8_linear_avx2_sysv:
		else
		f32x4_to_rgba8_linear_avx2:
		end
		test rdx, rdx
		jz .done
		vxorps ymm4, ymm4, ymm4
		mov eax, 0x3f800000
		vmovd xmm5, eax
		vbroadcastss ymm5, xmm5
		mov eax, 0x437f0000
		vmovd xmm6, eax
		vbroadcastss ymm6, xmm6
		mov eax, 0x3f000000
		vmovd xmm7, eax
		vbroadcastss ymm7, xmm7
	.v2:
		cmp rdx, 2
		jb .v1
		vmovups ymm1, yword [rsi]
		add rsi, 32
		vmaxps ymm1, ymm1, ymm4
		vminps ymm1, ymm1, ymm5
		vmulps ymm1, ymm1, ymm6
		vaddps ymm1, ymm1, ymm7
		vcvttps2dq ymm1, ymm1
		vextractf128 xmm2, ymm1, 1
		vpackssdw xmm1, xmm1, xmm2
		vpackuswb xmm1, xmm1, xmm1
		vmovq qword [rdi], xmm1
		add rdi, 8
		sub rdx, 2
		jmp .v2
	.v1:
		test rdx, rdx
		jz .done
		vmovups xmm1, oword [rsi]
		vmaxps xmm1, xmm1, xmm4
		vminps xmm1, xmm1, xmm5
		vmulps xmm1, xmm1, xmm6
		vaddps xmm1, xmm1, xmm7
		vcvttps2dq xmm1, xmm1
		vpackssdw xmm1, xmm1, xmm1
		vpackuswb xmm1, xmm1, xmm1
		vmovd dword [rdi], xmm1
	.done:
		vzeroupper
		ret

		// color_mat3x3_f32x4_avx2(dst=rdi, src=rsi, mat3x3=rdx, pixel_count=rcx)
		if_abi win64_x64
		_color_mat3x3_f32x4_avx2_sysv:
		else
		color_mat3x3_f32x4_avx2:
		end
		test rcx, rcx
		jz .done
		vmovss xmm3, dword [rdx + 0]
		vmovss xmm1, dword [rdx + 12]
		vunpcklps xmm3, xmm3, xmm1
		vmovss xmm2, dword [rdx + 24]
		vmovlhps xmm3, xmm3, xmm2
		vinsertf128 ymm3, ymm3, xmm3, 1

		vmovss xmm4, dword [rdx + 4]
		vmovss xmm1, dword [rdx + 16]
		vunpcklps xmm4, xmm4, xmm1
		vmovss xmm2, dword [rdx + 28]
		vmovlhps xmm4, xmm4, xmm2
		vinsertf128 ymm4, ymm4, xmm4, 1

		vmovss xmm5, dword [rdx + 8]
		vmovss xmm1, dword [rdx + 20]
		vunpcklps xmm5, xmm5, xmm1
		vmovss xmm2, dword [rdx + 32]
		vmovlhps xmm5, xmm5, xmm2
		vinsertf128 ymm5, ymm5, xmm5, 1

		mov eax, 0xffffffff
		vmovd xmm6, eax
		vpslldq xmm6, xmm6, 12
		vinsertf128 ymm6, ymm6, xmm6, 1
	.v2:
		cmp rcx, 2
		jb .v1
		vmovups ymm0, yword [rsi]
		add rsi, 32
		vshufps ymm1, ymm0, ymm0, 0x00
		vmulps ymm1, ymm1, ymm3
		vshufps ymm2, ymm0, ymm0, 0x55
		vmulps ymm2, ymm2, ymm4
		vaddps ymm1, ymm1, ymm2
		vshufps ymm2, ymm0, ymm0, 0xaa
		vmulps ymm2, ymm2, ymm5
		vaddps ymm1, ymm1, ymm2
		vandnps ymm1, ymm6, ymm1
		vandps ymm0, ymm0, ymm6
		vorps ymm1, ymm1, ymm0
		vmovups yword [rdi], ymm1
		add rdi, 32
		sub rcx, 2
		jmp .v2
	.v1:
		test rcx, rcx
		jz .done
		vmovups xmm0, oword [rsi]
		vshufps xmm1, xmm0, xmm0, 0x00
		vmulps xmm1, xmm1, xmm3
		vshufps xmm2, xmm0, xmm0, 0x55
		vmulps xmm2, xmm2, xmm4
		vaddps xmm1, xmm1, xmm2
		vshufps xmm2, xmm0, xmm0, 0xaa
		vmulps xmm2, xmm2, xmm5
		vaddps xmm1, xmm1, xmm2
		vandnps xmm1, xmm6, xmm1
		vandps xmm0, xmm0, xmm6
		vorps xmm1, xmm1, xmm0
		vmovups oword [rdi], xmm1
	.done:
		vzeroupper
		ret

		align 4
		// swizzle_rb_row_avx2(pixels=rdi, count=rsi)
		if_abi win64_x64
		_swizzle_rb_row_avx2_sysv:
		else
		swizzle_rb_row_avx2:
		end
		test rsi, rsi
		jz .done
		vmovdqu ymm1, ymmword [rip + _rb_mask_avx2]
		cmp rsi, 8
		jb .tail
	.loop8:
		vmovdqu ymm0, ymmword [rdi]
		vpshufb ymm0, ymm0, ymm1
		vmovdqu ymmword [rdi], ymm0
		add rdi, 32
		sub rsi, 8
		cmp rsi, 8
		jae .loop8
	.tail:
		test rsi, rsi
		jz .done
	.tail_loop:
		movzx eax, byte [rdi]
		movzx ecx, byte [rdi + 2]
		mov byte [rdi], cl
		mov byte [rdi + 2], al
		add rdi, 4
		sub rsi, 1
		jnz .tail_loop
	.done:
		vzeroupper
		ret

		align 4
		// swizzle_rb_rect_avx2(pixels=rdi, stride_px=rsi, width=rdx, height=rcx)
		if_abi win64_x64
		_swizzle_rb_rect_avx2_sysv:
		else
		swizzle_rb_rect_avx2:
		end
		test rdx, rdx
		jz .done
		test rcx, rcx
		jz .done
		shl rsi, 2
		vmovdqu ymm1, ymmword [rip + _rb_mask_avx2]
	.row:
		mov r8, rdi
		mov r9, rdx
		cmp r9, 8
		jb .tail
	.loop8:
		vmovdqu ymm0, ymmword [r8]
		vpshufb ymm0, ymm0, ymm1
		vmovdqu ymmword [r8], ymm0
		add r8, 32
		sub r9, 8
		cmp r9, 8
		jae .loop8
	.tail:
		test r9, r9
		jz .next
	.tail_loop:
		movzx eax, byte [r8]
		movzx r10d, byte [r8 + 2]
		mov byte [r8], r10b
		mov byte [r8 + 2], al
		add r8, 4
		sub r9, 1
		jnz .tail_loop
	.next:
		add rdi, rsi
		sub rcx, 1
		jnz .row
	.done:
		vzeroupper
		ret

		align 4
		// fill_u32_rect_avx2(pixels=rdi, stride_px=rsi, dims_wh=rdx, color=ecx)
		if_abi win64_x64
		_fill_u32_rect_avx2_sysv:
		else
		fill_u32_rect_avx2:
		end
		mov r11d, edx
		test r11d, r11d
		jz .done
		mov r8, rdx
		shr r8, 32
		test r8, r8
		jz .done
		shl rsi, 2
		vmovd xmm0, ecx
		vpbroadcastd ymm0, xmm0
	.row:
		mov r9, rdi
		mov r10, r11
		cmp r10, 8
		jb .check4
	.loop8:
		vmovdqu ymmword [r9], ymm0
		add r9, 32
		sub r10, 8
		cmp r10, 8
		jae .loop8
	.check4:
		cmp r10, 4
		jb .tail
		vmovdqu oword [r9], xmm0
		add r9, 16
		sub r10, 4
	.tail:
		test r10, r10
		jz .next
	.tail_loop:
		mov dword [r9], ecx
		add r9, 4
		sub r10, 1
		jnz .tail_loop
	.next:
		add rdi, rsi
		sub r8, 1
		jnz .row
	.done:
		vzeroupper
		ret
	end
else
	assert 0
end
