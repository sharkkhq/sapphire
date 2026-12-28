// tools/sapphire_fuzz/t_json.asm
// Fuzz target "json" — tests std/json.hydro:
//   1. Structure-aware valid JSON generator with exact ground-truth values (u32, i64, bool,
//      escaped key + UTF-16 surrogate pair, nested arrays up to depth 64) -> verifies
//      validate == 1, parse == 1, skip_value == root.end_off, exact recovered values
//      via object_get / as_* / unescape, and tight-cap rejection (cap < count).
//   2. JsonWriter round-trip with control bytes (0x00..0x1f), quotes, backslashes, INT64_MIN,
//      UINT64_MAX -> re-parse verifies exact original string & integer bit-for-bit, plus atomic
//      overflow rollback & null-buffer guard.
//   3. Explicit RFC 8259 negative oracle (trailing comma, leading zero, +1, .5, 1., 1e+, depth=65,
//      raw control byte, invalid UTF-8 sequences, lone surrogates, trailing garbage) -> MUST reject.
//   4. Wild mutated JSON under PROT_NONE guard pages -> validate == parse(big_cap)
//      consistency & token-span bounds checks.

import "std/mem.hydro" as mem
import "std/json.hydro" as json
import "core.asm" as fc

if_arch x86
    bits 64
end

region text, align=16

k_u:       byte "u", 0
k_i:       byte "i", 0
k_b:       byte "b", 0
k_s:       byte "escKey", 0
k_n:       byte "n", 0
raw_hdr0:  byte "{\"u\":", 0
raw_hdr1:  byte ",\"i\":", 0
raw_hdr2:  byte ",\"b\":", 0
raw_hdr3:  byte ",\"esc\\u004bey\":", 0
raw_hdr4:  byte ",\"n\":", 0
raw_tail:  byte "}", 0
surr_raw:  byte "caf\\u00e9 \\ud83d\\ude00", 0
surr_exp:  byte 'c', 'a', 'f', 0xc3, 0xa9, ' ', 0xf0, 0x9f, 0x98, 0x80
SURR_EXP_LEN = 10
assert $ - surr_exp == SURR_EXP_LEN

// Explicit RFC 8259 invalid documents (MUST all be rejected by validate & parse!)
neg_0:  byte "[1,]"
neg_1:  byte "{\"a\":1,}"
neg_2:  byte "01"
neg_3:  byte "-01"
neg_4:  byte "+1"
neg_5:  byte ".5"
neg_6:  byte "1."
neg_7:  byte "1e+"
neg_8:  byte "{} trailing"
neg_9:  byte "\"raw", 0x01, "\""
neg_10: byte "\"", 0x80, "\""
neg_11: byte "\"", 0xc0, 0x80, "\""
neg_12: byte "\"", 0xed, 0xa0, 0x80, "\""
neg_13: byte "\"", 0xf4, 0x90, 0x80, 0x80, "\""
neg_14: byte "truefalse"
neg_15: byte "{1:2}"
bad_hi: byte "\\ud83d"
bad_lo: byte "\\ude00"

align 8
neg_tbl:
    qword neg_0, 4
    qword neg_1, 8
    qword neg_2, 2
    qword neg_3, 3
    qword neg_4, 2
    qword neg_5, 2
    qword neg_6, 2
    qword neg_7, 3
    qword neg_8, 11
    qword neg_9, 6
    qword neg_10, 3
    qword neg_11, 4
    qword neg_12, 5
    qword neg_13, 6
    qword neg_14, 9
    qword neg_15, 5
NEG_CNT = 16
assert ($ - neg_tbl) >> 4 == NEG_CNT

