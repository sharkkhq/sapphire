// std/json.asm — Layer 1: Full Freestanding RFC 8259 JSON Library (Dual-Arch / 6-ABI)
// Dependencies: Layer 1 only (std/parse.asm; optional std/fmt_float.asm for text_fmt). Zero OS, zero heap, zero recursion.
// Emits 0 bytes on import, pin-safe (preserves x18/x28/r15). All routines contract-verified by sapphire check --contracts.
//
// Regions:
//   - text        : strict RFC 8259 scanners, validator, streaming cursor API, token-tape DOM parser,
//                   UTF-8/surrogate-pair string unescaper, integer/bool queries, and escaped JSON writer (zero SIMD)
//   - text_fp     : IEEE-754 f32/f64 & f32-array readers/extractors (requires=asimd on AArch64, SSE2 on x86-64)
//   - text_fmt    : portable dual-arch float writers (writer_f64_bits, writer_f32_bits)
//   - text_writer : portable 6-ABI structural JsonWriter helpers (object/array/key/indent with automatic comma tracking)

module_version 1, 0, 0

// ============================================================================
// Layer 0: Portable JSON Constants & Structs (dual-arch aarch64/x86)
// ============================================================================

JSON_NULL         = 0               // advise:ignore prefix-stutter, enum-opportunity
JSON_BOOL         = 1               // advise:ignore prefix-stutter
JSON_NUMBER       = 2               // advise:ignore prefix-stutter
JSON_STRING       = 3               // advise:ignore prefix-stutter
JSON_ARRAY        = 4               // advise:ignore prefix-stutter
JSON_OBJECT       = 5               // advise:ignore prefix-stutter

JSON_FLAG_KEY     = (1 << 0)        // advise:ignore prefix-stutter
JSON_FLAG_ESCAPED = (1 << 1)        // advise:ignore prefix-stutter

JSON_MAX_DEPTH    = 64              // advise:ignore prefix-stutter

// 24-byte flat DOM token (caller-owned JsonToken[] array)
// For ARRAY: first child = idx + 1 (if size > 0); each element's next_sibling links to the next element.
// For OBJECT: first key = idx + 1 (if size > 0); each key's value is key_idx + 1, and key.next_sibling
//             links directly to the next key (O(1) skip over arbitrarily nested values!).
struct JsonToken
	kind:         u8                // +0  JSON_NULL .. JSON_OBJECT
	flags:        u8                // +1  JSON_FLAG_*
	pad0:         u16               // +2
	parent:       i32               // +4  parent token index or -1 for root
	start:        u32               // +8  byte offset into src (for STRING: first content byte after '"')
	end_off:      u32               // +12 byte offset into src (for STRING: closing '"' offset)
	size:         u32               // +16 element count (ARRAY) or pair count (OBJECT)
	next_sibling: i32               // +20 next sibling token index or -1
end
assert JsonToken.SIZE == 24

// 32-byte parsed JSON document handle
struct JsonDoc
	src:    u64                     // +0  source JSON byte pointer
	len:    u64                     // +8  source JSON byte length (<= 0xffffffff)
	tokens: u64                     // +16 caller JsonToken[] buffer
	count:  u32                     // +24 total tokens emitted
	cap:    u32                     // +28 capacity in JsonToken entries
end
assert JsonDoc.SIZE == 32

// 32-byte overflow-safe JSON serializer state (sticky err flag; atomic writes)
// pad0 packs structural writer state (0 for legacy raw callers):
//   bits 0..5  : container nesting depth (0..63)
//   bit  6     : need_comma (1 if previous item/entry emitted at current depth)
//   bit  7     : after_key  (1 immediately after writer_key, cleared by next value)
//   bits 8..11 : indent step in spaces per nesting level (0 = compact, 1..15 = pretty)
struct JsonWriter
	buf:  u64                       // +0  output buffer pointer
	len:  u64                       // +8  bytes written so far
	cap:  u64                       // +16 output buffer capacity in bytes
	err:  u32                       // +24 0 = ok, 1 = overflow / invalid arg
	pad0: u32                       // +28 structural writer state (depth, comma, after_key, indent)
end
assert JsonWriter.SIZE == 32

// ---- Hydro FFI Signatures (declared once for portable/dual-arch import) ----
// hydro: function scan_hex4(cur: *const u8, end: *const u8): (*const u8, u32)
// hydro: function scan_string(cur: *const u8, end: *const u8): (*const u8, *const u8)
// hydro: function scan_number(cur: *const u8, end: *const u8): *const u8
// hydro: function skip_value(cur: *const u8, end: *const u8): *const u8
// hydro: function validate(src: *const u8, len: usize): bool
// hydro: function unescape_span(str_start: *const u8, str_end: *const u8, dst: *u8, dst_cap: usize): i64
// hydro: function string_equals_cstr(str_start: *const u8, str_end: *const u8, has_esc: bool, cstr: *const u8): bool
// hydro: function read_bool(cur: *const u8, end: *const u8): (*const u8, bool)
// hydro: function read_u32(cur: *const u8, end: *const u8): (*const u8, u32)
// hydro: function read_i64(cur: *const u8, end: *const u8): (*const u8, i64)
// hydro: function object_begin(cur: *const u8, end: *const u8): (*const u8, bool)
// hydro: function object_key(cur: *const u8, end: *const u8): (*const u8, *const u8)
// hydro: function object_step(cur: *const u8, end: *const u8): (*const u8, bool)
// hydro: function array_begin(cur: *const u8, end: *const u8): (*const u8, bool)
// hydro: function array_step(cur: *const u8, end: *const u8): (*const u8, bool)
// hydro: function parse(src: *const u8, len: usize, tokens: *JsonToken, cap: u32, out: *JsonDoc): bool
// hydro: function first_child(doc: *const JsonDoc, tok_idx: u32): i64
// hydro: function next(doc: *const JsonDoc, tok_idx: u32): i64
// hydro: function token_equals(doc: *const JsonDoc, tok_idx: u32, cstr: *const u8): bool
// hydro: function object_get(doc: *const JsonDoc, obj_tok_idx: u32, key_cstr: *const u8): i64
// hydro: function array_get(doc: *const JsonDoc, arr_tok_idx: u32, index: u32): i64
// hydro: function unescape(doc: *const JsonDoc, tok_idx: u32, dst: *u8, dst_cap: usize): i64
// hydro: function as_bool(doc: *const JsonDoc, tok_idx: u32): (bool, bool)
// hydro: function as_u32(doc: *const JsonDoc, tok_idx: u32): (bool, u32)
// hydro: function as_i64(doc: *const JsonDoc, tok_idx: u32): (bool, i64)
// hydro: function writer_init(w: *JsonWriter, buf: *u8, cap: usize)
// hydro: function writer_raw(w: *JsonWriter, ptr: *const u8, len: usize): bool
// hydro: function writer_string(w: *JsonWriter, ptr: *const u8, len: usize): bool
// hydro: function writer_u64(w: *JsonWriter, val: u64): bool
// hydro: function writer_i64(w: *JsonWriter, val: i64): bool
// hydro: function writer_bool(w: *JsonWriter, val: bool): bool
// hydro: function writer_null(w: *JsonWriter): bool
// hydro: function read_f32(cur: *const u8, end: *const u8): (*const u8, f32)
// hydro: function read_f64(cur: *const u8, end: *const u8): (*const u8, f64)
// hydro: function read_f32_array(cur: *const u8, end: *const u8, dst: *f32, min_cnt: usize, max_cnt: usize): (*const u8, usize)
// hydro: function as_f32(doc: *const JsonDoc, tok_idx: u32): (bool, f32)
// hydro: function as_f64(doc: *const JsonDoc, tok_idx: u32): (bool, f64)
// hydro: function as_f32_array(doc: *const JsonDoc, arr_tok_idx: u32, dst: *f32, min_cnt: usize, max_cnt: usize): i64
// hydro: function read_f64_bits(cur: *const u8, end: *const u8): (*const u8, u64)
// hydro: function read_f32_bits(cur: *const u8, end: *const u8): (*const u8, u32)
// hydro: function as_f64_bits(doc: *const JsonDoc, tok_idx: u32): (u64, bool)
// hydro: function as_f32_bits(doc: *const JsonDoc, tok_idx: u32): (u32, bool)
// hydro: function writer_f64_bits(w: *JsonWriter, bits: u64): bool
// hydro: function writer_f32_bits(w: *JsonWriter, bits: u32): bool
// hydro: function writer_set_indent(w: *JsonWriter, spaces: u32)
// hydro: function writer_object_begin(w: *JsonWriter): bool
// hydro: function writer_object_end(w: *JsonWriter): bool
// hydro: function writer_array_begin(w: *JsonWriter): bool
// hydro: function writer_array_end(w: *JsonWriter): bool
// hydro: function writer_key(w: *JsonWriter, key_ptr: *const u8, key_len: usize): bool
// hydro: function json_index_structural(src: *const u8, len: usize, out_idx: *u32, out_cap: usize): i64
// hydro: function json_index_structural_simd(src: *const u8, len: usize, out_idx: *u32, out_cap: usize): i64
// hydro: function json_index_structural_avx2(src: *const u8, len: usize, out_idx: *u32, out_cap: usize): i64
// hydro: function writer_string_simd(w: *JsonWriter, ptr: *const u8, len: usize): bool
// hydro: function writer_string_avx2(w: *JsonWriter, ptr: *const u8, len: usize): bool
// hydro: function validate_simd(src: *const u8, len: usize): bool
// hydro: function validate_avx2(src: *const u8, len: usize): bool

