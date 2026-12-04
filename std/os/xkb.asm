// std/os/xkb.asm — Layer 1: Freestanding Dual-Arch XKB v1 Keymap Compiler & Lookup
// Dependencies: none (zero imports, zero syscalls, zero mutable globals, 0 bytes emitted on import)
// Portable dual-arch (`sysv_x64`, `aapcs64`), 100% pure `do ... end`, Hydro-annotated.
// Regions: rodata (align=8), text (align=16)
//
// Compiles the XKB v1 keymap text string sent by Wayland compositors over wl_keyboard.keymap:
//   - xkb_keycodes : `<TAG> = <num>;` (evdev = num - 8) and `alias <A> = <B>;`
//   - xkb_types    : `type "NAME" { modifiers = ...; map[...] = LevelN; };`
//   - xkb_symbols  : `key <TAG> { type="...", type[GroupN]="...", symbols[GroupN]=[...] };`
//                    and `modifier_map <Mod> { <TAG>, ... };`
// Stores standard raw X11 keysyms (u32) across 256 evdev keys x 4 groups x 4 shift levels.

if_arch x86
    bits 64
end

// ---- Limits ----

XKB_MAX_KEYS     = 256
XKB_MAX_GROUPS   = 4
XKB_MAX_LEVELS   = 4
XKB_MAX_TYPES    = 32
XKB_MAX_MAP_ENTS = 16
XKB_MAX_ALIASES  = 64

// ---- Modifier Bitmasks ----

XKB_MOD_SHIFT    = 1
XKB_MOD_LOCK     = 2
XKB_MOD_CTRL     = 4
XKB_MOD_MOD1     = 8            // Alt
XKB_MOD_MOD2     = 16           // NumLock
XKB_MOD_MOD3     = 32           // LevelFive
XKB_MOD_MOD4     = 64           // Super
XKB_MOD_MOD5     = 128          // AltGr / LevelThree

// ---- Standard X11 Keysym Constants ----

XKB_KEY_NoSymbol     = 0x0000
XKB_KEY_BackSpace    = 0xFF08
XKB_KEY_Tab          = 0xFF09
XKB_KEY_Return       = 0xFF0D
XKB_KEY_Escape       = 0xFF1B
XKB_KEY_Delete       = 0xFFFF
XKB_KEY_Home         = 0xFF50
XKB_KEY_Left         = 0xFF51
XKB_KEY_Up           = 0xFF52
XKB_KEY_Right        = 0xFF53
XKB_KEY_Down         = 0xFF54
XKB_KEY_Page_Up      = 0xFF55
XKB_KEY_Page_Down    = 0xFF56
XKB_KEY_End          = 0xFF57
XKB_KEY_Insert       = 0xFF63
XKB_KEY_ISO_Left_Tab = 0xFE20
XKB_KEY_F1           = 0xFFBE
XKB_KEY_F2           = 0xFFBF
XKB_KEY_F3           = 0xFFC0
XKB_KEY_F4           = 0xFFC1
XKB_KEY_F5           = 0xFFC2
XKB_KEY_F6           = 0xFFC3
XKB_KEY_F7           = 0xFFC4
XKB_KEY_F8           = 0xFFC5
XKB_KEY_F9           = 0xFFC6
XKB_KEY_F10          = 0xFFC7
XKB_KEY_F11          = 0xFFC8
XKB_KEY_F12          = 0xFFC9
XKB_KEY_EuroSign     = 0x20AC

// ---- Struct Definitions ----

struct XkbType, layout=c
    name_hash: u32              // +0  FNV-1a 32-bit hash of type name
    mod_mask:  u8               // +4  active modifier mask
    map_cnt:   u8               // +5  number of map[] entries (0..16)
    _pad:      u16              // +6
    map_mods:  u8[16]           // +8..23
    map_lvl:   u8[16]           // +24..39 (0..3)
end

assert XkbType.SIZE      == 40
assert XkbType.ALIGN     == 4
assert XkbType.name_hash == 0
assert XkbType.mod_mask  == 4
assert XkbType.map_cnt   == 5
assert XkbType._pad      == 6
assert XkbType.map_mods  == 8
assert XkbType.map_lvl   == 24

struct XkbKeymap, layout=c
    valid:    u32               // +0      1 if compiled keymap is active
    type_cnt: u32               // +4      number of parsed xkb_types (0..32)
    kc_tag:   u32[256]          // +8      packed 4-byte keycode name tag per evdev (0..255)
    mod_map:  u8[256]           // +1032   modifier_map bitmask per evdev
    key_type: u8[1024]          // +1288   type index per [evdev*4 + grp] (0xFF = auto)
    syms:     u32[4096]         // +2312   raw X11 keysym per [evdev*16 + grp*4 + lvl]
    types:    u8[1280]          // +18696  XkbType[32] (32 * 40 = 1280)
end

assert XkbKeymap.SIZE     == 19976
assert XkbKeymap.ALIGN    == 4
assert XkbKeymap.valid    == 0
assert XkbKeymap.type_cnt == 4
assert XkbKeymap.kc_tag   == 8
assert XkbKeymap.mod_map  == 1032
assert XkbKeymap.key_type == 1288
assert XkbKeymap.syms     == 2312
assert XkbKeymap.types    == 18696

// ---- Public Contracts ----

// hydro: function xkb_compile(km: *XkbKeymap, text: *const u8, len: usize): bool
contract xkb_compile
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 768
    stack_net 0
end

// hydro: function xkb_lookup_group(km: *const XkbKeymap, evdev_key: u32, mods: u32, group: u32): u32
contract xkb_lookup_group
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function xkb_lookup(km: *const XkbKeymap, evdev_key: u32, mods: u32): u32
contract xkb_lookup
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function xkb_parse_keysym(ptr: *const u8, len: usize): u32
contract xkb_parse_keysym
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function xkb_keysym_to_unicode(keysym: u32): u32
contract xkb_keysym_to_unicode
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function xkb_sym_to_canon_evdev(keysym: u32): u32
contract xkb_sym_to_canon_evdev
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// ---- Internal Contracts ----

contract _xkb_fnv1a
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _xkb_mod_name_bit
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _xkb_skip_ws_and_comments
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _xkb_pack_tag
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _xkb_resolve_tag
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _xkb_pass1_keycodes
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

contract _xkb_pass2_types
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

contract _xkb_pass3_symbols
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

// ============================================================================
// Read-Only Tables
// ============================================================================

region rodata, align=8

XKB_SYM_TABLE_LEN = 236

