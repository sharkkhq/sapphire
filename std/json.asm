// std/json.asm — Layer 1: Full Freestanding RFC 8259 JSON Library (AArch64)
// Dependencies: Layer 1 only (std/parse.asm). Zero OS, zero heap allocation, zero recursion.
// Emits 0 bytes on import, preserves x18. All routines contract-verified by kyogre advise --contracts.
//
// Regions:
//   - text    : strict RFC 8259 scanners, validator, streaming cursor API, token-tape DOM parser,
//               UTF-8/surrogate-pair string unescaper, integer/bool queries, and escaped JSON writer (zero SIMD)
//   - text_fp : IEEE-754 f32/f64 & f32-array readers/extractors (requires=asimd)

// ============================================================================
// Layer 0: Portable JSON Constants & Structs (dual-arch aarch64/x86)
// ============================================================================

JSON_NULL         = 0
JSON_BOOL         = 1
JSON_NUMBER       = 2
JSON_STRING       = 3
JSON_ARRAY        = 4
JSON_OBJECT       = 5

JSON_FLAG_KEY     = (1 << 0)        // token is an object key string (value is always key_idx + 1)
JSON_FLAG_ESCAPED = (1 << 1)        // string token contains at least one '\' escape

JSON_MAX_DEPTH    = 64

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
struct JsonWriter
    buf:  u64                       // +0  output buffer pointer
    len:  u64                       // +8  bytes written so far
    cap:  u64                       // +16 output buffer capacity in bytes
    err:  u32                       // +24 0 = ok, 1 = overflow / invalid arg
    pad0: u32                       // +28
end
assert JsonWriter.SIZE == 32

if_arch aarch64

import "parse.asm" as prs

// ============================================================================
// Machine-Checkable Contracts
// ============================================================================

contract json_scan_hex4
    inputs    x0, x1
    outputs   x0, x1
    clobbers  x2..x6, flags
    stack_max 0
    stack_net 0
end

contract json_scan_string
    inputs    x0, x1
    outputs   x0, x1, x2, x3
    clobbers  x4..x7, x9..x11, flags
    stack_max 48
    stack_net 0
end

contract json_scan_number
    inputs    x0, x1
    outputs   x0
    clobbers  x2..x4, flags
    stack_max 0
    stack_net 0
end

contract json_skip_value
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x7, x9..x12, flags
    stack_max 192
    stack_net 0
end

contract json_validate
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x7, x9..x12, flags
    stack_max 224
    stack_net 0
end

contract json_unescape_span
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x7, x9..x12, flags
    stack_max 80
    stack_net 0
end

contract json_str_eq_cstr
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x7, x9..x12, flags
    stack_max 144
    stack_net 0
end

contract json_read_bool
    inputs    x0, x1
    outputs   x0, x1
    clobbers  x2..x5, flags
    stack_max 0
    stack_net 0
end

contract json_read_u32
    inputs    x0, x1
    outputs   x0, x1
    clobbers  x2..x7, flags
    stack_max 48
    stack_net 0
end

contract json_read_i64
    inputs    x0, x1
    outputs   x0, x1
    clobbers  x2..x7, x9..x10, flags
    stack_max 48
    stack_net 0
end

contract json_obj_begin
    inputs    x0, x1
    outputs   x0, x1
    clobbers  x2..x3, flags
    stack_max 32
    stack_net 0
end

contract json_obj_key
    inputs    x0, x1
    outputs   x0, x1, x2, x3
    clobbers  x4..x7, x9..x11, flags
    stack_max 96
    stack_net 0
end

contract json_obj_step
    inputs    x0, x1
    outputs   x0, x1
    clobbers  x2..x3, flags
    stack_max 32
    stack_net 0
end

contract json_arr_begin
    inputs    x0, x1
    outputs   x0, x1
    clobbers  x2..x3, flags
    stack_max 32
    stack_net 0
end

