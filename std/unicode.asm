// std/unicode.asm — Layer 1: Freestanding Streaming UTF-8 (RFC 3629), UTF-16LE/BE <-> UTF-8 Transcoding & Unicode wcwidth (Unicode 15.0.0)
// Dependencies: none (genuinely freestanding, 0 bytes emitted on import)
// Portable dual-arch (`aapcs64`, `sysv_x64`), bounded-stack / 0-stack freestanding routines.
// Regions: rodata, text

if_arch x86
    bits 64
end

// ============================================================================
// Layer 0: Shared Caller-Owned Struct Layout (0 bytes emitted)
// ============================================================================

struct Utf8State, layout=c
    cp:       u32   // +0 accumulated codepoint
    need:     u8    // +4 remaining continuation bytes expected (0..3)
    lo_bound: u8    // +5 min valid next byte (0x80, 0xA0 for E0, 0x90 for F0)
    hi_bound: u8    // +6 max valid next byte (0xBF, 0x9F for ED, 0x8F for F4)
    _pad:     u8    // +7
end
assert Utf8State.SIZE == 8
assert Utf8State.ALIGN == 4
assert Utf8State.cp == 0
assert Utf8State.need == 4
assert Utf8State.lo_bound == 5
assert Utf8State.hi_bound == 6

_WC_ZERO_LEN = 357
_WC_WIDE_LEN = 121

// ============================================================================
// Contracts (Unified Portable ABI, 0-stack leaves)
// ============================================================================

// hydro: function utf8_init(st: *Utf8State)
contract utf8_init
    inputs    abi.arg0
    outputs   none
    clobbers  abi.arg1, flags
    stack_max 0
    stack_net 0
end

// hydro: function utf8_feed(st: *Utf8State, byte: u8): i64
contract utf8_feed
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function utf8_feed_resync(st: *Utf8State, byte: u8): (i64, bool)
contract utf8_feed_resync
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function utf8_flush(st: *Utf8State): i64
contract utf8_flush
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, flags
    stack_max 0
    stack_net 0
end

// hydro: function utf8_encode(cp: u32, out_buf: *u8): usize
contract utf8_encode
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg2, flags
    stack_max 0
    stack_net 0
end

// hydro: function utf8_encode_bounded(cp: u32, out_buf: *u8, cap: usize): usize
contract utf8_encode_bounded
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg3, flags
    stack_max 0
    stack_net 0
end

// hydro: function unicode_wcwidth(cp: u32): i64
contract unicode_wcwidth
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function utf16le_to_utf8(src: *const u8, src_bytes: usize, dst: *u8, dst_cap: usize): usize
contract utf16le_to_utf8
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// hydro: function utf16be_to_utf8(src: *const u8, src_bytes: usize, dst: *u8, dst_cap: usize): usize
contract utf16be_to_utf8
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

contract _utf16_to_utf8
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// hydro: function utf8_to_utf16le(src: *const u8, src_bytes: usize, dst: *u8, dst_cap: usize): usize
contract utf8_to_utf16le
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 80
    stack_net 0
end

// ============================================================================
// Read-Only Unicode 15.0.0 Range Tables (sorted, coalesced u32 pairs)
// ============================================================================
region rodata, align=4