if_arch aarch64

	import "parse.asm" as prs

	// ============================================================================
	// Machine-Checkable Contracts
	// ============================================================================

	contract scan_hex4
		inputs    x0, x1
		outputs   x0, x1
		clobbers  x2..x6, flags
		stack_max 0
		stack_net 0
	end

	contract scan_string
		inputs    x0, x1
		outputs   x0, x1, x2, x3
		clobbers  x4..x7, x9..x11, flags
		stack_max 48
		stack_net 0
	end

	contract scan_number
		inputs    x0, x1
		outputs   x0
		clobbers  x2..x4, flags
		stack_max 0
		stack_net 0
	end

	contract skip_value
		inputs    x0, x1
		outputs   x0
		clobbers  x1..x7, x9..x12, flags
		stack_max 192
		stack_net 0
	end

	contract validate
		inputs    x0, x1
		outputs   x0
		clobbers  x1..x7, x9..x12, flags
		stack_max 224
		stack_net 0
	end

	contract unescape_span
		inputs    x0, x1, x2, x3
		outputs   x0
		clobbers  x1..x7, x9..x12, flags
		stack_max 80
		stack_net 0
	end

	contract string_equals_cstr
		inputs    x0, x1, x2, x3
		outputs   x0
		clobbers  x1..x7, x9..x12, flags
		stack_max 144
		stack_net 0
	end

	contract read_bool
		inputs    x0, x1
		outputs   x0, x1
		clobbers  x2..x5, flags
		stack_max 0
		stack_net 0
	end

	contract read_u32
		inputs    x0, x1
		outputs   x0, x1
		clobbers  x2..x7, flags
		stack_max 48
		stack_net 0
	end

	contract read_i64
		inputs    x0, x1
		outputs   x0, x1
		clobbers  x2..x7, x9..x10, flags
		stack_max 48
		stack_net 0
	end

	contract object_begin
		inputs    x0, x1
		outputs   x0, x1
		clobbers  x2..x3, flags
		stack_max 32
		stack_net 0
	end

	contract object_key
		inputs    x0, x1
		outputs   x0, x1, x2, x3
		clobbers  x4..x7, x9..x11, flags
		stack_max 96
		stack_net 0
	end

	contract object_step
		inputs    x0, x1
		outputs   x0, x1
		clobbers  x2..x3, flags
		stack_max 32
		stack_net 0
	end

	contract array_begin
		inputs    x0, x1
		outputs   x0, x1
		clobbers  x2..x3, flags
		stack_max 32
		stack_net 0
	end

	contract array_step
		inputs    x0, x1
		outputs   x0, x1
		clobbers  x2..x3, flags
		stack_max 32
		stack_net 0
	end

	contract parse
		inputs    x0, x1, x2, x3, x4
		outputs   x0
		clobbers  x1..x7, x9..x15, flags
		stack_max 1248
		stack_net 0
	end

	contract first_child
		inputs    x0, x1
		outputs   x0
		clobbers  x1..x4, flags
		stack_max 0
		stack_net 0
	end

	contract next
		inputs    x0, x1
		outputs   x0
		clobbers  x1..x3, flags
		stack_max 0
		stack_net 0
	end

	contract token_equals
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x7, x9..x12, flags
		stack_max 160
		stack_net 0
	end

	contract object_get
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x7, x9..x12, flags
		stack_max 208
		stack_net 0
	end

	contract array_get
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x5, flags
		stack_max 0
		stack_net 0
	end

	contract unescape
		inputs    x0, x1, x2, x3
		outputs   x0
		clobbers  x1..x7, x9..x12, flags
		stack_max 96
		stack_net 0
	end

	contract as_bool
		inputs    x0, x1
		outputs   x0, x1
		clobbers  x2..x5, flags
		stack_max 0
		stack_net 0
	end

	contract as_u32
		inputs    x0, x1
		outputs   x0, x1
		clobbers  x2..x7, flags
		stack_max 64
		stack_net 0
	end

	contract as_i64
		inputs    x0, x1
		outputs   x0, x1
		clobbers  x2..x7, x9..x10, flags
		stack_max 64
		stack_net 0
	end

	contract writer_init
		inputs    x0, x1, x2
		outputs   none
		clobbers  none
		stack_max 0
		stack_net 0
	end

	contract writer_raw
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x3..x6, flags
		stack_max 0
		stack_net 0
	end

	contract writer_string
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x3..x7, x9..x12, flags
		stack_max 0
		stack_net 0
	end

	contract writer_u64
		inputs    x0, x1
		outputs   x0
		clobbers  x1..x7, x9..x12, flags
		stack_max 64
		stack_net 0
	end

	contract writer_i64
		inputs    x0, x1
		outputs   x0
		clobbers  x1..x7, x9..x12, flags
		stack_max 80
		stack_net 0
	end

	contract writer_bool
		inputs    x0, x1
		outputs   x0
		clobbers  x1..x7, x9..x12, flags
		stack_max 48
		stack_net 0
	end

	contract writer_null
		inputs    x0
		outputs   x0
		clobbers  x1..x7, x9..x12, flags
		stack_max 48
		stack_net 0
	end

	contract read_f32
		inputs    x0, x1
		outputs   x0, v0
		clobbers  x1..x7, x9..x15, v1..v2, flags
		stack_max 64
		stack_net 0
	end

	contract read_f64
		inputs    x0, x1
		outputs   x0, v0
		clobbers  x1..x7, x9..x15, v1..v2, flags
		stack_max 48
		stack_net 0
	end

	contract read_f32_array
		inputs    x0, x1, x2, x3, x4
		outputs   x0, x1
		clobbers  x2..x7, x9..x15, v0..v2, flags
		stack_max 128
		stack_net 0
	end

	contract as_f32
		inputs    x0, x1
		outputs   x0, v0
		clobbers  x1..x7, x9..x15, v1..v2, flags
		stack_max 80
		stack_net 0
	end

	contract as_f64
		inputs    x0, x1
		outputs   x0, v0
		clobbers  x1..x7, x9..x15, v1..v2, flags
		stack_max 64
		stack_net 0
	end

	contract as_f32_array
		inputs    x0, x1, x2, x3, x4
		outputs   x0
		clobbers  x1..x7, x9..x15, v0..v2, flags
		stack_max 144
		stack_net 0
	end

	if_abi none
	else
		contract read_f64_bits
			inputs    x0, x1
			outputs   x0, x1
			clobbers  x2..x7, x9..x15, v0..v2, flags
			stack_max 64
			stack_net 0
		end

		contract read_f32_bits
			inputs    x0, x1
			outputs   x0, x1
			clobbers  x2..x7, x9..x15, v0..v2, flags
			stack_max 80
			stack_net 0
		end

		contract as_f64_bits
			inputs    x0, x1
			outputs   x0, x1
			clobbers  x2..x7, x9..x15, v0..v2, flags
			stack_max 80
			stack_net 0
		end

		contract as_f32_bits
			inputs    x0, x1
			outputs   x0, x1
			clobbers  x2..x7, x9..x15, v0..v2, flags
			stack_max 96
			stack_net 0
		end
	end

	// ============================================================================
	// Region `text` — Pure Scalar RFC 8259 JSON Engine (Zero FP/SIMD)
	// ============================================================================

	region text, align=16

	j_s_true:  byte "true"
	j_s_false: byte "false", 0, 0, 0
	j_s_null:  byte "null"
	j_hex_lc:  byte "0123456789abcdef"

	align 4
	// scan_hex4(x0=cur, x1=end) -> x0=next (0 on fail), x1=u16 value (0..0xffff)
	scan_hex4:
		sub x2, x1, x0
		cmp x2, 4
		b.lo .fail
		mov x3, 0                           // acc
		mov w4, 4
	.lp:
		ldrb w5, [x0], 1
		sub w6, w5, '0'
		cmp w6, 9
		b.ls .got
		orr w5, w5, 0x20
		sub w6, w5, 'a'
		cmp w6, 5
		b.hi .fail
		add w6, w6, 10
	.got:
		lsl x3, x3, 4
		orr x3, x3, x6
		subs w4, w4, 1
		b.ne .lp
		mov x1, x3
		ret
	.fail:
		mov x0, 0
		mov x1, 0
		ret

		// scan_string(x0=cur, x1=end) -> x0=next (0 on fail), x1=str_start, x2=str_end, x3=has_esc(0|1)
		// Strictly validates RFC 8259 string syntax: no raw < 0x20, valid UTF-8 sequences, valid escapes only.
	scan_string:
		frame save x30, x19..x22 align 16
			cmp x0, x1
			b.hs .fail
			ldrb w4, [x0]
			cmp w4, '"'
			b.ne .fail
			add x19, x0, 1                  // cur
			mov x20, x1                     // end
			mov x21, x19                    // str_start
			mov x22, 0                      // has_esc = 0
		.lp:
			cmp x19, x20
			b.hs .fail
			ldrb w4, [x19]
			cmp w4, '"'
			b.eq .ok
			cmp w4, '\\'
			b.eq .esc
			cmp w4, 0x20
			b.lo .fail                      // RFC 8259 §7: unescaped control chars forbidden
			cmp w4, 0x80
			b.lo .ascii_adv
			// Validate multi-byte UTF-8 sequence (RFC 8259 §8.1)
			cmp w4, 0xc2
			b.lo .fail                      // continuation byte or overlong 2-byte
			cmp w4, 0xe0
			b.lo .utf8_2
			cmp w4, 0xf0
			b.lo .utf8_3
			cmp w4, 0xf4
			b.hi .fail                      // > U+10FFFF
			// 4-byte UTF-8: F0 90..BF | F1..F3 80..BF | F4 80..8F
			sub x5, x20, x19
			cmp x5, 4
			b.lo .fail
			ldrb w5, [x19, 1]
			ldrb w6, [x19, 2]
			ldrb w7, [x19, 3]
			and w9, w6, 0xc0
			cmp w9, 0x80
			b.ne .fail
			and w9, w7, 0xc0
			cmp w9, 0x80
			b.ne .fail
			cmp w4, 0xf0
			b.ne .u4_f4
			cmp w5, 0x90
			b.lo .fail
			cmp w5, 0xbf
			b.hi .fail
			b .u4_ok
		.u4_f4:
			cmp w4, 0xf4
			b.ne .u4_mid
			cmp w5, 0x80
			b.lo .fail
			cmp w5, 0x8f
			b.hi .fail
			b .u4_ok
		.u4_mid:
			and w9, w5, 0xc0
			cmp w9, 0x80
			b.ne .fail
		.u4_ok:
			add x19, x19, 4
			b .lp
		.utf8_3:
			// 3-byte UTF-8: E0 A0..BF | ED 80..9F (no UTF-8 surrogates!) | others 80..BF
			sub x5, x20, x19
			cmp x5, 3
			b.lo .fail
			ldrb w5, [x19, 1]
			ldrb w6, [x19, 2]
			and w9, w6, 0xc0
			cmp w9, 0x80
			b.ne .fail
			cmp w4, 0xe0
			b.ne .u3_ed
			cmp w5, 0xa0
			b.lo .fail
			cmp w5, 0xbf
			b.hi .fail
			b .u3_ok
		.u3_ed:
			cmp w4, 0xed
			b.ne .u3_mid
			cmp w5, 0x80
			b.lo .fail
			cmp w5, 0x9f
			b.hi .fail
			b .u3_ok
		.u3_mid:
			and w9, w5, 0xc0
			cmp w9, 0x80
			b.ne .fail
		.u3_ok:
			add x19, x19, 3
			b .lp
		.utf8_2:
			sub x5, x20, x19
			cmp x5, 2
			b.lo .fail
			ldrb w5, [x19, 1]
			and w9, w5, 0xc0
			cmp w9, 0x80
			b.ne .fail
			add x19, x19, 2
			b .lp
		.ascii_adv:
			add x19, x19, 1
			b .lp
		.esc:
			mov x22, 1                      // has_esc = 1
			add x19, x19, 1
			cmp x19, x20
			b.hs .fail
			ldrb w4, [x19], 1
			cmp w4, '"'
			b.eq .lp
			cmp w4, '\\'
			b.eq .lp
			cmp w4, '/'
			b.eq .lp
			cmp w4, 'b'
			b.eq .lp
			cmp w4, 'f'
			b.eq .lp
			cmp w4, 'n'
			b.eq .lp
			cmp w4, 'r'
			b.eq .lp
			cmp w4, 't'
			b.eq .lp
			cmp w4, 'u'
			b.ne .fail
			mov x0, x19
			mov x1, x20
			bl scan_hex4
			cbz x0, .fail
			mov x19, x0
			b .lp
		.ok:
			add x0, x19, 1                  // past closing '"'
			mov x1, x21                     // str_start
			mov x2, x19                     // str_end
			mov x3, x22                     // has_esc
			b .done
		.fail:
			mov x0, 0
			mov x1, 0
			mov x2, 0
			mov x3, 0
		.done:
		end
		ret

		// scan_number(x0=cur, x1=end) -> x0=next (0 on fail)
		// Strict RFC 8259 §6: -? (0 | [1-9][0-9]*) (. [0-9]+)? ([eE] [+-]? [0-9]+)?
	scan_number:
		cmp x0, x1
		b.hs .fail
		ldrb w2, [x0]
		cmp w2, '-'
		b.ne .int_part
		add x0, x0, 1
		cmp x0, x1
		b.hs .fail
		ldrb w2, [x0]
	.int_part:
		cmp w2, '0'
		b.ne .nonzero_int
		add x0, x0, 1
		// Reject leading zero like 01 (next char cannot be digit)
		cmp x0, x1
		b.hs .ok
		ldrb w2, [x0]
		sub w3, w2, '0'
		cmp w3, 9
		b.ls .fail
		b .frac_part
	.nonzero_int:
		sub w3, w2, '1'
		cmp w3, 8
		b.hi .fail
		add x0, x0, 1
	.int_lp:
		cmp x0, x1
		b.hs .ok
		ldrb w2, [x0]
		sub w3, w2, '0'
		cmp w3, 9
		b.hi .frac_part
		add x0, x0, 1
		b .int_lp
	.frac_part:
		cmp w2, '.'
		b.ne .exp_part
		add x0, x0, 1
		cmp x0, x1
		b.hs .fail
		ldrb w2, [x0]
		sub w3, w2, '0'
		cmp w3, 9
		b.hi .fail                          // must have >= 1 digit after '.'
		add x0, x0, 1
	.frac_lp:
		cmp x0, x1
		b.hs .ok
		ldrb w2, [x0]
		sub w3, w2, '0'
		cmp w3, 9
		b.hi .exp_part
		add x0, x0, 1
		b .frac_lp
	.exp_part:
		cmp w2, 'e'
		b.eq .exp_do
		cmp w2, 'E'
		b.ne .ok
	.exp_do:
		add x0, x0, 1
		cmp x0, x1
		b.hs .fail
		ldrb w2, [x0]
		cmp w2, '+'
		b.eq .exp_sgn
		cmp w2, '-'
		b.ne .exp_dig0
	.exp_sgn:
		add x0, x0, 1
		cmp x0, x1
		b.hs .fail
		ldrb w2, [x0]
	.exp_dig0:
		sub w3, w2, '0'
		cmp w3, 9
		b.hi .fail                          // must have >= 1 exponent digit
		add x0, x0, 1
	.exp_lp:
		cmp x0, x1
		b.hs .ok
		ldrb w2, [x0]
		sub w3, w2, '0'
		cmp w3, 9
		b.hi .ok
		add x0, x0, 1
		b .exp_lp
	.ok:
		ret
	.fail:
		mov x0, 0
		ret

		// skip_value(x0=cur, x1=end) -> x0=next (0 on fail)
		// Iterative strict RFC 8259 value parser/validator (zero recursion, depth <= JSON_MAX_DEPTH).
		// Stack frame kinds in st[64]: 0=ARRAY, 1=OBJECT.
	skip_value:
		frame save x30, x19..x22, locals(st: u8[64]) align 16
			mov x19, x0                     // cur
			mov x20, x1                     // end
			mov w21, 0                      // depth = 0
			add x22, sp, frame.st

		.expect_val:
			mov x0, x19
			mov x1, x20
			bl prs.skip_ws
			mov x19, x0
			cmp x19, x20
			b.hs .fail
			ldrb w2, [x19]

			cmp w2, '{'
			b.eq .open_obj
			cmp w2, '['
			b.eq .open_arr
			cmp w2, '"'
			b.eq .val_str
			cmp w2, 't'
			b.eq .val_true
			cmp w2, 'f'
			b.eq .val_false
			cmp w2, 'n'
			b.eq .val_null
			// Must be strict RFC 8259 number
			mov x0, x19
			mov x1, x20
			bl scan_number
			cbz x0, .fail
			mov x19, x0
			b .after_val

		.val_str:
			mov x0, x19
			mov x1, x20
			bl scan_string
			cbz x0, .fail
			mov x19, x0
			b .after_val

		.val_true:
			sub x3, x20, x19
			cmp x3, 4
			b.lo .fail
			ldrb w4, [x19, 1]
			cmp w4, 'r'
			b.ne .fail
			ldrb w4, [x19, 2]
			cmp w4, 'u'
			b.ne .fail
			ldrb w4, [x19, 3]
			cmp w4, 'e'
			b.ne .fail
			add x19, x19, 4
			b .after_val

		.val_false:
			sub x3, x20, x19
			cmp x3, 5
			b.lo .fail
			ldrb w4, [x19, 1]
			cmp w4, 'a'
			b.ne .fail
			ldrb w4, [x19, 2]
			cmp w4, 'l'
			b.ne .fail
			ldrb w4, [x19, 3]
			cmp w4, 's'
			b.ne .fail
			ldrb w4, [x19, 4]
			cmp w4, 'e'
			b.ne .fail
			add x19, x19, 5
			b .after_val

		.val_null:
			sub x3, x20, x19
			cmp x3, 4
			b.lo .fail
			ldrb w4, [x19, 1]
			cmp w4, 'u'
			b.ne .fail
			ldrb w4, [x19, 2]
			cmp w4, 'l'
			b.ne .fail
			ldrb w4, [x19, 3]
			cmp w4, 'l'
			b.ne .fail
			add x19, x19, 4
			b .after_val

		.open_arr:
			cmp w21, JSON_MAX_DEPTH
			b.hs .fail
			mov w3, 0                       // ARRAY
			strb w3, [x22, x21]
			add w21, w21, 1
			add x0, x19, 1
			mov x1, x20
			bl prs.skip_ws
			mov x19, x0
			cmp x19, x20
			b.hs .fail
			ldrb w2, [x19]
			cmp w2, ']'
			b.ne .expect_val
			add x19, x19, 1
			sub w21, w21, 1
			b .after_val

		.open_obj:
			cmp w21, JSON_MAX_DEPTH
			b.hs .fail
			mov w3, 1                       // OBJECT
			strb w3, [x22, x21]
			add w21, w21, 1
			add x0, x19, 1
			mov x1, x20
			bl prs.skip_ws
			mov x19, x0
			cmp x19, x20
			b.hs .fail
			ldrb w2, [x19]
			cmp w2, '}'
			b.ne .expect_key
			add x19, x19, 1
			sub w21, w21, 1
			b .after_val

		.expect_key:
			mov x0, x19
			mov x1, x20
			bl scan_string
			cbz x0, .fail
			mov x1, x20
			bl prs.skip_ws
			cmp x0, x20
			b.hs .fail
			ldrb w2, [x0]
			cmp w2, ':'
			b.ne .fail
			add x19, x0, 1
			b .expect_val

		.after_val:
			cbz w21, .ok
			mov x0, x19
			mov x1, x20
			bl prs.skip_ws
			mov x19, x0
			cmp x19, x20
			b.hs .fail
			ldrb w2, [x19]
			sub w3, w21, 1
			ldrb w4, [x22, x3]              // 0=ARRAY, 1=OBJECT
			cbnz w4, .after_obj
			cmp w2, ','
			b.ne .arr_close
			add x19, x19, 1
			b .expect_val
		.arr_close:
			cmp w2, ']'
			b.ne .fail
			add x19, x19, 1
			sub w21, w21, 1
			b .after_val
		.after_obj:
			cmp w2, ','
			b.ne .obj_close
			add x0, x19, 1
			mov x1, x20
			bl prs.skip_ws
			mov x19, x0
			b .expect_key                   // comma MUST be followed by a string key (no trailing comma!)
		.obj_close:
			cmp w2, '}'
			b.ne .fail
			add x19, x19, 1
			sub w21, w21, 1
			b .after_val

		.ok:
			mov x0, x19
			b .done
		.fail:
			mov x0, 0
		.done:
		end
		ret

		// validate(x0=src, x1=len) -> x0=1 valid RFC 8259 JSON / 0 invalid
	validate:
		frame save x30, x19 align 16
			cbz x0, .bad
			cbz x1, .bad
			add x19, x0, x1
			mov x1, x19
			bl skip_value
			cbz x0, .bad
			mov x1, x19
			bl prs.skip_ws
			cmp x0, x19
			b.ne .bad
			mov x0, 1
			b .done
		.bad:
			mov x0, 0
		.done:
		end
		ret

		// unescape_span(x0=str_start, x1=str_end, x2=dst*, x3=dst_cap) -> x0=out_len (>=0) or -1 on fail
		// Decodes RFC 8259 escapes + \uXXXX + UTF-16 surrogate pairs (D800..DBFF + DC00..DFFF) into UTF-8.
		// Rejects unpaired surrogates, invalid escapes, and output buffer overflow.
	unescape_span:
		frame save x30, x19..x24 align 16
			cbz x2, .fail
			mov x19, x0                     // cur
			mov x20, x1                     // end
			mov x21, x2                     // dst
			mov x22, x3                     // cap
			mov x23, 0                      // out_len
		.lp:
			cmp x19, x20
			b.hs .ok
			ldrb w4, [x19], 1
			cmp w4, '\\'
			b.eq .esc
			cmp x23, x22
			b.hs .fail
			strb w4, [x21, x23]
			add x23, x23, 1
			b .lp
		.esc:
			cmp x19, x20
			b.hs .fail
			ldrb w4, [x19], 1
			cmp w4, 'u'
			b.eq .esc_u
			mov w5, '"'
			cmp w4, '"'
			b.eq .emit1
			mov w5, '\\'
			cmp w4, '\\'
			b.eq .emit1
			mov w5, '/'
			cmp w4, '/'
			b.eq .emit1
			mov w5, 8
			cmp w4, 'b'
			b.eq .emit1
			mov w5, 12
			cmp w4, 'f'
			b.eq .emit1
			mov w5, 10
			cmp w4, 'n'
			b.eq .emit1
			mov w5, 13
			cmp w4, 'r'
			b.eq .emit1
			mov w5, 9
			cmp w4, 't'
			b.ne .fail
		.emit1:
			cmp x23, x22
			b.hs .fail
			strb w5, [x21, x23]
			add x23, x23, 1
			b .lp

		.esc_u:
			mov x0, x19
			mov x1, x20
			bl scan_hex4
			cbz x0, .fail
			mov x19, x0
			mov w24, w1                     // cp = u16
			// Check UTF-16 surrogate range 0xD800..0xDFFF
			and w5, w24, 0xf800
			movi w6, 0xd800
			cmp w5, w6
			b.ne .encode_utf8
			// Low surrogate without preceding high surrogate -> invalid!
			movi w7, 0xdc00
			cmp w24, w7
			b.hs .fail
			// High surrogate (D800..DBFF): MUST be immediately followed by \uDC00..DFFF
			sub x5, x20, x19
			cmp x5, 6
			b.lo .fail
			ldrb w5, [x19]
			cmp w5, '\\'
			b.ne .fail
			ldrb w5, [x19, 1]
			cmp w5, 'u'
			b.ne .fail
			add x0, x19, 2
			mov x1, x20
			bl scan_hex4
			cbz x0, .fail
			mov x19, x0
			movi w6, 0xd800
			movi w7, 0xdc00
			and w5, w1, 0xfc00
			cmp w5, w7
			b.ne .fail
			sub w24, w24, w6
			sub w1, w1, w7
			lsl w24, w24, 10
			orr w24, w24, w1
			add w24, w24, 0x10000           // cp in 0x10000..0x10ffff

		.encode_utf8:
			cmp w24, 0x80
			b.hs .u8_2
			cmp x23, x22
			b.hs .fail
			strb w24, [x21, x23]
			add x23, x23, 1
			b .lp
		.u8_2:
			cmp w24, 0x800
			b.hs .u8_3
			sub x5, x22, x23
			cmp x5, 2
			b.lo .fail
			lsr w6, w24, 6
			orr w6, w6, 0xc0
			and w7, w24, 0x3f
			orr w7, w7, 0x80
			strb w6, [x21, x23]
			add x5, x23, 1
			strb w7, [x21, x5]
			add x23, x23, 2
			b .lp
		.u8_3:
			cmp w24, 0x10000
			b.hs .u8_4
			sub x5, x22, x23
			cmp x5, 3
			b.lo .fail
			lsr w6, w24, 12
			orr w6, w6, 0xe0
			ubfx w7, w24, 6, 6
			orr w7, w7, 0x80
			and w9, w24, 0x3f
			orr w9, w9, 0x80
			strb w6, [x21, x23]
			add x5, x23, 1
			strb w7, [x21, x5]
			add x5, x23, 2
			strb w9, [x21, x5]
			add x23, x23, 3
			b .lp
		.u8_4:
			sub x5, x22, x23
			cmp x5, 4
			b.lo .fail
			lsr w6, w24, 18
			orr w6, w6, 0xf0
			ubfx w7, w24, 12, 6
			orr w7, w7, 0x80
			ubfx w9, w24, 6, 6
			orr w9, w9, 0x80
			and w10, w24, 0x3f
			orr w10, w10, 0x80
			strb w6, [x21, x23]
			add x5, x23, 1
			strb w7, [x21, x5]
			add x5, x23, 2
			strb w9, [x21, x5]
			add x5, x23, 3
			strb w10, [x21, x5]
			add x23, x23, 4
			b .lp
		.ok:
			mov x0, x23
			b .done
		.fail:
			mov x0, -1
		.done:
		end
		ret

		// string_equals_cstr(x0=str_start, x1=str_end, x2=has_esc, x3=cstr*) -> x0=1 if exact match, else 0
		// Fast path (has_esc==0): direct prs.tok_eq. Escaped path: streaming unescape compare (O(1) stack,
		// no max key length, rejects embedded \u0000 cleanly).
	string_equals_cstr:
		frame save x30, x19..x23, locals(u8tmp: u8[4]) align 16
			cbnz x2, .esc_path
			mov x2, x3
			bl prs.tok_eq
			b .done
		.esc_path:
			mov x19, x0                     // cur
			mov x20, x1                     // end
			mov x21, x3                     // cstr cursor
		.lp:
			cmp x19, x20
			b.hs .at_end
			ldrb w4, [x19]
			cmp w4, '\\'
			b.eq .one_esc
			ldrb w5, [x21], 1
			cbz w5, .no
			cmp w4, w5
			b.ne .no
			add x19, x19, 1
			b .lp
		.one_esc:
			// Determine length of single escape sequence (2, 6, or 12 for surrogate pair)
			add x22, x19, 2
			cmp x22, x20
			b.hi .no
			ldrb w4, [x19, 1]
			cmp w4, 'u'
			b.ne .dec_piece
			add x22, x19, 6
			cmp x22, x20
			b.hi .no
			// Peek if high surrogate (D800..DBFF) -> include trailing 6-byte low surrogate
			add x0, x19, 2
			mov x1, x20
			bl scan_hex4
			cbz x0, .no
			and w5, w1, 0xfc00
			movi w6, 0xd800
			cmp w5, w6
			b.ne .dec_piece
			add x22, x19, 12
			cmp x22, x20
			b.hi .no
		.dec_piece:
			mov x0, x19
			mov x1, x22
			add x2, sp, frame.u8tmp
			mov x3, 4
			bl unescape_span
			cmp x0, 1
			b.lt .no
			mov x23, x0                     // 1..4 decoded UTF-8 bytes
			mov x9, 0
		.cmp_dec:
			cmp x9, x23
			b.hs .piece_ok
			add x10, sp, frame.u8tmp
			ldrb w4, [x10, x9]
			cbz w4, .no                     // embedded NUL cannot match a NUL-terminated cstr!
			ldrb w5, [x21], 1
			cmp w4, w5
			b.ne .no
			add x9, x9, 1
			b .cmp_dec
		.piece_ok:
			mov x19, x22
			b .lp
		.at_end:
			ldrb w5, [x21]
			cbnz w5, .no
			mov x0, 1
			b .done
		.no:
			mov x0, 0
		.done:
		end
		ret

		// ---- Streaming Cursor Value Readers ----

		// read_bool(x0=cur, x1=end) -> x0=next (0 on fail), x1=0 or 1
	read_bool:
	.ws:
		cmp x0, x1
		b.hs .fail
		ldrb w2, [x0]
		cmp w2, 0x20
		b.eq .wsa
		cmp w2, 0x09
		b.eq .wsa
		cmp w2, 0x0a
		b.eq .wsa
		cmp w2, 0x0d
		b.ne .chk
	.wsa:
		add x0, x0, 1
		b .ws
	.chk:
		sub x3, x1, x0
		cmp w2, 't'
		b.ne .chk_f
		cmp x3, 4
		b.lo .fail
		ldrb w4, [x0, 1]
		cmp w4, 'r'
		b.ne .fail
		ldrb w4, [x0, 2]
		cmp w4, 'u'
		b.ne .fail
		ldrb w4, [x0, 3]
		cmp w4, 'e'
		b.ne .fail
		add x0, x0, 4
		mov x1, 1
		ret
	.chk_f:
		cmp w2, 'f'
		b.ne .fail
		cmp x3, 5
		b.lo .fail
		ldrb w4, [x0, 1]
		cmp w4, 'a'
		b.ne .fail
		ldrb w4, [x0, 2]
		cmp w4, 'l'
		b.ne .fail
		ldrb w4, [x0, 3]
		cmp w4, 's'
		b.ne .fail
		ldrb w4, [x0, 4]
		cmp w4, 'e'
		b.ne .fail
		add x0, x0, 5
		mov x1, 0
		ret
	.fail:
		mov x0, 0
		mov x1, 0
		ret

		// read_u32(x0=cur, x1=end) -> x0=next (0 on fail), x1=u32_val
		// Strictly rejects negative, leading-zero, fractional, or exponent tokens.
	read_u32:
		frame save x30, x19..x21 align 16
			mov x20, x1
			bl prs.skip_ws
			mov x19, x0
			mov x1, x20
			bl scan_number
			cbz x0, .fail
			mov x21, x0                     // num_end
			mov x0, x19
			mov x1, x21
			bl prs.scan_u32
			cmp x0, x21
			b.ne .fail                      // rejects -0, 1.5, 1e2
			b .done
		.fail:
			mov x0, 0
			mov x1, 0
		.done:
		end
		ret

		// read_i64(x0=cur, x1=end) -> x0=next (0 on fail), x1=i64_val
		// Strictly validates RFC 8259 integer token (no '+', no leading zero, no frac/exp).
	read_i64:
		frame save x30, x19..x21 align 16
			mov x20, x1
			bl prs.skip_ws
			mov x19, x0
			mov x1, x20
			bl scan_number
			cbz x0, .fail
			mov x21, x0
			mov x0, x19
			mov x1, x21
			bl prs.scan_i64
			cmp x0, x21
			b.ne .fail
			b .done
		.fail:
			mov x0, 0
			mov x1, 0
		.done:
		end
		ret

		// ---- Streaming Cursor Container Helpers (Zero-Memory RFC 8259 Iteration) ----

		// object_begin(x0=cur, x1=end) -> x0=next (0 on fail), x1=is_empty (1 if '{}' closed, 0 if keys follow)
	object_begin:
		frame save x30, x19 align 16
			mov x19, x1
			bl prs.skip_ws
			cmp x0, x19
			b.hs .fail
			ldrb w2, [x0]
			cmp w2, '{'
			b.ne .fail
			add x0, x0, 1
			mov x1, x19
			bl prs.skip_ws
			cmp x0, x19
			b.hs .fail
			ldrb w2, [x0]
			cmp w2, '}'
			b.ne .nonempty
			add x0, x0, 1
			mov x1, 1
			b .done
		.nonempty:
			mov x1, 0
			b .done
		.fail:
			mov x0, 0
			mov x1, 0
		.done:
		end
		ret

		// object_key(x0=cur, x1=end) -> x0=val_cur (0 on fail), x1=k_start, x2=k_end, x3=k_has_esc
	object_key:
		frame save x30, x19..x22 align 16
			mov x19, x1                     // end
			bl prs.skip_ws
			mov x1, x19
			bl scan_string
			cbz x0, .fail
			mov x20, x1                     // k_start
			mov x21, x2                     // k_end
			mov x22, x3                     // k_has_esc
			mov x1, x19
			bl prs.skip_ws
			cmp x0, x19
			b.hs .fail
			ldrb w4, [x0]
			cmp w4, ':'
			b.ne .fail
			add x0, x0, 1
			mov x1, x19
			bl prs.skip_ws
			mov x1, x20
			mov x2, x21
			mov x3, x22
			b .done
		.fail:
			mov x0, 0
			mov x1, 0
			mov x2, 0
			mov x3, 0
		.done:
		end
		ret

		// object_step(x0=cur, x1=end) -> x0=next (0 on fail), x1=more (1 if ',', 0 if '}' closed)
	object_step:
		frame save x30, x19 align 16
			mov x19, x1
			bl prs.skip_ws
			cmp x0, x19
			b.hs .fail
			ldrb w2, [x0]
			cmp w2, ','
			b.ne .chk_end
			add x0, x0, 1
			mov x1, 1
			b .done
		.chk_end:
			cmp w2, '}'
			b.ne .fail
			add x0, x0, 1
			mov x1, 0
			b .done
		.fail:
			mov x0, 0
			mov x1, 0
		.done:
		end
		ret

		// array_begin(x0=cur, x1=end) -> x0=next (0 on fail), x1=is_empty (1 if '[]' closed, 0 if elems follow)
	array_begin:
		frame save x30, x19 align 16
			mov x19, x1
			bl prs.skip_ws
			cmp x0, x19
			b.hs .fail
			ldrb w2, [x0]
			cmp w2, '['
			b.ne .fail
			add x0, x0, 1
			mov x1, x19
			bl prs.skip_ws
			cmp x0, x19
			b.hs .fail
			ldrb w2, [x0]
			cmp w2, ']'
			b.ne .nonempty
			add x0, x0, 1
			mov x1, 1
			b .done
		.nonempty:
			mov x1, 0
			b .done
		.fail:
			mov x0, 0
			mov x1, 0
		.done:
		end
		ret

		// array_step(x0=cur, x1=end) -> x0=next (0 on fail), x1=more (1 if ',', 0 if ']' closed)
	array_step:
		frame save x30, x19 align 16
			mov x19, x1
			bl prs.skip_ws
			cmp x0, x19
			b.hs .fail
			ldrb w2, [x0]
			cmp w2, ','
			b.ne .chk_end
			add x0, x0, 1
			mov x1, 1
			b .done
		.chk_end:
			cmp w2, ']'
			b.ne .fail
			add x0, x0, 1
			mov x1, 0
			b .done
		.fail:
			mov x0, 0
			mov x1, 0
		.done:
		end
		ret

		// ============================================================================
		// Token-Tape DOM Parser & Query API (O(1) Sibling Traversal)
		// ============================================================================

		// parse(x0=src, x1=len, x2=JsonToken* tokens, x3=cap, x4=JsonDoc* out) -> x0=1 ok / 0 fail
		// Iterative RFC 8259 DOM builder. Stack frame (16B * 64 = 1024B):
		//   [+0] container_idx (i32), [+4] last_chain_idx (i32), [+8] kind (0=ARRAY, 1=OBJECT), [+9] in_val (u8)
	parse:
		frame save x30, x19..x27, locals(stk: u8[1024]) align 16
			cbz x0, .fail
			cbz x1, .fail
			cbz x2, .fail
			cbz x3, .fail
			cbz x4, .fail
			movi x9, 0xffffffff
			cmp x1, x9
			b.hi .fail                      // reject len > 4 GiB (prevents u32 span wrap)
			movi x9, 0x7fffffff
			cmp x3, x9
			b.hi .fail                      // reject cap > INT32_MAX (parent/next_sibling are i32)

			mov x19, x0                     // src_base
			add x20, x0, x1                 // end
			mov x21, x0                     // cur
			mov x22, x2                     // tokens*
			mov x23, x3                     // cap (u64)
			mov x24, 0                      // count = 0
			mov w25, 0                      // depth = 0
			mov x26, x4                     // JsonDoc* out
			add x27, sp, frame.stk

		.expect_val:
			mov x0, x21
			mov x1, x20
			bl prs.skip_ws
			mov x21, x0
			cmp x21, x20
			b.hs .fail
			ldrb w2, [x21]

			// Allocate next token index (x24 = new_idx), verify count < cap
			cmp x24, x23
			b.hs .fail
			mov x9, JsonToken.SIZE
			madd x10, x24, x9, x22          // x10 = &tokens[new_idx]

			// Parent = (depth == 0 ? -1 : stk[depth-1].container_idx)
			mov w11, -1
			cbz w25, .got_par
			sub w12, w25, 1
			add x13, x27, x12, lsl 4
			ldr w11, [x13, 0]
			// If parent is ARRAY (kind==0): increment parent.size & link last_chain -> new_idx
			ldrb w14, [x13, 8]
			cbnz w14, .got_par
			ldr w15, [x13, 4]               // last_elem_idx
			cmp w15, -1
			b.eq .arr_first_link
			madd x9, x15, x9, x22           // x9 = &tokens[last_elem_idx]
			str w24, [x9, JsonToken.next_sibling]
		.arr_first_link:
			str w24, [x13, 4]               // update last_chain_idx = new_idx
			mov x9, JsonToken.SIZE
			madd x9, x11, x9, x22
			ldr w15, [x9, JsonToken.size]
			add w15, w15, 1
			str w15, [x9, JsonToken.size]
		.got_par:
			str wzr, [x10, 0]               // clear kind/flags/pad0
			str w11, [x10, JsonToken.parent]
			str wzr, [x10, JsonToken.size]
			mov w12, -1
			str w12, [x10, JsonToken.next_sibling]

			cmp w2, '{'
			b.eq .p_obj
			cmp w2, '['
			b.eq .p_arr
			cmp w2, '"'
			b.eq .p_str
			cmp w2, 't'
			b.eq .p_true
			cmp w2, 'f'
			b.eq .p_false
			cmp w2, 'n'
			b.eq .p_null

			// Number token
			mov x0, x21
			mov x1, x20
			bl scan_number
			cbz x0, .fail
			mov x9, JsonToken.SIZE
			madd x10, x24, x9, x22
			mov w12, JSON_NUMBER
			strb w12, [x10, JsonToken.kind]
			sub x13, x21, x19
			sub x14, x0,  x19
			str w13, [x10, JsonToken.start]
			str w14, [x10, JsonToken.end_off]
			mov x21, x0
			add x24, x24, 1
			b .after_val

		.p_str:
			mov x0, x21
			mov x1, x20
			bl scan_string
			cbz x0, .fail
			mov x9, JsonToken.SIZE
			madd x10, x24, x9, x22
			mov w12, JSON_STRING
			strb w12, [x10, JsonToken.kind]
			cbz x3, .p_str_nf
			mov w12, JSON_FLAG_ESCAPED
			strb w12, [x10, JsonToken.flags]
		.p_str_nf:
			sub x13, x1, x19                // start inside quotes
			sub x14, x2, x19                // end at closing quote
			str w13, [x10, JsonToken.start]
			str w14, [x10, JsonToken.end_off]
			mov x21, x0
			add x24, x24, 1
			b .after_val

		.p_true:
			sub x3, x20, x21
			cmp x3, 4
			b.lo .fail
			ldrb w4, [x21, 1]
			cmp w4, 'r'
			b.ne .fail
			ldrb w4, [x21, 2]
			cmp w4, 'u'
			b.ne .fail
			ldrb w4, [x21, 3]
			cmp w4, 'e'
			b.ne .fail
			mov w12, JSON_BOOL
			strb w12, [x10, JsonToken.kind]
			sub x13, x21, x19
			add x14, x13, 4
			str w13, [x10, JsonToken.start]
			str w14, [x10, JsonToken.end_off]
			add x21, x21, 4
			add x24, x24, 1
			b .after_val

		.p_false:
			sub x3, x20, x21
			cmp x3, 5
			b.lo .fail
			ldrb w4, [x21, 1]
			cmp w4, 'a'
			b.ne .fail
			ldrb w4, [x21, 2]
			cmp w4, 'l'
			b.ne .fail
			ldrb w4, [x21, 3]
			cmp w4, 's'
			b.ne .fail
			ldrb w4, [x21, 4]
			cmp w4, 'e'
			b.ne .fail
			mov w12, JSON_BOOL
			strb w12, [x10, JsonToken.kind]
			sub x13, x21, x19
			add x14, x13, 5
			str w13, [x10, JsonToken.start]
			str w14, [x10, JsonToken.end_off]
			add x21, x21, 5
			add x24, x24, 1
			b .after_val

		.p_null:
			sub x3, x20, x21
			cmp x3, 4
			b.lo .fail
			ldrb w4, [x21, 1]
			cmp w4, 'u'
			b.ne .fail
			ldrb w4, [x21, 2]
			cmp w4, 'l'
			b.ne .fail
			ldrb w4, [x21, 3]
			cmp w4, 'l'
			b.ne .fail
			mov w12, JSON_NULL
			strb w12, [x10, JsonToken.kind]
			sub x13, x21, x19
			add x14, x13, 4
			str w13, [x10, JsonToken.start]
			str w14, [x10, JsonToken.end_off]
			add x21, x21, 4
			add x24, x24, 1
			b .after_val

		.p_arr:
			cmp w25, JSON_MAX_DEPTH
			b.hs .fail
			mov w12, JSON_ARRAY
			strb w12, [x10, JsonToken.kind]
			sub x13, x21, x19
			str w13, [x10, JsonToken.start]
			// Push ARRAY frame onto stk
			add x13, x27, x25, lsl 4
			str w24, [x13, 0]               // container_idx
			add x24, x24, 1
			mov w12, -1
			str w12, [x13, 4]               // last_chain_idx = -1
			strb wzr, [x13, 8]              // kind = 0 (ARRAY)
			add w25, w25, 1
			add x0, x21, 1
			mov x1, x20
			bl prs.skip_ws
			mov x21, x0
			cmp x21, x20
			b.hs .fail
			ldrb w2, [x21]
			cmp w2, ']'
			b.ne .expect_val
			// Empty array []
			add x21, x21, 1
			sub w25, w25, 1
			sub x14, x21, x19
			sub x12, x24, 1
			mov x9, JsonToken.SIZE
			madd x10, x12, x9, x22
			str w14, [x10, JsonToken.end_off]
			b .after_val

		.p_obj:
			cmp w25, JSON_MAX_DEPTH
			b.hs .fail
			mov w12, JSON_OBJECT
			strb w12, [x10, JsonToken.kind]
			sub x13, x21, x19
			str w13, [x10, JsonToken.start]
			// Push OBJECT frame onto stk
			add x13, x27, x25, lsl 4
			str w24, [x13, 0]               // container_idx
			add x24, x24, 1
			mov w12, -1
			str w12, [x13, 4]               // last_key_idx = -1
			mov w12, 1
			strb w12, [x13, 8]              // kind = 1 (OBJECT)
			add w25, w25, 1
			add x0, x21, 1
			mov x1, x20
			bl prs.skip_ws
			mov x21, x0
			cmp x21, x20
			b.hs .fail
			ldrb w2, [x21]
			cmp w2, '}'
			b.ne .expect_key
			// Empty object {}
			add x21, x21, 1
			sub w25, w25, 1
			sub x14, x21, x19
			sub x12, x24, 1
			mov x9, JsonToken.SIZE
			madd x10, x12, x9, x22
			str w14, [x10, JsonToken.end_off]
			b .after_val

		.expect_key:
			cmp x24, x23
			b.hs .fail
			mov x0, x21
			mov x1, x20
			bl scan_string
			cbz x0, .fail
			mov x21, x0
			mov x9, JsonToken.SIZE
			madd x10, x24, x9, x22          // &tokens[key_idx]
			str wzr, [x10, 0]
			mov w12, JSON_STRING
			strb w12, [x10, JsonToken.kind]
			mov w12, JSON_FLAG_KEY
			cbz x3, .ek_fl
			orr w12, w12, JSON_FLAG_ESCAPED
		.ek_fl:
			strb w12, [x10, JsonToken.flags]
			sub x13, x1, x19
			sub x14, x2, x19
			str w13, [x10, JsonToken.start]
			str w14, [x10, JsonToken.end_off]
			str wzr, [x10, JsonToken.size]
			mov w12, -1
			str w12, [x10, JsonToken.next_sibling]
			// Link key into parent OBJECT's key chain & increment parent.size
			sub w12, w25, 1
			add x13, x27, x12, lsl 4
			ldr w11, [x13, 0]               // obj_idx
			str w11, [x10, JsonToken.parent]
			ldr w15, [x13, 4]               // prev_key_idx
			cmp w15, -1
			b.eq .ek_first
			madd x9, x15, x9, x22
			str w24, [x9, JsonToken.next_sibling]
		.ek_first:
			str w24, [x13, 4]               // last_key_idx = key_idx
			mov x9, JsonToken.SIZE
			madd x9, x11, x9, x22
			ldr w15, [x9, JsonToken.size]
			add w15, w15, 1
			str w15, [x9, JsonToken.size]
			add x24, x24, 1

			// Expect ':' then value (value will be placed at key_idx + 1!)
			mov x0, x21
			mov x1, x20
			bl prs.skip_ws
			cmp x0, x20
			b.hs .fail
			ldrb w2, [x0]
			cmp w2, ':'
			b.ne .fail
			add x21, x0, 1
			b .expect_val

		.after_val:
			cbz w25, .root_done
			mov x0, x21
			mov x1, x20
			bl prs.skip_ws
			mov x21, x0
			cmp x21, x20
			b.hs .fail
			ldrb w2, [x21]
			sub w12, w25, 1
			add x13, x27, x12, lsl 4
			ldrb w14, [x13, 8]              // 0=ARRAY, 1=OBJECT
			cbnz w14, .after_obj
			cmp w2, ','
			b.ne .arr_end
			add x21, x21, 1
			b .expect_val
		.arr_end:
			cmp w2, ']'
			b.ne .fail
			add x21, x21, 1
			ldr w11, [x13, 0]               // container_idx
			sub w25, w25, 1
			sub x14, x21, x19
			mov x9, JsonToken.SIZE
			madd x10, x11, x9, x22
			str w14, [x10, JsonToken.end_off]
			b .after_val
		.after_obj:
			cmp w2, ','
			b.ne .obj_end
			add x0, x21, 1
			mov x1, x20
			bl prs.skip_ws
			mov x21, x0
			b .expect_key
		.obj_end:
			cmp w2, '}'
			b.ne .fail
			add x21, x21, 1
			ldr w11, [x13, 0]
			sub w25, w25, 1
			sub x14, x21, x19
			mov x9, JsonToken.SIZE
			madd x10, x11, x9, x22
			str w14, [x10, JsonToken.end_off]
			b .after_val

		.root_done:
			mov x0, x21
			mov x1, x20
			bl prs.skip_ws
			cmp x0, x20
			b.ne .fail                      // reject trailing non-whitespace tokens
			// Populate JsonDoc
			sub x1, x20, x19
			str x19, [x26, JsonDoc.src]
			str x1,  [x26, JsonDoc.len]
			str x22, [x26, JsonDoc.tokens]
			str w24, [x26, JsonDoc.count]
			str w23, [x26, JsonDoc.cap]
			mov x0, 1
			b .done
		.fail:
			mov x0, 0
		.done:
		end
		ret

		// first_child(x0=JsonDoc*, w1=tok_idx) -> x0=child_idx (i32) or -1
	first_child:
		cbz x0, .none
		ldr w2, [x0, JsonDoc.count]
		cmp w1, w2
		b.hs .none
		ldr x3, [x0, JsonDoc.tokens]
		mov w1, w1
		mov x4, JsonToken.SIZE
		madd x3, x1, x4, x3
		ldrb w4, [x3, JsonToken.kind]
		cmp w4, JSON_ARRAY
		b.lo .none
		ldr w4, [x3, JsonToken.size]
		cbz w4, .none
		add w0, w1, 1
		sxtw x0, w0
		ret
	.none:
		mov x0, -1
		ret

		// next(x0=JsonDoc*, w1=tok_idx) -> x0=next_sibling (i32) or -1
	next:
		cbz x0, .none
		ldr w2, [x0, JsonDoc.count]
		cmp w1, w2
		b.hs .none
		ldr x3, [x0, JsonDoc.tokens]
		mov w1, w1
		mov x2, JsonToken.SIZE
		madd x3, x1, x2, x3
		ldrsw x0, [x3, JsonToken.next_sibling]
		ret
	.none:
		mov x0, -1
		ret

		// token_equals(x0=JsonDoc*, w1=tok_idx, x2=cstr*) -> x0=1/0
	token_equals:
		frame save x30 align 16
			cbz x0, .no
			cbz x2, .no
			ldr w3, [x0, JsonDoc.count]
			cmp w1, w3
			b.hs .no
			ldr x4, [x0, JsonDoc.tokens]
			mov w1, w1
			mov x5, JsonToken.SIZE
			madd x4, x1, x5, x4
			ldrb w5, [x4, JsonToken.kind]
			cmp w5, JSON_STRING
			b.ne .no
			ldr x6, [x0, JsonDoc.src]
			ldr w5, [x4, JsonToken.start]
			ldr w7, [x4, JsonToken.end_off]
			ldrb w9, [x4, JsonToken.flags]
			mov x3, x2                      // cstr*
			add x0, x6, x5                  // start
			add x1, x6, x7                  // end
			ubfx x2, x9, 1, 1               // has_esc = (flags & JSON_FLAG_ESCAPED) >> 1
			bl string_equals_cstr
			b .done
		.no:
			mov x0, 0
		.done:
		end
		ret

		// object_get(x0=JsonDoc*, w1=obj_tok_idx, x2=key_cstr*) -> x0=val_tok_idx or -1
		// O(keys) scan via next_sibling; returns value token index (key_idx + 1) on match.
	object_get:
		frame save x30, x19..x22 align 16
			cbz x0, .none
			cbz x2, .none
			ldr w3, [x0, JsonDoc.count]
			cmp w1, w3
			b.hs .none
			ldr x4, [x0, JsonDoc.tokens]
			mov w1, w1
			mov x5, JsonToken.SIZE
			madd x4, x1, x5, x4
			ldrb w5, [x4, JsonToken.kind]
			cmp w5, JSON_OBJECT
			b.ne .none
			ldr w5, [x4, JsonToken.size]
			cbz w5, .none
			mov x19, x0                     // doc
			mov x20, x2                     // key_cstr
			add w21, w1, 1                  // cur_key = obj_idx + 1
		.lp:
			cmp w21, 0
			b.lt .none
			mov x0, x19
			mov w1, w21
			mov x2, x20
			bl token_equals
			cbnz x0, .hit
			mov x0, x19
			mov w1, w21
			bl next
			mov w21, w0
			b .lp
		.hit:
			add w0, w21, 1                  // value is always immediately after key!
			sxtw x0, w0
			b .done
		.none:
			mov x0, -1
		.done:
		end
		ret

		// array_get(x0=JsonDoc*, w1=arr_tok_idx, w2=index) -> x0=elem_tok_idx or -1
	array_get:
		cbz x0, .none
		ldr w3, [x0, JsonDoc.count]
		cmp w1, w3
		b.hs .none
		ldr x4, [x0, JsonDoc.tokens]
		mov w1, w1
		mov x5, JsonToken.SIZE
		madd x3, x1, x5, x4
		ldrb w5, [x3, JsonToken.kind]
		cmp w5, JSON_ARRAY
		b.ne .none
		ldr w5, [x3, JsonToken.size]
		cmp w2, w5
		b.hs .none
		add w1, w1, 1                       // first element = arr_idx + 1
	.lp:
		cbz w2, .hit
		mov x5, JsonToken.SIZE
		madd x3, x1, x5, x4
		ldr w1, [x3, JsonToken.next_sibling]
		cmp w1, 0
		b.lt .none
		sub w2, w2, 1
		b .lp
	.hit:
		sxtw x0, w1
		ret
	.none:
		mov x0, -1
		ret

		// unescape(x0=JsonDoc*, w1=tok_idx, x2=dst*, x3=dst_cap) -> x0=out_len (>=0) or -1
	unescape:
		frame save x30 align 16
			cbz x0, .fail
			ldr w4, [x0, JsonDoc.count]
			cmp w1, w4
			b.hs .fail
			ldr x5, [x0, JsonDoc.tokens]
			mov w1, w1
			mov x6, JsonToken.SIZE
			madd x5, x1, x6, x5
			ldrb w6, [x5, JsonToken.kind]
			cmp w6, JSON_STRING
			b.ne .fail
			ldr x7, [x0, JsonDoc.src]
			ldr w4, [x5, JsonToken.start]
			ldr w6, [x5, JsonToken.end_off]
			add x0, x7, x4
			add x1, x7, x6
			bl unescape_span
			b .done
		.fail:
			mov x0, -1
		.done:
		end
		ret

		// as_bool(x0=JsonDoc*, w1=tok_idx) -> x0=1 ok / 0 fail, x1=0|1
	as_bool:
		cbz x0, .fail
		ldr w2, [x0, JsonDoc.count]
		cmp w1, w2
		b.hs .fail
		ldr x3, [x0, JsonDoc.tokens]
		mov w1, w1
		mov x4, JsonToken.SIZE
		madd x3, x1, x4, x3
		ldrb w4, [x3, JsonToken.kind]
		cmp w4, JSON_BOOL
		b.ne .fail
		ldr x5, [x0, JsonDoc.src]
		ldr w4, [x3, JsonToken.start]
		ldrb w5, [x5, x4]
		cmp w5, 't'
		cset x1, eq
		mov x0, 1
		ret
	.fail:
		mov x0, 0
		mov x1, 0
		ret

		// as_u32(x0=JsonDoc*, w1=tok_idx) -> x0=1 ok / 0 fail, x1=u32_val
	as_u32:
		frame save x30 align 16
			cbz x0, .fail
			ldr w2, [x0, JsonDoc.count]
			cmp w1, w2
			b.hs .fail
			ldr x3, [x0, JsonDoc.tokens]
			mov w1, w1
			mov x4, JsonToken.SIZE
			madd x3, x1, x4, x3
			ldrb w4, [x3, JsonToken.kind]
			cmp w4, JSON_NUMBER
			b.ne .fail
			ldr x5, [x0, JsonDoc.src]
			ldr w4, [x3, JsonToken.start]
			ldr w6, [x3, JsonToken.end_off]
			add x0, x5, x4
			add x1, x5, x6
			bl read_u32
			cbz x0, .fail
			mov x0, 1
			b .done
		.fail:
			mov x0, 0
			mov x1, 0
		.done:
		end
		ret

		// as_i64(x0=JsonDoc*, w1=tok_idx) -> x0=1 ok / 0 fail, x1=i64_val
	as_i64:
		frame save x30 align 16
			cbz x0, .fail
			ldr w2, [x0, JsonDoc.count]
			cmp w1, w2
			b.hs .fail
			ldr x3, [x0, JsonDoc.tokens]
			mov w1, w1
			mov x4, JsonToken.SIZE
			madd x3, x1, x4, x3
			ldrb w4, [x3, JsonToken.kind]
			cmp w4, JSON_NUMBER
			b.ne .fail
			ldr x5, [x0, JsonDoc.src]
			ldr w4, [x3, JsonToken.start]
			ldr w6, [x3, JsonToken.end_off]
			add x0, x5, x4
			add x1, x5, x6
			bl read_i64
			cbz x0, .fail
			mov x0, 1
			b .done
		.fail:
			mov x0, 0
			mov x1, 0
		.done:
		end
		ret

		// ============================================================================
		// Overflow-Safe JSON Writer (Atomic Writes, Sticky Error Flag)
		// ============================================================================

		// writer_init(x0=JsonWriter*, x1=buf*, x2=cap)
	writer_init:
		str x1,  [x0, JsonWriter.buf]
		str xzr, [x0, JsonWriter.len]
		str x2,  [x0, JsonWriter.cap]
		str wzr, [x0, JsonWriter.err]
		str wzr, [x0, JsonWriter.pad0]
		ret

		// writer_raw(x0=JsonWriter*, x1=ptr*, x2=len) -> x0=1 ok / 0 fail (atomic)
	writer_raw:
		cbz x0, .fail
		ldr w3, [x0, JsonWriter.err]
		cbnz w3, .fail
		cbz x2, .ok_empty
		cbz x1, .ovf
		ldr x3, [x0, JsonWriter.len]
		ldr x4, [x0, JsonWriter.cap]
		cmp x3, x4
		b.hi .ovf
		sub x5, x4, x3
		cmp x2, x5
		b.hi .ovf
		ldr x4, [x0, JsonWriter.buf]
		cbz x4, .ovf
		add x4, x4, x3
		mov x5, 0
	.lp:
		cmp x5, x2
		b.hs .ok
		ldrb w6, [x1, x5]
		strb w6, [x4, x5]
		add x5, x5, 1
		b .lp
	.ok:
		add x3, x3, x2
		str x3, [x0, JsonWriter.len]
	.ok_empty:
		mov x0, 1
		ret
	.ovf:
		mov w3, 1
		str w3, [x0, JsonWriter.err]
	.fail:
		mov x0, 0
		ret

		// writer_string(x0=JsonWriter*, x1=ptr*, x2=len) -> x0=1 ok / 0 fail (atomic, RFC 8259 escaped)
	writer_string:
		cbz x0, .fail
		ldr w3, [x0, JsonWriter.err]
		cbnz w3, .fail
		cbz x2, .src_ok
		cbz x1, .ovf
	.src_ok:
		ldr x3, [x0, JsonWriter.len]        // saved_len for atomic rollback on overflow
		ldr x4, [x0, JsonWriter.cap]
		ldr x5, [x0, JsonWriter.buf]
		cbz x5, .ovf
		mov x6, x3                          // cur_len
		// Structural comma/indent prefix when depth > 0 and after_key == 0
		ldr w9, [x0, JsonWriter.pad0]
		and w10, w9, 0x3f
		cbz w10, .no_pre
		tst w9, 0x80
		b.ne .no_pre
		tst w9, 0x40
		b.eq .pre_ind
		cmp x6, x4
		b.hs .ovf
		mov w7, ','
		strb w7, [x5, x6]
		add x6, x6, 1
	.pre_ind:
		ubfx w11, w9, 8, 4
		cbz w11, .no_pre
		cmp x6, x4
		b.hs .ovf
		mov w7, 10
		strb w7, [x5, x6]
		add x6, x6, 1
		mul w11, w11, w10
		mov w7, ' '
	.pre_sp:
		cbz w11, .no_pre
		cmp x6, x4
		b.hs .ovf
		strb w7, [x5, x6]
		add x6, x6, 1
		sub w11, w11, 1
		b .pre_sp
	.no_pre:
		cmp x6, x4
		b.hs .ovf
		mov w7, '"'
		strb w7, [x5, x6]
		add x6, x6, 1
		adr x11, j_hex_lc
		mov x9, 0
	.lp:
		cmp x9, x2
		b.hs .close
		ldrb w7, [x1, x9]
		add x9, x9, 1
		cmp w7, '"'
		b.eq .e2_same
		cmp w7, '\\'
		b.eq .e2_same
		cmp w7, 0x20
		b.lo .e_ctrl
		cmp x6, x4
		b.hs .ovf
		strb w7, [x5, x6]
		add x6, x6, 1
		b .lp
	.e2_same:
		mov w10, w7
		b .emit_e2
	.e_ctrl:
		mov w10, 'b'
		cmp w7, 8
		b.eq .emit_e2
		mov w10, 'f'
		cmp w7, 12
		b.eq .emit_e2
		mov w10, 'n'
		cmp w7, 10
		b.eq .emit_e2
		mov w10, 'r'
		cmp w7, 13
		b.eq .emit_e2
		mov w10, 't'
		cmp w7, 9
		b.eq .emit_e2
		// General control char < 0x20 -> \u00XX (6 bytes)
		sub x12, x4, x6
		cmp x12, 6
		b.lo .ovf
		mov w10, '\\'
		strb w10, [x5, x6]
		add x6, x6, 1
		mov w10, 'u'
		strb w10, [x5, x6]
		add x6, x6, 1
		mov w10, '0'
		strb w10, [x5, x6]
		add x6, x6, 1
		strb w10, [x5, x6]
		add x6, x6, 1
		lsr w12, w7, 4
		ldrb w10, [x11, x12]
		strb w10, [x5, x6]
		add x6, x6, 1
		and w12, w7, 0xf
		ldrb w10, [x11, x12]
		strb w10, [x5, x6]
		add x6, x6, 1
		b .lp
	.emit_e2:
		sub x12, x4, x6
		cmp x12, 2
		b.lo .ovf
		mov w12, '\\'
		strb w12, [x5, x6]
		add x6, x6, 1
		strb w10, [x5, x6]
		add x6, x6, 1
		b .lp
	.close:
		cmp x6, x4
		b.hs .ovf
		mov w7, '"'
		strb w7, [x5, x6]
		add x6, x6, 1
		str x6, [x0, JsonWriter.len]
		ldr w9, [x0, JsonWriter.pad0]
		tst w9, 0x3f
		b.eq .ret_ok
		bic w9, w9, 0x80
		orr w9, w9, 0x40
		str w9, [x0, JsonWriter.pad0]
	.ret_ok:
		mov x0, 1
		ret
	.ovf:
		mov w7, 1
		str w7, [x0, JsonWriter.err]
	.fail:
		mov x0, 0
		ret

		// writer_u64(x0=JsonWriter*, x1=u64_val) -> x0=1 ok / 0 fail
	writer_u64:
		frame save x30, x19, locals(digs: u8[32]) align 16
			mov x19, x0
			add x2, sp, frame.digs + 32
			mov x3, x2
			mov x4, 10
		.gen:
			udiv x5, x1, x4
			msub x6, x5, x4, x1
			add x6, x6, '0'
			strb w6, [x3, -1]!
			mov x1, x5
			cbnz x1, .gen
			sub x2, x2, x3
			mov x1, x3
			cbz x19, .call_raw
			ldr w4, [x19, JsonWriter.err]
			cbnz w4, .call_raw
			ldr w9, [x19, JsonWriter.pad0]
			and w10, w9, 0x3f
			cbz w10, .call_raw
			tst w9, 0x80
			b.ne .after_k
			ldr x4, [x19, JsonWriter.len]
			ldr x5, [x19, JsonWriter.cap]
			ldr x6, [x19, JsonWriter.buf]
			cbz x6, .ovf
			cmp x4, x5
			b.hi .ovf
			// Compute prefix size
			mov x7, 0
			tst w9, 0x40
			b.eq .u_ci
			add x7, x7, 1
		.u_ci:
			ubfx w11, w9, 8, 4
			cbz w11, .u_chk
			mul w11, w11, w10
			add x7, x7, 1
			add x7, x7, x11
		.u_chk:
			sub x12, x5, x4
			add x10, x7, x2
			cmp x10, x12
			b.hi .ovf
			tst w9, 0x40
			b.eq .u_wi
			mov w12, ','
			strb w12, [x6, x4]
			add x4, x4, 1
		.u_wi:
			ubfx w11, w9, 8, 4
			cbz w11, .u_wlen
			mov w12, 10
			strb w12, [x6, x4]
			add x4, x4, 1
			and w10, w9, 0x3f
			mul w11, w11, w10
			mov w12, ' '
		.u_sp:
			cbz w11, .u_wlen
			strb w12, [x6, x4]
			add x4, x4, 1
			sub w11, w11, 1
			b .u_sp
		.u_wlen:
			str x4, [x19, JsonWriter.len]
		.after_k:
			mov x0, x19
			bl writer_raw
			cbz x0, .done
			ldr w9, [x19, JsonWriter.pad0]
			bic w9, w9, 0x80
			orr w9, w9, 0x40
			str w9, [x19, JsonWriter.pad0]
			b .done
		.ovf:
			mov w4, 1
			str w4, [x19, JsonWriter.err]
			mov x0, 0
			b .done
		.call_raw:
			mov x0, x19
			bl writer_raw
		.done:
		end
		ret

		// writer_i64(x0=JsonWriter*, x1=i64_val) -> x0=1 ok / 0 fail
	writer_i64:
		frame save x30, x19, locals(digs: u8[32]) align 16
			mov x19, x0
			add x2, sp, frame.digs + 32
			mov x3, x2
			mov w7, 0
			cmp x1, 0
			b.ge .gen
			mov w7, 1
			neg x1, x1                      // unsigned magnitude works for INT64_MIN (0x8000...0)!
		.gen:
			mov x4, 10
		.glp:
			udiv x5, x1, x4
			msub x6, x5, x4, x1
			add x6, x6, '0'
			strb w6, [x3, -1]!
			mov x1, x5
			cbnz x1, .glp
			cbz w7, .emit
			mov w6, '-'
			strb w6, [x3, -1]!
		.emit:
			sub x2, x2, x3
			mov x1, x3
			cbz x19, .call_raw
			ldr w4, [x19, JsonWriter.err]
			cbnz w4, .call_raw
			ldr w9, [x19, JsonWriter.pad0]
			and w10, w9, 0x3f
			cbz w10, .call_raw
			tst w9, 0x80
			b.ne .after_k
			ldr x4, [x19, JsonWriter.len]
			ldr x5, [x19, JsonWriter.cap]
			ldr x6, [x19, JsonWriter.buf]
			cbz x6, .ovf
			cmp x4, x5
			b.hi .ovf
			mov x7, 0
			tst w9, 0x40
			b.eq .i_ci
			add x7, x7, 1
		.i_ci:
			ubfx w11, w9, 8, 4
			cbz w11, .i_chk
			mul w11, w11, w10
			add x7, x7, 1
			add x7, x7, x11
		.i_chk:
			sub x12, x5, x4
			add x10, x7, x2
			cmp x10, x12
			b.hi .ovf
			tst w9, 0x40
			b.eq .i_wi
			mov w12, ','
			strb w12, [x6, x4]
			add x4, x4, 1
		.i_wi:
			ubfx w11, w9, 8, 4
			cbz w11, .i_wlen
			mov w12, 10
			strb w12, [x6, x4]
			add x4, x4, 1
			and w10, w9, 0x3f
			mul w11, w11, w10
			mov w12, ' '
		.i_sp:
			cbz w11, .i_wlen
			strb w12, [x6, x4]
			add x4, x4, 1
			sub w11, w11, 1
			b .i_sp
		.i_wlen:
			str x4, [x19, JsonWriter.len]
		.after_k:
			mov x0, x19
			bl writer_raw
			cbz x0, .done
			ldr w9, [x19, JsonWriter.pad0]
			bic w9, w9, 0x80
			orr w9, w9, 0x40
			str w9, [x19, JsonWriter.pad0]
			b .done
		.ovf:
			mov w4, 1
			str w4, [x19, JsonWriter.err]
			mov x0, 0
			b .done
		.call_raw:
			mov x0, x19
			bl writer_raw
		.done:
		end
		ret

		// writer_bool(x0=JsonWriter*, x1=bool) -> x0=1 ok / 0 fail
	writer_bool:
		frame save x30, x19 align 16
			mov x19, x0
			cbz x1, .is_f
			adr x1, j_s_true
			mov x2, 4
			b .emit
		.is_f:
			adr x1, j_s_false
			mov x2, 5
		.emit:
			cbz x19, .call_raw
			ldr w4, [x19, JsonWriter.err]
			cbnz w4, .call_raw
			ldr w9, [x19, JsonWriter.pad0]
			and w10, w9, 0x3f
			cbz w10, .call_raw
			tst w9, 0x80
			b.ne .after_k
			ldr x4, [x19, JsonWriter.len]
			ldr x5, [x19, JsonWriter.cap]
			ldr x6, [x19, JsonWriter.buf]
			cbz x6, .ovf
			cmp x4, x5
			b.hi .ovf
			mov x7, 0
			tst w9, 0x40
			b.eq .b_ci
			add x7, x7, 1
		.b_ci:
			ubfx w11, w9, 8, 4
			cbz w11, .b_chk
			mul w11, w11, w10
			add x7, x7, 1
			add x7, x7, x11
		.b_chk:
			sub x12, x5, x4
			add x10, x7, x2
			cmp x10, x12
			b.hi .ovf
			tst w9, 0x40
			b.eq .b_wi
			mov w12, ','
			strb w12, [x6, x4]
			add x4, x4, 1
		.b_wi:
			ubfx w11, w9, 8, 4
			cbz w11, .b_wlen
			mov w12, 10
			strb w12, [x6, x4]
			add x4, x4, 1
			and w10, w9, 0x3f
			mul w11, w11, w10
			mov w12, ' '
		.b_sp:
			cbz w11, .b_wlen
			strb w12, [x6, x4]
			add x4, x4, 1
			sub w11, w11, 1
			b .b_sp
		.b_wlen:
			str x4, [x19, JsonWriter.len]
		.after_k:
			mov x0, x19
			bl writer_raw
			cbz x0, .done
			ldr w9, [x19, JsonWriter.pad0]
			bic w9, w9, 0x80
			orr w9, w9, 0x40
			str w9, [x19, JsonWriter.pad0]
			b .done
		.ovf:
			mov w4, 1
			str w4, [x19, JsonWriter.err]
			mov x0, 0
			b .done
		.call_raw:
			mov x0, x19
			bl writer_raw
		.done:
		end
		ret

		// writer_null(x0=JsonWriter*) -> x0=1 ok / 0 fail
	writer_null:
		frame save x30, x19 align 16
			mov x19, x0
			adr x1, j_s_null
			mov x2, 4
			cbz x19, .call_raw
			ldr w4, [x19, JsonWriter.err]
			cbnz w4, .call_raw
			ldr w9, [x19, JsonWriter.pad0]
			and w10, w9, 0x3f
			cbz w10, .call_raw
			tst w9, 0x80
			b.ne .after_k
			ldr x4, [x19, JsonWriter.len]
			ldr x5, [x19, JsonWriter.cap]
			ldr x6, [x19, JsonWriter.buf]
			cbz x6, .ovf
			cmp x4, x5
			b.hi .ovf
			mov x7, 0
			tst w9, 0x40
			b.eq .n_ci
			add x7, x7, 1
		.n_ci:
			ubfx w11, w9, 8, 4
			cbz w11, .n_chk
			mul w11, w11, w10
			add x7, x7, 1
			add x7, x7, x11
		.n_chk:
			sub x12, x5, x4
			add x10, x7, x2
			cmp x10, x12
			b.hi .ovf
			tst w9, 0x40
			b.eq .n_wi
			mov w12, ','
			strb w12, [x6, x4]
			add x4, x4, 1
		.n_wi:
			ubfx w11, w9, 8, 4
			cbz w11, .n_wlen
			mov w12, 10
			strb w12, [x6, x4]
			add x4, x4, 1
			and w10, w9, 0x3f
			mul w11, w11, w10
			mov w12, ' '
		.n_sp:
			cbz w11, .n_wlen
			strb w12, [x6, x4]
			add x4, x4, 1
			sub w11, w11, 1
			b .n_sp
		.n_wlen:
			str x4, [x19, JsonWriter.len]
		.after_k:
			mov x0, x19
			bl writer_raw
			cbz x0, .done
			ldr w9, [x19, JsonWriter.pad0]
			bic w9, w9, 0x80
			orr w9, w9, 0x40
			str w9, [x19, JsonWriter.pad0]
			b .done
		.ovf:
			mov w4, 1
			str w4, [x19, JsonWriter.err]
			mov x0, 0
			b .done
		.call_raw:
			mov x0, x19
			bl writer_raw
		.done:
		end
		ret

	end

	// ============================================================================
	// Region `text_fp` — IEEE-754 Float Readers & DOM Extractors (requires=asimd)
	// ============================================================================

	region text_fp, exec, requires=asimd, align=16

	// read_f32(x0=cur, x1=end) -> x0=next (0 on fail), s0=f32
	read_f32:
		frame save x30, x19..x21 align 16
			mov x20, x1
			bl prs.skip_ws
			mov x19, x0
			mov x1, x20
			bl scan_number
			cbz x0, .fail
			mov x21, x0
			mov x0, x19
			mov x1, x21
			bl prs.scan_f32
			cmp x0, x21
			b.ne .fail
			b .done
		.fail:
			mov x0, 0
			fmov s0, wzr
		.done:
		end
		ret

		// read_f64(x0=cur, x1=end) -> x0=next (0 on fail), d0=f64
	read_f64:
		frame save x30, x19..x21 align 16
			mov x20, x1
			bl prs.skip_ws
			mov x19, x0
			mov x1, x20
			bl scan_number
			cbz x0, .fail
			mov x21, x0
			mov x0, x19
			mov x1, x21
			bl prs.scan_f64
			cmp x0, x21
			b.ne .fail
			b .done
		.fail:
			mov x0, 0
			fmov d0, xzr
		.done:
		end
		ret

		// read_f32_array(x0=cur, x1=end, x2=dst_f32*, x3=min_cnt, x4=max_cnt) -> x0=next (0=fail), x1=cnt
	read_f32_array:
		frame save x30, x19..x24 align 16
			mov x19, x0
			mov x20, x1
			mov x21, x2
			mov x22, x3
			mov x23, x4
			mov x24, 0

			mov x0, x19
			mov x1, x20
			bl array_begin
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .check_min
		.lp:
			cmp x24, x23
			b.hs .fail
			mov x0, x19
			mov x1, x20
			bl read_f32
			cbz x0, .fail
			str s0, [x21, x24, lsl 2]
			add x24, x24, 1
			mov x1, x20
			bl array_step
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .lp
		.check_min:
			cmp x24, x22
			b.lo .fail
			mov x0, x19
			mov x1, x24
			b .done
		.fail:
			mov x0, 0
			mov x1, 0
		.done:
		end
		ret

		// as_f32(x0=JsonDoc*, w1=tok_idx) -> x0=1 ok / 0 fail, s0=f32
	as_f32:
		frame save x30 align 16
			cbz x0, .fail
			ldr w2, [x0, JsonDoc.count]
			cmp w1, w2
			b.hs .fail
			ldr x3, [x0, JsonDoc.tokens]
			mov w1, w1
			mov x4, JsonToken.SIZE
			madd x3, x1, x4, x3
			ldrb w4, [x3, JsonToken.kind]
			cmp w4, JSON_NUMBER
			b.ne .fail
			ldr x5, [x0, JsonDoc.src]
			ldr w4, [x3, JsonToken.start]
			ldr w6, [x3, JsonToken.end_off]
			add x0, x5, x4
			add x1, x5, x6
			bl read_f32
			cbz x0, .fail
			mov x0, 1
			b .done
		.fail:
			mov x0, 0
			fmov s0, wzr
		.done:
		end
		ret

		// as_f64(x0=JsonDoc*, w1=tok_idx) -> x0=1 ok / 0 fail, d0=f64
	as_f64:
		frame save x30 align 16
			cbz x0, .fail
			ldr w2, [x0, JsonDoc.count]
			cmp w1, w2
			b.hs .fail
			ldr x3, [x0, JsonDoc.tokens]
			mov w1, w1
			mov x4, JsonToken.SIZE
			madd x3, x1, x4, x3
			ldrb w4, [x3, JsonToken.kind]
			cmp w4, JSON_NUMBER
			b.ne .fail
			ldr x5, [x0, JsonDoc.src]
			ldr w4, [x3, JsonToken.start]
			ldr w6, [x3, JsonToken.end_off]
			add x0, x5, x4
			add x1, x5, x6
			bl read_f64
			cbz x0, .fail
			mov x0, 1
			b .done
		.fail:
			mov x0, 0
			fmov d0, xzr
		.done:
		end
		ret

		// as_f32_array(x0=JsonDoc*, w1=arr_tok_idx, x2=dst_f32*, x3=min_cnt, x4=max_cnt) -> x0=cnt (>=0) or -1
	as_f32_array:
		frame save x30, x19..x24 align 16
			cbz x0, .fail
			cbz x2, .fail
			ldr w5, [x0, JsonDoc.count]
			cmp w1, w5
			b.hs .fail
			ldr x6, [x0, JsonDoc.tokens]
			mov w1, w1
			mov x7, JsonToken.SIZE
			madd x6, x1, x7, x6
			ldrb w7, [x6, JsonToken.kind]
			cmp w7, JSON_ARRAY
			b.ne .fail
			ldr w24, [x6, JsonToken.size]
			cmp x24, x3
			b.lo .fail
			cmp x24, x4
			b.hi .fail
			mov x19, x0                     // doc
			mov x20, x2                     // dst_f32*
			mov x21, 0                      // i = 0
			mov w22, w1
			add w22, w22, 1                 // cur_elem = arr_idx + 1
		.lp:
			cmp x21, x24
			b.hs .ok
			mov x0, x19
			mov w1, w22
			bl as_f32
			cbz x0, .fail
			str s0, [x20, x21, lsl 2]
			mov x0, x19
			mov w1, w22
			bl next
			mov w22, w0
			add x21, x21, 1
			b .lp
		.ok:
			mov x0, x24
			b .done
		.fail:
			mov x0, -1
		.done:
		end
		ret

		if_abi none
		else
			// read_f64_bits(x0=cur, x1=end) -> x0=next (0 on fail), x1=f64_bits (0 on fail)
		read_f64_bits:
			frame save x30 align 16
				bl read_f64
				cbz x0, .fail
				fmov x1, d0
				b .done
			.fail:
				mov x1, 0
			.done:
			end
			ret

			// read_f32_bits(x0=cur, x1=end) -> x0=next (0 on fail), x1=f32_bits (zero-extended, 0 on fail)
		read_f32_bits:
			frame save x30 align 16
				bl read_f32
				cbz x0, .fail
				fmov w1, s0
				b .done
			.fail:
				mov x1, 0
			.done:
			end
			ret

			// as_f64_bits(x0=JsonDoc*, w1=tok_idx) -> x0=f64_bits (0 on fail), x1=1 ok / 0 fail
		as_f64_bits:
			frame save x30 align 16
				bl as_f64
				cbz x0, .fail
				fmov x0, d0
				mov x1, 1
				b .done
			.fail:
				mov x0, 0
				mov x1, 0
			.done:
			end
			ret

			// as_f32_bits(x0=JsonDoc*, w1=tok_idx) -> x0=f32_bits (zero-extended, 0 on fail), x1=1 ok / 0 fail
		as_f32_bits:
			frame save x30 align 16
				bl as_f32
				cbz x0, .fail
				fmov w0, s0
				mov x1, 1
				b .done
			.fail:
				mov x0, 0
				mov x1, 0
			.done:
			end
			ret
		end

	end
