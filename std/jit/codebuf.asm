// std/jit/codebuf.asm — Layer 1: Freestanding Caller-Owned JIT Code Buffer with HOT/COLD Splitting
// Dependencies: `std/mem.asm` (copy).
// Emits 0 bytes on import. Single `text` region (caller emits `mem.text` and `cb.text`).
// Pin-safe across all 6 ABIs (never touches `abi.s5`/`r15`/`x28` or `x18`).
// Zero OS imports, zero hidden allocation; caller owns hot, cold, and patch buffers.

module_version 1, 0, 0

import "../mem.asm" as mem

// ---- Cross-Section Patch Kinds ----

PATCH_HOT_TO_COLD_REL32 = 1 // advise:ignore enum-opportunity
PATCH_COLD_TO_HOT_REL32 = 2
PATCH_HOT_TO_COLD_B26   = 3
PATCH_COLD_TO_HOT_B26   = 4
PATCH_HOT_TO_COLD_B19   = 5
PATCH_COLD_TO_HOT_B19   = 6

// ---- Struct Layouts ----

struct CodePatch, layout=c
	kind:    u8  // +0  PATCH_* constant
	pad0:    u8  // +1
	pad1:    u16 // +2
	src_off: u32 // +4  source offset in originating section (disp32 or insn offset)
	dst_off: u32 // +8  target offset in destination section
	pad2:    u32 // +12
end
assert CodePatch.SIZE    == 16
assert CodePatch.ALIGN   == 4
assert CodePatch.kind    == 0
assert CodePatch.src_off == 4
assert CodePatch.dst_off == 8

struct CodeBuf, layout=c
	hot_ptr:   ptr // +0  caller-owned HOT code buffer
	hot_len:   u32 // +8  bytes written to HOT section
	hot_cap:   u32 // +12 capacity of HOT buffer (must fit hot + cold on finalize)
	cold_ptr:  ptr // +16 optional caller-owned COLD code buffer
	cold_len:  u32 // +24 bytes written to COLD section
	cold_cap:  u32 // +28 capacity of COLD buffer
	patches:   ptr // +32 optional caller-owned *CodePatch array
	patch_len: u32 // +40 number of recorded cross-section patches
	patch_cap: u32 // +44 capacity of patches[]
	in_cold:   u8  // +48 0 = writing to HOT, 1 = writing to COLD
	overflow:  u8  // +49 sticky 1 on buffer/patch overflow or range error
	pad0:      u16 // +50
	pad1:      u32 // +52
end
assert CodeBuf.SIZE      == 56
assert CodeBuf.ALIGN     == 8
assert CodeBuf.hot_ptr   == 0
assert CodeBuf.hot_len   == 8
assert CodeBuf.hot_cap   == 12
assert CodeBuf.cold_ptr  == 16
assert CodeBuf.cold_len  == 24
assert CodeBuf.cold_cap  == 28
assert CodeBuf.patches   == 32
assert CodeBuf.patch_len == 40
assert CodeBuf.patch_cap == 44
assert CodeBuf.in_cold   == 48
assert CodeBuf.overflow  == 49

// ---- Routine Contracts ----

// hydro: function init(buf: *CodeBuf, hot_ptr: *u8, hot_cap: u32)
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function set_cold(buf: *CodeBuf, cold_ptr: *u8, cold_cap: u32)
contract set_cold
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function set_patches(buf: *CodeBuf, patches: *CodePatch, patch_cap: u32)
contract set_patches
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function pos(buf: *const CodeBuf): u32
contract pos
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function write_u8(buf: *CodeBuf, val: u8)
contract write_u8
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0, abi.t1, abi.arg2, flags
	stack_max 0
	stack_net 0
end

// hydro: function write_u16(buf: *CodeBuf, val: u16)
contract write_u16
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0, abi.t1, abi.arg2, flags
	stack_max 0
	stack_net 0
end

// hydro: function write_u32(buf: *CodeBuf, val: u32)
contract write_u32
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0, abi.t1, abi.arg2, flags
	stack_max 0
	stack_net 0
end

// hydro: function write_u64(buf: *CodeBuf, val: u64)
contract write_u64
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0, abi.t1, abi.arg2, flags
	stack_max 0
	stack_net 0
