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

// hydro: function load_seq_cst_u8(ptr: *const u8): u8
contract load_seq_cst_u8
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  none
	stack_max 0
	stack_net 0
end

// hydro: function load_seq_cst_u16(ptr: *const u16): u16
contract load_seq_cst_u16
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  none
	stack_max 0
	stack_net 0
end

// hydro: function load_seq_cst_u32(ptr: *const u32): u32
contract load_seq_cst_u32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  none
	stack_max 0
	stack_net 0
end

// hydro: function load_seq_cst_u64(ptr: *const u64): u64
contract load_seq_cst_u64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  none
	stack_max 0
	stack_net 0
end

// hydro: function store_seq_cst_u8(ptr: *u8, val: u8)
contract store_seq_cst_u8
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0
	stack_max 0
	stack_net 0
end

// hydro: function store_seq_cst_u16(ptr: *u16, val: u16)
contract store_seq_cst_u16
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0
	stack_max 0
	stack_net 0
end

// hydro: function store_seq_cst_u32(ptr: *u32, val: u32)
contract store_seq_cst_u32
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0
	stack_max 0
	stack_net 0
end

// hydro: function store_seq_cst_u64(ptr: *u64, val: u64)
contract store_seq_cst_u64
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0
	stack_max 0
	stack_net 0
end

// hydro: function exchange_u8(ptr: *u8, val: u8): u8
contract exchange_u8
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1
	stack_max 0
	stack_net 0
end

// hydro: function exchange_u16(ptr: *u16, val: u16): u16
contract exchange_u16
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1
	stack_max 0
	stack_net 0
end

// hydro: function compare_exchange_u8(ptr: *u8, expected: u8, desired: u8): (u8, bool)
contract compare_exchange_u8
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function compare_exchange_u16(ptr: *u16, expected: u16, desired: u16): (u16, bool)
contract compare_exchange_u16
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fetch_add_u8(ptr: *u8, delta: u8): u8
contract fetch_add_u8
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fetch_add_u16(ptr: *u16, delta: u16): u16
contract fetch_add_u16
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fetch_sub_u8(ptr: *u8, delta: u8): u8
contract fetch_sub_u8
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fetch_sub_u16(ptr: *u16, delta: u16): u16
contract fetch_sub_u16
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fetch_and_u8(ptr: *u8, mask: u8): u8
contract fetch_and_u8
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fetch_and_u16(ptr: *u16, mask: u16): u16
contract fetch_and_u16
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fetch_and_u32(ptr: *u32, mask: u32): u32
contract fetch_and_u32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fetch_and_u64(ptr: *u64, mask: u64): u64
contract fetch_and_u64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fetch_or_u8(ptr: *u8, mask: u8): u8
contract fetch_or_u8
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fetch_or_u16(ptr: *u16, mask: u16): u16
contract fetch_or_u16
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fetch_or_u32(ptr: *u32, mask: u32): u32
contract fetch_or_u32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fetch_or_u64(ptr: *u64, mask: u64): u64
contract fetch_or_u64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fetch_xor_u8(ptr: *u8, mask: u8): u8
contract fetch_xor_u8
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fetch_xor_u16(ptr: *u16, mask: u16): u16
contract fetch_xor_u16
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fetch_xor_u32(ptr: *u32, mask: u32): u32
contract fetch_xor_u32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fetch_xor_u64(ptr: *u64, mask: u64): u64
contract fetch_xor_u64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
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

// ---- Sequential-Consistency Loads & Stores (u8, u16, u32, u64) ----

load_seq_cst_u8:
	do
		let p @ abi.arg0
		if_arch x86
			movzx eax, byte [@p]
		elseif_arch aarch64
			ldarb w0, [x0]
		end
		ret
	end

load_seq_cst_u16:
	do
		let p @ abi.arg0
		if_arch x86
			movzx eax, word [@p]
		elseif_arch aarch64
			ldarh w0, [x0]
		end
		ret
	end

load_seq_cst_u32:
	do
		let p @ abi.arg0
		if_arch x86
			mov eax, dword [@p]
		elseif_arch aarch64
			ldar w0, [x0]
		end
		ret
	end

load_seq_cst_u64:
	do
		let p @ abi.arg0
		if_arch x86
			mov rax, qword [@p]
		elseif_arch aarch64
			ldar x0, [x0]
		end
		ret
	end

store_seq_cst_u8:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov r10, @v
			xchg byte [@p], r10b
		elseif_arch aarch64
			stlrb w1, [x0]
		end
		ret
	end

store_seq_cst_u16:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov r10, @v
			xchg word [@p], r10w
		elseif_arch aarch64
			stlrh w1, [x0]
		end
		ret
	end

store_seq_cst_u32:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov r10d, @v:32
			xchg dword [@p], r10d
		elseif_arch aarch64
			stlr w1, [x0]
		end
		ret
	end

