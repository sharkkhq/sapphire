// std/graph/distance.asm — Layer 1: Freestanding checked grid distance helpers
// Dependencies: None (0 bytes emitted on import, zero mutable globals, pin-safe).
// Portable across all 6 ABIs (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
//
// Domain & Overflow Policy:
//   Coordinates (x0, y0, x1, y1) are signed 64-bit integers (i64, full [INT64_MIN, INT64_MAX]).
//   Axis deltas |x1 - x0| and |y1 - y0| are computed as exact unsigned u64 values without
//   signed subtraction overflow (up to 2^64 - 1).
//   Step costs (cardinal_cost, step_cost, diagonal_cost) are positive u64 values (>= 1).
//   Every addition and multiplication is checked for unsigned 64-bit overflow.
//   On error, returns (ERR_*, 0) rather than wrapping.
//
// Admissibility (Lower-Bound Guarantees for A*):
//   - manhattan(x0, y0, x1, y1, C) = C * (M + m):
//       Admissible and consistent for 4-way grids when every cardinal move costs >= C.
//   - chebyshev(x0, y0, x1, y1, C) = C * M:
//       Admissible and consistent for 8-way grids when every cardinal and diagonal move costs >= C.
//   - octile(x0, y0, x1, y1, C, D) = C * (M - m) + D * m:
//       Requires C >= 1 and C <= D <= 2 * C (checked without overflowing 2 * C).
//       Admissible and consistent for 8-way grids when every cardinal move costs >= C
//       and every diagonal move costs >= D.
//   Always pass guaranteed minimum step costs, never average terrain weights.

module_version 1, 0, 0

OK = 0
ERR_INVALID_COST = 1
ERR_OVERFLOW = 2

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

if_abi win64_x64
	// hydro: function manhattan(x0: i64, y0: i64, x1: i64, y1: i64, cardinal_cost: u64): (u64, u64)
	contract manhattan
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function chebyshev(x0: i64, y0: i64, x1: i64, y1: i64, step_cost: u64): (u64, u64)
	contract chebyshev
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function octile(x0: i64, y0: i64, x1: i64, y1: i64, cardinal_cost: u64, diagonal_cost: u64): (u64, u64)
	contract octile
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end
else
	// hydro: function manhattan(x0: i64, y0: i64, x1: i64, y1: i64, cardinal_cost: u64): (u64, u64)
	contract manhattan
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function chebyshev(x0: i64, y0: i64, x1: i64, y1: i64, step_cost: u64): (u64, u64)
	contract chebyshev
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function octile(x0: i64, y0: i64, x1: i64, y1: i64, cardinal_cost: u64, diagonal_cost: u64): (u64, u64)
	contract octile
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end
end

// ============================================================================
// Code Region (`region text`, Layer 1 freestanding)
// ============================================================================
region text, align=16

// manhattan(x0, y0, x1, y1, cardinal_cost) -> (status, dist)
// Computes cardinal_cost * (|x1 - x0| + |y1 - y0|) with checked u64 arithmetic.
manhattan:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		if_abi win64_x64
			mov @t0, [rsp + 40]
		else
			if_arch aarch64
				mov @t0, x4
			elseif_arch x86
				mov @t0, r8
			end
		end
		if t0 == 0 then
			r0 = ERR_INVALID_COST
			r1 = 0
			ret
		end
		// dx = |x1 - x0| as exact u64
		if a2 >=s a0 then
			a2 -= a0
		else
			a0 -= a2
			a2 = a0
		end
		// dy = |y1 - y0| as exact u64
		if a3 >=s a1 then
			a3 -= a1
		else
			a1 -= a3
			a3 = a1
		end
		// sum = dx + dy (checked unsigned overflow)
		t1 = a2
		t1 += a3
		if t1 <u a2 then
			r0 = ERR_OVERFLOW
			r1 = 0
			ret
		end
		// dist = cardinal_cost * sum (checked 128-bit unsigned multiply)
		if_arch aarch64
			umulh @a0, @t0, @t1
			mul @r1, @t0, @t1
		elseif_arch x86
			mov rax, @t0
			mul @t1
			mov @a0, rdx
			mov @r1, rax
		end
		if a0 ~= 0 then
			r0 = ERR_OVERFLOW
			r1 = 0
			ret
		end
		r0 = OK
		ret
	end

