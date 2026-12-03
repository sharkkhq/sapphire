// tools/defogger/ui/xkb.asm — Layer 1: Pure-Assembly XKB Keymap Text Compiler & Lookup
// Zero OS calls, zero heap allocations, 0 bytes emitted on import.
// Compiles the full XKB keymap text string sent by Wayland compositors over wl_keyboard.keymap:
//   - xkb_keycodes : <NAME> = code; and alias <A> = <B>;
//   - xkb_types    : type "NAME" { modifiers = ...; map[...] = LevelN; };
//   - xkb_symbols  : key <NAME> { type="...", symbols[GroupN]=[ s0, s1, s2, s3 ] };
//                    plus modifier_map <Mod> { <KEY>, ... };
// Supports multi-layout (US, DE, FR, etc.), multi-group, 4 shift/AltGr levels, and wtype keymaps.

if_arch x86_64
else
    assert 0
end

bits 64

XKB_MAX_KEYS     = 256
XKB_MAX_GROUPS   = 2
XKB_MAX_LEVELS   = 4
XKB_MAX_TYPES    = 32
XKB_MAX_MAP_ENTS = 16
XKB_MAX_ALIASES  = 64

// Modifier bitmask (matches XKB core + virtual mod positions)
XKB_MOD_SHIFT    = 1 << 0
XKB_MOD_LOCK     = 1 << 1
XKB_MOD_CTRL     = 1 << 2
XKB_MOD_MOD1     = 1 << 3       // Alt
XKB_MOD_MOD2     = 1 << 4       // NumLock
XKB_MOD_MOD3     = 1 << 5       // LevelFive
XKB_MOD_MOD4     = 1 << 6       // Super
XKB_MOD_MOD5     = 1 << 7       // LevelThree / AltGr

// High bit marks special navigation/control keys (low 8 bits = evdev code, bits 8..15 = ascii)
XKB_SP_FLAG      = 0x80000000

struct XkbType
    name_hash: u32              // +0  FNV-1a 32-bit hash of type name
    mod_mask:  u8               // +4  active modifier mask
    map_cnt:   u8               // +5  number of map[] entries (0..16)
    pad0:      u16              // +6
    map_mods:  u8[16]           // +8..23
    map_lvl:   u8[16]           // +24..39 (0..3)
end
assert XkbType.SIZE == 40

struct XkbKeymap
    valid:      u32             // +0  1 if compiled keymap is active
    type_cnt:   u32             // +4  number of parsed xkb_types (0..32)
    kc_tag:     u32[256]        // +8..1031    packed 4-byte keycode name tag per evdev (0..255)
    mod_map:    u8[256]         // +1032..1287 modifier_map bitmask per evdev
    key_type:   u8[512]         // +1288..1799 type index per [evdev*2 + grp] (0xFF = auto)
    syms:       u32[2048]       // +1800..9991 codepoint or XKB_SP_FLAG per [evdev*8 + grp*4 + lvl]
    types:      u8[1280]        // +9992..11271 XkbType[32] (32 * 40 = 1280)
end
assert XkbKeymap.SIZE == 11272

// ---- Contracts ----
contract xkb_fnv1a
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, flags
    stack_max 0
    stack_net 0
end

contract xkb_mod_name_bit
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, flags
    stack_max 0
    stack_net 0
end

contract xkb_keysym_to_cp
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, flags
    stack_max 32
    stack_net 0
end

contract xkb_compile
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract xkb_lookup
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, r8, r9, r10, flags
    stack_max 0
    stack_net 0
end

region rodata, align=8

