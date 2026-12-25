// std/toml_writer.asm — Layer 1: Freestanding 6-ABI TOML v1.0 Streaming Writer
// Dependencies: Layer 1 only (std/scan.asm, std/fmt.asm, std/fmt_float.asm)
// Zero OS imports, zero syscalls, zero mutable globals, 0 bytes emitted on import, pin-safe.
// All writer routines are atomic: on overflow/invalid arg they set sticky `err`, leave
// `cur` unchanged, and every subsequent call returns 0 until writer_init.
//
// Table header segment-quoting semantics: writer_table / writer_array_table split the
// supplied name on '.' and emit each segment as a bare key when non-empty and composed
// solely of [A-Za-z0-9_-], otherwise as a double-quoted escaped key (e.g. "a.b c" ->
// [a."b c"], "section.sub" -> [section.sub], "a..b" -> [a."".b]).
//
// Regions:
//   text      — GP-only scalar API (zero FP/SIMD)
//   text_simd — requires=asimd (AArch64 NEON) / requires=sse2 (x86-64 SSE2)
//   text_avx2 — requires=avx2 (x86-64 only; ymm0..ymm5 only, vzeroupper on every exit)

module_version 1, 0, 0

import "std/scan.asm" as scan
import "std/fmt.asm" as fmt
import "std/fmt_float.asm" as ff

// ============================================================================
// Layer 0: Shared Caller-Owned Struct Layouts (0 bytes emitted)
// ============================================================================

// 56-byte pointer-pair TOML writer with uncapped nesting support.
// flags_depth bit layout:
//   bits 0..31 : current container depth (u32)
//   bit  32    : sticky err (1 = overflow or invalid arg)
//   bit  33    : need_comma (separator pending inside current container)
//   bit  34    : after_key (key emitted, value pending)
//   bit  35    : compact_eq (0 = " = ", 1 = "=")
//   bit  36    : wrote_any (at least one top-level item emitted)
// inline_mask: container kind for depth 0..63 (0 = ARRAY, 1 = INLINE_TABLE).
// ext_stack: optional caller u8 bit-stack for depth >= 64: bit (depth-64) lives at
//            ext_stack[(depth-64) >> 3]; ext_cap is its byte capacity.
struct TomlWriter, layout=c
	buf:         u64  // +0  output buffer start
	cur:         u64  // +8  current write cursor
	end_ptr:     u64  // +16 buf + cap
	flags_depth: u64  // +24 state flags + depth
	inline_mask: u64  // +32 inline container-kind bitmask
	ext_stack:   u64  // +40 optional depth >= 64 bit-stack
	ext_cap:     u64  // +48 ext_stack capacity in bytes
end
assert TomlWriter.SIZE == 56
assert TomlWriter.buf         == 0
assert TomlWriter.cur         == 8
assert TomlWriter.end_ptr     == 16
assert TomlWriter.flags_depth == 24
assert TomlWriter.inline_mask == 32
assert TomlWriter.ext_stack   == 40
assert TomlWriter.ext_cap     == 48

// 16-byte TOML date/time descriptor (RFC 3339)
struct TomlDateTime, layout=c
	year:      u16  // +0  0000..9999
	month:     u8   // +2  1..12 (0 if local time)
	day:       u8   // +3  1..31 (0 if local time)
	hour:      u8   // +4  0..23
	minute:    u8   // +5  0..59
	second:    u8   // +6  0..60
	kind:      u8   // +7  1=OFFSET_DT, 2=LOCAL_DT, 3=LOCAL_DATE, 4=LOCAL_TIME (also accepts TOML_KV_* 11..14)
	nsec:      u32  // +8  0..999_999_999
	tz_offset: i16  // +12 minutes east of UTC (-1439..+1439)
	tz_is_z:   u8   // +14 1 if 'Z', 0 otherwise
	_pad:      u8   // +15
end
assert TomlDateTime.SIZE == 16
assert TomlDateTime.year      == 0
assert TomlDateTime.month     == 2
assert TomlDateTime.day       == 3
assert TomlDateTime.hour      == 4
assert TomlDateTime.minute    == 5
assert TomlDateTime.second    == 6
assert TomlDateTime.kind      == 7
assert TomlDateTime.nsec      == 8
assert TomlDateTime.tz_offset == 12
assert TomlDateTime.tz_is_z   == 14

// 32-byte string key/value descriptor for fused batch emission (<= 3 args on all ABIs)
struct TomlStrKv, layout=c
	key_ptr: u64  // +0
	key_len: u64  // +8
	val_ptr: u64  // +16
	val_len: u64  // +24
end
assert TomlStrKv.SIZE    == 32
assert TomlStrKv.key_ptr == 0
assert TomlStrKv.key_len == 8
assert TomlStrKv.val_ptr == 16
assert TomlStrKv.val_len == 24

TW_ERR         = 1 << 32
TW_NEED_COMMA  = 1 << 33
TW_AFTER_KEY   = 1 << 34
TW_COMPACT_EQ  = 1 << 35
TW_WROTE_ANY   = 1 << 36
TW_DEPTH_MASK  = 0xffffffff
TW_MAX_DEPTH   = 0xffffffff

// ============================================================================
// Contracts — Public API (Region text, portable 6-ABI)
// ============================================================================

// hydro: function writer_init(w: *TomlWriter, buf: *u8, cap: usize)
contract writer_init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function writer_set_stack(w: *TomlWriter, stack_buf: *u8, stack_cap: usize)
contract writer_set_stack
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function writer_len(w: *const TomlWriter): usize
contract writer_len
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function writer_ok(w: *const TomlWriter): bool
contract writer_ok
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg3, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function writer_table(w: *TomlWriter, name: *const u8, len: usize): bool
contract writer_table
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 288
	stack_net 0
end

// hydro: function writer_array_table(w: *TomlWriter, name: *const u8, len: usize): bool
contract writer_array_table
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 288
	stack_net 0
end

// hydro: function writer_key(w: *TomlWriter, key: *const u8, len: usize): bool
contract writer_key
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 336
	stack_net 0
end

// hydro: function writer_str(w: *TomlWriter, ptr: *const u8, len: usize): bool
contract writer_str
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 272
	stack_net 0
end

// hydro: function writer_literal_str(w: *TomlWriter, ptr: *const u8, len: usize): bool
contract writer_literal_str
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 272
	stack_net 0
end

// hydro: function writer_i64(w: *TomlWriter, val: i64): bool
contract writer_i64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

// hydro: function writer_u64(w: *TomlWriter, val: u64): bool
contract writer_u64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

// hydro: function writer_hex_u64(w: *TomlWriter, val: u64): bool
contract writer_hex_u64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

// hydro: function writer_bool(w: *TomlWriter, val: bool): bool
contract writer_bool
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

// hydro: function writer_f64_bits(w: *TomlWriter, bits: u64): bool
contract writer_f64_bits
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 672
	stack_net 0
end

// hydro: function writer_datetime(w: *TomlWriter, dt: *const TomlDateTime): bool
contract writer_datetime
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

// hydro: function writer_array_begin(w: *TomlWriter): bool
contract writer_array_begin
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 240
	stack_net 0
end

// hydro: function writer_array_end(w: *TomlWriter): bool
contract writer_array_end
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 240
	stack_net 0
end

// hydro: function writer_inline_table_begin(w: *TomlWriter): bool
contract writer_inline_table_begin
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 240
	stack_net 0
end

// hydro: function writer_inline_table_end(w: *TomlWriter): bool
contract writer_inline_table_end
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 240
	stack_net 0
end

// hydro: function writer_kv_i64(w: *TomlWriter, key: *const u8, klen: usize, val: i64): bool
contract writer_kv_i64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 544
	stack_net 0
end

// hydro: function writer_kv_u64(w: *TomlWriter, key: *const u8, klen: usize, val: u64): bool
contract writer_kv_u64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 544
	stack_net 0
end

// hydro: function writer_kv_bool(w: *TomlWriter, key: *const u8, klen: usize, val: bool): bool
contract writer_kv_bool
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 544
	stack_net 0
end

// hydro: function writer_kv_f64_bits(w: *TomlWriter, key: *const u8, klen: usize, bits: u64): bool
contract writer_kv_f64_bits
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 672
	stack_net 0
end

// hydro: function writer_kv_datetime(w: *TomlWriter, key: *const u8, klen: usize, dt: *const TomlDateTime): bool
contract writer_kv_datetime
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

// hydro: function writer_kv_str(w: *TomlWriter, kv: *const TomlStrKv): bool
contract writer_kv_str
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 288
	stack_net 0
end

// hydro: function writer_kv_str_batch(w: *TomlWriter, kvs: *const TomlStrKv, count: usize): bool
contract writer_kv_str_batch
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 288
	stack_net 0
end

// ============================================================================
// Contracts — Internal Scalar Helpers
// ============================================================================

contract _tw_top_kind
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

contract _tw_copy
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _tw_push
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

contract _tw_key_prologue
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

contract _tw_val_state
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

contract _tw_key_emit
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 272
	stack_net 0
end

contract _tw_container_begin
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 208
	stack_net 0
end

contract _tw_container_end
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _tw_table_header
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 288
	stack_net 0
end

contract _tw_kv_begin
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 400
	stack_net 0
end

contract _tw_fmt_f64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 544
	stack_net 0
end

contract _tw_fmt_datetime
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// ============================================================================
// Region text — GP-Only Scalar API (Portable 6-ABI)
// ============================================================================

region text, align=16

align 4
writer_init:
	do
		let w @ abi.arg0, buf @ abi.arg1, cap @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		mem64[w + TomlWriter.buf] = buf
		mem64[w + TomlWriter.cur] = buf
		t0 = 0
		mem64[w + TomlWriter.inline_mask] = t0
		mem64[w + TomlWriter.ext_stack] = t0
		mem64[w + TomlWriter.ext_cap] = t0
		t1 = 0
		t0 = buf
		t0 += cap
		if buf == 0 then
			if cap ~= 0 then
				movi @t1, TW_ERR
			end
			t0 = 0
		elseif t0 <u buf then
			movi @t1, TW_ERR
			t0 = buf
		end
		mem64[w + TomlWriter.end_ptr] = t0
		mem64[w + TomlWriter.flags_depth] = t1
		ret
	end

align 4
writer_set_stack:
	do
		let w @ abi.arg0, sbuf @ abi.arg1, scap @ abi.arg2, a3 @ abi.arg3
		mem64[w + TomlWriter.ext_stack] = sbuf
		mem64[w + TomlWriter.ext_cap] = scap
		ret
	end

align 4
writer_len:
	do
		let w @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1, a3 @ abi.arg3
		t0 = mem64[w + TomlWriter.cur]
		t1 = mem64[w + TomlWriter.buf]
		t0 -= t1
		r0 = t0
		ret
	end

align 4
writer_ok:
	do
		let w @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, a3 @ abi.arg3
		t0 = mem64[w + TomlWriter.flags_depth]
		movi @a3, TW_ERR
		t0 &= a3
		if t0 == 0 then
			r0 = 1
		else
			r0 = 0
		end
		ret
	end

// _tw_top_kind(w, depth) -> 0 ARRAY, 1 INLINE_TABLE, 2 invalid (depth >= 1)
align 4
_tw_top_kind:
	do
		let w @ abi.arg0, depth @ abi.arg1, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		if depth == 0 then
			r0 = 2
			ret
		end
		if depth <=u 64 then
			r0 = mem64[w + TomlWriter.inline_mask]
			t1 = depth
			t1 -= 1
			if_arch x86_64
				mov rcx, @t1
				shr @r0, cl
			elseif_arch aarch64
				lsr @r0, @r0, @t1
			end
			movi @a3, 1
			r0 &= a3
			ret
		end
		t0 = mem64[w + TomlWriter.ext_stack]
		if t0 == 0 then
			r0 = 2
			ret
		end
		a3 = mem64[w + TomlWriter.ext_cap]
		t1 = depth
		t1 -= 65
		r0 = t1
		r0 >>= 1
		r0 >>= 1
		r0 >>= 1
		if r0 >=u a3 then
			r0 = 2
			ret
		end
		t0 += r0
		t0 = mem8[t0]
		movi @a3, 7
		t1 &= a3
		if_arch x86_64
			mov rcx, @t1
			shr @t0, cl
		elseif_arch aarch64
			lsr @t0, @t0, @t1
		end
		movi @a3, 1
		t0 &= a3
		r0 = t0
		ret
	end

// _tw_copy(dst, src, len)
align 4
_tw_copy:
	do
		let dst @ abi.arg0, src @ abi.arg1, len @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0
		while len >=u 8 do
			t0 = mem64[src]
			mem64[dst] = t0
			src += 8
			dst += 8
			len -= 8
		end
		while len ~= 0 do
			t0 = mem8[src]
			mem8[dst] = t0
			src += 1
			dst += 1
			len -= 1
		end
		ret
	end

// _tw_push(w, flags_for_push, kind) -> 1 ok / 0 depth overflow (no writes on failure)
align 4
_tw_push:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2
		frame save abi.s0, abi.s1, abi.s2, locals(depth_v: u64, mask_v: u64, idx_v: u64), align 16
			sv0 = a0
			sv1 = a1
			sv2 = a2
			t0 = sv1
			movi @a3, TW_DEPTH_MASK
			t0 &= a3
			mem64[stack + frame.depth_v] = t0
			movi @a3, TW_MAX_DEPTH
			if t0 == a3 then
				r0 = 0
				goto .done
			end
			if t0 <u 64 then
				t1 = 1
				if_arch x86_64
					mov rcx, @t0
					shl @t1, cl
				elseif_arch aarch64
					lsl @t1, @t1, @t0
				end
				t0 = mem64[sv0 + TomlWriter.inline_mask]
				mem64[stack + frame.mask_v] = t0
				if sv2 ~= 0 then
					t0 = mem64[stack + frame.mask_v]
					t0 |= t1
					mem64[stack + frame.mask_v] = t0
				else
					t0 = mem64[stack + frame.mask_v]
					t1 = ~t1
					t0 &= t1
					mem64[stack + frame.mask_v] = t0
				end
				t0 = mem64[stack + frame.mask_v]
				mem64[sv0 + TomlWriter.inline_mask] = t0
			else
				t1 = mem64[sv0 + TomlWriter.ext_stack]
				if t1 == 0 then
					r0 = 0
					goto .done
				end
				t0 = mem64[stack + frame.depth_v]
				t0 -= 64
				mem64[stack + frame.idx_v] = t0
				t1 = t0
				t1 >>= 1
				t1 >>= 1
				t1 >>= 1
				t0 = mem64[sv0 + TomlWriter.ext_cap]
				if t1 >=u t0 then
					r0 = 0
					goto .done
				end
				t0 = mem64[sv0 + TomlWriter.ext_stack]
				t0 += t1
				t0 = mem8[t0]
				mem64[stack + frame.mask_v] = t0
				t1 = mem64[stack + frame.idx_v]
				movi @a3, 7
				t1 &= a3
				t0 = 1
				if_arch x86_64
					mov rcx, @t1
					shl @t0, cl
				elseif_arch aarch64
					lsl @t0, @t0, @t1
				end
				if sv2 ~= 0 then
					t1 = mem64[stack + frame.mask_v]
					t1 |= t0
					mem64[stack + frame.mask_v] = t1
				else
					t1 = mem64[stack + frame.mask_v]
					t0 = ~t0
					t1 &= t0
					mem64[stack + frame.mask_v] = t1
				end
				t1 = mem64[stack + frame.idx_v]
				t1 >>= 1
				t1 >>= 1
				t1 >>= 1
				t0 = mem64[sv0 + TomlWriter.ext_stack]
				t0 += t1
				t1 = mem64[stack + frame.mask_v]
				mem8[t0] = t1
			end
			t0 = mem64[stack + frame.depth_v]
			t0 += 1
			t1 = sv1
			movi @a3, ~TW_DEPTH_MASK
			t1 &= a3
			t1 |= t0
			mem64[sv0 + TomlWriter.flags_depth] = t1
			r0 = 1
			.done:
		end
		ret
	end

// _tw_key_prologue(w) -> (new_flags, state: 0=err, 1=no prefix, 2=emit ", ")
align 4
_tw_key_prologue:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, align 16
			sv0 = a0
			t0 = mem64[sv0 + TomlWriter.flags_depth]
			t1 = t0
			movi @a3, TW_ERR
			t1 &= a3
			if t1 ~= 0 then
				r0 = t0
				r1 = 0
				goto .done
			end
			t1 = t0
			movi @a3, TW_AFTER_KEY
			t1 &= a3
			if t1 ~= 0 then
				movi @a3, TW_ERR
				t0 |= a3
				r0 = t0
				r1 = 0
				goto .done
			end
			t1 = t0
			movi @a3, TW_DEPTH_MASK
			t1 &= a3
			if t1 == 0 then
				movi @a3, TW_AFTER_KEY
				t0 |= a3
				movi @a3, ~TW_NEED_COMMA
				t0 &= a3
				r0 = t0
				r1 = 1
				goto .done
			end
			a0 = sv0
			a1 = t1
			invoke _tw_top_kind
			if r0 ~= 1 then
				t0 = mem64[sv0 + TomlWriter.flags_depth]
				movi @a3, TW_ERR
				t0 |= a3
				r0 = t0
				r1 = 0
				goto .done
			end
			t0 = mem64[sv0 + TomlWriter.flags_depth]
			t1 = t0
			movi @a3, TW_NEED_COMMA
			t1 &= a3
			if t1 ~= 0 then
				r1 = 2
			else
				r1 = 1
			end
			movi @a3, TW_AFTER_KEY
			t0 |= a3
			movi @a3, ~TW_NEED_COMMA
			t0 &= a3
			r0 = t0
			.done:
		end
		ret
	end

