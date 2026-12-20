// std/draw2d/motion.asm — Layer 1: Freestanding Pure-Integer Motion, Easing & Smooth-Scrolling
// Dependencies: none (100% freestanding, zero OS, zero heap, zero FP/SIMD, 0 bytes emitted on import)
// Portable 6-ABI (`sysv_x64`, `win64_x64`, `darwin_x64`, `aapcs64`, `win64_a64`, `darwin_a64`),
// pure integer (`--no-simd`), pin-safe (0 `abi.s5`/`r15`/`x28`, x18 untouched).
// Regions: text (0 bytes emitted on import)

module_version 1, 0, 0

// ---- Constants ----

Q16_ONE = 65536
Q8_ONE = 256

// Internal smooth-scroll tuning (matches the reference motion policy)
SCROLL_HALF_LIFE_MS = 45
SCROLL_SETTLE_Q8 = 64

// ---- Caller-Owned Structs ----

// Easing tween state (32 bytes, align 8)
struct Tween, layout=c
	start_q16:  u32 // hydro: u32
	target_q16: u32 // hydro: u32
	cur_q16:    u32 // hydro: u32
	active:     u32 // hydro: u32
	start_ns:   u64 // hydro: u64
	dur_ns:     u64 // hydro: u64
end

assert Tween.SIZE       == 32
assert Tween.ALIGN      == 8
assert Tween.start_q16  == 0
assert Tween.target_q16 == 4
assert Tween.cur_q16    == 8
assert Tween.active     == 12
assert Tween.start_ns   == 16
assert Tween.dur_ns     == 24

// Smooth scroll state in Q24.8 fixed-point units (32 bytes, align 8)
struct SmoothScroller, layout=c
	pos_q8:    i32 // hydro: i32
	target_q8: i32 // hydro: i32
	min_q8:    i32 // hydro: i32
	max_q8:    i32 // hydro: i32
	vel_q8:    i32 // hydro: i32
	active:    u32 // hydro: u32
	last_ns:   u64 // hydro: u64
end

assert SmoothScroller.SIZE      == 32
assert SmoothScroller.ALIGN     == 8
assert SmoothScroller.pos_q8    == 0
assert SmoothScroller.target_q8 == 4
assert SmoothScroller.min_q8    == 8
assert SmoothScroller.max_q8    == 12
assert SmoothScroller.vel_q8    == 16
assert SmoothScroller.active    == 20
assert SmoothScroller.last_ns   == 24

// Stateless scrollbar geometry specification (24 bytes, align 4)
struct ScrollbarSpec, layout=c
	track_len:    i32 // hydro: i32
	viewport_len: i32 // hydro: i32
	content_len:  i32 // hydro: i32
	scroll_pos:   i32 // hydro: i32
	min_thumb:    i32 // hydro: i32
	_pad0:        i32 // hydro: i32
end

assert ScrollbarSpec.SIZE         == 24
assert ScrollbarSpec.ALIGN        == 4
assert ScrollbarSpec.track_len    == 0
assert ScrollbarSpec.viewport_len == 4
assert ScrollbarSpec.content_len  == 8
assert ScrollbarSpec.scroll_pos   == 12
assert ScrollbarSpec.min_thumb    == 16
assert ScrollbarSpec._pad0        == 20

// ---- Public Routine Contracts ----

