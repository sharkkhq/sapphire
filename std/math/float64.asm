// std/math/float64.asm — Layer 1: Dual-Arch Freestanding IEEE-754 f64 Math Library
// Dependencies: none (genuinely freestanding, zero OS, zero mutable global state)
// Regions: rodata, text, text_gp (opt-in GP-ABI wrappers)
// ABI:
//   FP-ABI routines:
//     aapcs64  : inputs d0 [, d1], output d0
//     sysv_x64 : inputs xmm0 [, xmm1], output xmm0 (baseline SSE2 only)
//   GP-ABI bit-pattern wrappers (annotated with hydro function signatures):
//     aapcs64  : input x0 (f64 bits), output x0 (f64 bits)
//     x86-64  : input abi.arg0 (f64 bits), output abi.ret0 (f64 bits)

module_version 1, 0, 0

// ---- Constants (offsets into _consts) ----
MF64_ONE        = 0
MF64_HALF       = 8
MF64_TWO        = 16
MF64_NEG_ONE    = 24
MF64_LN2_HI     = 32
MF64_LN2_LO     = 40
MF64_INV_LN2    = 48
MF64_LN2        = 56
MF64_PIO2_1     = 64
MF64_PIO2_2     = 72
MF64_PIO2_3     = 80
MF64_INV_PIO2   = 88
MF64_PI         = 96
MF64_PIO2       = 104
MF64_PIO4       = 112
MF64_THREE_PIO4 = 120
MF64_SQRT2      = 128
MF64_TAN_PI8    = 136
MF64_TAN_3PI8   = 144
MF64_EXP_MAX    = 152
MF64_EXP_MIN    = 160
MF64_TWO54      = 168
MF64_EXP2_MAX   = 176
MF64_EXP2_MIN   = 184
MF64_TANH_HI    = 192
MF64_TANH_LO    = 200
MF64_TANH_C1    = 208
MF64_TANH_C2    = 216
MF64_TANH_C3    = 224
MF64_SIG_HI     = 232
MF64_SIG_LO     = 240
MF64_QNAN       = 248
MF64_PINF       = 256
MF64_NINF       = 264
MF64_TWO52      = 272
MF64_TWO53      = 280
MF64_ZERO       = 288
MF64_SIGN_MASK  = 296
MF64_ABS_MASK   = 304
MF64_CBRT_MAGIC = 312

// ---- Contracts ----
if_arch aarch64
	contract abs_f64
		inputs    d0
		outputs   d0
		clobbers  v0
		stack_max 0
		stack_net 0
	end
	contract sqrt_f64
		inputs    d0
		outputs   d0
		clobbers  v0
		stack_max 0
		stack_net 0
	end
	contract floor_f64
		inputs    d0
		outputs   d0
		clobbers  v0
		stack_max 0
		stack_net 0
	end
	contract ceil_f64
		inputs    d0
		outputs   d0
		clobbers  v0
		stack_max 0
		stack_net 0
	end
	contract trunc_f64
		inputs    d0
		outputs   d0
		clobbers  v0
		stack_max 0
		stack_net 0
	end
	contract min_f64
		inputs    d0, d1
		outputs   d0
		clobbers  v0
		stack_max 0
		stack_net 0
	end
	contract max_f64
		inputs    d0, d1
		outputs   d0
		clobbers  v0
		stack_max 0
		stack_net 0
	end
	contract exp_f64
		inputs    d0
		outputs   d0
		clobbers  x0..x2, x9..x11, v0..v5, flags
		stack_max 0
		stack_net 0
	end
	contract exp2_f64
		inputs    d0
		outputs   d0
		clobbers  x0..x2, x9..x11, v0..v5, flags
		stack_max 0
		stack_net 0
	end
	contract log_f64
		inputs    d0
		outputs   d0
		clobbers  x0..x2, x9..x11, v0..v5, flags
		stack_max 0
		stack_net 0
	end
	contract log2_f64
		inputs    d0
		outputs   d0
		clobbers  x0..x2, x9..x11, v0..v5, flags
		stack_max 0
		stack_net 0
	end
	contract sin_f64
		inputs    d0
		outputs   d0
		clobbers  x0..x2, x9..x11, v0..v5, flags
		stack_max 0
		stack_net 0
	end
	contract cos_f64
		inputs    d0
		outputs   d0
		clobbers  x0..x2, x9..x11, v0..v5, flags
		stack_max 0
		stack_net 0
	end
	contract tan_f64
		inputs    d0
		outputs   d0
		clobbers  x0..x2, x9..x11, v0..v6, flags
		stack_max 0
		stack_net 0
	end
	contract atan_f64
		inputs    d0
		outputs   d0
		clobbers  x0..x2, x9..x11, v0..v5, flags
		stack_max 0
		stack_net 0
	end
	contract atan2_f64
		inputs    d0, d1
		outputs   d0
		clobbers  x0..x3, x9..x11, v0..v5, flags
		stack_max 32
		stack_net 0
	end
	contract pow_f64
		inputs    d0, d1
		outputs   d0
		clobbers  x0..x3, x9..x11, v0..v6, flags
		stack_max 32
		stack_net 0
	end
	contract tanh_f64
		inputs    d0
		outputs   d0
		clobbers  x0..x2, x9..x11, v0..v5, flags
		stack_max 32
		stack_net 0
	end
	contract sigmoid_f64
		inputs    d0
		outputs   d0
		clobbers  x0..x2, x9..x11, v0..v5, flags
		stack_max 32
		stack_net 0
	end
	contract asin_f64
		inputs    d0
		outputs   d0
		clobbers  x0..x3, x9..x11, v0..v5, flags
		stack_max 48
		stack_net 0
	end
	contract acos_f64
		inputs    d0
		outputs   d0
		clobbers  x0..x3, x9..x11, v0..v5, flags
		stack_max 48
		stack_net 0
	end
	contract hypot_f64
		inputs    d0, d1
		outputs   d0
		clobbers  x0..x2, x9, v0..v2, flags
		stack_max 0
		stack_net 0
	end
	contract cbrt_f64
		inputs    d0
		outputs   d0
		clobbers  x0..x3, x9..x11, v0..v4, flags
		stack_max 0
		stack_net 0
	end
	contract fmod_f64
		inputs    d0, d1
		outputs   d0
		clobbers  x0..x3, x9..x11, v0, flags
		stack_max 0
		stack_net 0
	end

	contract sin_f32
		inputs    s0
		outputs   s0
		clobbers  x0..x2, x9..x11, v0..v5, flags
		stack_max 16
		stack_net 0
	end
	contract cos_f32
		inputs    s0
		outputs   s0
		clobbers  x0..x2, x9..x11, v0..v5, flags
		stack_max 16
		stack_net 0
	end
	contract tan_f32
		inputs    s0
		outputs   s0
		clobbers  x0..x2, x9..x11, v0..v6, flags
		stack_max 16
		stack_net 0
	end
	contract atan_f32
		inputs    s0
		outputs   s0
		clobbers  x0..x2, x9..x11, v0..v5, flags
		stack_max 16
		stack_net 0
	end
	contract atan2_f32
		inputs    s0, s1
		outputs   s0
		clobbers  x0..x3, x9..x11, v0..v5, flags
		stack_max 48
		stack_net 0
	end
	contract asin_f32
		inputs    s0
		outputs   s0
		clobbers  x0..x3, x9..x11, v0..v5, flags
		stack_max 64
		stack_net 0
	end
	contract acos_f32
		inputs    s0
		outputs   s0
		clobbers  x0..x3, x9..x11, v0..v5, flags
		stack_max 64
		stack_net 0
	end
	contract exp_f32
		inputs    s0
		outputs   s0
		clobbers  x0..x2, x9..x11, v0..v5, flags
		stack_max 16
		stack_net 0
	end
	contract exp2_f32
		inputs    s0
		outputs   s0
		clobbers  x0..x2, x9..x11, v0..v5, flags
		stack_max 16
		stack_net 0
	end
	contract log_f32
		inputs    s0
		outputs   s0
		clobbers  x0..x2, x9..x11, v0..v5, flags
		stack_max 16
		stack_net 0
	end
	contract log2_f32
		inputs    s0
		outputs   s0
		clobbers  x0..x2, x9..x11, v0..v5, flags
		stack_max 16
		stack_net 0
	end
	contract pow_f32
		inputs    s0, s1
		outputs   s0
		clobbers  x0..x3, x9..x11, v0..v6, flags
		stack_max 48
		stack_net 0
	end
	contract cbrt_f32
		inputs    s0
		outputs   s0
		clobbers  x0..x3, x9..x11, v0..v4, flags
		stack_max 16
		stack_net 0
	end
	contract hypot_f32
		inputs    s0, s1
		outputs   s0
		clobbers  x0..x2, x9, v0..v2, flags
		stack_max 16
		stack_net 0
	end
	contract fmod_f32
		inputs    s0, s1
		outputs   s0
		clobbers  x0..x3, x9..x11, v0..v1, flags
		stack_max 16
		stack_net 0
	end

	// hydro: function sin_bits(bits: u64): u64
	contract sin_bits
		inputs    x0
		outputs   x0
		clobbers  x1..x2, x9..x11, v0..v5, flags
		stack_max 16
		stack_net 0
	end
	// hydro: function exp_bits(bits: u64): u64
	contract exp_bits
		inputs    x0
		outputs   x0
		clobbers  x1..x2, x9..x11, v0..v5, flags
		stack_max 16
		stack_net 0
	end
	// hydro: function log_bits(bits: u64): u64
	contract log_bits
		inputs    x0
		outputs   x0
		clobbers  x1..x2, x9..x11, v0..v5, flags
		stack_max 16
		stack_net 0
	end
	// hydro: function sqrt_bits(bits: u64): u64
	contract sqrt_bits
		inputs    x0
		outputs   x0
		clobbers  v0
		stack_max 0
		stack_net 0
	end
	// hydro: function tanh_bits(bits: u64): u64
	contract tanh_bits
		inputs    x0
		outputs   x0
		clobbers  x1..x2, x9..x11, v0..v5, flags
		stack_max 48
		stack_net 0
	end
elseif_arch x86_64
	contract abs_f64
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, xmm0, flags
		stack_max 0
		stack_net 0
	end
	contract sqrt_f64
		inputs    xmm0
		outputs   xmm0
		clobbers  xmm0
		stack_max 0
		stack_net 0
	end
	contract floor_f64
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, r10, xmm0..xmm1, flags
		stack_max 0
		stack_net 0
	end
	contract ceil_f64
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r10, xmm0..xmm1, flags
		stack_max 0
		stack_net 0
	end
	contract trunc_f64
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r10, xmm0..xmm1, flags
		stack_max 0
		stack_net 0
	end
	contract min_f64
		inputs    xmm0, xmm1
		outputs   xmm0
		clobbers  xmm0, flags
		stack_max 0
		stack_net 0
	end
	contract max_f64
		inputs    xmm0, xmm1
		outputs   xmm0
		clobbers  xmm0, flags
		stack_max 0
		stack_net 0
	end
	contract exp_f64
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r10, r11, xmm0..xmm5, flags
		stack_max 0
		stack_net 0
	end
	contract exp2_f64
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r10, r11, xmm0..xmm5, flags
		stack_max 0
		stack_net 0
	end
	contract log_f64
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r10, r11, xmm0..xmm5, flags
		stack_max 0
		stack_net 0
	end
	contract log2_f64
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r10, r11, xmm0..xmm5, flags
		stack_max 0
		stack_net 0
	end
	contract sin_f64
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r10, r11, xmm0..xmm5, flags
		stack_max 0
		stack_net 0
	end
	contract cos_f64
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r10, r11, xmm0..xmm5, flags
		stack_max 0
		stack_net 0
	end
	contract tan_f64
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r10, r11, xmm0..xmm5, flags
		stack_max 0
		stack_net 0
	end
	contract atan_f64
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r10, r11, xmm0..xmm5, flags
		stack_max 0
		stack_net 0
	end
	contract atan2_f64
		inputs    xmm0, xmm1
		outputs   xmm0
		clobbers  rax, rcx, rdx, r8, r9, r10, r11, xmm0..xmm5, flags
		stack_max 32
		stack_net 0
	end
	contract pow_f64
		inputs    xmm0, xmm1
		outputs   xmm0
		clobbers  rax, rcx, rdx, r8, r9, r10, r11, xmm0..xmm5, flags
		stack_max 32
		stack_net 0
	end
	contract tanh_f64
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r8, r10, r11, xmm0..xmm5, flags
		stack_max 32
		stack_net 0
	end
	contract sigmoid_f64
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r8, r10, r11, xmm0..xmm5, flags
		stack_max 32
		stack_net 0
	end
	contract asin_f64
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r8, r9, r10, r11, xmm0..xmm5, flags
		stack_max 48
		stack_net 0
	end
	contract acos_f64
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r8, r9, r10, r11, xmm0..xmm5, flags
		stack_max 48
		stack_net 0
	end
	contract hypot_f64
		inputs    xmm0, xmm1
		outputs   xmm0
		clobbers  rax, rcx, rdx, r10, xmm0..xmm1, flags
		stack_max 0
		stack_net 0
	end
	contract cbrt_f64
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r8, r9, r10, r11, xmm0..xmm4, flags
		stack_max 0
		stack_net 0
	end
	contract fmod_f64
		inputs    xmm0, xmm1
		outputs   xmm0
		clobbers  rax, rcx, rdx, r8, r9, r10, r11, xmm0, flags
		stack_max 0
		stack_net 0
	end

	contract sin_f32
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r10, r11, xmm0..xmm5, flags
		stack_max 16
		stack_net 0
	end
	contract cos_f32
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r10, r11, xmm0..xmm5, flags
		stack_max 16
		stack_net 0
	end
	contract tan_f32
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r10, r11, xmm0..xmm5, flags
		stack_max 16
		stack_net 0
	end
	contract atan_f32
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r10, r11, xmm0..xmm5, flags
		stack_max 16
		stack_net 0
	end
	contract atan2_f32
		inputs    xmm0, xmm1
		outputs   xmm0
		clobbers  rax, rcx, rdx, r8, r9, r10, r11, xmm0..xmm5, flags
		stack_max 48
		stack_net 0
	end
	contract asin_f32
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r8, r9, r10, r11, xmm0..xmm5, flags
		stack_max 64
		stack_net 0
	end
	contract acos_f32
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r8, r9, r10, r11, xmm0..xmm5, flags
		stack_max 64
		stack_net 0
	end
	contract exp_f32
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r10, r11, xmm0..xmm5, flags
		stack_max 16
		stack_net 0
	end
	contract exp2_f32
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r10, r11, xmm0..xmm5, flags
		stack_max 16
		stack_net 0
	end
	contract log_f32
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r10, r11, xmm0..xmm5, flags
		stack_max 16
		stack_net 0
	end
	contract log2_f32
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r10, r11, xmm0..xmm5, flags
		stack_max 16
		stack_net 0
	end
	contract pow_f32
		inputs    xmm0, xmm1
		outputs   xmm0
		clobbers  rax, rcx, rdx, r8, r9, r10, r11, xmm0..xmm5, flags
		stack_max 48
		stack_net 0
	end
	contract cbrt_f32
		inputs    xmm0
		outputs   xmm0
		clobbers  rax, rcx, rdx, r8, r9, r10, r11, xmm0..xmm4, flags
		stack_max 16
		stack_net 0
	end
	contract hypot_f32
		inputs    xmm0, xmm1
		outputs   xmm0
		clobbers  rax, rcx, rdx, r10, xmm0..xmm1, flags
		stack_max 16
		stack_net 0
	end
	contract fmod_f32
		inputs    xmm0, xmm1
		outputs   xmm0
		clobbers  rax, rcx, rdx, r8, r9, r10, r11, xmm0..xmm1, flags
		stack_max 16
		stack_net 0
	end

	if_abi win64_x64
		contract sin_bits
			inputs    rcx
			outputs   rax
			clobbers  rcx, rdx, r10, r11, xmm0..xmm5, flags
			stack_max 16
			stack_net 0
		end
		contract exp_bits
			inputs    rcx
			outputs   rax
			clobbers  rcx, rdx, r10, r11, xmm0..xmm5, flags
			stack_max 16
			stack_net 0
		end
		contract log_bits
			inputs    rcx
			outputs   rax
			clobbers  rcx, rdx, r10, r11, xmm0..xmm5, flags
			stack_max 16
			stack_net 0
		end
		contract sqrt_bits
			inputs    rcx
			outputs   rax
			clobbers  xmm0
			stack_max 0
			stack_net 0
		end
		contract tanh_bits
			inputs    rcx
			outputs   rax
			clobbers  rcx, rdx, r8, r10, r11, xmm0..xmm5, flags
			stack_max 48
			stack_net 0
		end
	else
		contract sin_bits
			inputs    rdi
			outputs   rax
			clobbers  rcx, rdx, r10, r11, xmm0..xmm5, flags
			stack_max 16
			stack_net 0
		end
		contract exp_bits
			inputs    rdi
			outputs   rax
			clobbers  rcx, rdx, r10, r11, xmm0..xmm5, flags
			stack_max 16
			stack_net 0
		end
		contract log_bits
			inputs    rdi
			outputs   rax
			clobbers  rcx, rdx, r10, r11, xmm0..xmm5, flags
			stack_max 16
			stack_net 0
		end
		contract sqrt_bits
			inputs    rdi
			outputs   rax
			clobbers  xmm0
			stack_max 0
			stack_net 0
		end
		contract tanh_bits
			inputs    rdi
			outputs   rax
			clobbers  rcx, rdx, r8, r10, r11, xmm0..xmm5, flags
			stack_max 48
			stack_net 0
		end
	end