// Zero-width codepoints: Mn, Me, Cf (excluding U+00AD soft hyphen) + Hangul Jamo medial/final (U+1160..U+11FF)
_wc_zero_tbl:
    dword 0x0300, 0x036F, 0x0483, 0x0489, 0x0591, 0x05BD, 0x05BF, 0x05BF
    dword 0x05C1, 0x05C2, 0x05C4, 0x05C5, 0x05C7, 0x05C7, 0x0600, 0x0605
    dword 0x0610, 0x061A, 0x061C, 0x061C, 0x064B, 0x065F, 0x0670, 0x0670
    dword 0x06D6, 0x06DD, 0x06DF, 0x06E4, 0x06E7, 0x06E8, 0x06EA, 0x06ED
    dword 0x070F, 0x070F, 0x0711, 0x0711, 0x0730, 0x074A, 0x07A6, 0x07B0
    dword 0x07EB, 0x07F3, 0x07FD, 0x07FD, 0x0816, 0x0819, 0x081B, 0x0823
    dword 0x0825, 0x0827, 0x0829, 0x082D, 0x0859, 0x085B, 0x0890, 0x0891
    dword 0x0898, 0x089F, 0x08CA, 0x0902, 0x093A, 0x093A, 0x093C, 0x093C
    dword 0x0941, 0x0948, 0x094D, 0x094D, 0x0951, 0x0957, 0x0962, 0x0963
    dword 0x0981, 0x0981, 0x09BC, 0x09BC, 0x09C1, 0x09C4, 0x09CD, 0x09CD
    dword 0x09E2, 0x09E3, 0x09FE, 0x09FE, 0x0A01, 0x0A02, 0x0A3C, 0x0A3C
    dword 0x0A41, 0x0A42, 0x0A47, 0x0A48, 0x0A4B, 0x0A4D, 0x0A51, 0x0A51
    dword 0x0A70, 0x0A71, 0x0A75, 0x0A75, 0x0A81, 0x0A82, 0x0ABC, 0x0ABC
    dword 0x0AC1, 0x0AC5, 0x0AC7, 0x0AC8, 0x0ACD, 0x0ACD, 0x0AE2, 0x0AE3
    dword 0x0AFA, 0x0AFF, 0x0B01, 0x0B01, 0x0B3C, 0x0B3C, 0x0B3F, 0x0B3F
    dword 0x0B41, 0x0B44, 0x0B4D, 0x0B4D, 0x0B55, 0x0B56, 0x0B62, 0x0B63
    dword 0x0B82, 0x0B82, 0x0BC0, 0x0BC0, 0x0BCD, 0x0BCD, 0x0C00, 0x0C00
    dword 0x0C04, 0x0C04, 0x0C3C, 0x0C3C, 0x0C3E, 0x0C40, 0x0C46, 0x0C48
    dword 0x0C4A, 0x0C4D, 0x0C55, 0x0C56, 0x0C62, 0x0C63, 0x0C81, 0x0C81
    dword 0x0CBC, 0x0CBC, 0x0CBF, 0x0CBF, 0x0CC6, 0x0CC6, 0x0CCC, 0x0CCD
    dword 0x0CE2, 0x0CE3, 0x0D00, 0x0D01, 0x0D3B, 0x0D3C, 0x0D41, 0x0D44
    dword 0x0D4D, 0x0D4D, 0x0D62, 0x0D63, 0x0D81, 0x0D81, 0x0DCA, 0x0DCA
    dword 0x0DD2, 0x0DD4, 0x0DD6, 0x0DD6, 0x0E31, 0x0E31, 0x0E34, 0x0E3A
    dword 0x0E47, 0x0E4E, 0x0EB1, 0x0EB1, 0x0EB4, 0x0EBC, 0x0EC8, 0x0ECE
    dword 0x0F18, 0x0F19, 0x0F35, 0x0F35, 0x0F37, 0x0F37, 0x0F39, 0x0F39
    dword 0x0F71, 0x0F7E, 0x0F80, 0x0F84, 0x0F86, 0x0F87, 0x0F8D, 0x0F97
    dword 0x0F99, 0x0FBC, 0x0FC6, 0x0FC6, 0x102D, 0x1030, 0x1032, 0x1037
    dword 0x1039, 0x103A, 0x103D, 0x103E, 0x1058, 0x1059, 0x105E, 0x1060
    dword 0x1071, 0x1074, 0x1082, 0x1082, 0x1085, 0x1086, 0x108D, 0x108D
    dword 0x109D, 0x109D, 0x1160, 0x11FF, 0x135D, 0x135F, 0x1712, 0x1714
    dword 0x1732, 0x1733, 0x1752, 0x1753, 0x1772, 0x1773, 0x17B4, 0x17B5
    dword 0x17B7, 0x17BD, 0x17C6, 0x17C6, 0x17C9, 0x17D3, 0x17DD, 0x17DD
    dword 0x180B, 0x180F, 0x1885, 0x1886, 0x18A9, 0x18A9, 0x1920, 0x1922
    dword 0x1927, 0x1928, 0x1932, 0x1932, 0x1939, 0x193B, 0x1A17, 0x1A18
    dword 0x1A1B, 0x1A1B, 0x1A56, 0x1A56, 0x1A58, 0x1A5E, 0x1A60, 0x1A60
    dword 0x1A62, 0x1A62, 0x1A65, 0x1A6C, 0x1A73, 0x1A7C, 0x1A7F, 0x1A7F
    dword 0x1AB0, 0x1ACE, 0x1B00, 0x1B03, 0x1B34, 0x1B34, 0x1B36, 0x1B3A
    dword 0x1B3C, 0x1B3C, 0x1B42, 0x1B42, 0x1B6B, 0x1B73, 0x1B80, 0x1B81
    dword 0x1BA2, 0x1BA5, 0x1BA8, 0x1BA9, 0x1BAB, 0x1BAD, 0x1BE6, 0x1BE6
    dword 0x1BE8, 0x1BE9, 0x1BED, 0x1BED, 0x1BEF, 0x1BF1, 0x1C2C, 0x1C33
    dword 0x1C36, 0x1C37, 0x1CD0, 0x1CD2, 0x1CD4, 0x1CE0, 0x1CE2, 0x1CE8
    dword 0x1CED, 0x1CED, 0x1CF4, 0x1CF4, 0x1CF8, 0x1CF9, 0x1DC0, 0x1DFF
    dword 0x200B, 0x200F, 0x202A, 0x202E, 0x2060, 0x2064, 0x2066, 0x206F
    dword 0x20D0, 0x20F0, 0x2CEF, 0x2CF1, 0x2D7F, 0x2D7F, 0x2DE0, 0x2DFF
    dword 0x302A, 0x302D, 0x3099, 0x309A, 0xA66F, 0xA672, 0xA674, 0xA67D
    dword 0xA69E, 0xA69F, 0xA6F0, 0xA6F1, 0xA802, 0xA802, 0xA806, 0xA806
    dword 0xA80B, 0xA80B, 0xA825, 0xA826, 0xA82C, 0xA82C, 0xA8C4, 0xA8C5
    dword 0xA8E0, 0xA8F1, 0xA8FF, 0xA8FF, 0xA926, 0xA92D, 0xA947, 0xA951
    dword 0xA980, 0xA982, 0xA9B3, 0xA9B3, 0xA9B6, 0xA9B9, 0xA9BC, 0xA9BD
    dword 0xA9E5, 0xA9E5, 0xAA29, 0xAA2E, 0xAA31, 0xAA32, 0xAA35, 0xAA36
    dword 0xAA43, 0xAA43, 0xAA4C, 0xAA4C, 0xAA7C, 0xAA7C, 0xAAB0, 0xAAB0
    dword 0xAAB2, 0xAAB4, 0xAAB7, 0xAAB8, 0xAABE, 0xAABF, 0xAAC1, 0xAAC1
    dword 0xAAEC, 0xAAED, 0xAAF6, 0xAAF6, 0xABE5, 0xABE5, 0xABE8, 0xABE8
    dword 0xABED, 0xABED, 0xFB1E, 0xFB1E, 0xFE00, 0xFE0F, 0xFE20, 0xFE2F
    dword 0xFEFF, 0xFEFF, 0xFFF9, 0xFFFB, 0x101FD, 0x101FD, 0x102E0, 0x102E0
    dword 0x10376, 0x1037A, 0x10A01, 0x10A03, 0x10A05, 0x10A06, 0x10A0C, 0x10A0F
    dword 0x10A38, 0x10A3A, 0x10A3F, 0x10A3F, 0x10AE5, 0x10AE6, 0x10D24, 0x10D27
    dword 0x10EAB, 0x10EAC, 0x10EFD, 0x10EFF, 0x10F46, 0x10F50, 0x10F82, 0x10F85
    dword 0x11001, 0x11001, 0x11038, 0x11046, 0x11070, 0x11070, 0x11073, 0x11074
    dword 0x1107F, 0x11081, 0x110B3, 0x110B6, 0x110B9, 0x110BA, 0x110BD, 0x110BD
    dword 0x110C2, 0x110C2, 0x110CD, 0x110CD, 0x11100, 0x11102, 0x11127, 0x1112B
    dword 0x1112D, 0x11134, 0x11173, 0x11173, 0x11180, 0x11181, 0x111B6, 0x111BE
    dword 0x111C9, 0x111CC, 0x111CF, 0x111CF, 0x1122F, 0x11231, 0x11234, 0x11234
    dword 0x11236, 0x11237, 0x1123E, 0x1123E, 0x11241, 0x11241, 0x112DF, 0x112DF
    dword 0x112E3, 0x112EA, 0x11300, 0x11301, 0x1133B, 0x1133C, 0x11340, 0x11340
    dword 0x11366, 0x1136C, 0x11370, 0x11374, 0x11438, 0x1143F, 0x11442, 0x11444
    dword 0x11446, 0x11446, 0x1145E, 0x1145E, 0x114B3, 0x114B8, 0x114BA, 0x114BA
    dword 0x114BF, 0x114C0, 0x114C2, 0x114C3, 0x115B2, 0x115B5, 0x115BC, 0x115BD
    dword 0x115BF, 0x115C0, 0x115DC, 0x115DD, 0x11633, 0x1163A, 0x1163D, 0x1163D
    dword 0x1163F, 0x11640, 0x116AB, 0x116AB, 0x116AD, 0x116AD, 0x116B0, 0x116B5
    dword 0x116B7, 0x116B7, 0x1171D, 0x1171F, 0x11722, 0x11725, 0x11727, 0x1172B
    dword 0x1182F, 0x11837, 0x11839, 0x1183A, 0x1193B, 0x1193C, 0x1193E, 0x1193E
    dword 0x11943, 0x11943, 0x119D4, 0x119D7, 0x119DA, 0x119DB, 0x119E0, 0x119E0
    dword 0x11A01, 0x11A0A, 0x11A33, 0x11A38, 0x11A3B, 0x11A3E, 0x11A47, 0x11A47
    dword 0x11A51, 0x11A56, 0x11A59, 0x11A5B, 0x11A8A, 0x11A96, 0x11A98, 0x11A99
    dword 0x11C30, 0x11C36, 0x11C38, 0x11C3D, 0x11C3F, 0x11C3F, 0x11C92, 0x11CA7
    dword 0x11CAA, 0x11CB0, 0x11CB2, 0x11CB3, 0x11CB5, 0x11CB6, 0x11D31, 0x11D36
    dword 0x11D3A, 0x11D3A, 0x11D3C, 0x11D3D, 0x11D3F, 0x11D45, 0x11D47, 0x11D47
    dword 0x11D90, 0x11D91, 0x11D95, 0x11D95, 0x11D97, 0x11D97, 0x11EF3, 0x11EF4
    dword 0x11F00, 0x11F01, 0x11F36, 0x11F3A, 0x11F40, 0x11F40, 0x11F42, 0x11F42
    dword 0x13430, 0x13440, 0x13447, 0x13455, 0x16AF0, 0x16AF4, 0x16B30, 0x16B36
    dword 0x16F4F, 0x16F4F, 0x16F8F, 0x16F92, 0x16FE4, 0x16FE4, 0x1BC9D, 0x1BC9E
    dword 0x1BCA0, 0x1BCA3, 0x1CF00, 0x1CF2D, 0x1CF30, 0x1CF46, 0x1D167, 0x1D169
    dword 0x1D173, 0x1D182, 0x1D185, 0x1D18B, 0x1D1AA, 0x1D1AD, 0x1D242, 0x1D244
    dword 0x1DA00, 0x1DA36, 0x1DA3B, 0x1DA6C, 0x1DA75, 0x1DA75, 0x1DA84, 0x1DA84
    dword 0x1DA9B, 0x1DA9F, 0x1DAA1, 0x1DAAF, 0x1E000, 0x1E006, 0x1E008, 0x1E018
    dword 0x1E01B, 0x1E021, 0x1E023, 0x1E024, 0x1E026, 0x1E02A, 0x1E08F, 0x1E08F
    dword 0x1E130, 0x1E136, 0x1E2AE, 0x1E2AE, 0x1E2EC, 0x1E2EF, 0x1E4EC, 0x1E4EF
    dword 0x1E8D0, 0x1E8D6, 0x1E944, 0x1E94A, 0xE0001, 0xE0001, 0xE0020, 0xE007F
    dword 0xE0100, 0xE01EF
