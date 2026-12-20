// std/math/f64_bits.asm — Layer 1: Dual-Arch Portable GP-Bit IEEE-754 f64 Math
// Dependencies: std/math/float64.asm (genuinely freestanding, zero OS, zero mutable globals)
// Regions: text (self-contained: embeds mf.rodata and mf.text)
// ABI:
//   All arguments and return values are IEEE-754 f64 (or f32/i64/u64) bit patterns
//   in portable GP registers (abi.arg0..arg1 -> abi.ret0).
//   Pin-safe: never touches abi.s0..s5 (including r15 / x28).
//   Emits 0 bytes on import; emit `f64.text` to place code and constants.

module_version 1, 0, 0

import "std/math/float64.asm" as mf

// ---- Constants (IEEE-754 f64 bit patterns) ----
ZERO     = 0x0000000000000000
HALF     = 0x3FE0000000000000
ONE      = 0x3FF0000000000000
NEG_ONE  = 0xBFF0000000000000
TWO      = 0x4000000000000000
PI       = 0x400921FB54442D18
TAU      = 0x401921FB54442D18
POS_INF  = 0x7FF0000000000000
NEG_INF  = 0xFFF0000000000000
ABS_MASK = 0x7FFFFFFFFFFFFFFF
SIGN_BIT = 0x8000000000000000

// Internal constants
_TWO63   = 0x43E0000000000000    // 2^63 as f64
_TWO52   = 0x4330000000000000    // 2^52 as f64

// ---- Contracts ----

// -- Basic arithmetic & bit ops --

// hydro: function add(a: u64, b: u64): u64
contract add
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.farg0, abi.farg1
	stack_max 0
	stack_net 0
end

// hydro: function sub(a: u64, b: u64): u64
contract sub
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.farg0, abi.farg1
	stack_max 0
	stack_net 0
end

// hydro: function mul(a: u64, b: u64): u64
contract mul
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.farg0, abi.farg1
	stack_max 0
	stack_net 0
end

// hydro: function div(a: u64, b: u64): u64
contract div
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.farg0, abi.farg1
	stack_max 0
	stack_net 0
end

// hydro: function sqrt(x: u64): u64
contract sqrt
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.farg0
	stack_max 0
	stack_net 0
end

// hydro: function neg(x: u64): u64
contract neg
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == old(abi.arg0) ^ 0x8000000000000000
end

// hydro: function abs(x: u64): u64
contract abs
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == old(abi.arg0) & 0x7FFFFFFFFFFFFFFF
end

// hydro: function min(a: u64, b: u64): u64
contract min
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 16
	stack_net 0
end

// hydro: function max(a: u64, b: u64): u64
contract max
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 16
	stack_net 0
end

// hydro: function clamp(x: u64, lo: u64, hi: u64): u64
contract clamp
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 64
	stack_net 0
end

// hydro: function lerp(a: u64, b: u64, t: u64): u64
contract lerp
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.farg0, abi.farg1, abi.farg2
	stack_max 0
	stack_net 0
end

// -- Comparisons & predicates --

// hydro: function cmp_lt(a: u64, b: u64): bool
contract cmp_lt
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.farg0, abi.farg1, flags
	stack_max 0
	stack_net 0
end

// hydro: function cmp_le(a: u64, b: u64): bool
contract cmp_le
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.farg0, abi.farg1, flags
	stack_max 0
	stack_net 0
end

// hydro: function cmp_gt(a: u64, b: u64): bool
contract cmp_gt
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.farg0, abi.farg1, flags
	stack_max 0
	stack_net 0
end

// hydro: function cmp_ge(a: u64, b: u64): bool
contract cmp_ge
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.farg0, abi.farg1, flags
	stack_max 0
	stack_net 0
end

// hydro: function cmp_eq(a: u64, b: u64): bool
contract cmp_eq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.farg0, abi.farg1, flags
	stack_max 0
	stack_net 0
end

// hydro: function is_nan(x: u64): bool
contract is_nan
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == if((old(abi.arg0) << 1) >u 0xFFE0000000000000, 1, 0)
end

// hydro: function is_finite(x: u64): bool
contract is_finite
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == if((old(abi.arg0) << 1) <u 0xFFE0000000000000, 1, 0)
end