end

// ---- Opt-in GP-ABI Hydro-FFI Wrapper Contracts (region text_gp) ----

// hydro: function gp_abs_f64(x: u64): u64
contract gp_abs_f64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_sqrt_f64(x: u64): u64
contract gp_sqrt_f64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_floor_f64(x: u64): u64
contract gp_floor_f64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_ceil_f64(x: u64): u64
contract gp_ceil_f64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_trunc_f64(x: u64): u64
contract gp_trunc_f64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_min_f64(x: u64, y: u64): u64
contract gp_min_f64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_max_f64(x: u64, y: u64): u64
contract gp_max_f64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_exp_f64(x: u64): u64
contract gp_exp_f64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_exp2_f64(x: u64): u64
contract gp_exp2_f64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_log_f64(x: u64): u64
contract gp_log_f64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_log2_f64(x: u64): u64
contract gp_log2_f64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_sin_f64(x: u64): u64
contract gp_sin_f64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_cos_f64(x: u64): u64
contract gp_cos_f64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_tan_f64(x: u64): u64
contract gp_tan_f64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_asin_f64(x: u64): u64
contract gp_asin_f64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_acos_f64(x: u64): u64
contract gp_acos_f64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_atan_f64(x: u64): u64
contract gp_atan_f64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_atan2_f64(y: u64, x: u64): u64
contract gp_atan2_f64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_pow_f64(x: u64, y: u64): u64
contract gp_pow_f64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_hypot_f64(x: u64, y: u64): u64
contract gp_hypot_f64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_tanh_f64(x: u64): u64
contract gp_tanh_f64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_sigmoid_f64(x: u64): u64
contract gp_sigmoid_f64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_cbrt_f64(x: u64): u64
contract gp_cbrt_f64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function gp_fmod_f64(x: u64, y: u64): u64
contract gp_fmod_f64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// ============================================================================
// Read-Only Constant Tables
// ============================================================================
region rodata, align=16

_consts:
	qword 0x3ff0000000000000 // +0:   1.0
	qword 0x3fe0000000000000 // +8:   0.5
	qword 0x4000000000000000 // +16:  2.0
	qword 0xbff0000000000000 // +24: -1.0
	qword 0x3fe62e42fee00000 // +32:  LN2_HI (33-bit mantissa)
	qword 0x3dea39ef35793c76 // +40:  LN2_LO
	qword 0x3ff71547652b82fe // +48:  1/ln(2)
	qword 0x3fe62e42fefa39ef // +56:  ln(2)
	qword 0x3ff921fb54400000 // +64:  PIO2_1 (33-bit mantissa)
	qword 0x3dd0b4611a600000 // +72:  PIO2_2 (33-bit mantissa)
	qword 0x3ba3198a2e037073 // +80:  PIO2_3
	qword 0x3fe45f306dc9c883 // +88:  2/pi
	qword 0x400921fb54442d18 // +96:  pi
	qword 0x3ff921fb54442d18 // +104: pi/2
	qword 0x3fe921fb54442d18 // +112: pi/4
	qword 0x4002d97c7f3321d2 // +120: 3*pi/4
	qword 0x3ff6a09e667f3bcd // +128: sqrt(2)
	qword 0x3fda827999fcef34 // +136: tan(pi/8) = sqrt(2)-1
	qword 0x4003504f333f9de6 // +144: tan(3*pi/8) = sqrt(2)+1
	qword 0x40862e42fefa39ef // +152: EXP_MAX (709.782712893384)
	qword 0xc0874910d52d3052 // +160: EXP_MIN (-745.1332191019412)
	qword 0x4350000000000000 // +168: 2^54
	qword 0x4090000000000000 // +176: 1024.0
	qword 0xc090cc0000000000 // +184: -1075.0
	qword 0x4034000000000000 // +192: 20.0
	qword 0x3f847ae147ae147b // +200: 0.01
	qword 0xbfd5555555555555 // +208: -1/3
	qword 0x3fc1111111111111 // +216: 2/15
	qword 0xbfaba1ba1ba1ba1c // +224: -17/315
	qword 0x4044000000000000 // +232: 40.0
	qword 0xc087480000000000 // +240: -745.0
	qword 0x7ff8000000000000 // +248: qNaN
	qword 0x7ff0000000000000 // +256: +Inf
	qword 0xfff0000000000000 // +264: -Inf
	qword 0x4330000000000000 // +272: 2^52
	qword 0x4340000000000000 // +280: 2^53
	qword 0x0000000000000000 // +288: +0.0
	qword 0x8000000000000000 // +296: SIGN_MASK
	qword 0x7fffffffffffffff // +304: ABS_MASK
	qword 0x2a9f789300000000 // +312: CBRT_MAGIC (715094163 << 32)

	// exp(r) Taylor coefficients 1/12! .. 1/0! (13 qwords, descending)
tbl_exp_c:
	qword 0x3e21eed8eff8d898 // 1/12!
	qword 0x3e5ae64567f544e4 // 1/11!
	qword 0x3e927e4fb7789f5c // 1/10!
	qword 0x3ec71de3a556c734 // 1/9!
	qword 0x3efa01a01a01a01a // 1/8!
	qword 0x3f2a01a01a01a01a // 1/7!
	qword 0x3f56c16c16c16c17 // 1/6!
	qword 0x3f81111111111111 // 1/5!
	qword 0x3fa5555555555555 // 1/4!
	qword 0x3fc5555555555555 // 1/3!
	qword 0x3fe0000000000000 // 1/2!
	qword 0x3ff0000000000000 // 1/1!
	qword 0x3ff0000000000000 // 1/0!

	// log((1+s)/(1-s)) / (2s) = sum_{k=0..8} z^k / (2k+1) (9 qwords, descending)
tbl_log_c:
	qword 0x3fae1e1e1e1e1e1e // 1/17
	qword 0x3fb1111111111111 // 1/15
	qword 0x3fb3b13b13b13b14 // 1/13
	qword 0x3fb745d1745d1746 // 1/11
	qword 0x3fbc71c71c71c71c // 1/9
	qword 0x3fc2492492492492 // 1/7
	qword 0x3fc999999999999a // 1/5
	qword 0x3fd5555555555555 // 1/3
	qword 0x3ff0000000000000 // 1/1

	// sin(r) = r + r*r^2 * P(r^2), P from -1/15! .. -1/3! (7 qwords, descending)
tbl_sin_c:
	qword 0xbd6ae7f3e733b81f // -1/15!
	qword 0x3de6124613a86d09 // +1/13!
	qword 0xbe5ae64567f544e4 // -1/11!
	qword 0x3ec71de3a556c734 // +1/9!
	qword 0xbf2a01a01a01a01a // -1/7!
	qword 0x3f81111111111111 // +1/5!
	qword 0xbfc5555555555555 // -1/3!

	// cos(r) = 1 + r^2 * Q(r^2), Q from +1/16! .. -1/2! (8 qwords, descending)
tbl_cos_c:
	qword 0x3d2ae7f3e733b81f // +1/16!
	qword 0xbda93974a8c07c9d // -1/14!
	qword 0x3e21eed8eff8d898 // +1/12!
	qword 0xbe927e4fb7789f5c // -1/10!
	qword 0x3efa01a01a01a01a // +1/8!
	qword 0xbf56c16c16c16c17 // -1/6!
	qword 0x3fa5555555555555 // +1/4!
	qword 0xbfe0000000000000 // -1/2!

	// atan(t) = t * sum_{k=0..17} (-1)^k * (t^2)^k / (2k+1) (18 qwords, descending)
tbl_atan_c:
	qword 0xbf9d41d41d41d41d // -1/35
	qword 0x3f9f07c1f07c1f08 // +1/33
	qword 0xbfa0842108421084 // -1/31
	qword 0x3fa1a7b9611a7b96 // +1/29
	qword 0xbfa2f684bda12f68 // -1/27
	qword 0x3fa47ae147ae147b // +1/25
	qword 0xbfa642c8590b2164 // -1/23
	qword 0x3fa8618618618618 // +1/21
	qword 0xbfaaf286bca1af28 // -1/19
	qword 0x3fae1e1e1e1e1e1e // +1/17
	qword 0xbfb1111111111111 // -1/15
	qword 0x3fb3b13b13b13b14 // +1/13
	qword 0xbfb745d1745d1746 // -1/11
	qword 0x3fbc71c71c71c71c // +1/9
	qword 0xbfc2492492492492 // -1/7
	qword 0x3fc999999999999a // +1/5
	qword 0xbfd5555555555555 // -1/3
	qword 0x3ff0000000000000 // +1/1

end

