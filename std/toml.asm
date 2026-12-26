// std/toml.asm — Layer 1: High-Speed Freestanding TOML v1.0 Reader & Writer (6-ABI + SIMD/AVX2)
// Validation Scope:
//   `validate*` and `parse_doc*` perform strict TOML v1.0 lexical & structural syntax
//   plus full RFC 3629 UTF-8 validation (zero-heap, streaming/tape-oriented, zero depth cap).
//   Semantic duplicate-key / table-redefinition resolution is intentionally left to the
//   caller/DOM layer so Layer 1 imposes zero heap allocation and zero hash-table cap.
// Dependencies:
//   - region text             : NONE (100% self-contained! 0 bytes on import, pin-safe, 6-ABI)
//   - region text_doc         : std/toml.asm (text), std/parse.asm (text_fp for as_f64_bits)
//   - region text_simd        : std/toml.asm (text, text_doc), std/scan.asm (text_simd), std/unicode.asm (text_simd)
//   - region text_avx2        : std/toml.asm (text, text_doc), std/scan.asm (text_avx2), std/unicode.asm (text_avx2)
//   - region text_writer      : std/scan.asm (rodata, text), std/fmt.asm (text), std/fmt_float.asm (text)
//   - region text_writer_simd : text_writer + std/scan.asm (text_simd)
//   - region text_writer_avx2 : text_writer_simd + std/scan.asm (text_avx2)

module_version 1, 0, 0


import "toml/events.asm" as tev
import "toml/doc.asm" as tdoc
import "toml/simd.asm" as tsimd
import "toml_writer.asm" as tw


// ---- Event & Token Kinds ----
TOML_EOF                = 0     // advise:ignore prefix-stutter, enum-opportunity
TOML_TABLE              = 1     // advise:ignore prefix-stutter
TOML_KV_STR             = 2     // advise:ignore prefix-stutter
TOML_KV_INT             = 3     // advise:ignore prefix-stutter
TOML_KV_BOOL            = 4     // advise:ignore prefix-stutter
TOML_ARRAY_TABLE        = 5     // advise:ignore prefix-stutter
TOML_ARRAY_BEGIN        = 6     // advise:ignore prefix-stutter
TOML_ARRAY_END          = 7     // advise:ignore prefix-stutter
TOML_INLINE_TABLE_BEGIN = 8     // advise:ignore prefix-stutter
TOML_INLINE_TABLE_END   = 9     // advise:ignore prefix-stutter
TOML_KV_FLOAT           = 10    // advise:ignore prefix-stutter
TOML_KV_OFFSET_DT       = 11    // advise:ignore prefix-stutter
TOML_KV_LOCAL_DT        = 12    // advise:ignore prefix-stutter
TOML_KV_LOCAL_DATE      = 13    // advise:ignore prefix-stutter
TOML_KV_LOCAL_TIME      = 14    // advise:ignore prefix-stutter
TOML_ERR                = -1    // advise:ignore prefix-stutter

// ---- Token Flags ----
TOML_FLAG_ESCAPED   = 1         // advise:ignore prefix-stutter
TOML_FLAG_LITERAL   = 2         // advise:ignore prefix-stutter
TOML_FLAG_MULTILINE = 4         // advise:ignore prefix-stutter
TOML_FLAG_DOTTED    = 8         // advise:ignore prefix-stutter
TOML_FLAG_HEX_INT     = 16      // advise:ignore prefix-stutter
TOML_FLAG_OCT_INT     = 32      // advise:ignore prefix-stutter
TOML_FLAG_BIN_INT     = 64      // advise:ignore prefix-stutter
TOML_FLAG_KEY_ESCAPED = 128     // advise:ignore prefix-stutter

// ---- Struct Definitions ----
// TomlParser.line stores the 1-based line number in bits 0..31 and
// zero-heap container nesting state in bits 32..63:
//   bits 32..36 : depth (0..24)
//   bit  37     : expect_sep (0 = first item/close, 1 = expect ',' or close)
//   bits 38..61 : stack_mask (bit d: 0 = ARRAY, 1 = INLINE_TABLE)
struct TomlParser, layout=c
	src:  u64
	len:  u64
	pos:  u64
	line: u64