// hydro: function ease_out_cubic(t_q16: u32): u32
contract ease_out_cubic
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function ease_in_out_cubic(t_q16: u32): u32
contract ease_in_out_cubic
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function ease_out_quad(t_q16: u32): u32
contract ease_out_quad
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function progress_q16(elapsed_ns: u64, duration_ns: u64): u32
contract progress_q16
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function lerp_i32(start: i32, end_val: i32, t_q16: u32): i32
contract lerp_i32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function lerp_u32(start: u32, end_val: u32, t_q16: u32): u32
contract lerp_u32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function step_toward_q16(cur: i32, target: i32, dt_ms: u32, half_life_ms: u32): i32
contract step_toward_q16
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function tween_init(tw: *Tween, initial_q16: u32)
contract tween_init
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function tween_set(tw: *Tween, target_q16: u32, dur_ns: u64, now_ns: u64)
contract tween_set
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function tween_snap(tw: *Tween)
contract tween_snap
	inputs    abi.arg0
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function tween_step(tw: *Tween, now_ns: u64): u32
contract tween_step
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function tween_alpha_u8(tw: *const Tween): u32
contract tween_alpha_u8
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function scroller_init(s: *SmoothScroller, min_q8: i32, max_q8: i32)
contract scroller_init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function scroller_set_bounds(s: *SmoothScroller, min_q8: i32, max_q8: i32)
contract scroller_set_bounds
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function scroller_impulse(s: *SmoothScroller, delta_q8: i32, now_ns: u64, reduce_motion: u32): u32
contract scroller_impulse
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function scroller_jump(s: *SmoothScroller, pos_q8: i32)
contract scroller_jump
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function scroller_step(s: *SmoothScroller, now_ns: u64): u32
contract scroller_step
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// hydro: function scrollbar_thumb(spec: *const ScrollbarSpec): (i32, i32)
contract scrollbar_thumb
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// ---- Executable Code ----

region text, align=16

// ease_out_cubic(t_q16: u32) -> eased_q16: u32 (0..65536)
ease_out_cubic:
	do
		let t @ abi.arg0
		let res @ abi.ret0
		let inv @ abi.t0, inv2 @ abi.t1

		t:32 := t:32
		movi @inv, Q16_ONE
		if t >=u inv then
			res := inv
			ret
		end

		inv -= t
		inv2 := inv
		inv2 *= inv
		inv2 >>= 16
		inv2 *= inv
		inv2 >>= 16

		movi @res, Q16_ONE
		res -= inv2
		ret
	end

// ease_in_out_cubic(t_q16: u32) -> eased_q16: u32 (0..65536)
ease_in_out_cubic:
	do
		let t @ abi.arg0
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		t:32 := t:32
		movi @t0, Q16_ONE
		if t >=u t0 then
			res := t0
			ret
		end

		movi @t1, 32768
		if t <u t1 then
			// 4 * t^3 in Q16.16 = (((t * t) >> 16) * t) >> 14
			t0 := t
			t0 *= t
			t0 >>= 16
			t0 *= t
			t0 >>= 14
			res := t0
			ret
		end

		// inv = 65536 - t; return 65536 - ((((inv * inv) >> 16) * inv) >> 14)
		t0 -= t
		t1 := t0
		t1 *= t0
		t1 >>= 16
		t1 *= t0
		t1 >>= 14
		movi @res, Q16_ONE
		res -= t1
		ret
	end

// ease_out_quad(t_q16: u32) -> eased_q16: u32 (0..65536)
ease_out_quad:
	do
		let t @ abi.arg0
		let res @ abi.ret0
		let inv @ abi.t0, inv2 @ abi.t1

		t:32 := t:32
		movi @inv, Q16_ONE
		if t >=u inv then
			res := inv
			ret
		end

		inv -= t
		inv2 := inv
		inv2 *= inv
		inv2 >>= 16

		movi @res, Q16_ONE
		res -= inv2
		ret
	end

// progress_q16(elapsed_ns: u64, duration_ns: u64) -> t_q16: u32 (0..65536)
progress_q16:
	do
		let elapsed @ abi.arg0, dur @ abi.arg1
		let counter @ abi.arg2, diff @ abi.arg3
		let res @ abi.ret0
		let rem @ abi.t0, q @ abi.t1

		if dur == 0 then
			movi @res, Q16_ONE
			ret
		end
		if elapsed >=u dur then
			movi @res, Q16_ONE
			ret
		end
		if elapsed == 0 then
			res = 0
			ret
		end

		// Exact 16-bit fractional long division without 64-bit overflow:
		// rem starts as elapsed < dur; each step emits one Q16.16 quotient
		// bit via 2*rem >= dur <=> rem >= dur - rem.
		rem := elapsed
		q = 0
		counter = 16
		while counter ~= 0 do
			diff := dur
			diff -= rem
			q <<= 1
			if rem >=u diff then
				rem -= diff
				q += 1
			else
				rem += rem
			end
			counter -= 1
		end
		res := q
		ret
	end