end

// hydro: function cold_enter(buf: *CodeBuf): u32
contract cold_enter
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function cold_leave(buf: *CodeBuf)
contract cold_leave
	inputs    abi.arg0
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function add_patch(buf: *CodeBuf, kind: u8, src_off: u32, dst_off: u32)
contract add_patch
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function patch_rel32(buf: *CodeBuf, patch_off: u32, target_off: u32)
contract patch_rel32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.t0, abi.t1, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end

// hydro: function patch_b26(buf: *CodeBuf, insn_off: u32, target_off: u32)
contract patch_b26
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.t0, abi.t1, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end

// hydro: function patch_b19(buf: *CodeBuf, insn_off: u32, target_off: u32)
contract patch_b19
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.t0, abi.t1, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end

// hydro: function finalize(buf: *CodeBuf): (u32, bool)
contract finalize
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

// ---- Code ----

region text, align=16

init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0

		if a0 == 0 then
			ret
		end
		t0 = 0
		mem64[a0 + 0] = t0
		mem64[a0 + 8] = t0
		mem64[a0 + 16] = t0
		mem64[a0 + 24] = t0
		mem64[a0 + 32] = t0
		mem64[a0 + 40] = t0
		mem64[a0 + 48] = t0

		mem64[a0 + CodeBuf.hot_ptr] = a1
		if a1 ~= 0 then
			mem32[a0 + CodeBuf.hot_cap] = a2:32
		end
		ret
	end

set_cold:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0

		if a0 == 0 then
			ret
		end
		t0 = 0
		mem64[a0 + CodeBuf.cold_ptr] = a1
		mem32[a0 + CodeBuf.cold_len] = t0:32
		if a1 ~= 0 then
			mem32[a0 + CodeBuf.cold_cap] = a2:32
		else
			mem32[a0 + CodeBuf.cold_cap] = t0:32
		end
		ret
	end

set_patches:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0

		if a0 == 0 then
			ret
		end
		t0 = 0
		mem64[a0 + CodeBuf.patches] = a1
		mem32[a0 + CodeBuf.patch_len] = t0:32
		if a1 ~= 0 then
			mem32[a0 + CodeBuf.patch_cap] = a2:32
		else
			mem32[a0 + CodeBuf.patch_cap] = t0:32
		end
		ret
	end

pos:
	do
		let a0 @ abi.arg0
		let res @ abi.ret0
		let t0 @ abi.t0

		if a0 == 0 then
			res = 0
			ret
		end
		t0 = mem8[a0 + CodeBuf.in_cold]
		if t0 ~= 0 then
			res:32 = mem32[a0 + CodeBuf.cold_len]
		else
			res:32 = mem32[a0 + CodeBuf.hot_len]
		end
		ret
	end

write_u8:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		if a0 == 0 then
			ret
		end
		t0 = mem8[a0 + CodeBuf.overflow]
		if t0 ~= 0 then
			ret
		end
		t0 = mem8[a0 + CodeBuf.in_cold]
		if t0 ~= 0 then
			a2 = mem64[a0 + CodeBuf.cold_ptr]
			t0:32 = mem32[a0 + CodeBuf.cold_len]
			t1:32 = mem32[a0 + CodeBuf.cold_cap]
			if a2 == 0 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			if t0 >=u t1 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			a2 += t0
			mem8[a2] = a1
			t0 += 1
			mem32[a0 + CodeBuf.cold_len] = t0:32
		else
			a2 = mem64[a0 + CodeBuf.hot_ptr]
			t0:32 = mem32[a0 + CodeBuf.hot_len]
			t1:32 = mem32[a0 + CodeBuf.hot_cap]
			if a2 == 0 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			if t0 >=u t1 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			a2 += t0
			mem8[a2] = a1
			t0 += 1
			mem32[a0 + CodeBuf.hot_len] = t0:32
		end
		ret
	end

