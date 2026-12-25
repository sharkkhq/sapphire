// std/crypto/aes_simd.asm — Layer 1 SIMD: Parallel Bitsliced Constant-Time AES-128/192/256-CTR
// Dependencies: std/crypto/aes.asm, std/crypto/ct.asm, std/arch/dispatch.asm
// Zero S-box tables, zero cache-timing side channels, 0 bytes on import, pin-safe (never touches r15/x28/x18).
//
// Parallelism & Bitslice Layout:
//   - x86-64 AVX2 (region text_avx2, requires=avx2, allow_simd):
//       16 AES blocks (256 bytes) simultaneously in 8 x 256-bit ymm bit-planes P0..P7.
//       Lane b (u16, b=0..15) holds the 16 state bytes of block b in bits 0..15.
//   - AArch64 ASIMD (region text_asimd, requires=asimd, allow_simd):
//       8 AES blocks (128 bytes) simultaneously in 8 x 128-bit NEON bit-planes P0..P7.
//       Lane b (u16, b=0..7) holds the 16 state bytes of block b in bits 0..15.
//   - Auto-dispatch (region text_dispatch, pure GP):
//       ctr_xor_auto selects AVX2 / ASIMD / scalar aes.ctr_xor via std/arch/dispatch.asm
//       with zero advisor suppressions.
//   - Trailing < 256 (AVX2) / < 128 (ASIMD) bytes delegate directly to aes.ctr_xor,
//     preserving 100% bit-exact parity with aes.ctr_xor (including p.iv update & in-place src==dst).

module_version 1, 0, 0

import "std/crypto/aes.asm" as aes
import "std/crypto/ct.asm" as ct
import "std/arch/dispatch.asm" as disp

struct _AesSimdBatch, layout=c
	rk_bp: u64
	ctr: u64
	src: u64
	dst: u64
	rem: u64
	rounds: u64
end
assert _AesSimdBatch.SIZE == 48
assert _AesSimdBatch.rk_bp == 0
assert _AesSimdBatch.ctr == 8
assert _AesSimdBatch.src == 16
assert _AesSimdBatch.dst == 24
assert _AesSimdBatch.rem == 32
assert _AesSimdBatch.rounds == 40

// ============================================================================
// x86-64 AVX2: 16-Block (256-Byte) Parallel Bitsliced AES-128/192/256-CTR
// ============================================================================