store_seq_cst_u64:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov r10, @v
			xchg qword [@p], r10
		elseif_arch aarch64
			stlr x1, [x0]
		end
		ret
	end

// ---- Sub-Word (u8, u16) Exchange, CAS, Fetch-Add, Fetch-Sub ----

exchange_u8:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov rax, @v
			xchg byte [@p], al
			movzx eax, al
		elseif_arch aarch64
			.xchg8_loop:
			ldaxrb w9, [x0]
			stlxrb w10, w1, [x0]
			cbnz w10, .xchg8_loop
			mov w0, w9
		end
		ret
	end

exchange_u16:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov rax, @v
			xchg word [@p], ax
			movzx eax, ax
		elseif_arch aarch64
			.xchg16_loop:
			ldaxrh w9, [x0]
			stlxrh w10, w1, [x0]
			cbnz w10, .xchg16_loop
			mov w0, w9
		end
		ret
	end

// Returns (observed: ret0, succeeded: ret1)
compare_exchange_u8:
	do
		let p @ abi.arg0, exp @ abi.arg1, des @ abi.arg2
		if_arch x86
			mov rax, @exp
			mov r10, @des
			lock cmpxchg byte [@p], r10b
			movzx eax, al
			sete dl
			movzx edx, dl
		elseif_arch aarch64
			and w1, w1, #0xFF
			.cas8_loop:
			ldaxrb w9, [x0]
			cmp w9, w1
			b.ne .cas8_fail
			stlxrb w10, w2, [x0]
			cbnz w10, .cas8_loop
			mov w0, w9
			mov w1, 1
			b .cas8_done
			.cas8_fail:
			clrex
			mov w0, w9
			mov w1, 0
			.cas8_done:
		end
		ret
	end

// Returns (observed: ret0, succeeded: ret1)
compare_exchange_u16:
	do
		let p @ abi.arg0, exp @ abi.arg1, des @ abi.arg2
		if_arch x86
			mov rax, @exp
			mov r10, @des
			lock cmpxchg word [@p], r10w
			movzx eax, ax
			sete dl
			movzx edx, dl
		elseif_arch aarch64
			and w1, w1, #0xFFFF
			.cas16_loop:
			ldaxrh w9, [x0]
			cmp w9, w1
			b.ne .cas16_fail
			stlxrh w10, w2, [x0]
			cbnz w10, .cas16_loop
			mov w0, w9
			mov w1, 1
			b .cas16_done
			.cas16_fail:
			clrex
			mov w0, w9
			mov w1, 0
			.cas16_done:
		end
		ret
	end

fetch_add_u8:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov rax, @v
			lock xadd byte [@p], al
			movzx eax, al
		elseif_arch aarch64
			.fadd8_loop:
			ldaxrb w9, [x0]
			add w2, w9, w1
			stlxrb w10, w2, [x0]
			cbnz w10, .fadd8_loop
			mov w0, w9
		end
		ret
	end

fetch_add_u16:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov rax, @v
			lock xadd word [@p], ax
			movzx eax, ax
		elseif_arch aarch64
			.fadd16_loop:
			ldaxrh w9, [x0]
			add w2, w9, w1
			stlxrh w10, w2, [x0]
			cbnz w10, .fadd16_loop
			mov w0, w9
		end
		ret
	end

fetch_sub_u8:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov rax, @v
			neg al
			lock xadd byte [@p], al
			movzx eax, al
		elseif_arch aarch64
			.fsub8_loop:
			ldaxrb w9, [x0]
			sub w2, w9, w1
			stlxrb w10, w2, [x0]
			cbnz w10, .fsub8_loop
			mov w0, w9
		end
		ret
	end

fetch_sub_u16:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov rax, @v
			neg ax
			lock xadd word [@p], ax
			movzx eax, ax
		elseif_arch aarch64
			.fsub16_loop:
			ldaxrh w9, [x0]
			sub w2, w9, w1
			stlxrh w10, w2, [x0]
			cbnz w10, .fsub16_loop
			mov w0, w9
		end
		ret
	end

// ---- Bitwise Atomic RMW (fetch_and, fetch_or, fetch_xor: u8, u16, u32, u64) ----

fetch_and_u8:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			movzx eax, byte [@p]
			.fand8_loop:
			mov r10, rax
			and r10, @v
			lock cmpxchg byte [@p], r10b
			jne .fand8_loop
			movzx eax, al
		elseif_arch aarch64
			.fand8_loop:
			ldaxrb w9, [x0]
			and w2, w9, w1
			stlxrb w10, w2, [x0]
			cbnz w10, .fand8_loop
			mov w0, w9
		end
		ret
	end

fetch_and_u16:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			movzx eax, word [@p]
			.fand16_loop:
			mov r10, rax
			and r10, @v
			lock cmpxchg word [@p], r10w
			jne .fand16_loop
			movzx eax, ax
		elseif_arch aarch64
			.fand16_loop:
			ldaxrh w9, [x0]
			and w2, w9, w1
			stlxrh w10, w2, [x0]
			cbnz w10, .fand16_loop
			mov w0, w9
		end
		ret
	end