write_u16:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		if a0 == 0 then
			ret
		end
		t0 = mem8[a0 + CodeBuf.overflow]
		if t0 ~= 0 then
			ret
		end
		t0 = mem8[a0 + CodeBuf.in_cold]
		if t0 ~= 0 then
			a2 = mem64[a0 + CodeBuf.cold_ptr]
			t0:32 = mem32[a0 + CodeBuf.cold_len]
			t1:32 = mem32[a0 + CodeBuf.cold_cap]
			if a2 == 0 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			if t0 >u t1 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			t1 -= t0
			if t1 <u 2 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			a2 += t0
			mem16[a2] = a1
			t0 += 2
			mem32[a0 + CodeBuf.cold_len] = t0:32
		else
			a2 = mem64[a0 + CodeBuf.hot_ptr]
			t0:32 = mem32[a0 + CodeBuf.hot_len]
			t1:32 = mem32[a0 + CodeBuf.hot_cap]
			if a2 == 0 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			if t0 >u t1 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			t1 -= t0
			if t1 <u 2 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			a2 += t0
			mem16[a2] = a1
			t0 += 2
			mem32[a0 + CodeBuf.hot_len] = t0:32
		end
		ret
	end

write_u32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		if a0 == 0 then
			ret
		end
		t0 = mem8[a0 + CodeBuf.overflow]
		if t0 ~= 0 then
			ret
		end
		t0 = mem8[a0 + CodeBuf.in_cold]
		if t0 ~= 0 then
			a2 = mem64[a0 + CodeBuf.cold_ptr]
			t0:32 = mem32[a0 + CodeBuf.cold_len]
			t1:32 = mem32[a0 + CodeBuf.cold_cap]
			if a2 == 0 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			if t0 >u t1 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			t1 -= t0
			if t1 <u 4 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			a2 += t0
			mem32[a2] = a1:32
			t0 += 4
			mem32[a0 + CodeBuf.cold_len] = t0:32
		else
			a2 = mem64[a0 + CodeBuf.hot_ptr]
			t0:32 = mem32[a0 + CodeBuf.hot_len]
			t1:32 = mem32[a0 + CodeBuf.hot_cap]
			if a2 == 0 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			if t0 >u t1 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			t1 -= t0
			if t1 <u 4 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			a2 += t0
			mem32[a2] = a1:32
			t0 += 4
			mem32[a0 + CodeBuf.hot_len] = t0:32
		end
		ret
	end

write_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		if a0 == 0 then
			ret
		end
		t0 = mem8[a0 + CodeBuf.overflow]
		if t0 ~= 0 then
			ret
		end
		t0 = mem8[a0 + CodeBuf.in_cold]
		if t0 ~= 0 then
			a2 = mem64[a0 + CodeBuf.cold_ptr]
			t0:32 = mem32[a0 + CodeBuf.cold_len]
			t1:32 = mem32[a0 + CodeBuf.cold_cap]
			if a2 == 0 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			if t0 >u t1 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			t1 -= t0
			if t1 <u 8 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			a2 += t0
			mem64[a2] = a1
			t0 += 8
			mem32[a0 + CodeBuf.cold_len] = t0:32
		else
			a2 = mem64[a0 + CodeBuf.hot_ptr]
			t0:32 = mem32[a0 + CodeBuf.hot_len]
			t1:32 = mem32[a0 + CodeBuf.hot_cap]
			if a2 == 0 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			if t0 >u t1 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			t1 -= t0
			if t1 <u 8 then
				t0 = 1
				mem8[a0 + CodeBuf.overflow] = t0
				ret
			end
			a2 += t0
			mem64[a2] = a1
			t0 += 8
			mem32[a0 + CodeBuf.hot_len] = t0:32
		end
		ret
	end

cold_enter:
	do
		let a0 @ abi.arg0
		let res @ abi.ret0
		let t0 @ abi.t0

		if a0 == 0 then
			res = 0
			ret
		end
		t0 = 1
		mem8[a0 + CodeBuf.in_cold] = t0
		res:32 = mem32[a0 + CodeBuf.cold_len]
		ret
	end

cold_leave:
	do
		let a0 @ abi.arg0
		let t0 @ abi.t0

		if a0 == 0 then
			ret
		end
		t0 = 0
		mem8[a0 + CodeBuf.in_cold] = t0
		ret
	end