xkb_sym_table:
    dword 0x005757EA, 0x007D    // braceright
    dword 0x00C6075A, 0xFF67    // Menu
    dword 0x017B1375, 0x00EC    // igrave
    dword 0x0274001E, 0xFE53    // dead_tilde
    dword 0x0295CDDF, 0xFE5C    // dead_ogonek
    dword 0x0415D01E, 0x003B    // semicolon
    dword 0x04A57FC2, 0xFF0B    // Clear
    dword 0x061F65DA, 0xFF89    // KP_Tab
    dword 0x0662CA1F, 0xFFE6    // Shift_Lock
    dword 0x06D5A845, 0x003F    // question
    dword 0x06DDDC6C, 0xFF08    // BackSpace
    dword 0x0753271C, 0x00D0    // ETH
    dword 0x085186C4, 0xFF9D    // KP_Begin
    dword 0x08ADA7ED, 0x00C0    // Agrave
    dword 0x0BD2AF00, 0xFFC6    // F9
    dword 0x0CD2B093, 0xFFC5    // F8
    dword 0x0DA6E3A2, 0x00FE    // thorn
    dword 0x0F317948, 0xFF63    // Insert
    dword 0x10FCC31A, 0x00F3    // oacute
    dword 0x12C4E810, 0x00DD    // Yacute
    dword 0x13D2BB98, 0xFFBE    // F1
    dword 0x156E2EBE, 0x00CA    // Ecircumflex
    dword 0x15D2BEBE, 0xFFC0    // F3
    dword 0x16D2C051, 0xFFBF    // F2
    dword 0x17D2C1E4, 0xFFC2    // F5
    dword 0x1836FDEC, 0xFFE1    // Shift_L
    dword 0x18D2C377, 0xFFC1    // F4
    dword 0x19D2C50A, 0xFFC4    // F7
    dword 0x1AD2C69D, 0xFFC3    // F6
    dword 0x1C2F227D, 0xFE11    // ISO_Level5_Shift
    dword 0x1C640133, 0xFFE4    // Control_R
    dword 0x1D5D1B7D, 0x00C4    // Adiaeresis
    dword 0x1E3655BA, 0xFF96    // KP_Left
    dword 0x1E9E9F85, 0xFF53    // Right
    dword 0x1F34DBA0, 0xFF9A    // KP_Page_Up
    dword 0x20607446, 0x00E5    // aring
    dword 0x216B57B8, 0x003C    // less
    dword 0x22EF41F0, 0x00FD    // yacute
    dword 0x243DBAB7, 0x00AC    // notsign
    dword 0x24FCE6CA, 0x005B    // bracketleft
    dword 0x2523C17F, 0x00B1    // plusminus
    dword 0x27D519AB, 0x00C6    // AE
    dword 0x281F6D55, 0x00A6    // brokenbar
    dword 0x28770CBA, 0x00B2    // twosuperior
    dword 0x28B1494D, 0x0021    // exclam
    dword 0x29A34625, 0x00CF    // Idiaeresis
    dword 0x29E632F6, 0xFF97    // KP_Up
    dword 0x2BD2F7A0, 0x00ED    // iacute
    dword 0x2D2DF8B1, 0x00F9    // ugrave
    dword 0x2DDF564C, 0x00DA    // Uacute
    dword 0x2E37208E, 0xFFE2    // Shift_R
    dword 0x2E41D895, 0x00CC    // Igrave
    dword 0x2F7508EF, 0x003D    // equal
    dword 0x311E5C43, 0xFE59    // dead_doubleacute
    dword 0x32CC8140, 0xFFEE    // Hyper_R
    dword 0x34FDBABD, 0x005F    // underscore
    dword 0x351250C2, 0x00E2    // acircumflex
    dword 0x351E6E62, 0x00C2    // Acircumflex
    dword 0x3553E285, 0x0020    // space
    dword 0x357E6218, 0x00C1    // Aacute
    dword 0x365CA335, 0x00FF    // ydiaeresis
    dword 0x38084541, 0x00CB    // Ediaeresis
    dword 0x390AF8F5, 0x00BB    // guillemotright
    dword 0x3A0A5EAF, 0xFF80    // KP_Space
    dword 0x3A2F0D1E, 0xFF58    // Begin
    dword 0x3A64306D, 0xFFE3    // Control_L
    dword 0x3CA109B1, 0x00DC    // Udiaeresis
    dword 0x3EC1A9E7, 0x00D2    // Ograve
    dword 0x3F23BC73, 0xFF0A    // Linefeed
    dword 0x4235DA1E, 0x00EA    // ecircumflex
    dword 0x42F35940, 0xFF52    // Up
    dword 0x43A67012, 0x00BD    // onehalf
    dword 0x43E9CAF7, 0xFF8D    // KP_Enter
    dword 0x447E37D6, 0x007E    // asciitilde
    dword 0x44F9BF2D, 0xFF13    // Pause
    dword 0x45198E8A, 0xFFAF    // KP_Divide
    dword 0x4824FDEB, 0x00E6    // ae
    dword 0x48B4FE44, 0x00D4    // Ocircumflex
    dword 0x4901802B, 0xFF7F    // Num_Lock
    dword 0x497E753C, 0x003A    // colon
    dword 0x4B9F30D7, 0x00A5    // yen
    dword 0x4C44B630, 0x00E7    // ccedilla
    dword 0x4CE280CF, 0x00A2    // cent
    dword 0x4D635470, 0xFF95    // KP_Home
    dword 0x4DA4B07C, 0xFE56    // dead_abovedot
    dword 0x4E88AE7D, 0x00A3    // sterling
    dword 0x50C80B99, 0x003E    // greater
    dword 0x50CCB07A, 0xFFED    // Hyper_L
    dword 0x52453D95, 0xFF9B    // KP_Page_Down
    dword 0x52F50EAE, 0xFF50    // Home
    dword 0x54ABD133, 0x0027    // quoteright
    dword 0x5545D945, 0x00BC    // onequarter
    dword 0x57251588, 0x0040    // at
    dword 0x5797EA6A, 0xFFFF    // Delete
    dword 0x57C90959, 0xFFEC    // Super_R
    dword 0x580F73EA, 0x00E3    // atilde
    dword 0x582E1177, 0x00B5    // mu
    dword 0x59F4BDD1, 0x00D9    // Ugrave
    dword 0x5BE96D6B, 0x00AA    // ordfeminine
    dword 0x5E10DDE5, 0xFF9A    // KP_Prior
    dword 0x6078C49E, 0x00BA    // masculine
    dword 0x61203A5E, 0xFF55    // Page_Up
    dword 0x61F476FA, 0x00CE    // Icircumflex
    dword 0x66AF9099, 0xFE57    // dead_diaeresis
    dword 0x684F9971, 0xFF15    // Sys_Req
    dword 0x698BE3F8, 0x00F5    // otilde
    dword 0x6D65A4C6, 0xFE54    // dead_macron
    dword 0x6F17FB77, 0x005C    // backslash
    dword 0x71C93247, 0xFFEB    // Super_L
    dword 0x7256B250, 0x00C7    // Ccedilla
    dword 0x7452B059, 0xFE50    // dead_grave
    dword 0x7460DAC0, 0x00CD    // Iacute
    dword 0x74EE01BD, 0x00F1    // ntilde
    dword 0x75F9FA5A, 0x0025    // percent
    dword 0x7632E65F, 0xFF99    // KP_Down
    dword 0x7698EB95, 0x00BF    // questiondown
    dword 0x76B77D1A, 0x007C    // bar
    dword 0x76C370BC, 0x00C9    // Eacute
    dword 0x793FFC17, 0x005D    // bracketright
    dword 0x7ABDD093, 0x00B4    // acute
    dword 0x7D231D57, 0xFF7E    // Mode_switch
    dword 0x7D6A812F, 0x00D6    // Odiaeresis
    dword 0x7E4715CA, 0x00A8    // diaeresis
    dword 0x829C12FC, 0x00F0    // eth
    dword 0x8488C8AE, 0x00FB    // ucircumflex
    dword 0x85C9B73A, 0x00D3    // Oacute
    dword 0x87CD3305, 0x00EF    // idiaeresis
    dword 0x891D67F3, 0x00F8    // oslash
    dword 0x8968339C, 0x00E9    // eacute
    dword 0x89C104D1, 0x0023    // numbersign
    dword 0x89F05D1A, 0xFFAE    // KP_Decimal
    dword 0x8B844FDE, 0x0060    // quoteleft
    dword 0x8C95AFB6, 0xFE5B    // dead_cedilla
    dword 0x8DCC9D87, 0xFF98    // KP_Right
    dword 0x8E2FF6C1, 0x00AD    // hyphen
    dword 0x8FFA6139, 0x00B6    // paragraph
    dword 0x9068BB32, 0x0060    // grave
    dword 0x92773890, 0xFF51    // Left
    dword 0x930E88A7, 0xFE58    // dead_abovering
    dword 0x94103042, 0xFFE5    // Caps_Lock
    dword 0x95E90FA6, 0xFF14    // Scroll_Lock
    dword 0x98502637, 0xFFAD    // KP_Subtract
    dword 0x98D3BE69, 0x00B0    // degree
    dword 0x99783799, 0x005E    // asciicircum
    dword 0x99C94704, 0x002E    // period
    dword 0x99D25B70, 0xFFB3    // KP_3
    dword 0x9AD25D03, 0xFFB2    // KP_2
    dword 0x9BD25E96, 0xFFB1    // KP_1
    dword 0x9CD26029, 0xFFB0    // KP_0
    dword 0x9CFF9D8B, 0xFFE7    // Meta_L
    dword 0x9DD261BC, 0xFFB7    // KP_7
    dword 0x9DD96D18, 0xFF6B    // Break
    dword 0x9E22EE0A, 0x00C3    // Atilde
    dword 0x9ED2634F, 0xFFB6    // KP_6
    dword 0x9F89A42E, 0xFE55    // dead_breve
    dword 0x9FD264E2, 0xFFB5    // KP_5
    dword 0xA0D26675, 0xFFB4    // KP_4
    dword 0xA3D26B2E, 0xFFB9    // KP_9
    dword 0xA4995035, 0xFF54    // Down
    dword 0xA4D26CC1, 0xFFB8    // KP_8
    dword 0xA503BDDF, 0xFE03    // ISO_Level3_Shift
    dword 0xA5AC4A56, 0xFE20    // ISO_Left_Tab
    dword 0xA8A34691, 0xFFEA    // Alt_R
    dword 0xAAFFB395, 0xFFE8    // Meta_R
    dword 0xAC383D0F, 0x00F6    // odiaeresis
    dword 0xAED1F321, 0x00EB    // ediaeresis
    dword 0xAF4999E6, 0x00C5    // Aring
    dword 0xB219C718, 0x00D5    // Otilde
    dword 0xB2A3564F, 0xFFE9    // Alt_L
    dword 0xB3AA5430, 0xFF9C    // KP_End
    dword 0xB46D035A, 0x00EE    // icircumflex
    dword 0xB58DDF8B, 0xFFAA    // KP_Multiply
    dword 0xB6A9A24E, 0x00DB    // Ucircumflex
    dword 0xB75888AF, 0x0029    // parenright
    dword 0xB7BB7226, 0xFF1B    // Escape
    dword 0xB8E51942, 0x00DE    // THORN
    dword 0xB90DED3E, 0x00A9    // copyright
    dword 0xBB8CCB2C, 0x00FA    // uacute
    dword 0xBC418DC0, 0x00AB    // guillemotleft
    dword 0xBD7BE4DD, 0x00D1    // Ntilde
    dword 0xBE893434, 0xFE51    // dead_acute
    dword 0xBFFA8578, 0x002C    // comma
    dword 0xC02D8749, 0x007B    // braceleft
    dword 0xC0D82787, 0x00AF    // macron
    dword 0xC12433A7, 0xFF56    // Page_Down
    dword 0xC2989ACD, 0x00E0    // agrave
    dword 0xC2E32169, 0xFFBD    // KP_Equal
    dword 0xC4289591, 0x00FC    // udiaeresis
    dword 0xC4ADC675, 0x002B    // plus
    dword 0xC8EBC534, 0x00B7    // periodcentered
    dword 0xC9F4B5C7, 0x00F2    // ograve
    dword 0xCACE6F82, 0x00DF    // ssharp
    dword 0xCB73E8EA, 0x002F    // slash
    dword 0xCBDF9A6E, 0xFF20    // Multi_key
    dword 0xCC01B1DF, 0xFF0D    // Return
    dword 0xCD441A73, 0xFE5D    // dead_iota
    dword 0xCD9033C1, 0x00A0    // nobreakspace
    dword 0xCF30E213, 0x00D8    // Oslash
    dword 0xCF93764A, 0xFF57    // End
    dword 0xD129BBA8, 0x00B9    // onesuperior
    dword 0xD16223E6, 0xFE52    // dead_circumflex
    dword 0xD33350C4, 0x00B3    // threesuperior
    dword 0xD48432E6, 0x00F7    // division
    dword 0xD8B00142, 0x0028    // parenleft
    dword 0xD97C44EE, 0xFFAC    // KP_Separator
    dword 0xDCBD6978, 0xFFC7    // F10
    dword 0xDCE2DA08, 0xFF56    // Next
    dword 0xDCE7BC5D, 0x00E4    // adiaeresis
    dword 0xDDBD6B0B, 0xFFC8    // F11
    dword 0xDDF28636, 0x00A4    // currency
    dword 0xDEBD6C9E, 0xFFC9    // F12
    dword 0xDFF65064, 0x0027    // apostrophe
    dword 0xE1CBE609, 0x20AC    // EuroSign
    dword 0xE3496AC1, 0x00AE    // registered
    dword 0xE3EE7DA4, 0x00F4    // ocircumflex
    dword 0xE406F79A, 0xFF9B    // KP_Next
    dword 0xE52A6E86, 0xFFAB    // KP_Add
    dword 0xE8320D28, 0xFF61    // Print
    dword 0xEBB16704, 0x0026    // ampersand
    dword 0xECB99DC1, 0x00C8    // Egrave
    dword 0xECF07EF8, 0x00E1    // aacute
    dword 0xEF8A6081, 0x002A    // asterisk
    dword 0xF0345857, 0xFF55    // Prior
    dword 0xF1025367, 0x0022    // quotedbl
    dword 0xF116DEB2, 0xFF9E    // KP_Insert
    dword 0xF364BD3F, 0x0024    // dollar
    dword 0xF3E0DABE, 0x00BE    // threequarters
    dword 0xF7FA3DAF, 0x002D    // minus
    dword 0xF8FEFA7F, 0xFE5A    // dead_caron
    dword 0xFB7D5B3D, 0x00B8    // cedilla
    dword 0xFB8358EC, 0xFF09    // Tab
    dword 0xFCDD0CCC, 0x00A7    // section
    dword 0xFD3F39BD, 0x00A1    // exclamdown
    dword 0xFE8EC2E0, 0xFF9F    // KP_Delete
    dword 0xFF5E60A1, 0x00E8    // egrave
    dword 0xFF942445, 0x00D7    // multiply
assert $ - xkb_sym_table == 1888

// Canonical US-QWERTY Linux evdev keycode for printable ASCII 0x20..0x7E (95 bytes)
xkb_ascii_evdev_tbl:
    // 0x20..0x2F: ' '  '!'  '"'  '#'  '$'  '%'  '&'  '''  '('  ')'  '*'  '+'  ','  '-'  '.'  '/'
    byte 57,  2, 40,  4,  5,  6,  8, 40, 10, 11,  9, 13, 51, 12, 52, 53
    // 0x30..0x3F: '0'  '1'  '2'  '3'  '4'  '5'  '6'  '7'  '8'  '9'  ':'  ';'  '<'  '='  '>'  '?'
    byte 11,  2,  3,  4,  5,  6,  7,  8,  9, 10, 39, 39, 51, 13, 52, 53
    // 0x40..0x4F: '@'  'A'  'B'  'C'  'D'  'E'  'F'  'G'  'H'  'I'  'J'  'K'  'L'  'M'  'N'  'O'
    byte  3, 30, 48, 46, 32, 18, 33, 34, 35, 23, 36, 37, 38, 50, 49, 24
    // 0x50..0x5F: 'P'  'Q'  'R'  'S'  'T'  'U'  'V'  'W'  'X'  'Y'  'Z'  '['  '\'  ']'  '^'  '_'
    byte 25, 16, 19, 31, 20, 22, 47, 17, 45, 21, 44, 26, 43, 27,  7, 12
    // 0x60..0x6F: '`'  'a'  'b'  'c'  'd'  'e'  'f'  'g'  'h'  'i'  'j'  'k'  'l'  'm'  'n'  'o'
    byte 41, 30, 48, 46, 32, 18, 33, 34, 35, 23, 36, 37, 38, 50, 49, 24
    // 0x70..0x7E: 'p'  'q'  'r'  's'  't'  'u'  'v'  'w'  'x'  'y'  'z'  '{'  '|'  '}'  '~'
    byte 25, 16, 19, 31, 20, 22, 47, 17, 45, 21, 44, 26, 43, 27, 41