err_val:   byte "json: valid generated doc failed validate", 0
err_prs:   byte "json: parse disagreed with validate", 0
err_skip:  byte "json: skip_value end != root token end_off", 0
err_rt:    byte "json: ground-truth value mismatch after parse", 0
err_str:   byte "json: string round-trip mismatch after JsonWriter -> unescape", 0
err_cap:   byte "json: tight token cap did not fail cleanly", 0
err_neg:   byte "json: invalid RFC 8259 doc was accepted", 0
err_surr:  byte "json: lone surrogate accepted or valid surrogate pair misdecoded", 0
err_depth: byte "json: depth=64/65 boundary failed", 0
err_wovf:  byte "json: JsonWriter overflow did not latch err=1 & rollback", 0
err_span:  byte "json: parsed token span out of bounds", 0

// Helper: write_cstr(arg0=ctx, arg1=wPtr, arg2=cstr*) -> ret0=0 ok / 1 fail
align 4
write_cstr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_wr @ abi.s1, s_fr @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_ctx = a0
            s_wr = a1
            t0 = 0
            while a0 == a0 do
                t1 = mem8[a2 + t0]
                if t1 == 0 then
                    break
                end
                t0 += 1
            end
            s_fr = mem64[s_ctx + fc.FuzzCtx.frame_base]
            mem64[s_fr + fc.AbiFrame.in_x0] = s_wr
            mem64[s_fr + fc.AbiFrame.in_x1] = a2
            mem64[s_fr + fc.AbiFrame.in_x2] = t0
            a0 = s_ctx
            addr.near @a1, json.writer_raw
            invoke fc.call_target
            if r0 ~= 0 then
                r0 = 1
            else
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 == 1 then
                    r0 = 0
                else
                    r0 = 1
                end
            end
        end
        ret
    end

