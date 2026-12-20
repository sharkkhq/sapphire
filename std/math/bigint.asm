// std/math/bigint.asm — Layer 1: Freestanding 6-ABI Arbitrary-Precision Unsigned Integer Arithmetic
// Dependencies: none (100% freestanding, zero OS, zero hidden allocation, zero mutable globals)
// Portable 6-ABI (`sysv_x64`, `win64_x64`, `darwin_x64`, `aapcs64`, `win64_a64`, `darwin_a64`), 100% PIC.
// Representation: little-endian `u64` limb arrays (`len == 0` represents 0; normalized so `limbs[len - 1] != 0`).
// Regions: text (0 bytes emitted on import)

module_version 1, 0, 0

// ============================================================================
// Public Descriptor Struct (C layout)
// ============================================================================

struct BigSlice, layout=c
	ptr: u64    // *const u64 / *u64 little-endian limbs
	len: u64    // usize number of limbs (0 represents 0)
end
assert BigSlice.SIZE == 16
assert BigSlice.ptr == 0
assert BigSlice.len == 8

// ============================================================================
// Internal Helper Contracts
// ============================================================================

contract _clz64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.ret0, flags
	stack_max 0
	stack_net 0
end

contract _mul64x64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _shl64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg3, abi.ret0, flags
	stack_max 0
	stack_net 0
end

contract _shr64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg3, abi.ret0, flags
	stack_max 0
	stack_net 0
end

contract _submul_shl_u64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _addback_shl_u64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _mul_add_scalar_inplace
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// ============================================================================
// Public Routine Contracts & Hydro FFI Signatures
// ============================================================================

// Core hardware 64x64->128 limb kernels

// dst[0..n) += src[0..n) * m; returns carry-out u64
// hydro: function mul_add_u64(dst: *u64, src: *const u64, n: usize, m: u64): u64
contract mul_add_u64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// dst[0..n) -= src[0..n) * q; returns borrow-out u64
// hydro: function submul_u64(dst: *u64, src: *const u64, n: usize, q: u64): u64
contract submul_u64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// Exact 128/64 unsigned division (hi < d, d > 0); returns (quotient, remainder)
// hydro: function div2by1_u64(hi: u64, lo: u64, d: u64): (u64, u64)
contract div2by1_u64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// Magnitude arithmetic

// Strip trailing zero limbs; returns normalized limb count
// hydro: function norm_len(a: *const u64, n: usize): usize
contract norm_len
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, flags
	stack_max 0
	stack_net 0
end

// Unsigned magnitude comparison; returns -1, 0, or +1
// hydro: function cmp_mag(a: *const u64, alen: usize, b: *const u64, blen: usize): i64
contract cmp_mag
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// dst = a + b (dst cap >= max(a.len, b.len) + 1; supports dst == a.ptr / b.ptr); returns normalized len
// hydro: function add_mag(dst: *u64, a: *const BigSlice, b: *const BigSlice): usize
contract add_mag
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// dst = a - b (a >= b; supports dst == a.ptr / b.ptr); returns normalized len
// hydro: function sub_mag(dst: *u64, a: *const BigSlice, b: *const BigSlice): usize
contract sub_mag
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// dst = a * b (dst cap >= a.len + b.len; dst must not alias a or b); returns normalized len
// hydro: function mul_mag(dst: *u64, a: *const BigSlice, b: *const BigSlice): usize
contract mul_mag
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// Divide magnitude a by single limb d > 0 (supports q_dst == a.ptr); returns (q_len, rem)
// hydro: function divmod_u64(q_dst: *u64, a: *const BigSlice, d: u64): (usize, u64)
contract divmod_u64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// Exact Knuth Algorithm D multi-limb division (b.len > 0; q_dst cap >= a.len + 1, r_dst cap >= a.len + 2)
// Returns (q_len, r_len)
// hydro: function divmod_mag(q_dst: *u64, r_dst: *u64, a: *const BigSlice, b: *const BigSlice): (usize, usize)
contract divmod_mag
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

// Left shift magnitude a by `bits` bits (dst cap >= a.len + (bits >> 6) + 1; supports dst == a.ptr)
// hydro: function shl_bits(dst: *u64, a: *const BigSlice, bits: usize): usize
contract shl_bits
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// Right shift magnitude a by `bits` bits (supports dst == a.ptr)
// hydro: function shr_bits(dst: *u64, a: *const BigSlice, bits: usize): usize
contract shr_bits
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// Exact bit length of magnitude (0 for 0)
// hydro: function bit_length(a: *const u64, len: usize): usize
contract bit_length
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// Byte & Hex/Decimal Codecs (big-endian bytes, zero heap allocation)

// Parse big-endian unsigned bytes into u64 limbs; returns (len, ok)
// hydro: function from_be_bytes(dst: *u64, dst_cap: usize, src: *const u8, src_len: usize): (usize, bool)
contract from_be_bytes
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// Serialize magnitude to exact-width big-endian bytes; returns false on overflow
// hydro: function to_be_bytes(dst: *u8, dst_len: usize, a: *const u64, alen: usize): bool
contract to_be_bytes
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// Parse ASCII decimal digits into u64 limbs; returns (len, ok)
// hydro: function parse_dec(dst: *u64, dst_cap: usize, src: *const u8, src_len: usize): (usize, bool)
contract parse_dec
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

// Format magnitude as lowercase ASCII hex ("0" for empty); returns (written, ok)
// hydro: function fmt_hex(dst: *u8, dst_cap: usize, a: *const u64, alen: usize): (usize, bool)
contract fmt_hex
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// ---- Internal: _clz64(x: u64) -> count (0..64) ----
align 4
_clz64:
	do
		let x @ abi.arg0, r @ abi.ret0
		if x == 0 then
			r = 64
			ret
		end
		if_arch aarch64
			clz @r, @x
		elseif_arch x86_64
			bsr @r, @x
			xor @r, 63
		end
		ret
	end

// ---- Internal: _mul64x64(a: u64, b: u64) -> (lo: u64, hi: u64) ----
align 4
_mul64x64:
	do
		let a @ abi.arg0, b @ abi.arg1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0
		if_arch aarch64
			mul @t0, @a, @b
			umulh @r1, @a, @b
			mov @r0, @t0
		elseif_arch x86_64
			mov @t0, @b
			mov rax, @a
			mul @t0
		end
		ret
	end

// ---- Internal: _shl64(x: u64, s: u64) -> x << (s & 63) ----
align 4
_shl64:
	do
		let x @ abi.arg0, s @ abi.arg1, r @ abi.ret0
		r := x
		if_arch aarch64
			lsl @r, @r, @s
		elseif_arch x86_64
			mov ecx, @s:32
			shl @r, cl
		end
		ret
	end