assert $ - xkb_ascii_evdev_tbl == 95

end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// _xkb_fnv1a(ptr: arg0, len: arg1) -> ret0 = FNV-1a 32-bit hash
_xkb_fnv1a:
    do
        let ptr @ abi.arg0, len @ abi.arg1
        let idx @ abi.arg2, prime @ abi.arg3
        let h @ abi.t0, b @ abi.t1
        let res @ abi.ret0

        movi @h, 0x811C9DC5
        movi @prime, 0x01000193
        idx = 0
        while idx <u len do
            b = mem8[ptr + idx]
            h ~= b
            h *= prime
            h:32 = h:32
            idx += 1
        end
        res = h
        ret
    end

// _xkb_mod_name_bit(ptr: arg0, len: arg1) -> ret0 = modifier bitmask (0 if unknown)
_xkb_mod_name_bit:
    do
        let ptr @ abi.arg0, len @ abi.arg1
        let c0 @ abi.arg2, c1 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1
        let res @ abi.ret0

        if len == 0 then
            res = 0
            ret
        end

        c0 = mem8[ptr]

        if len == 3 then
            // "Alt"
            if c0 == 'A' then
                c1 = mem8[ptr + 1]
                t0 = mem8[ptr + 2]
                if c1 == 'l' then
                    if t0 == 't' then
                        res = XKB_MOD_MOD1
                        ret
                    end
                end
            end
            res = 0
            ret
        end

        if len == 4 then
            // "Lock" or "Mod1".."Mod5"
            c1 = mem8[ptr + 1]
            t0 = mem8[ptr + 2]
            t1 = mem8[ptr + 3]
            if c0 == 'L' then
                if c1 == 'o' then
                    if t0 == 'c' then
                        if t1 == 'k' then
                            res = XKB_MOD_LOCK
                            ret
                        end
                    end
                end
                res = 0
                ret
            end
            if c0 == 'M' then
                if c1 == 'o' then
                    if t0 == 'd' then
                        if t1 == '1' then
                            res = XKB_MOD_MOD1
                            ret
                        end
                        if t1 == '2' then
                            res = XKB_MOD_MOD2
                            ret
                        end
                        if t1 == '3' then
                            res = XKB_MOD_MOD3
                            ret
                        end
                        if t1 == '4' then
                            res = XKB_MOD_MOD4
                            ret
                        end
                        if t1 == '5' then
                            res = XKB_MOD_MOD5
                            ret
                        end
                    end
                end
            end
            res = 0
            ret
        end

        if len == 5 then
            // "Shift" or "Super"
            if c0 == 'S' then
                c1 = mem8[ptr + 1]
                t0 = mem8[ptr + 2]
                if c1 == 'h' then
                    if t0 == 'i' then
                        t1 = mem8[ptr + 3]
                        if t1 == 'f' then
                            t1 = mem8[ptr + 4]
                            if t1 == 't' then
                                res = XKB_MOD_SHIFT
                                ret
                            end
                        end
                    end
                    res = 0
                    ret
                end
                if c1 == 'u' then
                    if t0 == 'p' then
                        t1 = mem8[ptr + 3]
                        if t1 == 'e' then
                            t1 = mem8[ptr + 4]
                            if t1 == 'r' then
                                res = XKB_MOD_MOD4
                                ret
                            end
                        end
                    end
                end
            end
            res = 0
            ret
        end

        if len == 7 then
            // "Control" or "NumLock"
            if c0 == 'C' then
                t0 = mem8[ptr + 1]
                if t0 == 'o' then
                    t0 = mem8[ptr + 2]
                    if t0 == 'n' then
                        t0 = mem8[ptr + 3]
                        if t0 == 't' then
                            t0 = mem8[ptr + 4]
                            if t0 == 'r' then
                                t0 = mem8[ptr + 5]
                                if t0 == 'o' then
                                    t0 = mem8[ptr + 6]
                                    if t0 == 'l' then
                                        res = XKB_MOD_CTRL
                                        ret
                                    end
                                end
                            end
                        end
                    end
                end
                res = 0
                ret
            end
            if c0 == 'N' then
                t0 = mem8[ptr + 1]
                if t0 == 'u' then
                    t0 = mem8[ptr + 2]
                    if t0 == 'm' then
                        t0 = mem8[ptr + 3]
                        if t0 == 'L' then
                            t0 = mem8[ptr + 4]
                            if t0 == 'o' then
                                t0 = mem8[ptr + 5]
                                if t0 == 'c' then
                                    t0 = mem8[ptr + 6]
                                    if t0 == 'k' then
                                        res = XKB_MOD_MOD2
                                        ret
                                    end
                                end
                            end
                        end
                    end
                end
            end
            res = 0
            ret
        end

        if len == 9 then
            // "LevelFive"
            if c0 == 'L' then
                t0 = mem8[ptr + 1]
                if t0 == 'e' then
                    t0 = mem8[ptr + 2]
                    if t0 == 'v' then
                        t0 = mem8[ptr + 3]
                        if t0 == 'e' then
                            t0 = mem8[ptr + 4]
                            if t0 == 'l' then
                                t0 = mem8[ptr + 5]
                                if t0 == 'F' then
                                    t0 = mem8[ptr + 6]
                                    if t0 == 'i' then
                                        t0 = mem8[ptr + 7]
                                        if t0 == 'v' then
                                            t0 = mem8[ptr + 8]
                                            if t0 == 'e' then
                                                res = XKB_MOD_MOD3
                                                ret
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            res = 0
            ret
        end

        if len == 10 then
            // "LevelThree"
            if c0 == 'L' then
                t0 = mem8[ptr + 1]
                if t0 == 'e' then
                    t0 = mem8[ptr + 2]
                    if t0 == 'v' then
                        t0 = mem8[ptr + 3]
                        if t0 == 'e' then
                            t0 = mem8[ptr + 4]
                            if t0 == 'l' then
                                t0 = mem8[ptr + 5]
                                if t0 == 'T' then
                                    t0 = mem8[ptr + 6]
                                    if t0 == 'h' then
                                        t0 = mem8[ptr + 7]
                                        if t0 == 'r' then
                                            t0 = mem8[ptr + 8]
                                            if t0 == 'e' then
                                                t0 = mem8[ptr + 9]
                                                if t0 == 'e' then
                                                    res = XKB_MOD_MOD5
                                                    ret
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            res = 0
            ret
        end

        res = 0
        ret
    end

// _xkb_skip_ws_and_comments(text: arg0, len: arg1, pos: arg2) -> ret0 = next_pos
_xkb_skip_ws_and_comments:
    do
        let text @ abi.arg0, len @ abi.arg1, pos @ abi.arg2
        let nxt @ abi.arg3
        let b @ abi.t0, c2 @ abi.t1
        let res @ abi.ret0

        while pos <u len do
            b = mem8[text + pos]
            if b == ' ' then
                pos += 1
            elseif b == 9 then
                pos += 1
            elseif b == 10 then
                pos += 1
            elseif b == 13 then
                pos += 1
            elseif b == '/' then
                nxt = pos
                nxt += 1
                if nxt <u len then
                    c2 = mem8[text + nxt]
                    if c2 == '/' then
                        pos = nxt
                        pos += 1
                        while pos <u len do
                            b = mem8[text + pos]
                            pos += 1
                            if b == 10 then
                                break
                            end
                        end
                    else
                        break
                    end
                else
                    break
                end
            else
                break
            end
        end
        b = pos
        res = b
        ret
    end

// _xkb_pack_tag(text: arg0, len: arg1, pos: arg2) -> (ret0 = tag, ret1 = next_pos)
// Expects pos points immediately after '<'. Consumes through '>'.
_xkb_pack_tag:
    do
        let text @ abi.arg0, len @ abi.arg1, pos @ abi.arg2
        let tag @ abi.arg3, cnt @ abi.arg4
        let b @ abi.t0, tmp @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1

        tag = 0
        cnt = 0
        while pos <u len do
            b = mem8[text + pos]
            pos += 1
            if b == '>' then
                b = tag
                tmp = pos
                r0 = b
                r1 = tmp
                ret
            end
            if cnt == 0 then
                tag |= b
                cnt = 1
            elseif cnt == 1 then
                b <<= 8
                tag |= b
                cnt = 2
            elseif cnt == 2 then
                b <<= 16
                tag |= b
                cnt = 3
            elseif cnt == 3 then
                b <<= 24
                tag |= b
                cnt = 4
            end
        end
        b = 0
        tmp = pos
        r0 = b
        r1 = tmp
        ret
    end

// _xkb_resolve_tag(km: arg0, aliases: arg1, alias_cnt: arg2, tag: arg3) -> ret0 = evdev (0..255) or 0xFFFFFFFF
_xkb_resolve_tag:
    do
        let km @ abi.arg0, aliases @ abi.arg1, acnt @ abi.arg2, tag @ abi.arg3
        let hop @ abi.arg4, idx @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let res @ abi.ret0

        if tag == 0 then
            movi @res, 0xFFFFFFFF
            ret
        end

        hop = 0
        while hop <u 4 do
            // Direct lookup in km.kc_tag[0..255]
            idx = 0
            while idx <u XKB_MAX_KEYS do
                t0 = idx
                t0 <<= 2
                t0 += XkbKeymap.kc_tag
                t1:32 = mem32[km + t0]
                if t1 == tag then
                    t0 = idx
                    res = t0
                    ret
                end
                idx += 1
            end

            // Alias lookup in aliases[0..acnt)
            idx = 0
            t1 = 0
            while idx <u acnt do
                t0 = idx
                t0 <<= 3
                t1:32 = mem32[aliases + t0]
                if t1 == tag then
                    t0 += 4
                    tag:32 = mem32[aliases + t0]
                    t1 = 1
                    break
                end
                t1 = 0
                idx += 1
            end

            if t1 == 0 then
                break
            end
            hop += 1
        end

        movi @res, 0xFFFFFFFF
        ret
    end

// ============================================================================
// Public: xkb_parse_keysym(ptr: *const u8, len: usize): u32
// ============================================================================