// Compact sorted-or-linear table of (FNV-1a hash of keysym name, codepoint/special)
// Special entries have XKB_SP_FLAG | (ascii << 8) | evdev
// Verified FNV-1a 32-bit hashes (offset=0x811c9dc5, prime=0x01000193)
xkb_sym_table:
    // Control / navigation keys
    dword 0xCC01B1DF, XKB_SP_FLAG | (13 << 8) | 28  // Return
    dword 0x43E9CAF7, XKB_SP_FLAG | (13 << 8) | 28  // KP_Enter
    dword 0xB7BB7226, XKB_SP_FLAG | (27 << 8) | 1   // Escape
    dword 0xFB8358EC, XKB_SP_FLAG | (9 << 8)  | 15  // Tab
    dword 0xA5AC4A56, XKB_SP_FLAG | (9 << 8)  | 15  // ISO_Left_Tab
    dword 0x06DDDC6C, XKB_SP_FLAG | (8 << 8)  | 14  // BackSpace
    dword 0x5797EA6A, XKB_SP_FLAG | 111             // Delete
    dword 0x42F35940, XKB_SP_FLAG | 103             // Up
    dword 0xA4995035, XKB_SP_FLAG | 108             // Down
    dword 0x92773890, XKB_SP_FLAG | 105             // Left
    dword 0x1E9E9F85, XKB_SP_FLAG | 106             // Right
    dword 0x52F50EAE, XKB_SP_FLAG | 102             // Home
    dword 0xCF93764A, XKB_SP_FLAG | 107             // End
    dword 0xF0345857, XKB_SP_FLAG | 104             // Prior
    dword 0x61203A5E, XKB_SP_FLAG | 104             // Page_Up
    dword 0xDCE2DA08, XKB_SP_FLAG | 109             // Next
    dword 0xC12433A7, XKB_SP_FLAG | 109             // Page_Down
    // ASCII punctuation & symbols
    dword 0x3553E285, ' '                           // space
    dword 0x28B1494D, '!'                           // exclam
    dword 0xF1025367, '"'                           // quotedbl
    dword 0x89C104D1, '#'                           // numbersign
    dword 0xF364BD3F, '$'                           // dollar
    dword 0x75F9FA5A, '%'                           // percent
    dword 0xEBB16704, '&'                           // ampersand
    dword 0xDFF65064, 39                            // apostrophe
    dword 0xD8B00142, '('                           // parenleft
    dword 0xB75888AF, ')'                           // parenright
    dword 0xEF8A6081, '*'                           // asterisk
    dword 0xC4ADC675, '+'                           // plus
    dword 0xBFFA8578, ','                           // comma
    dword 0xF7FA3DAF, '-'                           // minus
    dword 0x99C94704, '.'                           // period
    dword 0xCB73E8EA, '/'                           // slash
    dword 0x497E753C, ':'                           // colon
    dword 0x0415D01E, ';'                           // semicolon
    dword 0x216B57B8, '<'                           // less
    dword 0x2F7508EF, '='                           // equal
    dword 0x50C80B99, '>'                           // greater
    dword 0x06D5A845, '?'                           // question
    dword 0x57251588, '@'                           // at
    dword 0x24FCE6CA, '['                           // bracketleft
    dword 0x6F17FB77, 92                            // backslash
    dword 0x793FFC17, ']'                           // bracketright
    dword 0x99783799, '^'                           // asciicircum
    dword 0x34FDBABD, '_'                           // underscore
    dword 0x9068BB32, '`'                           // grave
    dword 0xC02D8749, '{'                           // braceleft
    dword 0x76B77D1A, '|'                           // bar
    dword 0x005757EA, '}'                           // braceright
    dword 0x447E37D6, '~'                           // asciitilde
    // Keypad digits/operators
    dword 0x9CD26029, '0'                           // KP_0
    dword 0x9BD25E96, '1'                           // KP_1
    dword 0x9AD25D03, '2'                           // KP_2
    dword 0x99D25B70, '3'                           // KP_3
    dword 0xA0D26675, '4'                           // KP_4
    dword 0x9FD264E2, '5'                           // KP_5
    dword 0x9ED2634F, '6'                           // KP_6
    dword 0x9DD261BC, '7'                           // KP_7
    dword 0xA4D26CC1, '8'                           // KP_8
    dword 0xA3D26B2E, '9'                           // KP_9
    dword 0xE52A6E86, '+'                           // KP_Add
    dword 0x98502637, '-'                           // KP_Subtract
    dword 0xB58DDF8B, '*'                           // KP_Multiply
    dword 0x45198E8A, '/'                           // KP_Divide
    dword 0x89F05D1A, '.'                           // KP_Decimal
    // Common European Latin-1 (DE / FR)
    dword 0xDCE7BC5D, 0x00E4                        // adiaeresis
    dword 0x1D5D1B7D, 0x00C4                        // Adiaeresis
    dword 0xAC383D0F, 0x00F6                        // odiaeresis
    dword 0x7D6A812F, 0x00D6                        // Odiaeresis
    dword 0xC4289591, 0x00FC                        // udiaeresis
    dword 0x3CA109B1, 0x00DC                        // Udiaeresis
    dword 0xCACE6F82, 0x00DF                        // ssharp
    dword 0x8968339C, 0x00E9                        // eacute
    dword 0xFF5E60A1, 0x00E8                        // egrave
    dword 0x4235DA1E, 0x00EA                        // ecircumflex
    dword 0xC2989ACD, 0x00E0                        // agrave
    dword 0x4C44B630, 0x00E7                        // ccedilla
    dword 0x2D2DF8B1, 0x00F9                        // ugrave
    dword 0xFCDD0CCC, 0x00A7                        // section
    dword 0x98D3BE69, 0x00B0                        // degree
    dword 0x582E1177, 0x00B5                        // mu
    dword 0xE1CBE609, 0x20AC                        // EuroSign
    dword 0x4E88AE7D, 0x00A3                        // sterling
    dword 0x28770CBA, 0x00B2                        // twosuperior
    dword 0xD33350C4, 0x00B3                        // threesuperior
    dword 0xD129BBA8, 0x00B9                        // onesuperior
    dword 0x00000000, 0x00000000                    // sentinel

end

region text, align=16

// xkb_fnv1a(rdi=str, rsi=len) -> eax=FNV-1a 32-bit hash
xkb_fnv1a:
    mov eax, 0x811C9DC5
    xor ecx, ecx
.lp:
    cmp rcx, rsi
    jae .done
    movzx edx, byte [rdi + rcx]
    xor eax, edx
    imul eax, 0x01000193
    add rcx, 1
    jmp .lp
.done:
    ret

// xkb_mod_name_bit(rdi=name, rsi=len) -> eax=modifier bitmask (0 if unknown)
xkb_mod_name_bit:
    test rsi, rsi
    jz .zero
    movzx eax, byte [rdi]
    cmp rsi, 5
    je .len5
    cmp rsi, 4
    je .len4
    cmp rsi, 7
    je .len7
    cmp rsi, 3
    je .len3
    cmp rsi, 10
    je .len10
    cmp rsi, 9
    je .len9
    jmp .zero
.len3:
    cmp al, 'A'                     // Alt
    jne .zero
    mov eax, XKB_MOD_MOD1
    ret
.len4:
    cmp al, 'L'                     // Lock
    jne .l4_mod
    mov eax, XKB_MOD_LOCK
    ret
.l4_mod:
    cmp al, 'M'                     // Mod1..Mod5
    jne .zero
    movzx ecx, byte [rdi + 3]
    cmp cl, '1'
    je .m1
    cmp cl, '2'
    je .m2
    cmp cl, '3'
    je .m3
    cmp cl, '4'
    je .m4
    cmp cl, '5'
    je .m5
    jmp .zero