end

if_arch x86_64
	bits 64

	import "parse.asm" as prs
	if_abi win64_x64
		contract _prs_skip_ws
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdx, r8, flags
			stack_max 0
			stack_net 0
		end

		contract _prs_tok_eq
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, r8, r9, r10, flags
			stack_max 0
			stack_net 0
		end

		contract _prs_scan_u32
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, r8, r9, r11, flags
			stack_max 0
			stack_net 0
		end

		contract _prs_scan_i64
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, r8..r11, flags
			stack_max 0
			stack_net 0
		end

		contract _prs_scan_f32
			inputs    rdi, rsi
			outputs   rax, xmm0
			clobbers  rcx, rdx, r8..r11, xmm1, xmm2, flags
			stack_max 144
			stack_net 0
		end

		contract _prs_scan_f64
			inputs    rdi, rsi
			outputs   rax, xmm0
			clobbers  rcx, rdx, r8..r11, xmm1, xmm2, flags
			stack_max 96
			stack_net 0
		end

		contract _sysv_scan_hex4
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, r8, r9, flags
			stack_max 0
			stack_net 0
		end

		contract _sysv_scan_string
			inputs    rdi, rsi
			outputs   rax, rdx, rcx
			clobbers  r8..r11, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end

		contract _sysv_scan_number
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdx, r8, flags
			stack_max 0
			stack_net 0
		end

		contract _sysv_skip_value
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 224
			stack_net 0
		end

		contract _sysv_validate
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 256
			stack_net 0
		end

		contract _sysv_unescape_span
			inputs    rdi, rsi, rdx, rcx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 80
			stack_net 0
		end

		contract _sysv_string_equals_cstr
			inputs    rdi, rsi, rdx, rcx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 160
			stack_net 0
		end

		contract _sysv_read_bool
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, r8, flags
			stack_max 0
			stack_net 0
		end

		contract _sysv_read_u32
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 64
			stack_net 0
		end

		contract _sysv_read_i64
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8..r11, flags
			stack_max 64
			stack_net 0
		end

		contract _sysv_object_begin
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rdx, rdi, r8, flags
			stack_max 32
			stack_net 0
		end

		contract _sysv_object_key
			inputs    rdi, rsi
			outputs   rax, rdx, rcx, r8
			clobbers  rsi, rdi, r9..r11, xmm0..xmm5, flags
			stack_max 64
			stack_net 0
		end

		contract _sysv_object_step
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rdx, rdi, r8, flags
			stack_max 32
			stack_net 0
		end

		contract _sysv_array_begin
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rdx, rdi, r8, flags
			stack_max 32
			stack_net 0
		end

		contract _sysv_array_step
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rdx, rdi, r8, flags
			stack_max 32
			stack_net 0
		end

		contract _sysv_parse
			inputs    rdi, rsi, rdx, rcx, r8
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 768
			stack_net 0
		end

		contract _sysv_first_child
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, flags
			stack_max 0
			stack_net 0
		end

		contract _sysv_next
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, flags
			stack_max 0
			stack_net 0
		end

		contract _sysv_token_equals
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 224
			stack_net 0
		end

		contract _sysv_object_get
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 288
			stack_net 0
		end

		contract _sysv_array_get
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, r8, flags
			stack_max 0
			stack_net 0
		end

		contract _sysv_unescape
			inputs    rdi, rsi, rdx, rcx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 112
			stack_net 0
		end

		contract _sysv_as_bool
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, r8, flags
			stack_max 0
			stack_net 0
		end

		contract _sysv_as_u32
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 48
			stack_net 0
		end

		contract _sysv_as_i64
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8..r11, flags
			stack_max 48
			stack_net 0
		end

		contract _sysv_writer_init
			inputs    rdi, rsi, rdx
			outputs   none
			clobbers  flags
			stack_max 0
			stack_net 0
		end

		contract _sysv_writer_raw
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, r8..r10, flags
			stack_max 0
			stack_net 0
		end

		contract _sysv_writer_string
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, r8..r11, flags
			stack_max 64
			stack_net 0
		end

		contract _sysv_writer_u64
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 96
			stack_net 0
		end

		contract _sysv_writer_i64
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 112
			stack_net 0
		end

		contract _sysv_writer_bool
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 64
			stack_net 0
		end

		contract _sysv_writer_null
			inputs    rdi
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 64
			stack_net 0
		end

		contract _sysv_read_f32
			inputs    rdi, rsi
			outputs   rax, xmm0
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm1, xmm2, flags
			stack_max 192
			stack_net 0
		end

		contract _sysv_read_f64
			inputs    rdi, rsi
			outputs   rax, xmm0
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm1, xmm2, flags
			stack_max 160
			stack_net 0
		end

		contract _sysv_read_f32_array
			inputs    rdi, rsi, rdx, rcx, r8
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8..r11, xmm0..xmm2, flags
			stack_max 288
			stack_net 0
		end

		contract _sysv_as_f32
			inputs    rdi, rsi
			outputs   rax, xmm0
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm1, xmm2, flags
			stack_max 224
			stack_net 0
		end

		contract _sysv_as_f64
			inputs    rdi, rsi
			outputs   rax, xmm0
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm1, xmm2, flags
			stack_max 192
			stack_net 0
		end

		contract _sysv_as_f32_array
			inputs    rdi, rsi, rdx, rcx, r8
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm2, flags
			stack_max 320
			stack_net 0
		end

		contract _sysv_read_f64_bits
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8..r11, xmm0..xmm2, flags
			stack_max 192
			stack_net 0
		end

		contract _sysv_read_f32_bits
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8..r11, xmm0..xmm2, flags
			stack_max 224
			stack_net 0
		end

		contract _sysv_as_f64_bits
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8..r11, xmm0..xmm2, flags
			stack_max 224
			stack_net 0
		end

		contract _sysv_as_f32_bits
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8..r11, xmm0..xmm2, flags
			stack_max 256
			stack_net 0
		end

		contract scan_hex4
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  rcx, r8, r9, flags
			stack_max 32
			stack_net 0
		end
		contract scan_string
			inputs    rcx, rdx
			outputs   rax, rdx, rcx
			clobbers  r8..r11, xmm0..xmm5, flags
			stack_max 32
			stack_net 0
		end
		contract scan_number
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, rdx, r8, flags
			stack_max 32
			stack_net 0
		end
		contract skip_value
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, rdx, r8..r11, xmm0..xmm5, flags
			stack_max 256
			stack_net 0
		end
		contract validate
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, rdx, r8..r11, xmm0..xmm5, flags
			stack_max 288
			stack_net 0
		end
		contract unescape_span
			inputs    rcx, rdx, r8, r9
			outputs   rax
			clobbers  rcx, rdx, r8..r11, flags
			stack_max 112
			stack_net 0
		end
		contract string_equals_cstr
			inputs    rcx, rdx, r8, r9
			outputs   rax
			clobbers  rcx, rdx, r8..r11, flags
			stack_max 192
			stack_net 0
		end
		contract read_bool
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  rcx, r8, flags
			stack_max 32
			stack_net 0
		end
		contract read_u32
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, flags
			stack_max 96
			stack_net 0
		end
		contract read_i64
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, flags
			stack_max 96
			stack_net 0
		end
		contract object_begin
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  rcx, r8, flags
			stack_max 64
			stack_net 0
		end
		contract object_key
			inputs    rcx, rdx
			outputs   rax, rdx, rcx, r8
			clobbers  r9..r11, xmm0..xmm5, flags
			stack_max 96
			stack_net 0
		end
		contract object_step
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  rcx, r8, flags
			stack_max 64
			stack_net 0
		end
		contract array_begin
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  rcx, r8, flags
			stack_max 64
			stack_net 0
		end
		contract array_step
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  rcx, r8, flags
			stack_max 64
			stack_net 0
		end
		contract parse
			inputs    rcx, rdx, r8, r9
			outputs   rax
			clobbers  rcx, rdx, r8..r11, xmm0..xmm5, flags
			stack_max 800
			stack_net 0
		end
		contract first_child
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, r8, flags
			stack_max 32
			stack_net 0
		end
		contract next
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, r8, flags
			stack_max 32
			stack_net 0
		end
		contract token_equals
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, r8..r11, flags
			stack_max 256
			stack_net 0
		end
		contract object_get
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, r8..r11, flags
			stack_max 320
			stack_net 0
		end
		contract array_get
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, r8, flags
			stack_max 32
			stack_net 0
		end
		contract unescape
			inputs    rcx, rdx, r8, r9
			outputs   rax
			clobbers  rcx, rdx, r8..r11, flags
			stack_max 144
			stack_net 0
		end
		contract as_bool
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  rcx, r8, flags
			stack_max 32
			stack_net 0
		end
		contract as_u32
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, flags
			stack_max 80
			stack_net 0
		end
		contract as_i64
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, flags
			stack_max 80
			stack_net 0
		end
		contract writer_init
			inputs    rcx, rdx, r8
			outputs   none
			clobbers  rcx, rdx, flags
			stack_max 32
			stack_net 0
		end
		contract writer_raw
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, r8..r10, flags
			stack_max 32
			stack_net 0
		end
		contract writer_string
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, r8..r11, flags
			stack_max 96
			stack_net 0
		end
		contract writer_u64
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, rdx, r8..r11, flags
			stack_max 128
			stack_net 0
		end
		contract writer_i64
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, rdx, r8..r11, flags
			stack_max 144
			stack_net 0
		end
		contract writer_bool
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, rdx, r8..r11, flags
			stack_max 96
			stack_net 0
		end
		contract writer_null
			inputs    rcx
			outputs   rax
			clobbers  rcx, rdx, r8..r11, flags
			stack_max 96
			stack_net 0
		end
		contract read_f32
			inputs    rcx, rdx
			outputs   rax, xmm0
			clobbers  rcx, rdx, r8..r11, xmm1, xmm2, flags
			stack_max 256
			stack_net 0
		end
		contract read_f64
			inputs    rcx, rdx
			outputs   rax, xmm0
			clobbers  rcx, rdx, r8..r11, xmm1, xmm2, flags
			stack_max 224
			stack_net 0
		end
		contract read_f32_array
			inputs    rcx, rdx, r8, r9
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm2, flags
			stack_max 320
			stack_net 0
		end
		contract as_f32
			inputs    rcx, rdx
			outputs   rax, xmm0
			clobbers  rcx, rdx, r8..r11, xmm1, xmm2, flags
			stack_max 288
			stack_net 0
		end
		contract as_f64
			inputs    rcx, rdx
			outputs   rax, xmm0
			clobbers  rcx, rdx, r8..r11, xmm1, xmm2, flags
			stack_max 256
			stack_net 0
		end
		contract as_f32_array
			inputs    rcx, rdx, r8, r9
			outputs   rax
			clobbers  rcx, rdx, r8..r11, xmm0..xmm2, flags
			stack_max 352
			stack_net 0
		end
		contract read_f64_bits
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm2, flags
			stack_max 256
			stack_net 0
		end
		contract read_f32_bits
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm2, flags
			stack_max 288
			stack_net 0
		end
		contract as_f64_bits
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm2, flags
			stack_max 288
			stack_net 0
		end
		contract as_f32_bits
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm2, flags
			stack_max 320
			stack_net 0
		end
	else

		contract scan_hex4
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, r8, r9, flags
			stack_max 0
			stack_net 0
		end

		contract scan_string
			inputs    rdi, rsi
			outputs   rax, rdx, rcx
			clobbers  r8..r11, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end

		contract scan_number
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdx, r8, flags
			stack_max 0
			stack_net 0
		end

		contract skip_value
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 224
			stack_net 0
		end

		contract validate
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 256
			stack_net 0
		end

		contract unescape_span
			inputs    rdi, rsi, rdx, rcx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 80
			stack_net 0
		end

		contract string_equals_cstr
			inputs    rdi, rsi, rdx, rcx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 160
			stack_net 0
		end

		contract read_bool
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, r8, flags
			stack_max 0
			stack_net 0
		end

		contract read_u32
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8, r9, flags
			stack_max 64
			stack_net 0
		end

		contract read_i64
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8..r11, flags
			stack_max 64
			stack_net 0
		end

		contract object_begin
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rdi, flags
			stack_max 32
			stack_net 0
		end

		contract object_key
			inputs    rdi, rsi
			outputs   rax, rdx, rcx, r8
			clobbers  rsi, rdi, r9..r11, xmm0..xmm5, flags
			stack_max 64
			stack_net 0
		end

		contract object_step
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rdi, flags
			stack_max 32
			stack_net 0
		end

		contract array_begin
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rdi, flags
			stack_max 32
			stack_net 0
		end

		contract array_step
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rdi, flags
			stack_max 32
			stack_net 0
		end

		contract parse
			inputs    rdi, rsi, rdx, rcx, r8
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 768
			stack_net 0
		end

		contract first_child
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, flags
			stack_max 0
			stack_net 0
		end

		contract next
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, flags
			stack_max 0
			stack_net 0
		end

		contract token_equals
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 224
			stack_net 0
		end

		contract object_get
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 288
			stack_net 0
		end

		contract array_get
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, r8, flags
			stack_max 0
			stack_net 0
		end

		contract unescape
			inputs    rdi, rsi, rdx, rcx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 112
			stack_net 0
		end

		contract as_bool
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, r8, flags
			stack_max 0
			stack_net 0
		end

		contract as_u32
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8, r9, flags
			stack_max 48
			stack_net 0
		end

		contract as_i64
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8..r11, flags
			stack_max 48
			stack_net 0
		end

		contract writer_init
			inputs    rdi, rsi, rdx
			outputs   none
			clobbers  flags
			stack_max 0
			stack_net 0
		end

		contract writer_raw
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, r8..r10, flags
			stack_max 0
			stack_net 0
		end

		contract writer_string
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, r8..r11, flags
			stack_max 64
			stack_net 0
		end

		contract writer_u64
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 96
			stack_net 0
		end

		contract writer_i64
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 112
			stack_net 0
		end

		contract writer_bool
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 64
			stack_net 0
		end

		contract writer_null
			inputs    rdi
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 64
			stack_net 0
		end

		contract read_f32
			inputs    rdi, rsi
			outputs   rax, xmm0
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm1, xmm2, flags
			stack_max 128
			stack_net 0
		end

		contract read_f64
			inputs    rdi, rsi
			outputs   rax, xmm0
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm1, xmm2, flags
			stack_max 112
			stack_net 0
		end

		contract read_f32_array
			inputs    rdi, rsi, rdx, rcx, r8
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8..r11, xmm0..xmm2, flags
			stack_max 192
			stack_net 0
		end

		contract as_f32
			inputs    rdi, rsi
			outputs   rax, xmm0
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm1, xmm2, flags
			stack_max 160
			stack_net 0
		end

		contract as_f64
			inputs    rdi, rsi
			outputs   rax, xmm0
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm1, xmm2, flags
			stack_max 144
			stack_net 0
		end

		contract as_f32_array
			inputs    rdi, rsi, rdx, rcx, r8
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm2, flags
			stack_max 224
			stack_net 0
		end

		if_abi none
		else
			contract read_f64_bits
				inputs    rdi, rsi
				outputs   rax, rdx
				clobbers  rcx, rsi, rdi, r8..r11, xmm0..xmm2, flags
				stack_max 128
				stack_net 0
			end

			contract read_f32_bits
				inputs    rdi, rsi
				outputs   rax, rdx
				clobbers  rcx, rsi, rdi, r8..r11, xmm0..xmm2, flags
				stack_max 144
				stack_net 0
			end

			contract as_f64_bits
				inputs    rdi, rsi
				outputs   rax, rdx
				clobbers  rcx, rsi, rdi, r8..r11, xmm0..xmm2, flags
				stack_max 160
				stack_net 0
			end

			contract as_f32_bits
				inputs    rdi, rsi
				outputs   rax, rdx
				clobbers  rcx, rsi, rdi, r8..r11, xmm0..xmm2, flags
				stack_max 176
				stack_net 0
			end
		end

	end

	region text, align=16

	if_abi win64_x64
		_prs_skip_ws:
			mov rcx, rdi
			mov rdx, rsi
			jmp prs.skip_ws

		_prs_tok_eq:
			mov rcx, rdi
			mov r8, rdx
			mov rdx, rsi
			jmp prs.tok_eq

		_prs_scan_u32:
			mov rcx, rdi
			mov rdx, rsi
			jmp prs.scan_u32

		_prs_scan_i64:
			mov rcx, rdi
			mov rdx, rsi
			jmp prs.scan_i64

		scan_hex4:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_scan_hex4
			end
			ret

		scan_string:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_scan_string
			end
			ret

		scan_number:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_scan_number
			end
			ret

		skip_value:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_skip_value
			end
			ret

		validate:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_validate
			end
			ret

		unescape_span:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				mov rdx, r8
				mov rcx, r9
				call _sysv_unescape_span
			end
			ret

		string_equals_cstr:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				mov rdx, r8
				mov rcx, r9
				call _sysv_string_equals_cstr
			end
			ret

		read_bool:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_read_bool
			end
			ret

		read_u32:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_read_u32
			end
			ret

		read_i64:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_read_i64
			end
			ret

		object_begin:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_object_begin
			end
			ret

		object_key:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_object_key
			end
			ret

		object_step:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_object_step
			end
			ret

		array_begin:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_array_begin
			end
			ret

		array_step:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_array_step
			end
			ret

		parse:
			mov r10, [rsp + 40]
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				mov rdx, r8
				mov rcx, r9
				mov r8, r10
				call _sysv_parse
			end
			ret

		first_child:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_first_child
			end
			ret

		next:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_next
			end
			ret

		token_equals:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				mov rdx, r8
				call _sysv_token_equals
			end
			ret

		object_get:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				mov rdx, r8
				call _sysv_object_get
			end
			ret

		array_get:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				mov rdx, r8
				call _sysv_array_get
			end
			ret

		unescape:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				mov rdx, r8
				mov rcx, r9
				call _sysv_unescape
			end
			ret

		as_bool:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_as_bool
			end
			ret

		as_u32:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_as_u32
			end
			ret

		as_i64:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_as_i64
			end
			ret

		writer_init:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				mov rdx, r8
				call _sysv_writer_init
			end
			ret

		writer_raw:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				mov rdx, r8
				call _sysv_writer_raw
			end
			ret

		writer_string:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				mov rdx, r8
				call _sysv_writer_string
			end
			ret

		writer_u64:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_writer_u64
			end
			ret

		writer_i64:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_writer_i64
			end
			ret

		writer_bool:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_writer_bool
			end
			ret

		writer_null:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				call _sysv_writer_null
			end
			ret

		else
			alias _prs_skip_ws = prs.skip_ws
			alias _prs_tok_eq = prs.tok_eq
			alias _prs_scan_u32 = prs.scan_u32
			alias _prs_scan_i64 = prs.scan_i64
			alias _sysv_scan_hex4 = scan_hex4
			alias _sysv_scan_string = scan_string
			alias _sysv_scan_number = scan_number
			alias _sysv_skip_value = skip_value
			alias _sysv_validate = validate
			alias _sysv_unescape_span = unescape_span
			alias _sysv_string_equals_cstr = string_equals_cstr
			alias _sysv_read_bool = read_bool
			alias _sysv_read_u32 = read_u32
			alias _sysv_read_i64 = read_i64
			alias _sysv_object_begin = object_begin
			alias _sysv_object_key = object_key
			alias _sysv_object_step = object_step
			alias _sysv_array_begin = array_begin
			alias _sysv_array_step = array_step
			alias _sysv_parse = parse
			alias _sysv_first_child = first_child
			alias _sysv_next = next
			alias _sysv_token_equals = token_equals
			alias _sysv_object_get = object_get
			alias _sysv_array_get = array_get
			alias _sysv_unescape = unescape
			alias _sysv_as_bool = as_bool
			alias _sysv_as_u32 = as_u32
			alias _sysv_as_i64 = as_i64
			alias _sysv_writer_init = writer_init
			alias _sysv_writer_raw = writer_raw
			alias _sysv_writer_string = writer_string
			alias _sysv_writer_u64 = writer_u64
			alias _sysv_writer_i64 = writer_i64
			alias _sysv_writer_bool = writer_bool
			alias _sysv_writer_null = writer_null
	end


	align 16
	_j_q_mask:   byte 0x22,0x22,0x22,0x22, 0x22,0x22,0x22,0x22, 0x22,0x22,0x22,0x22, 0x22,0x22,0x22,0x22
	_j_bs_mask:  byte 0x5c,0x5c,0x5c,0x5c, 0x5c,0x5c,0x5c,0x5c, 0x5c,0x5c,0x5c,0x5c, 0x5c,0x5c,0x5c,0x5c
	_j_ctl_mask: byte 0x1f,0x1f,0x1f,0x1f, 0x1f,0x1f,0x1f,0x1f, 0x1f,0x1f,0x1f,0x1f, 0x1f,0x1f,0x1f,0x1f

	// scan_hex4(rdi=cur, rsi=end) -> rax=next (0 on fail), rdx=u16_val
	if_abi win64_x64
		_sysv_scan_hex4:
		else
		scan_hex4:
	end
		lea rax, [rdi + 4]
		cmp rax, rsi
		ja .fail
		xor edx, edx
		xor ecx, ecx
	.lp:
		movzx r8d, byte [rdi + rcx]
		mov r9d, r8d
		sub r9d, '0'
		cmp r9d, 9
		jbe .ok_d
		or r8d, 0x20
		mov r9d, r8d
		sub r9d, 'a'
		cmp r9d, 5
		ja .fail
		add r9d, 10
	.ok_d:
		shl edx, 4
		or edx, r9d
		add ecx, 1
		cmp ecx, 4
		jb .lp
		ret
	.fail:
		xor eax, eax
		xor edx, edx
		ret

		// scan_string(rdi=cur_at_quote, rsi=end) -> rax=after_quote (0 on fail), rdx=content_end, rcx=flags
		// Strict RFC 8259 string scanner with baseline SSE2 16B-at-a-time UTF-8-safe fast path.
		if_abi win64_x64
		_sysv_scan_string:
		else
		scan_string:
		end
		cmp rdi, rsi
		jae .fail
		cmp byte [rdi], '"'
		jne .fail
		lea rax, [rdi + 1]
		xor ecx, ecx                // flags
		lea r9, [rax + 16]
		cmp r9, rsi
		ja .lp
		movdqa xmm1, oword [rel _j_q_mask]
		movdqa xmm2, oword [rel _j_bs_mask]
		movdqa xmm3, oword [rel _j_ctl_mask]
	.vec_lp:
		lea r9, [rax + 16]
		cmp r9, rsi
		ja .lp
		movdqu xmm0, oword [rax]
		pmovmskb r9d, xmm0          // bit 7 set -> non-ASCII byte (>= 0x80) needs UTF-8 validation
		movdqa xmm4, xmm0
		pminub xmm4, xmm3           // unsigned min(b, 0x1f) == b iff b < 0x20
		pcmpeqb xmm4, xmm0
		movdqa xmm5, xmm0
		pcmpeqb xmm5, xmm1          // b == '"'
		pcmpeqb xmm0, xmm2          // b == '\'
		por xmm0, xmm5
		por xmm0, xmm4
		pmovmskb r8d, xmm0
		or r8d, r9d
		test r8d, r8d
		jnz .vec_hit
		add rax, 16
		jmp .vec_lp
	.vec_hit:
		bsf r8d, r8d
		add rax, r8
		movzx r8d, byte [rax]
		cmp r8d, '"'
		je .ok
		cmp r8d, 0x20
		jb .fail
		cmp r8d, 0x80
		jae .utf8_chk
		// Must be '\' escape
		or ecx, JSON_FLAG_ESCAPED
		add rax, 1
		cmp rax, rsi
		jae .fail
		movzx r8d, byte [rax]
		cmp r8d, '"'
		je .v_adv
		cmp r8d, 0x5c
		je .v_adv
		cmp r8d, '/'
		je .v_adv
		cmp r8d, 'b'
		je .v_adv
		cmp r8d, 'f'
		je .v_adv
		cmp r8d, 'n'
		je .v_adv
		cmp r8d, 'r'
		je .v_adv
		cmp r8d, 't'
		je .v_adv
		cmp r8d, 'u'
		jne .fail
		lea r9, [rax + 5]
		cmp r9, rsi
		ja .fail
		mov r10d, 1
	.vhex_lp:
		movzx r11d, byte [rax + r10]
		mov r8d, r11d
		sub r8d, '0'
		cmp r8d, 9
		jbe .vhex_ok
		or r11d, 0x20
		sub r11d, 'a'
		cmp r11d, 5
		ja .fail
	.vhex_ok:
		add r10d, 1
		cmp r10d, 5
		jb .vhex_lp
		add rax, 4
	.v_adv:
		add rax, 1
		jmp .vec_lp
	.lp:
		cmp rax, rsi
		jae .fail
		movzx r8d, byte [rax]
		cmp r8d, '"'
		je .ok
		cmp r8d, 0x20
		jb .fail                    // unescaped control char illegal in RFC 8259
		cmp r8d, 0x80
		jae .utf8_chk
		cmp r8d, 0x5c
		jne .adv
		or ecx, JSON_FLAG_ESCAPED
		add rax, 1
		cmp rax, rsi
		jae .fail
		movzx r8d, byte [rax]
		cmp r8d, '"'
		je .adv
		cmp r8d, 0x5c
		je .adv
		cmp r8d, '/'
		je .adv
		cmp r8d, 'b'
		je .adv
		cmp r8d, 'f'
		je .adv
		cmp r8d, 'n'
		je .adv
		cmp r8d, 'r'
		je .adv
		cmp r8d, 't'
		je .adv
		cmp r8d, 'u'
		jne .fail
		// Validate 4 hex digits after \u
		lea r9, [rax + 5]
		cmp r9, rsi
		ja .fail
		mov r10d, 1
	.hex_lp:
		movzx r11d, byte [rax + r10]
		mov r8d, r11d
		sub r8d, '0'
		cmp r8d, 9
		jbe .hex_ok
		or r11d, 0x20
		sub r11d, 'a'
		cmp r11d, 5
		ja .fail
	.hex_ok:
		add r10d, 1
		cmp r10d, 5
		jb .hex_lp
		add rax, 4
	.adv:
		add rax, 1
		jmp .lp
	.utf8_chk:
		// Validate multi-byte UTF-8 sequence (RFC 8259 §8.1), matching AArch64 scan_string
		cmp r8d, 0xc2
		jb .fail                    // lone continuation byte or overlong 2-byte
		cmp r8d, 0xe0
		jb .utf8_2
		cmp r8d, 0xf0
		jb .utf8_3
		cmp r8d, 0xf4
		ja .fail                    // > U+10FFFF
		// 4-byte UTF-8: F0 90..BF | F1..F3 80..BF | F4 80..8F
		mov r9, rsi
		sub r9, rax
		cmp r9, 4
		jb .fail
		movzx r9d, byte [rax + 1]
		movzx r10d, byte [rax + 2]
		movzx r11d, byte [rax + 3]
		and r10d, 0xc0
		cmp r10d, 0x80
		jne .fail
		and r11d, 0xc0
		cmp r11d, 0x80
		jne .fail
		cmp r8d, 0xf0
		jne .u4_f4
		cmp r9d, 0x90
		jb .fail
		cmp r9d, 0xbf
		ja .fail
		jmp .u4_ok
	.u4_f4:
		cmp r8d, 0xf4
		jne .u4_mid
		cmp r9d, 0x80
		jb .fail
		cmp r9d, 0x8f
		ja .fail
		jmp .u4_ok
	.u4_mid:
		and r9d, 0xc0
		cmp r9d, 0x80
		jne .fail
	.u4_ok:
		add rax, 4
		jmp .lp
	.utf8_3:
		// 3-byte UTF-8: E0 A0..BF | ED 80..9F (no UTF-8 surrogates!) | others 80..BF
		mov r9, rsi
		sub r9, rax
		cmp r9, 3
		jb .fail
		movzx r9d, byte [rax + 1]
		movzx r10d, byte [rax + 2]
		and r10d, 0xc0
		cmp r10d, 0x80
		jne .fail
		cmp r8d, 0xe0
		jne .u3_ed
		cmp r9d, 0xa0
		jb .fail
		cmp r9d, 0xbf
		ja .fail
		jmp .u3_ok
	.u3_ed:
		cmp r8d, 0xed
		jne .u3_mid
		cmp r9d, 0x80
		jb .fail
		cmp r9d, 0x9f
		ja .fail
		jmp .u3_ok
	.u3_mid:
		and r9d, 0xc0
		cmp r9d, 0x80
		jne .fail
	.u3_ok:
		add rax, 3
		jmp .lp
	.utf8_2:
		mov r9, rsi
		sub r9, rax
		cmp r9, 2
		jb .fail
		movzx r9d, byte [rax + 1]
		and r9d, 0xc0
		cmp r9d, 0x80
		jne .fail
		add rax, 2
		jmp .lp
	.ok:
		mov rdx, rax                // closing '"' pointer
		add rax, 1                  // byte after closing '"'
		ret
	.fail:
		xor eax, eax
		xor edx, edx
		xor ecx, ecx
		ret

		// scan_number(rdi=cur, rsi=end) -> rax=next_ptr (0 on fail)
		// Strict RFC 8259 number grammar: -? (0 | [1-9][0-9]*) (. [0-9]+)? ([eE][+-]?[0-9]+)?
		if_abi win64_x64
		_sysv_scan_number:
		else
		scan_number:
		end
		mov rax, rdi
		cmp rax, rsi
		jae .fail
		cmp byte [rax], '-'
		jne .int0
		add rax, 1
		cmp rax, rsi
		jae .fail
	.int0:
		movzx ecx, byte [rax]
		cmp ecx, '0'
		jne .int_nz
		add rax, 1
		cmp rax, rsi
		jae .done
		movzx ecx, byte [rax]
		sub ecx, '0'
		cmp ecx, 9
		jbe .fail
		jmp .frac
	.int_nz:
		sub ecx, '1'
		cmp ecx, 8
		ja .fail
		add rax, 1
	.int_lp:
		cmp rax, rsi
		jae .done
		movzx ecx, byte [rax]
		sub ecx, '0'
		cmp ecx, 9
		ja .frac
		add rax, 1
		jmp .int_lp
	.frac:
		cmp rax, rsi
		jae .done
		cmp byte [rax], '.'
		jne .exp
		add rax, 1
		cmp rax, rsi
		jae .fail
		movzx ecx, byte [rax]
		sub ecx, '0'
		cmp ecx, 9
		ja .fail
		add rax, 1
	.frac_lp:
		cmp rax, rsi
		jae .done
		movzx ecx, byte [rax]
		sub ecx, '0'
		cmp ecx, 9
		ja .exp
		add rax, 1
		jmp .frac_lp
	.exp:
		cmp rax, rsi
		jae .done
		movzx ecx, byte [rax]
		or ecx, 0x20
		cmp ecx, 'e'
		jne .done
		add rax, 1
		cmp rax, rsi
		jae .fail
		movzx ecx, byte [rax]
		cmp ecx, '+'
		je .exp_s
		cmp ecx, '-'
		jne .exp_d0
	.exp_s:
		add rax, 1
		cmp rax, rsi
		jae .fail
	.exp_d0:
		movzx ecx, byte [rax]
		sub ecx, '0'
		cmp ecx, 9
		ja .fail
		add rax, 1
	.exp_lp:
		cmp rax, rsi
		jae .done
		movzx ecx, byte [rax]
		sub ecx, '0'
		cmp ecx, 9
		ja .done
		add rax, 1
		jmp .exp_lp
	.done:
		ret
	.fail:
		xor eax, eax
		ret

		// skip_value(rdi=cur, rsi=end) -> rax=next_ptr (0 on fail), iterative <= JSON_MAX_DEPTH
		if_abi win64_x64
		_sysv_skip_value:
		else
		skip_value:
		end
		frame save rbx, r12, r13, locals(stk: u8[64]), align 16
			mov rbx, rdi                // cur
			mov r12, rsi                // end
			xor r13d, r13d              // depth = 0
		.val:
			mov rdi, rbx
			mov rsi, r12
			call _prs_skip_ws
			mov rbx, rax
			cmp rbx, r12
			jae .fail
			movzx eax, byte [rbx]
			cmp eax, '{'
			je .open_obj
			cmp eax, '['
			je .open_arr
			cmp eax, '"'
			je .str
			cmp eax, 't'
			je .lit_true
			cmp eax, 'f'
			je .lit_false
			cmp eax, 'n'
			je .lit_null
			// Number
			mov rdi, rbx
			mov rsi, r12
			call _sysv_scan_number
			test rax, rax
			jz .fail
			mov rbx, rax
			jmp .after_val

		.str:
			mov rdi, rbx
			mov rsi, r12
			call _sysv_scan_string
			test rax, rax
			jz .fail
			mov rbx, rax
			jmp .after_val

		.lit_true:
			lea rax, [rbx + 4]
			cmp rax, r12
			ja .fail
			cmp dword [rbx], 0x65757274 // "true"
			jne .fail
			mov rbx, rax
			jmp .after_val

		.lit_false:
			lea rax, [rbx + 5]
			cmp rax, r12
			ja .fail
			cmp dword [rbx], 0x736c6166 // "fals"
			jne .fail
			cmp byte [rbx + 4], 'e'
			jne .fail
			mov rbx, rax
			jmp .after_val

		.lit_null:
			lea rax, [rbx + 4]
			cmp rax, r12
			ja .fail
			cmp dword [rbx], 0x6c6c756e // "null"
			jne .fail
			mov rbx, rax
			jmp .after_val

		.open_obj:
			cmp r13d, JSON_MAX_DEPTH
			jae .fail
			add rbx, 1
			mov rdi, rbx
			mov rsi, r12
			call _prs_skip_ws
			mov rbx, rax
			cmp rbx, r12
			jae .fail
			cmp byte [rbx], '}'
			jne .obj_push
			add rbx, 1
			jmp .after_val
		.obj_push:
			mov byte [rsp + frame.stk + r13], 1 // 1 = object
			add r13d, 1
		.obj_key:
			mov rdi, rbx
			mov rsi, r12
			call _prs_skip_ws
			mov rbx, rax
			mov rdi, rbx
			mov rsi, r12
			call _sysv_scan_string
			test rax, rax
			jz .fail
			mov rdi, rax
			mov rsi, r12
			call _prs_skip_ws
			mov rbx, rax
			cmp rbx, r12
			jae .fail
			cmp byte [rbx], ':'
			jne .fail
			add rbx, 1
			jmp .val

		.open_arr:
			cmp r13d, JSON_MAX_DEPTH
			jae .fail
			add rbx, 1
			mov rdi, rbx
			mov rsi, r12
			call _prs_skip_ws
			mov rbx, rax
			cmp rbx, r12
			jae .fail
			cmp byte [rbx], ']'
			jne .arr_push
			add rbx, 1
			jmp .after_val
		.arr_push:
			mov byte [rsp + frame.stk + r13], 0 // 0 = array
			add r13d, 1
			jmp .val

		.after_val:
			test r13d, r13d
			jz .ok
			mov rdi, rbx
			mov rsi, r12
			call _prs_skip_ws
			mov rbx, rax
			cmp rbx, r12
			jae .fail
			movzx eax, byte [rbx]
			lea ecx, [r13d - 1]
			cmp byte [rsp + frame.stk + rcx], 0
			jne .in_obj
			cmp eax, ','
			jne .chk_arr_end
			add rbx, 1
			jmp .val
		.chk_arr_end:
			cmp eax, ']'
			jne .fail
			add rbx, 1
			sub r13d, 1
			jmp .after_val
		.in_obj:
			cmp eax, ','
			jne .chk_obj_end
			add rbx, 1
			jmp .obj_key
		.chk_obj_end:
			cmp eax, '}'
			jne .fail
			add rbx, 1
			sub r13d, 1
			jmp .after_val

		.ok:
			mov rax, rbx
			jmp .done
		.fail:
			xor eax, eax
		.done:
		end
		ret

		// validate(rdi=src, rsi=len) -> rax=1 if valid RFC 8259 JSON, else 0
		if_abi win64_x64
		_sysv_validate:
		else
		validate:
		end
		frame save rbx, align 16
			test rdi, rdi
			jz .bad
			lea rbx, [rdi + rsi]
			mov rsi, rbx
			call _sysv_skip_value
			test rax, rax
			jz .bad
			mov rdi, rax
			mov rsi, rbx
			call _prs_skip_ws
			cmp rax, rbx
			jne .bad
			mov eax, 1
			jmp .done
		.bad:
			xor eax, eax
		.done:
		end
		ret

		// unescape_span(rdi=start, rsi=end, rdx=dst, rcx=cap) -> rax=decoded_len (-1 on overflow/err)
		// Decodes RFC 8259 string content (including UTF-16 surrogate pairs -> 4-byte UTF-8; rejects lone surrogates).
		// NUL-terminates dst if cap > decoded_len.
		if_abi win64_x64
		_sysv_unescape_span:
		else
		unescape_span:
		end
		frame save rbx, rbp, r12, r13, r14, align 16
			cmp rdi, rsi
			ja .fail
			test rdx, rdx
			jnz .dst_ok
			test rcx, rcx
			jnz .fail
		.dst_ok:
			mov r12, rdi                // cur
			mov r13, rsi                // end
			mov rbx, rdx                // dst base
			mov r14, rcx                // cap
			xor ebp, ebp                // out_len
		.lp:
			cmp r12, r13
			jae .done_ok
			movzx eax, byte [r12]
			add r12, 1
			cmp eax, 0x5c
			jne .emit_b
			cmp r12, r13
			jae .fail
			movzx eax, byte [r12]
			add r12, 1
			cmp eax, '"'
			je .emit_b
			cmp eax, 0x5c
			je .emit_b
			cmp eax, '/'
			je .emit_b
			cmp eax, 'b'
			jne .e_f
			mov eax, 8
			jmp .emit_b
		.e_f:
			cmp eax, 'f'
			jne .e_n
			mov eax, 12
			jmp .emit_b
		.e_n:
			cmp eax, 'n'
			jne .e_r
			mov eax, 10
			jmp .emit_b
		.e_r:
			cmp eax, 'r'
			jne .e_t
			mov eax, 13
			jmp .emit_b
		.e_t:
			cmp eax, 't'
			jne .e_u
			mov eax, 9
			jmp .emit_b
		.e_u:
			cmp eax, 'u'
			jne .fail
			mov rdi, r12
			mov rsi, r13
			call _sysv_scan_hex4
			test rax, rax
			jz .fail
			mov r12, rax
			mov r10d, edx               // cp = u16
			// Reject lone low surrogate (0xDC00..0xDFFF)
			mov eax, r10d
			and eax, 0xfc00
			cmp eax, 0xdc00
			je .fail
			// Check high surrogate (0xD800..0xDBFF) -> require \uDC00..\uDFFF
			cmp eax, 0xd800
			jne .enc_cp
			lea rax, [r12 + 6]
			cmp rax, r13
			ja .fail
			cmp byte [r12], 0x5c
			jne .fail
			cmp byte [r12 + 1], 'u'
			jne .fail
			mov r11d, r10d              // save high surrogate
			lea rdi, [r12 + 2]
			mov rsi, r13
			call _sysv_scan_hex4
			test rax, rax
			jz .fail
			mov r12, rax
			mov eax, edx
			and eax, 0xfc00
			cmp eax, 0xdc00
			jne .fail
			// cp = 0x10000 + ((hi - 0xD800) << 10) + (lo - 0xDC00)
			sub r11d, 0xd800
			shl r11d, 10
			sub edx, 0xdc00
			add r11d, edx
			add r11d, 0x10000
			mov r10d, r11d
		.enc_cp:
			cmp r10d, 0x80
			jae .u2
			mov eax, r10d
			jmp .emit_b
		.u2:
			cmp r10d, 0x800
			jae .u3
			mov r9, r14
			sub r9, rbp
			cmp r9, 2
			jb .fail
			mov eax, r10d
			shr eax, 6
			or eax, 0xc0
			mov [rbx + rbp], al
			mov eax, r10d
			and eax, 0x3f
			or eax, 0x80
			mov [rbx + rbp + 1], al
			add rbp, 2
			jmp .lp
		.u3:
			cmp r10d, 0x10000
			jae .u4
			mov r9, r14
			sub r9, rbp
			cmp r9, 3
			jb .fail
			mov eax, r10d
			shr eax, 12
			or eax, 0xe0
			mov [rbx + rbp], al
			mov eax, r10d
			shr eax, 6
			and eax, 0x3f
			or eax, 0x80
			mov [rbx + rbp + 1], al
			mov eax, r10d
			and eax, 0x3f
			or eax, 0x80
			mov [rbx + rbp + 2], al
			add rbp, 3
			jmp .lp
		.u4:
			mov r9, r14
			sub r9, rbp
			cmp r9, 4
			jb .fail
			mov eax, r10d
			shr eax, 18
			or eax, 0xf0
			mov [rbx + rbp], al
			mov eax, r10d
			shr eax, 12
			and eax, 0x3f
			or eax, 0x80
			mov [rbx + rbp + 1], al
			mov eax, r10d
			shr eax, 6
			and eax, 0x3f
			or eax, 0x80
			mov [rbx + rbp + 2], al
			mov eax, r10d
			and eax, 0x3f
			or eax, 0x80
			mov [rbx + rbp + 3], al
			add rbp, 4
			jmp .lp

		.emit_b:
			cmp rbp, r14
			jae .fail
			mov [rbx + rbp], al
			add rbp, 1
			jmp .lp

		.done_ok:
			cmp rbp, r14
			jae .ret_len
			mov byte [rbx + rbp], 0
		.ret_len:
			mov rax, rbp
			jmp .done
		.fail:
			mov rax, -1
		.done:
		end
		ret

		// string_equals_cstr(rdi=str_start, rsi=str_end, rdx=has_esc, rcx=cstr*) -> rax=1 if exact match, else 0
		// Fast path (has_esc==0): direct prs.tok_eq. Escaped path: streaming unescape compare (O(1) stack,
		// arbitrary key length, full surrogate pairs, rejects embedded \u0000 cleanly).
		if_abi win64_x64
		_sysv_string_equals_cstr:
		else
		string_equals_cstr:
		end
		frame save rbx, r12, r13, r14, locals(u8tmp: u8[8]), align 16
			test rcx, rcx
			jz .no
			cmp rdi, rsi
			ja .no
			test rdx, rdx
			jnz .esc_path
			mov rdx, rcx
			call _prs_tok_eq
			jmp .done
		.esc_path:
			mov rbx, rdi                // cur
			mov r12, rsi                // end
			mov r13, rcx                // cstr cursor
		.lp:
			cmp rbx, r12
			jae .at_end
			movzx eax, byte [rbx]
			cmp eax, 0x5c
			je .one_esc
			movzx edx, byte [r13]
			test edx, edx
			jz .no
			cmp eax, edx
			jne .no
			add rbx, 1
			add r13, 1
			jmp .lp
		.one_esc:
			lea r14, [rbx + 2]
			cmp r14, r12
			ja .no
			cmp byte [rbx + 1], 'u'
			jne .dec_piece
			lea r14, [rbx + 6]
			cmp r14, r12
			ja .no
			// Peek if high surrogate (D800..DBFF) -> include trailing 6-byte low surrogate
			lea rdi, [rbx + 2]
			mov rsi, r12
			call _sysv_scan_hex4
			test rax, rax
			jz .no
			and edx, 0xfc00
			cmp edx, 0xd800
			jne .dec_piece
			lea r14, [rbx + 12]
			cmp r14, r12
			ja .no
		.dec_piece:
			mov rdi, rbx
			mov rsi, r14
			lea rdx, [rsp + frame.u8tmp]
			mov ecx, 4
			call _sysv_unescape_span
			cmp rax, 1
			jl .no
			mov r9, rax                 // 1..4 decoded UTF-8 bytes
			xor r8, r8
		.cmp_dec:
			cmp r8, r9
			jae .piece_ok
			movzx eax, byte [rsp + frame.u8tmp + r8]
			test eax, eax
			jz .no                      // embedded NUL cannot match a NUL-terminated cstr
			movzx edx, byte [r13]
			cmp eax, edx
			jne .no
			add r13, 1
			add r8, 1
			jmp .cmp_dec
		.piece_ok:
			mov rbx, r14
			jmp .lp
		.at_end:
			cmp byte [r13], 0
			jne .no
			mov eax, 1
			jmp .done
		.no:
			xor eax, eax
		.done:
		end
		ret

		// ---- Streaming Cursor Value Readers ----

		// read_bool(rdi=cur, rsi=end) -> rax=next (0 on fail), rdx=0 or 1
		if_abi win64_x64
		_sysv_read_bool:
		else
		read_bool:
		end
		mov rax, rdi
	.ws:
		cmp rax, rsi
		jae .fail
		movzx ecx, byte [rax]
		cmp ecx, 0x20
		je .wsa
		cmp ecx, 0x09
		je .wsa
		cmp ecx, 0x0a
		je .wsa
		cmp ecx, 0x0d
		jne .chk
	.wsa:
		add rax, 1
		jmp .ws
	.chk:
		mov r8, rsi
		sub r8, rax
		cmp ecx, 't'
		jne .chk_f
		cmp r8, 4
		jb .fail
		cmp dword [rax], 0x65757274     // "true"
		jne .fail
		add rax, 4
		mov edx, 1
		ret
	.chk_f:
		cmp ecx, 'f'
		jne .fail
		cmp r8, 5
		jb .fail
		cmp dword [rax], 0x736c6166     // "fals"
		jne .fail
		cmp byte [rax + 4], 'e'
		jne .fail
		add rax, 5
		xor edx, edx
		ret
	.fail:
		xor eax, eax
		xor edx, edx
		ret

		// read_u32(rdi=cur, rsi=end) -> rax=next (0 on fail), rdx=u32_val
		// Strictly rejects negative, leading-zero, fractional, or exponent tokens.
		if_abi win64_x64
		_sysv_read_u32:
		else
		read_u32:
		end
		frame save rbx, r12, r13, align 16
			mov r12, rsi                // end
			call _prs_skip_ws
			mov rbx, rax                // num_start
			mov rdi, rbx
			mov rsi, r12
			call _sysv_scan_number
			test rax, rax
			jz .fail
			mov r13, rax                // num_end
			mov rdi, rbx
			mov rsi, r13
			call _prs_scan_u32
			cmp rax, r13
			jne .fail
			jmp .done
		.fail:
			xor eax, eax
			xor edx, edx
		.done:
		end
		ret

		// read_i64(rdi=cur, rsi=end) -> rax=next (0 on fail), rdx=i64_val
		// Strictly validates RFC 8259 integer token (no '+', no leading zero, no frac/exp).
		if_abi win64_x64
		_sysv_read_i64:
		else
		read_i64:
		end
		frame save rbx, r12, r13, align 16
			mov r12, rsi                // end
			call _prs_skip_ws
			mov rbx, rax                // num_start
			mov rdi, rbx
			mov rsi, r12
			call _sysv_scan_number
			test rax, rax
			jz .fail
			mov r13, rax                // num_end
			mov rdi, rbx
			mov rsi, r13
			call _prs_scan_i64
			cmp rax, r13
			jne .fail
			jmp .done
		.fail:
			xor eax, eax
			xor edx, edx
		.done:
		end
		ret

		// ---- Streaming Cursor Container Helpers (Zero-Memory RFC 8259 Iteration) ----

		// object_begin(rdi=cur, rsi=end) -> rax=next (0 on fail), rdx=is_empty (1 if '{}' closed, 0 if keys follow)
		if_abi win64_x64
		_sysv_object_begin:
		else
		object_begin:
		end
		frame save rbx, align 16
			mov rbx, rsi
			call _prs_skip_ws
			cmp rax, rbx
			jae .fail
			cmp byte [rax], '{'
			jne .fail
			lea rdi, [rax + 1]
			call _prs_skip_ws
			cmp rax, rbx
			jae .fail
			cmp byte [rax], '}'
			jne .nonempty
			add rax, 1
			mov edx, 1
			jmp .done
		.nonempty:
			xor edx, edx
			jmp .done
		.fail:
			xor eax, eax
			xor edx, edx
		.done:
		end
		ret

		// object_key(rdi=cur, rsi=end) -> rax=val_cur (0 on fail), rdx=k_start, rcx=k_end, r8=k_has_esc (0|1)
		if_abi win64_x64
		_sysv_object_key:
		else
		object_key:
		end
		frame save rbx, rbp, r12, r13, r14, align 16
			mov rbx, rsi                // end
			call _prs_skip_ws
			mov r12, rax                // opening '"' ptr
			mov rdi, r12
			mov rsi, rbx
			call _sysv_scan_string
			test rax, rax
			jz .fail
			lea r13, [r12 + 1]          // k_start
			mov r14, rdx                // k_end
			mov ebp, ecx
			shr ebp, 1
			and ebp, 1                  // k_has_esc (0 or 1)
			mov rdi, rax
			mov rsi, rbx
			call _prs_skip_ws
			cmp rax, rbx
			jae .fail
			cmp byte [rax], ':'
			jne .fail
			lea rdi, [rax + 1]
			mov rsi, rbx
			call _prs_skip_ws
			mov rdx, r13
			mov rcx, r14
			mov r8, rbp
			jmp .done
		.fail:
			xor eax, eax
			xor edx, edx
			xor ecx, ecx
			xor r8d, r8d
		.done:
		end
		ret

		// object_step(rdi=cur, rsi=end) -> rax=next (0 on fail), rdx=more (1 if ',', 0 if '}' closed)
		if_abi win64_x64
		_sysv_object_step:
		else
		object_step:
		end
		frame save rbx, align 16
			mov rbx, rsi
			call _prs_skip_ws
			cmp rax, rbx
			jae .fail
			movzx ecx, byte [rax]
			cmp ecx, ','
			jne .chk_end
			add rax, 1
			mov edx, 1
			jmp .done
		.chk_end:
			cmp ecx, '}'
			jne .fail
			add rax, 1
			xor edx, edx
			jmp .done
		.fail:
			xor eax, eax
			xor edx, edx
		.done:
		end
		ret

		// array_begin(rdi=cur, rsi=end) -> rax=next (0 on fail), rdx=is_empty (1 if '[]' closed, 0 if elems follow)
		if_abi win64_x64
		_sysv_array_begin:
		else
		array_begin:
		end
		frame save rbx, align 16
			mov rbx, rsi
			call _prs_skip_ws
			cmp rax, rbx
			jae .fail
			cmp byte [rax], '['
			jne .fail
			lea rdi, [rax + 1]
			call _prs_skip_ws
			cmp rax, rbx
			jae .fail
			cmp byte [rax], ']'
			jne .nonempty
			add rax, 1
			mov edx, 1
			jmp .done
		.nonempty:
			xor edx, edx
			jmp .done
		.fail:
			xor eax, eax
			xor edx, edx
		.done:
		end
		ret

		// array_step(rdi=cur, rsi=end) -> rax=next (0 on fail), rdx=more (1 if ',', 0 if ']' closed)
		if_abi win64_x64
		_sysv_array_step:
		else
		array_step:
		end
		frame save rbx, align 16
			mov rbx, rsi
			call _prs_skip_ws
			cmp rax, rbx
			jae .fail
			movzx ecx, byte [rax]
			cmp ecx, ','
			jne .chk_end
			add rax, 1
			mov edx, 1
			jmp .done
		.chk_end:
			cmp ecx, ']'
			jne .fail
			add rax, 1
			xor edx, edx
			jmp .done
		.fail:
			xor eax, eax
			xor edx, edx
		.done:
		end
		ret

		// parse(rdi=src, rsi=len, rdx=JsonToken* toks, rcx=cap, r8=JsonDoc* out) -> rax=1 ok / 0 fail
		// Iterative RFC 8259 flat DOM parser with O(1) next_sibling links (matches AArch64 ABI).
		if_abi win64_x64
		_sysv_parse:
		else
		parse:
		end
		frame save rbx, rbp, r12, r13, r14, locals(doc: u64, src: u64, end_p: u64, toks: u64, cap: u32, cnt: u32, depth: u32, pad0: u32, p_idx: i32[64], last_c: i32[64], kind_s: u8[64]), align 16
			test rdi, rdi
			jz .fail
			test rsi, rsi
			jz .fail
			test rdx, rdx
			jz .fail
			test rcx, rcx
			jz .fail
			test r8, r8
			jz .fail
			mov eax, 0xffffffff
			cmp rsi, rax
			ja .fail                    // reject len > 4 GiB (u32 span offsets)
			mov eax, 0x7fffffff
			cmp rcx, rax
			ja .fail                    // reject cap > INT32_MAX (i32 sibling/parent indices)
			mov [rsp + frame.doc], r8
			mov [rsp + frame.src], rdi
			lea rax, [rdi + rsi]
			cmp rax, rdi
			jb .fail                    // VA-wrap check
			mov [rsp + frame.end_p], rax
			mov [rsp + frame.toks], rdx
			mov [rsp + frame.cap], ecx
			mov dword [rsp + frame.cnt], 0
			mov dword [rsp + frame.depth], 0
			mov [r8 + JsonDoc.src], rdi
			mov [r8 + JsonDoc.len], rsi
			mov [r8 + JsonDoc.tokens], rdx
			mov dword [r8 + JsonDoc.count], 0
			mov [r8 + JsonDoc.cap], ecx

			mov rbx, rdi                // cur
			mov r12, rax                // end
			mov r13, rdx                // toks base

		.parse_val:
			mov rdi, rbx
			mov rsi, r12
			call _prs_skip_ws
			mov rbx, rax
			cmp rbx, r12
			jae .fail

			// Allocate next JsonToken index in r14d, pointer in rbp
			mov r14d, [rsp + frame.cnt]
			cmp r14d, [rsp + frame.cap]
			jae .fail
			imul eax, r14d, JsonToken.SIZE
			lea rbp, [r13 + rax]
			add dword [rsp + frame.cnt], 1

			// Default fields: parent = top of stack (or -1), size = 0, next_sibling = -1
			mov byte [rbp + JsonToken.flags], 0
			mov word [rbp + JsonToken.pad0], 0
			mov dword [rbp + JsonToken.size], 0
			mov dword [rbp + JsonToken.next_sibling], -1
			mov ecx, [rsp + frame.depth]
			test ecx, ecx
			jz .root_p
			sub ecx, 1
			mov eax, [rsp + frame.p_idx + rcx * 4]
			mov [rbp + JsonToken.parent], eax
			// Link into parent if array (kind_s == 0); object values are implicitly key_idx + 1!
			cmp byte [rsp + frame.kind_s + rcx], 0
			jne .set_start
			// Array element: increment parent.size & link previous sibling -> r14d
			imul edx, eax, JsonToken.SIZE
			add dword [r13 + rdx + JsonToken.size], 1
			mov edx, [rsp + frame.last_c + rcx * 4]
			test edx, edx
			jl .arr_first
			imul edx, edx, JsonToken.SIZE
			mov [r13 + rdx + JsonToken.next_sibling], r14d
		.arr_first:
			mov [rsp + frame.last_c + rcx * 4], r14d
			jmp .set_start
		.root_p:
			mov dword [rbp + JsonToken.parent], -1

		.set_start:
			mov rax, rbx
			sub rax, [rsp + frame.src]
			mov [rbp + JsonToken.start], eax

			movzx eax, byte [rbx]
			cmp eax, '{'
			je .do_obj
			cmp eax, '['
			je .do_arr
			cmp eax, '"'
			je .do_str
			cmp eax, 't'
			je .do_true
			cmp eax, 'f'
			je .do_false
			cmp eax, 'n'
			je .do_null

			// Number
			mov byte [rbp + JsonToken.kind], JSON_NUMBER
			mov rdi, rbx
			mov rsi, r12
			call _sysv_scan_number
			test rax, rax
			jz .fail
			mov rbx, rax
			sub rax, [rsp + frame.src]
			mov [rbp + JsonToken.end_off], eax
			jmp .after_val

		.do_str:
			mov byte [rbp + JsonToken.kind], JSON_STRING
			mov rdi, rbx
			mov rsi, r12
			call _sysv_scan_string
			test rax, rax
			jz .fail
			mov rbx, rax
			mov [rbp + JsonToken.flags], cl
			add dword [rbp + JsonToken.start], 1 // content starts after '"'
			sub rdx, [rsp + frame.src]
			mov [rbp + JsonToken.end_off], edx
			jmp .after_val

		.do_true:
			lea rax, [rbx + 4]
			cmp rax, r12
			ja .fail
			cmp dword [rbx], 0x65757274
			jne .fail
			mov byte [rbp + JsonToken.kind], JSON_BOOL
			mov rbx, rax
			sub rax, [rsp + frame.src]
			mov [rbp + JsonToken.end_off], eax
			jmp .after_val

		.do_false:
			lea rax, [rbx + 5]
			cmp rax, r12
			ja .fail
			cmp dword [rbx], 0x736c6166
			jne .fail
			cmp byte [rbx + 4], 'e'
			jne .fail
			mov byte [rbp + JsonToken.kind], JSON_BOOL
			mov rbx, rax
			sub rax, [rsp + frame.src]
			mov [rbp + JsonToken.end_off], eax
			jmp .after_val

		.do_null:
			lea rax, [rbx + 4]
			cmp rax, r12
			ja .fail
			cmp dword [rbx], 0x6c6c756e
			jne .fail
			mov byte [rbp + JsonToken.kind], JSON_NULL
			mov rbx, rax
			sub rax, [rsp + frame.src]
			mov [rbp + JsonToken.end_off], eax
			jmp .after_val

		.do_arr:
			mov byte [rbp + JsonToken.kind], JSON_ARRAY
			add rbx, 1
			mov rdi, rbx
			mov rsi, r12
			call _prs_skip_ws
			mov rbx, rax
			cmp rbx, r12
			jae .fail
			cmp byte [rbx], ']'
			jne .push_arr
			add rbx, 1
			mov rax, rbx
			sub rax, [rsp + frame.src]
			mov [rbp + JsonToken.end_off], eax
			jmp .after_val
		.push_arr:
			mov ecx, [rsp + frame.depth]
			cmp ecx, JSON_MAX_DEPTH
			jae .fail
			mov [rsp + frame.p_idx + rcx * 4], r14d
			mov dword [rsp + frame.last_c + rcx * 4], -1
			mov byte [rsp + frame.kind_s + rcx], 0
			add ecx, 1
			mov [rsp + frame.depth], ecx
			jmp .parse_val

		.do_obj:
			mov byte [rbp + JsonToken.kind], JSON_OBJECT
			add rbx, 1
			mov rdi, rbx
			mov rsi, r12
			call _prs_skip_ws
			mov rbx, rax
			cmp rbx, r12
			jae .fail
			cmp byte [rbx], '}'
			jne .push_obj
			add rbx, 1
			mov rax, rbx
			sub rax, [rsp + frame.src]
			mov [rbp + JsonToken.end_off], eax
			jmp .after_val
		.push_obj:
			mov ecx, [rsp + frame.depth]
			cmp ecx, JSON_MAX_DEPTH
			jae .fail
			mov [rsp + frame.p_idx + rcx * 4], r14d
			mov dword [rsp + frame.last_c + rcx * 4], -1
			mov byte [rsp + frame.kind_s + rcx], 1
			add ecx, 1
			mov [rsp + frame.depth], ecx

		.parse_key:
			mov rdi, rbx
			mov rsi, r12
			call _prs_skip_ws
			mov rbx, rax
			mov r14d, [rsp + frame.cnt]
			cmp r14d, [rsp + frame.cap]
			jae .fail
			imul eax, r14d, JsonToken.SIZE
			lea rbp, [r13 + rax]
			add dword [rsp + frame.cnt], 1

			mov rdi, rbx
			mov rsi, r12
			call _sysv_scan_string
			test rax, rax
			jz .fail
			mov byte [rbp + JsonToken.kind], JSON_STRING
			or ecx, JSON_FLAG_KEY
			mov [rbp + JsonToken.flags], cl
			mov word [rbp + JsonToken.pad0], 0
			mov dword [rbp + JsonToken.size], 0
			mov dword [rbp + JsonToken.next_sibling], -1
			lea r8, [rbx + 1]
			sub r8, [rsp + frame.src]
			mov [rbp + JsonToken.start], r8d
			sub rdx, [rsp + frame.src]
			mov [rbp + JsonToken.end_off], edx
			mov rbx, rax

			// Link key into parent object
			mov ecx, [rsp + frame.depth]
			sub ecx, 1
			mov eax, [rsp + frame.p_idx + rcx * 4]
			mov [rbp + JsonToken.parent], eax
			imul edx, eax, JsonToken.SIZE
			add dword [r13 + rdx + JsonToken.size], 1
			mov edx, [rsp + frame.last_c + rcx * 4]
			cmp edx, 0
			jl .key_first
			imul edx, edx, JsonToken.SIZE
			mov [r13 + rdx + JsonToken.next_sibling], r14d
		.key_first:
			mov [rsp + frame.last_c + rcx * 4], r14d

			// Expect ':' then parse value
			mov rdi, rbx
			mov rsi, r12
			call _prs_skip_ws
			mov rbx, rax
			cmp rbx, r12
			jae .fail
			cmp byte [rbx], ':'
			jne .fail
			add rbx, 1
			jmp .parse_val

		.after_val:
			mov ecx, [rsp + frame.depth]
			test ecx, ecx
			jz .finish
			mov rdi, rbx
			mov rsi, r12
			call _prs_skip_ws
			mov rbx, rax
			cmp rbx, r12
			jae .fail
			mov ecx, [rsp + frame.depth]
			sub ecx, 1
			movzx eax, byte [rbx]
			cmp byte [rsp + frame.kind_s + rcx], 0
			jne .in_obj
			cmp eax, ','
			jne .arr_end
			add rbx, 1
			jmp .parse_val
		.arr_end:
			cmp eax, ']'
			jne .fail
			add rbx, 1
			mov eax, [rsp + frame.p_idx + rcx * 4]
			imul eax, eax, JsonToken.SIZE
			mov rdx, rbx
			sub rdx, [rsp + frame.src]
			mov [r13 + rax + JsonToken.end_off], edx
			mov [rsp + frame.depth], ecx
			jmp .after_val
		.in_obj:
			cmp eax, ','
			jne .obj_end
			add rbx, 1
			jmp .parse_key
		.obj_end:
			cmp eax, '}'
			jne .fail
			add rbx, 1
			mov eax, [rsp + frame.p_idx + rcx * 4]
			imul eax, eax, JsonToken.SIZE
			mov rdx, rbx
			sub rdx, [rsp + frame.src]
			mov [r13 + rax + JsonToken.end_off], edx
			mov [rsp + frame.depth], ecx
			jmp .after_val

		.finish:
			mov rdi, rbx
			mov rsi, r12
			call _prs_skip_ws
			cmp rax, r12
			jne .fail
			mov eax, [rsp + frame.cnt]
			mov rdi, [rsp + frame.doc]
			mov [rdi + JsonDoc.count], eax
			mov eax, 1
			jmp .done
		.fail:
			xor eax, eax
		.done:
		end
		ret

		// first_child(rdi=JsonDoc*, esi=tok_idx) -> rax=child_idx (sign-extended i64) or -1
		if_abi win64_x64
		_sysv_first_child:
		else
		first_child:
		end
		test rdi, rdi
		jz .none
		cmp esi, [rdi + JsonDoc.count]
		jae .none
		mov r8, [rdi + JsonDoc.tokens]
		mov eax, esi
		imul rax, rax, JsonToken.SIZE
		cmp byte [r8 + rax + JsonToken.kind], JSON_ARRAY
		jb .none
		cmp dword [r8 + rax + JsonToken.size], 0
		je .none
		lea ecx, [esi + 1]
		movsxd rax, ecx
		ret
	.none:
		mov rax, -1
		ret

		// next(rdi=JsonDoc*, esi=tok_idx) -> rax=next_sibling (sign-extended i64) or -1
		if_abi win64_x64
		_sysv_next:
		else
		next:
		end
		test rdi, rdi
		jz .none
		cmp esi, [rdi + JsonDoc.count]
		jae .none
		mov r8, [rdi + JsonDoc.tokens]
		mov eax, esi
		imul rax, rax, JsonToken.SIZE
		movsxd rax, dword [r8 + rax + JsonToken.next_sibling]
		ret
	.none:
		mov rax, -1
		ret

		// token_equals(rdi=JsonDoc*, esi=tok_idx, rdx=cstr) -> rax=1 if equal, else 0
		if_abi win64_x64
		_sysv_token_equals:
		else
		token_equals:
		end
		frame align 16
			test rdi, rdi
			jz .no
			test rdx, rdx
			jz .no
			cmp esi, [rdi + JsonDoc.count]
			jae .no
			mov r8, [rdi + JsonDoc.tokens]
			mov eax, esi
			imul rax, rax, JsonToken.SIZE
			add r8, rax
			cmp byte [r8 + JsonToken.kind], JSON_STRING
			jne .no
			mov r9, [rdi + JsonDoc.src]
			mov ecx, [r8 + JsonToken.start]
			mov r10d, [r8 + JsonToken.end_off]
			movzx r11d, byte [r8 + JsonToken.flags]
			shr r11d, 1
			and r11d, 1                 // has_esc
			mov r8, rdx                 // save cstr*
			lea rdi, [r9 + rcx]         // start
			lea rsi, [r9 + r10]         // end
			mov rdx, r11                // has_esc
			mov rcx, r8                 // cstr*
			call _sysv_string_equals_cstr
			jmp .done
		.no:
			xor eax, eax
		.done:
		end
		ret

		// object_get(rdi=JsonDoc*, esi=obj_idx, rdx=key_cstr) -> rax=val_tok_idx or -1
		if_abi win64_x64
		_sysv_object_get:
		else
		object_get:
		end
		frame save rbx, r12, r13, r14, align 16
			test rdi, rdi
			jz .not_found
			test rdx, rdx
			jz .not_found
			cmp esi, [rdi + JsonDoc.count]
			jae .not_found
			mov rbx, rdi
			mov r12, rdx
			mov r13, [rbx + JsonDoc.tokens]
			mov eax, esi
			imul rax, rax, JsonToken.SIZE
			cmp byte [r13 + rax + JsonToken.kind], JSON_OBJECT
			jne .not_found
			cmp dword [r13 + rax + JsonToken.size], 0
			je .not_found
			lea r14d, [esi + 1]         // first key token
		.lp:
			cmp r14d, 0
			jl .not_found
			mov rdi, rbx
			mov esi, r14d
			mov rdx, r12
			call _sysv_token_equals
			test eax, eax
			jnz .found
			mov eax, r14d
			imul rax, rax, JsonToken.SIZE
			mov r14d, [r13 + rax + JsonToken.next_sibling]
			jmp .lp
		.found:
			lea eax, [r14d + 1]         // value is always key_idx + 1!
			movsxd rax, eax
			jmp .done
		.not_found:
			mov rax, -1
		.done:
		end
		ret

		// array_get(rdi=JsonDoc*, esi=arr_idx, edx=elem_i) -> rax=elem_tok_idx or -1
		if_abi win64_x64
		_sysv_array_get:
		else
		array_get:
		end
		test rdi, rdi
		jz .no
		cmp esi, [rdi + JsonDoc.count]
		jae .no
		mov r8, [rdi + JsonDoc.tokens]
		mov eax, esi
		imul rax, rax, JsonToken.SIZE
		cmp byte [r8 + rax + JsonToken.kind], JSON_ARRAY
		jne .no
		cmp edx, [r8 + rax + JsonToken.size]
		jae .no
		lea ecx, [esi + 1]
	.lp:
		test edx, edx
		jz .hit
		mov eax, ecx
		imul rax, rax, JsonToken.SIZE
		mov ecx, [r8 + rax + JsonToken.next_sibling]
		cmp ecx, 0
		jl .no
		sub edx, 1
		jmp .lp
	.hit:
		movsxd rax, ecx
		ret
	.no:
		mov rax, -1
		ret

		// unescape(rdi=JsonDoc*, esi=tok_idx, rdx=dst, rcx=cap) -> rax=decoded_len (-1 on err)
		if_abi win64_x64
		_sysv_unescape:
		else
		unescape:
		end
		frame align 16
			cmp esi, [rdi + JsonDoc.count]
			jae .bad
			mov r8, [rdi + JsonDoc.tokens]
			imul eax, esi, JsonToken.SIZE
			cmp byte [r8 + rax + JsonToken.kind], JSON_STRING
			jne .bad
			mov r9, [rdi + JsonDoc.src]
			mov r10d, [r8 + rax + JsonToken.start]
			mov r11d, [r8 + rax + JsonToken.end_off]
			lea rdi, [r9 + r10]
			lea rsi, [r9 + r11]
			call _sysv_unescape_span
			jmp .done
		.bad:
			mov rax, -1
		.done:
		end
		ret

		// as_bool(rdi=JsonDoc*, esi=tok_idx) -> rax=1 ok / 0 fail, rdx=0/1 bool val
		if_abi win64_x64
		_sysv_as_bool:
		else
		as_bool:
		end
		cmp esi, [rdi + JsonDoc.count]
		jae .no
		mov r8, [rdi + JsonDoc.tokens]
		imul eax, esi, JsonToken.SIZE
		cmp byte [r8 + rax + JsonToken.kind], JSON_BOOL
		jne .no
		mov ecx, [r8 + rax + JsonToken.start]
		mov r8, [rdi + JsonDoc.src]
		xor edx, edx
		cmp byte [r8 + rcx], 't'
		sete dl
		mov eax, 1
		ret
	.no:
		xor eax, eax
		xor edx, edx
		ret

		// as_u32(rdi=JsonDoc*, esi=tok_idx) -> rax=1 ok / 0 fail, rdx=u32_val
		if_abi win64_x64
		_sysv_as_u32:
		else
		as_u32:
		end
		frame save rbx, align 16
			cmp esi, [rdi + JsonDoc.count]
			jae .no
			mov r8, [rdi + JsonDoc.tokens]
			imul eax, esi, JsonToken.SIZE
			cmp byte [r8 + rax + JsonToken.kind], JSON_NUMBER
			jne .no
			mov r9, [rdi + JsonDoc.src]
			mov ecx, [r8 + rax + JsonToken.start]
			mov r8d, [r8 + rax + JsonToken.end_off]
			lea rdi, [r9 + rcx]
			lea rbx, [r9 + r8]
			mov rsi, rbx
			call _prs_scan_u32
			cmp rax, rbx
			jne .no
			mov eax, 1
			jmp .done
		.no:
			xor eax, eax
			xor edx, edx
		.done:
		end
		ret

		// as_i64(rdi=JsonDoc*, esi=tok_idx) -> rax=1 ok / 0 fail, rdx=i64_val
		if_abi win64_x64
		_sysv_as_i64:
		else
		as_i64:
		end
		frame save rbx, align 16
			cmp esi, [rdi + JsonDoc.count]
			jae .no
			mov r8, [rdi + JsonDoc.tokens]
			imul eax, esi, JsonToken.SIZE
			cmp byte [r8 + rax + JsonToken.kind], JSON_NUMBER
			jne .no
			mov r9, [rdi + JsonDoc.src]
			mov ecx, [r8 + rax + JsonToken.start]
			mov r8d, [r8 + rax + JsonToken.end_off]
			lea rdi, [r9 + rcx]
			lea rbx, [r9 + r8]
			mov rsi, rbx
			call _prs_scan_i64
			cmp rax, rbx
			jne .no
			mov eax, 1
			jmp .done
		.no:
			xor eax, eax
			xor edx, edx
		.done:
		end
		ret

		// ---- Overflow-Safe RFC 8259 JSON Writer (sticky err flag) ----

		// writer_init(rdi=JsonWriter*, rsi=buf, rdx=cap)
		if_abi win64_x64
		_sysv_writer_init:
		else
		writer_init:
		end
		mov [rdi + JsonWriter.buf], rsi
		mov qword [rdi + JsonWriter.len], 0
		mov [rdi + JsonWriter.cap], rdx
		mov dword [rdi + JsonWriter.err], 0
		mov dword [rdi + JsonWriter.pad0], 0
		ret

		// writer_raw(rdi=JsonWriter*, rsi=bytes, rdx=len) -> rax=1 ok / 0 overflow
		if_abi win64_x64
		_sysv_writer_raw:
		else
		writer_raw:
		end
		test rdi, rdi
		jz .fail
		cmp dword [rdi + JsonWriter.err], 0
		jne .fail
		mov r8, [rdi + JsonWriter.len]
		mov r9, [rdi + JsonWriter.cap]
		cmp r8, r9
		ja .ovf
		sub r9, r8
		cmp rdx, r9
		ja .ovf
		test rdx, rdx
		jz .ok_zero
		test rsi, rsi
		jz .ovf
		mov r10, [rdi + JsonWriter.buf]
		test r10, r10
		jz .ovf
		add r10, r8
		xor ecx, ecx
	.cp:
		cmp rcx, rdx
		jae .ok
		mov al, [rsi + rcx]
		mov [r10 + rcx], al
		add rcx, 1
		jmp .cp
	.ok:
		add r8, rdx
		mov [rdi + JsonWriter.len], r8
	.ok_zero:
		mov eax, 1
		ret
	.ovf:
		mov dword [rdi + JsonWriter.err], 1
	.fail:
		xor eax, eax
		ret

		// writer_string(rdi=JsonWriter*, rsi=utf8_bytes, rdx=len) -> rax=1 ok / 0 overflow
		// Emits quoted & RFC 8259 escaped JSON string atomically (rolls back on overflow).
		if_abi win64_x64
		_sysv_writer_string:
		else
		writer_string:
		end
		frame save rbx, r12, r13, align 16
			cmp dword [rdi + JsonWriter.err], 0
			jne .fail
			mov rbx, [rdi + JsonWriter.len]     // save for atomic rollback
			mov r8, rbx
			mov r9, [rdi + JsonWriter.cap]
			mov r10, [rdi + JsonWriter.buf]
			test r10, r10
			jz .ovf
			// Structural comma/indent prefix when depth > 0 and after_key == 0
			mov eax, [rdi + JsonWriter.pad0]
			mov ecx, eax
			and ecx, 0x3f
			jz .no_pre
			test eax, 0x80
			jnz .no_pre
			test eax, 0x40
			jz .pre_ind
			cmp r8, r9
			jae .ovf
			mov byte [r10 + r8], ','
			add r8, 1
		.pre_ind:
			mov r11d, eax
			shr r11d, 8
			and r11d, 0xf
			jz .no_pre
			cmp r8, r9
			jae .ovf
			mov byte [r10 + r8], 10
			add r8, 1
			imul r11d, ecx
		.pre_sp:
			test r11d, r11d
			jz .no_pre
			cmp r8, r9
			jae .ovf
			mov byte [r10 + r8], ' '
			add r8, 1
			sub r11d, 1
			jmp .pre_sp
		.no_pre:
			cmp r8, r9
			jae .ovf
			mov byte [r10 + r8], '"'
			add r8, 1
			xor r11, r11
		.lp:
			cmp r11, rdx
			jae .close_q
			movzx eax, byte [rsi + r11]
			cmp eax, '"'
			je .esc_ch
			cmp eax, 0x5c
			je .esc_ch
			cmp eax, 10
			jne .c_r
			mov eax, 'n'
			jmp .esc_ch
		.c_r:
			cmp eax, 13
			jne .c_t
			mov eax, 'r'
			jmp .esc_ch
		.c_t:
			cmp eax, 9
			jne .c_ctrl
			mov eax, 't'
			jmp .esc_ch
		.c_ctrl:
			cmp eax, 0x20
			jb .esc_u
			cmp r8, r9
			jae .ovf
			mov [r10 + r8], al
			add r8, 1
			jmp .nx
		.esc_ch:
			lea r12, [r8 + 2]
			cmp r12, r9
			ja .ovf
			mov byte [r10 + r8], 0x5c
			mov [r10 + r8 + 1], al
			mov r8, r12
			jmp .nx
		.esc_u:
			lea r12, [r8 + 6]
			cmp r12, r9
			ja .ovf
			mov dword [r10 + r8], 0x3030755c    // "\u00"
			lea r13, [rel json_hex_lo]
			mov ecx, eax
			shr ecx, 4
			mov cl, [r13 + rcx]
			mov [r10 + r8 + 4], cl
			and eax, 15
			mov al, [r13 + rax]
			mov [r10 + r8 + 5], al
			mov r8, r12
		.nx:
			add r11, 1
			jmp .lp
		.close_q:
			cmp r8, r9
			jae .ovf
			mov byte [r10 + r8], '"'
			add r8, 1
			mov [rdi + JsonWriter.len], r8
			mov eax, [rdi + JsonWriter.pad0]
			test eax, 0x3f
			jz .ret_ok
			and eax, 0xffffff7f
			or eax, 0x40
			mov [rdi + JsonWriter.pad0], eax
		.ret_ok:
			mov eax, 1
			jmp .done
		.ovf:
			mov [rdi + JsonWriter.len], rbx
			mov dword [rdi + JsonWriter.err], 1
		.fail:
			xor eax, eax
		.done:
		end
		ret

		// writer_u64(rdi=JsonWriter*, rsi=val) -> rax=1/0
		if_abi win64_x64
		_sysv_writer_u64:
		else
		writer_u64:
		end
		frame save rbx, locals(tmp: u8[24]), align 16
			mov rbx, rdi
			lea r9, [rsp + frame.tmp + 24]
			mov rax, rsi
			mov r10d, 10
			test rax, rax
			jnz .lp
			sub r9, 1
			mov byte [r9], '0'
			jmp .emit
		.lp:
			xor edx, edx
			div r10
			add dl, '0'
			sub r9, 1
			mov [r9], dl
			test rax, rax
			jnz .lp
		.emit:
			lea rdx, [rsp + frame.tmp + 24]
			sub rdx, r9
			mov rsi, r9
			test rbx, rbx
			jz .call_raw
			cmp dword [rbx + JsonWriter.err], 0
			jne .call_raw
			mov eax, [rbx + JsonWriter.pad0]
			mov ecx, eax
			and ecx, 0x3f
			jz .call_raw
			test eax, 0x80
			jnz .after_k
			mov r8, [rbx + JsonWriter.len]
			mov r9, [rbx + JsonWriter.cap]
			mov r10, [rbx + JsonWriter.buf]
			test r10, r10
			jz .ovf
			cmp r8, r9
			ja .ovf
			xor r11d, r11d
			test eax, 0x40
			jz .u_ci
			add r11, 1
		.u_ci:
			mov edi, eax
			shr edi, 8
			and edi, 0xf
			jz .u_chk
			imul edi, ecx
			add r11, 1
			add r11, rdi
		.u_chk:
			sub r9, r8
			add r11, rdx
			cmp r11, r9
			ja .ovf
			test eax, 0x40
			jz .u_wi
			mov byte [r10 + r8], ','
			add r8, 1
		.u_wi:
			mov edi, eax
			shr edi, 8
			and edi, 0xf
			jz .u_wlen
			mov byte [r10 + r8], 10
			add r8, 1
			imul edi, ecx
		.u_sp:
			test edi, edi
			jz .u_wlen
			mov byte [r10 + r8], ' '
			add r8, 1
			sub edi, 1
			jmp .u_sp
		.u_wlen:
			mov [rbx + JsonWriter.len], r8
		.after_k:
			mov rdi, rbx
			call _sysv_writer_raw
			test eax, eax
			jz .done
			mov ecx, [rbx + JsonWriter.pad0]
			and ecx, 0xffffff7f
			or ecx, 0x40
			mov [rbx + JsonWriter.pad0], ecx
			jmp .done
		.ovf:
			mov dword [rbx + JsonWriter.err], 1
			xor eax, eax
			jmp .done
		.call_raw:
			mov rdi, rbx
			call _sysv_writer_raw
		.done:
		end
		ret

		// writer_i64(rdi=JsonWriter*, rsi=val) -> rax=1/0 (atomic single-buffer write)
		if_abi win64_x64
		_sysv_writer_i64:
		else
		writer_i64:
		end
		frame save rbx, locals(tmp: u8[32]), align 16
			mov rbx, rdi
			lea r9, [rsp + frame.tmp + 32]
			mov rax, rsi
			xor r11d, r11d              // is_neg
			test rax, rax
			jns .gen
			mov r11d, 1
			neg rax                     // unsigned magnitude handles INT64_MIN (0x8000...0)
		.gen:
			mov r10d, 10
			test rax, rax
			jnz .lp
			sub r9, 1
			mov byte [r9], '0'
			jmp .sign
		.lp:
			xor edx, edx
			div r10
			add dl, '0'
			sub r9, 1
			mov [r9], dl
			test rax, rax
			jnz .lp
		.sign:
			test r11d, r11d
			jz .emit
			sub r9, 1
			mov byte [r9], '-'
		.emit:
			lea rdx, [rsp + frame.tmp + 32]
			sub rdx, r9
			mov rsi, r9
			test rbx, rbx
			jz .call_raw
			cmp dword [rbx + JsonWriter.err], 0
			jne .call_raw
			mov eax, [rbx + JsonWriter.pad0]
			mov ecx, eax
			and ecx, 0x3f
			jz .call_raw
			test eax, 0x80
			jnz .after_k
			mov r8, [rbx + JsonWriter.len]
			mov r9, [rbx + JsonWriter.cap]
			mov r10, [rbx + JsonWriter.buf]
			test r10, r10
			jz .ovf
			cmp r8, r9
			ja .ovf
			xor r11d, r11d
			test eax, 0x40
			jz .i_ci
			add r11, 1
		.i_ci:
			mov edi, eax
			shr edi, 8
			and edi, 0xf
			jz .i_chk
			imul edi, ecx
			add r11, 1
			add r11, rdi
		.i_chk:
			sub r9, r8
			add r11, rdx
			cmp r11, r9
			ja .ovf
			test eax, 0x40
			jz .i_wi
			mov byte [r10 + r8], ','
			add r8, 1
		.i_wi:
			mov edi, eax
			shr edi, 8
			and edi, 0xf
			jz .i_wlen
			mov byte [r10 + r8], 10
			add r8, 1
			imul edi, ecx
		.i_sp:
			test edi, edi
			jz .i_wlen
			mov byte [r10 + r8], ' '
			add r8, 1
			sub edi, 1
			jmp .i_sp
		.i_wlen:
			mov [rbx + JsonWriter.len], r8
		.after_k:
			mov rdi, rbx
			call _sysv_writer_raw
			test eax, eax
			jz .done
			mov ecx, [rbx + JsonWriter.pad0]
			and ecx, 0xffffff7f
			or ecx, 0x40
			mov [rbx + JsonWriter.pad0], ecx
			jmp .done
		.ovf:
			mov dword [rbx + JsonWriter.err], 1
			xor eax, eax
			jmp .done
		.call_raw:
			mov rdi, rbx
			call _sysv_writer_raw
		.done:
		end
		ret

		// writer_bool(rdi=JsonWriter*, esi=val) -> rax=1/0
		if_abi win64_x64
		_sysv_writer_bool:
		else
		writer_bool:
		end
		frame save rbx, align 16
			mov rbx, rdi
			test esi, esi
			jz .fls
			lea rsi, [rel json_s_true]
			mov edx, 4
			jmp .emit
		.fls:
			lea rsi, [rel json_s_false]
			mov edx, 5
		.emit:
			test rbx, rbx
			jz .call_raw
			cmp dword [rbx + JsonWriter.err], 0
			jne .call_raw
			mov eax, [rbx + JsonWriter.pad0]
			mov ecx, eax
			and ecx, 0x3f
			jz .call_raw
			test eax, 0x80
			jnz .after_k
			mov r8, [rbx + JsonWriter.len]
			mov r9, [rbx + JsonWriter.cap]
			mov r10, [rbx + JsonWriter.buf]
			test r10, r10
			jz .ovf
			cmp r8, r9
			ja .ovf
			xor r11d, r11d
			test eax, 0x40
			jz .b_ci
			add r11, 1
		.b_ci:
			mov edi, eax
			shr edi, 8
			and edi, 0xf
			jz .b_chk
			imul edi, ecx
			add r11, 1
			add r11, rdi
		.b_chk:
			sub r9, r8
			add r11, rdx
			cmp r11, r9
			ja .ovf
			test eax, 0x40
			jz .b_wi
			mov byte [r10 + r8], ','
			add r8, 1
		.b_wi:
			mov edi, eax
			shr edi, 8
			and edi, 0xf
			jz .b_wlen
			mov byte [r10 + r8], 10
			add r8, 1
			imul edi, ecx
		.b_sp:
			test edi, edi
			jz .b_wlen
			mov byte [r10 + r8], ' '
			add r8, 1
			sub edi, 1
			jmp .b_sp
		.b_wlen:
			mov [rbx + JsonWriter.len], r8
		.after_k:
			mov rdi, rbx
			call _sysv_writer_raw
			test eax, eax
			jz .done
			mov ecx, [rbx + JsonWriter.pad0]
			and ecx, 0xffffff7f
			or ecx, 0x40
			mov [rbx + JsonWriter.pad0], ecx
			jmp .done
		.ovf:
			mov dword [rbx + JsonWriter.err], 1
			xor eax, eax
			jmp .done
		.call_raw:
			mov rdi, rbx
			call _sysv_writer_raw
		.done:
		end
		ret

		// writer_null(rdi=JsonWriter*) -> rax=1/0
		if_abi win64_x64
		_sysv_writer_null:
		else
		writer_null:
		end
		frame save rbx, align 16
			mov rbx, rdi
			lea rsi, [rel json_s_null]
			mov edx, 4
			test rbx, rbx
			jz .call_raw
			cmp dword [rbx + JsonWriter.err], 0
			jne .call_raw
			mov eax, [rbx + JsonWriter.pad0]
			mov ecx, eax
			and ecx, 0x3f
			jz .call_raw
			test eax, 0x80
			jnz .after_k
			mov r8, [rbx + JsonWriter.len]
			mov r9, [rbx + JsonWriter.cap]
			mov r10, [rbx + JsonWriter.buf]
			test r10, r10
			jz .ovf
			cmp r8, r9
			ja .ovf
			xor r11d, r11d
			test eax, 0x40
			jz .n_ci
			add r11, 1
		.n_ci:
			mov edi, eax
			shr edi, 8
			and edi, 0xf
			jz .n_chk
			imul edi, ecx
			add r11, 1
			add r11, rdi
		.n_chk:
			sub r9, r8
			add r11, rdx
			cmp r11, r9
			ja .ovf
			test eax, 0x40
			jz .n_wi
			mov byte [r10 + r8], ','
			add r8, 1
		.n_wi:
			mov edi, eax
			shr edi, 8
			and edi, 0xf
			jz .n_wlen
			mov byte [r10 + r8], 10
			add r8, 1
			imul edi, ecx
		.n_sp:
			test edi, edi
			jz .n_wlen
			mov byte [r10 + r8], ' '
			add r8, 1
			sub edi, 1
			jmp .n_sp
		.n_wlen:
			mov [rbx + JsonWriter.len], r8
		.after_k:
			mov rdi, rbx
			call _sysv_writer_raw
			test eax, eax
			jz .done
			mov ecx, [rbx + JsonWriter.pad0]
			and ecx, 0xffffff7f
			or ecx, 0x40
			mov [rbx + JsonWriter.pad0], ecx
			jmp .done
		.ovf:
			mov dword [rbx + JsonWriter.err], 1
			xor eax, eax
			jmp .done
		.call_raw:
			mov rdi, rbx
			call _sysv_writer_raw
		.done:
		end
		ret

	json_hex_lo:  byte "0123456789abcdef" // advise:ignore prefix-stutter
	json_s_minus: byte "-"                // advise:ignore prefix-stutter
	json_s_true:  byte "true"             // advise:ignore prefix-stutter
	json_s_false: byte "false"            // advise:ignore prefix-stutter
	json_s_null:  byte "null"             // advise:ignore prefix-stutter

	end

	// ============================================================================
	// Region `text_fp` — IEEE-754 Float Readers & DOM Extractors (x86-64 SSE2)
	// ============================================================================

	region text_fp, exec, align=16

	if_abi win64_x64
		_prs_scan_f32:
			mov rcx, rdi
			mov rdx, rsi
			jmp prs.scan_f32

		_prs_scan_f64:
			mov rcx, rdi
			mov rdx, rsi
			jmp prs.scan_f64

		read_f32:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_read_f32
			end
			ret

		read_f64:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_read_f64
			end
			ret

		read_f32_array:
			mov r10, [rsp + 40]
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				mov rdx, r8
				mov rcx, r9
				mov r8, r10
				call _sysv_read_f32_array
			end
			ret

		as_f32:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_as_f32
			end
			ret

		as_f64:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_as_f64
			end
			ret

		as_f32_array:
			mov r10, [rsp + 40]
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				mov rdx, r8
				mov rcx, r9
				mov r8, r10
				call _sysv_as_f32_array
			end
			ret

		read_f64_bits:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_read_f64_bits
			end
			ret

		read_f32_bits:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_read_f32_bits
			end
			ret

		as_f64_bits:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_as_f64_bits
			end
			ret

		as_f32_bits:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_as_f32_bits
			end
			ret

		else
			alias _prs_scan_f32 = prs.scan_f32
			alias _prs_scan_f64 = prs.scan_f64
			alias _sysv_read_f32 = read_f32
			alias _sysv_read_f64 = read_f64
			alias _sysv_read_f32_array = read_f32_array
			alias _sysv_as_f32 = as_f32
			alias _sysv_as_f64 = as_f64
			alias _sysv_as_f32_array = as_f32_array
			if_abi none
			else
				alias _sysv_read_f64_bits = read_f64_bits
				alias _sysv_read_f32_bits = read_f32_bits
				alias _sysv_as_f64_bits = as_f64_bits
				alias _sysv_as_f32_bits = as_f32_bits
			end
	end


	// read_f32(rdi=cur, rsi=end) -> rax=next (0 on fail), xmm0=f32
	if_abi win64_x64
		_sysv_read_f32:
		else
		read_f32:
	end
	frame save rbx, r12, r13, align 16
		mov r12, rsi                // end
		call _prs_skip_ws
		mov rbx, rax                // num_start
		mov rdi, rbx
		mov rsi, r12
		call _sysv_scan_number
		test rax, rax
		jz .fail
		mov r13, rax                // num_end
		mov rdi, rbx
		mov rsi, r13
		call _prs_scan_f32
		cmp rax, r13
		jne .fail
		jmp .done
		.fail:
			xor eax, eax
			xorps xmm0, xmm0
		.done:
	end
		ret

	// read_f64(rdi=cur, rsi=end) -> rax=next (0 on fail), xmm0=f64
	if_abi win64_x64
		_sysv_read_f64:
		else
		read_f64:
	end
	frame save rbx, r12, r13, align 16
		mov r12, rsi                // end
		call _prs_skip_ws
		mov rbx, rax                // num_start
		mov rdi, rbx
		mov rsi, r12
		call _sysv_scan_number
		test rax, rax
		jz .fail
		mov r13, rax                // num_end
		mov rdi, rbx
		mov rsi, r13
		call _prs_scan_f64
		cmp rax, r13
		jne .fail
		jmp .done
		.fail:
			xor eax, eax
			xorpd xmm0, xmm0
		.done:
	end
		ret

	// read_f32_array(rdi=cur, rsi=end, rdx=dst_f32*, rcx=min_cnt, r8=max_cnt) -> rax=next (0 on fail), rdx=cnt
	if_abi win64_x64
		_sysv_read_f32_array:
		else
		read_f32_array:
	end
	frame save rbx, rbp, r12, r13, r14, locals(min_c: u64), align 16
		cmp rcx, r8
		ja .fail
		mov [rsp + frame.min_c], rcx
		mov rbx, rdi                // cur
		mov r12, rsi                // end
		mov r13, rdx                // dst_f32*
		mov r14, r8                 // max_cnt
		xor ebp, ebp                // cnt = 0

		mov rdi, rbx
		mov rsi, r12
		call _sysv_array_begin
		test rax, rax
		jz .fail
		mov rbx, rax
		test rdx, rdx
		jnz .check_min
		test r13, r13
		jz .fail                    // non-empty array requires non-NULL dst
		.lp:
			cmp rbp, r14
			jae .fail
			mov rdi, rbx
			mov rsi, r12
			call _sysv_read_f32
			test rax, rax
			jz .fail
			movss dword [r13 + rbp * 4], xmm0
			add rbp, 1
			mov rdi, rax
			mov rsi, r12
			call _sysv_array_step
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .lp
		.check_min:
			cmp rbp, [rsp + frame.min_c]
			jb .fail
			mov rax, rbx
			mov rdx, rbp
			jmp .done
		.fail:
			xor eax, eax
			xor edx, edx
		.done:
	end
		ret

	// as_f32(rdi=JsonDoc*, esi=tok_idx) -> rax=1 ok / 0 fail, xmm0=f32
	if_abi win64_x64
		_sysv_as_f32:
		else
		as_f32:
	end
	frame save rbx, align 16
		test rdi, rdi
		jz .fail
		cmp esi, [rdi + JsonDoc.count]
		jae .fail
		mov r8, [rdi + JsonDoc.tokens]
		mov eax, esi
		imul rax, rax, JsonToken.SIZE
		cmp byte [r8 + rax + JsonToken.kind], JSON_NUMBER
		jne .fail
		mov r9, [rdi + JsonDoc.src]
		mov ecx, [r8 + rax + JsonToken.start]
		mov r10d, [r8 + rax + JsonToken.end_off]
		lea rdi, [r9 + rcx]
		lea rbx, [r9 + r10]
		mov rsi, rbx
		call _sysv_read_f32
		cmp rax, rbx
		jne .fail
		mov eax, 1
		jmp .done
		.fail:
			xor eax, eax
			xorps xmm0, xmm0
		.done:
	end
		ret

	// as_f64(rdi=JsonDoc*, esi=tok_idx) -> rax=1 ok / 0 fail, xmm0=f64
	if_abi win64_x64
		_sysv_as_f64:
		else
		as_f64:
	end
	frame save rbx, align 16
		test rdi, rdi
		jz .fail
		cmp esi, [rdi + JsonDoc.count]
		jae .fail
		mov r8, [rdi + JsonDoc.tokens]
		mov eax, esi
		imul rax, rax, JsonToken.SIZE
		cmp byte [r8 + rax + JsonToken.kind], JSON_NUMBER
		jne .fail
		mov r9, [rdi + JsonDoc.src]
		mov ecx, [r8 + rax + JsonToken.start]
		mov r10d, [r8 + rax + JsonToken.end_off]
		lea rdi, [r9 + rcx]
		lea rbx, [r9 + r10]
		mov rsi, rbx
		call _sysv_read_f64
		cmp rax, rbx
		jne .fail
		mov eax, 1
		jmp .done
		.fail:
			xor eax, eax
			xorpd xmm0, xmm0
		.done:
	end
		ret

	// as_f32_array(rdi=JsonDoc*, esi=arr_tok_idx, rdx=dst_f32*, rcx=min_cnt, r8=max_cnt) -> rax=cnt (>=0) or -1
	if_abi win64_x64
		_sysv_as_f32_array:
		else
		as_f32_array:
	end
	frame save rbx, rbp, r12, r13, r14, align 16
		test rdi, rdi
		jz .fail
		test rdx, rdx
		jz .fail
		cmp rcx, r8
		ja .fail
		cmp esi, [rdi + JsonDoc.count]
		jae .fail
		mov r9, [rdi + JsonDoc.tokens]
		mov eax, esi
		imul rax, rax, JsonToken.SIZE
		cmp byte [r9 + rax + JsonToken.kind], JSON_ARRAY
		jne .fail
		mov ebp, [r9 + rax + JsonToken.size] // zero-extended array size in rbp
		cmp rbp, rcx
		jb .fail
		cmp rbp, r8
		ja .fail

		mov rbx, rdi                // JsonDoc*
		mov r12, rdx                // dst_f32*
		xor r13, r13                // i = 0
		lea r14d, [esi + 1]         // cur_elem = arr_idx + 1
		.lp:
			cmp r13, rbp
			jae .ok
			mov rdi, rbx
			mov esi, r14d
			call _sysv_as_f32
			test eax, eax
			jz .fail
			movss dword [r12 + r13 * 4], xmm0
			mov rdi, rbx
			mov esi, r14d
			call _sysv_next
			mov r14d, eax
			add r13, 1
			jmp .lp
		.ok:
			mov rax, rbp
			jmp .done
		.fail:
			mov rax, -1
		.done:
	end
		ret

	if_abi none
	else
		// read_f64_bits(rdi=cur, rsi=end) -> rax=next (0 on fail), rdx=f64_bits (0 on fail)
		if_abi win64_x64
			_sysv_read_f64_bits:
			else
			read_f64_bits:
		end
		frame align 16
			call _sysv_read_f64
			test rax, rax
			jz .fail
			movq rdx, xmm0
			jmp .done
			.fail:
				xor edx, edx
			.done:
		end
		ret

		// read_f32_bits(rdi=cur, rsi=end) -> rax=next (0 on fail), rdx=f32_bits (zero-extended, 0 on fail)
		if_abi win64_x64
			_sysv_read_f32_bits:
			else
			read_f32_bits:
		end
		frame align 16
			call _sysv_read_f32
			test rax, rax
			jz .fail
			movd edx, xmm0
			jmp .done
			.fail:
				xor edx, edx
			.done:
		end
		ret

		// as_f64_bits(rdi=JsonDoc*, esi=tok_idx) -> rax=f64_bits (0 on fail), rdx=1 ok / 0 fail
		if_abi win64_x64
			_sysv_as_f64_bits:
			else
			as_f64_bits:
		end
		frame align 16
			call _sysv_as_f64
			test rax, rax
			jz .fail
			movq rax, xmm0
			mov edx, 1
			jmp .done
			.fail:
				xor eax, eax
				xor edx, edx
			.done:
		end
		ret

		// as_f32_bits(rdi=JsonDoc*, esi=tok_idx) -> rax=f32_bits (zero-extended, 0 on fail), rdx=1 ok / 0 fail
		if_abi win64_x64
			_sysv_as_f32_bits:
			else
			as_f32_bits:
		end
		frame align 16
			call _sysv_as_f32
			test rax, rax
			jz .fail
			movd eax, xmm0
			mov edx, 1
			jmp .done
			.fail:
				xor eax, eax
				xor edx, edx
			.done:
		end
		ret
	end

	end
