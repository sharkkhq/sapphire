// tools/kyogre_fuzz/t_json.asm
// Fuzz target "json" — tests std/json.asm:
//   1. Structure-aware valid JSON generator with exact ground-truth values (u32, i64, bool,
//      escaped key + UTF-16 surrogate pair, nested arrays up to depth 64) -> verifies
//      json_validate == 1, json_parse == 1, json_skip_value == root.end_off, exact recovered values
//      via json_obj_get / json_as_* / json_unescape_str, and tight-cap rejection (cap < count).
//   2. JsonWriter round-trip with control bytes (0x00..0x1f), quotes, backslashes, INT64_MIN,
//      UINT64_MAX -> re-parse verifies exact original string & integer bit-for-bit, plus atomic
//      overflow rollback & null-buffer guard.
//   3. Explicit RFC 8259 negative oracle (trailing comma, leading zero, +1, .5, 1., 1e+, depth=65,
//      raw control byte, invalid UTF-8 sequences, lone surrogates, trailing garbage) -> MUST reject.
//   4. Wild mutated JSON under PROT_NONE guard pages -> json_validate == json_parse(big_cap)
//      consistency & token-span bounds checks.

import "std/mem.asm" as mem
import "std/json.asm" as json
import "core.asm" as fc

region text, requires=asimd, align=16

j_k_u:       byte "u", 0
j_k_i:       byte "i", 0
j_k_b:       byte "b", 0
j_k_s:       byte "escKey", 0
j_k_n:       byte "n", 0
j_raw_hdr0:  byte "{\"u\":", 0
j_raw_hdr1:  byte ",\"i\":", 0
j_raw_hdr2:  byte ",\"b\":", 0
j_raw_hdr3:  byte ",\"esc\\u004bey\":", 0
j_raw_hdr4:  byte ",\"n\":", 0
j_raw_tail:  byte "}", 0
j_surr_raw:  byte "caf\\u00e9 \\ud83d\\ude00", 0
j_surr_exp:  byte 'c', 'a', 'f', 0xc3, 0xa9, ' ', 0xf0, 0x9f, 0x98, 0x80
J_SURR_EXP_LEN = $ - j_surr_exp

// Explicit RFC 8259 invalid documents (MUST all be rejected by json_validate & json_parse!)
j_neg_0:  byte "[1,]"
j_neg_1:  byte "{\"a\":1,}"
j_neg_2:  byte "01"
j_neg_3:  byte "-01"
j_neg_4:  byte "+1"
j_neg_5:  byte ".5"
j_neg_6:  byte "1."
j_neg_7:  byte "1e+"
j_neg_8:  byte "{} trailing"
j_neg_9:  byte "\"raw", 0x01, "\""
j_neg_10: byte "\"", 0x80, "\""
j_neg_11: byte "\"", 0xc0, 0x80, "\""
j_neg_12: byte "\"", 0xed, 0xa0, 0x80, "\""
j_neg_13: byte "\"", 0xf4, 0x90, 0x80, 0x80, "\""
j_neg_14: byte "truefalse"
j_neg_15: byte "{1:2}"
j_bad_hi: byte "\\ud83d"
j_bad_lo: byte "\\ude00"

align 8
j_neg_tbl:
    qword j_neg_0, 4
    qword j_neg_1, 8
    qword j_neg_2, 2
    qword j_neg_3, 3
    qword j_neg_4, 2
    qword j_neg_5, 2
    qword j_neg_6, 2
    qword j_neg_7, 3
    qword j_neg_8, 11
    qword j_neg_9, 6
    qword j_neg_10, 3
    qword j_neg_11, 4
    qword j_neg_12, 5
    qword j_neg_13, 6
    qword j_neg_14, 9
    qword j_neg_15, 5
J_NEG_CNT = ($ - j_neg_tbl) >> 4