.m1:
    mov eax, XKB_MOD_MOD1
    ret
.m2:
    mov eax, XKB_MOD_MOD2
    ret
.m3:
    mov eax, XKB_MOD_MOD3
    ret
.m4:
    mov eax, XKB_MOD_MOD4
    ret
.m5:
    mov eax, XKB_MOD_MOD5
    ret
.len5:
    cmp al, 'S'
    jne .zero
    cmp byte [rdi + 1], 'h'         // Shift
    je .is_sh
    cmp byte [rdi + 1], 'u'         // Super
    je .is_su
    jmp .zero
.is_sh:
    mov eax, XKB_MOD_SHIFT
    ret
.is_su:
    mov eax, XKB_MOD_MOD4
    ret
.len7:
    cmp al, 'C'                     // Control
    je .is_ct
    cmp al, 'N'                     // NumLock
    je .is_nl
    jmp .zero
.is_ct:
    mov eax, XKB_MOD_CTRL
    ret
.is_nl:
    mov eax, XKB_MOD_MOD2
    ret
.len9:
    cmp al, 'L'                     // LevelFive
    jne .zero
    mov eax, XKB_MOD_MOD3
    ret
.len10:
    cmp al, 'L'                     // LevelThree
    jne .zero
    mov eax, XKB_MOD_MOD5
    ret
.zero:
    xor eax, eax
    ret

// xkb_keysym_to_cp(rdi=sym_name, rsi=len) -> eax=codepoint or XKB_SP_FLAG|evdev (0 if unknown)
xkb_keysym_to_cp:
    test rsi, rsi
    jz .zero
    // Single ASCII character (a-z, A-Z, 0-9)
    cmp rsi, 1
    jne .chk_uhex
    movzx eax, byte [rdi]
    ret

.chk_uhex:
    // Uxxxx (e.g. U0032, U2026)
    cmp byte [rdi], 'U'
    jne .chk_0x
    cmp rsi, 5
    jb .tbl_lookup
    cmp rsi, 7
    ja .tbl_lookup
    mov r8d, 1
    jmp .parse_hex

.chk_0x:
    // 0xXXXX
    cmp rsi, 3
    jb .tbl_lookup
    cmp byte [rdi], '0'
    jne .tbl_lookup
    cmp byte [rdi + 1], 'x'
    jne .tbl_lookup
    mov r8d, 2

.parse_hex:
    xor eax, eax
.hx_lp:
    cmp r8, rsi
    jae .hx_done
    movzx edx, byte [rdi + r8]
    cmp dl, '0'
    jb .tbl_lookup
    cmp dl, '9'
    jbe .hx_d
    cmp dl, 'A'
    jb .tbl_lookup
    cmp dl, 'F'
    jbe .hx_u
    cmp dl, 'a'
    jb .tbl_lookup
    cmp dl, 'f'
    ja .tbl_lookup
    sub dl, 'a' - 10
    jmp .hx_add
.hx_u:
    sub dl, 'A' - 10
    jmp .hx_add
.hx_d:
    sub dl, '0'
.hx_add:
    shl eax, 4
    or eax, edx
    add r8, 1
    jmp .hx_lp
.hx_done:
    // If 0x0100XXXX (X11 Unicode keysym), strip 0x01000000
    mov ecx, eax
    and ecx, 0xFF000000
    cmp ecx, 0x01000000
    jne .hx_chk_x11
    and eax, 0x00FFFFFF
    ret
.hx_chk_x11:
    // Map standard X11 function/control hex keysyms (0xff08..0xff56) to XKB_SP_FLAG
    cmp eax, 0xFF0D                 // Return
    je .hx_ret_sp
    cmp eax, 0xFF1B                 // Escape
    je .hx_esc_sp
    cmp eax, 0xFF09                 // Tab
    je .hx_tab_sp
    cmp eax, 0xFF08                 // BackSpace
    je .hx_bs_sp
    cmp eax, 0xFF51                 // Left
    je .hx_left_sp
    cmp eax, 0xFF52                 // Up
    je .hx_up_sp
    cmp eax, 0xFF53                 // Right
    je .hx_right_sp
    cmp eax, 0xFF54                 // Down
    je .hx_down_sp
    ret
.hx_ret_sp:
    mov eax, XKB_SP_FLAG | (13 << 8) | 28
    ret
.hx_esc_sp:
    mov eax, XKB_SP_FLAG | (27 << 8) | 1
    ret
.hx_tab_sp:
    mov eax, XKB_SP_FLAG | (9 << 8) | 15
    ret
.hx_bs_sp:
    mov eax, XKB_SP_FLAG | (8 << 8) | 14
    ret
.hx_left_sp:
    mov eax, XKB_SP_FLAG | 105
    ret
.hx_up_sp:
    mov eax, XKB_SP_FLAG | 103
    ret
.hx_right_sp:
    mov eax, XKB_SP_FLAG | 106
    ret
.hx_down_sp:
    mov eax, XKB_SP_FLAG | 108
    ret

.tbl_lookup:
    call xkb_fnv1a                  // eax = hash
    lea r9, [rel xkb_sym_table]
.tb_lp:
    mov r10d, [r9]
    test r10d, r10d
    jz .zero
    cmp r10d, eax
    je .tb_hit
    add r9, 8
    jmp .tb_lp
.tb_hit:
    mov eax, [r9 + 4]
    ret

.zero:
    xor eax, eax
    ret