contract json_arr_step
    inputs    x0, x1
    outputs   x0, x1
    clobbers  x2..x3, flags
    stack_max 32
    stack_net 0
end

contract json_parse
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1..x7, x9..x15, flags
    stack_max 1248
    stack_net 0
end

contract json_first_child
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x4, flags
    stack_max 0
    stack_net 0
end

contract json_next
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x3, flags
    stack_max 0
    stack_net 0
end

contract json_tok_str_eq
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9..x12, flags
    stack_max 160
    stack_net 0
end

contract json_obj_get
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9..x12, flags
    stack_max 208
    stack_net 0
end

contract json_arr_get
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x5, flags
    stack_max 0
    stack_net 0
end

contract json_unescape_str
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x7, x9..x12, flags
    stack_max 96
    stack_net 0
end

contract json_as_bool
    inputs    x0, x1
    outputs   x0, x1
    clobbers  x2..x5, flags
    stack_max 0
    stack_net 0
end

contract json_as_u32
    inputs    x0, x1
    outputs   x0, x1
    clobbers  x2..x7, flags
    stack_max 64
    stack_net 0
end

contract json_as_i64
    inputs    x0, x1
    outputs   x0, x1
    clobbers  x2..x7, x9..x10, flags
    stack_max 64
    stack_net 0
end

contract json_w_init
    inputs    x0, x1, x2
    outputs   none
    clobbers  none
    stack_max 0
    stack_net 0
end

contract json_w_raw
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x3..x6, flags
    stack_max 0
    stack_net 0
end

contract json_w_string
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x3..x7, x9..x12, flags
    stack_max 0
    stack_net 0
end

contract json_w_u64
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x7, flags
    stack_max 48
    stack_net 0
end

contract json_w_i64
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x7, flags
    stack_max 64
    stack_net 0
end

contract json_w_bool
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x6, flags
    stack_max 16
    stack_net 0
end

contract json_w_null
    inputs    x0
    outputs   x0
    clobbers  x1..x6, flags
    stack_max 16
    stack_net 0
end

contract json_read_f32
    inputs    x0, x1
    outputs   x0, v0
    clobbers  x1..x7, x9..x15, v1..v2, flags
    stack_max 64
    stack_net 0
end

contract json_read_f64
    inputs    x0, x1
    outputs   x0, v0
    clobbers  x1..x7, x9..x15, v1..v2, flags
    stack_max 48
    stack_net 0
end

contract json_read_f32_array
    inputs    x0, x1, x2, x3, x4
    outputs   x0, x1
    clobbers  x2..x7, x9..x15, v0..v2, flags
    stack_max 128
    stack_net 0
end

contract json_as_f32
    inputs    x0, x1
    outputs   x0, v0
    clobbers  x1..x7, x9..x15, v1..v2, flags
    stack_max 80
    stack_net 0
end

contract json_as_f64
    inputs    x0, x1
    outputs   x0, v0
    clobbers  x1..x7, x9..x15, v1..v2, flags
    stack_max 64
    stack_net 0
end

contract json_as_f32_array
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1..x7, x9..x15, v0..v2, flags
    stack_max 144
    stack_net 0
end

// ============================================================================
// Region `text` — Pure Scalar RFC 8259 JSON Engine (Zero FP/SIMD)
// ============================================================================

region text, align=16

j_s_true:  byte "true"
j_s_false: byte "false"
j_s_null:  byte "null"
j_hex_lc:  byte "0123456789abcdef"

align 4
// json_scan_hex4(x0=cur, x1=end) -> x0=next (0 on fail), x1=u16 value (0..0xffff)
json_scan_hex4:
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

// json_scan_string(x0=cur, x1=end) -> x0=next (0 on fail), x1=str_start, x2=str_end, x3=has_esc(0|1)
// Strictly validates RFC 8259 string syntax: no raw < 0x20, valid UTF-8 sequences, valid escapes only.
json_scan_string:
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
        bl json_scan_hex4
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

