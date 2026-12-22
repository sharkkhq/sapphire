// std/math/ops.asm — Layer 1: Dual-arch safe portable division/mod, variable shifts,
//                    rotates, byte-swap, SWAR popcnt, and 64x64->128 multiply.
// Dependencies: none (genuinely freestanding, zero OS, zero mutable global state)
// Regions: text

module_version 1, 0, 0

// ---- Contracts ----

// hydro: function divrem_u64(a: u64, b: u64): (u64, u64)
contract divrem_u64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function div_u64_checked(a: u64, b: u64): (u64, bool)
contract div_u64_checked
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function mod_u64_checked(a: u64, b: u64): (u64, bool)
contract mod_u64_checked
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function div_s64_checked(a: i64, b: i64): (i64, bool)
contract div_s64_checked
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function mod_s64_checked(a: i64, b: i64): (i64, bool)
contract mod_s64_checked
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function floor_div_s64(a: i64, b: i64): (i64, bool)
contract floor_div_s64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function floor_mod_s64(a: i64, b: i64): (i64, bool)
contract floor_mod_s64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function shl_mask64(x: u64, n: u64): u64
contract shl_mask64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg3, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == old(abi.arg0) << (old(abi.arg1) & 63)
end

// hydro: function shr_mask64(x: u64, n: u64): u64
contract shr_mask64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg3, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == old(abi.arg0) >>u (old(abi.arg1) & 63)
end

// hydro: function sar_mask64(x: i64, n: u64): i64
contract sar_mask64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg3, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == old(abi.arg0) >>s (old(abi.arg1) & 63)
end

// hydro: function shl_mask32(x: u32, n: u32): u32
contract shl_mask32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg3, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == zext32(zext32(old(abi.arg0)) << (old(abi.arg1) & 31))
end

// hydro: function shr_mask32(x: u32, n: u32): u32
contract shr_mask32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg3, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == zext32(zext32(old(abi.arg0)) >>u (old(abi.arg1) & 31))
end

// hydro: function sar_mask32(x: i32, n: u32): i32
contract sar_mask32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg3, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == zext32(sext32(old(abi.arg0)) >>s (old(abi.arg1) & 31))
end

// hydro: function rotl64(x: u64, n: u64): u64
contract rotl64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg3, abi.t0, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == (old(abi.arg0) << (old(abi.arg1) & 63)) | (old(abi.arg0) >>u (64 - (old(abi.arg1) & 63)))
end

// hydro: function rotr64(x: u64, n: u64): u64
contract rotr64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg3, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == (old(abi.arg0) >>u (old(abi.arg1) & 63)) | (old(abi.arg0) << (64 - (old(abi.arg1) & 63)))
end

// hydro: function rotl32(x: u32, n: u32): u32
contract rotl32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg3, abi.t0, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == zext32((zext32(old(abi.arg0)) << (old(abi.arg1) & 31)) | (zext32(old(abi.arg0)) >>u (32 - (old(abi.arg1) & 31))))
end

// hydro: function rotr32(x: u32, n: u32): u32
contract rotr32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg3, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == zext32((zext32(old(abi.arg0)) >>u (old(abi.arg1) & 31)) | (zext32(old(abi.arg0)) << (32 - (old(abi.arg1) & 31))))
end

// hydro: function bswap32(x: u32): u32
contract bswap32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  none
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == zext32(((old(abi.arg0) & 0xFF) << 24) | (((old(abi.arg0) & 0xFF00) << 8)) | (((old(abi.arg0) >>u 8) & 0xFF00)) | (((old(abi.arg0) >>u 24) & 0xFF)))
end

// hydro: function bswap64(x: u64): u64
contract bswap64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  none
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == (((old(abi.arg0) & 0xFF) << 56) | (((old(abi.arg0) & 0xFF00) << 40)) | (((old(abi.arg0) & 0xFF0000) << 24)) | (((old(abi.arg0) & 0xFF000000) << 8)) | (((old(abi.arg0) & 0xFF00000000) >>u 8)) | (((old(abi.arg0) & 0xFF0000000000) >>u 24)) | (((old(abi.arg0) & 0xFF000000000000) >>u 40)) | (((old(abi.arg0) & 0xFF00000000000000) >>u 56)))
end