if_arch x86_64
	if_abi win64_x64
		contract _aes_ctr_loop_avx2
			inputs abi.arg0
			outputs none
			clobbers rax, rcx, rdx, r8, r9, r10, r11, ymm0..ymm5, flags
			stack_max 1040
			stack_net 0
		end

		// hydro: function ctr_xor_avx2(p: *const aes.AesModeParams): bool
		contract ctr_xor_avx2
			inputs abi.arg0
			outputs abi.ret0
			clobbers abi.volatile_gp, ymm0..ymm5, flags
			stack_max 1488
			stack_net 0
		end
	else
		contract _aes_ctr_loop_avx2
			inputs abi.arg0
			outputs none
			clobbers rax, rcx, rdx, r8, r9, r10, r11, ymm0..ymm15, flags
			stack_max 880
			stack_net 0
		end

		// hydro: function ctr_xor_avx2(p: *const aes.AesModeParams): bool
		contract ctr_xor_avx2
			inputs abi.arg0
			outputs abi.ret0
			clobbers abi.volatile_gp, ymm0..ymm15, flags
			stack_max 1328
			stack_net 0
		end
	end

	region text_avx2, exec, align=32, requires=avx2, allow_simd

	// ---- Internal leaf: _aes_ctr_loop_avx2(batch: *_AesSimdBatch) ----
	// Processes all full 256-byte (16-block) chunks in parallel using AVX2 bitslicing.
	// Stack layout (rsp-relative):
	//   +0..255   : ctr_buf (256B) / reused as q_save (256B) in SubBytes
	//   +256..511 : planes (256B) / reused as A[0..7] (256B) in MixColumns
	//   +512..639 : prod[0..3] (128B)
	//   +640..767 : d[0..3] (128B)
	//   +768..831 : tw[0..1] (64B)
	//   +832..991 : win64_x64 callee-saved xmm6..xmm15 (160B)
	align 16
	_aes_ctr_loop_avx2:
		push rbx
		push r12
		push r13
		push r14
		if_abi win64_x64
			sub rsp, 1000
			vmovdqu oword [rsp + 832], xmm6
			vmovdqu oword [rsp + 848], xmm7
			vmovdqu oword [rsp + 864], xmm8
			vmovdqu oword [rsp + 880], xmm9
			vmovdqu oword [rsp + 896], xmm10
			vmovdqu oword [rsp + 912], xmm11
			vmovdqu oword [rsp + 928], xmm12
			vmovdqu oword [rsp + 944], xmm13
			vmovdqu oword [rsp + 960], xmm14
			vmovdqu oword [rsp + 976], xmm15
			mov rbx, rcx
		else
			sub rsp, 840
			mov rbx, rdi
		end

		mov r8, qword [rbx + _AesSimdBatch.rk_bp]
		mov r11, qword [rbx + _AesSimdBatch.ctr]
		mov r12, qword [rbx + _AesSimdBatch.src]
		mov r13, qword [rbx + _AesSimdBatch.dst]
		mov r14, qword [rbx + _AesSimdBatch.rem]
		mov r9, qword [rbx + _AesSimdBatch.rounds]

	.batch_loop:
		cmp r14, 256
		jb .batch_done

		// 1. Generate 16 consecutive 128-bit big-endian counter blocks into [rsp + 0..255]
		mov rdx, qword [r11 + 0]
		bswap rdx
		mov rcx, qword [r11 + 8]
		bswap rcx
		xor r10d, r10d
	.ctr_fill:
		mov rax, rdx
		bswap rax
		mov qword [rsp + r10], rax
		mov rax, rcx
		bswap rax
		mov qword [rsp + r10 + 8], rax
		add rcx, 1
		adc rdx, 0
		add r10, 16
		cmp r10, 256
		jb .ctr_fill
		bswap rdx
		mov qword [r11 + 0], rdx
		bswap rcx
		mov qword [r11 + 8], rcx

		// 2. Bitslice 16 counter blocks [rsp + 0..255] -> [rsp + 256..511] via vpmovmskb
		//    Each 32B load holds 2 blocks (lo128 = block 2i, hi128 = block 2i+1).
		xor r10d, r10d
	.bs_pair:
		vmovdqu ymm8, yword [rsp + r10 * 8]
		vpmovmskb eax, ymm8
		mov dword [rsp + 480 + r10], eax
		vpaddb ymm8, ymm8, ymm8
		vpmovmskb eax, ymm8
		mov dword [rsp + 448 + r10], eax
		vpaddb ymm8, ymm8, ymm8
		vpmovmskb eax, ymm8
		mov dword [rsp + 416 + r10], eax
		vpaddb ymm8, ymm8, ymm8
		vpmovmskb eax, ymm8
		mov dword [rsp + 384 + r10], eax
		vpaddb ymm8, ymm8, ymm8
		vpmovmskb eax, ymm8
		mov dword [rsp + 352 + r10], eax
		vpaddb ymm8, ymm8, ymm8
		vpmovmskb eax, ymm8
		mov dword [rsp + 320 + r10], eax
		vpaddb ymm8, ymm8, ymm8
		vpmovmskb eax, ymm8
		mov dword [rsp + 288 + r10], eax
		vpaddb ymm8, ymm8, ymm8
		vpmovmskb eax, ymm8
		mov dword [rsp + 256 + r10], eax
		add r10, 4
		cmp r10, 32
		jb .bs_pair

		// Load 8 bit-planes P[0..7] into ymm0..ymm7 and apply initial AddRoundKey (round 0)
		vpbroadcastw ymm8, word [r8 + 0]
		vpxor ymm0, ymm8, yword [rsp + 256]
		vpbroadcastw ymm8, word [r8 + 2]
		vpxor ymm1, ymm8, yword [rsp + 288]
		vpbroadcastw ymm8, word [r8 + 4]
		vpxor ymm2, ymm8, yword [rsp + 320]
		vpbroadcastw ymm8, word [r8 + 6]
		vpxor ymm3, ymm8, yword [rsp + 352]
		vpbroadcastw ymm8, word [r8 + 8]
		vpxor ymm4, ymm8, yword [rsp + 384]
		vpbroadcastw ymm8, word [r8 + 10]
		vpxor ymm5, ymm8, yword [rsp + 416]
		vpbroadcastw ymm8, word [r8 + 12]
		vpxor ymm6, ymm8, yword [rsp + 448]
		vpbroadcastw ymm8, word [r8 + 14]
		vpxor ymm7, ymm8, yword [rsp + 480]

		// 3. AES Round Loop: r10 = 1 .. rounds
		mov r10d, 1
	.round_loop:
		// ---- SubBytes: Boyar-Peralta / Canright GF(((2^2)^2)^2) (zero tables) ----
		// Top Linear Transform U: P[0..7] (ymm0..ymm7) -> q[0..7] saved at [rsp + 0..255]
		vpxor ymm8, ymm0, ymm5
		vpxor ymm8, ymm8, ymm6
		// q[5] = p0^p5^p6
		vmovdqu yword [rsp + 160], ymm8
		// q[0] = q[5]^p7
		vpxor ymm9, ymm8, ymm7
		vmovdqu yword [rsp + 0], ymm9
		// q[1] = q[5]^p1
		vpxor ymm10, ymm8, ymm1
		vmovdqu yword [rsp + 32], ymm10
		// q[2] = q[5]^p4
		vpxor ymm11, ymm8, ymm4
		vmovdqu yword [rsp + 64], ymm11
		// q[3] = q[0]^p1^p2
		vpxor ymm12, ymm9, ymm1
		vpxor ymm12, ymm12, ymm2
		vmovdqu yword [rsp + 96], ymm12
		// q[4] = p0^p1^p2^p3^p6
		vpxor ymm13, ymm0, ymm1
		vpxor ymm13, ymm13, ymm2
		vpxor ymm13, ymm13, ymm3
		vpxor ymm13, ymm13, ymm6
		vmovdqu yword [rsp + 128], ymm13
		// q[6] = p0
		vmovdqu yword [rsp + 192], ymm0
		// q[7] = p0^p1^p3^p4^p7
		vpxor ymm14, ymm0, ymm1
		vpxor ymm14, ymm14, ymm3
		vpxor ymm14, ymm14, ymm4
		vpxor ymm14, ymm14, ymm7
		vmovdqu yword [rsp + 224], ymm14

		// GF(2^8) normal-basis inverter: p = inv(q)
		// Load q[0..7] into ymm0..ymm7
		vmovdqu ymm0, yword [rsp + 0]
		vmovdqu ymm1, yword [rsp + 32]
		vmovdqu ymm2, yword [rsp + 64]
		vmovdqu ymm3, yword [rsp + 96]
		vmovdqu ymm4, yword [rsp + 128]
		vmovdqu ymm5, yword [rsp + 160]
		vmovdqu ymm6, yword [rsp + 192]
		vmovdqu ymm7, yword [rsp + 224]

		// Step 1: prod = ah * al (ah = q[4..7], al = q[0..3])
		vpxor ymm8, ymm7, ymm5
		vpxor ymm9, ymm6, ymm4
		vpxor ymm10, ymm3, ymm1
		vpxor ymm11, ymm2, ymm0
		vpxor ymm12, ymm8, ymm9
		vpxor ymm13, ymm10, ymm11
		vpand ymm12, ymm12, ymm13
		vpand ymm8, ymm8, ymm10
		vpxor ymm8, ymm8, ymm12
		vpand ymm9, ymm9, ymm11
		vpxor ymm9, ymm9, ymm12
		// tw[1] = ymm9, tw[0] = ymm8 ^ ymm9
		vmovdqu yword [rsp + 800], ymm9
		vpxor ymm8, ymm8, ymm9
		vmovdqu yword [rsp + 768], ymm8

		// prod[3], prod[2] = gf4_mul(q7, q6, q3, q2) ^ (tw[1], tw[0])
		vpxor ymm12, ymm7, ymm6
		vpxor ymm13, ymm3, ymm2
		vpand ymm12, ymm12, ymm13
		vpand ymm14, ymm7, ymm3
		vpxor ymm14, ymm14, ymm12
		vpxor ymm14, ymm14, ymm9
		vmovdqu yword [rsp + 608], ymm14
		vpand ymm15, ymm6, ymm2
		vpxor ymm15, ymm15, ymm12
		vpxor ymm15, ymm15, ymm8
		vmovdqu yword [rsp + 576], ymm15

		// prod[1], prod[0] = gf4_mul(q5, q4, q1, q0) ^ (tw[1], tw[0])
		vpxor ymm12, ymm5, ymm4
		vpxor ymm13, ymm1, ymm0
		vpand ymm12, ymm12, ymm13
		vpand ymm14, ymm5, ymm1
		vpxor ymm14, ymm14, ymm12
		vpxor ymm14, ymm14, ymm9
		vmovdqu yword [rsp + 544], ymm14
		vpand ymm15, ymm4, ymm0
		vpxor ymm15, ymm15, ymm12
		vpxor ymm15, ymm15, ymm8
		vmovdqu yword [rsp + 512], ymm15

		// Step 2: s = ah ^ al; prod ^= s^2 * nu
		vpxor ymm8, ymm4, ymm0
		vpxor ymm9, ymm5, ymm1
		vpxor ymm10, ymm6, ymm2
		vpxor ymm11, ymm7, ymm3
		// prod[0] ^= s0 (ymm15 still holds prod[0], ymm14 still holds prod[1])
		vpxor ymm15, ymm15, ymm8
		// prod[1] ^= s1 ^ s0
		vpxor ymm14, ymm14, ymm9
		vpxor ymm14, ymm14, ymm8
		// prod[2] ^= s3 ^ s1
		vmovdqu ymm13, yword [rsp + 576]
		vpxor ymm13, ymm13, ymm11
		vpxor ymm13, ymm13, ymm9
		// prod[3] ^= s2 ^ s0
		vmovdqu ymm12, yword [rsp + 608]
		vpxor ymm12, ymm12, ymm10
		vpxor ymm12, ymm12, ymm8
		// Now ymm12=prod[3], ymm13=prod[2], ymm14=prod[1], ymm15=prod[0]

		// Step 3: d = gf16_inv(prod)
		vpxor ymm8, ymm12, ymm14
		vpxor ymm9, ymm13, ymm15
		vpxor ymm9, ymm9, ymm8
		vpxor ymm10, ymm12, ymm13
		vpxor ymm11, ymm14, ymm15
		vpand ymm10, ymm10, ymm11
		vpand ymm11, ymm12, ymm14
		vpxor ymm11, ymm11, ymm10
		vpxor ymm8, ymm8, ymm11
		// ymm8 = e1
		vpand ymm11, ymm13, ymm15
		vpxor ymm11, ymm11, ymm10
		vpxor ymm9, ymm9, ymm11
		// ymm9 = e0
		// gf4_mul(e0, e1, prod[1], prod[0]) -> (d[3]=ymm4, d[2]=ymm5)
		vpxor ymm10, ymm9, ymm8
		vpxor ymm11, ymm14, ymm15
		vpand ymm10, ymm10, ymm11
		vpand ymm4, ymm9, ymm14
		vpxor ymm4, ymm4, ymm10
		vpand ymm5, ymm8, ymm15
		vpxor ymm5, ymm5, ymm10
		// gf4_mul(e0, e1, prod[3], prod[2]) -> (d[1]=ymm6, d[0]=ymm11)
		vpxor ymm10, ymm9, ymm8
		vpxor ymm11, ymm12, ymm13
		vpand ymm10, ymm10, ymm11
		vpand ymm6, ymm9, ymm12
		vpxor ymm6, ymm6, ymm10
		vpand ymm11, ymm8, ymm13
		vpxor ymm11, ymm11, ymm10

		// Step 4: p[4..7] = d * al (al = q[0..3] in ymm0..ymm3)
		vmovdqu ymm8, ymm4
		vmovdqu ymm9, ymm5
		vmovdqu ymm10, ymm6
		// ymm8=d3, ymm9=d2, ymm10=d1, ymm11=d0
		vpxor ymm12, ymm8, ymm10
		vpxor ymm13, ymm9, ymm11
		vpxor ymm14, ymm3, ymm1
		vpxor ymm15, ymm2, ymm0
		vpxor ymm4, ymm12, ymm13
		vpxor ymm5, ymm14, ymm15
		vpand ymm4, ymm4, ymm5
		vpand ymm12, ymm12, ymm14
		vpxor ymm12, ymm12, ymm4
		vpand ymm13, ymm13, ymm15
		vpxor ymm13, ymm13, ymm4
		// tw[1] = ymm13, tw[0] = ymm12 ^ ymm13
		vpxor ymm12, ymm12, ymm13

		// p[7], p[6] = gf4_mul(d3, d2, q3, q2) ^ (tw[1], tw[0])
		vpxor ymm14, ymm8, ymm9
		vpxor ymm15, ymm3, ymm2
		vpand ymm14, ymm14, ymm15
		vpand ymm7, ymm8, ymm3
		vpxor ymm7, ymm7, ymm14
		vpxor ymm7, ymm7, ymm13
		vpand ymm6, ymm9, ymm2
		vpxor ymm6, ymm6, ymm14
		vpxor ymm6, ymm6, ymm12

		// p[5], p[4] = gf4_mul(d1, d0, q1, q0) ^ (tw[1], tw[0])
		vpxor ymm14, ymm10, ymm11
		vpxor ymm15, ymm1, ymm0
		vpand ymm14, ymm14, ymm15
		vpand ymm5, ymm10, ymm1
		vpxor ymm5, ymm5, ymm14
		vpxor ymm5, ymm5, ymm13
		vpand ymm4, ymm11, ymm0
		vpxor ymm4, ymm4, ymm14
		vpxor ymm4, ymm4, ymm12

		// Step 5: p[0..3] = d * ah (ah = q[4..7] at [rsp + 128..224])
		// ymm8..ymm11 still hold d3..d0; ymm4..ymm7 hold p[4..7]!
		vmovdqu ymm0, yword [rsp + 128]
		vmovdqu ymm1, yword [rsp + 160]
		vmovdqu ymm2, yword [rsp + 192]
		vmovdqu ymm3, yword [rsp + 224]
		vpxor ymm12, ymm8, ymm10
		vpxor ymm13, ymm9, ymm11
		vpxor ymm14, ymm3, ymm1
		vpxor ymm15, ymm2, ymm0
		vpxor ymm14, ymm14, ymm15
		vpxor ymm15, ymm12, ymm13
		vpand ymm15, ymm15, ymm14
		// recompute q7^q5, q6^q4 into ymm14, ymm12... wait: use stack tw cleanly
		vpxor ymm14, ymm3, ymm1
		vpand ymm12, ymm12, ymm14
		vpxor ymm12, ymm12, ymm15
		vpxor ymm14, ymm2, ymm0
		vpand ymm13, ymm13, ymm14
		vpxor ymm13, ymm13, ymm15
		// tw[1] = ymm13, tw[0] = ymm12 ^ ymm13
		vpxor ymm12, ymm12, ymm13

		// p[3], p[2] = gf4_mul(d3, d2, q7, q6) ^ (tw[1], tw[0])
		vpxor ymm14, ymm8, ymm9
		vpxor ymm15, ymm3, ymm2
		vpand ymm14, ymm14, ymm15
		vpand ymm3, ymm8, ymm3
		vpxor ymm3, ymm3, ymm14
		vpxor ymm3, ymm3, ymm13
		vpand ymm2, ymm9, ymm2
		vpxor ymm2, ymm2, ymm14
		vpxor ymm2, ymm2, ymm12

		// p[1], p[0] = gf4_mul(d1, d0, q5, q4) ^ (tw[1], tw[0])
		vpxor ymm14, ymm10, ymm11
		vpxor ymm15, ymm1, ymm0
		vpand ymm14, ymm14, ymm15
		vpand ymm1, ymm10, ymm1
		vpxor ymm1, ymm1, ymm14
		vpxor ymm1, ymm1, ymm13
		vpand ymm0, ymm11, ymm0
		vpxor ymm0, ymm0, ymm14
		vpxor ymm0, ymm0, ymm12

		// Bottom Linear Transform B_fwd ^ 0x63: p[0..7] (ymm0..ymm7) -> out[0..7] (ymm0..ymm7)
		vpcmpeqd ymm15, ymm15, ymm15
		// t05 = p0 ^ p5 ^ ALL1
		vpxor ymm8, ymm0, ymm5
		vpxor ymm8, ymm8, ymm15
		// t37 = p3 ^ p7
		vpxor ymm9, ymm3, ymm7
		// t24 = p2 ^ p4
		vpxor ymm10, ymm2, ymm4
		// out[0] = t05 ^ p2
		vpxor ymm11, ymm8, ymm2
		// out[1] = t05 ^ p1
		vpxor ymm12, ymm8, ymm1
		// out[2] = t24 ^ p1 ^ p6 ^ p7
		vpxor ymm13, ymm10, ymm1
		vpxor ymm13, ymm13, ymm6
		vpxor ymm13, ymm13, ymm7
		// out[4] = t37 ^ p1
		vpxor ymm14, ymm9, ymm1
		// out[3] = out[4] ^ p0 ^ p2
		vpxor ymm3, ymm14, ymm0
		vpxor ymm3, ymm3, ymm2
		// out[5] = t24 ^ ALL1
		vpxor ymm5, ymm10, ymm15
		// out[6] = t37 ^ ALL1
		vpxor ymm6, ymm9, ymm15
		// out[7] = p1 ^ p7
		vpxor ymm7, ymm1, ymm7
		vmovdqu ymm0, ymm11
		vmovdqu ymm1, ymm12
		vmovdqu ymm2, ymm13
		vmovdqu ymm4, ymm14

		// ---- ShiftRows on u16 lanes (ymm0..ymm7) ----
		mov eax, 0x1111
		vmovd xmm10, eax
		vpbroadcastw ymm10, xmm10
		mov eax, 0x0222
		vmovd xmm11, eax
		vpbroadcastw ymm11, xmm11
		mov eax, 0x2000
		vmovd xmm12, eax
		vpbroadcastw ymm12, xmm12
		mov eax, 0x0044
		vmovd xmm13, eax
		vpbroadcastw ymm13, xmm13
		mov eax, 0x4400
		vmovd xmm14, eax
		vpbroadcastw ymm14, xmm14
		mov eax, 0x8880
		vmovd xmm15, eax
		vpbroadcastw ymm15, xmm15

		// Plane 0
		vpand ymm8, ymm0, ymm10
		vpsrlw ymm9, ymm0, 4
		vpand ymm9, ymm9, ymm11
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm0, 12
		vpand ymm9, ymm9, ymm12
		vpor ymm8, ymm8, ymm9
		vpsrlw ymm9, ymm0, 8
		vpand ymm9, ymm9, ymm13
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm0, 8
		vpand ymm9, ymm9, ymm14
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm0, 4
		vpand ymm9, ymm9, ymm15
		vpor ymm8, ymm8, ymm9
		vpsrlw ymm9, ymm0, 15
		vpsllw ymm9, ymm9, 3
		vpor ymm0, ymm8, ymm9

		// Plane 1
		vpand ymm8, ymm1, ymm10
		vpsrlw ymm9, ymm1, 4
		vpand ymm9, ymm9, ymm11
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm1, 12
		vpand ymm9, ymm9, ymm12
		vpor ymm8, ymm8, ymm9
		vpsrlw ymm9, ymm1, 8
		vpand ymm9, ymm9, ymm13
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm1, 8
		vpand ymm9, ymm9, ymm14
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm1, 4
		vpand ymm9, ymm9, ymm15
		vpor ymm8, ymm8, ymm9
		vpsrlw ymm9, ymm1, 15
		vpsllw ymm9, ymm9, 3
		vpor ymm1, ymm8, ymm9

		// Plane 2
		vpand ymm8, ymm2, ymm10
		vpsrlw ymm9, ymm2, 4
		vpand ymm9, ymm9, ymm11
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm2, 12
		vpand ymm9, ymm9, ymm12
		vpor ymm8, ymm8, ymm9
		vpsrlw ymm9, ymm2, 8
		vpand ymm9, ymm9, ymm13
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm2, 8
		vpand ymm9, ymm9, ymm14
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm2, 4
		vpand ymm9, ymm9, ymm15
		vpor ymm8, ymm8, ymm9
		vpsrlw ymm9, ymm2, 15
		vpsllw ymm9, ymm9, 3
		vpor ymm2, ymm8, ymm9

		// Plane 3
		vpand ymm8, ymm3, ymm10
		vpsrlw ymm9, ymm3, 4
		vpand ymm9, ymm9, ymm11
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm3, 12
		vpand ymm9, ymm9, ymm12
		vpor ymm8, ymm8, ymm9
		vpsrlw ymm9, ymm3, 8
		vpand ymm9, ymm9, ymm13
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm3, 8
		vpand ymm9, ymm9, ymm14
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm3, 4
		vpand ymm9, ymm9, ymm15
		vpor ymm8, ymm8, ymm9
		vpsrlw ymm9, ymm3, 15
		vpsllw ymm9, ymm9, 3
		vpor ymm3, ymm8, ymm9

		// Plane 4
		vpand ymm8, ymm4, ymm10
		vpsrlw ymm9, ymm4, 4
		vpand ymm9, ymm9, ymm11
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm4, 12
		vpand ymm9, ymm9, ymm12
		vpor ymm8, ymm8, ymm9
		vpsrlw ymm9, ymm4, 8
		vpand ymm9, ymm9, ymm13
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm4, 8
		vpand ymm9, ymm9, ymm14
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm4, 4
		vpand ymm9, ymm9, ymm15
		vpor ymm8, ymm8, ymm9
		vpsrlw ymm9, ymm4, 15
		vpsllw ymm9, ymm9, 3
		vpor ymm4, ymm8, ymm9

		// Plane 5
		vpand ymm8, ymm5, ymm10
		vpsrlw ymm9, ymm5, 4
		vpand ymm9, ymm9, ymm11
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm5, 12
		vpand ymm9, ymm9, ymm12
		vpor ymm8, ymm8, ymm9
		vpsrlw ymm9, ymm5, 8
		vpand ymm9, ymm9, ymm13
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm5, 8
		vpand ymm9, ymm9, ymm14
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm5, 4
		vpand ymm9, ymm9, ymm15
		vpor ymm8, ymm8, ymm9
		vpsrlw ymm9, ymm5, 15
		vpsllw ymm9, ymm9, 3
		vpor ymm5, ymm8, ymm9

		// Plane 6
		vpand ymm8, ymm6, ymm10
		vpsrlw ymm9, ymm6, 4
		vpand ymm9, ymm9, ymm11
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm6, 12
		vpand ymm9, ymm9, ymm12
		vpor ymm8, ymm8, ymm9
		vpsrlw ymm9, ymm6, 8
		vpand ymm9, ymm9, ymm13
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm6, 8
		vpand ymm9, ymm9, ymm14
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm6, 4
		vpand ymm9, ymm9, ymm15
		vpor ymm8, ymm8, ymm9
		vpsrlw ymm9, ymm6, 15
		vpsllw ymm9, ymm9, 3
		vpor ymm6, ymm8, ymm9

		// Plane 7
		vpand ymm8, ymm7, ymm10
		vpsrlw ymm9, ymm7, 4
		vpand ymm9, ymm9, ymm11
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm7, 12
		vpand ymm9, ymm9, ymm12
		vpor ymm8, ymm8, ymm9
		vpsrlw ymm9, ymm7, 8
		vpand ymm9, ymm9, ymm13
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm7, 8
		vpand ymm9, ymm9, ymm14
		vpor ymm8, ymm8, ymm9
		vpsllw ymm9, ymm7, 4
		vpand ymm9, ymm9, ymm15
		vpor ymm8, ymm8, ymm9
		vpsrlw ymm9, ymm7, 15
		vpsllw ymm9, ymm9, 3
		vpor ymm7, ymm8, ymm9

		// Skip MixColumns on final round (r10 == rounds)
		cmp r10, r9
		je .add_rk

		// ---- MixColumns on u16 lanes (4-bit column nibbles) ----
		mov eax, 0x7777
		vmovd xmm12, eax
		vpbroadcastw ymm12, xmm12
		mov eax, 0x8888
		vmovd xmm13, eax
		vpbroadcastw ymm13, xmm13
		mov eax, 0x3333
		vmovd xmm14, eax
		vpbroadcastw ymm14, xmm14
		mov eax, 0xcccc
		vmovd xmm15, eax
		vpbroadcastw ymm15, xmm15

		// Compute A[k] -> [rsp + 256 + 32*k] and B[k] -> ymm[k]
		vpsrlw ymm8, ymm0, 1
		vpand ymm8, ymm8, ymm12
		vpsllw ymm9, ymm0, 3
		vpand ymm9, ymm9, ymm13
		vpor ymm8, ymm8, ymm9
		vpxor ymm9, ymm0, ymm8
		vmovdqu yword [rsp + 256], ymm9
		vpsrlw ymm10, ymm9, 2
		vpand ymm10, ymm10, ymm14
		vpsllw ymm11, ymm9, 2
		vpand ymm11, ymm11, ymm15
		vpor ymm10, ymm10, ymm11
		vpxor ymm0, ymm8, ymm10

		vpsrlw ymm8, ymm1, 1
		vpand ymm8, ymm8, ymm12
		vpsllw ymm9, ymm1, 3
		vpand ymm9, ymm9, ymm13
		vpor ymm8, ymm8, ymm9
		vpxor ymm9, ymm1, ymm8
		vmovdqu yword [rsp + 288], ymm9
		vpsrlw ymm10, ymm9, 2
		vpand ymm10, ymm10, ymm14
		vpsllw ymm11, ymm9, 2
		vpand ymm11, ymm11, ymm15
		vpor ymm10, ymm10, ymm11
		vpxor ymm1, ymm8, ymm10

		vpsrlw ymm8, ymm2, 1
		vpand ymm8, ymm8, ymm12
		vpsllw ymm9, ymm2, 3
		vpand ymm9, ymm9, ymm13
		vpor ymm8, ymm8, ymm9
		vpxor ymm9, ymm2, ymm8
		vmovdqu yword [rsp + 320], ymm9
		vpsrlw ymm10, ymm9, 2
		vpand ymm10, ymm10, ymm14
		vpsllw ymm11, ymm9, 2
		vpand ymm11, ymm11, ymm15
		vpor ymm10, ymm10, ymm11
		vpxor ymm2, ymm8, ymm10

		vpsrlw ymm8, ymm3, 1
		vpand ymm8, ymm8, ymm12
		vpsllw ymm9, ymm3, 3
		vpand ymm9, ymm9, ymm13
		vpor ymm8, ymm8, ymm9
		vpxor ymm9, ymm3, ymm8
		vmovdqu yword [rsp + 352], ymm9
		vpsrlw ymm10, ymm9, 2
		vpand ymm10, ymm10, ymm14
		vpsllw ymm11, ymm9, 2
		vpand ymm11, ymm11, ymm15
		vpor ymm10, ymm10, ymm11
		vpxor ymm3, ymm8, ymm10

		vpsrlw ymm8, ymm4, 1
		vpand ymm8, ymm8, ymm12
		vpsllw ymm9, ymm4, 3
		vpand ymm9, ymm9, ymm13
		vpor ymm8, ymm8, ymm9
		vpxor ymm9, ymm4, ymm8
		vmovdqu yword [rsp + 384], ymm9
		vpsrlw ymm10, ymm9, 2
		vpand ymm10, ymm10, ymm14
		vpsllw ymm11, ymm9, 2
		vpand ymm11, ymm11, ymm15
		vpor ymm10, ymm10, ymm11
		vpxor ymm4, ymm8, ymm10

		vpsrlw ymm8, ymm5, 1
		vpand ymm8, ymm8, ymm12
		vpsllw ymm9, ymm5, 3
		vpand ymm9, ymm9, ymm13
		vpor ymm8, ymm8, ymm9
		vpxor ymm9, ymm5, ymm8
		vmovdqu yword [rsp + 416], ymm9
		vpsrlw ymm10, ymm9, 2
		vpand ymm10, ymm10, ymm14
		vpsllw ymm11, ymm9, 2
		vpand ymm11, ymm11, ymm15
		vpor ymm10, ymm10, ymm11
		vpxor ymm5, ymm8, ymm10

		vpsrlw ymm8, ymm6, 1
		vpand ymm8, ymm8, ymm12
		vpsllw ymm9, ymm6, 3
		vpand ymm9, ymm9, ymm13
		vpor ymm8, ymm8, ymm9
		vpxor ymm9, ymm6, ymm8
		vmovdqu yword [rsp + 448], ymm9
		vpsrlw ymm10, ymm9, 2
		vpand ymm10, ymm10, ymm14
		vpsllw ymm11, ymm9, 2
		vpand ymm11, ymm11, ymm15
		vpor ymm10, ymm10, ymm11
		vpxor ymm6, ymm8, ymm10

		vpsrlw ymm8, ymm7, 1
		vpand ymm8, ymm8, ymm12
		vpsllw ymm9, ymm7, 3
		vpand ymm9, ymm9, ymm13
		vpor ymm8, ymm8, ymm9
		vpxor ymm9, ymm7, ymm8
		// ymm9 = A[7] (keep in register — no store/reload needed!)
		vpsrlw ymm10, ymm9, 2
		vpand ymm10, ymm10, ymm14
		vpsllw ymm11, ymm9, 2
		vpand ymm11, ymm11, ymm15
		vpor ymm10, ymm10, ymm11
		vpxor ymm7, ymm8, ymm10

		// Combine xtime(A) ^ B
		vpxor ymm0, ymm0, ymm9
		vpxor ymm1, ymm1, ymm9
		vpxor ymm1, ymm1, yword [rsp + 256]
		vpxor ymm2, ymm2, yword [rsp + 288]
		vpxor ymm3, ymm3, ymm9
		vpxor ymm3, ymm3, yword [rsp + 320]
		vpxor ymm4, ymm4, ymm9
		vpxor ymm4, ymm4, yword [rsp + 352]
		vpxor ymm5, ymm5, yword [rsp + 384]
		vpxor ymm6, ymm6, yword [rsp + 416]
		vpxor ymm7, ymm7, yword [rsp + 448]

	.add_rk:
		// ---- AddRoundKey(r10) ----
		mov rax, r10
		shl rax, 4
		vpbroadcastw ymm8, word [r8 + rax + 0]
		vpxor ymm0, ymm0, ymm8
		vpbroadcastw ymm8, word [r8 + rax + 2]
		vpxor ymm1, ymm1, ymm8
		vpbroadcastw ymm8, word [r8 + rax + 4]
		vpxor ymm2, ymm2, ymm8
		vpbroadcastw ymm8, word [r8 + rax + 6]
		vpxor ymm3, ymm3, ymm8
		vpbroadcastw ymm8, word [r8 + rax + 8]
		vpxor ymm4, ymm4, ymm8
		vpbroadcastw ymm8, word [r8 + rax + 10]
		vpxor ymm5, ymm5, ymm8
		vpbroadcastw ymm8, word [r8 + rax + 12]
		vpxor ymm6, ymm6, ymm8
		vpbroadcastw ymm8, word [r8 + rax + 14]
		vpxor ymm7, ymm7, ymm8

		inc r10
		cmp r10, r9
		jbe .round_loop

		// 4. Un-bitslice P[0..7] (ymm0..ymm7) -> 16 blocks, XOR with src -> dst
		//    Step 4a: 3-stage 8x8 bit-matrix transpose in-place on ymm0..ymm7
		mov eax, 0x5555
		vmovd xmm15, eax
		vpbroadcastw ymm15, xmm15
		// Stage 1: (0,1), (2,3), (4,5), (6,7)
		vpsrlw ymm8, ymm0, 1
		vpxor ymm8, ymm8, ymm1
		vpand ymm8, ymm8, ymm15
		vpxor ymm1, ymm1, ymm8
		vpsllw ymm8, ymm8, 1
		vpxor ymm0, ymm0, ymm8

		vpsrlw ymm8, ymm2, 1
		vpxor ymm8, ymm8, ymm3
		vpand ymm8, ymm8, ymm15
		vpxor ymm3, ymm3, ymm8
		vpsllw ymm8, ymm8, 1
		vpxor ymm2, ymm2, ymm8

		vpsrlw ymm8, ymm4, 1
		vpxor ymm8, ymm8, ymm5
		vpand ymm8, ymm8, ymm15
		vpxor ymm5, ymm5, ymm8
		vpsllw ymm8, ymm8, 1
		vpxor ymm4, ymm4, ymm8

		vpsrlw ymm8, ymm6, 1
		vpxor ymm8, ymm8, ymm7
		vpand ymm8, ymm8, ymm15
		vpxor ymm7, ymm7, ymm8
		vpsllw ymm8, ymm8, 1
		vpxor ymm6, ymm6, ymm8

		// Stage 2: (0,2), (1,3), (4,6), (5,7)
		mov eax, 0x3333
		vmovd xmm15, eax
		vpbroadcastw ymm15, xmm15

		vpsrlw ymm8, ymm0, 2
		vpxor ymm8, ymm8, ymm2
		vpand ymm8, ymm8, ymm15
		vpxor ymm2, ymm2, ymm8
		vpsllw ymm8, ymm8, 2
		vpxor ymm0, ymm0, ymm8

		vpsrlw ymm8, ymm1, 2
		vpxor ymm8, ymm8, ymm3
		vpand ymm8, ymm8, ymm15
		vpxor ymm3, ymm3, ymm8
		vpsllw ymm8, ymm8, 2
		vpxor ymm1, ymm1, ymm8

		vpsrlw ymm8, ymm4, 2
		vpxor ymm8, ymm8, ymm6
		vpand ymm8, ymm8, ymm15
		vpxor ymm6, ymm6, ymm8
		vpsllw ymm8, ymm8, 2
		vpxor ymm4, ymm4, ymm8

		vpsrlw ymm8, ymm5, 2
		vpxor ymm8, ymm8, ymm7
		vpand ymm8, ymm8, ymm15
		vpxor ymm7, ymm7, ymm8
		vpsllw ymm8, ymm8, 2
		vpxor ymm5, ymm5, ymm8

		// Stage 3: (0,4), (1,5), (2,6), (3,7)
		mov eax, 0x0f0f
		vmovd xmm15, eax
		vpbroadcastw ymm15, xmm15

		vpsrlw ymm8, ymm0, 4
		vpxor ymm8, ymm8, ymm4
		vpand ymm8, ymm8, ymm15
		vpxor ymm4, ymm4, ymm8
		vpsllw ymm8, ymm8, 4
		vpxor ymm0, ymm0, ymm8

		vpsrlw ymm8, ymm1, 4
		vpxor ymm8, ymm8, ymm5
		vpand ymm8, ymm8, ymm15
		vpxor ymm5, ymm5, ymm8
		vpsllw ymm8, ymm8, 4
		vpxor ymm1, ymm1, ymm8

		vpsrlw ymm8, ymm2, 4
		vpxor ymm8, ymm8, ymm6
		vpand ymm8, ymm8, ymm15
		vpxor ymm6, ymm6, ymm8
		vpsllw ymm8, ymm8, 4
		vpxor ymm2, ymm2, ymm8

		vpsrlw ymm8, ymm3, 4
		vpxor ymm8, ymm8, ymm7
		vpand ymm8, ymm8, ymm15
		vpxor ymm7, ymm7, ymm8
		vpsllw ymm8, ymm8, 4
		vpxor ymm3, ymm3, ymm8

		// Step 4b: 3-stage 8x8 byte transpose -> z[i] = [Block i | Block i+8]
		vpunpcklbw ymm8, ymm0, ymm1
		vpunpckhbw ymm9, ymm0, ymm1
		vpunpcklbw ymm10, ymm2, ymm3
		vpunpckhbw ymm11, ymm2, ymm3
		vpunpcklbw ymm12, ymm4, ymm5
		vpunpckhbw ymm13, ymm4, ymm5
		vpunpcklbw ymm14, ymm6, ymm7
		vpunpckhbw ymm15, ymm6, ymm7

		vpunpcklwd ymm0, ymm8, ymm10
		vpunpckhwd ymm1, ymm8, ymm10
		vpunpcklwd ymm2, ymm9, ymm11
		vpunpckhwd ymm3, ymm9, ymm11
		vpunpcklwd ymm4, ymm12, ymm14
		vpunpckhwd ymm5, ymm12, ymm14
		vpunpcklwd ymm6, ymm13, ymm15
		vpunpckhwd ymm7, ymm13, ymm15

		vpunpckldq ymm8, ymm0, ymm4
		vpunpckhdq ymm9, ymm0, ymm4
		vpunpckldq ymm10, ymm1, ymm5
		vpunpckhdq ymm11, ymm1, ymm5
		vpunpckldq ymm12, ymm2, ymm6
		vpunpckhdq ymm13, ymm2, ymm6
		vpunpckldq ymm14, ymm3, ymm7
		vpunpckhdq ymm15, ymm3, ymm7

		// Step 4c: Reassemble contiguous 32B pairs with vperm2i128, XOR src -> dst
		vperm2i128 ymm0, ymm8, ymm9, 0x20
		vpxor ymm0, ymm0, yword [r12 + 0]
		vmovdqu yword [r13 + 0], ymm0
		vperm2i128 ymm1, ymm8, ymm9, 0x31
		vpxor ymm1, ymm1, yword [r12 + 128]
		vmovdqu yword [r13 + 128], ymm1

		vperm2i128 ymm2, ymm10, ymm11, 0x20
		vpxor ymm2, ymm2, yword [r12 + 32]
		vmovdqu yword [r13 + 32], ymm2
		vperm2i128 ymm3, ymm10, ymm11, 0x31
		vpxor ymm3, ymm3, yword [r12 + 160]
		vmovdqu yword [r13 + 160], ymm3

		vperm2i128 ymm4, ymm12, ymm13, 0x20
		vpxor ymm4, ymm4, yword [r12 + 64]
		vmovdqu yword [r13 + 64], ymm4
		vperm2i128 ymm5, ymm12, ymm13, 0x31
		vpxor ymm5, ymm5, yword [r12 + 192]
		vmovdqu yword [r13 + 192], ymm5

		vperm2i128 ymm6, ymm14, ymm15, 0x20
		vpxor ymm6, ymm6, yword [r12 + 96]
		vmovdqu yword [r13 + 96], ymm6
		vperm2i128 ymm7, ymm14, ymm15, 0x31
		vpxor ymm7, ymm7, yword [r12 + 224]
		vmovdqu yword [r13 + 224], ymm7

		add r12, 256
		add r13, 256
		sub r14, 256
		jmp .batch_loop

	.batch_done:
		mov qword [rbx + _AesSimdBatch.src], r12
		mov qword [rbx + _AesSimdBatch.dst], r13
		mov qword [rbx + _AesSimdBatch.rem], r14

		// Scrub all 832 bytes of stack locals (ctr_buf/q_save, planes/A, prod, d, tw)
		vpxor ymm0, ymm0, ymm0
		xor eax, eax
	.scrub_stack:
		vmovdqu yword [rsp + rax], ymm0
		add rax, 32
		cmp rax, 832
		jb .scrub_stack

		// Scrub vector registers & restore callee-saved xmm6..xmm15 on win64_x64
		vpxor ymm1, ymm1, ymm1
		vpxor ymm2, ymm2, ymm2
		vpxor ymm3, ymm3, ymm3
		vpxor ymm4, ymm4, ymm4
		vpxor ymm5, ymm5, ymm5
		if_abi win64_x64
			vmovdqu xmm6, oword [rsp + 832]
			vmovdqu xmm7, oword [rsp + 848]
			vmovdqu xmm8, oword [rsp + 864]
			vmovdqu xmm9, oword [rsp + 880]
			vmovdqu xmm10, oword [rsp + 896]
			vmovdqu xmm11, oword [rsp + 912]
			vmovdqu xmm12, oword [rsp + 928]
			vmovdqu xmm13, oword [rsp + 944]
			vmovdqu xmm14, oword [rsp + 960]
			vmovdqu xmm15, oword [rsp + 976]
			vzeroupper
			add rsp, 1000
		else
			vpxor ymm6, ymm6, ymm6
			vpxor ymm7, ymm7, ymm7
			vpxor ymm8, ymm8, ymm8
			vpxor ymm9, ymm9, ymm9
			vpxor ymm10, ymm10, ymm10
			vpxor ymm11, ymm11, ymm11
			vpxor ymm12, ymm12, ymm12
			vpxor ymm13, ymm13, ymm13
			vpxor ymm14, ymm14, ymm14
			vpxor ymm15, ymm15, ymm15
			vzeroupper
			add rsp, 840
		end
		pop r14
		pop r13
		pop r12
		pop rbx
		ret

		// ---- Public: ctr_xor_avx2(p: *const aes.AesModeParams): bool ----
		align 16
	ctr_xor_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let prm @ abi.s0, key_p @ abi.s1, rk_p @ abi.s2, ctr_p @ abi.s3, nr_s @ abi.s4

			if a0 == 0 then
				rv = 0
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rk_bp: u16[120], ctr: u8[16], batch: u8[48], tail: u8[40]), align 16
				prm := a0
				key_p = mem64[prm + aes.AesModeParams.key]
				a1 = mem64[prm + aes.AesModeParams.iv]
				a2 = mem64[prm + aes.AesModeParams.len]

				// Validate key, rounds in {10,12,14}, and iv != 0
				rv = 0
				if key_p ~= 0 then
					if a1 ~= 0 then
						nr_s = mem32[key_p + aes.AesKey.rounds]
						if nr_s == 10 then
							rv = 1
						end
						if nr_s == 12 then
							rv = 1
						end
						if nr_s == 14 then
							rv = 1
						end
					end
				end

				if rv == 1 then
					if a2 >u 0 then
						t0 = mem64[prm + aes.AesModeParams.src]
						t1 = mem64[prm + aes.AesModeParams.dst]
						if t0 == 0 then
							rv = 0
						end
						if t1 == 0 then
							rv = 0
						end
						if rv == 1 then
							if a2 <u 256 then
								// Small buffer: delegate directly to scalar aes.ctr_xor
								a0 := prm
								invoke aes.ctr_xor
							else
								// Copy iv[0..15] into local ctr
								addr_stack @ctr_p, frame.ctr
								t0 = mem64[a1 + 0]
								mem64[ctr_p + 0] = t0
								t0 = mem64[a1 + 8]
								mem64[ctr_p + 8] = t0

								// Pre-bitslice all (nr_s + 1) round keys into rk_bp[0..8*(nr+1)-1]
								addr_stack @rk_p, frame.rk_bp
								a0 = 0
								while a0 <=u nr_s do
									// Zero 8 x u16 planes for round a0
									a2 = a0
									a2 <<= 4
									a2 += rk_p
									t0 = 0
									mem64[a2 + 0] = t0
									mem64[a2 + 8] = t0

									// Bitslice 4 big-endian u32 words (bytes 15..0) into planes 0..7
									a3 = 16
									while a3 >u 0 do
										a3 -= 1
										t0 = a3
										t0 >>= 2
										t1 = a0
										t1 <<= 2
										t0 += t1
										t0 = mem32[key_p + t0 * 4]
										t1 = a3
										t1 &= 3
										t1 ^= 3
										t1 <<= 3
										// Shift word right by (3 - (a3 & 3)) * 8
										if t1 == 24 then
											t0:32 >>= 24
										elseif t1 == 16 then
											t0:32 >>= 16
										elseif t1 == 8 then
											t0:32 >>= 8
										end

										t1 = mem16[a2 + 0]
										t1 <<= 1
										a1 = t0
										a1 &= 1
										t1 |= a1
										mem16[a2 + 0] = t1
										t0 >>= 1

										t1 = mem16[a2 + 2]
										t1 <<= 1
										a1 = t0
										a1 &= 1
										t1 |= a1
										mem16[a2 + 2] = t1
										t0 >>= 1

										t1 = mem16[a2 + 4]
										t1 <<= 1
										a1 = t0
										a1 &= 1
										t1 |= a1
										mem16[a2 + 4] = t1
										t0 >>= 1

										t1 = mem16[a2 + 6]
										t1 <<= 1
										a1 = t0
										a1 &= 1
										t1 |= a1
										mem16[a2 + 6] = t1
										t0 >>= 1

										t1 = mem16[a2 + 8]
										t1 <<= 1
										a1 = t0
										a1 &= 1
										t1 |= a1
										mem16[a2 + 8] = t1
										t0 >>= 1

										t1 = mem16[a2 + 10]
										t1 <<= 1
										a1 = t0
										a1 &= 1
										t1 |= a1
										mem16[a2 + 10] = t1
										t0 >>= 1

										t1 = mem16[a2 + 12]
										t1 <<= 1
										a1 = t0
										a1 &= 1
										t1 |= a1
										mem16[a2 + 12] = t1
										t0 >>= 1

										t1 = mem16[a2 + 14]
										t1 <<= 1
										a1 = t0
										a1 &= 1
										t1 |= a1
										mem16[a2 + 14] = t1
									end
									a0 += 1
								end

								// Populate batch descriptor and run AVX2 16-block loop
								addr_stack @a0, frame.batch
								mem64[a0 + _AesSimdBatch.rk_bp] = rk_p
								mem64[a0 + _AesSimdBatch.ctr] = ctr_p
								t0 = mem64[prm + aes.AesModeParams.src]
								mem64[a0 + _AesSimdBatch.src] = t0
								t0 = mem64[prm + aes.AesModeParams.dst]
								mem64[a0 + _AesSimdBatch.dst] = t0
								t0 = mem64[prm + aes.AesModeParams.len]
								mem64[a0 + _AesSimdBatch.rem] = t0
								mem64[a0 + _AesSimdBatch.rounds] = nr_s
								invoke _aes_ctr_loop_avx2

								// Write updated counter back to p.iv[0..15]
								a1 = mem64[prm + aes.AesModeParams.iv]
								t0 = mem64[ctr_p + 0]
								mem64[a1 + 0] = t0
								t0 = mem64[ctr_p + 8]
								mem64[a1 + 8] = t0

								// Scrub round-key bit-planes and local counter
								a0 := rk_p
								a1 = 240
								invoke ct.memzero
								a0 := ctr_p
								a1 = 16
								invoke ct.memzero

								// Process remaining < 256 tail bytes via scalar aes.ctr_xor
								addr_stack @a1, frame.batch
								t0 = mem64[a1 + _AesSimdBatch.rem]
								if t0 >u 0 then
									addr_stack @a0, frame.tail
									mem64[a0 + aes.AesModeParams.key] = key_p
									t1 = mem64[prm + aes.AesModeParams.iv]
									mem64[a0 + aes.AesModeParams.iv] = t1
									t1 = mem64[a1 + _AesSimdBatch.src]
									mem64[a0 + aes.AesModeParams.src] = t1
									t1 = mem64[a1 + _AesSimdBatch.dst]
									mem64[a0 + aes.AesModeParams.dst] = t1
									mem64[a0 + aes.AesModeParams.len] = t0
									invoke aes.ctr_xor
								else
									rv = 1
								end
							end
						end
					end
				end
			end
			ret
		end
	end