// json_scan_number(x0=cur, x1=end) -> x0=next (0 on fail)
// Strict RFC 8259 §6: -? (0 | [1-9][0-9]*) (. [0-9]+)? ([eE] [+-]? [0-9]+)?
json_scan_number:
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

// json_skip_value(x0=cur, x1=end) -> x0=next (0 on fail)
// Iterative strict RFC 8259 value parser/validator (zero recursion, depth <= JSON_MAX_DEPTH).
// Stack frame kinds in st[64]: 0=ARRAY, 1=OBJECT.
json_skip_value:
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
        bl json_scan_number
        cbz x0, .fail
        mov x19, x0
        b .after_val

    .val_str:
        mov x0, x19
        mov x1, x20
        bl json_scan_string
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
        bl json_scan_string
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

// json_validate(x0=src, x1=len) -> x0=1 valid RFC 8259 JSON / 0 invalid
json_validate:
    frame save x30, x19 align 16
        cbz x0, .bad
        cbz x1, .bad
        add x19, x0, x1
        mov x1, x19
        bl json_skip_value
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

// json_unescape_span(x0=str_start, x1=str_end, x2=dst*, x3=dst_cap) -> x0=out_len (>=0) or -1 on fail
// Decodes RFC 8259 escapes + \uXXXX + UTF-16 surrogate pairs (D800..DBFF + DC00..DFFF) into UTF-8.
// Rejects unpaired surrogates, invalid escapes, and output buffer overflow.
json_unescape_span:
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
        bl json_scan_hex4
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
        bl json_scan_hex4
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

// json_str_eq_cstr(x0=str_start, x1=str_end, x2=has_esc, x3=cstr*) -> x0=1 if exact match, else 0
// Fast path (has_esc==0): direct prs.tok_eq. Escaped path: streaming unescape compare (O(1) stack,
// no max key length, rejects embedded \u0000 cleanly).
json_str_eq_cstr:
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
        bl json_scan_hex4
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
        bl json_unescape_span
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

// json_read_bool(x0=cur, x1=end) -> x0=next (0 on fail), x1=0 or 1
json_read_bool:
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

// json_read_u32(x0=cur, x1=end) -> x0=next (0 on fail), x1=u32_val
// Strictly rejects negative, leading-zero, fractional, or exponent tokens.
json_read_u32:
    frame save x30, x19..x21 align 16
        mov x20, x1
        bl prs.skip_ws
        mov x19, x0
        mov x1, x20
        bl json_scan_number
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

// json_read_i64(x0=cur, x1=end) -> x0=next (0 on fail), x1=i64_val
// Strictly validates RFC 8259 integer token (no '+', no leading zero, no frac/exp).
json_read_i64:
    frame save x30, x19..x21 align 16
        mov x20, x1
        bl prs.skip_ws
        mov x19, x0
        mov x1, x20
        bl json_scan_number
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

// json_obj_begin(x0=cur, x1=end) -> x0=next (0 on fail), x1=is_empty (1 if '{}' closed, 0 if keys follow)
json_obj_begin:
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

// json_obj_key(x0=cur, x1=end) -> x0=val_cur (0 on fail), x1=k_start, x2=k_end, x3=k_has_esc
json_obj_key:
    frame save x30, x19..x22 align 16
        mov x19, x1                     // end
        bl prs.skip_ws
        mov x1, x19
        bl json_scan_string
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

// json_obj_step(x0=cur, x1=end) -> x0=next (0 on fail), x1=more (1 if ',', 0 if '}' closed)
json_obj_step:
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

// json_arr_begin(x0=cur, x1=end) -> x0=next (0 on fail), x1=is_empty (1 if '[]' closed, 0 if elems follow)
json_arr_begin:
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

// json_arr_step(x0=cur, x1=end) -> x0=next (0 on fail), x1=more (1 if ',', 0 if ']' closed)
json_arr_step:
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