// hydro: function popcnt64(x: u64): u64
contract popcnt64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function mul128_u64(a: u64, b: u64): (u64, u64)
contract mul128_u64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function mul_i64_checked(a: i64, b: i64): (i64, bool)
contract mul_i64_checked
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function mul_i48_checked(a: i64, b: i64): (i64, bool)
contract mul_i48_checked
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function f32_to_i64_checked(v: f32): (i64, bool)
if_arch x86_64
	contract f32_to_i64_checked
		inputs    abi.arg0
		outputs   abi.ret0, abi.ret1
		clobbers  abi.t0, abi.t1, xmm0..xmm2, flags
		stack_max 0
		stack_net 0
	end
elseif_arch aarch64
	contract f32_to_i64_checked
		inputs    abi.arg0
		outputs   abi.ret0, abi.ret1
		clobbers  abi.t0, abi.t1, v0..v1, flags
		stack_max 0
		stack_net 0
	end
end
// hydro: function f32_to_u64_checked(v: f32): (u64, bool)
if_arch x86_64
	contract f32_to_u64_checked
		inputs    abi.arg0
		outputs   abi.ret0, abi.ret1
		clobbers  abi.t0, abi.t1, xmm0..xmm2, flags
		stack_max 0
		stack_net 0
	end
elseif_arch aarch64
	contract f32_to_u64_checked
		inputs    abi.arg0
		outputs   abi.ret0, abi.ret1
		clobbers  abi.t0, abi.t1, v0..v1, flags
		stack_max 0
		stack_net 0
	end
end
// hydro: function f64_to_i64_checked(v: f64): (i64, bool)
if_arch x86_64
	contract f64_to_i64_checked
		inputs    abi.arg0
		outputs   abi.ret0, abi.ret1
		clobbers  abi.t0, abi.t1, xmm0..xmm2, flags
		stack_max 0
		stack_net 0
	end
elseif_arch aarch64
	contract f64_to_i64_checked
		inputs    abi.arg0
		outputs   abi.ret0, abi.ret1
		clobbers  abi.t0, abi.t1, v0..v1, flags
		stack_max 0
		stack_net 0
	end
end
// hydro: function f64_to_u64_checked(v: f64): (u64, bool)
if_arch x86_64
	contract f64_to_u64_checked
		inputs    abi.arg0
		outputs   abi.ret0, abi.ret1
		clobbers  abi.t0, abi.t1, xmm0..xmm2, flags
		stack_max 0
		stack_net 0
	end
elseif_arch aarch64
	contract f64_to_u64_checked
		inputs    abi.arg0
		outputs   abi.ret0, abi.ret1
		clobbers  abi.t0, abi.t1, v0..v1, flags
		stack_max 0
		stack_net 0
	end
end
// hydro: function i64_to_f32_checked(v: i64): (f32, bool)
if_arch x86_64
	contract i64_to_f32_checked
		inputs    abi.arg0
		outputs   abi.ret0, abi.ret1
		clobbers  abi.t0, abi.t1, xmm0..xmm2, flags
		stack_max 0
		stack_net 0
	end
elseif_arch aarch64
	contract i64_to_f32_checked
		inputs    abi.arg0
		outputs   abi.ret0, abi.ret1
		clobbers  abi.t0, abi.t1, v0..v1, flags
		stack_max 0
		stack_net 0
	end
end
// hydro: function u64_to_f32_checked(v: u64): (f32, bool)
if_arch x86_64
	contract u64_to_f32_checked
		inputs    abi.arg0
		outputs   abi.ret0, abi.ret1
		clobbers  abi.t0, abi.t1, xmm0..xmm2, flags
		stack_max 0
		stack_net 0
	end
elseif_arch aarch64
	contract u64_to_f32_checked
		inputs    abi.arg0
		outputs   abi.ret0, abi.ret1
		clobbers  abi.t0, abi.t1, v0..v1, flags
		stack_max 0
		stack_net 0
	end
