// std/graph/relax.asm — Layer 1: Batched neighbor relaxation (scalar + opt-in SIMD)
// Dependencies: None (0 bytes emitted on import, zero mutable globals, pin-safe).
// Portable across all 6 ABIs (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
//
// Regions:
//   - text:      Scalar GP-only reference implementation (--no-simd safe, zero FP/SIMD state).
//   - text_simd: Opt-in 128-bit SIMD implementation (requires=sse2 on x86-64, requires=asimd on AArch64).
//
// Numeric Domain & Overflow Policy (bit-for-bit identical between scalar and SIMD):
//   - Distances and edge costs are unsigned 64-bit integers (u64).
//   - INF_DIST = 0xFFFFFFFFFFFFFFFF (UINT64_MAX) is the saturated / unreachable sentinel.
//   - Candidate distance for active lane i:
//       cand = sat_add_u64(source_dist, edge_costs[i])
//     where unsigned overflow saturates to INF_DIST (never wraps).
//   - Update rule: if lane i is active (bit i of active_mask == 1) AND cand < best_dists[i]
//     (strictly smaller), writes best_dists[i] = cand and sets bit i of returned changed_mask.
//   - Ties (cand == best_dists[i]), overflowing candidates (cand == INF_DIST), and inactive
//     lanes leave best_dists[i] untouched (not even written back) and clear bit i.
//
// Performance Note:
//   On baseline x86-64 SSE2 (which lacks native unsigned 64-bit compare and saturating u64
//   addition), 2-wide u64 emulation is ~0.85x-0.90x of scalar on contiguous batches and
//   ~0.50x when gather/scatter is added for 2D grid searches (where heap updates dominate).
//   On AArch64 ASIMD, uqadd.2d + cmhi.2d execute natively. Keep `text_simd` opt-in and
//   default grid search to direct scalar relaxation.

module_version 1, 0, 0

INF_DIST = 0xFFFFFFFFFFFFFFFF

struct RelaxBatch, layout=c
	source_dist: u64 // +0  source vertex distance
	edge_costs:  ptr // +8  *const u64[count] contiguous edge weights
	best_dists:  ptr // +16 *u64[count] writable best distances
	active_mask: u64 // +24 bit i = 1 iff lane i is active
	count:       u64 // +32 number of lanes (0..64; >64 clamped to 64)
end
assert RelaxBatch.SIZE == 40
assert RelaxBatch.ALIGN == 8
assert RelaxBatch.source_dist == 0
assert RelaxBatch.edge_costs == 8
assert RelaxBatch.best_dists == 16
assert RelaxBatch.active_mask == 24
assert RelaxBatch.count == 32

// ============================================================================
// Contracts — Scalar Reference (`region text`, GP-only, --no-simd safe)
// ============================================================================

// hydro: function relax8(source_dist: u64, edge_costs: *const u64, best_dists: *u64, active_mask: u64): u64
contract relax8
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function relax_batch(desc: *const RelaxBatch): u64
contract relax_batch
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// ============================================================================
// Contracts — Opt-in SIMD (`region text_simd`, SSE2 / ASIMD)
// Uses only volatile vector registers (xmm0..xmm5 on x64, v0..v5 on AArch64).
// ============================================================================

// hydro: function relax8_simd(source_dist: u64, edge_costs: *const u64, best_dists: *u64, active_mask: u64): u64
contract relax8_simd
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 64
	stack_net 0
end

// hydro: function relax_batch_simd(desc: *const RelaxBatch): u64
contract relax_batch_simd
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 64
	stack_net 0
end

// ============================================================================
// Scalar Reference Region (`region text`, GP-only)
// ============================================================================
region text, align=16

// relax8(source_dist, edge_costs, best_dists, active_mask) -> changed_mask (low 8 bits)
relax8:
	do
		frame save abi.s0, abi.s1, abi.s2, align 16
			let src @ abi.arg0, p_edge @ abi.arg1, p_best @ abi.arg2, mask @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			let changed @ abi.s0, idx @ abi.s1, bit @ abi.s2

			mask &= 0xFF
			if p_edge == 0 then
				r0 = 0
				goto .ret
			end
			if p_best == 0 then
				r0 = 0
				goto .ret
			end
			if mask == 0 then
				r0 = 0
				goto .ret
			end

			changed = 0
			idx = 0
			bit = 1
			while idx <u 8 do
				t0 = mask
				t0 &= bit
				if t0 ~= 0 then
					t0 = mem64[p_edge + idx * 8]
					t0 += src
					if t0 <u src then
						movi @t0, INF_DIST
					end
					t1 = mem64[p_best + idx * 8]
					if t0 <u t1 then
						mem64[p_best + idx * 8] = t0
						changed |= bit
					end
				end
				bit <<= 1
				idx += 1
			end
			r0 = changed
			.ret:
		end
		ret
	end

