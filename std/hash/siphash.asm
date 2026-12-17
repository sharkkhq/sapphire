// std/hash/siphash.asm — Layer 1: SipHash-2-4, SipHash-1-3 & HalfSipHash-2-4
// Exact Aumasson & Bernstein specification (64-bit SipHash, 32-bit HalfSipHash)
// Dependencies: none (genuinely freestanding, zero global mutable state)
// Regions: text

module_version 1, 0, 0

SIP_INIT0 = 0x736f6d6570736575
SIP_INIT1 = 0x646f72616e646f6d
SIP_INIT2 = 0x6c7967656e657261
SIP_INIT3 = 0x7465646279746573

HSIP_INIT2 = 0x6c796765
HSIP_INIT3 = 0x74656462

contract _siphash_cd
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

// hydro: function siphash24(key16: *const u8, src: *const u8, len: usize): u64
contract siphash24
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

// hydro: function siphash13(key16: *const u8, src: *const u8, len: usize): u64
contract siphash13
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

// hydro: function halfsiphash24(key8: *const u8, src: *const u8, len: usize): u32
contract halfsiphash24
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

region text, align=16

_siphash_cd:
	do
		let in_key @ abi.arg0, in_src @ abi.arg1, rem @ abi.arg2, cd_pack @ abi.arg3
		let msg @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1
		let va @ abi.s0, vb @ abi.s1, vc @ abi.s2, vd @ abi.s3, cur @ abi.s4
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(c_rds: u64, d_rds: u64, b_val: u64), align 16
			cur = in_src
			t0 = cd_pack
			t0 &= 0xff
			mem64[stack + frame.c_rds] = t0
			t0 = cd_pack
			t0 >>= 8
			mem64[stack + frame.d_rds] = t0
			t0 = rem
			t0 <<= 56
			mem64[stack + frame.b_val] = t0

			t0 = mem64[in_key]
			t1 = mem64[in_key + 8]
			movi @va, SIP_INIT0
			va ~= t0
			movi @vb, SIP_INIT1
			vb ~= t1
			movi @vc, SIP_INIT2
			vc ~= t0
			movi @vd, SIP_INIT3
			vd ~= t1

			while rem >=u 8 do
				msg = mem64[cur]
				vd ~= msg
				t0 = mem64[stack + frame.c_rds]
				repeat
					va += vb
					vb = rol64(vb, 13)
					vb ~= va
					va = rol64(va, 32)
					vc += vd
					vd = rol64(vd, 16)
					vd ~= vc
					va += vd
					vd = rol64(vd, 21)
					vd ~= va
					vc += vb
					vb = rol64(vb, 17)
					vb ~= vc
					vc = rol64(vc, 32)
					t0 -= 1
				until t0 == 0
				va ~= msg
				cur += 8
				rem -= 8
			end

			msg = mem64[stack + frame.b_val]
			if rem ~= 0 then
				t1 = 0
				t0 = rem
				repeat
					t0 -= 1
					rem = mem8[cur + t0]
					t1 <<= 8
					t1 |= rem
				until t0 == 0
				msg |= t1
			end

			vd ~= msg
			t0 = mem64[stack + frame.c_rds]
			repeat
				va += vb
				vb = rol64(vb, 13)
				vb ~= va
				va = rol64(va, 32)
				vc += vd
				vd = rol64(vd, 16)
				vd ~= vc
				va += vd
				vd = rol64(vd, 21)
				vd ~= va
				vc += vb
				vb = rol64(vb, 17)
				vb ~= vc
				vc = rol64(vc, 32)
				t0 -= 1
			until t0 == 0
			va ~= msg

			vc ~= 0xff
			t0 = mem64[stack + frame.d_rds]
			repeat
				va += vb
				vb = rol64(vb, 13)
				vb ~= va
				va = rol64(va, 32)
				vc += vd
				vd = rol64(vd, 16)
				vd ~= vc
				va += vd
				vd = rol64(vd, 21)
				vd ~= va
				vc += vb
				vb = rol64(vb, 17)
				vb ~= vc
				vc = rol64(vc, 32)
				t0 -= 1
			until t0 == 0

			rv = va
			rv ~= vb
			rv ~= vc
			rv ~= vd
		end
		ret
	end

siphash24:
	do
		let cd @ abi.arg3
		cd = 0x0402
		tail_invoke _siphash_cd
	end

siphash13:
	do
		let cd @ abi.arg3
		cd = 0x0301
		tail_invoke _siphash_cd
	end

halfsiphash24:
	do
		let in_key @ abi.arg0, in_src @ abi.arg1, rem @ abi.arg2
		let msg @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1
		let va @ abi.s0, vb @ abi.s1, vc @ abi.s2, vd @ abi.s3, cur @ abi.s4
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(b_val: u64), align 16
			cur = in_src
			t0:32 = rem:32
			t0:32 <<= 24
			mem64[stack + frame.b_val] = t0

			t0 = mem32[in_key]
			t1 = mem32[in_key + 4]
			va:32 = t0:32
			vb:32 = t1:32
			movi @vc, HSIP_INIT2
			vc:32 ~= t0:32
			movi @vd, HSIP_INIT3
			vd:32 ~= t1:32

			while rem >=u 4 do
				msg = mem32[cur]
				vd:32 ~= msg:32
				t0 = 2
				repeat
					va:32 += vb:32
					vb = rol32(vb, 5)
					vb:32 ~= va:32
					va = rol32(va, 16)
					vc:32 += vd:32
					vd = rol32(vd, 8)
					vd:32 ~= vc:32
					va:32 += vd:32
					vd = rol32(vd, 7)
					vd:32 ~= va:32
					vc:32 += vb:32
					vb = rol32(vb, 13)
					vb:32 ~= vc:32
					vc = rol32(vc, 16)
					t0 -= 1
				until t0 == 0
				va:32 ~= msg:32
				cur += 4
				rem -= 4
			end

			msg = mem64[stack + frame.b_val]
			if rem ~= 0 then
				t1:32 = 0
				t0 = rem
				repeat
					t0 -= 1
					rem = mem8[cur + t0]
					t1:32 <<= 8
					t1:32 |= rem:32
				until t0 == 0
				msg:32 |= t1:32
			end

			vd:32 ~= msg:32
			t0 = 2
			repeat
				va:32 += vb:32
				vb = rol32(vb, 5)
				vb:32 ~= va:32
				va = rol32(va, 16)
				vc:32 += vd:32
				vd = rol32(vd, 8)
				vd:32 ~= vc:32
				va:32 += vd:32
				vd = rol32(vd, 7)
				vd:32 ~= va:32
				vc:32 += vb:32
				vb = rol32(vb, 13)
				vb:32 ~= vc:32
				vc = rol32(vc, 16)
				t0 -= 1
			until t0 == 0
			va:32 ~= msg:32

			vc:32 ~= 0xff
			t0 = 4
			repeat
				va:32 += vb:32
				vb = rol32(vb, 5)
				vb:32 ~= va:32
				va = rol32(va, 16)
				vc:32 += vd:32
				vd = rol32(vd, 8)
				vd:32 ~= vc:32
				va:32 += vd:32
				vd = rol32(vd, 7)
				vd:32 ~= va:32
				vc:32 += vb:32
				vb = rol32(vb, 13)
				vb:32 ~= vc:32
				vc = rol32(vc, 16)
				t0 -= 1
			until t0 == 0

			rv:32 = vb:32
			rv:32 ~= vd:32
		end
		ret
	end

end