end
assert TomlParser.SIZE == 32
assert TomlParser.src  == 0
assert TomlParser.len  == 8
assert TomlParser.pos  == 16
assert TomlParser.line == 24

struct TomlEvent, layout=c
	kind:    i64
	line:    u64
	key_ptr: u64
	key_len: u64
	val_ptr: u64
	val_len: u64
	int_val: i64
end
assert TomlEvent.SIZE    == 56
assert TomlEvent.kind    == 0
assert TomlEvent.line    == 8
assert TomlEvent.key_ptr == 16
assert TomlEvent.key_len == 24
assert TomlEvent.val_ptr == 32
assert TomlEvent.val_len == 40
assert TomlEvent.int_val == 48

struct TomlDateTime, layout=c
	year:      u16
	month:     u8
	day:       u8
	hour:      u8
	minute:    u8
	second:    u8
	kind:      u8
	nsec:      u32
	tz_offset: i16
	tz_is_z:   u8
	_pad:      u8
end
assert TomlDateTime.SIZE == 16

// 32-byte flat token-tape node (2 per 64B cache line; parent chain -> zero depth cap!)
struct TomlToken, layout=c
	kind:         u8
	flags:        u8
	_pad:         u16
	parent:       i32
	next_sibling: i32
	line:         u32
	key_off:      u32
	key_len:      u32
	val_off:      u32
	val_len:      u32
end
assert TomlToken.SIZE == 32

struct TomlDoc, layout=c
	src:    u64
	len:    u64
	tokens: u64
	count:  u32
	cap:    u32
end
assert TomlDoc.SIZE == 32


// ---- Hydro FFI Signatures ----
// hydro: function init(p: *TomlParser, src: *const u8, len: usize)
// hydro: function next(p: *TomlParser, ev: *TomlEvent): i64
// hydro: function unescape(src: *const u8, len: usize, dst: *u8, cap: usize): (usize, bool)
// hydro: function parse_datetime(ptr: *const u8, len: usize, out: *TomlDateTime): bool
// hydro: function parse_doc(src: *const u8, len: usize, tokens: *TomlToken, cap: u32, out: *TomlDoc): bool
// hydro: function validate(src: *const u8, len: usize): bool
// hydro: function first_child(doc: *const TomlDoc, tok_idx: u32): i64
// hydro: function next_sibling(doc: *const TomlDoc, tok_idx: u32): i64
// hydro: function table_get(doc: *const TomlDoc, tbl_idx: i32, key_ptr: *const u8, key_len: usize): i64
// hydro: function as_i64(doc: *const TomlDoc, tok_idx: u32): (i64, bool)
// hydro: function as_f64_bits(doc: *const TomlDoc, tok_idx: u32): (u64, bool)
// hydro: function as_bool(doc: *const TomlDoc, tok_idx: u32): (bool, bool)
// hydro: function as_datetime(doc: *const TomlDoc, tok_idx: u32, out: *TomlDateTime): bool
// hydro: function unescape_tok(doc: *const TomlDoc, tok_idx: u32, dst: *u8, cap: usize): (usize, bool)
// hydro: function index_structural(src: *const u8, len: usize, out_idx: *u32, out_cap: usize): i64
// hydro: function index_structural_simd(src: *const u8, len: usize, out_idx: *u32, out_cap: usize): i64
// hydro: function parse_doc_simd(src: *const u8, len: usize, tokens: *TomlToken, cap: u32, out: *TomlDoc): bool
// hydro: function validate_simd(src: *const u8, len: usize): bool
// hydro: function index_structural_avx2(src: *const u8, len: usize, out_idx: *u32, out_cap: usize): i64
// hydro: function parse_doc_avx2(src: *const u8, len: usize, tokens: *TomlToken, cap: u32, out: *TomlDoc): bool
// hydro: function validate_avx2(src: *const u8, len: usize): bool

// ============================================================================
// Public & Internal Contracts — Region text (100% self-contained, 6-ABI)
// ============================================================================