// relax_batch(desc: *const RelaxBatch) -> changed_mask (u64)
relax_batch:
	do
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			let desc @ abi.arg0
			let src @ abi.arg1, p_edge @ abi.arg2, p_best @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			let mask @ abi.s0, cnt @ abi.s1, changed @ abi.s2, idx @ abi.s3, bit @ abi.s4

			if desc == 0 then
				r0 = 0
				goto .ret
			end
			cnt = mem64[desc + RelaxBatch.count]
			if cnt == 0 then
				r0 = 0
				goto .ret
			end
			if cnt >u 64 then
				cnt = 64
			end
			p_edge = mem64[desc + RelaxBatch.edge_costs]
			if p_edge == 0 then
				r0 = 0
				goto .ret
			end
			p_best = mem64[desc + RelaxBatch.best_dists]
			if p_best == 0 then
				r0 = 0
				goto .ret
			end
			mask = mem64[desc + RelaxBatch.active_mask]
			if mask == 0 then
				r0 = 0
				goto .ret
			end
			src = mem64[desc + RelaxBatch.source_dist]

			changed = 0
			idx = 0
			bit = 1
			while idx <u cnt do
				t0 = mask
				t0 &= bit
				if t0 ~= 0 then
					t0 = mem64[p_edge + idx * 8]
					t0 += src
					if t0 <u src then
						movi @t0, INF_DIST
					end
					t1 = mem64[p_best + idx * 8]
					if t0 <u t1 then
						mem64[p_best + idx * 8] = t0
						changed |= bit
					end
				end
				bit <<= 1
				idx += 1
			end
			r0 = changed
			.ret:
		end
		ret
	end

end

// ============================================================================
// Opt-in SIMD Implementation (`region text_simd`, SSE2 on x64 / ASIMD on AArch64)
// Uses only volatile xmm0..xmm5 (x64) / v0..v5 (AArch64).
// ============================================================================
region _simd_body, align=16