assert $ - _wc_zero_tbl == _WC_ZERO_LEN * 8

// East Asian Wide & Fullwidth codepoints (checked after _wc_zero_tbl)
_wc_wide_tbl:
    dword 0x1100, 0x115F, 0x231A, 0x231B, 0x2329, 0x232A, 0x23E9, 0x23EC
    dword 0x23F0, 0x23F0, 0x23F3, 0x23F3, 0x25FD, 0x25FE, 0x2614, 0x2615
    dword 0x2648, 0x2653, 0x267F, 0x267F, 0x2693, 0x2693, 0x26A1, 0x26A1
    dword 0x26AA, 0x26AB, 0x26BD, 0x26BE, 0x26C4, 0x26C5, 0x26CE, 0x26CE
    dword 0x26D4, 0x26D4, 0x26EA, 0x26EA, 0x26F2, 0x26F3, 0x26F5, 0x26F5
    dword 0x26FA, 0x26FA, 0x26FD, 0x26FD, 0x2705, 0x2705, 0x270A, 0x270B
    dword 0x2728, 0x2728, 0x274C, 0x274C, 0x274E, 0x274E, 0x2753, 0x2755
    dword 0x2757, 0x2757, 0x2795, 0x2797, 0x27B0, 0x27B0, 0x27BF, 0x27BF
    dword 0x2B1B, 0x2B1C, 0x2B50, 0x2B50, 0x2B55, 0x2B55, 0x2E80, 0x2E99
    dword 0x2E9B, 0x2EF3, 0x2F00, 0x2FD5, 0x2FF0, 0x2FFB, 0x3000, 0x303E
    dword 0x3041, 0x3096, 0x3099, 0x30FF, 0x3105, 0x312F, 0x3131, 0x318E
    dword 0x3190, 0x31E3, 0x31F0, 0x321E, 0x3220, 0x3247, 0x3250, 0x4DBF
    dword 0x4E00, 0xA48C, 0xA490, 0xA4C6, 0xA960, 0xA97C, 0xAC00, 0xD7A3
    dword 0xF900, 0xFAFF, 0xFE10, 0xFE19, 0xFE30, 0xFE52, 0xFE54, 0xFE66
    dword 0xFE68, 0xFE6B, 0xFF01, 0xFF60, 0xFFE0, 0xFFE6, 0x16FE0, 0x16FE4
    dword 0x16FF0, 0x16FF1, 0x17000, 0x187F7, 0x18800, 0x18CD5, 0x18D00, 0x18D08
    dword 0x1AFF0, 0x1AFF3, 0x1AFF5, 0x1AFFB, 0x1AFFD, 0x1AFFE, 0x1B000, 0x1B122
    dword 0x1B132, 0x1B132, 0x1B150, 0x1B152, 0x1B155, 0x1B155, 0x1B164, 0x1B167
    dword 0x1B170, 0x1B2FB, 0x1F004, 0x1F004, 0x1F0CF, 0x1F0CF, 0x1F18E, 0x1F18E
    dword 0x1F191, 0x1F19A, 0x1F200, 0x1F202, 0x1F210, 0x1F23B, 0x1F240, 0x1F248
    dword 0x1F250, 0x1F251, 0x1F260, 0x1F265, 0x1F300, 0x1F320, 0x1F32D, 0x1F335
    dword 0x1F337, 0x1F37C, 0x1F37E, 0x1F393, 0x1F3A0, 0x1F3CA, 0x1F3CF, 0x1F3D3
    dword 0x1F3E0, 0x1F3F0, 0x1F3F4, 0x1F3F4, 0x1F3F8, 0x1F43E, 0x1F440, 0x1F440
    dword 0x1F442, 0x1F4FC, 0x1F4FF, 0x1F53D, 0x1F54B, 0x1F54E, 0x1F550, 0x1F567
    dword 0x1F57A, 0x1F57A, 0x1F595, 0x1F596, 0x1F5A4, 0x1F5A4, 0x1F5FB, 0x1F64F
    dword 0x1F680, 0x1F6C5, 0x1F6CC, 0x1F6CC, 0x1F6D0, 0x1F6D2, 0x1F6D5, 0x1F6D7
    dword 0x1F6DC, 0x1F6DF, 0x1F6EB, 0x1F6EC, 0x1F6F4, 0x1F6FC, 0x1F7E0, 0x1F7EB
    dword 0x1F7F0, 0x1F7F0, 0x1F90C, 0x1F93A, 0x1F93C, 0x1F945, 0x1F947, 0x1F9FF
    dword 0x1FA70, 0x1FA7C, 0x1FA80, 0x1FA88, 0x1FA90, 0x1FABD, 0x1FABF, 0x1FAC5
    dword 0x1FACE, 0x1FADB, 0x1FAE0, 0x1FAE8, 0x1FAF0, 0x1FAF8, 0x20000, 0x2FFFD
    dword 0x30000, 0x3FFFD