xkb_parse_keysym:
    do
        let ptr @ abi.arg0, len @ abi.arg1
        let idx @ abi.arg2, val @ abi.arg3
        let lo @ abi.arg4, hi @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let res @ abi.ret0

        if ptr == 0 then
            res = 0
            ret
        end
        if len == 0 then
            res = 0
            ret
        end

        // Single printable ASCII character (e.g. 'a', 'Z', '0')
        if len == 1 then
            t0 = mem8[ptr]
            if t0 >=u 0x20 then
                if t0 <=u 0x7E then
                    res = t0
                    ret
                end
            end
            res = 0
            ret
        end

        // Check `0x...` / `0X...` hex literal (1..8 hex digits)
        t0 = mem8[ptr]
        t1 = mem8[ptr + 1]
        if t0 == '0' then
            lo = 0
            if t1 == 'x' then
                lo = 1
            elseif t1 == 'X' then
                lo = 1
            end
            if lo == 1 then
                if len <u 3 then
                    res = 0
                    ret
                end
                if len >u 10 then
                    res = 0
                    ret
                end
                idx = 2
                val = 0
                while idx <u len do
                    t0 = mem8[ptr + idx]
                    if t0 >=u '0' then
                        if t0 <=u '9' then
                            t0 -= '0'
                        elseif t0 >=u 'A' then
                            if t0 <=u 'F' then
                                t0 -= 'A'
                                t0 += 10
                            elseif t0 >=u 'a' then
                                if t0 <=u 'f' then
                                    t0 -= 'a'
                                    t0 += 10
                                else
                                    res = 0
                                    ret
                                end
                            else
                                res = 0
                                ret
                            end
                        else
                            res = 0
                            ret
                        end
                    else
                        res = 0
                        ret
                    end
                    val <<= 4
                    val |= t0
                    idx += 1
                end
                t0 = val
                res = t0
                ret
            end
        end

        // Check `Uxxxx` Unicode literal ('U' + 4..6 hex digits)
        if t0 == 'U' then
            if len >=u 5 then
                if len <=u 7 then
                    idx = 1
                    val = 0
                    lo = 1
                    while idx <u len do
                        t0 = mem8[ptr + idx]
                        if t0 >=u '0' then
                            if t0 <=u '9' then
                                t0 -= '0'
                            elseif t0 >=u 'A' then
                                if t0 <=u 'F' then
                                    t0 -= 'A'
                                    t0 += 10
                                elseif t0 >=u 'a' then
                                    if t0 <=u 'f' then
                                        t0 -= 'a'
                                        t0 += 10
                                    else
                                        lo = 0
                                        break
                                    end
                                else
                                    lo = 0
                                    break
                                end
                            else
                                lo = 0
                                break
                            end
                        else
                            lo = 0
                            break
                        end
                        val <<= 4
                        val |= t0
                        idx += 1
                    end
                    if lo == 1 then
                        // Valid hex Uxxxx: reject surrogates and > 0x10FFFF
                        movi @t1, 0x10FFFF
                        if val >u t1 then
                            res = 0
                            ret
                        end
                        movi @t1, 0xD800
                        if val >=u t1 then
                            movi @t1, 0xDFFF
                            if val <=u t1 then
                                res = 0
                                ret
                            end
                        end
                        if val >=u 0x20 then
                            if val <=u 0x7E then
                                t0 = val
                                res = t0
                                ret
                            end
                        end
                        if val >=u 0xA0 then
                            if val <=u 0xFF then
                                t0 = val
                                res = t0
                                ret
                            end
                        end
                        t0 = val
                        movi @t1, 0x01000000
                        t0 |= t1
                        res = t0
                        ret
                    end
                end
            end
        end

        // Compute FNV-1a 32-bit hash inline
        movi @val, 0x811C9DC5
        movi @lo, 0x01000193
        idx = 0
        while idx <u len do
            t0 = mem8[ptr + idx]
            val ~= t0
            val *= lo
            val:32 = val:32
            idx += 1
        end

        // Binary search sorted xkb_sym_table
        addr.near @idx, xkb_sym_table
        lo = 0
        hi = XKB_SYM_TABLE_LEN
        while lo <u hi do
            t0 = lo
            t0 += hi
            t0 >>= 1
            t1 = t0
            t1 <<= 3
            t1:32 = mem32[idx + t1]
            if t1 == val then
                t1 = t0
                t1 <<= 3
                t1 += 4
                t0:32 = mem32[idx + t1]
                res = t0
                ret
            end
            if t1 <u val then
                lo = t0
                lo += 1
            else
                hi = t0
            end
        end

        res = 0
        ret
    end

// ============================================================================
// Public: xkb_keysym_to_unicode(keysym: u32): u32 (0-stack leaf)
// ============================================================================

xkb_keysym_to_unicode:
    do
        let ks_in @ abi.arg0
        let ks @ abi.t0, cp @ abi.t1
        let res @ abi.ret0

        ks:32 = ks_in:32

        // ASCII printable 0x0020..0x007E
        if ks >=u 0x0020 then
            if ks <=u 0x007E then
                res = ks
                ret
            end
        end

        // Latin-1 printable 0x00A0..0x00FF
        if ks >=u 0x00A0 then
            if ks <=u 0x00FF then
                res = ks
                ret
            end
        end

        // EuroSign 0x20AC
        movi @cp, 0x20AC
        if ks == cp then
            res = ks
            ret
        end

        // Direct Unicode keysym 0x01000020..0x0110FFFF
        movi @cp, 0x01000020
        if ks >=u cp then
            movi @cp, 0x0110FFFF
            if ks <=u cp then
                cp = ks
                movi @ks, 0x00FFFFFF
                cp &= ks
                if cp >=u 0x7F then
                    if cp <=u 0x9F then
                        res = 0
                        ret
                    end
                end
                movi @ks, 0xD800
                if cp >=u ks then
                    movi @ks, 0xDFFF
                    if cp <=u ks then
                        res = 0
                        ret
                    end
                end
                movi @ks, 0x10FFFF
                if cp >u ks then
                    res = 0
                    ret
                end
                res = cp
                ret
            end
        end

        // Printable keypad keysyms (all in 0xFF00..0xFFFF)
        movi @cp, 0xFF00
        if ks >=u cp then
            ks -= cp
            if ks == 0x80 then
                res = 0x20          // KP_Space
                ret
            end
            if ks >=u 0xB0 then
                if ks <=u 0xB9 then
                    ks -= 0xB0
                    ks += '0'       // KP_0..KP_9
                    res = ks
                    ret
                end
            end
            if ks >=u 0xAA then
                if ks <=u 0xAF then
                    ks -= 0xAA
                    ks += 42        // KP_Multiply..KP_Divide ('*'..'/')
                    res = ks
                    ret
                end
            end
            if ks == 0xBD then
                res = '='           // KP_Equal
                ret
            end
        end

        res = 0
        ret
    end

// ============================================================================
// Public: xkb_sym_to_canon_evdev(keysym: u32): u32 (0-stack leaf)
// ============================================================================

xkb_sym_to_canon_evdev:
    do
        let ks_in @ abi.arg0, tbl @ abi.arg1
        let ks @ abi.t0, tmp @ abi.t1
        let res @ abi.ret0

        ks:32 = ks_in:32

        // Printable ASCII 0x20..0x7E via 95-byte table
        if ks >=u 0x20 then
            if ks <=u 0x7E then
                tmp = ks
                tmp -= 0x20
                addr.near @tbl, xkb_ascii_evdev_tbl
                tmp = mem8[tbl + tmp]
                res = tmp
                ret
            end
        end

        // ISO_Left_Tab (0xFE20) -> Tab (15)
        movi @tmp, 0xFE20
        if ks == tmp then
            res = 15
            ret
        end

        // All remaining special keysyms live in 0xFF00..0xFFFF
        movi @tmp, 0xFF00
        if ks >=u tmp then
            movi @tbl, 0xFFFF
            if ks <=u tbl then
                ks -= tmp

                if ks == 0x1B then
                    res = 1                 // Escape
                    ret
                end
                if ks == 0x08 then
                    res = 14                // BackSpace
                    ret
                end
                if ks == 0x09 then
                    res = 15                // Tab
                    ret
                end
                if ks == 0x0D then
                    res = 28                // Return
                    ret
                end
                if ks == 0x8D then
                    res = 96                // KP_Enter
                    ret
                end

                // F1..F10 (0xFFBE..0xFFC7 -> 59..68)
                if ks >=u 0xBE then
                    if ks <=u 0xC7 then
                        ks -= 0xBE
                        ks += 59
                        res = ks
                        ret
                    end
                end
                if ks == 0xC8 then
                    res = 87                // F11
                    ret
                end
                if ks == 0xC9 then
                    res = 88                // F12
                    ret
                end

                // Navigation
                if ks == 0x50 then
                    res = 102               // Home
                    ret
                end
                if ks == 0x52 then
                    res = 103               // Up
                    ret
                end
                if ks == 0x55 then
                    res = 104               // Page_Up / Prior
                    ret
                end
                if ks == 0x51 then
                    res = 105               // Left
                    ret
                end
                if ks == 0x53 then
                    res = 106               // Right
                    ret
                end
                if ks == 0x57 then
                    res = 107               // End
                    ret
                end
                if ks == 0x54 then
                    res = 108               // Down
                    ret
                end
                if ks == 0x56 then
                    res = 109               // Page_Down / Next
                    ret
                end
                if ks == 0x63 then
                    res = 110               // Insert
                    ret
                end
                if ks == 0xFF then
                    res = 111               // Delete
                    ret
                end

                // Modifiers
                if ks == 0xE1 then
                    res = 42                // Shift_L
                    ret
                end
                if ks == 0xE2 then
                    res = 54                // Shift_R
                    ret
                end
                if ks == 0xE3 then
                    res = 29                // Control_L
                    ret
                end
                if ks == 0xE4 then
                    res = 97                // Control_R
                    ret
                end
                if ks == 0xE5 then
                    res = 58                // Caps_Lock
                    ret
                end
                if ks == 0xE9 then
                    res = 56                // Alt_L
                    ret
                end
                if ks == 0xEA then
                    res = 100               // Alt_R
                    ret
                end
                if ks == 0xEB then
                    res = 125               // Super_L
                    ret
                end
                if ks == 0xEC then
                    res = 126               // Super_R
                    ret
                end
            end
        end

        res = 0
        ret
    end

// ============================================================================
// Public: xkb_lookup_group(km, evdev_key, mods, group) -> u32 (0-stack leaf)
// ============================================================================

