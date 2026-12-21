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

import "parse.asm" as prs
import "scan.asm" as scan
import "toml_writer.asm" as tw
if_abi win64_x64
	alias _toml_utf8_simd = _toml_validate_utf8_scalar
	alias _toml_utf8_avx2 = _toml_validate_utf8_scalar
else
	import "unicode.asm" as uni
	alias _toml_utf8_simd = uni.validate_utf8_simd
	if_arch x86_64
		alias _toml_utf8_avx2 = uni.validate_utf8_avx2
	end
end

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

contract init
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

contract next
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.farg0, abi.farg1, flags
	stack_max 384
	stack_net 0
end

contract unescape
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract parse_datetime
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _toml_scan_utf8_char
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _toml_validate_utf8_scalar
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _toml_scale_f64_bits
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.farg0, abi.farg1, flags
	stack_max 32
	stack_net 0
end

contract _toml_scan_basic_esc
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _toml_parse_key_slow
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _toml_parse_ml_str
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _toml_parse_num_or_dt
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, abi.farg0, abi.farg1, flags
	stack_max 256
	stack_net 0
end

// ============================================================================
// Public & Internal Contracts — Region text_doc (6-ABI)
// ============================================================================

if_abi win64_x64
	contract parse_doc
		inputs    rcx, rdx, r8, r9
		outputs   rax
		clobbers  abi.volatile_gp, flags
		stack_max 512
		stack_net 0
	end
else
	contract parse_doc
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 512
		stack_net 0
	end
end

contract validate
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 608
	stack_net 0
end

contract first_child
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract next_sibling
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract table_get
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

contract as_i64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

contract as_f64_bits
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, abi.farg0, abi.farg1, flags
	stack_max 1600
	stack_net 0
end

contract as_bool
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract as_datetime
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract unescape_tok
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract index_structural
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _toml_doc_scan_key_slow
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

contract _toml_doc_scan_val_scalar
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

contract _toml_doc_scan_ml_str
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// ============================================================================
// Public Contracts — Region text_simd & text_avx2 (6-ABI)
// ============================================================================

if_arch aarch64
	contract index_structural_simd
		inputs    x0, x1, x2, x3
		outputs   x0
		clobbers  x1..x17, v0..v7, v16..v17, flags
		stack_max 192
		stack_net 0
	end
	contract parse_doc_simd
		inputs    x0, x1, x2, x3, x4
		outputs   x0
		clobbers  x1..x17, v0..v7, v16..v17, flags
		stack_max 512
		stack_net 0
	end
	contract validate_simd
		inputs    x0, x1
		outputs   x0
		clobbers  x1..x17, v0..v7, v16..v17, flags
		stack_max 608
		stack_net 0
	end
elseif_arch x86_64
	if_abi win64_x64
		contract _sysv_index_structural_simd
			inputs    rdi, rsi, rdx, rcx
			outputs   rax
			clobbers  rdi, rsi, rdx, rcx, r8..r11, xmm0..xmm5, flags
			stack_max 192
			stack_net 0
		end
		contract index_structural_simd
			inputs    rcx, rdx, r8, r9
			outputs   rax
			clobbers  rcx, rdx, r8..r11, xmm0..xmm5, flags
			stack_max 256
			stack_net 0
		end
		contract parse_doc_simd
			inputs    rcx, rdx, r8, r9
			outputs   rax
			clobbers  rcx, rdx, r8..r11, xmm0..xmm5, flags
			stack_max 512
			stack_net 0
		end
		contract validate_simd
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, rdx, r8..r11, xmm0..xmm5, flags
			stack_max 640
			stack_net 0
		end
		contract _sysv_index_structural_avx2
			inputs    rdi, rsi, rdx, rcx
			outputs   rax
			clobbers  rdi, rsi, rdx, rcx, r8..r11, ymm0..ymm5, flags
			stack_max 224
			stack_net 0
		end
		contract index_structural_avx2
			inputs    rcx, rdx, r8, r9
			outputs   rax
			clobbers  rcx, rdx, r8..r11, ymm0..ymm5, flags
			stack_max 288
			stack_net 0
		end
		contract parse_doc_avx2
			inputs    rcx, rdx, r8, r9
			outputs   rax
			clobbers  rcx, rdx, r8..r11, ymm0..ymm5, flags
			stack_max 512
			stack_net 0
		end
		contract validate_avx2
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, rdx, r8..r11, ymm0..ymm5, flags
			stack_max 640
			stack_net 0
		end
	else
		contract index_structural_simd
			inputs    rdi, rsi, rdx, rcx
			outputs   rax
			clobbers  rdi, rsi, rdx, rcx, r8..r11, xmm0..xmm5, flags
			stack_max 192
			stack_net 0
		end
		contract parse_doc_simd
			inputs    rdi, rsi, rdx, rcx, r8
			outputs   rax
			clobbers  rdi, rsi, rdx, rcx, r8..r11, xmm0..xmm5, flags
			stack_max 512
			stack_net 0
		end
		contract validate_simd
			inputs    rdi, rsi
			outputs   rax
			clobbers  rdi, rsi, rdx, rcx, r8..r11, xmm0..xmm5, flags
			stack_max 608
			stack_net 0
		end
		contract index_structural_avx2
			inputs    rdi, rsi, rdx, rcx
			outputs   rax
			clobbers  rdi, rsi, rdx, rcx, r8..r11, ymm0..ymm5, flags
			stack_max 224
			stack_net 0
		end
		contract parse_doc_avx2
			inputs    rdi, rsi, rdx, rcx, r8
			outputs   rax
			clobbers  rdi, rsi, rdx, rcx, r8..r11, ymm0..ymm5, flags
			stack_max 512
			stack_net 0
		end
		contract validate_avx2
			inputs    rdi, rsi
			outputs   rax
			clobbers  rdi, rsi, rdx, rcx, r8..r11, ymm0..ymm5, flags
			stack_max 608
			stack_net 0
		end
	end
end

// ============================================================================
// Region text — 100% Self-Contained Streaming Pull-Parser, Unescape & DateTime
// ============================================================================

region text, align=16

// 256-byte character class LUT:
//   bit 0 (0x01): bare key [A-Za-z0-9_-]
//   bit 1 (0x02): val delim (' ', '\t', '\n', '\r', '#', ',', ']', '}')
//   bit 2 (0x04): comment stop (0x00..0x08, 0x0A..0x1F, 0x7F..0xFF)
//   bit 3 (0x08): hws (' ', '\t')
//   bit 4 (0x10): dec digit ('0'..'9')
//   bit 5 (0x20): hex digit ('0'..'9','A'..'F','a'..'f')
//   bit 6 (0x40): basic-str stop (0x00..0x08, 0x0A..0x1F, '"', '\\', 0x7F..0xFF)
//   bit 7 (0x80): lit-str stop (0x00..0x08, 0x0A..0x1F, '\'', 0x7F..0xFF)
align 16
_toml_lut_char:
	byte 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0x0a, 0xc6, 0xc4, 0xc4, 0xc6, 0xc4, 0xc4
	byte 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4
	byte 0x0a, 0x00, 0x40, 0x02, 0x00, 0x00, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00, 0x02, 0x01, 0x00, 0x00
	byte 0x31, 0x31, 0x31, 0x31, 0x31, 0x31, 0x31, 0x31, 0x31, 0x31, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x21, 0x21, 0x21, 0x21, 0x21, 0x21, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01
	byte 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x00, 0x40, 0x02, 0x00, 0x01
	byte 0x00, 0x21, 0x21, 0x21, 0x21, 0x21, 0x21, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01
	byte 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x00, 0x00, 0x02, 0x00, 0xc4
	fill 128, 0xc4

	align 16
_toml_lut_hex:
	fill 48, 0xff
	byte 0, 1, 2, 3, 4, 5, 6, 7, 8, 9
	fill 7, 0xff
	byte 10, 11, 12, 13, 14, 15
	fill 26, 0xff
	byte 10, 11, 12, 13, 14, 15
	fill 153, 0xff

	align 8
_toml_pow10_23:
	f64 1e0
	f64 1e1
	f64 1e2
	f64 1e3
	f64 1e4
	f64 1e5
	f64 1e6
	f64 1e7
	f64 1e8
	f64 1e9
	f64 1e10
	f64 1e11
	f64 1e12
	f64 1e13
	f64 1e14
	f64 1e15
	f64 1e16
	f64 1e17
	f64 1e18
	f64 1e19
	f64 1e20
	f64 1e21
	f64 1e22

_toml_pow10_tbl:
	f64 1e1
	f64 1e2
	f64 1e4
	f64 1e8
	f64 1e16
	f64 1e32
	f64 1e64
	f64 1e128
	f64 1e256

_toml_days_in_month:
	byte 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31

	align 4

	// _toml_scan_utf8_char(cur: arg0, end: arg1) -> new_cur (or 0 on invalid UTF-8)
	// Expects cur < end and mem8[cur] >= 0x80.
_toml_scan_utf8_char:
	do
		let cur @ abi.arg0, lim @ abi.arg1
		let c0 @ abi.t0, c1 @ abi.t1
		let c2 @ abi.arg2, c3 @ abi.arg3
		let res @ abi.ret0

		c0 = mem8[cur]
		if c0 <u 0xc2 then
			res = 0
			ret
		end
		if c0 <=u 0xdf then
			c2 = cur
			c2 += 2
			if c2 >u lim then
				res = 0
				ret
			end
			c1 = mem8[cur + 1]
			c1 &= 0xc0
			if c1 ~= 0x80 then
				res = 0
				ret
			end
			res := c2
			ret
		end
		if c0 <=u 0xef then
			c2 = cur
			c2 += 3
			if c2 >u lim then
				res = 0
				ret
			end
			c1 = mem8[cur + 1]
			c3 = c1
			c3 &= 0xc0
			if c3 ~= 0x80 then
				res = 0
				ret
			end
			if c0 == 0xe0 then
				if c1 <u 0xa0 then
					res = 0
					ret
				end
			elseif c0 == 0xed then
				if c1 >=u 0xa0 then
					res = 0
					ret
				end
			end
			c1 = mem8[cur + 2]
			c1 &= 0xc0
			if c1 ~= 0x80 then
				res = 0
				ret
			end
			res := c2
			ret
		end
		if c0 <=u 0xf4 then
			c2 = cur
			c2 += 4
			if c2 >u lim then
				res = 0
				ret
			end
			c1 = mem8[cur + 1]
			c3 = c1
			c3 &= 0xc0
			if c3 ~= 0x80 then
				res = 0
				ret
			end
			if c0 == 0xf0 then
				if c1 <u 0x90 then
					res = 0
					ret
				end
			elseif c0 == 0xf4 then
				if c1 >=u 0x90 then
					res = 0
					ret
				end
			end
			c1 = mem8[cur + 2]
			c1 &= 0xc0
			if c1 ~= 0x80 then
				res = 0
				ret
			end
			c1 = mem8[cur + 3]
			c1 &= 0xc0
			if c1 ~= 0x80 then
				res = 0
				ret
			end
			res := c2
			ret
		end
		res = 0
		ret
	end

// _toml_validate_utf8_scalar(ptr: arg0, len: arg1) -> 1 if valid UTF-8, 0 otherwise
_toml_validate_utf8_scalar:
	do
		let cur @ abi.arg0, lim @ abi.arg1
		let w @ abi.arg2, mask @ abi.arg3
		let c0 @ abi.t0, c1 @ abi.t1
		let res @ abi.ret0

		if lim == 0 then
			res = 1
			ret
		end
		if cur == 0 then
			res = 0
			ret
		end
		lim += cur
		movi @mask, 0x8080808080808080

		while cur <u lim do
			c0 = lim
			c0 -= cur
			if c0 >=u 8 then
				w = mem64[cur]
				c1 = w
				c1 &= mask
				if c1 == 0 then
					cur += 8
					continue
				end
			end
			c0 = mem8[cur]
			if c0 <u 0x80 then
				cur += 1
				continue
			end
			if c0 <u 0xc2 then
				res = 0
				ret
			end
			if c0 <=u 0xdf then
				w = cur
				w += 2
				if w >u lim then
					res = 0
					ret
				end
				c1 = mem8[cur + 1]
				c1 &= 0xc0
				if c1 ~= 0x80 then
					res = 0
					ret
				end
				cur = w
			elseif c0 <=u 0xef then
				w = cur
				w += 3
				if w >u lim then
					res = 0
					ret
				end
				c1 = mem8[cur + 1]
				if c1 <u 0x80 then
					res = 0
					ret
				end
				if c1 >u 0xbf then
					res = 0
					ret
				end
				if c0 == 0xe0 then
					if c1 <u 0xa0 then
						res = 0
						ret
					end
				elseif c0 == 0xed then
					if c1 >=u 0xa0 then
						res = 0
						ret
					end
				end
				c1 = mem8[cur + 2]
				c1 &= 0xc0
				if c1 ~= 0x80 then
					res = 0
					ret
				end
				cur = w
			elseif c0 <=u 0xf4 then
				w = cur
				w += 4
				if w >u lim then
					res = 0
					ret
				end
				c1 = mem8[cur + 1]
				if c1 <u 0x80 then
					res = 0
					ret
				end
				if c1 >u 0xbf then
					res = 0
					ret
				end
				if c0 == 0xf0 then
					if c1 <u 0x90 then
						res = 0
						ret
					end
				elseif c0 == 0xf4 then
					if c1 >=u 0x90 then
						res = 0
						ret
					end
				end
				c1 = mem8[cur + 2]
				c1 &= 0xc0
				if c1 ~= 0x80 then
					res = 0
					ret
				end
				c1 = mem8[cur + 3]
				c1 &= 0xc0
				if c1 ~= 0x80 then
					res = 0
					ret
				end
				cur = w
			else
				res = 0
				ret
			end
		end
		res = 1
		ret
	end

// _toml_scale_f64_bits(mant: arg0, eff_exp: arg1, neg: arg2) -> IEEE-754 f64 bits in ret0
// 6-ABI portable! Clinger 1-op exact fast path for mant < 2^53 && -22 <= exp <= 22.
_toml_scale_f64_bits:
	do
		let mant @ abi.arg0, exp @ abi.arg1, neg @ abi.arg2
		let idx @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		if mant == 0 then
			res := neg
			res <<= 63
			ret
		end
		// Strip trailing decimal zeros when exp != 0 so e.g. 9007199254740993.0
		// reduces to (9007199254740993, exp=0) and converts in 1 exact RNE step!
		while exp ~= 0 do
			t0 = mant
			t0 &= 1
			if t0 ~= 0 then
				break
			end
			if_arch aarch64
				mov @t1, 10
				udiv @t0, @mant, @t1
				msub @idx, @t0, @t1, @mant
			elseif_arch x86_64
				mov @t1, rdx
				mov rax, @mant
				xor edx, edx
				mov @t0, 10
				div @t0
				mov @idx, rdx
				mov rdx, @t1
				mov @t0, rax
			end
			if idx ~= 0 then
				break
			end
			mant = t0
			exp += 1
		end
		if exp >s 308 then
			movi @res, 0x7ff0000000000000
			if neg ~= 0 then
				movi @t0, 0x8000000000000000
				res |= t0
			end
			ret
		end
		t0 = -345
		if exp <s t0 then
			res := neg
			res <<= 63
			ret
		end

		// Convert u64 mant -> farg0 (d0 / xmm0)
		if_arch aarch64
			ucvtf d0, @mant
		elseif_arch x86_64
			test @mant, @mant
			js .u64_hi
			cvtsi2sd xmm0, @mant
			jmp .got_d0
			.u64_hi:
			mov @t0, @mant
			mov @t1, @mant
			and @t1, 1
			shr @t0, 1
			or @t0, @t1
			cvtsi2sd xmm0, @t0
			addsd xmm0, xmm0
			.got_d0:
		end

		if exp == 0 then
			goto .fin
		end

		// Clinger exact 1-op fast path: mant < 2^53 && -22 <= exp <= 22
		movi @t0, 0x0020000000000000
		if mant <u t0 then
			t0 = -22
			if exp >=s t0 then
				if exp <=s 22 then
					addr.near @t1, _toml_pow10_23
					if exp >s 0 then
						idx = exp
						idx <<= 3
						t1 += idx
						if_arch aarch64
							ldr d1, [@t1]
							fmul d0, d0, d1
						elseif_arch x86_64
							mulsd xmm0, [@t1]
						end
					else
						idx = exp
						idx = -idx
						idx <<= 3
						t1 += idx
						if_arch aarch64
							ldr d1, [@t1]
							fdiv d0, d0, d1
						elseif_arch x86_64
							divsd xmm0, [@t1]
						end
					end
					goto .fin
				end
			end
		end

		addr.near @t1, _toml_pow10_tbl
		if exp >s 0 then
			idx = 0
			while exp >u 0 do
				t0 = exp
				t0 &= 1
				if t0 ~= 0 then
					t0 = idx
					t0 <<= 3
					t0 += t1
					if_arch aarch64
						ldr d1, [@t0]
						fmul d0, d0, d1
					elseif_arch x86_64
						mulsd xmm0, [@t0]
					end
				end
				exp >>= 1
				idx += 1
			end
		else
			exp = -exp
			if exp >u 256 then
				if_arch aarch64
					ldr d1, [@t1, 64]
					fdiv d0, d0, d1
				elseif_arch x86_64
					divsd xmm0, [@t1 + 64]
				end
				exp -= 256
			end
			idx = 0
			while exp >u 0 do
				t0 = exp
				t0 &= 1
				if t0 ~= 0 then
					t0 = idx
					t0 <<= 3
					t0 += t1
					if_arch aarch64
						ldr d1, [@t0]
						fdiv d0, d0, d1
					elseif_arch x86_64
						divsd xmm0, [@t0]
					end
				end
				exp >>= 1
				idx += 1
			end
		end

		.fin:
		if_arch aarch64
			fmov @res, d0
		elseif_arch x86_64
			movq @res, xmm0
		end
		if neg ~= 0 then
			movi @t0, 0x8000000000000000
			res ^= t0
		end
		ret
	end

// parse_datetime(ptr: arg0, len: arg1, out: arg2) -> 1 if valid RFC 3339 TOML v1.0 date/time, else 0
parse_datetime:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let cur @ abi.s0, lim @ abi.s1, out @ abi.s2, yr @ abi.s3, mo @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		if a0 == 0 then
			r0 = 0
			ret
		end
		if a2 == 0 then
			r0 = 0
			ret
		end
		if a1 <u 8 then
			r0 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			cur = a0
			lim = a0
			lim += a1
			out = a2

			// Zero 16-byte TomlDateTime
			t0 = 0
			mem64[out + 0] = t0
			mem64[out + 8] = t0

			// Check Local Time: HH:MM:SS[.frac] (byte 2 == ':')
			t0 = mem8[cur + 2]
			if t0 == 58 then
				yr = TOML_KV_LOCAL_TIME
				goto .parse_time
			end

			// Must start with Date: YYYY-MM-DD (len >= 10)
			if a1 <u 10 then
				goto .fail
			end
			t0 = mem8[cur + 4]
			if t0 ~= 45 then
				goto .fail
			end
			t0 = mem8[cur + 7]
			if t0 ~= 45 then
				goto .fail
			end

			// SWAR 4-digit year validation
			t0:32 = mem32[cur]
			movi @a3, 0xf0f0f0f0
			movi @t1, 0x30303030
			a2 = t0
			a2 &= a3
			if a2 ~= t1 then
				goto .fail
			end
			movi @a2, 0x06060606
			a2 += t0
			a2 &= a3
			if a2 ~= t1 then
				goto .fail
			end
			// Compute year = d0*1000 + d1*100 + d2*10 + d3
			t0 -= t1
			yr = t0
			yr &= 0xff
			a2 = yr
			yr <<= 3
			a2 <<= 1
			yr += a2
			a2 = t0
			a2 >>= 8
			a2 &= 0xff
			yr += a2
			a2 = yr
			yr <<= 3
			a2 <<= 1
			yr += a2
			a2 = t0
			a2 >>= 16
			a2 &= 0xff
			yr += a2
			a2 = yr
			yr <<= 3
			a2 <<= 1
			yr += a2
			a2 = t0
			a2 >>= 24
			yr += a2

			// SWAR 2-digit month at cur+5
			t0 = mem16[cur + 5]
			movi @a0, 0xf0f0
			movi @a1, 0x3030
			a2 = t0
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			movi @t1, 0x0606
			a2 = t0
			a2 += t1
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			mo = t0
			mo &= 0x0f
			a2 = mo
			mo <<= 3
			a2 <<= 1
			mo += a2
			t0 >>= 8
			t0 &= 0x0f
			mo += t0
			if mo == 0 then
				goto .fail
			end
			if mo >u 12 then
				goto .fail
			end

			// SWAR 2-digit day at cur+8
			t0 = mem16[cur + 8]
			a2 = t0
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a2 = t0
			a2 += t1
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a3 = t0
			a3 &= 0x0f
			a2 = a3
			a3 <<= 3
			a2 <<= 1
			a3 += a2
			t0 >>= 8
			t0 &= 0x0f
			a3 += t0
			if a3 == 0 then
				goto .fail
			end

			// Calendar days-in-month & leap year check
			addr.near @t1, _toml_days_in_month
			t0 = mo
			t0 -= 1
			t0 = mem8[t1 + t0]
			if mo == 2 then
				a2 = yr
				a2 &= 3
				if a2 == 0 then
					// Exact q = yr / 100 for yr in 0..9999 via (yr * 41944) >> 22
					a2 = yr
					movi @t1, 41944
					a2 *= t1
					a2 >>= 22
					t1 = 100
					t1 *= a2
					if t1 ~= yr then
						t0 = 29
					else
						a2 &= 3
						if a2 == 0 then
							t0 = 29
						end
					end
				end
			end
			if a3 >u t0 then
				goto .fail
			end

			mem16[out + TomlDateTime.year] = yr
			mem8[out + TomlDateTime.month] = mo
			mem8[out + TomlDateTime.day]   = a3
			cur += 10

			// Pure Local Date?
			if cur == lim then
				t0 = TOML_KV_LOCAL_DATE
				mem8[out + TomlDateTime.kind] = t0
				r0 = 1
				goto .done
			end

			// Date-Time separator: 'T' (84), 't' (116), or ' ' (32)
			t0 = mem8[cur]
			if t0 ~= 84 then
				if t0 ~= 116 then
					if t0 ~= 32 then
						goto .fail
					end
				end
			end
			cur += 1
			yr = TOML_KV_LOCAL_DT

			.parse_time:
			// Need at least 8 bytes: HH:MM:SS
			t0 = lim
			t0 -= cur
			if t0 <u 8 then
				goto .fail
			end
			t0 = mem8[cur + 2]
			if t0 ~= 58 then
				goto .fail
			end
			t0 = mem8[cur + 5]
			if t0 ~= 58 then
				goto .fail
			end

			// Hour (00..23)
			movi @a0, 0xf0f0
			movi @a1, 0x3030
			movi @t1, 0x0606
			t0 = mem16[cur]
			a2 = t0
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a2 = t0
			a2 += t1
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a3 = t0
			a3 &= 0x0f
			a2 = a3
			a3 <<= 3
			a2 <<= 1
			a3 += a2
			t0 >>= 8
			t0 &= 0x0f
			a3 += t0
			if a3 >u 23 then
				goto .fail
			end
			mem8[out + TomlDateTime.hour] = a3

			// Minute (00..59)
			t0 = mem16[cur + 3]
			a2 = t0
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a2 = t0
			a2 += t1
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a3 = t0
			a3 &= 0x0f
			a2 = a3
			a3 <<= 3
			a2 <<= 1
			a3 += a2
			t0 >>= 8
			t0 &= 0x0f
			a3 += t0
			if a3 >u 59 then
				goto .fail
			end
			mem8[out + TomlDateTime.minute] = a3

			// Second (00..60; leap second 60 permitted per RFC 3339 & TOML v1.0)
			t0 = mem16[cur + 6]
			a2 = t0
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a2 = t0
			a2 += t1
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a3 = t0
			a3 &= 0x0f
			a2 = a3
			a3 <<= 3
			a2 <<= 1
			a3 += a2
			t0 >>= 8
			t0 &= 0x0f
			a3 += t0
			if a3 >u 60 then
				goto .fail
			end
			mem8[out + TomlDateTime.second] = a3
			cur += 8

			// Optional fractional seconds .digits
			if cur <u lim then
				t0 = mem8[cur]
				if t0 == 46 then
					cur += 1
					a2 = 0
					a3 = 0
					while cur <u lim do
						t0 = mem8[cur]
						t0 -= 48
						if t0 >u 9 then
							break
						end
						if a3 <u 9 then
							t1 = a2
							a2 <<= 3
							t1 <<= 1
							a2 += t1
							a2 += t0
						end
						a3 += 1
						cur += 1
					end
					if a3 == 0 then
						goto .fail
					end
					while a3 <u 9 do
						t1 = a2
						a2 <<= 3
						t1 <<= 1
						a2 += t1
						a3 += 1
					end
					mem32[out + TomlDateTime.nsec] = a2
				end
			end

			if cur == lim then
				mem8[out + TomlDateTime.kind] = yr
				r0 = 1
				goto .done
			end

			// Timezone only allowed on DateTime (not Local Time)
			if yr == TOML_KV_LOCAL_TIME then
				goto .fail
			end

			t0 = mem8[cur]
			if t0 == 90 then
				cur += 1
				if cur ~= lim then
					goto .fail
				end
				t0 = 1
				mem8[out + TomlDateTime.tz_is_z] = t0
				t0 = TOML_KV_OFFSET_DT
				mem8[out + TomlDateTime.kind] = t0
				r0 = 1
				goto .done
			end
			if t0 == 122 then
				cur += 1
				if cur ~= lim then
					goto .fail
				end
				t0 = 1
				mem8[out + TomlDateTime.tz_is_z] = t0
				t0 = TOML_KV_OFFSET_DT
				mem8[out + TomlDateTime.kind] = t0
				r0 = 1
				goto .done
			end

			// [+-]HH:MM (exact 6 bytes remaining)
			mo = 0
			if t0 == 45 then
				mo = 1
			elseif t0 ~= 43 then
				goto .fail
			end
			cur += 1
			t0 = lim
			t0 -= cur
			if t0 ~= 5 then
				goto .fail
			end
			t0 = mem8[cur + 2]
			if t0 ~= 58 then
				goto .fail
			end

			// TZ Hour (00..23)
			movi @a0, 0xf0f0
			movi @a1, 0x3030
			movi @t1, 0x0606
			t0 = mem16[cur]
			a2 = t0
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a2 = t0
			a2 += t1
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a3 = t0
			a3 &= 0x0f
			a2 = a3
			a3 <<= 3
			a2 <<= 1
			a3 += a2
			t0 >>= 8
			t0 &= 0x0f
			a3 += t0
			if a3 >u 23 then
				goto .fail
			end

			// TZ Minute (00..59)
			t0 = mem16[cur + 3]
			a2 = t0
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			a2 = t0
			a2 += t1
			a2 &= a0
			if a2 ~= a1 then
				goto .fail
			end
			t1 = t0
			t1 &= 0x0f
			a2 = t1
			t1 <<= 3
			a2 <<= 1
			t1 += a2
			t0 >>= 8
			t0 &= 0x0f
			t1 += t0
			if t1 >u 59 then
				goto .fail
			end

			a2 = 60
			a3 *= a2
			a3 += t1
			if mo ~= 0 then
				a3 = -a3
			end
			mem16[out + TomlDateTime.tz_offset] = a3
			t0 = TOML_KV_OFFSET_DT
			mem8[out + TomlDateTime.kind] = t0
			r0 = 1
			goto .done

			.fail:
			r0 = 0
			.done:
		end
		ret
	end

// _toml_scan_basic_esc(cur_after_bs: arg0, end: arg1, allow_ml: arg2) -> (new_cur_or_0: ret0, line_inc: ret1)
_toml_scan_basic_esc:
	do
		let cur @ abi.arg0, lim @ abi.arg1, allow_ml @ abi.arg2
		let lut @ abi.arg3
		let cb @ abi.t0, tmp @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if cur >=u lim then
			r0 = 0
			r1 = 0
			ret
		end
		cb = mem8[cur]
		match cb
			when 34, 92, 98, 102, 110, 114, 116 then
				cur += 1
				r0 := cur
				r1 = 0
				ret
			when 117 then
				// \uXXXX
				cur += 1
				tmp = cur
				tmp += 4
				if tmp >u lim then
					r0 = 0
					r1 = 0
					ret
				end
				addr.near @lut, _toml_lut_hex
				allow_ml = 0
				while cur <u tmp do
					cb = mem8[cur]
					cb = mem8[lut + cb]
					if cb >=u 16 then
						r0 = 0
						r1 = 0
						ret
					end
					allow_ml <<= 4
					allow_ml |= cb
					cur += 1
				end
				tmp = 0xd800
				if allow_ml >=u tmp then
					tmp = 0xdfff
					if allow_ml <=u tmp then
						r0 = 0
						r1 = 0
						ret
					end
				end
				r0 := cur
				r1 = 0
				ret
			when 85 then
				// \UXXXXXXXX
				cur += 1
				tmp = cur
				tmp += 8
				if tmp >u lim then
					r0 = 0
					r1 = 0
					ret
				end
				addr.near @lut, _toml_lut_hex
				allow_ml = 0
				while cur <u tmp do
					cb = mem8[cur]
					cb = mem8[lut + cb]
					if cb >=u 16 then
						r0 = 0
						r1 = 0
						ret
					end
					allow_ml <<= 4
					allow_ml |= cb
					cur += 1
				end
				movi @tmp, 0x10ffff
				if allow_ml >u tmp then
					r0 = 0
					r1 = 0
					ret
				end
				tmp = 0xd800
				if allow_ml >=u tmp then
					tmp = 0xdfff
					if allow_ml <=u tmp then
						r0 = 0
						r1 = 0
						ret
					end
				end
				r0 := cur
				r1 = 0
				ret
		end

		if allow_ml ~= 0 then
			while cur <u lim do
				cb = mem8[cur]
				if cb == 32 then
					cur += 1
				elseif cb == 9 then
					cur += 1
				else
					break
				end
			end
			if cur <u lim then
				cb = mem8[cur]
				if cb == 10 then
					cur += 1
					r0 := cur
					r1 = 1
					ret
				elseif cb == 13 then
					cur += 1
					if cur <u lim then
						cb = mem8[cur]
						if cb == 10 then
							cur += 1
							r0 := cur
							r1 = 1
							ret
						end
					end
				end
			end
		end
		r0 = 0
		r1 = 0
		ret
	end

// _toml_parse_key_slow(cur: arg0, end: arg1, ev: arg2) -> new_cur_or_0: ret0
// Handles quoted ("..." or '...'), bare, and dotted keys; writes ev.key_ptr & ev.key_len.
_toml_parse_key_slow:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, ev @ abi.s2, lut @ abi.s3, seg_cnt @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(k_start: u64, k_end: u64, q_start: u64, q_len: u64, is_q: u64), align 16
			cur = a0
			lim = a1
			ev = a2
			addr.near @lut, _toml_lut_char
			seg_cnt = 0
			mem64[stack + frame.k_start] = cur
			mem64[stack + frame.k_end] = cur
			tmp = 0
			mem64[stack + frame.q_start] = tmp
			mem64[stack + frame.q_len] = tmp
			mem64[stack + frame.is_q] = tmp

			while cur <u lim do
				cb = mem8[cur]
				if cb == 34 then
					cur += 1
					if seg_cnt == 0 then
						mem64[stack + frame.q_start] = cur
						tmp = 1
						mem64[stack + frame.is_q] = tmp
					end
					a2 = 0
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 64
						if tmp == 0 then
							cur += 1
							continue
						end
						if cb == 34 then
							if seg_cnt == 0 then
								tmp = cur
								cb = mem64[stack + frame.q_start]
								tmp -= cb
								mem64[stack + frame.q_len] = tmp
							end
							cur += 1
							a2 = 1
							break
						elseif cb == 92 then
							cur += 1
							a0 = cur
							a1 = lim
							a2 = 0
							invoke _toml_scan_basic_esc
							if r0 == 0 then
								a2 = 0
								break
							end
							cur = r0
							a2 = 0
						elseif cb >=u 0x80 then
							a0 = cur
							a1 = lim
							invoke _toml_scan_utf8_char
							if r0 == 0 then
								a2 = 0
								break
							end
							cur = r0
							a2 = 0
						else
							a2 = 0
							break
						end
					end
					if a2 == 0 then
						r0 = 0
						goto .done
					end
					seg_cnt += 1
					mem64[stack + frame.k_end] = cur
				elseif cb == 39 then
					cur += 1
					if seg_cnt == 0 then
						mem64[stack + frame.q_start] = cur
						tmp = 1
						mem64[stack + frame.is_q] = tmp
					end
					a2 = 0
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 128
						if tmp == 0 then
							cur += 1
							continue
						end
						if cb == 39 then
							if seg_cnt == 0 then
								tmp = cur
								cb = mem64[stack + frame.q_start]
								tmp -= cb
								mem64[stack + frame.q_len] = tmp
							end
							cur += 1
							a2 = 1
							break
						elseif cb >=u 0x80 then
							a0 = cur
							a1 = lim
							invoke _toml_scan_utf8_char
							if r0 == 0 then
								a2 = 0
								break
							end
							cur = r0
							a2 = 0
						else
							a2 = 0
							break
						end
					end
					if a2 == 0 then
						r0 = 0
						goto .done
					end
					seg_cnt += 1
					mem64[stack + frame.k_end] = cur
				else
					a2 = cur
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 1
						if tmp == 0 then
							break
						end
						cur += 1
					end
					if cur == a2 then
						r0 = 0
						goto .done
					end
					seg_cnt += 1
					mem64[stack + frame.k_end] = cur
				end

				// Check for optional hws + '.'
				a2 = cur
				while a2 <u lim do
					cb = mem8[a2]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					a2 += 1
				end
				if a2 <u lim then
					cb = mem8[a2]
					if cb == 46 then
						a2 += 1
						while a2 <u lim do
							cb = mem8[a2]
							tmp = mem8[lut + cb]
							tmp &= 8
							if tmp == 0 then
								break
							end
							a2 += 1
						end
						if a2 >=u lim then
							r0 = 0
							goto .done
						end
						cur = a2
						continue
					end
				end
				break
			end

			if seg_cnt == 0 then
				r0 = 0
				goto .done
			end

			tmp = mem64[stack + frame.is_q]
			if seg_cnt == 1 then
				if tmp ~= 0 then
					tmp = mem64[stack + frame.q_start]
					mem64[ev + TomlEvent.key_ptr] = tmp
					tmp = mem64[stack + frame.q_len]
					mem64[ev + TomlEvent.key_len] = tmp
					r0 = cur
					goto .done
				end
			end

			tmp = mem64[stack + frame.k_start]
			cb = mem64[stack + frame.k_end]
			cb -= tmp
			mem64[ev + TomlEvent.key_ptr] = tmp
			mem64[ev + TomlEvent.key_len] = cb
			r0 = cur
			.done:
		end
		ret
	end