assert $ - _wc_wide_tbl == _WC_WIDE_LEN * 8

end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// Initialize or reset a caller-owned Utf8State (NULL-safe, 4-byte aligned stores)
utf8_init:
    do
        let st @ abi.arg0, z @ abi.arg1
        if st ~= 0 then
            z = 0
            mem32[st + Utf8State.cp] = z:32
            mem32[st + Utf8State.need] = z:32
        end
        ret
    end

// Streaming RFC 3629 UTF-8 byte decoder.
// Returns: codepoint (0..0x10FFFF), -1 (need more bytes), or 0xFFFD (invalid sequence).
utf8_feed:
    do
        let st @ abi.arg0, b @ abi.arg1
        let need @ abi.arg2, cp @ abi.arg3
        let lo @ abi.arg4, hi @ abi.arg5
        let tmp @ abi.t0
        let r0 @ abi.ret0

        if st == 0 then
            r0 = 0xFFFD
            ret
        end

        b &= 0xFF
        need = mem8[st + Utf8State.need]
        if need == 0 then
            if b <u 0x80 then
                r0 = b
                ret
            end
            if b >=u 0xC2 then
                if b <=u 0xDF then
                    cp = b
                    cp &= 0x1F
                    mem32[st + Utf8State.cp] = cp:32
                    tmp = 1
                    mem8[st + Utf8State.need] = tmp
                    tmp = 0x80
                    mem8[st + Utf8State.lo_bound] = tmp
                    tmp = 0xBF
                    mem8[st + Utf8State.hi_bound] = tmp
                    r0 = -1
                    ret
                end
            end
            if b >=u 0xE0 then
                if b <=u 0xEF then
                    cp = b
                    cp &= 0x0F
                    mem32[st + Utf8State.cp] = cp:32
                    tmp = 2
                    mem8[st + Utf8State.need] = tmp
                    lo = 0x80
                    hi = 0xBF
                    if b == 0xE0 then
                        lo = 0xA0
                    elseif b == 0xED then
                        hi = 0x9F
                    end
                    mem8[st + Utf8State.lo_bound] = lo
                    mem8[st + Utf8State.hi_bound] = hi
                    r0 = -1
                    ret
                end
            end
            if b >=u 0xF0 then
                if b <=u 0xF4 then
                    cp = b
                    cp &= 0x07
                    mem32[st + Utf8State.cp] = cp:32
                    tmp = 3
                    mem8[st + Utf8State.need] = tmp
                    lo = 0x80
                    hi = 0xBF
                    if b == 0xF0 then
                        lo = 0x90
                    elseif b == 0xF4 then
                        hi = 0x8F
                    end
                    mem8[st + Utf8State.lo_bound] = lo
                    mem8[st + Utf8State.hi_bound] = hi
                    r0 = -1
                    ret
                end
            end
            r0 = 0xFFFD
            ret
        end

        // need > 0: expecting continuation byte in [lo_bound, hi_bound]
        lo = mem8[st + Utf8State.lo_bound]
        hi = mem8[st + Utf8State.hi_bound]
        if b <u lo then
            tmp = 0
            mem32[st + Utf8State.cp] = tmp:32
            mem32[st + Utf8State.need] = tmp:32
            r0 = 0xFFFD
            ret
        end
        if b >u hi then
            tmp = 0
            mem32[st + Utf8State.cp] = tmp:32
            mem32[st + Utf8State.need] = tmp:32
            r0 = 0xFFFD
            ret
        end

        cp = mem32[st + Utf8State.cp]
        cp <<= 6
        tmp = b
        tmp &= 0x3F
        cp |= tmp
        need -= 1
        if need == 0 then
            tmp = 0
            mem32[st + Utf8State.cp] = tmp:32
            mem32[st + Utf8State.need] = tmp:32
            r0 = cp
            ret
        end

        mem32[st + Utf8State.cp] = cp:32
        mem8[st + Utf8State.need] = need
        tmp = 0x80
        mem8[st + Utf8State.lo_bound] = tmp
        tmp = 0xBF
        mem8[st + Utf8State.hi_bound] = tmp
        r0 = -1
        ret
    end