// _tw_val_state(w, flags) -> (new_flags, state: 0=err, 1=none, 2=", ", 3="\n")
align 4
_tw_val_state:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, align 16
			sv0 = a0
			sv1 = a1
			t0 = sv1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = sv1
				r1 = 0
				goto .done
			end
			t0 = sv1
			movi @a3, TW_DEPTH_MASK
			t0 &= a3
			if t0 == 0 then
				t0 = sv1
				movi @a3, TW_AFTER_KEY
				t0 &= a3
				if t0 == 0 then
					t0 = sv1
					movi @a3, TW_ERR
					t0 |= a3
					r0 = t0
					r1 = 0
					goto .done
				end
				t0 = sv1
				movi @a3, TW_WROTE_ANY
				t0 |= a3
				movi @a3, ~TW_AFTER_KEY
				t0 &= a3
				movi @a3, ~TW_NEED_COMMA
				t0 &= a3
				r0 = t0
				r1 = 3
				goto .done
			end
			t0 = sv1
			movi @a3, TW_DEPTH_MASK
			t0 &= a3
			a0 = sv0
			a1 = t0
			invoke _tw_top_kind
			if r0 == 2 then
				t0 = sv1
				movi @a3, TW_ERR
				t0 |= a3
				r0 = t0
				r1 = 0
				goto .done
			end
			if r0 == 1 then
				t0 = sv1
				movi @a3, TW_AFTER_KEY
				t0 &= a3
				if t0 == 0 then
					t0 = sv1
					movi @a3, TW_ERR
					t0 |= a3
					r0 = t0
					r1 = 0
					goto .done
				end
				t0 = sv1
				movi @a3, TW_NEED_COMMA
				t0 |= a3
				movi @a3, ~TW_AFTER_KEY
				t0 &= a3
				r0 = t0
				r1 = 1
				goto .done
			end
			t1 = sv1
			movi @a3, TW_NEED_COMMA
			t1 &= a3
			if t1 ~= 0 then
				r1 = 2
			else
				r1 = 1
			end
			t0 = sv1
			movi @a3, TW_NEED_COMMA
			t0 |= a3
			movi @a3, ~TW_AFTER_KEY
			t0 &= a3
			r0 = t0
			.done:
		end
		ret
	end

// _tw_key_emit(w, key, klen, cur) -> (new_cur, new_flags; TW_ERR on failure)
align 4
_tw_key_emit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(w_v: u64, cur_v: u64, orig_f: u64, key_p: u64, key_n: u64, state: u64), align 16
			mem64[stack + frame.w_v] = a0
			mem64[stack + frame.cur_v] = a3
			mem64[stack + frame.key_p] = a1
			mem64[stack + frame.key_n] = a2
			sv0 = a3
			sv1 = mem64[a0 + TomlWriter.flags_depth]
			mem64[stack + frame.orig_f] = sv1
			t0 = sv1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = sv0
				r1 = sv1
				goto .done
			end
			if a2 ~= 0 then
				if a1 == 0 then
					goto .fail
				end
			end
			a0 = mem64[stack + frame.w_v]
			invoke _tw_key_prologue
			if r1 == 0 then
				goto .fail
			end
			sv1 = r0
			mem64[stack + frame.state] = r1
			t0 = mem64[stack + frame.w_v]
			sv2 = mem64[t0 + TomlWriter.end_ptr]
			if sv0 >u sv2 then
				goto .fail
			end
			sv3 = sv2
			sv3 -= sv0
			t0 = mem64[stack + frame.state]
			if t0 == 2 then
				if sv3 <u 2 then
					goto .fail
				end
				t0 = ','
				mem8[sv0] = t0
				t0 = ' '
				mem8[sv0 + 1] = t0
				sv0 += 2
				sv3 -= 2
			end
			t0 = sv1
			movi @a3, TW_COMPACT_EQ
			t0 &= a3
			if t0 ~= 0 then
				sv4 = 1
			else
				sv4 = 3
			end
			t0 = mem64[stack + frame.key_n]
			if t0 == 0 then
				goto .quoted
			end
			a0 = mem64[stack + frame.key_p]
			a1 = t0
			invoke scan.scan_bare_key
			t0 = mem64[stack + frame.key_n]
			if r0 ~= t0 then
				goto .quoted
			end
			t0 = sv4
			if sv3 <u t0 then
				goto .fail
			end
			sv3 -= t0
			t0 = mem64[stack + frame.key_n]
			if t0 >u sv3 then
				goto .fail
			end
			a0 = sv0
			a1 = mem64[stack + frame.key_p]
			a2 = t0
			invoke _tw_copy
			t0 = mem64[stack + frame.key_n]
			sv0 += t0
			sv3 -= t0
			goto .sep
			.quoted:
			t0 = sv4
			t0 += 2
			if sv3 <u t0 then
				goto .fail
			end
			t0 = '"'
			mem8[sv0] = t0
			a0 = sv0
			a0 += 1
			a1 = sv3
			a1 -= 2
			a1 -= sv4
			a2 = mem64[stack + frame.key_p]
			a3 = mem64[stack + frame.key_n]
			invoke scan.copy_escape_quoted
			if r1 == 0 then
				goto .fail
			end
			t0 = r0
			sv0 += 1
			sv0 += t0
			sv3 -= 1
			sv3 -= t0
			t0 = '"'
			mem8[sv0] = t0
			sv0 += 1
			sv3 -= 1
			.sep:
			if sv4 == 1 then
				t0 = '='
				mem8[sv0] = t0
			else
				t0 = ' '
				mem8[sv0] = t0
				t0 = '='
				mem8[sv0 + 1] = t0
				t0 = ' '
				mem8[sv0 + 2] = t0
			end
			sv0 += sv4
			r0 = sv0
			r1 = sv1
			goto .done
			.fail:
			t0 = mem64[stack + frame.orig_f]
			movi @a3, TW_ERR
			t0 |= a3
			r1 = t0
			r0 = mem64[stack + frame.cur_v]
			.done:
		end
		ret
	end

// writer_key(w, key, klen)
align 4
writer_key:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, t0 @ abi.t0
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, align 16
			sv0 = a0
			a3 = mem64[sv0 + TomlWriter.cur]
			invoke _tw_key_emit
			mem64[sv0 + TomlWriter.cur] = r0
			mem64[sv0 + TomlWriter.flags_depth] = r1
			t0 = r1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 == 0 then
				r0 = 1
			else
				r0 = 0
			end
		end
		ret
	end

// writer_str(w, ptr, len)
align 4
writer_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_f: u64, src_p: u64, src_n: u64, post_v: u64, rem_v: u64), align 16
			sv0 = a0
			mem64[stack + frame.src_p] = a1
			mem64[stack + frame.src_n] = a2
			sv1 = mem64[sv0 + TomlWriter.flags_depth]
			t0 = sv1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = 0
				goto .done
			end
			mem64[stack + frame.orig_f] = sv1
			if a2 ~= 0 then
				if a1 == 0 then
					goto .fail
				end
			end
			a0 = sv0
			a1 = sv1
			invoke _tw_val_state
			if r1 == 0 then
				mem64[sv0 + TomlWriter.flags_depth] = r0
				r0 = 0
				goto .done
			end
			sv2 = r0
			sv3 = r1
			sv4 = mem64[sv0 + TomlWriter.cur]
			t0 = mem64[sv0 + TomlWriter.end_ptr]
			if sv4 >u t0 then
				goto .fail
			end
			t0 -= sv4
			mem64[stack + frame.rem_v] = t0
			if sv3 == 2 then
				t1 = mem64[stack + frame.rem_v]
				if t1 <u 2 then
					goto .fail
				end
				t0 = ','
				mem8[sv4] = t0
				t0 = ' '
				mem8[sv4 + 1] = t0
				sv4 += 2
				t1 -= 2
				mem64[stack + frame.rem_v] = t1
			end
			t0 = 0
			if sv3 == 3 then
				t0 = 1
			end
			mem64[stack + frame.post_v] = t0
			t1 = mem64[stack + frame.rem_v]
			t0 += 2
			if t1 <u t0 then
				goto .fail
			end
			t1 -= t0
			mem64[stack + frame.rem_v] = t1
			t0 = '"'
			mem8[sv4] = t0
			a0 = sv4
			a0 += 1
			a1 = t1
			a2 = mem64[stack + frame.src_p]
			a3 = mem64[stack + frame.src_n]
			invoke scan.copy_escape_quoted
			if r1 == 0 then
				goto .fail
			end
			t0 = r0
			sv4 += 1
			sv4 += t0
			t0 = '"'
			mem8[sv4] = t0
			sv4 += 1
			t0 = mem64[stack + frame.post_v]
			if t0 ~= 0 then
				t0 = 10
				mem8[sv4] = t0
				sv4 += 1
			end
			mem64[sv0 + TomlWriter.cur] = sv4
			mem64[sv0 + TomlWriter.flags_depth] = sv2
			r0 = 1
			goto .done
			.fail:
			t0 = mem64[stack + frame.orig_f]
			movi @a3, TW_ERR
			t0 |= a3
			mem64[sv0 + TomlWriter.flags_depth] = t0
			r0 = 0
			.done:
		end
		ret
	end

// writer_literal_str(w, ptr, len)
align 4
writer_literal_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_f: u64, src_p: u64, src_n: u64, post_v: u64, rem_v: u64, is_lit: u64), align 16
			sv0 = a0
			mem64[stack + frame.src_p] = a1
			mem64[stack + frame.src_n] = a2
			sv1 = mem64[sv0 + TomlWriter.flags_depth]
			t0 = sv1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = 0
				goto .done
			end
			mem64[stack + frame.orig_f] = sv1
			if a2 ~= 0 then
				if a1 == 0 then
					goto .fail
				end
			end
			a0 = sv0
			a1 = sv1
			invoke _tw_val_state
			if r1 == 0 then
				mem64[sv0 + TomlWriter.flags_depth] = r0
				r0 = 0
				goto .done
			end
			sv2 = r0
			sv3 = r1
			sv4 = mem64[sv0 + TomlWriter.cur]
			t0 = mem64[sv0 + TomlWriter.end_ptr]
			if sv4 >u t0 then
				goto .fail
			end
			t0 -= sv4
			mem64[stack + frame.rem_v] = t0
			if sv3 == 2 then
				t1 = mem64[stack + frame.rem_v]
				if t1 <u 2 then
					goto .fail
				end
				t0 = ','
				mem8[sv4] = t0
				t0 = ' '
				mem8[sv4 + 1] = t0
				sv4 += 2
				t1 -= 2
				mem64[stack + frame.rem_v] = t1
			end
			t0 = 0
			if sv3 == 3 then
				t0 = 1
			end
			mem64[stack + frame.post_v] = t0
			t0 = 1
			mem64[stack + frame.is_lit] = t0
			t0 = mem64[stack + frame.src_n]
			if t0 ~= 0 then
				a0 = mem64[stack + frame.src_p]
				a1 = t0
				invoke scan.scan_lit_str
				t0 = mem64[stack + frame.src_n]
				if r0 ~= t0 then
					t1 = 0
					mem64[stack + frame.is_lit] = t1
				end
			end
			t0 = mem64[stack + frame.is_lit]
			if t0 ~= 0 then
				// literal '...'
				t1 = mem64[stack + frame.rem_v]
				if t1 <u 2 then
					goto .fail
				end
				t1 -= 2
				t0 = mem64[stack + frame.post_v]
				if t1 <u t0 then
					goto .fail
				end
				t1 -= t0
				t0 = mem64[stack + frame.src_n]
				if t0 >u t1 then
					goto .fail
				end
				t0 = 0x27
				mem8[sv4] = t0
				sv4 += 1
				a0 = sv4
				a1 = mem64[stack + frame.src_p]
				a2 = mem64[stack + frame.src_n]
				invoke _tw_copy
				t0 = mem64[stack + frame.src_n]
				sv4 += t0
				t0 = 0x27
				mem8[sv4] = t0
				sv4 += 1
			else
				t1 = mem64[stack + frame.rem_v]
				t0 = mem64[stack + frame.post_v]
				t0 += 2
				if t1 <u t0 then
					goto .fail
				end
				t1 -= t0
				t0 = '"'
				mem8[sv4] = t0
				a0 = sv4
				a0 += 1
				a1 = t1
				a2 = mem64[stack + frame.src_p]
				a3 = mem64[stack + frame.src_n]
				invoke scan.copy_escape_quoted
				if r1 == 0 then
					goto .fail
				end
				t0 = r0
				sv4 += 1
				sv4 += t0
				t0 = '"'
				mem8[sv4] = t0
				sv4 += 1
			end
			t0 = mem64[stack + frame.post_v]
			if t0 ~= 0 then
				t0 = 10
				mem8[sv4] = t0
				sv4 += 1
			end
			mem64[sv0 + TomlWriter.cur] = sv4
			mem64[sv0 + TomlWriter.flags_depth] = sv2
			r0 = 1
			goto .done
			.fail:
			t0 = mem64[stack + frame.orig_f]
			movi @a3, TW_ERR
			t0 |= a3
			mem64[sv0 + TomlWriter.flags_depth] = t0
			r0 = 0
			.done:
		end
		ret
	end

// writer_i64(w, val)
align 4
writer_i64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_f: u64, val_v: u64, post_v: u64, rem_v: u64), align 16
			sv0 = a0
			mem64[stack + frame.val_v] = a1
			sv1 = mem64[sv0 + TomlWriter.flags_depth]
			t0 = sv1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = 0
				goto .done
			end
			mem64[stack + frame.orig_f] = sv1
			a0 = sv0
			a1 = sv1
			invoke _tw_val_state
			if r1 == 0 then
				mem64[sv0 + TomlWriter.flags_depth] = r0
				r0 = 0
				goto .done
			end
			sv2 = r0
			sv3 = r1
			sv4 = mem64[sv0 + TomlWriter.cur]
			t0 = mem64[sv0 + TomlWriter.end_ptr]
			if sv4 >u t0 then
				goto .fail
			end
			t0 -= sv4
			mem64[stack + frame.rem_v] = t0
			if sv3 == 2 then
				t1 = mem64[stack + frame.rem_v]
				if t1 <u 2 then
					goto .fail
				end
				t0 = ','
				mem8[sv4] = t0
				t0 = ' '
				mem8[sv4 + 1] = t0
				sv4 += 2
				t1 -= 2
				mem64[stack + frame.rem_v] = t1
			end
			t0 = 0
			if sv3 == 3 then
				t0 = 1
			end
			mem64[stack + frame.post_v] = t0
			t1 = mem64[stack + frame.rem_v]
			if t1 <u t0 then
				goto .fail
			end
			t1 -= t0
			a0 = sv4
			a1 = t1
			a2 = mem64[stack + frame.val_v]
			invoke fmt.i64_dec
			if r1 == 0 then
				goto .fail
			end
			t0 = r0
			sv4 += t0
			t0 = mem64[stack + frame.post_v]
			if t0 ~= 0 then
				t0 = 10
				mem8[sv4] = t0
				sv4 += 1
			end
			mem64[sv0 + TomlWriter.cur] = sv4
			mem64[sv0 + TomlWriter.flags_depth] = sv2
			r0 = 1
			goto .done
			.fail:
			t0 = mem64[stack + frame.orig_f]
			movi @a3, TW_ERR
			t0 |= a3
			mem64[sv0 + TomlWriter.flags_depth] = t0
			r0 = 0
			.done:
		end
		ret
	end

// writer_u64(w, val)
align 4
writer_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_f: u64, val_v: u64, post_v: u64, rem_v: u64), align 16
			sv0 = a0
			mem64[stack + frame.val_v] = a1
			sv1 = mem64[sv0 + TomlWriter.flags_depth]
			t0 = sv1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = 0
				goto .done
			end
			mem64[stack + frame.orig_f] = sv1
			a0 = sv0
			a1 = sv1
			invoke _tw_val_state
			if r1 == 0 then
				mem64[sv0 + TomlWriter.flags_depth] = r0
				r0 = 0
				goto .done
			end
			sv2 = r0
			sv3 = r1
			sv4 = mem64[sv0 + TomlWriter.cur]
			t0 = mem64[sv0 + TomlWriter.end_ptr]
			if sv4 >u t0 then
				goto .fail
			end
			t0 -= sv4
			mem64[stack + frame.rem_v] = t0
			if sv3 == 2 then
				t1 = mem64[stack + frame.rem_v]
				if t1 <u 2 then
					goto .fail
				end
				t0 = ','
				mem8[sv4] = t0
				t0 = ' '
				mem8[sv4 + 1] = t0
				sv4 += 2
				t1 -= 2
				mem64[stack + frame.rem_v] = t1
			end
			t0 = 0
			if sv3 == 3 then
				t0 = 1
			end
			mem64[stack + frame.post_v] = t0
			t1 = mem64[stack + frame.rem_v]
			if t1 <u t0 then
				goto .fail
			end
			t1 -= t0
			a0 = sv4
			a1 = t1
			a2 = mem64[stack + frame.val_v]
			invoke fmt.u64_dec
			if r1 == 0 then
				goto .fail
			end
			t0 = r0
			sv4 += t0
			t0 = mem64[stack + frame.post_v]
			if t0 ~= 0 then
				t0 = 10
				mem8[sv4] = t0
				sv4 += 1
			end
			mem64[sv0 + TomlWriter.cur] = sv4
			mem64[sv0 + TomlWriter.flags_depth] = sv2
			r0 = 1
			goto .done
			.fail:
			t0 = mem64[stack + frame.orig_f]
			movi @a3, TW_ERR
			t0 |= a3
			mem64[sv0 + TomlWriter.flags_depth] = t0
			r0 = 0
			.done:
		end
		ret
	end

