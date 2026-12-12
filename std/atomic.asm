// std/atomic.asm — Layer 1: OS-Agnostic Dual-Arch Atomic Operations & Fences
// Dependencies: none (genuinely freestanding, zero OS imports, zero syscalls)
// Regions: text (0 bytes emitted on import)
// AArch64: baseline ARMv8.0 LL/SC (ldaxr/stlxr) + ldar/stlr/dmb/yield.
// x86-64:  TSO mov + lock cmpxchg / lock xadd / xchg / mfence / pause.

module_version 1, 0, 0

// ---- Routine Contracts (all 0-stack leaf routines) ----

// hydro: function load_acquire_u32(ptr: *const u32): u32
contract load_acquire_u32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  none
	stack_max 0
	stack_net 0
end

// hydro: function store_release_u32(ptr: *u32, val: u32)
contract store_release_u32
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg1
	stack_max 0
	stack_net 0
end

// hydro: function compare_exchange_u32(ptr: *u32, expected: u32, desired: u32): (u32, bool)
contract compare_exchange_u32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function exchange_u32(ptr: *u32, val: u32): u32
contract exchange_u32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1
	stack_max 0
	stack_net 0
end

// hydro: function fetch_add_u32(ptr: *u32, delta: u32): u32
contract fetch_add_u32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fetch_sub_u32(ptr: *u32, delta: u32): u32
contract fetch_sub_u32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function load_acquire_u64(ptr: *const u64): u64
contract load_acquire_u64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  none
	stack_max 0
	stack_net 0
end

// hydro: function store_release_u64(ptr: *u64, val: u64)
contract store_release_u64
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg1
	stack_max 0
	stack_net 0
end

// hydro: function compare_exchange_u64(ptr: *u64, expected: u64, desired: u64): (u64, bool)
contract compare_exchange_u64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function exchange_u64(ptr: *u64, val: u64): u64
contract exchange_u64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1
	stack_max 0
	stack_net 0
end

// hydro: function fetch_add_u64(ptr: *u64, delta: u64): u64
contract fetch_add_u64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fetch_sub_u64(ptr: *u64, delta: u64): u64
contract fetch_sub_u64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fence_acquire()
contract fence_acquire
	inputs    none
	outputs   none
	clobbers  none
	stack_max 0
	stack_net 0
end

// hydro: function fence_release()
contract fence_release
	inputs    none
	outputs   none
	clobbers  none
	stack_max 0
	stack_net 0
end

// hydro: function fence_seq_cst()
contract fence_seq_cst
	inputs    none
	outputs   none
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function spin_hint()
contract spin_hint
	inputs    none
	outputs   none
	clobbers  flags
	stack_max 0
	stack_net 0
end

region text

align 4

// ---- 32-bit Atomics ----

load_acquire_u32:
	do
		let p @ abi.arg0, r @ abi.ret0
		if_arch x86
			mov @r:32, dword [@p]
		elseif_arch aarch64
			ldar w0, [x0]
		end
		ret
	end

store_release_u32:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov dword [@p], @v:32
		elseif_arch aarch64
			stlr w1, [x0]
		end
		ret
	end

// Returns (observed: ret0, succeeded: ret1)
compare_exchange_u32:
	do
		let p @ abi.arg0, exp @ abi.arg1, des @ abi.arg2
		if_arch x86
			mov eax, @exp:32
			lock cmpxchg dword [@p], @des:32
			sete dl
			movzx edx, dl
		elseif_arch aarch64
			.cas32_loop:
			ldaxr w9, [x0]
			cmp w9, w1
			b.ne .cas32_fail
			stlxr w10, w2, [x0]
			cbnz w10, .cas32_loop
			mov w0, w9
			mov w1, 1
			b .cas32_done
			.cas32_fail:
			clrex
			mov w0, w9
			mov w1, 0
			.cas32_done:
		end
		ret
	end

exchange_u32:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov eax, @v:32
			xchg dword [@p], eax
		elseif_arch aarch64
			.xchg32_loop:
			ldaxr w9, [x0]
			stlxr w10, w1, [x0]
			cbnz w10, .xchg32_loop
			mov w0, w9
		end
		ret
	end

fetch_add_u32:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov eax, @v:32
			lock xadd dword [@p], eax
		elseif_arch aarch64
			.fadd32_loop:
			ldaxr w9, [x0]
			add w2, w9, w1
			stlxr w10, w2, [x0]
			cbnz w10, .fadd32_loop
			mov w0, w9
		end
		ret
	end

fetch_sub_u32:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov eax, @v:32
			neg eax
			lock xadd dword [@p], eax
		elseif_arch aarch64
			.fsub32_loop:
			ldaxr w9, [x0]
			sub w2, w9, w1
			stlxr w10, w2, [x0]
			cbnz w10, .fsub32_loop
			mov w0, w9
		end
		ret
	end

// ---- 64-bit Atomics ----

load_acquire_u64:
	do
		let p @ abi.arg0, r @ abi.ret0
		if_arch x86
			mov @r, qword [@p]
		elseif_arch aarch64
			ldar x0, [x0]
		end
		ret
	end

store_release_u64:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov qword [@p], @v
		elseif_arch aarch64
			stlr x1, [x0]
		end
		ret
	end

// Returns (observed: ret0, succeeded: ret1)
compare_exchange_u64:
	do
		let p @ abi.arg0, exp @ abi.arg1, des @ abi.arg2
		if_arch x86
			mov rax, @exp
			lock cmpxchg qword [@p], @des
			sete dl
			movzx edx, dl
		elseif_arch aarch64
			.cas64_loop:
			ldaxr x9, [x0]
			cmp x9, x1
			b.ne .cas64_fail
			stlxr w10, x2, [x0]
			cbnz w10, .cas64_loop
			mov x0, x9
			mov w1, 1
			b .cas64_done
			.cas64_fail:
			clrex
			mov x0, x9
			mov w1, 0
			.cas64_done:
		end
		ret
	end

exchange_u64:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov rax, @v
			xchg qword [@p], rax
		elseif_arch aarch64
			.xchg64_loop:
			ldaxr x9, [x0]
			stlxr w10, x1, [x0]
			cbnz w10, .xchg64_loop
			mov x0, x9
		end
		ret
	end

fetch_add_u64:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov rax, @v
			lock xadd qword [@p], rax
		elseif_arch aarch64
			.fadd64_loop:
			ldaxr x9, [x0]
			add x2, x9, x1
			stlxr w10, x2, [x0]
			cbnz w10, .fadd64_loop
			mov x0, x9
		end
		ret
	end

fetch_sub_u64:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov rax, @v
			neg rax
			lock xadd qword [@p], rax
		elseif_arch aarch64
			.fsub64_loop:
			ldaxr x9, [x0]
			sub x2, x9, x1
			stlxr w10, x2, [x0]
			cbnz w10, .fsub64_loop
			mov x0, x9
		end
		ret
	end

// ---- Memory Fences & Spin-Wait Hint ----

fence_acquire:
	do
		if_arch x86
			// x86-64 TSO guarantees acquire ordering
		elseif_arch aarch64
			dmb ishld
		end
		ret
	end

fence_release:
	do
		if_arch x86
			// x86-64 TSO guarantees release ordering
		elseif_arch aarch64
			dmb ish
		end
		ret
	end

fence_seq_cst:
	do
		if_arch x86
			mfence
		elseif_arch aarch64
			dmb ish
		end
		ret
	end

spin_hint:
	do
		if_arch x86
			pause
		elseif_arch aarch64
			yield
		end
		ret
	end

end