end
// hydro: function i64_to_f64_checked(v: i64): (f64, bool)
if_arch x86_64
	contract i64_to_f64_checked
		inputs    abi.arg0
		outputs   abi.ret0, abi.ret1
		clobbers  abi.t0, abi.t1, xmm0..xmm2, flags
		stack_max 0
		stack_net 0
	end
elseif_arch aarch64
	contract i64_to_f64_checked
		inputs    abi.arg0
		outputs   abi.ret0, abi.ret1
		clobbers  abi.t0, abi.t1, v0..v1, flags
		stack_max 0
		stack_net 0
	end
end
// hydro: function u64_to_f64_checked(v: u64): (f64, bool)
if_arch x86_64
	contract u64_to_f64_checked
		inputs    abi.arg0
		outputs   abi.ret0, abi.ret1
		clobbers  abi.t0, abi.t1, xmm0..xmm2, flags
		stack_max 0
		stack_net 0
	end
elseif_arch aarch64
	contract u64_to_f64_checked
		inputs    abi.arg0
		outputs   abi.ret0, abi.ret1
		clobbers  abi.t0, abi.t1, v0..v1, flags
		stack_max 0
		stack_net 0
	end
end
// ---- Implementation ----

region text, align=16

// divrem_u64 — unsigned 64-bit division and remainder; returns (0, 0) if b == 0
divrem_u64:
	do
		let a @ abi.arg0, b @ abi.arg1
		let q @ abi.ret0, r @ abi.ret1
		let tmp @ abi.t0

		if b == 0 then
			q = 0
			r = 0
			ret
		end

		if_arch aarch64
			udiv @tmp, @a, @b
			msub @r, @tmp, @b, @a
			mov @q, @tmp
		elseif_arch x86_64
			mov @tmp, @b
			mov @q, @a
			xor edx, edx
			div @tmp
		end
		ret
	end

// div_u64_checked — unsigned 64-bit division; returns (a / b, 1) or (0, 0) if b == 0
div_u64_checked:
	do
		let a @ abi.arg0, b @ abi.arg1
		let q @ abi.ret0, ok @ abi.ret1
		let tmp @ abi.t0

		if b == 0 then
			q = 0
			ok = 0
			ret
		end

		if_arch aarch64
			udiv @q, @a, @b
		elseif_arch x86_64
			mov @tmp, @b
			mov @q, @a
			xor edx, edx
			div @tmp
		end
		ok = 1
		ret
	end

// mod_u64_checked — unsigned 64-bit remainder; returns (a % b, 1) or (0, 0) if b == 0
mod_u64_checked:
	do
		let a @ abi.arg0, b @ abi.arg1
		let rem @ abi.ret0, ok @ abi.ret1
		let tmp @ abi.t0

		if b == 0 then
			rem = 0
			ok = 0
			ret
		end

		if_arch aarch64
			udiv @tmp, @a, @b
			msub @rem, @tmp, @b, @a
		elseif_arch x86_64
			mov @tmp, @b
			mov @rem, @a
			xor edx, edx
			div @tmp
			mov @rem, rdx
		end
		ok = 1
		ret
	end

// div_s64_checked — signed 64-bit division (truncated toward zero);
// returns (0, 0) if b == 0 or (a == INT64_MIN && b == -1)
div_s64_checked:
	do
		let a @ abi.arg0, b @ abi.arg1
		let q @ abi.ret0, ok @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		if b == 0 then
			q = 0
			ok = 0
			ret
		end

		t0 = b
		t0 += 1
		if t0 == 0 then
			t1 = 1
			t1 <<= 63
			if a == t1 then
				q = 0
				ok = 0
				ret
			end
		end

		if_arch aarch64
			sdiv @q, @a, @b
		elseif_arch x86_64
			mov @t0, @b
			mov @q, @a
			cqo
			idiv @t0
		end
		ok = 1
		ret
	end