// writer_hex_u64(w, val)
align 4
writer_hex_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_f: u64, val_v: u64, post_v: u64, rem_v: u64), align 16
			sv0 = a0
			mem64[stack + frame.val_v] = a1
			sv1 = mem64[sv0 + TomlWriter.flags_depth]
			t0 = sv1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = 0
				goto .done
			end
			mem64[stack + frame.orig_f] = sv1
			a0 = sv0
			a1 = sv1
			invoke _tw_val_state
			if r1 == 0 then
				mem64[sv0 + TomlWriter.flags_depth] = r0
				r0 = 0
				goto .done
			end
			sv2 = r0
			sv3 = r1
			sv4 = mem64[sv0 + TomlWriter.cur]
			t0 = mem64[sv0 + TomlWriter.end_ptr]
			if sv4 >u t0 then
				goto .fail
			end
			t0 -= sv4
			mem64[stack + frame.rem_v] = t0
			if sv3 == 2 then
				t1 = mem64[stack + frame.rem_v]
				if t1 <u 2 then
					goto .fail
				end
				t0 = ','
				mem8[sv4] = t0
				t0 = ' '
				mem8[sv4 + 1] = t0
				sv4 += 2
				t1 -= 2
				mem64[stack + frame.rem_v] = t1
			end
			t0 = 0
			if sv3 == 3 then
				t0 = 1
			end
			mem64[stack + frame.post_v] = t0
			t1 = mem64[stack + frame.rem_v]
			if t1 <u t0 then
				goto .fail
			end
			t1 -= t0
			if t1 <u 3 then
				goto .fail
			end
			t1 -= 2
			t0 = '0'
			mem8[sv4] = t0
			t0 = 'x'
			mem8[sv4 + 1] = t0
			a0 = sv4
			a0 += 2
			a1 = t1
			a2 = mem64[stack + frame.val_v]
			invoke fmt.u64_hex
			if r1 == 0 then
				goto .fail
			end
			t0 = r0
			sv4 += 2
			sv4 += t0
			t0 = mem64[stack + frame.post_v]
			if t0 ~= 0 then
				t0 = 10
				mem8[sv4] = t0
				sv4 += 1
			end
			mem64[sv0 + TomlWriter.cur] = sv4
			mem64[sv0 + TomlWriter.flags_depth] = sv2
			r0 = 1
			goto .done
			.fail:
			t0 = mem64[stack + frame.orig_f]
			movi @a3, TW_ERR
			t0 |= a3
			mem64[sv0 + TomlWriter.flags_depth] = t0
			r0 = 0
			.done:
		end
		ret
	end

// writer_bool(w, val)
align 4
writer_bool:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_f: u64, val_v: u64, post_v: u64, rem_v: u64), align 16
			sv0 = a0
			mem64[stack + frame.val_v] = a1
			sv1 = mem64[sv0 + TomlWriter.flags_depth]
			t0 = sv1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = 0
				goto .done
			end
			mem64[stack + frame.orig_f] = sv1
			a0 = sv0
			a1 = sv1
			invoke _tw_val_state
			if r1 == 0 then
				mem64[sv0 + TomlWriter.flags_depth] = r0
				r0 = 0
				goto .done
			end
			sv2 = r0
			sv3 = r1
			sv4 = mem64[sv0 + TomlWriter.cur]
			t0 = mem64[sv0 + TomlWriter.end_ptr]
			if sv4 >u t0 then
				goto .fail
			end
			t0 -= sv4
			mem64[stack + frame.rem_v] = t0
			if sv3 == 2 then
				t1 = mem64[stack + frame.rem_v]
				if t1 <u 2 then
					goto .fail
				end
				t0 = ','
				mem8[sv4] = t0
				t0 = ' '
				mem8[sv4 + 1] = t0
				sv4 += 2
				t1 -= 2
				mem64[stack + frame.rem_v] = t1
			end
			t0 = 0
			if sv3 == 3 then
				t0 = 1
			end
			mem64[stack + frame.post_v] = t0
			t1 = mem64[stack + frame.rem_v]
			t0 = mem64[stack + frame.val_v]
			if t0 ~= 0 then
				t0 = mem64[stack + frame.post_v]
				t0 += 4
				if t1 <u t0 then
					goto .fail
				end
				movi @t0, 0x65757274
				mem32[sv4] = t0:32
				sv4 += 4
			else
				t0 = mem64[stack + frame.post_v]
				t0 += 5
				if t1 <u t0 then
					goto .fail
				end
				movi @t0, 0x736c6166
				mem32[sv4] = t0:32
				t0 = 'e'
				mem8[sv4 + 4] = t0
				sv4 += 5
			end
			t0 = mem64[stack + frame.post_v]
			if t0 ~= 0 then
				t0 = 10
				mem8[sv4] = t0
				sv4 += 1
			end
			mem64[sv0 + TomlWriter.cur] = sv4
			mem64[sv0 + TomlWriter.flags_depth] = sv2
			r0 = 1
			goto .done
			.fail:
			t0 = mem64[stack + frame.orig_f]
			movi @a3, TW_ERR
			t0 |= a3
			mem64[sv0 + TomlWriter.flags_depth] = t0
			r0 = 0
			.done:
		end
		ret
	end

// _tw_fmt_f64(dst, cap, bits) -> (written, ok)
align 4
_tw_fmt_f64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(have_v: u64), align 16
			sv0 = a0
			sv1 = a1
			sv2 = a2
			t0 = sv2
			t0 >>= 52
			movi @a3, 0x7ff
			t0 &= a3
			movi @a3, 0x7ff
			if t0 == a3 then
				t0 = sv2
				movi @a3, 0x000fffffffffffff
				t0 &= a3
				if t0 ~= 0 then
					if sv1 <u 3 then
						r0 = 0
						r1 = 0
						goto .done
					end
					t0 = 'n'
					mem8[sv0] = t0
					t0 = 'a'
					mem8[sv0 + 1] = t0
					t0 = 'n'
					mem8[sv0 + 2] = t0
					r0 = 3
					r1 = 1
					goto .done
				end
				t0 = sv2
				t0 >>= 63
				if t0 ~= 0 then
					if sv1 <u 4 then
						r0 = 0
						r1 = 0
						goto .done
					end
					t0 = '-'
					mem8[sv0] = t0
					t0 = 'i'
					mem8[sv0 + 1] = t0
					t0 = 'n'
					mem8[sv0 + 2] = t0
					t0 = 'f'
					mem8[sv0 + 3] = t0
					r0 = 4
					r1 = 1
					goto .done
				end
				if sv1 <u 3 then
					r0 = 0
					r1 = 0
					goto .done
				end
				t0 = 'i'
				mem8[sv0] = t0
				t0 = 'n'
				mem8[sv0 + 1] = t0
				t0 = 'f'
				mem8[sv0 + 2] = t0
				r0 = 3
				r1 = 1
				goto .done
			end
			t0 = sv2
			movi @a3, 0x7fffffffffffffff
			t0 &= a3
			if t0 == 0 then
				t0 = sv2
				t0 >>= 63
				if t0 ~= 0 then
					if sv1 <u 4 then
						r0 = 0
						r1 = 0
						goto .done
					end
					t0 = '-'
					mem8[sv0] = t0
					t0 = '0'
					mem8[sv0 + 1] = t0
					t0 = '.'
					mem8[sv0 + 2] = t0
					t0 = '0'
					mem8[sv0 + 3] = t0
					r0 = 4
					r1 = 1
					goto .done
				end
				if sv1 <u 3 then
					r0 = 0
					r1 = 0
					goto .done
				end
				t0 = '0'
				mem8[sv0] = t0
				t0 = '.'
				mem8[sv0 + 1] = t0
				t0 = '0'
				mem8[sv0 + 2] = t0
				r0 = 3
				r1 = 1
				goto .done
			end
			a0 = sv2
			a1 = sv0
			a2 = sv1
			invoke ff.write_f64_shortest
			if r1 == 0 then
				r0 = 0
				r1 = 0
				goto .done
			end
			sv3 = r0
			t0 = 0
			mem64[stack + frame.have_v] = t0
			t0 = 0
			.has_loop:
			if t0 >=u sv3 then
				goto .has_done
			end
			t1 = mem8[sv0 + t0]
			if t1 == '.' then
				t1 = 1
				mem64[stack + frame.have_v] = t1
			elseif t1 == 'e' then
				t1 = 1
				mem64[stack + frame.have_v] = t1
			elseif t1 == 'E' then
				t1 = 1
				mem64[stack + frame.have_v] = t1
			end
			t0 += 1
			goto .has_loop
			.has_done:
			t0 = mem64[stack + frame.have_v]
			if t0 ~= 0 then
				r0 = sv3
				r1 = 1
				goto .done
			end
			t0 = sv1
			if t0 <u sv3 then
				r0 = 0
				r1 = 0
				goto .done
			end
			t0 -= sv3
			if t0 <u 2 then
				r0 = 0
				r1 = 0
				goto .done
			end
			t1 = '.'
			mem8[sv0 + sv3] = t1
			t1 = '0'
			t0 = sv3
			t0 += 1
			mem8[sv0 + t0] = t1
			sv3 += 2
			r0 = sv3
			r1 = 1
			.done:
		end
		ret
	end

// writer_f64_bits(w, bits)
align 4
writer_f64_bits:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_f: u64, bits_v: u64, post_v: u64, rem_v: u64), align 16
			sv0 = a0
			mem64[stack + frame.bits_v] = a1
			sv1 = mem64[sv0 + TomlWriter.flags_depth]
			t0 = sv1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = 0
				goto .done
			end
			mem64[stack + frame.orig_f] = sv1
			a0 = sv0
			a1 = sv1
			invoke _tw_val_state
			if r1 == 0 then
				mem64[sv0 + TomlWriter.flags_depth] = r0
				r0 = 0
				goto .done
			end
			sv2 = r0
			sv3 = r1
			sv4 = mem64[sv0 + TomlWriter.cur]
			t0 = mem64[sv0 + TomlWriter.end_ptr]
			if sv4 >u t0 then
				goto .fail
			end
			t0 -= sv4
			mem64[stack + frame.rem_v] = t0
			if sv3 == 2 then
				t1 = mem64[stack + frame.rem_v]
				if t1 <u 2 then
					goto .fail
				end
				t0 = ','
				mem8[sv4] = t0
				t0 = ' '
				mem8[sv4 + 1] = t0
				sv4 += 2
				t1 -= 2
				mem64[stack + frame.rem_v] = t1
			end
			t0 = 0
			if sv3 == 3 then
				t0 = 1
			end
			mem64[stack + frame.post_v] = t0
			t1 = mem64[stack + frame.rem_v]
			if t1 <u t0 then
				goto .fail
			end
			t1 -= t0
			a0 = sv4
			a1 = t1
			a2 = mem64[stack + frame.bits_v]
			invoke _tw_fmt_f64
			if r1 == 0 then
				goto .fail
			end
			t0 = r0
			sv4 += t0
			t0 = mem64[stack + frame.post_v]
			if t0 ~= 0 then
				t0 = 10
				mem8[sv4] = t0
				sv4 += 1
			end
			mem64[sv0 + TomlWriter.cur] = sv4
			mem64[sv0 + TomlWriter.flags_depth] = sv2
			r0 = 1
			goto .done
			.fail:
			t0 = mem64[stack + frame.orig_f]
			movi @a3, TW_ERR
			t0 |= a3
			mem64[sv0 + TomlWriter.flags_depth] = t0
			r0 = 0
			.done:
		end
		ret
	end

// _tw_fmt_datetime(dst, cap, dt) -> (written, ok)
align 4
_tw_fmt_datetime:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dtbuf: u8[48], fracbuf: u8[16], year_v: u64, month_v: u64, day_v: u64, hour_v: u64, minute_v: u64, second_v: u64, kind_v: u64, nsec_v: u64, tz_v: u64, tzz_v: u64, flen_v: u64, lead_v: u64, idx_v: u64, dim_v: u64), align 16
			sv0 = a0
			sv1 = a1
			if a2 == 0 then
				goto .fail
			end
			sv2 = a2
			t0 = mem16[sv2 + TomlDateTime.year]
			mem64[stack + frame.year_v] = t0
			t0 = mem8[sv2 + TomlDateTime.month]
			mem64[stack + frame.month_v] = t0
			t0 = mem8[sv2 + TomlDateTime.day]
			mem64[stack + frame.day_v] = t0
			t0 = mem8[sv2 + TomlDateTime.hour]
			mem64[stack + frame.hour_v] = t0
			t0 = mem8[sv2 + TomlDateTime.minute]
			mem64[stack + frame.minute_v] = t0
			t0 = mem8[sv2 + TomlDateTime.second]
			mem64[stack + frame.second_v] = t0
			t0 = mem8[sv2 + TomlDateTime.kind]
			mem64[stack + frame.kind_v] = t0
			t0 = mem32[sv2 + TomlDateTime.nsec]
			mem64[stack + frame.nsec_v] = t0
			t0 = mem16[sv2 + TomlDateTime.tz_offset]
			movi @a3, 0x8000
			if t0 >=u a3 then
				movi @t1, 0x10000
				t0 -= t1
			end
			mem64[stack + frame.tz_v] = t0
			t0 = mem8[sv2 + TomlDateTime.tz_is_z]
			if t0 ~= 0 then
				t0 = 1
			end
			mem64[stack + frame.tzz_v] = t0
			t0 = mem64[stack + frame.kind_v]
			if t0 >=u 11 then
				if t0 <=u 14 then
					t0 -= 10
					mem64[stack + frame.kind_v] = t0
				end
			end
			if t0 == 0 then
				goto .fail
			end
			if t0 >u 4 then
				goto .fail
			end
			// date kinds 1,2,3
			if t0 <=u 3 then
				t1 = mem64[stack + frame.year_v]
				movi @a3, 9999
				if t1 >u a3 then
					goto .fail
				end
				t1 = mem64[stack + frame.month_v]
				if t1 <u 1 then
					goto .fail
				end
				if t1 >u 12 then
					goto .fail
				end
				t1 = mem64[stack + frame.day_v]
				if t1 <u 1 then
					goto .fail
				end
				if t1 >u 31 then
					goto .fail
				end
				// strict days-in-month with Gregorian leap year
				t1 = mem64[stack + frame.month_v]
				t0 = 31
				match t1
					when 2 then
						t0 = 28
						t1 = mem64[stack + frame.year_v]
						t1 &= 3
						if t1 == 0 then
							t1 = mem64[stack + frame.year_v]
							while t1 >=u 100 do
								t1 -= 100
							end
							if t1 ~= 0 then
								t0 = 29
							else
								t1 = mem64[stack + frame.year_v]
								while t1 >=u 400 do
									t1 -= 400
								end
								if t1 == 0 then
									t0 = 29
								end
							end
						end
					when 4, 6, 9, 11 then
						t0 = 30
				end
				mem64[stack + frame.dim_v] = t0
				t1 = mem64[stack + frame.day_v]
				if t1 >u t0 then
					goto .fail
				end
			end
			// time kinds 1,2,4
			if t0 ~= 3 then
				t1 = mem64[stack + frame.hour_v]
				if t1 >u 23 then
					goto .fail
				end
				t1 = mem64[stack + frame.minute_v]
				if t1 >u 59 then
					goto .fail
				end
				t1 = mem64[stack + frame.second_v]
				if t1 >u 60 then
					goto .fail
				end
				t1 = mem64[stack + frame.nsec_v]
				movi @a3, 999999999
				if t1 >u a3 then
					goto .fail
				end
			end
			// tz validation for kind 1 without Z
			t0 = mem64[stack + frame.kind_v]
			if t0 == 1 then
				t1 = mem64[stack + frame.tzz_v]
				if t1 == 0 then
					t1 = mem64[stack + frame.tz_v]
					t0 = -1439
					if t1 <s t0 then
						goto .fail
					end
					movi @t0, 1439
					if t1 >s t0 then
						goto .fail
					end
				end
			end
			addr_stack @sv3, frame.dtbuf
			// date part for kinds 1,2,3
			t0 = mem64[stack + frame.kind_v]
			if t0 ~= 4 then
				a0 = sv3
				a1 = 48
				a2 = mem64[stack + frame.year_v]
				invoke fmt.u64_dec4
				sv3 += 4
				t0 = '-'
				mem8[sv3] = t0
				sv3 += 1
				a0 = sv3
				a1 = 48
				a2 = mem64[stack + frame.month_v]
				invoke fmt.u64_dec2
				sv3 += 2
				t0 = '-'
				mem8[sv3] = t0
				sv3 += 1
				a0 = sv3
				a1 = 48
				a2 = mem64[stack + frame.day_v]
				invoke fmt.u64_dec2
				sv3 += 2
			end
			t0 = mem64[stack + frame.kind_v]
			if t0 == 1 then
				t1 = 'T'
				mem8[sv3] = t1
				sv3 += 1
			elseif t0 == 2 then
				t1 = 'T'
				mem8[sv3] = t1
				sv3 += 1
			end
			// time part for kinds 1,2,4
			t0 = mem64[stack + frame.kind_v]
			if t0 ~= 3 then
				a0 = sv3
				a1 = 48
				a2 = mem64[stack + frame.hour_v]
				invoke fmt.u64_dec2
				sv3 += 2
				t0 = ':'
				mem8[sv3] = t0
				sv3 += 1
				a0 = sv3
				a1 = 48
				a2 = mem64[stack + frame.minute_v]
				invoke fmt.u64_dec2
				sv3 += 2
				t0 = ':'
				mem8[sv3] = t0
				sv3 += 1
				a0 = sv3
				a1 = 48
				a2 = mem64[stack + frame.second_v]
				invoke fmt.u64_dec2
				sv3 += 2
				t0 = mem64[stack + frame.nsec_v]
				if t0 ~= 0 then
					addr_stack @a0, frame.fracbuf
					a1 = 16
					a2 = t0
					invoke fmt.u64_dec
					t0 = 9
					t0 -= r0
					// lead = 9 - digits in t0
					mem64[stack + frame.lead_v] = t0
					t0 = 9
					mem64[stack + frame.flen_v] = t0
					.trim_loop:
					t0 = mem64[stack + frame.flen_v]
					if t0 == 0 then
						goto .trim_done
					end
					t0 -= 1
					mem64[stack + frame.idx_v] = t0
					t1 = mem64[stack + frame.lead_v]
					if t0 <u t1 then
						t0 = '0'
					else
						t0 -= t1
						addr_stack @t1, frame.fracbuf
						t1 += t0
						t0 = mem8[t1]
					end
					if t0 ~= '0' then
						goto .trim_done
					end
					t0 = mem64[stack + frame.idx_v]
					mem64[stack + frame.flen_v] = t0
					goto .trim_loop
					.trim_done:
					t0 = '.'
					mem8[sv3] = t0
					sv3 += 1
					t0 = 0
					mem64[stack + frame.idx_v] = t0
					.frac_loop:
					t1 = mem64[stack + frame.idx_v]
					t0 = mem64[stack + frame.flen_v]
					if t1 >=u t0 then
						goto .frac_done
					end
					t0 = mem64[stack + frame.lead_v]
					if t1 <u t0 then
						t0 = '0'
					else
						t1 -= t0
						addr_stack @t0, frame.fracbuf
						t0 += t1
						t0 = mem8[t0]
					end
					mem8[sv3] = t0
					sv3 += 1
					t1 = mem64[stack + frame.idx_v]
					t1 += 1
					mem64[stack + frame.idx_v] = t1
					goto .frac_loop
					.frac_done:
				end
			end
			// zone for kind 1
			t0 = mem64[stack + frame.kind_v]
			if t0 == 1 then
				t1 = mem64[stack + frame.tzz_v]
				if t1 ~= 0 then
					t1 = 'Z'
					mem8[sv3] = t1
					sv3 += 1
				else
					t1 = mem64[stack + frame.tz_v]
					if t1 <s 0 then
						t0 = '-'
						t1 = -t1
					else
						t0 = '+'
					end
					mem8[sv3] = t0
					sv3 += 1
					mem64[stack + frame.tz_v] = t1
					t0 = 0
					mem64[stack + frame.lead_v] = t0
					.tz_loop:
					t1 = mem64[stack + frame.tz_v]
					if t1 <u 60 then
						goto .tz_done
					end
					t1 -= 60
					mem64[stack + frame.tz_v] = t1
					t0 = mem64[stack + frame.lead_v]
					t0 += 1
					mem64[stack + frame.lead_v] = t0
					goto .tz_loop
					.tz_done:
					a0 = sv3
					a1 = 48
					a2 = mem64[stack + frame.lead_v]
					invoke fmt.u64_dec2
					sv3 += 2
					t0 = ':'
					mem8[sv3] = t0
					sv3 += 1
					a0 = sv3
					a1 = 48
					a2 = mem64[stack + frame.tz_v]
					invoke fmt.u64_dec2
					sv3 += 2
				end
			end
			// copy dtbuf -> dst if cap sufficient
			addr_stack @t1, frame.dtbuf
			t0 = sv3
			t0 -= t1
			sv4 = t0
			if sv1 <u t0 then
				goto .fail
			end
			a0 = sv0
			a1 = t1
			a2 = sv4
			invoke _tw_copy
			r0 = sv4
			r1 = 1
			goto .done
			.fail:
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

