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
import "json/parse.asm" as jparse
import "json/output.asm" as jout
import "json/simd.asm" as jsimd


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


alias array_begin = jparse.array_begin
alias array_get = jparse.array_get
alias array_step = jparse.array_step
alias as_bool = jparse.as_bool
alias as_f32 = jparse.as_f32
alias as_f32_array = jparse.as_f32_array
alias as_f32_bits = jparse.as_f32_bits
alias as_f64 = jparse.as_f64
alias as_f64_bits = jparse.as_f64_bits
alias as_i64 = jparse.as_i64
alias as_u32 = jparse.as_u32
alias first_child = jparse.first_child
alias next = jparse.next
alias object_begin = jparse.object_begin
alias object_get = jparse.object_get
alias object_key = jparse.object_key
alias object_step = jparse.object_step
alias parse = jparse.parse
alias read_bool = jparse.read_bool
alias read_f32 = jparse.read_f32
alias read_f32_array = jparse.read_f32_array
alias read_f32_bits = jparse.read_f32_bits
alias read_f64 = jparse.read_f64
alias read_f64_bits = jparse.read_f64_bits
alias read_i64 = jparse.read_i64
alias read_u32 = jparse.read_u32
alias scan_hex4 = jparse.scan_hex4
alias scan_number = jparse.scan_number
alias scan_string = jparse.scan_string
alias skip_value = jparse.skip_value
alias string_equals_cstr = jparse.string_equals_cstr
alias token_equals = jparse.token_equals
alias unescape = jparse.unescape
alias unescape_span = jparse.unescape_span
alias validate = jparse.validate
alias writer_bool = jparse.writer_bool
alias writer_i64 = jparse.writer_i64
alias writer_init = jparse.writer_init
alias writer_null = jparse.writer_null
alias writer_raw = jparse.writer_raw
alias writer_string = jparse.writer_string
alias writer_u64 = jparse.writer_u64

if_abi none
elseif_abi win64_x64
else
	alias writer_f32_bits = jout.writer_f32_bits
	alias writer_f64_bits = jout.writer_f64_bits
end

if_abi none
else
	alias writer_array_begin = jout.writer_array_begin
	alias writer_array_end = jout.writer_array_end
	alias writer_key = jout.writer_key
	alias writer_object_begin = jout.writer_object_begin
	alias writer_object_end = jout.writer_object_end
	alias writer_set_indent = jout.writer_set_indent
	alias json_index_structural = jsimd.json_index_structural // advise:ignore prefix-stutter
	alias json_index_structural_simd = jsimd.json_index_structural_simd // advise:ignore prefix-stutter
	alias validate_simd = jsimd.validate_simd
	alias writer_string_simd = jsimd.writer_string_simd
	if_arch x86_64
		alias json_index_structural_avx2 = jsimd.json_index_structural_avx2 // advise:ignore prefix-stutter
		alias validate_avx2 = jsimd.validate_avx2
		alias writer_string_avx2 = jsimd.writer_string_avx2
	end
end

region text, align=16
	emit jparse.text
end

if_arch aarch64
	region text_fp, requires=asimd, align=16
		emit jparse.text_fp
	end
elseif_arch x86_64
	region text_fp, align=16
		emit jparse.text_fp
	end
end

if_abi none
elseif_abi win64_x64
else
	region text_fmt, align=16
		emit jout.text_fmt
	end
end

if_abi none
else
	region text_writer, align=16
		emit jout.text_writer
	end

	region text_simd, align=16
		emit jsimd.text_simd
	end

	if_arch x86_64
		region text_avx2, requires=avx2, align=16
			emit jsimd.text_avx2
		end
	end
end