// Streaming RFC 3629 UTF-8 byte decoder with WHATWG resync.
// Returns: (result, consumed). On continuation mismatch, resets state and returns (0xFFFD, 0).
utf8_feed_resync:
    do
        let st @ abi.arg0, b @ abi.arg1
        let need @ abi.arg2, cp @ abi.arg3
        let lo @ abi.arg4, hi @ abi.arg5
        let tmp @ abi.t0
        let r0 @ abi.ret0, r1 @ abi.ret1

        if st == 0 then
            r0 = 0xFFFD
            r1 = 1
            ret
        end

        b &= 0xFF
        need = mem8[st + Utf8State.need]
        if need == 0 then
            if b <u 0x80 then
                r0 = b
                r1 = 1
                ret
            end
            if b >=u 0xC2 then
                if b <=u 0xDF then
                    cp = b
                    cp &= 0x1F
                    mem32[st + Utf8State.cp] = cp:32
                    tmp = 1
                    mem8[st + Utf8State.need] = tmp
                    tmp = 0x80
                    mem8[st + Utf8State.lo_bound] = tmp
                    tmp = 0xBF
                    mem8[st + Utf8State.hi_bound] = tmp
                    r0 = -1
                    r1 = 1
                    ret
                end
            end
            if b >=u 0xE0 then
                if b <=u 0xEF then
                    cp = b
                    cp &= 0x0F
                    mem32[st + Utf8State.cp] = cp:32
                    tmp = 2
                    mem8[st + Utf8State.need] = tmp
                    lo = 0x80
                    hi = 0xBF
                    if b == 0xE0 then
                        lo = 0xA0
                    elseif b == 0xED then
                        hi = 0x9F
                    end
                    mem8[st + Utf8State.lo_bound] = lo
                    mem8[st + Utf8State.hi_bound] = hi
                    r0 = -1
                    r1 = 1
                    ret
                end
            end
            if b >=u 0xF0 then
                if b <=u 0xF4 then
                    cp = b
                    cp &= 0x07
                    mem32[st + Utf8State.cp] = cp:32
                    tmp = 3
                    mem8[st + Utf8State.need] = tmp
                    lo = 0x80
                    hi = 0xBF
                    if b == 0xF0 then
                        lo = 0x90
                    elseif b == 0xF4 then
                        hi = 0x8F
                    end
                    mem8[st + Utf8State.lo_bound] = lo
                    mem8[st + Utf8State.hi_bound] = hi
                    r0 = -1
                    r1 = 1
                    ret
                end
            end
            r0 = 0xFFFD
            r1 = 1
            ret
        end

        // need > 0: expecting continuation byte in [lo_bound, hi_bound]
        lo = mem8[st + Utf8State.lo_bound]
        hi = mem8[st + Utf8State.hi_bound]
        if b <u lo then
            tmp = 0
            mem32[st + Utf8State.cp] = tmp:32
            mem32[st + Utf8State.need] = tmp:32
            r0 = 0xFFFD
            r1 = 0
            ret
        end
        if b >u hi then
            tmp = 0
            mem32[st + Utf8State.cp] = tmp:32
            mem32[st + Utf8State.need] = tmp:32
            r0 = 0xFFFD
            r1 = 0
            ret
        end

        cp = mem32[st + Utf8State.cp]
        cp <<= 6
        tmp = b
        tmp &= 0x3F
        cp |= tmp
        need -= 1
        if need == 0 then
            tmp = 0
            mem32[st + Utf8State.cp] = tmp:32
            mem32[st + Utf8State.need] = tmp:32
            r0 = cp
            r1 = 1
            ret
        end

        mem32[st + Utf8State.cp] = cp:32
        mem8[st + Utf8State.need] = need
        tmp = 0x80
        mem8[st + Utf8State.lo_bound] = tmp
        tmp = 0xBF
        mem8[st + Utf8State.hi_bound] = tmp
        r0 = -1
        r1 = 1
        ret
    end

