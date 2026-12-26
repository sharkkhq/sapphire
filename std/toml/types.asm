// std/toml/types.asm — Layer 0: TOML v1.0 constants and struct layouts
// Dependencies: none (0-byte import)

module_version 1, 0, 0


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