// _toml_parse_ml_str(cur: arg0, end: arg1, ev: arg2, is_lit: arg3) -> (new_cur_or_0: ret0, line_inc: ret1)
// cur points to the first quote of """ or '''.
_toml_parse_ml_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, ev @ abi.s2, ln_inc @ abi.s3, qch @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(v_start: u64, is_lit: u64), align 16
			cur = a0
			lim = a1
			ev = a2
			mem64[stack + frame.is_lit] = a3
			ln_inc = 0
			qch = 34
			if a3 ~= 0 then
				qch = 39
			end
			cur += 3
			// Trim immediate leading newline (\n or \r\n)
			if cur <u lim then
				cb = mem8[cur]
				if cb == 10 then
					cur += 1
					ln_inc += 1
				elseif cb == 13 then
					tmp = cur
					tmp += 1
					if tmp <u lim then
						cb = mem8[tmp]
						if cb == 10 then
							cur += 2
							ln_inc += 1
						end
					end
				end
			end
			mem64[stack + frame.v_start] = cur

			while cur <u lim do
				cb = mem8[cur]
				if cb == qch then
					a3 = 0
					tmp = cur
					while tmp <u lim do
						cb = mem8[tmp]
						if cb ~= qch then
							break
						end
						a3 += 1
						tmp += 1
					end
					if a3 >=u 3 then
						if a3 >u 5 then
							goto .fail
						end
						a3 -= 3
						cur += a3
						tmp = mem64[stack + frame.v_start]
						cb = cur
						cb -= tmp
						mem64[ev + TomlEvent.val_ptr] = tmp
						mem64[ev + TomlEvent.val_len] = cb
						cur += 3
						r0 = cur
						r1 = ln_inc
						goto .done
					end
					cur += a3
				elseif cb == 10 then
					cur += 1
					ln_inc += 1
				elseif cb == 13 then
					cur += 1
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb ~= 10 then
						goto .fail
					end
					cur += 1
					ln_inc += 1
				elseif cb == 92 then
					tmp = mem64[stack + frame.is_lit]
					if tmp == 0 then
						cur += 1
						a0 = cur
						a1 = lim
						a2 = 1
						invoke _toml_scan_basic_esc
						if r0 == 0 then
							goto .fail
						end
						cur = r0
						ln_inc += r1
					else
						cur += 1
					end
				elseif cb >=u 0x80 then
					a0 = cur
					a1 = lim
					invoke _toml_scan_utf8_char
					if r0 == 0 then
						goto .fail
					end
					cur = r0
				else
					if cb <u 32 then
						if cb ~= 9 then
							goto .fail
						end
					elseif cb == 0x7f then
						goto .fail
					end
					cur += 1
				end
			end

			.fail:
			r0 = 0
			r1 = ln_inc
			.done:
		end
		ret
	end

// _toml_parse_num_or_dt(cur: arg0, end: arg1, ev: arg2) -> (new_cur_or_0: ret0, kind: ret1)
// Parses: radix ints (0x/0o/0b lowercase only), decimal ints (strict leading-zero & i64 overflow),
// floats (including inf/nan), and RFC 3339 date/times (TOML_KV_*_DT / DATE / TIME).
_toml_parse_num_or_dt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, ev @ abi.s2, acc @ abi.s3, fl @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(v_start: u64, mant: u64, sig_d: u64, dec_exp: u64, exp_val: u64, dt_buf: u8[16]), align 16
			cur = a0
			lim = a1
			ev = a2
			mem64[stack + frame.v_start] = cur
			fl = 0

			if cur >=u lim then
				goto .fail
			end

			// 1. Check DateTime first (starts with 2 digits + ':' or 4 digits + '-')
			cb = mem8[cur]
			if cb >=u 48 then
				if cb <=u 57 then
					tmp = lim
					tmp -= cur
					a3 = 0
					if tmp >=u 8 then
						a0 = mem8[cur + 2]
						if a0 == 58 then
							a0 = mem8[cur + 1]
							a0 -= 48
							if a0 <=u 9 then
								a3 = 1
							end
						elseif tmp >=u 10 then
							a0 = mem8[cur + 4]
							if a0 == 45 then
								a0 = mem8[cur + 1]
								a0 -= 48
								if a0 <=u 9 then
									a0 = mem8[cur + 2]
									a0 -= 48
									if a0 <=u 9 then
										a0 = mem8[cur + 3]
										a0 -= 48
										if a0 <=u 9 then
											a3 = 1
										end
									end
								end
							end
						end
					end
					if a3 ~= 0 then
						// Scan datetime span until delimiter (allowing single space between date & time!)
						addr.near @a2, _toml_lut_char
						a3 = cur
						while a3 <u lim do
							cb = mem8[a3]
							tmp = mem8[a2 + cb]
							tmp &= 2
							if tmp ~= 0 then
								// Allow ' ' at offset 10 if followed by digit (YYYY-MM-DD HH:MM:SS)
								if cb == 32 then
									tmp = a3
									tmp -= cur
									if tmp == 10 then
										tmp = a3
										tmp += 1
										if tmp <u lim then
											cb = mem8[tmp]
											if cb >=u 48 then
												if cb <=u 57 then
													a3 += 1
													continue
												end
											end
										end
									end
								end
								break
							end
							a3 += 1
						end
						acc = a3
						a0 = cur
						a1 = acc
						a1 -= cur
						addr_stack @a2, frame.dt_buf
						invoke parse_datetime
						if r0 == 0 then
							goto .fail
						end
						mem64[ev + TomlEvent.val_ptr] = cur
						tmp = acc
						tmp -= cur
						mem64[ev + TomlEvent.val_len] = tmp
						addr_stack @a2, frame.dt_buf
						r1 = mem8[a2 + TomlDateTime.kind]
						r0 = acc
						goto .done
					end
				end
			end

			// 2. Optional sign (+/-)
			cb = mem8[cur]
			if cb == 45 then
				fl = 3
				cur += 1
			elseif cb == 43 then
				fl = 2
				cur += 1
			end
			if cur >=u lim then
				goto .fail
			end

			cb = mem8[cur]
			// Special float: inf / nan
			if cb == 105 then
				tmp = cur
				tmp += 3
				if tmp >u lim then
					goto .fail
				end
				a0 = mem8[cur + 1]
				if a0 ~= 110 then
					goto .fail
				end
				a0 = mem8[cur + 2]
				if a0 ~= 102 then
					goto .fail
				end
				cur = tmp
				movi @acc, 0x7ff0000000000000
				tmp = fl
				tmp &= 1
				if tmp ~= 0 then
					movi @a0, 0x8000000000000000
					acc |= a0
				end
				mem64[ev + TomlEvent.int_val] = acc
				r0 = cur
				r1 = TOML_KV_FLOAT
				goto .done
			end
			if cb == 110 then
				tmp = cur
				tmp += 3
				if tmp >u lim then
					goto .fail
				end
				a0 = mem8[cur + 1]
				if a0 ~= 97 then
					goto .fail
				end
				a0 = mem8[cur + 2]
				if a0 ~= 110 then
					goto .fail
				end
				cur = tmp
				movi @acc, 0x7ff8000000000000
				tmp = fl
				tmp &= 1
				if tmp ~= 0 then
					movi @a0, 0x8000000000000000
					acc |= a0
				end
				mem64[ev + TomlEvent.int_val] = acc
				r0 = cur
				r1 = TOML_KV_FLOAT
				goto .done
			end

			// 3. Radix integers: ONLY lowercase 0x, 0o, 0b (unsigned only)
			if fl == 0 then
				if cb == 48 then
					tmp = cur
					tmp += 1
					if tmp <u lim then
						cb = mem8[tmp]
						a2 = 0
						if cb == 120 then
							a2 = 16
						elseif cb == 111 then
							a2 = 8
						elseif cb == 98 then
							a2 = 2
						end
						if a2 ~= 0 then
							cur += 2
							acc = 0
							a1 = 0
							a3 = 1
							addr.near @a0, _toml_lut_hex
							while cur <u lim do
								cb = mem8[cur]
								if cb == 95 then
									if a3 ~= 0 then
										goto .fail
									end
									a3 = 1
									cur += 1
									continue
								end
								cb = mem8[a0 + cb]
								if cb >=u a2 then
									break
								end
								if a2 == 16 then
									tmp = acc
									tmp >>= 60
									if tmp ~= 0 then
										goto .fail
									end
									acc <<= 4
								elseif a2 == 8 then
									tmp = acc
									tmp >>= 61
									if tmp ~= 0 then
										goto .fail
									end
									acc <<= 3
								else
									tmp = acc
									tmp >>= 63
									if tmp ~= 0 then
										goto .fail
									end
									acc <<= 1
								end
								acc |= cb
								a1 += 1
								a3 = 0
								cur += 1
							end
							if a1 == 0 then
								goto .fail
							end
							if a3 ~= 0 then
								goto .fail
							end
							if acc <s 0 then
								goto .fail
							end
							mem64[ev + TomlEvent.int_val] = acc
							r0 = cur
							r1 = TOML_KV_INT
							goto .done
						end
					end
				end
			end

			// 4. Decimal int or float (strict leading-zero check!)
			cb = mem8[cur]
			if cb <u 48 then
				goto .fail
			end
			if cb >u 57 then
				goto .fail
			end
			if cb == 48 then
				tmp = cur
				tmp += 1
				if tmp <u lim then
					a0 = mem8[tmp]
					// Leading zero cannot be followed by digit or '_'
					if a0 == 95 then
						goto .fail
					end
					if a0 >=u 48 then
						if a0 <=u 57 then
							goto .fail
						end
					end
				end
			end

			acc = 0
			a1 = 0
			a3 = 1
			tmp = 0
			mem64[stack + frame.mant] = tmp
			mem64[stack + frame.sig_d] = tmp
			mem64[stack + frame.dec_exp] = tmp
			mem64[stack + frame.exp_val] = tmp
			// fl bit 2 = int_overflow
			movi @a0, 922337203685477580
			while cur <u lim do
				cb = mem8[cur]
				if cb == 95 then
					if a3 ~= 0 then
						goto .fail
					end
					a3 = 1
					cur += 1
					continue
				end
				cb -= 48
				if cb >u 9 then
					break
				end
				// Check i64 overflow for integer path
				if acc >u a0 then
					fl |= 4
				elseif acc == a0 then
					tmp = fl
					tmp &= 1
					tmp += 7
					if cb >u tmp then
						fl |= 4
					end
				end
				tmp = acc
				acc <<= 3
				tmp <<= 1
				acc += tmp
				acc += cb
				// Float significand (up to 19 digits)
				tmp = mem64[stack + frame.sig_d]
				if tmp == 0 then
					if cb ~= 0 then
						mem64[stack + frame.mant] = cb
						tmp = 1
						mem64[stack + frame.sig_d] = tmp
					end
				elseif tmp <u 19 then
					a2 = mem64[stack + frame.mant]
					tmp = a2
					a2 <<= 3
					tmp <<= 1
					a2 += tmp
					a2 += cb
					mem64[stack + frame.mant] = a2
					tmp = mem64[stack + frame.sig_d]
					tmp += 1
					mem64[stack + frame.sig_d] = tmp
				else
					a2 = mem64[stack + frame.dec_exp]
					tmp = 10000
					if a2 <s tmp then
						a2 += 1
						mem64[stack + frame.dec_exp] = a2
					end
				end
				a1 += 1
				a3 = 0
				cur += 1
			end
			if a1 == 0 then
				goto .fail
			end
			if a3 ~= 0 then
				goto .fail
			end

			// Check for '.' or 'e'/'E' -> float
			a2 = 0
			if cur <u lim then
				cb = mem8[cur]
				if cb == 46 then
					a2 = 1
				elseif cb == 101 then
					a2 = 1
				elseif cb == 69 then
					a2 = 1
				end
			end

			if a2 == 0 then
				// Pure decimal integer
				tmp = fl
				tmp &= 4
				if tmp ~= 0 then
					goto .fail
				end
				tmp = fl
				tmp &= 1
				if tmp ~= 0 then
					acc = -acc
				end
				mem64[ev + TomlEvent.int_val] = acc
				r0 = cur
				r1 = TOML_KV_INT
				goto .done
			end

			// Fractional part
			if cur <u lim then
				cb = mem8[cur]
				if cb == 46 then
					cur += 1
					a1 = 0
					a3 = 1
					while cur <u lim do
						cb = mem8[cur]
						if cb == 95 then
							if a3 ~= 0 then
								goto .fail
							end
							a3 = 1
							cur += 1
							continue
						end
						cb -= 48
						if cb >u 9 then
							break
						end
						tmp = mem64[stack + frame.sig_d]
						if tmp == 0 then
							if cb == 0 then
								a2 = mem64[stack + frame.dec_exp]
								tmp = -10000
								if a2 >s tmp then
									a2 -= 1
									mem64[stack + frame.dec_exp] = a2
								end
							else
								mem64[stack + frame.mant] = cb
								tmp = 1
								mem64[stack + frame.sig_d] = tmp
								a2 = mem64[stack + frame.dec_exp]
								a2 -= 1
								mem64[stack + frame.dec_exp] = a2
							end
						elseif tmp <u 19 then
							a2 = mem64[stack + frame.mant]
							tmp = a2
							a2 <<= 3
							tmp <<= 1
							a2 += tmp
							a2 += cb
							mem64[stack + frame.mant] = a2
							tmp = mem64[stack + frame.sig_d]
							tmp += 1
							mem64[stack + frame.sig_d] = tmp
							a2 = mem64[stack + frame.dec_exp]
							a2 -= 1
							mem64[stack + frame.dec_exp] = a2
						end
						a1 += 1
						a3 = 0
						cur += 1
					end
					if a1 == 0 then
						goto .fail
					end
					if a3 ~= 0 then
						goto .fail
					end
				end
			end

			// Exponent part
			if cur <u lim then
				cb = mem8[cur]
				a2 = 0
				if cb == 101 then
					a2 = 1
				elseif cb == 69 then
					a2 = 1
				end
				if a2 ~= 0 then
					cur += 1
					if cur >=u lim then
						goto .fail
					end
					a2 = 0
					cb = mem8[cur]
					if cb == 45 then
						a2 = 1
						cur += 1
					elseif cb == 43 then
						cur += 1
					end
					acc = 0
					a1 = 0
					a3 = 1
					while cur <u lim do
						cb = mem8[cur]
						if cb == 95 then
							if a3 ~= 0 then
								goto .fail
							end
							a3 = 1
							cur += 1
							continue
						end
						cb -= 48
						if cb >u 9 then
							break
						end
						tmp = 10000
						if acc <u tmp then
							tmp = acc
							acc <<= 3
							tmp <<= 1
							acc += tmp
							acc += cb
						end
						a1 += 1
						a3 = 0
						cur += 1
					end
					if a1 == 0 then
						goto .fail
					end
					if a3 ~= 0 then
						goto .fail
					end
					if a2 ~= 0 then
						acc = -acc
					end
					mem64[stack + frame.exp_val] = acc
				end
			end

			a0 = mem64[stack + frame.mant]
			a1 = mem64[stack + frame.dec_exp]
			tmp = mem64[stack + frame.exp_val]
			a1 += tmp
			a2 = fl
			a2 &= 1
			invoke _toml_scale_f64_bits
			mem64[ev + TomlEvent.int_val] = r0
			r0 = cur
			r1 = TOML_KV_FLOAT
			goto .done

			.fail:
			r0 = 0
			r1 = TOML_ERR
			.done:
		end
		ret
	end

// init(p: arg0, src: arg1, len: arg2)
init:
	do
		let p @ abi.arg0, src @ abi.arg1, len @ abi.arg2
		let t0 @ abi.t0

		if p == 0 then
			ret
		end
		mem64[p + TomlParser.src] = src
		mem64[p + TomlParser.len] = len
		t0 = 0
		mem64[p + TomlParser.pos] = t0
		t0 = 1
		mem64[p + TomlParser.line] = t0
		ret
	end

// unescape(src: arg0, len: arg1, dst: arg2, cap: arg3) -> (written: ret0, ok: ret1)
// Fast register-resident bulk-copy unescaper (8-byte word copies between '\').
unescape:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, out @ abi.s2, out_lim @ abi.s3, out_base @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		if a1 == 0 then
			r0 = 0
			r1 = 1
			ret
		end
		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if a2 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			cur = a0
			lim = a0
			lim += a1
			out = a2
			out_base = a2
			out_lim = a2
			out_lim += a3

			while cur <u lim do
				// Scan clean run until '\'
				a0 = cur
				while cur <u lim do
					cb = mem8[cur]
					if cb == 92 then
						break
					end
					cur += 1
				end
				// Bulk-copy [a0, cur) -> out
				a1 = cur
				a1 -= a0
				if a1 >u 0 then
					tmp = out_lim
					tmp -= out
					if a1 >u tmp then
						goto .fail
					end
					while a1 >=u 8 do
						tmp = mem64[a0]
						mem64[out] = tmp
						a0 += 8
						out += 8
						a1 -= 8
					end
					while a1 >u 0 do
						cb = mem8[a0]
						mem8[out] = cb
						a0 += 1
						out += 1
						a1 -= 1
					end
				end
				if cur >=u lim then
					break
				end

				// Handle escape at '\'
				cur += 1
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				cur += 1
				match cb
					when 34 then
						cb = 34
					when 92 then
						cb = 92
					when 98 then
						cb = 8
					when 102 then
						cb = 12
					when 110 then
						cb = 10
					when 114 then
						cb = 13
					when 116 then
						cb = 9
					when 117, 85 then
						a2 = 4
						if cb == 85 then
							a2 = 8
						end
						tmp = cur
						tmp += a2
						if tmp >u lim then
							goto .fail
						end
						addr.near @a1, _toml_lut_hex
						a0 = 0
						while cur <u tmp do
							cb = mem8[cur]
							cb = mem8[a1 + cb]
							if cb >=u 16 then
								goto .fail
							end
							a0 <<= 4
							a0 |= cb
							cur += 1
						end
						movi @tmp, 0x10ffff
						if a0 >u tmp then
							goto .fail
						end
						tmp = 0xd800
						if a0 >=u tmp then
							tmp = 0xdfff
							if a0 <=u tmp then
								goto .fail
							end
						end
						// Encode UTF-8 directly to out
						a3 = out_lim
						a3 -= out
						movi @tmp, 0x10000
						if a0 <u 0x80 then
							if a3 <u 1 then
								goto .fail
							end
							mem8[out] = a0
							out += 1
						elseif a0 <u 0x800 then
							if a3 <u 2 then
								goto .fail
							end
							cb = a0
							cb >>= 6
							cb |= 0xc0
							mem8[out + 0] = cb
							cb = a0
							cb &= 0x3f
							cb |= 0x80
							mem8[out + 1] = cb
							out += 2
						elseif a0 <u tmp then
							if a3 <u 3 then
								goto .fail
							end
							cb = a0
							cb >>= 12
							cb |= 0xe0
							mem8[out + 0] = cb
							cb = a0
							cb >>= 6
							cb &= 0x3f
							cb |= 0x80
							mem8[out + 1] = cb
							cb = a0
							cb &= 0x3f
							cb |= 0x80
							mem8[out + 2] = cb
							out += 3
						else
							if a3 <u 4 then
								goto .fail
							end
							cb = a0
							cb >>= 18
							cb |= 0xf0
							mem8[out + 0] = cb
							cb = a0
							cb >>= 12
							cb &= 0x3f
							cb |= 0x80
							mem8[out + 1] = cb
							cb = a0
							cb >>= 6
							cb &= 0x3f
							cb |= 0x80
							mem8[out + 2] = cb
							cb = a0
							cb &= 0x3f
							cb |= 0x80
							mem8[out + 3] = cb
							out += 4
						end
						continue
					when 32, 9, 10, 13 then
						cur -= 1
						while cur <u lim do
							cb = mem8[cur]
							if cb == 32 then
								cur += 1
							elseif cb == 9 then
								cur += 1
							else
								break
							end
						end
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb == 13 then
							cur += 1
							if cur >=u lim then
								goto .fail
							end
							cb = mem8[cur]
						end
						if cb ~= 10 then
							goto .fail
						end
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							match cb
								when 32, 9, 10, 13 then
									cur += 1
								else
									break
							end
						end
						continue
					else
						goto .fail
				end
				if out >=u out_lim then
					goto .fail
				end
				mem8[out] = cb
				out += 1
			end

			r0 = out
			r0 -= out_base
			r1 = 1
			goto .done
			.fail:
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

// next(p: arg0, ev: arg1) -> ev.kind (i64)
// Inlined hot path for top-level [table], [[array_table]], and bare_key = str|int|bool!
next:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, ln @ abi.s2, ev @ abi.s3, lut @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		if a1 == 0 then
			r0 = TOML_ERR
			ret
		end
		if a0 == 0 then
			tmp = TOML_ERR
			mem64[a1 + TomlEvent.kind] = tmp
			r0 = TOML_ERR
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(p_loc: u64, src_loc: u64, res_kind: u64), align 16
			mem64[stack + frame.p_loc] = a0
			ev = a1
			a2 = mem64[a0 + TomlParser.src]
			a3 = mem64[a0 + TomlParser.len]
			cur = mem64[a0 + TomlParser.pos]
			ln  = mem64[a0 + TomlParser.line]
			mem64[stack + frame.src_loc] = a2

			if a2 == 0 then
				if a3 >u 0 then
					tmp:32 := ln:32
					mem64[ev + TomlEvent.line] = tmp
					goto .ret_err
				end
			end
			lim = a2
			lim += a3
			cur += a2
			addr.near @lut, _toml_lut_char

			// Extract depth = (ln >> 32) & 0x1f
			tmp = ln
			tmp >>= 32
			tmp &= 0x1f
			if tmp ~= 0 then
				goto .in_container
			end

			// ================================================================
			// TOP-LEVEL HOT PATH (depth == 0)
			// ================================================================
			// Skip whitespace, blank lines, and comments inline
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 32, 9 then
						cur += 1
					when 10 then
						cur += 1
						ln += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .ret_err_upd
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .ret_err_upd
						end
						cur += 1
						ln += 1
					when 35 then
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 4
							if tmp == 0 then
								cur += 1
								continue
							end
							if cb == 10 then
								cur += 1
								ln += 1
								break
							elseif cb == 13 then
								cur += 1
								if cur >=u lim then
									goto .ret_err_upd
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .ret_err_upd
								end
								cur += 1
								ln += 1
								break
							elseif cb >=u 0x80 then
								a0 = cur
								a1 = lim
								invoke _toml_scan_utf8_char
								if r0 == 0 then
									goto .ret_err_upd
								end
								cur = r0
							else
								goto .ret_err_upd
							end
						end
					else
						break
				end
			end

			tmp:32 := ln:32
			mem64[ev + TomlEvent.line] = tmp

			if cur >=u lim then
				tmp = TOML_EOF
				mem64[ev + TomlEvent.kind] = tmp
				a0 = mem64[stack + frame.p_loc]
				a1 = mem64[stack + frame.src_loc]
				cur -= a1
				mem64[a0 + TomlParser.pos] = cur
				mem64[a0 + TomlParser.line] = ln
				r0 = TOML_EOF
				goto .done
			end

			cb = mem8[cur]

			// ---- Table Header: [table] or [[array_table]] ----
			if cb == 91 then
				cur += 1
				a3 = TOML_TABLE
				if cur <u lim then
					cb = mem8[cur]
					if cb == 91 then
						cur += 1
						a3 = TOML_ARRAY_TABLE
					end
				end
				mem64[stack + frame.res_kind] = a3
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .ret_err_upd
				end
				// Fast bare table key
				a2 = cur
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 1
				if tmp ~= 0 then
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 1
						if tmp == 0 then
							break
						end
						cur += 1
					end
					// Check if dotted key follows
					a0 = cur
					while a0 <u lim do
						cb = mem8[a0]
						tmp = mem8[lut + cb]
						tmp &= 8
						if tmp == 0 then
							break
						end
						a0 += 1
					end
					if a0 <u lim then
						cb = mem8[a0]
						if cb == 46 then
							a0 = a2
							a1 = lim
							a2 = ev
							invoke _toml_parse_key_slow
							if r0 == 0 then
								goto .ret_err_upd
							end
							cur = r0
						else
							mem64[ev + TomlEvent.key_ptr] = a2
							tmp = cur
							tmp -= a2
							mem64[ev + TomlEvent.key_len] = tmp
							cur = a0
						end
					else
						goto .ret_err_upd
					end
				else
					a0 = cur
					a1 = lim
					a2 = ev
					invoke _toml_parse_key_slow
					if r0 == 0 then
						goto .ret_err_upd
					end
					cur = r0
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 8
						if tmp == 0 then
							break
						end
						cur += 1
					end
				end
				if cur >=u lim then
					goto .ret_err_upd
				end
				cb = mem8[cur]
				if cb ~= 93 then
					goto .ret_err_upd
				end
				cur += 1
				a3 = mem64[stack + frame.res_kind]
				if a3 == TOML_ARRAY_TABLE then
					if cur >=u lim then
						goto .ret_err_upd
					end
					cb = mem8[cur]
					if cb ~= 93 then
						goto .ret_err_upd
					end
					cur += 1
				end
				goto .consume_eol
			end

			// ---- Top-Level Key-Value Pair ----
			.parse_kv_entry:
			a2 = cur
			cb = mem8[cur]
			tmp = mem8[lut + cb]
			tmp &= 1
			if tmp ~= 0 then
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 1
					if tmp == 0 then
						break
					end
					cur += 1
				end
				a0 = cur
				while a0 <u lim do
					cb = mem8[a0]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					a0 += 1
				end
				if a0 >=u lim then
					goto .ret_err_upd
				end
				cb = mem8[a0]
				if cb == 61 then
					// HOT PATH: single bare key followed by '='!
					mem64[ev + TomlEvent.key_ptr] = a2
					tmp = cur
					tmp -= a2
					mem64[ev + TomlEvent.key_len] = tmp
					cur = a0
					cur += 1
					goto .after_eq
				elseif cb == 46 then
					a0 = a2
					a1 = lim
					a2 = ev
					invoke _toml_parse_key_slow
					if r0 == 0 then
						goto .ret_err_upd
					end
					cur = r0
				else
					goto .ret_err_upd
				end
			else
				a0 = cur
				a1 = lim
				a2 = ev
				invoke _toml_parse_key_slow
				if r0 == 0 then
					goto .ret_err_upd
				end
				cur = r0
			end

			while cur <u lim do
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 8
				if tmp == 0 then
					break
				end
				cur += 1
			end
			if cur >=u lim then
				goto .ret_err_upd
			end
			cb = mem8[cur]
			if cb ~= 61 then
				goto .ret_err_upd
			end
			cur += 1

			.after_eq:
			while cur <u lim do
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 8
				if tmp == 0 then
					break
				end
				cur += 1
			end
			if cur >=u lim then
				goto .ret_err_upd
			end

			// ================================================================
			// VALUE DISPATCH (shared by top-level KV, array item, inline table KV)
			// ================================================================
			.parse_val:
			cb = mem8[cur]

			// ---- Basic String "..." or """...""" ----
			if cb == 34 then
				tmp = cur
				tmp += 2
				if tmp <u lim then
					a0 = mem8[cur + 1]
					if a0 == 34 then
						a0 = mem8[cur + 2]
						if a0 == 34 then
							a0 = cur
							a1 = lim
							a2 = ev
							a3 = 0
							invoke _toml_parse_ml_str
							if r0 == 0 then
								ln += r1
								goto .ret_err_upd
							end
							cur = r0
							ln += r1
							a3 = TOML_KV_STR
							mem64[stack + frame.res_kind] = a3
							goto .finish_scalar
						end
					end
				end
				cur += 1
				a2 = cur
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 64
					if tmp == 0 then
						cur += 1
						continue
					end
					if cb == 34 then
						mem64[ev + TomlEvent.val_ptr] = a2
						tmp = cur
						tmp -= a2
						mem64[ev + TomlEvent.val_len] = tmp
						cur += 1
						a3 = TOML_KV_STR
						mem64[stack + frame.res_kind] = a3
						goto .finish_scalar
					elseif cb == 92 then
						mem64[stack + frame.res_kind] = a2
						cur += 1
						a0 = cur
						a1 = lim
						a2 = 0
						invoke _toml_scan_basic_esc
						if r0 == 0 then
							goto .ret_err_upd
						end
						cur = r0
						a2 = mem64[stack + frame.res_kind]
					elseif cb >=u 0x80 then
						mem64[stack + frame.res_kind] = a2
						a0 = cur
						a1 = lim
						invoke _toml_scan_utf8_char
						if r0 == 0 then
							goto .ret_err_upd
						end
						cur = r0
						a2 = mem64[stack + frame.res_kind]
					else
						goto .ret_err_upd
					end
				end
				goto .ret_err_upd
			end

			// ---- Literal String '...' or '''...''' ----
			if cb == 39 then
				tmp = cur
				tmp += 2
				if tmp <u lim then
					a0 = mem8[cur + 1]
					if a0 == 39 then
						a0 = mem8[cur + 2]
						if a0 == 39 then
							a0 = cur
							a1 = lim
							a2 = ev
							a3 = 1
							invoke _toml_parse_ml_str
							if r0 == 0 then
								ln += r1
								goto .ret_err_upd
							end
							cur = r0
							ln += r1
							a3 = TOML_KV_STR
							mem64[stack + frame.res_kind] = a3
							goto .finish_scalar
						end
					end
				end
				cur += 1
				a2 = cur
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 128
					if tmp == 0 then
						cur += 1
						continue
					end
					if cb == 39 then
						mem64[ev + TomlEvent.val_ptr] = a2
						tmp = cur
						tmp -= a2
						mem64[ev + TomlEvent.val_len] = tmp
						cur += 1
						a3 = TOML_KV_STR
						mem64[stack + frame.res_kind] = a3
						goto .finish_scalar
					elseif cb >=u 0x80 then
						mem64[stack + frame.res_kind] = a2
						a0 = cur
						a1 = lim
						invoke _toml_scan_utf8_char
						if r0 == 0 then
							goto .ret_err_upd
						end
						cur = r0
						a2 = mem64[stack + frame.res_kind]
					else
						goto .ret_err_upd
					end
				end
				goto .ret_err_upd
			end

			// ---- Boolean: true / false (fast u32 compare) ----
			if cb == 116 then
				tmp = cur
				tmp += 4
				if tmp >u lim then
					goto .ret_err_upd
				end
				a0:32 = mem32[cur]
				movi @a1, 0x65757274
				if a0 ~= a1 then
					goto .ret_err_upd
				end
				cur = tmp
				tmp = 1
				mem64[ev + TomlEvent.int_val] = tmp
				a3 = TOML_KV_BOOL
				mem64[stack + frame.res_kind] = a3
				goto .finish_scalar
			end
			if cb == 102 then
				tmp = cur
				tmp += 5
				if tmp >u lim then
					goto .ret_err_upd
				end
				a0:32 = mem32[cur]
				movi @a1, 0x736c6166
				if a0 ~= a1 then
					goto .ret_err_upd
				end
				cb = mem8[cur + 4]
				if cb ~= 101 then
					goto .ret_err_upd
				end
				cur = tmp
				tmp = 0
				mem64[ev + TomlEvent.int_val] = tmp
				a3 = TOML_KV_BOOL
				mem64[stack + frame.res_kind] = a3
				goto .finish_scalar
			end

			// ---- Container: Array '[' ----
			if cb == 91 then
				tmp = ln
				tmp >>= 32
				tmp &= 0x1f
				if tmp >=u 24 then
					goto .ret_err_upd
				end
				cur += 1
				// Push ARRAY (bit = 0 at 38 + depth), depth += 1, clear expect_sep
				a2 = tmp
				a2 += 38
				a0 = 1
				if_arch aarch64
					lsl @a0, @a0, @a2
				elseif_arch x86_64
					mov rcx, @a2
					shl @a0, cl
				end
				a0 = ~a0
				ln &= a0
				movi @a0, 0xffffffc0ffffffff
				ln &= a0
				tmp += 1
				tmp <<= 32
				ln |= tmp
				a3 = TOML_ARRAY_BEGIN
				goto .ret_ok
			end

			// ---- Container: Inline Table '{' ----
			if cb == 123 then
				tmp = ln
				tmp >>= 32
				tmp &= 0x1f
				if tmp >=u 24 then
					goto .ret_err_upd
				end
				cur += 1
				// Push INLINE_TABLE (bit = 1 at 38 + depth), depth += 1, clear expect_sep
				a2 = tmp
				a2 += 38
				a0 = 1
				if_arch aarch64
					lsl @a0, @a0, @a2
				elseif_arch x86_64
					mov rcx, @a2
					shl @a0, cl
				end
				ln |= a0
				movi @a0, 0xffffffc0ffffffff
				ln &= a0
				tmp += 1
				tmp <<= 32
				ln |= tmp
				a3 = TOML_INLINE_TABLE_BEGIN
				goto .ret_ok
			end

			// ---- Numbers (fast inline decimal int!) & Floats / Radix / DateTimes ----
			a0 = cur
			a1 = lim
			a2 = ev
			invoke _toml_parse_num_or_dt
			if r0 == 0 then
				goto .ret_err_upd
			end
			cur = r0
			mem64[stack + frame.res_kind] = r1

			.finish_scalar:
			tmp = ln
			tmp >>= 32
			tmp &= 0x1f
			if tmp ~= 0 then
				// Inside container: verify value delimiter and set expect_sep = 1
				if cur <u lim then
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 2
					if tmp == 0 then
						goto .ret_err_upd
					end
				end
				tmp = 1
				tmp <<= 37
				ln |= tmp
				a3 = mem64[stack + frame.res_kind]
				goto .ret_ok
			end

			// ---- Top-level EOL consumption ----
			.consume_eol:
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 10 then
						cur += 1
						ln += 1
						a3 = mem64[stack + frame.res_kind]
						goto .ret_ok
					when 32, 9 then
						cur += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .ret_err_upd
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .ret_err_upd
						end
						cur += 1
						ln += 1
						a3 = mem64[stack + frame.res_kind]
						goto .ret_ok
					when 35 then
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 4
							if tmp == 0 then
								cur += 1
								continue
							end
							if cb == 10 then
								cur += 1
								ln += 1
								a3 = mem64[stack + frame.res_kind]
								goto .ret_ok
							elseif cb == 13 then
								cur += 1
								if cur >=u lim then
									goto .ret_err_upd
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .ret_err_upd
								end
								cur += 1
								ln += 1
								a3 = mem64[stack + frame.res_kind]
								goto .ret_ok
							elseif cb >=u 0x80 then
								a0 = cur
								a1 = lim
								invoke _toml_scan_utf8_char
								if r0 == 0 then
									goto .ret_err_upd
								end
								cur = r0
							else
								goto .ret_err_upd
							end
						end
						a3 = mem64[stack + frame.res_kind]
						goto .ret_ok
					else
						goto .ret_err_upd
				end
			end
			a3 = mem64[stack + frame.res_kind]
			goto .ret_ok

			// ================================================================
			// INSIDE CONTAINER (depth > 0)
			// ================================================================
			.in_container:
			// Check container kind: bit (38 + depth - 1) of ln
			a2 = tmp
			a2 += 37
			a0 = ln
			if_arch aarch64
				lsr @a0, @a0, @a2
			elseif_arch x86_64
				mov rcx, @a2
				shr @a0, cl
			end
			a0 &= 1
			if a0 ~= 0 then
				goto .in_inline_table
			end

			// ---- Inside ARRAY [...] ----
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 32, 9 then
						cur += 1
					when 10 then
						cur += 1
						ln += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .ret_err_upd
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .ret_err_upd
						end
						cur += 1
						ln += 1
					when 35 then
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 4
							if tmp == 0 then
								cur += 1
								continue
							end
							if cb == 10 then
								cur += 1
								ln += 1
								break
							elseif cb == 13 then
								cur += 1
								if cur >=u lim then
									goto .ret_err_upd
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .ret_err_upd
								end
								cur += 1
								ln += 1
								break
							elseif cb >=u 0x80 then
								a0 = cur
								a1 = lim
								invoke _toml_scan_utf8_char
								if r0 == 0 then
									goto .ret_err_upd
								end
								cur = r0
							else
								goto .ret_err_upd
							end
						end
					else
						break
				end
			end
			tmp:32 := ln:32
			mem64[ev + TomlEvent.line] = tmp
			if cur >=u lim then
				goto .ret_err_upd
			end
			cb = mem8[cur]
			if cb == 93 then
				goto .close_arr
			end
			// Check expect_sep (bit 37)
			tmp = ln
			tmp >>= 37
			tmp &= 1
			if tmp ~= 0 then
				if cb ~= 44 then
					goto .ret_err_upd
				end
				cur += 1
				while cur <u lim do
					cb = mem8[cur]
					match cb
						when 32, 9 then
							cur += 1
						when 10 then
							cur += 1
							ln += 1
						when 13 then
							cur += 1
							if cur >=u lim then
								goto .ret_err_upd
							end
							cb = mem8[cur]
							if cb ~= 10 then
								goto .ret_err_upd
							end
							cur += 1
							ln += 1
						when 35 then
							cur += 1
							while cur <u lim do
								cb = mem8[cur]
								tmp = mem8[lut + cb]
								tmp &= 4
								if tmp == 0 then
									cur += 1
									continue
								end
								if cb == 10 then
									cur += 1
									ln += 1
									break
								elseif cb == 13 then
									cur += 1
									if cur >=u lim then
										goto .ret_err_upd
									end
									cb = mem8[cur]
									if cb ~= 10 then
										goto .ret_err_upd
									end
									cur += 1
									ln += 1
									break
								elseif cb >=u 0x80 then
									a0 = cur
									a1 = lim
									invoke _toml_scan_utf8_char
									if r0 == 0 then
										goto .ret_err_upd
									end
									cur = r0
								else
									goto .ret_err_upd
								end
							end
						else
							break
					end
				end
				tmp:32 := ln:32
				mem64[ev + TomlEvent.line] = tmp
				if cur >=u lim then
					goto .ret_err_upd
				end
				cb = mem8[cur]
				if cb == 93 then
					goto .close_arr
				end
				tmp = 1
				tmp <<= 37
				tmp = ~tmp
				ln &= tmp
			end
			tmp = 0
			mem64[ev + TomlEvent.key_ptr] = tmp
			mem64[ev + TomlEvent.key_len] = tmp
			goto .parse_val

			.close_arr:
			cur += 1
			tmp = ln
			tmp >>= 32
			tmp &= 0x1f
			tmp -= 1
			movi @a0, 0xffffffc0ffffffff
			ln &= a0
			a0 = tmp
			a0 <<= 32
			ln |= a0
			a3 = TOML_ARRAY_END
			mem64[stack + frame.res_kind] = a3
			if tmp == 0 then
				goto .consume_eol
			end
			tmp = 1
			tmp <<= 37
			ln |= tmp
			goto .ret_ok

			// ---- Inside INLINE TABLE { ... } ----
			.in_inline_table:
			while cur <u lim do
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 8
				if tmp == 0 then
					break
				end
				cur += 1
			end
			tmp:32 := ln:32
			mem64[ev + TomlEvent.line] = tmp
			if cur >=u lim then
				goto .ret_err_upd
			end
			cb = mem8[cur]
			if cb == 125 then
				goto .close_itbl
			end
			tmp = ln
			tmp >>= 37
			tmp &= 1
			if tmp ~= 0 then
				if cb ~= 44 then
					goto .ret_err_upd
				end
				cur += 1
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .ret_err_upd
				end
				cb = mem8[cur]
				if cb == 125 then
					goto .ret_err_upd
				end
				tmp = 1
				tmp <<= 37
				tmp = ~tmp
				ln &= tmp
			end
			goto .parse_kv_entry

			.close_itbl:
			cur += 1
			tmp = ln
			tmp >>= 32
			tmp &= 0x1f
			tmp -= 1
			movi @a0, 0xffffffc0ffffffff
			ln &= a0
			a0 = tmp
			a0 <<= 32
			ln |= a0
			a3 = TOML_INLINE_TABLE_END
			mem64[stack + frame.res_kind] = a3
			if tmp == 0 then
				goto .consume_eol
			end
			tmp = 1
			tmp <<= 37
			ln |= tmp
			goto .ret_ok

			.ret_ok:
			a0 = mem64[stack + frame.p_loc]
			a1 = mem64[stack + frame.src_loc]
			cur -= a1
			mem64[a0 + TomlParser.pos]  = cur
			mem64[a0 + TomlParser.line] = ln
			mem64[ev + TomlEvent.kind]  = a3
			r0 = a3
			goto .done

			.ret_err_upd:
			a0 = mem64[stack + frame.p_loc]
			a1 = mem64[stack + frame.src_loc]
			cur -= a1
			mem64[a0 + TomlParser.pos]  = cur
			mem64[a0 + TomlParser.line] = ln
			.ret_err:
			tmp = TOML_ERR
			mem64[ev + TomlEvent.kind] = tmp
			r0 = TOML_ERR
			.done:
		end
		ret
	end