// Flush incomplete UTF-8 sequence at EOF.
// Returns -1 if idle/NULL, or 0xFFFD (and resets state) if truncated sequence was pending.
utf8_flush:
    do
        let st @ abi.arg0, tmp @ abi.arg1
        let r0 @ abi.ret0

        if st == 0 then
            r0 = -1
            ret
        end
        tmp = mem8[st + Utf8State.need]
        if tmp == 0 then
            r0 = -1
            ret
        end
        tmp = 0
        mem32[st + Utf8State.cp] = tmp:32
        mem32[st + Utf8State.need] = tmp:32
        r0 = 0xFFFD
        ret
    end

// Encode a Unicode scalar value to UTF-8 (1..4 bytes).
// Returns 0 (without writing) on NULL out_buf, surrogate (0xD800..0xDFFF), or cp > 0x10FFFF.
utf8_encode:
    do
        let cp @ abi.arg0, dst @ abi.arg1
        let tmp @ abi.arg2
        let r0 @ abi.ret0

        if dst == 0 then
            r0 = 0
            ret
        end

        cp <<= 32
        cp >>= 32

        if cp <u 0x80 then
            mem8[dst] = cp
            r0 = 1
            ret
        end

        if cp <u 0x800 then
            tmp = cp
            tmp >>= 6
            tmp |= 0xC0
            mem8[dst] = tmp
            tmp = cp
            tmp &= 0x3F
            tmp |= 0x80
            mem8[dst + 1] = tmp
            r0 = 2
            ret
        end

        tmp = cp
        tmp >>= 16
        if tmp == 0 then
            tmp = cp
            tmp >>= 11
            if tmp == 0x1B then
                r0 = 0
                ret
            end
            tmp = cp
            tmp >>= 12
            tmp |= 0xE0
            mem8[dst] = tmp
            tmp = cp
            tmp >>= 6
            tmp &= 0x3F
            tmp |= 0x80
            mem8[dst + 1] = tmp
            tmp = cp
            tmp &= 0x3F
            tmp |= 0x80
            mem8[dst + 2] = tmp
            r0 = 3
            ret
        end

        if tmp <=u 0x10 then
            tmp = cp
            tmp >>= 18
            tmp |= 0xF0
            mem8[dst] = tmp
            tmp = cp
            tmp >>= 12
            tmp &= 0x3F
            tmp |= 0x80
            mem8[dst + 1] = tmp
            tmp = cp
            tmp >>= 6
            tmp &= 0x3F
            tmp |= 0x80
            mem8[dst + 2] = tmp
            tmp = cp
            tmp &= 0x3F
            tmp |= 0x80
            mem8[dst + 3] = tmp
            r0 = 4
            ret
        end

        r0 = 0
        ret
    end