// mod_s64_checked — signed 64-bit remainder (sign of dividend);
// returns (0, 0) if b == 0 or (a == INT64_MIN && b == -1)
mod_s64_checked:
	do
		let a @ abi.arg0, b @ abi.arg1
		let rem @ abi.ret0, ok @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		if b == 0 then
			rem = 0
			ok = 0
			ret
		end

		t0 = b
		t0 += 1
		if t0 == 0 then
			t1 = 1
			t1 <<= 63
			if a == t1 then
				rem = 0
				ok = 0
				ret
			end
		end

		if_arch aarch64
			sdiv @t0, @a, @b
			msub @rem, @t0, @b, @a
		elseif_arch x86_64
			mov @t0, @b
			mov @rem, @a
			cqo
			idiv @t0
			mov @rem, rdx
		end
		ok = 1
		ret
	end

// floor_div_s64 — signed 64-bit floor division (toward -infinity, Lua/Python //);
// returns (0, 0) if b == 0, or (INT64_MIN, 0) if (a == INT64_MIN && b == -1)
floor_div_s64:
	do
		let a @ abi.arg0, b @ abi.arg1
		let q @ abi.ret0, ok @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		if b == 0 then
			q = 0
			ok = 0
			ret
		end

		t0 = b
		t0 += 1
		if t0 == 0 then
			t1 = 1
			t1 <<= 63
			if a == t1 then
				q = t1
				ok = 0
				ret
			end
		end

		if_arch aarch64
			mov @t0, @b
			sdiv @ok, @a, @t0
			msub @t1, @ok, @t0, @a
			mov @q, @ok
		elseif_arch x86_64
			mov @t0, @b
			mov @q, @a
			cqo
			idiv @t0
			mov @t1, rdx
		end
		if t1 ~= 0 then
			t1 ^= t0
			if t1 <s 0 then
				q -= 1
			end
		end
		ok = 1
		ret
	end

// floor_mod_s64 — signed 64-bit floor modulo (sign of divisor, Lua/Python %);
// returns (0, 0) if b == 0, or (0, 1) if (a == INT64_MIN && b == -1)
floor_mod_s64:
	do
		let a @ abi.arg0, b @ abi.arg1
		let rem @ abi.ret0, ok @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		if b == 0 then
			rem = 0
			ok = 0
			ret
		end

		t0 = b
		t0 += 1
		if t0 == 0 then
			t1 = 1
			t1 <<= 63
			if a == t1 then
				rem = 0
				ok = 1
				ret
			end
		end

		if_arch aarch64
			mov @t0, @b
			sdiv @t1, @a, @t0
			msub @rem, @t1, @t0, @a
		elseif_arch x86_64
			mov @t0, @b
			mov @rem, @a
			cqo
			idiv @t0
			mov @rem, rdx
		end
		if rem ~= 0 then
			t1 = rem
			t1 ^= t0
			if t1 <s 0 then
				rem += t0
			end
		end
		ok = 1
		ret
	end

// shl_mask64 — logical left shift 64-bit by (n & 63)
shl_mask64:
	do
		let x @ abi.arg0, n @ abi.arg1
		let r @ abi.ret0

		r := x
		if_arch aarch64
			lsl @r, @r, @n
		elseif_arch x86_64
			mov ecx, @n:32
			shl @r, cl
		end
		ret
	end

// shr_mask64 — logical right shift 64-bit by (n & 63)
shr_mask64:
	do
		let x @ abi.arg0, n @ abi.arg1
		let r @ abi.ret0

		r := x
		if_arch aarch64
			lsr @r, @r, @n
		elseif_arch x86_64
			mov ecx, @n:32
			shr @r, cl
		end
		ret
	end

// sar_mask64 — arithmetic right shift 64-bit by (n & 63)
sar_mask64:
	do
		let x @ abi.arg0, n @ abi.arg1
		let r @ abi.ret0

		r := x
		if_arch aarch64
			asr @r, @r, @n
		elseif_arch x86_64
			mov ecx, @n:32
			sar @r, cl
		end
		ret
	end

// shl_mask32 — logical left shift 32-bit by (n & 31), zero-extended to 64-bit
shl_mask32:
	do
		let x @ abi.arg0, n @ abi.arg1
		let r @ abi.ret0

		r:32 := x:32
		if_arch aarch64
			lsl @r:32, @r:32, @n:32
		elseif_arch x86_64
			mov ecx, @n:32
			shl @r:32, cl
		end
		ret
	end