end

// ============================================================================
// Region text_doc — Flat Token-Tape Batch Reader, Validator & On-Demand API
// ============================================================================

region text_doc, align=16

// 256-byte LUT for post-UTF8-validated scanning (0x80..0xFF are NOT stop bytes!)
align 16
_toml_lut_doc:
	byte 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0x0a, 0xc6, 0xc4, 0xc4, 0xc6, 0xc4, 0xc4
	byte 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4
	byte 0x0a, 0x00, 0x40, 0x02, 0x00, 0x00, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00, 0x02, 0x01, 0x00, 0x00
	byte 0x31, 0x31, 0x31, 0x31, 0x31, 0x31, 0x31, 0x31, 0x31, 0x31, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x21, 0x21, 0x21, 0x21, 0x21, 0x21, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01
	byte 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x00, 0x40, 0x02, 0x00, 0x01
	byte 0x00, 0x21, 0x21, 0x21, 0x21, 0x21, 0x21, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01
	byte 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x00, 0x00, 0x02, 0x00, 0xc4
	fill 128, 0x00

	align 4

	// _toml_doc_scan_key_slow(cur: arg0, lim: arg1, out_info: arg2) -> (new_cur_or_0: ret0, flags: ret1)
	// out_info[0] = key_ptr, out_info[1] = key_len. Assumes UTF-8 already validated.
_toml_doc_scan_key_slow:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, out @ abi.s2, lut @ abi.s3, seg_cnt @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(k_start: u64, k_end: u64, q_start: u64, q_len: u64, is_q: u64), align 16
			cur = a0
			lim = a1
			out = a2
			addr.near @lut, _toml_lut_doc
			seg_cnt = 0
			mem64[stack + frame.k_start] = cur
			mem64[stack + frame.k_end] = cur
			tmp = 0
			mem64[stack + frame.q_start] = tmp
			mem64[stack + frame.q_len] = tmp
			mem64[stack + frame.is_q] = tmp

			while cur <u lim do
				cb = mem8[cur]
				if cb == 34 then
					cur += 1
					if seg_cnt == 0 then
						mem64[stack + frame.q_start] = cur
						tmp = 1
						mem64[stack + frame.is_q] = tmp
					end
					a2 = 0
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 64
						if tmp == 0 then
							cur += 1
							continue
						end
						if cb == 34 then
							if seg_cnt == 0 then
								tmp = cur
								cb = mem64[stack + frame.q_start]
								tmp -= cb
								mem64[stack + frame.q_len] = tmp
							end
							cur += 1
							a2 = 1
							break
						elseif cb == 92 then
							cur += 1
							a0 = cur
							a1 = lim
							a2 = 0
							invoke _toml_scan_basic_esc
							if r0 == 0 then
								a2 = 0
								break
							end
							tmp = mem64[stack + frame.is_q]
							tmp |= 2
							mem64[stack + frame.is_q] = tmp
							cur = r0
							a2 = 0
						else
							a2 = 0
							break
						end
					end
					if a2 == 0 then
						r0 = 0
						r1 = 0
						goto .done
					end
					seg_cnt += 1
					mem64[stack + frame.k_end] = cur
				elseif cb == 39 then
					cur += 1
					if seg_cnt == 0 then
						mem64[stack + frame.q_start] = cur
						tmp = 1
						mem64[stack + frame.is_q] = tmp
					end
					a2 = 0
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 128
						if tmp == 0 then
							cur += 1
							continue
						end
						if cb == 39 then
							if seg_cnt == 0 then
								tmp = cur
								cb = mem64[stack + frame.q_start]
								tmp -= cb
								mem64[stack + frame.q_len] = tmp
							end
							cur += 1
							a2 = 1
							break
						else
							a2 = 0
							break
						end
					end
					if a2 == 0 then
						r0 = 0
						r1 = 0
						goto .done
					end
					seg_cnt += 1
					mem64[stack + frame.k_end] = cur
				else
					a2 = cur
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 1
						if tmp == 0 then
							break
						end
						cur += 1
					end
					if cur == a2 then
						r0 = 0
						r1 = 0
						goto .done
					end
					seg_cnt += 1
					mem64[stack + frame.k_end] = cur
				end

				a2 = cur
				while a2 <u lim do
					cb = mem8[a2]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					a2 += 1
				end
				if a2 <u lim then
					cb = mem8[a2]
					if cb == 46 then
						a2 += 1
						while a2 <u lim do
							cb = mem8[a2]
							tmp = mem8[lut + cb]
							tmp &= 8
							if tmp == 0 then
								break
							end
							a2 += 1
						end
						if a2 >=u lim then
							r0 = 0
							r1 = 0
							goto .done
						end
						cur = a2
						continue
					end
				end
				break
			end

			if seg_cnt == 0 then
				r0 = 0
				r1 = 0
				goto .done
			end

			r1 = 0
			if seg_cnt >u 1 then
				r1 = TOML_FLAG_DOTTED
			end
			tmp = mem64[stack + frame.is_q]
			cb = tmp
			cb &= 2
			if cb ~= 0 then
				r1 |= TOML_FLAG_KEY_ESCAPED
			end
			if out ~= 0 then
				tmp &= 1
				if seg_cnt == 1 then
					if tmp ~= 0 then
						tmp = mem64[stack + frame.q_start]
						mem64[out + 0] = tmp
						tmp = mem64[stack + frame.q_len]
						mem64[out + 8] = tmp
						r0 = cur
						goto .done
					end
				end
				tmp = mem64[stack + frame.k_start]
				cb = mem64[stack + frame.k_end]
				cb -= tmp
				mem64[out + 0] = tmp
				mem64[out + 8] = cb
			end
			r0 = cur
			.done:
		end
		ret
	end

// _toml_doc_scan_ml_str(cur: arg0, lim: arg1, is_lit: arg2, out_info: arg3) -> (new_cur_or_0: ret0, packed: ret1)
// packed = (line_inc << 8) | flags. Assumes UTF-8 already validated.
_toml_doc_scan_ml_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, out @ abi.s2, ln_inc @ abi.s3, fl @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(v_start: u64, qch: u64), align 16
			cur = a0
			lim = a1
			out = a3
			ln_inc = 0
			fl = TOML_FLAG_MULTILINE
			tmp = 34
			if a2 ~= 0 then
				tmp = 39
				fl |= TOML_FLAG_LITERAL
			end
			mem64[stack + frame.qch] = tmp
			cur += 3
			if cur <u lim then
				cb = mem8[cur]
				if cb == 10 then
					cur += 1
					ln_inc += 1
				elseif cb == 13 then
					tmp = cur
					tmp += 1
					if tmp <u lim then
						cb = mem8[tmp]
						if cb == 10 then
							cur += 2
							ln_inc += 1
						end
					end
				end
			end
			mem64[stack + frame.v_start] = cur

			while cur <u lim do
				cb = mem8[cur]
				tmp = mem64[stack + frame.qch]
				if cb == tmp then
					a3 = 0
					a0 = cur
					while a0 <u lim do
						cb = mem8[a0]
						if cb ~= tmp then
							break
						end
						a3 += 1
						a0 += 1
					end
					if a3 >=u 3 then
						if a3 >u 5 then
							goto .fail
						end
						a3 -= 3
						cur += a3
						if out ~= 0 then
							tmp = mem64[stack + frame.v_start]
							cb = cur
							cb -= tmp
							mem64[out + 0] = tmp
							mem64[out + 8] = cb
						end
						cur += 3
						r0 = cur
						r1 = ln_inc
						r1 <<= 8
						r1 |= fl
						goto .done
					end
					cur += a3
				elseif cb == 10 then
					cur += 1
					ln_inc += 1
				elseif cb == 13 then
					cur += 1
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb ~= 10 then
						goto .fail
					end
					cur += 1
					ln_inc += 1
				elseif cb == 92 then
					tmp = fl
					tmp &= TOML_FLAG_LITERAL
					if tmp == 0 then
						fl |= TOML_FLAG_ESCAPED
						cur += 1
						a0 = cur
						a1 = lim
						a2 = 1
						invoke _toml_scan_basic_esc
						if r0 == 0 then
							goto .fail
						end
						cur = r0
						ln_inc += r1
					else
						cur += 1
					end
				else
					if cb <u 32 then
						if cb ~= 9 then
							goto .fail
						end
					elseif cb == 0x7f then
						goto .fail
					end
					cur += 1
				end
			end

			.fail:
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

// _toml_doc_scan_val_scalar(cur: arg0, lim: arg1, out_flags: arg2) -> (new_cur_or_0: ret0, kind: ret1)
// Strictly validates bool / int (dec, 0x, 0o, 0b) / float / datetime without float scaling!
_toml_doc_scan_val_scalar:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, out_fl @ abi.s2, acc @ abi.s3, fl @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dt_buf: u8[16]), align 16
			cur = a0
			lim = a1
			out_fl = a2
			fl = 0

			if cur >=u lim then
				goto .fail
			end

			cb = mem8[cur]
			// Boolean true / false
			if cb == 116 then
				tmp = cur
				tmp += 4
				if tmp >u lim then
					goto .fail
				end
				a0:32 = mem32[cur]
				movi @a1, 0x65757274
				if a0 ~= a1 then
					goto .fail
				end
				r0 = tmp
				r1 = TOML_KV_BOOL
				goto .ret_ok
			end
			if cb == 102 then
				tmp = cur
				tmp += 5
				if tmp >u lim then
					goto .fail
				end
				a0:32 = mem32[cur]
				movi @a1, 0x736c6166
				if a0 ~= a1 then
					goto .fail
				end
				cb = mem8[cur + 4]
				if cb ~= 101 then
					goto .fail
				end
				r0 = tmp
				r1 = TOML_KV_BOOL
				goto .ret_ok
			end

			// DateTime check (2 digits + ':' or 4 digits + '-')
			if cb >=u 48 then
				if cb <=u 57 then
					tmp = lim
					tmp -= cur
					a3 = 0
					if tmp >=u 8 then
						a0 = mem8[cur + 2]
						if a0 == 58 then
							a0 = mem8[cur + 1]
							a0 -= 48
							if a0 <=u 9 then
								a3 = 1
							end
						elseif tmp >=u 10 then
							a0 = mem8[cur + 4]
							if a0 == 45 then
								a0 = mem8[cur + 1]
								a0 -= 48
								if a0 <=u 9 then
									a0 = mem8[cur + 2]
									a0 -= 48
									if a0 <=u 9 then
										a0 = mem8[cur + 3]
										a0 -= 48
										if a0 <=u 9 then
											a3 = 1
										end
									end
								end
							end
						end
					end
					if a3 ~= 0 then
						addr.near @a2, _toml_lut_doc
						a3 = cur
						while a3 <u lim do
							cb = mem8[a3]
							tmp = mem8[a2 + cb]
							tmp &= 2
							if tmp ~= 0 then
								if cb == 32 then
									tmp = a3
									tmp -= cur
									if tmp == 10 then
										tmp = a3
										tmp += 1
										if tmp <u lim then
											cb = mem8[tmp]
											if cb >=u 48 then
												if cb <=u 57 then
													a3 += 1
													continue
												end
											end
										end
									end
								end
								break
							end
							a3 += 1
						end
						acc = a3
						a0 = cur
						a1 = acc
						a1 -= cur
						addr_stack @a2, frame.dt_buf
						invoke parse_datetime
						if r0 == 0 then
							goto .fail
						end
						addr_stack @a2, frame.dt_buf
						r1 = mem8[a2 + TomlDateTime.kind]
						r0 = acc
						goto .ret_ok
					end
				end
			end

			// Optional sign
			cb = mem8[cur]
			if cb == 45 then
				fl = 3
				cur += 1
			elseif cb == 43 then
				fl = 2
				cur += 1
			end
			if cur >=u lim then
				goto .fail
			end

			cb = mem8[cur]
			// inf / nan
			if cb == 105 then
				tmp = cur
				tmp += 3
				if tmp >u lim then
					goto .fail
				end
				a0 = mem8[cur + 1]
				if a0 ~= 110 then
					goto .fail
				end
				a0 = mem8[cur + 2]
				if a0 ~= 102 then
					goto .fail
				end
				r0 = tmp
				r1 = TOML_KV_FLOAT
				goto .ret_ok
			end
			if cb == 110 then
				tmp = cur
				tmp += 3
				if tmp >u lim then
					goto .fail
				end
				a0 = mem8[cur + 1]
				if a0 ~= 97 then
					goto .fail
				end
				a0 = mem8[cur + 2]
				if a0 ~= 110 then
					goto .fail
				end
				r0 = tmp
				r1 = TOML_KV_FLOAT
				goto .ret_ok
			end

			// Radix integers: lowercase 0x, 0o, 0b (unsigned only)
			if fl == 0 then
				if cb == 48 then
					tmp = cur
					tmp += 1
					if tmp <u lim then
						cb = mem8[tmp]
						a2 = 0
						if cb == 120 then
							a2 = 16
						elseif cb == 111 then
							a2 = 8
						elseif cb == 98 then
							a2 = 2
						end
						if a2 ~= 0 then
							cur += 2
							acc = 0
							a1 = 0
							a3 = 1
							addr.near @a0, _toml_lut_hex
							while cur <u lim do
								cb = mem8[cur]
								if cb == 95 then
									if a3 ~= 0 then
										goto .fail
									end
									a3 = 1
									cur += 1
									continue
								end
								cb = mem8[a0 + cb]
								if cb >=u a2 then
									break
								end
								if a2 == 16 then
									tmp = acc
									tmp >>= 60
									if tmp ~= 0 then
										goto .fail
									end
									acc <<= 4
								elseif a2 == 8 then
									tmp = acc
									tmp >>= 61
									if tmp ~= 0 then
										goto .fail
									end
									acc <<= 3
								else
									tmp = acc
									tmp >>= 63
									if tmp ~= 0 then
										goto .fail
									end
									acc <<= 1
								end
								acc |= cb
								a1 += 1
								a3 = 0
								cur += 1
							end
							if a1 == 0 then
								goto .fail
							end
							if a3 ~= 0 then
								goto .fail
							end
							if acc <s 0 then
								goto .fail
							end
							if out_fl ~= 0 then
								tmp = TOML_FLAG_HEX_INT
								if a2 == 8 then
									tmp = TOML_FLAG_OCT_INT
								elseif a2 == 2 then
									tmp = TOML_FLAG_BIN_INT
								end
								mem64[out_fl] = tmp
							end
							r0 = cur
							r1 = TOML_KV_INT
							goto .done
						end
					end
				end
			end

			// Decimal int or float (strict leading-zero & i64 overflow check)
			cb = mem8[cur]
			if cb <u 48 then
				goto .fail
			end
			if cb >u 57 then
				goto .fail
			end
			if cb == 48 then
				tmp = cur
				tmp += 1
				if tmp <u lim then
					a0 = mem8[tmp]
					if a0 == 95 then
						goto .fail
					end
					if a0 >=u 48 then
						if a0 <=u 57 then
							goto .fail
						end
					end
				end
			end

			acc = 0
			a1 = 0
			a3 = 1
			movi @a0, 922337203685477580
			while cur <u lim do
				cb = mem8[cur]
				if cb == 95 then
					if a3 ~= 0 then
						goto .fail
					end
					a3 = 1
					cur += 1
					continue
				end
				cb -= 48
				if cb >u 9 then
					break
				end
				if acc >u a0 then
					fl |= 4
				elseif acc == a0 then
					tmp = fl
					tmp &= 1
					tmp += 7
					if cb >u tmp then
						fl |= 4
					end
				end
				tmp = acc
				acc <<= 3
				tmp <<= 1
				acc += tmp
				acc += cb
				a1 += 1
				a3 = 0
				cur += 1
			end
			if a1 == 0 then
				goto .fail
			end
			if a3 ~= 0 then
				goto .fail
			end

			a2 = 0
			if cur <u lim then
				cb = mem8[cur]
				if cb == 46 then
					a2 = 1
				elseif cb == 101 then
					a2 = 1
				elseif cb == 69 then
					a2 = 1
				end
			end
			if a2 == 0 then
				tmp = fl
				tmp &= 4
				if tmp ~= 0 then
					goto .fail
				end
				r0 = cur
				r1 = TOML_KV_INT
				goto .ret_ok
			end

			// Fractional part
			if cur <u lim then
				cb = mem8[cur]
				if cb == 46 then
					cur += 1
					a1 = 0
					a3 = 1
					while cur <u lim do
						cb = mem8[cur]
						if cb == 95 then
							if a3 ~= 0 then
								goto .fail
							end
							a3 = 1
							cur += 1
							continue
						end
						cb -= 48
						if cb >u 9 then
							break
						end
						a1 += 1
						a3 = 0
						cur += 1
					end
					if a1 == 0 then
						goto .fail
					end
					if a3 ~= 0 then
						goto .fail
					end
				end
			end

			// Exponent part
			if cur <u lim then
				cb = mem8[cur]
				a2 = 0
				if cb == 101 then
					a2 = 1
				elseif cb == 69 then
					a2 = 1
				end
				if a2 ~= 0 then
					cur += 1
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb == 45 then
						cur += 1
					elseif cb == 43 then
						cur += 1
					end
					a1 = 0
					a3 = 1
					while cur <u lim do
						cb = mem8[cur]
						if cb == 95 then
							if a3 ~= 0 then
								goto .fail
							end
							a3 = 1
							cur += 1
							continue
						end
						cb -= 48
						if cb >u 9 then
							break
						end
						a1 += 1
						a3 = 0
						cur += 1
					end
					if a1 == 0 then
						goto .fail
					end
					if a3 ~= 0 then
						goto .fail
					end
				end
			end

			r0 = cur
			r1 = TOML_KV_FLOAT
			.ret_ok:
			if out_fl ~= 0 then
				tmp = 0
				mem64[out_fl] = tmp
			end
			goto .done

			.fail:
			r0 = 0
			r1 = TOML_ERR
			.done:
		end
		ret
	end