// Bounded UTF-8 encoder: checks needed <= cap before writing any byte.
// Returns 0 (leaving out_buf untouched) on NULL out_buf, invalid cp, or insufficient cap.
utf8_encode_bounded:
    do
        let cp @ abi.arg0, dst @ abi.arg1, cap @ abi.arg2
        let tmp @ abi.arg3
        let r0 @ abi.ret0

        if dst == 0 then
            r0 = 0
            ret
        end

        cp <<= 32
        cp >>= 32

        if cp <u 0x80 then
            if cap <u 1 then
                r0 = 0
                ret
            end
            mem8[dst] = cp
            r0 = 1
            ret
        end

        if cp <u 0x800 then
            if cap <u 2 then
                r0 = 0
                ret
            end
            tmp = cp
            tmp >>= 6
            tmp |= 0xC0
            mem8[dst] = tmp
            tmp = cp
            tmp &= 0x3F
            tmp |= 0x80
            mem8[dst + 1] = tmp
            r0 = 2
            ret
        end

        tmp = cp
        tmp >>= 16
        if tmp == 0 then
            tmp = cp
            tmp >>= 11
            if tmp == 0x1B then
                r0 = 0
                ret
            end
            if cap <u 3 then
                r0 = 0
                ret
            end
            tmp = cp
            tmp >>= 12
            tmp |= 0xE0
            mem8[dst] = tmp
            tmp = cp
            tmp >>= 6
            tmp &= 0x3F
            tmp |= 0x80
            mem8[dst + 1] = tmp
            tmp = cp
            tmp &= 0x3F
            tmp |= 0x80
            mem8[dst + 2] = tmp
            r0 = 3
            ret
        end

        if tmp <=u 0x10 then
            if cap <u 4 then
                r0 = 0
                ret
            end
            tmp = cp
            tmp >>= 18
            tmp |= 0xF0
            mem8[dst] = tmp
            tmp = cp
            tmp >>= 12
            tmp &= 0x3F
            tmp |= 0x80
            mem8[dst + 1] = tmp
            tmp = cp
            tmp >>= 6
            tmp &= 0x3F
            tmp |= 0x80
            mem8[dst + 2] = tmp
            tmp = cp
            tmp &= 0x3F
            tmp |= 0x80
            mem8[dst + 3] = tmp
            r0 = 4
            ret
        end

        r0 = 0
        ret
    end

// Terminal display column width (0, 1, or 2) for a Unicode codepoint.
// Single inline binary-search loop in-register over _wc_zero_tbl then _wc_wide_tbl.
unicode_wcwidth:
    do
        let cp @ abi.arg0, tbl @ abi.arg1
        let lo @ abi.arg2, hi @ abi.arg3
        let ret_val @ abi.arg4, mid @ abi.arg5
        let off @ abi.t0, val @ abi.t1
        let r0 @ abi.ret0

        cp <<= 32
        cp >>= 32

        if cp <u 0x20 then
            r0 = 0
            ret
        end
        if cp <u 0x7F then
            r0 = 1
            ret
        end
        if cp <=u 0x9F then
            r0 = 0
            ret
        end
        val = cp
        val >>= 16
        if val >u 0x10 then
            r0 = 0
            ret
        end

        addr.near @tbl, _wc_zero_tbl
        lo = 0
        hi = _WC_ZERO_LEN
        ret_val = 0
        while ret_val <=u 2 do
            while lo <u hi do
                mid = hi
                mid -= lo
                mid >>= 1
                mid += lo
                off = mid
                off <<= 3
                off += tbl
                val = mem32[off]
                if cp <u val then
                    hi = mid
                else
                    val = mem32[off + 4]
                    if cp >u val then
                        lo = mid
                        lo += 1
                    else
                        r0 = ret_val
                        ret
                    end
                end
            end
            if ret_val == 2 then
                break
            end
            addr.near @tbl, _wc_wide_tbl
            lo = 0
            hi = _WC_WIDE_LEN
            ret_val = 2
        end

        r0 = 1
        ret
    end

// Transcode UTF-16LE bytes to UTF-8 bytes (no implicit NUL).
// Strips a single leading LE BOM (0xFF 0xFE) only; preserves mid-stream U+FEFF.
utf16le_to_utf8:
    do
        let is_be @ abi.arg4
        is_be = 0
        tail_invoke _utf16_to_utf8
    end

// Transcode UTF-16BE bytes to UTF-8 bytes (no implicit NUL).
// Strips a single leading BE BOM (0xFE 0xFF) only; preserves mid-stream U+FEFF.
utf16be_to_utf8:
    do
        let is_be @ abi.arg4
        is_be = 1
        tail_invoke _utf16_to_utf8
    end