// ============================================================================
// AArch64 Implementation (aapcs64, native FP/ASIMD)
// ============================================================================
if_arch aarch64
	region text, requires=asimd
	align 4

	abs_f64:
		fabs d0, d0
		ret

	sqrt_f64:
		fsqrt d0, d0
		ret

	floor_f64:
		frintm d0, d0
		ret

	ceil_f64:
		frintp d0, d0
		ret

	trunc_f64:
		frintz d0, d0
		ret

	min_f64:
		fminnm d0, d0, d1
		ret

	max_f64:
		fmaxnm d0, d0, d1
		ret

		// exp_f64(d0) -> d0
	exp_f64:
		addr x9, _consts
		fcmp d0, d0
		b.vs .ret_self
		ldr d1, [x9, MF64_EXP_MAX]
		fcmp d0, d1
		b.ge .ret_pinf
		ldr d1, [x9, MF64_EXP_MIN]
		fcmp d0, d1
		b.le .ret_zero

		// k = round(x / ln(2))
		ldr d1, [x9, MF64_INV_LN2]
		fmul d1, d0, d1
		frintn d1, d1
		fcvtzs x0, d1
		scvtf d2, x0

		// r = (x - k*LN2_HI) - k*LN2_LO
		ldr d3, [x9, MF64_LN2_HI]
		fmul d3, d2, d3
		fsub d1, d0, d3
		ldr d3, [x9, MF64_LN2_LO]
		fmul d3, d2, d3
		fsub d1, d1, d3

		// Horner degree-12 Taylor for exp(r)
		addr x10, tbl_exp_c
		ldr d2, [x10], 8
		mov x11, 12
	.poly:
		ldr d3, [x10], 8
		fmul d2, d2, d1
		fadd d2, d2, d3
		subs x11, x11, 1
		b.ne .poly

		// Split scaling 2^k = 2^k1 * 2^k2 (avoids overflow at k=1024 and handles subnormals)
		asr x1, x0, 1
		sub x2, x0, x1
		add x1, x1, 1023
		add x2, x2, 1023
		lsl x1, x1, 52
		lsl x2, x2, 52
		fmov d3, x1
		fmov d4, x2
		fmul d0, d2, d3
		fmul d0, d0, d4
		ret
	.ret_pinf:
		ldr d0, [x9, MF64_PINF]
		ret
	.ret_zero:
		ldr d0, [x9, MF64_ZERO]
	.ret_self:
		ret

		// exp2_f64(d0) -> d0
	exp2_f64:
		addr x9, _consts
		fcmp d0, d0
		b.vs .ret_self
		ldr d1, [x9, MF64_EXP2_MAX]
		fcmp d0, d1
		b.ge .ret_pinf
		ldr d1, [x9, MF64_EXP2_MIN]
		fcmp d0, d1
		b.le .ret_zero

		frintn d1, d0
		fcvtzs x0, d1
		scvtf d2, x0
		fsub d1, d0, d2
		ldr d3, [x9, MF64_LN2]
		fmul d1, d1, d3

		addr x10, tbl_exp_c
		ldr d2, [x10], 8
		mov x11, 12
	.poly:
		ldr d3, [x10], 8
		fmul d2, d2, d1
		fadd d2, d2, d3
		subs x11, x11, 1
		b.ne .poly

		asr x1, x0, 1
		sub x2, x0, x1
		add x1, x1, 1023
		add x2, x2, 1023
		lsl x1, x1, 52
		lsl x2, x2, 52
		fmov d3, x1
		fmov d4, x2
		fmul d0, d2, d3
		fmul d0, d0, d4
		ret
	.ret_pinf:
		ldr d0, [x9, MF64_PINF]
		ret
	.ret_zero:
		ldr d0, [x9, MF64_ZERO]
	.ret_self:
		ret

		// log_f64(d0) -> d0
	log_f64:
		addr x9, _consts
		fcmp d0, d0
		b.vs .ret_self
		fcmp d0, 0.0
		b.eq .ret_ninf
		b.lt .ret_nan
		ldr d1, [x9, MF64_PINF]
		fcmp d0, d1
		b.eq .ret_self

		fmov x0, d0
		mov x1, 0
		lsr x2, x0, 52
		cbnz x2, .normal
		// Subnormal: scale by 2^54
		ldr d1, [x9, MF64_TWO54]
		fmul d0, d0, d1
		fmov x0, d0
		mov x1, -54
	.normal:
		lsr x2, x0, 52
		sub x2, x2, 1023
		add x1, x1, x2          // x1 = k
		// Extract mantissa in [1.0, 2.0)
		and x0, x0, 0x000fffffffffffff
		orr x0, x0, 0x3ff0000000000000
		fmov d0, x0

		// Reduce to [sqrt(0.5), sqrt(2)]
		ldr d1, [x9, MF64_SQRT2]
		fcmp d0, d1
		b.lt .reduced
		ldr d2, [x9, MF64_HALF]
		fmul d0, d0, d2
		add x1, x1, 1
	.reduced:
		// s = (m - 1) / (m + 1), z = s*s
		ldr d1, [x9, MF64_ONE]
		fsub d2, d0, d1
		fadd d3, d0, d1
		fdiv d2, d2, d3         // d2 = s
		fmul d3, d2, d2         // d3 = z

		// p = sum z^k / (2k+1)
		addr x10, tbl_log_c
		ldr d4, [x10], 8
		mov x11, 8
	.poly:
		ldr d5, [x10], 8
		fmul d4, d4, d3
		fadd d4, d4, d5
		subs x11, x11, 1
		b.ne .poly

		// lnm = 2 * s * p
		fadd d2, d2, d2
		fmul d4, d2, d4

		// result = k*LN2_HI + (k*LN2_LO + lnm)
		scvtf d0, x1
		ldr d1, [x9, MF64_LN2_LO]
		fmul d1, d0, d1
		fadd d4, d4, d1
		ldr d1, [x9, MF64_LN2_HI]
		fmul d0, d0, d1
		fadd d0, d0, d4
		ret
	.ret_ninf:
		ldr d0, [x9, MF64_NINF]
		ret
	.ret_nan:
		ldr d0, [x9, MF64_QNAN]
	.ret_self:
		ret

		// log2_f64(d0) -> d0
	log2_f64:
		addr x9, _consts
		fcmp d0, d0
		b.vs .ret_self
		fcmp d0, 0.0
		b.eq .ret_ninf
		b.lt .ret_nan
		ldr d1, [x9, MF64_PINF]
		fcmp d0, d1
		b.eq .ret_self

		fmov x0, d0
		mov x1, 0
		lsr x2, x0, 52
		cbnz x2, .normal
		ldr d1, [x9, MF64_TWO54]
		fmul d0, d0, d1
		fmov x0, d0
		mov x1, -54
	.normal:
		lsr x2, x0, 52
		sub x2, x2, 1023
		add x1, x1, x2
		and x0, x0, 0x000fffffffffffff
		orr x0, x0, 0x3ff0000000000000
		fmov d0, x0

		ldr d1, [x9, MF64_SQRT2]
		fcmp d0, d1
		b.lt .reduced
		ldr d2, [x9, MF64_HALF]
		fmul d0, d0, d2
		add x1, x1, 1
	.reduced:
		ldr d1, [x9, MF64_ONE]
		fsub d2, d0, d1
		fadd d3, d0, d1
		fdiv d2, d2, d3
		fmul d3, d2, d2

		addr x10, tbl_log_c
		ldr d4, [x10], 8
		mov x11, 8
	.poly:
		ldr d5, [x10], 8
		fmul d4, d4, d3
		fadd d4, d4, d5
		subs x11, x11, 1
		b.ne .poly

		// log2(x) = k + (2*s*p) * INV_LN2
		fadd d2, d2, d2
		fmul d4, d2, d4
		ldr d1, [x9, MF64_INV_LN2]
		fmul d4, d4, d1
		scvtf d0, x1
		fadd d0, d0, d4
		ret
	.ret_ninf:
		ldr d0, [x9, MF64_NINF]
		ret
	.ret_nan:
		ldr d0, [x9, MF64_QNAN]
	.ret_self:
		ret

		// sin_f64(d0) -> d0
	sin_f64:
		addr x9, _consts
		fmov x0, d0
		lsl x1, x0, 1
		cbz x1, .ret_self       // ±0.0 -> ±0.0
		ldr x2, [x9, MF64_PINF]
		lsl x2, x2, 1
		cmp x1, x2
		b.hs .ret_nan           // Inf or NaN -> NaN

		// k = round(x * 2/pi)
		ldr d1, [x9, MF64_INV_PIO2]
		fmul d1, d0, d1
		frintn d1, d1
		fcvtzs x0, d1
		scvtf d2, x0

		// Cody-Waite 3-part reduction (fmsub)
		ldr d3, [x9, MF64_PIO2_1]
		fmsub d1, d2, d3, d0
		ldr d3, [x9, MF64_PIO2_2]
		fmsub d1, d2, d3, d1
		ldr d3, [x9, MF64_PIO2_3]
		fmsub d1, d2, d3, d1    // d1 = r
		fmul d2, d1, d1         // d2 = r^2

		and x1, x0, 3
		tst x1, 1
		b.ne .do_cos

		// sin_poly(r) = r + r*r^2*P(r^2) via unrolled Estrin's scheme (d0..d5)
		addr x10, tbl_sin_c
		fmul d5, d2, d2         // d5 = r^4
		ldr d3, [x10, 40]
		ldr d0, [x10, 48]
		fmadd d3, d3, d2, d0    // p01
		ldr d4, [x10, 24]
		ldr d0, [x10, 32]
		fmadd d4, d4, d2, d0    // p23
		fmadd d4, d4, d5, d3    // p03
		ldr d3, [x10, 8]
		ldr d0, [x10, 16]
		fmadd d3, d3, d2, d0    // p45
		ldr d0, [x10, 0]
		fmadd d3, d0, d5, d3    // p46
		fmul d5, d5, d5         // d5 = r^8
		fmadd d3, d3, d5, d4    // P(r^2)
		fmul d2, d2, d1         // d2 = r^3
		fmadd d0, d3, d2, d1    // r + r^3 * P(r^2)
		b .sign_chk

	.do_cos:
		// cos_poly(r) = 1 + r^2*Q(r^2) via unrolled Estrin's scheme (d0..d5)
		addr x10, tbl_cos_c
		fmul d5, d2, d2         // d5 = r^4
		ldr d3, [x10, 48]
		ldr d0, [x10, 56]
		fmadd d3, d3, d2, d0    // q01
		ldr d4, [x10, 32]
		ldr d0, [x10, 40]
		fmadd d4, d4, d2, d0    // q23
		ldr d1, [x10, 16]
		ldr d0, [x10, 24]
		fmadd d1, d1, d2, d0    // q45
		fmadd d4, d4, d5, d3    // q03
		ldr d3, [x10, 0]
		ldr d0, [x10, 8]
		fmadd d3, d3, d2, d0    // q67
		fmadd d3, d3, d5, d1    // q47
		fmul d5, d5, d5         // d5 = r^8
		fmadd d3, d3, d5, d4    // Q(r^2)
		ldr d0, [x9, MF64_ONE]
		fmadd d0, d3, d2, d0    // 1 + r^2 * Q(r^2)

	.sign_chk:
		and x1, x1, 2
		lsl x1, x1, 62
		fmov x0, d0
		eor x0, x0, x1
		fmov d0, x0
		ret
	.ret_nan:
		ldr d0, [x9, MF64_QNAN]
	.ret_self:
		ret

		// cos_f64(d0) -> d0
	cos_f64:
		addr x9, _consts
		fmov x0, d0
		lsl x1, x0, 1
		cbz x1, .ret_one
		ldr x2, [x9, MF64_PINF]
		lsl x2, x2, 1
		cmp x1, x2
		b.hs .ret_nan

		ldr d1, [x9, MF64_INV_PIO2]
		fmul d1, d0, d1
		frintn d1, d1
		fcvtzs x0, d1
		scvtf d2, x0

		ldr d3, [x9, MF64_PIO2_1]
		fmsub d1, d2, d3, d0
		ldr d3, [x9, MF64_PIO2_2]
		fmsub d1, d2, d3, d1
		ldr d3, [x9, MF64_PIO2_3]
		fmsub d1, d2, d3, d1
		fmul d2, d1, d1

		add x1, x0, 1
		and x1, x1, 3
		tst x1, 1
		b.ne .do_cos

		addr x10, tbl_sin_c
		fmul d5, d2, d2
		ldr d3, [x10, 40]
		ldr d0, [x10, 48]
		fmadd d3, d3, d2, d0
		ldr d4, [x10, 24]
		ldr d0, [x10, 32]
		fmadd d4, d4, d2, d0
		fmadd d4, d4, d5, d3
		ldr d3, [x10, 8]
		ldr d0, [x10, 16]
		fmadd d3, d3, d2, d0
		ldr d0, [x10, 0]
		fmadd d3, d0, d5, d3
		fmul d5, d5, d5
		fmadd d3, d3, d5, d4
		fmul d2, d2, d1
		fmadd d0, d3, d2, d1
		b .sign_chk

	.do_cos:
		addr x10, tbl_cos_c
		fmul d5, d2, d2
		ldr d3, [x10, 48]
		ldr d0, [x10, 56]
		fmadd d3, d3, d2, d0
		ldr d4, [x10, 32]
		ldr d0, [x10, 40]
		fmadd d4, d4, d2, d0
		ldr d1, [x10, 16]
		ldr d0, [x10, 24]
		fmadd d1, d1, d2, d0
		fmadd d4, d4, d5, d3
		ldr d3, [x10, 0]
		ldr d0, [x10, 8]
		fmadd d3, d3, d2, d0
		fmadd d3, d3, d5, d1
		fmul d5, d5, d5
		fmadd d3, d3, d5, d4
		ldr d0, [x9, MF64_ONE]
		fmadd d0, d3, d2, d0

	.sign_chk:
		and x1, x1, 2
		lsl x1, x1, 62
		fmov x0, d0
		eor x0, x0, x1
		fmov d0, x0
		ret
	.ret_one:
		ldr d0, [x9, MF64_ONE]
		ret
	.ret_nan:
		ldr d0, [x9, MF64_QNAN]
		ret

		// tan_f64(d0) -> d0
	tan_f64:
		addr x9, _consts
		fmov x0, d0
		lsl x1, x0, 1
		cbz x1, .ret_self
		ldr x2, [x9, MF64_PINF]
		lsl x2, x2, 1
		cmp x1, x2
		b.hs .ret_nan

		ldr d1, [x9, MF64_INV_PIO2]
		fmul d1, d0, d1
		frintn d1, d1
		fcvtzs x0, d1
		scvtf d2, x0

		ldr d3, [x9, MF64_PIO2_1]
		fmul d3, d2, d3
		fsub d1, d0, d3
		ldr d3, [x9, MF64_PIO2_2]
		fmul d3, d2, d3
		fsub d1, d1, d3
		ldr d3, [x9, MF64_PIO2_3]
		fmul d3, d2, d3
		fsub d1, d1, d3         // d1 = r
		fmul d2, d1, d1         // d2 = r^2

		// Compute sin_poly(r) -> d5
		addr x10, tbl_sin_c
		ldr d3, [x10], 8
		mov x11, 6
	.sin_p:
		ldr d4, [x10], 8
		fmul d3, d3, d2
		fadd d3, d3, d4
		subs x11, x11, 1
		b.ne .sin_p
		fmul d3, d3, d2
		fmul d3, d3, d1
		fadd d5, d1, d3

		// Compute cos_poly(r) -> d6
		addr x10, tbl_cos_c
		ldr d3, [x10], 8
		mov x11, 7
	.cos_p:
		ldr d4, [x10], 8
		fmul d3, d3, d2
		fadd d3, d3, d4
		subs x11, x11, 1
		b.ne .cos_p
		fmul d3, d3, d2
		ldr d4, [x9, MF64_ONE]
		fadd d6, d4, d3

		tst x0, 1
		b.ne .odd_q
		fdiv d0, d5, d6
		ret
	.odd_q:
		fneg d6, d6
		fdiv d0, d6, d5
		ret
	.ret_nan:
		ldr d0, [x9, MF64_QNAN]
	.ret_self:
		ret

		// atan_f64(d0) -> d0
	atan_f64:
		addr x9, _consts
		fcmp d0, d0
		b.vs .ret_self
		fmov x0, d0
		lsl x1, x0, 1
		cbz x1, .ret_self       // ±0.0 -> ±0.0

		lsr x2, x0, 63          // x2 = sign bit (0 or 1)
		fabs d0, d0

		// Inf check
		ldr d1, [x9, MF64_PINF]
		fcmp d0, d1
		b.eq .is_inf

		// Interval selection: <= tan(pi/8), <= tan(3*pi/8), else > tan(3*pi/8)
		ldr d1, [x9, MF64_TAN_PI8]
		fcmp d0, d1
		b.le .seg0
		ldr d1, [x9, MF64_TAN_3PI8]
		fcmp d0, d1
		b.le .seg1

		// seg2: t = -1/x, off = pi/2
		ldr d1, [x9, MF64_NEG_ONE]
		fdiv d1, d1, d0
		ldr d5, [x9, MF64_PIO2]
		b .eval
	.seg0:
		fmov d1, d0
		ldr d5, [x9, MF64_ZERO]
		b .eval
	.seg1:
		// t = (x - 1) / (x + 1), off = pi/4
		ldr d2, [x9, MF64_ONE]
		fsub d1, d0, d2
		fadd d3, d0, d2
		fdiv d1, d1, d3
		ldr d5, [x9, MF64_PIO4]
	.eval:
		fmul d2, d1, d1         // z = t^2
		addr x10, tbl_atan_c
		ldr d3, [x10], 8
		mov x11, 17
	.poly:
		ldr d4, [x10], 8
		fmul d3, d3, d2
		fadd d3, d3, d4
		subs x11, x11, 1
		b.ne .poly
		fmul d3, d3, d1
		fadd d0, d5, d3
		cbz x2, .ret_self
		fneg d0, d0
		ret
	.is_inf:
		ldr d0, [x9, MF64_PIO2]
		cbz x2, .ret_self
		fneg d0, d0
	.ret_self:
		ret

		// atan2_f64(d0=y, d1=x) -> d0
	atan2_f64:
		addr x9, _consts
		// NaN check
		fcmp d0, d0
		b.vs .ret_nan
		fcmp d1, d1
		b.vs .ret_nan

		fmov x0, d0             // y_bits
		fmov x1, d1             // x_bits
		lsr x2, x0, 63          // y_neg
		lsr x3, x1, 63          // x_neg

		// Check x == 0
		fcmp d1, 0.0
		b.ne .x_nonzero
		fcmp d0, 0.0
		b.gt .ret_pio2
		b.lt .ret_npio2
		// Both 0: if x_neg -> ±pi else ±0.0
		cbz x3, .ret_y0
		ldr d0, [x9, MF64_PI]
		cbz x2, .done_leaf
		fneg d0, d0
		ret
	.ret_y0:
		ret
	.ret_pio2:
		ldr d0, [x9, MF64_PIO2]
		ret
	.ret_npio2:
		ldr d0, [x9, MF64_PIO2]
		fneg d0, d0
		ret

	.x_nonzero:
		// Check both Inf
		fabs d2, d0
		fabs d3, d1
		ldr d4, [x9, MF64_PINF]
		fcmp d2, d4
		b.ne .not_both_inf
		fcmp d3, d4
		b.ne .not_both_inf
		cbnz x3, .inf_xneg
		ldr d0, [x9, MF64_PIO4]
		cbz x2, .done_leaf
		fneg d0, d0
		ret
	.inf_xneg:
		ldr d0, [x9, MF64_THREE_PIO4]
		cbz x2, .done_leaf
		fneg d0, d0
		ret

	.not_both_inf:
		// General case: compute atan(y / x)
		sub sp, sp, 32
		str x30, [sp]
		str x2, [sp, 8]         // y_neg
		str x3, [sp, 16]        // x_neg
		fdiv d0, d0, d1
		bl atan_f64
		ldr x30, [sp]
		ldr x2, [sp, 8]
		ldr x3, [sp, 16]
		add sp, sp, 32

		cbz x3, .done_leaf      // x > 0 -> atan(y/x)
		addr x9, _consts
		ldr d1, [x9, MF64_PI]
		cbnz x2, .sub_pi
		fadd d0, d0, d1
		ret
	.sub_pi:
		fsub d0, d0, d1
		ret
	.ret_nan:
		ldr d0, [x9, MF64_QNAN]
	.done_leaf:
		ret

		// pow_f64(d0=base, d1=exp) -> d0
	pow_f64:
		addr x9, _consts
		// exp == 0 -> 1.0 (even if base is NaN)
		fcmp d1, 0.0
		b.eq .ret_one
		// base == 1.0 -> 1.0
		ldr d2, [x9, MF64_ONE]
		fcmp d0, d2
		b.eq .ret_one
		// NaN check
		fcmp d0, d0
		b.vs .ret_nan
		fcmp d1, d1
		b.vs .ret_nan

		// base == 0.0
		fcmp d0, 0.0
		b.ne .base_nz
		fcmp d1, 0.0
		b.gt .ret_zero
		ldr d0, [x9, MF64_PINF]
		ret

	.base_nz:
		// Check base < 0
		mov x2, 0               // neg_result flag
		fcmp d0, 0.0
		b.gt .base_pos
		// base < 0: exp must be an integer
		frintz d2, d1
		fcmp d1, d2
		b.ne .ret_nan
		// Check if exp is odd (|exp| < 2^53 and (int64(exp) & 1) != 0)
		fabs d3, d1
		ldr d4, [x9, MF64_TWO53]
		fcmp d3, d4
		b.ge .make_abs
		fcvtzs x0, d1
		and x2, x0, 1
	.make_abs:
		fabs d0, d0

	.base_pos:
		// General: exp(exp * log(|base|)), then negate if x2 != 0
		sub sp, sp, 32
		str x30, [sp]
		str d1, [sp, 8]
		str x2, [sp, 16]
		bl log_f64
		ldr d1, [sp, 8]
		fmul d0, d0, d1
		bl exp_f64
		ldr x30, [sp]
		ldr x2, [sp, 16]
		add sp, sp, 32
		cbz x2, .done
		fneg d0, d0
	.done:
		ret
	.ret_one:
		ldr d0, [x9, MF64_ONE]
		ret
	.ret_zero:
		ldr d0, [x9, MF64_ZERO]
		ret
	.ret_nan:
		ldr d0, [x9, MF64_QNAN]
		ret

		// tanh_f64(d0) -> d0
	tanh_f64:
		addr x9, _consts
		fcmp d0, d0
		b.vs .ret_self
		fmov x0, d0
		lsr x2, x0, 63          // sign bit
		fabs d1, d0             // ax = |x|

		// |x| > 20 -> ±1.0
		ldr d2, [x9, MF64_TANH_HI]
		fcmp d1, d2
		b.gt .ret_one_sgn

		// |x| < 0.01 -> Taylor x*(1 - x^2/3 + 2x^4/15 - 17x^6/315)
		ldr d2, [x9, MF64_TANH_LO]
		fcmp d1, d2
		b.lt .small_x

		// (exp(2*ax) - 1) / (exp(2*ax) + 1)
		sub sp, sp, 32
		str x30, [sp]
		str x2, [sp, 8]
		fadd d0, d1, d1         // 2*ax
		bl exp_f64
		ldr x30, [sp]
		ldr x2, [sp, 8]
		add sp, sp, 32

		addr x9, _consts
		ldr d1, [x9, MF64_ONE]
		fsub d2, d0, d1
		fadd d3, d0, d1
		fdiv d0, d2, d3
		cbz x2, .ret_self
		fneg d0, d0
		ret

	.small_x:
		fmul d2, d0, d0         // x^2
		ldr d3, [x9, MF64_TANH_C3]
		ldr d4, [x9, MF64_TANH_C2]
		fmul d3, d3, d2
		fadd d3, d3, d4
		ldr d4, [x9, MF64_TANH_C1]
		fmul d3, d3, d2
		fadd d3, d3, d4
		ldr d4, [x9, MF64_ONE]
		fmul d3, d3, d2
		fadd d3, d3, d4
		fmul d0, d0, d3
		ret

	.ret_one_sgn:
		ldr d0, [x9, MF64_ONE]
		cbz x2, .ret_self
		fneg d0, d0
	.ret_self:
		ret

		// sigmoid_f64(d0) -> d0
	sigmoid_f64:
		addr x9, _consts
		fcmp d0, d0
		b.vs .ret_self
		fcmp d0, 0.0
		b.lt .neg_x

		// x >= 0: if x > 40 -> 1.0, else 1 / (1 + exp(-x))
		ldr d1, [x9, MF64_SIG_HI]
		fcmp d0, d1
		b.gt .ret_one
		sub sp, sp, 32
		str x30, [sp]
		fneg d0, d0
		bl exp_f64
		ldr x30, [sp]
		add sp, sp, 32
		addr x9, _consts
		ldr d1, [x9, MF64_ONE]
		fadd d2, d1, d0
		fdiv d0, d1, d2
		ret

	.neg_x:
		// x < 0: if x < -745 -> 0.0, else e / (1 + e)
		ldr d1, [x9, MF64_SIG_LO]
		fcmp d0, d1
		b.lt .ret_zero
		sub sp, sp, 32
		str x30, [sp]
		bl exp_f64
		ldr x30, [sp]
		add sp, sp, 32
		addr x9, _consts
		ldr d1, [x9, MF64_ONE]
		fadd d2, d1, d0
		fdiv d0, d0, d2
		ret

	.ret_one:
		ldr d0, [x9, MF64_ONE]
		ret
	.ret_zero:
		ldr d0, [x9, MF64_ZERO]
	.ret_self:
		ret

		// asin_f64(d0=x) -> d0
	asin_f64:
		addr x9, _consts
		fcmp d0, d0
		b.vs .ret_nan
		fabs d1, d0             // d1 = |x|
		fcmp d1, 0.0
		b.eq .ret_self          // ±0.0 -> ±0.0
		ldr d2, [x9, MF64_ONE]
		fcmp d1, d2
		b.gt .ret_nan           // |x| > 1.0 -> qNaN
		b.eq .ret_pm_pio2       // |x| == 1.0 -> ±pi/2

		// h = sqrt((1.0 - |x|) * (1.0 + |x|))
		fsub d3, d2, d1
		fadd d4, d2, d1
		fmul d1, d3, d4
		fsqrt d1, d1            // d1 = h, d0 = x

		sub sp, sp, 16
		str x30, [sp]
		bl atan2_f64
		ldr x30, [sp]
		add sp, sp, 16
		ret
	.ret_pm_pio2:
		fcmp d0, 0.0
		ldr d0, [x9, MF64_PIO2]
		b.ge .ret_self
		fneg d0, d0
		ret
	.ret_nan:
		ldr d0, [x9, MF64_QNAN]
	.ret_self:
		ret

		// acos_f64(d0=x) -> d0
	acos_f64:
		addr x9, _consts
		fcmp d0, d0
		b.vs .ret_nan
		fabs d1, d0             // d1 = |x|
		fcmp d1, 0.0
		b.eq .ret_pio2          // ±0.0 -> pi/2
		ldr d2, [x9, MF64_ONE]
		fcmp d1, d2
		b.gt .ret_nan           // |x| > 1.0 -> qNaN
		b.eq .ret_edge          // +1.0 -> +0.0, -1.0 -> pi

		// h = sqrt((1.0 - |x|) * (1.0 + |x|))
		fsub d3, d2, d1
		fadd d4, d2, d1
		fmul d3, d3, d4
		fsqrt d3, d3            // d3 = h
		fmov d1, d0             // d1 = x
		fmov d0, d3             // d0 = h

		sub sp, sp, 16
		str x30, [sp]
		bl atan2_f64
		ldr x30, [sp]
		add sp, sp, 16
		ret
	.ret_edge:
		fcmp d0, 0.0
		b.lt .ret_pi
		ldr d0, [x9, MF64_ZERO]
		ret
	.ret_pi:
		ldr d0, [x9, MF64_PI]
		ret
	.ret_pio2:
		ldr d0, [x9, MF64_PIO2]
		ret
	.ret_nan:
		ldr d0, [x9, MF64_QNAN]
		ret

		// hypot_f64(d0=x, d1=y) -> d0
	hypot_f64:
		addr x9, _consts
		fmov x0, d0
		fmov x1, d1
		ldr x2, [x9, MF64_ABS_MASK]
		and x0, x0, x2          // ax_bits
		and x1, x1, x2          // ay_bits
		ldr x2, [x9, MF64_PINF]
		// IEEE-754: if either |x| or |y| is +Inf, return +Inf even if other is NaN
		cmp x0, x2
		b.eq .ret_pinf
		cmp x1, x2
		b.eq .ret_pinf
		// If either > +Inf -> NaN
		cmp x0, x2
		b.hi .ret_nan
		cmp x1, x2
		b.hi .ret_nan

		// Sort: x0 = max(ax_bits, ay_bits), x1 = min(ax_bits, ay_bits)
		cmp x0, x1
		b.hs .ordered
		mov x2, x0
		mov x0, x1
		mov x1, x2
	.ordered:
		fmov d0, x0             // a = max(|x|, |y|)
		cbz x1, .ret_self       // b == 0 -> return a (+0.0 if both 0)
		fmov d1, x1             // b = min(|x|, |y|)
		fdiv d1, d1, d0         // r = b / a
		fmul d1, d1, d1         // r * r
		ldr d2, [x9, MF64_ONE]
		fadd d1, d1, d2         // 1.0 + r * r
		fsqrt d1, d1            // sqrt(1.0 + r * r)
		fmul d0, d0, d1         // a * sqrt(1.0 + r * r)
		ret
	.ret_pinf:
		ldr d0, [x9, MF64_PINF]
		ret
	.ret_nan:
		ldr d0, [x9, MF64_QNAN]
	.ret_self:
		ret

		// cbrt_f64(d0=x) -> d0
	cbrt_f64:
		addr x9, _consts
		fmov x0, d0
		ldr x1, [x9, MF64_SIGN_MASK]
		and x10, x0, x1         // x10 = sign bit
		ldr x1, [x9, MF64_ABS_MASK]
		and x0, x0, x1          // x0 = ax_bits
		cbz x0, .ret_self       // ±0.0 -> ±0.0
		ldr x1, [x9, MF64_PINF]
		cmp x0, x1
		b.eq .ret_self          // ±Inf -> ±Inf
		b.hi .ret_nan           // NaN -> qNaN

		// Check subnormal (exp == 0)
		mov x1, 0               // bias_adj
		lsr x2, x0, 52
		cbnz x2, .normal
		fmov d0, x0
		ldr d1, [x9, MF64_TWO54]
		fmul d0, d0, d1
		fmov x0, d0
		mov x1, -54
		lsr x2, x0, 52
	.normal:
		sub x2, x2, 1023
		add x2, x2, x1          // x2 = e (unbiased exponent, signed)

		// Floor-divide e = 3*q + r with r in {0, 1, 2}
		mov x3, 3
		sdiv x1, x2, x3         // q = trunc(e / 3)
		mul x11, x1, x3
		sub x2, x2, x11         // r = e - 3*q in {-2..2}
		cmp x2, 0
		b.ge .rem_ok
		add x2, x2, 3
		sub x1, x1, 1
	.rem_ok:
		// Rebuild m with ax's mantissa and exponent r (1 <= m < 8)
		and x0, x0, 0x000fffffffffffff
		add x2, x2, 1023
		lsl x2, x2, 52
		orr x0, x0, x2          // x0 = bits(m)
		fmov d1, x0             // d1 = m

		// Seed y = f64_from_bits((bits(m) / 3) + (715094163 << 32))
		udiv x0, x0, x3         // x3 is 3
		ldr x2, [x9, MF64_CBRT_MAGIC]
		add x0, x0, x2
		fmov d0, x0             // d0 = y

		// 3 Halley iterations: p = (y*y)*y; y += y * ((m - p) / (2*p + m))
		mov x11, 3
	.halley:
		fmul d2, d0, d0
		fmul d2, d2, d0         // p = y^3
		fsub d3, d1, d2         // m - p
		fadd d4, d2, d2         // 2*p
		fadd d4, d4, d1         // 2*p + m
		fdiv d3, d3, d4         // (m - p) / (2*p + m)
		fmul d3, d0, d3
		fadd d0, d0, d3
		subs x11, x11, 1
		b.ne .halley

		// Scale by 2^q and restore sign
		add x1, x1, 1023
		lsl x1, x1, 52
		fmov d2, x1
		fmul d0, d0, d2
		fmov x0, d0
		orr x0, x0, x10
		fmov d0, x0
		ret
	.ret_nan:
		ldr d0, [x9, MF64_QNAN]
	.ret_self:
		ret

		// fmod_f64(d0=x, d1=y) -> d0
	fmod_f64:
		addr x9, _consts
		fmov x0, d0             // ux
		fmov x1, d1             // uy
		ldr x2, [x9, MF64_SIGN_MASK]
		and x10, x0, x2         // x10 = sign_x
		ldr x2, [x9, MF64_ABS_MASK]
		and x0, x0, x2          // x0 = ax
		and x1, x1, x2          // x1 = ay
		ldr x2, [x9, MF64_PINF]

		// NaN in either, |x| == Inf, or |y| == 0 -> qNaN
		cmp x0, x2
		b.hs .ret_nan
		cmp x1, x2
		b.hi .ret_nan
		cbz x1, .ret_nan

		// |y| == Inf or |x| < |y| -> return x (preserving sign)
		cmp x0, x1
		b.lo .ret_self
		// |x| == |y| -> return ±0.0 with x's sign
		b.eq .ret_szero

		// Unpack (ex=x2, mx=x0)
		lsr x2, x0, 52
		and x0, x0, 0x000fffffffffffff
		cbz x2, .x_sub
		orr x0, x0, 0x0010000000000000
		b .unpack_y
	.x_sub:
		clz x11, x0
		sub x11, x11, 11
		lsl x0, x0, x11
		mov x2, 1
		sub x2, x2, x11

	.unpack_y:
		// Unpack (ey=x3, my=x1)
		lsr x3, x1, 52
		and x1, x1, 0x000fffffffffffff
		cbz x3, .y_sub
		orr x1, x1, 0x0010000000000000
		b .div_start
	.y_sub:
		clz x11, x1
		sub x11, x11, 11
		lsl x1, x1, x11
		mov x3, 1
		sub x3, x3, x11

	.div_start:
		// n = ex - ey (x2 = n >= 0)
		subs x2, x2, x3
		b.eq .div_final
	.div_loop:
		cmp x0, x1
		b.lo .div_skip
		sub x0, x0, x1
	.div_skip:
		lsl x0, x0, 1
		subs x2, x2, 1
		b.ne .div_loop
	.div_final:
		cmp x0, x1
		b.lo .div_done
		sub x0, x0, x1
	.div_done:
		cbz x0, .ret_szero

		// Normalize mx (x0) to bit 52, adjusting ey (x3)
		clz x11, x0
		sub x11, x11, 11
		lsl x0, x0, x11
		sub x3, x3, x11

		// Repack as normal (ey >= 1) or subnormal (ey <= 0)
		cmp x3, 1
		b.lt .repack_sub
		and x0, x0, 0x000fffffffffffff
		lsl x3, x3, 52
		orr x0, x0, x3
		orr x0, x0, x10
		fmov d0, x0
		ret
	.repack_sub:
		mov x11, 1
		sub x11, x11, x3
		lsr x0, x0, x11
		orr x0, x0, x10
		fmov d0, x0
		ret
	.ret_szero:
		fmov d0, x10
		ret
	.ret_nan:
		ldr d0, [x9, MF64_QNAN]
	.ret_self:
		ret

		// ---- Scalar f32 wrappers (s0[,s1] -> s0) ----
	sin_f32:
		sub sp, sp, 16
		str x30, [sp]
		fcvt d0, s0
		bl sin_f64
		fcvt s0, d0
		ldr x30, [sp]
		add sp, sp, 16
		ret

	cos_f32:
		sub sp, sp, 16
		str x30, [sp]
		fcvt d0, s0
		bl cos_f64
		fcvt s0, d0
		ldr x30, [sp]
		add sp, sp, 16
		ret

	tan_f32:
		sub sp, sp, 16
		str x30, [sp]
		fcvt d0, s0
		bl tan_f64
		fcvt s0, d0
		ldr x30, [sp]
		add sp, sp, 16
		ret

	atan_f32:
		sub sp, sp, 16
		str x30, [sp]
		fcvt d0, s0
		bl atan_f64
		fcvt s0, d0
		ldr x30, [sp]
		add sp, sp, 16
		ret

	atan2_f32:
		sub sp, sp, 16
		str x30, [sp]
		fcvt d0, s0
		fcvt d1, s1
		bl atan2_f64
		fcvt s0, d0
		ldr x30, [sp]
		add sp, sp, 16
		ret

	asin_f32:
		sub sp, sp, 16
		str x30, [sp]
		fcvt d0, s0
		bl asin_f64
		fcvt s0, d0
		ldr x30, [sp]
		add sp, sp, 16
		ret

	acos_f32:
		sub sp, sp, 16
		str x30, [sp]
		fcvt d0, s0
		bl acos_f64
		fcvt s0, d0
		ldr x30, [sp]
		add sp, sp, 16
		ret

	exp_f32:
		sub sp, sp, 16
		str x30, [sp]
		fcvt d0, s0
		bl exp_f64
		fcvt s0, d0
		ldr x30, [sp]
		add sp, sp, 16
		ret

	exp2_f32:
		sub sp, sp, 16
		str x30, [sp]
		fcvt d0, s0
		bl exp2_f64
		fcvt s0, d0
		ldr x30, [sp]
		add sp, sp, 16
		ret

	log_f32:
		sub sp, sp, 16
		str x30, [sp]
		fcvt d0, s0
		bl log_f64
		fcvt s0, d0
		ldr x30, [sp]
		add sp, sp, 16
		ret

	log2_f32:
		sub sp, sp, 16
		str x30, [sp]
		fcvt d0, s0
		bl log2_f64
		fcvt s0, d0
		ldr x30, [sp]
		add sp, sp, 16
		ret

	pow_f32:
		sub sp, sp, 16
		str x30, [sp]
		fcvt d0, s0
		fcvt d1, s1
		bl pow_f64
		fcvt s0, d0
		ldr x30, [sp]
		add sp, sp, 16
		ret

	cbrt_f32:
		sub sp, sp, 16
		str x30, [sp]
		fcvt d0, s0
		bl cbrt_f64
		fcvt s0, d0
		ldr x30, [sp]
		add sp, sp, 16
		ret

	hypot_f32:
		sub sp, sp, 16
		str x30, [sp]
		fcvt d0, s0
		fcvt d1, s1
		bl hypot_f64
		fcvt s0, d0
		ldr x30, [sp]
		add sp, sp, 16
		ret

	fmod_f32:
		sub sp, sp, 16
		str x30, [sp]
		fcvt d0, s0
		fcvt d1, s1
		bl fmod_f64
		fcvt s0, d0
		ldr x30, [sp]
		add sp, sp, 16
		ret

		// ---- GP-ABI bit-pattern wrappers ----
	sin_bits:
		sub sp, sp, 16
		str x30, [sp]
		fmov d0, x0
		bl sin_f64
		fmov x0, d0
		ldr x30, [sp]
		add sp, sp, 16
		ret

	exp_bits:
		sub sp, sp, 16
		str x30, [sp]
		fmov d0, x0
		bl exp_f64
		fmov x0, d0
		ldr x30, [sp]
		add sp, sp, 16
		ret

	log_bits:
		sub sp, sp, 16
		str x30, [sp]
		fmov d0, x0
		bl log_f64
		fmov x0, d0
		ldr x30, [sp]
		add sp, sp, 16
		ret

	sqrt_bits:
		fmov d0, x0
		fsqrt d0, d0
		fmov x0, d0
		ret

	tanh_bits:
		sub sp, sp, 16
		str x30, [sp]
		fmov d0, x0
		bl tanh_f64
		fmov x0, d0
		ldr x30, [sp]
		add sp, sp, 16
		ret

	end

	// ============================================================================
	// x86-64 Implementation (sysv_x64, baseline SSE2 only)
	// ============================================================================