// json_parse(x0=src, x1=len, x2=JsonToken* tokens, x3=cap, x4=JsonDoc* out) -> x0=1 ok / 0 fail
// Iterative RFC 8259 DOM builder. Stack frame (16B * 64 = 1024B):
//   [+0] container_idx (i32), [+4] last_chain_idx (i32), [+8] kind (0=ARRAY, 1=OBJECT), [+9] in_val (u8)
json_parse:
    frame save x30, x19..x28, locals(stk: u8[1024]) align 16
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

        // Allocate next token index (w28 = new_idx), verify count < cap
        cmp x24, x23
        b.hs .fail
        mov x28, x24
        mov x9, JsonToken.SIZE
        madd x10, x28, x9, x22          // x10 = &tokens[new_idx]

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
        str w28, [x9, JsonToken.next_sibling]
    .arr_first_link:
        str w28, [x13, 4]               // update last_chain_idx = new_idx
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
        bl json_scan_number
        cbz x0, .fail
        mov x9, JsonToken.SIZE
        madd x10, x28, x9, x22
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
        bl json_scan_string
        cbz x0, .fail
        mov x9, JsonToken.SIZE
        madd x10, x28, x9, x22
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
        add x24, x24, 1
        // Push ARRAY frame onto stk
        add x13, x27, x25, lsl 4
        str w28, [x13, 0]               // container_idx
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
        mov x9, JsonToken.SIZE
        madd x10, x28, x9, x22
        str w14, [x10, JsonToken.end_off]
        b .after_val

    .p_obj:
        cmp w25, JSON_MAX_DEPTH
        b.hs .fail
        mov w12, JSON_OBJECT
        strb w12, [x10, JsonToken.kind]
        sub x13, x21, x19
        str w13, [x10, JsonToken.start]
        add x24, x24, 1
        // Push OBJECT frame onto stk
        add x13, x27, x25, lsl 4
        str w28, [x13, 0]               // container_idx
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
        mov x9, JsonToken.SIZE
        madd x10, x28, x9, x22
        str w14, [x10, JsonToken.end_off]
        b .after_val

    .expect_key:
        cmp x24, x23
        b.hs .fail
        mov x28, x24                    // key_idx
        mov x0, x21
        mov x1, x20
        bl json_scan_string
        cbz x0, .fail
        mov x21, x0
        mov x9, JsonToken.SIZE
        madd x10, x28, x9, x22          // &tokens[key_idx]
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
        str w28, [x9, JsonToken.next_sibling]
    .ek_first:
        str w28, [x13, 4]               // last_key_idx = key_idx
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

// json_first_child(x0=JsonDoc*, w1=tok_idx) -> x0=child_idx (i32) or -1
json_first_child:
    cbz x0, .none
    ldr w2, [x0, JsonDoc.count]
    cmp w1, w2
    b.hs .none
    ldr x3, [x0, JsonDoc.tokens]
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

// json_next(x0=JsonDoc*, w1=tok_idx) -> x0=next_sibling (i32) or -1
json_next:
    cbz x0, .none
    ldr w2, [x0, JsonDoc.count]
    cmp w1, w2
    b.hs .none
    ldr x3, [x0, JsonDoc.tokens]
    mov x2, JsonToken.SIZE
    madd x3, x1, x2, x3
    ldrsw x0, [x3, JsonToken.next_sibling]
    ret
.none:
    mov x0, -1
    ret

// json_tok_str_eq(x0=JsonDoc*, w1=tok_idx, x2=cstr*) -> x0=1/0
json_tok_str_eq:
    frame save x30 align 16
        cbz x0, .no
        cbz x2, .no
        ldr w3, [x0, JsonDoc.count]
        cmp w1, w3
        b.hs .no
        ldr x4, [x0, JsonDoc.tokens]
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
        bl json_str_eq_cstr
        b .done
    .no:
        mov x0, 0
    .done:
    end
    ret