// parse_doc(src: arg0, len: arg1, tokens: arg2, cap: arg3, out: arg4/[rsp+40]) -> 1 on success, 0 on error
// Scalar flat token-tape parser with ZERO artificial nesting depth cap!
parse_doc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, toks @ abi.s2, cnt @ abi.s3, lut @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		// Fetch 5th arg before frame save on win64_x64
		if_abi win64_x64
			mov @tmp, [rsp + 40]
		elseif_arch x86_64
			mov @tmp, r8
		elseif_arch aarch64
			mov @tmp, x4
		end

		if tmp == 0 then
			r0 = 0
			ret
		end
		if a1 >u 0 then
			if a0 == 0 then
				r0 = 0
				ret
			end
		end
		movi @cb, 0xffffffff
		if a1 >u cb then
			r0 = 0
			ret
		end
		movi @cb, 0x7fffffff
		if a3 >u cb then
			r0 = 0
			ret
		end
		if a3 >u 0 then
			if a2 == 0 then
				r0 = 0
				ret
			end
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_loc: u64, len_loc: u64, cap_loc: u64, out_loc: u64, ln_loc: u64, depth_loc: u64, cur_par: i64, last_sib: i64, root_last: i64, exp_sep: u64, k_ptr: u64, k_len: u64, k_fl: u64, v_ptr: u64, v_len: u64, v_fl: u64, kind_loc: u64, info_buf: u64[2]), align 16
			mem64[stack + frame.src_loc] = a0
			mem64[stack + frame.len_loc] = a1
			toks = a2
			mem64[stack + frame.cap_loc] = a3
			mem64[stack + frame.out_loc] = tmp
			cur = a0
			lim = a0
			lim += a1
			cnt = 0

			// Single upfront UTF-8 validation
			invoke _toml_validate_utf8_scalar
			if r0 == 0 then
				goto .fail
			end

			addr.near @lut, _toml_lut_doc
			tmp = 1
			mem64[stack + frame.ln_loc] = tmp
			tmp = 0
			mem64[stack + frame.depth_loc] = tmp
			mem64[stack + frame.exp_sep] = tmp
			tmp = -1
			mem64[stack + frame.cur_par] = tmp
			mem64[stack + frame.last_sib] = tmp
			mem64[stack + frame.root_last] = tmp

			.main_lp:
			a0 = mem64[stack + frame.depth_loc]
			if a0 ~= 0 then
				goto .in_container
			end

			// ---- Top-level whitespace & comments ----
			a1 = mem64[stack + frame.ln_loc]
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 32, 9 then
						cur += 1
					when 10 then
						cur += 1
						a1 += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .fail
						end
						cur += 1
						a1 += 1
					when 35 then
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 4
							if tmp == 0 then
								cur += 1
								continue
							end
							if cb == 10 then
								cur += 1
								a1 += 1
								break
							elseif cb == 13 then
								cur += 1
								if cur >=u lim then
									goto .fail
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .fail
								end
								cur += 1
								a1 += 1
								break
							else
								goto .fail
							end
						end
					else
						break
				end
			end
			mem64[stack + frame.ln_loc] = a1

			if cur >=u lim then
				goto .eof
			end

			cb = mem8[cur]
			if cb == 91 then
				// ---- [table] or [[array_table]] ----
				cur += 1
				tmp = TOML_TABLE
				if cur <u lim then
					cb = mem8[cur]
					if cb == 91 then
						cur += 1
						tmp = TOML_ARRAY_TABLE
					end
				end
				mem64[stack + frame.kind_loc] = tmp
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				a2 = cur
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 1
				if tmp ~= 0 then
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 1
						if tmp == 0 then
							break
						end
						cur += 1
					end
					a0 = cur
					while a0 <u lim do
						cb = mem8[a0]
						tmp = mem8[lut + cb]
						tmp &= 8
						if tmp == 0 then
							break
						end
						a0 += 1
					end
					if a0 >=u lim then
						goto .fail
					end
					cb = mem8[a0]
					if cb == 46 then
						a0 = a2
						a1 = lim
						addr_stack @a2, frame.info_buf
						invoke _toml_doc_scan_key_slow
						if r0 == 0 then
							goto .fail
						end
						cur = r0
						mem64[stack + frame.k_fl] = r1
						tmp = mem64[stack + frame.info_buf]
						mem64[stack + frame.k_ptr] = tmp
						tmp = mem64[stack + frame.info_buf + 8]
						mem64[stack + frame.k_len] = tmp
					else
						mem64[stack + frame.k_ptr] = a2
						tmp = cur
						tmp -= a2
						mem64[stack + frame.k_len] = tmp
						tmp = 0
						mem64[stack + frame.k_fl] = tmp
						cur = a0
					end
				else
					a0 = cur
					a1 = lim
					addr_stack @a2, frame.info_buf
					invoke _toml_doc_scan_key_slow
					if r0 == 0 then
						goto .fail
					end
					cur = r0
					mem64[stack + frame.k_fl] = r1
					tmp = mem64[stack + frame.info_buf]
					mem64[stack + frame.k_ptr] = tmp
					tmp = mem64[stack + frame.info_buf + 8]
					mem64[stack + frame.k_len] = tmp
				end
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb ~= 93 then
					goto .fail
				end
				cur += 1
				tmp = mem64[stack + frame.kind_loc]
				if tmp == TOML_ARRAY_TABLE then
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb ~= 93 then
						goto .fail
					end
					cur += 1
				end
				// Emit table token (parent = -1, link root_last, becomes cur_par!)
				tmp = mem64[stack + frame.cap_loc]
				if cnt >=u tmp then
					goto .fail
				end
				a0 = cnt
				a0 <<= 5
				a0 += toks
				tmp = mem64[stack + frame.kind_loc]
				mem8[a0 + TomlToken.kind] = tmp
				tmp = mem64[stack + frame.k_fl]
				mem8[a0 + TomlToken.flags] = tmp
				tmp = 0
				mem16[a0 + TomlToken._pad] = tmp
				tmp = -1
				mem32[a0 + TomlToken.parent] = tmp
				mem32[a0 + TomlToken.next_sibling] = tmp
				tmp = mem64[stack + frame.ln_loc]
				mem32[a0 + TomlToken.line] = tmp
				tmp = mem64[stack + frame.k_ptr]
				cb = mem64[stack + frame.src_loc]
				tmp -= cb
				mem32[a0 + TomlToken.key_off] = tmp
				tmp = mem64[stack + frame.k_len]
				mem32[a0 + TomlToken.key_len] = tmp
				tmp = 0
				mem32[a0 + TomlToken.val_off] = tmp
				mem32[a0 + TomlToken.val_len] = tmp

				a1 = mem64[stack + frame.root_last]
				if a1 >=s 0 then
					a1 <<= 5
					a1 += toks
					mem32[a1 + TomlToken.next_sibling] = cnt
				end
				mem64[stack + frame.root_last] = cnt
				mem64[stack + frame.cur_par] = cnt
				tmp = -1
				mem64[stack + frame.last_sib] = tmp
				cnt += 1
				goto .consume_eol
			end

			// ---- Key-Value Entry (top-level or inline table) ----
			.parse_kv:
			a2 = cur
			cb = mem8[cur]
			tmp = mem8[lut + cb]
			tmp &= 1
			if tmp ~= 0 then
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 1
					if tmp == 0 then
						break
					end
					cur += 1
				end
				a0 = cur
				while a0 <u lim do
					cb = mem8[a0]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					a0 += 1
				end
				if a0 >=u lim then
					goto .fail
				end
				cb = mem8[a0]
				if cb == 61 then
					mem64[stack + frame.k_ptr] = a2
					tmp = cur
					tmp -= a2
					mem64[stack + frame.k_len] = tmp
					tmp = 0
					mem64[stack + frame.k_fl] = tmp
					cur = a0
					cur += 1
					goto .after_eq
				elseif cb == 46 then
					a0 = a2
					a1 = lim
					addr_stack @a2, frame.info_buf
					invoke _toml_doc_scan_key_slow
					if r0 == 0 then
						goto .fail
					end
					cur = r0
					mem64[stack + frame.k_fl] = r1
					tmp = mem64[stack + frame.info_buf]
					mem64[stack + frame.k_ptr] = tmp
					tmp = mem64[stack + frame.info_buf + 8]
					mem64[stack + frame.k_len] = tmp
				else
					goto .fail
				end
			else
				a0 = cur
				a1 = lim
				addr_stack @a2, frame.info_buf
				invoke _toml_doc_scan_key_slow
				if r0 == 0 then
					goto .fail
				end
				cur = r0
				mem64[stack + frame.k_fl] = r1
				tmp = mem64[stack + frame.info_buf]
				mem64[stack + frame.k_ptr] = tmp
				tmp = mem64[stack + frame.info_buf + 8]
				mem64[stack + frame.k_len] = tmp
			end
			while cur <u lim do
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 8
				if tmp == 0 then
					break
				end
				cur += 1
			end
			if cur >=u lim then
				goto .fail
			end
			cb = mem8[cur]
			if cb ~= 61 then
				goto .fail
			end
			cur += 1

			.after_eq:
			while cur <u lim do
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 8
				if tmp == 0 then
					break
				end
				cur += 1
			end
			if cur >=u lim then
				goto .fail
			end

			// ---- Value Dispatch ----
			.parse_val:
			tmp = 0
			mem64[stack + frame.v_fl] = tmp
			cb = mem8[cur]

			// Basic string "..." / """..."""
			if cb == 34 then
				tmp = cur
				tmp += 2
				if tmp <u lim then
					a0 = mem8[cur + 1]
					if a0 == 34 then
						a0 = mem8[cur + 2]
						if a0 == 34 then
							a0 = cur
							a1 = lim
							a2 = 0
							addr_stack @a3, frame.info_buf
							invoke _toml_doc_scan_ml_str
							if r0 == 0 then
								goto .fail
							end
							cur = r0
							mem64[stack + frame.v_fl] = r1
							tmp = mem64[stack + frame.info_buf]
							mem64[stack + frame.v_ptr] = tmp
							tmp = mem64[stack + frame.info_buf + 8]
							mem64[stack + frame.v_len] = tmp
							tmp = TOML_KV_STR
							mem64[stack + frame.kind_loc] = tmp
							goto .emit_scalar
						end
					end
				end
				cur += 1
				mem64[stack + frame.v_ptr] = cur
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 64
					if tmp == 0 then
						cur += 1
						continue
					end
					if cb == 34 then
						tmp = mem64[stack + frame.v_ptr]
						cb = cur
						cb -= tmp
						mem64[stack + frame.v_len] = cb
						cur += 1
						tmp = TOML_KV_STR
						mem64[stack + frame.kind_loc] = tmp
						goto .emit_scalar
					elseif cb == 92 then
						tmp = mem64[stack + frame.v_fl]
						tmp |= TOML_FLAG_ESCAPED
						mem64[stack + frame.v_fl] = tmp
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						match cb
							when 34, 92, 98, 102, 110, 114, 116 then
								cur += 1
							else
								a0 = cur
								a1 = lim
								a2 = 0
								invoke _toml_scan_basic_esc
								if r0 == 0 then
									goto .fail
								end
								cur = r0
						end
					else
						goto .fail
					end
				end
				goto .fail
			end

			// Literal string '...' / '''...'''
			if cb == 39 then
				tmp = cur
				tmp += 2
				if tmp <u lim then
					a0 = mem8[cur + 1]
					if a0 == 39 then
						a0 = mem8[cur + 2]
						if a0 == 39 then
							a0 = cur
							a1 = lim
							a2 = 1
							addr_stack @a3, frame.info_buf
							invoke _toml_doc_scan_ml_str
							if r0 == 0 then
								goto .fail
							end
							cur = r0
							mem64[stack + frame.v_fl] = r1
							tmp = mem64[stack + frame.info_buf]
							mem64[stack + frame.v_ptr] = tmp
							tmp = mem64[stack + frame.info_buf + 8]
							mem64[stack + frame.v_len] = tmp
							tmp = TOML_KV_STR
							mem64[stack + frame.kind_loc] = tmp
							goto .emit_scalar
						end
					end
				end
				cur += 1
				mem64[stack + frame.v_ptr] = cur
				tmp = TOML_FLAG_LITERAL
				mem64[stack + frame.v_fl] = tmp
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 128
					if tmp == 0 then
						cur += 1
						continue
					end
					if cb == 39 then
						tmp = mem64[stack + frame.v_ptr]
						cb = cur
						cb -= tmp
						mem64[stack + frame.v_len] = cb
						cur += 1
						tmp = TOML_KV_STR
						mem64[stack + frame.kind_loc] = tmp
						goto .emit_scalar
					else
						goto .fail
					end
				end
				goto .fail
			end

			// Container: Array '[' or Inline Table '{'
			if cb == 91 then
				tmp = TOML_ARRAY_BEGIN
				goto .open_container
			end
			if cb == 123 then
				tmp = TOML_INLINE_TABLE_BEGIN
				.open_container:
				mem64[stack + frame.kind_loc] = tmp
				mem64[stack + frame.v_ptr] = cur
				cur += 1
				a0 = mem64[stack + frame.cap_loc]
				if cnt >=u a0 then
					goto .fail
				end
				a0 = cnt
				a0 <<= 5
				a0 += toks
				mem8[a0 + TomlToken.kind] = tmp
				tmp = mem64[stack + frame.k_fl]
				mem8[a0 + TomlToken.flags] = tmp
				tmp = 0
				mem16[a0 + TomlToken._pad] = tmp
				a1 = mem64[stack + frame.cur_par]
				mem32[a0 + TomlToken.parent] = a1
				tmp = -1
				mem32[a0 + TomlToken.next_sibling] = tmp
				tmp = mem64[stack + frame.ln_loc]
				mem32[a0 + TomlToken.line] = tmp
				tmp = mem64[stack + frame.k_ptr]
				cb = mem64[stack + frame.src_loc]
				if tmp >=u cb then
					tmp -= cb
				else
					tmp = 0
				end
				mem32[a0 + TomlToken.key_off] = tmp
				tmp = mem64[stack + frame.k_len]
				mem32[a0 + TomlToken.key_len] = tmp
				tmp = mem64[stack + frame.v_ptr]
				tmp -= cb
				mem32[a0 + TomlToken.val_off] = tmp
				tmp = 0
				mem32[a0 + TomlToken.val_len] = tmp

				a2 = mem64[stack + frame.last_sib]
				if a2 >=s 0 then
					a2 <<= 5
					a2 += toks
					mem32[a2 + TomlToken.next_sibling] = cnt
				end
				if a1 <s 0 then
					mem64[stack + frame.root_last] = cnt
				end
				mem64[stack + frame.cur_par] = cnt
				tmp = -1
				mem64[stack + frame.last_sib] = tmp
				tmp = 0
				mem64[stack + frame.exp_sep] = tmp
				tmp = mem64[stack + frame.depth_loc]
				tmp += 1
				mem64[stack + frame.depth_loc] = tmp
				cnt += 1
				goto .main_lp
			end

			// Inline fast path: true / false
			if cb == 116 then
				a0 = cur
				a0 += 4
				if a0 >u lim then
					goto .fail
				end
				a1:32 = mem32[cur]
				movi @tmp, 0x65757274
				if a1 ~= tmp then
					goto .fail
				end
				if a0 <u lim then
					cb = mem8[a0]
					tmp = mem8[lut + cb]
					tmp &= 2
					if tmp == 0 then
						goto .fail
					end
				end
				mem64[stack + frame.v_ptr] = cur
				tmp = 4
				mem64[stack + frame.v_len] = tmp
				tmp = TOML_KV_BOOL
				mem64[stack + frame.kind_loc] = tmp
				cur = a0
				goto .emit_scalar
			end
			if cb == 102 then
				a0 = cur
				a0 += 5
				if a0 >u lim then
					goto .fail
				end
				a1:32 = mem32[cur]
				movi @tmp, 0x736c6166
				if a1 ~= tmp then
					goto .fail
				end
				cb = mem8[cur + 4]
				if cb ~= 101 then
					goto .fail
				end
				if a0 <u lim then
					cb = mem8[a0]
					tmp = mem8[lut + cb]
					tmp &= 2
					if tmp == 0 then
						goto .fail
					end
				end
				mem64[stack + frame.v_ptr] = cur
				tmp = 5
				mem64[stack + frame.v_len] = tmp
				tmp = TOML_KV_BOOL
				mem64[stack + frame.kind_loc] = tmp
				cur = a0
				goto .emit_scalar
			end

			// Inline fast path: plain decimal int (0 or [1-9][0-9]{0..17}) & simple decimal float
			if cb >=u 48 then
				if cb <=u 57 then
					a0 = cur
					a0 += 1
					if cb ~= 48 then
						a1 = lim
						a1 -= cur
						if a1 >u 18 then
							a1 = 18
						end
						a1 += cur
						while a0 <u a1 do
							cb = mem8[a0]
							cb -= 48
							if cb >u 9 then
								break
							end
							a0 += 1
						end
					end
					if a0 >=u lim then
						mem64[stack + frame.v_ptr] = cur
						tmp = a0
						tmp -= cur
						mem64[stack + frame.v_len] = tmp
						tmp = TOML_KV_INT
						mem64[stack + frame.kind_loc] = tmp
						cur = a0
						goto .emit_scalar
					end
					cb = mem8[a0]
					tmp = mem8[lut + cb]
					tmp &= 2
					if tmp ~= 0 then
						mem64[stack + frame.v_ptr] = cur
						tmp = a0
						tmp -= cur
						mem64[stack + frame.v_len] = tmp
						tmp = TOML_KV_INT
						mem64[stack + frame.kind_loc] = tmp
						cur = a0
						goto .emit_scalar
					end
					if cb == 46 then
						a0 += 1
						a1 = a0
						while a0 <u lim do
							cb = mem8[a0]
							cb -= 48
							if cb >u 9 then
								break
							end
							a0 += 1
						end
						if a0 >u a1 then
							if a0 >=u lim then
								mem64[stack + frame.v_ptr] = cur
								tmp = a0
								tmp -= cur
								mem64[stack + frame.v_len] = tmp
								tmp = TOML_KV_FLOAT
								mem64[stack + frame.kind_loc] = tmp
								cur = a0
								goto .emit_scalar
							end
							cb = mem8[a0]
							tmp = mem8[lut + cb]
							tmp &= 2
							if tmp ~= 0 then
								mem64[stack + frame.v_ptr] = cur
								tmp = a0
								tmp -= cur
								mem64[stack + frame.v_len] = tmp
								tmp = TOML_KV_FLOAT
								mem64[stack + frame.kind_loc] = tmp
								cur = a0
								goto .emit_scalar
							end
						end
					end
				end
			end

			// Scalar fallback: signed/radix/underscore/19-digit int, exp/inf/nan float, datetime
			mem64[stack + frame.v_ptr] = cur
			a0 = cur
			a1 = lim
			addr_stack @a2, frame.v_fl
			invoke _toml_doc_scan_val_scalar
			if r0 == 0 then
				goto .fail
			end
			tmp = r0
			cb = mem64[stack + frame.v_ptr]
			tmp -= cb
			mem64[stack + frame.v_len] = tmp
			mem64[stack + frame.kind_loc] = r1
			cur = r0

			.emit_scalar:
			tmp = mem64[stack + frame.cap_loc]
			if cnt >=u tmp then
				goto .fail
			end
			a0 = cnt
			a0 <<= 5
			a0 += toks
			tmp = mem64[stack + frame.kind_loc]
			mem8[a0 + TomlToken.kind] = tmp
			tmp = mem64[stack + frame.k_fl]
			cb = mem64[stack + frame.v_fl]
			tmp |= cb
			mem8[a0 + TomlToken.flags] = tmp
			tmp = 0
			mem16[a0 + TomlToken._pad] = tmp
			a1 = mem64[stack + frame.cur_par]
			mem32[a0 + TomlToken.parent] = a1
			tmp = -1
			mem32[a0 + TomlToken.next_sibling] = tmp
			tmp = mem64[stack + frame.ln_loc]
			mem32[a0 + TomlToken.line] = tmp
			cb >>= 8
			if cb ~= 0 then
				tmp += cb
				mem64[stack + frame.ln_loc] = tmp
			end
			cb = mem64[stack + frame.src_loc]
			tmp = mem64[stack + frame.k_ptr]
			if tmp >=u cb then
				tmp -= cb
			else
				tmp = 0
			end
			mem32[a0 + TomlToken.key_off] = tmp
			tmp = mem64[stack + frame.k_len]
			mem32[a0 + TomlToken.key_len] = tmp
			tmp = mem64[stack + frame.v_ptr]
			tmp -= cb
			mem32[a0 + TomlToken.val_off] = tmp
			tmp = mem64[stack + frame.v_len]
			mem32[a0 + TomlToken.val_len] = tmp

			a2 = mem64[stack + frame.last_sib]
			if a2 >=s 0 then
				a2 <<= 5
				a2 += toks
				mem32[a2 + TomlToken.next_sibling] = cnt
			end
			mem64[stack + frame.last_sib] = cnt
			if a1 <s 0 then
				mem64[stack + frame.root_last] = cnt
			end
			cnt += 1

			// Post-scalar delimiter or EOL
			tmp = mem64[stack + frame.depth_loc]
			if tmp ~= 0 then
				if cur <u lim then
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 2
					if tmp == 0 then
						goto .fail
					end
				end
				tmp = 1
				mem64[stack + frame.exp_sep] = tmp
				goto .main_lp
			end

			.consume_eol:
			a1 = mem64[stack + frame.ln_loc]
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 10 then
						cur += 1
						a1 += 1
						mem64[stack + frame.ln_loc] = a1
						goto .main_lp
					when 32, 9 then
						cur += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .fail
						end
						cur += 1
						a1 += 1
						mem64[stack + frame.ln_loc] = a1
						goto .main_lp
					when 35 then
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 4
							if tmp == 0 then
								cur += 1
								continue
							end
							if cb == 10 then
								cur += 1
								a1 += 1
								mem64[stack + frame.ln_loc] = a1
								goto .main_lp
							elseif cb == 13 then
								cur += 1
								if cur >=u lim then
									goto .fail
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .fail
								end
								cur += 1
								a1 += 1
								mem64[stack + frame.ln_loc] = a1
								goto .main_lp
							else
								goto .fail
							end
						end
						mem64[stack + frame.ln_loc] = a1
						goto .main_lp
					else
						goto .fail
				end
			end
			mem64[stack + frame.ln_loc] = a1
			goto .main_lp

			// ---- Inside Container (ARRAY or INLINE_TABLE; zero depth cap!) ----
			.in_container:
			a0 = mem64[stack + frame.cur_par]
			a0 <<= 5
			a0 += toks
			cb = mem8[a0 + TomlToken.kind]
			if cb == TOML_INLINE_TABLE_BEGIN then
				goto .in_itbl
			end

			// Inside ARRAY [...]
			a1 = mem64[stack + frame.ln_loc]
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 32, 9 then
						cur += 1
					when 10 then
						cur += 1
						a1 += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .fail
						end
						cur += 1
						a1 += 1
					when 35 then
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 4
							if tmp == 0 then
								cur += 1
								continue
							end
							if cb == 10 then
								cur += 1
								a1 += 1
								break
							elseif cb == 13 then
								cur += 1
								if cur >=u lim then
									goto .fail
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .fail
								end
								cur += 1
								a1 += 1
								break
							else
								goto .fail
							end
						end
					else
						break
				end
			end
			mem64[stack + frame.ln_loc] = a1
			if cur >=u lim then
				goto .fail
			end
			cb = mem8[cur]
			if cb == 93 then
				goto .close_cont
			end
			tmp = mem64[stack + frame.exp_sep]
			if tmp ~= 0 then
				if cb ~= 44 then
					goto .fail
				end
				cur += 1
				a1 = mem64[stack + frame.ln_loc]
				while cur <u lim do
					cb = mem8[cur]
					match cb
						when 32, 9 then
							cur += 1
						when 10 then
							cur += 1
							a1 += 1
						when 13 then
							cur += 1
							if cur >=u lim then
								goto .fail
							end
							cb = mem8[cur]
							if cb ~= 10 then
								goto .fail
							end
							cur += 1
							a1 += 1
						when 35 then
							cur += 1
							while cur <u lim do
								cb = mem8[cur]
								tmp = mem8[lut + cb]
								tmp &= 4
								if tmp == 0 then
									cur += 1
									continue
								end
								if cb == 10 then
									cur += 1
									a1 += 1
									break
								elseif cb == 13 then
									cur += 1
									if cur >=u lim then
										goto .fail
									end
									cb = mem8[cur]
									if cb ~= 10 then
										goto .fail
									end
									cur += 1
									a1 += 1
									break
								else
									goto .fail
								end
							end
						else
							break
					end
				end
				mem64[stack + frame.ln_loc] = a1
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb == 93 then
					goto .close_cont
				end
				tmp = 0
				mem64[stack + frame.exp_sep] = tmp
			end
			tmp = 0
			mem64[stack + frame.k_ptr] = tmp
			mem64[stack + frame.k_len] = tmp
			mem64[stack + frame.k_fl] = tmp
			goto .parse_val

			// Inside INLINE TABLE { ... }
			.in_itbl:
			while cur <u lim do
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 8
				if tmp == 0 then
					break
				end
				cur += 1
			end
			if cur >=u lim then
				goto .fail
			end
			cb = mem8[cur]
			if cb == 125 then
				goto .close_cont
			end
			tmp = mem64[stack + frame.exp_sep]
			if tmp ~= 0 then
				if cb ~= 44 then
					goto .fail
				end
				cur += 1
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb == 125 then
					goto .fail
				end
				tmp = 0
				mem64[stack + frame.exp_sep] = tmp
			end
			goto .parse_kv

			.close_cont:
			cur += 1
			a0 = mem64[stack + frame.cur_par]
			a1 = a0
			a1 <<= 5
			a1 += toks
			tmp:32 = mem32[a1 + TomlToken.parent]
			tmp = sext32(tmp)
			mem64[stack + frame.cur_par] = tmp
			mem64[stack + frame.last_sib] = a0
			tmp = mem64[stack + frame.depth_loc]
			tmp -= 1
			mem64[stack + frame.depth_loc] = tmp
			if tmp == 0 then
				goto .consume_eol
			end
			tmp = 1
			mem64[stack + frame.exp_sep] = tmp
			goto .main_lp

			.eof:
			a0 = mem64[stack + frame.out_loc]
			tmp = mem64[stack + frame.src_loc]
			mem64[a0 + TomlDoc.src] = tmp
			tmp = mem64[stack + frame.len_loc]
			mem64[a0 + TomlDoc.len] = tmp
			mem64[a0 + TomlDoc.tokens] = toks
			mem32[a0 + TomlDoc.count] = cnt
			tmp = mem64[stack + frame.cap_loc]
			mem32[a0 + TomlDoc.cap] = tmp
			r0 = 1
			goto .done

			.fail:
			r0 = 0
			.done:
		end
		ret
	end

// validate(src: arg0, len: arg1) -> 1 if valid TOML v1.0 + UTF-8, else 0 (0 heap memory!)
validate:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, depth @ abi.s2, exp_sep @ abi.s3, lut @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		if a1 == 0 then
			r0 = 1
			ret
		end
		if a0 == 0 then
			r0 = 0
			ret
		end

		// 256-byte bitset on stack = 2048 container nesting levels, 0 heap memory!
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stk: u8[256]), align 16
			cur = a0
			lim = a0
			lim += a1
			invoke _toml_validate_utf8_scalar
			if r0 == 0 then
				goto .fail
			end
			addr.near @lut, _toml_lut_doc
			depth = 0
			exp_sep = 0

			.v_lp:
			if depth ~= 0 then
				goto .v_cont
			end
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 32, 9, 10 then
						cur += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .fail
						end
						cur += 1
					when 35 then
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 4
							if tmp == 0 then
								cur += 1
								continue
							end
							if cb == 10 then
								cur += 1
								break
							elseif cb == 13 then
								cur += 1
								if cur >=u lim then
									goto .fail
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .fail
								end
								cur += 1
								break
							else
								goto .fail
							end
						end
					else
						break
				end
			end
			if cur >=u lim then
				r0 = 1
				goto .done
			end

			cb = mem8[cur]
			if cb == 91 then
				cur += 1
				a3 = 0
				if cur <u lim then
					cb = mem8[cur]
					if cb == 91 then
						cur += 1
						a3 = 1
					end
				end
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				a0 = cur
				a1 = lim
				a2 = 0
				// Save a3 in exp_sep (0 at depth 0)
				exp_sep = a3
				invoke _toml_doc_scan_key_slow
				if r0 == 0 then
					goto .fail
				end
				cur = r0
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb ~= 93 then
					goto .fail
				end
				cur += 1
				if exp_sep ~= 0 then
					exp_sep = 0
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb ~= 93 then
						goto .fail
					end
					cur += 1
				end
				goto .v_eol
			end

			.v_kv:
			a2 = cur
			cb = mem8[cur]
			tmp = mem8[lut + cb]
			tmp &= 1
			if tmp ~= 0 then
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 1
					if tmp == 0 then
						break
					end
					cur += 1
				end
				a0 = cur
				while a0 <u lim do
					cb = mem8[a0]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					a0 += 1
				end
				if a0 >=u lim then
					goto .fail
				end
				cb = mem8[a0]
				if cb == 61 then
					cur = a0
					cur += 1
					goto .v_after_eq
				elseif cb == 46 then
					a0 = a2
					a1 = lim
					a2 = 0
					invoke _toml_doc_scan_key_slow
					if r0 == 0 then
						goto .fail
					end
					cur = r0
				else
					goto .fail
				end
			else
				a0 = cur
				a1 = lim
				a2 = 0
				invoke _toml_doc_scan_key_slow
				if r0 == 0 then
					goto .fail
				end
				cur = r0
			end
			while cur <u lim do
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 8
				if tmp == 0 then
					break
				end
				cur += 1
			end
			if cur >=u lim then
				goto .fail
			end
			cb = mem8[cur]
			if cb ~= 61 then
				goto .fail
			end
			cur += 1

			.v_after_eq:
			while cur <u lim do
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 8
				if tmp == 0 then
					break
				end
				cur += 1
			end
			if cur >=u lim then
				goto .fail
			end

			.v_val:
			cb = mem8[cur]
			if cb == 34 then
				tmp = cur
				tmp += 2
				if tmp <u lim then
					a0 = mem8[cur + 1]
					if a0 == 34 then
						a0 = mem8[cur + 2]
						if a0 == 34 then
							a0 = cur
							a1 = lim
							a2 = 0
							a3 = 0
							invoke _toml_doc_scan_ml_str
							if r0 == 0 then
								goto .fail
							end
							cur = r0
							goto .v_post_scalar
						end
					end
				end
				cur += 1
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 64
					if tmp == 0 then
						cur += 1
						continue
					end
					if cb == 34 then
						cur += 1
						goto .v_post_scalar
					elseif cb == 92 then
						cur += 1
						a0 = cur
						a1 = lim
						a2 = 0
						invoke _toml_scan_basic_esc
						if r0 == 0 then
							goto .fail
						end
						cur = r0
					else
						goto .fail
					end
				end
				goto .fail
			end

			if cb == 39 then
				tmp = cur
				tmp += 2
				if tmp <u lim then
					a0 = mem8[cur + 1]
					if a0 == 39 then
						a0 = mem8[cur + 2]
						if a0 == 39 then
							a0 = cur
							a1 = lim
							a2 = 1
							a3 = 0
							invoke _toml_doc_scan_ml_str
							if r0 == 0 then
								goto .fail
							end
							cur = r0
							goto .v_post_scalar
						end
					end
				end
				cur += 1
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 128
					if tmp == 0 then
						cur += 1
						continue
					end
					if cb == 39 then
						cur += 1
						goto .v_post_scalar
					else
						goto .fail
					end
				end
				goto .fail
			end

			if cb == 91 then
				if depth >=u 2048 then
					goto .fail
				end
				cur += 1
				// Clear bit depth in stk
				a0 = depth
				a0 >>= 3
				a1 = depth
				a1 &= 7
				a2 = 1
				if_arch aarch64
					lsl @a2, @a2, @a1
				elseif_arch x86_64
					mov rcx, @a1
					shl @a2, cl
				end
				a2 = ~a2
				addr_stack @a3, frame.stk
				cb = mem8[a3 + a0]
				cb &= a2
				mem8[a3 + a0] = cb
				depth += 1
				exp_sep = 0
				goto .v_lp
			end
			if cb == 123 then
				if depth >=u 2048 then
					goto .fail
				end
				cur += 1
				// Set bit depth in stk
				a0 = depth
				a0 >>= 3
				a1 = depth
				a1 &= 7
				a2 = 1
				if_arch aarch64
					lsl @a2, @a2, @a1
				elseif_arch x86_64
					mov rcx, @a1
					shl @a2, cl
				end
				addr_stack @a3, frame.stk
				cb = mem8[a3 + a0]
				cb |= a2
				mem8[a3 + a0] = cb
				depth += 1
				exp_sep = 0
				goto .v_lp
			end

			a0 = cur
			a1 = lim
			a2 = 0
			invoke _toml_doc_scan_val_scalar
			if r0 == 0 then
				goto .fail
			end
			cur = r0

			.v_post_scalar:
			if depth ~= 0 then
				if cur <u lim then
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 2
					if tmp == 0 then
						goto .fail
					end
				end
				exp_sep = 1
				goto .v_lp
			end

			.v_eol:
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 10 then
						cur += 1
						goto .v_lp
					when 32, 9 then
						cur += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .fail
						end
						cur += 1
						goto .v_lp
					when 35 then
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 4
							if tmp == 0 then
								cur += 1
								continue
							end
							if cb == 10 then
								cur += 1
								goto .v_lp
							elseif cb == 13 then
								cur += 1
								if cur >=u lim then
									goto .fail
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .fail
								end
								cur += 1
								goto .v_lp
							else
								goto .fail
							end
						end
						goto .v_lp
					else
						goto .fail
				end
			end
			goto .v_lp

			.v_cont:
			a0 = depth
			a0 -= 1
			a1 = a0
			a1 >>= 3
			a2 = a0
			a2 &= 7
			addr_stack @a3, frame.stk
			cb = mem8[a3 + a1]
			if_arch aarch64
				lsr @cb, @cb, @a2
			elseif_arch x86_64
				mov rcx, @a2
				shr @cb, cl
			end
			cb &= 1
			if cb ~= 0 then
				// Inline table
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb == 125 then
					cur += 1
					depth -= 1
					if depth == 0 then
						goto .v_eol
					end
					exp_sep = 1
					goto .v_lp
				end
				if exp_sep ~= 0 then
					if cb ~= 44 then
						goto .fail
					end
					cur += 1
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 8
						if tmp == 0 then
							break
						end
						cur += 1
					end
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb == 125 then
						goto .fail
					end
					exp_sep = 0
				end
				goto .v_kv
			end

			// Array
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 32, 9, 10 then
						cur += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .fail
						end
						cur += 1
					when 35 then
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 4
							if tmp == 0 then
								cur += 1
								continue
							end
							if cb == 10 then
								cur += 1
								break
							elseif cb == 13 then
								cur += 1
								if cur >=u lim then
									goto .fail
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .fail
								end
								cur += 1
								break
							else
								goto .fail
							end
						end
					else
						break
				end
			end
			if cur >=u lim then
				goto .fail
			end
			cb = mem8[cur]
			if cb == 93 then
				cur += 1
				depth -= 1
				if depth == 0 then
					goto .v_eol
				end
				exp_sep = 1
				goto .v_lp
			end
			if exp_sep ~= 0 then
				if cb ~= 44 then
					goto .fail
				end
				cur += 1
				while cur <u lim do
					cb = mem8[cur]
					match cb
						when 32, 9, 10 then
							cur += 1
						when 13 then
							cur += 1
							if cur >=u lim then
								goto .fail
							end
							cb = mem8[cur]
							if cb ~= 10 then
								goto .fail
							end
							cur += 1
						when 35 then
							cur += 1
							while cur <u lim do
								cb = mem8[cur]
								tmp = mem8[lut + cb]
								tmp &= 4
								if tmp == 0 then
									cur += 1
									continue
								end
								if cb == 10 then
									cur += 1
									break
								elseif cb == 13 then
									cur += 1
									if cur >=u lim then
										goto .fail
									end
									cb = mem8[cur]
									if cb ~= 10 then
										goto .fail
									end
									cur += 1
									break
								else
									goto .fail
								end
							end
						else
							break
					end
				end
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb == 93 then
					cur += 1
					depth -= 1
					if depth == 0 then
						goto .v_eol
					end
					exp_sep = 1
					goto .v_lp
				end
				exp_sep = 0
			end
			goto .v_val

			.fail:
			r0 = 0
			.done:
		end
		ret
	end

// first_child(doc: arg0, tok_idx: arg1) -> child index (i64) or -1
first_child:
	do
		let doc @ abi.arg0, idx @ abi.arg1
		let toks @ abi.arg2, cnt @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		if doc == 0 then
			res = -1
			ret
		end
		idx:32 := idx:32
		cnt:32 = mem32[doc + TomlDoc.count]
		if idx >=u cnt then
			res = -1
			ret
		end
		toks = mem64[doc + TomlDoc.tokens]
		t0 = idx
		t0 <<= 5
		t0 += toks
		t1 = mem8[t0 + TomlToken.kind]
		match t1
			when TOML_TABLE, TOML_ARRAY_TABLE, TOML_ARRAY_BEGIN, TOML_INLINE_TABLE_BEGIN then
				t0 = idx
				t0 += 1
				if t0 >=u cnt then
					res = -1
					ret
				end
				t1 = t0
				t1 <<= 5
				t1 += toks
				t1:32 = mem32[t1 + TomlToken.parent]
				t1 = sext32(t1)
				if t1 == idx then
					res := t0
					ret
				end
		end
		res = -1
		ret
	end

// next_sibling(doc: arg0, tok_idx: arg1) -> sibling index (i64) or -1
next_sibling:
	do
		let doc @ abi.arg0, idx @ abi.arg1
		let toks @ abi.arg2, cnt @ abi.arg3
		let t0 @ abi.t0
		let res @ abi.ret0

		if doc == 0 then
			res = -1
			ret
		end
		idx:32 := idx:32
		cnt:32 = mem32[doc + TomlDoc.count]
		if idx >=u cnt then
			res = -1
			ret
		end
		toks = mem64[doc + TomlDoc.tokens]
		t0 = idx
		t0 <<= 5
		t0 += toks
		res:32 = mem32[t0 + TomlToken.next_sibling]
		res = sext32(res)
		ret
	end