// shr_mask32 — logical right shift 32-bit by (n & 31), zero-extended to 64-bit
shr_mask32:
	do
		let x @ abi.arg0, n @ abi.arg1
		let r @ abi.ret0

		r:32 := x:32
		if_arch aarch64
			lsr @r:32, @r:32, @n:32
		elseif_arch x86_64
			mov ecx, @n:32
			shr @r:32, cl
		end
		ret
	end

// sar_mask32 — arithmetic right shift 32-bit by (n & 31), zero-extended to 64-bit
sar_mask32:
	do
		let x @ abi.arg0, n @ abi.arg1
		let r @ abi.ret0

		r:32 := x:32
		if_arch aarch64
			asr @r:32, @r:32, @n:32
		elseif_arch x86_64
			mov ecx, @n:32
			sar @r:32, cl
		end
		ret
	end

// rotl64 — rotate left 64-bit by (n & 63)
rotl64:
	do
		let x @ abi.arg0, n @ abi.arg1
		let r @ abi.ret0, negn @ abi.t0

		r := x
		if_arch aarch64
			neg @negn, @n
			ror @r, @r, @negn
		elseif_arch x86_64
			mov ecx, @n:32
			rol @r, cl
		end
		ret
	end

// rotr64 — rotate right 64-bit by (n & 63)
rotr64:
	do
		let x @ abi.arg0, n @ abi.arg1
		let r @ abi.ret0

		r := x
		if_arch aarch64
			ror @r, @r, @n
		elseif_arch x86_64
			mov ecx, @n:32
			ror @r, cl
		end
		ret
	end

// rotl32 — rotate left 32-bit by (n & 31), zero-extended to 64-bit
rotl32:
	do
		let x @ abi.arg0, n @ abi.arg1
		let r @ abi.ret0, negn @ abi.t0

		r:32 := x:32
		if_arch aarch64
			neg @negn:32, @n:32
			ror @r:32, @r:32, @negn:32
		elseif_arch x86_64
			mov ecx, @n:32
			rol @r:32, cl
		end
		ret
	end

// rotr32 — rotate right 32-bit by (n & 31), zero-extended to 64-bit
rotr32:
	do
		let x @ abi.arg0, n @ abi.arg1
		let r @ abi.ret0

		r:32 := x:32
		if_arch aarch64
			ror @r:32, @r:32, @n:32
		elseif_arch x86_64
			mov ecx, @n:32
			ror @r:32, cl
		end
		ret
	end

// bswap32 — reverse byte order of 32-bit value, zero-extended to 64-bit
bswap32:
	do
		let x @ abi.arg0
		let r @ abi.ret0

		r:32 := x:32
		if_arch aarch64
			rev @r:32, @r:32
		elseif_arch x86_64
			bswap @r:32
		end
		ret
	end

// bswap64 — reverse byte order of 64-bit value
bswap64:
	do
		let x @ abi.arg0
		let r @ abi.ret0

		r := x
		if_arch aarch64
			rev @r, @r
		elseif_arch x86_64
			bswap @r
		end
		ret
	end

// popcnt64 — pure portable SWAR 64-bit population count (zero CPUID feature gates)
popcnt64:
	do
		let x @ abi.arg0
		let r @ abi.ret0
		let t @ abi.t0, m @ abi.t1

		r := x
		t = r
		t >>= 1
		movi @m, 0x5555555555555555
		t &= m
		r -= t

		t = r
		t >>= 2
		movi @m, 0x3333333333333333
		r &= m
		t &= m
		r += t

		t = r
		t >>= 4
		r += t
		movi @m, 0x0f0f0f0f0f0f0f0f
		r &= m

		movi @m, 0x0101010101010101
		r *= m
		r >>= 56
		ret
	end