// lerp_i32(start: i32, end_val: i32, t_q16: u32) -> value: i32
lerp_i32:
	do
		let start_v @ abi.arg0, end_v @ abi.arg1, t @ abi.arg2
		let res @ abi.ret0
		let lim @ abi.t0

		start_v = sext32(start_v)
		end_v = sext32(end_v)
		t:32 := t:32

		movi @lim, Q16_ONE
		if t >u lim then
			t := lim
		end

		end_v -= start_v
		end_v *= t
		end_v >>>= 16
		res := start_v
		res += end_v
		ret
	end

// lerp_u32(start: u32, end_val: u32, t_q16: u32) -> value: u32
lerp_u32:
	do
		let start_v @ abi.arg0, end_v @ abi.arg1, t @ abi.arg2
		let res @ abi.ret0
		let lim @ abi.t0

		start_v:32 := start_v:32
		end_v:32 := end_v:32
		t:32 := t:32

		movi @lim, Q16_ONE
		if t >u lim then
			t := lim
		end

		end_v -= start_v
		end_v *= t
		end_v >>>= 16
		res := start_v
		res += end_v
		res:32 := res:32
		ret
	end

// step_toward_q16(cur: i32, target: i32, dt_ms: u32, half_life_ms: u32) -> next: i32
// Frame-rate-independent exponential approach using pure-integer Q16.16 2^(-x).
step_toward_q16:
	do
		let cur_in @ abi.arg0, tgt_in @ abi.arg1, dt_in @ abi.arg2, hl_in @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			let cur_r @ abi.s0, tgt_r @ abi.s1, f @ abi.s2, n @ abi.s3, dec @ abi.s4

			cur_r = sext32(cur_in)
			tgt_r = sext32(tgt_in)
			if cur_r == tgt_r then
				res := tgt_r
				goto .done
			end

			t0:32 := dt_in:32
			t1:32 := hl_in:32

			if t1 == 0 then
				res := tgt_r
				goto .done
			end
			if t0 == 0 then
				res := cur_r
				goto .done
			end

			// If dt_ms >= half_life_ms * 12, decay < 2^-12 -> snap to target
			f := t1
			n = 12
			f *= n
			if t0 >=u f then
				res := tgt_r
				goto .done
			end

			// x_q16 = (dt_ms << 16) / half_life_ms
			f := t0
			f <<= 16
			if_arch aarch64
				udiv @f, @f, @t1
			elseif_arch x86_64
				mov rax, @f
				xor edx, edx
				div @t1
				mov @f, rax
			end

			// Split x_q16 into integer part n and fractional f (Q16.16)
			n := f
			n >>= 16
			f &= 0xFFFF

			// Degree-3 Taylor for 2^(-f) in Q16.16:
			//   decay = 65536 - ((f*45426)>>16) + ((f2*15743)>>16) - ((f3*3638)>>16)
			dec := f
			dec *= f
			dec >>= 16           // f2
			cur_in := dec
			cur_in *= f
			cur_in >>= 16        // f3

			movi @t1, 45426
			t0 := f
			t0 *= t1
			t0 >>= 16            // term1

			movi @t1, 15743
			f := dec
			f *= t1
			f >>= 16             // term2 (f2 * 15743)

			movi @t1, 3638
			cur_in *= t1
			cur_in >>= 16        // term3

			movi @dec, Q16_ONE
			dec -= t0
			dec += f
			dec -= cur_in

			// decay_q16 = decay >> n
			if_arch aarch64
				lsr @dec, @dec, @n
			elseif_arch x86_64
				mov rcx, @n
				shr @dec, cl
			end

			// alpha_q16 = 65536 - decay_q16
			movi @t0, Q16_ONE
			t0 -= dec

			// delta = ((target - cur) * alpha_q16) >>> 16; ensure at least +/-1 progress
			t1 := tgt_r
			t1 -= cur_r
			hl_in := t1
			hl_in *= t0
			hl_in >>>= 16
			if hl_in == 0 then
				if t1 >s 0 then
					hl_in = 1
				else
					hl_in = -1
				end
			end

			cur_r += hl_in
			res := cur_r
			.done:
		end
		ret
	end

