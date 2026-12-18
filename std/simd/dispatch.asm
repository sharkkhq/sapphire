// std/simd/dispatch.asm — Layer 1: Static-check-friendly runtime SIMD dispatch helper
// Dependencies: std/simd/cpu.asm (freestanding; integer GP only; zero SIMD instructions)
// Regions:
//   text — pure GP-integer runtime function-pointer selector (unannotated, no requires=)
//
// Why this module exists:
//   `select_fn` and `select_host` select a target function pointer at runtime from a
//   caller-populated `SimdDispatch` table and return it in `abi.ret0`. Consumers then
//   call the returned pointer via `invoke_ind`, so zero `cpu-feature-mismatch` findings
//   and zero `advise:ignore` annotations are needed at any consumer call site.

module_version 1, 0, 0

import "std/simd/cpu.asm" as cpu

struct SimdDispatch, layout=c
	fn_baseline: u64
	fn_avx2: u64
	fn_avx2_fma: u64
	_pad: u64
end
assert SimdDispatch.SIZE == 32
assert SimdDispatch.fn_baseline == 0
assert SimdDispatch.fn_avx2 == 8
assert SimdDispatch.fn_avx2_fma == 16

// hydro: function select_fn(tbl: *const SimdDispatch, feat_mask: u64): u64
contract select_fn
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function select_host(tbl: *const SimdDispatch): u64
contract select_host
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

region text
align 4
// select_fn(tbl=arg0, feat_mask=arg1) -> ret0 (selected function pointer)
// Priority:
//   1. fn_avx2_fma if non-zero AND (feat_mask & (FEAT_AVX2 | FEAT_FMA3)) == (FEAT_AVX2 | FEAT_FMA3)
//   2. fn_avx2     if non-zero AND (feat_mask & FEAT_AVX2) != 0
//   3. fn_baseline
select_fn:
	do
		let tbl @ abi.arg0, mask @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		t0 := mask
		t0 &= 24 // FEAT_AVX2 (8) | FEAT_FMA3 (16)
		if t0 == 24 then
			t1 = mem64[tbl + SimdDispatch.fn_avx2_fma]
			if t1 ~= 0 then
				r0 := t1
				ret
			end
		end

		t0 := mask
		t0 &= 8 // FEAT_AVX2
		if t0 ~= 0 then
			t1 = mem64[tbl + SimdDispatch.fn_avx2]
			if t1 ~= 0 then
				r0 := t1
				ret
			end
		end

		r0 = mem64[tbl + SimdDispatch.fn_baseline]
		ret
	end

align 4
// select_host(tbl=arg0) -> ret0 (selected function pointer for current CPU)
// Probes host features via std/simd/cpu.asm and dispatches through select_fn.
select_host:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let saved_tbl @ abi.s0
		frame save abi.lr, abi.s0, align 16
			saved_tbl := a0
			invoke cpu.features
			a1 := r0
			a0 := saved_tbl
			invoke select_fn
		end
		ret
	end
end