elseif_arch x86_64
	region text, requires=sse2
	align 16

	abs_f64:
		movq rax, xmm0
		shl rax, 1
		shr rax, 1
		movq xmm0, rax
		ret

	sqrt_f64:
		sqrtsd xmm0, xmm0
		ret

		// floor_f64(xmm0) -> xmm0 (pure SSE2, no SSE4.1)
	floor_f64:
		lea r10, [rel _consts]
		movq rax, xmm0
		and rax, qword [r10 + MF64_ABS_MASK]
		test rax, rax
		jz .done
		cmp rax, qword [r10 + MF64_TWO52]
		jae .done
		cvttsd2si rcx, xmm0
		cvtsi2sd xmm1, rcx
		ucomisd xmm0, xmm1
		jae .ret_t
		subsd xmm1, qword [r10 + MF64_ONE]
	.ret_t:
		movsd xmm0, xmm1
	.done:
		ret

		// ceil_f64(xmm0) -> xmm0 (pure SSE2, no SSE4.1)
	ceil_f64:
		lea r10, [rel _consts]
		movq rdx, xmm0
		mov rax, rdx
		and rax, qword [r10 + MF64_ABS_MASK]
		test rax, rax
		jz .done
		cmp rax, qword [r10 + MF64_TWO52]
		jae .done
		cvttsd2si rcx, xmm0
		cvtsi2sd xmm1, rcx
		ucomisd xmm0, xmm1
		jbe .chk_neg0
		addsd xmm1, qword [r10 + MF64_ONE]
		movsd xmm0, xmm1
		ret
	.chk_neg0:
		movq rax, xmm1
		test rax, rax
		jnz .ret_t
		and rdx, qword [r10 + MF64_SIGN_MASK]
		or rax, rdx
		movq xmm0, rax
		ret
	.ret_t:
		movsd xmm0, xmm1
	.done:
		ret

		// trunc_f64(xmm0) -> xmm0 (pure SSE2, no SSE4.1)
	trunc_f64:
		lea r10, [rel _consts]
		movq rdx, xmm0
		mov rax, rdx
		and rax, qword [r10 + MF64_ABS_MASK]
		test rax, rax
		jz .done
		cmp rax, qword [r10 + MF64_TWO52]
		jae .done
		cvttsd2si rcx, xmm0
		cvtsi2sd xmm1, rcx
		movq rax, xmm1
		and rdx, qword [r10 + MF64_SIGN_MASK]
		or rax, rdx
		movq xmm0, rax
	.done:
		ret

		// min_f64(xmm0=a, xmm1=b) -> xmm0 (IEEE-754 minNum)
	min_f64:
		ucomisd xmm1, xmm1
		jp .ret_a
		ucomisd xmm0, xmm0
		jp .ret_b
		ucomisd xmm0, xmm1
		jb .ret_a
		ja .ret_b
		orpd xmm0, xmm1
		ret
	.ret_b:
		movsd xmm0, xmm1
	.ret_a:
		ret

		// max_f64(xmm0=a, xmm1=b) -> xmm0 (IEEE-754 maxNum)
	max_f64:
		ucomisd xmm1, xmm1
		jp .ret_a
		ucomisd xmm0, xmm0
		jp .ret_b
		ucomisd xmm0, xmm1
		ja .ret_a
		jb .ret_b
		andpd xmm0, xmm1
		ret
	.ret_b:
		movsd xmm0, xmm1
	.ret_a:
		ret

		// exp_f64(xmm0) -> xmm0
	exp_f64:
		lea r10, [rel _consts]
		ucomisd xmm0, xmm0
		jp .ret_self
		ucomisd xmm0, qword [r10 + MF64_EXP_MAX]
		jae .ret_pinf
		ucomisd xmm0, qword [r10 + MF64_EXP_MIN]
		jbe .ret_zero

		movsd xmm1, xmm0
		mulsd xmm1, qword [r10 + MF64_INV_LN2]
		cvtsd2si rax, xmm1
		cvtsi2sd xmm2, rax

		movsd xmm3, xmm2
		mulsd xmm3, qword [r10 + MF64_LN2_HI]
		movsd xmm1, xmm0
		subsd xmm1, xmm3
		movsd xmm3, xmm2
		mulsd xmm3, qword [r10 + MF64_LN2_LO]
		subsd xmm1, xmm3

		lea r11, [rel tbl_exp_c]
		movsd xmm2, qword [r11]
		add r11, 8
		mov ecx, 12
	.poly:
		mulsd xmm2, xmm1
		addsd xmm2, qword [r11]
		add r11, 8
		dec ecx
		jnz .poly

		mov rcx, rax
		sar rcx, 1
		mov rdx, rax
		sub rdx, rcx
		add rcx, 1023
		add rdx, 1023
		shl rcx, 52
		shl rdx, 52
		movq xmm3, rcx
		movq xmm4, rdx
		movsd xmm0, xmm2
		mulsd xmm0, xmm3
		mulsd xmm0, xmm4
		ret
	.ret_pinf:
		movsd xmm0, qword [r10 + MF64_PINF]
		ret
	.ret_zero:
		movsd xmm0, qword [r10 + MF64_ZERO]
	.ret_self:
		ret

		// exp2_f64(xmm0) -> xmm0
	exp2_f64:
		lea r10, [rel _consts]
		ucomisd xmm0, xmm0
		jp .ret_self
		ucomisd xmm0, qword [r10 + MF64_EXP2_MAX]
		jae .ret_pinf
		ucomisd xmm0, qword [r10 + MF64_EXP2_MIN]
		jbe .ret_zero

		cvtsd2si rax, xmm0
		cvtsi2sd xmm2, rax
		movsd xmm1, xmm0
		subsd xmm1, xmm2
		mulsd xmm1, qword [r10 + MF64_LN2]

		lea r11, [rel tbl_exp_c]
		movsd xmm2, qword [r11]
		add r11, 8
		mov ecx, 12
	.poly:
		mulsd xmm2, xmm1
		addsd xmm2, qword [r11]
		add r11, 8
		dec ecx
		jnz .poly

		mov rcx, rax
		sar rcx, 1
		mov rdx, rax
		sub rdx, rcx
		add rcx, 1023
		add rdx, 1023
		shl rcx, 52
		shl rdx, 52
		movq xmm3, rcx
		movq xmm4, rdx
		movsd xmm0, xmm2
		mulsd xmm0, xmm3
		mulsd xmm0, xmm4
		ret
	.ret_pinf:
		movsd xmm0, qword [r10 + MF64_PINF]
		ret
	.ret_zero:
		movsd xmm0, qword [r10 + MF64_ZERO]
	.ret_self:
		ret

		// log_f64(xmm0) -> xmm0
	log_f64:
		lea r10, [rel _consts]
		ucomisd xmm0, xmm0
		jp .ret_self
		ucomisd xmm0, qword [r10 + MF64_ZERO]
		je .ret_ninf
		jb .ret_nan
		ucomisd xmm0, qword [r10 + MF64_PINF]
		je .ret_self

		movq rax, xmm0
		xor ecx, ecx
		mov rdx, rax
		shr rdx, 52
		test rdx, rdx
		jnz .normal
		mulsd xmm0, qword [r10 + MF64_TWO54]
		movq rax, xmm0
		mov rcx, -54
	.normal:
		mov rdx, rax
		shr rdx, 52
		sub rdx, 1023
		add rcx, rdx            // rcx = k
		mov rdx, 0x000fffffffffffff
		and rax, rdx
		mov rdx, 0x3ff0000000000000
		or rax, rdx
		movq xmm0, rax

		ucomisd xmm0, qword [r10 + MF64_SQRT2]
		jb .reduced
		mulsd xmm0, qword [r10 + MF64_HALF]
		inc rcx
	.reduced:
		movsd xmm1, qword [r10 + MF64_ONE]
		movsd xmm2, xmm0
		subsd xmm2, xmm1
		movsd xmm3, xmm0
		addsd xmm3, xmm1
		divsd xmm2, xmm3        // xmm2 = s
		movsd xmm3, xmm2
		mulsd xmm3, xmm2        // xmm3 = z

		lea r11, [rel tbl_log_c]
		movsd xmm4, qword [r11]
		add r11, 8
		mov edx, 8
	.poly:
		mulsd xmm4, xmm3
		addsd xmm4, qword [r11]
		add r11, 8
		dec edx
		jnz .poly

		addsd xmm2, xmm2
		mulsd xmm4, xmm2        // lnm

		cvtsi2sd xmm0, rcx
		movsd xmm1, xmm0
		mulsd xmm1, qword [r10 + MF64_LN2_LO]
		addsd xmm4, xmm1
		mulsd xmm0, qword [r10 + MF64_LN2_HI]
		addsd xmm0, xmm4
		ret
	.ret_ninf:
		movsd xmm0, qword [r10 + MF64_NINF]
		ret
	.ret_nan:
		movsd xmm0, qword [r10 + MF64_QNAN]
	.ret_self:
		ret

		// log2_f64(xmm0) -> xmm0
	log2_f64:
		lea r10, [rel _consts]
		ucomisd xmm0, xmm0
		jp .ret_self
		ucomisd xmm0, qword [r10 + MF64_ZERO]
		je .ret_ninf
		jb .ret_nan
		ucomisd xmm0, qword [r10 + MF64_PINF]
		je .ret_self

		movq rax, xmm0
		xor ecx, ecx
		mov rdx, rax
		shr rdx, 52
		test rdx, rdx
		jnz .normal
		mulsd xmm0, qword [r10 + MF64_TWO54]
		movq rax, xmm0
		mov rcx, -54
	.normal:
		mov rdx, rax
		shr rdx, 52
		sub rdx, 1023
		add rcx, rdx
		mov rdx, 0x000fffffffffffff
		and rax, rdx
		mov rdx, 0x3ff0000000000000
		or rax, rdx
		movq xmm0, rax

		ucomisd xmm0, qword [r10 + MF64_SQRT2]
		jb .reduced
		mulsd xmm0, qword [r10 + MF64_HALF]
		inc rcx
	.reduced:
		movsd xmm1, qword [r10 + MF64_ONE]
		movsd xmm2, xmm0
		subsd xmm2, xmm1
		movsd xmm3, xmm0
		addsd xmm3, xmm1
		divsd xmm2, xmm3
		movsd xmm3, xmm2
		mulsd xmm3, xmm2

		lea r11, [rel tbl_log_c]
		movsd xmm4, qword [r11]
		add r11, 8
		mov edx, 8
	.poly:
		mulsd xmm4, xmm3
		addsd xmm4, qword [r11]
		add r11, 8
		dec edx
		jnz .poly

		addsd xmm2, xmm2
		mulsd xmm4, xmm2
		mulsd xmm4, qword [r10 + MF64_INV_LN2]
		cvtsi2sd xmm0, rcx
		addsd xmm0, xmm4
		ret
	.ret_ninf:
		movsd xmm0, qword [r10 + MF64_NINF]
		ret
	.ret_nan:
		movsd xmm0, qword [r10 + MF64_QNAN]
	.ret_self:
		ret

		// sin_f64(xmm0) -> xmm0
	sin_f64:
		lea r10, [rel _consts]
		movq rax, xmm0
		shl rax, 1
		jz .ret_self
		mov rdx, qword [r10 + MF64_PINF]
		shl rdx, 1
		cmp rax, rdx
		jae .ret_nan

		movsd xmm1, xmm0
		mulsd xmm1, qword [r10 + MF64_INV_PIO2]
		cvtsd2si rax, xmm1
		cvtsi2sd xmm2, rax

		movsd xmm3, xmm2
		mulsd xmm3, qword [r10 + MF64_PIO2_1]
		movsd xmm1, xmm0
		subsd xmm1, xmm3
		movsd xmm3, xmm2
		mulsd xmm3, qword [r10 + MF64_PIO2_2]
		subsd xmm1, xmm3
		movsd xmm3, xmm2
		mulsd xmm3, qword [r10 + MF64_PIO2_3]
		subsd xmm1, xmm3
		movsd xmm2, xmm1
		mulsd xmm2, xmm1

		mov rcx, rax
		and rcx, 3
		test rcx, 1
		jnz .do_cos

		lea r11, [rel tbl_sin_c]
		movapd xmm5, xmm2
		mulsd xmm5, xmm5
		movsd xmm3, qword [r11 + 40]
		mulsd xmm3, xmm2
		addsd xmm3, qword [r11 + 48]
		movsd xmm4, qword [r11 + 24]
		mulsd xmm4, xmm2
		addsd xmm4, qword [r11 + 32]
		movsd xmm0, qword [r11 + 8]
		mulsd xmm0, xmm2
		addsd xmm0, qword [r11 + 16]
		mulsd xmm4, xmm5
		addsd xmm4, xmm3
		movsd xmm3, qword [r11 + 0]
		mulsd xmm3, xmm5
		addsd xmm3, xmm0
		mulsd xmm5, xmm5
		mulsd xmm3, xmm5
		addsd xmm3, xmm4
		mulsd xmm2, xmm1
		mulsd xmm3, xmm2
		movapd xmm0, xmm1
		addsd xmm0, xmm3
		jmp .sign_chk

	.do_cos:
		lea r11, [rel tbl_cos_c]
		movapd xmm5, xmm2
		mulsd xmm5, xmm5
		movsd xmm3, qword [r11 + 48]
		mulsd xmm3, xmm2
		addsd xmm3, qword [r11 + 56]
		movsd xmm4, qword [r11 + 32]
		mulsd xmm4, xmm2
		addsd xmm4, qword [r11 + 40]
		movsd xmm0, qword [r11 + 16]
		mulsd xmm0, xmm2
		addsd xmm0, qword [r11 + 24]
		mulsd xmm4, xmm5
		addsd xmm4, xmm3
		movsd xmm3, qword [r11 + 0]
		mulsd xmm3, xmm2
		addsd xmm3, qword [r11 + 8]
		mulsd xmm3, xmm5
		addsd xmm3, xmm0
		mulsd xmm5, xmm5
		mulsd xmm3, xmm5
		addsd xmm3, xmm4
		mulsd xmm3, xmm2
		movsd xmm0, qword [r10 + MF64_ONE]
		addsd xmm0, xmm3

	.sign_chk:
		and rcx, 2
		shl rcx, 62
		movq rax, xmm0
		xor rax, rcx
		movq xmm0, rax
		ret
	.ret_nan:
		movsd xmm0, qword [r10 + MF64_QNAN]
	.ret_self:
		ret

		// cos_f64(xmm0) -> xmm0
	cos_f64:
		lea r10, [rel _consts]
		movq rax, xmm0
		shl rax, 1
		jz .ret_one
		mov rdx, qword [r10 + MF64_PINF]
		shl rdx, 1
		cmp rax, rdx
		jae .ret_nan

		movsd xmm1, xmm0
		mulsd xmm1, qword [r10 + MF64_INV_PIO2]
		cvtsd2si rax, xmm1
		cvtsi2sd xmm2, rax

		movsd xmm3, xmm2
		mulsd xmm3, qword [r10 + MF64_PIO2_1]
		movsd xmm1, xmm0
		subsd xmm1, xmm3
		movsd xmm3, xmm2
		mulsd xmm3, qword [r10 + MF64_PIO2_2]
		subsd xmm1, xmm3
		movsd xmm3, xmm2
		mulsd xmm3, qword [r10 + MF64_PIO2_3]
		subsd xmm1, xmm3
		movsd xmm2, xmm1
		mulsd xmm2, xmm1

		lea rcx, [rax + 1]
		and rcx, 3
		test rcx, 1
		jnz .do_cos

		lea r11, [rel tbl_sin_c]
		movapd xmm5, xmm2
		mulsd xmm5, xmm5
		movsd xmm3, qword [r11 + 40]
		mulsd xmm3, xmm2
		addsd xmm3, qword [r11 + 48]
		movsd xmm4, qword [r11 + 24]
		mulsd xmm4, xmm2
		addsd xmm4, qword [r11 + 32]
		movsd xmm0, qword [r11 + 8]
		mulsd xmm0, xmm2
		addsd xmm0, qword [r11 + 16]
		mulsd xmm4, xmm5
		addsd xmm4, xmm3
		movsd xmm3, qword [r11 + 0]
		mulsd xmm3, xmm5
		addsd xmm3, xmm0
		mulsd xmm5, xmm5
		mulsd xmm3, xmm5
		addsd xmm3, xmm4
		mulsd xmm2, xmm1
		mulsd xmm3, xmm2
		movapd xmm0, xmm1
		addsd xmm0, xmm3
		jmp .sign_chk

	.do_cos:
		lea r11, [rel tbl_cos_c]
		movapd xmm5, xmm2
		mulsd xmm5, xmm5
		movsd xmm3, qword [r11 + 48]
		mulsd xmm3, xmm2
		addsd xmm3, qword [r11 + 56]
		movsd xmm4, qword [r11 + 32]
		mulsd xmm4, xmm2
		addsd xmm4, qword [r11 + 40]
		movsd xmm0, qword [r11 + 16]
		mulsd xmm0, xmm2
		addsd xmm0, qword [r11 + 24]
		mulsd xmm4, xmm5
		addsd xmm4, xmm3
		movsd xmm3, qword [r11 + 0]
		mulsd xmm3, xmm2
		addsd xmm3, qword [r11 + 8]
		mulsd xmm3, xmm5
		addsd xmm3, xmm0
		mulsd xmm5, xmm5
		mulsd xmm3, xmm5
		addsd xmm3, xmm4
		mulsd xmm3, xmm2
		movsd xmm0, qword [r10 + MF64_ONE]
		addsd xmm0, xmm3

	.sign_chk:
		and rcx, 2
		shl rcx, 62
		movq rax, xmm0
		xor rax, rcx
		movq xmm0, rax
		ret
	.ret_one:
		movsd xmm0, qword [r10 + MF64_ONE]
		ret
	.ret_nan:
		movsd xmm0, qword [r10 + MF64_QNAN]
		ret

		// tan_f64(xmm0) -> xmm0
	tan_f64:
		lea r10, [rel _consts]
		movq rax, xmm0
		shl rax, 1
		jz .ret_self
		mov rdx, qword [r10 + MF64_PINF]
		shl rdx, 1
		cmp rax, rdx
		jae .ret_nan

		movsd xmm1, xmm0
		mulsd xmm1, qword [r10 + MF64_INV_PIO2]
		cvtsd2si rax, xmm1
		cvtsi2sd xmm2, rax

		movsd xmm3, xmm2
		mulsd xmm3, qword [r10 + MF64_PIO2_1]
		movsd xmm1, xmm0
		subsd xmm1, xmm3
		movsd xmm3, xmm2
		mulsd xmm3, qword [r10 + MF64_PIO2_2]
		subsd xmm1, xmm3
		movsd xmm3, xmm2
		mulsd xmm3, qword [r10 + MF64_PIO2_3]
		subsd xmm1, xmm3
		movsd xmm2, xmm1
		mulsd xmm2, xmm1

		// sin_poly -> xmm5
		lea r11, [rel tbl_sin_c]
		movsd xmm3, qword [r11]
		add r11, 8
		mov edx, 6
	.sin_p:
		mulsd xmm3, xmm2
		addsd xmm3, qword [r11]
		add r11, 8
		dec edx
		jnz .sin_p
		mulsd xmm3, xmm2
		mulsd xmm3, xmm1
		movsd xmm5, xmm1
		addsd xmm5, xmm3

		// cos_poly -> xmm4
		lea r11, [rel tbl_cos_c]
		movsd xmm3, qword [r11]
		add r11, 8
		mov edx, 7
	.cos_p:
		mulsd xmm3, xmm2
		addsd xmm3, qword [r11]
		add r11, 8
		dec edx
		jnz .cos_p
		mulsd xmm3, xmm2
		movsd xmm4, qword [r10 + MF64_ONE]
		addsd xmm4, xmm3

		test rax, 1
		jnz .odd_q
		movsd xmm0, xmm5
		divsd xmm0, xmm4
		ret
	.odd_q:
		movq rcx, xmm4
		xor rcx, qword [r10 + MF64_SIGN_MASK]
		movq xmm0, rcx
		divsd xmm0, xmm5
		ret
	.ret_nan:
		movsd xmm0, qword [r10 + MF64_QNAN]
	.ret_self:
		ret

		// atan_f64(xmm0) -> xmm0
	atan_f64:
		lea r10, [rel _consts]
		ucomisd xmm0, xmm0
		jp .ret_self
		movq rax, xmm0
		mov rcx, rax
		shl rcx, 1
		jz .ret_self

		mov rdx, rax
		and rdx, qword [r10 + MF64_SIGN_MASK] // sign bit mask
		and rax, qword [r10 + MF64_ABS_MASK]
		movq xmm0, rax

		ucomisd xmm0, qword [r10 + MF64_PINF]
		je .is_inf

		ucomisd xmm0, qword [r10 + MF64_TAN_PI8]
		jbe .seg0
		ucomisd xmm0, qword [r10 + MF64_TAN_3PI8]
		jbe .seg1

		// seg2: t = -1/x, off = pi/2
		movsd xmm1, qword [r10 + MF64_NEG_ONE]
		divsd xmm1, xmm0
		movsd xmm5, qword [r10 + MF64_PIO2]
		jmp .eval
	.seg0:
		movsd xmm1, xmm0
		movsd xmm5, qword [r10 + MF64_ZERO]
		jmp .eval
	.seg1:
		movsd xmm2, qword [r10 + MF64_ONE]
		movsd xmm1, xmm0
		subsd xmm1, xmm2
		movsd xmm3, xmm0
		addsd xmm3, xmm2
		divsd xmm1, xmm3
		movsd xmm5, qword [r10 + MF64_PIO4]
	.eval:
		movsd xmm2, xmm1
		mulsd xmm2, xmm1
		lea r11, [rel tbl_atan_c]
		movsd xmm3, qword [r11]
		add r11, 8
		mov ecx, 17
	.poly:
		mulsd xmm3, xmm2
		addsd xmm3, qword [r11]
		add r11, 8
		dec ecx
		jnz .poly
		mulsd xmm3, xmm1
		movsd xmm0, xmm5
		addsd xmm0, xmm3
		movq rax, xmm0
		xor rax, rdx
		movq xmm0, rax
		ret
	.is_inf:
		movsd xmm0, qword [r10 + MF64_PIO2]
		movq rax, xmm0
		xor rax, rdx
		movq xmm0, rax
	.ret_self:
		ret

		// atan2_f64(xmm0=y, xmm1=x) -> xmm0
	atan2_f64:
		lea r10, [rel _consts]
		ucomisd xmm0, xmm0
		jp .ret_nan
		ucomisd xmm1, xmm1
		jp .ret_nan

		movq r8, xmm0
		shr r8, 63              // y_neg
		movq r9, xmm1
		shr r9, 63              // x_neg

		ucomisd xmm1, qword [r10 + MF64_ZERO]
		jne .x_nonzero
		ucomisd xmm0, qword [r10 + MF64_ZERO]
		ja .ret_pio2
		jb .ret_npio2
		test r9, r9
		jz .done_leaf
		movsd xmm0, qword [r10 + MF64_PI]
		test r8, r8
		jz .done_leaf
		movq rax, xmm0
		xor rax, qword [r10 + MF64_SIGN_MASK]
		movq xmm0, rax
		ret
	.ret_pio2:
		movsd xmm0, qword [r10 + MF64_PIO2]
		ret
	.ret_npio2:
		movsd xmm0, qword [r10 + MF64_PIO2]
		movq rax, xmm0
		xor rax, qword [r10 + MF64_SIGN_MASK]
		movq xmm0, rax
		ret

	.x_nonzero:
		movq rax, xmm0
		and rax, qword [r10 + MF64_ABS_MASK]
		cmp rax, qword [r10 + MF64_PINF]
		jne .not_both_inf
		movq rcx, xmm1
		and rcx, qword [r10 + MF64_ABS_MASK]
		cmp rcx, qword [r10 + MF64_PINF]
		jne .not_both_inf
		test r9, r9
		jnz .inf_xneg
		movsd xmm0, qword [r10 + MF64_PIO4]
		jmp .apply_ysign
	.inf_xneg:
		movsd xmm0, qword [r10 + MF64_THREE_PIO4]
	.apply_ysign:
		test r8, r8
		jz .done_leaf
		movq rax, xmm0
		xor rax, qword [r10 + MF64_SIGN_MASK]
		movq xmm0, rax
		ret

	.not_both_inf:
		sub rsp, 24
		mov qword [rsp], r8
		mov qword [rsp + 8], r9
		divsd xmm0, xmm1
		call atan_f64
		mov r8, qword [rsp]
		mov r9, qword [rsp + 8]
		add rsp, 24

		test r9, r9
		jz .done_leaf
		lea r10, [rel _consts]
		test r8, r8
		jnz .sub_pi
		addsd xmm0, qword [r10 + MF64_PI]
		ret
	.sub_pi:
		subsd xmm0, qword [r10 + MF64_PI]
		ret
	.ret_nan:
		movsd xmm0, qword [r10 + MF64_QNAN]
	.done_leaf:
		ret

		// pow_f64(xmm0=base, xmm1=exp) -> xmm0
	pow_f64:
		lea r10, [rel _consts]
		ucomisd xmm1, qword [r10 + MF64_ZERO]
		jp .chk_one
		je .ret_one
	.chk_one:
		ucomisd xmm0, qword [r10 + MF64_ONE]
		jp .chk_nan
		je .ret_one
	.chk_nan:
		ucomisd xmm0, xmm0
		jp .ret_nan
		ucomisd xmm1, xmm1
		jp .ret_nan

		ucomisd xmm0, qword [r10 + MF64_ZERO]
		jne .base_nz
		ucomisd xmm1, qword [r10 + MF64_ZERO]
		ja .ret_zero
		movsd xmm0, qword [r10 + MF64_PINF]
		ret

	.base_nz:
		xor r8, r8              // neg_result
		ucomisd xmm0, qword [r10 + MF64_ZERO]
		ja .base_pos
		// base < 0: check if exp is integer
		movq rax, xmm1
		and rax, qword [r10 + MF64_ABS_MASK]
		cmp rax, qword [r10 + MF64_TWO52]
		jae .is_int_big
		cvttsd2si rcx, xmm1
		cvtsi2sd xmm2, rcx
		ucomisd xmm1, xmm2
		jne .ret_nan
		mov r8, rcx
		and r8, 1
		jmp .make_abs
	.is_int_big:
		cmp rax, qword [r10 + MF64_PINF]
		jae .ret_nan
		// |exp| >= 2^52 is always an even integer (except 2^52..2^53-1 can be odd!)
		cmp rax, qword [r10 + MF64_TWO53]
		jae .make_abs
		cvttsd2si rcx, xmm1
		mov r8, rcx
		and r8, 1
	.make_abs:
		movq rax, xmm0
		and rax, qword [r10 + MF64_ABS_MASK]
		movq xmm0, rax

	.base_pos:
		sub rsp, 24
		movsd qword [rsp], xmm1
		mov qword [rsp + 8], r8
		call log_f64
		mulsd xmm0, qword [rsp]
		call exp_f64
		mov r8, qword [rsp + 8]
		add rsp, 24
		test r8, r8
		jz .done
		lea r10, [rel _consts]
		movq rax, xmm0
		xor rax, qword [r10 + MF64_SIGN_MASK]
		movq xmm0, rax
	.done:
		ret
	.ret_one:
		movsd xmm0, qword [r10 + MF64_ONE]
		ret
	.ret_zero:
		movsd xmm0, qword [r10 + MF64_ZERO]
		ret
	.ret_nan:
		movsd xmm0, qword [r10 + MF64_QNAN]
		ret

		// tanh_f64(xmm0) -> xmm0
	tanh_f64:
		lea r10, [rel _consts]
		ucomisd xmm0, xmm0
		jp .ret_self
		movq rax, xmm0
		mov r8, rax
		and r8, qword [r10 + MF64_SIGN_MASK]
		and rax, qword [r10 + MF64_ABS_MASK]
		movq xmm1, rax          // ax = |x|

		ucomisd xmm1, qword [r10 + MF64_TANH_HI]
		ja .ret_one_sgn
		ucomisd xmm1, qword [r10 + MF64_TANH_LO]
		jb .small_x

		sub rsp, 24
		mov qword [rsp], r8
		movsd xmm0, xmm1
		addsd xmm0, xmm1        // 2*ax
		call exp_f64
		mov r8, qword [rsp]
		add rsp, 24

		lea r10, [rel _consts]
		movsd xmm1, qword [r10 + MF64_ONE]
		movsd xmm2, xmm0
		subsd xmm2, xmm1
		movsd xmm3, xmm0
		addsd xmm3, xmm1
		divsd xmm2, xmm3
		movq rax, xmm2
		xor rax, r8
		movq xmm0, rax
		ret

	.small_x:
		movsd xmm2, xmm0
		mulsd xmm2, xmm0
		movsd xmm3, qword [r10 + MF64_TANH_C3]
		mulsd xmm3, xmm2
		addsd xmm3, qword [r10 + MF64_TANH_C2]
		mulsd xmm3, xmm2
		addsd xmm3, qword [r10 + MF64_TANH_C1]
		mulsd xmm3, xmm2
		addsd xmm3, qword [r10 + MF64_ONE]
		mulsd xmm0, xmm3
		ret

	.ret_one_sgn:
		movsd xmm0, qword [r10 + MF64_ONE]
		movq rax, xmm0
		xor rax, r8
		movq xmm0, rax
	.ret_self:
		ret

		// sigmoid_f64(xmm0) -> xmm0
	sigmoid_f64:
		lea r10, [rel _consts]
		ucomisd xmm0, xmm0
		jp .ret_self
		ucomisd xmm0, qword [r10 + MF64_ZERO]
		jb .neg_x

		ucomisd xmm0, qword [r10 + MF64_SIG_HI]
		ja .ret_one
		sub rsp, 24
		movq rax, xmm0
		xor rax, qword [r10 + MF64_SIGN_MASK]
		movq xmm0, rax
		call exp_f64
		add rsp, 24
		lea r10, [rel _consts]
		movsd xmm1, qword [r10 + MF64_ONE]
		movsd xmm2, xmm1
		addsd xmm2, xmm0
		movsd xmm0, xmm1
		divsd xmm0, xmm2
		ret

	.neg_x:
		ucomisd xmm0, qword [r10 + MF64_SIG_LO]
		jb .ret_zero
		sub rsp, 24
		call exp_f64
		add rsp, 24
		lea r10, [rel _consts]
		movsd xmm1, qword [r10 + MF64_ONE]
		addsd xmm1, xmm0
		divsd xmm0, xmm1
		ret

	.ret_one:
		movsd xmm0, qword [r10 + MF64_ONE]
		ret
	.ret_zero:
		movsd xmm0, qword [r10 + MF64_ZERO]
	.ret_self:
		ret

		// asin_f64(xmm0=x) -> xmm0
	asin_f64:
		lea r10, [rel _consts]
		ucomisd xmm0, xmm0
		jp .ret_nan
		movq rax, xmm0
		and rax, qword [r10 + MF64_ABS_MASK]
		test rax, rax
		jz .ret_self            // ±0.0 -> ±0.0
		movq xmm1, rax          // xmm1 = |x|
		movsd xmm2, qword [r10 + MF64_ONE]
		ucomisd xmm1, xmm2
		ja .ret_nan             // |x| > 1.0 -> qNaN
		je .ret_pm_pio2         // |x| == 1.0 -> ±pi/2

		// h = sqrt((1.0 - |x|) * (1.0 + |x|))
		movsd xmm3, xmm2
		subsd xmm3, xmm1
		addsd xmm2, xmm1
		mulsd xmm3, xmm2
		sqrtsd xmm1, xmm3       // xmm1 = h, xmm0 = x

		sub rsp, 8
		call atan2_f64
		add rsp, 8
		ret
	.ret_pm_pio2:
		movq rax, xmm0
		and rax, qword [r10 + MF64_SIGN_MASK]
		or rax, qword [r10 + MF64_PIO2]
		movq xmm0, rax
		ret
	.ret_nan:
		movsd xmm0, qword [r10 + MF64_QNAN]
	.ret_self:
		ret

		// acos_f64(xmm0=x) -> xmm0
	acos_f64:
		lea r10, [rel _consts]
		ucomisd xmm0, xmm0
		jp .ret_nan
		movq rax, xmm0
		and rax, qword [r10 + MF64_ABS_MASK]
		test rax, rax
		jz .ret_pio2            // ±0.0 -> pi/2
		movq xmm1, rax          // xmm1 = |x|
		movsd xmm2, qword [r10 + MF64_ONE]
		ucomisd xmm1, xmm2
		ja .ret_nan             // |x| > 1.0 -> qNaN
		je .ret_edge            // +1.0 -> +0.0, -1.0 -> pi

		// h = sqrt((1.0 - |x|) * (1.0 + |x|))
		movsd xmm3, xmm2
		subsd xmm3, xmm1
		addsd xmm2, xmm1
		mulsd xmm3, xmm2
		sqrtsd xmm3, xmm3       // xmm3 = h
		movsd xmm1, xmm0        // xmm1 = x
		movsd xmm0, xmm3        // xmm0 = h

		sub rsp, 8
		call atan2_f64
		add rsp, 8
		ret
	.ret_edge:
		movq rax, xmm0
		test rax, rax
		js .ret_pi
		movsd xmm0, qword [r10 + MF64_ZERO]
		ret
	.ret_pi:
		movsd xmm0, qword [r10 + MF64_PI]
		ret
	.ret_pio2:
		movsd xmm0, qword [r10 + MF64_PIO2]
		ret
	.ret_nan:
		movsd xmm0, qword [r10 + MF64_QNAN]
		ret

		// hypot_f64(xmm0=x, xmm1=y) -> xmm0
	hypot_f64:
		lea r10, [rel _consts]
		movq rax, xmm0
		movq rcx, xmm1
		mov rdx, qword [r10 + MF64_ABS_MASK]
		and rax, rdx            // ax_bits
		and rcx, rdx            // ay_bits
		mov rdx, qword [r10 + MF64_PINF]
		// IEEE-754: if either |x| or |y| is +Inf, return +Inf even if other is NaN
		cmp rax, rdx
		je .ret_pinf
		cmp rcx, rdx
		je .ret_pinf
		// If either > +Inf -> NaN
		cmp rax, rdx
		ja .ret_nan
		cmp rcx, rdx
		ja .ret_nan

		// Sort: rax = max, rcx = min
		cmp rax, rcx
		jae .ordered
		mov rdx, rax
		mov rax, rcx
		mov rcx, rdx
	.ordered:
		movq xmm0, rax          // a
		test rcx, rcx
		jz .ret_self            // b == 0 -> return a
		movq xmm1, rcx          // b
		divsd xmm1, xmm0        // r = b / a
		mulsd xmm1, xmm1        // r * r
		addsd xmm1, qword [r10 + MF64_ONE]
		sqrtsd xmm1, xmm1
		mulsd xmm0, xmm1
		ret
	.ret_pinf:
		movsd xmm0, qword [r10 + MF64_PINF]
		ret
	.ret_nan:
		movsd xmm0, qword [r10 + MF64_QNAN]
	.ret_self:
		ret

		// cbrt_f64(xmm0=x) -> xmm0
	cbrt_f64:
		lea r10, [rel _consts]
		movq rax, xmm0
		mov r8, rax
		and r8, qword [r10 + MF64_SIGN_MASK]    // r8 = sign bit
		and rax, qword [r10 + MF64_ABS_MASK]    // rax = ax_bits
		test rax, rax
		jz .ret_self                            // ±0.0 -> ±0.0
		mov rdx, qword [r10 + MF64_PINF]
		cmp rax, rdx
		je .ret_self                            // ±Inf -> ±Inf
		ja .ret_nan                             // NaN -> qNaN

		// Check subnormal (exp == 0)
		xor ecx, ecx                            // bias_adj
		mov rdx, rax
		shr rdx, 52
		test rdx, rdx
		jnz .normal
		movq xmm0, rax
		mulsd xmm0, qword [r10 + MF64_TWO54]
		movq rax, xmm0
		mov rcx, -54
		mov rdx, rax
		shr rdx, 52
	.normal:
		sub rdx, 1023
		add rdx, rcx                            // rdx = e (signed)

		// Floor-divide e = 3*q + r with r in {0, 1, 2}
		mov r9, rax                             // save ax_bits
		mov rax, rdx
		cqo
		mov ecx, 3
		idiv rcx                                // rax = q, rdx = r in {-2..2}
		test rdx, rdx
		jns .rem_ok
		add rdx, 3
		dec rax
	.rem_ok:
		mov r11, rax                            // r11 = q
		// Rebuild m_bits in rax (1 <= m < 8)
		mov rax, 0x000fffffffffffff
		and rax, r9
		add rdx, 1023
		shl rdx, 52
		or rax, rdx                             // rax = bits(m)
		movq xmm1, rax                          // xmm1 = m

		// Seed y = f64_from_bits((bits(m) / 3) + (715094163 << 32))
		xor edx, edx
		div rcx                                 // rcx is 3; rax = bits(m) / 3
		add rax, qword [r10 + MF64_CBRT_MAGIC]
		movq xmm0, rax                          // xmm0 = y

		// 3 Halley iterations: p = (y*y)*y; y += y * ((m - p) / (2*p + m))
		mov ecx, 3
	.halley:
		movsd xmm2, xmm0
		mulsd xmm2, xmm0
		mulsd xmm2, xmm0                        // p = y^3
		movsd xmm3, xmm1
		subsd xmm3, xmm2                        // m - p
		movsd xmm4, xmm2
		addsd xmm4, xmm2                        // 2*p
		addsd xmm4, xmm1                        // 2*p + m
		divsd xmm3, xmm4                        // (m - p) / (2*p + m)
		mulsd xmm3, xmm0
		addsd xmm0, xmm3
		dec ecx
		jnz .halley

		// Scale by 2^q and restore sign
		add r11, 1023
		shl r11, 52
		movq xmm2, r11
		mulsd xmm0, xmm2
		movq rax, xmm0
		or rax, r8
		movq xmm0, rax
		ret
	.ret_nan:
		movsd xmm0, qword [r10 + MF64_QNAN]
	.ret_self:
		ret

		// fmod_f64(xmm0=x, xmm1=y) -> xmm0
	fmod_f64:
		lea r10, [rel _consts]
		movq rax, xmm0                          // ux
		movq rdx, xmm1                          // uy
		mov r8, rax
		and r8, qword [r10 + MF64_SIGN_MASK]    // r8 = sign_x
		mov rcx, qword [r10 + MF64_ABS_MASK]
		and rax, rcx                            // rax = ax
		and rdx, rcx                            // rdx = ay
		mov rcx, qword [r10 + MF64_PINF]

		// NaN in either, |x| == Inf, or |y| == 0 -> qNaN
		cmp rax, rcx
		jae .ret_nan
		cmp rdx, rcx
		ja .ret_nan
		test rdx, rdx
		jz .ret_nan

		// |y| == Inf or |x| < |y| -> return x (preserving sign)
		cmp rax, rdx
		jb .ret_self
		// |x| == |y| -> return ±0.0 with x's sign
		je .ret_szero

		// Unpack (ex=r9, mx=rax)
		mov r9, rax
		shr r9, 52
		mov r10, 0x000fffffffffffff
		and rax, r10
		test r9, r9
		jz .x_sub
		mov rcx, 0x0010000000000000
		or rax, rcx
		jmp .unpack_y
	.x_sub:
		bsr rcx, rax
		lea r9, [rcx - 51]
		neg rcx
		add rcx, 52
		shl rax, cl

	.unpack_y:
		// Unpack (ey=r11, my=rdx)
		mov r11, rdx
		shr r11, 52
		and rdx, r10
		test r11, r11
		jz .y_sub
		mov rcx, 0x0010000000000000
		or rdx, rcx
		jmp .div_start
	.y_sub:
		bsr rcx, rdx
		lea r11, [rcx - 51]
		neg rcx
		add rcx, 52
		shl rdx, cl

	.div_start:
		// n = ex - ey (r9 = n >= 0)
		sub r9, r11
		jz .div_final
	.div_loop:
		cmp rax, rdx
		jb .div_skip
		sub rax, rdx
	.div_skip:
		shl rax, 1
		dec r9
		jnz .div_loop
	.div_final:
		cmp rax, rdx
		jb .div_done
		sub rax, rdx
	.div_done:
		test rax, rax
		jz .ret_szero

		// Normalize mx (rax) to bit 52, adjusting ey (r11)
		bsr rcx, rax
		neg rcx
		add rcx, 52
		shl rax, cl
		sub r11, rcx

		// Repack as normal (ey >= 1) or subnormal (ey <= 0)
		cmp r11, 1
		jl .repack_sub
		and rax, r10
		shl r11, 52
		or rax, r11
		or rax, r8
		movq xmm0, rax
		ret
	.repack_sub:
		mov ecx, 1
		sub rcx, r11
		shr rax, cl
		or rax, r8
		movq xmm0, rax
		ret
	.ret_szero:
		movq xmm0, r8
		ret
	.ret_nan:
		movsd xmm0, qword [r10 + MF64_QNAN]
	.ret_self:
		ret

		// ---- Scalar f32 wrappers (xmm0[,xmm1] -> xmm0) ----
	sin_f32:
		sub rsp, 8
		cvtss2sd xmm0, xmm0
		call sin_f64
		cvtsd2ss xmm0, xmm0
		add rsp, 8
		ret

	cos_f32:
		sub rsp, 8
		cvtss2sd xmm0, xmm0
		call cos_f64
		cvtsd2ss xmm0, xmm0
		add rsp, 8
		ret

	tan_f32:
		sub rsp, 8
		cvtss2sd xmm0, xmm0
		call tan_f64
		cvtsd2ss xmm0, xmm0
		add rsp, 8
		ret

	atan_f32:
		sub rsp, 8
		cvtss2sd xmm0, xmm0
		call atan_f64
		cvtsd2ss xmm0, xmm0
		add rsp, 8
		ret

	atan2_f32:
		sub rsp, 8
		cvtss2sd xmm0, xmm0
		cvtss2sd xmm1, xmm1
		call atan2_f64
		cvtsd2ss xmm0, xmm0
		add rsp, 8
		ret

	asin_f32:
		sub rsp, 8
		cvtss2sd xmm0, xmm0
		call asin_f64
		cvtsd2ss xmm0, xmm0
		add rsp, 8
		ret

	acos_f32:
		sub rsp, 8
		cvtss2sd xmm0, xmm0
		call acos_f64
		cvtsd2ss xmm0, xmm0
		add rsp, 8
		ret

	exp_f32:
		sub rsp, 8
		cvtss2sd xmm0, xmm0
		call exp_f64
		cvtsd2ss xmm0, xmm0
		add rsp, 8
		ret

	exp2_f32:
		sub rsp, 8
		cvtss2sd xmm0, xmm0
		call exp2_f64
		cvtsd2ss xmm0, xmm0
		add rsp, 8
		ret

	log_f32:
		sub rsp, 8
		cvtss2sd xmm0, xmm0
		call log_f64
		cvtsd2ss xmm0, xmm0
		add rsp, 8
		ret

	log2_f32:
		sub rsp, 8
		cvtss2sd xmm0, xmm0
		call log2_f64
		cvtsd2ss xmm0, xmm0
		add rsp, 8
		ret

	pow_f32:
		sub rsp, 8
		cvtss2sd xmm0, xmm0
		cvtss2sd xmm1, xmm1
		call pow_f64
		cvtsd2ss xmm0, xmm0
		add rsp, 8
		ret

	cbrt_f32:
		sub rsp, 8
		cvtss2sd xmm0, xmm0
		call cbrt_f64
		cvtsd2ss xmm0, xmm0
		add rsp, 8
		ret

	hypot_f32:
		sub rsp, 8
		cvtss2sd xmm0, xmm0
		cvtss2sd xmm1, xmm1
		call hypot_f64
		cvtsd2ss xmm0, xmm0
		add rsp, 8
		ret

	fmod_f32:
		sub rsp, 8
		cvtss2sd xmm0, xmm0
		cvtss2sd xmm1, xmm1
		call fmod_f64
		cvtsd2ss xmm0, xmm0
		add rsp, 8
		ret

		// ---- GP-ABI bit-pattern wrappers ----
	sin_bits:
		sub rsp, 8
		if_abi win64_x64
			movq xmm0, rcx
		else
			movq xmm0, rdi
		end
		call sin_f64
		movq rax, xmm0
		add rsp, 8
		ret

	exp_bits:
		sub rsp, 8
		if_abi win64_x64
			movq xmm0, rcx
		else
			movq xmm0, rdi
		end
		call exp_f64
		movq rax, xmm0
		add rsp, 8
		ret

	log_bits:
		sub rsp, 8
		if_abi win64_x64
			movq xmm0, rcx
		else
			movq xmm0, rdi
		end
		call log_f64
		movq rax, xmm0
		add rsp, 8
		ret

	sqrt_bits:
		if_abi win64_x64
			movq xmm0, rcx
		else
			movq xmm0, rdi
		end
		sqrtsd xmm0, xmm0
		movq rax, xmm0
		ret

	tanh_bits:
		sub rsp, 8
		if_abi win64_x64
			movq xmm0, rcx
		else
			movq xmm0, rdi
		end
		call tanh_f64
		movq rax, xmm0
		add rsp, 8
		ret

	end