alias init = tev.init
alias next = tev.next
alias parse_datetime = tev.parse_datetime
alias unescape = tev.unescape
alias as_bool = tdoc.as_bool
alias as_datetime = tdoc.as_datetime
alias as_f64_bits = tdoc.as_f64_bits
alias as_i64 = tdoc.as_i64
alias first_child = tdoc.first_child
alias index_structural = tdoc.index_structural
alias next_sibling = tdoc.next_sibling
alias parse_doc = tdoc.parse_doc
alias table_get = tdoc.table_get
alias unescape_tok = tdoc.unescape_tok
alias validate = tdoc.validate
alias index_structural_simd = tsimd.index_structural_simd
alias parse_doc_simd = tsimd.parse_doc_simd
alias validate_simd = tsimd.validate_simd
if_arch x86_64
	alias index_structural_avx2 = tsimd.index_structural_avx2
	alias parse_doc_avx2 = tsimd.parse_doc_avx2
	alias validate_avx2 = tsimd.validate_avx2
end

region text, align=16
	emit tev.text
end

region text_doc, align=16
	emit tdoc.text_doc
end

region text_simd, align=16
	emit tsimd.text_simd
end

if_arch x86_64
	region text_avx2, requires=avx2, align=32
		emit tsimd.text_avx2
	end
end

// ============================================================================
// Unified Writer Facade (Zero-Byte Re-Exports from std/toml_writer.asm)
// ============================================================================

struct TomlWriter, layout=c
	buf:         u64
	cur:         u64
	end_ptr:     u64
	flags_depth: u64
	inline_mask: u64
	ext_stack:   u64
	ext_cap:     u64
end
assert TomlWriter.SIZE == tw.TomlWriter.SIZE
assert TomlWriter.buf == tw.TomlWriter.buf
assert TomlWriter.cur == tw.TomlWriter.cur
assert TomlWriter.end_ptr == tw.TomlWriter.end_ptr
assert TomlWriter.flags_depth == tw.TomlWriter.flags_depth
assert TomlWriter.inline_mask == tw.TomlWriter.inline_mask
assert TomlWriter.ext_stack == tw.TomlWriter.ext_stack
assert TomlWriter.ext_cap == tw.TomlWriter.ext_cap

struct TomlStrKv, layout=c
	key_ptr: u64
	key_len: u64
	val_ptr: u64
	val_len: u64
end
assert TomlStrKv.SIZE == tw.TomlStrKv.SIZE
assert TomlStrKv.key_ptr == tw.TomlStrKv.key_ptr
assert TomlStrKv.key_len == tw.TomlStrKv.key_len
assert TomlStrKv.val_ptr == tw.TomlStrKv.val_ptr
assert TomlStrKv.val_len == tw.TomlStrKv.val_len

assert TomlDateTime.SIZE == tw.TomlDateTime.SIZE