xkb_lookup_group:
    do
        let km @ abi.arg0, ev @ abi.arg1, mods @ abi.arg2, grp @ abi.arg3
        let p @ abi.arg4, lvl @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let res @ abi.ret0

        if km == 0 then
            res = 0
            ret
        end
        t0:32 = mem32[km + XkbKeymap.valid]
        if t0 == 0 then
            res = 0
            ret
        end
        ev:32 = ev:32
        if ev >=u XKB_MAX_KEYS then
            res = 0
            ret
        end
        mods:32 = mods:32
        grp &= 3

        // Look up key_type[ev * 4 + grp]
        t0 = ev
        t0 <<= 2
        t0 += grp
        p = km
        p += XkbKeymap.key_type
        t0 = mem8[p + t0]
        t1:32 = mem32[km + XkbKeymap.type_cnt]

        lvl = 0
        if t0 ~= 0xFF then
            if t0 <u t1 then
                // Explicit XkbType lookup: p = &km.types[t0 * 40]
                t1 = t0
                p = XkbType.SIZE
                t1 *= p
                movi @p, XkbKeymap.types
                p += km
                p += t1
                t0 = mem8[p + XkbType.mod_mask]
                t0 &= mods                  // masked = mods & mod_mask
                t1 = mem8[p + XkbType.map_cnt]
                if t1 >u XKB_MAX_MAP_ENTS then
                    t1 = XKB_MAX_MAP_ENTS
                end
                // Compute syms base into ev right now: base = ev * 16 + grp * 4
                ev <<= 4
                grp <<= 2
                ev += grp
                // Now grp is free as loop counter!
                grp = 0
                while grp <u t1 do
                    mods = p
                    mods += grp
                    mods = mem8[mods + XkbType.map_mods]
                    if mods == t0 then
                        mods = p
                        mods += grp
                        lvl = mem8[mods + XkbType.map_lvl]
                        lvl &= 3
                        break
                    end
                    grp += 1
                end

                // Fetch syms[base + lvl] with fallback to level 0
                p = km
                p += XkbKeymap.syms
                t0 = ev
                t0 += lvl
                t0 <<= 2
                t1:32 = mem32[p + t0]
                if t1 == 0 then
                    if lvl ~= 0 then
                        t0 = ev
                        t0 <<= 2
                        t1:32 = mem32[p + t0]
                    end
                end
                res = t1
                ret
            end
        end

        // Auto-level fallback (key_type == 0xFF)
        // Compute base = ev * 16 + grp * 4 into ev, and p = &km.syms[base]
        ev <<= 4
        grp <<= 2
        ev += grp
        p = km
        p += XkbKeymap.syms
        t0 = ev
        t0 <<= 2
        p += t0

        // Load s1, s2, s3 to classify key type
        t0:32 = mem32[p + 4]        // s1
        t1:32 = mem32[p + 8]        // s2
        grp:32 = mem32[p + 12]      // s3

        // ONE_LEVEL: s1 == 0 && s2 == 0 && s3 == 0 -> lvl = 0
        if t0 == 0 then
            if t1 == 0 then
                if grp == 0 then
                    t0:32 = mem32[p]
                    res = t0
                    ret
                end
            end
        end

        // Check KEYPAD: s1 in KP_0..KP_9 (0xFFB0..0xFFB9), KP_Decimal (0xFFAE), KP_Separator (0xFFAC),
        // or s0 in KP_Home..KP_Delete (0xFF95..0xFF9F)
        lvl = 0
        movi @ev, 0xFFB0
        if t0 >=u ev then
            movi @ev, 0xFFB9
            if t0 <=u ev then
                lvl = 1
            end
        else
            movi @ev, 0xFFAE
            if t0 == ev then
                lvl = 1
            else
                movi @ev, 0xFFAC
                if t0 == ev then
                    lvl = 1
                end
            end
        end
        if lvl == 0 then
            t0:32 = mem32[p]        // s0
            movi @ev, 0xFF95
            if t0 >=u ev then
                movi @ev, 0xFF9F
                if t0 <=u ev then
                    lvl = 1
                end
            end
        end

        if lvl == 1 then
            // KEYPAD: NumLock (Mod2) ^ Shift
            t0 = mods
            t0 &= XKB_MOD_MOD2
            if t0 ~= 0 then
                t0 = 1
            end
            t1 = mods
            t1 &= XKB_MOD_SHIFT
            if t1 ~= 0 then
                t1 = 1
            end
            lvl = t0
            lvl ~= t1
        else
            // Check ALPHABETIC: s0 in 'a'..'z' or (0xE0..0xFE, ~= 0xF7) and s1 == s0 - 32
            // Reload s0 into t0, s1 into ev (ev is no longer needed since p = &syms[base])
            t0:32 = mem32[p]
            ev:32 = mem32[p + 4]
            lvl = 0
            if t0 >=u 'a' then
                if t0 <=u 'z' then
                    t0 -= 32
                    if ev == t0 then
                        lvl = 1
                    end
                end
            end
            if lvl == 0 then
                if t0 >=u 0xE0 then
                    if t0 <=u 0xFE then
                        if t0 ~= 0xF7 then
                            t0 -= 32
                            if ev == t0 then
                                lvl = 1
                            end
                        end
                    end
                end
            end

            // Compute low level bit: Shift (or Shift ^ Lock if alphabetic)
            t0 = mods
            t0 &= XKB_MOD_SHIFT
            if t0 ~= 0 then
                t0 = 1
            end
            if lvl == 1 then
                ev = mods
                ev &= XKB_MOD_LOCK
                if ev ~= 0 then
                    t0 ~= 1
                end
            end
            lvl = t0

            // If 4-level (s2 ~= 0 || s3 ~= 0), Mod5 selects levels 2..3
            if t1 ~= 0 then
                ev = mods
                ev &= XKB_MOD_MOD5
                if ev ~= 0 then
                    lvl |= 2
                end
            elseif grp ~= 0 then
                ev = mods
                ev &= XKB_MOD_MOD5
                if ev ~= 0 then
                    lvl |= 2
                end
            end
        end

        // Fetch p[lvl * 4], fallback to p[0]
        t0 = lvl
        t0 <<= 2
        t1:32 = mem32[p + t0]
        if t1 == 0 then
            if lvl ~= 0 then
                t1:32 = mem32[p]
            end
        end
        res = t1
        ret
    end

// ============================================================================
// Public: xkb_lookup(km, evdev_key, mods) -> u32
// ============================================================================

xkb_lookup:
    do
        let grp @ abi.arg3
        grp = 0
        tail_invoke xkb_lookup_group
    end

// ============================================================================
// Internal Pass 1: _xkb_pass1_keycodes(km, text, len, aliases) -> alias_cnt
// ============================================================================

_xkb_pass1_keycodes:
    do
        let km_in @ abi.arg0, txt_in @ abi.arg1, len_in @ abi.arg2, al_in @ abi.arg3
        let km @ abi.s0, txt @ abi.s1, tlen @ abi.s2, pos @ abi.s3, acnt @ abi.s4
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(aliases: u64, tag_a: u64, num: u64, digs: u64), align 16
            km = km_in
            txt = txt_in
            tlen = len_in
            mem64[stack + frame.aliases] = al_in
            acnt = 0
            pos = 0

            // Find `xkb_keycodes`
            while pos <u tlen do
                a0 = txt
                a1 = tlen
                a2 = pos
                invoke _xkb_skip_ws_and_comments
                pos = r0
                if pos >=u tlen then
                    break
                end

                t0 = mem8[txt + pos]
                if t0 == '"' then
                    pos += 1
                    while pos <u tlen do
                        t0 = mem8[txt + pos]
                        pos += 1
                        if t0 == '"' then
                            break
                        end
                    end
                    continue
                end

                // Check "xkb_keycodes" (12 chars)
                t0 = pos
                t0 += 12
                if t0 <=u tlen then
                    a0 = txt
                    a0 += pos
                    t0:32 = mem32[a0]
                    movi @t1, 0x5F626B78            // "xkb_"
                    if t0 == t1 then
                        t0:32 = mem32[a0 + 4]
                        movi @t1, 0x6379656B        // "keyc"
                        if t0 == t1 then
                            t0:32 = mem32[a0 + 8]
                            movi @t1, 0x7365646F    // "odes"
                            if t0 == t1 then
                                pos += 12
                                // Advance to opening '{'
                                while pos <u tlen do
                                    a0 = txt
                                    a1 = tlen
                                    a2 = pos
                                    invoke _xkb_skip_ws_and_comments
                                    pos = r0
                                    if pos >=u tlen then
                                        break
                                    end
                                    t0 = mem8[txt + pos]
                                    pos += 1
                                    if t0 == '{' then
                                        break
                                    end
                                end

                                // Parse inside xkb_keycodes { ... }
                                while pos <u tlen do
                                    a0 = txt
                                    a1 = tlen
                                    a2 = pos
                                    invoke _xkb_skip_ws_and_comments
                                    pos = r0
                                    if pos >=u tlen then
                                        break
                                    end

                                    t0 = mem8[txt + pos]
                                    if t0 == '}' then
                                        break
                                    end

                                    if t0 == '"' then
                                        pos += 1
                                        while pos <u tlen do
                                            t0 = mem8[txt + pos]
                                            pos += 1
                                            if t0 == '"' then
                                                break
                                            end
                                        end
                                        continue
                                    end

                                    // Check `alias` keyword
                                    if t0 == 'a' then
                                        t1 = pos
                                        t1 += 6
                                        if t1 <=u tlen then
                                            a0 = txt
                                            a0 += pos
                                            t0:32 = mem32[a0]
                                            movi @t1, 0x61696C61        // "alia"
                                            if t0 == t1 then
                                                t0 = mem8[a0 + 4]
                                                if t0 == 's' then
                                                    t0 = mem8[a0 + 5]
                                                    if t0 == ' ' then
                                                        pos += 5
                                                    elseif t0 == 9 then
                                                        pos += 5
                                                    elseif t0 == '<' then
                                                        pos += 5
                                                    else
                                                        pos += 1
                                                        continue
                                                    end
                                                    // Skip ws/comments to '<A>'
                                                    a0 = txt
                                                    a1 = tlen
                                                    a2 = pos
                                                    invoke _xkb_skip_ws_and_comments
                                                    pos = r0
                                                    if pos >=u tlen then
                                                        break
                                                    end
                                                    t0 = mem8[txt + pos]
                                                    if t0 ~= '<' then
                                                        continue
                                                    end
                                                    pos += 1
                                                    a0 = txt
                                                    a1 = tlen
                                                    a2 = pos
                                                    invoke _xkb_pack_tag
                                                    mem64[stack + frame.tag_a] = r0
                                                    pos = r1

                                                    // Skip ws/comments to '='
                                                    a0 = txt
                                                    a1 = tlen
                                                    a2 = pos
                                                    invoke _xkb_skip_ws_and_comments
                                                    pos = r0
                                                    if pos >=u tlen then
                                                        break
                                                    end
                                                    t0 = mem8[txt + pos]
                                                    if t0 ~= '=' then
                                                        continue
                                                    end
                                                    pos += 1

                                                    // Skip ws/comments to '<B>'
                                                    a0 = txt
                                                    a1 = tlen
                                                    a2 = pos
                                                    invoke _xkb_skip_ws_and_comments
                                                    pos = r0
                                                    if pos >=u tlen then
                                                        break
                                                    end
                                                    t0 = mem8[txt + pos]
                                                    if t0 ~= '<' then
                                                        continue
                                                    end
                                                    pos += 1
                                                    a0 = txt
                                                    a1 = tlen
                                                    a2 = pos
                                                    invoke _xkb_pack_tag
                                                    t1 = r0         // tag_b
                                                    pos = r1

                                                    t0 = mem64[stack + frame.tag_a]
                                                    if t0 ~= 0 then
                                                        if t1 ~= 0 then
                                                            if acnt <u XKB_MAX_ALIASES then
                                                                a0 = mem64[stack + frame.aliases]
                                                                a1 = acnt
                                                                a1 <<= 3
                                                                mem32[a0 + a1] = t0:32
                                                                a1 += 4
                                                                mem32[a0 + a1] = t1:32
                                                                acnt += 1
                                                            end
                                                        end
                                                    end
                                                    continue
                                                end
                                            end
                                        end
                                        pos += 1
                                        continue
                                    end

                                    // Check `<TAG> = <num>;`
                                    if t0 == '<' then
                                        pos += 1
                                        a0 = txt
                                        a1 = tlen
                                        a2 = pos
                                        invoke _xkb_pack_tag
                                        mem64[stack + frame.tag_a] = r0
                                        pos = r1
                                        t0 = mem64[stack + frame.tag_a]
                                        if t0 == 0 then
                                            continue
                                        end

                                        // Skip ws/comments to '='
                                        a0 = txt
                                        a1 = tlen
                                        a2 = pos
                                        invoke _xkb_skip_ws_and_comments
                                        pos = r0
                                        if pos >=u tlen then
                                            break
                                        end
                                        t0 = mem8[txt + pos]
                                        if t0 ~= '=' then
                                            continue
                                        end
                                        pos += 1

                                        // Skip ws/comments to decimal number
                                        a0 = txt
                                        a1 = tlen
                                        a2 = pos
                                        invoke _xkb_skip_ws_and_comments
                                        pos = r0

                                        a0 = 0          // num
                                        a1 = 0          // digs
                                        while pos <u tlen do
                                            t0 = mem8[txt + pos]
                                            if t0 <u '0' then
                                                break
                                            end
                                            if t0 >u '9' then
                                                break
                                            end
                                            t0 -= '0'
                                            t1 = 10
                                            a0 *= t1
                                            a0 += t0
                                            a1 += 1
                                            pos += 1
                                        end

                                        if a1 ~= 0 then
                                            if a0 >=u 8 then
                                                a0 -= 8
                                                if a0 <u XKB_MAX_KEYS then
                                                    a0 <<= 2
                                                    a0 += XkbKeymap.kc_tag
                                                    t0 = mem64[stack + frame.tag_a]
                                                    mem32[km + a0] = t0:32
                                                end
                                            end
                                        end
                                        continue
                                    end

                                    pos += 1
                                end
                                break
                            end
                        end
                    end
                end
                pos += 1
            end

            r0 = acnt
        end
        ret
    end