// writer_datetime(w, dt)
align 4
writer_datetime:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_f: u64, dt_v: u64, post_v: u64, rem_v: u64), align 16
			sv0 = a0
			mem64[stack + frame.dt_v] = a1
			sv1 = mem64[sv0 + TomlWriter.flags_depth]
			t0 = sv1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = 0
				goto .done
			end
			mem64[stack + frame.orig_f] = sv1
			if a1 == 0 then
				goto .fail
			end
			a0 = sv0
			a1 = sv1
			invoke _tw_val_state
			if r1 == 0 then
				mem64[sv0 + TomlWriter.flags_depth] = r0
				r0 = 0
				goto .done
			end
			sv2 = r0
			sv3 = r1
			sv4 = mem64[sv0 + TomlWriter.cur]
			t0 = mem64[sv0 + TomlWriter.end_ptr]
			if sv4 >u t0 then
				goto .fail
			end
			t0 -= sv4
			mem64[stack + frame.rem_v] = t0
			if sv3 == 2 then
				t1 = mem64[stack + frame.rem_v]
				if t1 <u 2 then
					goto .fail
				end
				t0 = ','
				mem8[sv4] = t0
				t0 = ' '
				mem8[sv4 + 1] = t0
				sv4 += 2
				t1 -= 2
				mem64[stack + frame.rem_v] = t1
			end
			t0 = 0
			if sv3 == 3 then
				t0 = 1
			end
			mem64[stack + frame.post_v] = t0
			t1 = mem64[stack + frame.rem_v]
			if t1 <u t0 then
				goto .fail
			end
			t1 -= t0
			a0 = sv4
			a1 = t1
			a2 = mem64[stack + frame.dt_v]
			invoke _tw_fmt_datetime
			if r1 == 0 then
				goto .fail
			end
			t0 = r0
			sv4 += t0
			t0 = mem64[stack + frame.post_v]
			if t0 ~= 0 then
				t0 = 10
				mem8[sv4] = t0
				sv4 += 1
			end
			mem64[sv0 + TomlWriter.cur] = sv4
			mem64[sv0 + TomlWriter.flags_depth] = sv2
			r0 = 1
			goto .done
			.fail:
			t0 = mem64[stack + frame.orig_f]
			movi @a3, TW_ERR
			t0 |= a3
			mem64[sv0 + TomlWriter.flags_depth] = t0
			r0 = 0
			.done:
		end
		ret
	end

// _tw_container_begin(w, is_inline)
align 4
_tw_container_begin:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_inl: u64, orig_f: u64, prefix_v: u64, flags_push: u64), align 16
			sv0 = a0
			mem64[stack + frame.is_inl] = a1
			sv1 = mem64[sv0 + TomlWriter.flags_depth]
			mem64[stack + frame.orig_f] = sv1
			t0 = sv1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = 0
				goto .done
			end
			sv4 = mem64[sv0 + TomlWriter.cur]
			t0 = mem64[sv0 + TomlWriter.end_ptr]
			if sv4 >u t0 then
				goto .fail
			end
			t0 = 0
			mem64[stack + frame.prefix_v] = t0
			t0 = sv1
			movi @a3, TW_DEPTH_MASK
			t0 &= a3
			if t0 ~= 0 then
				a0 = sv0
				a1 = t0
				invoke _tw_top_kind
				if r0 == 2 then
					goto .fail
				end
				if r0 == 1 then
					t0 = sv1
					movi @a3, TW_AFTER_KEY
					t0 &= a3
					if t0 == 0 then
						goto .fail
					end
				else
					t0 = sv1
					movi @a3, TW_NEED_COMMA
					t0 &= a3
					if t0 ~= 0 then
						t0 = 2
						mem64[stack + frame.prefix_v] = t0
					end
				end
			else
				t1 = sv1
				movi @a3, TW_AFTER_KEY
				t1 &= a3
				if t1 == 0 then
					goto .fail
				end
			end
			t0 = mem64[stack + frame.prefix_v]
			t0 += 1
			t1 = mem64[sv0 + TomlWriter.end_ptr]
			t1 -= sv4
			if t1 <u t0 then
				goto .fail
			end
			t0 = mem64[stack + frame.prefix_v]
			if t0 ~= 0 then
				t1 = ','
				mem8[sv4] = t1
				t1 = ' '
				mem8[sv4 + 1] = t1
				sv4 += 2
			end
			t0 = mem64[stack + frame.is_inl]
			if t0 ~= 0 then
				t1 = '{'
			else
				t1 = '['
			end
			mem8[sv4] = t1
			sv4 += 1
			t0 = sv1
			movi @a3, ~TW_AFTER_KEY
			t0 &= a3
			movi @a3, ~TW_NEED_COMMA
			t0 &= a3
			mem64[stack + frame.flags_push] = t0
			a0 = sv0
			a1 = t0
			a2 = mem64[stack + frame.is_inl]
			invoke _tw_push
			if r0 == 0 then
				goto .fail
			end
			mem64[sv0 + TomlWriter.cur] = sv4
			r0 = 1
			goto .done
			.fail:
			t0 = mem64[stack + frame.orig_f]
			movi @a3, TW_ERR
			t0 |= a3
			mem64[sv0 + TomlWriter.flags_depth] = t0
			r0 = 0
			.done:
		end
		ret
	end

// _tw_container_end(w, expected_kind)
align 4
_tw_container_end:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_f: u64, expect_v: u64, need_v: u64), align 16
			sv0 = a0
			mem64[stack + frame.expect_v] = a1
			sv1 = mem64[sv0 + TomlWriter.flags_depth]
			mem64[stack + frame.orig_f] = sv1
			t0 = sv1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = 0
				goto .done
			end
			sv2 = sv1
			movi @a3, TW_DEPTH_MASK
			sv2 &= a3
			if sv2 == 0 then
				goto .fail
			end
			t0 = sv1
			movi @a3, TW_AFTER_KEY
			t0 &= a3
			if t0 ~= 0 then
				goto .fail
			end
			a0 = sv0
			a1 = sv2
			invoke _tw_top_kind
			t0 = mem64[stack + frame.expect_v]
			if r0 ~= t0 then
				goto .fail
			end
			sv4 = mem64[sv0 + TomlWriter.cur]
			t0 = mem64[sv0 + TomlWriter.end_ptr]
			if sv4 >u t0 then
				goto .fail
			end
			t0 -= sv4
			t1 = 1
			if sv2 == 1 then
				t1 = 2
			end
			mem64[stack + frame.need_v] = t1
			if t0 <u t1 then
				goto .fail
			end
			t0 = mem64[stack + frame.expect_v]
			if t0 ~= 0 then
				t1 = '}'
			else
				t1 = ']'
			end
			mem8[sv4] = t1
			if sv2 == 1 then
				t1 = 10
				mem8[sv4 + 1] = t1
			end
			t1 = mem64[stack + frame.need_v]
			sv4 += t1
			sv2 -= 1
			t0 = sv1
			movi @a3, ~TW_DEPTH_MASK
			t0 &= a3
			t0 |= sv2
			movi @a3, ~TW_AFTER_KEY
			t0 &= a3
			if sv2 == 0 then
				movi @a3, ~TW_NEED_COMMA
				t0 &= a3
				movi @a3, TW_WROTE_ANY
				t0 |= a3
			else
				movi @a3, TW_NEED_COMMA
				t0 |= a3
			end
			mem64[sv0 + TomlWriter.cur] = sv4
			mem64[sv0 + TomlWriter.flags_depth] = t0
			r0 = 1
			goto .done
			.fail:
			t0 = mem64[stack + frame.orig_f]
			movi @a3, TW_ERR
			t0 |= a3
			mem64[sv0 + TomlWriter.flags_depth] = t0
			r0 = 0
			.done:
		end
		ret
	end

// writer_array_begin(w)
align 4
writer_array_begin:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a3 @ abi.arg3
		let r0 @ abi.ret0
		a1 = 0
		tail_invoke _tw_container_begin
	end

// writer_array_end(w)
align 4
writer_array_end:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a3 @ abi.arg3
		let r0 @ abi.ret0
		a1 = 0
		tail_invoke _tw_container_end
	end

// writer_inline_table_begin(w)
align 4
writer_inline_table_begin:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a3 @ abi.arg3
		let r0 @ abi.ret0
		a1 = 1
		tail_invoke _tw_container_begin
	end

// writer_inline_table_end(w)
align 4
writer_inline_table_end:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a3 @ abi.arg3
		let r0 @ abi.ret0
		a1 = 1
		tail_invoke _tw_container_end
	end

// _tw_table_header(w, name, len, is_array) -> bool
align 4
_tw_table_header:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_f: u64, name_p: u64, is_arr: u64, end_p: u64, close_v: u64, seg_start: u64, first_v: u64, seg_p: u64, seg_n: u64, rem_v: u64, bare_v: u64), align 16
			sv0 = a0
			mem64[stack + frame.is_arr] = a3
			sv1 = mem64[sv0 + TomlWriter.flags_depth]
			mem64[stack + frame.orig_f] = sv1
			t0 = sv1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = 0
				goto .done
			end
			t0 = sv1
			movi @a3, TW_DEPTH_MASK
			t0 &= a3
			if t0 ~= 0 then
				goto .fail
			end
			t0 = sv1
			movi @a3, TW_AFTER_KEY
			t0 &= a3
			if t0 ~= 0 then
				goto .fail
			end
			if a2 ~= 0 then
				if a1 == 0 then
					goto .fail
				end
			end
			mem64[stack + frame.name_p] = a1
			sv3 = a2
			sv4 = mem64[sv0 + TomlWriter.cur]
			sv2 = mem64[sv0 + TomlWriter.end_ptr]
			mem64[stack + frame.end_p] = sv2
			if sv4 >u sv2 then
				goto .fail
			end
			t0 = sv2
			t0 -= sv4
			mem64[stack + frame.rem_v] = t0
			if sv3 == 0 then
				goto .slow
			end
			a0 = mem64[stack + frame.name_p]
			a1 = sv3
			invoke scan.scan_bare_key
			if r0 ~= sv3 then
				goto .slow
			end
			t1 = mem64[stack + frame.is_arr]
			if t1 ~= 0 then
				t0 = 5
			else
				t0 = 3
			end
			t1 = mem64[stack + frame.rem_v]
			if t1 <u t0 then
				goto .fail
			end
			t1 -= t0
			if sv3 >u t1 then
				goto .fail
			end
			t1 = mem64[stack + frame.is_arr]
			if t1 ~= 0 then
				t0 = '['
				mem8[sv4] = t0
				mem8[sv4 + 1] = t0
				sv4 += 2
			else
				t0 = '['
				mem8[sv4] = t0
				sv4 += 1
			end
			a0 = sv4
			a1 = mem64[stack + frame.name_p]
			a2 = sv3
			invoke _tw_copy
			sv4 += sv3
			t1 = mem64[stack + frame.is_arr]
			if t1 ~= 0 then
				t0 = ']'
				mem8[sv4] = t0
				mem8[sv4 + 1] = t0
				t0 = 10
				mem8[sv4 + 2] = t0
				sv4 += 3
			else
				t0 = ']'
				mem8[sv4] = t0
				t0 = 10
				mem8[sv4 + 1] = t0
				sv4 += 2
			end
			goto .commit
			.slow:
			t0 = mem64[stack + frame.rem_v]
			t1 = mem64[stack + frame.is_arr]
			if t1 ~= 0 then
				t1 = 3
				mem64[stack + frame.close_v] = t1
				if t0 <u 5 then
					goto .fail
				end
				t1 = '['
				mem8[sv4] = t1
				mem8[sv4 + 1] = t1
				sv4 += 2
			else
				t1 = 2
				mem64[stack + frame.close_v] = t1
				if t0 <u 3 then
					goto .fail
				end
				t1 = '['
				mem8[sv4] = t1
				sv4 += 1
			end
			t0 = 0
			mem64[stack + frame.seg_start] = t0
			t0 = 1
			mem64[stack + frame.first_v] = t0
			t0 = 0
			// sv4 is cur; sv3 is len; index in local idx_v? Use t1 as idx loop variable? invokes clobber t1. Store idx in local.
			// reuse seg_start? no. Add idx via stack? Use local not declared? use sv2 as idx!
			sv2 = 0
			.seg_loop:
			if sv2 >u sv3 then
				goto .seg_done
			end
			t0 = 0
			if sv2 == sv3 then
				t0 = 1
			else
				t1 = mem64[stack + frame.name_p]
				t1 += sv2
				t1 = mem8[t1]
				if t1 == '.' then
					t0 = 1
				end
			end
			if t0 == 0 then
				sv2 += 1
				goto .seg_loop
			end
			// emit dot if not first
			t0 = mem64[stack + frame.first_v]
			if t0 == 0 then
				t1 = mem64[stack + frame.end_p]
				if sv4 >=u t1 then
					goto .fail
				end
				t1 -= sv4
				t0 = mem64[stack + frame.close_v]
				t0 += 1
				if t1 <u t0 then
					goto .fail
				end
				t1 = '.'
				mem8[sv4] = t1
				sv4 += 1
			end
			t0 = 0
			mem64[stack + frame.first_v] = t0
			t0 = mem64[stack + frame.seg_start]
			mem64[stack + frame.seg_n] = sv2
			t1 = mem64[stack + frame.seg_n]
			t1 -= t0
			mem64[stack + frame.seg_n] = t1
			t1 = mem64[stack + frame.name_p]
			t1 += t0
			mem64[stack + frame.seg_p] = t1
			// rem
			t1 = mem64[stack + frame.end_p]
			t1 -= sv4
			mem64[stack + frame.rem_v] = t1
			t0 = 1
			mem64[stack + frame.bare_v] = t0
			t1 = mem64[stack + frame.seg_n]
			if t1 == 0 then
				t0 = 0
				mem64[stack + frame.bare_v] = t0
			else
				a0 = mem64[stack + frame.seg_p]
				a1 = t1
				invoke scan.scan_bare_key
				t1 = mem64[stack + frame.seg_n]
				if r0 ~= t1 then
					t0 = 0
					mem64[stack + frame.bare_v] = t0
				end
			end
			t0 = mem64[stack + frame.bare_v]
			if t0 ~= 0 then
				t0 = mem64[stack + frame.close_v]
				t1 = mem64[stack + frame.rem_v]
				if t1 <u t0 then
					goto .fail
				end
				t1 -= t0
				t0 = mem64[stack + frame.seg_n]
				if t0 >u t1 then
					goto .fail
				end
				a0 = sv4
				a1 = mem64[stack + frame.seg_p]
				a2 = mem64[stack + frame.seg_n]
				invoke _tw_copy
				t0 = mem64[stack + frame.seg_n]
				sv4 += t0
			else
				t0 = mem64[stack + frame.close_v]
				t0 += 2
				t1 = mem64[stack + frame.rem_v]
				if t1 <u t0 then
					goto .fail
				end
				t1 -= t0
				t0 = '"'
				mem8[sv4] = t0
				a0 = sv4
				a0 += 1
				a1 = t1
				a2 = mem64[stack + frame.seg_p]
				a3 = mem64[stack + frame.seg_n]
				invoke scan.copy_escape_quoted
				if r1 == 0 then
					goto .fail
				end
				t0 = r0
				sv4 += 1
				sv4 += t0
				t0 = '"'
				mem8[sv4] = t0
				sv4 += 1
			end
			if sv2 <u sv3 then
				t0 = sv2
				t0 += 1
				mem64[stack + frame.seg_start] = t0
			end
			sv2 += 1
			goto .seg_loop
			.seg_done:
			t0 = mem64[stack + frame.is_arr]
			if t0 ~= 0 then
				t1 = ']'
				mem8[sv4] = t1
				mem8[sv4 + 1] = t1
				t1 = 10
				mem8[sv4 + 2] = t1
				sv4 += 3
			else
				t1 = ']'
				mem8[sv4] = t1
				t1 = 10
				mem8[sv4 + 1] = t1
				sv4 += 2
			end
			.commit:
			t0 = sv1
			movi @a3, ~TW_DEPTH_MASK
			t0 &= a3
			movi @a3, ~TW_NEED_COMMA
			t0 &= a3
			movi @a3, ~TW_AFTER_KEY
			t0 &= a3
			movi @a3, TW_WROTE_ANY
			t0 |= a3
			mem64[sv0 + TomlWriter.cur] = sv4
			mem64[sv0 + TomlWriter.flags_depth] = t0
			r0 = 1
			goto .done
			.fail:
			t0 = mem64[stack + frame.orig_f]
			movi @a3, TW_ERR
			t0 |= a3
			mem64[sv0 + TomlWriter.flags_depth] = t0
			r0 = 0
			.done:
		end
		ret
	end