// -- Conversions --

// hydro: function from_i64(v: i64): u64
contract from_i64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.farg0
	stack_max 0
	stack_net 0
end

// hydro: function to_i64(x: u64): i64
contract to_i64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.farg0, flags
	stack_max 0
	stack_net 0
end

// hydro: function from_u64(v: u64): u64
contract from_u64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, abi.farg0, flags
	stack_max 0
	stack_net 0
end

// hydro: function to_u64(x: u64): u64
contract to_u64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.farg0, abi.farg1, flags
	stack_max 0
	stack_net 0
end

// hydro: function to_f32(x: u64): u32
contract to_f32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.farg0
	stack_max 0
	stack_net 0
end

// hydro: function from_f32(x: u32): u64
contract from_f32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.farg0
	stack_max 0
	stack_net 0
end

// -- Rounding & transcendentals --

// hydro: function floor(x: u64): u64
contract floor
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 16
	stack_net 0
end

// hydro: function ceil(x: u64): u64
contract ceil
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 16
	stack_net 0
end

// hydro: function trunc(x: u64): u64
contract trunc
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 16
	stack_net 0
end

// hydro: function round(x: u64): u64
contract round
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, abi.farg0, abi.farg1, abi.farg2, flags
	stack_max 0
	stack_net 0
end

// hydro: function fmod(x: u64, y: u64): u64
contract fmod
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 16
	stack_net 0
end

// hydro: function hypot(x: u64, y: u64): u64
contract hypot
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 16
	stack_net 0
end

// hydro: function cbrt(x: u64): u64
contract cbrt
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 16
	stack_net 0
end

// hydro: function sin(x: u64): u64
contract sin
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 16
	stack_net 0
end

// hydro: function cos(x: u64): u64
contract cos
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 16
	stack_net 0
end

// hydro: function tan(x: u64): u64
contract tan
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 16
	stack_net 0
end

// hydro: function asin(x: u64): u64
contract asin
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 64
	stack_net 0
end

// hydro: function acos(x: u64): u64
contract acos
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 64
	stack_net 0
end

// hydro: function atan(x: u64): u64
contract atan
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 16
	stack_net 0
end

// hydro: function atan2(y: u64, x: u64): u64
contract atan2
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 48
	stack_net 0
end

// hydro: function exp(x: u64): u64
contract exp
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 16
	stack_net 0
end

// hydro: function exp2(x: u64): u64
contract exp2
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 16
	stack_net 0
end

// hydro: function log(x: u64): u64
contract log
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 16
	stack_net 0
end

// hydro: function log2(x: u64): u64
contract log2
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 16
	stack_net 0
end

// hydro: function pow(x: u64, y: u64): u64
contract pow
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 48
	stack_net 0
end

// hydro: function tanh(x: u64): u64
contract tanh
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 48
	stack_net 0
end

// hydro: function sigmoid(x: u64): u64
contract sigmoid
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 48
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================
region text, align=16

// ---- Basic arithmetic & bit ops ----

align 16
add:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		if_arch aarch64
			fmov d0, @a
			fmov d1, @b
			fadd d0, d0, d1
			fmov @r, d0
		elseif_arch x86_64
			movq xmm0, @a
			movq xmm1, @b
			addsd xmm0, xmm1
			movq @r, xmm0
		end
		ret
	end

align 16
sub:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		if_arch aarch64
			fmov d0, @a
			fmov d1, @b
			fsub d0, d0, d1
			fmov @r, d0
		elseif_arch x86_64
			movq xmm0, @a
			movq xmm1, @b
			subsd xmm0, xmm1
			movq @r, xmm0
		end
		ret
	end

align 16
mul:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		if_arch aarch64
			fmov d0, @a
			fmov d1, @b
			fmul d0, d0, d1
			fmov @r, d0
		elseif_arch x86_64
			movq xmm0, @a
			movq xmm1, @b
			mulsd xmm0, xmm1
			movq @r, xmm0
		end
		ret
	end

align 16
div:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		if_arch aarch64
			fmov d0, @a
			fmov d1, @b
			fdiv d0, d0, d1
			fmov @r, d0
		elseif_arch x86_64
			movq xmm0, @a
			movq xmm1, @b
			divsd xmm0, xmm1
			movq @r, xmm0
		end
		ret
	end