end

// ============================================================================
// AArch64 ASIMD (NEON): 8-Block (128-Byte) Parallel Bitsliced AES-128/192/256-CTR
// ============================================================================

if_arch aarch64
	contract _aes_ctr_loop_asimd
		inputs abi.arg0
		outputs none
		clobbers x0..x15, v0..v7, v16..v31, flags
		stack_max 128
		stack_net 0
	end

	// hydro: function ctr_xor_asimd(p: *const aes.AesModeParams): bool
	contract ctr_xor_asimd
		inputs abi.arg0
		outputs abi.ret0
		clobbers abi.volatile_gp, v0..v7, v16..v31, flags
		stack_max 864
		stack_net 0
	end

	region text_asimd, exec, align=16, requires=asimd, allow_simd

	// ---- Internal leaf: _aes_ctr_loop_asimd(batch: *_AesSimdBatch) ----
	// Processes all full 128-byte (8-block) chunks in parallel using NEON bitslicing.
	// Uses ONLY caller-saved GP (x0..x15) and caller-saved NEON (v0..v7, v16..v31).
	// Never touches x18, x19..x28, or callee-saved v8..v15 (d8..d15).
	// Stack layout: [sp + 0..127] = ctr_buf (128B), scrubbed before return.
	align 4
	_aes_ctr_loop_asimd:
		sub sp, sp, 128
		// x0 = batch_p (preserved across loop)
		ldr x1, [x0, _AesSimdBatch.rk_bp]
		ldr x2, [x0, _AesSimdBatch.ctr]
		ldr x3, [x0, _AesSimdBatch.src]
		ldr x4, [x0, _AesSimdBatch.dst]
		ldr x5, [x0, _AesSimdBatch.rem]
		ldr x6, [x0, _AesSimdBatch.rounds]

	.batch_loop:
		cmp x5, 128
		b.lo .batch_done

		// 1. Generate 8 consecutive 128-bit big-endian counter blocks into [sp + 0..127]
		ldr x8, [x2, 0]
		rev x8, x8
		ldr x9, [x2, 8]
		rev x9, x9
		mov x7, sp
		mov x10, 8
	.ctr_fill:
		rev x11, x8
		str x11, [x7, 0]
		rev x11, x9
		str x11, [x7, 8]
		adds x9, x9, 1
		adc x8, x8, xzr
		add x7, x7, 16
		subs x10, x10, 1
		b.ne .ctr_fill
		rev x8, x8
		str x8, [x2, 0]
		rev x9, x9
		str x9, [x2, 8]

		// 2. Load 8 counter blocks into v0..v7 and bitslice -> P[0..7] in v0..v7
		ldr q0, [sp, 0]
		ldr q1, [sp, 16]
		ldr q2, [sp, 32]
		ldr q3, [sp, 48]
		ldr q4, [sp, 64]
		ldr q5, [sp, 80]
		ldr q6, [sp, 96]
		ldr q7, [sp, 112]

		// Step 2a: 4-stage NEON byte transpose -> u[m] = [B0[m], B0[m+8], ..., B7[m], B7[m+8]]
		zip1 v16.16b, v0.16b, v1.16b
		zip2 v17.16b, v0.16b, v1.16b
		zip1 v18.16b, v2.16b, v3.16b
		zip2 v19.16b, v2.16b, v3.16b
		zip1 v20.16b, v4.16b, v5.16b
		zip2 v21.16b, v4.16b, v5.16b
		zip1 v22.16b, v6.16b, v7.16b
		zip2 v23.16b, v6.16b, v7.16b

		zip1 v0.16b, v16.16b, v17.16b
		zip2 v1.16b, v16.16b, v17.16b
		zip1 v2.16b, v18.16b, v19.16b
		zip2 v3.16b, v18.16b, v19.16b
		zip1 v4.16b, v20.16b, v21.16b
		zip2 v5.16b, v20.16b, v21.16b
		zip1 v6.16b, v22.16b, v23.16b
		zip2 v7.16b, v22.16b, v23.16b

		zip1 v16.4s, v0.4s, v2.4s
		zip2 v17.4s, v0.4s, v2.4s
		zip1 v18.4s, v1.4s, v3.4s
		zip2 v19.4s, v1.4s, v3.4s
		zip1 v20.4s, v4.4s, v6.4s
		zip2 v21.4s, v4.4s, v6.4s
		zip1 v22.4s, v5.4s, v7.4s
		zip2 v23.4s, v5.4s, v7.4s

		zip1 v0.2d, v16.2d, v20.2d
		zip2 v1.2d, v16.2d, v20.2d
		zip1 v2.2d, v17.2d, v21.2d
		zip2 v3.2d, v17.2d, v21.2d
		zip1 v4.2d, v18.2d, v22.2d
		zip2 v5.2d, v18.2d, v22.2d
		zip1 v6.2d, v19.2d, v23.2d
		zip2 v7.2d, v19.2d, v23.2d

		// Step 2b: 3-stage 8x8 bit-matrix transpose -> P[0..7] in v0..v7
		movi v31.16b, 0x55
		ushr v30.16b, v0.16b, 1
		eor v30.16b, v30.16b, v1.16b
		and v30.16b, v30.16b, v31.16b
		eor v1.16b, v1.16b, v30.16b
		shl v30.16b, v30.16b, 1
		eor v0.16b, v0.16b, v30.16b

		ushr v30.16b, v2.16b, 1
		eor v30.16b, v30.16b, v3.16b
		and v30.16b, v30.16b, v31.16b
		eor v3.16b, v3.16b, v30.16b
		shl v30.16b, v30.16b, 1
		eor v2.16b, v2.16b, v30.16b

		ushr v30.16b, v4.16b, 1
		eor v30.16b, v30.16b, v5.16b
		and v30.16b, v30.16b, v31.16b
		eor v5.16b, v5.16b, v30.16b
		shl v30.16b, v30.16b, 1
		eor v4.16b, v4.16b, v30.16b

		ushr v30.16b, v6.16b, 1
		eor v30.16b, v30.16b, v7.16b
		and v30.16b, v30.16b, v31.16b
		eor v7.16b, v7.16b, v30.16b
		shl v30.16b, v30.16b, 1
		eor v6.16b, v6.16b, v30.16b

		movi v31.16b, 0x33
		ushr v30.16b, v0.16b, 2
		eor v30.16b, v30.16b, v2.16b
		and v30.16b, v30.16b, v31.16b
		eor v2.16b, v2.16b, v30.16b
		shl v30.16b, v30.16b, 2
		eor v0.16b, v0.16b, v30.16b

		ushr v30.16b, v1.16b, 2
		eor v30.16b, v30.16b, v3.16b
		and v30.16b, v30.16b, v31.16b
		eor v3.16b, v3.16b, v30.16b
		shl v30.16b, v30.16b, 2
		eor v1.16b, v1.16b, v30.16b

		ushr v30.16b, v4.16b, 2
		eor v30.16b, v30.16b, v6.16b
		and v30.16b, v30.16b, v31.16b
		eor v6.16b, v6.16b, v30.16b
		shl v30.16b, v30.16b, 2
		eor v4.16b, v4.16b, v30.16b

		ushr v30.16b, v5.16b, 2
		eor v30.16b, v30.16b, v7.16b
		and v30.16b, v30.16b, v31.16b
		eor v7.16b, v7.16b, v30.16b
		shl v30.16b, v30.16b, 2
		eor v5.16b, v5.16b, v30.16b

		movi v31.16b, 0x0f
		ushr v30.16b, v0.16b, 4
		eor v30.16b, v30.16b, v4.16b
		and v30.16b, v30.16b, v31.16b
		eor v4.16b, v4.16b, v30.16b
		shl v30.16b, v30.16b, 4
		eor v0.16b, v0.16b, v30.16b

		ushr v30.16b, v1.16b, 4
		eor v30.16b, v30.16b, v5.16b
		and v30.16b, v30.16b, v31.16b
		eor v5.16b, v5.16b, v30.16b
		shl v30.16b, v30.16b, 4
		eor v1.16b, v1.16b, v30.16b

		ushr v30.16b, v2.16b, 4
		eor v30.16b, v30.16b, v6.16b
		and v30.16b, v30.16b, v31.16b
		eor v6.16b, v6.16b, v30.16b
		shl v30.16b, v30.16b, 4
		eor v2.16b, v2.16b, v30.16b

		ushr v30.16b, v3.16b, 4
		eor v30.16b, v30.16b, v7.16b
		and v30.16b, v30.16b, v31.16b
		eor v7.16b, v7.16b, v30.16b
		shl v30.16b, v30.16b, 4
		eor v3.16b, v3.16b, v30.16b

		// Initial AddRoundKey (round 0)
		ldrh w10, [x1, 0]
		dup v30.8h, w10
		eor v0.16b, v0.16b, v30.16b
		ldrh w10, [x1, 2]
		dup v30.8h, w10
		eor v1.16b, v1.16b, v30.16b
		ldrh w10, [x1, 4]
		dup v30.8h, w10
		eor v2.16b, v2.16b, v30.16b
		ldrh w10, [x1, 6]
		dup v30.8h, w10
		eor v3.16b, v3.16b, v30.16b
		ldrh w10, [x1, 8]
		dup v30.8h, w10
		eor v4.16b, v4.16b, v30.16b
		ldrh w10, [x1, 10]
		dup v30.8h, w10
		eor v5.16b, v5.16b, v30.16b
		ldrh w10, [x1, 12]
		dup v30.8h, w10
		eor v6.16b, v6.16b, v30.16b
		ldrh w10, [x1, 14]
		dup v30.8h, w10
		eor v7.16b, v7.16b, v30.16b

		// 3. AES Round Loop: x7 = 1 .. rounds
		mov x7, 1
	.round_loop:
		// ---- SubBytes: Boyar-Peralta GF(((2^2)^2)^2) 100% in NEON registers (zero spills!) ----
		// Top Linear Transform U: P[0..7] (v0..v7) -> q[0..7] (v0..v7)
		eor v16.16b, v0.16b, v5.16b
		eor v16.16b, v16.16b, v6.16b
		// v16 = q[5] = p0^p5^p6
		eor v17.16b, v16.16b, v7.16b
		// v17 = q[0]
		eor v18.16b, v16.16b, v1.16b
		// v18 = q[1]
		eor v19.16b, v16.16b, v4.16b
		// v19 = q[2]
		eor v20.16b, v17.16b, v1.16b
		eor v20.16b, v20.16b, v2.16b
		// v20 = q[3]
		eor v21.16b, v0.16b, v1.16b
		eor v21.16b, v21.16b, v2.16b
		eor v21.16b, v21.16b, v3.16b
		eor v21.16b, v21.16b, v6.16b
		// v21 = q[4]
		// q[6] = v0 (p0)
		eor v22.16b, v0.16b, v1.16b
		eor v22.16b, v22.16b, v3.16b
		eor v22.16b, v22.16b, v4.16b
		eor v22.16b, v22.16b, v7.16b
		// v22 = q[7]
		orr v6.16b, v0.16b, v0.16b
		orr v0.16b, v17.16b, v17.16b
		orr v1.16b, v18.16b, v18.16b
		orr v2.16b, v19.16b, v19.16b
		orr v3.16b, v20.16b, v20.16b
		orr v4.16b, v21.16b, v21.16b
		orr v5.16b, v16.16b, v16.16b
		orr v7.16b, v22.16b, v22.16b

		// Step 1: prod[0..3] (v16..v19) = ah * al
		eor v26.16b, v7.16b, v5.16b
		eor v27.16b, v6.16b, v4.16b
		eor v28.16b, v3.16b, v1.16b
		eor v29.16b, v2.16b, v0.16b
		eor v30.16b, v26.16b, v27.16b
		eor v31.16b, v28.16b, v29.16b
		and v30.16b, v30.16b, v31.16b
		and v26.16b, v26.16b, v28.16b
		eor v26.16b, v26.16b, v30.16b
		and v27.16b, v27.16b, v29.16b
		eor v25.16b, v27.16b, v30.16b
		// v25 = tw[1], v24 = tw[0] = v26 ^ v25
		eor v24.16b, v26.16b, v25.16b

		// prod[3] (v19), prod[2] (v18)
		eor v30.16b, v7.16b, v6.16b
		eor v31.16b, v3.16b, v2.16b
		and v30.16b, v30.16b, v31.16b
		and v19.16b, v7.16b, v3.16b
		eor v19.16b, v19.16b, v30.16b
		eor v19.16b, v19.16b, v25.16b
		and v18.16b, v6.16b, v2.16b
		eor v18.16b, v18.16b, v30.16b
		eor v18.16b, v18.16b, v24.16b

		// prod[1] (v17), prod[0] (v16)
		eor v30.16b, v5.16b, v4.16b
		eor v31.16b, v1.16b, v0.16b
		and v30.16b, v30.16b, v31.16b
		and v17.16b, v5.16b, v1.16b
		eor v17.16b, v17.16b, v30.16b
		eor v17.16b, v17.16b, v25.16b
		and v16.16b, v4.16b, v0.16b
		eor v16.16b, v16.16b, v30.16b
		eor v16.16b, v16.16b, v24.16b

		// Step 2: s = ah ^ al; prod ^= s^2 * nu
		eor v26.16b, v4.16b, v0.16b
		eor v27.16b, v5.16b, v1.16b
		eor v28.16b, v6.16b, v2.16b
		eor v29.16b, v7.16b, v3.16b
		eor v16.16b, v16.16b, v26.16b
		eor v17.16b, v17.16b, v27.16b
		eor v17.16b, v17.16b, v26.16b
		eor v18.16b, v18.16b, v29.16b
		eor v18.16b, v18.16b, v27.16b
		eor v19.16b, v19.16b, v28.16b
		eor v19.16b, v19.16b, v26.16b

		// Step 3: d[0..3] (v20..v23) = gf16_inv(prod[0..3])
		eor v26.16b, v19.16b, v17.16b
		eor v27.16b, v18.16b, v16.16b
		eor v27.16b, v27.16b, v26.16b
		eor v30.16b, v19.16b, v18.16b
		eor v31.16b, v17.16b, v16.16b
		and v30.16b, v30.16b, v31.16b
		and v31.16b, v19.16b, v17.16b
		eor v31.16b, v31.16b, v30.16b
		eor v26.16b, v26.16b, v31.16b
		// v26 = e1
		and v31.16b, v18.16b, v16.16b
		eor v31.16b, v31.16b, v30.16b
		eor v27.16b, v27.16b, v31.16b
		// v27 = e0
		// (d[3]=v23, d[2]=v22) = gf4_mul(e0, e1, prod[1], prod[0])
		eor v30.16b, v27.16b, v26.16b
		eor v31.16b, v17.16b, v16.16b
		and v30.16b, v30.16b, v31.16b
		and v23.16b, v27.16b, v17.16b
		eor v23.16b, v23.16b, v30.16b
		and v22.16b, v26.16b, v16.16b
		eor v22.16b, v22.16b, v30.16b
		// (d[1]=v21, d[0]=v20) = gf4_mul(e0, e1, prod[3], prod[2])
		eor v30.16b, v27.16b, v26.16b
		eor v31.16b, v19.16b, v18.16b
		and v30.16b, v30.16b, v31.16b
		and v21.16b, v27.16b, v19.16b
		eor v21.16b, v21.16b, v30.16b
		and v20.16b, v26.16b, v18.16b
		eor v20.16b, v20.16b, v30.16b

		// Step 4: p[4..7] (v16..v19) = d * al (al = q[0..3] in v0..v3)
		eor v26.16b, v23.16b, v21.16b
		eor v27.16b, v22.16b, v20.16b
		eor v28.16b, v3.16b, v1.16b
		eor v29.16b, v2.16b, v0.16b
		eor v30.16b, v26.16b, v27.16b
		eor v31.16b, v28.16b, v29.16b
		and v30.16b, v30.16b, v31.16b
		and v26.16b, v26.16b, v28.16b
		eor v26.16b, v26.16b, v30.16b
		and v27.16b, v27.16b, v29.16b
		eor v25.16b, v27.16b, v30.16b
		eor v24.16b, v26.16b, v25.16b

		eor v30.16b, v23.16b, v22.16b
		eor v31.16b, v3.16b, v2.16b
		and v30.16b, v30.16b, v31.16b
		and v19.16b, v23.16b, v3.16b
		eor v19.16b, v19.16b, v30.16b
		eor v19.16b, v19.16b, v25.16b
		and v18.16b, v22.16b, v2.16b
		eor v18.16b, v18.16b, v30.16b
		eor v18.16b, v18.16b, v24.16b

		eor v30.16b, v21.16b, v20.16b
		eor v31.16b, v1.16b, v0.16b
		and v30.16b, v30.16b, v31.16b
		and v17.16b, v21.16b, v1.16b
		eor v17.16b, v17.16b, v30.16b
		eor v17.16b, v17.16b, v25.16b
		and v16.16b, v20.16b, v0.16b
		eor v16.16b, v16.16b, v30.16b
		eor v16.16b, v16.16b, v24.16b

		// Step 5: p[0..3] (v0..v3) = d * ah (ah = q[4..7] in v4..v7)
		eor v26.16b, v23.16b, v21.16b
		eor v27.16b, v22.16b, v20.16b
		eor v28.16b, v7.16b, v5.16b
		eor v29.16b, v6.16b, v4.16b
		eor v30.16b, v26.16b, v27.16b
		eor v31.16b, v28.16b, v29.16b
		and v30.16b, v30.16b, v31.16b
		and v26.16b, v26.16b, v28.16b
		eor v26.16b, v26.16b, v30.16b
		and v27.16b, v27.16b, v29.16b
		eor v25.16b, v27.16b, v30.16b
		eor v24.16b, v26.16b, v25.16b

		eor v30.16b, v23.16b, v22.16b
		eor v31.16b, v7.16b, v6.16b
		and v30.16b, v30.16b, v31.16b
		and v3.16b, v23.16b, v7.16b
		eor v3.16b, v3.16b, v30.16b
		eor v3.16b, v3.16b, v25.16b
		and v2.16b, v22.16b, v6.16b
		eor v2.16b, v2.16b, v30.16b
		eor v2.16b, v2.16b, v24.16b

		eor v30.16b, v21.16b, v20.16b
		eor v31.16b, v5.16b, v4.16b
		and v30.16b, v30.16b, v31.16b
		and v1.16b, v21.16b, v5.16b
		eor v1.16b, v1.16b, v30.16b
		eor v1.16b, v1.16b, v25.16b
		and v0.16b, v20.16b, v4.16b
		eor v0.16b, v0.16b, v30.16b
		eor v0.16b, v0.16b, v24.16b

		// Move p[4..7] from v16..v19 into v4..v7
		orr v4.16b, v16.16b, v16.16b
		orr v5.16b, v17.16b, v17.16b
		orr v6.16b, v18.16b, v18.16b
		orr v7.16b, v19.16b, v19.16b

		// Bottom Linear Transform B_fwd ^ 0x63: p[0..7] -> out[0..7]
		movi v31.16b, 0xff
		eor v16.16b, v0.16b, v5.16b
		eor v16.16b, v16.16b, v31.16b
		eor v17.16b, v3.16b, v7.16b
		eor v18.16b, v2.16b, v4.16b
		eor v19.16b, v16.16b, v2.16b
		eor v20.16b, v16.16b, v1.16b
		eor v21.16b, v18.16b, v1.16b
		eor v21.16b, v21.16b, v6.16b
		eor v21.16b, v21.16b, v7.16b
		eor v22.16b, v17.16b, v1.16b
		eor v3.16b, v22.16b, v0.16b
		eor v3.16b, v3.16b, v2.16b
		eor v5.16b, v18.16b, v31.16b
		eor v6.16b, v17.16b, v31.16b
		eor v7.16b, v1.16b, v7.16b
		orr v0.16b, v19.16b, v19.16b
		orr v1.16b, v20.16b, v20.16b
		orr v2.16b, v21.16b, v21.16b
		orr v4.16b, v22.16b, v22.16b

		// ---- ShiftRows on u16 lanes (v0..v7) ----
		mov w10, 0x1111
		dup v24.8h, w10
		mov w10, 0x0222
		dup v25.8h, w10
		mov w10, 0x2000
		dup v26.8h, w10
		mov w10, 0x4444
		dup v27.8h, w10
		mov w10, 0x8880
		dup v28.8h, w10

		// Plane 0
		and v29.16b, v0.16b, v24.16b
		ushr v30.8h, v0.8h, 4
		and v30.16b, v30.16b, v25.16b
		orr v29.16b, v29.16b, v30.16b
		shl v30.8h, v0.8h, 12
		and v30.16b, v30.16b, v26.16b
		orr v29.16b, v29.16b, v30.16b
		rev16 v30.16b, v0.16b
		and v30.16b, v30.16b, v27.16b
		orr v29.16b, v29.16b, v30.16b
		shl v30.8h, v0.8h, 4
		and v30.16b, v30.16b, v28.16b
		orr v29.16b, v29.16b, v30.16b
		ushr v30.8h, v0.8h, 15
		shl v30.8h, v30.8h, 3
		orr v0.16b, v29.16b, v30.16b

		// Plane 1
		and v29.16b, v1.16b, v24.16b
		ushr v30.8h, v1.8h, 4
		and v30.16b, v30.16b, v25.16b
		orr v29.16b, v29.16b, v30.16b
		shl v30.8h, v1.8h, 12
		and v30.16b, v30.16b, v26.16b
		orr v29.16b, v29.16b, v30.16b
		rev16 v30.16b, v1.16b
		and v30.16b, v30.16b, v27.16b
		orr v29.16b, v29.16b, v30.16b
		shl v30.8h, v1.8h, 4
		and v30.16b, v30.16b, v28.16b
		orr v29.16b, v29.16b, v30.16b
		ushr v30.8h, v1.8h, 15
		shl v30.8h, v30.8h, 3
		orr v1.16b, v29.16b, v30.16b

		// Plane 2
		and v29.16b, v2.16b, v24.16b
		ushr v30.8h, v2.8h, 4
		and v30.16b, v30.16b, v25.16b
		orr v29.16b, v29.16b, v30.16b
		shl v30.8h, v2.8h, 12
		and v30.16b, v30.16b, v26.16b
		orr v29.16b, v29.16b, v30.16b
		rev16 v30.16b, v2.16b
		and v30.16b, v30.16b, v27.16b
		orr v29.16b, v29.16b, v30.16b
		shl v30.8h, v2.8h, 4
		and v30.16b, v30.16b, v28.16b
		orr v29.16b, v29.16b, v30.16b
		ushr v30.8h, v2.8h, 15
		shl v30.8h, v30.8h, 3
		orr v2.16b, v29.16b, v30.16b

		// Plane 3
		and v29.16b, v3.16b, v24.16b
		ushr v30.8h, v3.8h, 4
		and v30.16b, v30.16b, v25.16b
		orr v29.16b, v29.16b, v30.16b
		shl v30.8h, v3.8h, 12
		and v30.16b, v30.16b, v26.16b
		orr v29.16b, v29.16b, v30.16b
		rev16 v30.16b, v3.16b
		and v30.16b, v30.16b, v27.16b
		orr v29.16b, v29.16b, v30.16b
		shl v30.8h, v3.8h, 4
		and v30.16b, v30.16b, v28.16b
		orr v29.16b, v29.16b, v30.16b
		ushr v30.8h, v3.8h, 15
		shl v30.8h, v30.8h, 3
		orr v3.16b, v29.16b, v30.16b

		// Plane 4
		and v29.16b, v4.16b, v24.16b
		ushr v30.8h, v4.8h, 4
		and v30.16b, v30.16b, v25.16b
		orr v29.16b, v29.16b, v30.16b
		shl v30.8h, v4.8h, 12
		and v30.16b, v30.16b, v26.16b
		orr v29.16b, v29.16b, v30.16b
		rev16 v30.16b, v4.16b
		and v30.16b, v30.16b, v27.16b
		orr v29.16b, v29.16b, v30.16b
		shl v30.8h, v4.8h, 4
		and v30.16b, v30.16b, v28.16b
		orr v29.16b, v29.16b, v30.16b
		ushr v30.8h, v4.8h, 15
		shl v30.8h, v30.8h, 3
		orr v4.16b, v29.16b, v30.16b

		// Plane 5
		and v29.16b, v5.16b, v24.16b
		ushr v30.8h, v5.8h, 4
		and v30.16b, v30.16b, v25.16b
		orr v29.16b, v29.16b, v30.16b
		shl v30.8h, v5.8h, 12
		and v30.16b, v30.16b, v26.16b
		orr v29.16b, v29.16b, v30.16b
		rev16 v30.16b, v5.16b
		and v30.16b, v30.16b, v27.16b
		orr v29.16b, v29.16b, v30.16b
		shl v30.8h, v5.8h, 4
		and v30.16b, v30.16b, v28.16b
		orr v29.16b, v29.16b, v30.16b
		ushr v30.8h, v5.8h, 15
		shl v30.8h, v30.8h, 3
		orr v5.16b, v29.16b, v30.16b

		// Plane 6
		and v29.16b, v6.16b, v24.16b
		ushr v30.8h, v6.8h, 4
		and v30.16b, v30.16b, v25.16b
		orr v29.16b, v29.16b, v30.16b
		shl v30.8h, v6.8h, 12
		and v30.16b, v30.16b, v26.16b
		orr v29.16b, v29.16b, v30.16b
		rev16 v30.16b, v6.16b
		and v30.16b, v30.16b, v27.16b
		orr v29.16b, v29.16b, v30.16b
		shl v30.8h, v6.8h, 4
		and v30.16b, v30.16b, v28.16b
		orr v29.16b, v29.16b, v30.16b
		ushr v30.8h, v6.8h, 15
		shl v30.8h, v30.8h, 3
		orr v6.16b, v29.16b, v30.16b

		// Plane 7
		and v29.16b, v7.16b, v24.16b
		ushr v30.8h, v7.8h, 4
		and v30.16b, v30.16b, v25.16b
		orr v29.16b, v29.16b, v30.16b
		shl v30.8h, v7.8h, 12
		and v30.16b, v30.16b, v26.16b
		orr v29.16b, v29.16b, v30.16b
		rev16 v30.16b, v7.16b
		and v30.16b, v30.16b, v27.16b
		orr v29.16b, v29.16b, v30.16b
		shl v30.8h, v7.8h, 4
		and v30.16b, v30.16b, v28.16b
		orr v29.16b, v29.16b, v30.16b
		ushr v30.8h, v7.8h, 15
		shl v30.8h, v30.8h, 3
		orr v7.16b, v29.16b, v30.16b

		// Skip MixColumns on final round
		cmp x7, x6
		b.eq .add_rk

		// ---- MixColumns 100% in NEON registers (A[0..7] in v16..v23) ----
		movi v24.16b, 0x77
		movi v25.16b, 0x88
		movi v26.16b, 0x33
		movi v27.16b, 0xcc

		ushr v28.8h, v0.8h, 1
		and v28.16b, v28.16b, v24.16b
		shl v29.8h, v0.8h, 3
		and v29.16b, v29.16b, v25.16b
		orr v28.16b, v28.16b, v29.16b
		eor v16.16b, v0.16b, v28.16b
		ushr v30.8h, v16.8h, 2
		and v30.16b, v30.16b, v26.16b
		shl v31.8h, v16.8h, 2
		and v31.16b, v31.16b, v27.16b
		orr v30.16b, v30.16b, v31.16b
		eor v0.16b, v28.16b, v30.16b

		ushr v28.8h, v1.8h, 1
		and v28.16b, v28.16b, v24.16b
		shl v29.8h, v1.8h, 3
		and v29.16b, v29.16b, v25.16b
		orr v28.16b, v28.16b, v29.16b
		eor v17.16b, v1.16b, v28.16b
		ushr v30.8h, v17.8h, 2
		and v30.16b, v30.16b, v26.16b
		shl v31.8h, v17.8h, 2
		and v31.16b, v31.16b, v27.16b
		orr v30.16b, v30.16b, v31.16b
		eor v1.16b, v28.16b, v30.16b

		ushr v28.8h, v2.8h, 1
		and v28.16b, v28.16b, v24.16b
		shl v29.8h, v2.8h, 3
		and v29.16b, v29.16b, v25.16b
		orr v28.16b, v28.16b, v29.16b
		eor v18.16b, v2.16b, v28.16b
		ushr v30.8h, v18.8h, 2
		and v30.16b, v30.16b, v26.16b
		shl v31.8h, v18.8h, 2
		and v31.16b, v31.16b, v27.16b
		orr v30.16b, v30.16b, v31.16b
		eor v2.16b, v28.16b, v30.16b

		ushr v28.8h, v3.8h, 1
		and v28.16b, v28.16b, v24.16b
		shl v29.8h, v3.8h, 3
		and v29.16b, v29.16b, v25.16b
		orr v28.16b, v28.16b, v29.16b
		eor v19.16b, v3.16b, v28.16b
		ushr v30.8h, v19.8h, 2
		and v30.16b, v30.16b, v26.16b
		shl v31.8h, v19.8h, 2
		and v31.16b, v31.16b, v27.16b
		orr v30.16b, v30.16b, v31.16b
		eor v3.16b, v28.16b, v30.16b

		ushr v28.8h, v4.8h, 1
		and v28.16b, v28.16b, v24.16b
		shl v29.8h, v4.8h, 3
		and v29.16b, v29.16b, v25.16b
		orr v28.16b, v28.16b, v29.16b
		eor v20.16b, v4.16b, v28.16b
		ushr v30.8h, v20.8h, 2
		and v30.16b, v30.16b, v26.16b
		shl v31.8h, v20.8h, 2
		and v31.16b, v31.16b, v27.16b
		orr v30.16b, v30.16b, v31.16b
		eor v4.16b, v28.16b, v30.16b

		ushr v28.8h, v5.8h, 1
		and v28.16b, v28.16b, v24.16b
		shl v29.8h, v5.8h, 3
		and v29.16b, v29.16b, v25.16b
		orr v28.16b, v28.16b, v29.16b
		eor v21.16b, v5.16b, v28.16b
		ushr v30.8h, v21.8h, 2
		and v30.16b, v30.16b, v26.16b
		shl v31.8h, v21.8h, 2
		and v31.16b, v31.16b, v27.16b
		orr v30.16b, v30.16b, v31.16b
		eor v5.16b, v28.16b, v30.16b

		ushr v28.8h, v6.8h, 1
		and v28.16b, v28.16b, v24.16b
		shl v29.8h, v6.8h, 3
		and v29.16b, v29.16b, v25.16b
		orr v28.16b, v28.16b, v29.16b
		eor v22.16b, v6.16b, v28.16b
		ushr v30.8h, v22.8h, 2
		and v30.16b, v30.16b, v26.16b
		shl v31.8h, v22.8h, 2
		and v31.16b, v31.16b, v27.16b
		orr v30.16b, v30.16b, v31.16b
		eor v6.16b, v28.16b, v30.16b

		ushr v28.8h, v7.8h, 1
		and v28.16b, v28.16b, v24.16b
		shl v29.8h, v7.8h, 3
		and v29.16b, v29.16b, v25.16b
		orr v28.16b, v28.16b, v29.16b
		eor v23.16b, v7.16b, v28.16b
		ushr v30.8h, v23.8h, 2
		and v30.16b, v30.16b, v26.16b
		shl v31.8h, v23.8h, 2
		and v31.16b, v31.16b, v27.16b
		orr v30.16b, v30.16b, v31.16b
		eor v7.16b, v28.16b, v30.16b

		// Combine xtime(A) ^ B (v16..v23 = A[0..7])
		eor v0.16b, v0.16b, v23.16b
		eor v1.16b, v1.16b, v23.16b
		eor v1.16b, v1.16b, v16.16b
		eor v2.16b, v2.16b, v17.16b
		eor v3.16b, v3.16b, v23.16b
		eor v3.16b, v3.16b, v18.16b
		eor v4.16b, v4.16b, v23.16b
		eor v4.16b, v4.16b, v19.16b
		eor v5.16b, v5.16b, v20.16b
		eor v6.16b, v6.16b, v21.16b
		eor v7.16b, v7.16b, v22.16b

	.add_rk:
		// ---- AddRoundKey(x7) ----
		lsl x11, x7, 4
		add x11, x1, x11
		ldrh w10, [x11, 0]
		dup v30.8h, w10
		eor v0.16b, v0.16b, v30.16b
		ldrh w10, [x11, 2]
		dup v30.8h, w10
		eor v1.16b, v1.16b, v30.16b
		ldrh w10, [x11, 4]
		dup v30.8h, w10
		eor v2.16b, v2.16b, v30.16b
		ldrh w10, [x11, 6]
		dup v30.8h, w10
		eor v3.16b, v3.16b, v30.16b
		ldrh w10, [x11, 8]
		dup v30.8h, w10
		eor v4.16b, v4.16b, v30.16b
		ldrh w10, [x11, 10]
		dup v30.8h, w10
		eor v5.16b, v5.16b, v30.16b
		ldrh w10, [x11, 12]
		dup v30.8h, w10
		eor v6.16b, v6.16b, v30.16b
		ldrh w10, [x11, 14]
		dup v30.8h, w10
		eor v7.16b, v7.16b, v30.16b

		add x7, x7, 1
		cmp x7, x6
		b.ls .round_loop

		// 4. Un-bitslice P[0..7] -> 8 blocks, XOR with src -> dst
		//    Step 4a: 3-stage 8x8 bit-matrix transpose in-place on v0..v7
		movi v31.16b, 0x55
		ushr v30.16b, v0.16b, 1
		eor v30.16b, v30.16b, v1.16b
		and v30.16b, v30.16b, v31.16b
		eor v1.16b, v1.16b, v30.16b
		shl v30.16b, v30.16b, 1
		eor v0.16b, v0.16b, v30.16b

		ushr v30.16b, v2.16b, 1
		eor v30.16b, v30.16b, v3.16b
		and v30.16b, v30.16b, v31.16b
		eor v3.16b, v3.16b, v30.16b
		shl v30.16b, v30.16b, 1
		eor v2.16b, v2.16b, v30.16b

		ushr v30.16b, v4.16b, 1
		eor v30.16b, v30.16b, v5.16b
		and v30.16b, v30.16b, v31.16b
		eor v5.16b, v5.16b, v30.16b
		shl v30.16b, v30.16b, 1
		eor v4.16b, v4.16b, v30.16b

		ushr v30.16b, v6.16b, 1
		eor v30.16b, v30.16b, v7.16b
		and v30.16b, v30.16b, v31.16b
		eor v7.16b, v7.16b, v30.16b
		shl v30.16b, v30.16b, 1
		eor v6.16b, v6.16b, v30.16b

		movi v31.16b, 0x33
		ushr v30.16b, v0.16b, 2
		eor v30.16b, v30.16b, v2.16b
		and v30.16b, v30.16b, v31.16b
		eor v2.16b, v2.16b, v30.16b
		shl v30.16b, v30.16b, 2
		eor v0.16b, v0.16b, v30.16b

		ushr v30.16b, v1.16b, 2
		eor v30.16b, v30.16b, v3.16b
		and v30.16b, v30.16b, v31.16b
		eor v3.16b, v3.16b, v30.16b
		shl v30.16b, v30.16b, 2
		eor v1.16b, v1.16b, v30.16b

		ushr v30.16b, v4.16b, 2
		eor v30.16b, v30.16b, v6.16b
		and v30.16b, v30.16b, v31.16b
		eor v6.16b, v6.16b, v30.16b
		shl v30.16b, v30.16b, 2
		eor v4.16b, v4.16b, v30.16b

		ushr v30.16b, v5.16b, 2
		eor v30.16b, v30.16b, v7.16b
		and v30.16b, v30.16b, v31.16b
		eor v7.16b, v7.16b, v30.16b
		shl v30.16b, v30.16b, 2
		eor v5.16b, v5.16b, v30.16b

		movi v31.16b, 0x0f
		ushr v30.16b, v0.16b, 4
		eor v30.16b, v30.16b, v4.16b
		and v30.16b, v30.16b, v31.16b
		eor v4.16b, v4.16b, v30.16b
		shl v30.16b, v30.16b, 4
		eor v0.16b, v0.16b, v30.16b

		ushr v30.16b, v1.16b, 4
		eor v30.16b, v30.16b, v5.16b
		and v30.16b, v30.16b, v31.16b
		eor v5.16b, v5.16b, v30.16b
		shl v30.16b, v30.16b, 4
		eor v1.16b, v1.16b, v30.16b

		ushr v30.16b, v2.16b, 4
		eor v30.16b, v30.16b, v6.16b
		and v30.16b, v30.16b, v31.16b
		eor v6.16b, v6.16b, v30.16b
		shl v30.16b, v30.16b, 4
		eor v2.16b, v2.16b, v30.16b

		ushr v30.16b, v3.16b, 4
		eor v30.16b, v30.16b, v7.16b
		and v30.16b, v30.16b, v31.16b
		eor v7.16b, v7.16b, v30.16b
		shl v30.16b, v30.16b, 4
		eor v3.16b, v3.16b, v30.16b

		// Step 4b: 3-stage 8x8 byte transpose -> v16..v23 = Blocks 0..7
		zip1 v16.16b, v0.16b, v1.16b
		zip2 v17.16b, v0.16b, v1.16b
		zip1 v18.16b, v2.16b, v3.16b
		zip2 v19.16b, v2.16b, v3.16b
		zip1 v20.16b, v4.16b, v5.16b
		zip2 v21.16b, v4.16b, v5.16b
		zip1 v22.16b, v6.16b, v7.16b
		zip2 v23.16b, v6.16b, v7.16b

		zip1 v0.8h, v16.8h, v18.8h
		zip2 v1.8h, v16.8h, v18.8h
		zip1 v2.8h, v17.8h, v19.8h
		zip2 v3.8h, v17.8h, v19.8h
		zip1 v4.8h, v20.8h, v22.8h
		zip2 v5.8h, v20.8h, v22.8h
		zip1 v6.8h, v21.8h, v23.8h
		zip2 v7.8h, v21.8h, v23.8h

		zip1 v16.4s, v0.4s, v4.4s
		zip2 v17.4s, v0.4s, v4.4s
		zip1 v18.4s, v1.4s, v5.4s
		zip2 v19.4s, v1.4s, v5.4s
		zip1 v20.4s, v2.4s, v6.4s
		zip2 v21.4s, v2.4s, v6.4s
		zip1 v22.4s, v3.4s, v7.4s
		zip2 v23.4s, v3.4s, v7.4s

		// Step 4c: XOR 8 keystream blocks with src[0..127] -> dst[0..127]
		ldr q0, [x3, 0]
		eor v16.16b, v16.16b, v0.16b
		str q16, [x4, 0]
		ldr q1, [x3, 16]
		eor v17.16b, v17.16b, v1.16b
		str q17, [x4, 16]
		ldr q2, [x3, 32]
		eor v18.16b, v18.16b, v2.16b
		str q18, [x4, 32]
		ldr q3, [x3, 48]
		eor v19.16b, v19.16b, v3.16b
		str q19, [x4, 48]
		ldr q4, [x3, 64]
		eor v20.16b, v20.16b, v4.16b
		str q20, [x4, 64]
		ldr q5, [x3, 80]
		eor v21.16b, v21.16b, v5.16b
		str q21, [x4, 80]
		ldr q6, [x3, 96]
		eor v22.16b, v22.16b, v6.16b
		str q22, [x4, 96]
		ldr q7, [x3, 112]
		eor v23.16b, v23.16b, v7.16b
		str q23, [x4, 112]

		add x3, x3, 128
		add x4, x4, 128
		sub x5, x5, 128
		b .batch_loop

	.batch_done:
		str x3, [x0, _AesSimdBatch.src]
		str x4, [x0, _AesSimdBatch.dst]
		str x5, [x0, _AesSimdBatch.rem]

		// Scrub 128B stack ctr_buf and all caller-saved NEON registers
		movi v0.16b, 0
		str q0, [sp, 0]
		str q0, [sp, 16]
		str q0, [sp, 32]
		str q0, [sp, 48]
		str q0, [sp, 64]
		str q0, [sp, 80]
		str q0, [sp, 96]
		str q0, [sp, 112]
		movi v1.16b, 0
		movi v2.16b, 0
		movi v3.16b, 0
		movi v4.16b, 0
		movi v5.16b, 0
		movi v6.16b, 0
		movi v7.16b, 0
		movi v16.16b, 0
		movi v17.16b, 0
		movi v18.16b, 0
		movi v19.16b, 0
		movi v20.16b, 0
		movi v21.16b, 0
		movi v22.16b, 0
		movi v23.16b, 0
		movi v24.16b, 0
		movi v25.16b, 0
		movi v26.16b, 0
		movi v27.16b, 0
		movi v28.16b, 0
		movi v29.16b, 0
		movi v30.16b, 0
		movi v31.16b, 0
		add sp, sp, 128
		ret

		// ---- Public: ctr_xor_asimd(p: *const aes.AesModeParams): bool ----
		align 4
	ctr_xor_asimd:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let prm @ abi.s0, key_p @ abi.s1, rk_p @ abi.s2, ctr_p @ abi.s3, nr_s @ abi.s4

			if a0 == 0 then
				rv = 0
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rk_bp: u16[120], ctr: u8[16], batch: u8[48], tail: u8[40]), align 16
				prm := a0
				key_p = mem64[prm + aes.AesModeParams.key]
				a1 = mem64[prm + aes.AesModeParams.iv]
				a2 = mem64[prm + aes.AesModeParams.len]

				// Validate key, rounds in {10,12,14}, and iv != 0
				rv = 0
				if key_p ~= 0 then
					if a1 ~= 0 then
						nr_s = mem32[key_p + aes.AesKey.rounds]
						if nr_s == 10 then
							rv = 1
						end
						if nr_s == 12 then
							rv = 1
						end
						if nr_s == 14 then
							rv = 1
						end
					end
				end

				if rv == 1 then
					if a2 >u 0 then
						t0 = mem64[prm + aes.AesModeParams.src]
						t1 = mem64[prm + aes.AesModeParams.dst]
						if t0 == 0 then
							rv = 0
						end
						if t1 == 0 then
							rv = 0
						end
						if rv == 1 then
							if a2 <u 128 then
								// Small buffer: delegate directly to scalar aes.ctr_xor
								a0 := prm
								invoke aes.ctr_xor
							else
								// Copy iv[0..15] into local ctr
								addr_stack @ctr_p, frame.ctr
								t0 = mem64[a1 + 0]
								mem64[ctr_p + 0] = t0
								t0 = mem64[a1 + 8]
								mem64[ctr_p + 8] = t0

								// Pre-bitslice all (nr_s + 1) round keys into rk_bp[0..8*(nr+1)-1]
								addr_stack @rk_p, frame.rk_bp
								a0 = 0
								while a0 <=u nr_s do
									a2 = a0
									a2 <<= 4
									a2 += rk_p
									t0 = 0
									mem64[a2 + 0] = t0
									mem64[a2 + 8] = t0

									a3 = 16
									while a3 >u 0 do
										a3 -= 1
										t0 = a3
										t0 >>= 2
										t1 = a0
										t1 <<= 2
										t0 += t1
										t0 = mem32[key_p + t0 * 4]
										t1 = a3
										t1 &= 3
										t1 ^= 3
										t1 <<= 3
										if t1 == 24 then
											t0:32 >>= 24
										elseif t1 == 16 then
											t0:32 >>= 16
										elseif t1 == 8 then
											t0:32 >>= 8
										end

										t1 = mem16[a2 + 0]
										t1 <<= 1
										a1 = t0
										a1 &= 1
										t1 |= a1
										mem16[a2 + 0] = t1
										t0 >>= 1

										t1 = mem16[a2 + 2]
										t1 <<= 1
										a1 = t0
										a1 &= 1
										t1 |= a1
										mem16[a2 + 2] = t1
										t0 >>= 1

										t1 = mem16[a2 + 4]
										t1 <<= 1
										a1 = t0
										a1 &= 1
										t1 |= a1
										mem16[a2 + 4] = t1
										t0 >>= 1

										t1 = mem16[a2 + 6]
										t1 <<= 1
										a1 = t0
										a1 &= 1
										t1 |= a1
										mem16[a2 + 6] = t1
										t0 >>= 1

										t1 = mem16[a2 + 8]
										t1 <<= 1
										a1 = t0
										a1 &= 1
										t1 |= a1
										mem16[a2 + 8] = t1
										t0 >>= 1

										t1 = mem16[a2 + 10]
										t1 <<= 1
										a1 = t0
										a1 &= 1
										t1 |= a1
										mem16[a2 + 10] = t1
										t0 >>= 1

										t1 = mem16[a2 + 12]
										t1 <<= 1
										a1 = t0
										a1 &= 1
										t1 |= a1
										mem16[a2 + 12] = t1
										t0 >>= 1

										t1 = mem16[a2 + 14]
										t1 <<= 1
										a1 = t0
										a1 &= 1
										t1 |= a1
										mem16[a2 + 14] = t1
									end
									a0 += 1
								end

								// Populate batch descriptor and run ASIMD 8-block loop
								addr_stack @a0, frame.batch
								mem64[a0 + _AesSimdBatch.rk_bp] = rk_p
								mem64[a0 + _AesSimdBatch.ctr] = ctr_p
								t0 = mem64[prm + aes.AesModeParams.src]
								mem64[a0 + _AesSimdBatch.src] = t0
								t0 = mem64[prm + aes.AesModeParams.dst]
								mem64[a0 + _AesSimdBatch.dst] = t0
								t0 = mem64[prm + aes.AesModeParams.len]
								mem64[a0 + _AesSimdBatch.rem] = t0
								mem64[a0 + _AesSimdBatch.rounds] = nr_s
								invoke _aes_ctr_loop_asimd

								// Write updated counter back to p.iv[0..15]
								a1 = mem64[prm + aes.AesModeParams.iv]
								t0 = mem64[ctr_p + 0]
								mem64[a1 + 0] = t0
								t0 = mem64[ctr_p + 8]
								mem64[a1 + 8] = t0

								// Scrub round-key bit-planes and local counter
								a0 := rk_p
								a1 = 240
								invoke ct.memzero
								a0 := ctr_p
								a1 = 16
								invoke ct.memzero

								// Process remaining < 128 tail bytes via scalar aes.ctr_xor
								addr_stack @a1, frame.batch
								t0 = mem64[a1 + _AesSimdBatch.rem]
								if t0 >u 0 then
									addr_stack @a0, frame.tail
									mem64[a0 + aes.AesModeParams.key] = key_p
									t1 = mem64[prm + aes.AesModeParams.iv]
									mem64[a0 + aes.AesModeParams.iv] = t1
									t1 = mem64[a1 + _AesSimdBatch.src]
									mem64[a0 + aes.AesModeParams.src] = t1
									t1 = mem64[a1 + _AesSimdBatch.dst]
									mem64[a0 + aes.AesModeParams.dst] = t1
									mem64[a0 + aes.AesModeParams.len] = t0
									invoke aes.ctr_xor
								else
									rv = 1
								end
							end
						end
					end
				end
			end
			ret
		end
	end