// relax8_simd(source_dist, edge_costs, best_dists, active_mask) -> changed_mask
relax8_simd:
	do
		frame save abi.s0, abi.s1, abi.s2, align 16
			let src @ abi.arg0, p_edge @ abi.arg1, p_best @ abi.arg2, mask @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			let changed @ abi.s0, off @ abi.s1, sh @ abi.s2

			mask &= 0xFF
			if p_edge == 0 then
				r0 = 0
				goto .ret
			end
			if p_best == 0 then
				r0 = 0
				goto .ret
			end
			if mask == 0 then
				r0 = 0
				goto .ret
			end

			changed = 0
			off = 0
			sh = 0
			if_arch aarch64
				dup v5.2d, @src
			elseif_arch x86
				movq xmm5, @src
				punpcklqdq xmm5, xmm5
				mov rax, 0x8000000080000000
				movq xmm4, rax
				punpcklqdq xmm4, xmm4
			end
			while sh <u 8 do
				t0 = mask
				t0 >>= sh
				t0 &= 3
				if t0 ~= 0 then
					if_arch aarch64
						add x12, @p_edge, @off
						add x13, @p_best, @off
						ldr q0, [x12]
						ldr q1, [x13]
						uqadd v0.2d, v5.2d, v0.2d
						cmhi v2.2d, v1.2d, v0.2d
						umov x14, v2.d[0]
						umov x15, v2.d[1]
						and x14, x14, #1
						and x15, x15, #2
						orr x14, x14, x15
						and @t1, x14, @t0
					elseif_arch x86
						movdqu xmm0, [@p_edge + @off]
						paddq xmm0, xmm5
						movdqa xmm1, xmm5
						pxor xmm1, xmm4
						movdqa xmm2, xmm0
						pxor xmm2, xmm4
						movdqa xmm3, xmm1
						pcmpgtd xmm3, xmm2
						pcmpeqd xmm1, xmm2
						movdqa xmm2, xmm3
						psllq xmm2, 32
						pand xmm1, xmm2
						por xmm3, xmm1
						pshufd xmm3, xmm3, 0xF5
						por xmm0, xmm3
						movdqu xmm1, [@p_best + @off]
						pxor xmm1, xmm4
						movdqa xmm2, xmm0
						pxor xmm2, xmm4
						movdqa xmm3, xmm1
						pcmpgtd xmm3, xmm2
						pcmpeqd xmm1, xmm2
						movdqa xmm2, xmm3
						psllq xmm2, 32
						pand xmm1, xmm2
						por xmm3, xmm1
						pshufd xmm3, xmm3, 0xF5
						movmskpd eax, xmm3
						mov @t1, rax
						and @t1, @t0
					end
					if t1 == 3 then
						if_arch aarch64
							str q0, [x13]
						elseif_arch x86
							movdqu [@p_best + @off], xmm0
						end
					else
						if t1 == 1 then
							if_arch aarch64
								str d0, [x13]
							elseif_arch x86
								movq [@p_best + @off], xmm0
							end
						else
							if t1 == 2 then
								if_arch aarch64
									ext v0.16b, v0.16b, v0.16b, #8
									str d0, [x13, #8]
								elseif_arch x86
									psrldq xmm0, 8
									movq [@p_best + @off + 8], xmm0
								end
							end
						end
					end
					t1 <<= sh
					changed |= t1
				end
				off += 16
				sh += 2
			end
			r0 = changed
			.ret:
		end
		ret
	end

// relax_batch_simd(desc: *const RelaxBatch) -> changed_mask
relax_batch_simd:
	do
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			let desc @ abi.arg0
			let src @ abi.arg1, p_edge @ abi.arg2, p_best @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			let mask @ abi.s0, cnt @ abi.s1, changed @ abi.s2, idx @ abi.s3, off @ abi.s4

			if desc == 0 then
				r0 = 0
				goto .ret
			end
			cnt = mem64[desc + RelaxBatch.count]
			if cnt == 0 then
				r0 = 0
				goto .ret
			end
			if cnt >u 64 then
				cnt = 64
			end
			p_edge = mem64[desc + RelaxBatch.edge_costs]
			if p_edge == 0 then
				r0 = 0
				goto .ret
			end
			p_best = mem64[desc + RelaxBatch.best_dists]
			if p_best == 0 then
				r0 = 0
				goto .ret
			end
			mask = mem64[desc + RelaxBatch.active_mask]
			if mask == 0 then
				r0 = 0
				goto .ret
			end
			src = mem64[desc + RelaxBatch.source_dist]

			changed = 0
			idx = 0
			off = 0
			if_arch aarch64
				dup v5.2d, @src
			elseif_arch x86
				movq xmm5, @src
				punpcklqdq xmm5, xmm5
				mov rax, 0x8000000080000000
				movq xmm4, rax
				punpcklqdq xmm4, xmm4
			end
			t0 = cnt
			t0 &= -2
			while idx <u t0 do
				t1 = mask
				t1 >>= idx
				t1 &= 3
				if t1 ~= 0 then
					if_arch aarch64
						add x12, @p_edge, @off
						add x13, @p_best, @off
						ldr q0, [x12]
						ldr q1, [x13]
						uqadd v0.2d, v5.2d, v0.2d
						cmhi v2.2d, v1.2d, v0.2d
						umov x14, v2.d[0]
						umov x15, v2.d[1]
						and x14, x14, #1
						and x15, x15, #2
						orr x14, x14, x15
						and @t1, x14, @t1
					elseif_arch x86
						movdqu xmm0, [@p_edge + @off]
						paddq xmm0, xmm5
						movdqa xmm1, xmm5
						pxor xmm1, xmm4
						movdqa xmm2, xmm0
						pxor xmm2, xmm4
						movdqa xmm3, xmm1
						pcmpgtd xmm3, xmm2
						pcmpeqd xmm1, xmm2
						movdqa xmm2, xmm3
						psllq xmm2, 32
						pand xmm1, xmm2
						por xmm3, xmm1
						pshufd xmm3, xmm3, 0xF5
						por xmm0, xmm3
						movdqu xmm1, [@p_best + @off]
						pxor xmm1, xmm4
						movdqa xmm2, xmm0
						pxor xmm2, xmm4
						movdqa xmm3, xmm1
						pcmpgtd xmm3, xmm2
						pcmpeqd xmm1, xmm2
						movdqa xmm2, xmm3
						psllq xmm2, 32
						pand xmm1, xmm2
						por xmm3, xmm1
						pshufd xmm3, xmm3, 0xF5
						movmskpd eax, xmm3
						and @t1, rax
					end
					if t1 == 3 then
						if_arch aarch64
							str q0, [x13]
						elseif_arch x86
							movdqu [@p_best + @off], xmm0
						end
					else
						if t1 == 1 then
							if_arch aarch64
								str d0, [x13]
							elseif_arch x86
								movq [@p_best + @off], xmm0
							end
						else
							if t1 == 2 then
								if_arch aarch64
									ext v0.16b, v0.16b, v0.16b, #8
									str d0, [x13, #8]
								elseif_arch x86
									psrldq xmm0, 8
									movq [@p_best + @off + 8], xmm0
								end
							end
						end
					end
					t1 <<= idx
					changed |= t1
				end
				off += 16
				idx += 2
			end
			// Odd trailing lane (scalar)
			if idx <u cnt then
				t0 = 1
				t0 <<= idx
				t1 = mask
				t1 &= t0
				if t1 ~= 0 then
					t1 = mem64[p_edge + idx * 8]
					t1 += src
					if t1 <u src then
						movi @t1, INF_DIST
					end
					r0 = mem64[p_best + idx * 8]
					if t1 <u r0 then
						mem64[p_best + idx * 8] = t1
						changed |= t0
					end
				end
			end
			r0 = changed
			.ret:
		end
		ret
	end

end

if_arch aarch64
	region text_simd, requires=asimd, align=16
		emit _simd_body
	end
else
	region text_simd, requires=sse2, align=16
		emit _simd_body
	end
end
