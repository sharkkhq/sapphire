// std/tui/vt.asm — Layer 1: Freestanding Dual-Arch Streaming VT500 / xterm-256color / Truecolor Parser
// Dependencies: none (100% freestanding, zero OS, zero heap, 0 bytes emitted on import)
// Portable dual-arch (`aapcs64`, `sysv_x64`), Paul Williams VT500 state machine + RFC 3629 UTF-8.
// Regions: text (0 bytes emitted on import)
//
// Streaming pull API:
//   while len > 0:
//       n = vt_next(p, data, len, ev)
//       data += n; len -= n
//       if ev.kind == VT_EV_NONE: break    // chunk fully consumed
//       dispatch(ev)
//
// Invariants:
//   - 100% chunk-boundary invariant: feeding 1 byte at a time emits the exact same sequence
//     of VtEvent structs (and identical final VtParser state) as feeding bulk buffers.
//   - `vt_next` may return consumed == 0 with ev.kind == VT_EV_PRINT (U+FFFD) when an
//     incomplete UTF-8 sequence in GROUND is interrupted by a non-continuation byte; the
//     next call is guaranteed to consume that byte.
//   - Never returns (consumed == 0 && ev.kind == VT_EV_NONE) when len > 0.
//   - UTF-8 mode by default: bytes 0x80..0xFF in GROUND decode as RFC 3629 UTF-8 (never 8-bit C1).

if_arch x86
    bits 64
end

// ---- Parser State Constants ----

VT_ST_GROUND     = 0
VT_ST_ESCAPE     = 1
VT_ST_ESC_INTER  = 2
VT_ST_CSI_ENTRY  = 3
VT_ST_CSI_PARAM  = 4
VT_ST_CSI_INTER  = 5
VT_ST_CSI_IGNORE = 6
VT_ST_OSC_STRING = 7
VT_ST_OSC_ESC    = 8
VT_ST_STR_IGNORE = 9
VT_ST_STR_ESC    = 10

// ---- Event Kind Constants ----

VT_EV_NONE       = 0
VT_EV_PRINT      = 1        // cp_or_len = Unicode scalar value
VT_EV_EXECUTE    = 2        // final_byte = C0 control byte
VT_EV_ESC        = 3        // inter, inter_cnt, final_byte
VT_EV_CSI        = 4        // priv, inter, inter_cnt, final_byte, nparams, params[], sub_mask, omit_mask
VT_EV_OSC        = 5        // osc_ptr = &p.osc_buf[0], cp_or_len = osc_len, flags & VT_FLAG_OSC_TRUNC

// ---- Event Flag Bits ----

VT_FLAG_OSC_TRUNC = 1
VT_FLAG_PARAM_OVF = 2
VT_FLAG_INTER_OVF = 4

// ---- Limits ----

VT_MAX_PARAMS    = 16
VT_OSC_CAP       = 256

// ---- SGR Op Kinds (vt_sgr_next) ----

VT_SGR_NONE      = 0
VT_SGR_ATTR      = 1        // code = standard SGR code (0..107)
VT_SGR_FG_256    = 2        // val = palette index (0..255)
VT_SGR_BG_256    = 3        // val = palette index (0..255)
VT_SGR_UL_256    = 4        // val = palette index (0..255)
VT_SGR_FG_RGB    = 5        // val = 0x00RRGGBB
VT_SGR_BG_RGB    = 6        // val = 0x00RRGGBB
VT_SGR_UL_RGB    = 7        // val = 0x00RRGGBB
VT_SGR_UL_STYLE  = 8        // val = underline style (0=off, 1=single, 2=double, 3=curly, 4=dotted, 5=dashed)
VT_SGR_SKIP      = 9        // unrecognized/malformed color sequence cleanly skipped

struct VtSgrOp, layout=c
    kind: u32               // +0  VT_SGR_*
    code: u32               // +4  raw SGR major parameter code
    val:  u32               // +8  256-color index, 0x00RRGGBB, or underline style
    _pad: u32               // +12
end

assert VtSgrOp.SIZE  == 16
assert VtSgrOp.ALIGN == 4
assert VtSgrOp.kind  == 0
assert VtSgrOp.code  == 4
assert VtSgrOp.val   == 8

// ---- Caller-Owned Structs ----

// Decoded event (64 bytes, align 8)
struct VtEvent, layout=c
    kind:       u8          // +0  VT_EV_*
    flags:      u8          // +1  VT_FLAG_*
    final_byte: u8          // +2  C0 / ESC final / CSI final
    priv:       u8          // +3  CSI private prefix (0, '?', '>', '<', '=')
    inter:      u8          // +4  first intermediate byte ('(', ')', ' ', '#', ...)
    inter_cnt:  u8          // +5  intermediate count (0..2)
    nparams:    u8          // +6  CSI parameter count (0..16)
    _pad0:      u8          // +7
    cp_or_len:  u32         // +8  PRINT codepoint / OSC payload length
    sub_mask:   u32         // +12 CSI: bit i == 1 iff params[i] was preceded by ':'
    osc_ptr:    u64         // +16 OSC payload pointer (aliases p.osc_buf until next vt_next)
    params:     u16[16]     // +24..55 CSI params (saturated at 65535)
    omit_mask:  u16         // +56 CSI: bit i == 1 iff params[i] had zero explicit digits
    _pad1:      u16         // +58
    _pad2:      u32         // +60
end

assert VtEvent.SIZE       == 64
assert VtEvent.ALIGN      == 8
assert VtEvent.kind       == 0
assert VtEvent.flags      == 1
assert VtEvent.final_byte == 2
assert VtEvent.priv       == 3
assert VtEvent.inter      == 4
assert VtEvent.inter_cnt  == 5
assert VtEvent.nparams    == 6
assert VtEvent.cp_or_len  == 8
assert VtEvent.sub_mask   == 12
assert VtEvent.osc_ptr    == 16
assert VtEvent.params     == 24
assert VtEvent.omit_mask  == 56