end

// ============================================================================
// Portable Dual-Arch Float Writer Region (`text_fmt`)
// Dependencies: Layer 1 (std/fmt_float.asm) — pure integer, zero FP/SIMD regs
// Guarded by `if_abi none / else` so legacy raw `--target aarch64` / `--target x86`
// callers without `std/fmt_float.asm` remain 100% unaffected.
// ============================================================================

if_abi none
elseif_abi win64_x64
	// Pending std/fmt_float.asm win64_x64 port (abi.arg4/abi.arg5 removal)
else

	import "fmt_float.asm" as ff

	contract writer_f64_bits
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 320
		stack_net 0
	end

	contract writer_f32_bits
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 320
		stack_net 0
	end

	contract _json_w_commit_scratch
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg3, abi.t0, abi.t1, flags
		stack_max 64
		stack_net 0
	end

	contract _json_trim_float_buf
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 16
		stack_net 0
	end

	region text_fmt, exec, align=16

	// _json_w_commit_scratch(arg0=w, arg1=src, arg2=n) -> ret0=1 ok / 0 fail
	// Atomic overflow-safe append directly into JsonWriter (handles structural comma/indent state).
	_json_w_commit_scratch:
		do
			let w @ abi.arg0, src @ abi.arg1, n @ abi.arg2
			let dst @ abi.arg3
			let res @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let cur_len @ abi.s0, pad @ abi.s1, pre @ abi.s2, spaces @ abi.s3

			if w == 0 then
				res = 0
				ret
			end
			t0:32 = mem32[w + JsonWriter.err]
			if t0 ~= 0 then
				res = 0
				ret
			end

			frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
				cur_len = mem64[w + JsonWriter.len]
				t1 = mem64[w + JsonWriter.cap]
				if cur_len >u t1 then
					t0 = 1
					mem32[w + JsonWriter.err] = t0:32
					res = 0
					goto .done
				end
				dst = mem64[w + JsonWriter.buf]
				if dst == 0 then
					t0 = 1
					mem32[w + JsonWriter.err] = t0:32
					res = 0
					goto .done
				end

				pad:32 = mem32[w + JsonWriter.pad0]
				pre = 0
				spaces = 0
				t0 = pad
				t0 &= 0x3f
				if t0 ~= 0 then
					t1 = pad
					t1 &= 0x80
					if t1 == 0 then
						t1 = pad
						t1 &= 0x40
						if t1 ~= 0 then
							pre += 1
						end
						t1 = pad
						t1 >>= 8
						t1 &= 0xf
						if t1 ~= 0 then
							spaces = t1
							spaces *= t0
							pre += 1
							pre += spaces
						end
					end
				end

				t1 = mem64[w + JsonWriter.cap]
				t1 -= cur_len
				t0 = pre
				t0 += n
				if t0 >u t1 then
					t0 = 1
					mem32[w + JsonWriter.err] = t0:32
					res = 0
					goto .done
				end

				dst += cur_len
				if pre >u 0 then
					t1 = pad
					t1 &= 0x40
					if t1 ~= 0 then
						t0 = ','
						mem8[dst] = t0
						dst += 1
					end
					t1 = pad
					t1 >>= 8
					t1 &= 0xf
					if t1 ~= 0 then
						t0 = 10
						mem8[dst] = t0
						dst += 1
						t0 = ' '
						while spaces >u 0 do
							mem8[dst] = t0
							dst += 1
							spaces -= 1
						end
					end
				end

				t0 = 0
				while t0 <u n do
					t1 = mem8[src + t0]
					mem8[dst + t0] = t1
					t0 += 1
				end

				cur_len += pre
				cur_len += n
				mem64[w + JsonWriter.len] = cur_len
				t0 = pad
				t0 &= 0x3f
				if t0 ~= 0 then
					pad &= 0xffffffffffffff7f
					pad |= 0x40
					mem32[w + JsonWriter.pad0] = pad:32
				end
				res = 1
				.done:
			end
			ret
		end

	// _json_trim_float_buf(arg0=buf, arg1=len) -> ret0=new_len
	// Strips redundant trailing fractional '0's (and '.' if all fractional digits were '0'),
	// preserving any scientific exponent suffix ('e' / 'E').
	_json_trim_float_buf:
		do
			let buf @ abi.arg0, len @ abi.arg1
			let dot @ abi.arg2, exp @ abi.arg3, p @ abi.s0
			let res @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1

			frame save abi.s0, align 16

				// Find '.' and 'e'
				dot = len
				exp = len
				t0 = 0
				while t0 <u len do
					t1 = mem8[buf + t0]
					if t1 == '.' then
						dot = t0
					elseif t1 == 'e' then
						exp = t0
						break
					elseif t1 == 'E' then
						exp = t0
						break
					end
					t0 += 1
				end

				if dot == len then
					res = len
					goto .trim_done
				end

				// Walk backwards from exp over trailing '0's
				p = exp
				while p >u dot do
					t0 = p
					t0 -= 1
					t1 = mem8[buf + t0]
					if t1 ~= '0' then
						break
					end
					p = t0
				end
				// If only '.' remains at p-1, strip '.' as well
				if p >u 0 then
					t0 = p
					t0 -= 1
					t1 = mem8[buf + t0]
					if t1 == '.' then
						p = t0
					end
				end

				// Shift exponent suffix [exp..len) down to p if any bytes were trimmed
				if p <u exp then
					t0 = exp
					while t0 <u len do
						t1 = mem8[buf + t0]
						mem8[buf + p] = t1
						p += 1
						t0 += 1
					end
					res = p
					goto .trim_done
				end

				res = len
				.trim_done:
			end
			ret
		end

	// writer_f64_bits(arg0=JsonWriter*, arg1=f64_bits) -> ret0=1 ok / 0 fail
	// Emits RFC 8259 "null" for NaN / ±Inf; finite values formatted via std/fmt_float.asm (prec=15, trimmed).
	writer_f64_bits:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let r0 @ abi.ret0, r1 @ abi.ret1
			let t0 @ abi.t0
			let w_s @ abi.s0, bits_s @ abi.s1

			if a0 == 0 then
				r0 = 0
				ret
			end
			t0:32 = mem32[a0 + JsonWriter.err]
			if t0 ~= 0 then
				r0 = 0
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, locals(scratch: u8[48]), align 16
				w_s    = a0
				bits_s = a1

				// Check exponent == 0x7ff (NaN or ±Inf) -> emit RFC 8259 "null"
				t0 = bits_s
				t0 >>= 52
				t0 &= 0x7ff
				if t0 == 0x7ff then
					addr_stack @a1, frame.scratch
					t0 = 'n'
					mem8[a1 + 0] = t0
					t0 = 'u'
					mem8[a1 + 1] = t0
					t0 = 'l'
					mem8[a1 + 2] = t0
					mem8[a1 + 3] = t0
					a0 = w_s
					a2 = 4
					invoke _json_w_commit_scratch
				else
					a0 = bits_s
					addr_stack @a1, frame.scratch
					a2 = 48
					a3 = 15
					invoke ff.write_f64
					if r1 == 0 then
						t0 = 1
						mem32[w_s + JsonWriter.err] = t0:32
						r0 = 0
					else
						a1 = r0
						addr_stack @a0, frame.scratch
						invoke _json_trim_float_buf
						a2 = r0
						a0 = w_s
						addr_stack @a1, frame.scratch
						invoke _json_w_commit_scratch
					end
				end
			end
			ret
		end

	// writer_f32_bits(arg0=JsonWriter*, arg1=f32_bits) -> ret0=1 ok / 0 fail
	// Emits RFC 8259 "null" for NaN / ±Inf; finite values formatted via std/fmt_float.asm (prec=7, trimmed).
	writer_f32_bits:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let r0 @ abi.ret0, r1 @ abi.ret1
			let t0 @ abi.t0
			let w_s @ abi.s0, bits_s @ abi.s1

			if a0 == 0 then
				r0 = 0
				ret
			end
			t0:32 = mem32[a0 + JsonWriter.err]
			if t0 ~= 0 then
				r0 = 0
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, locals(scratch: u8[48]), align 16
				w_s = a0
				// Zero-extend f32_bits to 32 bits so garbage in upper 32 bits is ignored
				a1:32 := a1:32
				bits_s = a1

				// Check exponent == 0xff (NaN or ±Inf) -> emit RFC 8259 "null"
				t0 = bits_s
				t0 >>= 23
				t0 &= 0xff
				if t0 == 0xff then
					addr_stack @a1, frame.scratch
					t0 = 'n'
					mem8[a1 + 0] = t0
					t0 = 'u'
					mem8[a1 + 1] = t0
					t0 = 'l'
					mem8[a1 + 2] = t0
					mem8[a1 + 3] = t0
					a0 = w_s
					a2 = 4
					invoke _json_w_commit_scratch
				else
					a0 = bits_s
					addr_stack @a1, frame.scratch
					a2 = 48
					a3 = 7
					invoke ff.write_f32
					if r1 == 0 then
						t0 = 1
						mem32[w_s + JsonWriter.err] = t0:32
						r0 = 0
					else
						a1 = r0
						addr_stack @a0, frame.scratch
						invoke _json_trim_float_buf
						a2 = r0
						a0 = w_s
						addr_stack @a1, frame.scratch
						invoke _json_w_commit_scratch
					end
				end
			end
			ret
		end

	end