add_patch:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		if a0 == 0 then
			ret
		end
		t0 = mem8[a0 + CodeBuf.overflow]
		if t0 ~= 0 then
			ret
		end
		t0 = mem64[a0 + CodeBuf.patches]
		if t0 == 0 then
			t0 = 1
			mem8[a0 + CodeBuf.overflow] = t0
			ret
		end
		t0:32 = mem32[a0 + CodeBuf.patch_len]
		t1:32 = mem32[a0 + CodeBuf.patch_cap]
		if t0 >=u t1 then
			t0 = 1
			mem8[a0 + CodeBuf.overflow] = t0
			ret
		end
		t1 = t0
		t1 <<= 4
		t0 += 1
		mem32[a0 + CodeBuf.patch_len] = t0:32
		t0 = mem64[a0 + CodeBuf.patches]
		t1 += t0
		t0 = 0
		mem32[t1 + 0] = t0:32
		mem8[t1 + CodePatch.kind] = a1
		mem32[t1 + CodePatch.src_off] = a2:32
		mem32[t1 + CodePatch.dst_off] = a3:32
		mem32[t1 + 12] = t0:32
		ret
	end

patch_rel32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		if a0 == 0 then
			ret
		end
		t0 = mem8[a0 + CodeBuf.overflow]
		if t0 ~= 0 then
			ret
		end
		a1:32 = a1:32
		a2:32 = a2:32
		t0 = mem8[a0 + CodeBuf.in_cold]
		if t0 ~= 0 then
			a3 = mem64[a0 + CodeBuf.cold_ptr]
			t0:32 = mem32[a0 + CodeBuf.cold_len]
		else
			a3 = mem64[a0 + CodeBuf.hot_ptr]
			t0:32 = mem32[a0 + CodeBuf.hot_len]
		end
		if a3 == 0 then
			t0 = 1
			mem8[a0 + CodeBuf.overflow] = t0
			ret
		end
		if a1 >u t0 then
			t0 = 1
			mem8[a0 + CodeBuf.overflow] = t0
			ret
		end
		t0 -= a1
		if t0 <u 4 then
			t0 = 1
			mem8[a0 + CodeBuf.overflow] = t0
			ret
		end
		// rel = target_off - (patch_off + 4)
		t0 = a1
		t0 += 4
		t1 = a2
		t1 -= t0
		// Check signed 32-bit range: (rel + 0x80000000) <u 0x100000000
		a2 = t1
		movi @t0, 0x80000000
		a2 += t0
		movi @t0, 0x100000000
		if a2 >=u t0 then
			t0 = 1
			mem8[a0 + CodeBuf.overflow] = t0
			ret
		end
		a3 += a1
		mem32[a3] = t1:32
		ret
	end

patch_b26:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		if a0 == 0 then
			ret
		end
		t0 = mem8[a0 + CodeBuf.overflow]
		if t0 ~= 0 then
			ret
		end
		a1:32 = a1:32
		a2:32 = a2:32
		t0 = mem8[a0 + CodeBuf.in_cold]
		if t0 ~= 0 then
			a3 = mem64[a0 + CodeBuf.cold_ptr]
			t0:32 = mem32[a0 + CodeBuf.cold_len]
		else
			a3 = mem64[a0 + CodeBuf.hot_ptr]
			t0:32 = mem32[a0 + CodeBuf.hot_len]
		end
		if a3 == 0 then
			t0 = 1
			mem8[a0 + CodeBuf.overflow] = t0
			ret
		end
		if a1 >u t0 then
			t0 = 1
			mem8[a0 + CodeBuf.overflow] = t0
			ret
		end
		t0 -= a1
		if t0 <u 4 then
			t0 = 1
			mem8[a0 + CodeBuf.overflow] = t0
			ret
		end
		// insn_off and target_off must both be 4-byte aligned
		t0 = a1
		t0 |= a2
		t0 &= 3
		if t0 ~= 0 then
			t0 = 1
			mem8[a0 + CodeBuf.overflow] = t0
			ret
		end
		t1 = a2
		t1 -= a1
		t1 >>>= 2
		// Check signed 26-bit range: (imm26 + 0x02000000) <u 0x04000000
		a2 = t1
		movi @t0, 0x02000000
		a2 += t0
		movi @t0, 0x04000000
		if a2 >=u t0 then
			t0 = 1
			mem8[a0 + CodeBuf.overflow] = t0
			ret
		end
		a3 += a1
		t0:32 = mem32[a3]
		movi @a2, 0xFC000000
		t0 &= a2
		movi @a2, 0x03FFFFFF
		t1 &= a2
		t0 |= t1
		mem32[a3] = t0:32
		ret
	end