// table_get(doc: arg0, tbl_idx: arg1, key_ptr: arg2, key_len: arg3) -> token index (i64) or -1
// tbl_idx == -1 searches root-level keys and table headers!
table_get:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let src @ abi.s0, toks @ abi.s1, kptr @ abi.s2, klen @ abi.s3, idx @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		if a0 == 0 then
			r0 = -1
			ret
		end
		if a3 >u 0 then
			if a2 == 0 then
				r0 = -1
				ret
			end
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			src = mem64[a0 + TomlDoc.src]
			toks = mem64[a0 + TomlDoc.tokens]
			kptr = a2
			klen = a3
			a1 = sext32(a1)
			t0:32 = mem32[a0 + TomlDoc.count]
			if t0 == 0 then
				r0 = -1
				goto .done
			end
			t1 = -1
			if a1 == t1 then
				idx = 0
			elseif a1 <s 0 then
				r0 = -1
				goto .done
			else
				if a1 >=u t0 then
					r0 = -1
					goto .done
				end
				invoke first_child
				if r0 <s 0 then
					goto .done
				end
				idx = r0
			end

			while idx >=s 0 do
				a0 = idx
				a0 <<= 5
				a0 += toks
				t0:32 = mem32[a0 + TomlToken.key_len]
				if t0 == klen then
					a1:32 = mem32[a0 + TomlToken.key_off]
					a1 += src
					a2 = 0
					a3 = 1
					while a2 <u klen do
						t0 = mem8[a1 + a2]
						t1 = mem8[kptr + a2]
						if t0 ~= t1 then
							a3 = 0
							break
						end
						a2 += 1
					end
					if a3 ~= 0 then
						r0 = idx
						goto .done
					end
				end
				idx:32 = mem32[a0 + TomlToken.next_sibling]
				idx = sext32(idx)
			end
			r0 = -1
			.done:
		end
		ret
	end

// as_i64(doc: arg0, tok_idx: arg1) -> (val: ret0, ok: ret1)
as_i64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, acc @ abi.s2, neg @ abi.s3, fl @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		a1:32 := a1:32
		tmp:32 = mem32[a0 + TomlDoc.count]
		if a1 >=u tmp then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			a2 = mem64[a0 + TomlDoc.tokens]
			a1 <<= 5
			a2 += a1
			cb = mem8[a2 + TomlToken.kind]
			if cb ~= TOML_KV_INT then
				goto .fail
			end
			fl = mem8[a2 + TomlToken.flags]
			cur = mem64[a0 + TomlDoc.src]
			tmp:32 = mem32[a2 + TomlToken.val_off]
			cur += tmp
			lim:32 = mem32[a2 + TomlToken.val_len]
			lim += cur
			if cur >=u lim then
				goto .fail
			end

			acc = 0
			neg = 0
			tmp = fl
			tmp &= (TOML_FLAG_HEX_INT | TOML_FLAG_OCT_INT | TOML_FLAG_BIN_INT)
			if tmp ~= 0 then
				a1 = lim
				a1 -= cur
				if a1 <u 2 then
					goto .fail
				end
				cur += 2
				addr.near @a0, _toml_lut_hex
				if tmp == TOML_FLAG_HEX_INT then
					while cur <u lim do
						cb = mem8[cur]
						cur += 1
						if cb == 95 then
							continue
						end
						cb = mem8[a0 + cb]
						if cb >=u 16 then
							goto .fail
						end
						a1 = acc
						a1 >>= 60
						if a1 ~= 0 then
							goto .fail
						end
						acc <<= 4
						acc |= cb
						neg += 1
					end
				elseif tmp == TOML_FLAG_OCT_INT then
					while cur <u lim do
						cb = mem8[cur]
						cur += 1
						if cb == 95 then
							continue
						end
						cb -= 48
						if cb >=u 8 then
							goto .fail
						end
						a1 = acc
						a1 >>= 61
						if a1 ~= 0 then
							goto .fail
						end
						acc <<= 3
						acc |= cb
						neg += 1
					end
				else
					while cur <u lim do
						cb = mem8[cur]
						cur += 1
						if cb == 95 then
							continue
						end
						cb -= 48
						if cb >=u 2 then
							goto .fail
						end
						a1 = acc
						a1 >>= 63
						if a1 ~= 0 then
							goto .fail
						end
						acc <<= 1
						acc |= cb
						neg += 1
					end
				end
				if neg == 0 then
					goto .fail
				end
				if acc <s 0 then
					goto .fail
				end
				r0 = acc
				r1 = 1
				goto .done
			end

			cb = mem8[cur]
			if cb == 45 then
				neg = 1
				cur += 1
			elseif cb == 43 then
				cur += 1
			end
			while cur <u lim do
				cb = mem8[cur]
				cur += 1
				if cb == 95 then
					continue
				end
				cb -= 48
				tmp = acc
				acc <<= 3
				tmp <<= 1
				acc += tmp
				acc += cb
			end
			if neg ~= 0 then
				acc = -acc
			end
			r0 = acc
			r1 = 1
			goto .done

			.fail:
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

// as_f64_bits(doc: arg0, tok_idx: arg1) -> (f64_bits: ret0, ok: ret1)
// Uses prs.scale_f64_bits for exact Clinger + Eisel-Lemire + BigInt IEEE-754 rounding!
as_f64_bits:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, mant @ abi.s2, dec_exp @ abi.s3, sig_d @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		a1:32 := a1:32
		tmp:32 = mem32[a0 + TomlDoc.count]
		if a1 >=u tmp then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(neg_loc: u64), align 16
			a2 = mem64[a0 + TomlDoc.tokens]
			a1 <<= 5
			a2 += a1
			cb = mem8[a2 + TomlToken.kind]
			if cb ~= TOML_KV_FLOAT then
				goto .fail
			end
			cur = mem64[a0 + TomlDoc.src]
			tmp:32 = mem32[a2 + TomlToken.val_off]
			cur += tmp
			lim:32 = mem32[a2 + TomlToken.val_len]
			lim += cur
			if cur >=u lim then
				goto .fail
			end

			tmp = 0
			cb = mem8[cur]
			if cb == 45 then
				tmp = 1
				cur += 1
			elseif cb == 43 then
				cur += 1
			end
			mem64[stack + frame.neg_loc] = tmp
			if cur >=u lim then
				goto .fail
			end

			cb = mem8[cur]
			if cb == 105 then
				movi @r0, 0x7ff0000000000000
				if tmp ~= 0 then
					movi @a1, 0x8000000000000000
					r0 |= a1
				end
				r1 = 1
				goto .done
			end
			if cb == 110 then
				movi @r0, 0x7ff8000000000000
				if tmp ~= 0 then
					movi @a1, 0x8000000000000000
					r0 |= a1
				end
				r1 = 1
				goto .done
			end

			mant = 0
			dec_exp = 0
			sig_d = 0
			// Integer digits
			while cur <u lim do
				cb = mem8[cur]
				if cb == 95 then
					cur += 1
					continue
				end
				cb -= 48
				if cb >u 9 then
					break
				end
				if sig_d == 0 then
					if cb ~= 0 then
						mant = cb
						sig_d = 1
					end
				elseif sig_d <u 19 then
					tmp = mant
					mant <<= 3
					tmp <<= 1
					mant += tmp
					mant += cb
					sig_d += 1
				else
					tmp = 10000
					if dec_exp <s tmp then
						dec_exp += 1
					end
				end
				cur += 1
			end

			// Fractional digits
			if cur <u lim then
				cb = mem8[cur]
				if cb == 46 then
					cur += 1
					while cur <u lim do
						cb = mem8[cur]
						if cb == 95 then
							cur += 1
							continue
						end
						cb -= 48
						if cb >u 9 then
							break
						end
						if sig_d == 0 then
							if cb == 0 then
								tmp = -10000
								if dec_exp >s tmp then
									dec_exp -= 1
								end
							else
								mant = cb
								sig_d = 1
								dec_exp -= 1
							end
						elseif sig_d <u 19 then
							tmp = mant
							mant <<= 3
							tmp <<= 1
							mant += tmp
							mant += cb
							sig_d += 1
							dec_exp -= 1
						end
						cur += 1
					end
				end
			end

			// Exponent digits
			if cur <u lim then
				cb = mem8[cur]
				a2 = 0
				if cb == 101 then
					a2 = 1
				elseif cb == 69 then
					a2 = 1
				end
				if a2 ~= 0 then
					cur += 1
					if cur >=u lim then
						goto .fail
					end
					a3 = 0
					cb = mem8[cur]
					if cb == 45 then
						a3 = 1
						cur += 1
					elseif cb == 43 then
						cur += 1
					end
					if cur >=u lim then
						goto .fail
					end
					a1 = 0
					while cur <u lim do
						cb = mem8[cur]
						if cb == 95 then
							cur += 1
							continue
						end
						cb -= 48
						if cb >u 9 then
							break
						end
						tmp = 10000
						if a1 <u tmp then
							tmp = a1
							a1 <<= 3
							tmp <<= 1
							a1 += tmp
							a1 += cb
						end
						cur += 1
					end
					if a3 ~= 0 then
						a1 = -a1
					end
					dec_exp += a1
				end
			end

			a0 = mant
			a1 = dec_exp
			a2 = mem64[stack + frame.neg_loc]
			invoke prs.scale_f64_bits
			r1 = 1
			goto .done

			.fail:
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

// as_bool(doc: arg0, tok_idx: arg1) -> (val: ret0, ok: ret1)
as_bool:
	do
		let doc @ abi.arg0, idx @ abi.arg1
		let toks @ abi.arg2, src @ abi.arg3
		let t0 @ abi.t0
		let r0 @ abi.ret0, r1 @ abi.ret1

		if doc == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		idx:32 := idx:32
		t0:32 = mem32[doc + TomlDoc.count]
		if idx >=u t0 then
			r0 = 0
			r1 = 0
			ret
		end
		toks = mem64[doc + TomlDoc.tokens]
		t0 = idx
		t0 <<= 5
		toks += t0
		t0 = mem8[toks + TomlToken.kind]
		if t0 ~= TOML_KV_BOOL then
			r0 = 0
			r1 = 0
			ret
		end
		src = mem64[doc + TomlDoc.src]
		t0:32 = mem32[toks + TomlToken.val_off]
		t0 = mem8[src + t0]
		if t0 == 116 then
			r0 = 1
			r1 = 1
			ret
		elseif t0 == 102 then
			r0 = 0
			r1 = 1
			ret
		end
		r0 = 0
		r1 = 0
		ret
	end

// as_datetime(doc: arg0, tok_idx: arg1, out: arg2) -> bool
as_datetime:
	do
		let doc @ abi.arg0, idx @ abi.arg1, out @ abi.arg2
		let toks @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0

		if doc == 0 then
			r0 = 0
			ret
		end
		if out == 0 then
			r0 = 0
			ret
		end
		idx:32 := idx:32
		t0:32 = mem32[doc + TomlDoc.count]
		if idx >=u t0 then
			r0 = 0
			ret
		end
		toks = mem64[doc + TomlDoc.tokens]
		t0 = idx
		t0 <<= 5
		toks += t0
		t0 = mem8[toks + TomlToken.kind]
		if t0 <u TOML_KV_OFFSET_DT then
			r0 = 0
			ret
		end
		if t0 >u TOML_KV_LOCAL_TIME then
			r0 = 0
			ret
		end
		t0 = mem64[doc + TomlDoc.src]
		t1:32 = mem32[toks + TomlToken.val_off]
		t0 += t1
		idx:32 = mem32[toks + TomlToken.val_len]
		doc := t0
		tail_invoke parse_datetime
	end

// unescape_tok(doc: arg0, tok_idx: arg1, dst: arg2, cap: arg3) -> (written: ret0, ok: ret1)
// O(1) fast 8-byte memcpy when (flags & TOML_FLAG_ESCAPED) == 0!
unescape_tok:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		a1:32 := a1:32
		t0:32 = mem32[a0 + TomlDoc.count]
		if a1 >=u t0 then
			r0 = 0
			r1 = 0
			ret
		end
		t1 = mem64[a0 + TomlDoc.tokens]
		t0 = a1
		t0 <<= 5
		t1 += t0
		t0 = mem8[t1 + TomlToken.kind]
		if t0 ~= TOML_KV_STR then
			r0 = 0
			r1 = 0
			ret
		end
		t0 = mem64[a0 + TomlDoc.src]
		a0:32 = mem32[t1 + TomlToken.val_off]
		a0 += t0
		a1:32 = mem32[t1 + TomlToken.val_len]
		t0 = mem8[t1 + TomlToken.flags]
		t0 &= TOML_FLAG_ESCAPED
		if t0 ~= 0 then
			tail_invoke unescape
		end
		// Fast clean memcpy!
		if a1 >u a3 then
			r0 = 0
			r1 = 0
			ret
		end
		if a1 == 0 then
			r0 = 0
			r1 = 1
			ret
		end
		if a2 == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		t1 = a1
		while a1 >=u 8 do
			t0 = mem64[a0]
			mem64[a2] = t0
			a0 += 8
			a2 += 8
			a1 -= 8
		end
		while a1 >u 0 do
			t0 = mem8[a0]
			mem8[a2] = t0
			a0 += 1
			a2 += 1
			a1 -= 1
		end
		r0 := t1
		r1 = 1
		ret
	end

// index_structural(src: arg0, len: arg1, out_idx: arg2, out_cap: arg3) -> count (>=0), -1 overflow/arg, -2 unclosed string
// Scalar Stage-1 TOML structural indexer (exact parity with _simd and _avx2).
index_structural:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let src @ abi.s0, slen @ abi.s1, out @ abi.s2, cap @ abi.s3, cnt @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		if a1 == 0 then
			r0 = 0
			ret
		end
		if a0 == 0 then
			r0 = -1
			ret
		end
		movi @tmp, 0xffffffff
		if a1 >u tmp then
			r0 = -1
			ret
		end
		if a2 == 0 then
			if a3 >u 0 then
				r0 = -1
				ret
			end
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			src = a0
			slen = a1
			out = a2
			cap = a3
			cnt = 0
			a0 = 0  // pos
			a1 = 0  // state: 0=norm, 1=comment, 2=basic_str, 3=ml_basic, 4=lit_str, 5=ml_lit

			while a0 <u slen do
				cb = mem8[src + a0]
				match a1
					when 0 then
						match cb
							when 91, 93, 123, 125, 61, 44, 10 then
								if cnt >=u cap then
									r0 = -1
									goto .done
								end
								tmp = cnt
								tmp <<= 2
								mem32[out + tmp] = a0
								cnt += 1
								a0 += 1
							when 35 then
								a1 = 1
								a0 += 1
							when 34 then
								if cnt >=u cap then
									r0 = -1
									goto .done
								end
								tmp = cnt
								tmp <<= 2
								mem32[out + tmp] = a0
								cnt += 1
								tmp = a0
								tmp += 2
								if tmp <u slen then
									tmp = src
									tmp += a0
									a2 = mem8[tmp + 1]
									if a2 == 34 then
										a2 = mem8[tmp + 2]
										if a2 == 34 then
											a1 = 3
											a0 += 3
											continue
										end
									end
								end
								a1 = 2
								a0 += 1
							when 39 then
								if cnt >=u cap then
									r0 = -1
									goto .done
								end
								tmp = cnt
								tmp <<= 2
								mem32[out + tmp] = a0
								cnt += 1
								tmp = a0
								tmp += 2
								if tmp <u slen then
									tmp = src
									tmp += a0
									a2 = mem8[tmp + 1]
									if a2 == 39 then
										a2 = mem8[tmp + 2]
										if a2 == 39 then
											a1 = 5
											a0 += 3
											continue
										end
									end
								end
								a1 = 4
								a0 += 1
							else
								a0 += 1
						end
					when 1 then
						if cb == 10 then
							if cnt >=u cap then
								r0 = -1
								goto .done
							end
							tmp = cnt
							tmp <<= 2
							mem32[out + tmp] = a0
							cnt += 1
							a1 = 0
						end
						a0 += 1
					when 2 then
						if cb == 92 then
							a0 += 2
						elseif cb == 34 then
							a1 = 0
							a0 += 1
						else
							a0 += 1
						end
					when 3 then
						if cb == 92 then
							a0 += 2
						elseif cb == 34 then
							a2 = 0
							tmp = a0
							while tmp <u slen do
								cb = mem8[src + tmp]
								if cb ~= 34 then
									break
								end
								a2 += 1
								tmp += 1
							end
							if a2 >=u 3 then
								if a2 >u 5 then
									r0 = -2
									goto .done
								end
								a1 = 0
							end
							a0 += a2
						else
							a0 += 1
						end
					when 4 then
						if cb == 39 then
							a1 = 0
						end
						a0 += 1
					else
						if cb == 39 then
							a2 = 0
							tmp = a0
							while tmp <u slen do
								cb = mem8[src + tmp]
								if cb ~= 39 then
									break
								end
								a2 += 1
								tmp += 1
							end
							if a2 >=u 3 then
								if a2 >u 5 then
									r0 = -2
									goto .done
								end
								a1 = 0
							end
							a0 += a2
						else
							a0 += 1
						end
				end
			end

			if a1 >=u 2 then
				r0 = -2
				goto .done
			end
			r0 = cnt
			.done:
		end
		ret
	end
end

// ============================================================================
// Region text_simd — Baseline SIMD (AArch64 ASIMD / x86-64 SSE2)
// ============================================================================

region text_simd, align=16

if_arch aarch64

	align 16
	_ts_0f_16:
		byte 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f
	_ts_lo_16:
		byte 0x00, 0x00, 0x02, 0x04, 0x00, 0x00, 0x00, 0x08, 0x00, 0x00, 0x01, 0x40, 0x90, 0x60, 0x00, 0x00
	_ts_hi_16:
		byte 0x01, 0x00, 0x1e, 0x20, 0x00, 0xc0, 0x00, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	_ts_wt_16:
		byte 1, 2, 4, 8, 16, 32, 64, 128, 1, 2, 4, 8, 16, 32, 64, 128

		// index_structural_simd(x0=src, x1=len, x2=out_idx, x3=out_cap) -> x0=count (>=0), -1 overflow/arg, -2 unclosed string
		align 4
	index_structural_simd:
		frame save x19, x20, x21, x22, x23, x24, x25, x26, locals(pad: u8[16]), align 16
			cbz x1, .ret_zero
			cbz x0, .ret_err
			mov x9, 0xffffffff
			cmp x1, x9
			b.hi .ret_err
			cbnz x2, .args_ok
			cbnz x3, .ret_err
		.args_ok:
			mov x19, x0                 // src
			mov x20, x1                 // len
			mov x21, x2                 // out_idx
			mov x22, x3                 // out_cap
			mov x23, 0                  // base
			mov x24, 0                  // cnt
			mov x25, 0                  // state
			mov x26, 0                  // skip_until

			adr x9, _ts_0f_16
			ld1 {v1.16b}, [x9]
			adr x9, _ts_lo_16
			ld1 {v2.16b}, [x9]
			adr x9, _ts_hi_16
			ld1 {v3.16b}, [x9]
			adr x9, _ts_wt_16
			ld1 {v4.16b}, [x9]

		.blk_lp:
			cmp x23, x20
			b.hs .eof
			sub x9, x20, x23            // rem
			cmp x9, 16
			b.lo .partial
			add x10, x19, x23
			ld1 {v0.16b}, [x10]
			b .do_16
		.partial:
			add x10, sp, frame.pad
			add x11, x19, x23
			mov x12, 0
		.cp_lp:
			cmp x12, x9
			b.hs .pad_sp
			ldrb w13, [x11, x12]
			strb w13, [x10, x12]
			add x12, x12, 1
			b .cp_lp
		.pad_sp:
			mov w13, 0x20
		.pad_lp:
			cmp x12, 16
			b.hs .ld_pad
			strb w13, [x10, x12]
			add x12, x12, 1
			b .pad_lp
		.ld_pad:
			ld1 {v0.16b}, [x10]

		.do_16:
			and v5.16b, v0.16b, v1.16b
			ushr v6.16b, v0.16b, 4
			tbl v5.16b, {v2.16b}, v5.16b
			tbl v6.16b, {v3.16b}, v6.16b
			and v5.16b, v5.16b, v6.16b
			cmtst v5.16b, v5.16b, v5.16b
			and v5.16b, v5.16b, v4.16b
			addp v5.16b, v5.16b, v5.16b
			addp v5.8b, v5.8b, v5.8b
			addp v5.8b, v5.8b, v5.8b
			umov w9, v5.h[0]            // 16-bit interesting_mask

		.bit_lp:
			cbz w9, .next_blk
			rbit w10, w9
			clz w10, w10                // k = ctz(w9)
			sub w11, w9, 1
			and w9, w9, w11
			add x11, x23, x10           // pos = base + k
			cmp x11, x26
			b.lo .bit_lp
			cmp x11, x20
			b.hs .next_blk
			ldrb w12, [x19, x11]        // cb

			cbnz x25, .st_non0
			// state == 0
			cmp w12, 35                 // '#'
			b.eq .st0_hash
			cmp w12, 92                 // '\\' (not structural outside strings)
			b.eq .bit_lp
			cmp x24, x22
			b.hs .ret_err
			str w11, [x21, x24, lsl 2]
			add x24, x24, 1
			cmp w12, 34                 // '"'
			b.eq .st0_dq
			cmp w12, 39                 // '\''
			b.eq .st0_sq
			b .bit_lp
		.st0_hash:
			mov x25, 1
			b .bit_lp
		.st0_dq:
			add x13, x11, 2
			cmp x13, x20
			b.hs .st0_dq1
			ldrb w14, [x19, x11]        // dummy
			add x14, x19, x11
			ldrb w15, [x14, 1]
			cmp w15, 34
			b.ne .st0_dq1
			ldrb w15, [x14, 2]
			cmp w15, 34
			b.ne .st0_dq1
			mov x25, 3
			add x26, x11, 3
			b .bit_lp
		.st0_dq1:
			mov x25, 2
			b .bit_lp
		.st0_sq:
			add x13, x11, 2
			cmp x13, x20
			b.hs .st0_sq1
			add x14, x19, x11
			ldrb w15, [x14, 1]
			cmp w15, 39
			b.ne .st0_sq1
			ldrb w15, [x14, 2]
			cmp w15, 39
			b.ne .st0_sq1
			mov x25, 5
			add x26, x11, 3
			b .bit_lp
		.st0_sq1:
			mov x25, 4
			b .bit_lp

		.st_non0:
			cmp x25, 1
			b.eq .st1
			cmp x25, 2
			b.eq .st2
			cmp x25, 3
			b.eq .st3
			cmp x25, 4
			b.eq .st4
			// state == 5 (ml_lit)
			cmp w12, 39
			b.ne .bit_lp
			mov x13, 0
			mov x14, x11
		.st5_cnt:
			cmp x14, x20
			b.hs .st5_chk
			ldrb w15, [x19, x14]
			cmp w15, 39
			b.ne .st5_chk
			add x13, x13, 1
			add x14, x14, 1
			b .st5_cnt
		.st5_chk:
			cmp x13, 3
			b.lo .st5_sk
			cmp x13, 5
			b.hi .ret_unclosed
			mov x25, 0
		.st5_sk:
			add x26, x11, x13
			b .bit_lp

		.st1:
			cmp w12, 10
			b.ne .bit_lp
			cmp x24, x22
			b.hs .ret_err
			str w11, [x21, x24, lsl 2]
			add x24, x24, 1
			mov x25, 0
			b .bit_lp

		.st2:
			cmp w12, 92
			b.eq .st2_esc
			cmp w12, 34
			b.ne .bit_lp
			mov x25, 0
			b .bit_lp
		.st2_esc:
			add x26, x11, 2
			b .bit_lp

		.st3:
			cmp w12, 92
			b.eq .st2_esc
			cmp w12, 34
			b.ne .bit_lp
			mov x13, 0
			mov x14, x11
		.st3_cnt:
			cmp x14, x20
			b.hs .st3_chk
			ldrb w15, [x19, x14]
			cmp w15, 34
			b.ne .st3_chk
			add x13, x13, 1
			add x14, x14, 1
			b .st3_cnt
		.st3_chk:
			cmp x13, 3
			b.lo .st3_sk
			cmp x13, 5
			b.hi .ret_unclosed
			mov x25, 0
		.st3_sk:
			add x26, x11, x13
			b .bit_lp

		.st4:
			cmp w12, 39
			b.ne .bit_lp
			mov x25, 0
			b .bit_lp

		.next_blk:
			add x23, x23, 16
			b .blk_lp

		.eof:
			cmp x25, 2
			b.hs .ret_unclosed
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
	_ts_nl_16:   fill 16, 10
	_ts_dq_16:   fill 16, 34
	_ts_hs_16:   fill 16, 35
	_ts_sq_16:   fill 16, 39
	_ts_cm_16:   fill 16, 44
	_ts_eq_16:   fill 16, 61
	_ts_bs_16:   fill 16, 92
	_ts_20_16:   fill 16, 0x20
	_ts_lb_16:   fill 16, 0x7b
	_ts_rb_16:   fill 16, 0x7d

	if_abi win64_x64
		align 4
		index_structural_simd:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				mov rdx, r8
				mov rcx, r9
				call _sysv_index_structural_simd
			end
			ret
	end

	align 4
	if_abi win64_x64
		_sysv_index_structural_simd:
		else
		index_structural_simd:
	end
	frame save rbx, rbp, r12, r13, r14, locals(pad: u8[16], src_p: u64, len_v: u64, cap_v: u64, state_v: u64, skip_v: u64), align 16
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
			mov qword [rsp + frame.state_v], 0
			mov qword [rsp + frame.skip_v], 0
			xor ebx, ebx                // base
			mov rbp, rdx                // out_idx
			xor r14d, r14d              // cnt

		.blk_lp:
			mov rax, [rsp + frame.len_v]
			cmp rbx, rax
			jae .eof
			sub rax, rbx
			cmp rax, 16
			jb .partial
			mov r12, [rsp + frame.src_p]
			add r12, rbx
			movdqu xmm0, oword [r12]
			jmp .do_16
		.partial:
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
			cmp rcx, 16
			jae .ld_pad
			mov byte [r12 + rcx], 0x20
			add rcx, 1
			jmp .pad_sp
		.ld_pad:
			movdqu xmm0, oword [r12]

		.do_16:
			movdqa xmm1, xmm0
			pcmpeqb xmm1, oword [rip + _ts_nl_16]
			movdqa xmm2, xmm0
			pcmpeqb xmm2, oword [rip + _ts_dq_16]
			por xmm1, xmm2
			movdqa xmm2, xmm0
			pcmpeqb xmm2, oword [rip + _ts_hs_16]
			por xmm1, xmm2
			movdqa xmm2, xmm0
			pcmpeqb xmm2, oword [rip + _ts_sq_16]
			por xmm1, xmm2
			movdqa xmm2, xmm0
			pcmpeqb xmm2, oword [rip + _ts_cm_16]
			por xmm1, xmm2
			movdqa xmm2, xmm0
			pcmpeqb xmm2, oword [rip + _ts_eq_16]
			por xmm1, xmm2
			movdqa xmm2, xmm0
			pcmpeqb xmm2, oword [rip + _ts_bs_16]
			por xmm1, xmm2
			// [ ] { } via (b | 0x20) == '{' or '}'
			movdqa xmm3, xmm0
			por xmm3, oword [rip + _ts_20_16]
			movdqa xmm2, xmm3
			pcmpeqb xmm2, oword [rip + _ts_lb_16]
			por xmm1, xmm2
			pcmpeqb xmm3, oword [rip + _ts_rb_16]
			por xmm1, xmm3
			pmovmskb r8d, xmm1

			mov r12, [rsp + frame.src_p]
			mov r13, [rsp + frame.len_v]

		.bit_lp:
			test r8d, r8d
			jz .next_blk
			bsf ecx, r8d
			lea eax, [r8d - 1]
			and r8d, eax
			lea r9, [rbx + rcx]         // pos
			cmp r9, [rsp + frame.skip_v]
			jb .bit_lp
			cmp r9, r13
			jae .next_blk
			movzx edx, byte [r12 + r9]  // cb
			mov rax, [rsp + frame.state_v]
			test rax, rax
			jnz .st_non0
			// state == 0
			cmp edx, 35
			je .st0_hash
			cmp edx, 92
			je .bit_lp
			cmp r14, [rsp + frame.cap_v]
			jae .ret_err
			mov [rbp + r14 * 4], r9d
			add r14, 1
			cmp edx, 34
			je .st0_dq
			cmp edx, 39
			je .st0_sq
			jmp .bit_lp
		.st0_hash:
			mov qword [rsp + frame.state_v], 1
			jmp .bit_lp
		.st0_dq:
			lea r10, [r9 + 2]
			cmp r10, r13
			jae .st0_dq1
			cmp byte [r12 + r9 + 1], 34
			jne .st0_dq1
			cmp byte [r12 + r9 + 2], 34
			jne .st0_dq1
			mov qword [rsp + frame.state_v], 3
			lea r10, [r9 + 3]
			mov [rsp + frame.skip_v], r10
			jmp .bit_lp
		.st0_dq1:
			mov qword [rsp + frame.state_v], 2
			jmp .bit_lp
		.st0_sq:
			lea r10, [r9 + 2]
			cmp r10, r13
			jae .st0_sq1
			cmp byte [r12 + r9 + 1], 39
			jne .st0_sq1
			cmp byte [r12 + r9 + 2], 39
			jne .st0_sq1
			mov qword [rsp + frame.state_v], 5
			lea r10, [r9 + 3]
			mov [rsp + frame.skip_v], r10
			jmp .bit_lp
		.st0_sq1:
			mov qword [rsp + frame.state_v], 4
			jmp .bit_lp

		.st_non0:
			cmp eax, 1
			je .st1
			cmp eax, 2
			je .st2
			cmp eax, 3
			je .st3
			cmp eax, 4
			je .st4
			// state == 5
			cmp edx, 39
			jne .bit_lp
			xor r10d, r10d
			mov r11, r9
		.st5_cnt:
			cmp r11, r13
			jae .st5_chk
			cmp byte [r12 + r11], 39
			jne .st5_chk
			add r10, 1
			add r11, 1
			jmp .st5_cnt
		.st5_chk:
			cmp r10, 3
			jb .st5_sk
			cmp r10, 5
			ja .ret_unclosed
			mov qword [rsp + frame.state_v], 0
		.st5_sk:
			add r10, r9
			mov [rsp + frame.skip_v], r10
			jmp .bit_lp

		.st1:
			cmp edx, 10
			jne .bit_lp
			cmp r14, [rsp + frame.cap_v]
			jae .ret_err
			mov [rbp + r14 * 4], r9d
			add r14, 1
			mov qword [rsp + frame.state_v], 0
			jmp .bit_lp

		.st2:
			cmp edx, 92
			je .st2_esc
			cmp edx, 34
			jne .bit_lp
			mov qword [rsp + frame.state_v], 0
			jmp .bit_lp
		.st2_esc:
			lea r10, [r9 + 2]
			mov [rsp + frame.skip_v], r10
			jmp .bit_lp

		.st3:
			cmp edx, 92
			je .st2_esc
			cmp edx, 34
			jne .bit_lp
			xor r10d, r10d
			mov r11, r9
		.st3_cnt:
			cmp r11, r13
			jae .st3_chk
			cmp byte [r12 + r11], 34
			jne .st3_chk
			add r10, 1
			add r11, 1
			jmp .st3_cnt
		.st3_chk:
			cmp r10, 3
			jb .st3_sk
			cmp r10, 5
			ja .ret_unclosed
			mov qword [rsp + frame.state_v], 0
		.st3_sk:
			add r10, r9
			mov [rsp + frame.skip_v], r10
			jmp .bit_lp

		.st4:
			cmp edx, 39
			jne .bit_lp
			mov qword [rsp + frame.state_v], 0
			jmp .bit_lp

		.next_blk:
			add rbx, 16
			jmp .blk_lp

		.eof:
			mov rax, [rsp + frame.state_v]
			cmp rax, 2
			jae .ret_unclosed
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

// Portable SIMD-accelerated parse_doc_simd & validate_simd inside text_simd!