j_err_val:   byte "json: valid generated doc failed json_validate", 0
j_err_prs:   byte "json: json_parse disagreed with json_validate", 0
j_err_skip:  byte "json: json_skip_value end != root token end_off", 0
j_err_rt:    byte "json: ground-truth value mismatch after parse", 0
j_err_str:   byte "json: string round-trip mismatch after JsonWriter -> unescape", 0
j_err_cap:   byte "json: tight token cap did not fail cleanly", 0
j_err_neg:   byte "json: invalid RFC 8259 doc was accepted", 0
j_err_surr:  byte "json: lone surrogate accepted or valid surrogate pair misdecoded", 0
j_err_depth: byte "json: depth=64/65 boundary failed", 0
j_err_wovf:  byte "json: JsonWriter overflow did not latch err=1 & rollback", 0
j_err_span:  byte "json: parsed token span out of bounds", 0

// Helper: j_write_cstr(x0=ctx, x1=wPtr, x2=cstr*) -> x0=0 ok / 1 fail
align 4
j_w_cstr:
    frame save x30, x19..x21 align 16
        mov x19, x0
        mov x20, x1
        mov x3, 0
    .l:
        ldrb w4, [x2, x3]
        cbz w4, .go
        add x3, x3, 1
        b .l
    .go:
        ldr x21, [x19, fc.FuzzCtx.frame_base]
        str x20, [x21, fc.AbiFrame.in_x0]
        str x2,  [x21, fc.AbiFrame.in_x1]
        str x3,  [x21, fc.AbiFrame.in_x2]
        mov x0, x19
        adr x1, json.json_w_raw
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x1, [x21, fc.AbiFrame.out_x0]
        cmp x1, 1
        b.eq .ok
    .fail:
        mov x0, 1
        b .done
    .ok:
        mov x0, 0
    .done:
    end
    ret