// chebyshev(x0, y0, x1, y1, step_cost) -> (status, dist)
// Computes step_cost * max(|x1 - x0|, |y1 - y0|) with checked u64 arithmetic.
chebyshev:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		if_abi win64_x64
			mov @t0, [rsp + 40]
		else
			if_arch aarch64
				mov @t0, x4
			elseif_arch x86
				mov @t0, r8
			end
		end
		if t0 == 0 then
			r0 = ERR_INVALID_COST
			r1 = 0
			ret
		end
		// dx = |x1 - x0| as exact u64
		if a2 >=s a0 then
			a2 -= a0
		else
			a0 -= a2
			a2 = a0
		end
		// dy = |y1 - y0| as exact u64
		if a3 >=s a1 then
			a3 -= a1
		else
			a1 -= a3
			a3 = a1
		end
		// M = max(dx, dy)
		if a2 >=u a3 then
			t1 = a2
		else
			t1 = a3
		end
		// dist = step_cost * M (checked 128-bit unsigned multiply)
		if_arch aarch64
			umulh @a0, @t0, @t1
			mul @r1, @t0, @t1
		elseif_arch x86
			mov rax, @t0
			mul @t1
			mov @a0, rdx
			mov @r1, rax
		end
		if a0 ~= 0 then
			r0 = ERR_OVERFLOW
			r1 = 0
			ret
		end
		r0 = OK
		ret
	end

// octile(x0, y0, x1, y1, cardinal_cost, diagonal_cost) -> (status, dist)
// Computes C * (M - m) + D * m where M = max(dx, dy), m = min(dx, dy).
// Validates C >= 1 and C <= D <= 2 * C without overflowing 2 * C.
octile:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		if_abi win64_x64
			mov @t0, [rsp + 40]
			mov @t1, [rsp + 48]
		else
			if_arch aarch64
				mov @t0, x4
				mov @t1, x5
			elseif_arch x86
				mov @t0, r8
				mov @t1, r9
			end
		end
		// Validate C >= 1, D >= C, and D - C <= C (exact equivalent of D <= 2 * C)
		if t0 == 0 then
			r0 = ERR_INVALID_COST
			r1 = 0
			ret
		end
		if t1 <u t0 then
			r0 = ERR_INVALID_COST
			r1 = 0
			ret
		end
		// Check (D - C) <= C without clobbering a0..a3 (use a0? No, save a0? No, use a2? Wait: on aarch64 r0 aliases a0!)
		// Compute dx and dy FIRST, OR use a separate check after dx/dy?
		// Wait: on aarch64, r0 IS a0 (x0) and r1 IS a1 (x1), so don't touch r0 before using a0!
		// Instead, compute dx = |x1 - x0| into a2, dy = |y1 - y0| into a3 first, freeing a0 and a1!
		if a2 >=s a0 then
			a2 -= a0
		else
			a0 -= a2
			a2 = a0
		end
		if a3 >=s a1 then
			a3 -= a1
		else
			a1 -= a3
			a3 = a1
		end
		// Now a0 and a1 are free on ALL 6 ABIs! Check (D - C) <= C.
		a0 = t1
		a0 -= t0
		if a0 >u t0 then
			r0 = ERR_INVALID_COST
			r1 = 0
			ret
		end
		// Ensure a2 = M (max), a3 = m (min)
		if a2 <u a3 then
			a0 = a2
			a2 = a3
			a3 = a0
		end
		// a2 = M - m (straight steps), a3 = m (diagonal steps)
		a2 -= a3
		// Compute term1 = C * (M - m) into t0 (C no longer needed)
		if_arch aarch64
			umulh @a0, @t0, @a2
			mul @t0, @t0, @a2
		elseif_arch x86
			mov rax, @a2
			mul @t0
			mov @a0, rdx
			mov @t0, rax
		end
		if a0 ~= 0 then
			r0 = ERR_OVERFLOW
			r1 = 0
			ret
		end
		// Compute term2 = D * m into a3
		if_arch aarch64
			umulh @a0, @t1, @a3
			mul @a3, @t1, @a3
		elseif_arch x86
			mov rax, @a3
			mul @t1
			mov @a0, rdx
			mov @a3, rax
		end
		if a0 ~= 0 then
			r0 = ERR_OVERFLOW
			r1 = 0
			ret
		end
		// dist = term1 + term2 (checked unsigned overflow)
		t0 += a3
		if t0 <u a3 then
			r0 = ERR_OVERFLOW
			r1 = 0
			ret
		end
		r1 = t0
		r0 = OK
		ret
	end

end