align 16
sqrt:
	do
		let a @ abi.arg0, r @ abi.ret0
		if_arch aarch64
			fmov d0, @a
			fsqrt d0, d0
			fmov @r, d0
		elseif_arch x86_64
			movq xmm0, @a
			sqrtsd xmm0, xmm0
			movq @r, xmm0
		end
		ret
	end

align 16
neg:
	do
		let a @ abi.arg0, r @ abi.ret0, m @ abi.t0
		r := a
		m = 1
		m <<= 63
		r ^= m
		ret
	end

align 16
abs:
	do
		let a @ abi.arg0, r @ abi.ret0
		r := a
		r <<= 1
		r >>= 1
		ret
	end

align 16
min:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				fmov d1, @b
				bl mf.min_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				movq xmm1, @b
				call mf.min_f64
				movq @r, xmm0
			end
		end
		ret
	end

align 16
max:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				fmov d1, @b
				bl mf.max_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				movq xmm1, @b
				call mf.max_f64
				movq @r, xmm0
			end
		end
		ret
	end

// clamp(x, lo, hi) = min(max(x, lo), hi)
align 16
clamp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let hi @ abi.s0
		frame save abi.lr, abi.s0, align 16
			hi = a2
			invoke max
			a0 := r0
			a1 = hi
			invoke min
		end
		ret
	end

// lerp(a, b, t) = a + (b - a) * t
align 16
lerp:
	do
		let a @ abi.arg0, b @ abi.arg1, t @ abi.arg2, r @ abi.ret0
		if_arch aarch64
			fmov d0, @a
			fmov d1, @b
			fmov d2, @t
			fsub d1, d1, d0
			fmul d1, d1, d2
			fadd d0, d0, d1
			fmov @r, d0
		elseif_arch x86_64
			movq xmm0, @a
			movq xmm1, @b
			movq xmm2, @t
			subsd xmm1, xmm0
			mulsd xmm1, xmm2
			addsd xmm0, xmm1
			movq @r, xmm0
		end
		ret
	end

// ---- Comparisons & predicates (NaN-safe per IEEE-754) ----

align 16
cmp_lt:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		if_arch aarch64
			fmov d0, @a
			fmov d1, @b
			fcmp d0, d1
			cset @r, mi
		elseif_arch x86_64
			movq xmm0, @a
			movq xmm1, @b
			xor eax, eax
			ucomisd xmm1, xmm0
			seta al
		end
		ret
	end

align 16
cmp_le:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		if_arch aarch64
			fmov d0, @a
			fmov d1, @b
			fcmp d0, d1
			cset @r, ls
		elseif_arch x86_64
			movq xmm0, @a
			movq xmm1, @b
			xor eax, eax
			ucomisd xmm1, xmm0
			setae al
		end
		ret
	end

align 16
cmp_gt:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		if_arch aarch64
			fmov d0, @a
			fmov d1, @b
			fcmp d0, d1
			cset @r, gt
		elseif_arch x86_64
			movq xmm0, @a
			movq xmm1, @b
			xor eax, eax
			ucomisd xmm0, xmm1
			seta al
		end
		ret
	end

align 16
cmp_ge:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		if_arch aarch64
			fmov d0, @a
			fmov d1, @b
			fcmp d0, d1
			cset @r, ge
		elseif_arch x86_64
			movq xmm0, @a
			movq xmm1, @b
			xor eax, eax
			ucomisd xmm0, xmm1
			setae al
		end
		ret
	end

align 16
cmp_eq:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		if_arch aarch64
			fmov d0, @a
			fmov d1, @b
			fcmp d0, d1
			cset @r, eq
		elseif_arch x86_64
			movq xmm0, @a
			movq xmm1, @b
			xor eax, eax
			ucomisd xmm0, xmm1
			sete al
			setnp r10b
			and al, r10b
		end
		ret
	end

align 16
is_nan:
	do
		let a @ abi.arg0, r @ abi.ret0, x @ abi.t0, inf_sh1 @ abi.t1
		x = a
		x <<= 1
		inf_sh1 = 0x7ff
		inf_sh1 <<= 53
		if x >u inf_sh1 then
			r = 1
		else
			r = 0
		end
		ret
	end