// Streaming parser state (320 bytes, align 4, pointer-free)
struct VtParser, layout=c
    state:       u8         // +0  VT_ST_*
    priv:        u8         // +1  CSI private prefix
    inter:       u8         // +2  first intermediate byte
    inter_cnt:   u8         // +3  intermediate count
    nparams:     u8         // +4  committed CSI params count (0..16)
    in_param:    u8         // +5  1 once any digit / ';' / ':' seen in CSI
    cur_has_dig: u8         // +6  1 once a digit seen for current CSI param
    cur_is_sub:  u8         // +7  1 if current CSI param was preceded by ':'
    utf8_rem:    u8         // +8  remaining UTF-8 continuation bytes (0..3)
    utf8_min:    u8         // +9  valid min bound for next UTF-8 continuation byte
    utf8_max:    u8         // +10 valid max bound for next UTF-8 continuation byte
    osc_trunc:   u8         // +11 1 if OSC payload exceeded VT_OSC_CAP
    cur_param:   u16        // +12 saturating accumulator for current CSI param
    osc_len:     u16        // +14 bytes buffered in osc_buf (0..VT_OSC_CAP)
    utf8_cp:     u32        // +16 partial Unicode scalar value
    sub_mask:    u32        // +20 accumulated CSI sub_mask
    sub_bit:     u32        // +24 running bit (starts at 1, shifts <<= 1 per param)
    omit_mask:   u16        // +28 accumulated CSI omit_mask
    csi_flags:   u8         // +30 VT_FLAG_PARAM_OVF / VT_FLAG_INTER_OVF
    _pad:        u8         // +31
    params:      u16[16]    // +32..63
    osc_buf:     u8[256]    // +64..319
end

assert VtParser.SIZE        == 320
assert VtParser.ALIGN       == 4
assert VtParser.state       == 0
assert VtParser.priv        == 1
assert VtParser.inter       == 2
assert VtParser.inter_cnt   == 3
assert VtParser.nparams     == 4
assert VtParser.in_param    == 5
assert VtParser.cur_has_dig == 6
assert VtParser.cur_is_sub  == 7
assert VtParser.utf8_rem    == 8
assert VtParser.utf8_min    == 9
assert VtParser.utf8_max    == 10
assert VtParser.osc_trunc   == 11
assert VtParser.cur_param   == 12
assert VtParser.osc_len     == 14
assert VtParser.utf8_cp     == 16
assert VtParser.sub_mask    == 20
assert VtParser.sub_bit     == 24
assert VtParser.omit_mask   == 28
assert VtParser.csi_flags   == 30
assert VtParser.params      == 32
assert VtParser.osc_buf     == 64

// ---- Routine Contracts ----

// hydro: function vt_init(p: *VtParser)
contract vt_init
    inputs    abi.arg0
    outputs   none
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function vt_reset(p: *VtParser)
contract vt_reset
    inputs    abi.arg0
    outputs   none
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function vt_next(p: *VtParser, data: *const u8, len: usize, ev: *VtEvent): usize
contract vt_next
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// hydro: function vt_dec_special_cp(cp: u32): u32
contract vt_dec_special_cp
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function vt_sgr_next(ev: *const VtEvent, cursor: u32, out: *VtSgrOp): (u32, bool)
contract vt_sgr_next
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg1, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// ============================================================================
// Region: text (Layer 1 freestanding)
// ============================================================================

region text, align=16

// vt_init(arg0=p) — zeroes entire 320-byte VtParser state
vt_init:
    do
        let p @ abi.arg0
        let t0 @ abi.t0, t1 @ abi.t1

        if p == 0 then
            ret
        end
        t0 = 0
        t1 = 0
        while t0 <u VtParser.SIZE do
            mem64[p + t0] = t1
            t0 += 8
        end
        ret
    end

// vt_reset(arg0=p) — resets parser to initial GROUND state
vt_reset:
    do
        let p @ abi.arg0
        let t0 @ abi.t0, t1 @ abi.t1

        if p == 0 then
            ret
        end
        t0 = 0
        t1 = 0
        while t0 <u VtParser.SIZE do
            mem64[p + t0] = t1
            t0 += 8
        end
        ret
    end