// tween_init(tw: *Tween, initial_q16: u32)
tween_init:
	do
		let tw @ abi.arg0, init_v @ abi.arg1
		let t0 @ abi.t0

		if tw == 0 then
			ret
		end
		init_v:32 := init_v:32
		movi @t0, Q16_ONE
		if init_v >u t0 then
			init_v := t0
		end

		mem32[tw + Tween.start_q16] = init_v:32
		mem32[tw + Tween.target_q16] = init_v:32
		mem32[tw + Tween.cur_q16] = init_v:32
		t0 = 0
		mem32[tw + Tween.active] = t0:32
		mem64[tw + Tween.start_ns] = t0
		mem64[tw + Tween.dur_ns] = t0
		ret
	end

// tween_set(tw: *Tween, target_q16: u32, dur_ns: u64, now_ns: u64)
tween_set:
	do
		let tw @ abi.arg0, tgt @ abi.arg1, dur @ abi.arg2, now_ns @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		if tw == 0 then
			ret
		end
		tgt:32 := tgt:32
		movi @t0, Q16_ONE
		if tgt >u t0 then
			tgt := t0
		end

		t1:32 = mem32[tw + Tween.cur_q16]
		if t1 >u t0 then
			t1 := t0
		end

		if dur == 0 then
			goto .snap
		end
		if t1 == tgt then
			goto .snap
		end

		mem32[tw + Tween.start_q16] = t1:32
		mem32[tw + Tween.target_q16] = tgt:32
		mem32[tw + Tween.cur_q16] = t1:32
		mem64[tw + Tween.start_ns] = now_ns
		mem64[tw + Tween.dur_ns] = dur
		t0 = 1
		mem32[tw + Tween.active] = t0:32
		ret

		.snap:
		mem32[tw + Tween.start_q16] = tgt:32
		mem32[tw + Tween.target_q16] = tgt:32
		mem32[tw + Tween.cur_q16] = tgt:32
		t0 = 0
		mem32[tw + Tween.active] = t0:32
		mem64[tw + Tween.start_ns] = t0
		mem64[tw + Tween.dur_ns] = t0
		ret
	end

// tween_snap(tw: *Tween)
tween_snap:
	do
		let tw @ abi.arg0
		let t0 @ abi.t0

		if tw == 0 then
			ret
		end
		t0:32 = mem32[tw + Tween.target_q16]
		mem32[tw + Tween.start_q16] = t0:32
		mem32[tw + Tween.cur_q16] = t0:32
		t0 = 0
		mem32[tw + Tween.active] = t0:32
		mem64[tw + Tween.start_ns] = t0
		mem64[tw + Tween.dur_ns] = t0
		ret
	end