fetch_and_u32:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov eax, dword [@p]
			.fand32_loop:
			mov r10d, eax
			and r10d, @v:32
			lock cmpxchg dword [@p], r10d
			jne .fand32_loop
		elseif_arch aarch64
			.fand32_loop:
			ldaxr w9, [x0]
			and w2, w9, w1
			stlxr w10, w2, [x0]
			cbnz w10, .fand32_loop
			mov w0, w9
		end
		ret
	end

fetch_and_u64:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov rax, qword [@p]
			.fand64_loop:
			mov r10, rax
			and r10, @v
			lock cmpxchg qword [@p], r10
			jne .fand64_loop
		elseif_arch aarch64
			.fand64_loop:
			ldaxr x9, [x0]
			and x2, x9, x1
			stlxr w10, x2, [x0]
			cbnz w10, .fand64_loop
			mov x0, x9
		end
		ret
	end

fetch_or_u8:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			movzx eax, byte [@p]
			.for8_loop:
			mov r10, rax
			or r10, @v
			lock cmpxchg byte [@p], r10b
			jne .for8_loop
			movzx eax, al
		elseif_arch aarch64
			.for8_loop:
			ldaxrb w9, [x0]
			orr w2, w9, w1
			stlxrb w10, w2, [x0]
			cbnz w10, .for8_loop
			mov w0, w9
		end
		ret
	end

fetch_or_u16:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			movzx eax, word [@p]
			.for16_loop:
			mov r10, rax
			or r10, @v
			lock cmpxchg word [@p], r10w
			jne .for16_loop
			movzx eax, ax
		elseif_arch aarch64
			.for16_loop:
			ldaxrh w9, [x0]
			orr w2, w9, w1
			stlxrh w10, w2, [x0]
			cbnz w10, .for16_loop
			mov w0, w9
		end
		ret
	end

fetch_or_u32:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov eax, dword [@p]
			.for32_loop:
			mov r10d, eax
			or r10d, @v:32
			lock cmpxchg dword [@p], r10d
			jne .for32_loop
		elseif_arch aarch64
			.for32_loop:
			ldaxr w9, [x0]
			orr w2, w9, w1
			stlxr w10, w2, [x0]
			cbnz w10, .for32_loop
			mov w0, w9
		end
		ret
	end

fetch_or_u64:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov rax, qword [@p]
			.for64_loop:
			mov r10, rax
			or r10, @v
			lock cmpxchg qword [@p], r10
			jne .for64_loop
		elseif_arch aarch64
			.for64_loop:
			ldaxr x9, [x0]
			orr x2, x9, x1
			stlxr w10, x2, [x0]
			cbnz w10, .for64_loop
			mov x0, x9
		end
		ret
	end

fetch_xor_u8:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			movzx eax, byte [@p]
			.fxor8_loop:
			mov r10, rax
			xor r10, @v
			lock cmpxchg byte [@p], r10b
			jne .fxor8_loop
			movzx eax, al
		elseif_arch aarch64
			.fxor8_loop:
			ldaxrb w9, [x0]
			eor w2, w9, w1
			stlxrb w10, w2, [x0]
			cbnz w10, .fxor8_loop
			mov w0, w9
		end
		ret
	end

fetch_xor_u16:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			movzx eax, word [@p]
			.fxor16_loop:
			mov r10, rax
			xor r10, @v
			lock cmpxchg word [@p], r10w
			jne .fxor16_loop
			movzx eax, ax
		elseif_arch aarch64
			.fxor16_loop:
			ldaxrh w9, [x0]
			eor w2, w9, w1
			stlxrh w10, w2, [x0]
			cbnz w10, .fxor16_loop
			mov w0, w9
		end
		ret
	end

fetch_xor_u32:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov eax, dword [@p]
			.fxor32_loop:
			mov r10d, eax
			xor r10d, @v:32
			lock cmpxchg dword [@p], r10d
			jne .fxor32_loop
		elseif_arch aarch64
			.fxor32_loop:
			ldaxr w9, [x0]
			eor w2, w9, w1
			stlxr w10, w2, [x0]
			cbnz w10, .fxor32_loop
			mov w0, w9
		end
		ret
	end

fetch_xor_u64:
	do
		let p @ abi.arg0, v @ abi.arg1
		if_arch x86
			mov rax, qword [@p]
			.fxor64_loop:
			mov r10, rax
			xor r10, @v
			lock cmpxchg qword [@p], r10
			jne .fxor64_loop
		elseif_arch aarch64
			.fxor64_loop:
			ldaxr x9, [x0]
			eor x2, x9, x1
			stlxr w10, x2, [x0]
			cbnz w10, .fxor64_loop
			mov x0, x9
		end
		ret
	end

end