align 4
parse_doc_simd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, toks @ abi.s2, cnt @ abi.s3, lut @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		if_abi win64_x64
			mov @tmp, [rsp + 40]
		elseif_arch x86_64
			mov @tmp, r8
		elseif_arch aarch64
			mov @tmp, x4
		end

		if tmp == 0 then
			r0 = 0
			ret
		end
		if a1 >u 0 then
			if a0 == 0 then
				r0 = 0
				ret
			end
		end
		movi @cb, 0xffffffff
		if a1 >u cb then
			r0 = 0
			ret
		end
		movi @cb, 0x7fffffff
		if a3 >u cb then
			r0 = 0
			ret
		end
		if a3 >u 0 then
			if a2 == 0 then
				r0 = 0
				ret
			end
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_loc: u64, len_loc: u64, cap_loc: u64, out_loc: u64, ln_loc: u64, depth_loc: u64, cur_par: i64, last_sib: i64, root_last: i64, exp_sep: u64, k_ptr: u64, k_len: u64, k_fl: u64, v_ptr: u64, v_len: u64, v_fl: u64, kind_loc: u64, info_buf: u64[2]), align 16
			mem64[stack + frame.src_loc] = a0
			mem64[stack + frame.len_loc] = a1
			toks = a2
			mem64[stack + frame.cap_loc] = a3
			mem64[stack + frame.out_loc] = tmp
			cur = a0
			lim = a0
			lim += a1
			cnt = 0

			// Single upfront SIMD UTF-8 validation
			invoke _toml_utf8_simd
			if r0 == 0 then
				goto .fail
			end

			addr.near @lut, _toml_lut_doc
			tmp = 1
			mem64[stack + frame.ln_loc] = tmp
			tmp = 0
			mem64[stack + frame.depth_loc] = tmp
			mem64[stack + frame.exp_sep] = tmp
			tmp = -1
			mem64[stack + frame.cur_par] = tmp
			mem64[stack + frame.last_sib] = tmp
			mem64[stack + frame.root_last] = tmp

			.main_lp:
			a0 = mem64[stack + frame.depth_loc]
			if a0 ~= 0 then
				goto .in_container
			end

			a1 = mem64[stack + frame.ln_loc]
			while cur <u lim do
				cb = mem8[cur]
				if cb >u 35 then
					break
				end
				match cb
					when 32, 9 then
						cur += 1
					when 10 then
						cur += 1
						a1 += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .fail
						end
						cur += 1
						a1 += 1
					when 35 then
						cur += 1
						mem64[stack + frame.ln_loc] = a1
						while cur <u lim do
							a0 = cur
							a1 = lim
							a1 -= cur
							invoke scan.scan_lit_str_simd
							cur += r0
							if cur >=u lim then
								break
							end
							cb = mem8[cur]
							match cb
								when 10 then
									cur += 1
									a1 = mem64[stack + frame.ln_loc]
									a1 += 1
									mem64[stack + frame.ln_loc] = a1
									break
								when 13 then
									cur += 1
									if cur >=u lim then
										goto .fail
									end
									cb = mem8[cur]
									if cb ~= 10 then
										goto .fail
									end
									cur += 1
									a1 = mem64[stack + frame.ln_loc]
									a1 += 1
									mem64[stack + frame.ln_loc] = a1
									break
								when 9, 39 then
									cur += 1
								else
									goto .fail
							end
						end
						a1 = mem64[stack + frame.ln_loc]
					else
						break
				end
			end
			mem64[stack + frame.ln_loc] = a1

			if cur >=u lim then
				goto .eof
			end

			cb = mem8[cur]
			if cb == 91 then
				cur += 1
				tmp = TOML_TABLE
				if cur <u lim then
					cb = mem8[cur]
					if cb == 91 then
						cur += 1
						tmp = TOML_ARRAY_TABLE
					end
				end
				mem64[stack + frame.kind_loc] = tmp
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				a2 = cur
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 1
				if tmp ~= 0 then
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 1
						if tmp == 0 then
							break
						end
						cur += 1
					end
					a0 = cur
					while a0 <u lim do
						cb = mem8[a0]
						tmp = mem8[lut + cb]
						tmp &= 8
						if tmp == 0 then
							break
						end
						a0 += 1
					end
					if a0 >=u lim then
						goto .fail
					end
					cb = mem8[a0]
					if cb == 46 then
						a0 = a2
						a1 = lim
						addr_stack @a2, frame.info_buf
						invoke _toml_doc_scan_key_slow
						if r0 == 0 then
							goto .fail
						end
						cur = r0
						mem64[stack + frame.k_fl] = r1
						tmp = mem64[stack + frame.info_buf]
						mem64[stack + frame.k_ptr] = tmp
						tmp = mem64[stack + frame.info_buf + 8]
						mem64[stack + frame.k_len] = tmp
					else
						mem64[stack + frame.k_ptr] = a2
						tmp = cur
						tmp -= a2
						mem64[stack + frame.k_len] = tmp
						tmp = 0
						mem64[stack + frame.k_fl] = tmp
						cur = a0
					end
				else
					a0 = cur
					a1 = lim
					addr_stack @a2, frame.info_buf
					invoke _toml_doc_scan_key_slow
					if r0 == 0 then
						goto .fail
					end
					cur = r0
					mem64[stack + frame.k_fl] = r1
					tmp = mem64[stack + frame.info_buf]
					mem64[stack + frame.k_ptr] = tmp
					tmp = mem64[stack + frame.info_buf + 8]
					mem64[stack + frame.k_len] = tmp
				end
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb ~= 93 then
					goto .fail
				end
				cur += 1
				tmp = mem64[stack + frame.kind_loc]
				if tmp == TOML_ARRAY_TABLE then
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb ~= 93 then
						goto .fail
					end
					cur += 1
				end
				tmp = mem64[stack + frame.cap_loc]
				if cnt >=u tmp then
					goto .fail
				end
				a0 = cnt
				a0 <<= 5
				a0 += toks
				tmp = mem64[stack + frame.kind_loc]
				mem8[a0 + TomlToken.kind] = tmp
				tmp = mem64[stack + frame.k_fl]
				mem8[a0 + TomlToken.flags] = tmp
				tmp = 0
				mem16[a0 + TomlToken._pad] = tmp
				tmp = -1
				mem32[a0 + TomlToken.parent] = tmp
				mem32[a0 + TomlToken.next_sibling] = tmp
				tmp = mem64[stack + frame.ln_loc]
				mem32[a0 + TomlToken.line] = tmp
				tmp = mem64[stack + frame.k_ptr]
				cb = mem64[stack + frame.src_loc]
				tmp -= cb
				mem32[a0 + TomlToken.key_off] = tmp
				tmp = mem64[stack + frame.k_len]
				mem32[a0 + TomlToken.key_len] = tmp
				tmp = 0
				mem32[a0 + TomlToken.val_off] = tmp
				mem32[a0 + TomlToken.val_len] = tmp

				a1 = mem64[stack + frame.root_last]
				if a1 >=s 0 then
					a1 <<= 5
					a1 += toks
					mem32[a1 + TomlToken.next_sibling] = cnt
				end
				mem64[stack + frame.root_last] = cnt
				mem64[stack + frame.cur_par] = cnt
				tmp = -1
				mem64[stack + frame.last_sib] = tmp
				cnt += 1
				if cur <u lim then
					cb = mem8[cur]
					if cb == 10 then
						cur += 1
						a1 = mem64[stack + frame.ln_loc]
						a1 += 1
						mem64[stack + frame.ln_loc] = a1
						if cur <u lim then
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 1
							if tmp ~= 0 then
								goto .parse_kv_bare
							end
						end
						goto .main_lp
					end
				end
				goto .consume_eol
			end

			.parse_kv:
			cb = mem8[cur]
			tmp = mem8[lut + cb]
			tmp &= 1
			if tmp ~= 0 then
				.parse_kv_bare:
				a2 = cur
				cur += 1
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 1
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				a0 = cur
				if cb == 32 then
					a0 += 1
					if a0 >=u lim then
						goto .fail
					end
					cb = mem8[a0]
				end
				if cb == 61 then
					mem64[stack + frame.k_ptr] = a2
					tmp = cur
					tmp -= a2
					mem64[stack + frame.k_len] = tmp
					tmp = 0
					mem64[stack + frame.k_fl] = tmp
					cur = a0
					cur += 1
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb == 32 then
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 32 then
							if cb ~= 9 then
								goto .parse_val_cb
							end
						end
						goto .after_eq
					elseif cb ~= 9 then
						goto .parse_val_cb
					end
					goto .after_eq
				end
				while a0 <u lim do
					cb = mem8[a0]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					a0 += 1
				end
				if a0 >=u lim then
					goto .fail
				end
				cb = mem8[a0]
				if cb == 61 then
					mem64[stack + frame.k_ptr] = a2
					tmp = cur
					tmp -= a2
					mem64[stack + frame.k_len] = tmp
					tmp = 0
					mem64[stack + frame.k_fl] = tmp
					cur = a0
					cur += 1
					goto .after_eq
				elseif cb == 46 then
					a0 = a2
					a1 = lim
					addr_stack @a2, frame.info_buf
					invoke _toml_doc_scan_key_slow
					if r0 == 0 then
						goto .fail
					end
					cur = r0
					mem64[stack + frame.k_fl] = r1
					tmp = mem64[stack + frame.info_buf]
					mem64[stack + frame.k_ptr] = tmp
					tmp = mem64[stack + frame.info_buf + 8]
					mem64[stack + frame.k_len] = tmp
				else
					goto .fail
				end
			else
				a0 = cur
				a1 = lim
				addr_stack @a2, frame.info_buf
				invoke _toml_doc_scan_key_slow
				if r0 == 0 then
					goto .fail
				end
				cur = r0
				mem64[stack + frame.k_fl] = r1
				tmp = mem64[stack + frame.info_buf]
				mem64[stack + frame.k_ptr] = tmp
				tmp = mem64[stack + frame.info_buf + 8]
				mem64[stack + frame.k_len] = tmp
			end
			while cur <u lim do
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 8
				if tmp == 0 then
					break
				end
				cur += 1
			end
			if cur >=u lim then
				goto .fail
			end
			cb = mem8[cur]
			if cb ~= 61 then
				goto .fail
			end
			cur += 1

			.after_eq:
			while cur <u lim do
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 8
				if tmp == 0 then
					break
				end
				cur += 1
			end
			if cur >=u lim then
				goto .fail
			end

			.parse_val:
			cb = mem8[cur]

			.parse_val_cb:
			// SIMD Basic string "..."
			if cb == 34 then
				tmp = cur
				tmp += 2
				if tmp <u lim then
					a0 = mem8[cur + 1]
					if a0 == 34 then
						a0 = mem8[cur + 2]
						if a0 == 34 then
							a0 = cur
							a1 = lim
							a2 = 0
							addr_stack @a3, frame.info_buf
							invoke _toml_doc_scan_ml_str
							if r0 == 0 then
								goto .fail
							end
							cur = r0
							a3 = r1
							a1 = mem64[stack + frame.info_buf]
							a2 = mem64[stack + frame.info_buf + 8]
							a0 = TOML_KV_STR
							goto .emit_scalar_reg
						end
					end
				end
				cur += 1
				mem64[stack + frame.v_ptr] = cur
				tmp = 0
				mem64[stack + frame.v_fl] = tmp
				while cur <u lim do
					a0 = cur
					a1 = lim
					a1 -= cur
					invoke scan.scan_toml_str_simd
					cur += r0
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb == 34 then
						a1 = mem64[stack + frame.v_ptr]
						a2 = cur
						a2 -= a1
						cur += 1
						a3 = mem64[stack + frame.v_fl]
						a0 = TOML_KV_STR
						goto .emit_scalar_reg
					elseif cb == 92 then
						tmp = mem64[stack + frame.v_fl]
						tmp |= TOML_FLAG_ESCAPED
						mem64[stack + frame.v_fl] = tmp
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						match cb
							when 34, 92, 98, 102, 110, 114, 116 then
								cur += 1
							else
								a0 = cur
								a1 = lim
								a2 = 0
								invoke _toml_scan_basic_esc
								if r0 == 0 then
									goto .fail
								end
								cur = r0
						end
					elseif cb == 9 then
						cur += 1
					else
						goto .fail
					end
				end
				goto .fail
			end

			// SIMD Literal string '...'
			if cb == 39 then
				tmp = cur
				tmp += 2
				if tmp <u lim then
					a0 = mem8[cur + 1]
					if a0 == 39 then
						a0 = mem8[cur + 2]
						if a0 == 39 then
							a0 = cur
							a1 = lim
							a2 = 1
							addr_stack @a3, frame.info_buf
							invoke _toml_doc_scan_ml_str
							if r0 == 0 then
								goto .fail
							end
							cur = r0
							a3 = r1
							a1 = mem64[stack + frame.info_buf]
							a2 = mem64[stack + frame.info_buf + 8]
							a0 = TOML_KV_STR
							goto .emit_scalar_reg
						end
					end
				end
				cur += 1
				mem64[stack + frame.v_ptr] = cur
				while cur <u lim do
					a0 = cur
					a1 = lim
					a1 -= cur
					invoke scan.scan_lit_str_simd
					cur += r0
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb == 39 then
						a1 = mem64[stack + frame.v_ptr]
						a2 = cur
						a2 -= a1
						cur += 1
						a3 = TOML_FLAG_LITERAL
						a0 = TOML_KV_STR
						goto .emit_scalar_reg
					elseif cb == 9 then
						cur += 1
					else
						goto .fail
					end
				end
				goto .fail
			end

			if cb == 91 then
				tmp = TOML_ARRAY_BEGIN
				goto .open_container
			end
			if cb == 123 then
				tmp = TOML_INLINE_TABLE_BEGIN
				.open_container:
				mem64[stack + frame.kind_loc] = tmp
				mem64[stack + frame.v_ptr] = cur
				cur += 1
				a0 = mem64[stack + frame.cap_loc]
				if cnt >=u a0 then
					goto .fail
				end
				a0 = cnt
				a0 <<= 5
				a0 += toks
				mem8[a0 + TomlToken.kind] = tmp
				tmp = mem64[stack + frame.k_fl]
				mem8[a0 + TomlToken.flags] = tmp
				tmp = 0
				mem16[a0 + TomlToken._pad] = tmp
				a1 = mem64[stack + frame.cur_par]
				mem32[a0 + TomlToken.parent] = a1
				tmp = -1
				mem32[a0 + TomlToken.next_sibling] = tmp
				tmp = mem64[stack + frame.ln_loc]
				mem32[a0 + TomlToken.line] = tmp
				tmp = mem64[stack + frame.k_ptr]
				cb = mem64[stack + frame.src_loc]
				if tmp >=u cb then
					tmp -= cb
				else
					tmp = 0
				end
				mem32[a0 + TomlToken.key_off] = tmp
				tmp = mem64[stack + frame.k_len]
				mem32[a0 + TomlToken.key_len] = tmp
				tmp = mem64[stack + frame.v_ptr]
				tmp -= cb
				mem32[a0 + TomlToken.val_off] = tmp
				tmp = 0
				mem32[a0 + TomlToken.val_len] = tmp

				a2 = mem64[stack + frame.last_sib]
				if a2 >=s 0 then
					a2 <<= 5
					a2 += toks
					mem32[a2 + TomlToken.next_sibling] = cnt
				end
				if a1 <s 0 then
					mem64[stack + frame.root_last] = cnt
				end
				mem64[stack + frame.cur_par] = cnt
				tmp = -1
				mem64[stack + frame.last_sib] = tmp
				tmp = 0
				mem64[stack + frame.exp_sep] = tmp
				tmp = mem64[stack + frame.depth_loc]
				tmp += 1
				mem64[stack + frame.depth_loc] = tmp
				cnt += 1
				if cur <u lim then
					cb = mem8[cur]
					if cb == 32 then
						a3 = cur
						a3 += 1
						if a3 <u lim then
							cb = mem8[a3]
						else
							goto .in_container
						end
					else
						a3 = cur
					end
					tmp = mem64[stack + frame.kind_loc]
					if tmp == TOML_ARRAY_BEGIN then
						a2 = 0
						if cb == 34 then
							a2 = 1
						elseif cb == 39 then
							a2 = 1
						elseif cb >=u 48 then
							if cb <=u 57 then
								a2 = 1
							end
						end
						if a2 ~= 0 then
							cur = a3
							tmp = 0
							mem64[stack + frame.k_ptr] = tmp
							mem64[stack + frame.k_len] = tmp
							mem64[stack + frame.k_fl] = tmp
							goto .parse_val_cb
						end
					else
						tmp = mem8[lut + cb]
						tmp &= 1
						if tmp ~= 0 then
							cur = a3
							goto .parse_kv_bare
						end
					end
				end
				goto .in_container
			end

			// Inline fast path: true / false
			if cb == 116 then
				a0 = cur
				a0 += 4
				if a0 >u lim then
					goto .fail
				end
				a1:32 = mem32[cur]
				movi @tmp, 0x65757274
				if a1 ~= tmp then
					goto .fail
				end
				if a0 <u lim then
					cb = mem8[a0]
					tmp = mem8[lut + cb]
					tmp &= 2
					if tmp == 0 then
						goto .fail
					end
				end
				a1 = cur
				cur = a0
				a0 = TOML_KV_BOOL
				a2 = 4
				a3 = 0
				goto .emit_scalar_reg
			end
			if cb == 102 then
				a0 = cur
				a0 += 5
				if a0 >u lim then
					goto .fail
				end
				a1:32 = mem32[cur]
				movi @tmp, 0x736c6166
				if a1 ~= tmp then
					goto .fail
				end
				cb = mem8[cur + 4]
				if cb ~= 101 then
					goto .fail
				end
				if a0 <u lim then
					cb = mem8[a0]
					tmp = mem8[lut + cb]
					tmp &= 2
					if tmp == 0 then
						goto .fail
					end
				end
				a1 = cur
				cur = a0
				a0 = TOML_KV_BOOL
				a2 = 5
				a3 = 0
				goto .emit_scalar_reg
			end

			// Inline fast path: plain decimal int, simple decimal float, & UTC RFC3339 datetime!
			if cb >=u 48 then
				if cb <=u 57 then
					a0 = cur
					a0 += 1
					if cb ~= 48 then
						a1 = lim
						a1 -= cur
						if a1 >u 18 then
							a1 = 18
						end
						a1 += cur
						while a0 <u a1 do
							cb = mem8[a0]
							cb -= 48
							if cb >u 9 then
								break
							end
							a0 += 1
						end
					end
					if a0 >=u lim then
						a1 = cur
						a2 = a0
						a2 -= cur
						cur = a0
						a0 = TOML_KV_INT
						a3 = 0
						goto .emit_scalar_reg
					end
					cb = mem8[a0]
					tmp = mem8[lut + cb]
					tmp &= 2
					if tmp ~= 0 then
						a1 = cur
						a2 = a0
						a2 -= cur
						cur = a0
						a0 = TOML_KV_INT
						a3 = 0
						goto .emit_scalar_reg
					end
					if cb == 46 then
						a0 += 1
						a1 = a0
						while a0 <u lim do
							cb = mem8[a0]
							cb -= 48
							if cb >u 9 then
								break
							end
							a0 += 1
						end
						if a0 >u a1 then
							if a0 >=u lim then
								a1 = cur
								a2 = a0
								a2 -= cur
								cur = a0
								a0 = TOML_KV_FLOAT
								a3 = 0
								goto .emit_scalar_reg
							end
							cb = mem8[a0]
							tmp = mem8[lut + cb]
							tmp &= 2
							if tmp ~= 0 then
								a1 = cur
								a2 = a0
								a2 -= cur
								cur = a0
								a0 = TOML_KV_FLOAT
								a3 = 0
								goto .emit_scalar_reg
							end
						end
					elseif cb == 45 then
						tmp = a0
						tmp -= cur
						if tmp == 4 then
							a2 = lim
							a2 -= cur
							if a2 >=u 20 then
								a3 = 1
								if a2 >u 20 then
									cb = mem8[cur + 20]
									tmp = mem8[lut + cb]
									tmp &= 2
									if tmp == 0 then
										a3 = 0
									end
								end
								if a3 ~= 0 then
									cb = mem8[cur + 7]
									if cb ~= 45 then
										a3 = 0
									end
									cb = mem8[cur + 10]
									cb |= 32
									if cb ~= 116 then
										a3 = 0
									end
									cb = mem8[cur + 13]
									if cb ~= 58 then
										a3 = 0
									end
									cb = mem8[cur + 16]
									if cb ~= 58 then
										a3 = 0
									end
									cb = mem8[cur + 19]
									cb |= 32
									if cb ~= 122 then
										a3 = 0
									end
								end
								if a3 ~= 0 then
									cb = mem8[cur + 5]
									cb -= 48
									tmp = mem8[cur + 6]
									tmp -= 48
									if cb >u 9 then
										a3 = 0
									elseif tmp >u 9 then
										a3 = 0
									else
										a1 = cb
										cb <<= 3
										a1 <<= 1
										cb += a1
										cb += tmp
										if cb == 0 then
											a3 = 0
										elseif cb >u 12 then
											a3 = 0
										end
									end
								end
								if a3 ~= 0 then
									cb = mem8[cur + 8]
									cb -= 48
									tmp = mem8[cur + 9]
									tmp -= 48
									if cb >u 9 then
										a3 = 0
									elseif tmp >u 9 then
										a3 = 0
									else
										a1 = cb
										cb <<= 3
										a1 <<= 1
										cb += a1
										cb += tmp
										if cb == 0 then
											a3 = 0
										elseif cb >u 28 then
											a3 = 0
										end
									end
								end
								if a3 ~= 0 then
									cb = mem8[cur + 11]
									cb -= 48
									tmp = mem8[cur + 12]
									tmp -= 48
									if cb >u 9 then
										a3 = 0
									elseif tmp >u 9 then
										a3 = 0
									else
										a1 = cb
										cb <<= 3
										a1 <<= 1
										cb += a1
										cb += tmp
										if cb >u 23 then
											a3 = 0
										end
									end
								end
								if a3 ~= 0 then
									cb = mem8[cur + 14]
									cb -= 48
									tmp = mem8[cur + 15]
									tmp -= 48
									if cb >u 9 then
										a3 = 0
									elseif tmp >u 9 then
										a3 = 0
									else
										a1 = cb
										cb <<= 3
										a1 <<= 1
										cb += a1
										cb += tmp
										if cb >u 59 then
											a3 = 0
										end
									end
								end
								if a3 ~= 0 then
									cb = mem8[cur + 17]
									cb -= 48
									tmp = mem8[cur + 18]
									tmp -= 48
									if cb >u 9 then
										a3 = 0
									elseif tmp >u 9 then
										a3 = 0
									else
										a1 = cb
										cb <<= 3
										a1 <<= 1
										cb += a1
										cb += tmp
										if cb >u 60 then
											a3 = 0
										end
									end
								end
								if a3 ~= 0 then
									a1 = cur
									cur += 20
									a0 = TOML_KV_OFFSET_DT
									a2 = 20
									a3 = 0
									goto .emit_scalar_reg
								end
							end
						end
					end
				end
			end

			mem64[stack + frame.v_ptr] = cur
			a0 = cur
			a1 = lim
			addr_stack @a2, frame.v_fl
			invoke _toml_doc_scan_val_scalar
			if r0 == 0 then
				goto .fail
			end
			cur = r0
			a0 = r1
			a1 = mem64[stack + frame.v_ptr]
			a2 = cur
			a2 -= a1
			a3 = mem64[stack + frame.v_fl]

			.emit_scalar_reg:
			tmp = mem64[stack + frame.cap_loc]
			if cnt >=u tmp then
				goto .fail
			end
			cb = cnt
			cb <<= 5
			cb += toks
			mem8[cb + TomlToken.kind] = a0
			tmp = mem64[stack + frame.k_fl]
			tmp |= a3
			mem8[cb + TomlToken.flags] = tmp
			tmp = 0
			mem16[cb + TomlToken._pad] = tmp
			tmp = mem64[stack + frame.src_loc]
			a1 -= tmp
			mem32[cb + TomlToken.val_off] = a1
			mem32[cb + TomlToken.val_len] = a2
			a0 = mem64[stack + frame.k_ptr]
			if a0 >=u tmp then
				a0 -= tmp
			else
				a0 = 0
			end
			mem32[cb + TomlToken.key_off] = a0
			tmp = mem64[stack + frame.k_len]
			mem32[cb + TomlToken.key_len] = tmp
			a0 = mem64[stack + frame.cur_par]
			mem32[cb + TomlToken.parent] = a0
			tmp = -1
			mem32[cb + TomlToken.next_sibling] = tmp
			a1 = mem64[stack + frame.ln_loc]
			mem32[cb + TomlToken.line] = a1
			a3 >>= 8
			if a3 ~= 0 then
				a1 += a3
				mem64[stack + frame.ln_loc] = a1
			end

			a2 = mem64[stack + frame.last_sib]
			if a2 >=s 0 then
				a2 <<= 5
				a2 += toks
				mem32[a2 + TomlToken.next_sibling] = cnt
			end
			mem64[stack + frame.last_sib] = cnt
			if a0 <s 0 then
				mem64[stack + frame.root_last] = cnt
			end
			cnt += 1

			tmp = mem64[stack + frame.depth_loc]
			if tmp ~= 0 then
				if cur <u lim then
					cb = mem8[cur]
					match cb
						when 44 then
							a3 = cur
							a3 += 1
							if a3 <u lim then
								cb = mem8[a3]
								if cb == 32 then
									a3 += 1
								end
								if a3 <u lim then
									cb = mem8[a3]
									a2 = a0
									a2 <<= 5
									a2 += toks
									tmp = mem8[a2 + TomlToken.kind]
									if tmp == TOML_ARRAY_BEGIN then
										a2 = 0
										if cb == 34 then
											a2 = 1
										elseif cb == 39 then
											a2 = 1
										elseif cb >=u 48 then
											if cb <=u 57 then
												a2 = 1
											end
										end
										if a2 ~= 0 then
											cur = a3
											tmp = 0
											mem64[stack + frame.k_ptr] = tmp
											mem64[stack + frame.k_len] = tmp
											mem64[stack + frame.k_fl] = tmp
											mem64[stack + frame.exp_sep] = tmp
											goto .parse_val_cb
										end
									else
										tmp = mem8[lut + cb]
										tmp &= 1
										if tmp ~= 0 then
											cur = a3
											tmp = 0
											mem64[stack + frame.exp_sep] = tmp
											goto .parse_kv_bare
										end
									end
								end
							end
							tmp = 1
							mem64[stack + frame.exp_sep] = tmp
							goto .in_container
						when 93 then
							a2 = a0
							a2 <<= 5
							a2 += toks
							tmp = mem8[a2 + TomlToken.kind]
							if tmp == TOML_ARRAY_BEGIN then
								goto .close_cont
							end
							goto .fail
						when 125 then
							a2 = a0
							a2 <<= 5
							a2 += toks
							tmp = mem8[a2 + TomlToken.kind]
							if tmp == TOML_INLINE_TABLE_BEGIN then
								goto .close_cont
							end
							goto .fail
						when 32 then
							a3 = cur
							a3 += 1
							if a3 <u lim then
								cb = mem8[a3]
								if cb == 125 then
									a2 = a0
									a2 <<= 5
									a2 += toks
									tmp = mem8[a2 + TomlToken.kind]
									if tmp == TOML_INLINE_TABLE_BEGIN then
										cur = a3
										goto .close_cont
									end
								elseif cb == 93 then
									a2 = a0
									a2 <<= 5
									a2 += toks
									tmp = mem8[a2 + TomlToken.kind]
									if tmp == TOML_ARRAY_BEGIN then
										cur = a3
										goto .close_cont
									end
								end
							end
							tmp = 1
							mem64[stack + frame.exp_sep] = tmp
							goto .in_container
						else
							tmp = mem8[lut + cb]
							tmp &= 2
							if tmp == 0 then
								goto .fail
							end
					end
				end
				tmp = 1
				mem64[stack + frame.exp_sep] = tmp
				goto .in_container
			end

			if cur <u lim then
				cb = mem8[cur]
				if cb == 10 then
					cur += 1
					a1 += 1
					mem64[stack + frame.ln_loc] = a1
					if cur <u lim then
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 1
						if tmp ~= 0 then
							goto .parse_kv_bare
						end
					end
					goto .main_lp
				end
			end

			.consume_eol:
			a1 = mem64[stack + frame.ln_loc]
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 10 then
						cur += 1
						a1 += 1
						mem64[stack + frame.ln_loc] = a1
						goto .main_lp
					when 32, 9 then
						cur += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .fail
						end
						cur += 1
						a1 += 1
						mem64[stack + frame.ln_loc] = a1
						goto .main_lp
					when 35 then
						cur += 1
						mem64[stack + frame.ln_loc] = a1
						while cur <u lim do
							a0 = cur
							a1 = lim
							a1 -= cur
							invoke scan.scan_lit_str_simd
							cur += r0
							if cur >=u lim then
								goto .main_lp
							end
							cb = mem8[cur]
							match cb
								when 10 then
									cur += 1
									a1 = mem64[stack + frame.ln_loc]
									a1 += 1
									mem64[stack + frame.ln_loc] = a1
									goto .main_lp
								when 13 then
									cur += 1
									if cur >=u lim then
										goto .fail
									end
									cb = mem8[cur]
									if cb ~= 10 then
										goto .fail
									end
									cur += 1
									a1 = mem64[stack + frame.ln_loc]
									a1 += 1
									mem64[stack + frame.ln_loc] = a1
									goto .main_lp
								when 9, 39 then
									cur += 1
								else
									goto .fail
							end
						end
						goto .main_lp
					else
						goto .fail
				end
			end
			mem64[stack + frame.ln_loc] = a1
			goto .main_lp

			.in_container:
			a0 = mem64[stack + frame.cur_par]
			a0 <<= 5
			a0 += toks
			cb = mem8[a0 + TomlToken.kind]
			if cb == TOML_INLINE_TABLE_BEGIN then
				goto .in_itbl
			end

			a1 = mem64[stack + frame.ln_loc]
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 32, 9 then
						cur += 1
					when 10 then
						cur += 1
						a1 += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .fail
						end
						cur += 1
						a1 += 1
					when 35 then
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 4
							if tmp == 0 then
								cur += 1
								continue
							end
							if cb == 10 then
								cur += 1
								a1 += 1
								break
							elseif cb == 13 then
								cur += 1
								if cur >=u lim then
									goto .fail
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .fail
								end
								cur += 1
								a1 += 1
								break
							else
								goto .fail
							end
						end
					else
						break
				end
			end
			mem64[stack + frame.ln_loc] = a1
			if cur >=u lim then
				goto .fail
			end
			cb = mem8[cur]
			if cb == 93 then
				goto .close_cont
			end
			tmp = mem64[stack + frame.exp_sep]
			if tmp ~= 0 then
				if cb ~= 44 then
					goto .fail
				end
				cur += 1
				a1 = mem64[stack + frame.ln_loc]
				while cur <u lim do
					cb = mem8[cur]
					match cb
						when 32, 9 then
							cur += 1
						when 10 then
							cur += 1
							a1 += 1
						when 13 then
							cur += 1
							if cur >=u lim then
								goto .fail
							end
							cb = mem8[cur]
							if cb ~= 10 then
								goto .fail
							end
							cur += 1
							a1 += 1
						when 35 then
							cur += 1
							while cur <u lim do
								cb = mem8[cur]
								tmp = mem8[lut + cb]
								tmp &= 4
								if tmp == 0 then
									cur += 1
									continue
								end
								if cb == 10 then
									cur += 1
									a1 += 1
									break
								elseif cb == 13 then
									cur += 1
									if cur >=u lim then
										goto .fail
									end
									cb = mem8[cur]
									if cb ~= 10 then
										goto .fail
									end
									cur += 1
									a1 += 1
									break
								else
									goto .fail
								end
							end
						else
							break
					end
				end
				mem64[stack + frame.ln_loc] = a1
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb == 93 then
					goto .close_cont
				end
				tmp = 0
				mem64[stack + frame.exp_sep] = tmp
			end
			tmp = 0
			mem64[stack + frame.k_ptr] = tmp
			mem64[stack + frame.k_len] = tmp
			mem64[stack + frame.k_fl] = tmp
			goto .parse_val

			.in_itbl:
			while cur <u lim do
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 8
				if tmp == 0 then
					break
				end
				cur += 1
			end
			if cur >=u lim then
				goto .fail
			end
			cb = mem8[cur]
			if cb == 125 then
				goto .close_cont
			end
			tmp = mem64[stack + frame.exp_sep]
			if tmp ~= 0 then
				if cb ~= 44 then
					goto .fail
				end
				cur += 1
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb == 125 then
					goto .fail
				end
				tmp = 0
				mem64[stack + frame.exp_sep] = tmp
			end
			goto .parse_kv

			.close_cont:
			cur += 1
			a0 = mem64[stack + frame.cur_par]
			a1 = a0
			a1 <<= 5
			a1 += toks
			tmp:32 = mem32[a1 + TomlToken.parent]
			tmp = sext32(tmp)
			mem64[stack + frame.cur_par] = tmp
			mem64[stack + frame.last_sib] = a0
			tmp = mem64[stack + frame.depth_loc]
			tmp -= 1
			mem64[stack + frame.depth_loc] = tmp
			if tmp == 0 then
				goto .consume_eol
			end
			tmp = 1
			mem64[stack + frame.exp_sep] = tmp
			goto .main_lp

			.eof:
			a0 = mem64[stack + frame.out_loc]
			tmp = mem64[stack + frame.src_loc]
			mem64[a0 + TomlDoc.src] = tmp
			tmp = mem64[stack + frame.len_loc]
			mem64[a0 + TomlDoc.len] = tmp
			mem64[a0 + TomlDoc.tokens] = toks
			mem32[a0 + TomlDoc.count] = cnt
			tmp = mem64[stack + frame.cap_loc]
			mem32[a0 + TomlDoc.cap] = tmp
			r0 = 1
			goto .done

			.fail:
			r0 = 0
			.done:
		end
		ret
	end