// tween_step(tw: *Tween, now_ns: u64) -> active: u32 (1 still active, 0 settled)
tween_step:
	do
		let tw_in @ abi.arg0, now_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		if tw_in == 0 then
			res = 0
			ret
		end
		t0:32 = mem32[tw_in + Tween.active]
		if t0 == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, align 16
			let tw @ abi.s0, dur @ abi.s1

			tw := tw_in
			dur = mem64[tw + Tween.dur_ns]
			if dur == 0 then
				goto .finish
			end

			t0 = mem64[tw + Tween.start_ns]
			if now_in >u t0 then
				a0 := now_in
				a0 -= t0
			else
				a0 = 0
			end
			a1 := dur
			if a0 >=u a1 then
				goto .finish
			end

			invoke progress_q16
			a0 := res
			invoke ease_out_cubic
			a2 := res
			a0:32 = mem32[tw + Tween.start_q16]
			a1:32 = mem32[tw + Tween.target_q16]
			invoke lerp_u32
			mem32[tw + Tween.cur_q16] = res:32
			res = 1
			goto .done

			.finish:
			t1:32 = mem32[tw + Tween.target_q16]
			mem32[tw + Tween.cur_q16] = t1:32
			mem32[tw + Tween.start_q16] = t1:32
			t0 = 0
			mem32[tw + Tween.active] = t0:32
			mem64[tw + Tween.start_ns] = t0
			mem64[tw + Tween.dur_ns] = t0
			res = 0
			.done:
		end
		ret
	end

// tween_alpha_u8(tw: *const Tween) -> alpha_u8: u32
tween_alpha_u8:
	do
		let tw @ abi.arg0
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		if tw == 0 then
			res = 0
			ret
		end
		res:32 = mem32[tw + Tween.cur_q16]
		t0 = 255
		res *= t0
		t1 = 32768
		res += t1
		res >>= 16
		if res >u 255 then
			res = 255
		end
		ret
	end

// scroller_init(s: *SmoothScroller, min_q8: i32, max_q8: i32)
scroller_init:
	do
		let s @ abi.arg0, min_v @ abi.arg1, max_v @ abi.arg2
		let zero @ abi.t0

		if s == 0 then
			ret
		end
		min_v = sext32(min_v)
		max_v = sext32(max_v)
		if max_v <s min_v then
			max_v := min_v
		end

		mem32[s + SmoothScroller.pos_q8] = min_v:32
		mem32[s + SmoothScroller.target_q8] = min_v:32
		mem32[s + SmoothScroller.min_q8] = min_v:32
		mem32[s + SmoothScroller.max_q8] = max_v:32
		zero = 0
		mem32[s + SmoothScroller.vel_q8] = zero:32
		mem32[s + SmoothScroller.active] = zero:32
		mem64[s + SmoothScroller.last_ns] = zero
		ret
	end

// scroller_set_bounds(s: *SmoothScroller, min_q8: i32, max_q8: i32)
scroller_set_bounds:
	do
		let s @ abi.arg0, min_v @ abi.arg1, max_v @ abi.arg2
		let pos @ abi.t0, tgt @ abi.t1

		if s == 0 then
			ret
		end
		min_v = sext32(min_v)
		max_v = sext32(max_v)
		if max_v <s min_v then
			max_v := min_v
		end

		mem32[s + SmoothScroller.min_q8] = min_v:32
		mem32[s + SmoothScroller.max_q8] = max_v:32

		pos:32 = mem32[s + SmoothScroller.pos_q8]
		pos = sext32(pos)
		if pos <s min_v then
			pos := min_v
		elseif pos >s max_v then
			pos := max_v
		end
		mem32[s + SmoothScroller.pos_q8] = pos:32

		tgt:32 = mem32[s + SmoothScroller.target_q8]
		tgt = sext32(tgt)
		if tgt <s min_v then
			tgt := min_v
		elseif tgt >s max_v then
			tgt := max_v
		end
		mem32[s + SmoothScroller.target_q8] = tgt:32

		min_v = 0
		mem32[s + SmoothScroller.vel_q8] = min_v:32
		if pos == tgt then
			mem32[s + SmoothScroller.active] = min_v:32
		end
		ret
	end