// mul128_u64 — exact unsigned 64x64 -> 128-bit product returning (lo, hi)
mul128_u64:
	do
		let a @ abi.arg0, b @ abi.arg1
		let lo @ abi.ret0, hi @ abi.ret1
		let tmp @ abi.t0

		if_arch aarch64
			mul @tmp, @a, @b
			umulh @hi, @a, @b
			mov @lo, @tmp
		elseif_arch x86_64
			mov @lo, @a
			mul @b
		end
		ret
	end

// mul_i64_checked — exact signed 64x64 multiply; returns (a * b, 1) if exact product fits in i64, else (0, 0)
mul_i64_checked:
	do
		let a @ abi.arg0, b @ abi.arg1
		let lo @ abi.ret0, ok @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		if_arch aarch64
			mul @t0, @a, @b
			smulh @t1, @a, @b
			asr @ok, @t0, 63
			cmp @t1, @ok
			b.ne .ovf
			mov @lo, @t0
			mov @ok, 1
			ret
		elseif_arch x86_64
			mov @lo, @a
			imul @b
			mov @t0, @lo
			sar @t0, 63
			cmp rdx, @t0
			jne .ovf
			mov @ok, 1
			ret
		end
		.ovf:
		lo = 0
		ok = 0
		ret
	end

// mul_i48_checked — exact signed 128-bit multiply checked to fit in signed 48-bit [-2^47, 2^47 - 1];
// returns (a * b, 1) if exact product fits in i48, else (0, 0)
mul_i48_checked:
	do
		let a @ abi.arg0, b @ abi.arg1
		let lo @ abi.ret0, ok @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		if_arch aarch64
			mul @t0, @a, @b
			smulh @t1, @a, @b
			asr @ok, @t0, 63
			cmp @t1, @ok
			b.ne .ovf
			lsl @ok, @t0, 16
			asr @ok, @ok, 16
			cmp @ok, @t0
			b.ne .ovf
			mov @lo, @t0
			mov @ok, 1
			ret
		elseif_arch x86_64
			mov @lo, @a
			imul @b
			mov @t0, @lo
			sar @t0, 63
			cmp rdx, @t0
			jne .ovf
			mov @t0, @lo
			shl @t0, 16
			sar @t0, 16
			cmp @t0, @lo
			jne .ovf
			mov @ok, 1
			ret
		end
		.ovf:
		lo = 0
		ok = 0
		ret
	end

// Checked conversions return (value, 1) only when the round trip is exact.
// Failures return (0, 0). Float-to-integer rejects NaN, infinity, fractions,
// signed overflow, and unsigned-negative/out-of-range values; integer-to-float
// rejects rounding, including f32 values above the 2^24 exact-integer boundary
// and saturation at signed/unsigned 64-bit limits.
f32_to_i64_checked:
	do
		let v @ abi.arg0, out @ abi.ret0, ok @ abi.ret1
		let t0 @ abi.t0
		if_arch aarch64
			fmov s1, @v:32
			movi @t0, 0x5f000000
			fmov s0, @t0:32
			fcmp s1, s0
			b.hs .bad
			movi @t0, 0xdf000000
			fmov s0, @t0:32
			fcmp s1, s0
			b.lt .bad
			fcvtzs @out, s1
			scvtf s0, @out
			fcmp s0, s1
			b.vs .bad
			b.ne .bad
		elseif_arch x86_64
			movd xmm0, @v:32
			cvttss2si @out, xmm0
			mov @t0, @out
			cvtsi2ss xmm1, @out
			ucomiss xmm1, xmm0
			jp .bad
			jne .bad
		end
		ok = 1
		ret
		.bad:
		out = 0
		ok = 0
		ret
	end