// validate_simd(src: arg0, len: arg1) -> bool
validate_simd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let cur @ abi.s0, lim @ abi.s1, depth @ abi.s2, exp_sep @ abi.s3, lut @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		if a1 == 0 then
			r0 = 1
			ret
		end
		if a0 == 0 then
			r0 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stk: u8[256]), align 16
			cur = a0
			lim = a0
			lim += a1
			invoke _toml_utf8_simd
			if r0 == 0 then
				goto .fail
			end
			addr.near @lut, _toml_lut_doc
			depth = 0
			exp_sep = 0

			.v_lp:
			if depth ~= 0 then
				goto .v_cont
			end
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 32, 9, 10 then
						cur += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .fail
						end
						cur += 1
					when 35 then
						cur += 1
						while cur <u lim do
							a0 = cur
							a1 = lim
							a1 -= cur
							invoke scan.scan_lit_str_simd
							cur += r0
							if cur >=u lim then
								break
							end
							cb = mem8[cur]
							match cb
								when 10 then
									cur += 1
									break
								when 13 then
									cur += 1
									if cur >=u lim then
										goto .fail
									end
									cb = mem8[cur]
									if cb ~= 10 then
										goto .fail
									end
									cur += 1
									break
								when 9, 39 then
									cur += 1
								else
									goto .fail
							end
						end
					else
						break
				end
			end
			if cur >=u lim then
				r0 = 1
				goto .done
			end

			cb = mem8[cur]
			if cb == 91 then
				cur += 1
				exp_sep = 0
				if cur <u lim then
					cb = mem8[cur]
					if cb == 91 then
						cur += 1
						exp_sep = 1
					end
				end
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				a0 = cur
				a1 = lim
				a2 = 0
				invoke _toml_doc_scan_key_slow
				if r0 == 0 then
					goto .fail
				end
				cur = r0
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb ~= 93 then
					goto .fail
				end
				cur += 1
				if exp_sep ~= 0 then
					exp_sep = 0
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb ~= 93 then
						goto .fail
					end
					cur += 1
				end
				goto .v_eol
			end

			.v_kv:
			a0 = cur
			a1 = lim
			a2 = 0
			invoke _toml_doc_scan_key_slow
			if r0 == 0 then
				goto .fail
			end
			cur = r0
			while cur <u lim do
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 8
				if tmp == 0 then
					break
				end
				cur += 1
			end
			if cur >=u lim then
				goto .fail
			end
			cb = mem8[cur]
			if cb ~= 61 then
				goto .fail
			end
			cur += 1
			while cur <u lim do
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 8
				if tmp == 0 then
					break
				end
				cur += 1
			end
			if cur >=u lim then
				goto .fail
			end

			.v_val:
			cb = mem8[cur]
			if cb == 34 then
				tmp = cur
				tmp += 2
				if tmp <u lim then
					a0 = mem8[cur + 1]
					if a0 == 34 then
						a0 = mem8[cur + 2]
						if a0 == 34 then
							a0 = cur
							a1 = lim
							a2 = 0
							a3 = 0
							invoke _toml_doc_scan_ml_str
							if r0 == 0 then
								goto .fail
							end
							cur = r0
							goto .v_post_scalar
						end
					end
				end
				cur += 1
				while cur <u lim do
					a0 = cur
					a1 = lim
					a1 -= cur
					invoke scan.scan_toml_str_simd
					cur += r0
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb == 34 then
						cur += 1
						goto .v_post_scalar
					elseif cb == 92 then
						cur += 1
						a0 = cur
						a1 = lim
						a2 = 0
						invoke _toml_scan_basic_esc
						if r0 == 0 then
							goto .fail
						end
						cur = r0
					elseif cb == 9 then
						cur += 1
					else
						goto .fail
					end
				end
				goto .fail
			end

			if cb == 39 then
				tmp = cur
				tmp += 2
				if tmp <u lim then
					a0 = mem8[cur + 1]
					if a0 == 39 then
						a0 = mem8[cur + 2]
						if a0 == 39 then
							a0 = cur
							a1 = lim
							a2 = 1
							a3 = 0
							invoke _toml_doc_scan_ml_str
							if r0 == 0 then
								goto .fail
							end
							cur = r0
							goto .v_post_scalar
						end
					end
				end
				cur += 1
				while cur <u lim do
					a0 = cur
					a1 = lim
					a1 -= cur
					invoke scan.scan_lit_str_simd
					cur += r0
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb == 39 then
						cur += 1
						goto .v_post_scalar
					elseif cb == 9 then
						cur += 1
					else
						goto .fail
					end
				end
				goto .fail
			end

			if cb == 91 then
				if depth >=u 2048 then
					goto .fail
				end
				cur += 1
				a0 = depth
				a0 >>= 3
				a1 = depth
				a1 &= 7
				a2 = 1
				if_arch aarch64
					lsl @a2, @a2, @a1
				elseif_arch x86_64
					mov rcx, @a1
					shl @a2, cl
				end
				a2 = ~a2
				addr_stack @a3, frame.stk
				cb = mem8[a3 + a0]
				cb &= a2
				mem8[a3 + a0] = cb
				depth += 1
				exp_sep = 0
				goto .v_lp
			end
			if cb == 123 then
				if depth >=u 2048 then
					goto .fail
				end
				cur += 1
				a0 = depth
				a0 >>= 3
				a1 = depth
				a1 &= 7
				a2 = 1
				if_arch aarch64
					lsl @a2, @a2, @a1
				elseif_arch x86_64
					mov rcx, @a1
					shl @a2, cl
				end
				addr_stack @a3, frame.stk
				cb = mem8[a3 + a0]
				cb |= a2
				mem8[a3 + a0] = cb
				depth += 1
				exp_sep = 0
				goto .v_lp
			end

			a0 = cur
			a1 = lim
			a2 = 0
			invoke _toml_doc_scan_val_scalar
			if r0 == 0 then
				goto .fail
			end
			cur = r0

			.v_post_scalar:
			if depth ~= 0 then
				if cur <u lim then
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 2
					if tmp == 0 then
						goto .fail
					end
				end
				exp_sep = 1
				goto .v_lp
			end

			.v_eol:
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 10 then
						cur += 1
						goto .v_lp
					when 32, 9 then
						cur += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .fail
						end
						cur += 1
						goto .v_lp
					when 35 then
						cur += 1
						while cur <u lim do
							a0 = cur
							a1 = lim
							a1 -= cur
							invoke scan.scan_lit_str_simd
							cur += r0
							if cur >=u lim then
								goto .v_lp
							end
							cb = mem8[cur]
							match cb
								when 10 then
									cur += 1
									goto .v_lp
								when 13 then
									cur += 1
									if cur >=u lim then
										goto .fail
									end
									cb = mem8[cur]
									if cb ~= 10 then
										goto .fail
									end
									cur += 1
									goto .v_lp
								when 9, 39 then
									cur += 1
								else
									goto .fail
							end
						end
						goto .v_lp
					else
						goto .fail
				end
			end
			goto .v_lp

			.v_cont:
			a0 = depth
			a0 -= 1
			a1 = a0
			a1 >>= 3
			a2 = a0
			a2 &= 7
			addr_stack @a3, frame.stk
			cb = mem8[a3 + a1]
			if_arch aarch64
				lsr @cb, @cb, @a2
			elseif_arch x86_64
				mov rcx, @a2
				shr @cb, cl
			end
			cb &= 1
			if cb ~= 0 then
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb == 125 then
					cur += 1
					depth -= 1
					if depth == 0 then
						goto .v_eol
					end
					exp_sep = 1
					goto .v_lp
				end
				if exp_sep ~= 0 then
					if cb ~= 44 then
						goto .fail
					end
					cur += 1
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 8
						if tmp == 0 then
							break
						end
						cur += 1
					end
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb == 125 then
						goto .fail
					end
					exp_sep = 0
				end
				goto .v_kv
			end

			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 32, 9, 10 then
						cur += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .fail
						end
						cur += 1
					when 35 then
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 4
							if tmp == 0 then
								cur += 1
								continue
							end
							if cb == 10 then
								cur += 1
								break
							elseif cb == 13 then
								cur += 1
								if cur >=u lim then
									goto .fail
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .fail
								end
								cur += 1
								break
							else
								goto .fail
							end
						end
					else
						break
				end
			end
			if cur >=u lim then
				goto .fail
			end
			cb = mem8[cur]
			if cb == 93 then
				cur += 1
				depth -= 1
				if depth == 0 then
					goto .v_eol
				end
				exp_sep = 1
				goto .v_lp
			end
			if exp_sep ~= 0 then
				if cb ~= 44 then
					goto .fail
				end
				cur += 1
				while cur <u lim do
					cb = mem8[cur]
					match cb
						when 32, 9, 10 then
							cur += 1
						when 13 then
							cur += 1
							if cur >=u lim then
								goto .fail
							end
							cb = mem8[cur]
							if cb ~= 10 then
								goto .fail
							end
							cur += 1
						when 35 then
							cur += 1
							while cur <u lim do
								cb = mem8[cur]
								tmp = mem8[lut + cb]
								tmp &= 4
								if tmp == 0 then
									cur += 1
									continue
								end
								if cb == 10 then
									cur += 1
									break
								elseif cb == 13 then
									cur += 1
									if cur >=u lim then
										goto .fail
									end
									cb = mem8[cur]
									if cb ~= 10 then
										goto .fail
									end
									cur += 1
									break
								else
									goto .fail
								end
							end
						else
							break
					end
				end
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb == 93 then
					cur += 1
					depth -= 1
					if depth == 0 then
						goto .v_eol
					end
					exp_sep = 1
					goto .v_lp
				end
				exp_sep = 0
			end
			goto .v_val

			.fail:
			r0 = 0
			.done:
		end
		ret
	end
end

// ============================================================================
// Region text_avx2 — 256-bit AVX2 Stage-1 Indexer & Token-Tape Reader (x86-64)
// ============================================================================