align 16
is_finite:
	do
		let a @ abi.arg0, r @ abi.ret0, x @ abi.t0, inf_sh1 @ abi.t1
		x = a
		x <<= 1
		inf_sh1 = 0x7ff
		inf_sh1 <<= 53
		if x <u inf_sh1 then
			r = 1
		else
			r = 0
		end
		ret
	end

// ---- Conversions ----

align 16
from_i64:
	do
		let v @ abi.arg0, r @ abi.ret0
		if_arch aarch64
			scvtf d0, @v
			fmov @r, d0
		elseif_arch x86_64
			cvtsi2sd xmm0, @v
			movq @r, xmm0
		end
		ret
	end

align 16
to_i64:
	do
		let x @ abi.arg0, r @ abi.ret0
		if_arch aarch64
			fmov d0, @x
			fcvtzs @r, d0
		elseif_arch x86_64
			movq xmm0, @x
			ucomisd xmm0, xmm0
			jp .ret_zero
			cvttsd2si @r, xmm0
			ret
			.ret_zero:
			xor @r:32, @r:32
		end
		ret
	end

align 16
from_u64:
	do
		let v @ abi.arg0, r @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		if_arch aarch64
			ucvtf d0, @v
			fmov @r, d0
		elseif_arch x86_64
			test @v, @v
			js .hi_bit
			cvtsi2sd xmm0, @v
			movq @r, xmm0
			ret
			.hi_bit:
			mov @t0, @v
			mov @t1, @v
			shr @t0, 1
			and @t1, 1
			or @t0, @t1
			cvtsi2sd xmm0, @t0
			addsd xmm0, xmm0
			movq @r, xmm0
		end
		ret
	end

align 16
to_u64:
	do
		let x @ abi.arg0, r @ abi.ret0, t0 @ abi.t0
		if_arch aarch64
			fmov d0, @x
			fcvtzu @r, d0
		elseif_arch x86_64
			movq xmm0, @x
			xorpd xmm1, xmm1
			ucomisd xmm0, xmm1
			jbe .ret_zero
			mov @t0, _TWO63
			movq xmm1, @t0
			ucomisd xmm0, xmm1
			jae .ge_2p63
			cvttsd2si @r, xmm0
			ret
			.ge_2p63:
			subsd xmm0, xmm1
			cvttsd2si @r, xmm0
			mov @t0, SIGN_BIT
			xor @r, @t0
			ret
			.ret_zero:
			xor @r:32, @r:32
		end
		ret
	end

align 16
to_f32:
	do
		let x @ abi.arg0, r @ abi.ret0
		if_arch aarch64
			fmov d0, @x
			fcvt s0, d0
			fmov @r:32, s0
		elseif_arch x86_64
			movq xmm0, @x
			cvtsd2ss xmm0, xmm0
			movd @r:32, xmm0
		end
		ret
	end

align 16
from_f32:
	do
		let x @ abi.arg0, r @ abi.ret0
		if_arch aarch64
			fmov s0, @x:32
			fcvt d0, s0
			fmov @r, d0
		elseif_arch x86_64
			movd xmm0, @x:32
			cvtss2sd xmm0, xmm0
			movq @r, xmm0
		end
		ret
	end

// ---- Rounding & transcendentals (delegating to std/math/float64.asm) ----

align 16
floor:
	do
		let a @ abi.arg0, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				bl mf.floor_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				call mf.floor_f64
				movq @r, xmm0
			end
		end
		ret
	end

align 16
ceil:
	do
		let a @ abi.arg0, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				bl mf.ceil_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				call mf.ceil_f64
				movq @r, xmm0
			end
		end
		ret
	end

align 16
trunc:
	do
		let a @ abi.arg0, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				bl mf.trunc_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				call mf.trunc_f64
				movq @r, xmm0
			end
		end
		ret
	end