// ============================================================================
// Internal Pass 2: _xkb_pass2_types(km, text, len)
// ============================================================================

_xkb_pass2_types:
    do
        let km_in @ abi.arg0, txt_in @ abi.arg1, len_in @ abi.arg2
        let km @ abi.s0, txt @ abi.s1, tlen @ abi.s2, pos @ abi.s3, depth @ abi.s4
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tp: u64, combo: u64, tok_ptr: u64, tok_len: u64), align 16
            km = km_in
            txt = txt_in
            tlen = len_in
            pos = 0

            // Find `xkb_types`
            while pos <u tlen do
                a0 = txt
                a1 = tlen
                a2 = pos
                invoke _xkb_skip_ws_and_comments
                pos = r0
                if pos >=u tlen then
                    break
                end

                t0 = mem8[txt + pos]
                if t0 == '"' then
                    pos += 1
                    while pos <u tlen do
                        t0 = mem8[txt + pos]
                        pos += 1
                        if t0 == '"' then
                            break
                        end
                    end
                    continue
                end

                t0 = pos
                t0 += 9
                if t0 <=u tlen then
                    a0 = txt
                    a0 += pos
                    t0:32 = mem32[a0]
                    movi @t1, 0x5F626B78            // "xkb_"
                    if t0 == t1 then
                        t0:32 = mem32[a0 + 4]
                        movi @t1, 0x65707974        // "type"
                        if t0 == t1 then
                            t0 = mem8[a0 + 8]
                            if t0 == 's' then
                                pos += 9
                                // Advance to outer '{'
                                while pos <u tlen do
                                    a0 = txt
                                    a1 = tlen
                                    a2 = pos
                                    invoke _xkb_skip_ws_and_comments
                                    pos = r0
                                    if pos >=u tlen then
                                        break
                                    end
                                    t0 = mem8[txt + pos]
                                    pos += 1
                                    if t0 == '{' then
                                        break
                                    end
                                end

                                depth = 1
                                while pos <u tlen do
                                    a0 = txt
                                    a1 = tlen
                                    a2 = pos
                                    invoke _xkb_skip_ws_and_comments
                                    pos = r0
                                    if pos >=u tlen then
                                        break
                                    end

                                    t0 = mem8[txt + pos]
                                    if t0 == '{' then
                                        depth += 1
                                        pos += 1
                                        continue
                                    end
                                    if t0 == '}' then
                                        depth -= 1
                                        pos += 1
                                        if depth == 0 then
                                            break
                                        end
                                        continue
                                    end
                                    if t0 == '"' then
                                        pos += 1
                                        while pos <u tlen do
                                            t0 = mem8[txt + pos]
                                            pos += 1
                                            if t0 == '"' then
                                                break
                                            end
                                        end
                                        continue
                                    end

                                    // Match `type` at depth 1
                                    if depth == 1 then
                                        t1 = pos
                                        t1 += 5
                                        if t1 <=u tlen then
                                            a0 = txt
                                            a0 += pos
                                            t0:32 = mem32[a0]
                                            movi @t1, 0x65707974        // "type"
                                            if t0 == t1 then
                                                t0 = mem8[a0 + 4]
                                                if t0 == ' ' then
                                                    pos += 4
                                                elseif t0 == 9 then
                                                    pos += 4
                                                else
                                                    pos += 1
                                                    continue
                                                end
                                                a0 = txt
                                                a1 = tlen
                                                a2 = pos
                                                invoke _xkb_skip_ws_and_comments
                                                pos = r0
                                                if pos >=u tlen then
                                                    break
                                                end
                                                t0 = mem8[txt + pos]
                                                if t0 ~= '"' then
                                                    continue
                                                end
                                                pos += 1
                                                a0 = txt
                                                a0 += pos
                                                mem64[stack + frame.tok_ptr] = a0
                                                a1 = 0
                                                while pos <u tlen do
                                                    t0 = mem8[txt + pos]
                                                    pos += 1
                                                    if t0 == '"' then
                                                        break
                                                    end
                                                    a1 += 1
                                                end
                                                a0 = mem64[stack + frame.tok_ptr]
                                                invoke _xkb_fnv1a
                                                t1 = r0                 // name_hash

                                                // Allocate XkbType slot if space available
                                                t0:32 = mem32[km + XkbKeymap.type_cnt]
                                                if t0 <u XKB_MAX_TYPES then
                                                    a0 = t0
                                                    a1 = XkbType.SIZE
                                                    a0 *= a1
                                                    movi @a1, XkbKeymap.types
                                                    a1 += km
                                                    a1 += a0
                                                    mem32[a1 + XkbType.name_hash] = t1:32
                                                    t1 = 0
                                                    mem8[a1 + XkbType.mod_mask] = t1
                                                    mem8[a1 + XkbType.map_cnt] = t1
                                                    t0 += 1
                                                    mem32[km + XkbKeymap.type_cnt] = t0:32
                                                    mem64[stack + frame.tp] = a1
                                                else
                                                    t1 = 0
                                                    mem64[stack + frame.tp] = t1
                                                end

                                                // Find '{' of type block
                                                while pos <u tlen do
                                                    a0 = txt
                                                    a1 = tlen
                                                    a2 = pos
                                                    invoke _xkb_skip_ws_and_comments
                                                    pos = r0
                                                    if pos >=u tlen then
                                                        break
                                                    end
                                                    t0 = mem8[txt + pos]
                                                    pos += 1
                                                    if t0 == '{' then
                                                        break
                                                    end
                                                end

                                                // Parse inside type { ... } until '}'
                                                while pos <u tlen do
                                                    a0 = txt
                                                    a1 = tlen
                                                    a2 = pos
                                                    invoke _xkb_skip_ws_and_comments
                                                    pos = r0
                                                    if pos >=u tlen then
                                                        break
                                                    end
                                                    t0 = mem8[txt + pos]
                                                    if t0 == '}' then
                                                        pos += 1
                                                        break
                                                    end
                                                    if t0 == '"' then
                                                        pos += 1
                                                        while pos <u tlen do
                                                            t0 = mem8[txt + pos]
                                                            pos += 1
                                                            if t0 == '"' then
                                                                break
                                                            end
                                                        end
                                                        continue
                                                    end

                                                    // Ignore `preserve[...];`
                                                    t1 = pos
                                                    t1 += 9
                                                    if t1 <=u tlen then
                                                        a0 = txt
                                                        a0 += pos
                                                        t0:32 = mem32[a0]
                                                        movi @t1, 0x73657270        // "pres"
                                                        if t0 == t1 then
                                                            t0:32 = mem32[a0 + 4]
                                                            movi @t1, 0x65767265    // "erve"
                                                            if t0 == t1 then
                                                                pos += 8
                                                                while pos <u tlen do
                                                                    t0 = mem8[txt + pos]
                                                                    if t0 == ';' then
                                                                        pos += 1
                                                                        break
                                                                    end
                                                                    if t0 == '}' then
                                                                        break
                                                                    end
                                                                    pos += 1
                                                                end
                                                                continue
                                                            end
                                                        end
                                                    end

                                                    // Check `modifiers` (9 chars)
                                                    t1 = pos
                                                    t1 += 9
                                                    if t1 <=u tlen then
                                                        a0 = txt
                                                        a0 += pos
                                                        t0:32 = mem32[a0]
                                                        movi @t1, 0x69646F6D        // "modi"
                                                        if t0 == t1 then
                                                            t0:32 = mem32[a0 + 4]
                                                            movi @t1, 0x72656966    // "fier"
                                                            if t0 == t1 then
                                                                t0 = mem8[a0 + 8]
                                                                if t0 == 's' then
                                                                    pos += 9
                                                                    // Advance past '='
                                                                    while pos <u tlen do
                                                                        t0 = mem8[txt + pos]
                                                                        if t0 == '=' then
                                                                            pos += 1
                                                                            break
                                                                        end
                                                                        if t0 == ';' then
                                                                            break
                                                                        end
                                                                        if t0 == '}' then
                                                                            break
                                                                        end
                                                                        pos += 1
                                                                    end
                                                                    // Parse '+'-separated mod names until ';'
                                                                    while pos <u tlen do
                                                                        a0 = txt
                                                                        a1 = tlen
                                                                        a2 = pos
                                                                        invoke _xkb_skip_ws_and_comments
                                                                        pos = r0
                                                                        if pos >=u tlen then
                                                                            break
                                                                        end
                                                                        t0 = mem8[txt + pos]
                                                                        if t0 == ';' then
                                                                            pos += 1
                                                                            break
                                                                        end
                                                                        if t0 == '}' then
                                                                            break
                                                                        end
                                                                        if t0 == '+' then
                                                                            pos += 1
                                                                            continue
                                                                        end
                                                                        a0 = txt
                                                                        a0 += pos
                                                                        a1 = 0
                                                                        while pos <u tlen do
                                                                            t0 = mem8[txt + pos]
                                                                            if t0 >=u 'A' then
                                                                                if t0 <=u 'Z' then
                                                                                    a1 += 1
                                                                                    pos += 1
                                                                                    continue
                                                                                end
                                                                            end
                                                                            if t0 >=u 'a' then
                                                                                if t0 <=u 'z' then
                                                                                    a1 += 1
                                                                                    pos += 1
                                                                                    continue
                                                                                end
                                                                            end
                                                                            if t0 >=u '0' then
                                                                                if t0 <=u '9' then
                                                                                    a1 += 1
                                                                                    pos += 1
                                                                                    continue
                                                                                end
                                                                            end
                                                                            if t0 == '_' then
                                                                                a1 += 1
                                                                                pos += 1
                                                                                continue
                                                                            end
                                                                            break
                                                                        end
                                                                        if a1 == 0 then
                                                                            pos += 1
                                                                            continue
                                                                        end
                                                                        invoke _xkb_mod_name_bit
                                                                        t1 = r0
                                                                        a0 = mem64[stack + frame.tp]
                                                                        if a0 ~= 0 then
                                                                            t0 = mem8[a0 + XkbType.mod_mask]
                                                                            t0 |= t1
                                                                            mem8[a0 + XkbType.mod_mask] = t0
                                                                        end
                                                                    end
                                                                    continue
                                                                end
                                                            end
                                                        end
                                                    end

                                                    // Check `map[` (4 chars)
                                                    t1 = pos
                                                    t1 += 4
                                                    if t1 <=u tlen then
                                                        t0:32 = mem32[txt + pos]
                                                        movi @t1, 0x5B70616D        // "map["
                                                        if t0 == t1 then
                                                            pos += 4
                                                            t0 = 0
                                                            mem64[stack + frame.combo] = t0
                                                            // Parse '+'-separated mod names until ']'
                                                            while pos <u tlen do
                                                                a0 = txt
                                                                a1 = tlen
                                                                a2 = pos
                                                                invoke _xkb_skip_ws_and_comments
                                                                pos = r0
                                                                if pos >=u tlen then
                                                                    break
                                                                end
                                                                t0 = mem8[txt + pos]
                                                                if t0 == ']' then
                                                                    pos += 1
                                                                    break
                                                                end
                                                                if t0 == '}' then
                                                                    break
                                                                end
                                                                if t0 == '+' then
                                                                    pos += 1
                                                                    continue
                                                                end
                                                                a0 = txt
                                                                a0 += pos
                                                                a1 = 0
                                                                while pos <u tlen do
                                                                    t0 = mem8[txt + pos]
                                                                    if t0 >=u 'A' then
                                                                        if t0 <=u 'Z' then
                                                                            a1 += 1
                                                                            pos += 1
                                                                            continue
                                                                        end
                                                                    end
                                                                    if t0 >=u 'a' then
                                                                        if t0 <=u 'z' then
                                                                            a1 += 1
                                                                            pos += 1
                                                                            continue
                                                                        end
                                                                    end
                                                                    if t0 >=u '0' then
                                                                        if t0 <=u '9' then
                                                                            a1 += 1
                                                                            pos += 1
                                                                            continue
                                                                        end
                                                                    end
                                                                    if t0 == '_' then
                                                                        a1 += 1
                                                                        pos += 1
                                                                        continue
                                                                    end
                                                                    break
                                                                end
                                                                if a1 == 0 then
                                                                    pos += 1
                                                                    continue
                                                                end
                                                                invoke _xkb_mod_name_bit
                                                                t0 = mem64[stack + frame.combo]
                                                                t0 |= r0
                                                                mem64[stack + frame.combo] = t0
                                                            end

                                                            // Scan for `LevelN` or bare `N` ('1'..'4') before ';'
                                                            while pos <u tlen do
                                                                a0 = txt
                                                                a1 = tlen
                                                                a2 = pos
                                                                invoke _xkb_skip_ws_and_comments
                                                                pos = r0
                                                                if pos >=u tlen then
                                                                    break
                                                                end
                                                                t0 = mem8[txt + pos]
                                                                if t0 == ';' then
                                                                    pos += 1
                                                                    break
                                                                end
                                                                if t0 == '}' then
                                                                    break
                                                                end
                                                                a1 = 0xFF
                                                                if t0 >=u '1' then
                                                                    if t0 <=u '4' then
                                                                        a1 = t0
                                                                        a1 -= '1'
                                                                        pos += 1
                                                                    end
                                                                end
                                                                if a1 == 0xFF then
                                                                    if t0 == 'L' then
                                                                        t1 = pos
                                                                        t1 += 6
                                                                        if t1 <=u tlen then
                                                                            a0 = txt
                                                                            a0 += pos
                                                                            t0:32 = mem32[a0 + 1]
                                                                            movi @t1, 0x6C657665 // "evel"
                                                                            if t0 == t1 then
                                                                                t0 = mem8[a0 + 5]
                                                                                if t0 >=u '1' then
                                                                                    if t0 <=u '4' then
                                                                                        a1 = t0
                                                                                        a1 -= '1'
                                                                                        pos += 6
                                                                                    end
                                                                                end
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                                if a1 ~= 0xFF then
                                                                    a0 = mem64[stack + frame.tp]
                                                                    if a0 ~= 0 then
                                                                        t0 = mem8[a0 + XkbType.map_cnt]
                                                                        if t0 <u XKB_MAX_MAP_ENTS then
                                                                            a2 = a0
                                                                            a2 += t0
                                                                            t1 = mem64[stack + frame.combo]
                                                                            mem8[a2 + XkbType.map_mods] = t1
                                                                            mem8[a2 + XkbType.map_lvl] = a1
                                                                            t0 += 1
                                                                            mem8[a0 + XkbType.map_cnt] = t0
                                                                        end
                                                                    end
                                                                    // Skip rest of statement to ';'
                                                                    while pos <u tlen do
                                                                        t0 = mem8[txt + pos]
                                                                        if t0 == ';' then
                                                                            pos += 1
                                                                            break
                                                                        end
                                                                        if t0 == '}' then
                                                                            break
                                                                        end
                                                                        pos += 1
                                                                    end
                                                                    break
                                                                end
                                                                pos += 1
                                                            end
                                                            continue
                                                        end
                                                    end

                                                    pos += 1
                                                end
                                                continue
                                            end
                                        end
                                    end

                                    pos += 1
                                end
                                break
                            end
                        end
                    end
                end
                pos += 1
            end
        end
        ret
    end