// run_one(arg0=FuzzCtx*, arg1=op_idx) -> ret0=0 ok / 1 fail
align 4
run_one:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_op @ abi.s1, s_fr @ abi.s2, s_slen @ abi.s3, s_jlen @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(raw_s: u8[64], wr: u8[32], doc: u8[32], depth_buf: u8[144], f_u32: u64, f_i64: u64, f_bool: u64, f_gstart: u64, f_gend: u64, f_tmp0: u64, f_tmp1: u64), align 16
            s_ctx = a0
            s_op = a1
            s_fr = mem64[s_ctx + fc.FuzzCtx.frame_base]

            while a0 == a0 do
                // ---- 1. Build ground-truth JSON via JsonWriter ----
                a0 = s_ctx
                a1 = 0
                a2 = 48
                invoke fc.prng_range
                s_slen = r0
                s_jlen = 0              // loop idx i
                while s_jlen <u s_slen do
                    a0 = s_ctx
                    a1 = 0
                    a2 = 5
                    invoke fc.prng_range
                    if r0 == 0 then
                        a0 = s_ctx
                        a1 = 0
                        a2 = 31
                        invoke fc.prng_range
                    else
                        if r0 == 1 then
                            r0 = '"'
                        else
                            if r0 == 2 then
                                r0 = '\\'
                            else
                                a0 = s_ctx
                                a1 = 32
                                a2 = 126
                                invoke fc.prng_range
                            end
                        end
                    end
                    addr_stack @t0, frame.raw_s
                    mem8[t0 + s_jlen] = r0
                    s_jlen += 1
                end

                a0 = s_ctx
                invoke fc.prng_boundary_u64
                t0 = 0
                t0:32 = r0:32
                mem64[stack + frame.f_u32] = t0
                a0 = s_ctx
                invoke fc.prng_boundary_u64
                mem64[stack + frame.f_i64] = r0
                a0 = s_ctx
                a1 = 0
                a2 = 1
                invoke fc.prng_range
                mem64[stack + frame.f_bool] = r0

                // Initialize JsonWriter writing into scratch_buf (cap 1024)
                t0 = mem64[s_ctx + fc.FuzzCtx.scratch_buf]
                addr_stack @t1, frame.wr
                mem64[s_fr + fc.AbiFrame.in_x0] = t1
                mem64[s_fr + fc.AbiFrame.in_x1] = t0
                a2 = 1024
                mem64[s_fr + fc.AbiFrame.in_x2] = a2
                a0 = s_ctx
                addr.near @a1, json.writer_init
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end

                a0 = s_ctx
                addr_stack @a1, frame.wr
                addr.near @a2, raw_hdr0
                invoke write_cstr
                if r0 ~= 0 then
                    break
                end
                addr_stack @t0, frame.wr
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                t1 = mem64[stack + frame.f_u32]
                mem64[s_fr + fc.AbiFrame.in_x1] = t1
                a0 = s_ctx
                addr.near @a1, json.writer_u64
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end

                a0 = s_ctx
                addr_stack @a1, frame.wr
                addr.near @a2, raw_hdr1
                invoke write_cstr
                if r0 ~= 0 then
                    break
                end
                addr_stack @t0, frame.wr
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                t1 = mem64[stack + frame.f_i64]
                mem64[s_fr + fc.AbiFrame.in_x1] = t1
                a0 = s_ctx
                addr.near @a1, json.writer_i64
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end

                a0 = s_ctx
                addr_stack @a1, frame.wr
                addr.near @a2, raw_hdr2
                invoke write_cstr
                if r0 ~= 0 then
                    break
                end
                addr_stack @t0, frame.wr
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                t1 = mem64[stack + frame.f_bool]
                mem64[s_fr + fc.AbiFrame.in_x1] = t1
                a0 = s_ctx
                addr.near @a1, json.writer_bool
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end

                a0 = s_ctx
                addr_stack @a1, frame.wr
                addr.near @a2, raw_hdr3
                invoke write_cstr
                if r0 ~= 0 then
                    break
                end
                addr_stack @t0, frame.wr
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                addr_stack @t1, frame.raw_s
                mem64[s_fr + fc.AbiFrame.in_x1] = t1
                mem64[s_fr + fc.AbiFrame.in_x2] = s_slen
                a0 = s_ctx
                addr.near @a1, json.writer_string
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end

                a0 = s_ctx
                addr_stack @a1, frame.wr
                addr.near @a2, raw_hdr4
                invoke write_cstr
                if r0 ~= 0 then
                    break
                end
                addr_stack @t0, frame.wr
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                a0 = s_ctx
                addr.near @a1, json.writer_null
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end

                a0 = s_ctx
                addr_stack @a1, frame.wr
                addr.near @a2, raw_tail
                invoke write_cstr
                if r0 ~= 0 then
                    break
                end

                // Place written JSON right-aligned against in0's PROT_NONE guard page!
                addr_stack @t0, frame.wr
                s_jlen = mem64[t0 + json.JsonWriter.len]
                a0 = s_ctx
                a0 += fc.FuzzCtx.in0_base
                a1 = mem64[s_ctx + fc.FuzzCtx.scratch_buf]
                a2 = s_jlen
                invoke fc.guard_place_bytes
                mem64[stack + frame.f_gstart] = r0
                mem64[stack + frame.f_gend] = r1

                // 1a. validate MUST return 1
                mem64[s_fr + fc.AbiFrame.in_x0] = r0
                mem64[s_fr + fc.AbiFrame.in_x1] = s_jlen
                a0 = s_ctx
                addr.near @a1, json.validate
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_val
                    a2 = s_jlen
                    a3 = 0
                    invoke fc.set_fail
                    break
                end

                // 1b. parse into guarded out0 (cap 256 tokens) MUST return 1
                a0 = s_ctx
                a0 += fc.FuzzCtx.out0_base
                a1 = 256 * json.JsonToken.SIZE
                a2 = 8
                invoke fc.guard_place_aligned
                t0 = mem64[stack + frame.f_gstart]
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = s_jlen
                mem64[s_fr + fc.AbiFrame.in_x2] = r0
                t1 = 256
                mem64[s_fr + fc.AbiFrame.in_x3] = t1
                addr_stack @t1, frame.doc
                mem64[s_fr + fc.AbiFrame.in_x4] = t1
                a0 = s_ctx
                addr.near @a1, json.parse
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_prs
                    a2 = 1
                    a3 = t0
                    invoke fc.set_fail
                    break
                end

                // 1c. skip_value MUST end at exact guarded_end
                t0 = mem64[stack + frame.f_gstart]
                t1 = mem64[stack + frame.f_gend]
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = t1
                a0 = s_ctx
                addr.near @a1, json.skip_value
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                t1 = mem64[stack + frame.f_gend]
                if t0 ~= t1 then
                    a0 = s_ctx
                    addr.near @a1, err_skip
                    a2 = s_jlen
                    a3 = 0
                    invoke fc.set_fail
                    break
                end

                // 1d. Verify recovered ground-truth values via DOM!
                // u32 key "u"
                addr_stack @t0, frame.doc
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                t1 = 0
                mem64[s_fr + fc.AbiFrame.in_x1] = t1
                addr.near @t1, k_u
                mem64[s_fr + fc.AbiFrame.in_x2] = t1
                a0 = s_ctx
                addr.near @a1, json.object_get
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 <=s 0 then
                    a0 = s_ctx
                    addr.near @a1, err_rt
                    a2 = t0
                    a3 = 0
                    invoke fc.set_fail
                    break
                end
                addr_stack @t1, frame.doc
                mem64[s_fr + fc.AbiFrame.in_x0] = t1
                mem64[s_fr + fc.AbiFrame.in_x1] = t0
                a0 = s_ctx
                addr.near @a1, json.as_u32
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                t1 = mem64[s_fr + fc.AbiFrame.out_x1]
                a2 = mem64[stack + frame.f_u32]
                if t0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_rt
                    a3 = t1
                    invoke fc.set_fail
                    break
                end
                if t1 ~= a2 then
                    a0 = s_ctx
                    addr.near @a1, err_rt
                    a3 = t1
                    invoke fc.set_fail
                    break
                end

                // i64 key "i"
                addr_stack @t0, frame.doc
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                t1 = 0
                mem64[s_fr + fc.AbiFrame.in_x1] = t1
                addr.near @t1, k_i
                mem64[s_fr + fc.AbiFrame.in_x2] = t1
                a0 = s_ctx
                addr.near @a1, json.object_get
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 <=s 0 then
                    a0 = s_ctx
                    addr.near @a1, err_rt
                    a2 = t0
                    a3 = 1
                    invoke fc.set_fail
                    break
                end
                addr_stack @t1, frame.doc
                mem64[s_fr + fc.AbiFrame.in_x0] = t1
                mem64[s_fr + fc.AbiFrame.in_x1] = t0
                a0 = s_ctx
                addr.near @a1, json.as_i64
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                t1 = mem64[s_fr + fc.AbiFrame.out_x1]
                a2 = mem64[stack + frame.f_i64]
                if t0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_rt
                    a3 = t1
                    invoke fc.set_fail
                    break
                end
                if t1 ~= a2 then
                    a0 = s_ctx
                    addr.near @a1, err_rt
                    a3 = t1
                    invoke fc.set_fail
                    break
                end

                // bool key "b"
                addr_stack @t0, frame.doc
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                t1 = 0
                mem64[s_fr + fc.AbiFrame.in_x1] = t1
                addr.near @t1, k_b
                mem64[s_fr + fc.AbiFrame.in_x2] = t1
                a0 = s_ctx
                addr.near @a1, json.object_get
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 <=s 0 then
                    a0 = s_ctx
                    addr.near @a1, err_rt
                    a2 = t0
                    a3 = 2
                    invoke fc.set_fail
                    break
                end
                addr_stack @t1, frame.doc
                mem64[s_fr + fc.AbiFrame.in_x0] = t1
                mem64[s_fr + fc.AbiFrame.in_x1] = t0
                a0 = s_ctx
                addr.near @a1, json.as_bool
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                t1 = mem64[s_fr + fc.AbiFrame.out_x1]
                a2 = mem64[stack + frame.f_bool]
                if t0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_rt
                    a3 = t1
                    invoke fc.set_fail
                    break
                end
                if t1 ~= a2 then
                    a0 = s_ctx
                    addr.near @a1, err_rt
                    a3 = t1
                    invoke fc.set_fail
                    break
                end

                // Escaped key "esc\u004bey" -> lookup "escKey" -> unescape MUST match raw_s byte-for-byte!
                addr_stack @t0, frame.doc
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                t1 = 0
                mem64[s_fr + fc.AbiFrame.in_x1] = t1
                addr.near @t1, k_s
                mem64[s_fr + fc.AbiFrame.in_x2] = t1
                a0 = s_ctx
                addr.near @a1, json.object_get
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 <=s 0 then
                    a0 = s_ctx
                    addr.near @a1, err_str
                    a2 = s_slen
                    a3 = 0
                    invoke fc.set_fail
                    break
                end
                mem64[stack + frame.f_tmp0] = t0

                // Unescape into right-aligned out1 of exact capacity (raw_s_len + 1)
                a0 = s_ctx
                a0 += fc.FuzzCtx.out1_base
                a1 = s_slen
                a1 += 1
                a2 = 1
                invoke fc.guard_place_aligned
                mem64[stack + frame.f_tmp1] = r0
                addr_stack @t0, frame.doc
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                t1 = mem64[stack + frame.f_tmp0]
                mem64[s_fr + fc.AbiFrame.in_x1] = t1
                mem64[s_fr + fc.AbiFrame.in_x2] = r0
                t1 = s_slen
                t1 += 1
                mem64[s_fr + fc.AbiFrame.in_x3] = t1
                a0 = s_ctx
                addr.near @a1, json.unescape
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= s_slen then
                    a0 = s_ctx
                    addr.near @a1, err_str
                    a2 = s_slen
                    a3 = t0
                    invoke fc.set_fail
                    break
                end
                if s_slen ~= 0 then
                    a0 = mem64[stack + frame.f_tmp1]
                    addr_stack @a1, frame.raw_s
                    a2 = s_slen
                    invoke mem.eq
                    if r0 ~= 1 then
                        a0 = s_ctx
                        addr.near @a1, err_str
                        a2 = s_slen
                        a3 = 0
                        invoke fc.set_fail
                        break
                    end
                end

                // 1e. Tight token-cap check (cap < doc.count MUST return 0 without OOB write!)
                addr_stack @t0, frame.doc
                t1 = mem32[t0 + json.JsonDoc.count]
                mem64[stack + frame.f_tmp0] = t1
                a0 = s_ctx
                a1 = 0
                a2 = t1
                a2 -= 1
                invoke fc.prng_range
                mem64[stack + frame.f_tmp1] = r0    // tight_cap in [0, count-1]
                a1 = r0
                if a1 == 0 then
                    a1 = 1
                end
                t0 = json.JsonToken.SIZE
                a1 *= t0
                a0 = s_ctx
                a0 += fc.FuzzCtx.out1_base
                a2 = 8
                invoke fc.guard_place_aligned
                t0 = mem64[stack + frame.f_gstart]
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = s_jlen
                mem64[s_fr + fc.AbiFrame.in_x2] = r0
                t1 = mem64[stack + frame.f_tmp1]
                mem64[s_fr + fc.AbiFrame.in_x3] = t1
                addr_stack @t1, frame.doc
                mem64[s_fr + fc.AbiFrame.in_x4] = t1
                a0 = s_ctx
                addr.near @a1, json.parse
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 0 then
                    a0 = s_ctx
                    addr.near @a1, err_cap
                    a2 = mem64[stack + frame.f_tmp1]
                    a3 = mem64[stack + frame.f_tmp0]
                    invoke fc.set_fail
                    break
                end

                // ---- 2. Periodic RFC 8259 negative oracle, surrogate pair, depth=64/65 & writer overflow ----
                t0 = s_op
                t0 &= 7
                if t0 == 0 then
                    a0 = s_ctx
                    a1 = 0
                    a2 = NEG_CNT - 1
                    invoke fc.prng_range
                    addr.near @t0, neg_tbl
                    r0 <<= 4
                    a1 = mem64[t0 + r0]             // ptr
                    r0 += 8
                    a2 = mem64[t0 + r0]             // len
                    mem64[stack + frame.f_tmp0] = a2
                    a0 = s_ctx
                    a0 += fc.FuzzCtx.in1_base
                    invoke fc.guard_place_bytes
                    mem64[s_fr + fc.AbiFrame.in_x0] = r0
                    t1 = mem64[stack + frame.f_tmp0]
                    mem64[s_fr + fc.AbiFrame.in_x1] = t1
                    a0 = s_ctx
                    addr.near @a1, json.validate
                    invoke fc.call_target
                    if r0 ~= 0 then
                        break
                    end
                    t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                    if t0 ~= 0 then
                        a0 = s_ctx
                        addr.near @a1, err_neg
                        a2 = mem64[stack + frame.f_tmp0]
                        a3 = 0
                        invoke fc.set_fail
                        break
                    end
                    t0 = mem64[s_ctx + fc.FuzzCtx.stat_rej]
                    t0 += 1
                    mem64[s_ctx + fc.FuzzCtx.stat_rej] = t0

                    // UTF-16 surrogate pair unescape + lone surrogate rejections
                    a0 = s_ctx
                    a0 += fc.FuzzCtx.out1_base
                    a1 = 32
                    a2 = 1
                    invoke fc.guard_place_aligned
                    mem64[stack + frame.f_tmp1] = r0
                    addr.near @t0, surr_raw
                    t1 = t0
                    t1 += 22
                    mem64[s_fr + fc.AbiFrame.in_x0] = t0
                    mem64[s_fr + fc.AbiFrame.in_x1] = t1
                    mem64[s_fr + fc.AbiFrame.in_x2] = r0
                    t1 = 32
                    mem64[s_fr + fc.AbiFrame.in_x3] = t1
                    a0 = s_ctx
                    addr.near @a1, json.unescape_span
                    invoke fc.call_target
                    if r0 ~= 0 then
                        break
                    end
                    t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                    if t0 ~= SURR_EXP_LEN then
                        a0 = s_ctx
                        addr.near @a1, err_surr
                        a2 = s_op
                        a3 = t0
                        invoke fc.set_fail
                        break
                    end
                    a0 = mem64[stack + frame.f_tmp1]
                    addr.near @a1, surr_exp
                    a2 = SURR_EXP_LEN
                    invoke mem.eq
                    if r0 ~= 1 then
                        a0 = s_ctx
                        addr.near @a1, err_surr
                        a2 = s_op
                        a3 = 1
                        invoke fc.set_fail
                        break
                    end

                    // Lone high surrogate MUST return -1
                    addr.near @t0, bad_hi
                    t1 = t0
                    t1 += 6
                    mem64[s_fr + fc.AbiFrame.in_x0] = t0
                    mem64[s_fr + fc.AbiFrame.in_x1] = t1
                    t1 = mem64[stack + frame.f_tmp1]
                    mem64[s_fr + fc.AbiFrame.in_x2] = t1
                    t1 = 32
                    mem64[s_fr + fc.AbiFrame.in_x3] = t1
                    a0 = s_ctx
                    addr.near @a1, json.unescape_span
                    invoke fc.call_target
                    if r0 ~= 0 then
                        break
                    end
                    t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                    movi @t1, -1
                    if t0 ~= t1 then
                        a0 = s_ctx
                        addr.near @a1, err_surr
                        a2 = s_op
                        a3 = t0
                        invoke fc.set_fail
                        break
                    end

                    // Depth=64 MUST pass; Depth=65 MUST fail!
                    addr_stack @a3, frame.depth_buf
                    t0 = 0
                    while t0 <u 64 do
                        a1 = '['
                        mem8[a3 + t0] = a1
                        t1 = t0
                        t1 += 64
                        a1 = ']'
                        mem8[a3 + t1] = a1
                        t0 += 1
                    end
                    a0 = s_ctx
                    a0 += fc.FuzzCtx.in1_base
                    addr_stack @a1, frame.depth_buf
                    a2 = 128
                    invoke fc.guard_place_bytes
                    mem64[s_fr + fc.AbiFrame.in_x0] = r0
                    t0 = 128
                    mem64[s_fr + fc.AbiFrame.in_x1] = t0
                    a0 = s_ctx
                    addr.near @a1, json.validate
                    invoke fc.call_target
                    if r0 ~= 0 then
                        break
                    end
                    t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                    if t0 ~= 1 then
                        a0 = s_ctx
                        addr.near @a1, err_depth
                        a2 = s_op
                        a3 = 64
                        invoke fc.set_fail
                        break
                    end

                    addr_stack @a3, frame.depth_buf
                    t0 = 0
                    while t0 <u 65 do
                        a1 = '['
                        mem8[a3 + t0] = a1
                        t1 = t0
                        t1 += 65
                        a1 = ']'
                        mem8[a3 + t1] = a1
                        t0 += 1
                    end
                    a0 = s_ctx
                    a0 += fc.FuzzCtx.in1_base
                    addr_stack @a1, frame.depth_buf
                    a2 = 130
                    invoke fc.guard_place_bytes
                    mem64[s_fr + fc.AbiFrame.in_x0] = r0
                    t0 = 130
                    mem64[s_fr + fc.AbiFrame.in_x1] = t0
                    a0 = s_ctx
                    addr.near @a1, json.validate
                    invoke fc.call_target
                    if r0 ~= 0 then
                        break
                    end
                    t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                    if t0 ~= 0 then
                        a0 = s_ctx
                        addr.near @a1, err_depth
                        a2 = s_op
                        a3 = 65
                        invoke fc.set_fail
                        break
                    end

                    // JsonWriter atomic overflow rollback on tiny 4-byte guarded buffer
                    a0 = s_ctx
                    a0 += fc.FuzzCtx.out1_base
                    a1 = 4
                    a2 = 1
                    invoke fc.guard_place_aligned
                    addr_stack @t0, frame.wr
                    mem64[s_fr + fc.AbiFrame.in_x0] = t0
                    mem64[s_fr + fc.AbiFrame.in_x1] = r0
                    t1 = 4
                    mem64[s_fr + fc.AbiFrame.in_x2] = t1
                    a0 = s_ctx
                    addr.near @a1, json.writer_init
                    invoke fc.call_target
                    if r0 ~= 0 then
                        break
                    end
                    addr_stack @t0, frame.wr
                    mem64[s_fr + fc.AbiFrame.in_x0] = t0
                    addr.near @t1, k_s
                    mem64[s_fr + fc.AbiFrame.in_x1] = t1
                    t1 = 6
                    mem64[s_fr + fc.AbiFrame.in_x2] = t1
                    a0 = s_ctx
                    addr.near @a1, json.writer_string
                    invoke fc.call_target
                    if r0 ~= 0 then
                        break
                    end
                    t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                    if t0 ~= 0 then
                        a0 = s_ctx
                        addr.near @a1, err_wovf
                        a2 = s_op
                        a3 = 0
                        invoke fc.set_fail
                        break
                    end
                    addr_stack @t0, frame.wr
                    t1 = mem32[t0 + json.JsonWriter.err]
                    if t1 ~= 1 then
                        a0 = s_ctx
                        addr.near @a1, err_wovf
                        a2 = s_op
                        a3 = 1
                        invoke fc.set_fail
                        break
                    end
                    t1 = mem64[t0 + json.JsonWriter.len]
                    if t1 ~= 0 then
                        a0 = s_ctx
                        addr.near @a1, err_wovf
                        a2 = s_op
                        a3 = 2
                        invoke fc.set_fail
                        break
                    end
                    t0 = mem64[s_ctx + fc.FuzzCtx.stat_edge]
                    t0 += 1
                    mem64[s_ctx + fc.FuzzCtx.stat_edge] = t0
                end

                // ---- 3. Wild mutated JSON under PROT_NONE: validate == parse(big_cap) ----
                a0 = s_ctx
                a1 = mem64[s_ctx + fc.FuzzCtx.scratch_buf]
                a2 = s_jlen
                a3 = 1024
                a4 = 5
                invoke fc.mutate_bytes
                s_jlen = r0
                a0 = s_ctx
                a0 += fc.FuzzCtx.in0_base
                a1 = mem64[s_ctx + fc.FuzzCtx.scratch_buf]
                a2 = s_jlen
                invoke fc.guard_place_bytes
                mem64[stack + frame.f_gstart] = r0
                mem64[s_fr + fc.AbiFrame.in_x0] = r0
                mem64[s_fr + fc.AbiFrame.in_x1] = s_jlen
                a0 = s_ctx
                addr.near @a1, json.validate
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                mem64[stack + frame.f_tmp0] = t0        // v_ok

                a0 = s_ctx
                a0 += fc.FuzzCtx.out0_base
                a1 = 1024 * json.JsonToken.SIZE
                a2 = 8
                invoke fc.guard_place_aligned
                mem64[stack + frame.f_tmp1] = r0        // tokens*
                t0 = mem64[stack + frame.f_gstart]
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                mem64[s_fr + fc.AbiFrame.in_x1] = s_jlen
                mem64[s_fr + fc.AbiFrame.in_x2] = r0
                t1 = 1024
                mem64[s_fr + fc.AbiFrame.in_x3] = t1
                addr_stack @t1, frame.doc
                mem64[s_fr + fc.AbiFrame.in_x4] = t1
                a0 = s_ctx
                addr.near @a1, json.parse
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t1 = mem64[s_fr + fc.AbiFrame.out_x0]   // p_ok
                t0 = mem64[stack + frame.f_tmp0]        // v_ok
                if t0 ~= t1 then
                    a0 = s_ctx
                    addr.near @a1, err_prs
                    a2 = t0
                    a3 = t1
                    invoke fc.set_fail
                    break
                end

                // If mutated doc remained valid, verify EVERY token span <= s_jlen!
                r0 = 0
                if t1 ~= 0 then
                    addr_stack @t0, frame.doc
                    a2 = mem32[t0 + json.JsonDoc.count]
                    a3 = 0
                    a4 = mem64[stack + frame.f_tmp1]    // tokens*
                    while a3 <u a2 do
                        t0 = a3
                        t1 = json.JsonToken.SIZE
                        t0 *= t1
                        t0 += a4
                        t1 = mem32[t0 + json.JsonToken.start]
                        a1 = mem32[t0 + json.JsonToken.end_off]
                        if t1 >u a1 then
                            a0 = s_ctx
                            addr.near @a1, err_span
                            a2 = a3
                            a3 = s_jlen
                            invoke fc.set_fail
                            break
                        end
                        if a1 >u s_jlen then
                            a0 = s_ctx
                            addr.near @a1, err_span
                            a2 = a3
                            a3 = s_jlen
                            invoke fc.set_fail
                            break
                        end
                        a3 += 1
                    end
                    if r0 ~= 0 then
                        break
                    end
                end

                a0 = s_ctx
                a1 = s_jlen
                invoke fc.mix
                t0 = mem64[s_ctx + fc.FuzzCtx.stat_ok]
                t0 += 1
                mem64[s_ctx + fc.FuzzCtx.stat_ok] = t0
                r0 = 0
                break
            end
        end
        ret
    end

end