// writer_table(w, name, len)
align 4
writer_table:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		a3 = 0
		tail_invoke _tw_table_header
	end

// writer_array_table(w, name, len)
align 4
writer_array_table:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		a3 = 1
		tail_invoke _tw_table_header
	end

// _tw_kv_begin(w, key, klen) -> (cur_after_key, final_flags; TW_ERR on failure)
align 4
_tw_kv_begin:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 0
			movi @r1, TW_ERR
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(key_v: u64, kn_v: u64, cur_v: u64), align 16
			mem64[stack + frame.key_v] = a1
			mem64[stack + frame.kn_v] = a2
			sv0 = a0
			sv1 = mem64[sv0 + TomlWriter.flags_depth]
			t0 = sv1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = mem64[sv0 + TomlWriter.cur]
				r1 = sv1
				goto .done
			end
			sv2 = mem64[sv0 + TomlWriter.cur]
			mem64[stack + frame.cur_v] = sv2
			a0 = sv0
			a1 = mem64[stack + frame.key_v]
			a2 = mem64[stack + frame.kn_v]
			a3 = sv2
			invoke _tw_key_emit
			sv3 = r0
			t0 = r1
			t1 = t0
			movi @a3, TW_ERR
			t1 &= a3
			if t1 ~= 0 then
				r0 = sv3
				r1 = t0
				goto .done
			end
			t1 = t0
			movi @a3, TW_DEPTH_MASK
			t1 &= a3
			if t1 == 0 then
				movi @a3, TW_WROTE_ANY
				t0 |= a3
				movi @a3, ~TW_NEED_COMMA
				t0 &= a3
			else
				movi @a3, TW_NEED_COMMA
				t0 |= a3
			end
			movi @a3, ~TW_AFTER_KEY
			t0 &= a3
			r0 = sv3
			r1 = t0
			.done:
		end
		ret
	end

// writer_kv_i64(w, key, klen, val)
align 4
writer_kv_i64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_f: u64, val_v: u64, post_v: u64), align 16
			sv0 = a0
			mem64[stack + frame.val_v] = a3
			sv1 = mem64[sv0 + TomlWriter.flags_depth]
			t0 = sv1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = 0
				goto .done
			end
			mem64[stack + frame.orig_f] = sv1
			a0 = sv0
			invoke _tw_kv_begin
			t0 = r1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				mem64[sv0 + TomlWriter.flags_depth] = r1
				r0 = 0
				goto .done
			end
			sv2 = r0
			sv3 = r1
			t0 = 0
			t1 = sv3
			movi @a3, TW_DEPTH_MASK
			t1 &= a3
			if t1 == 0 then
				t0 = 1
			end
			mem64[stack + frame.post_v] = t0
			t1 = mem64[sv0 + TomlWriter.end_ptr]
			if sv2 >u t1 then
				goto .fail
			end
			t1 -= sv2
			if t1 <u t0 then
				goto .fail
			end
			t1 -= t0
			a0 = sv2
			a1 = t1
			a2 = mem64[stack + frame.val_v]
			invoke fmt.i64_dec
			if r1 == 0 then
				goto .fail
			end
			t0 = r0
			sv2 += t0
			t0 = mem64[stack + frame.post_v]
			if t0 ~= 0 then
				t0 = 10
				mem8[sv2] = t0
				sv2 += 1
			end
			mem64[sv0 + TomlWriter.cur] = sv2
			mem64[sv0 + TomlWriter.flags_depth] = sv3
			r0 = 1
			goto .done
			.fail:
			t0 = mem64[stack + frame.orig_f]
			movi @a3, TW_ERR
			t0 |= a3
			mem64[sv0 + TomlWriter.flags_depth] = t0
			r0 = 0
			.done:
		end
		ret
	end

// writer_kv_u64(w, key, klen, val)
align 4
writer_kv_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_f: u64, val_v: u64, post_v: u64), align 16
			sv0 = a0
			mem64[stack + frame.val_v] = a3
			sv1 = mem64[sv0 + TomlWriter.flags_depth]
			t0 = sv1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = 0
				goto .done
			end
			mem64[stack + frame.orig_f] = sv1
			a0 = sv0
			invoke _tw_kv_begin
			t0 = r1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				mem64[sv0 + TomlWriter.flags_depth] = r1
				r0 = 0
				goto .done
			end
			sv2 = r0
			sv3 = r1
			t0 = 0
			t1 = sv3
			movi @a3, TW_DEPTH_MASK
			t1 &= a3
			if t1 == 0 then
				t0 = 1
			end
			mem64[stack + frame.post_v] = t0
			t1 = mem64[sv0 + TomlWriter.end_ptr]
			if sv2 >u t1 then
				goto .fail
			end
			t1 -= sv2
			if t1 <u t0 then
				goto .fail
			end
			t1 -= t0
			a0 = sv2
			a1 = t1
			a2 = mem64[stack + frame.val_v]
			invoke fmt.u64_dec
			if r1 == 0 then
				goto .fail
			end
			t0 = r0
			sv2 += t0
			t0 = mem64[stack + frame.post_v]
			if t0 ~= 0 then
				t0 = 10
				mem8[sv2] = t0
				sv2 += 1
			end
			mem64[sv0 + TomlWriter.cur] = sv2
			mem64[sv0 + TomlWriter.flags_depth] = sv3
			r0 = 1
			goto .done
			.fail:
			t0 = mem64[stack + frame.orig_f]
			movi @a3, TW_ERR
			t0 |= a3
			mem64[sv0 + TomlWriter.flags_depth] = t0
			r0 = 0
			.done:
		end
		ret
	end

// writer_kv_bool(w, key, klen, val)
align 4
writer_kv_bool:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_f: u64, val_v: u64, post_v: u64), align 16
			sv0 = a0
			mem64[stack + frame.val_v] = a3
			sv1 = mem64[sv0 + TomlWriter.flags_depth]
			t0 = sv1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = 0
				goto .done
			end
			mem64[stack + frame.orig_f] = sv1
			a0 = sv0
			invoke _tw_kv_begin
			t0 = r1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				mem64[sv0 + TomlWriter.flags_depth] = r1
				r0 = 0
				goto .done
			end
			sv2 = r0
			sv3 = r1
			t0 = 0
			t1 = sv3
			movi @a3, TW_DEPTH_MASK
			t1 &= a3
			if t1 == 0 then
				t0 = 1
			end
			mem64[stack + frame.post_v] = t0
			t1 = mem64[sv0 + TomlWriter.end_ptr]
			if sv2 >u t1 then
				goto .fail
			end
			t1 -= sv2
			t0 = mem64[stack + frame.val_v]
			if t0 ~= 0 then
				t0 = mem64[stack + frame.post_v]
				t0 += 4
				if t1 <u t0 then
					goto .fail
				end
				movi @t0, 0x65757274
				mem32[sv2] = t0:32
				sv2 += 4
			else
				t0 = mem64[stack + frame.post_v]
				t0 += 5
				if t1 <u t0 then
					goto .fail
				end
				movi @t0, 0x736c6166
				mem32[sv2] = t0:32
				t0 = 'e'
				mem8[sv2 + 4] = t0
				sv2 += 5
			end
			t0 = mem64[stack + frame.post_v]
			if t0 ~= 0 then
				t0 = 10
				mem8[sv2] = t0
				sv2 += 1
			end
			mem64[sv0 + TomlWriter.cur] = sv2
			mem64[sv0 + TomlWriter.flags_depth] = sv3
			r0 = 1
			goto .done
			.fail:
			t0 = mem64[stack + frame.orig_f]
			movi @a3, TW_ERR
			t0 |= a3
			mem64[sv0 + TomlWriter.flags_depth] = t0
			r0 = 0
			.done:
		end
		ret
	end

// writer_kv_f64_bits(w, key, klen, bits)
align 4
writer_kv_f64_bits:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_f: u64, bits_v: u64, post_v: u64), align 16
			sv0 = a0
			mem64[stack + frame.bits_v] = a3
			sv1 = mem64[sv0 + TomlWriter.flags_depth]
			t0 = sv1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = 0
				goto .done
			end
			mem64[stack + frame.orig_f] = sv1
			a0 = sv0
			invoke _tw_kv_begin
			t0 = r1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				mem64[sv0 + TomlWriter.flags_depth] = r1
				r0 = 0
				goto .done
			end
			sv2 = r0
			sv3 = r1
			t0 = 0
			t1 = sv3
			movi @a3, TW_DEPTH_MASK
			t1 &= a3
			if t1 == 0 then
				t0 = 1
			end
			mem64[stack + frame.post_v] = t0
			t1 = mem64[sv0 + TomlWriter.end_ptr]
			if sv2 >u t1 then
				goto .fail
			end
			t1 -= sv2
			if t1 <u t0 then
				goto .fail
			end
			t1 -= t0
			a0 = sv2
			a1 = t1
			a2 = mem64[stack + frame.bits_v]
			invoke _tw_fmt_f64
			if r1 == 0 then
				goto .fail
			end
			t0 = r0
			sv2 += t0
			t0 = mem64[stack + frame.post_v]
			if t0 ~= 0 then
				t0 = 10
				mem8[sv2] = t0
				sv2 += 1
			end
			mem64[sv0 + TomlWriter.cur] = sv2
			mem64[sv0 + TomlWriter.flags_depth] = sv3
			r0 = 1
			goto .done
			.fail:
			t0 = mem64[stack + frame.orig_f]
			movi @a3, TW_ERR
			t0 |= a3
			mem64[sv0 + TomlWriter.flags_depth] = t0
			r0 = 0
			.done:
		end
		ret
	end

// writer_kv_datetime(w, key, klen, dt)
align 4
writer_kv_datetime:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_f: u64, dt_v: u64, post_v: u64), align 16
			sv0 = a0
			mem64[stack + frame.dt_v] = a3
			sv1 = mem64[sv0 + TomlWriter.flags_depth]
			t0 = sv1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = 0
				goto .done
			end
			mem64[stack + frame.orig_f] = sv1
			t0 = mem64[stack + frame.dt_v]
			if t0 == 0 then
				goto .fail
			end
			a0 = sv0
			invoke _tw_kv_begin
			t0 = r1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				mem64[sv0 + TomlWriter.flags_depth] = r1
				r0 = 0
				goto .done
			end
			sv2 = r0
			sv3 = r1
			t0 = 0
			t1 = sv3
			movi @a3, TW_DEPTH_MASK
			t1 &= a3
			if t1 == 0 then
				t0 = 1
			end
			mem64[stack + frame.post_v] = t0
			t1 = mem64[sv0 + TomlWriter.end_ptr]
			if sv2 >u t1 then
				goto .fail
			end
			t1 -= sv2
			if t1 <u t0 then
				goto .fail
			end
			t1 -= t0
			a0 = sv2
			a1 = t1
			a2 = mem64[stack + frame.dt_v]
			invoke _tw_fmt_datetime
			if r1 == 0 then
				goto .fail
			end
			t0 = r0
			sv2 += t0
			t0 = mem64[stack + frame.post_v]
			if t0 ~= 0 then
				t0 = 10
				mem8[sv2] = t0
				sv2 += 1
			end
			mem64[sv0 + TomlWriter.cur] = sv2
			mem64[sv0 + TomlWriter.flags_depth] = sv3
			r0 = 1
			goto .done
			.fail:
			t0 = mem64[stack + frame.orig_f]
			movi @a3, TW_ERR
			t0 |= a3
			mem64[sv0 + TomlWriter.flags_depth] = t0
			r0 = 0
			.done:
		end
		ret
	end