// Shared UTF-16LE/BE -> UTF-8 transcoder (is_be: 0 = LE, 1 = BE).
// Replaces isolated surrogates and trailing odd byte with U+FFFD; never writes partial UTF-8.
_utf16_to_utf8:
    do
        let src_in @ abi.arg0, rem_in @ abi.arg1, dst_in @ abi.arg2, cap_in @ abi.arg3, be_in @ abi.arg4
        let src @ abi.s0, rem @ abi.s1, dst @ abi.s2, cap @ abi.s3, written @ abi.s4, is_be @ abi.s5
        let cp @ abi.arg0, u2 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0

        if src_in == 0 then
            r0 = 0
            ret
        end
        if rem_in == 0 then
            r0 = 0
            ret
        end
        if dst_in == 0 then
            r0 = 0
            ret
        end
        if cap_in == 0 then
            r0 = 0
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            src = src_in
            rem = rem_in
            dst = dst_in
            cap = cap_in
            written = 0
            is_be = be_in

            // Strip a single leading matching BOM (U+FEFF) at stream start only
            if rem >=u 2 then
                if is_be == 0 then
                    t0 = mem8[src]
                    t1 = mem8[src + 1]
                    t1 <<= 8
                    t0 |= t1
                else
                    t0 = mem8[src]
                    t0 <<= 8
                    t1 = mem8[src + 1]
                    t0 |= t1
                end
                movi @t1, 0xFEFF
                if t0 == t1 then
                    src += 2
                    rem -= 2
                end
            end

            while rem ~= 0 do
                if rem <u 2 then
                    // Trailing odd byte -> U+FFFD
                    movi @cp, 0xFFFD
                    src += 1
                    rem -= 1
                else
                    if is_be == 0 then
                        cp = mem8[src]
                        t0 = mem8[src + 1]
                        t0 <<= 8
                        cp |= t0
                    else
                        cp = mem8[src]
                        cp <<= 8
                        t0 = mem8[src + 1]
                        cp |= t0
                    end
                    src += 2
                    rem -= 2

                    // Surrogate check: high = 0xD800..0xDBFF (>>10 == 0x36), low = 0xDC00..0xDFFF (>>10 == 0x37)
                    t0 = cp
                    t0 >>= 10
                    if t0 == 0x36 then
                        if rem >=u 2 then
                            if is_be == 0 then
                                u2 = mem8[src]
                                t1 = mem8[src + 1]
                                t1 <<= 8
                                u2 |= t1
                            else
                                u2 = mem8[src]
                                u2 <<= 8
                                t1 = mem8[src + 1]
                                u2 |= t1
                            end
                            t1 = u2
                            t1 >>= 10
                            if t1 == 0x37 then
                                src += 2
                                rem -= 2
                                movi @t0, 0xD800
                                cp -= t0
                                cp <<= 10
                                movi @t0, 0xDC00
                                u2 -= t0
                                cp += u2
                                movi @t0, 0x10000
                                cp += t0
                            else
                                // Isolated high surrogate: emit U+FFFD and reprocess u2
                                movi @cp, 0xFFFD
                            end
                        else
                            movi @cp, 0xFFFD
                        end
                    elseif t0 == 0x37 then
                        // Isolated low surrogate
                        movi @cp, 0xFFFD
                    end
                end

                // cp is already in abi.arg0; encode bounded (never writes partial UTF-8)
                u2 = dst
                a2 = cap
                invoke utf8_encode_bounded
                if r0 == 0 then
                    break
                end
                dst += r0
                cap -= r0
                written += r0
            end

            r0 = written
        end
        ret
    end

// Transcode UTF-8 bytes to UTF-16LE bytes (no implicit NUL).
// Uses strict RFC 3629 / WHATWG resync decoding; invalid/truncated sequences emit U+FFFD (0xFD 0xFF).
// Never writes a partial code unit or lone high surrogate.
utf8_to_utf16le:
    do
        let src_in @ abi.arg0, rem_in @ abi.arg1, dst_in @ abi.arg2, cap_in @ abi.arg3
        let src @ abi.s0, rem @ abi.s1, dst @ abi.s2, cap @ abi.s3, written @ abi.s4, stopped @ abi.s5
        let a0 @ abi.arg0, a1 @ abi.arg1
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1

        if src_in == 0 then
            r0 = 0
            ret
        end
        if rem_in == 0 then
            r0 = 0
            ret
        end
        if dst_in == 0 then
            r0 = 0
            ret
        end
        if cap_in == 0 then
            r0 = 0
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(st: u8[8]), align 16
            src = src_in
            rem = rem_in
            dst = dst_in
            cap = cap_in
            written = 0
            stopped = 0

            addr_stack @a0, frame.st
            invoke utf8_init

            while rem ~= 0 do
                addr_stack @a0, frame.st
                a1 = mem8[src]
                invoke utf8_feed_resync
                if r1 ~= 0 then
                    src += 1
                    rem -= 1
                end

                movi @t0, -1
                if r0 ~= t0 then
                    movi @t0, 0x10000
                    if r0 <u t0 then
                        if cap <u 2 then
                            stopped = 1
                            break
                        end
                        t0 = r0
                        t0 &= 0xFF
                        mem8[dst] = t0
                        t0 = r0
                        t0 >>= 8
                        t0 &= 0xFF
                        mem8[dst + 1] = t0
                        dst += 2
                        cap -= 2
                        written += 2
                    else
                        if cap <u 4 then
                            stopped = 1
                            break
                        end
                        r0 -= t0
                        t0 = r0
                        t0 >>= 10
                        movi @t1, 0xD800
                        t0 |= t1
                        t1 = t0
                        t1 &= 0xFF
                        mem8[dst] = t1
                        t0 >>= 8
                        t0 &= 0xFF
                        mem8[dst + 1] = t0

                        t0 = r0
                        movi @t1, 0x3FF
                        t0 &= t1
                        movi @t1, 0xDC00
                        t0 |= t1
                        t1 = t0
                        t1 &= 0xFF
                        mem8[dst + 2] = t1
                        t0 >>= 8
                        t0 &= 0xFF
                        mem8[dst + 3] = t0
                        dst += 4
                        cap -= 4
                        written += 4
                    end
                end
            end

            if stopped == 0 then
                addr_stack @a0, frame.st
                invoke utf8_flush
                movi @t0, -1
                if r0 ~= t0 then
                    if cap >=u 2 then
                        t0 = 0xFD
                        mem8[dst] = t0
                        t0 = 0xFF
                        mem8[dst + 1] = t0
                        written += 2
                    end
                end
            end

            r0 = written
        end
        ret
    end

end
