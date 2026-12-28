// tests/test_whismur_reduce.asm — Dual-arch runtime verification for std/audio/whismur_reduce.hydro
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/audio/whismur_types.asm" as wt
import "std/audio/whismur_reduce.hydro" as wr

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_F32_ZERO       = 0x00000000
_F32_NEG_ZERO   = 0x80000000
_F32_QUARTER    = 0x3E800000
_F32_NEG_QTR    = 0xBE800000
_F32_HALF       = 0x3F000000
_F32_NEG_HALF   = 0xBF000000
_F32_THREE_QTR  = 0x3F400000
_F32_NEG_3QTR   = 0xBF400000
_F32_ONE        = 0x3F800000
_F32_NEG_ONE    = 0xBF800000
_F32_ONE_HALF   = 0x3FC00000
_F32_NEG_TWO    = 0xC0000000
_F32_EPS_2M24   = 0x33800000
_F32_POS_HUGE   = 0x7F61B0D7
_F32_NEG_HUGE   = 0xFF61B0D7
_F32_POS_INF    = 0x7F800000
_F32_NEG_INF    = 0xFF800000
_F32_QNAN       = 0x7FC00000
_F32_SNAN       = 0x7F800001
_F32_NEG_QNAN   = 0xFFC00001
_SENTINEL       = 0xDEADBEEF
_GUARD          = 0xCAFEBABE

_fail:
	do
		sys_trap sys.SYS_EXIT
		ret
	end