// ============================================================================
// xkb_compile(rdi=XkbKeymap*, rsi=text_ptr, rdx=text_len) -> rax (1=ok, 0=fail)
// Compiles a compositor XKB keymap string into XkbKeymap in 3 clean passes:
//   Pass 1: xkb_keycodes (maps <TAG> -> evdev code = xkb_code - 8)
//   Pass 2: xkb_types    (maps type "NAME" -> mod_mask + map[mods]=LevelN)
//   Pass 3: xkb_symbols  (maps key <TAG> { type=..., symbols[GroupN]=[...] } + modifier_map)
// ============================================================================
xkb_compile:
    frame save rbx, r12, r13, r14, r15, locals(km: u64, txt: u64, tlen: u64, sec_end: u64, cur_ev: u32, cur_grp: u32, cur_lvl: u32, cur_type: u32, cur_mod: u32, pad0: u32), align 16
        mov [rsp + frame.km], rdi
        mov [rsp + frame.txt], rsi
        mov [rsp + frame.tlen], rdx

        // Zero XkbKeymap (11272 bytes = 1409 qwords)
        xor eax, eax
        mov ecx, XkbKeymap.SIZE >> 3
        mov r8, rdi
    .z_lp:
        mov [r8], rax
        add r8, 8
        sub ecx, 1
        jnz .z_lp

        // Initialize key_type[0..511] = 0xFF (auto)
        lea r8, [rdi + XkbKeymap.key_type]
        mov ecx, 512
    .kt_init:
        mov byte [r8 + rcx - 1], 0xFF
        sub ecx, 1
        jnz .kt_init

        test rsi, rsi
        jz .fail
        test rdx, rdx
        jz .fail

        mov rbx, rdi                // XkbKeymap*
        mov r12, rsi                // text_ptr
        mov r13, rdx                // text_len

        // ============================================================
        // PASS 1: Scan xkb_keycodes for `<TAG> = <num>;`
        // ============================================================
        xor r14, r14
    .p1_find:
        lea rax, [r14 + 12]
        cmp rax, r13
        jae .p2_start
        cmp dword [r12 + r14], 0x5F626B78       // "xkb_"
        jne .p1_f_nxt
        cmp dword [r12 + r14 + 4], 0x6379656B   // "keyc"
        je .p1_in_sec
    .p1_f_nxt:
        add r14, 1
        jmp .p1_find

    .p1_in_sec:
        // Find opening '{'
    .p1_ob:
        cmp r14, r13
        jae .p2_start
        cmp byte [r12 + r14], '{'
        je .p1_scan
        add r14, 1
        jmp .p1_ob

    .p1_scan:
        add r14, 1
    .p1_lp:
        cmp r14, r13
        jae .p2_start
        movzx eax, byte [r12 + r14]
        cmp al, '}'
        je .p2_start
        cmp al, '<'
        jne .p1_nxt
        // Skip alias lines (check if preceded by 'a' or '=')
        cmp r14, 2
        jb .p1_tag
        cmp byte [r12 + r14 - 1], ' '
        jne .p1_tag
        cmp byte [r12 + r14 - 2], '='
        je .p1_nxt
    .p1_tag:
        // Pack 1..4 chars between '<' and '>' into r15d
        add r14, 1
        xor r15d, r15d
        xor ecx, ecx
    .p1_t_lp:
        cmp r14, r13
        jae .p2_start
        movzx eax, byte [r12 + r14]
        cmp al, '>'
        je .p1_t_end
        cmp ecx, 4
        jae .p1_t_skip
        mov edx, ecx
        shl edx, 3
        push rcx
        mov ecx, edx
        shl eax, cl
        pop rcx
        or r15d, eax
        add ecx, 1
    .p1_t_skip:
        add r14, 1
        jmp .p1_t_lp
    .p1_t_end:
        add r14, 1
        test r15d, r15d
        jz .p1_lp
        // Skip spaces, expect '='
    .p1_sp1:
        cmp r14, r13
        jae .p2_start
        movzx eax, byte [r12 + r14]
        cmp al, ' '
        je .p1_sp1_n
        cmp al, 9
        je .p1_sp1_n
        cmp al, '='
        jne .p1_lp
        add r14, 1
        jmp .p1_sp2
    .p1_sp1_n:
        add r14, 1
        jmp .p1_sp1
    .p1_sp2:
        cmp r14, r13
        jae .p2_start
        movzx eax, byte [r12 + r14]
        cmp al, ' '
        je .p1_sp2_n
        cmp al, 9
        je .p1_sp2_n
        jmp .p1_num
    .p1_sp2_n:
        add r14, 1
        jmp .p1_sp2
    .p1_num:
        // Parse decimal keycode (if '<', this was an alias — skip)
        xor edx, edx
        xor ecx, ecx
    .p1_n_lp:
        cmp r14, r13
        jae .p1_n_done
        movzx eax, byte [r12 + r14]
        cmp al, '0'
        jb .p1_n_done
        cmp al, '9'
        ja .p1_n_done
        sub al, '0'
        imul edx, 10
        add edx, eax
        add ecx, 1
        add r14, 1
        jmp .p1_n_lp
    .p1_n_done:
        test ecx, ecx
        jz .p1_lp
        // evdev = xkb_code - 8
        cmp edx, 8
        jb .p1_lp
        sub edx, 8
        cmp edx, XKB_MAX_KEYS
        jae .p1_lp
        mov [rbx + XkbKeymap.kc_tag + rdx * 4], r15d
        jmp .p1_lp
    .p1_nxt:
        add r14, 1
        jmp .p1_lp

        // ============================================================
        // PASS 2: Scan xkb_types for `type "NAME" { modifiers=...; map[...]=LevelN; }`
        // ============================================================
    .p2_start:
        xor r14, r14
    .p2_find:
        lea rax, [r14 + 9]
        cmp rax, r13
        jae .p3_start
        cmp dword [r12 + r14], 0x5F626B78       // "xkb_"
        jne .p2_f_nxt
        cmp dword [r12 + r14 + 4], 0x65707974   // "type"
        je .p2_in_sec
    .p2_f_nxt:
        add r14, 1
        jmp .p2_find

    .p2_in_sec:
        // Advance to outer '{'
    .p2_ob:
        cmp r14, r13
        jae .p3_start
        cmp byte [r12 + r14], '{'
        je .p2_body
        add r14, 1
        jmp .p2_ob

    .p2_body:
        add r14, 1
        mov r15d, 1                 // brace depth = 1
    .p2_lp:
        cmp r14, r13
        jae .p3_start
        movzx eax, byte [r12 + r14]
        cmp al, '{'
        jne .p2_chk_cb
        add r15d, 1
        add r14, 1
        jmp .p2_lp
    .p2_chk_cb:
        cmp al, '}'
        jne .p2_chk_type
        sub r15d, 1
        add r14, 1
        test r15d, r15d
        jz .p3_start
        jmp .p2_lp

    .p2_chk_type:
        // Match `type "` at depth 1
        cmp r15d, 1
        jne .p2_nxt
        lea rax, [r14 + 6]
        cmp rax, r13
        jae .p3_start
        cmp dword [r12 + r14], 0x65707974       // "type"
        jne .p2_nxt
        cmp byte [r12 + r14 + 4], ' '
        jne .p2_nxt
        cmp byte [r12 + r14 + 5], '"'
        jne .p2_nxt
        add r14, 6
        lea rdi, [r12 + r14]
        xor rsi, rsi
    .p2_tn_lp:
        cmp r14, r13
        jae .p3_start
        cmp byte [r12 + r14], '"'
        je .p2_tn_end
        add rsi, 1
        add r14, 1
        jmp .p2_tn_lp
    .p2_tn_end:
        add r14, 1
        call xkb_fnv1a              // eax = type name hash
        mov ecx, [rbx + XkbKeymap.type_cnt]
        cmp ecx, XKB_MAX_TYPES
        jae .p2_lp
        imul edx, ecx, XkbType.SIZE
        lea r8, [rbx + XkbKeymap.types + rdx]
        mov [r8 + XkbType.name_hash], eax
        mov byte [r8 + XkbType.mod_mask], 0
        mov byte [r8 + XkbType.map_cnt], 0
        add dword [rbx + XkbKeymap.type_cnt], 1

        // Find '{' of this type block
    .p2_tob:
        cmp r14, r13
        jae .p3_start
        cmp byte [r12 + r14], '{'
        je .p2_tbody
        add r14, 1
        jmp .p2_tob

    .p2_tbody:
        add r14, 1
        // Parse inside type { ... } until '}' (r8 = XkbType*)
    .p2_tlp:
        cmp r14, r13
        jae .p3_start
        movzx eax, byte [r12 + r14]
        cmp al, '}'
        je .p2_tdone
        // Check "modifiers" (9 chars)
        lea rax, [r14 + 9]
        cmp rax, r13
        jae .p2_tnxt
        cmp dword [r12 + r14], 0x69646F6D       // "modi"
        jne .p2_chk_map
        cmp dword [r12 + r14 + 4], 0x72656966   // "fier"
        jne .p2_chk_map
        add r14, 9
        // Advance past '='
    .p2_meq:
        cmp r14, r13
        jae .p3_start
        cmp byte [r12 + r14], '='
        je .p2_mlist
        add r14, 1
        jmp .p2_meq
    .p2_mlist:
        add r14, 1
        // Parse '+'-separated modifier names until ';'
    .p2_m_tok:
        cmp r14, r13
        jae .p3_start
        movzx eax, byte [r12 + r14]
        cmp al, ';'
        je .p2_tnxt
        cmp al, ' '
        je .p2_m_sk
        cmp al, '+'
        je .p2_m_sk
        cmp al, 9
        je .p2_m_sk
        // Read identifier token
        lea rdi, [r12 + r14]
        xor rsi, rsi
    .p2_m_id:
        cmp r14, r13
        jae .p2_m_eval
        movzx eax, byte [r12 + r14]
        cmp al, '0'
        jb .p2_m_eval
        cmp al, 'z'
        ja .p2_m_eval
        add rsi, 1
        add r14, 1
        jmp .p2_m_id
    .p2_m_eval:
        test rsi, rsi
        jz .p2_m_sk
        push r8
        call xkb_mod_name_bit
        pop r8
        or [r8 + XkbType.mod_mask], al
        jmp .p2_m_tok
    .p2_m_sk:
        add r14, 1
        jmp .p2_m_tok

    .p2_chk_map:
        // Check "map[" (4 chars)
        cmp dword [r12 + r14], 0x5B70616D       // "map["
        jne .p2_tnxt
        add r14, 4
        xor r9d, r9d                // combo mask = 0
    .p2_map_tok:
        cmp r14, r13
        jae .p3_start
        movzx eax, byte [r12 + r14]
        cmp al, ']'
        je .p2_map_lvl
        cmp al, ' '
        je .p2_map_sk
        cmp al, '+'
        je .p2_map_sk
        lea rdi, [r12 + r14]
        xor rsi, rsi
    .p2_map_id:
        cmp r14, r13
        jae .p2_map_ev
        movzx eax, byte [r12 + r14]
        cmp al, '0'
        jb .p2_map_ev
        cmp al, 'z'
        ja .p2_map_ev
        add rsi, 1
        add r14, 1
        jmp .p2_map_id
    .p2_map_ev:
        test rsi, rsi
        jz .p2_map_sk
        push r8
        push r9
        call xkb_mod_name_bit
        pop r9
        pop r8
        or r9d, eax
        jmp .p2_map_tok
    .p2_map_sk:
        add r14, 1
        jmp .p2_map_tok

    .p2_map_lvl:
        // Scan forward to "Level<1..4>" OR bare "<1..4>" after '=' before ';'
    .p2_lvl_sc:
        cmp r14, r13
        jae .p3_start
        movzx eax, byte [r12 + r14]
        cmp al, ';'
        je .p2_tnxt
        cmp al, '1'
        jb .p2_chk_L
        cmp al, '4'
        jbe .p2_got_lvl
    .p2_chk_L:
        cmp al, 'L'
        jne .p2_lvl_n
        lea rax, [r14 + 5]
        cmp rax, r13
        jae .p2_tnxt
        cmp dword [r12 + r14 + 1], 0x6C657665   // "evel"
        jne .p2_lvl_n
        movzx eax, byte [r12 + r14 + 5]
        cmp al, '1'
        jb .p2_lvl_n
        cmp al, '4'
        ja .p2_lvl_n
        add r14, 5
    .p2_got_lvl:
        sub al, '1'                 // 0-based level 0..3
        movzx ecx, byte [r8 + XkbType.map_cnt]
        cmp ecx, XKB_MAX_MAP_ENTS
        jae .p2_lvl_n
        mov [r8 + XkbType.map_mods + rcx], r9b
        mov [r8 + XkbType.map_lvl + rcx], al
        add ecx, 1
        mov [r8 + XkbType.map_cnt], cl
        add r14, 1
        jmp .p2_tlp
    .p2_lvl_n:
        add r14, 1
        jmp .p2_lvl_sc

    .p2_tnxt:
        add r14, 1
        jmp .p2_tlp
    .p2_tdone:
        add r14, 1
        jmp .p2_lp

    .p2_nxt:
        add r14, 1
        jmp .p2_lp

        // ============================================================
        // PASS 3: Scan xkb_symbols for `key <TAG> { ... }` and `modifier_map`
        // ============================================================
    .p3_start:
        xor r14, r14
    .p3_find:
        lea rax, [r14 + 11]
        cmp rax, r13
        jae .done
        cmp dword [r12 + r14], 0x5F626B78       // "xkb_"
        jne .p3_f_nxt
        cmp dword [r12 + r14 + 4], 0x626D7973   // "symb"
        je .p3_in_sec
    .p3_f_nxt:
        add r14, 1
        jmp .p3_find

    .p3_in_sec:
    .p3_ob:
        cmp r14, r13
        jae .done
        cmp byte [r12 + r14], '{'
        je .p3_body
        add r14, 1
        jmp .p3_ob

    .p3_body:
        add r14, 1
    .p3_lp:
        cmp r14, r13
        jae .done
        movzx eax, byte [r12 + r14]
        cmp al, '}'
        je .done

        // Check `key <` (5 chars)
        lea rax, [r14 + 5]
        cmp rax, r13
        jae .done
        cmp dword [r12 + r14], 0x2079656B       // "key "
        jne .p3_chk_mm
        add r14, 4
        // Skip spaces to '<'
    .p3_k_sp:
        cmp r14, r13
        jae .done
        movzx eax, byte [r12 + r14]
        cmp al, ' '
        je .p3_k_spn
        cmp al, '<'
        jne .p3_lp
        jmp .p3_k_tag
    .p3_k_spn:
        add r14, 1
        jmp .p3_k_sp

    .p3_k_tag:
        // Pack 1..4 chars inside <TAG> into r15d
        add r14, 1
        xor r15d, r15d
        xor ecx, ecx
    .p3_kt_lp:
        cmp r14, r13
        jae .done
        movzx eax, byte [r12 + r14]
        cmp al, '>'
        je .p3_kt_end
        cmp ecx, 4
        jae .p3_kt_sk
        mov edx, ecx
        shl edx, 3
        push rcx
        mov ecx, edx
        shl eax, cl
        pop rcx
        or r15d, eax
        add ecx, 1
    .p3_kt_sk:
        add r14, 1
        jmp .p3_kt_lp
    .p3_kt_end:
        add r14, 1

        // Resolve r15d tag -> evdev code via kc_tag[0..255]
        xor ecx, ecx
    .p3_res_lp:
        cmp ecx, XKB_MAX_KEYS
        jae .p3_skip_kblock
        cmp [rbx + XkbKeymap.kc_tag + rcx * 4], r15d
        je .p3_res_hit
        add ecx, 1
        jmp .p3_res_lp
    .p3_res_hit:
        mov [rsp + frame.cur_ev], ecx
        mov dword [rsp + frame.cur_grp], 0
        mov dword [rsp + frame.cur_type], 0xFF

        // Find '{' of key block
    .p3_kob:
        cmp r14, r13
        jae .done
        cmp byte [r12 + r14], '{'
        je .p3_kbody
        add r14, 1
        jmp .p3_kob

    .p3_kbody:
        add r14, 1
    .p3_klp:
        cmp r14, r13
        jae .done
        movzx eax, byte [r12 + r14]
        cmp al, '}'
        je .p3_kdone

        // Check `type` (for type="NAME" or type[GroupN]="NAME")
        lea rax, [r14 + 5]
        cmp rax, r13
        jae .p3_knxt
        cmp dword [r12 + r14], 0x65707974       // "type"
        jne .p3_chk_grp
        add r14, 4
        // Optional [GroupN]
        mov dword [rsp + frame.cur_grp], 0
        cmp byte [r12 + r14], '['
        jne .p3_t_q
        // Scan for digit before ']'
    .p3_tg_lp:
        cmp r14, r13
        jae .done
        movzx eax, byte [r12 + r14]
        cmp al, ']'
        je .p3_t_q
        cmp al, '1'
        jb .p3_tg_n
        cmp al, '2'
        ja .p3_tg_n
        sub al, '1'
        mov [rsp + frame.cur_grp], eax
    .p3_tg_n:
        add r14, 1
        jmp .p3_tg_lp
    .p3_t_q:
        // Find opening '"'
        cmp r14, r13
        jae .done
        cmp byte [r12 + r14], '"'
        je .p3_t_name
        cmp byte [r12 + r14], '}'
        je .p3_kdone
        add r14, 1
        jmp .p3_t_q
    .p3_t_name:
        add r14, 1
        lea rdi, [r12 + r14]
        xor rsi, rsi
    .p3_tn_lp:
        cmp r14, r13
        jae .done
        cmp byte [r12 + r14], '"'
        je .p3_tn_done
        add rsi, 1
        add r14, 1
        jmp .p3_tn_lp
    .p3_tn_done:
        add r14, 1
        call xkb_fnv1a              // eax = hash
        // Find matching type index in km->types[]
        xor ecx, ecx
    .p3_tf_lp:
        cmp ecx, [rbx + XkbKeymap.type_cnt]
        jae .p3_klp
        imul edx, ecx, XkbType.SIZE
        cmp [rbx + XkbKeymap.types + rdx + XkbType.name_hash], eax
        je .p3_tf_hit
        add ecx, 1
        jmp .p3_tf_lp
    .p3_tf_hit:
        mov edx, [rsp + frame.cur_ev]
        shl edx, 1
        add edx, [rsp + frame.cur_grp]
        mov [rbx + XkbKeymap.key_type + rdx], cl
        jmp .p3_klp

    .p3_chk_grp:
        // Check `symbols[GroupN]` -> set cur_grp
        lea rax, [r14 + 14]
        cmp rax, r13
        jae .p3_chk_lb
        cmp dword [r12 + r14], 0x626D7973       // "symb"
        jne .p3_chk_lb
        add r14, 7
        mov dword [rsp + frame.cur_grp], 0
    .p3_sg_lp:
        cmp r14, r13
        jae .done
        movzx eax, byte [r12 + r14]
        cmp al, ']'
        je .p3_sg_end
        cmp al, '1'
        jb .p3_sg_n
        cmp al, '4'
        ja .p3_sg_n
        sub al, '1'
        mov [rsp + frame.cur_grp], eax
    .p3_sg_n:
        add r14, 1
        jmp .p3_sg_lp
    .p3_sg_end:
        add r14, 1
        jmp .p3_klp

    .p3_chk_lb:
        // `[ sym0, sym1, sym2, sym3 ]` -> parse keysym list for cur_grp
        cmp byte [r12 + r14], '['
        jne .p3_knxt
        add r14, 1
        mov dword [rsp + frame.cur_lvl], 0
    .p3_sym_lp:
        cmp r14, r13
        jae .done
        movzx eax, byte [r12 + r14]
        cmp al, ']'
        je .p3_sym_done
        cmp al, '}'
        je .p3_kdone
        cmp al, ','
        jne .p3_sym_sp
        add dword [rsp + frame.cur_lvl], 1
        add r14, 1
        jmp .p3_sym_lp
    .p3_sym_sp:
        cmp al, ' '
        je .p3_sym_sk
        cmp al, 9
        je .p3_sym_sk
        cmp al, 10
        je .p3_sym_sk
        cmp al, 13
        je .p3_sym_sk
        // Read keysym identifier token
        lea rdi, [r12 + r14]
        xor rsi, rsi
    .p3_sym_id:
        cmp r14, r13
        jae .p3_sym_eval
        movzx eax, byte [r12 + r14]
        cmp al, ','
        je .p3_sym_eval
        cmp al, ']'
        je .p3_sym_eval
        cmp al, ' '
        je .p3_sym_eval
        cmp al, 9
        je .p3_sym_eval
        cmp al, 10
        je .p3_sym_eval
        cmp al, 13
        je .p3_sym_eval
        add rsi, 1
        add r14, 1
        jmp .p3_sym_id
    .p3_sym_eval:
        mov ecx, [rsp + frame.cur_grp]
        cmp ecx, XKB_MAX_GROUPS
        jae .p3_sym_lp
        mov edx, [rsp + frame.cur_lvl]
        cmp edx, XKB_MAX_LEVELS
        jae .p3_sym_lp
        call xkb_keysym_to_cp
        test eax, eax
        jz .p3_sym_lp
        // Store at syms[(cur_ev * 8) + (cur_grp * 4) + cur_lvl]
        mov ecx, [rsp + frame.cur_ev]
        shl ecx, 3
        mov edx, [rsp + frame.cur_grp]
        shl edx, 2
        add ecx, edx
        add ecx, [rsp + frame.cur_lvl]
        mov [rbx + XkbKeymap.syms + rcx * 4], eax
        mov dword [rbx + XkbKeymap.valid], 1
        jmp .p3_sym_lp
    .p3_sym_sk:
        add r14, 1
        jmp .p3_sym_lp
    .p3_sym_done:
        add r14, 1
        jmp .p3_klp

    .p3_knxt:
        add r14, 1
        jmp .p3_klp
    .p3_kdone:
        add r14, 1
        jmp .p3_lp

    .p3_skip_kblock:
        cmp r14, r13
        jae .done
        cmp byte [r12 + r14], '}'
        je .p3_kdone
        add r14, 1
        jmp .p3_skip_kblock

    .p3_chk_mm:
        // Check `modifier_map ` (13 chars)
        lea rax, [r14 + 13]
        cmp rax, r13
        jae .p3_nxt
        cmp dword [r12 + r14], 0x69646F6D       // "modi"
        jne .p3_nxt
        cmp dword [r12 + r14 + 8], 0x70616D5F   // "_map"
        jne .p3_nxt
        add r14, 12
        // Skip spaces, read mod name
    .p3_mm_sp:
        cmp r14, r13
        jae .done
        cmp byte [r12 + r14], ' '
        jne .p3_mm_name
        add r14, 1
        jmp .p3_mm_sp
    .p3_mm_name:
        lea rdi, [r12 + r14]
        xor rsi, rsi
    .p3_mm_id:
        cmp r14, r13
        jae .done
        movzx eax, byte [r12 + r14]
        cmp al, ' '
        je .p3_mm_ev
        cmp al, '{'
        je .p3_mm_ev
        add rsi, 1
        add r14, 1
        jmp .p3_mm_id
    .p3_mm_ev:
        test rsi, rsi
        jz .p3_mm_n
        call xkb_mod_name_bit
        mov [rsp + frame.cur_mod], eax
        // Scan for <TAG> inside { ... }
    .p3_mm_lp:
        cmp r14, r13
        jae .done
        movzx eax, byte [r12 + r14]
        cmp al, '}'
        je .p3_kdone
        cmp al, '<'
        jne .p3_mm_n
        add r14, 1
        xor r15d, r15d
        xor ecx, ecx
    .p3_mm_t:
        cmp r14, r13
        jae .done
        movzx eax, byte [r12 + r14]
        cmp al, '>'
        je .p3_mm_te
        cmp ecx, 4
        jae .p3_mm_tsk
        mov edx, ecx
        shl edx, 3
        push rcx
        mov ecx, edx
        shl eax, cl
        pop rcx
        or r15d, eax
        add ecx, 1
    .p3_mm_tsk:
        add r14, 1
        jmp .p3_mm_t
    .p3_mm_te:
        add r14, 1
        // Resolve tag -> evdev and OR cur_mod into mod_map[evdev]
        xor ecx, ecx
    .p3_mm_res:
        cmp ecx, XKB_MAX_KEYS
        jae .p3_mm_lp
        cmp [rbx + XkbKeymap.kc_tag + rcx * 4], r15d
        je .p3_mm_hit
        add ecx, 1
        jmp .p3_mm_res
    .p3_mm_hit:
        mov al, byte [rsp + frame.cur_mod]
        or [rbx + XkbKeymap.mod_map + rcx], al
        jmp .p3_mm_lp
    .p3_mm_n:
        add r14, 1
        jmp .p3_mm_lp

    .p3_nxt:
        add r14, 1
        jmp .p3_lp

    .done:
        mov eax, [rbx + XkbKeymap.valid]
        jmp .ret
    .fail:
        xor eax, eax
    .ret:
    end
    ret