// vt_next(arg0=p, arg1=data, arg2=len, arg3=ev) -> ret0=consumed bytes
// Advances the VT500 + UTF-8 parser until one event is produced or `len` bytes are consumed.
vt_next:
    do
        let p_in @ abi.arg0, data_in @ abi.arg1, len_in @ abi.arg2, ev_in @ abi.arg3
        let idx @ abi.arg4, b @ abi.arg5
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let p @ abi.s0, data @ abi.s1, len @ abi.s2, ev @ abi.s3, st @ abi.s4, emit_done @ abi.s5

        if ev_in == 0 then
            res = 0
            ret
        end

        // Zero entire 64-byte VtEvent so callers can rely on clean unused fields
        t0 = 0
        mem64[ev_in + 0]  = t0
        mem64[ev_in + 8]  = t0
        mem64[ev_in + 16] = t0
        mem64[ev_in + 24] = t0
        mem64[ev_in + 32] = t0
        mem64[ev_in + 40] = t0
        mem64[ev_in + 48] = t0
        mem64[ev_in + 56] = t0

        if p_in == 0 then
            res = 0
            ret
        end
        if len_in == 0 then
            res = 0
            ret
        end
        if data_in == 0 then
            res = 0
            ret
        end

        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            p = p_in
            data = data_in
            len = len_in
            ev = ev_in
            idx = 0
            emit_done = 0

            while idx <u len do
                b = mem8[data + idx]
                st = mem8[p + VtParser.state]

                // ---- Handle OSC_ESC / STR_ESC before anywhere transitions ----
                if st == VT_ST_OSC_ESC then
                    if b == 0x5c then
                        // Contiguous ESC \ (ST) completes already-emitted OSC -> GROUND
                        t0 = VT_ST_GROUND
                        mem8[p + VtParser.state] = t0
                        idx += 1
                        continue
                    elseif b == 0x1b then
                        // OSC ... ESC ESC -> start fresh ESCAPE
                        t0 = VT_ST_ESCAPE
                        mem8[p + VtParser.state] = t0
                        t0 = 0
                        mem8[p + VtParser.inter] = t0
                        mem8[p + VtParser.inter_cnt] = t0
                        idx += 1
                        continue
                    elseif b == 0x18 then
                        t0 = VT_ST_GROUND
                        mem8[p + VtParser.state] = t0
                        idx += 1
                        continue
                    elseif b == 0x1a then
                        t0 = VT_ST_GROUND
                        mem8[p + VtParser.state] = t0
                        idx += 1
                        continue
                    else
                        // ESC followed by non-\ -> transition to ESCAPE and reprocess `b` now!
                        st = VT_ST_ESCAPE
                        mem8[p + VtParser.state] = st
                        t0 = 0
                        mem8[p + VtParser.inter] = t0
                        mem8[p + VtParser.inter_cnt] = t0
                    end
                elseif st == VT_ST_STR_ESC then
                    if b == 0x5c then
                        // ESC \ terminates DCS/APC/PM/SOS -> GROUND
                        t0 = VT_ST_GROUND
                        mem8[p + VtParser.state] = t0
                        idx += 1
                        continue
                    elseif b == 0x1b then
                        t0 = VT_ST_ESCAPE
                        mem8[p + VtParser.state] = t0
                        t0 = 0
                        mem8[p + VtParser.inter] = t0
                        mem8[p + VtParser.inter_cnt] = t0
                        idx += 1
                        continue
                    elseif b == 0x18 then
                        t0 = VT_ST_GROUND
                        mem8[p + VtParser.state] = t0
                        idx += 1
                        continue
                    elseif b == 0x1a then
                        t0 = VT_ST_GROUND
                        mem8[p + VtParser.state] = t0
                        idx += 1
                        continue
                    else
                        // Unterminated DCS/APC + ESC <non-\> -> reprocess in ESCAPE (no wedge!)
                        st = VT_ST_ESCAPE
                        mem8[p + VtParser.state] = st
                        t0 = 0
                        mem8[p + VtParser.inter] = t0
                        mem8[p + VtParser.inter_cnt] = t0
                    end
                end

                // ---- Active UTF-8 continuation in GROUND (takes precedence before ESC/C0!) ----
                if st == VT_ST_GROUND then
                    t0 = mem8[p + VtParser.utf8_rem]
                    if t0 ~= 0 then
                        t1 = mem8[p + VtParser.utf8_min]
                        if b >=u t1 then
                            t1 = mem8[p + VtParser.utf8_max]
                            if b <=u t1 then
                                // Valid continuation byte
                                t1:32 = mem32[p + VtParser.utf8_cp]
                                t1 <<= 6
                                b &= 0x3f
                                t1 |= b
                                mem32[p + VtParser.utf8_cp] = t1:32
                                t0 -= 1
                                mem8[p + VtParser.utf8_rem] = t0
                                b = 0x80
                                mem8[p + VtParser.utf8_min] = b
                                b = 0xbf
                                mem8[p + VtParser.utf8_max] = b
                                idx += 1
                                if t0 == 0 then
                                    t0 = VT_EV_PRINT
                                    mem8[ev + VtEvent.kind] = t0
                                    mem32[ev + VtEvent.cp_or_len] = t1:32
                                    emit_done = 1
                                    break
                                end
                                continue
                            end
                        end
                        // Interrupted / invalid UTF-8 continuation: emit U+FFFD WITHOUT consuming `b`!
                        t0 = 0
                        mem8[p + VtParser.utf8_rem] = t0
                        t0 = VT_EV_PRINT
                        mem8[ev + VtEvent.kind] = t0
                        movi @t1, 0xfffd
                        mem32[ev + VtEvent.cp_or_len] = t1:32
                        emit_done = 1
                        break
                    end
                end

                // ---- Anywhere CAN (0x18) / SUB (0x1A) abort -> GROUND ----
                if b == 0x18 then
                    t0 = VT_ST_GROUND
                    mem8[p + VtParser.state] = t0
                    idx += 1
                    continue
                end
                if b == 0x1a then
                    t0 = VT_ST_GROUND
                    mem8[p + VtParser.state] = t0
                    idx += 1
                    continue
                end

                // ---- OSC_STRING state (handled before global ESC so ESC emits OSC first) ----
                if st == VT_ST_OSC_STRING then
                    if b == 0x07 then
                        // BEL terminates OSC and dispatches immediately
                        t0 = VT_ST_GROUND
                        mem8[p + VtParser.state] = t0
                        t0 = VT_EV_OSC
                        mem8[ev + VtEvent.kind] = t0
                        t0 = mem8[p + VtParser.osc_trunc]
                        mem8[ev + VtEvent.flags] = t0
                        t0 = mem16[p + VtParser.osc_len]
                        mem32[ev + VtEvent.cp_or_len] = t0:32
                        t1 = p
                        t1 += VtParser.osc_buf
                        mem64[ev + VtEvent.osc_ptr] = t1
                        idx += 1
                        emit_done = 1
                        break
                    elseif b == 0x1b then
                        // Paul Williams: emit OSC on ESC exit, then expect '\' in VT_ST_OSC_ESC
                        t0 = VT_ST_OSC_ESC
                        mem8[p + VtParser.state] = t0
                        t0 = VT_EV_OSC
                        mem8[ev + VtEvent.kind] = t0
                        t0 = mem8[p + VtParser.osc_trunc]
                        mem8[ev + VtEvent.flags] = t0
                        t0 = mem16[p + VtParser.osc_len]
                        mem32[ev + VtEvent.cp_or_len] = t0:32
                        t1 = p
                        t1 += VtParser.osc_buf
                        mem64[ev + VtEvent.osc_ptr] = t1
                        idx += 1
                        emit_done = 1
                        break
                    elseif b <u 0x20 then
                        // Ignore other C0 controls inside OSC_STRING
                        idx += 1
                        continue
                    elseif b == 0x7f then
                        // Ignore DEL inside OSC_STRING
                        idx += 1
                        continue
                    else
                        // Accumulate payload byte up to VT_OSC_CAP (256), else flag truncated
                        t0 = mem16[p + VtParser.osc_len]
                        if t0 <u VT_OSC_CAP then
                            t1 = p
                            t1 += VtParser.osc_buf
                            mem8[t1 + t0] = b
                            t0 += 1
                            mem16[p + VtParser.osc_len] = t0
                        else
                            t0 = VT_FLAG_OSC_TRUNC
                            mem8[p + VtParser.osc_trunc] = t0
                        end
                        idx += 1
                        continue
                    end
                end

                // ---- STR_IGNORE state (DCS / APC / PM / SOS): BEL does NOT terminate! ----
                if st == VT_ST_STR_IGNORE then
                    if b == 0x1b then
                        t0 = VT_ST_STR_ESC
                        mem8[p + VtParser.state] = t0
                    end
                    idx += 1
                    continue
                end

                // ---- Anywhere ESC (0x1B) outside string states restarts ESCAPE ----
                if b == 0x1b then
                    t0 = VT_ST_ESCAPE
                    mem8[p + VtParser.state] = t0
                    t0 = 0
                    mem8[p + VtParser.inter] = t0
                    mem8[p + VtParser.inter_cnt] = t0
                    idx += 1
                    continue
                end

                // ---- Anywhere DEL (0x7F) ignored ----
                if b == 0x7f then
                    idx += 1
                    continue
                end

                // ---- Inline C0 execution (0x00..0x1F; NUL ignored, others execute inline!) ----
                if b <u 0x20 then
                    idx += 1
                    if b == 0 then
                        continue
                    end
                    t0 = VT_EV_EXECUTE
                    mem8[ev + VtEvent.kind] = t0
                    mem8[ev + VtEvent.final_byte] = b
                    emit_done = 1
                    break
                end

                // ---- State Dispatch ----
                if st == VT_ST_GROUND then
                    if b <u 0x80 then
                        // Fast ASCII printable (0x20..0x7E)
                        idx += 1
                        t0 = VT_EV_PRINT
                        mem8[ev + VtEvent.kind] = t0
                        mem32[ev + VtEvent.cp_or_len] = b:32
                        emit_done = 1
                        break
                    end
                    // UTF-8 lead byte classification (RFC 3629 strict)
                    idx += 1
                    if b <u 0xc2 then
                        // Invalid continuation or overlong C0/C1 lead
                        t0 = VT_EV_PRINT
                        mem8[ev + VtEvent.kind] = t0
                        movi @t1, 0xfffd
                        mem32[ev + VtEvent.cp_or_len] = t1:32
                        emit_done = 1
                        break
                    elseif b <=u 0xdf then
                        t0 = b
                        t0 &= 0x1f
                        mem32[p + VtParser.utf8_cp] = t0:32
                        t0 = 1
                        mem8[p + VtParser.utf8_rem] = t0
                        t0 = 0x80
                        mem8[p + VtParser.utf8_min] = t0
                        t0 = 0xbf
                        mem8[p + VtParser.utf8_max] = t0
                        continue
                    elseif b <=u 0xef then
                        t0 = b
                        t0 &= 0x0f
                        mem32[p + VtParser.utf8_cp] = t0:32
                        t0 = 2
                        mem8[p + VtParser.utf8_rem] = t0
                        if b == 0xe0 then
                            t0 = 0xa0
                            t1 = 0xbf
                        elseif b == 0xed then
                            t0 = 0x80
                            t1 = 0x9f
                        else
                            t0 = 0x80
                            t1 = 0xbf
                        end
                        mem8[p + VtParser.utf8_min] = t0
                        mem8[p + VtParser.utf8_max] = t1
                        continue
                    elseif b <=u 0xf4 then
                        t0 = b
                        t0 &= 0x07
                        mem32[p + VtParser.utf8_cp] = t0:32
                        t0 = 3
                        mem8[p + VtParser.utf8_rem] = t0
                        if b == 0xf0 then
                            t0 = 0x90
                            t1 = 0xbf
                        elseif b == 0xf4 then
                            t0 = 0x80
                            t1 = 0x8f
                        else
                            t0 = 0x80
                            t1 = 0xbf
                        end
                        mem8[p + VtParser.utf8_min] = t0
                        mem8[p + VtParser.utf8_max] = t1
                        continue
                    else
                        // 0xF5..0xFF invalid
                        t0 = VT_EV_PRINT
                        mem8[ev + VtEvent.kind] = t0
                        movi @t1, 0xfffd
                        mem32[ev + VtEvent.cp_or_len] = t1:32
                        emit_done = 1
                        break
                    end

                elseif st == VT_ST_ESCAPE then
                    idx += 1
                    if b >=u 0x80 then
                        continue
                    end
                    if b <u 0x30 then
                        // Intermediate byte (0x20..0x2F): e.g. '(', ')', '#'
                        mem8[p + VtParser.inter] = b
                        t0 = 1
                        mem8[p + VtParser.inter_cnt] = t0
                        t0 = VT_ST_ESC_INTER
                        mem8[p + VtParser.state] = t0
                        continue
                    end
                    // Bare ESC transitions (0x30..0x7E)
                    if b == '[' then
                        // Enter CSI_ENTRY and clear CSI accumulators
                        t0 = VT_ST_CSI_ENTRY
                        mem8[p + VtParser.state] = t0
                        t0 = 0
                        mem8[p + VtParser.priv]        = t0
                        mem8[p + VtParser.inter]       = t0
                        mem8[p + VtParser.inter_cnt]   = t0
                        mem8[p + VtParser.nparams]     = t0
                        mem8[p + VtParser.in_param]    = t0
                        mem8[p + VtParser.cur_has_dig] = t0
                        mem8[p + VtParser.cur_is_sub]  = t0
                        mem16[p + VtParser.cur_param]  = t0
                        mem32[p + VtParser.sub_mask]   = t0:32
                        mem16[p + VtParser.omit_mask]  = t0
                        mem8[p + VtParser.csi_flags]   = t0
                        mem64[p + VtParser.params + 0]  = t0
                        mem64[p + VtParser.params + 8]  = t0
                        mem64[p + VtParser.params + 16] = t0
                        mem64[p + VtParser.params + 24] = t0
                        t0 = 1
                        mem32[p + VtParser.sub_bit]    = t0:32
                        continue
                    elseif b == ']' then
                        // Enter OSC_STRING and reset OSC buffer cursor
                        t0 = VT_ST_OSC_STRING
                        mem8[p + VtParser.state] = t0
                        t0 = 0
                        mem16[p + VtParser.osc_len]  = t0
                        mem8[p + VtParser.osc_trunc] = t0
                        continue
                    elseif b == 'P' then
                        // DCS -> STR_IGNORE
                        t0 = VT_ST_STR_IGNORE
                        mem8[p + VtParser.state] = t0
                        continue
                    elseif b == 'X' then
                        // SOS -> STR_IGNORE
                        t0 = VT_ST_STR_IGNORE
                        mem8[p + VtParser.state] = t0
                        continue
                    elseif b == '^' then
                        // PM -> STR_IGNORE
                        t0 = VT_ST_STR_IGNORE
                        mem8[p + VtParser.state] = t0
                        continue
                    elseif b == '_' then
                        // APC -> STR_IGNORE
                        t0 = VT_ST_STR_IGNORE
                        mem8[p + VtParser.state] = t0
                        continue
                    else
                        // Dispatch 2-byte ESC sequence (e.g. ESC 7 DECSC, ESC 8 DECRC, ESC c RIS, ESC M RI)
                        t0 = VT_ST_GROUND
                        mem8[p + VtParser.state] = t0
                        t0 = VT_EV_ESC
                        mem8[ev + VtEvent.kind] = t0
                        mem8[ev + VtEvent.final_byte] = b
                        emit_done = 1
                        break
                    end

                elseif st == VT_ST_ESC_INTER then
                    idx += 1
                    if b >=u 0x80 then
                        continue
                    end
                    if b <u 0x30 then
                        // Additional intermediate byte (cap at 2, flag overflow)
                        t0 = mem8[p + VtParser.inter_cnt]
                        if t0 <u 2 then
                            t0 += 1
                            mem8[p + VtParser.inter_cnt] = t0
                        else
                            t0 = 3
                            mem8[p + VtParser.inter_cnt] = t0
                        end
                        continue
                    end
                    // ESC_INTER final byte (0x30..0x7E): e.g. ESC ( 0 / ESC ( B
                    t0 = VT_ST_GROUND
                    mem8[p + VtParser.state] = t0
                    t0 = mem8[p + VtParser.inter_cnt]
                    if t0 <=u 2 then
                        t1 = VT_EV_ESC
                        mem8[ev + VtEvent.kind] = t1
                        mem8[ev + VtEvent.final_byte] = b
                        mem8[ev + VtEvent.inter_cnt] = t0
                        t0 = mem8[p + VtParser.inter]
                        mem8[ev + VtEvent.inter] = t0
                        emit_done = 1
                        break
                    end
                    continue

                elseif st == VT_ST_CSI_ENTRY then
                    idx += 1
                    if b >=u 0x80 then
                        t0 = VT_ST_CSI_IGNORE
                        mem8[p + VtParser.state] = t0
                        continue
                    end
                    if b <u 0x30 then
                        // Intermediate byte (0x20..0x2F) directly after CSI
                        mem8[p + VtParser.inter] = b
                        t0 = 1
                        mem8[p + VtParser.inter_cnt] = t0
                        t0 = VT_ST_CSI_INTER
                        mem8[p + VtParser.state] = t0
                        continue
                    elseif b <u 0x3a then
                        // Digit '0'..'9'
                        b -= '0'
                        mem16[p + VtParser.cur_param] = b
                        t0 = 1
                        mem8[p + VtParser.in_param]    = t0
                        mem8[p + VtParser.cur_has_dig] = t0
                        t0 = VT_ST_CSI_PARAM
                        mem8[p + VtParser.state] = t0
                        continue
                    elseif b == ';' then
                        // Leading empty parameter before ';' -> commit omitted 0, open param 1
                        t0 = 0
                        mem16[p + VtParser.params + 0] = t0
                        t0 = 1
                        mem16[p + VtParser.omit_mask]  = t0
                        mem8[p + VtParser.nparams]     = t0
                        mem8[p + VtParser.in_param]    = t0
                        t0 = 2
                        mem32[p + VtParser.sub_bit]    = t0:32
                        t0 = VT_ST_CSI_PARAM
                        mem8[p + VtParser.state] = t0
                        continue
                    elseif b == ':' then
                        // Leading empty parameter before ':' -> commit omitted 0, open subparam 1
                        t0 = 0
                        mem16[p + VtParser.params + 0] = t0
                        t0 = 1
                        mem16[p + VtParser.omit_mask]  = t0
                        mem8[p + VtParser.nparams]     = t0
                        mem8[p + VtParser.in_param]    = t0
                        mem8[p + VtParser.cur_is_sub]  = t0
                        t0 = 2
                        mem32[p + VtParser.sub_bit]    = t0:32
                        t0 = VT_ST_CSI_PARAM
                        mem8[p + VtParser.state] = t0
                        continue
                    elseif b <u 0x40 then
                        // Private marker ('<', '=', '>', '?') valid ONLY in CSI_ENTRY
                        mem8[p + VtParser.priv] = b
                        t0 = VT_ST_CSI_PARAM
                        mem8[p + VtParser.state] = t0
                        continue
                    else
                        // Immediate CSI final byte (0x40..0x7E) with 0 params (e.g. CSI m, CSI H, CSI c)
                        t0 = VT_ST_GROUND
                        mem8[p + VtParser.state] = t0
                        t0 = VT_EV_CSI
                        mem8[ev + VtEvent.kind] = t0
                        mem8[ev + VtEvent.final_byte] = b
                        emit_done = 1
                        break
                    end

                elseif st == VT_ST_CSI_PARAM then
                    idx += 1
                    if b >=u 0x80 then
                        t0 = VT_ST_CSI_IGNORE
                        mem8[p + VtParser.state] = t0
                        continue
                    end
                    if b <u 0x30 then
                        // Intermediate byte (0x20..0x2F): e.g. SP in CSI Ps SP q (DECSCUSR)
                        mem8[p + VtParser.inter] = b
                        t0 = 1
                        mem8[p + VtParser.inter_cnt] = t0
                        t0 = VT_ST_CSI_INTER
                        mem8[p + VtParser.state] = t0
                        continue
                    elseif b <u 0x3a then
                        // Digit '0'..'9': cur_param = min(cur_param * 10 + d, 65535)
                        b -= '0'
                        t0 = mem16[p + VtParser.cur_param]
                        t1 = t0
                        t0 <<= 3
                        t1 <<= 1
                        t0 += t1
                        t0 += b
                        movi @t1, 65535
                        if t0 >u t1 then
                            t0 = t1
                        end
                        mem16[p + VtParser.cur_param] = t0
                        t0 = 1
                        mem8[p + VtParser.in_param]    = t0
                        mem8[p + VtParser.cur_has_dig] = t0
                        continue
                    elseif b == ';' then
                        // Commit current param and start next major param
                        t0 = mem8[p + VtParser.nparams]
                        if t0 >=u VT_MAX_PARAMS then
                            t0 = VT_ST_CSI_IGNORE
                            mem8[p + VtParser.state] = t0
                            continue
                        end
                        t1 = p
                        t1 += VtParser.params
                        t0 <<= 1
                        t1 += t0
                        t0 = mem16[p + VtParser.cur_param]
                        mem16[t1] = t0

                        t0 = mem8[p + VtParser.cur_is_sub]
                        if t0 ~= 0 then
                            t0:32 = mem32[p + VtParser.sub_mask]
                            t1:32 = mem32[p + VtParser.sub_bit]
                            t0 |= t1
                            mem32[p + VtParser.sub_mask] = t0:32
                        end
                        t0 = mem8[p + VtParser.cur_has_dig]
                        if t0 == 0 then
                            t0 = mem16[p + VtParser.omit_mask]
                            t1:32 = mem32[p + VtParser.sub_bit]
                            t0 |= t1
                            mem16[p + VtParser.omit_mask] = t0
                        end

                        t0 = mem8[p + VtParser.nparams]
                        t0 += 1
                        mem8[p + VtParser.nparams] = t0
                        t1:32 = mem32[p + VtParser.sub_bit]
                        t1 <<= 1
                        mem32[p + VtParser.sub_bit] = t1:32
                        t0 = 0
                        mem16[p + VtParser.cur_param]  = t0
                        mem8[p + VtParser.cur_has_dig] = t0
                        mem8[p + VtParser.cur_is_sub]  = t0
                        t0 = 1
                        mem8[p + VtParser.in_param]    = t0
                        continue
                    elseif b == ':' then
                        // Commit current param and start next colon subparameter
                        t0 = mem8[p + VtParser.nparams]
                        if t0 >=u VT_MAX_PARAMS then
                            t0 = VT_ST_CSI_IGNORE
                            mem8[p + VtParser.state] = t0
                            continue
                        end
                        t1 = p
                        t1 += VtParser.params
                        t0 <<= 1
                        t1 += t0
                        t0 = mem16[p + VtParser.cur_param]
                        mem16[t1] = t0

                        t0 = mem8[p + VtParser.cur_is_sub]
                        if t0 ~= 0 then
                            t0:32 = mem32[p + VtParser.sub_mask]
                            t1:32 = mem32[p + VtParser.sub_bit]
                            t0 |= t1
                            mem32[p + VtParser.sub_mask] = t0:32
                        end
                        t0 = mem8[p + VtParser.cur_has_dig]
                        if t0 == 0 then
                            t0 = mem16[p + VtParser.omit_mask]
                            t1:32 = mem32[p + VtParser.sub_bit]
                            t0 |= t1
                            mem16[p + VtParser.omit_mask] = t0
                        end

                        t0 = mem8[p + VtParser.nparams]
                        t0 += 1
                        mem8[p + VtParser.nparams] = t0
                        t1:32 = mem32[p + VtParser.sub_bit]
                        t1 <<= 1
                        mem32[p + VtParser.sub_bit] = t1:32
                        t0 = 0
                        mem16[p + VtParser.cur_param]  = t0
                        mem8[p + VtParser.cur_has_dig] = t0
                        t0 = 1
                        mem8[p + VtParser.cur_is_sub]  = t0
                        mem8[p + VtParser.in_param]    = t0
                        continue
                    elseif b <u 0x40 then
                        // Second/late private prefix ('<', '=', '>', '?') -> CSI_IGNORE!
                        t0 = VT_ST_CSI_IGNORE
                        mem8[p + VtParser.state] = t0
                        continue
                    else
                        // CSI final byte (0x40..0x7E): commit pending param if in_param != 0
                        t0 = VT_ST_GROUND
                        mem8[p + VtParser.state] = t0

                        t0 = mem8[p + VtParser.in_param]
                        if t0 ~= 0 then
                            t0 = mem8[p + VtParser.nparams]
                            if t0 >=u VT_MAX_PARAMS then
                                // Overlong CSI (>16 params) suppressed cleanly
                                continue
                            end
                            t1 = p
                            t1 += VtParser.params
                            t0 <<= 1
                            t1 += t0
                            t0 = mem16[p + VtParser.cur_param]
                            mem16[t1] = t0

                            t0 = mem8[p + VtParser.cur_is_sub]
                            if t0 ~= 0 then
                                t0:32 = mem32[p + VtParser.sub_mask]
                                t1:32 = mem32[p + VtParser.sub_bit]
                                t0 |= t1
                                mem32[p + VtParser.sub_mask] = t0:32
                            end
                            t0 = mem8[p + VtParser.cur_has_dig]
                            if t0 == 0 then
                                t0 = mem16[p + VtParser.omit_mask]
                                t1:32 = mem32[p + VtParser.sub_bit]
                                t0 |= t1
                                mem16[p + VtParser.omit_mask] = t0
                            end
                            t0 = mem8[p + VtParser.nparams]
                            t0 += 1
                            mem8[p + VtParser.nparams] = t0
                        end

                        // Populate VtEvent from VtParser
                        t0 = VT_EV_CSI
                        mem8[ev + VtEvent.kind] = t0
                        mem8[ev + VtEvent.final_byte] = b
                        t0 = mem8[p + VtParser.priv]
                        mem8[ev + VtEvent.priv] = t0
                        t0 = mem8[p + VtParser.nparams]
                        mem8[ev + VtEvent.nparams] = t0
                        t0:32 = mem32[p + VtParser.sub_mask]
                        mem32[ev + VtEvent.sub_mask] = t0:32
                        t0 = mem16[p + VtParser.omit_mask]
                        mem16[ev + VtEvent.omit_mask] = t0
                        // Copy all 32 bytes of params[16] (4 qwords)
                        t0 = mem64[p + VtParser.params + 0]
                        mem64[ev + VtEvent.params + 0] = t0
                        t0 = mem64[p + VtParser.params + 8]
                        mem64[ev + VtEvent.params + 8] = t0
                        t0 = mem64[p + VtParser.params + 16]
                        mem64[ev + VtEvent.params + 16] = t0
                        t0 = mem64[p + VtParser.params + 24]
                        mem64[ev + VtEvent.params + 24] = t0
                        emit_done = 1
                        break
                    end

                elseif st == VT_ST_CSI_INTER then
                    idx += 1
                    if b >=u 0x80 then
                        t0 = VT_ST_CSI_IGNORE
                        mem8[p + VtParser.state] = t0
                        continue
                    end
                    if b <u 0x30 then
                        // Additional intermediate byte (reject >2 -> CSI_IGNORE)
                        t0 = mem8[p + VtParser.inter_cnt]
                        if t0 >=u 2 then
                            t0 = VT_ST_CSI_IGNORE
                            mem8[p + VtParser.state] = t0
                            continue
                        end
                        t0 += 1
                        mem8[p + VtParser.inter_cnt] = t0
                        continue
                    elseif b <u 0x40 then
                        // Parameter byte after intermediate -> CSI_IGNORE
                        t0 = VT_ST_CSI_IGNORE
                        mem8[p + VtParser.state] = t0
                        continue
                    else
                        // CSI_INTER final byte (0x40..0x7E): commit pending param if any, then dispatch
                        t0 = VT_ST_GROUND
                        mem8[p + VtParser.state] = t0

                        t0 = mem8[p + VtParser.in_param]
                        if t0 ~= 0 then
                            t0 = mem8[p + VtParser.nparams]
                            if t0 >=u VT_MAX_PARAMS then
                                continue
                            end
                            t1 = p
                            t1 += VtParser.params
                            t0 <<= 1
                            t1 += t0
                            t0 = mem16[p + VtParser.cur_param]
                            mem16[t1] = t0

                            t0 = mem8[p + VtParser.cur_is_sub]
                            if t0 ~= 0 then
                                t0:32 = mem32[p + VtParser.sub_mask]
                                t1:32 = mem32[p + VtParser.sub_bit]
                                t0 |= t1
                                mem32[p + VtParser.sub_mask] = t0:32
                            end
                            t0 = mem8[p + VtParser.cur_has_dig]
                            if t0 == 0 then
                                t0 = mem16[p + VtParser.omit_mask]
                                t1:32 = mem32[p + VtParser.sub_bit]
                                t0 |= t1
                                mem16[p + VtParser.omit_mask] = t0
                            end
                            t0 = mem8[p + VtParser.nparams]
                            t0 += 1
                            mem8[p + VtParser.nparams] = t0
                        end

                        t0 = VT_EV_CSI
                        mem8[ev + VtEvent.kind] = t0
                        mem8[ev + VtEvent.final_byte] = b
                        t0 = mem8[p + VtParser.priv]
                        mem8[ev + VtEvent.priv] = t0
                        t0 = mem8[p + VtParser.inter]
                        mem8[ev + VtEvent.inter] = t0
                        t0 = mem8[p + VtParser.inter_cnt]
                        mem8[ev + VtEvent.inter_cnt] = t0
                        t0 = mem8[p + VtParser.nparams]
                        mem8[ev + VtEvent.nparams] = t0
                        t0:32 = mem32[p + VtParser.sub_mask]
                        mem32[ev + VtEvent.sub_mask] = t0:32
                        t0 = mem16[p + VtParser.omit_mask]
                        mem16[ev + VtEvent.omit_mask] = t0
                        t0 = mem64[p + VtParser.params + 0]
                        mem64[ev + VtEvent.params + 0] = t0
                        t0 = mem64[p + VtParser.params + 8]
                        mem64[ev + VtEvent.params + 8] = t0
                        t0 = mem64[p + VtParser.params + 16]
                        mem64[ev + VtEvent.params + 16] = t0
                        t0 = mem64[p + VtParser.params + 24]
                        mem64[ev + VtEvent.params + 24] = t0
                        emit_done = 1
                        break
                    end

                else
                    // VT_ST_CSI_IGNORE: consume 0x20..0x3F & >=0x80; return to GROUND on 0x40..0x7E
                    idx += 1
                    if b >=u 0x40 then
                        if b <u 0x7f then
                            t0 = VT_ST_GROUND
                            mem8[p + VtParser.state] = t0
                        end
                    end
                    continue
                end
            end

            res = idx
        end
        ret
    end