// ============================================================================
// Internal Pass 3: _xkb_pass3_symbols(km, text, len, aliases, alias_cnt)
// ============================================================================

_xkb_pass3_symbols:
    do
        let km_in @ abi.arg0, txt_in @ abi.arg1, len_in @ abi.arg2, al_in @ abi.arg3, ac_in @ abi.arg4
        let km @ abi.s0, txt @ abi.s1, tlen @ abi.s2, pos @ abi.s3, depth @ abi.s4
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(aliases: u64, acnt: u64, cur_ev: u64, cur_grp: u64, cur_lvl: u64, cur_mod: u64, has_grp: u64, tok_ptr: u64), align 16
            km = km_in
            txt = txt_in
            tlen = len_in
            mem64[stack + frame.aliases] = al_in
            mem64[stack + frame.acnt] = ac_in
            pos = 0

            // Find `xkb_symbols`
            while pos <u tlen do
                a0 = txt
                a1 = tlen
                a2 = pos
                invoke _xkb_skip_ws_and_comments
                pos = r0
                if pos >=u tlen then
                    break
                end

                t0 = mem8[txt + pos]
                if t0 == '"' then
                    pos += 1
                    while pos <u tlen do
                        t0 = mem8[txt + pos]
                        pos += 1
                        if t0 == '"' then
                            break
                        end
                    end
                    continue
                end

                t0 = pos
                t0 += 11
                if t0 <=u tlen then
                    a0 = txt
                    a0 += pos
                    t0:32 = mem32[a0]
                    movi @t1, 0x5F626B78            // "xkb_"
                    if t0 == t1 then
                        t0:32 = mem32[a0 + 4]
                        movi @t1, 0x626D7973        // "symb"
                        if t0 == t1 then
                            t0 = mem8[a0 + 8]
                            if t0 == 'o' then
                                pos += 11
                                // Advance to outer '{'
                                while pos <u tlen do
                                    a0 = txt
                                    a1 = tlen
                                    a2 = pos
                                    invoke _xkb_skip_ws_and_comments
                                    pos = r0
                                    if pos >=u tlen then
                                        break
                                    end
                                    t0 = mem8[txt + pos]
                                    pos += 1
                                    if t0 == '{' then
                                        break
                                    end
                                end

                                depth = 1
                                while pos <u tlen do
                                    a0 = txt
                                    a1 = tlen
                                    a2 = pos
                                    invoke _xkb_skip_ws_and_comments
                                    pos = r0
                                    if pos >=u tlen then
                                        break
                                    end

                                    t0 = mem8[txt + pos]
                                    if t0 == '{' then
                                        depth += 1
                                        pos += 1
                                        continue
                                    end
                                    if t0 == '}' then
                                        depth -= 1
                                        pos += 1
                                        if depth == 0 then
                                            break
                                        end
                                        continue
                                    end
                                    if t0 == '"' then
                                        pos += 1
                                        while pos <u tlen do
                                            t0 = mem8[txt + pos]
                                            pos += 1
                                            if t0 == '"' then
                                                break
                                            end
                                        end
                                        continue
                                    end

                                    // Check `key <TAG> { ... }`
                                    if depth == 1 then
                                        t1 = pos
                                        t1 += 5
                                        if t1 <=u tlen then
                                            t0:32 = mem32[txt + pos]
                                            movi @t1, 0x2079656B        // "key "
                                            if t0 == t1 then
                                                pos += 4
                                                a0 = txt
                                                a1 = tlen
                                                a2 = pos
                                                invoke _xkb_skip_ws_and_comments
                                                pos = r0
                                                if pos >=u tlen then
                                                    break
                                                end
                                                t0 = mem8[txt + pos]
                                                if t0 ~= '<' then
                                                    continue
                                                end
                                                pos += 1
                                                a0 = txt
                                                a1 = tlen
                                                a2 = pos
                                                invoke _xkb_pack_tag
                                                a3 = r0                 // tag
                                                pos = r1

                                                // Resolve tag -> evdev (with alias fallback)
                                                a0 = km
                                                a1 = mem64[stack + frame.aliases]
                                                a2 = mem64[stack + frame.acnt]
                                                invoke _xkb_resolve_tag
                                                mem64[stack + frame.cur_ev] = r0

                                                // Find '{' of key block
                                                while pos <u tlen do
                                                    a0 = txt
                                                    a1 = tlen
                                                    a2 = pos
                                                    invoke _xkb_skip_ws_and_comments
                                                    pos = r0
                                                    if pos >=u tlen then
                                                        break
                                                    end
                                                    t0 = mem8[txt + pos]
                                                    pos += 1
                                                    if t0 == '{' then
                                                        break
                                                    end
                                                end

                                                // If unmapped key, skip balanced { ... } block
                                                t0 = mem64[stack + frame.cur_ev]
                                                if t0 >=u XKB_MAX_KEYS then
                                                    a0 = 1
                                                    while pos <u tlen do
                                                        t0 = mem8[txt + pos]
                                                        pos += 1
                                                        if t0 == '{' then
                                                            a0 += 1
                                                        elseif t0 == '}' then
                                                            a0 -= 1
                                                            if a0 == 0 then
                                                                break
                                                            end
                                                        end
                                                    end
                                                    continue
                                                end

                                                // Parse inside key { ... }
                                                t0 = 0
                                                mem64[stack + frame.cur_grp] = t0
                                                while pos <u tlen do
                                                    a0 = txt
                                                    a1 = tlen
                                                    a2 = pos
                                                    invoke _xkb_skip_ws_and_comments
                                                    pos = r0
                                                    if pos >=u tlen then
                                                        break
                                                    end
                                                    t0 = mem8[txt + pos]
                                                    if t0 == '}' then
                                                        pos += 1
                                                        break
                                                    end

                                                    // Check `type` (type="..." or type[GroupN]="...")
                                                    t1 = pos
                                                    t1 += 5
                                                    if t1 <=u tlen then
                                                        t0:32 = mem32[txt + pos]
                                                        movi @t1, 0x65707974        // "type"
                                                        if t0 == t1 then
                                                            pos += 4
                                                            t0 = 0
                                                            mem64[stack + frame.has_grp] = t0
                                                            mem64[stack + frame.cur_grp] = t0
                                                            // Optional [GroupN]
                                                            if pos <u tlen then
                                                                t0 = mem8[txt + pos]
                                                                if t0 == '[' then
                                                                    t0 = 1
                                                                    mem64[stack + frame.has_grp] = t0
                                                                    pos += 1
                                                                    while pos <u tlen do
                                                                        t0 = mem8[txt + pos]
                                                                        pos += 1
                                                                        if t0 == ']' then
                                                                            break
                                                                        end
                                                                        if t0 >=u '1' then
                                                                            if t0 <=u '4' then
                                                                                t0 -= '1'
                                                                                mem64[stack + frame.cur_grp] = t0
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                            end
                                                            // Find opening '"'
                                                            while pos <u tlen do
                                                                t0 = mem8[txt + pos]
                                                                if t0 == '"' then
                                                                    pos += 1
                                                                    break
                                                                end
                                                                if t0 == '}' then
                                                                    break
                                                                end
                                                                pos += 1
                                                            end
                                                            if pos >=u tlen then
                                                                break
                                                            end
                                                            t0 = mem8[txt + pos]
                                                            if t0 == '}' then
                                                                continue
                                                            end
                                                            a0 = txt
                                                            a0 += pos
                                                            mem64[stack + frame.tok_ptr] = a0
                                                            a1 = 0
                                                            while pos <u tlen do
                                                                t0 = mem8[txt + pos]
                                                                pos += 1
                                                                if t0 == '"' then
                                                                    break
                                                                end
                                                                a1 += 1
                                                            end
                                                            a0 = mem64[stack + frame.tok_ptr]
                                                            invoke _xkb_fnv1a
                                                            a2 = r0                 // type hash

                                                            // Find matching type index in km.types[]
                                                            a0 = 0
                                                            a1:32 = mem32[km + XkbKeymap.type_cnt]
                                                            while a0 <u a1 do
                                                                t0 = a0
                                                                t1 = XkbType.SIZE
                                                                t0 *= t1
                                                                movi @t1, XkbKeymap.types
                                                                t1 += km
                                                                t1 += t0
                                                                t0:32 = mem32[t1 + XkbType.name_hash]
                                                                if t0 == a2 then
                                                                    // Found type index a0!
                                                                    t0 = mem64[stack + frame.cur_ev]
                                                                    t0 <<= 2
                                                                    t1 = km
                                                                    t1 += XkbKeymap.key_type
                                                                    t1 += t0
                                                                    a3 = mem64[stack + frame.has_grp]
                                                                    if a3 ~= 0 then
                                                                        t0 = mem64[stack + frame.cur_grp]
                                                                        mem8[t1 + t0] = a0
                                                                    else
                                                                        // Default type applies to all 4 groups
                                                                        mem8[t1 + 0] = a0
                                                                        mem8[t1 + 1] = a0
                                                                        mem8[t1 + 2] = a0
                                                                        mem8[t1 + 3] = a0
                                                                    end
                                                                    break
                                                                end
                                                                a0 += 1
                                                            end
                                                            continue
                                                        end
                                                    end

                                                    // Check `symbols[GroupN]`
                                                    t1 = pos
                                                    t1 += 8
                                                    if t1 <=u tlen then
                                                        t0:32 = mem32[txt + pos]
                                                        movi @t1, 0x626D7973        // "symb"
                                                        if t0 == t1 then
                                                            pos += 7
                                                            t0 = 0
                                                            mem64[stack + frame.cur_grp] = t0
                                                            while pos <u tlen do
                                                                t0 = mem8[txt + pos]
                                                                pos += 1
                                                                if t0 == ']' then
                                                                    break
                                                                end
                                                                if t0 == '}' then
                                                                    pos -= 1
                                                                    break
                                                                end
                                                                if t0 >=u '1' then
                                                                    if t0 <=u '4' then
                                                                        t0 -= '1'
                                                                        mem64[stack + frame.cur_grp] = t0
                                                                    end
                                                                end
                                                            end
                                                            continue
                                                        end
                                                    end

                                                    // Check `[ sym0, sym1, sym2, sym3 ]`
                                                    t0 = mem8[txt + pos]
                                                    if t0 == '[' then
                                                        pos += 1
                                                        t0 = 0
                                                        mem64[stack + frame.cur_lvl] = t0
                                                        while pos <u tlen do
                                                            a0 = txt
                                                            a1 = tlen
                                                            a2 = pos
                                                            invoke _xkb_skip_ws_and_comments
                                                            pos = r0
                                                            if pos >=u tlen then
                                                                break
                                                            end
                                                            t0 = mem8[txt + pos]
                                                            if t0 == ']' then
                                                                pos += 1
                                                                // Advance cur_grp for shorthand multi-group lists
                                                                t0 = mem64[stack + frame.cur_grp]
                                                                t0 += 1
                                                                mem64[stack + frame.cur_grp] = t0
                                                                break
                                                            end
                                                            if t0 == '}' then
                                                                break
                                                            end
                                                            if t0 == ',' then
                                                                t0 = mem64[stack + frame.cur_lvl]
                                                                t0 += 1
                                                                mem64[stack + frame.cur_lvl] = t0
                                                                pos += 1
                                                                continue
                                                            end
                                                            if t0 == '{' then
                                                                // Skip multi-sym sub-brace `{ s0, s1 }`
                                                                pos += 1
                                                                while pos <u tlen do
                                                                    t0 = mem8[txt + pos]
                                                                    pos += 1
                                                                    if t0 == '}' then
                                                                        break
                                                                    end
                                                                end
                                                                continue
                                                            end

                                                            // Read keysym token
                                                            a0 = txt
                                                            a0 += pos
                                                            a1 = 0
                                                            while pos <u tlen do
                                                                t0 = mem8[txt + pos]
                                                                if t0 == ',' then
                                                                    break
                                                                end
                                                                if t0 == ']' then
                                                                    break
                                                                end
                                                                if t0 == '}' then
                                                                    break
                                                                end
                                                                if t0 == ' ' then
                                                                    break
                                                                end
                                                                if t0 == 9 then
                                                                    break
                                                                end
                                                                if t0 == 10 then
                                                                    break
                                                                end
                                                                if t0 == 13 then
                                                                    break
                                                                end
                                                                if t0 == '/' then
                                                                    break
                                                                end
                                                                a1 += 1
                                                                pos += 1
                                                            end

                                                            if a1 == 0 then
                                                                pos += 1
                                                                continue
                                                            end

                                                            t0 = mem64[stack + frame.cur_grp]
                                                            if t0 <u XKB_MAX_GROUPS then
                                                                t1 = mem64[stack + frame.cur_lvl]
                                                                if t1 <u XKB_MAX_LEVELS then
                                                                    invoke xkb_parse_keysym
                                                                    a2 = r0
                                                                    if a2 ~= 0 then
                                                                        // Store at syms[(cur_ev*16 + cur_grp*4 + cur_lvl)*4]
                                                                        a0 = mem64[stack + frame.cur_ev]
                                                                        a0 <<= 4
                                                                        a1 = mem64[stack + frame.cur_grp]
                                                                        a1 <<= 2
                                                                        a0 += a1
                                                                        a1 = mem64[stack + frame.cur_lvl]
                                                                        a0 += a1
                                                                        a0 <<= 2
                                                                        a1 = km
                                                                        a1 += XkbKeymap.syms
                                                                        mem32[a1 + a0] = a2:32
                                                                        t0 = 1
                                                                        mem32[km + XkbKeymap.valid] = t0:32
                                                                    end
                                                                end
                                                            end
                                                        end
                                                        continue
                                                    end

                                                    // Skip quoted strings inside key block
                                                    if t0 == '"' then
                                                        pos += 1
                                                        while pos <u tlen do
                                                            t0 = mem8[txt + pos]
                                                            pos += 1
                                                            if t0 == '"' then
                                                                break
                                                            end
                                                        end
                                                        continue
                                                    end

                                                    pos += 1
                                                end
                                                continue
                                            end
                                        end

                                        // Check `modifier_map <Mod> { <TAG>, ... };`
                                        t1 = pos
                                        t1 += 13
                                        if t1 <=u tlen then
                                            a0 = txt
                                            a0 += pos
                                            t0:32 = mem32[a0]
                                            movi @t1, 0x69646F6D        // "modi"
                                            if t0 == t1 then
                                                t0:32 = mem32[a0 + 8]
                                                movi @t1, 0x70616D5F    // "_map"
                                                if t0 == t1 then
                                                    pos += 12
                                                    a0 = txt
                                                    a1 = tlen
                                                    a2 = pos
                                                    invoke _xkb_skip_ws_and_comments
                                                    pos = r0
                                                    a0 = txt
                                                    a0 += pos
                                                    a1 = 0
                                                    while pos <u tlen do
                                                        t0 = mem8[txt + pos]
                                                        if t0 == ' ' then
                                                            break
                                                        end
                                                        if t0 == 9 then
                                                            break
                                                        end
                                                        if t0 == '{' then
                                                            break
                                                        end
                                                        a1 += 1
                                                        pos += 1
                                                    end
                                                    invoke _xkb_mod_name_bit
                                                    mem64[stack + frame.cur_mod] = r0

                                                    // Find '{'
                                                    while pos <u tlen do
                                                        a0 = txt
                                                        a1 = tlen
                                                        a2 = pos
                                                        invoke _xkb_skip_ws_and_comments
                                                        pos = r0
                                                        if pos >=u tlen then
                                                            break
                                                        end
                                                        t0 = mem8[txt + pos]
                                                        pos += 1
                                                        if t0 == '{' then
                                                            break
                                                        end
                                                    end

                                                    // Scan `<TAG>` inside `{ ... }`
                                                    while pos <u tlen do
                                                        a0 = txt
                                                        a1 = tlen
                                                        a2 = pos
                                                        invoke _xkb_skip_ws_and_comments
                                                        pos = r0
                                                        if pos >=u tlen then
                                                            break
                                                        end
                                                        t0 = mem8[txt + pos]
                                                        if t0 == '}' then
                                                            pos += 1
                                                            break
                                                        end
                                                        if t0 == '<' then
                                                            pos += 1
                                                            a0 = txt
                                                            a1 = tlen
                                                            a2 = pos
                                                            invoke _xkb_pack_tag
                                                            a3 = r0
                                                            pos = r1

                                                            a0 = km
                                                            a1 = mem64[stack + frame.aliases]
                                                            a2 = mem64[stack + frame.acnt]
                                                            invoke _xkb_resolve_tag
                                                            a1 = r0
                                                            if a1 <u XKB_MAX_KEYS then
                                                                a0 = km
                                                                a0 += XkbKeymap.mod_map
                                                                t0 = mem8[a0 + a1]
                                                                t1 = mem64[stack + frame.cur_mod]
                                                                t0 |= t1
                                                                mem8[a0 + a1] = t0
                                                            end
                                                            continue
                                                        end
                                                        pos += 1
                                                    end
                                                    continue
                                                end
                                            end
                                        end
                                    end

                                    pos += 1
                                end
                                break
                            end
                        end
                    end
                end
                pos += 1
            end
        end
        ret
    end