// ============================================================================
// xkb_lookup(rdi=XkbKeymap*, esi=evdev, edx=eff_mods, ecx=group) -> rax
// Resolves evdev + modifiers + group using compiled types & symbols.
// Returns: codepoint (or XKB_SP_FLAG | (ascii<<8) | special_evdev), or 0 if unmapped.
// ============================================================================
xkb_lookup:
    cmp dword [rdi + XkbKeymap.valid], 0
    je .zero
    cmp esi, XKB_MAX_KEYS
    jae .zero
    and ecx, 1                      // group 0 or 1

    // Determine shift level from key_type[evdev*2 + grp]
    mov eax, esi
    shl eax, 1
    add eax, ecx
    movzx r8d, byte [rdi + XkbKeymap.key_type + rax]
    xor r9d, r9d                    // default level = 0
    cmp r8d, [rdi + XkbKeymap.type_cnt]
    jae .auto_lvl

    // Use compiled XkbType
    imul r8d, XkbType.SIZE
    lea r10, [rdi + XkbKeymap.types + r8]
    movzx eax, byte [r10 + XkbType.mod_mask]
    and eax, edx                    // masked_mods = eff_mods & mod_mask
    movzx r8d, byte [r10 + XkbType.map_cnt]
    xor r9d, r9d
.ml_lp:
    cmp r9d, r8d
    jae .lvl_zero
    cmp byte [r10 + XkbType.map_mods + r9], al
    je .ml_hit
    add r9d, 1
    jmp .ml_lp
.ml_hit:
    movzx r9d, byte [r10 + XkbType.map_lvl + r9]
    jmp .fetch_sym
.lvl_zero:
    xor r9d, r9d
    jmp .fetch_sym

.auto_lvl:
    // Auto 2-level fallback: Shift or Lock -> level 1
    test edx, XKB_MOD_SHIFT
    jz .fetch_sym
    mov r9d, 1

.fetch_sym:
    // Index = evdev * 8 + grp * 4 + level
    mov eax, esi
    shl eax, 3
    shl ecx, 2
    add eax, ecx
    mov r8d, eax                    // base for level 0
    add eax, r9d
    mov eax, [rdi + XkbKeymap.syms + rax * 4]
    test eax, eax
    jnz .ret
    // Fallback to level 0 if higher level is empty
    mov eax, [rdi + XkbKeymap.syms + r8 * 4]
    ret

.zero:
    xor eax, eax
.ret:
    ret
end