// Canonical Hydro FFI signatures for unified writer aliases
// hydro: function writer_init(w: *TomlWriter, buf: *u8, cap: usize)
// hydro: function writer_set_stack(w: *TomlWriter, stack_buf: *u8, stack_cap: usize)
// hydro: function writer_len(w: *const TomlWriter): usize
// hydro: function writer_ok(w: *const TomlWriter): bool
// hydro: function writer_table(w: *TomlWriter, name: *const u8, len: usize): bool
// hydro: function writer_array_table(w: *TomlWriter, name: *const u8, len: usize): bool
// hydro: function writer_key(w: *TomlWriter, key: *const u8, len: usize): bool
// hydro: function writer_str(w: *TomlWriter, ptr: *const u8, len: usize): bool
// hydro: function writer_literal_str(w: *TomlWriter, ptr: *const u8, len: usize): bool
// hydro: function writer_i64(w: *TomlWriter, val: i64): bool
// hydro: function writer_u64(w: *TomlWriter, val: u64): bool
// hydro: function writer_hex_u64(w: *TomlWriter, val: u64): bool
// hydro: function writer_bool(w: *TomlWriter, val: bool): bool
// hydro: function writer_f64_bits(w: *TomlWriter, bits: u64): bool
// hydro: function writer_datetime(w: *TomlWriter, dt: *const TomlDateTime): bool
// hydro: function writer_array_begin(w: *TomlWriter): bool
// hydro: function writer_array_end(w: *TomlWriter): bool
// hydro: function writer_inline_table_begin(w: *TomlWriter): bool
// hydro: function writer_inline_table_end(w: *TomlWriter): bool
// hydro: function writer_kv_i64(w: *TomlWriter, key: *const u8, klen: usize, val: i64): bool
// hydro: function writer_kv_u64(w: *TomlWriter, key: *const u8, klen: usize, val: u64): bool
// hydro: function writer_kv_bool(w: *TomlWriter, key: *const u8, klen: usize, val: bool): bool
// hydro: function writer_kv_f64_bits(w: *TomlWriter, key: *const u8, klen: usize, bits: u64): bool
// hydro: function writer_kv_datetime(w: *TomlWriter, key: *const u8, klen: usize, dt: *const TomlDateTime): bool
// hydro: function writer_kv_str(w: *TomlWriter, kv: *const TomlStrKv): bool
// hydro: function writer_kv_str_batch(w: *TomlWriter, kvs: *const TomlStrKv, count: usize): bool
// hydro: function writer_key_simd(w: *TomlWriter, key: *const u8, len: usize): bool
// hydro: function writer_str_simd(w: *TomlWriter, ptr: *const u8, len: usize): bool
// hydro: function writer_kv_str_simd(w: *TomlWriter, kv: *const TomlStrKv): bool
// hydro: function writer_kv_str_batch_simd(w: *TomlWriter, kvs: *const TomlStrKv, count: usize): bool
// hydro: function writer_key_avx2(w: *TomlWriter, key: *const u8, len: usize): bool
// hydro: function writer_str_avx2(w: *TomlWriter, ptr: *const u8, len: usize): bool
// hydro: function writer_kv_str_avx2(w: *TomlWriter, kv: *const TomlStrKv): bool
// hydro: function writer_kv_str_batch_avx2(w: *TomlWriter, kvs: *const TomlStrKv, count: usize): bool

alias writer_init               = tw.writer_init
alias writer_set_stack          = tw.writer_set_stack
alias writer_len                = tw.writer_len
alias writer_ok                 = tw.writer_ok
alias writer_table              = tw.writer_table
alias writer_array_table        = tw.writer_array_table
alias writer_key                = tw.writer_key
alias writer_str                = tw.writer_str
alias writer_literal_str        = tw.writer_literal_str
alias writer_i64                = tw.writer_i64
alias writer_u64                = tw.writer_u64
alias writer_hex_u64            = tw.writer_hex_u64
alias writer_bool               = tw.writer_bool
alias writer_f64_bits           = tw.writer_f64_bits
alias writer_datetime           = tw.writer_datetime
alias writer_array_begin        = tw.writer_array_begin
alias writer_array_end          = tw.writer_array_end
alias writer_inline_table_begin = tw.writer_inline_table_begin
alias writer_inline_table_end   = tw.writer_inline_table_end
alias writer_kv_i64             = tw.writer_kv_i64
alias writer_kv_u64             = tw.writer_kv_u64
alias writer_kv_bool            = tw.writer_kv_bool
alias writer_kv_f64_bits        = tw.writer_kv_f64_bits
alias writer_kv_datetime        = tw.writer_kv_datetime
alias writer_kv_str             = tw.writer_kv_str
alias writer_kv_str_batch       = tw.writer_kv_str_batch
alias writer_key_simd           = tw.writer_key_simd
alias writer_str_simd           = tw.writer_str_simd
alias writer_kv_str_simd        = tw.writer_kv_str_simd
alias writer_kv_str_batch_simd  = tw.writer_kv_str_batch_simd

region text_writer, align=16
	emit tw.text
end

if_arch aarch64
	region text_writer_simd, requires=asimd, align=16
		emit tw.text_simd
	end
elseif_arch x86_64
	alias writer_key_avx2          = tw.writer_key_avx2
	alias writer_str_avx2          = tw.writer_str_avx2
	alias writer_kv_str_avx2       = tw.writer_kv_str_avx2
	alias writer_kv_str_batch_avx2 = tw.writer_kv_str_batch_avx2

	region text_writer_simd, requires=sse2, align=16
		emit tw.text_simd
	end

	region text_writer_avx2, requires=avx2, align=16
		emit tw.text_avx2
	end
end