// round(x): round half away from zero (standard C round), preserving -0.0 / Inf / NaN
align 16
round:
	do
		let a @ abi.arg0, r @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		if_arch aarch64
			fmov d0, @a
			frinta d0, d0
			fmov @r, d0
		elseif_arch x86_64
			mov @r, @a
			mov @t0, ABS_MASK
			and @t0, @a
			test @t0, @t0
			jz .done
			mov @t1, _TWO52
			cmp @t0, @t1
			jae .done
			movq xmm0, @t0
			cvttsd2si @t1, xmm0
			cvtsi2sd xmm1, @t1
			subsd xmm0, xmm1
			mov @t0, HALF
			movq xmm2, @t0
			ucomisd xmm0, xmm2
			jb .apply_sign
			add @t1, 1
			cvtsi2sd xmm1, @t1
			.apply_sign:
			movq @r, xmm1
			mov @t0, SIGN_BIT
			and @t0, @a
			or @r, @t0
			.done:
		end
		ret
	end

align 16
fmod:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				fmov d1, @b
				bl mf.fmod_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				movq xmm1, @b
				call mf.fmod_f64
				movq @r, xmm0
			end
		end
		ret
	end

align 16
hypot:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				fmov d1, @b
				bl mf.hypot_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				movq xmm1, @b
				call mf.hypot_f64
				movq @r, xmm0
			end
		end
		ret
	end

align 16
cbrt:
	do
		let a @ abi.arg0, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				bl mf.cbrt_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				call mf.cbrt_f64
				movq @r, xmm0
			end
		end
		ret
	end

align 16
sin:
	do
		let a @ abi.arg0, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				bl mf.sin_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				call mf.sin_f64
				movq @r, xmm0
			end
		end
		ret
	end

align 16
cos:
	do
		let a @ abi.arg0, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				bl mf.cos_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				call mf.cos_f64
				movq @r, xmm0
			end
		end
		ret
	end

align 16
tan:
	do
		let a @ abi.arg0, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				bl mf.tan_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				call mf.tan_f64
				movq @r, xmm0
			end
		end
		ret
	end

align 16
asin:
	do
		let a @ abi.arg0, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				bl mf.asin_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				call mf.asin_f64
				movq @r, xmm0
			end
		end
		ret
	end

align 16
acos:
	do
		let a @ abi.arg0, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				bl mf.acos_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				call mf.acos_f64
				movq @r, xmm0
			end
		end
		ret
	end

align 16
atan:
	do
		let a @ abi.arg0, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				bl mf.atan_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				call mf.atan_f64
				movq @r, xmm0
			end
		end
		ret
	end

align 16
atan2:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				fmov d1, @b
				bl mf.atan2_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				movq xmm1, @b
				call mf.atan2_f64
				movq @r, xmm0
			end
		end
		ret
	end

align 16
exp:
	do
		let a @ abi.arg0, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				bl mf.exp_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				call mf.exp_f64
				movq @r, xmm0
			end
		end
		ret
	end

align 16
exp2:
	do
		let a @ abi.arg0, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				bl mf.exp2_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				call mf.exp2_f64
				movq @r, xmm0
			end
		end
		ret
	end

align 16
log:
	do
		let a @ abi.arg0, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				bl mf.log_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				call mf.log_f64
				movq @r, xmm0
			end
		end
		ret
	end

align 16
log2:
	do
		let a @ abi.arg0, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				bl mf.log2_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				call mf.log2_f64
				movq @r, xmm0
			end
		end
		ret
	end

align 16
pow:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				fmov d1, @b
				bl mf.pow_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				movq xmm1, @b
				call mf.pow_f64
				movq @r, xmm0
			end
		end
		ret
	end

align 16
tanh:
	do
		let a @ abi.arg0, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				bl mf.tanh_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				call mf.tanh_f64
				movq @r, xmm0
			end
		end
		ret
	end

align 16
sigmoid:
	do
		let a @ abi.arg0, r @ abi.ret0
		frame save abi.lr, align 16
			if_arch aarch64
				fmov d0, @a
				bl mf.sigmoid_f64
				fmov @r, d0
			elseif_arch x86_64
				movq xmm0, @a
				call mf.sigmoid_f64
				movq @r, xmm0
			end
		end
		ret
	end

// Embed underlying std/math/float64.asm code and read-only constant tables
	emit mf.text
	emit mf.rodata

end