// ---- Internal: _shr64(x: u64, s: u64) -> x >> (s & 63) ----
align 4
_shr64:
	do
		let x @ abi.arg0, s @ abi.arg1, r @ abi.ret0
		r := x
		if_arch aarch64
			lsr @r, @r, @s
		elseif_arch x86_64
			mov ecx, @s:32
			shr @r, cl
		end
		ret
	end

// ---- 1. mul_add_u64(dst: *u64, src: *const u64, n: usize, m: u64): u64 ----
align 16
mul_add_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		if_arch aarch64
			mov x4, #0
			cbz x2, .ma_a64_done
			mov x5, #0
			.ma_a64_lp:
			ldr x9, [x1, x5, lsl #3]
			mul x10, x9, x3
			umulh x11, x9, x3
			ldr x12, [x0, x5, lsl #3]
			adds x10, x10, x12
			adc x11, x11, xzr
			adds x10, x10, x4
			adc x4, x11, xzr
			str x10, [x0, x5, lsl #3]
			add x5, x5, #1
			cmp x5, x2
			b.lo .ma_a64_lp
			.ma_a64_done:
			mov x0, x4
		elseif_arch x86_64
			push rbx
			push r12
			push r13
			push r14
			mov rbx, @a0
			mov r12, @a1
			mov r13, @a2
			mov r14, @a3
			xor r11d, r11d
			xor r10d, r10d
			test r13, r13
			jz .ma_x64_done
			.ma_x64_lp:
			mov rax, [r12 + r10 * 8]
			mul r14
			add rax, r11
			adc rdx, 0
			add [rbx + r10 * 8], rax
			adc rdx, 0
			mov r11, rdx
			inc r10
			cmp r10, r13
			jb .ma_x64_lp
			.ma_x64_done:
			mov @r0, r11
			pop r14
			pop r13
			pop r12
			pop rbx
		end
		ret
	end

// ---- 2. submul_u64(dst: *u64, src: *const u64, n: usize, q: u64): u64 ----
align 16
submul_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		if_arch aarch64
			mov x4, #0
			cbz x2, .sm_a64_done
			mov x5, #0
			.sm_a64_lp:
			ldr x6, [x1, x5, lsl #3]
			mul x7, x6, x3
			umulh x8, x6, x3
			adds x7, x7, x4
			adc x8, x8, xzr
			ldr x9, [x0, x5, lsl #3]
			subs x9, x9, x7
			str x9, [x0, x5, lsl #3]
			cinc x4, x8, lo
			add x5, x5, #1
			cmp x5, x2
			b.lo .sm_a64_lp
			.sm_a64_done:
			mov x0, x4
		elseif_arch x86_64
			push rbx
			push r12
			push r13
			push r14
			mov rbx, @a0
			mov r12, @a1
			mov r13, @a2
			mov r14, @a3
			xor r11d, r11d
			xor r10d, r10d
			test r13, r13
			jz .sm_x64_done
			.sm_x64_lp:
			mov rax, [r12 + r10 * 8]
			mul r14
			add rax, r11
			adc rdx, 0
			sub [rbx + r10 * 8], rax
			adc rdx, 0
			mov r11, rdx
			inc r10
			cmp r10, r13
			jb .sm_x64_lp
			.sm_x64_done:
			mov @r0, r11
			pop r14
			pop r13
			pop r12
			pop rbx
		end
		ret
	end

// ---- 3. div2by1_u64(hi: u64, lo: u64, d: u64): (u64, u64) ----
align 16
div2by1_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		if_arch aarch64
			// Guard d == 0
			cbnz x2, .d21_nz
			mov x0, #0
			mov x1, #0
			ret
			.d21_nz:
			// Normalize d so MSB is set (s = clz(d) in x15)
			clz x15, x2
			cbz x15, .d21_norm_done
			lsl x2, x2, x15
			mov x14, #64
			sub x14, x14, x15
			lsl x0, x0, x15
			lsr x13, x1, x14
			orr x0, x0, x13
			lsl x1, x1, x15
			.d21_norm_done:
			lsr x3, x2, #32          // d1 = d >> 32
			mov w4, w2               // d0 = d & 0xFFFFFFFF
			lsr x5, x1, #32          // un1 = u0 >> 32
			mov w6, w1               // un0 = u0 & 0xFFFFFFFF
			mov x1, x15              // preserve shift s in x1

			// High 32-bit quotient digit: q1 = floor(u1 / d1), rhat = u1 % d1
			udiv x7, x0, x3
			msub x8, x7, x3, x0
			.d21_q1_ref:
			lsr x9, x7, #32
			cbnz x9, .d21_q1_dec
			lsr x9, x8, #32
			cbnz x9, .d21_q1_done
			mul x10, x7, x4
			lsl x11, x8, #32
			orr x11, x11, x5
			cmp x10, x11
			b.ls .d21_q1_done
			.d21_q1_dec:
			sub x7, x7, #1
			add x8, x8, x3
			b .d21_q1_ref
			.d21_q1_done:
			lsl x9, x0, #32
			add x9, x9, x5
			mul x10, x7, x2
			sub x9, x9, x10

			// Low 32-bit quotient digit: q0 = floor(un21 / d1), rhat = un21 % d1
			udiv x11, x9, x3
			msub x12, x11, x3, x9
			.d21_q0_ref:
			lsr x13, x11, #32
			cbnz x13, .d21_q0_dec
			lsr x13, x12, #32
			cbnz x13, .d21_q0_done
			mul x14, x11, x4
			lsl x15, x12, #32
			orr x15, x15, x6
			cmp x14, x15
			b.ls .d21_q0_done
			.d21_q0_dec:
			sub x11, x11, #1
			add x12, x12, x3
			b .d21_q0_ref
			.d21_q0_done:
			lsl x7, x7, #32
			orr x0, x7, x11          // q = (q1 << 32) | q0
			lsl x9, x9, #32
			add x9, x9, x6
			mul x10, x11, x2
			sub x10, x9, x10         // r_norm
			lsr x1, x10, x1          // r = r_norm >> s
		elseif_arch x86_64
			mov r10, @a1
			mov r11, @a2
			test r11, r11
			jz .d21_x64_zero
			mov rdx, @a0
			mov rax, r10
			div r11
			ret
			.d21_x64_zero:
			xor eax, eax
			xor edx, edx
		end
		ret
	end

// ---- Internal: _submul_shl_u64(dst: *u64, b: *const BigSlice, q: u64, s: u64): u64 ----
// Subtracts q * (b << s) from dst[0..b.len), where 1 <= s <= 63; returns borrow-out u64.
align 4
_submul_shl_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let dst @ abi.s0, bptr @ abi.s1, idx @ abi.s2, borrow @ abi.s3, prev_hi @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(n: u64, q: u64, s: u64, rs: u64, raw: u64, vi: u64), align 16
			dst := a0
			t0 = mem64[a1 + BigSlice.ptr]
			bptr := t0
			t0 = mem64[a1 + BigSlice.len]
			mem64[stack + frame.n] = t0
			mem64[stack + frame.q] = a2
			mem64[stack + frame.s] = a3
			t0 = 64
			t0 -= a3
			mem64[stack + frame.rs] = t0
			idx = 0
			borrow = 0
			prev_hi = 0

			t0 = mem64[stack + frame.n]
			while idx <u t0 do
				t1 = idx
				t1 <<= 3
				a0 = mem64[bptr + t1]
				mem64[stack + frame.raw] = a0
				a1 = mem64[stack + frame.s]
				invoke _shl64
				r0 |= prev_hi
				mem64[stack + frame.vi] = r0

				a0 = mem64[stack + frame.raw]
				a1 = mem64[stack + frame.rs]
				invoke _shr64
				prev_hi := r0

				a0 = mem64[stack + frame.vi]
				a1 = mem64[stack + frame.q]
				invoke _mul64x64
				// r0 = p_lo, r1 = p_hi
				r0 += borrow
				if r0 <u borrow then
					r1 += 1
				end

				t1 = idx
				t1 <<= 3
				t0 = mem64[dst + t1]
				a3 := t0
				a3 -= r0
				if t0 <u r0 then
					r1 += 1
				end
				mem64[dst + t1] = a3
				borrow := r1

				idx += 1
				t0 = mem64[stack + frame.n]
			end
			r0 := borrow
		end
		ret
	end

// ---- Internal: _addback_shl_u64(dst: *u64, b: *const BigSlice, s: u64): u64 ----
// Adds (b << s) into dst[0..b.len), where 0 <= s <= 63; returns carry-out u64.
align 4
_addback_shl_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let dst @ abi.s0, bptr @ abi.s1, idx @ abi.s2, carry @ abi.s3, prev_hi @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(n: u64, s: u64, rs: u64, raw: u64, vi: u64), align 16
			dst := a0
			t0 = mem64[a1 + BigSlice.ptr]
			bptr := t0
			t0 = mem64[a1 + BigSlice.len]
			mem64[stack + frame.n] = t0
			mem64[stack + frame.s] = a2
			t0 = 64
			t0 -= a2
			mem64[stack + frame.rs] = t0
			idx = 0
			carry = 0
			prev_hi = 0

			t0 = mem64[stack + frame.n]
			while idx <u t0 do
				t1 = idx
				t1 <<= 3
				a0 = mem64[bptr + t1]
				a1 = mem64[stack + frame.s]
				if a1 == 0 then
					mem64[stack + frame.vi] = a0
				else
					mem64[stack + frame.raw] = a0
					invoke _shl64
					r0 |= prev_hi
					mem64[stack + frame.vi] = r0
					a0 = mem64[stack + frame.raw]
					a1 = mem64[stack + frame.rs]
					invoke _shr64
					prev_hi := r0
				end

				t1 = idx
				t1 <<= 3
				t0 = mem64[dst + t1]
				a0 = mem64[stack + frame.vi]
				a1 := t0
				a1 += a0
				a2 = 0
				if a1 <u t0 then
					a2 = 1
				end
				r0 := a1
				r0 += carry
				if r0 <u a1 then
					a2 += 1
				end
				mem64[dst + t1] = r0
				carry := a2

				idx += 1
				t0 = mem64[stack + frame.n]
			end
			r0 := carry
		end
		ret
	end

// ---- Internal: _mul_add_scalar_inplace(dst: *u64, n: usize, mult: u64, add: u64): u64 ----
// dst[0..n) = dst[0..n) * mult + add; returns carry-out u64.
align 4
_mul_add_scalar_inplace:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0
		let dst @ abi.s0, n @ abi.s1, mult @ abi.s2, carry @ abi.s3, idx @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			dst := a0
			n := a1
			mult := a2
			carry := a3
			idx = 0
			while idx <u n do
				t0 = idx
				t0 <<= 3
				a0 = mem64[dst + t0]
				a1 := mult
				invoke _mul64x64
				r0 += carry
				if r0 <u carry then
					r1 += 1
				end
				t0 = idx
				t0 <<= 3
				mem64[dst + t0] = r0
				carry := r1
				idx += 1
			end
			r0 := carry
		end
		ret
	end

// ---- 4. norm_len(a: *const u64, n: usize): usize ----
align 4
norm_len:
	do
		let a @ abi.arg0, n @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		while n >u 0 do
			t0 = n
			t0 -= 1
			t0 <<= 3
			t0 = mem64[a + t0]
			if t0 ~= 0 then
				r0 := n
				ret
			end
			n -= 1
		end
		r0 = 0
		ret
	end

// ---- 5. cmp_mag(a: *const u64, alen: usize, b: *const u64, blen: usize): i64 ----
align 4
cmp_mag:
	do
		let a @ abi.arg0, alen @ abi.arg1, b @ abi.arg2, blen @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		// Normalize alen
		while alen >u 0 do
			t0 = alen
			t0 -= 1
			t0 <<= 3
			t0 = mem64[a + t0]
			if t0 ~= 0 then
				break
			end
			alen -= 1
		end

		// Normalize blen
		while blen >u 0 do
			t0 = blen
			t0 -= 1
			t0 <<= 3
			t0 = mem64[b + t0]
			if t0 ~= 0 then
				break
			end
			blen -= 1
		end

		if alen <u blen then
			r0 = -1
			ret
		end
		if alen >u blen then
			r0 = 1
			ret
		end

		while alen >u 0 do
			alen -= 1
			t0 = alen
			t0 <<= 3
			t1 = mem64[a + t0]
			t0 = mem64[b + t0]
			if t1 <u t0 then
				r0 = -1
				ret
			end
			if t1 >u t0 then
				r0 = 1
				ret
			end
		end
		r0 = 0
		ret
	end

// ---- 6. add_mag(dst: *u64, a: *const BigSlice, b: *const BigSlice): usize ----
align 4
add_mag:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let dst @ abi.s0, aptr @ abi.s1, alen @ abi.s2, bptr @ abi.s3, blen @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(idx: u64, carry: u64), align 16
			dst := a0
			aptr = mem64[a1 + BigSlice.ptr]
			alen = mem64[a1 + BigSlice.len]
			bptr = mem64[a2 + BigSlice.ptr]
			blen = mem64[a2 + BigSlice.len]

			// Ensure alen >= blen
			if alen <u blen then
				t0 := aptr
				aptr := bptr
				bptr := t0
				t0 := alen
				alen := blen
				blen := t0
			end

			t0 = 0
			mem64[stack + frame.idx] = t0
			mem64[stack + frame.carry] = t0

			// Add common prefix [0..blen)
			while t0 <u blen do
				t1 = t0
				t1 <<= 3
				a0 = mem64[aptr + t1]
				a1 = mem64[bptr + t1]
				a2 := a0
				a2 += a1
				t0 = 0
				if a2 <u a0 then
					t0 = 1
				end
				a0 = mem64[stack + frame.carry]
				a1 := a2
				a1 += a0
				if a1 <u a2 then
					t0 += 1
				end
				mem64[dst + t1] = a1
				mem64[stack + frame.carry] = t0
				t0 = mem64[stack + frame.idx]
				t0 += 1
				mem64[stack + frame.idx] = t0
			end

			// Propagate carry through [blen..alen)
			while t0 <u alen do
				t1 = t0
				t1 <<= 3
				a0 = mem64[aptr + t1]
				a1 = mem64[stack + frame.carry]
				a2 := a0
				a2 += a1
				t0 = 0
				if a2 <u a0 then
					t0 = 1
				end
				mem64[dst + t1] = a2
				mem64[stack + frame.carry] = t0
				t0 = mem64[stack + frame.idx]
				t0 += 1
				mem64[stack + frame.idx] = t0
			end

			// Final carry limb
			a0 = mem64[stack + frame.carry]
			if a0 ~= 0 then
				t1 = alen
				t1 <<= 3
				mem64[dst + t1] = a0
				alen += 1
			end

			a0 := dst
			a1 := alen
			invoke norm_len
		end
		ret
	end

// ---- 7. sub_mag(dst: *u64, a: *const BigSlice, b: *const BigSlice): usize ----
align 4
sub_mag:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let dst @ abi.s0, aptr @ abi.s1, alen @ abi.s2, bptr @ abi.s3, blen @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(idx: u64, borrow: u64), align 16
			dst := a0
			aptr = mem64[a1 + BigSlice.ptr]
			alen = mem64[a1 + BigSlice.len]
			bptr = mem64[a2 + BigSlice.ptr]
			blen = mem64[a2 + BigSlice.len]

			// Normalize inputs so blen <= alen for valid a >= b
			a0 := aptr
			a1 := alen
			invoke norm_len
			alen := r0

			a0 := bptr
			a1 := blen
			invoke norm_len
			blen := r0

			t0 = 0
			mem64[stack + frame.idx] = t0
			mem64[stack + frame.borrow] = t0

			// Subtract common prefix [0..blen)
			while t0 <u blen do
				t1 = t0
				t1 <<= 3
				a0 = mem64[aptr + t1]
				a1 = mem64[bptr + t1]
				a2 := a0
				a2 -= a1
				t0 = 0
				if a0 <u a1 then
					t0 = 1
				end
				a0 = mem64[stack + frame.borrow]
				a1 := a2
				a1 -= a0
				if a2 <u a0 then
					t0 += 1
				end
				mem64[dst + t1] = a1
				mem64[stack + frame.borrow] = t0
				t0 = mem64[stack + frame.idx]
				t0 += 1
				mem64[stack + frame.idx] = t0
			end

			// Propagate borrow through [blen..alen)
			while t0 <u alen do
				t1 = t0
				t1 <<= 3
				a0 = mem64[aptr + t1]
				a1 = mem64[stack + frame.borrow]
				a2 := a0
				a2 -= a1
				t0 = 0
				if a0 <u a1 then
					t0 = 1
				end
				mem64[dst + t1] = a2
				mem64[stack + frame.borrow] = t0
				t0 = mem64[stack + frame.idx]
				t0 += 1
				mem64[stack + frame.idx] = t0
			end

			a0 := dst
			a1 := alen
			invoke norm_len
		end
		ret
	end

// ---- 8. mul_mag(dst: *u64, a: *const BigSlice, b: *const BigSlice): usize ----
align 4
mul_mag:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let dst @ abi.s0, aptr @ abi.s1, alen @ abi.s2, bptr @ abi.s3, blen @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(idx: u64, total: u64), align 16
			dst := a0
			aptr = mem64[a1 + BigSlice.ptr]
			alen = mem64[a1 + BigSlice.len]
			bptr = mem64[a2 + BigSlice.ptr]
			blen = mem64[a2 + BigSlice.len]

			a0 := aptr
			a1 := alen
			invoke norm_len
			alen := r0

			a0 := bptr
			a1 := blen
			invoke norm_len
			blen := r0

			if alen == 0 then
				r0 = 0
			elseif blen == 0 then
				r0 = 0
			else
				// Zero dst[0..alen + blen)
				t0 := alen
				t0 += blen
				mem64[stack + frame.total] = t0
				t1 = 0
				a0 = 0
				while t1 <u t0 do
					a1 = t1
					a1 <<= 3
					mem64[dst + a1] = a0
					t1 += 1
				end

				// Schoolbook outer loop
				t0 = 0
				mem64[stack + frame.idx] = t0
				while t0 <u alen do
					t1 = t0
					t1 <<= 3
					a3 = mem64[aptr + t1]
					if a3 ~= 0 then
						a0 := dst
						a0 += t1
						a1 := bptr
						a2 := blen
						invoke mul_add_u64
						t0 = mem64[stack + frame.idx]
						t1 := t0
						t1 += blen
						t1 <<= 3
						mem64[dst + t1] = r0
					end
					t0 = mem64[stack + frame.idx]
					t0 += 1
					mem64[stack + frame.idx] = t0
				end

				a0 := dst
				a1 = mem64[stack + frame.total]
				invoke norm_len
			end
		end
		ret
	end

// ---- 9. divmod_u64(q_dst: *u64, a: *const BigSlice, d: u64): (usize, u64) ----
align 4
divmod_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let qdst @ abi.s0, aptr @ abi.s1, alen @ abi.s2, d @ abi.s3, rem @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(idx: u64), align 16
			qdst := a0
			aptr = mem64[a1 + BigSlice.ptr]
			alen = mem64[a1 + BigSlice.len]
			d := a2

			if d == 0 then
				r0 = 0
				r1 = 0
			else
				a0 := aptr
				a1 := alen
				invoke norm_len
				alen := r0

				if alen == 0 then
					r0 = 0
					r1 = 0
				else
					rem = 0
					t0 := alen
					mem64[stack + frame.idx] = t0
					while t0 >u 0 do
						t0 -= 1
						mem64[stack + frame.idx] = t0
						t0 <<= 3
						a0 := rem
						a1 = mem64[aptr + t0]
						a2 := d
						invoke div2by1_u64
						rem := r1
						t0 = mem64[stack + frame.idx]
						t0 <<= 3
						mem64[qdst + t0] = r0
						t0 = mem64[stack + frame.idx]
					end

					a0 := qdst
					a1 := alen
					invoke norm_len
					r1 := rem
				end
			end
		end
		ret
	end

// ---- 10. divmod_mag(q_dst: *u64, r_dst: *u64, a: *const BigSlice, b: *const BigSlice): (usize, usize) ----
// Exact Knuth Algorithm D multi-limb division with zero heap allocation and arbitrary limb length.
align 4
divmod_mag:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let qdst @ abi.s0, rdst @ abi.s1, aptr @ abi.s2, bptr @ abi.s3, n @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(alen: u64, m: u64, s: u64, rs: u64, vn1: u64, vn2: u64, j: u64, qhat: u64, rhat: u64, u0: u64, idx: u64, ref_go: u64, b_norm: BigSlice), align 16
			qdst := a0
			rdst := a1
			aptr = mem64[a2 + BigSlice.ptr]
			t0 = mem64[a2 + BigSlice.len]
			mem64[stack + frame.alen] = t0
			bptr = mem64[a3 + BigSlice.ptr]
			n = mem64[a3 + BigSlice.len]

			// Normalize a and b
			a0 := aptr
			a1 = mem64[stack + frame.alen]
			invoke norm_len
			mem64[stack + frame.alen] = r0

			a0 := bptr
			a1 := n
			invoke norm_len
			n := r0

			if n == 0 then
				r0 = 0
				r1 = 0
			else
				// Compare a vs b
				a0 := aptr
				a1 = mem64[stack + frame.alen]
				a2 := bptr
				a3 := n
				invoke cmp_mag
				if r0 <s 0 then
					// a < b: q = 0, r = a
					t0 = mem64[stack + frame.alen]
					t1 = 0
					while t1 <u t0 do
						a0 = t1
						a0 <<= 3
						a1 = mem64[aptr + a0]
						mem64[rdst + a0] = a1
						t1 += 1
					end
					r0 = 0
					r1 = mem64[stack + frame.alen]
				elseif n == 1 then
					// Single-limb divisor fast path
					addr_stack @a1, frame.b_norm
					mem64[a1 + BigSlice.ptr] = aptr
					t0 = mem64[stack + frame.alen]
					mem64[a1 + BigSlice.len] = t0
					a0 := qdst
					a2 = mem64[bptr]
					invoke divmod_u64
					if r1 ~= 0 then
						mem64[rdst] = r1
						r1 = 1
					else
						r1 = 0
					end
				else
					// General Knuth Algorithm D (n >= 2, alen >= n)
					addr_stack @t0, frame.b_norm
					mem64[t0 + BigSlice.ptr] = bptr
					mem64[t0 + BigSlice.len] = n

					t0 = mem64[stack + frame.alen]
					t0 -= n
					mem64[stack + frame.m] = t0

					// s = clz(b[n - 1])
					t0 = n
					t0 -= 1
					t0 <<= 3
					a0 = mem64[bptr + t0]
					invoke _clz64
					mem64[stack + frame.s] = r0
					t0 = 64
					t0 -= r0
					mem64[stack + frame.rs] = t0

					// Copy a shifted left by s into u = rdst[0..alen] (top-down for aliasing safety)
					t0 = mem64[stack + frame.s]
					if t0 == 0 then
						t1 = mem64[stack + frame.alen]
						t0 = t1
						t0 <<= 3
						a0 = 0
						mem64[rdst + t0] = a0
						while t1 >u 0 do
							t1 -= 1
							t0 = t1
							t0 <<= 3
							a0 = mem64[aptr + t0]
							mem64[rdst + t0] = a0
						end
					else
						t1 = mem64[stack + frame.alen]
						t1 -= 1
						mem64[stack + frame.idx] = t1
						t0 = t1
						t0 <<= 3
						a0 = mem64[aptr + t0]
						a1 = mem64[stack + frame.rs]
						invoke _shr64
						t1 = mem64[stack + frame.alen]
						t1 <<= 3
						mem64[rdst + t1] = r0

						t1 = mem64[stack + frame.idx]
						while t1 >u 0 do
							t0 = t1
							t0 <<= 3
							a0 = mem64[aptr + t0]
							a1 = mem64[stack + frame.s]
							invoke _shl64
							mem64[stack + frame.u0] = r0

							t1 = mem64[stack + frame.idx]
							t1 -= 1
							t0 = t1
							t0 <<= 3
							a0 = mem64[aptr + t0]
							a1 = mem64[stack + frame.rs]
							invoke _shr64
							t0 = mem64[stack + frame.u0]
							r0 |= t0

							t1 = mem64[stack + frame.idx]
							t0 = t1
							t0 <<= 3
							mem64[rdst + t0] = r0
							t1 -= 1
							mem64[stack + frame.idx] = t1
						end

						a0 = mem64[aptr]
						a1 = mem64[stack + frame.s]
						invoke _shl64
						mem64[rdst] = r0
					end

					// Compute normalized top two limbs of v: vn1 = v[n - 1], vn2 = v[n - 2]
					t0 = mem64[stack + frame.s]
					if t0 == 0 then
						t1 = n
						t1 -= 1
						t1 <<= 3
						a0 = mem64[bptr + t1]
						mem64[stack + frame.vn1] = a0
						t1 = n
						t1 -= 2
						t1 <<= 3
						a0 = mem64[bptr + t1]
						mem64[stack + frame.vn2] = a0
					else
						t1 = n
						t1 -= 1
						t1 <<= 3
						a0 = mem64[bptr + t1]
						a1 = mem64[stack + frame.s]
						invoke _shl64
						mem64[stack + frame.vn1] = r0

						t1 = n
						t1 -= 2
						t1 <<= 3
						a0 = mem64[bptr + t1]
						a1 = mem64[stack + frame.rs]
						invoke _shr64
						t0 = mem64[stack + frame.vn1]
						t0 |= r0
						mem64[stack + frame.vn1] = t0

						t1 = n
						t1 -= 2
						t1 <<= 3
						a0 = mem64[bptr + t1]
						a1 = mem64[stack + frame.s]
						invoke _shl64
						mem64[stack + frame.vn2] = r0

						if n >=u 3 then
							t1 = n
							t1 -= 3
							t1 <<= 3
							a0 = mem64[bptr + t1]
							a1 = mem64[stack + frame.rs]
							invoke _shr64
							t0 = mem64[stack + frame.vn2]
							t0 |= r0
							mem64[stack + frame.vn2] = t0
						end
					end

					// Main Knuth D quotient loop: j = m down to 0 (encoded as j1 = m + 1 down to 1)
					t0 = mem64[stack + frame.m]
					t0 += 1
					mem64[stack + frame.j] = t0
					while t0 >u 0 do
						t0 -= 1
						mem64[stack + frame.j] = t0

						// Load u2 = u[j + n], u1 = u[j + n - 1], u0 = u[j + n - 2]
						t0 += n
						t1 = t0
						t1 <<= 3
						a0 = mem64[rdst + t1]          // u2
						t1 -= 8
						a1 = mem64[rdst + t1]          // u1
						t1 -= 8
						t0 = mem64[rdst + t1]          // u0
						mem64[stack + frame.u0] = t0

						a2 = mem64[stack + frame.vn1]
						if a0 >=u a2 then
							t0 = -1
							mem64[stack + frame.qhat] = t0
							t0 := a1
							t0 += a2
							mem64[stack + frame.rhat] = t0
							if t0 >=u a1 then
								t1 = 1
							else
								t1 = 0
							end
							mem64[stack + frame.ref_go] = t1
						else
							invoke div2by1_u64
							mem64[stack + frame.qhat] = r0
							mem64[stack + frame.rhat] = r1
							t1 = 1
							mem64[stack + frame.ref_go] = t1
						end

						// Refine qhat while qhat * vn2 > (rhat << 64) + u0
						t1 = mem64[stack + frame.ref_go]
						while t1 ~= 0 do
							a0 = mem64[stack + frame.qhat]
							a1 = mem64[stack + frame.vn2]
							invoke _mul64x64
							t0 = mem64[stack + frame.rhat]
							if r1 <u t0 then
								break
							end
							if r1 == t0 then
								t1 = mem64[stack + frame.u0]
								if r0 <=u t1 then
									break
								end
							end
							a0 = mem64[stack + frame.qhat]
							a0 -= 1
							mem64[stack + frame.qhat] = a0
							a1 = mem64[stack + frame.vn1]
							t0 += a1
							mem64[stack + frame.rhat] = t0
							if t0 <u a1 then
								break
							end
							t1 = 1
						end

						// Multiply and subtract: u[j..j+n] -= qhat * v
						t0 = mem64[stack + frame.s]
						t1 = mem64[stack + frame.j]
						t1 <<= 3
						a0 := rdst
						a0 += t1
						if t0 == 0 then
							a1 := bptr
							a2 := n
							a3 = mem64[stack + frame.qhat]
							invoke submul_u64
						else
							addr_stack @a1, frame.b_norm
							a2 = mem64[stack + frame.qhat]
							a3 := t0
							invoke _submul_shl_u64
						end

						// Subtract borrow from u[j + n]
						t0 = mem64[stack + frame.j]
						t0 += n
						t0 <<= 3
						t1 = mem64[rdst + t0]
						a1 := t1
						a1 -= r0
						mem64[rdst + t0] = a1

						// If borrow exceeded u[j + n], add back v and decrement qhat
						if t1 <u r0 then
							a0 = mem64[stack + frame.qhat]
							a0 -= 1
							mem64[stack + frame.qhat] = a0

							t1 = mem64[stack + frame.j]
							t1 <<= 3
							a0 := rdst
							a0 += t1
							addr_stack @a1, frame.b_norm
							a2 = mem64[stack + frame.s]
							invoke _addback_shl_u64

							t0 = mem64[stack + frame.j]
							t0 += n
							t0 <<= 3
							t1 = mem64[rdst + t0]
							t1 += r0
							mem64[rdst + t0] = t1
						end

						// Store quotient limb q[j] = qhat
						t0 = mem64[stack + frame.j]
						t1 = t0
						t1 <<= 3
						a0 = mem64[stack + frame.qhat]
						mem64[qdst + t1] = a0
					end

					// Unnormalize remainder rdst[0..n) by shifting right by s
					t0 = mem64[stack + frame.s]
					if t0 ~= 0 then
						t1 = 0
						mem64[stack + frame.idx] = t1
						while t1 <u n do
							t0 = t1
							t0 <<= 3
							a0 = mem64[rdst + t0]
							a1 = mem64[stack + frame.s]
							invoke _shr64
							mem64[stack + frame.u0] = r0

							t1 = mem64[stack + frame.idx]
							t1 += 1
							if t1 <u n then
								t0 = t1
								t0 <<= 3
								a0 = mem64[rdst + t0]
								a1 = mem64[stack + frame.rs]
								invoke _shl64
								t0 = mem64[stack + frame.u0]
								r0 |= t0
								mem64[stack + frame.u0] = r0
							end

							t1 = mem64[stack + frame.idx]
							t0 = t1
							t0 <<= 3
							a0 = mem64[stack + frame.u0]
							mem64[rdst + t0] = a0
							t1 += 1
							mem64[stack + frame.idx] = t1
						end
					end

					// Normalize q and r
					a0 := qdst
					a1 = mem64[stack + frame.m]
					a1 += 1
					invoke norm_len
					mem64[stack + frame.qhat] = r0

					a0 := rdst
					a1 := n
					invoke norm_len
					r1 := r0
					r0 = mem64[stack + frame.qhat]
				end
			end
		end
		ret
	end

// ---- 11. shl_bits(dst: *u64, a: *const BigSlice, bits: usize): usize ----
align 4
shl_bits:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let dst @ abi.s0, aptr @ abi.s1, alen @ abi.s2, wsh @ abi.s3, bsh @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rsh: u64, out_len: u64, idx: u64, tmp: u64), align 16
			dst := a0
			aptr = mem64[a1 + BigSlice.ptr]
			alen = mem64[a1 + BigSlice.len]
			wsh := a2
			wsh >>= 6
			bsh := a2
			bsh &= 63

			a0 := aptr
			a1 := alen
			invoke norm_len
			alen := r0

			if alen == 0 then
				r0 = 0
			elseif bsh == 0 then
				// Top-down copy for dst == a.ptr safety
				t0 := alen
				while t0 >u 0 do
					t0 -= 1
					t1 = t0
					t1 <<= 3
					a0 = mem64[aptr + t1]
					t1 := t0
					t1 += wsh
					t1 <<= 3
					mem64[dst + t1] = a0
				end
				// Zero low wsh limbs
				t0 = 0
				a0 = 0
				while t0 <u wsh do
					t1 = t0
					t1 <<= 3
					mem64[dst + t1] = a0
					t0 += 1
				end
				r0 := alen
				r0 += wsh
			else
				t0 = 64
				t0 -= bsh
				mem64[stack + frame.rsh] = t0

				t0 := alen
				t0 += wsh
				mem64[stack + frame.out_len] = t0

				// Top carry limb: a[alen - 1] >> (64 - bsh)
				t1 = alen
				t1 -= 1
				mem64[stack + frame.idx] = t1
				t1 <<= 3
				a0 = mem64[aptr + t1]
				a1 = mem64[stack + frame.rsh]
				invoke _shr64
				if r0 ~= 0 then
					t0 = mem64[stack + frame.out_len]
					t1 = t0
					t1 <<= 3
					mem64[dst + t1] = r0
					t0 += 1
					mem64[stack + frame.out_len] = t0
				end

				// Middle limbs top-down: i = alen - 1 down to 1
				t0 = mem64[stack + frame.idx]
				while t0 >u 0 do
					t1 = t0
					t1 <<= 3
					a0 = mem64[aptr + t1]
					a1 := bsh
					invoke _shl64
					mem64[stack + frame.tmp] = r0

					t0 = mem64[stack + frame.idx]
					t0 -= 1
					t1 = t0
					t1 <<= 3
					a0 = mem64[aptr + t1]
					a1 = mem64[stack + frame.rsh]
					invoke _shr64
					t0 = mem64[stack + frame.tmp]
					r0 |= t0

					t0 = mem64[stack + frame.idx]
					t1 := t0
					t1 += wsh
					t1 <<= 3
					mem64[dst + t1] = r0

					t0 -= 1
					mem64[stack + frame.idx] = t0
				end

				// Lowest shifted limb: dst[wsh] = a[0] << bsh
				a0 = mem64[aptr]
				a1 := bsh
				invoke _shl64
				t1 = wsh
				t1 <<= 3
				mem64[dst + t1] = r0

				// Zero low wsh limbs
				t0 = 0
				a0 = 0
				while t0 <u wsh do
					t1 = t0
					t1 <<= 3
					mem64[dst + t1] = a0
					t0 += 1
				end

				a0 := dst
				a1 = mem64[stack + frame.out_len]
				invoke norm_len
			end
		end
		ret
	end

// ---- 12. shr_bits(dst: *u64, a: *const BigSlice, bits: usize): usize ----
align 4
shr_bits:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let dst @ abi.s0, aptr @ abi.s1, alen @ abi.s2, wsh @ abi.s3, bsh @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lsh: u64, new_len: u64, idx: u64, tmp: u64), align 16
			dst := a0
			aptr = mem64[a1 + BigSlice.ptr]
			alen = mem64[a1 + BigSlice.len]
			wsh := a2
			wsh >>= 6
			bsh := a2
			bsh &= 63

			a0 := aptr
			a1 := alen
			invoke norm_len
			alen := r0

			if wsh >=u alen then
				r0 = 0
			else
				t0 := alen
				t0 -= wsh
				mem64[stack + frame.new_len] = t0

				if bsh == 0 then
					t1 = 0
					while t1 <u t0 do
						a0 := t1
						a0 += wsh
						a0 <<= 3
						a1 = mem64[aptr + a0]
						a0 = t1
						a0 <<= 3
						mem64[dst + a0] = a1
						t1 += 1
					end
					a0 := dst
					a1 = mem64[stack + frame.new_len]
					invoke norm_len
				else
					t0 = 64
					t0 -= bsh
					mem64[stack + frame.lsh] = t0

					t0 = 0
					mem64[stack + frame.idx] = t0
					t1 = mem64[stack + frame.new_len]
					t1 -= 1
					while t0 <u t1 do
						a0 := t0
						a0 += wsh
						a0 <<= 3
						a0 = mem64[aptr + a0]
						a1 := bsh
						invoke _shr64
						mem64[stack + frame.tmp] = r0

						t0 = mem64[stack + frame.idx]
						a0 := t0
						a0 += wsh
						a0 += 1
						a0 <<= 3
						a0 = mem64[aptr + a0]
						a1 = mem64[stack + frame.lsh]
						invoke _shl64
						t0 = mem64[stack + frame.tmp]
						r0 |= t0

						t0 = mem64[stack + frame.idx]
						t1 = t0
						t1 <<= 3
						mem64[dst + t1] = r0

						t0 += 1
						mem64[stack + frame.idx] = t0
						t1 = mem64[stack + frame.new_len]
						t1 -= 1
					end

					// Top limb: dst[new_len - 1] = a[alen - 1] >> bsh
					t0 = alen
					t0 -= 1
					t0 <<= 3
					a0 = mem64[aptr + t0]
					a1 := bsh
					invoke _shr64
					t0 = mem64[stack + frame.new_len]
					t0 -= 1
					t0 <<= 3
					mem64[dst + t0] = r0

					a0 := dst
					a1 = mem64[stack + frame.new_len]
					invoke norm_len
				end
			end
		end
		ret
	end

// ---- 13. bit_length(a: *const u64, len: usize): usize ----
align 4
bit_length:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, t0 @ abi.t0
		let aptr @ abi.s0, alen @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			aptr := a0
			invoke norm_len
			alen := r0
			if alen == 0 then
				r0 = 0
			else
				t0 = alen
				t0 -= 1
				t0 <<= 3
				a0 = mem64[aptr + t0]
				invoke _clz64
				t0 = alen
				t0 <<= 6
				t0 -= r0
				r0 := t0
			end
		end
		ret
	end

// ---- 14. from_be_bytes(dst: *u64, dst_cap: usize, src: *const u8, src_len: usize): (usize, bool) ----
align 4
from_be_bytes:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let dst @ abi.s0, dcap @ abi.s1, src @ abi.s2, slen @ abi.s3, nlimbs @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			dst := a0
			dcap := a1
			src := a2
			slen := a3

			// Skip leading zero bytes
			while slen >u 0 do
				t0 = mem8[src]
				if t0 ~= 0 then
					break
				end
				src += 1
				slen -= 1
			end

			if slen == 0 then
				r0 = 0
				r1 = 1
			else
				nlimbs := slen
				nlimbs += 7
				nlimbs >>= 3
				if nlimbs >u dcap then
					r0 = 0
					r1 = 0
				else
					// Fill limbs from LSB (end of src) to MSB
					a3 = 0                     // limb_idx
					a1 := slen                 // end_pos
					while a3 <u nlimbs do
						if a1 >=u 8 then
							a2 := a1
							a2 -= 8
						else
							a2 = 0
						end
						r0 = 0
						t0 := a2
						while t0 <u a1 do
							r0 <<= 8
							t1 = mem8[src + t0]
							r0 |= t1
							t0 += 1
						end
						t0 = a3
						t0 <<= 3
						mem64[dst + t0] = r0
						a1 := a2
						a3 += 1
					end

					a0 := dst
					a1 := nlimbs
					invoke norm_len
					r1 = 1
				end
			end
		end
		ret
	end

// ---- 15. to_be_bytes(dst: *u8, dst_len: usize, a: *const u64, alen: usize): bool ----
align 4
to_be_bytes:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let dst @ abi.s0, dlen @ abi.s1, aptr @ abi.s2, alen @ abi.s3, idx @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			dst := a0
			dlen := a1
			aptr := a2
			alen := a3

			a0 := aptr
			a1 := alen
			invoke norm_len
			alen := r0

			a0 := aptr
			a1 := alen
			invoke bit_length
			t0 := r0
			t0 += 7
			t0 >>= 3
			if t0 >u dlen then
				r0 = 0
			else
				// Fill dst[dlen - 1 - idx] for idx = 0..dlen
				idx = 0
				while idx <u dlen do
					t0 := idx
					t0 >>= 3
					if t0 <u alen then
						t0 <<= 3
						a0 = mem64[aptr + t0]
						a1 := idx
						a1 &= 7
						a1 <<= 3
						invoke _shr64
						r0 &= 0xFF
					else
						r0 = 0
					end
					t1 := dlen
					t1 -= 1
					t1 -= idx
					mem8[dst + t1] = r0
					idx += 1
				end
				r0 = 1
			end
		end
		ret
	end

// ---- 16. parse_dec(dst: *u64, dst_cap: usize, src: *const u8, src_len: usize): (usize, bool) ----
align 4
parse_dec:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let dst @ abi.s0, dcap @ abi.s1, src @ abi.s2, slen @ abi.s3, n @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pos: u64, val: u64, mult: u64, ok: u64), align 16
			dst := a0
			dcap := a1
			src := a2
			slen := a3

			if slen == 0 then
				r0 = 0
				r1 = 0
			else
				// Validate all characters are ASCII '0'..'9'
				t0 = 0
				t1 = 1
				while t0 <u slen do
					a0 = mem8[src + t0]
					if a0 <u 48 then
						t1 = 0
						break
					end
					if a0 >u 57 then
						t1 = 0
						break
					end
					t0 += 1
				end

				if t1 == 0 then
					r0 = 0
					r1 = 0
				else
					// Skip leading '0's
					t0 = 0
					while t0 <u slen do
						a0 = mem8[src + t0]
						if a0 ~= 48 then
							break
						end
						t0 += 1
					end

					if t0 == slen then
						r0 = 0
						r1 = 1
					else
						mem64[stack + frame.pos] = t0
						n = 0
						t1 = 1
						mem64[stack + frame.ok] = t1

						// Process up to 19 decimal digits per chunk (10^19 < 2^64)
						while t0 <u slen do
							a0 = 0             // chunk val
							a1 = 1             // chunk mult
							a2 = 0             // chunk digit count
							while t0 <u slen do
								if a2 >=u 19 then
									break
								end
								t1 = mem8[src + t0]
								t1 -= 48
								// a0 = a0 * 10 + t1
								a3 := a0
								a3 <<= 3
								a0 <<= 1
								a0 += a3
								a0 += t1
								// a1 = a1 * 10
								a3 := a1
								a3 <<= 3
								a1 <<= 1
								a1 += a3
								a2 += 1
								t0 += 1
							end
							mem64[stack + frame.pos] = t0
							mem64[stack + frame.val] = a0
							mem64[stack + frame.mult] = a1

							a0 := dst
							a1 := n
							a2 = mem64[stack + frame.mult]
							a3 = mem64[stack + frame.val]
							invoke _mul_add_scalar_inplace
							if r0 ~= 0 then
								if n >=u dcap then
									t1 = 0
									mem64[stack + frame.ok] = t1
									break
								end
								t1 = n
								t1 <<= 3
								mem64[dst + t1] = r0
								n += 1
							end
							t0 = mem64[stack + frame.pos]
						end

						t1 = mem64[stack + frame.ok]
						if t1 == 0 then
							r0 = 0
							r1 = 0
						else
							a0 := dst
							a1 := n
							invoke norm_len
							r1 = 1
						end
					end
				end
			end
		end
		ret
	end

// ---- 17. fmt_hex(dst: *u8, dst_cap: usize, a: *const u64, alen: usize): (usize, bool) ----
align 4
fmt_hex:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let dst @ abi.s0, dcap @ abi.s1, aptr @ abi.s2, alen @ abi.s3, ndigits @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(idx: u64), align 16
			dst := a0
			dcap := a1
			aptr := a2
			alen := a3

			a0 := aptr
			a1 := alen
			invoke norm_len
			alen := r0

			if alen == 0 then
				if dcap <u 1 then
					r0 = 0
					r1 = 0
				else
					t0 = 48            // '0'
					mem8[dst] = t0
					r0 = 1
					r1 = 1
				end
			else
				a0 := aptr
				a1 := alen
				invoke bit_length
				ndigits := r0
				ndigits += 3
				ndigits >>= 2
				if ndigits >u dcap then
					r0 = 0
					r1 = 0
				else
					t0 = 0
					mem64[stack + frame.idx] = t0
					while t0 <u ndigits do
						t1 := t0
						t1 >>= 4
						t1 <<= 3
						a0 = mem64[aptr + t1]
						a1 := t0
						a1 &= 15
						a1 <<= 2
						invoke _shr64
						r0 &= 15
						if r0 <u 10 then
							r0 += 48       // '0'
						else
							r0 += 87       // 'a' - 10
						end
						t0 = mem64[stack + frame.idx]
						t1 := ndigits
						t1 -= 1
						t1 -= t0
						mem8[dst + t1] = r0
						t0 += 1
						mem64[stack + frame.idx] = t0
					end

					r0 := ndigits
					r1 = 1
				end
			end
		end
		ret
	end

end