// json_obj_get(x0=JsonDoc*, w1=obj_tok_idx, x2=key_cstr*) -> x0=val_tok_idx or -1
// O(keys) scan via next_sibling; returns value token index (key_idx + 1) on match.
json_obj_get:
    frame save x30, x19..x22 align 16
        cbz x0, .none
        cbz x2, .none
        ldr w3, [x0, JsonDoc.count]
        cmp w1, w3
        b.hs .none
        ldr x4, [x0, JsonDoc.tokens]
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
        bl json_tok_str_eq
        cbnz x0, .hit
        mov x0, x19
        mov w1, w21
        bl json_next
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

// json_arr_get(x0=JsonDoc*, w1=arr_tok_idx, w2=index) -> x0=elem_tok_idx or -1
json_arr_get:
    cbz x0, .none
    ldr w3, [x0, JsonDoc.count]
    cmp w1, w3
    b.hs .none
    ldr x4, [x0, JsonDoc.tokens]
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

// json_unescape_str(x0=JsonDoc*, w1=tok_idx, x2=dst*, x3=dst_cap) -> x0=out_len (>=0) or -1
json_unescape_str:
    frame save x30 align 16
        cbz x0, .fail
        ldr w4, [x0, JsonDoc.count]
        cmp w1, w4
        b.hs .fail
        ldr x5, [x0, JsonDoc.tokens]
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
        bl json_unescape_span
        b .done
    .fail:
        mov x0, -1
    .done:
    end
    ret

// json_as_bool(x0=JsonDoc*, w1=tok_idx) -> x0=1 ok / 0 fail, x1=0|1
json_as_bool:
    cbz x0, .fail
    ldr w2, [x0, JsonDoc.count]
    cmp w1, w2
    b.hs .fail
    ldr x3, [x0, JsonDoc.tokens]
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

// json_as_u32(x0=JsonDoc*, w1=tok_idx) -> x0=1 ok / 0 fail, x1=u32_val
json_as_u32:
    frame save x30 align 16
        cbz x0, .fail
        ldr w2, [x0, JsonDoc.count]
        cmp w1, w2
        b.hs .fail
        ldr x3, [x0, JsonDoc.tokens]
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
        bl json_read_u32
        cbz x0, .fail
        mov x0, 1
        b .done
    .fail:
        mov x0, 0
        mov x1, 0
    .done:
    end
    ret

// json_as_i64(x0=JsonDoc*, w1=tok_idx) -> x0=1 ok / 0 fail, x1=i64_val
json_as_i64:
    frame save x30 align 16
        cbz x0, .fail
        ldr w2, [x0, JsonDoc.count]
        cmp w1, w2
        b.hs .fail
        ldr x3, [x0, JsonDoc.tokens]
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
        bl json_read_i64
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

// json_w_init(x0=JsonWriter*, x1=buf*, x2=cap)
json_w_init:
    str x1,  [x0, JsonWriter.buf]
    str xzr, [x0, JsonWriter.len]
    str x2,  [x0, JsonWriter.cap]
    str wzr, [x0, JsonWriter.err]
    ret

// json_w_raw(x0=JsonWriter*, x1=ptr*, x2=len) -> x0=1 ok / 0 fail (atomic)
json_w_raw:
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

// json_w_string(x0=JsonWriter*, x1=ptr*, x2=len) -> x0=1 ok / 0 fail (atomic, RFC 8259 escaped)
json_w_string:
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
    mov x0, 1
    ret
.ovf:
    mov w7, 1
    str w7, [x0, JsonWriter.err]
.fail:
    mov x0, 0
    ret

// json_w_u64(x0=JsonWriter*, x1=u64_val) -> x0=1 ok / 0 fail
json_w_u64:
    frame save x30, locals(digs: u8[32]) align 16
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
        bl json_w_raw
    end
    ret

// json_w_i64(x0=JsonWriter*, x1=i64_val) -> x0=1 ok / 0 fail
json_w_i64:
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
        mov x0, x19
        mov x1, x3
        bl json_w_raw
    end
    ret