end

// ============================================================================
// Opt-in GP-ABI Hydro-FFI Wrappers (0 bytes unless emitted via `emit mf.text_gp`)
// ============================================================================
region text_gp, align=16

gp_abs_f64:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			call abs_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			bl abs_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_sqrt_f64:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			call sqrt_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			bl sqrt_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_floor_f64:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			call floor_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			bl floor_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_ceil_f64:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			call ceil_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			bl ceil_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_trunc_f64:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			call trunc_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			bl trunc_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_min_f64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			movq xmm1, @a1
			call min_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			fmov d1, @a1
			bl min_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_max_f64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			movq xmm1, @a1
			call max_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			fmov d1, @a1
			bl max_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_exp_f64:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			call exp_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			bl exp_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_exp2_f64:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			call exp2_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			bl exp2_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_log_f64:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			call log_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			bl log_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_log2_f64:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			call log2_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			bl log2_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_sin_f64:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			call sin_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			bl sin_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_cos_f64:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			call cos_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			bl cos_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_tan_f64:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			call tan_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			bl tan_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_asin_f64:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			call asin_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			bl asin_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_acos_f64:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			call acos_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			bl acos_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_atan_f64:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			call atan_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			bl atan_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_atan2_f64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			movq xmm1, @a1
			call atan2_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			fmov d1, @a1
			bl atan2_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_pow_f64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			movq xmm1, @a1
			call pow_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			fmov d1, @a1
			bl pow_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_hypot_f64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			movq xmm1, @a1
			call hypot_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			fmov d1, @a1
			bl hypot_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_tanh_f64:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			call tanh_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			bl tanh_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_sigmoid_f64:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			call sigmoid_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			bl sigmoid_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_cbrt_f64:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			call cbrt_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			bl cbrt_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

gp_fmod_f64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		if_arch x86_64
			sub rsp, 8
			movq xmm0, @a0
			movq xmm1, @a1
			call fmod_f64
			movq @r0, xmm0
			add rsp, 8
		elseif_arch aarch64
			stp x29, x30, [sp, -16]!
			fmov d0, @a0
			fmov d1, @a1
			bl fmod_f64
			fmov @r0, d0
			ldp x29, x30, [sp], 16
		end
		ret
	end

end