// scroller_impulse(s: *SmoothScroller, delta_q8: i32, now_ns: u64, reduce_motion: u32) -> active: u32
scroller_impulse:
	do
		let s @ abi.arg0, delta @ abi.arg1, now_ns @ abi.arg2, reduce @ abi.arg3
		let res @ abi.ret0
		let tgt @ abi.t0, tmp @ abi.t1

		if s == 0 then
			res = 0
			ret
		end

		delta = sext32(delta)
		reduce:32 := reduce:32

		tgt:32 = mem32[s + SmoothScroller.target_q8]
		tgt = sext32(tgt)
		tgt += delta

		tmp:32 = mem32[s + SmoothScroller.min_q8]
		tmp = sext32(tmp)
		if tgt <s tmp then
			tgt := tmp
		end

		tmp:32 = mem32[s + SmoothScroller.max_q8]
		tmp = sext32(tmp)
		if tgt >s tmp then
			tgt := tmp
		end

		mem32[s + SmoothScroller.target_q8] = tgt:32

		if reduce ~= 0 then
			mem32[s + SmoothScroller.pos_q8] = tgt:32
			tmp = 0
			mem32[s + SmoothScroller.vel_q8] = tmp:32
			mem32[s + SmoothScroller.active] = tmp:32
			res = 0
			ret
		end

		tmp:32 = mem32[s + SmoothScroller.active]
		if tmp == 0 then
			mem64[s + SmoothScroller.last_ns] = now_ns
		end

		tmp:32 = mem32[s + SmoothScroller.pos_q8]
		tmp = sext32(tmp)
		if tmp ~= tgt then
			tmp = 1
			mem32[s + SmoothScroller.active] = tmp:32
			res := tmp
		else
			tmp = 0
			mem32[s + SmoothScroller.active] = tmp:32
			mem32[s + SmoothScroller.vel_q8] = tmp:32
			res = 0
		end
		ret
	end

// scroller_jump(s: *SmoothScroller, pos_q8: i32)
scroller_jump:
	do
		let s @ abi.arg0, pos @ abi.arg1
		let lo @ abi.t0, hi @ abi.t1

		if s == 0 then
			ret
		end

		pos = sext32(pos)
		lo:32 = mem32[s + SmoothScroller.min_q8]
		lo = sext32(lo)
		if pos <s lo then
			pos := lo
		end

		hi:32 = mem32[s + SmoothScroller.max_q8]
		hi = sext32(hi)
		if pos >s hi then
			pos := hi
		end

		mem32[s + SmoothScroller.pos_q8] = pos:32
		mem32[s + SmoothScroller.target_q8] = pos:32
		lo = 0
		mem32[s + SmoothScroller.vel_q8] = lo:32
		mem32[s + SmoothScroller.active] = lo:32
		ret
	end