f32_to_u64_checked:
	do
		let v @ abi.arg0, out @ abi.ret0, ok @ abi.ret1
		let t0 @ abi.t0
		if_arch aarch64
			fmov s1, @v:32
			movi @t0, 0
			fmov s0, @t0:32
			fcmp s1, s0
			b.lt .bad
			movi @t0, 0x5f800000
			fmov s0, @t0:32
			fcmp s1, s0
			b.vs .bad
			b.hs .bad
			fcvtzu @out, s1
			ucvtf s0, @out
			fcmp s0, s1
			b.ne .bad
		elseif_arch x86_64
			movd xmm0, @v:32
			movss xmm2, xmm0
			xorps xmm1, xmm1
			ucomiss xmm0, xmm1
			jb .bad
			movi @t0, 0x5f800000
			movd xmm1, @t0:32
			ucomiss xmm0, xmm1
			jae .bad
			movi @t0, 0x5f000000
			movd xmm1, @t0:32
			ucomiss xmm0, xmm1
			jae .large
			cvttss2si @out, xmm0
			cvtsi2ss xmm1, @out
			ucomiss xmm1, xmm2
			jp .bad
			jne .bad
			jmp .done_x86
			.large:
			subss xmm0, xmm1
			cvttss2si @t0, xmm0
			movi @out, 0x8000000000000000
			or @out, @t0
			cvtsi2ss xmm1, @t0
			movi @t0, 0x5f000000
			movd xmm0, @t0:32
			addss xmm1, xmm0
			ucomiss xmm1, xmm2
			jne .bad
			.done_x86:
		end
		ok = 1
		ret
		.bad:
		out = 0
		ok = 0
		ret
	end

f64_to_i64_checked:
	do
		let v @ abi.arg0, out @ abi.ret0, ok @ abi.ret1
		let t0 @ abi.t0
		if_arch aarch64
			fmov d0, @v
			movi @t0, 0x43e0000000000000
			fmov d1, @t0
			fcmp d0, d1
			b.hs .bad
			movi @t0, 0xc3e0000000000000
			fmov d1, @t0
			fcmp d0, d1
			b.lt .bad
			fcvtzs @out, d0
			scvtf d1, @out
			fcmp d1, d0
			b.vs .bad
			b.ne .bad
		elseif_arch x86_64
			movq xmm0, @v
			cvttsd2si @out, xmm0
			cvtsi2sd xmm1, @out
			ucomisd xmm1, xmm0
			jp .bad
			jne .bad
		end
		ok = 1
		ret
		.bad:
		out = 0
		ok = 0
		ret
	end

f64_to_u64_checked:
	do
		let v @ abi.arg0, out @ abi.ret0, ok @ abi.ret1
		let t0 @ abi.t0
		if_arch aarch64
			fmov d0, @v
			movi @t0, 0
			fmov d1, @t0
			fcmp d0, d1
			b.lt .bad
			movi @t0, 0x43f0000000000000
			fmov d1, @t0
			fcmp d0, d1
			b.vs .bad
			b.hs .bad
			fcvtzu @out, d0
			ucvtf d1, @out
			fcmp d1, d0
			b.ne .bad
		elseif_arch x86_64
			movq xmm0, @v
			movsd xmm2, xmm0
			xorpd xmm1, xmm1
			ucomisd xmm0, xmm1
			jb .bad
			movi @t0, 0x43f0000000000000
			movq xmm1, @t0
			ucomisd xmm0, xmm1
			jae .bad
			movi @t0, 0x43e0000000000000
			movq xmm1, @t0
			ucomisd xmm0, xmm1
			jae .large
			cvttsd2si @out, xmm0
			cvtsi2sd xmm1, @out
			ucomisd xmm1, xmm2
			jp .bad
			jne .bad
			jmp .done_x86
			.large:
			subsd xmm0, xmm1
			cvttsd2si @t0, xmm0
			movi @out, 0x8000000000000000
			or @out, @t0
			cvtsi2sd xmm1, @t0
			movi @t0, 0x43e0000000000000
			movq xmm0, @t0
			addsd xmm1, xmm0
			ucomisd xmm1, xmm2
			jne .bad
			.done_x86:
		end
		ok = 1
		ret
		.bad:
		out = 0
		ok = 0
		ret
	end

i64_to_f32_checked:
	do
		let v @ abi.arg0, out @ abi.ret0, ok @ abi.ret1
		let round @ abi.t0, t1 @ abi.t1
		if_arch aarch64
			scvtf s0, @v
			movi @t1, 0x5f000000
			fmov s1, @t1:32
			fcmp s0, s1
			b.hs .bad
			fcvtzs @round, s0
			cmp @round, @v
			b.ne .bad
			fmov @out:32, s0
			mov x1, 1
			ret
		elseif_arch x86_64
			cvtsi2ss xmm0, @v
			movd @out:32, xmm0
			cvttss2si @round, xmm0
		end
		if round ~= v then
			goto .bad
		end
		ok = 1
		ret
		.bad:
		out = 0
		ok = 0
		ret
	end