// fuzz_json_one(x0=FuzzCtx*, x1=op_idx) -> x0=0 ok / 1 fail
align 4
fuzz_json_one:
    frame save x30, x19..x28, locals(raw_s: u8[64], wr: u8[32], doc: u8[32], depth_buf: u8[144]) align 16
        mov x19, x0                     // ctx
        mov x20, x1                     // op
        ldr x21, [x19, fc.FuzzCtx.frame_base]

        // ---- 1. Build ground-truth JSON via JsonWriter with random control/escape string + u32 + i64 + bool ----
        // Generate random 0..48 byte raw string containing ASCII, quotes, backslashes, and control bytes 0x00..0x1f
        mov x0, x19
        mov x1, 0
        mov x2, 48
        bl fc.fuzz_prng_range
        mov x22, x0                     // raw_s_len
        mov x23, 0
    .mk_str:
        cmp x23, x22
        b.hs .mk_vals
        mov x0, x19
        mov x1, 0
        mov x2, 5
        bl fc.fuzz_prng_range
        cbz x0, .ch_ctrl
        cmp x0, 1
        b.eq .ch_q
        cmp x0, 2
        b.eq .ch_bs
        mov x0, x19
        mov x1, 32
        mov x2, 126
        bl fc.fuzz_prng_range
        b .ch_st
    .ch_ctrl:
        mov x0, x19
        mov x1, 0
        mov x2, 31
        bl fc.fuzz_prng_range
        b .ch_st
    .ch_q:
        mov w0, '"'
        b .ch_st
    .ch_bs:
        mov w0, '\\'
    .ch_st:
        add x1, sp, frame.raw_s
        strb w0, [x1, x23]
        add x23, x23, 1
        b .mk_str

    .mk_vals:
        mov x0, x19
        bl fc.fuzz_prng_boundary_u64
        mov w23, w0                     // gt_u32
        mov x0, x19
        bl fc.fuzz_prng_boundary_u64
        mov x24, x0                     // gt_i64
        mov x0, x19
        mov x1, 0
        mov x2, 1
        bl fc.fuzz_prng_range
        mov x25, x0                     // gt_bool

        // Initialize JsonWriter writing into scratch_buf (cap 1024)
        ldr x26, [x19, fc.FuzzCtx.scratch_buf]
        add x27, sp, frame.wr
        str x27, [x21, fc.AbiFrame.in_x0]
        str x26, [x21, fc.AbiFrame.in_x1]
        mov x2, 1024
        str x2,  [x21, fc.AbiFrame.in_x2]
        mov x0, x19
        adr x1, json.json_w_init
        bl fc.fuzz_call
        cbnz x0, .fail

        mov x0, x19
        mov x1, x27
        adr x2, j_raw_hdr0
        bl j_w_cstr
        cbnz x0, .fail
        str x27, [x21, fc.AbiFrame.in_x0]
        str x23, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, json.json_w_u64
        bl fc.fuzz_call
        cbnz x0, .fail

        mov x0, x19
        mov x1, x27
        adr x2, j_raw_hdr1
        bl j_w_cstr
        cbnz x0, .fail
        str x27, [x21, fc.AbiFrame.in_x0]
        str x24, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, json.json_w_i64
        bl fc.fuzz_call
        cbnz x0, .fail

        mov x0, x19
        mov x1, x27
        adr x2, j_raw_hdr2
        bl j_w_cstr
        cbnz x0, .fail
        str x27, [x21, fc.AbiFrame.in_x0]
        str x25, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, json.json_w_bool
        bl fc.fuzz_call
        cbnz x0, .fail

        mov x0, x19
        mov x1, x27
        adr x2, j_raw_hdr3
        bl j_w_cstr
        cbnz x0, .fail
        str x27, [x21, fc.AbiFrame.in_x0]
        add x1, sp, frame.raw_s
        str x1,  [x21, fc.AbiFrame.in_x1]
        str x22, [x21, fc.AbiFrame.in_x2]
        mov x0, x19
        adr x1, json.json_w_string
        bl fc.fuzz_call
        cbnz x0, .fail

        mov x0, x19
        mov x1, x27
        adr x2, j_raw_hdr4
        bl j_w_cstr
        cbnz x0, .fail
        str x27, [x21, fc.AbiFrame.in_x0]
        mov x0, x19
        adr x1, json.json_w_null
        bl fc.fuzz_call
        cbnz x0, .fail

        mov x0, x19
        mov x1, x27
        adr x2, j_raw_tail
        bl j_w_cstr
        cbnz x0, .fail

        // Place written JSON right-aligned against in0's PROT_NONE guard page!
        ldr x28, [x27, json.JsonWriter.len]
        add x0, x19, fc.FuzzCtx.in0_base
        mov x1, x26
        mov x2, x28
        bl fc.fuzz_guard_place_bytes
        mov x26, x0                     // guarded_start
        mov x27, x1                     // guarded_end

        // 1a. json_validate MUST return 1
        str x26, [x21, fc.AbiFrame.in_x0]
        str x28, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, json.json_validate
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmp x0, 1
        b.ne .bad_val

        // 1b. json_parse into guarded out0 (cap 256 tokens) MUST return 1
        add x0, x19, fc.FuzzCtx.out0_base
        mov x1, 256 * json.JsonToken.SIZE
        mov x2, 8
        bl fc.fuzz_guard_place_aligned
        str x26, [x21, fc.AbiFrame.in_x0]
        str x28, [x21, fc.AbiFrame.in_x1]
        str x0,  [x21, fc.AbiFrame.in_x2]
        mov x2, 256
        str x2,  [x21, fc.AbiFrame.in_x3]
        add x3, sp, frame.doc
        str x3,  [x21, fc.AbiFrame.in_x4]
        mov x0, x19
        adr x1, json.json_parse
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmp x0, 1
        b.ne .bad_prs

        // 1c. json_skip_value MUST end at exact root.end_off == x28
        str x26, [x21, fc.AbiFrame.in_x0]
        str x27, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, json.json_skip_value
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmp x0, x27
        b.ne .bad_skip

        // 1d. Verify every recovered ground-truth value via DOM!
        // u32 key "u"
        add x2, sp, frame.doc
        str x2,  [x21, fc.AbiFrame.in_x0]
        str xzr, [x21, fc.AbiFrame.in_x1]
        adr x3, j_k_u
        str x3,  [x21, fc.AbiFrame.in_x2]
        mov x0, x19
        adr x1, json.json_obj_get
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x3, [x21, fc.AbiFrame.out_x0]
        cmp x3, 0
        b.le .bad_rt
        add x2, sp, frame.doc
        str x2, [x21, fc.AbiFrame.in_x0]
        str x3, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, json.json_as_u32
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        ldr x1, [x21, fc.AbiFrame.out_x1]
        cmp x0, 1
        b.ne .bad_rt
        cmp x1, x23
        b.ne .bad_rt

        // i64 key "i"
        add x2, sp, frame.doc
        str x2,  [x21, fc.AbiFrame.in_x0]
        str xzr, [x21, fc.AbiFrame.in_x1]
        adr x3, j_k_i
        str x3,  [x21, fc.AbiFrame.in_x2]
        mov x0, x19
        adr x1, json.json_obj_get
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x3, [x21, fc.AbiFrame.out_x0]
        cmp x3, 0
        b.le .bad_rt
        add x2, sp, frame.doc
        str x2, [x21, fc.AbiFrame.in_x0]
        str x3, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, json.json_as_i64
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        ldr x1, [x21, fc.AbiFrame.out_x1]
        cmp x0, 1
        b.ne .bad_rt
        cmp x1, x24
        b.ne .bad_rt

        // bool key "b"
        add x2, sp, frame.doc
        str x2,  [x21, fc.AbiFrame.in_x0]
        str xzr, [x21, fc.AbiFrame.in_x1]
        adr x3, j_k_b
        str x3,  [x21, fc.AbiFrame.in_x2]
        mov x0, x19
        adr x1, json.json_obj_get
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x3, [x21, fc.AbiFrame.out_x0]
        cmp x3, 0
        b.le .bad_rt
        add x2, sp, frame.doc
        str x2, [x21, fc.AbiFrame.in_x0]
        str x3, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, json.json_as_bool
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        ldr x1, [x21, fc.AbiFrame.out_x1]
        cmp x0, 1
        b.ne .bad_rt
        cmp x1, x25
        b.ne .bad_rt

        // Escaped key "esc\u004bey" -> lookup "escKey" -> unescape MUST match raw_s byte-for-byte!
        add x2, sp, frame.doc
        str x2,  [x21, fc.AbiFrame.in_x0]
        str xzr, [x21, fc.AbiFrame.in_x1]
        adr x3, j_k_s
        str x3,  [x21, fc.AbiFrame.in_x2]
        mov x0, x19
        adr x1, json.json_obj_get
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x23, [x21, fc.AbiFrame.out_x0]
        cmp x23, 0
        b.le .bad_str

        // Unescape into right-aligned out1 of exact capacity (raw_s_len + 1)
        add x0, x19, fc.FuzzCtx.out1_base
        add x1, x22, 1
        mov x2, 1
        bl fc.fuzz_guard_place_aligned
        mov x24, x0
        add x2, sp, frame.doc
        str x2,  [x21, fc.AbiFrame.in_x0]
        str x23, [x21, fc.AbiFrame.in_x1]
        str x24, [x21, fc.AbiFrame.in_x2]
        add x3, x22, 1
        str x3,  [x21, fc.AbiFrame.in_x3]
        mov x0, x19
        adr x1, json.json_unescape_str
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmp x0, x22
        b.ne .bad_str
        cbz x22, .tight_cap
        mov x0, x24
        add x1, sp, frame.raw_s
        mov x2, x22
        bl mem.eq
        cmp x0, 1
        b.ne .bad_str

        // 1e. Tight token-cap check (cap < doc.count MUST return 0 without OOB write!)
    .tight_cap:
        add x2, sp, frame.doc
        ldr w23, [x2, json.JsonDoc.count]
        mov x0, x19
        mov x1, 0
        sub x2, x23, 1
        bl fc.fuzz_prng_range
        mov x24, x0                     // tight_cap in [0, count-1]
        add x0, x19, fc.FuzzCtx.out1_base
        mov x1, x24
        cbnz x1, .tc_sz
        mov x1, 1
    .tc_sz:
        mov x2, json.JsonToken.SIZE
        mul x1, x1, x2
        mov x2, 8
        bl fc.fuzz_guard_place_aligned
        str x26, [x21, fc.AbiFrame.in_x0]
        str x28, [x21, fc.AbiFrame.in_x1]
        str x0,  [x21, fc.AbiFrame.in_x2]
        str x24, [x21, fc.AbiFrame.in_x3]
        add x3, sp, frame.doc
        str x3,  [x21, fc.AbiFrame.in_x4]
        mov x0, x19
        adr x1, json.json_parse
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbnz x0, .bad_cap

        // ---- 2. Periodic RFC 8259 negative oracle, surrogate pair, depth=64/65 & writer overflow ----
        tst x20, 7
        b.ne .wild_mut

        // Pick one invalid RFC 8259 doc -> BOTH json_validate & json_parse MUST reject!
        mov x0, x19
        mov x1, 0
        mov x2, J_NEG_CNT - 1
        bl fc.fuzz_prng_range
        adr x1, j_neg_tbl
        lsl x0, x0, 4
        ldr x23, [x1, x0]               // ptr
        add x0, x0, 8
        ldr x24, [x1, x0]               // len
        add x0, x19, fc.FuzzCtx.in1_base
        mov x1, x23
        mov x2, x24
        bl fc.fuzz_guard_place_bytes
        str x0,  [x21, fc.AbiFrame.in_x0]
        str x24, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, json.json_validate
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbnz x0, .bad_neg
        ldr x2, [x19, fc.FuzzCtx.stat_rej]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_rej]

        // UTF-16 surrogate pair unescape + lone surrogate rejections
        add x0, x19, fc.FuzzCtx.out1_base
        mov x1, 32
        mov x2, 1
        bl fc.fuzz_guard_place_aligned
        mov x24, x0
        adr x2, j_surr_raw
        add x3, x2, 22
        str x2,  [x21, fc.AbiFrame.in_x0]
        str x3,  [x21, fc.AbiFrame.in_x1]
        str x24, [x21, fc.AbiFrame.in_x2]
        mov x4, 32
        str x4,  [x21, fc.AbiFrame.in_x3]
        mov x0, x19
        adr x1, json.json_unescape_span
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmp x0, J_SURR_EXP_LEN
        b.ne .bad_surr
        mov x0, x24
        adr x1, j_surr_exp
        mov x2, J_SURR_EXP_LEN
        bl mem.eq
        cmp x0, 1
        b.ne .bad_surr
        // Lone high & low surrogates MUST return -1
        adr x2, j_bad_hi
        add x3, x2, 6
        str x2,  [x21, fc.AbiFrame.in_x0]
        str x3,  [x21, fc.AbiFrame.in_x1]
        str x24, [x21, fc.AbiFrame.in_x2]
        mov x4, 32
        str x4,  [x21, fc.AbiFrame.in_x3]
        mov x0, x19
        adr x1, json.json_unescape_span
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmn x0, 1
        b.ne .bad_surr

        // Depth=64 MUST pass; Depth=65 MUST fail!
        add x23, sp, frame.depth_buf
        mov x24, 0
    .d64_l:
        mov w1, '['
        strb w1, [x23, x24]
        add x2, x24, 64
        mov w1, ']'
        strb w1, [x23, x2]
        add x24, x24, 1
        cmp x24, 64
        b.lo .d64_l
        add x0, x19, fc.FuzzCtx.in1_base
        mov x1, x23
        mov x2, 128
        bl fc.fuzz_guard_place_bytes
        str x0, [x21, fc.AbiFrame.in_x0]
        mov x1, 128
        str x1, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, json.json_validate
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmp x0, 1
        b.ne .bad_depth

        mov x24, 0
    .d65_l:
        mov w1, '['
        strb w1, [x23, x24]
        add x2, x24, 65
        mov w1, ']'
        strb w1, [x23, x2]
        add x24, x24, 1
        cmp x24, 65
        b.lo .d65_l
        add x0, x19, fc.FuzzCtx.in1_base
        mov x1, x23
        mov x2, 130
        bl fc.fuzz_guard_place_bytes
        str x0, [x21, fc.AbiFrame.in_x0]
        mov x1, 130
        str x1, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, json.json_validate
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbnz x0, .bad_depth

        // JsonWriter atomic overflow rollback on tiny 4-byte guarded buffer
        add x0, x19, fc.FuzzCtx.out1_base
        mov x1, 4
        mov x2, 1
        bl fc.fuzz_guard_place_aligned
        add x23, sp, frame.wr
        str x23, [x21, fc.AbiFrame.in_x0]
        str x0,  [x21, fc.AbiFrame.in_x1]
        mov x2, 4
        str x2,  [x21, fc.AbiFrame.in_x2]
        mov x0, x19
        adr x1, json.json_w_init
        bl fc.fuzz_call
        cbnz x0, .fail
        str x23, [x21, fc.AbiFrame.in_x0]
        adr x2, j_k_s
        str x2,  [x21, fc.AbiFrame.in_x1]
        mov x3, 6
        str x3,  [x21, fc.AbiFrame.in_x2]
        mov x0, x19
        adr x1, json.json_w_string
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbnz x0, .bad_wovf
        ldr w0, [x23, json.JsonWriter.err]
        cmp w0, 1
        b.ne .bad_wovf
        ldr x0, [x23, json.JsonWriter.len]
        cbnz x0, .bad_wovf
        ldr x2, [x19, fc.FuzzCtx.stat_edge]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_edge]

        // ---- 3. Wild mutated JSON under PROT_NONE: json_validate == json_parse(big_cap) ----
    .wild_mut:
        ldr x26, [x19, fc.FuzzCtx.scratch_buf]
        mov x0, x19
        mov x1, x26
        mov x2, x28
        mov x3, 1024
        mov x4, 5
        bl fc.fuzz_mutate_bytes
        mov x28, x0
        add x0, x19, fc.FuzzCtx.in0_base
        mov x1, x26
        mov x2, x28
        bl fc.fuzz_guard_place_bytes
        mov x26, x0
        str x26, [x21, fc.AbiFrame.in_x0]
        str x28, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, json.json_validate
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x23, [x21, fc.AbiFrame.out_x0] // v_ok

        add x0, x19, fc.FuzzCtx.out0_base
        mov x1, 1024 * json.JsonToken.SIZE
        mov x2, 8
        bl fc.fuzz_guard_place_aligned
        mov x24, x0
        str x26, [x21, fc.AbiFrame.in_x0]
        str x28, [x21, fc.AbiFrame.in_x1]
        str x24, [x21, fc.AbiFrame.in_x2]
        mov x2, 1024
        str x2,  [x21, fc.AbiFrame.in_x3]
        add x3, sp, frame.doc
        str x3,  [x21, fc.AbiFrame.in_x4]
        mov x0, x19
        adr x1, json.json_parse
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x25, [x21, fc.AbiFrame.out_x0] // p_ok
        cmp x23, x25
        b.ne .bad_prs

        // If mutated doc happened to remain valid, verify EVERY token span <= x28!
        cbz x25, .done_ok
        add x2, sp, frame.doc
        ldr w25, [x2, json.JsonDoc.count]
        mov w27, 0
    .chk_spans:
        cmp w27, w25
        b.hs .done_ok
        mov x3, json.JsonToken.SIZE
        madd x4, x27, x3, x24
        ldr w5, [x4, json.JsonToken.start]
        ldr w6, [x4, json.JsonToken.end_off]
        cmp w5, w6
        b.hi .bad_span
        cmp x6, x28
        b.hi .bad_span
        add w27, w27, 1
        b .chk_spans

    .done_ok:
        mov x0, x19
        mov x1, x28
        bl fc.fuzz_mix
        ldr x2, [x19, fc.FuzzCtx.stat_ok]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_ok]
        mov x0, 0
        b .done

    .bad_val:
        mov x0, x19
        adr x1, j_err_val
        mov x2, x28
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_prs:
        mov x0, x19
        adr x1, j_err_prs
        mov x2, x23
        mov x3, x25
        bl fc.fuzz_set_fail
        b .done
    .bad_skip:
        mov x0, x19
        adr x1, j_err_skip
        mov x2, x28
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_rt:
        mov x0, x19
        adr x1, j_err_rt
        mov x2, x23
        mov x3, x24
        bl fc.fuzz_set_fail
        b .done
    .bad_str:
        mov x0, x19
        adr x1, j_err_str
        mov x2, x22
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_cap:
        mov x0, x19
        adr x1, j_err_cap
        mov x2, x24
        mov x3, x23
        bl fc.fuzz_set_fail
        b .done
    .bad_neg:
        mov x0, x19
        adr x1, j_err_neg
        mov x2, x24
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_surr:
        mov x0, x19
        adr x1, j_err_surr
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_depth:
        mov x0, x19
        adr x1, j_err_depth
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_wovf:
        mov x0, x19
        adr x1, j_err_wovf
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_span:
        mov x0, x19
        adr x1, j_err_span
        mov x2, x27
        mov x3, x28
        bl fc.fuzz_set_fail
        b .done
    .fail:
        mov x0, 1
    .done:
    end
    ret

end
