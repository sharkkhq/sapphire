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

// hydro: function siphash13_keyed(k0: u64, k1: u64, src: *const u8, len: usize): u64
contract siphash13_keyed
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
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

siphash13_keyed:
	if_abi win64_x64
		mov r10, r8
		mov r11, r9
		mov rax, SIP_INIT2
		mov r8, rcx
		xor r8, rax
		mov rax, SIP_INIT3
		mov r9, rdx
		xor r9, rax
		mov rax, SIP_INIT1
		xor rdx, rax
		mov rax, SIP_INIT0
		xor rax, rcx
		mov rcx, r11
		shl rcx, 56

	.shw_block:
		cmp r11, 8
		jb .shw_tail
		xor r9, qword [r10]
		add rax, rdx
		rol rdx, 13
		xor rdx, rax
		rol rax, 32
		add r8, r9
		rol r9, 16
		xor r9, r8
		add rax, r9
		rol r9, 21
		xor r9, rax
		add r8, rdx
		rol rdx, 17
		xor rdx, r8
		rol r8, 32
		xor rax, qword [r10]
		add r10, 8
		sub r11, 8
		jmp .shw_block

	.shw_tail:
		cmp r11, 4
		jb .shw_lt4
		je .shw_t4
		cmp r11, 6
		jb .shw_t5
		je .shw_t6
		mov r11d, dword [r10]
		or rcx, r11
		movzx r11d, word [r10 + 4]
		shl r11, 32
		or rcx, r11
		movzx r11d, byte [r10 + 6]
		shl r11, 48
		or rcx, r11
		jmp .shw_tdone
	.shw_t6:
		mov r11d, dword [r10]
		or rcx, r11
		movzx r11d, word [r10 + 4]
		shl r11, 32
		or rcx, r11
		jmp .shw_tdone
	.shw_t5:
		mov r11d, dword [r10]
		or rcx, r11
		movzx r11d, byte [r10 + 4]
		shl r11, 32
		or rcx, r11
		jmp .shw_tdone
	.shw_t4:
		mov r11d, dword [r10]
		or rcx, r11
		jmp .shw_tdone
	.shw_lt4:
		test r11, r11
		je .shw_tdone
		cmp r11, 2
		jb .shw_t1
		je .shw_t2
		movzx r11d, word [r10]
		or rcx, r11
		movzx r11d, byte [r10 + 2]
		shl r11, 16
		or rcx, r11
		jmp .shw_tdone
	.shw_t2:
		movzx r11d, word [r10]
		or rcx, r11
		jmp .shw_tdone
	.shw_t1:
		movzx r11d, byte [r10]
		or rcx, r11

	.shw_tdone:
		xor r9, rcx
		add rax, rdx
		rol rdx, 13
		xor rdx, rax
		rol rax, 32
		add r8, r9
		rol r9, 16
		xor r9, r8
		add rax, r9
		rol r9, 21
		xor r9, rax
		add r8, rdx
		rol rdx, 17
		xor rdx, r8
		rol r8, 32
		xor rax, rcx

		xor r8, 0xFF
		add rax, rdx
		rol rdx, 13
		xor rdx, rax
		rol rax, 32
		add r8, r9
		rol r9, 16
		xor r9, r8
		add rax, r9
		rol r9, 21
		xor r9, rax
		add r8, rdx
		rol rdx, 17
		xor rdx, r8
		rol r8, 32
		add rax, rdx
		rol rdx, 13
		xor rdx, rax
		rol rax, 32
		add r8, r9
		rol r9, 16
		xor r9, r8
		add rax, r9
		rol r9, 21
		xor r9, rax
		add r8, rdx
		rol rdx, 17
		xor rdx, r8
		rol r8, 32
		add rax, rdx
		rol rdx, 13
		xor rdx, rax
		rol rax, 32
		add r8, r9
		rol r9, 16
		xor r9, r8
		add rax, r9
		rol r9, 21
		xor r9, rax
		add r8, rdx
		rol rdx, 17
		xor rdx, r8
		rol r8, 32

		xor rax, rdx
		xor rax, r8
		xor rax, r9
		ret
	else
		do
			let in_k0 @ abi.arg0, in_k1 @ abi.arg1, in_src @ abi.arg2, in_len @ abi.arg3
			let va @ abi.ret0, vb @ abi.arg1, vc @ abi.arg2, vd @ abi.arg3
			let cur @ abi.arg4, rem @ abi.arg5, bv @ abi.t0, msg @ abi.t1

			cur := in_src
			rem := in_len

			movi @msg, SIP_INIT2
			vc = in_k0
			vc ~= msg
			movi @msg, SIP_INIT3
			vd = in_k1
			vd ~= msg
			movi @msg, SIP_INIT1
			vb := in_k1
			vb ~= msg
			movi @msg, SIP_INIT0
			va := in_k0
			va ~= msg

			bv = rem
			bv <<= 56

			while rem >=u 8 do
				msg = mem64[cur]
				vd ~= msg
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
				va ~= msg
				cur += 8
				rem -= 8
			end

			match rem
				when 0 then
				when 1 then
					msg = mem8[cur]
					bv |= msg
				when 2 then
					msg = mem16[cur]
					bv |= msg
				when 3 then
					msg = mem16[cur]
					bv |= msg
					msg = mem8[cur + 2]
					msg <<= 16
					bv |= msg
				when 4 then
					msg = mem32[cur]
					bv |= msg
				when 5 then
					msg = mem32[cur]
					bv |= msg
					msg = mem8[cur + 4]
					msg <<= 32
					bv |= msg
				when 6 then
					msg = mem32[cur]
					bv |= msg
					msg = mem16[cur + 4]
					msg <<= 32
					bv |= msg
				else
					msg = mem32[cur]
					bv |= msg
					msg = mem16[cur + 4]
					msg <<= 32
					bv |= msg
					msg = mem8[cur + 6]
					msg <<= 48
					bv |= msg
			end

			vd ~= bv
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
			va ~= bv

			vc ~= 0xff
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

			va ~= vb
			va ~= vc
			va ~= vd
			ret
		end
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