u64_to_f32_checked:
	do
		let v @ abi.arg0, out @ abi.ret0, ok @ abi.ret1
		let round @ abi.t0, t1 @ abi.t1
		if_arch aarch64
			ucvtf s0, @v
			movi @t1, 0x5f800000
			fmov s1, @t1:32
			fcmp s0, s1
			b.hs .bad
			fcvtzu @round, s0
			cmp @round, @v
			b.ne .bad
			fmov @out:32, s0
			mov x1, 1
			ret
		elseif_arch x86_64
			movi @round, 0x8000000000000000
			cmp @v, @round
			jb .small
			mov @round, @v
			movi @t1, 0x7fffffffffffffff
			and @round, @t1
			cvtsi2ss xmm0, @round
			movi @round, 0x5f000000
			movd xmm1, @round:32
			addss xmm0, xmm1
			jmp .converted
			.small:
			cvtsi2ss xmm0, @v
			.converted:
			movd @out:32, xmm0
			movi @round, 0x5f000000
			movd xmm1, @round:32
			comiss xmm0, xmm1
			jb .back_small
			subss xmm0, xmm1
			cvttss2si @round, xmm0
			movi @t1, 0x8000000000000000
			or @round, @t1
			jmp .back_done
			.back_small:
			cvttss2si @round, xmm0
			.back_done:
		end
		if round ~= v then
			goto .bad
		end
		ok = 1
		ret
		.bad:
		out = 0
		ok = 0
		ret
	end

i64_to_f64_checked:
	do
		let v @ abi.arg0, out @ abi.ret0, ok @ abi.ret1
		let round @ abi.t0, t1 @ abi.t1
		if_arch aarch64
			scvtf d0, @v
			movi @t1, 0x43e0000000000000
			fmov d1, @t1
			fcmp d0, d1
			b.hs .bad
			fcvtzs @round, d0
			cmp @round, @v
			b.ne .bad
			fmov @out, d0
			mov x1, 1
			ret
		elseif_arch x86_64
			cvtsi2sd xmm0, @v
			movq @out, xmm0
			cvttsd2si @round, xmm0
		end
		if round ~= v then
			goto .bad
		end
		ok = 1
		ret
		.bad:
		out = 0
		ok = 0
		ret
	end

u64_to_f64_checked:
	do
		let v @ abi.arg0, out @ abi.ret0, ok @ abi.ret1
		let round @ abi.t0, t1 @ abi.t1
		if_arch aarch64
			ucvtf d0, @v
			movi @t1, 0x43f0000000000000
			fmov d1, @t1
			fcmp d0, d1
			b.hs .bad
			fcvtzu @round, d0
			cmp @round, @v
			b.ne .bad
			fmov @out, d0
			mov x1, 1
			ret
		elseif_arch x86_64
			mov @out, @v
			movi @round, 0x8000000000000000
			cmp @v, @round
			jae .large
			cvtsi2sd xmm0, @v
			jmp .converted
			.large:
			mov @t1, @v
			movi @round, 0x7fffffffffffffff
			and @t1, @round
			cvtsi2sd xmm0, @t1
			movi @round, 0x43e0000000000000
			movq xmm1, @round
			addsd xmm0, xmm1
			.converted:
			movq @out, xmm0
			movi @round, 0x43e0000000000000
			movq xmm1, @round
			ucomisd xmm0, xmm1
			jae .back_large
			cvttsd2si @round, xmm0
			jmp .back_done
			.back_large:
			subsd xmm0, xmm1
			cvttsd2si @round, xmm0
			movi @t1, 0x8000000000000000
			or @round, @t1
			.back_done:
		end
		if round ~= v then
			goto .bad
		end
		ok = 1
		ret
		.bad:
		out = 0
		ok = 0
		ret
	end

end