end

// ============================================================================
// Portable Runtime Auto-Dispatch (region text_dispatch, pure GP, zero ignores)
// ============================================================================

if_arch x86_64
	if_abi win64_x64
		contract _cb_ctr_xor
			callback
				inputs abi.arg0
				outputs abi.ret0
				clobbers abi.volatile_gp, ymm0..ymm5, flags
				stack_max 1488
				stack_net 0
			end

			// hydro: function ctr_xor_auto(p: *const aes.AesModeParams): bool
			contract ctr_xor_auto
				inputs abi.arg0
				outputs abi.ret0
				clobbers abi.volatile_gp, ymm0..ymm5, flags
				stack_max 1584
				stack_net 0
			end
		else
			contract _cb_ctr_xor
				callback
					inputs abi.arg0
					outputs abi.ret0
					clobbers abi.volatile_gp, ymm0..ymm15, flags
					stack_max 1328
					stack_net 0
				end

				// hydro: function ctr_xor_auto(p: *const aes.AesModeParams): bool
				contract ctr_xor_auto
					inputs abi.arg0
					outputs abi.ret0
					clobbers abi.volatile_gp, ymm0..ymm15, flags
					stack_max 1408
					stack_net 0
				end
			end
		else
			contract _cb_ctr_xor
				callback
					inputs abi.arg0
					outputs abi.ret0
					clobbers abi.volatile_gp, v0..v7, v16..v31, flags
					stack_max 864
					stack_net 0
				end

				// hydro: function ctr_xor_auto(p: *const aes.AesModeParams): bool
				contract ctr_xor_auto
					inputs abi.arg0
					outputs abi.ret0
					clobbers abi.volatile_gp, v0..v7, v16..v31, flags
					stack_max 944
					stack_net 0
				end
			end

			region text_dispatch, exec, align=16

			// ---- Public: ctr_xor_auto(p: *const aes.AesModeParams): bool ----
			// Selects AVX2 (x86-64 with AVX2) / ASIMD (AArch64) / scalar aes.ctr_xor at runtime.
			align 4
			ctr_xor_auto:
				if_arch x86_64
					do
						let a0 @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
						let prm_s @ abi.s0, tbl_p @ abi.s1, fn_p @ abi.t0

						frame save abi.lr, abi.s0, abi.s1, locals(tbl: u8[32]), align 16
							prm_s := a0
							addr_stack @tbl_p, frame.tbl
							addr @t0, aes.ctr_xor
							mem64[tbl_p + disp.SimdDispatch.fn_baseline] = t0
							addr @t0, ctr_xor_avx2
							mem64[tbl_p + disp.SimdDispatch.fn_avx2] = t0
							t0 = 0
							mem64[tbl_p + disp.SimdDispatch.fn_avx2_fma] = t0
							mem64[tbl_p + disp.SimdDispatch._pad] = t0

							a0 := tbl_p
							invoke disp.select_host
							fn_p := rv
							a0 := prm_s
							invoke_ind @fn_p // advise:contract _cb_ctr_xor
						end
						ret
					end
			elseif_arch aarch64
				do
					let a0 @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
					let prm_s @ abi.s0, tbl_p @ abi.s1, fn_p @ abi.t0

					frame save abi.lr, abi.s0, abi.s1, locals(tbl: u8[32]), align 16
						prm_s := a0
						addr_stack @tbl_p, frame.tbl
						addr @t0, ctr_xor_asimd
						mem64[tbl_p + disp.SimdDispatch.fn_baseline] = t0
						t0 = 0
						mem64[tbl_p + disp.SimdDispatch.fn_avx2] = t0
						mem64[tbl_p + disp.SimdDispatch.fn_avx2_fma] = t0
						mem64[tbl_p + disp.SimdDispatch._pad] = t0

						a0 := tbl_p
						invoke disp.select_host
						fn_p := rv
						a0 := prm_s
						invoke_ind @fn_p // advise:contract _cb_ctr_xor
					end
					ret
				end
				end

			end