patch_b19:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		if a0 == 0 then
			ret
		end
		t0 = mem8[a0 + CodeBuf.overflow]
		if t0 ~= 0 then
			ret
		end
		a1:32 = a1:32
		a2:32 = a2:32
		t0 = mem8[a0 + CodeBuf.in_cold]
		if t0 ~= 0 then
			a3 = mem64[a0 + CodeBuf.cold_ptr]
			t0:32 = mem32[a0 + CodeBuf.cold_len]
		else
			a3 = mem64[a0 + CodeBuf.hot_ptr]
			t0:32 = mem32[a0 + CodeBuf.hot_len]
		end
		if a3 == 0 then
			t0 = 1
			mem8[a0 + CodeBuf.overflow] = t0
			ret
		end
		if a1 >u t0 then
			t0 = 1
			mem8[a0 + CodeBuf.overflow] = t0
			ret
		end
		t0 -= a1
		if t0 <u 4 then
			t0 = 1
			mem8[a0 + CodeBuf.overflow] = t0
			ret
		end
		// insn_off and target_off must both be 4-byte aligned
		t0 = a1
		t0 |= a2
		t0 &= 3
		if t0 ~= 0 then
			t0 = 1
			mem8[a0 + CodeBuf.overflow] = t0
			ret
		end
		t1 = a2
		t1 -= a1
		t1 >>>= 2
		// Check signed 19-bit range: (imm19 + 0x00040000) <u 0x00080000
		a2 = t1
		movi @t0, 0x00040000
		a2 += t0
		movi @t0, 0x00080000
		if a2 >=u t0 then
			t0 = 1
			mem8[a0 + CodeBuf.overflow] = t0
			ret
		end
		a3 += a1
		t0:32 = mem32[a3]
		movi @a2, 0xFF00001F
		t0 &= a2
		movi @a2, 0x0007FFFF
		t1 &= a2
		t1 <<= 5
		t0 |= t1
		mem32[a3] = t0:32
		ret
	end