// writer_kv_str_batch(w, kvs, count)
align 4
writer_kv_str_batch:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_f: u64, end_v: u64, depth_v: u64, key_p: u64, key_n: u64, val_p: u64, val_n: u64, rem_v: u64, bare_v: u64, sep_v: u64, post_v: u64), align 16
			sv0 = a0
			sv3 = a1
			sv4 = a2
			sv2 = mem64[sv0 + TomlWriter.flags_depth]
			t0 = sv2
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = 0
				goto .done
			end
			mem64[stack + frame.orig_f] = sv2
			t0 = sv2
			movi @a3, TW_DEPTH_MASK
			t0 &= a3
			mem64[stack + frame.depth_v] = t0
			t1 = sv2
			movi @a3, TW_AFTER_KEY
			t1 &= a3
			if t1 ~= 0 then
				goto .fail
			end
			if t0 ~= 0 then
				a0 = sv0
				a1 = t0
				invoke _tw_top_kind
				if r0 ~= 1 then
					goto .fail
				end
			end
			if sv4 == 0 then
				r0 = 1
				goto .done
			end
			if sv3 == 0 then
				t0 = sv2
				movi @a3, TW_ERR
				t0 |= a3
				mem64[sv0 + TomlWriter.flags_depth] = t0
				r0 = 0
				goto .done
			end
			sv1 = mem64[sv0 + TomlWriter.cur]
			t0 = mem64[sv0 + TomlWriter.end_ptr]
			mem64[stack + frame.end_v] = t0
			// precompute sep length and postfix length
			t0 = 3
			t1 = sv2
			movi @a3, TW_COMPACT_EQ
			t1 &= a3
			if t1 ~= 0 then
				t0 = 1
			end
			mem64[stack + frame.sep_v] = t0
			t0 = 0
			t1 = mem64[stack + frame.depth_v]
			if t1 == 0 then
				t0 = 1
			end
			mem64[stack + frame.post_v] = t0
			.loop:
			if sv4 == 0 then
				mem64[sv0 + TomlWriter.cur] = sv1
				mem64[sv0 + TomlWriter.flags_depth] = sv2
				r0 = 1
				goto .done
			end
			t0 = mem64[sv3 + TomlStrKv.key_ptr]
			mem64[stack + frame.key_p] = t0
			t0 = mem64[sv3 + TomlStrKv.key_len]
			mem64[stack + frame.key_n] = t0
			t0 = mem64[sv3 + TomlStrKv.val_ptr]
			mem64[stack + frame.val_p] = t0
			t0 = mem64[sv3 + TomlStrKv.val_len]
			mem64[stack + frame.val_n] = t0
			t0 = mem64[stack + frame.key_n]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.key_p]
				if t1 == 0 then
					goto .fail
				end
			end
			t0 = mem64[stack + frame.val_n]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.val_p]
				if t1 == 0 then
					goto .fail
				end
			end
			// comma prefix for inline-table keys
			t0 = mem64[stack + frame.depth_v]
			if t0 ~= 0 then
				t1 = sv2
				movi @a3, TW_NEED_COMMA
				t1 &= a3
				if t1 ~= 0 then
					t0 = mem64[stack + frame.end_v]
					if t0 <u sv1 then
						goto .fail
					end
					t0 -= sv1
					if t0 <u 2 then
						goto .fail
					end
					t1 = ','
					mem8[sv1] = t1
					t1 = ' '
					mem8[sv1 + 1] = t1
					sv1 += 2
				end
			end
			// bare key check
			t0 = 1
			mem64[stack + frame.bare_v] = t0
			t0 = mem64[stack + frame.key_n]
			if t0 == 0 then
				t0 = 0
				mem64[stack + frame.bare_v] = t0
			else
				a0 = mem64[stack + frame.key_p]
				a1 = t0
				invoke scan.scan_bare_key
				t0 = mem64[stack + frame.key_n]
				if r0 ~= t0 then
					t1 = 0
					mem64[stack + frame.bare_v] = t1
				end
			end
			t0 = mem64[stack + frame.bare_v]
			if t0 ~= 0 then
				t0 = mem64[stack + frame.sep_v]
				t1 = mem64[stack + frame.end_v]
				if t1 <u sv1 then
					goto .fail
				end
				t1 -= sv1
				if t1 <u t0 then
					goto .fail
				end
				t1 -= t0
				t0 = mem64[stack + frame.key_n]
				if t0 >u t1 then
					goto .fail
				end
				a0 = sv1
				a1 = mem64[stack + frame.key_p]
				a2 = mem64[stack + frame.key_n]
				invoke _tw_copy
				t0 = mem64[stack + frame.key_n]
				sv1 += t0
			else
				t0 = mem64[stack + frame.sep_v]
				t0 += 2
				t1 = mem64[stack + frame.end_v]
				if t1 <u sv1 then
					goto .fail
				end
				t1 -= sv1
				if t1 <u t0 then
					goto .fail
				end
				t1 -= t0
				t0 = '"'
				mem8[sv1] = t0
				a0 = sv1
				a0 += 1
				a1 = t1
				a2 = mem64[stack + frame.key_p]
				a3 = mem64[stack + frame.key_n]
				invoke scan.copy_escape_quoted
				if r1 == 0 then
					goto .fail
				end
				t0 = r0
				sv1 += 1
				sv1 += t0
				t0 = '"'
				mem8[sv1] = t0
				sv1 += 1
			end
			// separator
			t0 = mem64[stack + frame.sep_v]
			if t0 == 1 then
				t0 = '='
				mem8[sv1] = t0
				sv1 += 1
			else
				t0 = ' '
				mem8[sv1] = t0
				t0 = '='
				mem8[sv1 + 1] = t0
				t0 = ' '
				mem8[sv1 + 2] = t0
				sv1 += 3
			end
			// value
			t0 = mem64[stack + frame.post_v]
			t0 += 2
			t1 = mem64[stack + frame.end_v]
			if t1 <u sv1 then
				goto .fail
			end
			t1 -= sv1
			if t1 <u t0 then
				goto .fail
			end
			t1 -= t0
			mem64[stack + frame.rem_v] = t1
			t0 = '"'
			mem8[sv1] = t0
			a0 = sv1
			a0 += 1
			a1 = mem64[stack + frame.rem_v]
			a2 = mem64[stack + frame.val_p]
			a3 = mem64[stack + frame.val_n]
			invoke scan.copy_escape_quoted
			if r1 == 0 then
				goto .fail
			end
			t0 = r0
			sv1 += 1
			sv1 += t0
			t0 = '"'
			mem8[sv1] = t0
			sv1 += 1
			t0 = mem64[stack + frame.post_v]
			if t0 ~= 0 then
				t0 = 10
				mem8[sv1] = t0
				sv1 += 1
			end
			// update flags
			t0 = mem64[stack + frame.depth_v]
			if t0 == 0 then
				movi @a3, ~TW_NEED_COMMA
				sv2 &= a3
				movi @a3, TW_WROTE_ANY
				sv2 |= a3
			else
				movi @a3, TW_NEED_COMMA
				sv2 |= a3
			end
			sv3 += 32
			sv4 -= 1
			goto .loop
			.fail:
			t0 = mem64[stack + frame.orig_f]
			movi @a3, TW_ERR
			t0 |= a3
			mem64[sv0 + TomlWriter.flags_depth] = t0
			r0 = 0
			.done:
		end
		ret
	end

// writer_kv_str(w, kv)
align 4
writer_kv_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		a2 = 1
		tail_invoke writer_kv_str_batch
	end

end

region text_simd_impl, exec, align=16

// _tw_copy_vec16(dst, src, len): 16B vector copy + scalar tail
align 4
_tw_copy_vec16:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, align 16
			while a2 >=u 16 do
				if_arch aarch64
					ldr q0, [@a1], 16
					str q0, [@a0], 16
				elseif_arch x86_64
					movdqu xmm0, oword [@a1]
					movdqu oword [@a0], xmm0
					add @a1, 16
					add @a0, 16
				end
				a2 -= 16
			end
			if a2 ~= 0 then
				invoke _tw_copy
			end
		end
		ret
	end

align 4
_tw_key_emit_simd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(w_v: u64, cur_v: u64, orig_f: u64, key_p: u64, key_n: u64, state: u64), align 16
			mem64[stack + frame.w_v] = a0
			mem64[stack + frame.cur_v] = a3
			mem64[stack + frame.key_p] = a1
			mem64[stack + frame.key_n] = a2
			sv0 = a3
			sv1 = mem64[a0 + TomlWriter.flags_depth]
			mem64[stack + frame.orig_f] = sv1
			t0 = sv1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = sv0
				r1 = sv1
				goto .done
			end
			if a2 ~= 0 then
				if a1 == 0 then
					goto .fail
				end
			end
			a0 = mem64[stack + frame.w_v]
			invoke _tw_key_prologue
			if r1 == 0 then
				goto .fail
			end
			sv1 = r0
			mem64[stack + frame.state] = r1
			t0 = mem64[stack + frame.w_v]
			sv2 = mem64[t0 + TomlWriter.end_ptr]
			if sv0 >u sv2 then
				goto .fail
			end
			sv3 = sv2
			sv3 -= sv0
			t0 = mem64[stack + frame.state]
			if t0 == 2 then
				if sv3 <u 2 then
					goto .fail
				end
				t0 = ','
				mem8[sv0] = t0
				t0 = ' '
				mem8[sv0 + 1] = t0
				sv0 += 2
				sv3 -= 2
			end
			t0 = sv1
			movi @a3, TW_COMPACT_EQ
			t0 &= a3
			if t0 ~= 0 then
				sv4 = 1
			else
				sv4 = 3
			end
			t0 = mem64[stack + frame.key_n]
			if t0 == 0 then
				goto .quoted
			end
			a0 = mem64[stack + frame.key_p]
			a1 = t0
			invoke scan.scan_bare_key_simd
			t0 = mem64[stack + frame.key_n]
			if r0 ~= t0 then
				goto .quoted
			end
			t0 = sv4
			if sv3 <u t0 then
				goto .fail
			end
			sv3 -= t0
			t0 = mem64[stack + frame.key_n]
			if t0 >u sv3 then
				goto .fail
			end
			a0 = sv0
			a1 = mem64[stack + frame.key_p]
			a2 = t0
			movi @a3, 16
			if a2 >=u a3 then
				invoke _tw_copy_vec16
			else
				invoke _tw_copy
			end
			t0 = mem64[stack + frame.key_n]
			sv0 += t0
			sv3 -= t0
			goto .sep
			.quoted:
			t0 = sv4
			t0 += 2
			if sv3 <u t0 then
				goto .fail
			end
			t0 = '"'
			mem8[sv0] = t0
			a0 = sv0
			a0 += 1
			a1 = sv3
			a1 -= 2
			a1 -= sv4
			a2 = mem64[stack + frame.key_p]
			a3 = mem64[stack + frame.key_n]
			invoke scan.copy_escape_quoted_simd
			if r1 == 0 then
				goto .fail
			end
			t0 = r0
			sv0 += 1
			sv0 += t0
			sv3 -= 1
			sv3 -= t0
			t0 = '"'
			mem8[sv0] = t0
			sv0 += 1
			sv3 -= 1
			.sep:
			if sv4 == 1 then
				t0 = '='
				mem8[sv0] = t0
			else
				t0 = ' '
				mem8[sv0] = t0
				t0 = '='
				mem8[sv0 + 1] = t0
				t0 = ' '
				mem8[sv0 + 2] = t0
			end
			sv0 += sv4
			r0 = sv0
			r1 = sv1
			goto .done
			.fail:
			t0 = mem64[stack + frame.orig_f]
			movi @a3, TW_ERR
			t0 |= a3
			r1 = t0
			r0 = mem64[stack + frame.cur_v]
			.done:
		end
		ret
	end

align 4
writer_key_simd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, t0 @ abi.t0
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, align 16
			sv0 = a0
			a3 = mem64[sv0 + TomlWriter.cur]
			invoke _tw_key_emit_simd
			mem64[sv0 + TomlWriter.cur] = r0
			mem64[sv0 + TomlWriter.flags_depth] = r1
			t0 = r1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 == 0 then
				r0 = 1
			else
				r0 = 0
			end
		end
		ret
	end

align 4
writer_str_simd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_f: u64, src_p: u64, src_n: u64, post_v: u64, rem_v: u64), align 16
			sv0 = a0
			mem64[stack + frame.src_p] = a1
			mem64[stack + frame.src_n] = a2
			sv1 = mem64[sv0 + TomlWriter.flags_depth]
			t0 = sv1
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = 0
				goto .done
			end
			mem64[stack + frame.orig_f] = sv1
			if a2 ~= 0 then
				if a1 == 0 then
					goto .fail
				end
			end
			a0 = sv0
			a1 = sv1
			invoke _tw_val_state
			if r1 == 0 then
				mem64[sv0 + TomlWriter.flags_depth] = r0
				r0 = 0
				goto .done
			end
			sv2 = r0
			sv3 = r1
			sv4 = mem64[sv0 + TomlWriter.cur]
			t0 = mem64[sv0 + TomlWriter.end_ptr]
			if sv4 >u t0 then
				goto .fail
			end
			t0 -= sv4
			mem64[stack + frame.rem_v] = t0
			if sv3 == 2 then
				t1 = mem64[stack + frame.rem_v]
				if t1 <u 2 then
					goto .fail
				end
				t0 = ','
				mem8[sv4] = t0
				t0 = ' '
				mem8[sv4 + 1] = t0
				sv4 += 2
				t1 -= 2
				mem64[stack + frame.rem_v] = t1
			end
			t0 = 0
			if sv3 == 3 then
				t0 = 1
			end
			mem64[stack + frame.post_v] = t0
			t1 = mem64[stack + frame.rem_v]
			t0 += 2
			if t1 <u t0 then
				goto .fail
			end
			t1 -= t0
			mem64[stack + frame.rem_v] = t1
			t0 = '"'
			mem8[sv4] = t0
			a0 = sv4
			a0 += 1
			a1 = t1
			a2 = mem64[stack + frame.src_p]
			a3 = mem64[stack + frame.src_n]
			invoke scan.copy_escape_quoted_simd
			if r1 == 0 then
				goto .fail
			end
			t0 = r0
			sv4 += 1
			sv4 += t0
			t0 = '"'
			mem8[sv4] = t0
			sv4 += 1
			t0 = mem64[stack + frame.post_v]
			if t0 ~= 0 then
				t0 = 10
				mem8[sv4] = t0
				sv4 += 1
			end
			mem64[sv0 + TomlWriter.cur] = sv4
			mem64[sv0 + TomlWriter.flags_depth] = sv2
			r0 = 1
			goto .done
			.fail:
			t0 = mem64[stack + frame.orig_f]
			movi @a3, TW_ERR
			t0 |= a3
			mem64[sv0 + TomlWriter.flags_depth] = t0
			r0 = 0
			.done:
		end
		ret
	end

align 4
writer_kv_str_batch_simd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_f: u64, end_v: u64, depth_v: u64, key_p: u64, key_n: u64, val_p: u64, val_n: u64, rem_v: u64, bare_v: u64, sep_v: u64, post_v: u64), align 16
			sv0 = a0
			sv3 = a1
			sv4 = a2
			sv2 = mem64[sv0 + TomlWriter.flags_depth]
			t0 = sv2
			movi @a3, TW_ERR
			t0 &= a3
			if t0 ~= 0 then
				r0 = 0
				goto .done
			end
			mem64[stack + frame.orig_f] = sv2
			t0 = sv2
			movi @a3, TW_DEPTH_MASK
			t0 &= a3
			mem64[stack + frame.depth_v] = t0
			t1 = sv2
			movi @a3, TW_AFTER_KEY
			t1 &= a3
			if t1 ~= 0 then
				goto .fail
			end
			if t0 ~= 0 then
				a0 = sv0
				a1 = t0
				invoke _tw_top_kind
				if r0 ~= 1 then
					goto .fail
				end
			end
			if sv4 == 0 then
				r0 = 1
				goto .done
			end
			if sv3 == 0 then
				t0 = sv2
				movi @a3, TW_ERR
				t0 |= a3
				mem64[sv0 + TomlWriter.flags_depth] = t0
				r0 = 0
				goto .done
			end
			sv1 = mem64[sv0 + TomlWriter.cur]
			t0 = mem64[sv0 + TomlWriter.end_ptr]
			mem64[stack + frame.end_v] = t0
			// precompute sep length and postfix length
			t0 = 3
			t1 = sv2
			movi @a3, TW_COMPACT_EQ
			t1 &= a3
			if t1 ~= 0 then
				t0 = 1
			end
			mem64[stack + frame.sep_v] = t0
			t0 = 0
			t1 = mem64[stack + frame.depth_v]
			if t1 == 0 then
				t0 = 1
			end
			mem64[stack + frame.post_v] = t0
			.loop:
			if sv4 == 0 then
				mem64[sv0 + TomlWriter.cur] = sv1
				mem64[sv0 + TomlWriter.flags_depth] = sv2
				r0 = 1
				goto .done
			end
			t0 = mem64[sv3 + TomlStrKv.key_ptr]
			mem64[stack + frame.key_p] = t0
			t0 = mem64[sv3 + TomlStrKv.key_len]
			mem64[stack + frame.key_n] = t0
			t0 = mem64[sv3 + TomlStrKv.val_ptr]
			mem64[stack + frame.val_p] = t0
			t0 = mem64[sv3 + TomlStrKv.val_len]
			mem64[stack + frame.val_n] = t0
			t0 = mem64[stack + frame.key_n]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.key_p]
				if t1 == 0 then
					goto .fail
				end
			end
			t0 = mem64[stack + frame.val_n]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.val_p]
				if t1 == 0 then
					goto .fail
				end
			end
			// comma prefix for inline-table keys
			t0 = mem64[stack + frame.depth_v]
			if t0 ~= 0 then
				t1 = sv2
				movi @a3, TW_NEED_COMMA
				t1 &= a3
				if t1 ~= 0 then
					t0 = mem64[stack + frame.end_v]
					if t0 <u sv1 then
						goto .fail
					end
					t0 -= sv1
					if t0 <u 2 then
						goto .fail
					end
					t1 = ','
					mem8[sv1] = t1
					t1 = ' '
					mem8[sv1 + 1] = t1
					sv1 += 2
				end
			end
			// bare key check
			t0 = 1
			mem64[stack + frame.bare_v] = t0
			t0 = mem64[stack + frame.key_n]
			if t0 == 0 then
				t0 = 0
				mem64[stack + frame.bare_v] = t0
			else
				a0 = mem64[stack + frame.key_p]
				a1 = t0
				invoke scan.scan_bare_key_simd
				t0 = mem64[stack + frame.key_n]
				if r0 ~= t0 then
					t1 = 0
					mem64[stack + frame.bare_v] = t1
				end
			end
			t0 = mem64[stack + frame.bare_v]
			if t0 ~= 0 then
				t0 = mem64[stack + frame.sep_v]
				t1 = mem64[stack + frame.end_v]
				if t1 <u sv1 then
					goto .fail
				end
				t1 -= sv1
				if t1 <u t0 then
					goto .fail
				end
				t1 -= t0
				t0 = mem64[stack + frame.key_n]
				if t0 >u t1 then
					goto .fail
				end
				a0 = sv1
				a1 = mem64[stack + frame.key_p]
				a2 = mem64[stack + frame.key_n]
				movi @a3, 16
				if a2 >=u a3 then
					invoke _tw_copy_vec16
				else
					invoke _tw_copy
				end
				t0 = mem64[stack + frame.key_n]
				sv1 += t0
			else
				t0 = mem64[stack + frame.sep_v]
				t0 += 2
				t1 = mem64[stack + frame.end_v]
				if t1 <u sv1 then
					goto .fail
				end
				t1 -= sv1
				if t1 <u t0 then
					goto .fail
				end
				t1 -= t0
				t0 = '"'
				mem8[sv1] = t0
				a0 = sv1
				a0 += 1
				a1 = t1
				a2 = mem64[stack + frame.key_p]
				a3 = mem64[stack + frame.key_n]
				invoke scan.copy_escape_quoted_simd
				if r1 == 0 then
					goto .fail
				end
				t0 = r0
				sv1 += 1
				sv1 += t0
				t0 = '"'
				mem8[sv1] = t0
				sv1 += 1
			end
			// separator
			t0 = mem64[stack + frame.sep_v]
			if t0 == 1 then
				t0 = '='
				mem8[sv1] = t0
				sv1 += 1
			else
				t0 = ' '
				mem8[sv1] = t0
				t0 = '='
				mem8[sv1 + 1] = t0
				t0 = ' '
				mem8[sv1 + 2] = t0
				sv1 += 3
			end
			// value
			t0 = mem64[stack + frame.post_v]
			t0 += 2
			t1 = mem64[stack + frame.end_v]
			if t1 <u sv1 then
				goto .fail
			end
			t1 -= sv1
			if t1 <u t0 then
				goto .fail
			end
			t1 -= t0
			mem64[stack + frame.rem_v] = t1
			t0 = '"'
			mem8[sv1] = t0
			a0 = sv1
			a0 += 1
			a1 = mem64[stack + frame.rem_v]
			a2 = mem64[stack + frame.val_p]
			a3 = mem64[stack + frame.val_n]
			invoke scan.copy_escape_quoted_simd
			if r1 == 0 then
				goto .fail
			end
			t0 = r0
			sv1 += 1
			sv1 += t0
			t0 = '"'
			mem8[sv1] = t0
			sv1 += 1
			t0 = mem64[stack + frame.post_v]
			if t0 ~= 0 then
				t0 = 10
				mem8[sv1] = t0
				sv1 += 1
			end
			// update flags
			t0 = mem64[stack + frame.depth_v]
			if t0 == 0 then
				movi @a3, ~TW_NEED_COMMA
				sv2 &= a3
				movi @a3, TW_WROTE_ANY
				sv2 |= a3
			else
				movi @a3, TW_NEED_COMMA
				sv2 |= a3
			end
			sv3 += 32
			sv4 -= 1
			goto .loop
			.fail:
			t0 = mem64[stack + frame.orig_f]
			movi @a3, TW_ERR
			t0 |= a3
			mem64[sv0 + TomlWriter.flags_depth] = t0
			r0 = 0
			.done:
		end
		ret
	end