if_arch x86_64
	region text_avx2, requires=avx2, align=32

	align 32
	_ta_0f_16:
		byte 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f
	_ta_lo_16:
		byte 0x00, 0x00, 0x02, 0x04, 0x00, 0x00, 0x00, 0x08, 0x00, 0x00, 0x01, 0x40, 0x90, 0x60, 0x00, 0x00
	_ta_hi_16:
		byte 0x01, 0x00, 0x1e, 0x20, 0x00, 0xc0, 0x00, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
		align 32
	_ta_22_32:
		fill 32, 0x22
	_ta_5c_32:
		fill 32, 0x5c
	_ta_1f_32:
		fill 32, 0x1f
	_ta_7f_32:
		fill 32, 0x7f
	_ta_27_32:
		fill 32, 0x27
	_ta_09_32:
		fill 32, 0x09

		if_abi win64_x64
			align 4
		index_structural_avx2:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				mov rdx, r8
				mov rcx, r9
				call _sysv_index_structural_avx2
			end
			ret
		end

		// index_structural_avx2(rdi=src, rsi=len, rdx=out_idx, rcx=out_cap) -> rax=count (>=0), -1 overflow/arg, -2 unclosed string
		// 64-byte/iter 2-vpshufb nibble classifier; ymm0..ymm5 ONLY; vzeroupper on EVERY exit!
		align 4
		if_abi win64_x64
		_sysv_index_structural_avx2:
		else
		index_structural_avx2:
		end
		frame save rbx, rbp, r12, r13, r14, locals(pad: u8[64], src_p: u64, len_v: u64, cap_v: u64, state_v: u64, skip_v: u64), align 16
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
			mov qword [rsp + frame.state_v], 0
			mov qword [rsp + frame.skip_v], 0
			xor ebx, ebx                // base
			mov rbp, rdx                // out_idx
			xor r14d, r14d              // cnt

		.blk_lp:
			mov rax, [rsp + frame.len_v]
			cmp rbx, rax
			jae .eof
			sub rax, rbx
			cmp rax, 64
			jb .partial
			mov r12, [rsp + frame.src_p]
			add r12, rbx
			jmp .do_64
		.partial:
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
			vbroadcasti128 ymm2, oword [rip + _ta_0f_16]

			// First 32 bytes -> r8d
			vpand ymm3, ymm0, ymm2
			vpsrlw ymm4, ymm0, 4
			vpand ymm4, ymm4, ymm2
			vbroadcasti128 ymm5, oword [rip + _ta_lo_16]
			vpshufb ymm3, ymm5, ymm3
			vbroadcasti128 ymm5, oword [rip + _ta_hi_16]
			vpshufb ymm4, ymm5, ymm4
			vpand ymm3, ymm3, ymm4
			vpxor ymm5, ymm5, ymm5
			vpcmpeqb ymm3, ymm3, ymm5
			vpmovmskb r8d, ymm3
			not r8d

			// Second 32 bytes -> eax << 32 | r8
			vpand ymm3, ymm1, ymm2
			vpsrlw ymm4, ymm1, 4
			vpand ymm4, ymm4, ymm2
			vbroadcasti128 ymm5, oword [rip + _ta_lo_16]
			vpshufb ymm3, ymm5, ymm3
			vbroadcasti128 ymm5, oword [rip + _ta_hi_16]
			vpshufb ymm4, ymm5, ymm4
			vpand ymm3, ymm3, ymm4
			vpxor ymm5, ymm5, ymm5
			vpcmpeqb ymm3, ymm3, ymm5
			vpmovmskb eax, ymm3
			not eax
			shl rax, 32
			or r8, rax

			mov r12, [rsp + frame.src_p]
			mov r13, [rsp + frame.len_v]

		.bit_lp:
			test r8, r8
			jz .next_blk
			bsf rcx, r8
			lea rax, [r8 - 1]
			and r8, rax
			lea r9, [rbx + rcx]         // pos
			cmp r9, [rsp + frame.skip_v]
			jb .bit_lp
			cmp r9, r13
			jae .next_blk
			movzx edx, byte [r12 + r9]  // cb
			mov rax, [rsp + frame.state_v]
			test rax, rax
			jnz .st_non0
			// state == 0
			cmp edx, 35
			je .st0_hash
			cmp edx, 92
			je .bit_lp
			cmp r14, [rsp + frame.cap_v]
			jae .ret_err_vzu
			mov [rbp + r14 * 4], r9d
			add r14, 1
			cmp edx, 34
			je .st0_dq
			cmp edx, 39
			je .st0_sq
			jmp .bit_lp
		.st0_hash:
			mov qword [rsp + frame.state_v], 1
			jmp .bit_lp
		.st0_dq:
			lea r10, [r9 + 2]
			cmp r10, r13
			jae .st0_dq1
			cmp byte [r12 + r9 + 1], 34
			jne .st0_dq1
			cmp byte [r12 + r9 + 2], 34
			jne .st0_dq1
			mov qword [rsp + frame.state_v], 3
			lea r10, [r9 + 3]
			mov [rsp + frame.skip_v], r10
			jmp .bit_lp
		.st0_dq1:
			mov qword [rsp + frame.state_v], 2
			jmp .bit_lp
		.st0_sq:
			lea r10, [r9 + 2]
			cmp r10, r13
			jae .st0_sq1
			cmp byte [r12 + r9 + 1], 39
			jne .st0_sq1
			cmp byte [r12 + r9 + 2], 39
			jne .st0_sq1
			mov qword [rsp + frame.state_v], 5
			lea r10, [r9 + 3]
			mov [rsp + frame.skip_v], r10
			jmp .bit_lp
		.st0_sq1:
			mov qword [rsp + frame.state_v], 4
			jmp .bit_lp

		.st_non0:
			cmp eax, 1
			je .st1
			cmp eax, 2
			je .st2
			cmp eax, 3
			je .st3
			cmp eax, 4
			je .st4
			// state == 5
			cmp edx, 39
			jne .bit_lp
			xor r10d, r10d
			mov r11, r9
		.st5_cnt:
			cmp r11, r13
			jae .st5_chk
			cmp byte [r12 + r11], 39
			jne .st5_chk
			add r10, 1
			add r11, 1
			jmp .st5_cnt
		.st5_chk:
			cmp r10, 3
			jb .st5_sk
			cmp r10, 5
			ja .ret_unclosed_vzu
			mov qword [rsp + frame.state_v], 0
		.st5_sk:
			add r10, r9
			mov [rsp + frame.skip_v], r10
			jmp .bit_lp

		.st1:
			cmp edx, 10
			jne .bit_lp
			cmp r14, [rsp + frame.cap_v]
			jae .ret_err_vzu
			mov [rbp + r14 * 4], r9d
			add r14, 1
			mov qword [rsp + frame.state_v], 0
			jmp .bit_lp

		.st2:
			cmp edx, 92
			je .st2_esc
			cmp edx, 34
			jne .bit_lp
			mov qword [rsp + frame.state_v], 0
			jmp .bit_lp
		.st2_esc:
			lea r10, [r9 + 2]
			mov [rsp + frame.skip_v], r10
			jmp .bit_lp

		.st3:
			cmp edx, 92
			je .st2_esc
			cmp edx, 34
			jne .bit_lp
			xor r10d, r10d
			mov r11, r9
		.st3_cnt:
			cmp r11, r13
			jae .st3_chk
			cmp byte [r12 + r11], 34
			jne .st3_chk
			add r10, 1
			add r11, 1
			jmp .st3_cnt
		.st3_chk:
			cmp r10, 3
			jb .st3_sk
			cmp r10, 5
			ja .ret_unclosed_vzu
			mov qword [rsp + frame.state_v], 0
		.st3_sk:
			add r10, r9
			mov [rsp + frame.skip_v], r10
			jmp .bit_lp

		.st4:
			cmp edx, 39
			jne .bit_lp
			mov qword [rsp + frame.state_v], 0
			jmp .bit_lp

		.next_blk:
			add rbx, 64
			jmp .blk_lp

		.eof:
			vzeroupper
			mov rax, [rsp + frame.state_v]
			cmp rax, 2
			jae .ret_unclosed
			mov rax, r14
			jmp .done
		.ret_zero:
			xor eax, eax
			jmp .done
		.ret_err_vzu:
			vzeroupper
		.ret_err:
			mov rax, -1
			jmp .done
		.ret_unclosed_vzu:
			vzeroupper
		.ret_unclosed:
			mov rax, -2
		.done:
		end
		ret

		// parse_doc_avx2(src, len, tokens, cap, out) -> bool
		align 4
	parse_doc_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let r0 @ abi.ret0, r1 @ abi.ret1
			let cur @ abi.s0, lim @ abi.s1, toks @ abi.s2, cnt @ abi.s3, lut @ abi.s4
			let cb @ abi.t0, tmp @ abi.t1

			if_abi win64_x64
				mov @tmp, [rsp + 40]
			else
				mov @tmp, r8
			end

			if tmp == 0 then
				r0 = 0
				ret
			end
			if a1 >u 0 then
				if a0 == 0 then
					r0 = 0
					ret
				end
			end
			movi @cb, 0xffffffff
			if a1 >u cb then
				r0 = 0
				ret
			end
			movi @cb, 0x7fffffff
			if a3 >u cb then
				r0 = 0
				ret
			end
			if a3 >u 0 then
				if a2 == 0 then
					r0 = 0
					ret
				end
			end

			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_loc: u64, len_loc: u64, cap_loc: u64, out_loc: u64, ln_loc: u64, depth_loc: u64, cur_par: i64, last_sib: i64, root_last: i64, exp_sep: u64, k_ptr: u64, k_len: u64, k_fl: u64, v_ptr: u64, v_len: u64, v_fl: u64, kind_loc: u64, info_buf: u64[2]), align 16
				mem64[stack + frame.src_loc] = a0
				mem64[stack + frame.len_loc] = a1
				toks = a2
				mem64[stack + frame.cap_loc] = a3
				mem64[stack + frame.out_loc] = tmp
				cur = a0
				lim = a0
				lim += a1
				cnt = 0

				// Single upfront AVX2 UTF-8 validation (146 GB/s!)
				invoke _toml_utf8_avx2
				if r0 == 0 then
					goto .fail
				end

				// Keep AVX2 string/comment scan constants live in ymm0..ymm2 across pure-GP helpers!
				if_arch x86_64
					vmovdqu ymm0, yword [rip + _ta_22_32]
					vmovdqu ymm1, yword [rip + _ta_5c_32]
					vmovdqu ymm2, yword [rip + _ta_1f_32]
				elseif_arch aarch64
					nop
				end

				addr.near @lut, _toml_lut_doc
				tmp = 1
				mem64[stack + frame.ln_loc] = tmp
				tmp = 0
				mem64[stack + frame.depth_loc] = tmp
				mem64[stack + frame.exp_sep] = tmp
				tmp = -1
				mem64[stack + frame.cur_par] = tmp
				mem64[stack + frame.last_sib] = tmp
				mem64[stack + frame.root_last] = tmp

				.main_lp:
				a0 = mem64[stack + frame.depth_loc]
				if a0 ~= 0 then
					goto .in_container
				end

				a1 = mem64[stack + frame.ln_loc]
				while cur <u lim do
					cb = mem8[cur]
					if cb >u 35 then
						break
					end
					match cb
						when 32, 9 then
							cur += 1
						when 10 then
							cur += 1
							a1 += 1
						when 13 then
							cur += 1
							if cur >=u lim then
								goto .fail
							end
							cb = mem8[cur]
							if cb ~= 10 then
								goto .fail
							end
							cur += 1
							a1 += 1
						when 35 then
							cur += 1
							while cur <u lim do
								a0 = lim
								a0 -= cur
								if a0 >=u 32 then
									if_arch x86_64
										vmovdqu ymm3, yword [@cur]
										vpminub ymm4, ymm3, ymm2
										vpcmpeqb ymm4, ymm4, ymm3
										vpcmpeqb ymm5, ymm3, yword [rip + _ta_09_32]
										vpandn ymm4, ymm5, ymm4
										vpcmpeqb ymm5, ymm3, yword [rip + _ta_7f_32]
										vpor ymm4, ymm4, ymm5
										vpmovmskb eax, ymm4
									elseif_arch aarch64
										nop
									end
									if r0 == 0 then
										cur += 32
										continue
									end
									if_arch x86_64
										bsf eax, eax
										add @cur, rax
									elseif_arch aarch64
										nop
									end
								else
									cb = mem8[cur]
									tmp = mem8[lut + cb]
									tmp &= 4
									if tmp == 0 then
										cur += 1
										continue
									end
								end
								cb = mem8[cur]
								if cb == 10 then
									cur += 1
									a1 += 1
									break
								elseif cb == 13 then
									cur += 1
									if cur >=u lim then
										goto .fail
									end
									cb = mem8[cur]
									if cb ~= 10 then
										goto .fail
									end
									cur += 1
									a1 += 1
									break
								else
									goto .fail
								end
							end
						else
							break
					end
				end
				mem64[stack + frame.ln_loc] = a1

				if cur >=u lim then
					goto .eof
				end

				cb = mem8[cur]
				if cb == 91 then
					cur += 1
					tmp = TOML_TABLE
					if cur <u lim then
						cb = mem8[cur]
						if cb == 91 then
							cur += 1
							tmp = TOML_ARRAY_TABLE
						end
					end
					mem64[stack + frame.kind_loc] = tmp
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 8
						if tmp == 0 then
							break
						end
						cur += 1
					end
					if cur >=u lim then
						goto .fail
					end
					a2 = cur
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 1
					if tmp ~= 0 then
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 1
							if tmp == 0 then
								break
							end
							cur += 1
						end
						a0 = cur
						while a0 <u lim do
							cb = mem8[a0]
							tmp = mem8[lut + cb]
							tmp &= 8
							if tmp == 0 then
								break
							end
							a0 += 1
						end
						if a0 >=u lim then
							goto .fail
						end
						cb = mem8[a0]
						if cb == 46 then
							a0 = a2
							a1 = lim
							addr_stack @a2, frame.info_buf
							invoke _toml_doc_scan_key_slow
							if r0 == 0 then
								goto .fail
							end
							cur = r0
							mem64[stack + frame.k_fl] = r1
							tmp = mem64[stack + frame.info_buf]
							mem64[stack + frame.k_ptr] = tmp
							tmp = mem64[stack + frame.info_buf + 8]
							mem64[stack + frame.k_len] = tmp
						else
							mem64[stack + frame.k_ptr] = a2
							tmp = cur
							tmp -= a2
							mem64[stack + frame.k_len] = tmp
							tmp = 0
							mem64[stack + frame.k_fl] = tmp
							cur = a0
						end
					else
						a0 = cur
						a1 = lim
						addr_stack @a2, frame.info_buf
						invoke _toml_doc_scan_key_slow
						if r0 == 0 then
							goto .fail
						end
						cur = r0
						mem64[stack + frame.k_fl] = r1
						tmp = mem64[stack + frame.info_buf]
						mem64[stack + frame.k_ptr] = tmp
						tmp = mem64[stack + frame.info_buf + 8]
						mem64[stack + frame.k_len] = tmp
					end
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 8
						if tmp == 0 then
							break
						end
						cur += 1
					end
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb ~= 93 then
						goto .fail
					end
					cur += 1
					tmp = mem64[stack + frame.kind_loc]
					if tmp == TOML_ARRAY_TABLE then
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 93 then
							goto .fail
						end
						cur += 1
					end
					tmp = mem64[stack + frame.cap_loc]
					if cnt >=u tmp then
						goto .fail
					end
					a0 = cnt
					a0 <<= 5
					a0 += toks
					tmp = mem64[stack + frame.kind_loc]
					mem8[a0 + TomlToken.kind] = tmp
					tmp = mem64[stack + frame.k_fl]
					mem8[a0 + TomlToken.flags] = tmp
					tmp = 0
					mem16[a0 + TomlToken._pad] = tmp
					tmp = -1
					mem32[a0 + TomlToken.parent] = tmp
					mem32[a0 + TomlToken.next_sibling] = tmp
					tmp = mem64[stack + frame.ln_loc]
					mem32[a0 + TomlToken.line] = tmp
					tmp = mem64[stack + frame.k_ptr]
					cb = mem64[stack + frame.src_loc]
					tmp -= cb
					mem32[a0 + TomlToken.key_off] = tmp
					tmp = mem64[stack + frame.k_len]
					mem32[a0 + TomlToken.key_len] = tmp
					tmp = 0
					mem32[a0 + TomlToken.val_off] = tmp
					mem32[a0 + TomlToken.val_len] = tmp

					a1 = mem64[stack + frame.root_last]
					if a1 >=s 0 then
						a1 <<= 5
						a1 += toks
						mem32[a1 + TomlToken.next_sibling] = cnt
					end
					mem64[stack + frame.root_last] = cnt
					mem64[stack + frame.cur_par] = cnt
					tmp = -1
					mem64[stack + frame.last_sib] = tmp
					cnt += 1
					if cur <u lim then
						cb = mem8[cur]
						if cb == 10 then
							cur += 1
							a1 = mem64[stack + frame.ln_loc]
							a1 += 1
							mem64[stack + frame.ln_loc] = a1
							if cur <u lim then
								cb = mem8[cur]
								tmp = mem8[lut + cb]
								tmp &= 1
								if tmp ~= 0 then
									goto .parse_kv_bare
								end
							end
							goto .main_lp
						end
					end
					goto .consume_eol
				end

				.parse_kv:
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 1
				if tmp ~= 0 then
					.parse_kv_bare:
					a2 = cur
					cur += 1
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 1
						if tmp == 0 then
							break
						end
						cur += 1
					end
					if cur >=u lim then
						goto .fail
					end
					a0 = cur
					if cb == 32 then
						a0 += 1
						if a0 >=u lim then
							goto .fail
						end
						cb = mem8[a0]
					end
					if cb == 61 then
						mem64[stack + frame.k_ptr] = a2
						tmp = cur
						tmp -= a2
						mem64[stack + frame.k_len] = tmp
						tmp = 0
						mem64[stack + frame.k_fl] = tmp
						cur = a0
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb == 32 then
							cur += 1
							if cur >=u lim then
								goto .fail
							end
							cb = mem8[cur]
							if cb ~= 32 then
								if cb ~= 9 then
									goto .parse_val_cb
								end
							end
							goto .after_eq
						elseif cb ~= 9 then
							goto .parse_val_cb
						end
						goto .after_eq
					end
					while a0 <u lim do
						cb = mem8[a0]
						tmp = mem8[lut + cb]
						tmp &= 8
						if tmp == 0 then
							break
						end
						a0 += 1
					end
					if a0 >=u lim then
						goto .fail
					end
					cb = mem8[a0]
					if cb == 61 then
						mem64[stack + frame.k_ptr] = a2
						tmp = cur
						tmp -= a2
						mem64[stack + frame.k_len] = tmp
						tmp = 0
						mem64[stack + frame.k_fl] = tmp
						cur = a0
						cur += 1
						goto .after_eq
					elseif cb == 46 then
						a0 = a2
						a1 = lim
						addr_stack @a2, frame.info_buf
						invoke _toml_doc_scan_key_slow
						if r0 == 0 then
							goto .fail
						end
						cur = r0
						mem64[stack + frame.k_fl] = r1
						tmp = mem64[stack + frame.info_buf]
						mem64[stack + frame.k_ptr] = tmp
						tmp = mem64[stack + frame.info_buf + 8]
						mem64[stack + frame.k_len] = tmp
					else
						goto .fail
					end
				else
					a0 = cur
					a1 = lim
					addr_stack @a2, frame.info_buf
					invoke _toml_doc_scan_key_slow
					if r0 == 0 then
						goto .fail
					end
					cur = r0
					mem64[stack + frame.k_fl] = r1
					tmp = mem64[stack + frame.info_buf]
					mem64[stack + frame.k_ptr] = tmp
					tmp = mem64[stack + frame.info_buf + 8]
					mem64[stack + frame.k_len] = tmp
				end
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb ~= 61 then
					goto .fail
				end
				cur += 1

				.after_eq:
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end

				.parse_val:
				cb = mem8[cur]

				.parse_val_cb:
				// Inline AVX2 Basic string "..." (no call/vzeroupper per string, zero stack spill!)
				if cb == 34 then
					tmp = cur
					tmp += 2
					if tmp <u lim then
						a0 = mem8[cur + 1]
						if a0 == 34 then
							a0 = mem8[cur + 2]
							if a0 == 34 then
								a0 = cur
								a1 = lim
								a2 = 0
								addr_stack @a3, frame.info_buf
								invoke _toml_doc_scan_ml_str
								if r0 == 0 then
									goto .fail
								end
								cur = r0
								a3 = r1
								a1 = mem64[stack + frame.info_buf]
								a2 = mem64[stack + frame.info_buf + 8]
								a0 = TOML_KV_STR
								goto .emit_scalar_reg
							end
						end
					end
					cur += 1
					a1 = cur
					a3 = 0
					while cur <u lim do
						a0 = lim
						a0 -= cur
						if a0 >=u 32 then
							if_arch x86_64
								vmovdqu ymm3, yword [@cur]
								vpminub ymm4, ymm3, ymm2
								vpcmpeqb ymm4, ymm4, ymm3
								vpcmpeqb ymm5, ymm3, ymm0
								vpor ymm4, ymm4, ymm5
								vpcmpeqb ymm5, ymm3, ymm1
								vpor ymm4, ymm4, ymm5
								vpcmpeqb ymm5, ymm3, yword [rip + _ta_7f_32]
								vpor ymm4, ymm4, ymm5
								vpmovmskb eax, ymm4
							elseif_arch aarch64
								nop
							end
							if r0 == 0 then
								cur += 32
								continue
							end
							if_arch x86_64
								bsf eax, eax
								add @cur, rax
							elseif_arch aarch64
								nop
							end
						else
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 64
							if tmp == 0 then
								cur += 1
								continue
							end
						end
						cb = mem8[cur]
						if cb == 34 then
							a2 = cur
							a2 -= a1
							cur += 1
							a0 = TOML_KV_STR
							goto .emit_scalar_reg
						elseif cb == 92 then
							a3 |= TOML_FLAG_ESCAPED
							cur += 1
							if cur >=u lim then
								goto .fail
							end
							cb = mem8[cur]
							match cb
								when 34, 92, 98, 102, 110, 114, 116 then
									cur += 1
								else
									mem64[stack + frame.v_ptr] = a1
									mem64[stack + frame.v_fl] = a3
									a0 = cur
									a1 = lim
									a2 = 0
									invoke _toml_scan_basic_esc
									if r0 == 0 then
										goto .fail
									end
									cur = r0
									a1 = mem64[stack + frame.v_ptr]
									a3 = mem64[stack + frame.v_fl]
							end
						elseif cb == 9 then
							cur += 1
						else
							goto .fail
						end
					end
					goto .fail
				end

				// Inline AVX2 Literal string '...' (no call/vzeroupper per string, zero stack spill!)
				if cb == 39 then
					tmp = cur
					tmp += 2
					if tmp <u lim then
						a0 = mem8[cur + 1]
						if a0 == 39 then
							a0 = mem8[cur + 2]
							if a0 == 39 then
								a0 = cur
								a1 = lim
								a2 = 1
								addr_stack @a3, frame.info_buf
								invoke _toml_doc_scan_ml_str
								if r0 == 0 then
									goto .fail
								end
								cur = r0
								a3 = r1
								a1 = mem64[stack + frame.info_buf]
								a2 = mem64[stack + frame.info_buf + 8]
								a0 = TOML_KV_STR
								goto .emit_scalar_reg
							end
						end
					end
					cur += 1
					a1 = cur
					a3 = TOML_FLAG_LITERAL
					while cur <u lim do
						a0 = lim
						a0 -= cur
						if a0 >=u 32 then
							if_arch x86_64
								vmovdqu ymm3, yword [@cur]
								vpminub ymm4, ymm3, ymm2
								vpcmpeqb ymm4, ymm4, ymm3
								vpcmpeqb ymm5, ymm3, yword [rip + _ta_09_32]
								vpandn ymm4, ymm5, ymm4
								vpcmpeqb ymm5, ymm3, yword [rip + _ta_27_32]
								vpor ymm4, ymm4, ymm5
								vpcmpeqb ymm5, ymm3, yword [rip + _ta_7f_32]
								vpor ymm4, ymm4, ymm5
								vpmovmskb eax, ymm4
							elseif_arch aarch64
								nop
							end
							if r0 == 0 then
								cur += 32
								continue
							end
							if_arch x86_64
								bsf eax, eax
								add @cur, rax
							elseif_arch aarch64
								nop
							end
						else
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 128
							if tmp == 0 then
								cur += 1
								continue
							end
						end
						cb = mem8[cur]
						if cb == 39 then
							a2 = cur
							a2 -= a1
							cur += 1
							a0 = TOML_KV_STR
							goto .emit_scalar_reg
						elseif cb == 9 then
							cur += 1
						else
							goto .fail
						end
					end
					goto .fail
				end

				if cb == 91 then
					tmp = TOML_ARRAY_BEGIN
					goto .open_container
				end
				if cb == 123 then
					tmp = TOML_INLINE_TABLE_BEGIN
					.open_container:
					mem64[stack + frame.kind_loc] = tmp
					mem64[stack + frame.v_ptr] = cur
					cur += 1
					a0 = mem64[stack + frame.cap_loc]
					if cnt >=u a0 then
						goto .fail
					end
					a0 = cnt
					a0 <<= 5
					a0 += toks
					mem8[a0 + TomlToken.kind] = tmp
					tmp = mem64[stack + frame.k_fl]
					mem8[a0 + TomlToken.flags] = tmp
					tmp = 0
					mem16[a0 + TomlToken._pad] = tmp
					a1 = mem64[stack + frame.cur_par]
					mem32[a0 + TomlToken.parent] = a1
					tmp = -1
					mem32[a0 + TomlToken.next_sibling] = tmp
					tmp = mem64[stack + frame.ln_loc]
					mem32[a0 + TomlToken.line] = tmp
					tmp = mem64[stack + frame.k_ptr]
					cb = mem64[stack + frame.src_loc]
					if tmp >=u cb then
						tmp -= cb
					else
						tmp = 0
					end
					mem32[a0 + TomlToken.key_off] = tmp
					tmp = mem64[stack + frame.k_len]
					mem32[a0 + TomlToken.key_len] = tmp
					tmp = mem64[stack + frame.v_ptr]
					tmp -= cb
					mem32[a0 + TomlToken.val_off] = tmp
					tmp = 0
					mem32[a0 + TomlToken.val_len] = tmp

					a2 = mem64[stack + frame.last_sib]
					if a2 >=s 0 then
						a2 <<= 5
						a2 += toks
						mem32[a2 + TomlToken.next_sibling] = cnt
					end
					if a1 <s 0 then
						mem64[stack + frame.root_last] = cnt
					end
					mem64[stack + frame.cur_par] = cnt
					tmp = -1
					mem64[stack + frame.last_sib] = tmp
					tmp = 0
					mem64[stack + frame.exp_sep] = tmp
					tmp = mem64[stack + frame.depth_loc]
					tmp += 1
					mem64[stack + frame.depth_loc] = tmp
					cnt += 1
					if cur <u lim then
						cb = mem8[cur]
						if cb == 32 then
							a3 = cur
							a3 += 1
							if a3 <u lim then
								cb = mem8[a3]
							else
								goto .in_container
							end
						else
							a3 = cur
						end
						tmp = mem64[stack + frame.kind_loc]
						if tmp == TOML_ARRAY_BEGIN then
							a2 = 0
							if cb == 34 then
								a2 = 1
							elseif cb == 39 then
								a2 = 1
							elseif cb >=u 48 then
								if cb <=u 57 then
									a2 = 1
								end
							end
							if a2 ~= 0 then
								cur = a3
								tmp = 0
								mem64[stack + frame.k_ptr] = tmp
								mem64[stack + frame.k_len] = tmp
								mem64[stack + frame.k_fl] = tmp
								goto .parse_val_cb
							end
						else
							tmp = mem8[lut + cb]
							tmp &= 1
							if tmp ~= 0 then
								cur = a3
								goto .parse_kv_bare
							end
						end
					end
					goto .in_container
				end

				// Inline fast path: true / false (zero stack spill!)
				if cb == 116 then
					a0 = cur
					a0 += 4
					if a0 >u lim then
						goto .fail
					end
					a1:32 = mem32[cur]
					movi @tmp, 0x65757274
					if a1 ~= tmp then
						goto .fail
					end
					if a0 <u lim then
						cb = mem8[a0]
						tmp = mem8[lut + cb]
						tmp &= 2
						if tmp == 0 then
							goto .fail
						end
					end
					a1 = cur
					cur = a0
					a0 = TOML_KV_BOOL
					a2 = 4
					a3 = 0
					goto .emit_scalar_reg
				end
				if cb == 102 then
					a0 = cur
					a0 += 5
					if a0 >u lim then
						goto .fail
					end
					a1:32 = mem32[cur]
					movi @tmp, 0x736c6166
					if a1 ~= tmp then
						goto .fail
					end
					cb = mem8[cur + 4]
					if cb ~= 101 then
						goto .fail
					end
					if a0 <u lim then
						cb = mem8[a0]
						tmp = mem8[lut + cb]
						tmp &= 2
						if tmp == 0 then
							goto .fail
						end
					end
					a1 = cur
					cur = a0
					a0 = TOML_KV_BOOL
					a2 = 5
					a3 = 0
					goto .emit_scalar_reg
				end

				// Inline fast path: plain decimal int, simple decimal float, & UTC RFC3339 datetime!
				if cb >=u 48 then
					if cb <=u 57 then
						a0 = cur
						a0 += 1
						if cb ~= 48 then
							a1 = lim
							a1 -= cur
							if a1 >u 18 then
								a1 = 18
							end
							a1 += cur
							while a0 <u a1 do
								cb = mem8[a0]
								cb -= 48
								if cb >u 9 then
									break
								end
								a0 += 1
							end
						end
						if a0 >=u lim then
							a1 = cur
							a2 = a0
							a2 -= cur
							cur = a0
							a0 = TOML_KV_INT
							a3 = 0
							goto .emit_scalar_reg
						end
						cb = mem8[a0]
						tmp = mem8[lut + cb]
						tmp &= 2
						if tmp ~= 0 then
							a1 = cur
							a2 = a0
							a2 -= cur
							cur = a0
							a0 = TOML_KV_INT
							a3 = 0
							goto .emit_scalar_reg
						end
						if cb == 46 then
							a0 += 1
							a1 = a0
							while a0 <u lim do
								cb = mem8[a0]
								cb -= 48
								if cb >u 9 then
									break
								end
								a0 += 1
							end
							if a0 >u a1 then
								if a0 >=u lim then
									a1 = cur
									a2 = a0
									a2 -= cur
									cur = a0
									a0 = TOML_KV_FLOAT
									a3 = 0
									goto .emit_scalar_reg
								end
								cb = mem8[a0]
								tmp = mem8[lut + cb]
								tmp &= 2
								if tmp ~= 0 then
									a1 = cur
									a2 = a0
									a2 -= cur
									cur = a0
									a0 = TOML_KV_FLOAT
									a3 = 0
									goto .emit_scalar_reg
								end
							end
						elseif cb == 45 then
							// Inline RFC 3339 YYYY-MM-DDTHH:MM:SSZ UTC fast path (day 01..28; 29..31/frac/tz -> fallback)
							tmp = a0
							tmp -= cur
							if tmp == 4 then
								a2 = lim
								a2 -= cur
								if a2 >=u 20 then
									a3 = 1
									if a2 >u 20 then
										cb = mem8[cur + 20]
										tmp = mem8[lut + cb]
										tmp &= 2
										if tmp == 0 then
											a3 = 0
										end
									end
									if a3 ~= 0 then
										cb = mem8[cur + 7]
										if cb ~= 45 then
											a3 = 0
										end
										cb = mem8[cur + 10]
										cb |= 32
										if cb ~= 116 then
											a3 = 0
										end
										cb = mem8[cur + 13]
										if cb ~= 58 then
											a3 = 0
										end
										cb = mem8[cur + 16]
										if cb ~= 58 then
											a3 = 0
										end
										cb = mem8[cur + 19]
										cb |= 32
										if cb ~= 122 then
											a3 = 0
										end
									end
									if a3 ~= 0 then
										// Month (01..12)
										cb = mem8[cur + 5]
										cb -= 48
										tmp = mem8[cur + 6]
										tmp -= 48
										if cb >u 9 then
											a3 = 0
										elseif tmp >u 9 then
											a3 = 0
										else
											a1 = cb
											cb <<= 3
											a1 <<= 1
											cb += a1
											cb += tmp
											if cb == 0 then
												a3 = 0
											elseif cb >u 12 then
												a3 = 0
											end
										end
									end
									if a3 ~= 0 then
										// Day (01..28)
										cb = mem8[cur + 8]
										cb -= 48
										tmp = mem8[cur + 9]
										tmp -= 48
										if cb >u 9 then
											a3 = 0
										elseif tmp >u 9 then
											a3 = 0
										else
											a1 = cb
											cb <<= 3
											a1 <<= 1
											cb += a1
											cb += tmp
											if cb == 0 then
												a3 = 0
											elseif cb >u 28 then
												a3 = 0
											end
										end
									end
									if a3 ~= 0 then
										// Hour (00..23)
										cb = mem8[cur + 11]
										cb -= 48
										tmp = mem8[cur + 12]
										tmp -= 48
										if cb >u 9 then
											a3 = 0
										elseif tmp >u 9 then
											a3 = 0
										else
											a1 = cb
											cb <<= 3
											a1 <<= 1
											cb += a1
											cb += tmp
											if cb >u 23 then
												a3 = 0
											end
										end
									end
									if a3 ~= 0 then
										// Minute (00..59)
										cb = mem8[cur + 14]
										cb -= 48
										tmp = mem8[cur + 15]
										tmp -= 48
										if cb >u 9 then
											a3 = 0
										elseif tmp >u 9 then
											a3 = 0
										else
											a1 = cb
											cb <<= 3
											a1 <<= 1
											cb += a1
											cb += tmp
											if cb >u 59 then
												a3 = 0
											end
										end
									end
									if a3 ~= 0 then
										// Second (00..60)
										cb = mem8[cur + 17]
										cb -= 48
										tmp = mem8[cur + 18]
										tmp -= 48
										if cb >u 9 then
											a3 = 0
										elseif tmp >u 9 then
											a3 = 0
										else
											a1 = cb
											cb <<= 3
											a1 <<= 1
											cb += a1
											cb += tmp
											if cb >u 60 then
												a3 = 0
											end
										end
									end
									if a3 ~= 0 then
										a1 = cur
										cur += 20
										a0 = TOML_KV_OFFSET_DT
										a2 = 20
										a3 = 0
										goto .emit_scalar_reg
									end
								end
							end
						end
					end
				end

				mem64[stack + frame.v_ptr] = cur
				a0 = cur
				a1 = lim
				addr_stack @a2, frame.v_fl
				invoke _toml_doc_scan_val_scalar
				if r0 == 0 then
					goto .fail
				end
				cur = r0
				a0 = r1
				a1 = mem64[stack + frame.v_ptr]
				a2 = cur
				a2 -= a1
				a3 = mem64[stack + frame.v_fl]

				.emit_scalar_reg:
				tmp = mem64[stack + frame.cap_loc]
				if cnt >=u tmp then
					goto .fail
				end
				cb = cnt
				cb <<= 5
				cb += toks
				mem8[cb + TomlToken.kind] = a0
				tmp = mem64[stack + frame.k_fl]
				tmp |= a3
				mem8[cb + TomlToken.flags] = tmp
				tmp = 0
				mem16[cb + TomlToken._pad] = tmp
				tmp = mem64[stack + frame.src_loc]
				a1 -= tmp
				mem32[cb + TomlToken.val_off] = a1
				mem32[cb + TomlToken.val_len] = a2
				a0 = mem64[stack + frame.k_ptr]
				if a0 >=u tmp then
					a0 -= tmp
				else
					a0 = 0
				end
				mem32[cb + TomlToken.key_off] = a0
				tmp = mem64[stack + frame.k_len]
				mem32[cb + TomlToken.key_len] = tmp
				a0 = mem64[stack + frame.cur_par]
				mem32[cb + TomlToken.parent] = a0
				tmp = -1
				mem32[cb + TomlToken.next_sibling] = tmp
				a1 = mem64[stack + frame.ln_loc]
				mem32[cb + TomlToken.line] = a1
				a3 >>= 8
				if a3 ~= 0 then
					a1 += a3
					mem64[stack + frame.ln_loc] = a1
				end

				a2 = mem64[stack + frame.last_sib]
				if a2 >=s 0 then
					a2 <<= 5
					a2 += toks
					mem32[a2 + TomlToken.next_sibling] = cnt
				end
				mem64[stack + frame.last_sib] = cnt
				if a0 <s 0 then
					mem64[stack + frame.root_last] = cnt
				end
				cnt += 1

				tmp = mem64[stack + frame.depth_loc]
				if tmp ~= 0 then
					if cur <u lim then
						cb = mem8[cur]
						// Fast path: ',', ']', '}', ' ' inside container without roundtrip through .main_lp!
						match cb
							when 44 then
								a3 = cur
								a3 += 1
								if a3 <u lim then
									cb = mem8[a3]
									if cb == 32 then
										a3 += 1
									end
									if a3 <u lim then
										cb = mem8[a3]
										a2 = a0
										a2 <<= 5
										a2 += toks
										tmp = mem8[a2 + TomlToken.kind]
										if tmp == TOML_ARRAY_BEGIN then
											a2 = 0
											if cb == 34 then
												a2 = 1
											elseif cb == 39 then
												a2 = 1
											elseif cb >=u 48 then
												if cb <=u 57 then
													a2 = 1
												end
											end
											if a2 ~= 0 then
												cur = a3
												tmp = 0
												mem64[stack + frame.k_ptr] = tmp
												mem64[stack + frame.k_len] = tmp
												mem64[stack + frame.k_fl] = tmp
												mem64[stack + frame.exp_sep] = tmp
												goto .parse_val_cb
											end
										else
											tmp = mem8[lut + cb]
											tmp &= 1
											if tmp ~= 0 then
												cur = a3
												tmp = 0
												mem64[stack + frame.exp_sep] = tmp
												goto .parse_kv_bare
											end
										end
									end
								end
								tmp = 1
								mem64[stack + frame.exp_sep] = tmp
								goto .in_container
							when 93 then
								a2 = a0
								a2 <<= 5
								a2 += toks
								tmp = mem8[a2 + TomlToken.kind]
								if tmp == TOML_ARRAY_BEGIN then
									goto .close_cont
								end
								goto .fail
							when 125 then
								a2 = a0
								a2 <<= 5
								a2 += toks
								tmp = mem8[a2 + TomlToken.kind]
								if tmp == TOML_INLINE_TABLE_BEGIN then
									goto .close_cont
								end
								goto .fail
							when 32 then
								a3 = cur
								a3 += 1
								if a3 <u lim then
									cb = mem8[a3]
									if cb == 125 then
										a2 = a0
										a2 <<= 5
										a2 += toks
										tmp = mem8[a2 + TomlToken.kind]
										if tmp == TOML_INLINE_TABLE_BEGIN then
											cur = a3
											goto .close_cont
										end
									elseif cb == 93 then
										a2 = a0
										a2 <<= 5
										a2 += toks
										tmp = mem8[a2 + TomlToken.kind]
										if tmp == TOML_ARRAY_BEGIN then
											cur = a3
											goto .close_cont
										end
									end
								end
								tmp = 1
								mem64[stack + frame.exp_sep] = tmp
								goto .in_container
							else
								tmp = mem8[lut + cb]
								tmp &= 2
								if tmp == 0 then
									goto .fail
								end
						end
					end
					tmp = 1
					mem64[stack + frame.exp_sep] = tmp
					goto .in_container
				end

				// Fast path: top-level '\n' followed immediately by bare key!
				if cur <u lim then
					cb = mem8[cur]
					if cb == 10 then
						cur += 1
						a1 += 1
						mem64[stack + frame.ln_loc] = a1
						if cur <u lim then
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 1
							if tmp ~= 0 then
								goto .parse_kv_bare
							end
						end
						goto .main_lp
					end
				end

				.consume_eol:
				a1 = mem64[stack + frame.ln_loc]
				while cur <u lim do
					cb = mem8[cur]
					match cb
						when 10 then
							cur += 1
							a1 += 1
							mem64[stack + frame.ln_loc] = a1
							goto .main_lp
						when 32, 9 then
							cur += 1
						when 13 then
							cur += 1
							if cur >=u lim then
								goto .fail
							end
							cb = mem8[cur]
							if cb ~= 10 then
								goto .fail
							end
							cur += 1
							a1 += 1
							mem64[stack + frame.ln_loc] = a1
							goto .main_lp
						when 35 then
							cur += 1
							while cur <u lim do
								a0 = lim
								a0 -= cur
								if a0 >=u 32 then
									if_arch x86_64
										vmovdqu ymm3, yword [@cur]
										vpminub ymm4, ymm3, ymm2
										vpcmpeqb ymm4, ymm4, ymm3
										vpcmpeqb ymm5, ymm3, yword [rip + _ta_09_32]
										vpandn ymm4, ymm5, ymm4
										vpcmpeqb ymm5, ymm3, yword [rip + _ta_7f_32]
										vpor ymm4, ymm4, ymm5
										vpmovmskb eax, ymm4
									elseif_arch aarch64
										nop
									end
									if r0 == 0 then
										cur += 32
										continue
									end
									if_arch x86_64
										bsf eax, eax
										add @cur, rax
									elseif_arch aarch64
										nop
									end
								else
									cb = mem8[cur]
									tmp = mem8[lut + cb]
									tmp &= 4
									if tmp == 0 then
										cur += 1
										continue
									end
								end
								cb = mem8[cur]
								if cb == 10 then
									cur += 1
									a1 += 1
									mem64[stack + frame.ln_loc] = a1
									goto .main_lp
								elseif cb == 13 then
									cur += 1
									if cur >=u lim then
										goto .fail
									end
									cb = mem8[cur]
									if cb ~= 10 then
										goto .fail
									end
									cur += 1
									a1 += 1
									mem64[stack + frame.ln_loc] = a1
									goto .main_lp
								else
									goto .fail
								end
							end
							mem64[stack + frame.ln_loc] = a1
							goto .main_lp
						else
							goto .fail
					end
				end
				mem64[stack + frame.ln_loc] = a1
				goto .main_lp

				.in_container:
				a0 = mem64[stack + frame.cur_par]
				a0 <<= 5
				a0 += toks
				cb = mem8[a0 + TomlToken.kind]
				if cb == TOML_INLINE_TABLE_BEGIN then
					goto .in_itbl
				end

				a1 = mem64[stack + frame.ln_loc]
				while cur <u lim do
					cb = mem8[cur]
					match cb
						when 32, 9 then
							cur += 1
						when 10 then
							cur += 1
							a1 += 1
						when 13 then
							cur += 1
							if cur >=u lim then
								goto .fail
							end
							cb = mem8[cur]
							if cb ~= 10 then
								goto .fail
							end
							cur += 1
							a1 += 1
						when 35 then
							cur += 1
							while cur <u lim do
								cb = mem8[cur]
								tmp = mem8[lut + cb]
								tmp &= 4
								if tmp == 0 then
									cur += 1
									continue
								end
								if cb == 10 then
									cur += 1
									a1 += 1
									break
								elseif cb == 13 then
									cur += 1
									if cur >=u lim then
										goto .fail
									end
									cb = mem8[cur]
									if cb ~= 10 then
										goto .fail
									end
									cur += 1
									a1 += 1
									break
								else
									goto .fail
								end
							end
						else
							break
					end
				end
				mem64[stack + frame.ln_loc] = a1
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb == 93 then
					goto .close_cont
				end
				tmp = mem64[stack + frame.exp_sep]
				if tmp ~= 0 then
					if cb ~= 44 then
						goto .fail
					end
					cur += 1
					a1 = mem64[stack + frame.ln_loc]
					while cur <u lim do
						cb = mem8[cur]
						match cb
							when 32, 9 then
								cur += 1
							when 10 then
								cur += 1
								a1 += 1
							when 13 then
								cur += 1
								if cur >=u lim then
									goto .fail
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .fail
								end
								cur += 1
								a1 += 1
							when 35 then
								cur += 1
								while cur <u lim do
									cb = mem8[cur]
									tmp = mem8[lut + cb]
									tmp &= 4
									if tmp == 0 then
										cur += 1
										continue
									end
									if cb == 10 then
										cur += 1
										a1 += 1
										break
									elseif cb == 13 then
										cur += 1
										if cur >=u lim then
											goto .fail
										end
										cb = mem8[cur]
										if cb ~= 10 then
											goto .fail
										end
										cur += 1
										a1 += 1
										break
									else
										goto .fail
									end
								end
							else
								break
						end
					end
					mem64[stack + frame.ln_loc] = a1
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb == 93 then
						goto .close_cont
					end
					tmp = 0
					mem64[stack + frame.exp_sep] = tmp
				end
				tmp = 0
				mem64[stack + frame.k_ptr] = tmp
				mem64[stack + frame.k_len] = tmp
				mem64[stack + frame.k_fl] = tmp
				goto .parse_val

				.in_itbl:
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb == 125 then
					goto .close_cont
				end
				tmp = mem64[stack + frame.exp_sep]
				if tmp ~= 0 then
					if cb ~= 44 then
						goto .fail
					end
					cur += 1
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 8
						if tmp == 0 then
							break
						end
						cur += 1
					end
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb == 125 then
						goto .fail
					end
					tmp = 0
					mem64[stack + frame.exp_sep] = tmp
				end
				goto .parse_kv

				.close_cont:
				cur += 1
				a0 = mem64[stack + frame.cur_par]
				a1 = a0
				a1 <<= 5
				a1 += toks
				tmp:32 = mem32[a1 + TomlToken.parent]
				tmp = sext32(tmp)
				mem64[stack + frame.cur_par] = tmp
				mem64[stack + frame.last_sib] = a0
				tmp = mem64[stack + frame.depth_loc]
				tmp -= 1
				mem64[stack + frame.depth_loc] = tmp
				if tmp == 0 then
					goto .consume_eol
				end
				tmp = 1
				mem64[stack + frame.exp_sep] = tmp
				goto .main_lp

				.eof:
				a0 = mem64[stack + frame.out_loc]
				tmp = mem64[stack + frame.src_loc]
				mem64[a0 + TomlDoc.src] = tmp
				tmp = mem64[stack + frame.len_loc]
				mem64[a0 + TomlDoc.len] = tmp
				mem64[a0 + TomlDoc.tokens] = toks
				mem32[a0 + TomlDoc.count] = cnt
				tmp = mem64[stack + frame.cap_loc]
				mem32[a0 + TomlDoc.cap] = tmp
				r0 = 1
				goto .done

				.fail:
				r0 = 0
				.done:
				if_arch x86_64
					vzeroupper
				elseif_arch aarch64
					nop
				end
			end
			ret
		end

	// validate_avx2(src: arg0, len: arg1) -> bool
	align 4
	validate_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let r0 @ abi.ret0
			let cur @ abi.s0, lim @ abi.s1, depth @ abi.s2, exp_sep @ abi.s3, lut @ abi.s4
			let cb @ abi.t0, tmp @ abi.t1

			if a1 == 0 then
				r0 = 1
				ret
			end
			if a0 == 0 then
				r0 = 0
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stk: u8[256]), align 16
				cur = a0
				lim = a0
				lim += a1
				invoke _toml_utf8_avx2
				if r0 == 0 then
					goto .fail
				end
				addr.near @lut, _toml_lut_doc
				depth = 0
				exp_sep = 0

				.v_lp:
				if depth ~= 0 then
					goto .v_cont
				end
				while cur <u lim do
					cb = mem8[cur]
					match cb
						when 32, 9, 10 then
							cur += 1
						when 13 then
							cur += 1
							if cur >=u lim then
								goto .fail
							end
							cb = mem8[cur]
							if cb ~= 10 then
								goto .fail
							end
							cur += 1
						when 35 then
							cur += 1
							while cur <u lim do
								a0 = cur
								a1 = lim
								a1 -= cur
								invoke scan.scan_lit_str_avx2
								cur += r0
								if cur >=u lim then
									break
								end
								cb = mem8[cur]
								match cb
									when 10 then
										cur += 1
										break
									when 13 then
										cur += 1
										if cur >=u lim then
											goto .fail
										end
										cb = mem8[cur]
										if cb ~= 10 then
											goto .fail
										end
										cur += 1
										break
									when 9, 39 then
										cur += 1
									else
										goto .fail
								end
							end
						else
							break
					end
				end
				if cur >=u lim then
					r0 = 1
					goto .done
				end

				cb = mem8[cur]
				if cb == 91 then
					cur += 1
					exp_sep = 0
					if cur <u lim then
						cb = mem8[cur]
						if cb == 91 then
							cur += 1
							exp_sep = 1
						end
					end
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 8
						if tmp == 0 then
							break
						end
						cur += 1
					end
					if cur >=u lim then
						goto .fail
					end
					a0 = cur
					a1 = lim
					a2 = 0
					invoke _toml_doc_scan_key_slow
					if r0 == 0 then
						goto .fail
					end
					cur = r0
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 8
						if tmp == 0 then
							break
						end
						cur += 1
					end
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb ~= 93 then
						goto .fail
					end
					cur += 1
					if exp_sep ~= 0 then
						exp_sep = 0
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 93 then
							goto .fail
						end
						cur += 1
					end
					goto .v_eol
				end

				.v_kv:
				a0 = cur
				a1 = lim
				a2 = 0
				invoke _toml_doc_scan_key_slow
				if r0 == 0 then
					goto .fail
				end
				cur = r0
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb ~= 61 then
					goto .fail
				end
				cur += 1
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end

				.v_val:
				cb = mem8[cur]
				if cb == 34 then
					tmp = cur
					tmp += 2
					if tmp <u lim then
						a0 = mem8[cur + 1]
						if a0 == 34 then
							a0 = mem8[cur + 2]
							if a0 == 34 then
								a0 = cur
								a1 = lim
								a2 = 0
								a3 = 0
								invoke _toml_doc_scan_ml_str
								if r0 == 0 then
									goto .fail
								end
								cur = r0
								goto .v_post_scalar
							end
						end
					end
					cur += 1
					while cur <u lim do
						a0 = cur
						a1 = lim
						a1 -= cur
						invoke scan.scan_toml_str_avx2
						cur += r0
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb == 34 then
							cur += 1
							goto .v_post_scalar
						elseif cb == 92 then
							cur += 1
							a0 = cur
							a1 = lim
							a2 = 0
							invoke _toml_scan_basic_esc
							if r0 == 0 then
								goto .fail
							end
							cur = r0
						elseif cb == 9 then
							cur += 1
						else
							goto .fail
						end
					end
					goto .fail
				end

				if cb == 39 then
					tmp = cur
					tmp += 2
					if tmp <u lim then
						a0 = mem8[cur + 1]
						if a0 == 39 then
							a0 = mem8[cur + 2]
							if a0 == 39 then
								a0 = cur
								a1 = lim
								a2 = 1
								a3 = 0
								invoke _toml_doc_scan_ml_str
								if r0 == 0 then
									goto .fail
								end
								cur = r0
								goto .v_post_scalar
							end
						end
					end
					cur += 1
					while cur <u lim do
						a0 = cur
						a1 = lim
						a1 -= cur
						invoke scan.scan_lit_str_avx2
						cur += r0
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb == 39 then
							cur += 1
							goto .v_post_scalar
						elseif cb == 9 then
							cur += 1
						else
							goto .fail
						end
					end
					goto .fail
				end

				if cb == 91 then
					if depth >=u 2048 then
						goto .fail
					end
					cur += 1
					a0 = depth
					a0 >>= 3
					a1 = depth
					a1 &= 7
					a2 = 1
					if_arch aarch64
						lsl @a2, @a2, @a1
					elseif_arch x86_64
						mov rcx, @a1
						shl @a2, cl
					end
					a2 = ~a2
					addr_stack @a3, frame.stk
					cb = mem8[a3 + a0]
					cb &= a2
					mem8[a3 + a0] = cb
					depth += 1
					exp_sep = 0
					goto .v_lp
				end
				if cb == 123 then
					if depth >=u 2048 then
						goto .fail
					end
					cur += 1
					a0 = depth
					a0 >>= 3
					a1 = depth
					a1 &= 7
					a2 = 1
					if_arch aarch64
						lsl @a2, @a2, @a1
					elseif_arch x86_64
						mov rcx, @a1
						shl @a2, cl
					end
					addr_stack @a3, frame.stk
					cb = mem8[a3 + a0]
					cb |= a2
					mem8[a3 + a0] = cb
					depth += 1
					exp_sep = 0
					goto .v_lp
				end

				a0 = cur
				a1 = lim
				a2 = 0
				invoke _toml_doc_scan_val_scalar
				if r0 == 0 then
					goto .fail
				end
				cur = r0

				.v_post_scalar:
				if depth ~= 0 then
					if cur <u lim then
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 2
						if tmp == 0 then
							goto .fail
						end
					end
					exp_sep = 1
					goto .v_lp
				end

				.v_eol:
				while cur <u lim do
					cb = mem8[cur]
					match cb
						when 10 then
							cur += 1
							goto .v_lp
						when 32, 9 then
							cur += 1
						when 13 then
							cur += 1
							if cur >=u lim then
								goto .fail
							end
							cb = mem8[cur]
							if cb ~= 10 then
								goto .fail
							end
							cur += 1
							goto .v_lp
						when 35 then
							cur += 1
							while cur <u lim do
								a0 = cur
								a1 = lim
								a1 -= cur
								invoke scan.scan_lit_str_avx2
								cur += r0
								if cur >=u lim then
									goto .v_lp
								end
								cb = mem8[cur]
								match cb
									when 10 then
										cur += 1
										goto .v_lp
									when 13 then
										cur += 1
										if cur >=u lim then
											goto .fail
										end
										cb = mem8[cur]
										if cb ~= 10 then
											goto .fail
										end
										cur += 1
										goto .v_lp
									when 9, 39 then
										cur += 1
									else
										goto .fail
								end
							end
							goto .v_lp
						else
							goto .fail
					end
				end
				goto .v_lp

				.v_cont:
				a0 = depth
				a0 -= 1
				a1 = a0
				a1 >>= 3
				a2 = a0
				a2 &= 7
				addr_stack @a3, frame.stk
				cb = mem8[a3 + a1]
				if_arch aarch64
					lsr @cb, @cb, @a2
				elseif_arch x86_64
					mov rcx, @a2
					shr @cb, cl
				end
				cb &= 1
				if cb ~= 0 then
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 8
						if tmp == 0 then
							break
						end
						cur += 1
					end
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb == 125 then
						cur += 1
						depth -= 1
						if depth == 0 then
							goto .v_eol
						end
						exp_sep = 1
						goto .v_lp
					end
					if exp_sep ~= 0 then
						if cb ~= 44 then
							goto .fail
						end
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 8
							if tmp == 0 then
								break
							end
							cur += 1
						end
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb == 125 then
							goto .fail
						end
						exp_sep = 0
					end
					goto .v_kv
				end

				while cur <u lim do
					cb = mem8[cur]
					match cb
						when 32, 9, 10 then
							cur += 1
						when 13 then
							cur += 1
							if cur >=u lim then
								goto .fail
							end
							cb = mem8[cur]
							if cb ~= 10 then
								goto .fail
							end
							cur += 1
						when 35 then
							cur += 1
							while cur <u lim do
								cb = mem8[cur]
								tmp = mem8[lut + cb]
								tmp &= 4
								if tmp == 0 then
									cur += 1
									continue
								end
								if cb == 10 then
									cur += 1
									break
								elseif cb == 13 then
									cur += 1
									if cur >=u lim then
										goto .fail
									end
									cb = mem8[cur]
									if cb ~= 10 then
										goto .fail
									end
									cur += 1
									break
								else
									goto .fail
								end
							end
						else
							break
					end
				end
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb == 93 then
					cur += 1
					depth -= 1
					if depth == 0 then
						goto .v_eol
					end
					exp_sep = 1
					goto .v_lp
				end
				if exp_sep ~= 0 then
					if cb ~= 44 then
						goto .fail
					end
					cur += 1
					while cur <u lim do
						cb = mem8[cur]
						match cb
							when 32, 9, 10 then
								cur += 1
							when 13 then
								cur += 1
								if cur >=u lim then
									goto .fail
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .fail
								end
								cur += 1
							when 35 then
								cur += 1
								while cur <u lim do
									cb = mem8[cur]
									tmp = mem8[lut + cb]
									tmp &= 4
									if tmp == 0 then
										cur += 1
										continue
									end
									if cb == 10 then
										cur += 1
										break
									elseif cb == 13 then
										cur += 1
										if cur >=u lim then
											goto .fail
										end
										cb = mem8[cur]
										if cb ~= 10 then
											goto .fail
										end
										cur += 1
										break
									else
										goto .fail
									end
								end
							else
								break
						end
					end
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb == 93 then
						cur += 1
						depth -= 1
						if depth == 0 then
							goto .v_eol
						end
						exp_sep = 1
						goto .v_lp
					end
					exp_sep = 0
				end
				goto .v_val

				.fail:
				r0 = 0
				.done:
			end
			ret
		end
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