// scroller_step(s: *SmoothScroller, now_ns: u64) -> active: u32 (1 still moving, 0 settled)
scroller_step:
	do
		let s_in @ abi.arg0, now_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		if s_in == 0 then
			res = 0
			ret
		end
		t0:32 = mem32[s_in + SmoothScroller.active]
		if t0 == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let s @ abi.s0, tgt @ abi.s1, old_pos @ abi.s2

			s := s_in
			old_pos:32 = mem32[s + SmoothScroller.pos_q8]
			old_pos = sext32(old_pos)

			t0 = mem64[s + SmoothScroller.last_ns]
			mem64[s + SmoothScroller.last_ns] = now_in

			// Frame time in ms clamped to [1, 100]; 16 ms on first step
			if t0 == 0 then
				a2 = 16
			elseif now_in >u t0 then
				a0 := now_in
				a0 -= t0
				movi @t1, 1000000
				if_arch aarch64
					udiv @a2, @a0, @t1
				elseif_arch x86_64
					mov rax, @a0
					xor edx, edx
					div @t1
					mov @a2, rax
				end
				if a2 <u 1 then
					a2 = 1
				elseif a2 >u 100 then
					a2 = 100
				end
			else
				a2 = 1
			end

			tgt:32 = mem32[s + SmoothScroller.target_q8]
			tgt = sext32(tgt)

			a0:32 = mem32[s + SmoothScroller.pos_q8]
			a1 := tgt
			a3 = SCROLL_HALF_LIFE_MS
			invoke step_toward_q16

			// Strictly clamp the new position within [min_q8, max_q8]
			t1 := res
			t0:32 = mem32[s + SmoothScroller.min_q8]
			t0 = sext32(t0)
			if t1 <s t0 then
				t1 := t0
			end
			t0:32 = mem32[s + SmoothScroller.max_q8]
			t0 = sext32(t0)
			if t1 >s t0 then
				t1 := t0
			end

			// Velocity = displacement this frame
			t0 := t1
			t0 -= old_pos

			// Snap to target within SCROLL_SETTLE_Q8 so idle CPU settles to 0
			a2 := t1
			a2 -= tgt
			if a2 <s 0 then
				a2 = -a2
			end
			if a2 <=u SCROLL_SETTLE_Q8 then
				mem32[s + SmoothScroller.pos_q8] = tgt:32
				t0 = 0
				mem32[s + SmoothScroller.vel_q8] = t0:32
				mem32[s + SmoothScroller.active] = t0:32
				res = 0
			else
				mem32[s + SmoothScroller.pos_q8] = t1:32
				mem32[s + SmoothScroller.vel_q8] = t0:32
				t0 = 1
				mem32[s + SmoothScroller.active] = t0:32
				res = 1
			end
		end
		ret
	end

// scrollbar_thumb(spec: *const ScrollbarSpec) -> (thumb_pos: i32, thumb_len: i32)
scrollbar_thumb:
	do
		let spec @ abi.arg0
		let res0 @ abi.ret0, res1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		if spec == 0 then
			res0 = 0
			res1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			let track_len @ abi.s0, vp @ abi.s1, ct @ abi.s2, thumb_len @ abi.s3, travel @ abi.s4

			track_len:32 = mem32[spec + ScrollbarSpec.track_len]
			track_len = sext32(track_len)
			vp:32 = mem32[spec + ScrollbarSpec.viewport_len]
			vp = sext32(vp)
			ct:32 = mem32[spec + ScrollbarSpec.content_len]
			ct = sext32(ct)

			if track_len <=s 0 then
				res0 = 0
				res1 = 0
				goto .done
			end
			if vp <=s 0 then
				res0 = 0
				res1 = 0
				goto .done
			end
			if ct <=s vp then
				res0 = 0
				res1 = 0
				goto .done
			end

			// thumb_len = clamp((track_len * viewport_len) / content_len, min_thumb, track_len)
			t0 := track_len
			t0 *= vp
			if_arch aarch64
				udiv @thumb_len, @t0, @ct
			elseif_arch x86_64
				mov rax, @t0
				xor edx, edx
				div @ct
				mov @thumb_len, rax
			end

			t0:32 = mem32[spec + ScrollbarSpec.min_thumb]
			t0 = sext32(t0)
			if t0 >s 0 then
				if thumb_len <s t0 then
					thumb_len := t0
				end
			end
			if thumb_len >s track_len then
				thumb_len := track_len
			end
			if thumb_len <s 0 then
				thumb_len = 0
			end

			travel := track_len
			travel -= thumb_len

			// max_scroll = content_len - viewport_len (> 0 here)
			ct -= vp

			t1:32 = mem32[spec + ScrollbarSpec.scroll_pos]
			t1 = sext32(t1)
			if t1 <s 0 then
				t1 = 0
			elseif t1 >s ct then
				t1 := ct
			end

			res0 = 0
			if travel >s 0 then
				t0 := t1
				t0 *= travel
				if_arch aarch64
					udiv @t0, @t0, @ct
				elseif_arch x86_64
					mov rax, @t0
					xor edx, edx
					div @ct
					mov @t0, rax
				end
				res0 := t0
			end
			res1 := thumb_len
			.done:
		end
		ret
	end

end