// writer_kv_str_simd(w, kv)
align 4
writer_kv_str_simd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		a2 = 1
		tail_invoke writer_kv_str_batch_simd
	end


end

if_arch aarch64
	// hydro: function writer_key_simd(w: *TomlWriter, key: *const u8, len: usize): bool
	contract writer_key_simd
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, v0..v7, v16..v17, flags
		stack_max 352
		stack_net 0
	end
	// hydro: function writer_str_simd(w: *TomlWriter, ptr: *const u8, len: usize): bool
	contract writer_str_simd
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, v0..v7, flags
		stack_max 272
		stack_net 0
	end
	// hydro: function writer_kv_str_simd(w: *TomlWriter, kv: *const TomlStrKv): bool
	contract writer_kv_str_simd
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, v0..v7, v16..v17, flags
		stack_max 384
		stack_net 0
	end
	// hydro: function writer_kv_str_batch_simd(w: *TomlWriter, kvs: *const TomlStrKv, count: usize): bool
	contract writer_kv_str_batch_simd
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, v0..v7, v16..v17, flags
		stack_max 384
		stack_net 0
	end
	contract _tw_copy_vec16
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile_gp, v0, flags
		stack_max 48
		stack_net 0
	end
	contract _tw_key_emit_simd
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile_gp, v0..v7, v16..v17, flags
		stack_max 288
		stack_net 0
	end
	region text_simd, exec, requires=asimd, align=16
		emit text_simd_impl
	end