finalize:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, res1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let buf_s @ abi.s0, hot_s @ abi.s1, hbase_s @ abi.s2, total_s @ abi.s3, pcur_s @ abi.s4

		if a0 == 0 then
			res = 0
			res1 = 0
			ret
		end
		t0 = mem8[a0 + CodeBuf.overflow]
		if t0 ~= 0 then
			res = 0
			res1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pend_v: u64), align 16
			buf_s = a0
			hot_s = mem64[buf_s + CodeBuf.hot_ptr]
			if hot_s == 0 then
				goto .fin_fail
			end
			hbase_s:32 = mem32[buf_s + CodeBuf.hot_len]
			t0:32 = mem32[buf_s + CodeBuf.cold_len]
			t1:32 = mem32[buf_s + CodeBuf.hot_cap]
			total_s = hbase_s
			total_s += t0
			if total_s >u t1 then
				goto .fin_fail
			end

			// Append cold section onto hot[hot_len ..] when non-empty
			if t0 ~= 0 then
				a1 = mem64[buf_s + CodeBuf.cold_ptr]
				if a1 == 0 then
					goto .fin_fail
				end
				a0 = hot_s
				a0 += hbase_s
				a2 = t0
				invoke mem.copy
			end

			// Resolve all cross-section CodePatch records
			t0:32 = mem32[buf_s + CodeBuf.patch_len]
			if t0 ~= 0 then
				pcur_s = mem64[buf_s + CodeBuf.patches]
				if pcur_s == 0 then
					goto .fin_fail
				end
				t0 <<= 4
				t1 = pcur_s
				t1 += t0
				mem64[stack + frame.pend_v] = t1

				.fin_patch_loop:
				t1 = mem64[stack + frame.pend_v]
				if pcur_s >=u t1 then
					goto .fin_patches_done
				end

				a0 = mem8[pcur_s + CodePatch.kind]
				a1:32 = mem32[pcur_s + CodePatch.src_off]
				a2:32 = mem32[pcur_s + CodePatch.dst_off]

				// Compute absolute (src, dst) offsets in merged hot buffer
				if a0 == PATCH_HOT_TO_COLD_REL32 then
					a2 += hbase_s
				elseif a0 == PATCH_HOT_TO_COLD_B26 then
					a2 += hbase_s
				elseif a0 == PATCH_HOT_TO_COLD_B19 then
					a2 += hbase_s
				elseif a0 == PATCH_COLD_TO_HOT_REL32 then
					a1 += hbase_s
				elseif a0 == PATCH_COLD_TO_HOT_B26 then
					a1 += hbase_s
				elseif a0 == PATCH_COLD_TO_HOT_B19 then
					a1 += hbase_s
				else
					goto .fin_fail
				end

				// Bounds check: abs_src + 4 <= total_s and abs_dst <= total_s
				if a1 >u total_s then
					goto .fin_fail
				end
				t0 = total_s
				t0 -= a1
				if t0 <u 4 then
					goto .fin_fail
				end
				if a2 >u total_s then
					goto .fin_fail
				end

				// Dispatch patch encoding
				if a0 == PATCH_HOT_TO_COLD_REL32 then
					goto .fin_do_rel32
				elseif a0 == PATCH_COLD_TO_HOT_REL32 then
					goto .fin_do_rel32
				elseif a0 == PATCH_HOT_TO_COLD_B26 then
					goto .fin_do_b26
				elseif a0 == PATCH_COLD_TO_HOT_B26 then
					goto .fin_do_b26
				else
					goto .fin_do_b19
				end

				.fin_do_rel32:
				t0 = a1
				t0 += 4
				t1 = a2
				t1 -= t0
				a3 = t1
				movi @t0, 0x80000000
				a3 += t0
				movi @t0, 0x100000000
				if a3 >=u t0 then
					goto .fin_fail
				end
				a3 = hot_s
				a3 += a1
				mem32[a3] = t1:32
				goto .fin_patch_next

				.fin_do_b26:
				t0 = a1
				t0 |= a2
				t0 &= 3
				if t0 ~= 0 then
					goto .fin_fail
				end
				t1 = a2
				t1 -= a1
				t1 >>>= 2
				a3 = t1
				movi @t0, 0x02000000
				a3 += t0
				movi @t0, 0x04000000
				if a3 >=u t0 then
					goto .fin_fail
				end
				a3 = hot_s
				a3 += a1
				t0:32 = mem32[a3]
				movi @a2, 0xFC000000
				t0 &= a2
				movi @a2, 0x03FFFFFF
				t1 &= a2
				t0 |= t1
				mem32[a3] = t0:32
				goto .fin_patch_next

				.fin_do_b19:
				t0 = a1
				t0 |= a2
				t0 &= 3
				if t0 ~= 0 then
					goto .fin_fail
				end
				t1 = a2
				t1 -= a1
				t1 >>>= 2
				a3 = t1
				movi @t0, 0x00040000
				a3 += t0
				movi @t0, 0x00080000
				if a3 >=u t0 then
					goto .fin_fail
				end
				a3 = hot_s
				a3 += a1
				t0:32 = mem32[a3]
				movi @a2, 0xFF00001F
				t0 &= a2
				movi @a2, 0x0007FFFF
				t1 &= a2
				t1 <<= 5
				t0 |= t1
				mem32[a3] = t0:32

				.fin_patch_next:
				pcur_s += CodePatch.SIZE
				goto .fin_patch_loop

				.fin_patches_done:
			end

			// Commit merged hot buffer and reset cold/patch cursors
			mem32[buf_s + CodeBuf.hot_len] = total_s:32
			t0 = 0
			mem32[buf_s + CodeBuf.cold_len] = t0:32
			mem32[buf_s + CodeBuf.patch_len] = t0:32
			mem8[buf_s + CodeBuf.in_cold] = t0
			res = total_s
			res1 = 1
			goto .fin_done

			.fin_fail:
			t0 = 1
			mem8[buf_s + CodeBuf.overflow] = t0
			res = 0
			res1 = 0

			.fin_done:
		end
		ret
	end

end