// ============================================================================
// Public: xkb_compile(km: *XkbKeymap, text: *const u8, len: usize): bool
// ============================================================================

xkb_compile:
    do
        let km_in @ abi.arg0, txt_in @ abi.arg1, len_in @ abi.arg2
        let km @ abi.s0, txt @ abi.s1, tlen @ abi.s2, acnt @ abi.s3
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        if km_in == 0 then
            r0 = 0
            ret
        end
        if txt_in == 0 then
            r0 = 0
            ret
        end
        if len_in == 0 then
            r0 = 0
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(aliases: u8[512]), align 16
            km = km_in
            txt = txt_in
            tlen = len_in

            // Zero XkbKeymap (19976 bytes = 2497 qwords)
            t0 = 0
            t1 = 0
            movi @a0, XkbKeymap.SIZE
            while t0 <u a0 do
                mem64[km + t0] = t1
                t0 += 8
            end

            // Initialize key_type[0..1023] = 0xFF (auto)
            a0 = km
            a0 += XkbKeymap.key_type
            t0 = 0
            t1 = 0xFF
            while t0 <u 1024 do
                mem8[a0 + t0] = t1
                t0 += 1
            end

            // Pass 1: xkb_keycodes (populates kc_tag[] and stack-local aliases[])
            a0 = km
            a1 = txt
            a2 = tlen
            addr_stack @a3, frame.aliases
            invoke _xkb_pass1_keycodes
            acnt = r0

            // Pass 2: xkb_types (populates types[] and type_cnt)
            a0 = km
            a1 = txt
            a2 = tlen
            invoke _xkb_pass2_types

            // Pass 3: xkb_symbols (populates key_type[], syms[], mod_map[], valid)
            a0 = km
            a1 = txt
            a2 = tlen
            addr_stack @a3, frame.aliases
            a4 = acnt
            invoke _xkb_pass3_symbols

            t0:32 = mem32[km + XkbKeymap.valid]
            r0 = t0
        end
        ret
    end

end