elseif_arch x86_64
	// hydro: function writer_key_simd(w: *TomlWriter, key: *const u8, len: usize): bool
	contract writer_key_simd
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, xmm0..xmm5, flags
		stack_max 352
		stack_net 0
	end
	// hydro: function writer_str_simd(w: *TomlWriter, ptr: *const u8, len: usize): bool
	contract writer_str_simd
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, xmm0..xmm5, flags
		stack_max 272
		stack_net 0
	end
	// hydro: function writer_kv_str_simd(w: *TomlWriter, kv: *const TomlStrKv): bool
	contract writer_kv_str_simd
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, xmm0..xmm5, flags
		stack_max 384
		stack_net 0
	end
	// hydro: function writer_kv_str_batch_simd(w: *TomlWriter, kvs: *const TomlStrKv, count: usize): bool
	contract writer_kv_str_batch_simd
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, xmm0..xmm5, flags
		stack_max 384
		stack_net 0
	end
	contract _tw_copy_vec16
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile_gp, xmm0, flags
		stack_max 48
		stack_net 0
	end
	contract _tw_key_emit_simd
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile_gp, xmm0..xmm5, flags
		stack_max 288
		stack_net 0
	end
	region text_simd, exec, requires=sse2, align=16
		emit text_simd_impl
	end

	// hydro: function writer_key_avx2(w: *TomlWriter, key: *const u8, len: usize): bool
	contract writer_key_avx2
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, ymm0..ymm5, flags
		stack_max 352
		stack_net 0
	end
	// hydro: function writer_str_avx2(w: *TomlWriter, ptr: *const u8, len: usize): bool
	contract writer_str_avx2
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, ymm0..ymm5, flags
		stack_max 272
		stack_net 0
	end
	// hydro: function writer_kv_str_avx2(w: *TomlWriter, kv: *const TomlStrKv): bool
	contract writer_kv_str_avx2
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, ymm0..ymm5, flags
		stack_max 432
		stack_net 0
	end
	// hydro: function writer_kv_str_batch_avx2(w: *TomlWriter, kvs: *const TomlStrKv, count: usize): bool
	contract writer_kv_str_batch_avx2
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, ymm0..ymm5, flags
		stack_max 432
		stack_net 0
	end
	contract _tw_copy_vec32
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile_gp, ymm0, flags
		stack_max 64
		stack_net 0
	end
	contract _tw_key_emit_avx2
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile_gp, ymm0..ymm5, flags
		stack_max 288
		stack_net 0
	end

	if_abi win64_x64
		contract _tw_batch0_avx2
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, ymm0..ymm5, flags
			stack_max 160
			stack_net 0
		end
		contract _tw_batch0_avx2_sysv
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, ymm0..ymm5, flags
			stack_max 96
			stack_net 0
		end
		contract _tw_copy_vec32_sysv
			inputs    rdi, rsi, rdx
			outputs   none
			clobbers  rax, rdx, rsi, rdi, ymm0, flags
			stack_max 0
			stack_net 0
		end
	else
		contract _tw_batch0_avx2
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, ymm0..ymm5, flags
			stack_max 96
			stack_net 0
		end
	end

	region text_avx2, exec, requires=avx2, align=16


	align 32
	_tw_lut:
		byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
		byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
		byte 2, 2, 0, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 3, 2, 2
		byte 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 2, 2, 2, 2, 2, 2
		byte 2, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3
		byte 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 2, 0, 2, 2, 3
		byte 2, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3
		byte 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 2, 2, 2, 2, 0
		byte 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2
		byte 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2
		byte 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2
		byte 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2
		byte 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2
		byte 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2
		byte 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2
		byte 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2

		align 32
	_tw_7f_32:
		byte 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f
		byte 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f
		byte 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f
		byte 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f

		// _tw_batch0_avx2(w, kvs, count): fused depth-0 AVX2 string KV batch
		// Uses only ymm0..ymm5, vzeroupper on every exit, atomic commit.
		if_abi win64_x64
			align 4
		_tw_batch0_avx2:
			push rdi
			push rsi
			sub rsp, 40
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _tw_batch0_avx2_sysv
			add rsp, 40
			pop rsi
			pop rdi
			ret
			align 4
		_tw_batch0_avx2_sysv:
		else
			align 4
		_tw_batch0_avx2:
		end
		frame save rbx, rbp, r12, r13, r14, align 16
			test rdi, rdi
			jz .ret_zero
			mov r12, rdi
			mov r13, qword [r12 + TomlWriter.flags_depth]
			mov rax, r13
			shr rax, 32
			test al, 1
			jnz .ret_zero
			mov eax, r13d
			test eax, eax
			jnz .fail
			bt r13, 34
			jc .fail
			test rdx, rdx
			jz .ret_empty
			test rsi, rsi
			jz .fail
			mov rdi, qword [r12 + TomlWriter.cur]
			mov rbx, qword [r12 + TomlWriter.end_ptr]
			cmp rdi, rbx
			ja .fail
			mov rbp, rdx
			mov eax, 0x22
			vmovd xmm0, eax
			vpbroadcastb ymm0, xmm0
			mov eax, 0x5c
			vmovd xmm1, eax
			vpbroadcastb ymm1, xmm1
			mov eax, 0x1f
			vmovd xmm2, eax
			vpbroadcastb ymm2, xmm2
		.kv:
			test rbp, rbp
			jz .commit
			mov r8, qword [rsi]
			mov r9, qword [rsi + 8]
			mov r10, qword [rsi + 16]
			mov r11, qword [rsi + 24]
			add rsi, 32
			test r9, r9
			jz .ptr_ok1
			test r8, r8
			jz .fail
		.ptr_ok1:
			test r11, r11
			jz .ptr_ok2
			test r10, r10
			jz .fail
		.ptr_ok2:
			mov rcx, rbx
			sub rcx, rdi
			bt r13, 35
			jc .cap_comp
			mov eax, 6
			cmp rcx, rax
			jb .fail
			sub rcx, rax
			cmp r9, rcx
			ja .fail
			jmp .cap_ok
		.cap_comp:
			mov eax, 4
			cmp rcx, rax
			jb .fail
			sub rcx, rax
			cmp r9, rcx
			ja .fail
		.cap_ok:
			test r9, r9
			jz .quoted
			lea rdx, [rip + _tw_lut]
			mov r14d, 1
			cmp r9, 8
			jb .k_lt8
			movzx ecx, byte [r8]
			and r14b, byte [rdx + rcx]
			movzx ecx, byte [r8 + 1]
			and r14b, byte [rdx + rcx]
			movzx ecx, byte [r8 + 2]
			and r14b, byte [rdx + rcx]
			movzx ecx, byte [r8 + 3]
			and r14b, byte [rdx + rcx]
			movzx ecx, byte [r8 + 4]
			and r14b, byte [rdx + rcx]
			movzx ecx, byte [r8 + 5]
			and r14b, byte [rdx + rcx]
			movzx ecx, byte [r8 + 6]
			and r14b, byte [rdx + rcx]
			movzx ecx, byte [r8 + 7]
			and r14b, byte [rdx + rcx]
			cmp r9, 8
			je .k_done
			mov eax, 8
			jmp .k_tail
		.k_lt8:
			cmp r9, 4
			jb .k_lt4
			movzx ecx, byte [r8]
			and r14b, byte [rdx + rcx]
			movzx ecx, byte [r8 + 1]
			and r14b, byte [rdx + rcx]
			movzx ecx, byte [r8 + 2]
			and r14b, byte [rdx + rcx]
			movzx ecx, byte [r8 + 3]
			and r14b, byte [rdx + rcx]
			cmp r9, 4
			je .k_done
			mov eax, 4
			jmp .k_tail
		.k_lt4:
			xor eax, eax
		.k_tail:
			cmp rax, r9
			jae .k_done
			movzx ecx, byte [r8 + rax]
			and r14b, byte [rdx + rcx]
			add rax, 1
			jmp .k_tail
		.k_done:
			test r14b, 1
			jz .quoted
			cmp r9, 16
			jae .kc_long
			cmp r9, 8
			jb .kc_small
			mov rax, qword [r8]
			mov qword [rdi], rax
			mov rax, qword [r8 + r9 - 8]
			mov qword [rdi + r9 - 8], rax
			add rdi, r9
			jmp .key_written
		.kc_small:
			cmp r9, 4
			jb .kc_lt4
			mov eax, dword [r8]
			mov dword [rdi], eax
			mov eax, dword [r8 + r9 - 4]
			mov dword [rdi + r9 - 4], eax
			add rdi, r9
			jmp .key_written
		.kc_lt4:
			cmp r9, 2
			jb .kc_one
			movzx eax, word [r8]
			mov word [rdi], ax
			movzx eax, word [r8 + r9 - 2]
			mov word [rdi + r9 - 2], ax
			add rdi, r9
			jmp .key_written
		.kc_one:
			mov al, byte [r8]
			mov byte [rdi], al
			add rdi, 1
			jmp .key_written
		.kc_long:
		.kc_lp8:
			cmp r9, 8
			jb .kc_tail
			mov rax, qword [r8]
			mov qword [rdi], rax
			add r8, 8
			add rdi, 8
			sub r9, 8
			jmp .kc_lp8
		.kc_tail:
			cmp r9, 4
			jb .kc_t4
			mov eax, dword [r8]
			mov dword [rdi], eax
			add r8, 4
			add rdi, 4
			sub r9, 4
		.kc_t4:
			cmp r9, 2
			jb .kc_t2
			movzx eax, word [r8]
			mov word [rdi], ax
			add r8, 2
			add rdi, 2
			sub r9, 2
		.kc_t2:
			test r9, r9
			jz .key_written
			mov al, byte [r8]
			mov byte [rdi], al
			add rdi, 1
			jmp .key_written
		.quoted:
			mov rdx, rbx
			bt r13, 35
			jc .qk_comp
			sub rdx, 6
			jmp .qk_lim
		.qk_comp:
			sub rdx, 4
		.qk_lim:
			cmp rdi, rdx
			jae .fail
			mov byte [rdi], 0x22
			add rdi, 1
		.qk:
			test r9, r9
			jz .qk_close
			movzx ecx, byte [r8]
			cmp ecx, 0x20
			jb .qk_esc
			cmp ecx, 0x22
			je .qk_esc
			cmp ecx, 0x5c
			je .qk_esc
			cmp ecx, 0x7f
			je .qk_esc
			cmp rdi, rdx
			jae .fail
			mov byte [rdi], cl
			add rdi, 1
			add r8, 1
			sub r9, 1
			jmp .qk
		.qk_esc:
			xor eax, eax
			cmp ecx, 0x22
			jne .qk_bs
			mov al, 0x22
			jmp .qk_short
		.qk_bs:
			cmp ecx, 0x5c
			jne .qk_08
			mov al, 0x5c
			jmp .qk_short
		.qk_08:
			cmp ecx, 8
			jne .qk_09
			mov al, 0x62
			jmp .qk_short
		.qk_09:
			cmp ecx, 9
			jne .qk_0a
			mov al, 0x74
			jmp .qk_short
		.qk_0a:
			cmp ecx, 10
			jne .qk_0c
			mov al, 0x6e
			jmp .qk_short
		.qk_0c:
			cmp ecx, 12
			jne .qk_0d
			mov al, 0x66
			jmp .qk_short
		.qk_0d:
			cmp ecx, 13
			jne .qk_long
			mov al, 0x72
		.qk_short:
			lea r14, [rdi + 2]
			cmp r14, rdx
			ja .fail
			mov byte [rdi], 0x5c
			mov byte [rdi + 1], al
			add rdi, 2
			jmp .qk_adv
		.qk_long:
			lea r14, [rdi + 6]
			cmp r14, rdx
			ja .fail
			mov byte [rdi], 0x5c
			mov byte [rdi + 1], 0x75
			mov byte [rdi + 2], 0x30
			mov byte [rdi + 3], 0x30
			mov eax, ecx
			shr eax, 4
			and eax, 15
			cmp eax, 10
			jb .qkh_lo
			add eax, 0x57
			jmp .qkh_st
		.qkh_lo:
			add eax, 0x30
		.qkh_st:
			mov byte [rdi + 4], al
			mov eax, ecx
			and eax, 15
			cmp eax, 10
			jb .qkl_lo
			add eax, 0x57
			jmp .qkl_st
		.qkl_lo:
			add eax, 0x30
		.qkl_st:
			mov byte [rdi + 5], al
			add rdi, 6
		.qk_adv:
			add r8, 1
			sub r9, 1
			jmp .qk
		.qk_close:
			cmp rdi, rdx
			jae .fail
			mov byte [rdi], 0x22
			add rdi, 1
		.key_written:
			bt r13, 35
			jc .sep_comp
			mov dword [rdi], 0x22203d20
			add rdi, 4
			jmp .do_val
		.sep_comp:
			mov byte [rdi], 0x3d
			mov byte [rdi + 1], 0x22
			add rdi, 2
		.do_val:
			lea r14, [rbx - 2]
			lea r9, [rip + _tw_lut]
		.val:
			cmp r11, 32
			jb .val16
			lea rax, [rdi + 32]
			cmp rax, r14
			ja .val16
			vmovdqu ymm3, yword [r10]
			vmovdqu yword [rdi], ymm3
			vpminub ymm4, ymm3, ymm2
			vpcmpeqb ymm4, ymm4, ymm3
			vpcmpeqb ymm5, ymm3, ymm0
			vpor ymm4, ymm4, ymm5
			vpcmpeqb ymm5, ymm3, ymm1
			vpor ymm4, ymm4, ymm5
			vpcmpeqb ymm5, ymm3, yword [rip + _tw_7f_32]
			vpor ymm4, ymm4, ymm5
			vpmovmskb eax, ymm4
			test eax, eax
			jnz .val_hit
			add r10, 32
			sub r11, 32
			add rdi, 32
			jmp .val
		.val_hit:
			bsf eax, eax
			add r10, rax
			sub r11, rax
			add rdi, rax
			movzx ecx, byte [r10]
			jmp .val_esc
		.val16:
			cmp r11, 16
			jb .val_sc
			lea rax, [rdi + 16]
			cmp rax, r14
			ja .val_sc
			vmovdqu xmm3, oword [r10]
			vmovdqu oword [rdi], xmm3
			vpminub xmm4, xmm3, xmm2
			vpcmpeqb xmm4, xmm4, xmm3
			vpcmpeqb xmm5, xmm3, xmm0
			vpor xmm4, xmm4, xmm5
			vpcmpeqb xmm5, xmm3, xmm1
			vpor xmm4, xmm4, xmm5
			vpcmpeqb xmm5, xmm3, oword [rip + _tw_7f_32]
			vpor xmm4, xmm4, xmm5
			vpmovmskb eax, xmm4
			test eax, eax
			jnz .val16_hit
			add r10, 16
			sub r11, 16
			add rdi, 16
			jmp .val
		.val16_hit:
			bsf eax, eax
			add r10, rax
			sub r11, rax
			add rdi, rax
			movzx ecx, byte [r10]
			jmp .val_esc
		.val_sc:
			cmp r11, 16
			jae .val_sc1
			cmp r11, 8
			jb .vs4
			lea rax, [rdi + 8]
			cmp rax, r14
			ja .val_sc1
			mov r8d, 2
			movzx ecx, byte [r10]
			and r8b, byte [r9 + rcx]
			movzx ecx, byte [r10 + 1]
			and r8b, byte [r9 + rcx]
			movzx ecx, byte [r10 + 2]
			and r8b, byte [r9 + rcx]
			movzx ecx, byte [r10 + 3]
			and r8b, byte [r9 + rcx]
			movzx ecx, byte [r10 + 4]
			and r8b, byte [r9 + rcx]
			movzx ecx, byte [r10 + 5]
			and r8b, byte [r9 + rcx]
			movzx ecx, byte [r10 + 6]
			and r8b, byte [r9 + rcx]
			movzx ecx, byte [r10 + 7]
			and r8b, byte [r9 + rcx]
			test r8b, 2
			jz .val_sc1
			mov rax, qword [r10]
			mov qword [rdi], rax
			add r10, 8
			sub r11, 8
			add rdi, 8
		.vs4:
			cmp r11, 4
			jb .vs1
			lea rax, [rdi + 4]
			cmp rax, r14
			ja .val_sc1
			mov r8d, 2
			movzx ecx, byte [r10]
			and r8b, byte [r9 + rcx]
			movzx ecx, byte [r10 + 1]
			and r8b, byte [r9 + rcx]
			movzx ecx, byte [r10 + 2]
			and r8b, byte [r9 + rcx]
			movzx ecx, byte [r10 + 3]
			and r8b, byte [r9 + rcx]
			test r8b, 2
			jz .val_sc1
			mov eax, dword [r10]
			mov dword [rdi], eax
			add r10, 4
			sub r11, 4
			add rdi, 4
		.vs1:
			test r11, r11
			jz .val_done
			movzx ecx, byte [r10]
			test byte [r9 + rcx], 2
			jz .val_esc
			cmp rdi, r14
			jae .fail
			mov byte [rdi], cl
			add rdi, 1
			add r10, 1
			sub r11, 1
			jmp .vs1
		.val_sc1:
			test r11, r11
			jz .val_done
			movzx ecx, byte [r10]
			test byte [r9 + rcx], 2
			jz .val_esc
			cmp rdi, r14
			jae .fail
			mov byte [rdi], cl
			add rdi, 1
			add r10, 1
			sub r11, 1
			jmp .val_sc1
		.val_esc:
			xor edx, edx
			cmp ecx, 0x22
			jne .ve_bs
			mov dl, 0x22
			jmp .ve_short
		.ve_bs:
			cmp ecx, 0x5c
			jne .ve_08
			mov dl, 0x5c
			jmp .ve_short
		.ve_08:
			cmp ecx, 8
			jne .ve_09
			mov dl, 0x62
			jmp .ve_short
		.ve_09:
			cmp ecx, 9
			jne .ve_0a
			mov dl, 0x74
			jmp .ve_short
		.ve_0a:
			cmp ecx, 10
			jne .ve_0c
			mov dl, 0x6e
			jmp .ve_short
		.ve_0c:
			cmp ecx, 12
			jne .ve_0d
			mov dl, 0x66
			jmp .ve_short
		.ve_0d:
			cmp ecx, 13
			jne .ve_long
			mov dl, 0x72
		.ve_short:
			lea rax, [rdi + 2]
			cmp rax, r14
			ja .fail
			mov byte [rdi], 0x5c
			mov byte [rdi + 1], dl
			add rdi, 2
			jmp .ve_adv
		.ve_long:
			lea rax, [rdi + 6]
			cmp rax, r14
			ja .fail
			mov byte [rdi], 0x5c
			mov byte [rdi + 1], 0x75
			mov byte [rdi + 2], 0x30
			mov byte [rdi + 3], 0x30
			mov eax, ecx
			shr eax, 4
			and eax, 15
			cmp eax, 10
			jb .veh_lo
			add eax, 0x57
			jmp .veh_st
		.veh_lo:
			add eax, 0x30
		.veh_st:
			mov byte [rdi + 4], al
			mov eax, ecx
			and eax, 15
			cmp eax, 10
			jb .vel_lo
			add eax, 0x57
			jmp .vel_st
		.vel_lo:
			add eax, 0x30
		.vel_st:
			mov byte [rdi + 5], al
			add rdi, 6
		.ve_adv:
			add r10, 1
			sub r11, 1
			jmp .val
		.val_done:
			mov byte [rdi], 0x22
			mov byte [rdi + 1], 10
			add rdi, 2
			sub rbp, 1
			jmp .kv
		.commit:
			mov qword [r12 + TomlWriter.cur], rdi
			mov rax, r13
			mov rcx, 0xfffffff9ffffffff
			and rax, rcx
			mov rcx, 0x1000000000
			or rax, rcx
			mov qword [r12 + TomlWriter.flags_depth], rax
			mov eax, 1
			jmp .epilogue
		.fail:
			mov rax, r13
			mov rcx, 0x100000000
			or rax, rcx
			mov qword [r12 + TomlWriter.flags_depth], rax
		.ret_zero:
			xor eax, eax
			jmp .epilogue
		.ret_empty:
			mov eax, 1
		.epilogue:
			vzeroupper
		end
		ret

		// _tw_copy_vec32(dst, src, len): 32B AVX2 copy + scalar tail (ymm0 only, vzeroupper)
		if_abi win64_x64
			align 4
		_tw_copy_vec32:
			push rdi
			push rsi
			sub rsp, 40
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _tw_copy_vec32_sysv
			add rsp, 40
			pop rsi
			pop rdi
			ret
			align 4
		_tw_copy_vec32_sysv:
		else
			align 4
		_tw_copy_vec32:
		end
	.v32_loop:
		cmp rdx, 32
		jb .v32_tail
		vmovdqu ymm0, yword [rsi]
		vmovdqu yword [rdi], ymm0
		add rsi, 32
		add rdi, 32
		sub rdx, 32
		jmp .v32_loop
	.v32_tail:
		vzeroupper
		test rdx, rdx
		jz .v32_done
	.v32_bytes:
		mov al, byte [rsi]
		mov byte [rdi], al
		add rsi, 1
		add rdi, 1
		sub rdx, 1
		jnz .v32_bytes
	.v32_done:
		ret

		align 4
	_tw_key_emit_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let r0 @ abi.ret0, r1 @ abi.ret1
			let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(w_v: u64, cur_v: u64, orig_f: u64, key_p: u64, key_n: u64, state: u64), align 16
				mem64[stack + frame.w_v] = a0
				mem64[stack + frame.cur_v] = a3
				mem64[stack + frame.key_p] = a1
				mem64[stack + frame.key_n] = a2
				sv0 = a3
				sv1 = mem64[a0 + TomlWriter.flags_depth]
				mem64[stack + frame.orig_f] = sv1
				t0 = sv1
				movi @a3, TW_ERR
				t0 &= a3
				if t0 ~= 0 then
					r0 = sv0
					r1 = sv1
					goto .done
				end
				if a2 ~= 0 then
					if a1 == 0 then
						goto .fail
					end
				end
				a0 = mem64[stack + frame.w_v]
				invoke _tw_key_prologue
				if r1 == 0 then
					goto .fail
				end
				sv1 = r0
				mem64[stack + frame.state] = r1
				t0 = mem64[stack + frame.w_v]
				sv2 = mem64[t0 + TomlWriter.end_ptr]
				if sv0 >u sv2 then
					goto .fail
				end
				sv3 = sv2
				sv3 -= sv0
				t0 = mem64[stack + frame.state]
				if t0 == 2 then
					if sv3 <u 2 then
						goto .fail
					end
					t0 = ','
					mem8[sv0] = t0
					t0 = ' '
					mem8[sv0 + 1] = t0
					sv0 += 2
					sv3 -= 2
				end
				t0 = sv1
				movi @a3, TW_COMPACT_EQ
				t0 &= a3
				if t0 ~= 0 then
					sv4 = 1
				else
					sv4 = 3
				end
				t0 = mem64[stack + frame.key_n]
				if t0 == 0 then
					goto .quoted
				end
				a0 = mem64[stack + frame.key_p]
				a1 = t0
				invoke scan.scan_bare_key_avx2
				t0 = mem64[stack + frame.key_n]
				if r0 ~= t0 then
					goto .quoted
				end
				t0 = sv4
				if sv3 <u t0 then
					goto .fail
				end
				sv3 -= t0
				t0 = mem64[stack + frame.key_n]
				if t0 >u sv3 then
					goto .fail
				end
				a0 = sv0
				a1 = mem64[stack + frame.key_p]
				a2 = t0
				movi @a3, 32
				if a2 >=u a3 then
					invoke _tw_copy_vec32
				else
					invoke _tw_copy
				end
				t0 = mem64[stack + frame.key_n]
				sv0 += t0
				sv3 -= t0
				goto .sep
				.quoted:
				t0 = sv4
				t0 += 2
				if sv3 <u t0 then
					goto .fail
				end
				t0 = '"'
				mem8[sv0] = t0
				a0 = sv0
				a0 += 1
				a1 = sv3
				a1 -= 2
				a1 -= sv4
				a2 = mem64[stack + frame.key_p]
				a3 = mem64[stack + frame.key_n]
				invoke scan.copy_escape_quoted_avx2
				if r1 == 0 then
					goto .fail
				end
				t0 = r0
				sv0 += 1
				sv0 += t0
				sv3 -= 1
				sv3 -= t0
				t0 = '"'
				mem8[sv0] = t0
				sv0 += 1
				sv3 -= 1
				.sep:
				if sv4 == 1 then
					t0 = '='
					mem8[sv0] = t0
				else
					t0 = ' '
					mem8[sv0] = t0
					t0 = '='
					mem8[sv0 + 1] = t0
					t0 = ' '
					mem8[sv0 + 2] = t0
				end
				sv0 += sv4
				r0 = sv0
				r1 = sv1
				goto .done
				.fail:
				t0 = mem64[stack + frame.orig_f]
				movi @a3, TW_ERR
				t0 |= a3
				r1 = t0
				r0 = mem64[stack + frame.cur_v]
				.done:
			end
			ret
		end

	align 4
	writer_key_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let r0 @ abi.ret0, r1 @ abi.ret1
			let sv0 @ abi.s0, t0 @ abi.t0
			if a0 == 0 then
				r0 = 0
				ret
			end
			frame save abi.lr, abi.s0, align 16
				sv0 = a0
				a3 = mem64[sv0 + TomlWriter.cur]
				invoke _tw_key_emit_avx2
				mem64[sv0 + TomlWriter.cur] = r0
				mem64[sv0 + TomlWriter.flags_depth] = r1
				t0 = r1
				movi @a3, TW_ERR
				t0 &= a3
				if t0 == 0 then
					r0 = 1
				else
					r0 = 0
				end
			end
			ret
		end

	align 4
	writer_str_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let r0 @ abi.ret0, r1 @ abi.ret1
			let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1
			if a0 == 0 then
				r0 = 0
				ret
			end
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_f: u64, src_p: u64, src_n: u64, post_v: u64, rem_v: u64), align 16
				sv0 = a0
				mem64[stack + frame.src_p] = a1
				mem64[stack + frame.src_n] = a2
				sv1 = mem64[sv0 + TomlWriter.flags_depth]
				t0 = sv1
				movi @a3, TW_ERR
				t0 &= a3
				if t0 ~= 0 then
					r0 = 0
					goto .done
				end
				mem64[stack + frame.orig_f] = sv1
				if a2 ~= 0 then
					if a1 == 0 then
						goto .fail
					end
				end
				a0 = sv0
				a1 = sv1
				invoke _tw_val_state
				if r1 == 0 then
					mem64[sv0 + TomlWriter.flags_depth] = r0
					r0 = 0
					goto .done
				end
				sv2 = r0
				sv3 = r1
				sv4 = mem64[sv0 + TomlWriter.cur]
				t0 = mem64[sv0 + TomlWriter.end_ptr]
				if sv4 >u t0 then
					goto .fail
				end
				t0 -= sv4
				mem64[stack + frame.rem_v] = t0
				if sv3 == 2 then
					t1 = mem64[stack + frame.rem_v]
					if t1 <u 2 then
						goto .fail
					end
					t0 = ','
					mem8[sv4] = t0
					t0 = ' '
					mem8[sv4 + 1] = t0
					sv4 += 2
					t1 -= 2
					mem64[stack + frame.rem_v] = t1
				end
				t0 = 0
				if sv3 == 3 then
					t0 = 1
				end
				mem64[stack + frame.post_v] = t0
				t1 = mem64[stack + frame.rem_v]
				t0 += 2
				if t1 <u t0 then
					goto .fail
				end
				t1 -= t0
				mem64[stack + frame.rem_v] = t1
				t0 = '"'
				mem8[sv4] = t0
				a0 = sv4
				a0 += 1
				a1 = t1
				a2 = mem64[stack + frame.src_p]
				a3 = mem64[stack + frame.src_n]
				invoke scan.copy_escape_quoted_avx2
				if r1 == 0 then
					goto .fail
				end
				t0 = r0
				sv4 += 1
				sv4 += t0
				t0 = '"'
				mem8[sv4] = t0
				sv4 += 1
				t0 = mem64[stack + frame.post_v]
				if t0 ~= 0 then
					t0 = 10
					mem8[sv4] = t0
					sv4 += 1
				end
				mem64[sv0 + TomlWriter.cur] = sv4
				mem64[sv0 + TomlWriter.flags_depth] = sv2
				r0 = 1
				goto .done
				.fail:
				t0 = mem64[stack + frame.orig_f]
				movi @a3, TW_ERR
				t0 |= a3
				mem64[sv0 + TomlWriter.flags_depth] = t0
				r0 = 0
				.done:
			end
			ret
		end

	align 4
	writer_kv_str_batch_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let r0 @ abi.ret0, r1 @ abi.ret1
			let sv0 @ abi.s0, t0 @ abi.t0, t1 @ abi.t1
			if a0 == 0 then
				r0 = 0
				ret
			end
			frame save abi.lr, abi.s0, align 16
				sv0 = a0
				t0 = mem64[sv0 + TomlWriter.flags_depth]
				t1 = t0
				movi @a3, TW_ERR
				t1 &= a3
				if t1 ~= 0 then
					r0 = 0
					goto .done
				end
				t1 = t0
				movi @a3, TW_DEPTH_MASK
				t1 &= a3
				if t1 ~= 0 then
					goto .fallback
				end
				t1 = t0
				movi @a3, TW_AFTER_KEY
				t1 &= a3
				if t1 ~= 0 then
					goto .fallback
				end
				if a2 == 0 then
					r0 = 1
					goto .done
				end
				if a1 == 0 then
					movi @a3, TW_ERR
					t0 |= a3
					mem64[sv0 + TomlWriter.flags_depth] = t0
					r0 = 0
					goto .done
				end
				a0 = sv0
				invoke _tw_batch0_avx2
				goto .done
				.fallback:
				a0 = sv0
				invoke writer_kv_str_batch_simd
				.done:
			end
			ret
		end

	// writer_kv_str_avx2(w, kv)
	align 4
	writer_kv_str_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let r0 @ abi.ret0
			a2 = 1
			tail_invoke writer_kv_str_batch_avx2
		end

	end
end