end

// ============================================================================
// Portable 6-ABI Structural JsonWriter Helpers (`text_writer`)
// Automatic comma-state & optional pretty-indent tracking stored in JsonWriter.pad0.
// Preserves 100% 32-byte JsonWriter ABI and backwards compatibility with legacy callers.
// ============================================================================

if_abi none
else

	contract writer_set_indent
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract writer_object_begin
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	contract writer_object_end
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	contract writer_array_begin
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	contract writer_array_end
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	contract writer_key
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 192
		stack_net 0
	end

	contract _json_tw_open
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	contract _json_tw_close
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	region text_writer, exec, align=16

	// writer_set_indent(arg0=JsonWriter*, arg1=spaces_u32)
	// Sets spaces per nesting level (0 = compact, 1..15 = pretty, clamped to 15).
	writer_set_indent:
		do
			let w @ abi.arg0, n_sp @ abi.arg1
			let t0 @ abi.t0, t1 @ abi.t1

			if w == 0 then
				ret
			end
			t0:32 := n_sp:32
			if t0 >u 15 then
				t0 = 15
			end
			t0 <<= 8
			t1:32 = mem32[w + JsonWriter.pad0]
			t1 &= 0xfffffffffffff0ff
			t1 |= t0
			mem32[w + JsonWriter.pad0] = t1:32
			ret
		end

	// _json_tw_open(arg0=w, arg1=open_char '{' or '[') -> ret0=1 ok / 0 fail
	_json_tw_open:
		do
			let w_in @ abi.arg0, ch_in @ abi.arg1
			let res @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let cur_len @ abi.s0, pad @ abi.s1, pre @ abi.s2, spaces @ abi.s3, dst @ abi.s4

			if w_in == 0 then
				res = 0
				ret
			end
			t0:32 = mem32[w_in + JsonWriter.err]
			if t0 ~= 0 then
				res = 0
				ret
			end

			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				cur_len = mem64[w_in + JsonWriter.len]
				t1 = mem64[w_in + JsonWriter.cap]
				if cur_len >u t1 then
					t0 = 1
					mem32[w_in + JsonWriter.err] = t0:32
					res = 0
					goto .done
				end
				dst = mem64[w_in + JsonWriter.buf]
				if dst == 0 then
					t0 = 1
					mem32[w_in + JsonWriter.err] = t0:32
					res = 0
					goto .done
				end

				pad:32 = mem32[w_in + JsonWriter.pad0]
				t0 = pad
				t0 &= 0x3f
				if t0 >=u 63 then
					t0 = 1
					mem32[w_in + JsonWriter.err] = t0:32
					res = 0
					goto .done
				end

				pre = 0
				spaces = 0
				if t0 ~= 0 then
					t1 = pad
					t1 &= 0x80
					if t1 == 0 then
						t1 = pad
						t1 &= 0x40
						if t1 ~= 0 then
							pre += 1
						end
						t1 = pad
						t1 >>= 8
						t1 &= 0xf
						if t1 ~= 0 then
							spaces = t1
							spaces *= t0
							pre += 1
							pre += spaces
						end
					end
				end

				t1 = mem64[w_in + JsonWriter.cap]
				t1 -= cur_len
				t0 = pre
				t0 += 1
				if t0 >u t1 then
					t0 = 1
					mem32[w_in + JsonWriter.err] = t0:32
					res = 0
					goto .done
				end

				dst += cur_len
				if pre >u 0 then
					t1 = pad
					t1 &= 0x40
					if t1 ~= 0 then
						t0 = ','
						mem8[dst] = t0
						dst += 1
					end
					t1 = pad
					t1 >>= 8
					t1 &= 0xf
					if t1 ~= 0 then
						t0 = 10
						mem8[dst] = t0
						dst += 1
						t0 = ' '
						while spaces >u 0 do
							mem8[dst] = t0
							dst += 1
							spaces -= 1
						end
					end
				end
				mem8[dst] = ch_in
				cur_len += pre
				cur_len += 1
				mem64[w_in + JsonWriter.len] = cur_len

				// Push depth += 1, clear need_comma (bit 6) and after_key (bit 7)
				t0 = pad
				t0 &= 0x3f
				t0 += 1
				pad &= 0xffffffffffffff00
				pad |= t0
				mem32[w_in + JsonWriter.pad0] = pad:32
				res = 1
				.done:
			end
			ret
		end

	// _json_tw_close(arg0=w, arg1=close_char '}' or ']') -> ret0=1 ok / 0 fail
	_json_tw_close:
		do
			let w_in @ abi.arg0, ch_in @ abi.arg1
			let res @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let cur_len @ abi.s0, pad @ abi.s1, pre @ abi.s2, spaces @ abi.s3, dst @ abi.s4

			if w_in == 0 then
				res = 0
				ret
			end
			t0:32 = mem32[w_in + JsonWriter.err]
			if t0 ~= 0 then
				res = 0
				ret
			end

			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				cur_len = mem64[w_in + JsonWriter.len]
				t1 = mem64[w_in + JsonWriter.cap]
				if cur_len >u t1 then
					t0 = 1
					mem32[w_in + JsonWriter.err] = t0:32
					res = 0
					goto .done
				end
				dst = mem64[w_in + JsonWriter.buf]
				if dst == 0 then
					t0 = 1
					mem32[w_in + JsonWriter.err] = t0:32
					res = 0
					goto .done
				end

				pad:32 = mem32[w_in + JsonWriter.pad0]
				t0 = pad
				t0 &= 0x3f
				if t0 == 0 then
					t0 = 1
					mem32[w_in + JsonWriter.err] = t0:32
					res = 0
					goto .done
				end
				t1 = pad
				t1 &= 0x80
				if t1 ~= 0 then
					t0 = 1
					mem32[w_in + JsonWriter.err] = t0:32
					res = 0
					goto .done
				end

				// Pop depth -= 1
				t0 -= 1
				pre = 0
				spaces = 0
				t1 = pad
				t1 &= 0x40
				if t1 ~= 0 then
					t1 = pad
					t1 >>= 8
					t1 &= 0xf
					if t1 ~= 0 then
						spaces = t1
						spaces *= t0
						pre = 1
						pre += spaces
					end
				end

				t1 = mem64[w_in + JsonWriter.cap]
				t1 -= cur_len
				t1 -= 0
				if pre >=u t1 then
					t0 = 1
					mem32[w_in + JsonWriter.err] = t0:32
					res = 0
					goto .done
				end

				dst += cur_len
				if pre >u 0 then
					t1 = 10
					mem8[dst] = t1
					dst += 1
					t1 = ' '
					while spaces >u 0 do
						mem8[dst] = t1
						dst += 1
						spaces -= 1
					end
				end
				mem8[dst] = ch_in
				cur_len += pre
				cur_len += 1
				mem64[w_in + JsonWriter.len] = cur_len

				// Update pad0: new depth = t0, after_key = 0, need_comma = (t0 > 0 ? 1 : 0)
				pad &= 0xffffffffffffff00
				pad |= t0
				if t0 ~= 0 then
					pad |= 0x40
				end
				mem32[w_in + JsonWriter.pad0] = pad:32
				res = 1
				.done:
			end
			ret
		end

	writer_object_begin:
		do
			let delim @ abi.arg1
			delim = '{'
			tail_invoke _json_tw_open // advise:ignore alias-clobber
		end

	writer_object_end:
		do
			let delim @ abi.arg1
			delim = '}'
			tail_invoke _json_tw_close // advise:ignore alias-clobber
		end

	writer_array_begin:
		do
			let delim @ abi.arg1
			delim = '['
			tail_invoke _json_tw_open // advise:ignore alias-clobber
		end

	writer_array_end:
		do
			let delim @ abi.arg1
			delim = ']'
			tail_invoke _json_tw_close // advise:ignore alias-clobber
		end

	// writer_key(arg0=JsonWriter*, arg1=key_ptr, arg2=key_len) -> ret0=1 ok / 0 fail
	// Emits optional ',' and indent, then escaped JSON key string, then ':' (or ': ' when indented).
	writer_key:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let r0 @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let w_s @ abi.s0, kp_s @ abi.s1, kl_s @ abi.s2, orig_len @ abi.s3, orig_pad @ abi.s4

			if a0 == 0 then
				r0 = 0
				ret
			end
			t0:32 = mem32[a0 + JsonWriter.err]
			if t0 ~= 0 then
				r0 = 0
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				w_s = a0
				kp_s = a1
				kl_s = a2
				orig_len = mem64[w_s + JsonWriter.len]
				orig_pad:32 = mem32[w_s + JsonWriter.pad0]

				// Must be inside an object (depth > 0) and not already after_key
				t0 = orig_pad
				t0 &= 0x3f
				if t0 == 0 then
					t0 = 1
					mem32[w_s + JsonWriter.err] = t0:32
					r0 = 0
					goto .done
				end
				t1 = orig_pad
				t1 &= 0x80
				if t1 ~= 0 then
					t0 = 1
					mem32[w_s + JsonWriter.err] = t0:32
					r0 = 0
					goto .done
				end

				t1 = mem64[w_s + JsonWriter.cap]
				if orig_len >u t1 then
					t0 = 1
					mem32[w_s + JsonWriter.err] = t0:32
					r0 = 0
					goto .done
				end
				a1 = mem64[w_s + JsonWriter.buf]
				if a1 == 0 then
					t0 = 1
					mem32[w_s + JsonWriter.err] = t0:32
					r0 = 0
					goto .done
				end

				// Compute prefix: optional ',' + optional ('\n' + depth*indent spaces)
				a2 = 0
				t1 = orig_pad
				t1 &= 0x40
				if t1 ~= 0 then
					a2 += 1
				end
				t1 = orig_pad
				t1 >>= 8
				t1 &= 0xf
				if t1 ~= 0 then
					t1 *= t0
					a2 += 1
					a2 += t1
				end

				t1 = mem64[w_s + JsonWriter.cap]
				t1 -= orig_len
				if a2 >u t1 then
					t0 = 1
					mem32[w_s + JsonWriter.err] = t0:32
					r0 = 0
					goto .done
				end

				// Write prefix bytes
				a1 += orig_len
				t1 = orig_pad
				t1 &= 0x40
				if t1 ~= 0 then
					t1 = ','
					mem8[a1] = t1
					a1 += 1
				end
				t1 = orig_pad
				t1 >>= 8
				t1 &= 0xf
				if t1 ~= 0 then
					t0 = orig_pad
					t0 &= 0x3f
					t1 *= t0
					t0 = 10
					mem8[a1] = t0
					a1 += 1
					t0 = ' '
					while t1 >u 0 do
						mem8[a1] = t0
						a1 += 1
						t1 -= 1
					end
				end

				t0 = orig_len
				t0 += a2
				mem64[w_s + JsonWriter.len] = t0

				// Set after_key = 1 so writer_string does NOT emit another comma/indent
				t0 = orig_pad
				t0 |= 0x80
				mem32[w_s + JsonWriter.pad0] = t0:32

				a0 = w_s
				a1 = kp_s
				a2 = kl_s
				invoke writer_string // advise:ignore alias-clobber
				if r0 == 0 then
					mem64[w_s + JsonWriter.len] = orig_len
					mem32[w_s + JsonWriter.pad0] = orig_pad:32
					r0 = 0
					goto .done
				end

				// Append ':' (and ' ' if indented)
				t0 = orig_pad
				t0 >>= 8
				t0 &= 0xf
				a2 = 1
				if t0 ~= 0 then
					a2 = 2
				end
				a0 = mem64[w_s + JsonWriter.len]
				t1 = mem64[w_s + JsonWriter.cap]
				t1 -= a0
				if a2 >u t1 then
					mem64[w_s + JsonWriter.len] = orig_len
					mem32[w_s + JsonWriter.pad0] = orig_pad:32
					t0 = 1
					mem32[w_s + JsonWriter.err] = t0:32
					r0 = 0
					goto .done
				end
				a1 = mem64[w_s + JsonWriter.buf]
				a1 += a0
				t1 = ':'
				mem8[a1] = t1
				if a2 == 2 then
					t1 = ' '
					mem8[a1 + 1] = t1
				end
				a0 += a2
				mem64[w_s + JsonWriter.len] = a0

				// Leave after_key = 1, need_comma = 0 for the upcoming value
				t0 = orig_pad
				t0 &= 0xffffffffffffffbf
				t0 |= 0x80
				mem32[w_s + JsonWriter.pad0] = t0:32
				r0 = 1
				.done:
			end
			ret
		end

	end