// Helper: assert_eq32(got @ arg0, expected @ arg1, err_code @ arg2)
_assert_eq32:
	do
		let got @ abi.arg0, expected @ abi.arg1, code @ abi.arg2
		if got:32 ~= expected:32 then
			got = code
			invoke _fail
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, pd @ abi.s3

		// ---- Test 1: samples == 0 leaves dst untouched and does not dereference lanes ----
		addr.near @pd, dst_buf
		movi @a0, _SENTINEL
		mem32[pd] = a0:32
		a0 = 0
		a1 = 2
		a2 = pd
		a3 = 0
		invoke wr.reduce

		a0 = mem32[pd]
		movi @a1, _SENTINEL
		a2 = 1
		invoke _assert_eq32

		// ---- Test 2: count == 0 zeroes dst[0..3] and preserves guard at dst[4] ----
		movi @a0, _SENTINEL
		mem32[pd + 0] = a0:32
		mem32[pd + 4] = a0:32
		mem32[pd + 8] = a0:32
		mem32[pd + 12] = a0:32
		movi @a0, _GUARD
		mem32[pd + 16] = a0:32

		a0 = 0
		a1 = 0
		a2 = pd
		a3 = 4
		invoke wr.reduce

		a0 = mem32[pd + 0]
		a1 = _F32_ZERO
		a2 = 2
		invoke _assert_eq32
		a0 = mem32[pd + 4]
		a1 = _F32_ZERO
		a2 = 3
		invoke _assert_eq32
		a0 = mem32[pd + 8]
		a1 = _F32_ZERO
		a2 = 4
		invoke _assert_eq32
		a0 = mem32[pd + 12]
		a1 = _F32_ZERO
		a2 = 5
		invoke _assert_eq32
		a0 = mem32[pd + 16]
		movi @a1, _GUARD
		a2 = 6
		invoke _assert_eq32

		// ---- Test 3: Single lane passthrough, clamp, nonfinite sanitize, -0.0 ----
		addr.near @p0, lane0_buf
		movi @a0, _F32_QUARTER
		mem32[p0 + 0] = a0:32
		movi @a0, _F32_NEG_HALF
		mem32[p0 + 4] = a0:32
		movi @a0, _F32_ONE_HALF
		mem32[p0 + 8] = a0:32
		movi @a0, _F32_NEG_TWO
		mem32[p0 + 12] = a0:32
		movi @a0, _F32_POS_INF
		mem32[p0 + 16] = a0:32
		movi @a0, _F32_NEG_INF
		mem32[p0 + 20] = a0:32
		movi @a0, _F32_QNAN
		mem32[p0 + 24] = a0:32
		movi @a0, _F32_NEG_ZERO
		mem32[p0 + 28] = a0:32

		addr.near @a0, lanes_arr
		mem64[a0 + wt.Lane.output] = p0
		movi @a1, _GUARD
		mem32[pd + 32] = a1:32

		a1 = 1
		a2 = pd
		a3 = 8
		invoke wr.reduce

		a0 = mem32[pd + 0]
		movi @a1, _F32_QUARTER
		a2 = 10
		invoke _assert_eq32
		a0 = mem32[pd + 4]
		movi @a1, _F32_NEG_HALF
		a2 = 11
		invoke _assert_eq32
		a0 = mem32[pd + 8]
		movi @a1, _F32_ONE
		a2 = 12
		invoke _assert_eq32
		a0 = mem32[pd + 12]
		movi @a1, _F32_NEG_ONE
		a2 = 13
		invoke _assert_eq32
		a0 = mem32[pd + 16]
		a1 = _F32_ZERO
		a2 = 14
		invoke _assert_eq32
		a0 = mem32[pd + 20]
		a1 = _F32_ZERO
		a2 = 15
		invoke _assert_eq32
		a0 = mem32[pd + 24]
		a1 = _F32_ZERO
		a2 = 16
		invoke _assert_eq32
		a0 = mem32[pd + 28]
		a1 = _F32_ZERO
		a2 = 17
		invoke _assert_eq32
		a0 = mem32[pd + 32]
		movi @a1, _GUARD
		a2 = 18
		invoke _assert_eq32

		// ---- Test 4: 3-lane interleaved sum, final hard clamp, nonfinite isolation, overflow ----
		addr.near @p0, lane0_buf
		addr.near @p1, lane1_buf
		addr.near @p2, lane2_buf

		// [0]: +0.75 + +0.75 + -1.0 = +0.5 (proves final clamp, not per-lane clamp)
		movi @a0, _F32_THREE_QTR
		mem32[p0 + 0] = a0:32
		mem32[p1 + 0] = a0:32
		movi @a0, _F32_NEG_ONE
		mem32[p2 + 0] = a0:32

		// [1]: -0.75 + -0.75 + +1.0 = -0.5
		movi @a0, _F32_NEG_3QTR
		mem32[p0 + 4] = a0:32
		mem32[p1 + 4] = a0:32
		movi @a0, _F32_ONE
		mem32[p2 + 4] = a0:32

		// [2]: +0.75 + +0.5 + +0.25 = +1.5 -> +1.0
		movi @a0, _F32_THREE_QTR
		mem32[p0 + 8] = a0:32
		movi @a0, _F32_HALF
		mem32[p1 + 8] = a0:32
		movi @a0, _F32_QUARTER
		mem32[p2 + 8] = a0:32

		// [3]: -0.75 + -0.5 + -0.25 = -1.5 -> -1.0
		movi @a0, _F32_NEG_3QTR
		mem32[p0 + 12] = a0:32
		movi @a0, _F32_NEG_HALF
		mem32[p1 + 12] = a0:32
		movi @a0, _F32_NEG_QTR
		mem32[p2 + 12] = a0:32

		// [4]: +Inf + -Inf + +0.25 -> 0 + 0 + 0.25 = +0.25 (no NaN)
		movi @a0, _F32_POS_INF
		mem32[p0 + 16] = a0:32
		movi @a0, _F32_NEG_INF
		mem32[p1 + 16] = a0:32
		movi @a0, _F32_QUARTER
		mem32[p2 + 16] = a0:32

		// [5]: sNaN + -qNaN + -0.25 -> 0 + 0 + -0.25 = -0.25
		movi @a0, _F32_SNAN
		mem32[p0 + 20] = a0:32
		movi @a0, _F32_NEG_QNAN
		mem32[p1 + 20] = a0:32
		movi @a0, _F32_NEG_QTR
		mem32[p2 + 20] = a0:32

		// [6]: +3e38 + +3e38 + 0.0 -> +Inf -> clamped to +1.0
		movi @a0, _F32_POS_HUGE
		mem32[p0 + 24] = a0:32
		mem32[p1 + 24] = a0:32
		a0 = _F32_ZERO
		mem32[p2 + 24] = a0:32

		// [7]: -3e38 + -3e38 + 0.0 -> -Inf -> clamped to -1.0
		movi @a0, _F32_NEG_HUGE
		mem32[p0 + 28] = a0:32
		mem32[p1 + 28] = a0:32
		a0 = _F32_ZERO
		mem32[p2 + 28] = a0:32

		addr.near @a0, lanes_arr
		mem64[a0 + wt.Lane.output] = p0
		mem64[a0 + wt.Lane.SIZE + wt.Lane.output] = p1
		mem64[a0 + wt.Lane.SIZE * 2 + wt.Lane.output] = p2

		a1 = 3
		a2 = pd
		a3 = 8
		invoke wr.reduce

		a0 = mem32[pd + 0]
		movi @a1, _F32_HALF
		a2 = 20
		invoke _assert_eq32
		a0 = mem32[pd + 4]
		movi @a1, _F32_NEG_HALF
		a2 = 21
		invoke _assert_eq32
		a0 = mem32[pd + 8]
		movi @a1, _F32_ONE
		a2 = 22
		invoke _assert_eq32
		a0 = mem32[pd + 12]
		movi @a1, _F32_NEG_ONE
		a2 = 23
		invoke _assert_eq32
		a0 = mem32[pd + 16]
		movi @a1, _F32_QUARTER
		a2 = 24
		invoke _assert_eq32
		a0 = mem32[pd + 20]
		movi @a1, _F32_NEG_QTR
		a2 = 25
		invoke _assert_eq32
		a0 = mem32[pd + 24]
		movi @a1, _F32_ONE
		a2 = 26
		invoke _assert_eq32
		a0 = mem32[pd + 28]
		movi @a1, _F32_NEG_ONE
		a2 = 27
		invoke _assert_eq32

		// ---- Test 5: Fixed ascending lane order (non-associativity proof) ----
		// [0]: (+1.0 + -1.0) + 2^-24 = 2^-24
		movi @a0, _F32_ONE
		mem32[p0 + 0] = a0:32
		movi @a0, _F32_NEG_ONE
		mem32[p1 + 0] = a0:32
		movi @a0, _F32_EPS_2M24
		mem32[p2 + 0] = a0:32

		// [1]: (+1.0 + 2^-24) + -1.0 = +1.0 + -1.0 = +0.0
		movi @a0, _F32_ONE
		mem32[p0 + 4] = a0:32
		movi @a0, _F32_EPS_2M24
		mem32[p1 + 4] = a0:32
		movi @a0, _F32_NEG_ONE
		mem32[p2 + 4] = a0:32

		addr.near @a0, lanes_arr
		a1 = 3
		a2 = pd
		a3 = 2
		invoke wr.reduce

		a0 = mem32[pd + 0]
		movi @a1, _F32_EPS_2M24
		a2 = 30
		invoke _assert_eq32
		a0 = mem32[pd + 4]
		a1 = _F32_ZERO
		a2 = 31
		invoke _assert_eq32

		// ---- Test 6: In-place aliasing (dst == lanes[0].output) ----
		movi @a0, _F32_QUARTER
		mem32[p0 + 0] = a0:32
		movi @a0, _F32_NEG_HALF
		mem32[p0 + 4] = a0:32
		movi @a0, _F32_HALF
		mem32[p1 + 0] = a0:32
		movi @a0, _F32_NEG_3QTR
		mem32[p1 + 4] = a0:32

		addr.near @a0, lanes_arr
		a1 = 2
		a2 = p0
		a3 = 2
		invoke wr.reduce

		a0 = mem32[p0 + 0]
		movi @a1, _F32_THREE_QTR
		a2 = 40
		invoke _assert_eq32
		a0 = mem32[p0 + 4]
		movi @a1, _F32_NEG_ONE
		a2 = 41
		invoke _assert_eq32

		// All checks passed
		a0 = 0
		sys_trap sys.SYS_EXIT
		ret
	end

emit wr.text

_text_end:

region bss_data, nobits, align=0x1000
lanes_arr: reserve u8[wt.Lane.SIZE * 4]
lane0_buf: reserve u8[64]
lane1_buf: reserve u8[64]
lane2_buf: reserve u8[64]
dst_buf:   reserve u8[64]
_mem_end:
end

emit bss_data