// json_w_bool(x0=JsonWriter*, x1=bool) -> x0=1 ok / 0 fail
json_w_bool:
    frame save x30 align 16
        cbz x1, .is_f
        adr x1, j_s_true
        mov x2, 4
        bl json_w_raw
        b .done
    .is_f:
        adr x1, j_s_false
        mov x2, 5
        bl json_w_raw
    .done:
    end
    ret

// json_w_null(x0=JsonWriter*) -> x0=1 ok / 0 fail
json_w_null:
    frame save x30 align 16
        adr x1, j_s_null
        mov x2, 4
        bl json_w_raw
    end
    ret

end

// ============================================================================
// Region `text_fp` — IEEE-754 Float Readers & DOM Extractors (requires=asimd)
// ============================================================================

region text_fp, requires=asimd, align=16

// json_read_f32(x0=cur, x1=end) -> x0=next (0 on fail), s0=f32
json_read_f32:
    frame save x30, x19..x21 align 16
        mov x20, x1
        bl prs.skip_ws
        mov x19, x0
        mov x1, x20
        bl json_scan_number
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

// json_read_f64(x0=cur, x1=end) -> x0=next (0 on fail), d0=f64
json_read_f64:
    frame save x30, x19..x21 align 16
        mov x20, x1
        bl prs.skip_ws
        mov x19, x0
        mov x1, x20
        bl json_scan_number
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

// json_read_f32_array(x0=cur, x1=end, x2=dst_f32*, x3=min_cnt, x4=max_cnt) -> x0=next (0=fail), x1=cnt
json_read_f32_array:
    frame save x30, x19..x24 align 16
        mov x19, x0
        mov x20, x1
        mov x21, x2
        mov x22, x3
        mov x23, x4
        mov x24, 0

        mov x0, x19
        mov x1, x20
        bl json_arr_begin
        cbz x0, .fail
        mov x19, x0
        cbnz x1, .check_min
    .lp:
        cmp x24, x23
        b.hs .fail
        mov x0, x19
        mov x1, x20
        bl json_read_f32
        cbz x0, .fail
        str s0, [x21, x24, lsl 2]
        add x24, x24, 1
        mov x1, x20
        bl json_arr_step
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

// json_as_f32(x0=JsonDoc*, w1=tok_idx) -> x0=1 ok / 0 fail, s0=f32
json_as_f32:
    frame save x30 align 16
        cbz x0, .fail
        ldr w2, [x0, JsonDoc.count]
        cmp w1, w2
        b.hs .fail
        ldr x3, [x0, JsonDoc.tokens]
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
        bl json_read_f32
        cbz x0, .fail
        mov x0, 1
        b .done
    .fail:
        mov x0, 0
        fmov s0, wzr
    .done:
    end
    ret

// json_as_f64(x0=JsonDoc*, w1=tok_idx) -> x0=1 ok / 0 fail, d0=f64
json_as_f64:
    frame save x30 align 16
        cbz x0, .fail
        ldr w2, [x0, JsonDoc.count]
        cmp w1, w2
        b.hs .fail
        ldr x3, [x0, JsonDoc.tokens]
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
        bl json_read_f64
        cbz x0, .fail
        mov x0, 1
        b .done
    .fail:
        mov x0, 0
        fmov d0, xzr
    .done:
    end
    ret

// json_as_f32_array(x0=JsonDoc*, w1=arr_tok_idx, x2=dst_f32*, x3=min_cnt, x4=max_cnt) -> x0=cnt (>=0) or -1
json_as_f32_array:
    frame save x30, x19..x24 align 16
        cbz x0, .fail
        cbz x2, .fail
        ldr w5, [x0, JsonDoc.count]
        cmp w1, w5
        b.hs .fail
        ldr x6, [x0, JsonDoc.tokens]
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
        bl json_as_f32
        cbz x0, .fail
        str s0, [x20, x21, lsl 2]
        mov x0, x19
        mov w1, w22
        bl json_next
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

end
end