// vt_dec_special_cp(arg0=cp:u32) -> ret0=unicode_cp:u32
// Maps DEC Special Graphics (0x5F..0x7E) to exact Unicode codepoints; passes all other values through.
vt_dec_special_cp:
    do
        let cp @ abi.arg0
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        t0:32 := cp:32
        if t0 <u 0x5f then
            res = t0
            ret
        end
        if t0 >u 0x7e then
            res = t0
            ret
        end
        t0 -= 0x5f
        t0 <<= 1
        addr.near @t1, _vt_dec_special_tbl
        res = mem16[t1 + t0]
        ret
    end

// vt_sgr_next(arg0=ev, arg1=cursor, arg2=out) -> (ret0=next_cursor, ret1=ok)
// Decodes the next SGR attribute/color operation from a VT_EV_CSI ('m') event.
// Supports empty CSI m -> reset(0), ITU T.416 colon forms (38:2::R:G:B, 38:2:R:G:B, 38:5:N,
// 48:..., 58:..., 4:0..4:5), and classic semicolon forms (38;2;R;G;B, 38;5;N, 48;...).
vt_sgr_next:
    do
        let ev_in @ abi.arg0, cur_in @ abi.arg1, out_in @ abi.arg2
        let j @ abi.arg3, sm @ abi.arg4, sub_cnt @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let ev @ abi.s0, cur @ abi.s1, out @ abi.s2, npar @ abi.s3, code @ abi.s4, base_kind @ abi.s5

        if ev_in == 0 then
            r0 = 0
            r1 = 0
            ret
        end
        if out_in == 0 then
            r0 = 0
            r1 = 0
            ret
        end

        // Zero VtSgrOp
        t0 = 0
        mem64[out_in + 0] = t0
        mem64[out_in + 8] = t0

        // Must be VT_EV_CSI with final_byte == 'm' and no private prefix/intermediates
        t0 = mem8[ev_in + VtEvent.kind]
        if t0 ~= VT_EV_CSI then
            r0 = 0
            r1 = 0
            ret
        end
        t0 = mem8[ev_in + VtEvent.final_byte]
        if t0 ~= 'm' then
            r0 = 0
            r1 = 0
            ret
        end
        t0 = mem8[ev_in + VtEvent.priv]
        if t0 ~= 0 then
            r0 = 0
            r1 = 0
            ret
        end
        t0 = mem8[ev_in + VtEvent.inter_cnt]
        if t0 ~= 0 then
            r0 = 0
            r1 = 0
            ret
        end

        t0 = mem8[ev_in + VtEvent.nparams]
        cur_in:32 := cur_in:32
        // Special case: CSI m (0 params) -> single SGR reset (0) at cursor == 0
        if t0 == 0 then
            if cur_in == 0 then
                t1 = VT_SGR_ATTR
                mem32[out_in + VtSgrOp.kind] = t1:32
                t1 = 0
                mem32[out_in + VtSgrOp.code] = t1:32
                r0 = 1
                r1 = 1
                ret
            end
            r0 = 0
            r1 = 0
            ret
        end
        if cur_in >=u t0 then
            r0 = 0
            r1 = 0
            ret
        end

        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            ev   = ev_in
            cur  = cur_in
            out  = out_in
            npar = t0

            // Load code = ev.params[cur]
            t0 = cur
            t0 <<= 1
            t1 = ev
            t1 += VtEvent.params
            code = mem16[t1 + t0]
            mem32[out + VtSgrOp.code] = code:32

            // Shift sub_mask right by (cur + 1) without variable shift
            sm:32 = mem32[ev + VtEvent.sub_mask]
            j = 0
            while j <=u cur do
                sm >>= 1
                j += 1
            end

            // Scan j = cur + 1 .. while bit 0 of sm is 1 (colon subparameters belonging to cur)
            j = cur
            j += 1
            sub_cnt = 0
            while j <u npar do
                t0 = sm
                t0 &= 1
                if t0 == 0 then
                    break
                end
                sm >>= 1
                sub_cnt += 1
                j += 1
            end

            // Check extended color codes: 38 (FG), 48 (BG), 58 (UL)
            base_kind = 0
            if code == 38 then
                base_kind = 1       // FG
            elseif code == 48 then
                base_kind = 2       // BG
            elseif code == 58 then
                base_kind = 3       // UL
            end

            if base_kind ~= 0 then
                if sub_cnt ~= 0 then
                    // ---- ITU T.416 colon subparameter color form ----
                    // params[cur + 1] is color mode: 5 (256-color) or 2 (RGB)
                    t0 = cur
                    t0 += 1
                    t0 <<= 1
                    t1 = ev
                    t1 += VtEvent.params
                    t0 = mem16[t1 + t0]

                    if t0 == 5 then
                        if sub_cnt >=u 2 then
                            // 38:5:N -> palette index min(p[cur+2], 255)
                            t0 = cur
                            t0 += 2
                            t0 <<= 1
                            t0 = mem16[t1 + t0]
                            if t0 >u 255 then
                                t0 = 255
                            end
                            mem32[out + VtSgrOp.val] = t0:32
                            t1 = base_kind
                            t1 += 1                 // 2=FG_256, 3=BG_256, 4=UL_256
                            mem32[out + VtSgrOp.kind] = t1:32
                        else
                            t1 = VT_SGR_SKIP
                            mem32[out + VtSgrOp.kind] = t1:32
                        end
                    elseif t0 == 2 then
                        if sub_cnt >=u 4 then
                            // sub_cnt >= 5: canonical 38:2:cs:R:G:B (R at cur+3); sub_cnt == 4: legacy 38:2:R:G:B (R at cur+2)
                            if sub_cnt >=u 5 then
                                sm = cur
                                sm += 3
                            else
                                sm = cur
                                sm += 2
                            end
                            // Pack R, G, B (each clamped <= 255) into 0x00RRGGBB
                            t0 = sm
                            t0 <<= 1
                            t0 = mem16[t1 + t0]
                            if t0 >u 255 then
                                t0 = 255
                            end
                            sub_cnt = t0
                            sub_cnt <<= 16

                            t0 = sm
                            t0 += 1
                            t0 <<= 1
                            t0 = mem16[t1 + t0]
                            if t0 >u 255 then
                                t0 = 255
                            end
                            t0 <<= 8
                            sub_cnt |= t0

                            t0 = sm
                            t0 += 2
                            t0 <<= 1
                            t0 = mem16[t1 + t0]
                            if t0 >u 255 then
                                t0 = 255
                            end
                            sub_cnt |= t0

                            mem32[out + VtSgrOp.val] = sub_cnt:32
                            t1 = base_kind
                            t1 += 4                 // 5=FG_RGB, 6=BG_RGB, 7=UL_RGB
                            mem32[out + VtSgrOp.kind] = t1:32
                        else
                            t1 = VT_SGR_SKIP
                            mem32[out + VtSgrOp.kind] = t1:32
                        end
                    else
                        t1 = VT_SGR_SKIP
                        mem32[out + VtSgrOp.kind] = t1:32
                    end
                    // Always advance past whole colon group (j)
                    r0 = j
                    r1 = 1
                else
                    // ---- Classic semicolon color form (38;5;N or 38;2;R;G;B) ----
                    // sm currently has bit 0 = sub_mask[cur+1], bit 1 = sub_mask[cur+2], ...
                    t1 = ev
                    t1 += VtEvent.params
                    sub_cnt = 0                     // handled flag
                    t0 = cur
                    t0 += 2
                    if t0 <u npar then
                        // Check sub_mask[cur+1..cur+2] == 0
                        t0 = sm
                        t0 &= 3
                        if t0 == 0 then
                            t0 = cur
                            t0 += 1
                            t0 <<= 1
                            t0 = mem16[t1 + t0]
                            if t0 == 5 then
                                t0 = cur
                                t0 += 2
                                t0 <<= 1
                                t0 = mem16[t1 + t0]
                                if t0 >u 255 then
                                    t0 = 255
                                end
                                mem32[out + VtSgrOp.val] = t0:32
                                t1 = base_kind
                                t1 += 1
                                mem32[out + VtSgrOp.kind] = t1:32
                                j = cur
                                j += 3
                                sub_cnt = 1
                            elseif t0 == 2 then
                                t0 = cur
                                t0 += 4
                                if t0 <u npar then
                                    // Check sub_mask[cur+1..cur+4] == 0
                                    t0 = sm
                                    t0 &= 0x0f
                                    if t0 == 0 then
                                        t0 = cur
                                        t0 += 2
                                        t0 <<= 1
                                        t0 = mem16[t1 + t0]
                                        if t0 >u 255 then
                                            t0 = 255
                                        end
                                        sm = t0
                                        sm <<= 16

                                        t0 = cur
                                        t0 += 3
                                        t0 <<= 1
                                        t0 = mem16[t1 + t0]
                                        if t0 >u 255 then
                                            t0 = 255
                                        end
                                        t0 <<= 8
                                        sm |= t0

                                        t0 = cur
                                        t0 += 4
                                        t0 <<= 1
                                        t0 = mem16[t1 + t0]
                                        if t0 >u 255 then
                                            t0 = 255
                                        end
                                        sm |= t0

                                        mem32[out + VtSgrOp.val] = sm:32
                                        t1 = base_kind
                                        t1 += 4
                                        mem32[out + VtSgrOp.kind] = t1:32
                                        j = cur
                                        j += 5
                                        sub_cnt = 1
                                    end
                                end
                            end
                        end
                    end
                    if sub_cnt == 0 then
                        t1 = VT_SGR_SKIP
                        mem32[out + VtSgrOp.kind] = t1:32
                        j = cur
                        j += 1
                    end
                    r0 = j
                    r1 = 1
                end
            elseif code == 4 then
                if sub_cnt >=u 1 then
                    // 4:style (e.g. 4:0 off, 4:3 curly, 4: empty -> 1 single)
                    sm = mem16[ev + VtEvent.omit_mask]
                    t0 = 0
                    while t0 <=u cur do
                        sm >>= 1
                        t0 += 1
                    end
                    sm &= 1
                    if sm ~= 0 then
                        t0 = 1
                    else
                        t0 = cur
                        t0 += 1
                        t0 <<= 1
                        t1 = ev
                        t1 += VtEvent.params
                        t0 = mem16[t1 + t0]
                    end
                    mem32[out + VtSgrOp.val] = t0:32
                    t1 = VT_SGR_UL_STYLE
                    mem32[out + VtSgrOp.kind] = t1:32
                else
                    t1 = VT_SGR_ATTR
                    mem32[out + VtSgrOp.kind] = t1:32
                end
                r0 = j
                r1 = 1
            else
                t1 = VT_SGR_ATTR
                mem32[out + VtSgrOp.kind] = t1:32
                r0 = j
                r1 = 1
            end
        end
        ret
    end

// DEC Special Graphics 0x5F..0x7E -> Unicode BMP codepoint table (32 * u16 = 64 bytes)
align 2
_vt_dec_special_tbl:
    word 0x00a0, 0x25c6, 0x2592, 0x2409, 0x240c, 0x240d, 0x240a, 0x00b0
    word 0x00b1, 0x2424, 0x240b, 0x2518, 0x2510, 0x250c, 0x2514, 0x253c
    word 0x23ba, 0x23bb, 0x2500, 0x23bc, 0x23bd, 0x251c, 0x2524, 0x2534
    word 0x252c, 0x2502, 0x2264, 0x2265, 0x03c0, 0x2260, 0x00a3, 0x00b7
align 4

end