end

// ============================================================================
// Opt-in SIMD JSON Stage-1 Structural Indexer, Fast Writer & Validator
// Regions:
//   - text_simd : json_index_structural (scalar), json_index_structural_simd (SSE2/NEON),
//                 writer_string_simd, validate_simd
//   - text_avx2 : (x86-64 only) json_index_structural_avx2, writer_string_avx2, validate_avx2
// Dependencies: Layer 1 only (std/scan.asm, std/mem.asm). Emits 0 bytes on import.
// ============================================================================

if_abi none
else

	import "std/scan.asm" as jscan
	import "mem.asm" as jmem

	contract json_index_structural
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 128
		stack_net 0
	end

	contract _jval_utf8_step
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	contract _jval_scan_number
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	if_arch aarch64
		contract json_index_structural_simd
			inputs    x0, x1, x2, x3
			outputs   x0
			clobbers  x1..x17, v0..v7, v16..v23, flags
			stack_max 256
			stack_net 0
		end

		contract _jval_scan_string_simd
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile_gp, v0..v6, flags
			stack_max 192
			stack_net 0
		end

		contract writer_string_simd
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, v0..v6, flags
			stack_max 192
			stack_net 0
		end

		contract validate_simd
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile_gp, v0..v6, flags
			stack_max 384
			stack_net 0
		end
	elseif_arch x86_64
		if_abi win64_x64
			contract _sysv_json_index_structural_simd
				inputs    rdi, rsi, rdx, rcx
				outputs   rax
				clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
				stack_max 256
				stack_net 0
			end

			contract json_index_structural_simd
				inputs    rcx, rdx, r8, r9
				outputs   rax
				clobbers  rcx, rdx, r8..r11, xmm0..xmm5, flags
				stack_max 320
				stack_net 0
			end

			contract _sysv_json_index_structural_avx2
				inputs    rdi, rsi, rdx, rcx
				outputs   rax
				clobbers  rcx, rdx, rsi, rdi, r8..r11, ymm0..ymm5, flags
				stack_max 256
				stack_net 0
			end

			contract json_index_structural_avx2
				inputs    rcx, rdx, r8, r9
				outputs   rax
				clobbers  rcx, rdx, r8..r11, ymm0..ymm5, flags
				stack_max 320
				stack_net 0
			end
		else
			contract json_index_structural_simd
				inputs    rdi, rsi, rdx, rcx
				outputs   rax
				clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
				stack_max 256
				stack_net 0
			end

			contract json_index_structural_avx2
				inputs    rdi, rsi, rdx, rcx
				outputs   rax
				clobbers  rcx, rdx, rsi, rdi, r8..r11, ymm0..ymm5, flags
				stack_max 256
				stack_net 0
			end
		end

		contract _jval_scan_string_simd
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 224
			stack_net 0
		end

		contract writer_string_simd
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 224
			stack_net 0
		end

		contract validate_simd
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 416
			stack_net 0
		end

		contract _jval_scan_string_avx2
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile_gp, ymm0..ymm5, flags
			stack_max 224
			stack_net 0
		end

		contract writer_string_avx2
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, ymm0..ymm5, flags
			stack_max 224
			stack_net 0
		end

		contract validate_avx2
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile_gp, ymm0..ymm5, flags
			stack_max 416
			stack_net 0
		end
	end

	region text_simd, exec, align=16

	align 16
	_jsimd_hex_lc: byte "0123456789abcdef"

	// json_index_structural(arg0=src, arg1=len, arg2=out_idx, arg3=out_cap) -> ret0=count (>=0), -1 overflow/arg, -2 unclosed string
	align 4
	json_index_structural: // advise:ignore prefix-stutter
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let r0 @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let src_s @ abi.s0, len_s @ abi.s1, out_s @ abi.s2, cap_s @ abi.s3, cnt_s @ abi.s4
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(in_str: u64, esc: u64, prev_sc: u64, idx: u64), align 16
				src_s := a0
				len_s := a1
				out_s := a2
				cap_s := a3
				if len_s == 0 then
					r0 = 0
					goto .done
				end
				if src_s == 0 then
					r0 = -1
					goto .done
				end
				movi @t0, 0xffffffff
				if len_s >u t0 then
					r0 = -1
					goto .done
				end
				if out_s == 0 then
					if cap_s >u 0 then
						r0 = -1
						goto .done
					end
				end
				cnt_s = 0
				t0 = 0
				mem64[stack + frame.in_str] = t0
				mem64[stack + frame.esc] = t0
				mem64[stack + frame.prev_sc] = t0
				mem64[stack + frame.idx] = t0
				.lp:
				t0 = mem64[stack + frame.idx]
				if t0 >=u len_s then
					goto .eof
				end
				a0 = mem8[src_s + t0]
				// was_esc in a1
				a1 = mem64[stack + frame.esc]
				// next esc = (c == '\\' && was_esc == 0) ? 1 : 0
				t1 = 0
				if a0 == '\\' then
					if a1 == 0 then
						t1 = 1
					end
				end
				mem64[stack + frame.esc] = t1
				// is_qt = (c == '"' && was_esc == 0) ? 1 : 0 in a2
				a2 = 0
				if a0 == '"' then
					if a1 == 0 then
						a2 = 1
					end
				end
				a3 = mem64[stack + frame.in_str]
				if a3 ~= 0 then
					if a2 ~= 0 then
						t1 = 0
						mem64[stack + frame.in_str] = t1
					end
					t1 = 0
					mem64[stack + frame.prev_sc] = t1
					goto .next_ch
				end
				// Outside string
				if a2 ~= 0 then
					t1 = 1
					mem64[stack + frame.in_str] = t1
					t1 = 0
					mem64[stack + frame.prev_sc] = t1
					if cnt_s >=u cap_s then
						r0 = -1
						goto .done
					end
					t1 := cnt_s
					t1 <<= 2
					mem32[out_s + t1] = t0:32
					cnt_s += 1
					goto .next_ch
				end
				// Check structural op: { } [ ] : ,
				t1 := a0
				t1 |= 0x20
				if t1 == 0x7b then
					goto .emit_op
				end
				if t1 == 0x7d then
					goto .emit_op
				end
				if a0 == ':' then
					goto .emit_op
				end
				if a0 == ',' then
					goto .emit_op
				end
				// Check whitespace: 0x20, 0x09, 0x0a, 0x0d
				if a0 == 0x20 then
					t1 = 0
					mem64[stack + frame.prev_sc] = t1
					goto .next_ch
				end
				if a0 == 0x09 then
					t1 = 0
					mem64[stack + frame.prev_sc] = t1
					goto .next_ch
				end
				if a0 == 0x0a then
					t1 = 0
					mem64[stack + frame.prev_sc] = t1
					goto .next_ch
				end
				if a0 == 0x0d then
					t1 = 0
					mem64[stack + frame.prev_sc] = t1
					goto .next_ch
				end
				// Primitive byte
				a1 = mem64[stack + frame.prev_sc]
				if a1 == 0 then
					if cnt_s >=u cap_s then
						r0 = -1
						goto .done
					end
					t1 := cnt_s
					t1 <<= 2
					mem32[out_s + t1] = t0:32
					cnt_s += 1
					t1 = 1
					mem64[stack + frame.prev_sc] = t1
				end
				goto .next_ch
				.emit_op:
				t1 = 0
				mem64[stack + frame.prev_sc] = t1
				if cnt_s >=u cap_s then
					r0 = -1
					goto .done
				end
				t1 := cnt_s
				t1 <<= 2
				mem32[out_s + t1] = t0:32
				cnt_s += 1
				.next_ch:
				t0 += 1
				mem64[stack + frame.idx] = t0
				goto .lp
				.eof:
				a3 = mem64[stack + frame.in_str]
				if a3 ~= 0 then
					r0 = -2
					goto .done
				end
				r0 := cnt_s
				.done:
			end
			ret
		end

	if_arch aarch64
		align 16
		_js_bitmask_16:
			byte 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80
			byte 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80

			// json_index_structural_simd(x0=src, x1=len, x2=out_idx, x3=out_cap) -> x0=count (>=0), -1 overflow/arg, -2 unclosed string
			// NEON 64-byte Stage-1 structural indexer (4x16B -> addp 64-bit masks -> carry-propagating backslash + prefix-XOR string mask).
			align 4
		json_index_structural_simd: // advise:ignore prefix-stutter
			frame save x19..x27, locals(pad: u8[64], prev_esc: u64, prev_str: u64, prev_sc: u64), align 16
				cbz x1, .ret_zero
				cbz x0, .ret_err
				movi x9, 0xffffffff
				cmp x1, x9
				b.hi .ret_err
				cbnz x2, .args_ok
				cbnz x3, .ret_err
			.args_ok:
				mov x19, x0                 // src
				mov x20, x1                 // len
				mov x21, x2                 // out_idx
				mov x22, x3                 // out_cap
				mov x23, 0                  // base offset
				mov x24, 0                  // count
				str xzr, [sp, frame.prev_esc]
				str xzr, [sp, frame.prev_str]
				str xzr, [sp, frame.prev_sc]

				// Preload NEON constants into v16..v23 (caller-saved on all AArch64 ABIs!)
				adr x9, _js_bitmask_16
				ldr q16, [x9]               // v16 = bitmask
				mov w9, 0x5c
				dup v17.16b, w9             // v17 = '\'
				mov w9, 0x22
				dup v18.16b, w9             // v18 = '"'
				mov w9, 0x20
				dup v19.16b, w9             // v19 = ' ' (also | 0x20 mask!)
				mov w9, 0x09
				dup v20.16b, w9             // v20 = '\t'
				mov w9, 0x0a
				dup v21.16b, w9             // v21 = '\n'
				mov w9, 0x0d
				dup v22.16b, w9             // v22 = '\r'

			.blk_lp:
				cmp x23, x20
				b.hs .eof
				sub x9, x20, x23            // rem
				cmp x9, 64
				b.lo .partial_blk
				add x25, x19, x23           // blk_ptr = src + base
				b .do_64
			.partial_blk:
				// Copy rem bytes into stack pad[0..rem) and pad rem..63 with 0x20 (' ')
				add x25, sp, frame.pad
				add x10, x19, x23
				mov x11, 0
			.cp_lp:
				cmp x11, x9
				b.hs .pad_sp
				ldrb w12, [x10, x11]
				strb w12, [x25, x11]
				add x11, x11, 1
				b .cp_lp
			.pad_sp:
				mov w12, 0x20
			.ps_lp:
				cmp x11, 64
				b.hs .do_64
				strb w12, [x25, x11]
				add x11, x11, 1
				b .ps_lp

			.do_64:
				ldp q0, q1, [x25]
				ldp q2, q3, [x25, 32]

				// 1) bs mask ('\\') -> x8
				cmeq v4.16b, v0.16b, v17.16b
				cmeq v5.16b, v1.16b, v17.16b
				cmeq v6.16b, v2.16b, v17.16b
				cmeq v7.16b, v3.16b, v17.16b
				and v4.16b, v4.16b, v16.16b
				and v5.16b, v5.16b, v16.16b
				and v6.16b, v6.16b, v16.16b
				and v7.16b, v7.16b, v16.16b
				addp v4.16b, v4.16b, v5.16b
				addp v6.16b, v6.16b, v7.16b
				addp v4.16b, v4.16b, v6.16b
				addp v4.16b, v4.16b, v4.16b
				umov x8, v4.d[0]

				// 2) qt mask ('"') -> x9
				cmeq v4.16b, v0.16b, v18.16b
				cmeq v5.16b, v1.16b, v18.16b
				cmeq v6.16b, v2.16b, v18.16b
				cmeq v7.16b, v3.16b, v18.16b
				and v4.16b, v4.16b, v16.16b
				and v5.16b, v5.16b, v16.16b
				and v6.16b, v6.16b, v16.16b
				and v7.16b, v7.16b, v16.16b
				addp v4.16b, v4.16b, v5.16b
				addp v6.16b, v6.16b, v7.16b
				addp v4.16b, v4.16b, v6.16b
				addp v4.16b, v4.16b, v4.16b
				umov x9, v4.d[0]

				// 3) ws mask (' ', '\t', '\n', '\r') -> x10
				cmeq v4.16b, v0.16b, v19.16b
				cmeq v23.16b, v0.16b, v20.16b
				orr v4.16b, v4.16b, v23.16b
				cmeq v23.16b, v0.16b, v21.16b
				orr v4.16b, v4.16b, v23.16b
				cmeq v23.16b, v0.16b, v22.16b
				orr v4.16b, v4.16b, v23.16b

				cmeq v5.16b, v1.16b, v19.16b
				cmeq v23.16b, v1.16b, v20.16b
				orr v5.16b, v5.16b, v23.16b
				cmeq v23.16b, v1.16b, v21.16b
				orr v5.16b, v5.16b, v23.16b
				cmeq v23.16b, v1.16b, v22.16b
				orr v5.16b, v5.16b, v23.16b

				cmeq v6.16b, v2.16b, v19.16b
				cmeq v23.16b, v2.16b, v20.16b
				orr v6.16b, v6.16b, v23.16b
				cmeq v23.16b, v2.16b, v21.16b
				orr v6.16b, v6.16b, v23.16b
				cmeq v23.16b, v2.16b, v22.16b
				orr v6.16b, v6.16b, v23.16b

				cmeq v7.16b, v3.16b, v19.16b
				cmeq v23.16b, v3.16b, v20.16b
				orr v7.16b, v7.16b, v23.16b
				cmeq v23.16b, v3.16b, v21.16b
				orr v7.16b, v7.16b, v23.16b
				cmeq v23.16b, v3.16b, v22.16b
				orr v7.16b, v7.16b, v23.16b

				and v4.16b, v4.16b, v16.16b
				and v5.16b, v5.16b, v16.16b
				and v6.16b, v6.16b, v16.16b
				and v7.16b, v7.16b, v16.16b
				addp v4.16b, v4.16b, v5.16b
				addp v6.16b, v6.16b, v7.16b
				addp v4.16b, v4.16b, v6.16b
				addp v4.16b, v4.16b, v4.16b
				umov x10, v4.d[0]

				// 4) struct_op mask ({ } [ ] : ,) -> x11
				// Use v23 as temp constant for 0x7b, 0x7d, 0x3a, 0x2c
				mov w12, 0x7b
				dup v23.16b, w12
				orr v4.16b, v0.16b, v19.16b
				cmeq v4.16b, v4.16b, v23.16b
				orr v5.16b, v1.16b, v19.16b
				cmeq v5.16b, v5.16b, v23.16b
				orr v6.16b, v2.16b, v19.16b
				cmeq v6.16b, v6.16b, v23.16b
				orr v7.16b, v3.16b, v19.16b
				cmeq v7.16b, v7.16b, v23.16b

				mov w12, 0x7d
				dup v23.16b, w12
				orr v0.16b, v0.16b, v19.16b
				// Note: ':' (0x3a) | 0x20 == 0x3a, ',' (0x2c) | 0x20 == 0x2c!
				// Wait: 0x1a | 0x20 == 0x3a, 0x0c | 0x20 == 0x2c, so compare original v0..v3 for ':' and ','!
				// Reload v0..v3? No! Keep v0..v3 untouched by using v23 for orr!
				// Re-load v0..v3 cleanly (already L1-hot in 2 cycles)
				ldp q0, q1, [x25]
				ldp q2, q3, [x25, 32]
				orr v23.16b, v0.16b, v19.16b
				mov w12, 0x7d
				dup v0.16b, w12
				cmeq v23.16b, v23.16b, v0.16b
				orr v4.16b, v4.16b, v23.16b
				orr v23.16b, v1.16b, v19.16b
				cmeq v23.16b, v23.16b, v0.16b
				orr v5.16b, v5.16b, v23.16b
				orr v23.16b, v2.16b, v19.16b
				cmeq v23.16b, v23.16b, v0.16b
				orr v6.16b, v6.16b, v23.16b
				orr v23.16b, v3.16b, v19.16b
				cmeq v23.16b, v23.16b, v0.16b
				orr v7.16b, v7.16b, v23.16b

				ldp q0, q1, [x25]
				ldp q2, q3, [x25, 32]
				mov w12, 0x3a
				dup v23.16b, w12
				cmeq v23.16b, v0.16b, v23.16b
				orr v4.16b, v4.16b, v23.16b
				dup v23.16b, w12
				cmeq v23.16b, v1.16b, v23.16b
				orr v5.16b, v5.16b, v23.16b
				dup v23.16b, w12
				cmeq v23.16b, v2.16b, v23.16b
				orr v6.16b, v6.16b, v23.16b
				dup v23.16b, w12
				cmeq v23.16b, v3.16b, v23.16b
				orr v7.16b, v7.16b, v23.16b

				mov w12, 0x2c
				dup v23.16b, w12
				cmeq v0.16b, v0.16b, v23.16b
				orr v4.16b, v4.16b, v0.16b
				cmeq v1.16b, v1.16b, v23.16b
				orr v5.16b, v5.16b, v1.16b
				cmeq v2.16b, v2.16b, v23.16b
				orr v6.16b, v6.16b, v2.16b
				cmeq v3.16b, v3.16b, v23.16b
				orr v7.16b, v7.16b, v3.16b

				and v4.16b, v4.16b, v16.16b
				and v5.16b, v5.16b, v16.16b
				and v6.16b, v6.16b, v16.16b
				and v7.16b, v7.16b, v16.16b
				addp v4.16b, v4.16b, v5.16b
				addp v6.16b, v6.16b, v7.16b
				addp v4.16b, v4.16b, v6.16b
				addp v4.16b, v4.16b, v4.16b
				umov x11, v4.d[0]

				// ---- 64-bit Stage-1 Reducer ----
				// Odd-backslash-run carry across 64-byte blocks
				ldr x12, [sp, frame.prev_esc]       // prev_esc (0|1)
				bic x8, x8, x12                     // pe = bs & ~prev_esc
				lsl x13, x8, 1
				bic x13, x8, x13                    // starts = pe & ~(pe << 1)
				movi x14, 0x5555555555555555
				movi x15, 0xaaaaaaaaaaaaaaaa
				and x16, x13, x14                   // even_starts
				and x17, x13, x15                   // odd_starts
				add x26, x8, x16                    // even_end
				eor x26, x26, x8
				and x26, x26, x15                   // even-run escaped
				adds x27, x8, x17                   // odd_end (C flag = next prev_esc!)
				cset x13, cs
				str x13, [sp, frame.prev_esc]
				eor x27, x27, x8
				and x27, x27, x14                   // odd-run escaped
				orr x26, x26, x27
				orr x26, x26, x12                   // escaped

				// Unescaped quotes & prefix-XOR string mask
				bic x9, x9, x26                     // unesc_qt = qt & ~escaped
				mov x12, x9
				eor x12, x12, x12, lsl 1
				eor x12, x12, x12, lsl 2
				eor x12, x12, x12, lsl 4
				eor x12, x12, x12, lsl 8
				eor x12, x12, x12, lsl 16
				eor x12, x12, x12, lsl 32
				ldr x13, [sp, frame.prev_str]
				eor x12, x12, x13                   // in_string = m
				asr x13, x12, 63
				str x13, [sp, frame.prev_str]

				// Structural token mask
				orr x10, x10, x11                   // op_or_ws
				orr x13, x10, x12
				orr x13, x13, x9
				mvn x13, x13                        // scalars = ~(op_or_ws | in_string | unesc_qt)
				ldr x14, [sp, frame.prev_sc]
				orr x14, x14, x13, lsl 1            // prev_scalars_shifted
				lsr x15, x13, 63
				str x15, [sp, frame.prev_sc]
				bic x13, x13, x14                   // prim_starts
				bic x11, x11, x12                   // struct_op & ~in_string
				and x9, x9, x12                     // unesc_qt & in_string
				orr x13, x13, x11
				orr x13, x13, x9                    // structurals!

				// Emit offsets via rbit + clz + blsr
			.emit_lp:
				cbz x13, .next_blk
				cmp x24, x22
				b.hs .ret_err
				rbit x14, x13
				clz x14, x14
				add w15, w23, w14
				str w15, [x21, x24, lsl 2]
				add x24, x24, 1
				sub x14, x13, 1
				and x13, x13, x14
				b .emit_lp

			.next_blk:
				add x23, x23, 64
				b .blk_lp

			.eof:
				ldr x12, [sp, frame.prev_str]
				cbnz x12, .ret_unclosed
				mov x0, x24
				b .done
			.ret_zero:
				mov x0, 0
				b .done
			.ret_err:
				mov x0, -1
				b .done
			.ret_unclosed:
				mov x0, -2
			.done:
			end
			ret

		elseif_arch x86_64
			align 16
		_js_bs_16:   byte 0x5c,0x5c,0x5c,0x5c, 0x5c,0x5c,0x5c,0x5c, 0x5c,0x5c,0x5c,0x5c, 0x5c,0x5c,0x5c,0x5c
		_js_qt_16:   byte 0x22,0x22,0x22,0x22, 0x22,0x22,0x22,0x22, 0x22,0x22,0x22,0x22, 0x22,0x22,0x22,0x22
		_js_ws20_16: byte 0x20,0x20,0x20,0x20, 0x20,0x20,0x20,0x20, 0x20,0x20,0x20,0x20, 0x20,0x20,0x20,0x20
		_js_ws09_16: byte 0x09,0x09,0x09,0x09, 0x09,0x09,0x09,0x09, 0x09,0x09,0x09,0x09, 0x09,0x09,0x09,0x09
		_js_ws0a_16: byte 0x0a,0x0a,0x0a,0x0a, 0x0a,0x0a,0x0a,0x0a, 0x0a,0x0a,0x0a,0x0a, 0x0a,0x0a,0x0a,0x0a
		_js_ws0d_16: byte 0x0d,0x0d,0x0d,0x0d, 0x0d,0x0d,0x0d,0x0d, 0x0d,0x0d,0x0d,0x0d, 0x0d,0x0d,0x0d,0x0d
		_js_lb_16:   byte 0x7b,0x7b,0x7b,0x7b, 0x7b,0x7b,0x7b,0x7b, 0x7b,0x7b,0x7b,0x7b, 0x7b,0x7b,0x7b,0x7b
		_js_rb_16:   byte 0x7d,0x7d,0x7d,0x7d, 0x7d,0x7d,0x7d,0x7d, 0x7d,0x7d,0x7d,0x7d, 0x7d,0x7d,0x7d,0x7d
		_js_col_16:  byte 0x3a,0x3a,0x3a,0x3a, 0x3a,0x3a,0x3a,0x3a, 0x3a,0x3a,0x3a,0x3a, 0x3a,0x3a,0x3a,0x3a
		_js_com_16:  byte 0x2c,0x2c,0x2c,0x2c, 0x2c,0x2c,0x2c,0x2c, 0x2c,0x2c,0x2c,0x2c, 0x2c,0x2c,0x2c,0x2c

		if_abi win64_x64
			align 4
			json_index_structural_simd: // advise:ignore prefix-stutter
				frame save rdi, rsi, align 16
					mov rdi, rcx
					mov rsi, rdx
					mov rdx, r8
					mov rcx, r9
					call _sysv_json_index_structural_simd
				end
				ret
		end

		// json_index_structural_simd(rdi=src, rsi=len, rdx=out_idx, rcx=out_cap) -> rax=count (>=0), -1 overflow/arg, -2 unclosed string
		// SSE2 64-byte Stage-1 structural indexer using ONLY xmm0..xmm5 (win64_x64 XMM6-15 safe!).
		align 4
		if_abi win64_x64
			_sysv_json_index_structural_simd:
			else
			json_index_structural_simd: // advise:ignore prefix-stutter
		end
		frame save rbx, rbp, r12, r13, r14, locals(pad: u8[64], src_p: u64, len_v: u64, cap_v: u64, prev_esc: u64, prev_str: u64, prev_sc: u64), align 16
			test rsi, rsi
			jz .ret_zero
			test rdi, rdi
			jz .ret_err
			mov eax, 0xffffffff
			cmp rsi, rax
			ja .ret_err
			test rdx, rdx
			jnz .args_ok
			test rcx, rcx
			jnz .ret_err
			.args_ok:
				mov [rsp + frame.src_p], rdi
				mov [rsp + frame.len_v], rsi
				mov [rsp + frame.cap_v], rcx
				mov qword [rsp + frame.prev_esc], 0
				mov qword [rsp + frame.prev_str], 0
				mov qword [rsp + frame.prev_sc], 0
				xor ebx, ebx                // base offset
				mov rbp, rdx                // out_idx
				xor r14d, r14d              // count

			.blk_lp:
				mov rax, [rsp + frame.len_v]
				cmp rbx, rax
				jae .eof
				sub rax, rbx                // rem
				cmp rax, 64
				jb .partial_blk
				mov r12, [rsp + frame.src_p]
				add r12, rbx                // blk_ptr = src + base
				jmp .do_64
			.partial_blk:
				lea r12, [rsp + frame.pad]
				mov rdi, [rsp + frame.src_p]
				add rdi, rbx
				xor ecx, ecx
			.cp_lp:
				cmp rcx, rax
				jae .pad_sp
				mov dl, [rdi + rcx]
				mov [r12 + rcx], dl
				add rcx, 1
				jmp .cp_lp
			.pad_sp:
				cmp rcx, 64
				jae .do_64
				mov byte [r12 + rcx], 0x20
				add rcx, 1
				jmp .pad_sp

			.do_64:
				xor r8d, r8d                // bs
				xor r9d, r9d                // qt
				xor r10d, r10d              // ws
				xor r11d, r11d              // op
				xor ecx, ecx                // chunk offset 0, 16, 32, 48
			.c16_lp:
				movdqu xmm0, oword [r12 + rcx]
				// bs
				movdqa xmm1, xmm0
				pcmpeqb xmm1, oword [rip + _js_bs_16]
				pmovmskb eax, xmm1
				shl rax, cl
				or r8, rax
				// qt
				movdqa xmm1, xmm0
				pcmpeqb xmm1, oword [rip + _js_qt_16]
				pmovmskb eax, xmm1
				shl rax, cl
				or r9, rax
				// ws
				movdqa xmm1, xmm0
				pcmpeqb xmm1, oword [rip + _js_ws20_16]
				movdqa xmm2, xmm0
				pcmpeqb xmm2, oword [rip + _js_ws09_16]
				por xmm1, xmm2
				movdqa xmm2, xmm0
				pcmpeqb xmm2, oword [rip + _js_ws0a_16]
				por xmm1, xmm2
				movdqa xmm2, xmm0
				pcmpeqb xmm2, oword [rip + _js_ws0d_16]
				por xmm1, xmm2
				pmovmskb eax, xmm1
				shl rax, cl
				or r10, rax
				// struct_op ({ } [ ] : ,)
				movdqa xmm3, xmm0
				por xmm3, oword [rip + _js_ws20_16]
				movdqa xmm1, xmm3
				pcmpeqb xmm1, oword [rip + _js_lb_16]
				pcmpeqb xmm3, oword [rip + _js_rb_16]
				por xmm1, xmm3
				movdqa xmm2, xmm0
				pcmpeqb xmm2, oword [rip + _js_col_16]
				por xmm1, xmm2
				pcmpeqb xmm0, oword [rip + _js_com_16]
				por xmm1, xmm0
				pmovmskb eax, xmm1
				shl rax, cl
				or r11, rax

				add ecx, 16
				cmp ecx, 64
				jb .c16_lp

				// ---- 64-bit Stage-1 Reducer ----
				mov rdx, [rsp + frame.prev_esc]
				mov rax, rdx
				not rax
				and r8, rax                 // pe = bs & ~prev_esc
				lea rax, [r8 + r8]
				not rax
				and rax, r8                 // starts = pe & ~(pe << 1)
				mov r13, 0x5555555555555555
				mov rcx, rax
				and rcx, r13                // even_starts
				mov rdi, 0xaaaaaaaaaaaaaaaa
				and rdi, rax                // odd_starts
				lea rsi, [r8 + rcx]         // even_end
				xor rsi, r8
				mov rax, 0xaaaaaaaaaaaaaaaa
				and rsi, rax                // even-run escaped
				mov rcx, r8
				add rcx, rdi                // odd_end (CF = next prev_esc!)
				setc al
				movzx eax, al
				mov [rsp + frame.prev_esc], rax
				xor rcx, r8
				and rcx, r13                // odd-run escaped
				or rsi, rcx
				or rsi, rdx                 // escaped

				// Unescaped quotes & prefix-XOR string mask
				not rsi
				and r9, rsi                 // unesc_qt = qt & ~escaped
				mov rax, r9
				lea rcx, [rax + rax]
				xor rax, rcx
				mov rcx, rax
				shl rcx, 2
				xor rax, rcx
				mov rcx, rax
				shl rcx, 4
				xor rax, rcx
				mov rcx, rax
				shl rcx, 8
				xor rax, rcx
				mov rcx, rax
				shl rcx, 16
				xor rax, rcx
				mov rcx, rax
				shl rcx, 32
				xor rax, rcx
				xor rax, [rsp + frame.prev_str] // in_string = m
				mov rcx, rax
				sar rcx, 63
				mov [rsp + frame.prev_str], rcx

				// Structural token mask
				or r10, r11                 // op_or_ws
				mov rcx, r10
				or rcx, rax
				or rcx, r9
				not rcx                     // scalars
				lea rdx, [rcx + rcx]
				or rdx, [rsp + frame.prev_sc]
				mov rsi, rcx
				shr rsi, 63
				mov [rsp + frame.prev_sc], rsi
				not rdx
				and rdx, rcx                // prim_starts
				mov rcx, rax
				not rcx
				and r11, rcx                // struct_op & ~in_string
				and r9, rax                 // unesc_qt & in_string
				or rdx, r11
				or rdx, r9                  // structurals!

				mov r13, [rsp + frame.cap_v]
			.emit_lp:
				test rdx, rdx
				jz .next_blk
				cmp r14, r13
				jae .ret_err
				bsf rax, rdx
				add eax, ebx
				mov [rbp + r14 * 4], eax
				add r14, 1
				lea rcx, [rdx - 1]
				and rdx, rcx
				jmp .emit_lp

			.next_blk:
				add rbx, 64
				jmp .blk_lp

			.eof:
				cmp qword [rsp + frame.prev_str], 0
				jne .ret_unclosed
				mov rax, r14
				jmp .done
			.ret_zero:
				xor eax, eax
				jmp .done
			.ret_err:
				mov rax, -1
				jmp .done
			.ret_unclosed:
				mov rax, -2
			.done:
		end
		ret
	end

	// ---- Portable 6-ABI Helpers for SIMD Writer & Validator ----

	// _jval_utf8_step(arg0=cur, arg1=end) -> ret0=next_ptr (0 on invalid UTF-8)
	// Strictly validates one multi-byte UTF-8 sequence starting at *cur (>= 0x80) per RFC 8259 §8.1.
	align 4
	_jval_utf8_step:
		do
			let cur @ abi.arg0, end_p @ abi.arg1
			let r0 @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let rem @ abi.arg2, ch1 @ abi.arg3
			t0 = mem8[cur]
			if t0 <u 0xc2 then
				r0 = 0
				ret
			end
			rem := end_p
			rem -= cur
			if t0 <u 0xe0 then
				// 2-byte UTF-8: C2..DF 80..BF
				if rem <u 2 then
					r0 = 0
					ret
				end
				ch1 = mem8[cur + 1]
				ch1 &= 0xc0
				if ch1 ~= 0x80 then
					r0 = 0
					ret
				end
				r0 := cur
				r0 += 2
				ret
			end
			if t0 <u 0xf0 then
				// 3-byte UTF-8: E0 A0..BF | ED 80..9F (no surrogates!) | others 80..BF
				if rem <u 3 then
					r0 = 0
					ret
				end
				ch1 = mem8[cur + 1]
				t1 = mem8[cur + 2]
				t1 &= 0xc0
				if t1 ~= 0x80 then
					r0 = 0
					ret
				end
				if t0 == 0xe0 then
					if ch1 <u 0xa0 then
						r0 = 0
						ret
					end
					if ch1 >u 0xbf then
						r0 = 0
						ret
					end
				elseif t0 == 0xed then
					if ch1 <u 0x80 then
						r0 = 0
						ret
					end
					if ch1 >u 0x9f then
						r0 = 0
						ret
					end
				else
					ch1 &= 0xc0
					if ch1 ~= 0x80 then
						r0 = 0
						ret
					end
				end
				r0 := cur
				r0 += 3
				ret
			end
			if t0 >u 0xf4 then
				r0 = 0
				ret
			end
			// 4-byte UTF-8: F0 90..BF | F1..F3 80..BF | F4 80..8F
			if rem <u 4 then
				r0 = 0
				ret
			end
			t1 = mem8[cur + 2]
			t1 &= 0xc0
			if t1 ~= 0x80 then
				r0 = 0
				ret
			end
			t1 = mem8[cur + 3]
			t1 &= 0xc0
			if t1 ~= 0x80 then
				r0 = 0
				ret
			end
			ch1 = mem8[cur + 1]
			if t0 == 0xf0 then
				if ch1 <u 0x90 then
					r0 = 0
					ret
				end
				if ch1 >u 0xbf then
					r0 = 0
					ret
				end
			elseif t0 == 0xf4 then
				if ch1 <u 0x80 then
					r0 = 0
					ret
				end
				if ch1 >u 0x8f then
					r0 = 0
					ret
				end
			else
				ch1 &= 0xc0
				if ch1 ~= 0x80 then
					r0 = 0
					ret
				end
			end
			r0 := cur
			r0 += 4
			ret
		end

	// _jval_scan_number(arg0=cur, arg1=end) -> ret0=next_ptr (0 on fail)
	// Strict RFC 8259 §6 number scanner (self-contained for text_simd / text_avx2).
	align 4
	_jval_scan_number:
		do
			let p @ abi.arg0, end_p @ abi.arg1
			let r0 @ abi.ret0
			let c @ abi.t0, d @ abi.t1
			if p >=u end_p then
				r0 = 0
				ret
			end
			c = mem8[p]
			if c == '-' then
				p += 1
				if p >=u end_p then
					r0 = 0
					ret
				end
				c = mem8[p]
			end
			if c == '0' then
				p += 1
				if p >=u end_p then
					r0 := p
					ret
				end
				c = mem8[p]
				d := c
				d -= '0'
				if d <=u 9 then
					r0 = 0
					ret
				end
			else
				d := c
				d -= '1'
				if d >u 8 then
					r0 = 0
					ret
				end
				p += 1
				while p <u end_p do
					c = mem8[p]
					d := c
					d -= '0'
					if d >u 9 then
						break
					end
					p += 1
				end
			end
			if p <u end_p then
				c = mem8[p]
				if c == '.' then
					p += 1
					if p >=u end_p then
						r0 = 0
						ret
					end
					c = mem8[p]
					d := c
					d -= '0'
					if d >u 9 then
						r0 = 0
						ret
					end
					p += 1
					while p <u end_p do
						c = mem8[p]
						d := c
						d -= '0'
						if d >u 9 then
							break
						end
						p += 1
					end
				end
			end
			if p <u end_p then
				c = mem8[p]
				c |= 0x20
				if c == 'e' then
					p += 1
					if p >=u end_p then
						r0 = 0
						ret
					end
					c = mem8[p]
					if c == '+' then
						p += 1
					elseif c == '-' then
						p += 1
					end
					if p >=u end_p then
						r0 = 0
						ret
					end
					c = mem8[p]
					d := c
					d -= '0'
					if d >u 9 then
						r0 = 0
						ret
					end
					p += 1
					while p <u end_p do
						c = mem8[p]
						d := c
						d -= '0'
						if d >u 9 then
							break
						end
						p += 1
					end
				end
			end
			r0 := p
			ret
		end

	// _jval_scan_string_simd(arg0=cur_at_quote, arg1=end) -> ret0=after_quote (0 on fail)
	// Uses jscan.scan_json_str_simd + 8-byte SWAR high-bit check so invalid UTF-8 is strictly rejected!
	align 4
	_jval_scan_string_simd:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let r0 @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let cur @ abi.s0, end_p @ abi.s1, run_end @ abi.s2, hi_mask @ abi.s3, p @ abi.s4
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				cur := a0
				end_p := a1
				if cur >=u end_p then
					r0 = 0
					goto .done
				end
				t0 = mem8[cur]
				if t0 ~= '"' then
					r0 = 0
					goto .done
				end
				cur += 1
				movi @hi_mask, 0x8080808080808080
				.lp:
				if cur >=u end_p then
					r0 = 0
					goto .done
				end
				a0 := cur
				a1 := end_p
				a1 -= cur
				invoke jscan.scan_json_str_simd
				// Verify [cur .. cur + r0) for any non-ASCII byte (>= 0x80) via 8B SWAR
				p := cur
				run_end := cur
				run_end += r0
				.swar_lp:
				t0 := run_end
				t0 -= p
				if t0 <u 8 then
					goto .tail_chk
				end
				t1 = mem64[p]
				t1 &= hi_mask
				if t1 ~= 0 then
					goto .utf8_slow
				end
				p += 8
				goto .swar_lp
				.tail_chk:
				while p <u run_end do
					t0 = mem8[p]
					if t0 >=u 0x80 then
						goto .utf8_slow
					end
					p += 1
				end
				cur := run_end
				goto .at_stop
				.utf8_slow:
				// Validate every byte in [p .. run_end) strictly
				while p <u run_end do
					t0 = mem8[p]
					if t0 <u 0x80 then
						p += 1
					else
						a0 := p
						a1 := run_end
						invoke _jval_utf8_step
						if r0 == 0 then
							goto .done
						end
						p := r0
					end
				end
				cur := run_end
				.at_stop:
				if cur >=u end_p then
					r0 = 0
					goto .done
				end
				t0 = mem8[cur]
				if t0 == '"' then
					r0 := cur
					r0 += 1
					goto .done
				end
				if t0 <u 0x20 then
					r0 = 0
					goto .done
				end
				// Must be '\' escape
				cur += 1
				if cur >=u end_p then
					r0 = 0
					goto .done
				end
				t0 = mem8[cur]
				cur += 1
				if t0 == '"' then
					goto .lp
				end
				if t0 == '\\' then
					goto .lp
				end
				if t0 == '/' then
					goto .lp
				end
				if t0 == 'b' then
					goto .lp
				end
				if t0 == 'f' then
					goto .lp
				end
				if t0 == 'n' then
					goto .lp
				end
				if t0 == 'r' then
					goto .lp
				end
				if t0 == 't' then
					goto .lp
				end
				if t0 ~= 'u' then
					r0 = 0
					goto .done
				end
				t0 := end_p
				t0 -= cur
				if t0 <u 4 then
					r0 = 0
					goto .done
				end
				p = 0
				while p <u 4 do
					t0 = mem8[cur + p]
					t1 := t0
					t1 -= '0'
					if t1 >u 9 then
						t0 |= 0x20
						t0 -= 'a'
						if t0 >u 5 then
							r0 = 0
							goto .done
						end
					end
					p += 1
				end
				cur += 4
				goto .lp
				.done:
			end
			ret
		end

	// writer_string_simd(arg0=JsonWriter*, arg1=ptr, arg2=len) -> ret0=1 ok / 0 fail (atomic)
	// SIMD-accelerated JSON string serializer using scan_json_str_simd + mem.copy for unescaped runs!
	align 4
	writer_string_simd:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let r0 @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let w_s @ abi.s0, src_s @ abi.s1, len_s @ abi.s2, cur_s @ abi.s3, off_s @ abi.s4
			if a0 == 0 then
				r0 = 0
				ret
			end
			t0:32 = mem32[a0 + JsonWriter.err]
			if t0 ~= 0 then
				r0 = 0
				ret
			end
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saved_len: u64, cap_v: u64, buf_p: u64), align 16
				w_s := a0
				src_s := a1
				len_s := a2
				if len_s >u 0 then
					if src_s == 0 then
						goto .ovf_no_rb
					end
				end
				cur_s = mem64[w_s + JsonWriter.len]
				mem64[stack + frame.saved_len] = cur_s
				t0 = mem64[w_s + JsonWriter.cap]
				mem64[stack + frame.cap_v] = t0
				t1 = mem64[w_s + JsonWriter.buf]
				if t1 == 0 then
					goto .ovf
				end
				mem64[stack + frame.buf_p] = t1
				if cur_s >u t0 then
					goto .ovf
				end

				// Structural comma/indent prefix when depth > 0 and after_key == 0
				a0:32 = mem32[w_s + JsonWriter.pad0]
				a1 := a0
				a1 &= 0x3f
				if a1 ~= 0 then
					a2 := a0
					a2 &= 0x80
					if a2 == 0 then
						a2 := a0
						a2 &= 0x40
						if a2 ~= 0 then
							t0 = mem64[stack + frame.cap_v]
							if cur_s >=u t0 then
								goto .ovf
							end
							t1 = mem64[stack + frame.buf_p]
							t0 = ','
							mem8[t1 + cur_s] = t0
							cur_s += 1
						end
						a2 := a0
						a2 >>= 8
						a2 &= 0xf
						if a2 ~= 0 then
							t0 = mem64[stack + frame.cap_v]
							if cur_s >=u t0 then
								goto .ovf
							end
							t1 = mem64[stack + frame.buf_p]
							t0 = 10
							mem8[t1 + cur_s] = t0
							cur_s += 1
							a2 *= a1
							while a2 >u 0 do
								t0 = mem64[stack + frame.cap_v]
								if cur_s >=u t0 then
									goto .ovf
								end
								t1 = mem64[stack + frame.buf_p]
								t0 = ' '
								mem8[t1 + cur_s] = t0
								cur_s += 1
								a2 -= 1
							end
						end
					end
				end

				// Opening '"'
				t0 = mem64[stack + frame.cap_v]
				if cur_s >=u t0 then
					goto .ovf
				end
				t1 = mem64[stack + frame.buf_p]
				t0 = '"'
				mem8[t1 + cur_s] = t0
				cur_s += 1

				off_s = 0
				.lp:
				if off_s >=u len_s then
					goto .close_q
				end
				a0 := src_s
				a0 += off_s
				a1 := len_s
				a1 -= off_s
				invoke jscan.scan_json_str_simd
				if r0 >u 0 then
					t0 = mem64[stack + frame.cap_v]
					t0 -= cur_s
					if r0 >u t0 then
						goto .ovf
					end
					a2 := r0
					a0 = mem64[stack + frame.buf_p]
					a0 += cur_s
					a1 := src_s
					a1 += off_s
					cur_s += a2
					off_s += a2
					invoke jmem.copy
				end
				if off_s >=u len_s then
					goto .close_q
				end
				// Escape single special byte at src_s[off_s]
				a0 = mem8[src_s + off_s]
				off_s += 1
				a1 = 0
				if a0 == '"' then
					a1 = '"'
				elseif a0 == '\\' then
					a1 = '\\'
				elseif a0 == 8 then
					a1 = 'b'
				elseif a0 == 12 then
					a1 = 'f'
				elseif a0 == 10 then
					a1 = 'n'
				elseif a0 == 13 then
					a1 = 'r'
				elseif a0 == 9 then
					a1 = 't'
				end
				if a1 ~= 0 then
					t0 = mem64[stack + frame.cap_v]
					t0 -= cur_s
					if t0 <u 2 then
						goto .ovf
					end
					t1 = mem64[stack + frame.buf_p]
					t0 = '\\'
					mem8[t1 + cur_s] = t0
					cur_s += 1
					mem8[t1 + cur_s] = a1
					cur_s += 1
					goto .lp
				end
				// Control byte < 0x20 -> \u00XX (6 bytes)
				t0 = mem64[stack + frame.cap_v]
				t0 -= cur_s
				if t0 <u 6 then
					goto .ovf
				end
				t1 = mem64[stack + frame.buf_p]
				t1 += cur_s
				a1 = '\\'
				mem8[t1 + 0] = a1
				a1 = 'u'
				mem8[t1 + 1] = a1
				a1 = '0'
				mem8[t1 + 2] = a1
				mem8[t1 + 3] = a1
				addr @a2, _jsimd_hex_lc
				t0 := a0
				t0 >>= 4
				t0 = mem8[a2 + t0]
				mem8[t1 + 4] = t0
				t0 := a0
				t0 &= 15
				t0 = mem8[a2 + t0]
				mem8[t1 + 5] = t0
				cur_s += 6
				goto .lp

				.close_q:
				t0 = mem64[stack + frame.cap_v]
				if cur_s >=u t0 then
					goto .ovf
				end
				t1 = mem64[stack + frame.buf_p]
				t0 = '"'
				mem8[t1 + cur_s] = t0
				cur_s += 1
				mem64[w_s + JsonWriter.len] = cur_s
				t0:32 = mem32[w_s + JsonWriter.pad0]
				t1 := t0
				t1 &= 0x3f
				if t1 ~= 0 then
					t0 &= 0xffffffffffffff7f
					t0 |= 0x40
					mem32[w_s + JsonWriter.pad0] = t0:32
				end
				r0 = 1
				goto .done

				.ovf:
				t0 = mem64[stack + frame.saved_len]
				mem64[w_s + JsonWriter.len] = t0
				.ovf_no_rb:
				t0 = 1
				mem32[w_s + JsonWriter.err] = t0:32
				r0 = 0
				.done:
			end
			ret
		end

	// validate_simd(arg0=src, arg1=len) -> ret0=1 valid RFC 8259 JSON / 0 invalid
	// Fast SIMD RFC 8259 validator using skip_json_ws_simd + _jval_scan_string_simd.
	align 4
	validate_simd:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let r0 @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let cur @ abi.s0, end_p @ abi.s1, depth @ abi.s2, stk_p @ abi.s3
			if a0 == 0 then
				r0 = 0
				ret
			end
			if a1 == 0 then
				r0 = 0
				ret
			end
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(stk: u8[64]), align 16
				cur := a0
				end_p := a0
				end_p += a1
				depth = 0
				addr_stack @stk_p, frame.stk

				.expect_val:
				a0 := cur
				a1 := end_p
				a1 -= cur
				invoke jscan.skip_json_ws_simd
				cur += r0
				if cur >=u end_p then
					goto .bad
				end
				t0 = mem8[cur]
				if t0 == '{' then
					goto .open_obj
				end
				if t0 == '[' then
					goto .open_arr
				end
				if t0 == '"' then
					a0 := cur
					a1 := end_p
					invoke _jval_scan_string_simd
					if r0 == 0 then
						goto .bad
					end
					cur := r0
					goto .after_val
				end
				if t0 == 't' then
					t1 := end_p
					t1 -= cur
					if t1 <u 4 then
						goto .bad
					end
					t1 = mem8[cur + 1]
					if t1 ~= 'r' then
						goto .bad
					end
					t1 = mem8[cur + 2]
					if t1 ~= 'u' then
						goto .bad
					end
					t1 = mem8[cur + 3]
					if t1 ~= 'e' then
						goto .bad
					end
					cur += 4
					goto .after_val
				end
				if t0 == 'f' then
					t1 := end_p
					t1 -= cur
					if t1 <u 5 then
						goto .bad
					end
					t1 = mem8[cur + 1]
					if t1 ~= 'a' then
						goto .bad
					end
					t1 = mem8[cur + 2]
					if t1 ~= 'l' then
						goto .bad
					end
					t1 = mem8[cur + 3]
					if t1 ~= 's' then
						goto .bad
					end
					t1 = mem8[cur + 4]
					if t1 ~= 'e' then
						goto .bad
					end
					cur += 5
					goto .after_val
				end
				if t0 == 'n' then
					t1 := end_p
					t1 -= cur
					if t1 <u 4 then
						goto .bad
					end
					t1 = mem8[cur + 1]
					if t1 ~= 'u' then
						goto .bad
					end
					t1 = mem8[cur + 2]
					if t1 ~= 'l' then
						goto .bad
					end
					t1 = mem8[cur + 3]
					if t1 ~= 'l' then
						goto .bad
					end
					cur += 4
					goto .after_val
				end
				a0 := cur
				a1 := end_p
				invoke _jval_scan_number
				if r0 == 0 then
					goto .bad
				end
				cur := r0
				goto .after_val

				.open_arr:
				if depth >=u JSON_MAX_DEPTH then
					goto .bad
				end
				t0 = 0
				mem8[stk_p + depth] = t0
				depth += 1
				cur += 1
				a0 := cur
				a1 := end_p
				a1 -= cur
				invoke jscan.skip_json_ws_simd
				cur += r0
				if cur >=u end_p then
					goto .bad
				end
				t0 = mem8[cur]
				if t0 ~= ']' then
					goto .expect_val
				end
				cur += 1
				depth -= 1
				goto .after_val

				.open_obj:
				if depth >=u JSON_MAX_DEPTH then
					goto .bad
				end
				t0 = 1
				mem8[stk_p + depth] = t0
				depth += 1
				cur += 1
				a0 := cur
				a1 := end_p
				a1 -= cur
				invoke jscan.skip_json_ws_simd
				cur += r0
				if cur >=u end_p then
					goto .bad
				end
				t0 = mem8[cur]
				if t0 ~= '}' then
					goto .expect_key
				end
				cur += 1
				depth -= 1
				goto .after_val

				.expect_key:
				a0 := cur
				a1 := end_p
				invoke _jval_scan_string_simd
				if r0 == 0 then
					goto .bad
				end
				cur := r0
				a0 := cur
				a1 := end_p
				a1 -= cur
				invoke jscan.skip_json_ws_simd
				cur += r0
				if cur >=u end_p then
					goto .bad
				end
				t0 = mem8[cur]
				if t0 ~= ':' then
					goto .bad
				end
				cur += 1
				goto .expect_val

				.after_val:
				if depth == 0 then
					goto .root_done
				end
				a0 := cur
				a1 := end_p
				a1 -= cur
				invoke jscan.skip_json_ws_simd
				cur += r0
				if cur >=u end_p then
					goto .bad
				end
				t0 = mem8[cur]
				t1 := depth
				t1 -= 1
				t1 = mem8[stk_p + t1]
				if t1 == 0 then
					if t0 == ',' then
						cur += 1
						goto .expect_val
					end
					if t0 ~= ']' then
						goto .bad
					end
					cur += 1
					depth -= 1
					goto .after_val
				else
					if t0 == ',' then
						cur += 1
						a0 := cur
						a1 := end_p
						a1 -= cur
						invoke jscan.skip_json_ws_simd
						cur += r0
						goto .expect_key
					end
					if t0 ~= '}' then
						goto .bad
					end
					cur += 1
					depth -= 1
					goto .after_val
				end

				.root_done:
				a0 := cur
				a1 := end_p
				a1 -= cur
				invoke jscan.skip_json_ws_simd
				cur += r0
				if cur ~= end_p then
					goto .bad
				end
				r0 = 1
				goto .done
				.bad:
				r0 = 0
				.done:
			end
			ret
		end

	end

	if_arch x86_64
		region text_avx2, exec, requires=avx2, align=16

		if_abi win64_x64
			align 4
			json_index_structural_avx2: // advise:ignore prefix-stutter
				frame save rdi, rsi, align 16
					mov rdi, rcx
					mov rsi, rdx
					mov rdx, r8
					mov rcx, r9
					call _sysv_json_index_structural_avx2
				end
				ret
		end

		// json_index_structural_avx2(rdi=src, rsi=len, rdx=out_idx, rcx=out_cap) -> rax=count (>=0), -1 overflow/arg, -2 unclosed string
		// AVX2 64-byte Stage-1 structural indexer (2x32B) using ONLY ymm0..ymm5 (win64_x64 safe, vzeroupper on every ymm exit!).
		align 4
		if_abi win64_x64
			_sysv_json_index_structural_avx2:
			else
			json_index_structural_avx2: // advise:ignore prefix-stutter
		end
		frame save rbx, rbp, r12, r13, r14, locals(pad: u8[64], src_p: u64, len_v: u64, cap_v: u64, prev_esc: u64, prev_str: u64, prev_sc: u64), align 16
			test rsi, rsi
			jz .ret_zero
			test rdi, rdi
			jz .ret_err
			mov eax, 0xffffffff
			cmp rsi, rax
			ja .ret_err
			test rdx, rdx
			jnz .args_ok
			test rcx, rcx
			jnz .ret_err
			.args_ok:
				mov [rsp + frame.src_p], rdi
				mov [rsp + frame.len_v], rsi
				mov [rsp + frame.cap_v], rcx
				mov qword [rsp + frame.prev_esc], 0
				mov qword [rsp + frame.prev_str], 0
				mov qword [rsp + frame.prev_sc], 0
				xor ebx, ebx                // base offset
				mov rbp, rdx                // out_idx
				xor r14d, r14d              // count

			.blk_lp:
				mov rax, [rsp + frame.len_v]
				cmp rbx, rax
				jae .eof
				sub rax, rbx                // rem
				cmp rax, 64
				jb .partial_blk
				mov r12, [rsp + frame.src_p]
				add r12, rbx                // blk_ptr = src + base
				jmp .do_64
			.partial_blk:
				lea r12, [rsp + frame.pad]
				mov rdi, [rsp + frame.src_p]
				add rdi, rbx
				xor ecx, ecx
			.cp_lp:
				cmp rcx, rax
				jae .pad_sp
				mov dl, [rdi + rcx]
				mov [r12 + rcx], dl
				add rcx, 1
				jmp .cp_lp
			.pad_sp:
				cmp rcx, 64
				jae .do_64
				mov byte [r12 + rcx], 0x20
				add rcx, 1
				jmp .pad_sp

			.do_64:
				vmovdqu ymm0, yword [r12]
				vmovdqu ymm1, yword [r12 + 32]

				// bs ('\\') -> r8
				vbroadcasti128 ymm2, oword [rip + _js_bs_16]
				vpcmpeqb ymm3, ymm0, ymm2
				vpcmpeqb ymm4, ymm1, ymm2
				vpmovmskb r8d, ymm3
				vpmovmskb eax, ymm4
				shl rax, 32
				or r8, rax

				// qt ('"') -> r9
				vbroadcasti128 ymm2, oword [rip + _js_qt_16]
				vpcmpeqb ymm3, ymm0, ymm2
				vpcmpeqb ymm4, ymm1, ymm2
				vpmovmskb r9d, ymm3
				vpmovmskb eax, ymm4
				shl rax, 32
				or r9, rax

				// ws (' ', '\t', '\n', '\r') -> r10
				vbroadcasti128 ymm2, oword [rip + _js_ws20_16]
				vpcmpeqb ymm3, ymm0, ymm2
				vpcmpeqb ymm4, ymm1, ymm2
				vbroadcasti128 ymm2, oword [rip + _js_ws09_16]
				vpcmpeqb ymm5, ymm0, ymm2
				vpor ymm3, ymm3, ymm5
				vpcmpeqb ymm5, ymm1, ymm2
				vpor ymm4, ymm4, ymm5
				vbroadcasti128 ymm2, oword [rip + _js_ws0a_16]
				vpcmpeqb ymm5, ymm0, ymm2
				vpor ymm3, ymm3, ymm5
				vpcmpeqb ymm5, ymm1, ymm2
				vpor ymm4, ymm4, ymm5
				vbroadcasti128 ymm2, oword [rip + _js_ws0d_16]
				vpcmpeqb ymm5, ymm0, ymm2
				vpor ymm3, ymm3, ymm5
				vpcmpeqb ymm5, ymm1, ymm2
				vpor ymm4, ymm4, ymm5
				vpmovmskb r10d, ymm3
				vpmovmskb eax, ymm4
				shl rax, 32
				or r10, rax

				// struct_op ({ } [ ] : ,) -> r11
				vbroadcasti128 ymm2, oword [rip + _js_ws20_16]
				vpor ymm3, ymm0, ymm2
				vpor ymm4, ymm1, ymm2
				vbroadcasti128 ymm2, oword [rip + _js_lb_16]
				vpcmpeqb ymm5, ymm3, ymm2
				vbroadcasti128 ymm2, oword [rip + _js_rb_16]
				vpcmpeqb ymm3, ymm3, ymm2
				vpor ymm3, ymm3, ymm5
				vpcmpeqb ymm5, ymm4, ymm2
				vbroadcasti128 ymm2, oword [rip + _js_lb_16]
				vpcmpeqb ymm4, ymm4, ymm2
				vpor ymm4, ymm4, ymm5
				vbroadcasti128 ymm2, oword [rip + _js_col_16]
				vpcmpeqb ymm5, ymm0, ymm2
				vpor ymm3, ymm3, ymm5
				vpcmpeqb ymm5, ymm1, ymm2
				vpor ymm4, ymm4, ymm5
				vbroadcasti128 ymm2, oword [rip + _js_com_16]
				vpcmpeqb ymm5, ymm0, ymm2
				vpor ymm3, ymm3, ymm5
				vpcmpeqb ymm5, ymm1, ymm2
				vpor ymm4, ymm4, ymm5
				vpmovmskb r11d, ymm3
				vpmovmskb eax, ymm4
				shl rax, 32
				or r11, rax

				// ---- 64-bit Stage-1 Reducer ----
				mov rdx, [rsp + frame.prev_esc]
				mov rax, rdx
				not rax
				and r8, rax                 // pe = bs & ~prev_esc
				lea rax, [r8 + r8]
				not rax
				and rax, r8                 // starts
				mov r13, 0x5555555555555555
				mov rcx, rax
				and rcx, r13                // even_starts
				mov rdi, 0xaaaaaaaaaaaaaaaa
				and rdi, rax                // odd_starts
				lea rsi, [r8 + rcx]
				xor rsi, r8
				mov rax, 0xaaaaaaaaaaaaaaaa
				and rsi, rax
				mov rcx, r8
				add rcx, rdi
				setc al
				movzx eax, al
				mov [rsp + frame.prev_esc], rax
				xor rcx, r8
				and rcx, r13
				or rsi, rcx
				or rsi, rdx                 // escaped

				not rsi
				and r9, rsi                 // unesc_qt
				mov rax, r9
				lea rcx, [rax + rax]
				xor rax, rcx
				mov rcx, rax
				shl rcx, 2
				xor rax, rcx
				mov rcx, rax
				shl rcx, 4
				xor rax, rcx
				mov rcx, rax
				shl rcx, 8
				xor rax, rcx
				mov rcx, rax
				shl rcx, 16
				xor rax, rcx
				mov rcx, rax
				shl rcx, 32
				xor rax, rcx
				xor rax, [rsp + frame.prev_str]
				mov rcx, rax
				sar rcx, 63
				mov [rsp + frame.prev_str], rcx

				or r10, r11
				mov rcx, r10
				or rcx, rax
				or rcx, r9
				not rcx
				lea rdx, [rcx + rcx]
				or rdx, [rsp + frame.prev_sc]
				mov rsi, rcx
				shr rsi, 63
				mov [rsp + frame.prev_sc], rsi
				not rdx
				and rdx, rcx
				mov rcx, rax
				not rcx
				and r11, rcx
				and r9, rax
				or rdx, r11
				or rdx, r9

				mov r13, [rsp + frame.cap_v]
			.emit_lp:
				test rdx, rdx
				jz .next_blk
				cmp r14, r13
				jae .ret_err_vzu
				bsf rax, rdx
				add eax, ebx
				mov [rbp + r14 * 4], eax
				add r14, 1
				lea rcx, [rdx - 1]
				and rdx, rcx
				jmp .emit_lp

			.next_blk:
				add rbx, 64
				jmp .blk_lp

			.eof:
				vzeroupper
				cmp qword [rsp + frame.prev_str], 0
				jne .ret_unclosed
				mov rax, r14
				jmp .done
			.ret_err_vzu:
				vzeroupper
				mov rax, -1
				jmp .done
			.ret_zero:
				xor eax, eax
				jmp .done
			.ret_err:
				mov rax, -1
				jmp .done
			.ret_unclosed:
				mov rax, -2
			.done:
		end
			ret

		// _jval_scan_string_avx2(arg0=cur_at_quote, arg1=end) -> ret0=after_quote (0 on fail)
		align 4
		_jval_scan_string_avx2:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1
				let r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1
				let cur @ abi.s0, end_p @ abi.s1, run_end @ abi.s2, hi_mask @ abi.s3, p @ abi.s4
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					cur := a0
					end_p := a1
					if cur >=u end_p then
						r0 = 0
						goto .done
					end
					t0 = mem8[cur]
					if t0 ~= '"' then
						r0 = 0
						goto .done
					end
					cur += 1
					movi @hi_mask, 0x8080808080808080
					.lp:
					if cur >=u end_p then
						r0 = 0
						goto .done
					end
					a0 := cur
					a1 := end_p
					a1 -= cur
					invoke jscan.scan_json_str_avx2
					p := cur
					run_end := cur
					run_end += r0
					.swar_lp:
					t0 := run_end
					t0 -= p
					if t0 <u 8 then
						goto .tail_chk
					end
					t1 = mem64[p]
					t1 &= hi_mask
					if t1 ~= 0 then
						goto .utf8_slow
					end
					p += 8
					goto .swar_lp
					.tail_chk:
					while p <u run_end do
						t0 = mem8[p]
						if t0 >=u 0x80 then
							goto .utf8_slow
						end
						p += 1
					end
					cur := run_end
					goto .at_stop
					.utf8_slow:
					while p <u run_end do
						t0 = mem8[p]
						if t0 <u 0x80 then
							p += 1
						else
							a0 := p
							a1 := run_end
							invoke _jval_utf8_step
							if r0 == 0 then
								goto .done
							end
							p := r0
						end
					end
					cur := run_end
					.at_stop:
					if cur >=u end_p then
						r0 = 0
						goto .done
					end
					t0 = mem8[cur]
					if t0 == '"' then
						r0 := cur
						r0 += 1
						goto .done
					end
					if t0 <u 0x20 then
						r0 = 0
						goto .done
					end
					cur += 1
					if cur >=u end_p then
						r0 = 0
						goto .done
					end
					t0 = mem8[cur]
					cur += 1
					if t0 == '"' then
						goto .lp
					end
					if t0 == '\\' then
						goto .lp
					end
					if t0 == '/' then
						goto .lp
					end
					if t0 == 'b' then
						goto .lp
					end
					if t0 == 'f' then
						goto .lp
					end
					if t0 == 'n' then
						goto .lp
					end
					if t0 == 'r' then
						goto .lp
					end
					if t0 == 't' then
						goto .lp
					end
					if t0 ~= 'u' then
						r0 = 0
						goto .done
					end
					t0 := end_p
					t0 -= cur
					if t0 <u 4 then
						r0 = 0
						goto .done
					end
					p = 0
					while p <u 4 do
						t0 = mem8[cur + p]
						t1 := t0
						t1 -= '0'
						if t1 >u 9 then
							t0 |= 0x20
							t0 -= 'a'
							if t0 >u 5 then
								r0 = 0
								goto .done
							end
						end
						p += 1
					end
					cur += 4
					goto .lp
					.done:
				end
				ret
			end

		// writer_string_avx2(arg0=JsonWriter*, arg1=ptr, arg2=len) -> ret0=1 ok / 0 fail (atomic)
		align 4
		writer_string_avx2:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1
				let w_s @ abi.s0, src_s @ abi.s1, len_s @ abi.s2, cur_s @ abi.s3, off_s @ abi.s4
				if a0 == 0 then
					r0 = 0
					ret
				end
				t0:32 = mem32[a0 + JsonWriter.err]
				if t0 ~= 0 then
					r0 = 0
					ret
				end
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saved_len: u64, cap_v: u64, buf_p: u64), align 16
					w_s := a0
					src_s := a1
					len_s := a2
					if len_s >u 0 then
						if src_s == 0 then
							goto .ovf_no_rb
						end
					end
					cur_s = mem64[w_s + JsonWriter.len]
					mem64[stack + frame.saved_len] = cur_s
					t0 = mem64[w_s + JsonWriter.cap]
					mem64[stack + frame.cap_v] = t0
					t1 = mem64[w_s + JsonWriter.buf]
					if t1 == 0 then
						goto .ovf
					end
					mem64[stack + frame.buf_p] = t1
					if cur_s >u t0 then
						goto .ovf
					end

					a0:32 = mem32[w_s + JsonWriter.pad0]
					a1 := a0
					a1 &= 0x3f
					if a1 ~= 0 then
						a2 := a0
						a2 &= 0x80
						if a2 == 0 then
							a2 := a0
							a2 &= 0x40
							if a2 ~= 0 then
								t0 = mem64[stack + frame.cap_v]
								if cur_s >=u t0 then
									goto .ovf
								end
								t1 = mem64[stack + frame.buf_p]
								t0 = ','
								mem8[t1 + cur_s] = t0
								cur_s += 1
							end
							a2 := a0
							a2 >>= 8
							a2 &= 0xf
							if a2 ~= 0 then
								t0 = mem64[stack + frame.cap_v]
								if cur_s >=u t0 then
									goto .ovf
								end
								t1 = mem64[stack + frame.buf_p]
								t0 = 10
								mem8[t1 + cur_s] = t0
								cur_s += 1
								a2 *= a1
								while a2 >u 0 do
									t0 = mem64[stack + frame.cap_v]
									if cur_s >=u t0 then
										goto .ovf
									end
									t1 = mem64[stack + frame.buf_p]
									t0 = ' '
									mem8[t1 + cur_s] = t0
									cur_s += 1
									a2 -= 1
								end
							end
						end
					end

					t0 = mem64[stack + frame.cap_v]
					if cur_s >=u t0 then
						goto .ovf
					end
					t1 = mem64[stack + frame.buf_p]
					t0 = '"'
					mem8[t1 + cur_s] = t0
					cur_s += 1

					off_s = 0
					.lp:
					if off_s >=u len_s then
						goto .close_q
					end
					a0 := src_s
					a0 += off_s
					a1 := len_s
					a1 -= off_s
					invoke jscan.scan_json_str_avx2
					if r0 >u 0 then
						t0 = mem64[stack + frame.cap_v]
						t0 -= cur_s
						if r0 >u t0 then
							goto .ovf
						end
						a2 := r0
						a0 = mem64[stack + frame.buf_p]
						a0 += cur_s
						a1 := src_s
						a1 += off_s
						cur_s += a2
						off_s += a2
						invoke jmem.copy
					end
					if off_s >=u len_s then
						goto .close_q
					end
					a0 = mem8[src_s + off_s]
					off_s += 1
					a1 = 0
					if a0 == '"' then
						a1 = '"'
					elseif a0 == '\\' then
						a1 = '\\'
					elseif a0 == 8 then
						a1 = 'b'
					elseif a0 == 12 then
						a1 = 'f'
					elseif a0 == 10 then
						a1 = 'n'
					elseif a0 == 13 then
						a1 = 'r'
					elseif a0 == 9 then
						a1 = 't'
					end
					if a1 ~= 0 then
						t0 = mem64[stack + frame.cap_v]
						t0 -= cur_s
						if t0 <u 2 then
							goto .ovf
						end
						t1 = mem64[stack + frame.buf_p]
						t0 = '\\'
						mem8[t1 + cur_s] = t0
						cur_s += 1
						mem8[t1 + cur_s] = a1
						cur_s += 1
						goto .lp
					end
					t0 = mem64[stack + frame.cap_v]
					t0 -= cur_s
					if t0 <u 6 then
						goto .ovf
					end
					t1 = mem64[stack + frame.buf_p]
					t1 += cur_s
					a1 = '\\'
					mem8[t1 + 0] = a1
					a1 = 'u'
					mem8[t1 + 1] = a1
					a1 = '0'
					mem8[t1 + 2] = a1
					mem8[t1 + 3] = a1
					addr @a2, _jsimd_hex_lc
					t0 := a0
					t0 >>= 4
					t0 = mem8[a2 + t0]
					mem8[t1 + 4] = t0
					t0 := a0
					t0 &= 15
					t0 = mem8[a2 + t0]
					mem8[t1 + 5] = t0
					cur_s += 6
					goto .lp

					.close_q:
					t0 = mem64[stack + frame.cap_v]
					if cur_s >=u t0 then
						goto .ovf
					end
					t1 = mem64[stack + frame.buf_p]
					t0 = '"'
					mem8[t1 + cur_s] = t0
					cur_s += 1
					mem64[w_s + JsonWriter.len] = cur_s
					t0:32 = mem32[w_s + JsonWriter.pad0]
					t1 := t0
					t1 &= 0x3f
					if t1 ~= 0 then
						t0 &= 0xffffffffffffff7f
						t0 |= 0x40
						mem32[w_s + JsonWriter.pad0] = t0:32
					end
					r0 = 1
					goto .done

					.ovf:
					t0 = mem64[stack + frame.saved_len]
					mem64[w_s + JsonWriter.len] = t0
					.ovf_no_rb:
					t0 = 1
					mem32[w_s + JsonWriter.err] = t0:32
					r0 = 0
					.done:
				end
				ret
			end

		// validate_avx2(arg0=src, arg1=len) -> ret0=1 valid RFC 8259 JSON / 0 invalid
		align 4
		validate_avx2:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1
				let r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1
				let cur @ abi.s0, end_p @ abi.s1, depth @ abi.s2, stk_p @ abi.s3
				if a0 == 0 then
					r0 = 0
					ret
				end
				if a1 == 0 then
					r0 = 0
					ret
				end
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(stk: u8[64]), align 16
					cur := a0
					end_p := a0
					end_p += a1
					depth = 0
					addr_stack @stk_p, frame.stk

					.expect_val:
					a0 := cur
					a1 := end_p
					a1 -= cur
					invoke jscan.skip_json_ws_avx2
					cur += r0
					if cur >=u end_p then
						goto .bad
					end
					t0 = mem8[cur]
					if t0 == '{' then
						goto .open_obj
					end
					if t0 == '[' then
						goto .open_arr
					end
					if t0 == '"' then
						a0 := cur
						a1 := end_p
						invoke _jval_scan_string_avx2
						if r0 == 0 then
							goto .bad
						end
						cur := r0
						goto .after_val
					end
					if t0 == 't' then
						t1 := end_p
						t1 -= cur
						if t1 <u 4 then
							goto .bad
						end
						t1 = mem8[cur + 1]
						if t1 ~= 'r' then
							goto .bad
						end
						t1 = mem8[cur + 2]
						if t1 ~= 'u' then
							goto .bad
						end
						t1 = mem8[cur + 3]
						if t1 ~= 'e' then
							goto .bad
						end
						cur += 4
						goto .after_val
					end
					if t0 == 'f' then
						t1 := end_p
						t1 -= cur
						if t1 <u 5 then
							goto .bad
						end
						t1 = mem8[cur + 1]
						if t1 ~= 'a' then
							goto .bad
						end
						t1 = mem8[cur + 2]
						if t1 ~= 'l' then
							goto .bad
						end
						t1 = mem8[cur + 3]
						if t1 ~= 's' then
							goto .bad
						end
						t1 = mem8[cur + 4]
						if t1 ~= 'e' then
							goto .bad
						end
						cur += 5
						goto .after_val
					end
					if t0 == 'n' then
						t1 := end_p
						t1 -= cur
						if t1 <u 4 then
							goto .bad
						end
						t1 = mem8[cur + 1]
						if t1 ~= 'u' then
							goto .bad
						end
						t1 = mem8[cur + 2]
						if t1 ~= 'l' then
							goto .bad
						end
						t1 = mem8[cur + 3]
						if t1 ~= 'l' then
							goto .bad
						end
						cur += 4
						goto .after_val
					end
					a0 := cur
					a1 := end_p
					invoke _jval_scan_number
					if r0 == 0 then
						goto .bad
					end
					cur := r0
					goto .after_val

					.open_arr:
					if depth >=u JSON_MAX_DEPTH then
						goto .bad
					end
					t0 = 0
					mem8[stk_p + depth] = t0
					depth += 1
					cur += 1
					a0 := cur
					a1 := end_p
					a1 -= cur
					invoke jscan.skip_json_ws_avx2
					cur += r0
					if cur >=u end_p then
						goto .bad
					end
					t0 = mem8[cur]
					if t0 ~= ']' then
						goto .expect_val
					end
					cur += 1
					depth -= 1
					goto .after_val

					.open_obj:
					if depth >=u JSON_MAX_DEPTH then
						goto .bad
					end
					t0 = 1
					mem8[stk_p + depth] = t0
					depth += 1
					cur += 1
					a0 := cur
					a1 := end_p
					a1 -= cur
					invoke jscan.skip_json_ws_avx2
					cur += r0
					if cur >=u end_p then
						goto .bad
					end
					t0 = mem8[cur]
					if t0 ~= '}' then
						goto .expect_key
					end
					cur += 1
					depth -= 1
					goto .after_val

					.expect_key:
					a0 := cur
					a1 := end_p
					invoke _jval_scan_string_avx2
					if r0 == 0 then
						goto .bad
					end
					cur := r0
					a0 := cur
					a1 := end_p
					a1 -= cur
					invoke jscan.skip_json_ws_avx2
					cur += r0
					if cur >=u end_p then
						goto .bad
					end
					t0 = mem8[cur]
					if t0 ~= ':' then
						goto .bad
					end
					cur += 1
					goto .expect_val

					.after_val:
					if depth == 0 then
						goto .root_done
					end
					a0 := cur
					a1 := end_p
					a1 -= cur
					invoke jscan.skip_json_ws_avx2
					cur += r0
					if cur >=u end_p then
						goto .bad
					end
					t0 = mem8[cur]
					t1 := depth
					t1 -= 1
					t1 = mem8[stk_p + t1]
					if t1 == 0 then
						if t0 == ',' then
							cur += 1
							goto .expect_val
						end
						if t0 ~= ']' then
							goto .bad
						end
						cur += 1
						depth -= 1
						goto .after_val
					else
						if t0 == ',' then
							cur += 1
							a0 := cur
							a1 := end_p
							a1 -= cur
							invoke jscan.skip_json_ws_avx2
							cur += r0
							goto .expect_key
						end
						if t0 ~= '}' then
							goto .bad
						end
						cur += 1
						depth -= 1
						goto .after_val
					end

					.root_done:
					a0 := cur
					a1 := end_p
					a1 -= cur
					invoke jscan.skip_json_ws_avx2
					cur += r0
					if cur ~= end_p then
						goto .bad
					end
					r0 = 1
					goto .done
					.bad:
					r0 = 0
					.done:
				end
				ret
			end

		end
	end

end
